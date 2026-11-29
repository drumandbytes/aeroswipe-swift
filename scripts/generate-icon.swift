#!/usr/bin/swift
// Generates Resources/AppIcon.icns from an SF Symbol. Re-run after tweaking below.
import AppKit

let iconset = "Resources/AppIcon.iconset"

// Three workspace panels (the middle one focused) with the swiping hand in front of them.
func render(_ px: Int) -> Data? {
    let s = CGFloat(px)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()
    let radius = s * 0.22 // macOS squircle proportions
    let background = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: s, height: s), xRadius: radius, yRadius: radius)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.10, green: 0.62, blue: 0.55, alpha: 1), // teal
        NSColor(calibratedRed: 0.10, green: 0.37, blue: 0.62, alpha: 1), // blue
    ])?.draw(in: background, angle: -45)

    let panelW = s * 0.20, panelH = s * 0.46, gap = s * 0.045
    let left = (s - (3 * panelW + 2 * gap)) / 2
    for i in 0..<3 {
        let rect = NSRect(x: left + CGFloat(i) * (panelW + gap), y: s * 0.40, width: panelW, height: panelH)
        NSColor.white.withAlphaComponent(i == 1 ? 0.85 : 0.35).setFill()
        NSBezierPath(roundedRect: rect, xRadius: s * 0.035, yRadius: s * 0.035).fill()
    }

    let config = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    guard let hand = NSImage(systemSymbolName: "hand.draw.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
        FileHandle.standardError.write(Data("no SF Symbol named hand.draw.fill\n".utf8))
        exit(1)
    }
    let handRect = NSRect(x: (s - hand.size.width) / 2, y: s * 0.10, width: hand.size.width, height: hand.size.height)
    // a soft shadow so the white hand stays readable over the white panel
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.40, alpha: 0.55)
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    hand.draw(in: handRect)
    NSGraphicsContext.current?.restoreGraphicsState()

    image.unlockFocus()
    guard let tiff = image.tiffRepresentation else { return nil }
    return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
}

try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px)?.write(to: URL(fileURLWithPath: "\(iconset)/icon_\(name).png"))
}
print("Wrote \(iconset). Run: iconutil -c icns \(iconset) -o Resources/AppIcon.icns")
