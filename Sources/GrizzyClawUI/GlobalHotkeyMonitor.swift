import AppKit
import Carbon.HIToolbox

/// Four-character signature ('GZKY') used to identify our hot key.
private let grizzyQuickPromptHotKeySignature: OSType = 0x475A_4B59

/// Registers the system-wide Ctrl+Shift+Space shortcut that toggles the quick prompt panel.
///
/// Uses Carbon's `RegisterEventHotKey`, which works in the App Sandbox and needs no
/// Accessibility or Input Monitoring permission — unlike `NSEvent` global monitors, which
/// are silently ignored in a sandboxed App Store build.
/// Install once in `applicationWillFinishLaunching` via `GlobalHotkeyMonitor.shared.install()`.
@MainActor
public final class GlobalHotkeyMonitor {
    public static let shared = GlobalHotkeyMonitor()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private init() {}

    /// Registers the hot key. Safe to call more than once.
    public func install() {
        guard hotKeyRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr,
                      hotKeyID.signature == grizzyQuickPromptHotKeySignature
                else {
                    return OSStatus(eventNotHandledErr)
                }
                NotificationCenter.default.post(name: .grizzyToggleQuickPrompt, object: nil)
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        guard handlerStatus == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: grizzyQuickPromptHotKeySignature, id: 1)
        let registerStatus = RegisterEventHotKey(
            49, // kVK_ANSI_Space
            UInt32(controlKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if registerStatus != noErr {
            hotKeyRef = nil
            if let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
                self.eventHandlerRef = nil
            }
        }
    }

    /// Removes the hot key registration.
    public func uninstall() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
