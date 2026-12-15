// deskcast: streams your Mac screen (or one app's window) to AR Desk on the iPhone.
// Stream 0 = whole main display; streams 1… = one window each of the apps listed (one per line)
// in ~/.config/deskcast/windows. Packet: 1-byte stream id, 4-byte big-endian length, JPEG (~10 fps).
// Found via Bonjour (_ardesk._tcp).
// Security: a phone must first send the 32-char token from ~/.config/deskcast/token (built into AR Desk),
// or it's dropped. Capture only runs while an approved phone is connected.
import Foundation
import ScreenCaptureKit
import CoreImage
import Network

// One capture: the display (sid 0) or one app's window.
final class Feed: NSObject, SCStreamOutput {
    let sid: UInt8, cast: Cast
    var stream: SCStream?, busy = false
    init(_ sid: UInt8, _ cast: Cast) { self.sid = sid; self.cast = cast }
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !cast.clients.isEmpty, !busy, let px = sb.imageBuffer else { return }
        guard let jpg = cast.ci.jpegRepresentation(of: CIImage(cvPixelBuffer: px), colorSpace: CGColorSpaceCreateDeviceRGB(),
                                              options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6]) else { return }
        var len = UInt32(jpg.count).bigEndian
        let packet = Data([sid]) + Data(bytes: &len, count: 4) + jpg
        busy = true   // drop frames while the last one is still sending (no lag build-up)
        let g = DispatchGroup()
        for c in cast.clients { g.enter(); c.send(content: packet, completion: .contentProcessed { _ in g.leave() }) }
        g.notify(queue: cast.q) { self.busy = false }
    }
}

final class Cast {
    var clients: [NWConnection] = []
    let ci = CIContext()
    let q = DispatchQueue(label: "cast")
    var feeds: [Feed] = []

    func clientsChanged() {   // on q
        if !clients.isEmpty, feeds.isEmpty { Task { await self.startAll() } }
        if clients.isEmpty, !feeds.isEmpty {
            let old = feeds; feeds = []
            Task { for f in old { try? await f.stream?.stopCapture() } }
            print("idle: capture stopped")
        }
    }
    func startAll() async {
        let apps = ((try? String(contentsOfFile: NSHomeDirectory() + "/.config/deskcast/windows", encoding: .utf8)) ?? "")
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { print("capture failed: no permission?"); return }
        var made: [Feed] = []
        for (i, app) in ([nil] + apps.map { Optional($0) }).enumerated() {
            let f = Feed(UInt8(i), self)
            let cfg = SCStreamConfiguration(), filter: SCContentFilter
            if let app {
                guard let w = content.windows.first(where: { $0.owningApplication?.applicationName.localizedCaseInsensitiveContains(app) == true && $0.frame.width > 200 && $0.isOnScreen })
                        ?? content.windows.first(where: { $0.owningApplication?.applicationName.localizedCaseInsensitiveContains(app) == true && $0.frame.width > 200 })
                else { print("window \(i): no \(app) window open"); continue }
                filter = SCContentFilter(desktopIndependentWindow: w)
                cfg.width = Int(w.frame.width * 2); cfg.height = Int(w.frame.height * 2)
                print("window \(i): \(w.owningApplication?.applicationName ?? "") — \(w.title ?? "")")
            } else {
                guard let d = content.displays.first else { continue }
                filter = SCContentFilter(display: d, excludingWindows: [])
                cfg.width = d.width * 2; cfg.height = d.height * 2
                print("stream 0: display \(d.width)×\(d.height)")
            }
            // cap the long side at 1600 px: sharp enough to read, small enough for Wi-Fi
            let k = min(1, 1600 / Double(max(cfg.width, cfg.height)))
            cfg.width = Int(Double(cfg.width) * k); cfg.height = Int(Double(cfg.height) * k)
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 10)
            cfg.showsCursor = true
            let s = SCStream(filter: filter, configuration: cfg, delegate: nil)
            do { try s.addStreamOutput(f, type: .screen, sampleHandlerQueue: q); try await s.startCapture(); f.stream = s; made.append(f) }
            catch { print("stream \(i) failed: \(error.localizedDescription)") }
        }
        q.async { if self.clients.isEmpty { Task { for f in made { try? await f.stream?.stopCapture() } } } else { self.feeds = made } }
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
            // first 32 bytes must be the token
            c.receive(minimumIncompleteLength: 32, maximumLength: 32) { data, _, _, _ in
                guard let data, String(decoding: data, as: UTF8.self) == token else { print("rejected a connection (bad token)"); c.cancel(); return }
                cast.clients.append(c); print("phone connected"); cast.clientsChanged()
            }
        case .failed, .cancelled:
            cast.q.async { if cast.clients.contains(where: { $0 === c }) { cast.clients.removeAll { $0 === c }; print("phone left"); cast.clientsChanged() } }
        default: break
        }
    }
    c.start(queue: cast.q)
}
listener.start(queue: cast.q)
print("ready: waiting for AR Desk (capture starts when the phone connects)")
dispatchMain()
