// Робить іконку macOS із квадратного арту: тіло 824×824 (шаблон Apple) з безперервним
// закругленням і м'якою тінню на прозорому полотні 1024, плюс AppIcon.appiconset.
// Запуск: swift Tools/make-icon.swift <art.png> <App/Assets.xcassets>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count == 3, let art = NSImage(contentsOfFile: args[1]),
      let artCG = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("usage: make-icon.swift <art.png> <Assets.xcassets>"); exit(1)
}
let assets = URL(fileURLWithPath: args[2])
let set = assets.appendingPathComponent("AppIcon.appiconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px) / 1024
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let body = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: body, xRadius: 185.4 * s, yRadius: 185.4 * s).cgPath
    // Тінь (лише на більших розмірах помітна).
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 20 * s,
                  color: NSColor.black.withAlphaComponent(0.3).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()
    // Арт усередині маски.
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.draw(artCG, in: body)
    ctx.restoreGState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try! render(px).write(to: set.appendingPathComponent(name))
        images.append(["size": "\(pt)x\(pt)", "idiom": "mac", "filename": name, "scale": "\(scale)x"])
    }
}
try! render(1024).write(to: set.deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("AppIcon-1024.png"))
let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.appendingPathComponent("Contents.json"))
try! JSONSerialization.data(withJSONObject: ["info": ["version": 1, "author": "xcode"]], options: .prettyPrinted)
    .write(to: assets.appendingPathComponent("Contents.json"))
print("ok → \(set.path)")
