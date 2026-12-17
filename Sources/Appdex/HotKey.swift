import AppdexCore
import Carbon.HIToolbox

/// System-wide hotkey via Carbon's RegisterEventHotKey. Unlike an NSEvent
/// global monitor this needs no Accessibility permission.
final class HotKey {
    private static let signature = OSType(0x4150_4458) // "APDX"
    private static var nextID: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let hotKeyID: EventHotKeyID
    private let action: () -> Void

    /// Returns nil if the handler can't be installed or the combination can't
    /// be registered (e.g. another app already owns it).
    init?(combo: HotKeyCombo, action: @escaping () -> Void) {
        self.action = action
        hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.nextID)
        Self.nextID += 1

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                // Every handler on the application target sees every hotkey
                // press; only react to our own registration.
                var pressed = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                guard status == noErr,
                      pressed.signature == hotKey.hotKeyID.signature,
                      pressed.id == hotKey.hotKeyID.id
                else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async { hotKey.action() }
                return noErr
            },
            1, &eventType, selfPtr, &handlerRef
        )
        guard installStatus == noErr else { return nil }

        // On failure, `deinit` still runs (all stored properties are set) and
        // removes the handler, so it must not be removed here as well.
        let registerStatus = RegisterEventHotKey(
            combo.keyCode, combo.modifiers.carbonFlags, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
