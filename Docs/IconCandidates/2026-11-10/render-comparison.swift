import AppKit

// Presentation-only compositor. The generated icon masters remain unchanged.
let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let concepts: [(String, String, String, String)] = [
  ("01", "花朵定位", "名字与定位的结合", "01-flower-pin.png"),
  ("02", "D 字罗盘", "简洁的字母方向标", "02-d-compass.png"),
  ("03", "旅宿之门", "抵达一处温暖的住所", "03-hotel-door.png"),
  ("04", "折叠地图", "直观的地图查找", "04-folded-map.png"),
  ("05", "月夜一窗", "安静的旅宿气质", "05-moon-window.png"),
  ("06", "寻字印章", "中文名称的记忆点", "06-seal.png"),
  ("07", "附近雷达", "围绕目的地发现", "07-nearby-radar.png"),
  ("08", "纸翼方向", "轻快的导航与出发", "08-paper-arrow.png"),
  ("09", "花形钥匙", "花朵与入住的联想", "09-flower-key.png"),
  ("10", "山水落点", "自然与探索的意境", "10-landscape.png")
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
text("DUOSEEK / ICON EXPLORATION", 64, 35, 16, 0x768479, .semibold)
text("寻朵 · 10 套图标提案", 64, 68, 48, 0x203C34, .semibold)
text("比较形状、配色与小尺寸辨识度 · 选择时直接回复编号", 64, 135, 22, 0x738076)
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
text("10 个独立方向 · 每套均有 1024 × 1024 PNG 原图", 64, 1211, 18, 0x738076)
NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
let output = folder.appendingPathComponent("comparison.png")
try png.write(to: output)
print(output.path)
