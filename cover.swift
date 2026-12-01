import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let screen = CGDisplayBounds(CGMainDisplayID())
var rects: [CGRect] = []
for w in list where (w["kCGWindowLayer"] as? Int) == 0 && ((w["kCGWindowAlpha"] as? Double) ?? 1) > 0.5 {
    let b = w["kCGWindowBounds"] as! [String: CGFloat]
    rects.append(CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!))
}
var hit = 0, total = 0
for i in 0..<64 { for j in 0..<40 {
    let p = CGPoint(x: screen.minX + (CGFloat(i) + 0.5) * screen.width / 64, y: screen.minY + (CGFloat(j) + 0.5) * screen.height / 40)
    total += 1; if rects.contains(where: { $0.contains(p) }) { hit += 1 }
}}
print("windows", rects.count, "covered", Int(Double(hit) / Double(total) * 100), "%")
