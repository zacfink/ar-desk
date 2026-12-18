// Draws the app icon (Mac AppIcon.icns, iPhone AppIcon.appiconset): letter-dot style (white "A." for AR Desk / the Ace) over fanned cards and a glowing panel.
import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
// `icon.swift out.png ios`: full-bleed square for iOS (the system rounds it); otherwise the Mac's rounded tile
let ios = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "ios"
if ios { ctx.translateBy(x: S / 2, y: S / 2); ctx.scaleBy(x: S / 824, y: S / 824); ctx.translateBy(x: -S / 2, y: -S / 2) }
let r = CGRect(x: 0, y: 0, width: S, height: S).insetBy(dx: 100, dy: 100)
let shape = ios ? NSBezierPath(rect: r) : NSBezierPath(roundedRect: r, xRadius: 185, yRadius: 185)
shape.addClip()
NSGradient(colors: [NSColor(red: 0.03, green: 0.20, blue: 0.20, alpha: 1), NSColor(red: 0.02, green: 0.08, blue: 0.10, alpha: 1)])!
    .draw(in: shape, angle: -90)
// glowing AR panel floating above the cards
let panel = NSBezierPath(roundedRect: CGRect(x: 300, y: 560, width: 424, height: 250), xRadius: 30, yRadius: 30)
ctx.setShadow(offset: .zero, blur: 70, color: NSColor(red: 0.36, green: 0.9, blue: 0.8, alpha: 0.9).cgColor)
NSColor(red: 0.36, green: 0.9, blue: 0.8, alpha: 0.28).setFill(); panel.fill()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
NSColor(red: 0.36, green: 0.9, blue: 0.8, alpha: 0.8).setStroke(); panel.lineWidth = 6; panel.stroke()
// fanned cards on the desk
for (a, dx) in [(-14.0, -120.0), (0.0, 0.0), (14.0, 120.0)] {
    ctx.saveGState()
    ctx.translateBy(x: 512 + dx, y: 300); ctx.rotate(by: CGFloat(a) * .pi / 180)
    let c = NSBezierPath(roundedRect: CGRect(x: -95, y: -132, width: 190, height: 264), xRadius: 20, yRadius: 20)
    NSColor(white: 1, alpha: dx == 0 ? 0.22 : 0.12).setFill(); c.fill()
    NSColor(white: 1, alpha: 0.35).setStroke(); c.lineWidth = 4; c.stroke()
    ctx.restoreGState()
}
// letter + dot
let font = NSFont(name: "SpaceGrotesk-Bold", size: 380) ?? NSFont.systemFont(ofSize: 380, weight: .heavy)
let a = NSAttributedString(string: "A", attributes: [.font: font, .foregroundColor: NSColor.white])
let sz = a.size()
a.draw(at: CGPoint(x: 512 - sz.width / 2 - 40, y: 300 - sz.height / 2 + 30))
NSColor(red: 0.36, green: 0.9, blue: 0.8, alpha: 1).setFill()
NSBezierPath(ovalIn: CGRect(x: 512 + sz.width / 2 - 20, y: 300 - sz.height / 2 + 30 + sz.height * 0.12, width: 70, height: 70)).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
