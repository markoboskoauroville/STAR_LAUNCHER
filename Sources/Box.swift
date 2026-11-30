// Box.swift: the panel that holds the box, where it opens, and the keys that are not typing.
//
// Marko, 4.11.2026: "When I hit Pose, in the middle of both screens, I get that search box". He has two screens (the
// MacBook Pro and the BenQ); "the middle of both" is read as THE MIDDLE OF THE SCREEN THE MOUSE IS ON, where his eyes
// already are (one box straddling the gap between two screens would be split by the bezel).
//
// A borderless, non-activating, resizable panel: the app underneath keeps its place in ⌘Tab, every edge drags, and
// `canBecomeKey` is overridden, without which not one letter reaches the field (LESSONS). Clicking anywhere else puts
// the box away, as Spotlight does. Its size is remembered, its place is always the middle.

import AppKit
import SwiftUI
import Carbon.HIToolbox

final class BoxPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.type == .keyDown, e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == .command {
            switch e.charactersIgnoringModifiers {
            // ⌘, opens the settings in every one of his apps
            case ",": Box.shared.toggleSettings(); return true
            case "w": Box.shared.hide(); return true
            // a hand-made app has no Edit menu, so ⌘V would not paste: sent to the field by hand
            case "v": return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
            case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
            case "x": return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
            case "a": return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
            default: break
            }
        }
        return super.performKeyEquivalent(with: e)
    }

    // while the shortcut is being recorded, the next key is the shortcut, not a letter for the field
    override func sendEvent(_ e: NSEvent) {
        if Box.shared.store.recording && e.type == .keyDown { Box.shared.store.record(e); return }
        if e.type == .keyDown && Box.shared.store.settings && e.keyCode == 53 { Box.shared.toggleSettings(); return }
        super.sendEvent(e)
    }
}

final class Box: NSObject, NSWindowDelegate {
    static let shared = Box()
    let store = Store()
    lazy var panel: BoxPanel = {
        let p = BoxPanel(contentRect: NSRect(x: 0, y: 0, width: 780, height: 500),
                         styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        p.level = .floating
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.backgroundColor = NSColor(srgbRed: 0x0B/255, green: 0x0D/255, blue: 0x10/255, alpha: 1)
        p.hasShadow = true
        p.minSize = NSSize(width: 520, height: 340)
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.title = "Launcher (Mantra)"
        p.setAccessibilityTitle("Launcher (Mantra)")
        let host = NSHostingView(rootView: BoxView(store: store))
        host.sizingOptions = []        // the box keeps the size it is given; SwiftUI would grow it to the whole grid
        p.contentView = host
        p.contentView?.wantsLayer = true
        p.contentView?.layer?.cornerRadius = 12
        p.contentView?.layer?.masksToBounds = true
        p.delegate = self
        return p
    }()

    override init() {
        super.init()
        store.onLaunch = { [weak self] in self?.hide() }
        store.onKeyChanged = { [weak self] in self?.applyKeys() }
        store.onRecord = { [weak self] on in if !on { self?.applyKeys() } }
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: the keys

    /// the chosen key (slot 1) and ⌥Space (slot 2); a system shortcut on the chosen key is switched off first
    func applyKeys() {
        let s = store.saved
        // give back what was taken for an older key, take what holds the new one
        let holding = SystemKeys.holding(s.keyCode, s.mods)
        let giveBack = s.freedSystemKeys.filter { !holding.contains($0) && !SystemKeys.holdingIDs(s.keyCode, s.mods).contains($0) }
        if !giveBack.isEmpty { SystemKeys.setEnabled(giveBack, true); store.saved.freedSystemKeys.removeAll { giveBack.contains($0) } }
        if !holding.isEmpty {
            SystemKeys.setEnabled(holding, false)
            store.saved.freedSystemKeys = Array(Set(store.saved.freedSystemKeys + holding)).sorted()
        }
        store.save()
        let ok = Hotkeys.shared.register(1, keyCode: s.keyCode, mods: s.mods) { [weak self] in self?.toggle() }
        if s.altSpace {
            Hotkeys.shared.register(2, keyCode: UInt32(kVK_Space), mods: UInt32(optionKey)) { [weak self] in self?.toggle() }
        } else {
            Hotkeys.shared.unregister(2)
        }
        store.note = ok ? (store.note.hasPrefix("taken") ? "" : store.note) : "taken: another app holds \(s.keyLabel); choose another"
        NSLog("launcher: key %@ (%u/%u) %@, alt+space %@", s.keyLabel, s.keyCode, s.mods, ok ? "registered" : "REFUSED", s.altSpace ? "on" : "off")
    }

    func startRecording() {
        Hotkeys.shared.unregisterAll()         // or the old key would open and close the box instead of being recorded
        store.note = ""
        store.recording = true
    }
    func usePause() {
        store.recording = false
        store.note = "Insert opens the launcher"
        store.setKey(114, 0, "Insert")
    }
    func setAltSpace(_ on: Bool) { store.saved.altSpace = on; store.save(); applyKeys() }

    // MARK: showing and hiding

    func toggle() { panel.isVisible ? hide() : show() }

    func show(screenHint: String? = nil) {
        if Date().timeIntervalSince(store.indexedAt) > 30 { store.reindex() }
        store.query = ""
        store.recompute()
        store.selection = 0
        store.settings = false
        store.note = ""
        place(screenHint)
        panel.orderFrontRegardless()
        panel.makeKey()
        if let f = store.field { panel.makeFirstResponder(f) }
        NSLog("launcher: shown on %@", panel.screen?.localizedName ?? "?")
        Box.announce(true)
    }

    /// the screen with the mouse (a test may name "builtin": tests never use the BenQ)
    func place(_ hint: String?) {
        let mouse = NSEvent.mouseLocation
        var screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        if hint == "builtin", let b = NSScreen.screens.first(where: { $0.localizedName.lowercased().contains("built-in") }) { screen = b }
        let v = screen.visibleFrame
        var w: CGFloat = 780, h: CGFloat = 500
        if let s = store.saved.size, s.count == 2 { w = CGFloat(s[0]); h = CGFloat(s[1]) }
        w = min(max(w, panel.minSize.width), v.width - 40); h = min(max(h, panel.minSize.height), v.height - 40)
        // the middle, a little above it, where the eye goes first
        panel.setFrame(NSRect(x: v.midX - w / 2, y: v.midY - h / 2 + v.height * 0.06, width: w, height: h).integral, display: true)
    }

    func hide() {
        if store.recording { store.recording = false; applyKeys() }
        panel.orderOut(nil)
        Box.announce(false)
    }

    /// The box has the keyboard while Live (or any app) stays the front app: other apps that filter keys (Ableton Live Assistant's command
    /// keys) are told, exactly, so they let every letter through. `com.mantra.launcher.box`, userInfo open true / false and pid.
    static func announce(_ open: Bool) {
        DistributedNotificationCenter.default().postNotificationName(.init("com.mantra.launcher.box"), object: nil,
            userInfo: ["open": open, "pid": Int(ProcessInfo.processInfo.processIdentifier)], deliverImmediately: true)
    }

    func escape() {
        if store.settings { toggleSettings(); return }
        hide()
    }

    func toggleSettings() {
        if store.recording { store.recording = false; applyKeys() }
        store.settings.toggle()
        store.note = ""
        if !store.settings, let f = store.field { panel.makeFirstResponder(f) }
    }

    /// OFF: everything this app changed outside itself is given back, then it quits (swift-apps.md)
    func off() {
        DispatchQueue.main.async {
            SystemKeys.setEnabled(self.store.saved.freedSystemKeys, true)
            self.store.saved.freedSystemKeys = []
            self.store.save()
            NSApp.terminate(nil)
        }
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ n: Notification) {
        if !store.recording && !shooting { hide() }
    }
    func windowDidEndLiveResize(_ n: Notification) {
        store.saved.size = [Double(panel.frame.width), Double(panel.frame.height)]
        store.save()
    }
    var shooting = false
}

extension SystemKeys {
    /// every system shortcut on this key, enabled or not (to know which of ours still belong to it)
    static func holdingIDs(_ code: UInt32, _ mods: UInt32) -> [Int] {
        let want = KeyNames.cocoaBits(mods)
        return table().compactMap { id, v in
            guard let d = v as? [String: Any], let val = d["value"] as? [String: Any],
                  let p = val["parameters"] as? [Int], p.count >= 3,
                  p[1] == Int(code), (p[2] & ~0x800000 & ~0x200000) == want else { return nil }
            return Int(id)
        }
    }
}
