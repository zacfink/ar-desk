import SwiftUI
import ARKit
import SceneKit
import SpriteKit
import EventKit
import Vision

@main
struct ARDeskApp: App {
    var body: some Scene { WindowGroup { ContentView().ignoresSafeArea() } }
}

// Card test: teach it one card, then a live graph panel stands on that card.
final class Model: ObservableObject {
    @Published var cards = Model.savedCards()
    @Published var teaching = Model.savedCards().isEmpty
    @Published var status = ""
    @Published var teachingBack = false
    @Published var hasBack = FileManager.default.fileExists(atPath: Model.backURL.path)
    static let backURL = dir.appendingPathComponent("back.png")
    static let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let maxCards = 4
    static func url(_ i: Int) -> URL { dir.appendingPathComponent("card\(i).png") }
    static func savedCards() -> [Int] { (0..<maxCards).filter { FileManager.default.fileExists(atPath: url($0).path) } }
    static let cardWidth: CGFloat = 0.0635          // poker card, metres. ponytail: fixed size, measure if tracking scale looks off
    weak var view: ARSCNView?
}

struct ContentView: View {
    @StateObject var model = Model()
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ARContainer(model: model)
                if model.teaching || model.teachingBack {
                    // frame showing what gets captured (centre 50% of the camera image's width)
                    let shown = max(geo.size.width, geo.size.height * 0.75)
                    let w = shown * 0.5
                    RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 3)
                        .frame(width: w, height: w * 88 / 63)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                VStack {
                    Spacer()
                    Text(model.teachingBack ? "Lay a card FACE DOWN, fill the frame" : model.teaching ? "Card \(model.cards.count + 1): \(Panel.all[model.cards.count % Panel.all.count].name). Lay it flat, fill the frame" : model.status)
                        .font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(10).background(.black.opacity(0.5), in: Capsule())
                    HStack(spacing: 12) {
                        if model.teachingBack {
                            pill("Use card back") { capture(model) }
                            pill("Cancel", dim: true) { model.teachingBack = false }
                        } else if model.teaching {
                            pill("Use this card") { capture(model) }
                            if !model.cards.isEmpty { pill("Cancel", dim: true) { model.teaching = false } }
                        } else {
                            if model.cards.count < Model.maxCards { pill("Add card") { model.teaching = true; restart(model) } }
                            if !model.hasBack { pill("Teach back", dim: true) { model.teachingBack = true } }
                            pill("Reset", dim: true) {
                                for i in 0..<Model.maxCards { try? FileManager.default.removeItem(at: Model.url(i)) }
                                try? FileManager.default.removeItem(at: Model.backURL)
                                model.cards = []; model.hasBack = false; model.teaching = true; restart(model)
                            }
                        }
                    }
                    .padding(.bottom, 40)
                }
            }
        }
    }
}

func pill(_ t: String, dim: Bool = false, _ a: @escaping () -> Void) -> some View {
    Button(t, action: a).font(.title3.bold()).padding(.horizontal, 24).padding(.vertical, 14)
        .background(dim ? Color.black.opacity(0.5) : Color(red: 0.06, green: 0.46, blue: 0.43), in: Capsule()).foregroundStyle(.white)
}

func capture(_ model: Model) {
    guard let frame = model.view?.session.currentFrame else { return }
    let img = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right)   // upright for portrait
    let e = img.extent
    let w = e.width * 0.5, h = w * 88 / 63
    let crop = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h)
    guard let cg = CIContext().createCGImage(img.cropped(to: crop), from: crop) else { return }
    if model.teachingBack {
        try? UIImage(cgImage: cg).pngData()?.write(to: Model.backURL)
        model.hasBack = true; model.teachingBack = false
        restart(model); return
    }
    guard let slot = (0..<Model.maxCards).first(where: { !model.cards.contains($0) }) else { return }
    try? UIImage(cgImage: cg).pngData()?.write(to: Model.url(slot))
    model.cards = Model.savedCards()
    model.teaching = false
    restart(model)
}

func restart(_ model: Model) {
    guard let view = model.view else { return }
    let refs: [ARReferenceImage] = model.cards.compactMap { i in
        guard let cg = UIImage(contentsOfFile: Model.url(i).path)?.cgImage else { return nil }
        let r = ARReferenceImage(cg, orientation: .up, physicalWidth: Model.cardWidth)
        r.name = "\(i)"
        return r
    }
    // World tracking keeps panels where cards were when a card blurs out of recognition;
    // tracked images still follow cards that move.
    var all = refs
    // The card back: every card shares it, so seeing it where a face was = that card got flipped.
    if let cg = UIImage(contentsOfFile: Model.backURL.path)?.cgImage {
        let b = ARReferenceImage(cg, orientation: .up, physicalWidth: Model.cardWidth); b.name = "back"; all.append(b)
    }
    let c = ARWorldTrackingConfiguration()
    c.detectionImages = Set(all)
    c.maximumNumberOfTrackedImages = Model.maxCards
    view.session.run(c, options: [.resetTracking, .removeExistingAnchors])
    model.status = refs.isEmpty ? "" : "Looking for \(refs.count) card\(refs.count == 1 ? "" : "s")…"
}

struct ARContainer: UIViewRepresentable {
    let model: Model
    func makeCoordinator() -> Coord { Coord(model) }
    func makeUIView(context: Context) -> ARSCNView {
        let v = ARSCNView()
        v.delegate = context.coordinator
        v.session.delegate = context.coordinator
        v.automaticallyUpdatesLighting = true
        model.view = v
        restart(model)
        return v
    }
    func updateUIView(_ v: ARSCNView, context: Context) {}

    final class Coord: NSObject, ARSCNViewDelegate, ARSessionDelegate {
        let model: Model
        init(_ m: Model) { model = m }
        var nodes: [UUID: SCNNode] = [:]
        var chart: SCNNode?
        var lastHand: TimeInterval = 0
        var pinchX: CGFloat?
        let handReq: VNDetectHumanHandPoseRequest = { let r = VNDetectHumanHandPoseRequest(); r.maximumHandCount = 1; return r }()

        // Pinch to turn: thumb + index tips together = grab; sliding sideways turns the chart.
        // ponytail: 2D pinch from the camera image, no depth; add LiDAR depth to grab only near the chart
        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            guard let chart, frame.timestamp - lastHand > 1.0 / 15 else { return }
            lastHand = frame.timestamp
            let h = VNImageRequestHandler(cvPixelBuffer: frame.capturedImage, orientation: .right)
            try? h.perform([handReq])
            guard let hand = handReq.results?.first,
                  let t = try? hand.recognizedPoint(.thumbTip), let i = try? hand.recognizedPoint(.indexTip),
                  t.confidence > 0.5, i.confidence > 0.5 else { release(chart); return }
            let pinched = hypot(t.location.x - i.location.x, t.location.y - i.location.y) < 0.05
            guard pinched else { release(chart); return }
            let x = (t.location.x + i.location.x) / 2
            if let px = pinchX {
                let dx = Float(x - px) * 2 * .pi   // full screen width = one full turn
                DispatchQueue.main.async { chart.eulerAngles.y += dx }
            } else {
                DispatchQueue.main.async { chart.removeAllActions(); self.model.status = "Grabbed ✊" }
            }
            pinchX = x
        }
        func release(_ chart: SCNNode) {
            guard pinchX != nil else { return }
            pinchX = nil
            DispatchQueue.main.async { self.model.status = "Let go" }
        }
        var lastSeen: [UUID: TimeInterval] = [:]
        var backNode: SCNNode?

        // Memory: the panel stays put while the card can't be recognized (blur, fast moves, looking away).
        // But if the card's spot is in view and steady for 2 s and still not recognized, the card is gone: hide.
        // ponytail: 2 s timeout guess, tune if it hides too eagerly or too late
        func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) {
            guard let view = r as? ARSCNView, let pov = r.pointOfView else { return }
            let back = backNode.flatMap { n in (view.anchor(for: n) as? ARImageAnchor)?.isTracked == true ? n.simdWorldPosition : nil }
            for (id, node) in nodes {
                guard let anchor = view.anchor(for: node) as? ARImageAnchor else { continue }
                // flipped: face not seen, back seen within 6 cm of where the face was → hide at once
                if !anchor.isTracked, let back, simd_distance(back, node.simdWorldPosition) < 0.06 {
                    if !node.isHidden { node.isHidden = true; DispatchQueue.main.async { self.model.status = "Flipped: hidden" } }
                    continue
                }
                if anchor.isTracked || !r.isNode(node, insideFrustumOf: pov) { lastSeen[id] = t; node.isHidden = false; continue }
                if t - (lastSeen[id] ?? t) > 2 { node.isHidden = true }
            }
        }

        func renderer(_ r: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
            guard let a = anchor as? ARImageAnchor else { return nil }
            let node = SCNNode()
            if a.referenceImage.name == "back" { backNode = node; return node }
            let size = a.referenceImage.physicalSize

            // teal outline hugging the card
            let outline = SCNPlane(width: size.width * 1.06, height: size.height * 1.06)
            outline.firstMaterial?.diffuse.contents = UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 0.35)
            let o = SCNNode(geometry: outline); o.eulerAngles.x = -.pi / 2
            node.addChildNode(o)

            // panel standing up behind the card's top edge, showing a live graph
            let pw: CGFloat = 0.14, ph: CGFloat = 0.09
            let panel = SCNPlane(width: pw, height: ph)
            panel.cornerRadius = 0.006
            let m = panel.firstMaterial!
            let i = Int(a.referenceImage.name ?? "0") ?? 0
            m.diffuse.contents = Panel.all[i % Panel.all.count].scene()
            m.diffuse.contentsTransform = SCNMatrix4Translate(SCNMatrix4MakeScale(1, -1, 1), 0, 1, 0) // SpriteKit is y-up
            m.isDoubleSided = true
            m.lightingModel = .constant
            let p = SCNNode(geometry: panel)
            p.position = SCNVector3(0, Float(ph / 2) + 0.005, -Float(size.height / 2) - 0.01)
            // card 1 = a real 3D chart standing on the card; the rest = flat panels
            if i % Panel.all.count == 0 { let c = Chart3D.node(); chart = c; node.addChildNode(c) } else { node.addChildNode(p) }

            nodes[a.identifier] = node
            DispatchQueue.main.async { self.model.status = "Pinned ✓" }
            return node
        }

        func renderer(_ r: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
            guard anchor is ARImageAnchor else { return }
            let shown = nodes.values.filter { !$0.isHidden }.count
            DispatchQueue.main.async { self.model.status = "\(shown) of \(self.model.cards.count) on the desk" }
        }
    }
}

// A live line graph (random walk) so the panel visibly updates.
final class GraphScene: SKScene {
    var values: [CGFloat] = Array(repeating: 0.5, count: 60)
    let line = SKShapeNode(), title = SKLabelNode(text: "Live · card 1")
    var last: TimeInterval = 0

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = UIColor(white: 1, alpha: 0.92)
        line.strokeColor = UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1)
        line.lineWidth = 6; line.lineJoin = .round
        addChild(line)
        title.fontName = "HelveticaNeue-Bold"; title.fontSize = 40
        title.fontColor = UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1)
        title.horizontalAlignmentMode = .left
        title.position = CGPoint(x: 30, y: size.height - 60)
        addChild(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ t: TimeInterval) {
        guard t - last > 0.08 else { return }
        last = t
        values.removeFirst()
        values.append(min(0.95, max(0.05, values.last! + .random(in: -0.07...0.07))))
        let p = CGMutablePath(), w = size.width - 60, h = size.height - 130
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: 30 + w * CGFloat(i) / CGFloat(values.count - 1), y: 30 + h * v)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        line.path = p
    }
}

// Which panel each taught card opens, in teaching order. Sample content for now.
struct Panel {
    let name: String
    let lines: [String]
    static let all = [
        Panel(name: "Live chart", lines: []),
        Panel(name: "Music", lines: ["[Song title]", "[Artist]", "⏮   ⏸   ⏭"]),
        Panel(name: "Calendar", lines: ["[Time] [Event]", "[Time] [Event]", "[Time] [Event]"]),
        Panel(name: "Notifications", lines: ["Messages: [Preview]", "GitHub: [Preview]", "Mail: [Preview]"]),
    ]
    func scene() -> SKScene {
        if lines.isEmpty { return GraphScene(size: CGSize(width: 700, height: 450)) }
        if name == "Calendar" { return CalendarScene(size: CGSize(width: 700, height: 450)) }
        let s = SKScene(size: CGSize(width: 700, height: 450))
        s.backgroundColor = UIColor(white: 1, alpha: 0.92)
        let ink = UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1)
        let title = SKLabelNode(text: name)
        title.fontName = "HelveticaNeue-Bold"; title.fontSize = 44; title.fontColor = UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1)
        title.horizontalAlignmentMode = .left; title.position = CGPoint(x: 30, y: 370)
        s.addChild(title)
        for (k, l) in lines.enumerated() {
            let n = SKLabelNode(text: l)
            n.fontName = "HelveticaNeue-Medium"; n.fontSize = 36; n.fontColor = ink
            n.horizontalAlignmentMode = .left; n.position = CGPoint(x: 30, y: 280 - CGFloat(k) * 80)
            s.addChild(n)
        }
        return s
    }
}

// 3D bar chart (sample data) sitting on the card. Real geometry, so you can walk around it.
enum Chart3D {
    static let data: [[Float]] = [[0.3, 0.5, 0.4, 0.8], [0.2, 0.6, 0.5, 0.7], [0.4, 0.3, 0.7, 0.9]]  // ponytail: sample, swap for real data
    static func node() -> SCNNode {
        let root = SCNNode()
        let teal = UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1)
        let colors = [teal, UIColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 1), UIColor(red: 0.77, green: 0.71, blue: 0.99, alpha: 1)]
        let gap: Float = 0.016, w: CGFloat = 0.011, maxH: Float = 0.08
        let base = SCNBox(width: 0.075, height: 0.002, length: 0.06, chamferRadius: 0.002)
        base.firstMaterial?.diffuse.contents = UIColor(white: 1, alpha: 0.85)
        let b = SCNNode(geometry: base); b.position.y = 0.001
        root.addChildNode(b)
        for (r, row) in data.enumerated() {
            for (c, v) in row.enumerated() {
                let h = CGFloat(v * maxH)
                let box = SCNBox(width: w, height: h, length: w, chamferRadius: 0.001)
                box.firstMaterial?.diffuse.contents = colors[r]
                box.firstMaterial?.lightingModel = .physicallyBased
                let n = SCNNode(geometry: box)
                n.position = SCNVector3(Float(c) * gap - 1.5 * gap, Float(h / 2) + 0.002, Float(r) * gap - gap)
                root.addChildNode(n)
            }
        }
        root.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 20)))  // slow turn until pinch lands
        return root
    }
}

// Today's and tomorrow's events from the iPhone calendar.
final class CalendarScene: SKScene {
    let store = EKEventStore()
    var last: TimeInterval = -100
    var labels: [SKLabelNode] = []

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = UIColor(white: 1, alpha: 0.92)
        let title = SKLabelNode(text: "Calendar")
        title.fontName = "HelveticaNeue-Bold"; title.fontSize = 44
        title.fontColor = UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1)
        title.horizontalAlignmentMode = .left; title.position = CGPoint(x: 30, y: 370)
        addChild(title)
        for k in 0..<4 {
            let n = SKLabelNode(text: k == 0 ? "Loading…" : "")
            n.fontName = "HelveticaNeue-Medium"; n.fontSize = 32
            n.fontColor = UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1)
            n.horizontalAlignmentMode = .left; n.position = CGPoint(x: 30, y: 290 - CGFloat(k) * 72)
            addChild(n); labels.append(n)
        }
        store.requestFullAccessToEvents { ok, _ in
            if !ok { DispatchQueue.main.async { self.labels[0].text = "Allow calendar in Settings" } }
            else { self.last = -100 }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ t: TimeInterval) {
        guard t - last > 60 else { return }
        last = t
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let now = Date(), cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now))!
        let events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }.prefix(4)
        let f = DateFormatter(); f.dateFormat = "EEE h:mm a"
        for (k, l) in labels.enumerated() {
            if k < events.count { let e = events[events.index(events.startIndex, offsetBy: k)]; l.text = "\(f.string(from: e.startDate))  \(e.title ?? "")" }
            else { l.text = k == 0 && events.isEmpty ? "Nothing coming up" : "" }
        }
    }
}
