import AppKit

let output = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
let outer = NSBezierPath(roundedRect: NSRect(x: 42, y: 42, width: 940, height: 940), xRadius: 210, yRadius: 210)
NSGradient(colors: [NSColor(calibratedRed: 0.05, green: 0.35, blue: 0.85, alpha: 1),
                    NSColor(calibratedRed: 0.20, green: 0.65, blue: 0.94, alpha: 1),
                    NSColor(calibratedRed: 0.44, green: 0.32, blue: 0.88, alpha: 1)])!.draw(in: outer, angle: 35)
let plate = NSBezierPath(roundedRect: NSRect(x: 204, y: 204, width: 616, height: 616), xRadius: 132, yRadius: 132)
let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
shadow.shadowBlurRadius = 35; shadow.shadowOffset = NSSize(width: 0, height: -18)
NSGraphicsContext.saveGraphicsState(); shadow.set()
NSColor.white.withAlphaComponent(0.17).setFill(); plate.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: NSColor.white.withAlphaComponent(0.43), ending: NSColor.white.withAlphaComponent(0.04))!.draw(in: plate, angle: 70)
NSColor.white.withAlphaComponent(0.64).setStroke(); plate.lineWidth = 5; plate.stroke()
let inner = NSBezierPath(roundedRect: NSRect(x: 268, y: 268, width: 488, height: 488), xRadius: 85, yRadius: 85)
NSColor.white.withAlphaComponent(0.08).setFill(); inner.fill()
NSColor.white.withAlphaComponent(0.28).setStroke(); inner.lineWidth = 3; inner.stroke()
for i in 0..<5 {
    let p = CGFloat(336 + i * 88)
    let pins = NSBezierPath()
    pins.move(to: NSPoint(x: p, y: 158)); pins.line(to: NSPoint(x: p, y: 188))
    pins.move(to: NSPoint(x: p, y: 836)); pins.line(to: NSPoint(x: p, y: 866))
    pins.move(to: NSPoint(x: 158, y: p)); pins.line(to: NSPoint(x: 188, y: p))
    pins.move(to: NSPoint(x: 836, y: p)); pins.line(to: NSPoint(x: 866, y: p))
    NSColor.white.withAlphaComponent(0.70).setStroke(); pins.lineWidth = 15; pins.lineCapStyle = .round; pins.stroke()
}
let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 170, weight: .bold), .foregroundColor: NSColor.white]
let name = "reZ" as NSString
let size = name.size(withAttributes: attrs)
name.draw(at: NSPoint(x: (1024 - size.width) / 2, y: 422), withAttributes: attrs)
let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 42, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.80), .kern: 10]
let subtitle = "CPU" as NSString
let subtitleSize = subtitle.size(withAttributes: small)
subtitle.draw(at: NSPoint(x: (1024 - subtitleSize.width) / 2, y: 355), withAttributes: small)
image.unlockFocus()
guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: output))
