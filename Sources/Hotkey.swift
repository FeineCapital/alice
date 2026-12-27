import AppKit
import Carbon.HIToolbox

/// System hotkeys through Carbon. No permission needed and no cost while idle.
@MainActor
final class Hotkeys {
    enum ID: UInt32 { case summon = 1, type = 2, esc = 3 }
    private var refs: [ID: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private static weak var shared: Hotkeys?

    init() {
        Hotkeys.shared = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var id = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = id.id
            MainActor.assumeIsolated { Hotkeys.shared?.actions[n]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    @discardableResult
    func set(_ id: ID, key: Int, mods: Int, _ action: @escaping () -> Void) -> Bool {
        clear(id)
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(UInt32(key), UInt32(mods), EventHotKeyID(signature: 0x4A525653, id: id.rawValue),
                                     GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else { return false }
        refs[id] = ref; actions[id.rawValue] = action
        return true
    }

    func clear(_ id: ID) {
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
        actions[id.rawValue] = nil
    }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> Int {
        (f.contains(.command) ? cmdKey : 0) | (f.contains(.option) ? optionKey : 0)
            | (f.contains(.control) ? controlKey : 0) | (f.contains(.shift) ? shiftKey : 0)
    }
}
