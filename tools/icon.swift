// Fa la icona de l'app a partir de Logo.png. Ús: swift tools/icon.swift Logo.png carpeta.iconset
// El logo té el fons blanc: retallem el quadrat arrodonit perquè les cantonades siguin transparents.
import AppKit

let logo = NSImage(contentsOfFile: CommandLine.arguments[1])!
let source = logo.cgImage(forProposedRect: nil, context: nil, hints: nil)!

/// Vora del quadrat fosc: la primera columna, des de l'esquerra, que no és blanca a mitja alçada.
func tileInset() -> CGFloat {
    let rep = NSBitmapImageRep(cgImage: source)
    let y = rep.pixelsHigh / 2
    for x in 0..<rep.pixelsWide / 2 {
        if let c = rep.colorAt(x: x, y: y), c.brightnessComponent < 0.5 { return CGFloat(x) / CGFloat(rep.pixelsWide) }
    }
    return 0.1
}
let inset = tileInset()

func draw(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.interpolationQuality = .high
    let s = CGFloat(size), side = s * (1 - 2 * inset)
    // Mateixa proporció de cantonada que el logo (~23 % del costat).
    c.addPath(CGPath(roundedRect: CGRect(x: s * inset, y: s * inset, width: side, height: side),
                     cornerWidth: side * 0.225, cornerHeight: side * 0.225, transform: nil))
    c.clip()
    c.draw(source, in: CGRect(x: 0, y: 0, width: s, height: s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try draw(points * scale).write(to: folder.appendingPathComponent(name))
    }
}
try draw(48).write(to: folder.appendingPathComponent("icon_48.png"))
