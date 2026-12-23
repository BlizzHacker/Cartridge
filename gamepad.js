/* Gamepad helper: edge-detected buttons with repeat for UI nav, and raw
 * 60 Hz state streaming for in-game input. Standard Xbox mapping. */
'use strict';

const GP = (() => {
  const BTN = { a:0, b:1, x:2, y:3, l1:4, r1:5, l2:6, r2:7,
                select:8, start:9, l3:10, r3:11,
                up:12, down:13, left:14, right:15 };
  const REPEAT_DELAY = 400, REPEAT_RATE = 120;
  const prev = {}, heldSince = {}, lastRepeat = {};
  let uiHandler = null;      // (btnName) => void, edge+repeat
  let rawHandler = null;     // (btnName, pressed) => void, edges only
  let axisHandler = null;    // (axes[4]) => void, on change only
  let axesPrev = null;
  /* Stick deadzone for UI navigation synthesis.
   *
   * Was 0.45 — the stick had to travel nearly half its range before menus
   * responded, which made navigation feel broken on a console where the stick
   * is the primary input. 0.25 matches what most game UIs use: responsive
   * enough that a gentle push registers, high enough that normal stick drift
   * on a resting controller doesn't fire phantom presses.
   *
   * This only affects the stick→dpad synthesis for menus. Raw analog values
   * sent to games via axisHandler are the full, unfiltered axis data. */
  const AXIS_DEAD = 0.25;
  const axisPrev = { up:false, down:false, left:false, right:false };

  // Input can arrive two ways. In a browser it is the Gamepad API. Inside a
  // WebView2 UWP host it cannot be: the Gamepad API does not reach WebView2
  // content (MicrosoftEdge/WebView2Feedback#4366, open since Feb 2024), so the
  // native shell reads Windows.Gaming.Input and posts state in. Same shape
  // either way, so nothing downstream cares which one is live.
  let hostState = null;

  /* Quit-hold registrations, keyed by an incrementing id.
   *
   * Detected inside poll() at 60Hz rather than a separate setInterval at 10Hz.
   * CodeRabbit flagged two bugs with the interval approach on PR #21:
   *
   *   1. Disconnect: poll() skipped the button loop when no pad was present,
   *      leaving prev[] frozen at its last values. If Menu+View were held
   *      when the controller disconnected, prev[] kept reading true and
   *      the quit could fire after disconnect. Fixed by clearing prev[] in
   *      the else branch below.
   *
   *   2. Release between samples: a 100ms interval can miss a release+
   *      re-press that happens between ticks, so heldSince never reset and
   *      the quit fired prematurely. At 60Hz, poll() sees every release
   *      edge and resets the timer immediately.
   */
  const quitHolds = new Map();
  let quitHoldSeq = 0;

  function pad() {
    if (hostState) return hostState;
    const pads = navigator.getGamepads ? navigator.getGamepads() : [];
    for (const p of pads) if (p && p.connected) return p;
    return null;
  }

  function poll(t) {
    const p = pad();
    if (p) {
      for (const [name, i] of Object.entries(BTN)) {
        const down = !!(p.buttons[i] && p.buttons[i].pressed);
        const was = !!prev[name];
        if (down && !was) {
          heldSince[name] = t; lastRepeat[name] = t;
          if (rawHandler) rawHandler(name, true);
          if (uiHandler) uiHandler(name);
        } else if (!down && was) {
          if (rawHandler) rawHandler(name, false);
        } else if (down && uiHandler && t - heldSince[name] > REPEAT_DELAY
                   && t - lastRepeat[name] > REPEAT_RATE) {
          lastRepeat[name] = t;
          uiHandler(name);
        }
        prev[name] = down;
      }
      /* Left stick → dpad for UI navigation ONLY, never for raw/game input.
       *
       * Previously this also fired rawHandler, so during stream play a stick
       * push sent BOTH a synthetic digital dpad press AND the analog axis value
       * to the stream server — two contradictory inputs for one physical motion.
       * A game with a 3D camera got a digital "left" every time the player eased
       * the stick past the deadzone, on top of the analog value it actually needed.
       *
       * Raw game input now comes from two clean sources: real button presses
       * (the BTN loop above, which includes the physical dpad) and the analog
       * axes reported below via axisHandler. The stick drives menus; the axes
       * drive games. Never both at once. */
      const ax = p.axes[0] || 0, ay = p.axes[1] || 0;
      const dir = { left: ax < -AXIS_DEAD, right: ax > AXIS_DEAD,
                    up: ay < -AXIS_DEAD, down: ay > AXIS_DEAD };
      for (const d of Object.keys(dir)) {
        if (dir[d] && !axisPrev[d]) {
          heldSince['ax' + d] = t; lastRepeat['ax' + d] = t;
          if (uiHandler) uiHandler(d);
        } else if (dir[d] && uiHandler
                   && t - heldSince['ax' + d] > REPEAT_DELAY
                   && t - lastRepeat['ax' + d] > REPEAT_RATE) {
          lastRepeat['ax' + d] = t;
          uiHandler(d);
        }
        axisPrev[d] = dir[d];
      }

      /* Raw stick values + analog triggers, for the stream tier. The dpad
       * synthesis above is what menus need, but a game with a 3D camera needs
       * the actual axis — so this reports the full value and lets the consumer
       * decide. Quantised to 1/100 and only sent on change, or an idle stick
       * would post 60 messages a second down the data channel.
       *
       * The array is SIX elements: [lx, ly, rx, ry, leftTrigger, rightTrigger].
       * The first four are the analog sticks (same as before). The last two are
       * the analog trigger values from buttons[6].value and buttons[7].value —
       * without these, racing games streamed from the server get digital-only
       * brake and accelerator. Servers that only read axes[0..3] are unaffected;
       * servers that read axes[4..5] get proportional triggers for the first
       * time. */
      if (axisHandler) {
        const now = [0, 1, 2, 3].map(i => Math.round((p.axes[i] || 0) * 100) / 100);
        const lt = p.buttons && p.buttons[6] ? (p.buttons[6].value || 0) : 0;
        const rt = p.buttons && p.buttons[7] ? (p.buttons[7].value || 0) : 0;
        now.push(Math.round(lt * 100) / 100, Math.round(rt * 100) / 100);
        if (!axesPrev || now.some((v, i) => v !== axesPrev[i])) {
          axesPrev = now;
          axisHandler(now);
        }
      }
    } else {
      /* No controller connected. Clear all held state so prev[] reads false
       * and any pending quit hold is cancelled. Without this, prev[]
       * keeps its last values — if Menu+View were held at disconnect, the
       * quit gesture would fire after the controller was already gone.
       *
       * Release events are emitted BEFORE clearing: if A was held at
       * disconnect, the stream server must receive rawHandler('a', false)
       * or it keeps the button latched down. On reconnect, prev[] already
       * reads false, so no release edge would ever fire without this.
       * (CodeRabbit findings on PR #21.) */
      for (const name of Object.keys(prev)) {
        if (prev[name] && rawHandler) rawHandler(name, false);
        prev[name] = false;
      }
      for (const d of Object.keys(axisPrev)) axisPrev[d] = false;
    }

    /* Quit-hold detection, processed every frame at 60Hz rather than on a
     * separate 100ms interval. This catches release edges that a slower
     * sampler would miss — a release+re-press between interval ticks would
     * otherwise leave the hold timer running and fire the quit early. */
    for (const qh of quitHolds.values()) {
      const both = prev['select'] && prev['start'];
      if (!both) { qh.heldSince = 0; qh.fired = false; continue; }
      if (qh.fired) continue;
      if (!qh.heldSince) { qh.heldSince = t; continue; }
      if (t - qh.heldSince >= qh.ms) { qh.fired = true; qh.fn(); }
    }

    requestAnimationFrame(poll);
  }
  requestAnimationFrame(poll);

  // Keyboard fallback, so the app works with a USB keyboard on the console and
  // is drivable under test. The on-screen keyboard reads physical keys itself —
  // if it is open it owns them, or Enter and Backspace would fire twice.
  const KEYS = { ArrowUp:'up', ArrowDown:'down', ArrowLeft:'left',
                 ArrowRight:'right', Enter:'a', Escape:'b', Backspace:'b',
                 PageUp:'l1', PageDown:'r1' };
  window.addEventListener('keydown', e => {
    if (typeof OSK !== 'undefined' && OSK.active) return;
    const n = KEYS[e.key];
    if (n && uiHandler) { e.preventDefault(); uiHandler(n); }
  });

  /* Hold Menu+View (Start+Select) for `ms` to fire `fn`.
   *
   * This gesture is the universal "quit the game" escape hatch. B cannot be
   * used — on Xbox the shell claims it as the system back gesture (letting it
   * through unhandled closes the app), and on Android the OS owns it. No game
   * uses Menu+View simultaneously, so it is safe to reserve.
   *
   * Previously implemented three separate times (app.js local watcher, app.js
   * stream raw handler, Android stream_player.html). Those could — and did —
   * drift apart in timing and reset behaviour. One implementation here; all
   * consumers share it.
   *
   * Detection runs inside poll() at 60Hz, not on a separate interval — see
   * the quitHolds comment above for why. Returns a stop function. The
   * callback fires at most once per hold — it will not re-fire until both
   * buttons are released and pressed again. */
  function onQuitHold(fn, ms) {
    const id = ++quitHoldSeq;
    quitHolds.set(id, { fn, ms: ms || 1000, heldSince: 0, fired: false });
    return () => quitHolds.delete(id);
  }

  return {
    onUI(fn) { uiHandler = fn; },
    triggerUI(btn) { if (uiHandler) uiHandler(btn); },
    onRaw(fn) { rawHandler = fn; },
    // Pass null to stop reporting; the stream view turns this on only while it
    // is on screen. The callback receives a 6-element array:
    // [leftStickX, leftStickY, rightStickX, rightStickY, leftTrigger, rightTrigger]
    // Triggers are 0.0–1.0 analog values from buttons[6] and buttons[7].
    onAxes(fn) { axisHandler = fn; axesPrev = null; },
    onQuitHold,
    // Called by the native host bridge, ~60 Hz. Pass null to hand control back
    // to the Gamepad API. `buttons` may be booleans, numbers (analog triggers,
    // 0.0–1.0), or {pressed} objects.
    setHostState(s) {
      if (!s) { hostState = null; return; }
      hostState = {
        connected: true,
        buttons: (s.buttons || []).map(b => {
          if (typeof b === 'object') return b;
          /* Triggers arrive as analog numbers from GamepadBridge.cs. Derive
           * .pressed at the 0.5 threshold so poll() and the quit-gesture
           * detection see the same edge behaviour as a digital button, while
           * .value carries the continuous reading for games that want it. */
          if (typeof b === 'number') {
            const v = Math.max(0, Math.min(1, b));
            return { pressed: v > 0.5, value: v };
          }
          return { pressed: !!b, value: b ? 1 : 0 };
        }),
        axes: s.axes || [],
      };
    },
    get usingHost() { return !!hostState; },
  };
})();
if (typeof window !== 'undefined') window.GP = GP;
