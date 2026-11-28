// Turns the source artwork into a 1024x1024 macOS icon: crops the glossy tile,
// rounds its corners with transparency and fits it to Apple's 824pt icon grid.
// Usage: swift scripts/make_icon.swift <source.png> <out.png>
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("usage: make_icon.swift <source.png> <out.png>")
}
// Tile bounds in the 1536x1024 source artwork.
let crop = CGRect(x: 377, y: 137, width: 768, height: 768)
guard let tile = cg.cropping(to: crop) else { fatalError("crop failed") }

let size = 1024, body: CGFloat = 824, inset = (CGFloat(size) - body) / 2
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: inset, y: inset, width: body, height: body)
let path = CGPath(roundedRect: rect, cornerWidth: body * 0.225, cornerHeight: body * 0.225, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(path); ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(tile, in: rect.insetBy(dx: -6, dy: -6)) // slight overscan hides the tile's dark rim
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2])")
