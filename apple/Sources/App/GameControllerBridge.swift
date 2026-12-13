#if !os(tvOS)
import Foundation
import GameController
import WebKit

/// Polls connected MFi, Xbox, PlayStation DualSense/DualShock, and Switch Pro controllers
/// at 60 Hz and forwards standard Cartridge `{ t: 'pad', buttons, axes }` events into WKWebView.
@MainActor
final class GameControllerBridge {
    private weak var webView: WKWebView?
    private var timer: Timer?
    private var wasConnected = false

    func attach(to webView: WKWebView) {
        self.webView = webView
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    func detach() {
        timer?.invalidate()
        timer = nil
        GCController.stopWirelessControllerDiscovery()
    }

    private func tick() {
        guard let webView else { return }
        guard let controller = GCController.controllers().first,
              let pad = controller.extendedGamepad else {
            if wasConnected {
                wasConnected = false
                webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('cartridge-pad',{detail:{t:'pad',connected:false}}));", completionHandler: nil)
            }
            return
        }
        wasConnected = true
        let buttons: [Bool] = [
            pad.buttonA.isPressed,
            pad.buttonB.isPressed,
            pad.buttonX.isPressed,
            pad.buttonY.isPressed,
            pad.leftShoulder.isPressed,
            pad.rightShoulder.isPressed,
            pad.leftTrigger.value > 0.25,
            pad.rightTrigger.value > 0.25,
            pad.buttonOptions?.isPressed ?? false,
            pad.buttonMenu.isPressed,
            pad.leftThumbstickButton?.isPressed ?? false,
            pad.rightThumbstickButton?.isPressed ?? false,
            pad.dpad.up.isPressed,
            pad.dpad.down.isPressed,
            pad.dpad.left.isPressed,
            pad.dpad.right.isPressed,
        ]
        let axes: [Double] = [
            Double(pad.leftThumbstick.xAxis.value),
            Double(-pad.leftThumbstick.yAxis.value),
            Double(pad.rightThumbstick.xAxis.value),
            Double(-pad.rightThumbstick.yAxis.value),
        ]
        let btnJS = buttons.map { $0 ? "true" : "false" }.joined(separator: ",")
        let axisJS = axes.map { String(format: "%.3f", $0) }.joined(separator: ",")
        let script = "window.dispatchEvent(new CustomEvent('cartridge-pad',{detail:{t:'pad',connected:true,buttons:[\(btnJS)],axes:[\(axisJS)]}}));"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
}
#endif
