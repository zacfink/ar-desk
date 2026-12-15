// deskcast: streams your Mac screen (or one app's window) to AR Desk on the iPhone.
//   deskcast            whole main display
//   deskcast Terminal   the first window of that app
// Frames: JPEG, ~10 fps, 4-byte big-endian length prefix, over TCP. Found via Bonjour (_ardesk._tcp).
// Security: a phone must first send the 32-char token from ~/.config/deskcast/token (built into AR Desk),
// or it's dropped. Capture only runs while an approved phone is connected.
import Foundation
import ScreenCaptureKit
import CoreImage
import Network

final class Cast: NSObject, SCStreamOutput {
    var clients: [NWConnection] = []
    let ci = CIContext()
    let q = DispatchQueue(label: "cast")
    var stream: SCStream?
    var busy = false

    var app: String?
    func clientsChanged() {   // on q
        if !clients.isEmpty, stream == nil { Task { do { try await self.start(app: self.app) } catch { print("capture failed: \(error.localizedDescription)") } } }
        if clients.isEmpty, let s = stream { stream = nil; Task { try? await s.stopCapture() }; print("idle: capture stopped") }
    }

    func start(app: String?) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        let cfg = SCStreamConfiguration()
        if let app, let w = content.windows.first(where: { $0.owningApplication?.applicationName.localizedCaseInsensitiveContains(app) == true && $0.frame.width > 200 }) {
            filter = SCContentFilter(desktopIndependentWindow: w)
            cfg.width = Int(w.frame.width * 2); cfg.height = Int(w.frame.height * 2)
            print("casting window: \(w.owningApplication?.applicationName ?? "") — \(w.title ?? "")")
        } else {
            guard let d = content.displays.first else { throw NSError(domain: "deskcast", code: 1) }
            filter = SCContentFilter(display: d, excludingWindows: [])
            cfg.width = d.width * 2; cfg.height = d.height * 2
            print("casting display \(d.width)×\(d.height)")
        }
        // cap the long side at 1600 px: sharp enough to read, small enough for Wi-Fi
        let k = min(1, 1600 / Double(max(cfg.width, cfg.height)))
        cfg.width = Int(Double(cfg.width) * k); cfg.height = Int(Double(cfg.height) * k)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        cfg.showsCursor = true
        let s = SCStream(filter: filter, configuration: cfg, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
        try await s.startCapture()
        stream = s
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !clients.isEmpty, !busy, let px = sb.imageBuffer else { return }
        guard let jpg = ci.jpegRepresentation(of: CIImage(cvPixelBuffer: px), colorSpace: CGColorSpaceCreateDeviceRGB(),
                                              options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6]) else { return }
        var len = UInt32(jpg.count).bigEndian
        let packet = Data(bytes: &len, count: 4) + jpg
        busy = true   // drop frames while the last one is still sending (no lag build-up)
        let g = DispatchGroup()
        for c in clients { g.enter(); c.send(content: packet, completion: .contentProcessed { _ in g.leave() }) }
        g.notify(queue: q) { self.busy = false }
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
cast.app = CommandLine.arguments.dropFirst().first
print("ready: waiting for AR Desk (capture starts when the phone connects)")
dispatchMain()
