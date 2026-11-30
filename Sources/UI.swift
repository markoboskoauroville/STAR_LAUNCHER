// UI.swift: the box. Marko, 4.11.2026: "it looks like a search term box with only icons below, and below every icon
// there is the name of the app. And next to the search field, there will be a gear icon where I can set up a shortcut".
//
//   ON OFF                 LAUNCHER                    v4  ✕      the house first row (swift-apps.md)
//   [ search field ......................................... ⚙ ]
//   dav · resolve · mail                                          the words he searched with, the last first
//   ──────────────────────────────────────────────────────────────
//   [icon] [icon] [icon] [icon] ...                                his apps, the last opened first; typed: the matches
//    name   name   name   name
//   ↩ open · arrows choose · esc close · ⌘, settings
//
// The colours are Swift Matrix's (the star's first app). Every control is a real Button, so Accessibility can press it
// (an identifier each: off, close, gear, search-N, app-N, record, pause, altspace, clear-apps, clear-searches,
// settings-close).

import SwiftUI
import AppKit

let INK = Color(red: 0x0B/255, green: 0x0D/255, blue: 0x10/255)
let SURFACE = Color(red: 0x14/255, green: 0x1A/255, blue: 0x21/255)
let SLATE = Color(red: 0x23/255, green: 0x30/255, blue: 0x3D/255)
let SAND = Color(red: 0xF2/255, green: 0xDD/255, blue: 0xB4/255)
let AMBER = Color(red: 0xF5/255, green: 0x9E/255, blue: 0x0B/255)
let GREEN = Color(red: 0x33/255, green: 0xD1/255, blue: 0x7A/255)
let GREY = Color(red: 0x7A/255, green: 0x80/255, blue: 0x87/255)
let ORANGE = Color(red: 0xFF/255, green: 0x9F/255, blue: 0x1C/255)
let RED = Color(red: 0xFF/255, green: 0x3B/255, blue: 0x30/255)
let NSSAND = NSColor(srgbRed: 0xF2/255, green: 0xDD/255, blue: 0xB4/255, alpha: 1)

// A word that is a button: its rest colour, orange under the mouse, red while pressed (swift-apps.md, 1.11.2026)
struct WordStyle: ButtonStyle {
    let rest: Color
    var size: CGFloat = 12
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .bold, design: .monospaced))
            .foregroundColor(configuration.isPressed ? RED : (hover ? ORANGE : rest))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

struct Bar: View { var body: some View { Text("|").font(.system(size: 12, design: .monospaced)).foregroundColor(GREY) } }
struct Hairline: View { var body: some View { Rectangle().fill(SLATE).frame(height: 1) } }

// MARK: the search field (AppKit's, so the arrows, Return and Esc are caught before the field moves its caret)

final class SearchField: NSTextField {
    override var acceptsFirstResponder: Bool { true }
}

struct Field: NSViewRepresentable {
    @ObservedObject var store: Store
    func makeCoordinator() -> Coordinator { Coordinator(store) }
    func makeNSView(context: Context) -> SearchField {
        let f = SearchField()
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 22, weight: .regular)
        f.textColor = NSSAND
        f.placeholderAttributedString = NSAttributedString(string: "Type an app's name",
            attributes: [.foregroundColor: NSColor(white: 0.45, alpha: 1), .font: NSFont.systemFont(ofSize: 22)])
        f.delegate = context.coordinator
        f.cell?.usesSingleLineMode = true
        f.cell?.lineBreakMode = .byTruncatingTail
        f.setAccessibilityIdentifier("search")
        f.setAccessibilityLabel("Search")
        store.field = f
        return f
    }
    func updateNSView(_ f: SearchField, context: Context) {
        if f.stringValue != store.query { f.stringValue = store.query }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let store: Store
        init(_ s: Store) { store = s }
        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { store.query = f.stringValue }
        }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.moveLeft(_:)): store.move(-1)
            case #selector(NSResponder.moveRight(_:)): store.move(1)
            case #selector(NSResponder.moveUp(_:)): store.move(-store.columns)
            case #selector(NSResponder.moveDown(_:)): store.move(store.columns)
            case #selector(NSResponder.insertNewline(_:)): store.open()
            case #selector(NSResponder.cancelOperation(_:)): Box.shared.escape()
            default: return false
            }
            return true
        }
    }
}

// MARK: a row of chips that wraps instead of cutting (never-cut-text)

struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > w { x = 0; y += line + spacing; line = 0 }
            x += z.width + spacing; line = max(line, z.height)
        }
        return CGSize(width: w, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > b.minX && x + z.width > b.maxX { x = b.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing; line = max(line, z.height)
        }
    }
}

struct Chip: View {
    let text: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 12, weight: .medium))
                .foregroundColor(hover ? INK : SAND.opacity(0.85))
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(hover ? ORANGE : SLATE))
                .contentShape(Capsule())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

// MARK: one icon of the grid

struct Cell: View {
    let item: AppItem
    let icon: NSImage
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 60, height: 60)
                Text(item.name).font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundColor(selected ? SAND : SAND.opacity(0.8))
                    .multilineTextAlignment(.center).lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
            .frame(width: CELL_W)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? SLATE : (hover ? SLATE.opacity(0.45) : .clear)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(hover ? ORANGE : (selected ? GREEN.opacity(0.7) : .clear), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help(item.path)
    }
}
let CELL_W: CGFloat = 104
let CELL_GAP: CGFloat = 8
let MARGIN: CGFloat = 16

// MARK: the whole box

struct BoxView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            topRow
            Hairline()
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 18)).foregroundColor(GREY)
                Field(store: store).frame(height: 30)
                Button(action: { Box.shared.toggleSettings() }) {
                    Image(systemName: "gearshape.fill").font(.system(size: 18))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(WordStyle(rest: store.settings ? GREEN : GREY))
                .help("Settings: the shortcut, the history (⌘,)")
                .accessibilityLabel("Settings").accessibilityIdentifier("gear")
            }
            .padding(.horizontal, MARGIN).padding(.vertical, 10)
            if !store.saved.searches.isEmpty && !store.settings {
                Flow {
                    ForEach(Array(store.saved.searches.enumerated()), id: \.element) { i, s in
                        Chip(text: s) { store.query = s; store.field?.currentEditor()?.moveToEndOfDocument(nil) }
                            .accessibilityLabel("Search for \(s)").accessibilityIdentifier("search-\(i)")
                    }
                }
                .padding(.horizontal, MARGIN).padding(.bottom, 10)
            }
            Hairline()
            if store.settings { SettingsView(store: store) } else { grid }
            Hairline()
            HStack {
                Text(store.settings ? "esc or ⌘, back to the apps"
                     : "↩ open  ·  ← → ↑ ↓ choose  ·  esc close  ·  ⌘, settings  ·  \(store.saved.keyLabel) opens it")
                    .font(.system(size: 11)).foregroundColor(GREY)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if BetterDisplay.holds(store.saved.keyCode, store.saved.mods) && !store.settings {
                    Button("\(store.saved.keyLabel.uppercased()) HELD BY BETTERDISPLAY") { Box.shared.toggleSettings() }
                        .buttonStyle(WordStyle(rest: AMBER, size: 11)).help("Open the settings: what to switch off")
                        .accessibilityIdentifier("held")
                }
                Text(store.settings ? "" : store.query.isEmpty ? (store.saved.apps.isEmpty ? "the star's apps" : "recent") : "\(store.results.count) found")
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(GREY)
            }
            .padding(.horizontal, MARGIN).padding(.vertical, 7)
        }
        .background(INK)
        .preferredColorScheme(.dark)
    }

    var topRow: some View {
        ZStack {
            Text("LAUNCHER").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(SAND)
            HStack(spacing: 6) {
                Button("ON") {}.buttonStyle(WordStyle(rest: GREEN)).help("The launcher runs")
                    .accessibilityIdentifier("on")
                Button("OFF") { Box.shared.off() }.buttonStyle(WordStyle(rest: GREY))
                    .help("Quit the launcher (its key stops until it is opened again)")
                    .accessibilityLabel("Off").accessibilityIdentifier("off")
                Spacer()
                Text("v\(VERSION)").font(.system(size: 11, design: .monospaced)).foregroundColor(GREY)
                Button(action: { Box.shared.hide() }) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .medium)).frame(width: 30, height: 28)
                }
                .buttonStyle(WordStyle(rest: GREY)).help("Close the box (the launcher stays ON)")
                .accessibilityLabel("Close").accessibilityIdentifier("close")
            }
        }
        .padding(.leading, MARGIN).padding(.trailing, 8).frame(height: 34).background(SURFACE)
    }

    var grid: some View {
        GeometryReader { g in
            let cols = max(1, Int((g.size.width - 2 * MARGIN + CELL_GAP) / (CELL_W + CELL_GAP)))
            ScrollViewReader { sv in
                ScrollView(.vertical) {
                    if store.results.isEmpty {
                        Text(store.query.isEmpty ? "The apps you open from here will gather here, the last one first."
                                                 : "No app is called like “\(store.query)”.")
                            .font(.system(size: 13)).foregroundColor(GREY)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(CELL_W), spacing: CELL_GAP, alignment: .top), count: cols),
                              alignment: .center, spacing: CELL_GAP) {
                        ForEach(Array(store.results.enumerated()), id: \.element.id) { i, a in
                            Cell(item: a, icon: store.icon(a.path), selected: i == store.selection) { store.selection = i; store.open(a) }
                                .id(a.id)
                                .accessibilityLabel(a.name).accessibilityIdentifier("app-\(i)")
                        }
                    }
                    .padding(MARGIN)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: store.selection) { _, s in
                    if store.results.indices.contains(s) { sv.scrollTo(store.results[s].id) }
                }
            }
            .onAppear { store.columns = cols }
            .onChange(of: cols) { _, c in store.columns = c }
        }
    }
}

// MARK: the settings, compact, in the same box

struct SettingsView: View {
    @ObservedObject var store: Store
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("SETTINGS").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(SAND)
                    Spacer()
                    Button(action: { Box.shared.toggleSettings() }) {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28)
                    }.buttonStyle(WordStyle(rest: GREY)).help("Close the settings")
                    .accessibilityLabel("Close settings").accessibilityIdentifier("settings-close")
                }
                row("SHORTCUT") {
                    Button(store.recording ? "PRESS THE NEW KEY …  (esc keeps \(store.saved.keyLabel))"
                                           : "\(store.saved.keyLabel)\(KeyNames.macName(store.saved.keyCode).map { "  (\($0) to the Mac)" } ?? "")  ·  CLICK TO RECORD") {
                        Box.shared.startRecording()
                    }
                    .buttonStyle(WordStyle(rest: store.recording ? AMBER : GREEN))
                    .accessibilityLabel("Record the shortcut").accessibilityIdentifier("record")
                    .fixedSize(horizontal: false, vertical: true)
                    Bar()
                    Button("INSERT") { Box.shared.usePause() }
                        .buttonStyle(WordStyle(rest: store.saved.keyCode == 114 && store.saved.mods == 0 ? GREEN : GREY))
                        .help("Back to the default: Insert on the G815")
                        .accessibilityLabel("Use Pause").accessibilityIdentifier("pause")
                }
                row("ALSO ⌥ SPACE") {
                    Button("ON") { Box.shared.setAltSpace(true) }.buttonStyle(WordStyle(rest: store.saved.altSpace ? GREEN : GREY))
                        .accessibilityLabel("Option Space on").accessibilityIdentifier("altspace-on")
                    Bar()
                    Button("OFF") { Box.shared.setAltSpace(false) }.buttonStyle(WordStyle(rest: store.saved.altSpace ? GREY : GREEN))
                        .accessibilityLabel("Option Space off").accessibilityIdentifier("altspace-off")
                }
                row("HISTORY") {
                    Button("CLEAR APPS  \(store.saved.apps.count)") { store.clearApps() }.buttonStyle(WordStyle(rest: SAND))
                        .accessibilityLabel("Clear app history").accessibilityIdentifier("clear-apps")
                    Bar()
                    Button("CLEAR SEARCHES  \(store.saved.searches.count)") { store.clearSearches() }.buttonStyle(WordStyle(rest: SAND))
                        .accessibilityLabel("Clear search history").accessibilityIdentifier("clear-searches")
                }
                row("WHERE") {
                    Text("In the middle of the screen the mouse is on.")
                        .font(.system(size: 12)).foregroundColor(SAND.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                }
                if BetterDisplay.holds(store.saved.keyCode, store.saved.mods) {
                    Text("BetterDisplay takes \(store.saved.keyLabel) for screen brightness, so the key never reaches the launcher. In BetterDisplay → Settings → Keyboard, switch off “Allow using F14/F15 as alternative brightness keys”. ⌥ Space works meanwhile.")
                        .font(.system(size: 12, weight: .medium)).foregroundColor(AMBER).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("betterdisplay")
                }
                if !store.saved.freedSystemKeys.isEmpty {
                    Text("macOS had \(store.saved.keyLabel) for “\(store.saved.freedSystemKeys.map(SystemKeys.name).joined(separator: ", "))”: switched off so the key opens the launcher. OFF gives it back.")
                        .font(.system(size: 11)).foregroundColor(GREY).fixedSize(horizontal: false, vertical: true)
                }
                if !store.note.isEmpty {
                    Text(store.note).font(.system(size: 12, weight: .medium)).foregroundColor(AMBER)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(MARGIN)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    func row<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(GREY)
                .frame(width: 112, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) { c() }
            Spacer(minLength: 0)
        }
    }
}
