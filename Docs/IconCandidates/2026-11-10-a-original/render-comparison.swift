import AppKit

// Presentation-only compositor. The generated icon masters remain unchanged.
let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let concepts: [(String, String, String, String)] = [
  ("01", "几何 A", "尖顶与实体直横梁", "01-geometric-a.png"),
  ("02", "折纸 A", "折面连接成完整 A", "02-origami-a.png"),
  ("03", "地图 A", "A 字形与地图查询", "03-map-a.png"),
  ("04", "路线 A", "方折路线与目的地", "04-route-a.png"),
  ("05", "门廊 A", "方形门洞与实体梁", "05-portal-a.png"),
  ("06", "叶形 A", "叶片与直桥相连", "06-leaf-a.png"),
  ("07", "负形 A", "徽章中的几何负形", "07-negative-a.png"),
  ("08", "双层 A", "实体 A 的错位叠层", "08-layered-a.png"),
  ("09", "字印 A", "宽脚衬线的字母印记", "09-serif-a.png"),
  ("10", "轨道 A", "几何字母与外部轨道", "10-orbit-a.png")
]
let width = 2100, height = 1260
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current?.imageInterpolation = .high
func rect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
  NSRect(x: x, y: CGFloat(height) - top - h, width: w, height: h)
}
func color(_ hex: UInt32) -> NSColor {
  NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func text(_ value: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat, _ hex: UInt32, _ weight: NSFont.Weight = .regular) {
  let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color(hex)]
  (value as NSString).draw(in: rect(x, top, 1700, size * 1.6), withAttributes: attrs)
}
func roundedImage(_ image: NSImage, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat) {
  NSGraphicsContext.saveGraphicsState()
  let r = rect(x, top, size, size)
  NSBezierPath(roundedRect: r, xRadius: size * 0.225, yRadius: size * 0.225).addClip()
  image.draw(in: r, from: .zero, operation: .copy, fraction: 1)
  NSGraphicsContext.restoreGraphicsState()
}
color(0xF3F3ED).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
text("DUOSEEK / ORIGINAL A MONOGRAMS", 64, 35, 16, 0x768479, .semibold)
text("寻朵 · 10 套原创 A 字图标", 64, 68, 48, 0x203C34, .semibold)
text("保留 A 字母与绿白气质 · 重新设计字形、横梁与构图", 64, 135, 22, 0x738076)
text("2026.11.10", 1840, 58, 20, 0x738076, .medium)
for (index, item) in concepts.enumerated() {
  let col = index % 5, row = index / 5
  let x = CGFloat(64 + col * 400), top = CGFloat(200 + row * 493)
  color(0xFFFEFA).setFill()
  NSBezierPath(roundedRect: rect(x, top, 372, 467), xRadius: 26, yRadius: 26).fill()
  guard let image = NSImage(contentsOf: folder.appendingPathComponent(item.3)) else {
    fatalError("Missing generated image: \(item.3)")
  }
  roundedImage(image, x + 34, top + 26, 304)
  text(item.0, x + 28, top + 349, 18, 0x819087, .semibold)
  text(item.1, x + 68, top + 344, 26, 0x203C34, .semibold)
  text(item.2, x + 28, top + 385, 18, 0x7B867D)
  roundedImage(image, x + 28, top + 418, 32)
  roundedImage(image, x + 74, top + 414, 40)
  text("小尺寸预览", x + 132, top + 422, 14, 0x8B958D)
}
text("10 个 A 字形方向 · 每套均有 1024 × 1024 PNG 原图", 64, 1211, 18, 0x738076)
NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
let output = folder.appendingPathComponent("comparison.png")
try png.write(to: output)
print(output.path)
