// Dibuixa la icona de l'app (el logo de Logo.png refet en vectors, perquè es vegi nítida a qualsevol mida).
// Ús: tools/icon.sh  (fa Resources/AppIcon.icns i docs/icona.png)
//     swift tools/icon.swift carpeta.iconset docs/icona.png
import AppKit

// Mides en una graella de 2000 × 2000, preses de Logo.png.
let grid: CGFloat = 2000
let tile = CGRect(x: 200, y: 200, width: 1600, height: 1600)
let corner: CGFloat = 360
let barWidth: CGFloat = 150
/// Centre horitzontal, part de dalt i part de baix de cada barra (de dalt a baix, com a Logo.png).
let bars: [(x: CGFloat, top: CGFloat, bottom: CGFloat)] = [
    (560, 770, 1229), (780, 620, 1379), (1000, 500, 1499), (1220, 690, 1309), (1440, 830, 1169),
]
let dark = CGColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1)      // #1D1D1F
let light = CGColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1)     // #F5F5F7
let blue = CGColor(srgbRed: 0.039, green: 0.518, blue: 1, alpha: 1)          // #0A84FF

func draw(_ size: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(size) / grid
    c.scaleBy(x: k, y: k)
    // La graella va de dalt a baix; Core Graphics, de baix a dalt.
    c.translateBy(x: 0, y: grid)
    c.scaleBy(x: 1, y: -1)
    c.setShouldAntialias(true)

    c.addPath(CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil))
    c.setFillColor(dark)
    c.fillPath()

    for (i, bar) in bars.enumerated() {
        let rect = CGRect(x: bar.x - barWidth / 2, y: bar.top, width: barWidth, height: bar.bottom - bar.top)
        c.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
        c.setFillColor(i == 2 ? blue : light)
        c.fillPath()
    }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try draw(points * scale).write(to: folder.appendingPathComponent(name))
    }
}
if CommandLine.arguments.count > 2 {
    try draw(512).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
