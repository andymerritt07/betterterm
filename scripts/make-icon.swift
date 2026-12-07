import AppKit
// Renders the app icon: a terminal prompt on a deep blue-teal gradient with a network "link" accent.
let out = CommandLine.arguments[1]
for (size, name) in [(16,"16x16"),(32,"16x16@2x"),(32,"32x32"),(64,"32x32@2x"),(128,"128x128"),(256,"128x128@2x"),(256,"256x256"),(512,"256x256@2x"),(512,"512x512"),(1024,"512x512@2x")] {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - 2*inset, height: s - 2*inset)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(colors: [NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.25, alpha: 1), NSColor(calibratedRed: 0.02, green: 0.42, blue: 0.52, alpha: 1)])!.draw(in: path, angle: 60)
    // title bar dots
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        let d = s * 0.055
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + s * 0.08 + CGFloat(i) * d * 1.6, y: rect.maxY - s * 0.13, width: d, height: d)).fill()
    }
    let font = NSFont.monospacedSystemFont(ofSize: s * 0.30, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(calibratedRed: 0.45, green: 1.0, blue: 0.75, alpha: 1)]
    let str = NSAttributedString(string: ">_", attributes: attrs)
    let sz = str.size()
    str.draw(at: NSPoint(x: rect.minX + s * 0.12, y: rect.midY - sz.height / 2 - s * 0.04))
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.17, weight: .bold).applying(.init(paletteColors: [NSColor(calibratedRed: 0.55, green: 0.85, blue: 1, alpha: 1)]))
    if let sym = NSImage(systemSymbolName: "network", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        sym.draw(in: NSRect(x: rect.maxX - sym.size.width - s * 0.08, y: rect.minY + s * 0.08, width: sym.size.width, height: sym.size.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
