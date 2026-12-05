import AppKit
let W: CGFloat = 1024
let img = NSImage(size: NSSize(width: W, height: W))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
// 角丸の四角（macOS のアイコンの大きさ：824、角 185）
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.addPath(path); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [CGColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1), CGColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// 虫めがねの中：3 本の帯（消してよい・迷う・消さない）
let cx: CGFloat = 450, cy: CGFloat = 580, r: CGFloat = 230
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)); ctx.clip()
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06)); ctx.fill(CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
let bars: [(CGFloat, CGColor, CGFloat)] = [
    (cy + 95, CGColor(red: 0.30, green: 0.82, blue: 0.45, alpha: 1), 300),
    (cy - 5, CGColor(red: 1.00, green: 0.62, blue: 0.20, alpha: 1), 240),
    (cy - 105, CGColor(red: 0.55, green: 0.55, blue: 0.60, alpha: 1), 180),
]
for (y, c, w) in bars {
    ctx.setFillColor(c)
    ctx.addPath(CGPath(roundedRect: CGRect(x: cx - 160, y: y - 30, width: w, height: 60), cornerWidth: 30, cornerHeight: 30, transform: nil))
    ctx.fillPath()
}
ctx.restoreGState()
// ピンクの輪と柄
let pink = CGColor(red: 0.96, green: 0.36, blue: 0.62, alpha: 1)
ctx.setStrokeColor(pink); ctx.setLineWidth(54)
ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
ctx.setLineCap(.round); ctx.setLineWidth(84)
let a = CGFloat.pi / 4
ctx.move(to: CGPoint(x: cx + (r + 20) * cos(-a), y: cy + (r + 20) * sin(-a)))
ctx.addLine(to: CGPoint(x: cx + (r + 210) * cos(-a), y: cy + (r + 210) * sin(-a)))
ctx.strokePath()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
