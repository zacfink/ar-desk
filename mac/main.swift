// deskcast: streams your Mac to AR Desk on the iPhone. Stream 0 = card "Mac screen", 1… = "Mac window N".
// What each stream shows is in ~/.config/deskcast/windows, one line per stream: "screen" or an app name.
// Change it from the phone (air-tap ◀ ▶ above a screen) or here: ⌃⌥⌘T throws the front window onto the
// card the phone is looking at.
// Packets to the phone: 1-byte stream id, 4-byte big-endian length, body. id < 0x80: JPEG (~10 fps);
// id 0x80…0xEF: UTF-8 title of stream (id − 0x80); id 0xF0: notification lines (notifs.sh output, every 30 s). Phone → Mac: token (32 bytes), then lines "look N" / "next N" / "prev N".
// Security: the phone must first send the 32-char token from ~/.config/deskcast/token or it's dropped.
// Capture only runs while an approved phone is connected. Found via Bonjour (_ardesk._tcp).
import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import CoreImage
import Network

let streams = 3
let cfgPath = NSHomeDirectory() + "/.config/deskcast/windows"

final class Feed: NSObject, SCStreamOutput {
    let sid: UInt8
    var stream: SCStream?, busy = false
    var title = "Whole screen"
    init(_ sid: UInt8) { self.sid = sid }
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !cast.clients.isEmpty, !busy, let px = sb.imageBuffer else { return }
        guard let jpg = cast.ci.jpegRepresentation(of: CIImage(cvPixelBuffer: px), colorSpace: CGColorSpaceCreateDeviceRGB(),
                                              options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6]) else { return }
        busy = true   // drop frames while the last one is still sending (no lag build-up)
        cast.broadcast(sid, jpg) { self.busy = false }
    }
}

final class Cast {
    var clients: [NWConnection] = []
    let ci = CIContext()
    let q = DispatchQueue(label: "cast")
    var feeds: [Feed] = []
    var looked = 0          // stream the phone is looking at
    var liveWanted = false  // Live View window open (on q)
    var lastLive: Data?
    var targets: [String] = (try? String(contentsOfFile: cfgPath, encoding: .utf8))?
        .split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } ?? []

    func broadcast(_ sid: UInt8, _ body: Data, done: (() -> Void)? = nil) {
        var len = UInt32(body.count).bigEndian
        let packet = Data([sid]) + Data(bytes: &len, count: 4) + body
        let g = DispatchGroup()
        for c in clients { g.enter(); c.send(content: packet, completion: .contentProcessed { _ in g.leave() }) }
        g.notify(queue: q) { done?() }
    }
    func sendTitles() { for f in feeds { broadcast(0x80 + f.sid, Data(f.title.utf8)) } }
    // Notifications card: run notifs.sh (next to this binary) and send its lines while a phone is connected
    let notifTimer = DispatchSource.makeTimerSource()
    func startNotifs() {
        let script = Bundle.main.path(forResource: "notifs", ofType: "sh")
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("notifs.sh").path
        notifTimer.schedule(deadline: .now() + 1, repeating: 30)
        notifTimer.setEventHandler {
            guard self.q.sync(execute: { !self.clients.isEmpty }) else { return }
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = [script]
            let out = Pipe(); p.standardOutput = out
            guard (try? p.run()) != nil else { return }
            let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            let body = data.isEmpty ? Data("Nothing new".utf8) : data
            self.q.async { self.broadcast(0xF0, body) }
        }
        notifTimer.resume()
    }

    func clientsChanged() {   // on q
        if !clients.isEmpty, liveWanted { broadcast(0xF3, Data("1".utf8)) }   // phone (re)connected while Live View is open
        if !clients.isEmpty, feeds.isEmpty { Task { await self.startAll() } }
        else if !clients.isEmpty { sendTitles() }
        if clients.isEmpty, !feeds.isEmpty {
            let old = feeds; feeds = []
            Task { for f in old { try? await f.stream?.stopCapture() } }
            print("idle: capture stopped")
        }
    }
    // everything worth showing: whole screen first, then normal app windows
    func choices() async -> (SCDisplay?, [SCWindow]) {
        guard let c = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return (nil, []) }
        let ws = c.windows.filter { $0.windowLayer == 0 && $0.frame.width > 200 && $0.frame.height > 150
            && ($0.owningApplication?.applicationName ?? "") != "" && $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier }
        return (c.displays.first, ws)
    }
    func filter(for target: String, _ d: SCDisplay?, _ ws: [SCWindow]) -> (SCContentFilter, CGSize, String)? {
        if target != "screen", !target.isEmpty,
           let w = ws.first(where: { $0.owningApplication?.applicationName == target && $0.isOnScreen }) ?? ws.first(where: { $0.owningApplication?.applicationName.localizedCaseInsensitiveContains(target) == true }) {
            return (SCContentFilter(desktopIndependentWindow: w), w.frame.size, w.owningApplication?.applicationName ?? target)
        }
        guard let d else { return nil }
        return (SCContentFilter(display: d, excludingWindows: []), CGSize(width: d.width, height: d.height), "Whole screen")
    }
    func config(_ size: CGSize) -> SCStreamConfiguration {
        let cfg = SCStreamConfiguration()
        // retina ×2, long side capped at 1600 px: sharp enough to read, small enough for Wi-Fi
        let k = min(2, 1600 / Double(max(size.width, size.height)))
        cfg.width = Int(size.width * k); cfg.height = Int(size.height * k)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        cfg.showsCursor = true
        return cfg
    }
    func startAll() async {
        let (d, ws) = await choices()
        var made: [Feed] = []
        for i in 0..<streams {
            let t = i < targets.count ? targets[i] : (i == 0 ? "screen" : "")
            guard let (flt, size, name) = filter(for: t, d, ws) else { print("capture failed: no permission?"); return }
            let f = Feed(UInt8(i)); f.title = name
            let s = SCStream(filter: flt, configuration: config(size), delegate: nil)
            do { try s.addStreamOutput(f, type: .screen, sampleHandlerQueue: q); try await s.startCapture(); f.stream = s; made.append(f); print("stream \(i): \(name)") }
            catch { print("stream \(i) failed: \(error.localizedDescription)") }
        }
        let ready = made
        q.async {
            if self.clients.isEmpty { Task { for f in ready { try? await f.stream?.stopCapture() } } }
            else { self.feeds = ready; self.sendTitles() }
        }
    }
    // point stream sid at a new target (app name or "screen"), remember it, tell the phone
    func retarget(_ sid: Int, to target: String) async {
        let (d, ws) = await choices()
        guard let (flt, size, name) = filter(for: target, d, ws) else { return }
        guard let f = q.sync(execute: { feeds.first { Int($0.sid) == sid } }) else { return }
        try? await f.stream?.updateContentFilter(flt)
        try? await f.stream?.updateConfiguration(config(size))
        q.async {
            f.title = name
            while self.targets.count < streams { self.targets.append("") }
            self.targets[sid] = name == "Whole screen" ? "screen" : name
            try? self.targets.joined(separator: "\n").write(toFile: cfgPath, atomically: true, encoding: .utf8)
            self.sendTitles()
            let t = self.targets; DispatchQueue.main.async { ui.targets = t }
            print("stream \(sid) → \(name)")
        }
    }
    func step(_ sid: Int, _ dir: Int) async {
        let (_, ws) = await choices()
        var names: [String] = ["screen"]
        // only windows you can see (hidden ones send no picture) and real apps, not helpers like "Open and Save Panel Service"
        for w in ws where w.isOnScreen {
            if let n = w.owningApplication?.applicationName, !n.hasSuffix("Service"), !names.contains(n) { names.append(n) }
        }
        let cur = q.sync { sid < targets.count && !targets[sid].isEmpty ? targets[sid] : "screen" }
        let i = names.firstIndex(of: cur) ?? 0
        await retarget(sid, to: names[(i + dir + names.count) % names.count])
    }
    func handle(_ line: String) {
        if line.hasPrefix("panels ") { let n = line.dropFirst(7).split(separator: "|").map(String.init); DispatchQueue.main.async { ui.panels = n }; return }
        if line.hasPrefix("live ") {   // Live View frame from the phone
            if let d = Data(base64Encoded: String(line.dropFirst(5))), let img = NSImage(data: d) {
                lastLive = d
                DispatchQueue.main.async { ui.liveFrame = img }
            }
            return
        }
        if line.hasPrefix("shot ") {   // phone screenshot, asked for with `kill -USR1` (for checking the phone UI from the Mac)
            if let d = Data(base64Encoded: String(line.dropFirst(5))) {
                try? d.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/ardesk-shot.jpg")); print("shot saved")
            }
            return
        }
        if line.hasPrefix("card ") {   // "card I P <base64 jpeg>": a taught card's photo and what it shows
            let p = line.split(separator: " ", maxSplits: 3)
            if p.count == 4, let i = Int(p[1]), let k = Int(p[2]), let d = Data(base64Encoded: String(p[3])), let img = NSImage(data: d) {
                DispatchQueue.main.async { ui.cards[i] = CardInfo(id: i, panel: k, image: img) }
            }
            return
        }
        let p = line.split(separator: " "); guard p.count == 2, let sid = Int(p[1]), sid >= 0, sid < streams else { return }
        switch p[0] {
        case "look": looked = sid
        case "next": Task { await self.step(sid, 1) }
        case "prev": Task { await self.step(sid, -1) }
        default: break
        }
    }
    func read(_ c: NWConnection, _ buf: Data = Data()) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, err in
            var b = buf + (data ?? Data())
            while let nl = b.firstIndex(of: 10) {
                self.handle(String(decoding: b[b.startIndex..<nl], as: UTF8.self)); b = Data(b[(nl + 1)...])
            }
            if err == nil, !done, b.count < 4_000_000 { self.read(c, b) }
        }
    }
}

setvbuf(stdout, nil, _IONBF, 0)
let cast = Cast()
let token = (try? String(contentsOfFile: NSHomeDirectory() + "/.config/deskcast/token", encoding: .utf8))?
    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
guard token.count == 32 else { print("missing ~/.config/deskcast/token"); exit(1) }
let listener = try NWListener(using: .tcp)
listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac", type: "_ardesk._tcp")
listener.newConnectionHandler = { c in
    c.stateUpdateHandler = { st in
        switch st {
        case .ready:
            c.receive(minimumIncompleteLength: 32, maximumLength: 32) { data, _, _, _ in
                guard let data, String(decoding: data, as: UTF8.self) == token else { print("rejected a connection (bad token)"); c.cancel(); return }
                cast.clients.append(c); print("phone connected"); DispatchQueue.main.async { ui.connected = true }; cast.clientsChanged(); cast.read(c)
                DispatchQueue.global().async { cast.notifTimer.schedule(deadline: .now() + 0.5, repeating: 30) }   // fresh lines right away
            }
        case .failed, .cancelled:
            cast.q.async { if cast.clients.contains(where: { $0 === c }) { cast.clients.removeAll { $0 === c }; print("phone left"); let n = cast.clients.count; DispatchQueue.main.async { ui.connected = n > 0 }; cast.clientsChanged() } }
        default: break
        }
    }
    c.start(queue: cast.q)
}
listener.start(queue: cast.q)
cast.startNotifs()

// ⌃⌥⌘T: throw the front window onto the card the phone is looking at
var hk: EventHotKeyRef?
var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
    guard let app = NSWorkspace.shared.frontmostApplication?.localizedName else { return noErr }
    let sid = cast.q.sync { cast.clients.isEmpty ? -1 : cast.looked }
    guard sid >= 0 else { print("throw: no phone connected"); return noErr }
    Task { await cast.retarget(sid, to: app) }
    NSSound(named: "Tink")?.play()
    return noErr
}, 1, &spec, nil, nil)
RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x64736b63, id: 1), GetApplicationEventTarget(), 0, &hk)

print("ready: waiting for AR Desk (capture starts when the phone connects); ⌃⌥⌘T throws the front window")
DispatchQueue.main.async { ui.targets = cast.targets }
// kill -USR1 <pid>: ask the phone for a screenshot → ~/Library/Caches/ardesk-shot.jpg
signal(SIGUSR1, SIG_IGN)
let shotSignal = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: cast.q)
shotSignal.setEventHandler {
    // while Live View runs, the latest live frame is the screenshot
    if cast.liveWanted, let d = cast.lastLive { try? d.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/ardesk-shot.jpg")); print("shot saved") }
    else { cast.broadcast(0xF2, Data("shot".utf8)) }
}
shotSignal.resume()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let menuBar = MenuBar()
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
