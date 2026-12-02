import AppKit

/// Menu bar glyph: a focus ring with a centre dot. Pure black on clear, so macOS tints it for light and dark bars.
func drawFocalGlyph(in r: NSRect) {
    NSColor.black.setStroke(); NSColor.black.setFill()
    let c = NSPoint(x: r.midX, y: r.midY), s = min(r.width, r.height)
    let ring = NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.36, y: c.y - s * 0.36, width: s * 0.72, height: s * 0.72))
    ring.lineWidth = s * 0.1; ring.stroke()
    NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.1, y: c.y - s * 0.1, width: s * 0.2, height: s * 0.2)).fill()
}
func focalTemplateIcon() -> NSImage {
    let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in drawFocalGlyph(in: r); return true }
    i.isTemplate = true; return i
}
