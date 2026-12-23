/* WebRTC client for the stream tier: recvonly A/V, 'input' data channel.
 *
 * Signaling is HTTP POST, not a WebSocket, and it goes to the *configured stream
 * server* rather than to wherever the app happens to be served from. Both of
 * those were bugs:
 *
 *   * `location.host` is the app's own host. In the packaged shell that is
 *     app.local, so signaling never reached the stream server at all; even in a
 *     browser it only worked when the app and the stream server shared an origin.
 *   * a ws:// URL from the shell's https origin is blocked mixed content, and
 *     WebSockets cannot be routed through the native host's request interception
 *     the way HTTP can. Requiring TLS on a LAN box is not a reasonable answer, so
 *     the offer/answer exchange is two plain POSTs instead. WebRTC media itself
 *     is peer-to-peer UDP and is not subject to any of this.
 */
'use strict';

const RTC = (() => {
  let pc = null, channel = null, sessionId = null, stopped = false;
  /* Indices that have received a nonzero rumble command this session.
   * Tracked so stop() can zero the motors before the channel closes —
   * otherwise the last motor setting persists on the physical controller
   * after the stream ends, with no way to clear it (the channel is gone).
   * (CodeRabbit finding on PR #21.) */
  const rumbleIndices = new Set();

  const base = () => HOST.route(CFG.stream);

  async function play(platform, romName, videoEl, onStatus, onEnd) {
    stopped = false;
    rumbleIndices.clear();
    if (!CFG.stream) { onStatus('error: no stream server configured'); return; }
    onStatus('connecting');

    try {
      pc = new RTCPeerConnection({
        iceServers: [{ urls: 'stun:stun.l.google.com:19302' }] });
      pc.ontrack = e => { videoEl.srcObject = e.streams[0]; };
      pc.onconnectionstatechange = () => {
        if (!pc) return;
        onStatus(pc.connectionState);
        if (['failed', 'closed', 'disconnected'].includes(pc.connectionState)) {
          stop(onEnd);
        }
      };
      channel = pc.createDataChannel('input', { ordered: true });

      /* Incoming messages from the stream server. Currently only rumble
       * commands: the server sends {"rumble":{leftMotor,rightMotor,duration}}
       * when the emulated game triggers force feedback, and we forward it to
       * the native shell, which applies it to the physical controller.
       *
       * The index is ALWAYS 0 for stream rumble. The stream tier consumes
       * input from pad 0 only (GP.onRaw/GP.onAxes read the first pad), so
       * rumble must target the same pad. Forwarding an explicit index from
       * the server would let a stream peer actuate another local player's
       * controller — a security boundary crossing. (CodeRabbit finding on
       * PR #21.)
       *
       * The server side of this (sending rumble commands) requires a
       * RommStreamServer update — without it, no messages arrive and this
       * handler is dormant. The client side is ready now.
       *
       * All handling is defensive: a malformed message or a missing shell
       * must never break the input path. */
      channel.onmessage = e => {
        try {
          const m = JSON.parse(e.data);
          if (!m || !m.rumble) return;
          const r = m.rumble;
          const wv = window.chrome && window.chrome.webview;
          if (!wv) return;             // plain browser — no shell to rumble
          const idx = 0;               // stream always targets pad 0
          const left = Math.max(0, Math.min(1, r.leftMotor || 0));
          const right = Math.max(0, Math.min(1, r.rightMotor || 0));
          const duration = Math.max(0, r.duration || 0);
          if (left > 0 || right > 0) rumbleIndices.add(idx);
          else rumbleIndices.delete(idx);
          wv.postMessage({
            t: 'vibrate',
            index: idx,
            leftMotor: left,
            rightMotor: right,
            duration,
          });
        } catch (_) { /* malformed message; ignore */ }
      };

      pc.addTransceiver('video', { direction: 'recvonly' });
      pc.addTransceiver('audio', { direction: 'recvonly' });

      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await gathered();

      const r = await fetch(base() + '/api/rtc/offer', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          platform, rom_name: romName, sdp: pc.localDescription.sdp,
        }),
      });
      if (!r.ok) {
        const detail = await r.text().catch(() => '');
        throw new Error(r.status === 404
          ? 'that platform cannot be streamed'
          : 'stream server said ' + r.status + ' ' + detail.slice(0, 120));
      }
      const j = await r.json();
      if (!j.sdp) throw new Error(j.error || 'stream server sent no answer');
      sessionId = j.session_id || null;
      if (stopped) return stop(onEnd);
      await pc.setRemoteDescription({ type: 'answer', sdp: j.sdp });
    } catch (e) {
      onStatus('error: ' + (e.message || 'could not start the stream'));
      stop(onEnd);
    }
  }

  // Trickle ICE needs a signaling channel to trickle over; two POSTs do not have
  // one, so gather fully and send a single complete offer.
  function gathered() {
    return new Promise(res => {
      if (!pc || pc.iceGatheringState === 'complete') return res();
      pc.onicegatheringstatechange = () =>
        pc && pc.iceGatheringState === 'complete' && res();
      setTimeout(res, 3000);
    });
  }

  function sendInput(key, pressed) {
    if (channel && channel.readyState === 'open') {
      channel.send(JSON.stringify({ key, pressed }));
    }
  }

  /* Analog sticks + triggers, sent as a batch when they change. Digital-only
   * input makes anything with a 3D camera unplayable, so the server maps these
   * onto a virtual pad rather than onto key presses.
   *
   * The array is 6 elements: [lx, ly, rx, ry, leftTrigger, rightTrigger].
   * Elements 0–3 are the analog sticks; elements 4–5 are the analog trigger
   * values (0.0–1.0). Servers that only read the first four are unaffected;
   * servers that read all six get proportional triggers for racing games. */
  function sendAxes(axes) {
    if (channel && channel.readyState === 'open') {
      channel.send(JSON.stringify({ axes }));
    }
  }

  function stop(onEnd) {
    if (stopped) return;
    stopped = true;
    const sid = sessionId;
    /* Zero any motors that were activated during this session before
     * closing the channel. The native shell applies motor values without
     * an expiry, so without this the controller keeps vibrating after the
     * stream ends — and once the channel is closed there is no way to
     * send the stop command. (CodeRabbit finding on PR #21.) */
    const wv = window.chrome && window.chrome.webview;
    if (wv && rumbleIndices.size > 0) {
      for (const idx of rumbleIndices) {
        try { wv.postMessage({ t: 'vibrate', index: idx, leftMotor: 0, rightMotor: 0, duration: 0 }); }
        catch (_) { /* shell gone; nothing to clear */ }
      }
      rumbleIndices.clear();
    }
    try { channel && channel.close(); } catch (_) {}
    try { pc && pc.close(); } catch (_) {}
    pc = channel = null;
    sessionId = null;
    // Best effort: the server also reaps sessions whose peer connection drops,
    // so a failed stop does not leak an emulator process forever.
    if (sid) {
      fetch(base() + '/api/rtc/' + encodeURIComponent(sid) + '/stop',
            { method: 'POST' }).catch(() => {});
    }
    if (onEnd) onEnd();
  }

  return { play, sendInput, sendAxes, stop };
})();
