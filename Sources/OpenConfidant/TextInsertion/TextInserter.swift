import AppKit
import CoreGraphics

/// Inserts transcribed text into whatever app is frontmost by putting the text
/// on the pasteboard and synthesizing ⌘V. This is universal (works in any text
/// field) and reuses the Accessibility permission the global shortcut needs.
enum TextInserter {
    /// Paste `text` into the frontmost app. When `restoreClipboard` is true the
    /// previous clipboard contents are put back shortly after. If `activating` is
    /// provided and not already frontmost, that app is brought forward first (so
    /// menu-bar-initiated dictation lands in the user's app, not OpenConfidant).
    static func paste(_ text: String, restoreClipboard: Bool, activating app: NSRunningApplication? = nil) {
        guard !text.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        let previous = restoreClipboard ? pasteboard.string(forType: .string) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let performPaste = {
            synthesizeCommandV()
            if restoreClipboard {
                // Let the target app read our text before we restore the clipboard.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    pasteboard.clearContents()
                    if let previous {
                        pasteboard.setString(previous, forType: .string)
                    }
                }
            }
        }

        if let app, !app.isActive {
            app.activate()
            // Give the app a moment to become key before we synthesize ⌘V.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: performPaste)
        } else {
            performPaste()
        }
    }

    private static func synthesizeCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKeyCode: CGKeyCode = 9 // 'v'

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
