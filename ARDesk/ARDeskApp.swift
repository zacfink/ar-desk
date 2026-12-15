import SwiftUI
import ARKit
import SceneKit
import SpriteKit

@main
struct ARDeskApp: App {
    var body: some Scene { WindowGroup { ContentView().ignoresSafeArea() } }
}

// Card test: teach it one card, then a live graph panel stands on that card.
final class Model: ObservableObject {
    @Published var hasCard = FileManager.default.fileExists(atPath: Model.cardURL.path)
    @Published var status = ""
    static let cardURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("card.png")
    static let cardWidth: CGFloat = 0.0635          // poker card, metres. ponytail: fixed size, measure if tracking scale looks off
    weak var view: ARSCNView?
}

struct ContentView: View {
    @StateObject var model = Model()
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ARContainer(model: model)
                if !model.hasCard {
                    // frame showing what gets captured (centre 50% of the camera image's width)
                    let shown = max(geo.size.width, geo.size.height * 0.75)
                    let w = shown * 0.5
                    RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 3)
                        .frame(width: w, height: w * 88 / 63)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                VStack {
                    Spacer()
                    Text(model.hasCard ? model.status : "Lay a card flat, fill the frame")
                        .font(.headline).foregroundStyle(.white)
                        .padding(10).background(.black.opacity(0.5), in: Capsule())
                    Button(model.hasCard ? "New card" : "Use this card") {
                        if model.hasCard { try? FileManager.default.removeItem(at: Model.cardURL); model.hasCard = false; restart(model) }
                        else { capture(model) }
                    }
                    .font(.title3.bold()).padding(.horizontal, 28).padding(.vertical, 14)
                    .background(Color(red: 0.06, green: 0.46, blue: 0.43), in: Capsule()).foregroundStyle(.white)
                    .padding(.bottom, 40)
                }
            }
        }
    }
}

func capture(_ model: Model) {
    guard let frame = model.view?.session.currentFrame else { return }
    let img = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right)   // upright for portrait
    let e = img.extent
    let w = e.width * 0.5, h = w * 88 / 63
    let crop = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h)
    guard let cg = CIContext().createCGImage(img.cropped(to: crop), from: crop) else { return }
    try? UIImage(cgImage: cg).pngData()?.write(to: Model.cardURL)
    model.hasCard = true
    restart(model)
}

func restart(_ model: Model) {
    guard let view = model.view else { return }
    if model.hasCard, let ui = UIImage(contentsOfFile: Model.cardURL.path), let cg = ui.cgImage {
        let ref = ARReferenceImage(cg, orientation: .up, physicalWidth: Model.cardWidth)
        ref.name = "card"
        ref.validate { err in
            DispatchQueue.main.async {
                if let err { model.status = "Card too plain: \(err.localizedDescription)"; return }
                // World tracking keeps the panel where the card was when the card blurs out of recognition;
                // tracked images still follow the card when it moves.
                let c = ARWorldTrackingConfiguration()
                c.detectionImages = [ref]
                c.maximumNumberOfTrackedImages = 1
                view.session.run(c, options: [.resetTracking, .removeExistingAnchors])
                model.status = "Looking for your card…"
            }
        }
    } else {
        view.session.run(ARWorldTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
    }
}

struct ARContainer: UIViewRepresentable {
    let model: Model
    func makeCoordinator() -> Coord { Coord(model) }
    func makeUIView(context: Context) -> ARSCNView {
        let v = ARSCNView()
        v.delegate = context.coordinator
        v.automaticallyUpdatesLighting = true
        model.view = v
        restart(model)
        return v
    }
    func updateUIView(_ v: ARSCNView, context: Context) {}

    final class Coord: NSObject, ARSCNViewDelegate {
        let model: Model
        init(_ m: Model) { model = m }
        var cardNode: SCNNode?
        var lastSeen: TimeInterval = 0

        // Memory: the panel stays put while the card can't be recognized (blur, fast moves, looking away).
        // But if the card's spot is in view and steady for 2 s and still not recognized, the card is gone: hide.
        // ponytail: 2 s timeout guess, tune if it hides too eagerly or too late
        func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) {
            guard let node = cardNode, let view = r as? ARSCNView,
                  let anchor = view.anchor(for: node) as? ARImageAnchor else { return }
            if anchor.isTracked { lastSeen = t; node.isHidden = false; return }
            guard let pov = r.pointOfView, r.isNode(node, insideFrustumOf: pov) else { lastSeen = t; return }
            if t - lastSeen > 2, !node.isHidden {
                node.isHidden = true
                DispatchQueue.main.async { self.model.status = "Card gone. Put it back" }
            }
        }

        func renderer(_ r: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
            guard let a = anchor as? ARImageAnchor else { return nil }
            let node = SCNNode()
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
            m.diffuse.contents = GraphScene(size: CGSize(width: 700, height: 450))
            m.diffuse.contentsTransform = SCNMatrix4Translate(SCNMatrix4MakeScale(1, -1, 1), 0, 1, 0) // SpriteKit is y-up
            m.isDoubleSided = true
            m.lightingModel = .constant
            let p = SCNNode(geometry: panel)
            p.position = SCNVector3(0, Float(ph / 2) + 0.005, -Float(size.height / 2) - 0.01)
            node.addChildNode(p)

            cardNode = node
            DispatchQueue.main.async { self.model.status = "Pinned ✓ move the card" }
            return node
        }

        func renderer(_ r: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
            guard let a = anchor as? ARImageAnchor else { return }
            DispatchQueue.main.async { self.model.status = a.isTracked ? "Pinned ✓ move the card" : (node.isHidden ? "Card gone. Put it back" : "Holding position…") }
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
