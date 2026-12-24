import AppKit
import SwiftUI

/// Hears keys anywhere in the window, so nothing has to be clicked first. Text fields and sheets keep
/// their keys to themselves.
struct KeyListener: NSViewRepresentable {
    /// Says whether it had a use for the key.
    let hear: (NSEvent) -> Bool

    final class Ear: NSView {
        var hear: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                      !(window.firstResponder is NSText), self.hear?(event) == true else { return event }
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Ear { Ear() }
    func updateNSView(_ ear: Ear, context: Context) { ear.hear = hear }
}
