// AR Desk for Mac: menu bar icon + a window where you pick what each card shows,
// the way Logi Options+ lets you pick what each mouse button does.
// The phone sends its cards (photo + current choice) when it connects; a choice here is sent back as "assign".
import SwiftUI
import AppKit

struct CardInfo: Identifiable { let id: Int; var panel: Int; let image: NSImage }

final class UIState: ObservableObject {
    @Published var connected = false
    @Published var panels: [String] = []
    @Published var cards: [Int: CardInfo] = [:]
    @Published var targets: [String] = []
    @Published var selected: Int?

    func assign(_ card: Int, _ panel: Int) {
        cards[card]?.panel = panel
        cast.q.async { cast.broadcast(0xF1, Data("assign \(card) \(panel)".utf8)) }
    }
    // stream a Mac panel shows: "Mac screen" = 0, "Mac window N" = N
    static func stream(_ name: String) -> Int? {
        name == "Mac screen" ? 0 : name.hasPrefix("Mac window ") ? Int(name.dropFirst(11)) : nil
    }
    static func icon(_ name: String) -> String {
        switch name {
        case "Live chart": return "chart.bar.xaxis"
        case "Calendar": return "calendar"
        case "Notifications": return "bell.badge"
        case "Mac screen": return "desktopcomputer"
        default: return name.hasPrefix("Mac window") ? "macwindow" : "square"
        }
    }
}
let ui = UIState()
let accent = Color(red: 0.36, green: 0.90, blue: 0.80)

struct CardsView: View {
    @ObservedObject var s = ui
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("AR Desk").font(.system(size: 26, weight: .bold, design: .rounded))
                Spacer()
                Circle().fill(s.connected ? Color.green : Color.orange).frame(width: 9, height: 9)
                Text(s.connected ? "iPhone connected" : "Open AR Desk on your iPhone").foregroundStyle(.secondary)
            }
            if s.cards.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.portrait.on.rectangle.portrait").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text(s.connected ? "No cards yet. Teach one in the app on your iPhone." : "Your cards show up here once the iPhone connects.")
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, minHeight: 300)
            } else {
                // the "device": your real cards, like the mouse picture in Logi Options+
                HStack(spacing: 16) {
                    ForEach(s.cards.values.sorted { $0.id < $1.id }) { c in
                        let on = s.selected == c.id
                        Button { withAnimation(.snappy) { s.selected = c.id } } label: {
                            VStack(spacing: 8) {
                                Image(nsImage: c.image).resizable().aspectRatio(63 / 88, contentMode: .fill)
                                    .frame(width: 92, height: 128).clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(on ? accent : .white.opacity(0.15), lineWidth: on ? 3 : 1))
                                    .shadow(color: on ? accent.opacity(0.5) : .clear, radius: 10)
                                    .scaleEffect(on ? 1.05 : 1)
                                Text("Card \(c.id + 1)").font(.caption.bold())
                                Text(c.panel < s.panels.count ? s.panels[c.panel] : "–").font(.caption2).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                    }
                }
                if let i = s.selected, let c = s.cards[i] {
                    Text("Card \(i + 1) shows").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(Array(s.panels.enumerated()), id: \.offset) { k, name in
                            let on = c.panel == k
                            Button { s.assign(i, k) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: UIState.icon(name)).font(.title3).frame(width: 26)
                                    Text(name).font(.body.weight(.medium))
                                    Spacer()
                                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent) }
                                }
                                .padding(14).frame(maxWidth: .infinity)
                                .background(on ? accent.opacity(0.16) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? accent : .clear, lineWidth: 1.5))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    if c.panel < s.panels.count, let sid = UIState.stream(s.panels[c.panel]) { WindowPicker(sid: sid) }
                } else {
                    Text("Click a card to choose what it shows.").foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Text("Tip: ⌃⌥⌘T sends the front window to the Mac card you're looking at.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(28).frame(width: 720).frame(minHeight: 380)
        .background(.ultraThinMaterial)
        .onAppear { if s.selected == nil { s.selected = s.cards.keys.min() } }
        .onChange(of: s.cards.count) { _, _ in if s.selected == nil { s.selected = s.cards.keys.min() } }
    }
}

// Which Mac window a Mac screen card shows
struct WindowPicker: View {
    let sid: Int
    @ObservedObject var s = ui
    var apps: [String] {
        ["Whole screen"] + NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap(\.localizedName).sorted()
    }
    var body: some View {
        let cur = sid < s.targets.count && !s.targets[sid].isEmpty && s.targets[sid] != "screen" ? s.targets[sid] : "Whole screen"
        Picker("Shows on the card", selection: Binding(get: { cur }, set: { v in
            Task { await cast.retarget(sid, to: v == "Whole screen" ? "screen" : v) }
        })) { ForEach(apps, id: \.self) { Text($0).tag($0) } }
        .frame(maxWidth: 360)
    }
}

final class MenuBar: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var window: NSWindow?
    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "rectangle.portrait.on.rectangle.portrait", accessibilityDescription: "AR Desk")
        let m = NSMenu()
        m.addItem(withTitle: "Choose what cards show…", action: #selector(open), keyEquivalent: ",").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit AR Desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = m
    }
    @objc func open() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isMovableByWindowBackground = true
            w.contentView = NSHostingView(rootView: CardsView())
            w.appearance = NSAppearance(named: .darkAqua); w.isReleasedWhenClosed = false; w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// Opening the app again (Finder, Spotlight, `open`) shows the cards window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { menuBar.open(); return false }
}
