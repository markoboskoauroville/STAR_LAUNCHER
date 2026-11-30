// Hotkey.swift: the keys that bring the box up, anywhere on the Mac.
//
// Carbon's RegisterEventHotKey and NOT an NSEvent global monitor, deliberately: a global monitor is a keylogger as far
// as macOS is concerned and needs Accessibility. RegisterEventHotKey asks for nothing, because the system does the
// matching and only tells us when OUR key is pressed. An app that needs no permission is an app that still works in a
// year.
//
// v4 (4.11.2026): more than one key (the chosen one, and ⌥Space beside it while he wants it), and a name for every
// key code, so the gear can show what was recorded.

import AppKit
import Carbon.HIToolbox

final class Hotkeys {
    static let shared = Hotkeys()
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?
    static let signature: OSType = 0x53544152   // 'STAR'

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            if id.signature == Hotkeys.signature, let a = Hotkeys.shared.actions[id.id] { DispatchQueue.main.async { a() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    /// true when the system accepted it; false when another app already owns the combination
    @discardableResult
    func register(_ slot: UInt32, keyCode: UInt32, mods: UInt32, _ action: @escaping () -> Void) -> Bool {
        unregister(slot)
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(keyCode, mods, EventHotKeyID(signature: Hotkeys.signature, id: slot),
                                     GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else { NSLog("launcher: key %u/%u refused (%d)", keyCode, mods, st); return false }
        refs[slot] = ref; actions[slot] = action
        return true
    }
    func unregister(_ slot: UInt32) {
        if let r = refs.removeValue(forKey: slot) { UnregisterEventHotKey(r) }
        actions[slot] = nil
    }
    func unregisterAll() { for s in Array(refs.keys) { unregister(s) } }
}

enum KeyNames {
    // The G815's three keys above the arrows arrive on a Mac as F13, F14 and F15 (Apple's HID table: Print Screen
    // 0x46 -> F13, Scroll Lock 0x47 -> F14, Pause 0x48 -> F15); Insert arrives as Apple's Help key, 114. Since 4.11.2026
    // his screenshot is on F12 (macOS settings, symbolic hot keys 30/31), so F13 is free: no key is refused by name any
    // more, only a key a system shortcut holds (Store.record asks SystemKeys).
    static let names: [UInt32: String] = [
        113: "Pause", 107: "Scroll Lock", 105: "Print Screen", 114: "Insert",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 117: "Forward Delete", 115: "Home", 119: "End",
        116: "Page Up", 121: "Page Down", 123: "←", 124: "→", 125: "↓", 126: "↑", 53: "Esc",
    ]
    static let fKeys: Set<UInt32> = [113, 107, 105, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 106, 64, 79, 80, 90]

    static func modsText(_ m: UInt32) -> String {
        var s = ""
        if m & UInt32(controlKey) != 0 { s += "⌃" }
        if m & UInt32(optionKey) != 0 { s += "⌥" }
        if m & UInt32(shiftKey) != 0 { s += "⇧" }
        if m & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }
    static func label(_ code: UInt32, _ mods: UInt32, chars: String? = nil) -> String {
        let key = names[code] ?? (chars?.uppercased()).flatMap { $0.isEmpty ? nil : $0 } ?? "key \(code)"
        return modsText(mods) + key
    }
    /// what macOS calls it, said beside the G815's name: Pause is F15 to the Mac
    static func macName(_ code: UInt32) -> String? {
        switch code { case 113: return "F15"; case 107: return "F14"; case 105: return "F13"; case 114: return "Help"; default: return nil }
    }
    static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }
    /// the same modifiers as Cocoa's flag bits, which is how com.apple.symbolichotkeys writes them
    static func cocoaBits(_ m: UInt32) -> Int {
        var b = 0
        if m & UInt32(shiftKey) != 0 { b |= 0x20000 }
        if m & UInt32(controlKey) != 0 { b |= 0x40000 }
        if m & UInt32(optionKey) != 0 { b |= 0x80000 }
        if m & UInt32(cmdKey) != 0 { b |= 0x100000 }
        return b
    }
}

// SystemKeys: a key macOS itself holds is never seen by RegisterEventHotKey. MEASURED 4.11.2026: with Carbon holding
// F15 (no modifiers) a posted F15 never arrived, F16 did. com.apple.symbolichotkeys entry 54, "Increase display
// brightness", is enabled on F15 (fn flag 0x800000, which every F key carries), and macOS answers it first. So the
// launcher switches off exactly the system shortcut that sits on its own key (54 for Pause) and remembers which ones,
// gives them back when the key changes, and OFF gives them back too (MANTRA_MANIFEST swift-apps.md: OFF cleans every
// trace).
enum SystemKeys {
    static let domain = "com.apple.symbolichotkeys" as CFString
    static let key = "AppleSymbolicHotKeys" as CFString

    static func table() -> [String: Any] {
        (CFPreferencesCopyAppValue(key, domain) as? [String: Any]) ?? [:]
    }
    /// the enabled system shortcuts on exactly this key and these modifiers
    static func holding(_ code: UInt32, _ mods: UInt32) -> [Int] {
        let want = KeyNames.cocoaBits(mods)
        var out: [Int] = []
        for (id, v) in table() {
            guard let d = v as? [String: Any], let val = d["value"] as? [String: Any],
                  let p = val["parameters"] as? [Int], p.count >= 3 else { continue }
            let on = (d["enabled"] as? Bool) ?? ((d["enabled"] as? Int) == 1)
            if on && p[1] == Int(code) && (p[2] & ~0x800000 & ~0x200000) == want, let n = Int(id) { out.append(n) }
        }
        return out.sorted()
    }
    /// a macOS shortcut that is not a brightness key (those the launcher switches off itself) on this key: its name
    static func holdingAny(_ code: UInt32, _ mods: UInt32) -> String? {
        let ids = holding(code, mods).filter { !(53...56).contains($0) }
        guard let id = ids.first else { return nil }
        switch id {
        case 28: return "screenshot to a file"; case 29: return "screenshot to the clipboard"
        case 30: return "screenshot of a selection to a file"; case 31: return "screenshot of a selection to the clipboard"
        case 184: return "screenshot and recording options"
        default: return "system shortcut \(id)"
        }
    }
    static func setEnabled(_ ids: [Int], _ on: Bool) {
        guard !ids.isEmpty else { return }
        var t = table()
        for id in ids {
            guard var d = t[String(id)] as? [String: Any] else { continue }
            d["enabled"] = on
            t[String(id)] = d
        }
        CFPreferencesSetAppValue(key, t as CFDictionary, domain)
        CFPreferencesAppSynchronize(domain)
        // the system reads the table again only when told to
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
        p.arguments = ["-u"]
        try? p.run(); p.waitUntilExit()
        NSLog("launcher: system shortcuts %@ %@", ids.map(String.init).joined(separator: ","), on ? "given back" : "switched off")
    }
    static func name(_ id: Int) -> String {
        switch id {
        case 53: return "decrease display brightness"
        case 54: return "increase display brightness"
        case 55: return "decrease display brightness (⌥)"
        case 56: return "increase display brightness (⌥)"
        default: return "system shortcut \(id)"
        }
    }
}

// BetterDisplay (a display app on this Mac) has "Allow using F14/F15 as alternative brightness keys" and, while it is on,
// its own event tap swallows F14 and F15 before any hot key sees them. MEASURED 4.11.2026: a listen tap appended at the
// tail of the chain saw F15's key-up and never its key-down; F16 passed. The launcher only reads that setting and says
// so; the tick is Marko's (BetterDisplay → Settings → Keyboard).
enum BetterDisplay {
    static func holds(_ code: UInt32, _ mods: UInt32) -> Bool {
        guard (code == 113 || code == 107) && mods == 0,
              !NSRunningApplication.runningApplications(withBundleIdentifier: "pro.betterdisplay.BetterDisplay").isEmpty
        else { return false }
        let v = CFPreferencesCopyAppValue("alternativeMediaKeys" as CFString, "pro.betterdisplay.BetterDisplay" as CFString)
        return (v as? Bool) ?? true      // not written = its default, which is on (measured: F15 swallowed)
    }
}
