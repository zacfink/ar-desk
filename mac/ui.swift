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
    @Published var liveFrame: NSImage?
    func setLive(_ on: Bool) {
        if !on { liveFrame = nil }
        cast.q.async { cast.liveWanted = on; cast.lastLive = nil; cast.broadcast(0xF3, Data((on ? "1" : "0").utf8)) }
    }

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
    var sorted: [CardInfo] { s.cards.values.sorted { $0.id < $1.id } }
    func name(_ c: CardInfo) -> String { c.panel < s.panels.count ? s.panels[c.panel] : "–" }
    var body: some View {
        NavigationSplitView {
            // Sidebar: your cards, like the device list in Logi Options+
            List(selection: $s.selected) {
                Section("Cards") {
                    ForEach(sorted) { c in
                        HStack(spacing: 10) {
                            Image(nsImage: c.image).resizable().aspectRatio(63 / 88, contentMode: .fill)
                                .frame(width: 26, height: 36).clipShape(RoundedRectangle(cornerRadius: 4))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Card \(c.id + 1)").font(.body.weight(.medium))
                                Text(name(c)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 3).tag(c.id)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 6) {
                    Circle().fill(s.connected ? Color.green : Color.orange).frame(width: 8, height: 8)
                    Text(s.connected ? "iPhone connected" : "Waiting for iPhone").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(12)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            if let i = s.selected, let c = s.cards[i] { detail(c) }
            else {
                ContentUnavailableView(s.cards.isEmpty ? (s.connected ? "No cards yet" : "Connect your iPhone") : "Choose a card",
                    systemImage: "rectangle.portrait.on.rectangle.portrait",
                    description: Text(s.cards.isEmpty ? (s.connected ? "Teach a card in AR Desk on your iPhone." : "Open AR Desk on your iPhone, on the same Wi-Fi.")
                                                      : "Pick a card on the left to choose what it shows."))
            }
        }
        .frame(minWidth: 820, minHeight: 540)
        .toolbar { Button { menuBar.openLive() } label: { Label("Live View", systemImage: "video.fill") }.help("Show the iPhone's AR view live (share this window in FaceTime)") }
        .onAppear { if s.selected == nil { s.selected = s.cards.keys.min() } }
        .onChange(of: s.cards.count) { _, _ in if s.selected == nil { s.selected = s.cards.keys.min() } }
    }

    // Detail: the card big on the left (like the mouse picture), its actions on the right
    func detail(_ c: CardInfo) -> some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(spacing: 12) {
                Image(nsImage: c.image).resizable().aspectRatio(63 / 88, contentMode: .fill)
                    .frame(width: 190, height: 265).clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(accent, lineWidth: 3))
                    .shadow(color: accent.opacity(0.35), radius: 18)
                Text("Card \(c.id + 1)").font(.title3.bold())
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("What this card shows").font(.title2.bold())
                Text("Changes on your iPhone right away.").foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Array(s.panels.enumerated()), id: \.offset) { k, name in
                        let on = c.panel == k
                        Button { s.assign(c.id, k) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: UIState.icon(name)).font(.title3).frame(width: 26)
                                Text(name).font(.body.weight(.medium))
                                Spacer()
                                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent) }
                            }
                            .padding(14).frame(maxWidth: .infinity)
                            .background(on ? accent.opacity(0.16) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? accent : .clear, lineWidth: 1.5))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if c.panel < s.panels.count, let sid = UIState.stream(s.panels[c.panel]) {
                    WindowPicker(sid: sid).padding(.top, 6)
                }
                Spacer()
                Text("Tip: ⌃⌥⌘T sends the front window to the Mac card you're looking at.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(32)
        .navigationTitle("Card \(c.id + 1)")
    }
}

// Live View: the iPhone's screen, live. Share this window in FaceTime to demo AR Desk.
struct LiveView: View {
    @ObservedObject var s = ui
    var body: some View {
        ZStack {
            Color.black
            if let f = s.liveFrame {
                Image(nsImage: f).resizable().aspectRatio(contentMode: .fit)
            } else {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text(s.connected ? "Starting live view…" : "Open AR Desk on your iPhone").font(.headline)
                    if s.connected { Text("If the iPhone asks to record the screen, tap Allow.").font(.callout).foregroundStyle(.secondary) }
                }.foregroundStyle(.white).padding()
            }
        }
        .frame(minWidth: 300, minHeight: 520)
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

final class MenuBar: NSObject, NSWindowDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var window: NSWindow?, liveWindow: NSWindow?
    @objc func openLive() {
        if liveWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 860),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "AR Desk Live View"; w.isReleasedWhenClosed = false; w.delegate = self
            w.contentView = NSHostingView(rootView: LiveView())
            w.contentAspectRatio = NSSize(width: 9, height: 19.5)   // iPhone 15 Pro portrait
            w.setFrameAutosaveName("ARDeskLive")
            if w.frame.origin == .zero { w.center() }
            liveWindow = w
        }
        ui.setLive(true)
        NSApp.activate(ignoringOtherApps: true)
        liveWindow?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) { if (n.object as? NSWindow) === liveWindow { ui.setLive(false) } }
    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "rectangle.portrait.on.rectangle.portrait", accessibilityDescription: "AR Desk")
        let m = NSMenu()
        m.addItem(withTitle: "Open AR Desk", action: #selector(open), keyEquivalent: ",").target = self
        m.addItem(withTitle: "Live View", action: #selector(openLive), keyEquivalent: "l").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit AR Desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = m
    }
    @objc func open() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "AR Desk"; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: CardsView())
            w.setFrameAutosaveName("ARDeskMain")
            if w.frame.origin == .zero { w.center() }
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// Opening the app again (Finder, Spotlight, `open`) shows the cards window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { menuBar.open(); return false }
    // Closing the window keeps AR Desk streaming in the background (it's in the menu bar); Cmd-Q quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidFinishLaunching(_ n: Notification) {
        // standard menu so ⌘Q / ⌘W / ⌘M work like any Mac app
        let main = NSMenu(), appItem = NSMenuItem(), appMenu = NSMenu()
        appMenu.addItem(withTitle: "About AR Desk", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide AR Desk", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit AR Desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; main.addItem(appItem)
        let winItem = NSMenuItem(), winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "AR Desk", action: #selector(MenuBar.open), keyEquivalent: "1").target = menuBar
        winMenu.addItem(withTitle: "Live View", action: #selector(MenuBar.openLive), keyEquivalent: "l").target = menuBar
        winMenu.addItem(.separator())
        winMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = winMenu; main.addItem(winItem)
        NSApp.mainMenu = main
        // opened by you (Finder, Spotlight, Dock) → show the window; started at login by launchd → stay quiet
        if ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] != "com.zac.deskcast" { menuBar.open() }
    }
}
