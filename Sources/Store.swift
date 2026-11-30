// Store.swift: what the box can find, how it ranks what he typed, and what it remembers.
//
// Marko, 4.11.2026: "It is basically filtering the names of each application, same as macOS is doing when I press
// Control and Space ... But we will make it better than macOS. I will already have history of started apps, which are
// only icons of them ... the last run application comes to the beginning of the list."
//
// It holds no list of apps of its own: the Mac's application folders are read (two levels deep, so the apps inside a
// vendor's folder count too). What it keeps is his: the apps he opened from here, newest first, how often, and the
// words he searched with. All of it in ~/Library/Application Support/Launcher (Mantra)/state.json.

import AppKit
import Carbon.HIToolbox

let SUPPORT = NSHomeDirectory() + "/Library/Application Support/Launcher (Mantra)"
// LAUNCHER_STATE: another state file, for a --shot of a made-up history (tests never touch his)
let STATE_FILE = ProcessInfo.processInfo.environment["LAUNCHER_STATE"] ?? (SUPPORT + "/state.json")

struct Saved: Codable {
    var keyCode: UInt32 = 114                 // Insert on the G815 (Help to the Mac), Marko 4.11.2026
    var mods: UInt32 = 0
    var keyLabel: String = "Insert"
    var altSpace: Bool = true                 // the old ⌥Space as a second way in, while he wants it
    var apps: [String] = []                   // paths, the last opened first
    var counts: [String: Int] = [:]
    var searches: [String] = []               // the words he searched with, the last first
    var freedSystemKeys: [Int] = []           // the system shortcuts this app switched off (given back by OFF)
    var size: [Double]? = nil                 // the box's width and height, as he left them
}

struct AppItem: Identifiable, Equatable {
    let path: String
    let name: String
    let lower: String
    let words: [String]
    let initials: String
    var id: String { path }

    init(path: String) {
        self.path = path
        // Marko 4.11.2026: "ignore "mantra" in parentheses ... when I type "mantra," I see all the applications":
        // the "(Mantra)" of his apps is neither shown nor searched; "mantra" finds only names that really say it
        let full = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        name = full.replacingOccurrences(of: #"\s*\((?i:mantra)\)"#, with: "", options: .regularExpression)
        lower = name.lowercased()
        words = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        initials = String(words.compactMap { $0.first })
    }
}

enum Rank {
    /// 0 = no match. A whole name beats its start, a start beats the start of a word inside, that beats the initials,
    /// that beats a piece of the middle, and scattered letters in order come last ("ch": Chrome before Sketch).
    static func score(_ a: AppItem, _ q: String) -> Int {
        if q.isEmpty { return 1 }
        if a.lower == q { return 1000 }
        if a.lower.hasPrefix(q) { return max(800, 900 - (a.lower.count - q.count)) }
        let tokens = q.split(separator: " ").map(String.init)
        if tokens.count > 1 {
            // "da re": every word he typed starts a word of the name
            if tokens.allSatisfy({ t in a.words.contains { $0.hasPrefix(t) } }) { return 720 }
        }
        if a.words.contains(where: { $0.hasPrefix(q) }) { return 700 }
        if q.count >= 2 && a.initials.hasPrefix(q) { return 600 }
        if a.lower.contains(q) { return 500 }
        // scattered letters, in order, the first one starting a word ("dav" is not NDI Scan Converter); fewer gaps first
        guard q.count >= 2, let q0 = q.first, a.words.contains(where: { $0.first == q0 }) else { return 0 }
        var gaps = 0, i = a.lower.startIndex, last: String.Index? = nil
        for ch in q where ch != " " {
            guard let f = a.lower[i...].firstIndex(of: ch) else { return 0 }
            if let l = last, a.lower.index(after: l) != f { gaps += 1 }
            last = f; i = a.lower.index(after: f)
        }
        return max(100, 300 - gaps * 25)
    }
}

final class Store: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { recompute(); selection = 0 } } }
    @Published var results: [AppItem] = []
    @Published var selection = 0
    @Published var settings = false
    @Published var recording = false
    @Published var note = ""                  // one line in the settings: what just happened
    @Published var saved = Saved()
    var columns = 6
    var all: [AppItem] = []
    var mine = Set<String>()                  // the star's apps, read at every index
    var indexedAt = Date.distantPast
    var readOnly = false                      // --shot: nothing written
    var onLaunch: () -> Void = {}
    var onKeyChanged: () -> Void = {}
    var onRecord: (Bool) -> Void = { _ in }
    weak var field: NSTextField?
    private var icons: [String: NSImage] = [:]

    init() {
        if let d = FileManager.default.contents(atPath: STATE_FILE), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            saved = s
        }
        reindex()
    }

    func save() {
        guard !readOnly else { return }
        try? FileManager.default.createDirectory(atPath: SUPPORT, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? e.encode(saved) { try? d.write(to: URL(fileURLWithPath: STATE_FILE), options: .atomic) }
    }

    // MARK: the Mac's applications

    static let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                          "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]

    func reindex() {
        var seen = Set<String>(), out: [AppItem] = []
        let fm = FileManager.default
        func take(_ p: String) {
            let n = (p as NSString).lastPathComponent.lowercased()
            if seen.contains(n) { return }
            // a helper named like a bundle id (net.downloadhelper.coapp) is not an app he opens
            let base = (n as NSString).deletingPathExtension
            if !base.contains(" ") && base.filter({ $0 == "." }).count >= 2 { return }        // /Applications wins over a copy elsewhere
            seen.insert(n); out.append(AppItem(path: p))
        }
        for f in Store.folders {
            guard let names = try? fm.contentsOfDirectory(atPath: f) else { continue }
            for n in names.sorted() {
                let p = f + "/" + n
                if n.hasSuffix(".app") { take(p); continue }
                // one level into a vendor's folder (Adobe, Blackmagic, Native Instruments...)
                var dir: ObjCBool = false
                if !n.hasPrefix("."), fm.fileExists(atPath: p, isDirectory: &dir), dir.boolValue,
                   let inner = try? fm.contentsOfDirectory(atPath: p) {
                    for m in inner.sorted() where m.hasSuffix(".app") { take(p + "/" + m) }
                }
            }
        }
        take("/System/Library/CoreServices/Finder.app")
        all = out
        mine = Set(starApps().map { $0.path })
        indexedAt = Date()
        recompute()
    }

    /// empty: his history, the last opened first; typed: every match, ranked, the apps he uses lifted
    func recompute() {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty {
            let fm = FileManager.default
            var h = saved.apps.filter { fm.fileExists(atPath: $0) }.map { AppItem(path: $0) }
            if h.isEmpty { h = starApps() }   // nothing opened yet: the star's own apps to start with
            results = h
            return
        }
        let recent = Dictionary(uniqueKeysWithValues: saved.apps.enumerated().map { ($1, $0) })
        results = all.compactMap { a -> (AppItem, Int)? in
            let s = Rank.score(a, q)
            guard s > 0 else { return nil }
            var boost = min(40, 4 * (saved.counts[a.path] ?? 0))
            if mine.contains(a.path) { boost += 150 }   // "My Swift application is going there": his apps before the Mac's
            if let i = recent[a.path] { boost += max(0, 80 - 4 * i) }
            return (a, s + boost)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.lower < $1.0.lower }
        .prefix(60).map { $0.0 }
    }

    func starApps() -> [AppItem] {
        guard let d = FileManager.default.contents(atPath: NSHomeDirectory() + "/.config/star-rows.json"),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let rows = j["rows"] as? [[String: Any]]
        else { return [] }
        return rows.compactMap { r in
            guard (r["kind"] as? String) == "app", let p = r["app"] as? String else { return nil }
            let full = NSString(string: p).expandingTildeInPath
            return FileManager.default.fileExists(atPath: full) ? AppItem(path: full) : nil
        }
    }

    func icon(_ path: String) -> NSImage {
        if let i = icons[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path); i.size = NSSize(width: 128, height: 128)
        icons[path] = i
        return i
    }

    // MARK: moving and opening

    func move(_ d: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(0, selection + d), results.count - 1)
    }

    func open(_ a: AppItem? = nil) {
        guard let a = a ?? (results.indices.contains(selection) ? results[selection] : nil) else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: a.path), configuration: c) { _, err in
            if let err { NSLog("launcher: %@ did not open: %@", a.name, err.localizedDescription) }
        }
        // the app just opened moves to the front of the history; the words that found it to the front of theirs
        saved.apps.removeAll { $0 == a.path }; saved.apps.insert(a.path, at: 0)
        if saved.apps.count > 48 { saved.apps.removeLast(saved.apps.count - 48) }
        saved.counts[a.path, default: 0] += 1
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            saved.searches.removeAll { $0.lowercased() == q.lowercased() }
            saved.searches.insert(q, at: 0)
            if saved.searches.count > 12 { saved.searches.removeLast(saved.searches.count - 12) }
        }
        save()
        onLaunch()
    }

    func forget(search s: String) { saved.searches.removeAll { $0 == s }; save() }
    func clearApps() { saved.apps = []; saved.counts = [:]; save(); recompute(); note = "app history cleared" }
    func clearSearches() { saved.searches = []; save(); note = "search history cleared" }

    // MARK: the shortcut

    /// a key from the recorder; nil = taken, the reason is in `note`
    func record(_ e: NSEvent) {
        let code = UInt32(e.keyCode), mods = KeyNames.carbonMods(e.modifierFlags)
        if code == 53 && mods == 0 { recording = false; onRecord(false); note = "kept \(saved.keyLabel)"; return }
        // Marko 4.11.2026: "let the application register all the keys in the keyboard on my G815": every key that types
        // no character is taken alone (Insert, Home, Print Screen, Pause, F keys...); a key macOS itself holds is not
        if let held = SystemKeys.holdingAny(code, mods) {
            note = "macOS has \(KeyNames.label(code, mods)) for “\(held)” (System Settings → Keyboard → Shortcuts): choose another"; return
        }
        let plain = mods == 0 && !KeyNames.fKeys.contains(code) && KeyNames.names[code] == nil
        if plain || (mods == UInt32(shiftKey) && !KeyNames.fKeys.contains(code)) {
            note = "a letter alone would stop your typing: add ⌘, ⌥ or ⌃"; return
        }
        setKey(code, mods, KeyNames.label(code, mods, chars: e.charactersIgnoringModifiers))
        recording = false; onRecord(false)
    }

    func setKey(_ code: UInt32, _ mods: UInt32, _ label: String) {
        saved.keyCode = code; saved.mods = mods; saved.keyLabel = label
        save()
        onKeyChanged()
    }
}
