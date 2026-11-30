// Launcher (Mantra): one key, a search box in the middle of the screen, his apps as icons.
//
// Marko, 4.11.2026: "Please build a launcher for Star application. When I open Star, there will be a launcher as the
// first option, but I want to have a shortcut to trigger the launcher ... my default shortcut will be Pose on my G815."
//
// History of the folder (STAR_LAUNCHER): v1-v3 (21.9-19.10.2026) were "Star Menu", a list of Mac apps and the Lua
// star's rows behind alt+space. v4 is the makeover: Pause opens it, the apps are icons, the last opened first, the
// words he searched with under the field, a gear and ⌘, for the settings. The bundle id stays com.mantra.starlauncher,
// so its LaunchAgent and its place in the star keep working.
//
//   Launcher                   the app (started at login by ~/Library/LaunchAgents/com.mantra.starmenu.plist, --login)
//   Launcher --login           start without showing the box
//   Launcher --shot <png> [query] [--settings] [--select N] [--width W]
//                              the box drawn off screen into a picture; reads his history, writes nothing
//
// Asked from outside without a key (tests, the star): distributed notifications
//   com.mantra.starlauncher.show      object "builtin" = on the MacBook's own screen
//   com.mantra.starlauncher.hide
//   com.mantra.starlauncher.query     object = the text to type (a test)
//   com.mantra.starlauncher.settings
//   com.mantra.starlauncher.quit      a build quits the running copy this way (it has no window to press)

import AppKit
import SwiftUI

let VERSION = 6
let APP_NAME = "Launcher (Mantra)"
let BUNDLE_ID = "com.mantra.starlauncher"
let args = CommandLine.arguments

func arg(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        let box = Box.shared
        box.applyKeys()
        let dnc = DistributedNotificationCenter.default()
        func on(_ name: String, _ f: @escaping (Notification) -> Void) {
            dnc.addObserver(forName: .init("\(BUNDLE_ID).\(name)"), object: nil, queue: .main, using: f)
        }
        on("show") { n in box.show(screenHint: n.object as? String) }
        on("hide") { _ in box.hide() }
        on("query") { n in
            box.store.query = n.object as? String ?? ""
            box.store.field?.stringValue = box.store.query
        }
        on("settings") { _ in if box.isVisible { box.toggleSettings() } }
        on("quit") { _ in NSLog("launcher: quit asked (a new build)"); NSApp.terminate(nil) }
        if !args.contains("--login") { box.show() }
        Updater.checkAtStart()          // asks to update at start (kit mac-updater)
    }
    func applicationWillTerminate(_ n: Notification) { Box.announce(false) }
    // closing the box is not OFF (19.10.2026): only OFF quits
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    // the Dock icon and the star's row: a second open shows the box
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !Box.shared.isVisible { Box.shared.show() }
        return false
    }
}

// --shot: the box as it would look, into a picture, without a window on any screen and without writing anything
if let out = arg("--shot") {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let box = Box.shared
    box.store.readOnly = true
    box.shooting = true
    let rest = args.drop { $0 != out }.dropFirst()
    if let q = rest.first, !q.hasPrefix("--") { box.store.query = q }
    if args.contains("--settings") { box.store.settings = true }
    if let s = arg("--select"), let i = Int(s) { box.store.selection = i }
    let w = CGFloat(Double(arg("--width") ?? "") ?? 780), h = CGFloat(Double(arg("--height") ?? "") ?? 500)
    let p = box.panel
    p.setFrame(NSRect(x: -30000, y: -30000, width: w, height: h), display: false)
    p.alphaValue = 0.0
    p.orderFrontRegardless()
    box.store.field?.stringValue = box.store.query
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    let v = p.contentView!
    v.layoutSubtreeIfNeeded()
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(1) }
    v.cacheDisplay(in: v.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
    print("shot: \(out) (\(Int(w))x\(Int(h)), \(box.store.results.count) apps, query \"\(box.store.query)\")")
    exit(0)
}

// A second launch is not a second app: it is him asking for the box
let already = NSRunningApplication.runningApplications(withBundleIdentifier: BUNDLE_ID).filter { $0 != NSRunningApplication.current }
if !already.isEmpty {
    if !args.contains("--login") {
        DistributedNotificationCenter.default().postNotificationName(.init("\(BUNDLE_ID).show"), object: nil, deliverImmediately: true)
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
// in the Dock, at his word (21.9.2026); clicking the icon opens the box
app.setActivationPolicy(.regular)
app.run()
