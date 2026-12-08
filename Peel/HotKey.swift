import Carbon.HIToolbox

/// A system-wide keyboard shortcut, using the long-standing Carbon hot key API.
/// It needs no special permission from the user.
@MainActor
final class HotKey {
    static let keyT = UInt32(kVK_ANSI_T)
    /// ⌃⌥⌘, the same modifiers as DripDrip's ⌃⌥⌘C, so the apps share one pattern.
    static let controlOptionCommand = UInt32(controlKey | optionKey | cmdKey)

    private static var handlers: [UInt32: @MainActor () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var isHandlerInstalled = false

    private var reference: EventHotKeyRef?
    /// False when another app already uses this shortcut.
    private(set) var isRegistered = false

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping @MainActor () -> Void) {
        let id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.handlers[id] = action
        HotKey.installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: OSType(0x5045_454C), id: id) // "PEEL"
        isRegistered = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &reference) == noErr
    }

    private static func installHandlerIfNeeded() {
        guard !isHandlerInstalled else { return }
        isHandlerInstalled = true

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            let id = hotKeyID.id
            Task { @MainActor in HotKey.handlers[id]?() }
            return noErr
        }, 1, &eventType, nil, nil)
    }
}
