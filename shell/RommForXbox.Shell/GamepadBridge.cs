using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using Microsoft.Web.WebView2.Core;
using Windows.Gaming.Input;
using Windows.UI.Xaml;
using Windows.UI.Xaml.Media;

namespace RommForXbox.Shell
{
    /// <summary>
    /// Feeds controller state to the web app.
    ///
    /// The Gamepad API does not reach WebView2 content on UWP
    /// (MicrosoftEdge/WebView2Feedback#4366 — open since Feb 2024, no documented
    /// workaround), so the host reads Windows.Gaming.Input itself and posts the
    /// same shape the page would have got from navigator.getGamepads().
    ///
    /// Button order matches the Standard Gamepad mapping, because gamepad.js
    /// indexes by it and treats host state and a real Gamepad as interchangeable.
    ///
    /// Up to four controllers are tracked (the Gamepad API limit). Each pad is
    /// sent as its own message with an "index" field; host-bridge.js reassembles
    /// them into the array navigator.getGamepads() returns, so EmulatorJS sees
    /// every connected controller for local multiplayer.
    /// </summary>
    internal sealed class GamepadBridge
    {
        private const int MaxPads = 4;
        // Safe upper bound on rumble duration when the page does not specify
        // one. Without a native-side deadline, a page reload during an active
        // effect destroys the JS stop timer and the controller vibrates
        // indefinitely. (CodeRabbit finding on PR #21.)
        private static readonly TimeSpan MaxRumbleDuration = TimeSpan.FromSeconds(10);

        private class PadSlot
        {
            public Gamepad Pad;
            public string LastPayload;
            public bool LastConnected;
            public DispatcherTimer RumbleTimer;
        }

        private CoreWebView2 _web;
        private bool _looping;
        private bool _posting;
        private readonly PadSlot[] _slots = new PadSlot[MaxPads];

        public GamepadBridge()
        {
            for (var i = 0; i < MaxPads; i++) _slots[i] = new PadSlot();
        }

        public void Start(CoreWebView2 web)
        {
            _web = web;
            _posting = true;
            // Force a fresh full payload after any pause: the page may have been
            // reloaded (host-bridge starts from a blank pad) or told to release
            // everything, so "same as the last thing I sent" proves nothing.
            foreach (var s in _slots)
            {
                s.LastPayload = null;
                s.LastConnected = false;
            }
            if (_looping) return;
            _looping = true;
            // Driven off the compositor rather than a timer: it is already the
            // ~60 Hz the page polls at, and it stops while suspended.
            CompositionTarget.Rendering += OnRendering;
        }

        /// <summary>
        /// Pause feeding the page without tearing the loop down. Every pad is
        /// told it disconnected so nothing stays latched: a stick frozen at its
        /// last deflection otherwise keeps scrolling or moving forever after
        /// the feed dies (crash, reload, exit).
        /// </summary>
        public void Stop()
        {
            if (!_posting) return;
            _posting = false;
            for (var i = 0; i < MaxPads; i++)
            {
                var s = _slots[i];
                StopRumble(i);
                if (!s.LastConnected) continue;
                s.LastConnected = false;
                s.LastPayload = null;
                s.Pad = null;
                Post(DisconnectJson(i));
            }
        }

        private void OnRendering(object sender, object e)
        {
            if (!_posting || _web == null) return;

            var pads = Gamepad.Gamepads;
            for (var i = 0; i < MaxPads; i++)
            {
                var slot = _slots[i];
                var pad = i < pads.Count ? pads[i] : null;

                if (pad == null)
                {
                    if (slot.LastConnected)
                    {
                        StopRumble(i);
                        slot.LastConnected = false;
                        slot.LastPayload = null;
                        slot.Pad = null;
                        Post(DisconnectJson(i));
                    }
                    continue;
                }

                slot.Pad = pad;
                slot.LastConnected = true;
                var payload = Serialize(i, pad.GetCurrentReading());
                // Only send on change. Holding a button otherwise posts an
                // identical message every frame, and each one crosses a
                // process boundary.
                if (payload == slot.LastPayload) continue;
                slot.LastPayload = payload;
                Post(payload);
            }
        }

        /// <summary>
        /// Stop any active rumble on a pad and cancel its deadline timer.
        /// Called on disconnect, on Stop(), and when the deadline fires.
        /// </summary>
        private void StopRumble(int index)
        {
            var slot = _slots[index];
            if (slot.RumbleTimer != null)
            {
                slot.RumbleTimer.Stop();
                slot.RumbleTimer = null;
            }
            var pad = slot.Pad;
            if (pad == null) return;
            try
            {
                pad.Vibration = new GamepadVibration
                {
                    LeftMotor = 0.0, RightMotor = 0.0,
                    LeftTrigger = 0.0, RightTrigger = 0.0,
                };
            }
            catch (Exception) { /* pad gone; nothing to stop */ }
        }

        /// <summary>
        /// Apply rumble to a specific controller. Called when the page sends a
        /// "vibrate" message (from GamepadHapticActuator.playEffect in JS).
        ///
        /// Windows.Gaming.Input exposes four motors (left/right motor and
        /// left/right trigger); the Gamepad API's "dual-rumble" effect maps
        /// strongMagnitude → left motor (low-frequency) and weakMagnitude →
        /// right motor (high-frequency). Trigger motors are not exposed through
        /// the standard Gamepad API mapping and are left at zero.
        ///
        /// A native-side deadline timer auto-zeroes the motors after
        /// <paramref name="durationMs"/> (clamped to MaxRumbleDuration). This
        /// survives page reloads and renderer crashes — the JS-side stop timer
        /// does not. Without it, a reload during an active effect leaves the
        /// controller vibrating indefinitely. (CodeRabbit finding on PR #21.)
        ///
        /// All values are clamped to 0.0–1.0. A null pad or a pad that does not
        /// support vibration is silently ignored — rumble is a nicety, never a
        /// reason to disrupt the input path.
        /// </summary>
        public void SetVibration(int index, double leftMotor, double rightMotor,
                                 double durationMs = 0)
        {
            if (index < 0 || index >= MaxPads) return;
            var slot = _slots[index];
            var pad = slot.Pad;
            if (pad == null) return;

            var left = Math.Max(0.0, Math.Min(1.0, leftMotor));
            var right = Math.Max(0.0, Math.Min(1.0, rightMotor));

            // Zero motors: cancel any pending deadline and apply immediately.
            if (left <= 0.0 && right <= 0.0)
            {
                StopRumble(index);
                return;
            }

            try
            {
                pad.Vibration = new GamepadVibration
                {
                    LeftMotor = left,
                    RightMotor = right,
                    LeftTrigger = 0.0,
                    RightTrigger = 0.0,
                };
            }
            catch (Exception)
            {
                // Pad disconnected between reading the slot and setting
                // Vibration, or the pad does not support rumble. Either way,
                // nothing to do.
                return;
            }

            // Schedule the native-side deadline. The page also runs its own
            // timer, but that dies on reload; this one lives in the shell.
            //
            // The timer captures the Gamepad reference directly rather than
            // looking up _slots[index].Pad when it fires. If a WebView failure
            // clears the slot's pad reference before the deadline, the slot
            // lookup would return null and the motors would keep running.
            // Retaining the reference means the deadline still reaches the
            // physical controller. (CodeRabbit finding on PR #21.)
            StopRumbleTimerOnly(index);
            var ms = durationMs > 0 ? durationMs : MaxRumbleDuration.TotalMilliseconds;
            ms = Math.Min(ms, MaxRumbleDuration.TotalMilliseconds);
            var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(ms) };
            var capturedPad = pad;
            timer.Tick += (s, e) =>
            {
                timer.Stop();
                slot.RumbleTimer = null;
                try
                {
                    capturedPad.Vibration = new GamepadVibration
                    {
                        LeftMotor = 0.0, RightMotor = 0.0,
                        LeftTrigger = 0.0, RightTrigger = 0.0,
                    };
                }
                catch (Exception) { /* pad gone; nothing to stop */ }
            };
            slot.RumbleTimer = timer;
            timer.Start();
        }

        private void StopRumbleTimerOnly(int index)
        {
            var slot = _slots[index];
            if (slot.RumbleTimer != null)
            {
                slot.RumbleTimer.Stop();
                slot.RumbleTimer = null;
            }
        }

        private static string DisconnectJson(int index)
        {
            return "{\"t\":\"pad\",\"index\":" + index
                 + ",\"connected\":false}";
        }

        private static string Serialize(int index, GamepadReading r)
        {
            var b = r.Buttons;
            bool Down(GamepadButtons flag) => (b & flag) == flag;
            string B(bool v) => v ? "true" : "false";

            /* Triggers are sent as analog values (0.0–1.0), not booleans.
             *
             * The old code thresholded them at 0.5, which made every trigger
             * digital-only: a racing game got full brake the moment the trigger
             * passed halfway and nothing below it. The Gamepad API exposes
             * trigger value as a continuous 0.0–1.0 on buttons[6].value and
             * buttons[7].value, with .pressed derived from a threshold. Sending
             * the raw value lets the JS side reconstruct both. Digital buttons
             * stay as booleans — only the two triggers carry analog data. */
            var sb = new StringBuilder("{\"t\":\"pad\",\"index\":");
            sb.Append(index);
            sb.Append(",\"connected\":true,\"buttons\":[");
            sb.Append(B(Down(GamepadButtons.A))).Append(',')
              .Append(B(Down(GamepadButtons.B))).Append(',')
              .Append(B(Down(GamepadButtons.X))).Append(',')
              .Append(B(Down(GamepadButtons.Y))).Append(',')
              .Append(B(Down(GamepadButtons.LeftShoulder))).Append(',')
              .Append(B(Down(GamepadButtons.RightShoulder))).Append(',')
              .Append(Num(r.LeftTrigger)).Append(',')     // analog, not bool
              .Append(Num(r.RightTrigger)).Append(',')    // analog, not bool
              .Append(B(Down(GamepadButtons.View))).Append(',')
              .Append(B(Down(GamepadButtons.Menu))).Append(',')
              .Append(B(Down(GamepadButtons.LeftThumbstick))).Append(',')
              .Append(B(Down(GamepadButtons.RightThumbstick))).Append(',')
              .Append(B(Down(GamepadButtons.DPadUp))).Append(',')
              .Append(B(Down(GamepadButtons.DPadDown))).Append(',')
              .Append(B(Down(GamepadButtons.DPadLeft))).Append(',')
              .Append(B(Down(GamepadButtons.DPadRight)));
            // The Gamepad API's Y axis points the opposite way to
            // Windows.Gaming.Input: stick up is -1 there and +1 here.
            sb.Append("],\"axes\":[")
              .Append(Num(r.LeftThumbstickX)).Append(',')
              .Append(Num(-r.LeftThumbstickY)).Append(',')
              .Append(Num(r.RightThumbstickX)).Append(',')
              .Append(Num(-r.RightThumbstickY))
              .Append("]}");
            return sb.ToString();
        }

        private static string Num(double v)
        {
            // Invariant culture: a comma decimal separator would produce invalid
            // JSON on a console set to a European locale.
            return Math.Round(v, 3).ToString("0.###", CultureInfo.InvariantCulture);
        }

        private void Post(string json)
        {
            if (_web == null) return;
            try
            {
                _web.PostWebMessageAsJson(json);
            }
            catch (Exception)
            {
                // The WebView can be torn down between frames; input is not worth
                // taking the app down for. Pause the feed only; the page's next
                // "ready" message re-arms it via Start.
                _posting = false;
                foreach (var s in _slots)
                {
                    s.LastPayload = null;
                    s.LastConnected = false;
                    s.Pad = null;
                }
            }
        }
    }
}
