import Carbon.HIToolbox
import Foundation
import ThingsRemindersCore

@MainActor
final class GlobalHotKeyManager {
    private static let hotKeySignature: OSType = 0x54525145 // "TRQE"
    private static let quickEntryHotKeyID: UInt32 = 1

    private var handlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private let onTrigger: @MainActor () -> Void
    private(set) var currentHotkey: GlobalQuickEntryHotkey = .disabled

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
    }

    @discardableResult
    func register(_ hotkey: GlobalQuickEntryHotkey) -> Bool {
        if let existing = hotKeyRef {
            UnregisterEventHotKey(existing)
            hotKeyRef = nil
        }

        guard hotkey.isEnabled, let key = hotkey.key else {
            currentHotkey = .disabled
            return true
        }

        if handlerRef == nil {
            var spec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            let installStatus = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, userData -> OSStatus in
                    guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                    var hotKeyID = EventHotKeyID()
                    let err = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hotKeyID
                    )
                    guard err == noErr,
                          hotKeyID.signature == GlobalHotKeyManager.hotKeySignature,
                          hotKeyID.id == GlobalHotKeyManager.quickEntryHotKeyID else {
                        return OSStatus(eventNotHandledErr)
                    }
                    let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                    MainActor.assumeIsolated {
                        manager.onTrigger()
                    }
                    return noErr
                },
                1,
                &spec,
                selfPtr,
                &handlerRef
            )
            guard installStatus == noErr else {
                currentHotkey = .disabled
                return false
            }
        }

        let keyCode: UInt32
        switch key {
        case .space:
            keyCode = UInt32(kVK_Space)
        }

        var carbonMods: UInt32 = 0
        if hotkey.modifiers.contains(.control) { carbonMods |= UInt32(controlKey) }
        if hotkey.modifiers.contains(.option) { carbonMods |= UInt32(optionKey) }
        if hotkey.modifiers.contains(.shift) { carbonMods |= UInt32(shiftKey) }
        if hotkey.modifiers.contains(.command) { carbonMods |= UInt32(cmdKey) }

        let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.quickEntryHotKeyID)
        let status = RegisterEventHotKey(
            keyCode,
            carbonMods,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr {
            currentHotkey = hotkey
            return true
        }
        hotKeyRef = nil
        currentHotkey = .disabled
        return false
    }

    func unregister() {
        if let existing = hotKeyRef {
            UnregisterEventHotKey(existing)
            hotKeyRef = nil
        }
        if let existingHandler = handlerRef {
            RemoveEventHandler(existingHandler)
            handlerRef = nil
        }
        currentHotkey = .disabled
    }
}
