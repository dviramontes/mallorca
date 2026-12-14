// Render the ASCII island with the editor's bundled JetBrains Mono.
// Run with just icon. The optional second argument exports outlined SVG.
import CoreText
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func hex(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 0xff) / 255.0,
            green: CGFloat((h >> 8) & 0xff) / 255.0,
            blue: CGFloat(h & 0xff) / 255.0,
            alpha: a)
}

let fontURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("JetBrainsMono-Regular.ttf")
let face = CGFont(CGDataProvider(url: fontURL as CFURL)!)!
let font = CTFontCreateWithGraphicsFont(face, 1000, nil, nil)
let night: UInt32 = 0x141923
let mint: UInt32 = 0x5cf3c3
let amber: UInt32 = 0xffbe5a
let foam: UInt32 = 0x39cde7
let sand: UInt32 = 0xffe3bb

// Position by ink bounds so slashes meet across rows and the asterisk sits
// above the horizon. All shapes come from the font, including the waves.
struct Ink {
    let path: CGPath
    let color: UInt32
    let weight: CGFloat
}

func island(size: Int) -> [Ink] {
    var ink: [Ink] = []
    let small = size <= 32
    func stamp(_ char: Unicode.Scalar, _ x: CGFloat, _ y: CGFloat,
               _ width: CGFloat, _ height: CGFloat, _ color: UInt32) {
        var code = UniChar(char.value), glyph = CGGlyph()
        precondition(CTFontGetGlyphsForCharacters(font, &code, &glyph, 1))
        let outline = CTFontCreatePathForGlyph(font, glyph, nil)!
        let box = outline.boundingBoxOfPath
        let sx = width / box.width, sy = height / box.height
        var t = CGAffineTransform(a: sx, b: 0, c: 0, d: -sy,
                                  tx: x - sx * box.midX, ty: y + sy * box.midY)
        ink.append(Ink(path: outline.copy(using: &t)!, color: color,
                       weight: size == 16 ? 34 : small ? 20 : size == 64 ? 10 : 5))
    }
    // A palm made of two fans of slash, pipe and backslash.
    let center: CGFloat = 389
    stamp("\\", center - 100, 272, 185, 137, mint)
    stamp("|", center, 235, 37, 196, mint)
    stamp("/", center + 100, 272, 185, 137, mint)
    stamp("/", center - 97, 411, 182, 139, mint)
    stamp("\\", center + 97, 411, 182, 139, mint)
    stamp("-", center - 166, 339, 228, 37, mint)
    stamp("-", center + 166, 339, 228, 37, mint)
    stamp("|", center, 506, 45, 331, sand)
    stamp("*", 789, 241, small ? 163 : 150, small ? 173 : 158, amber)
    stamp("_", center, 674, 375, 37, sand)
    if small {
        for x: CGFloat in [285, 512, 739] { stamp("~", x, 813, 193, 65, foam) }
    } else {
        for x: CGFloat in [174, 343, 512, 681, 850] { stamp("~", x, 796, 145, 56, foam) }
        for x: CGFloat in [680, 849] { stamp("~", x, 675, 145, 56, foam) }
        stamp("+", 752, 490, 59, 59, sand)
        stamp(".", 855, 425, 26, 26, foam)
    }
    return ink
}

func drawIcon(_ ctx: CGContext, size: Int) {
    ctx.setFillColor(hex(night))
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    ctx.setLineJoin(.round)
    for part in island(size: size) {
        ctx.setFillColor(hex(part.color))
        ctx.setStrokeColor(hex(part.color))
        ctx.setLineWidth(part.weight)
        ctx.addPath(part.path)
        ctx.drawPath(using: .fillStroke)
    }
}

// Margin between the canvas edge and the icon body, per canvas size, measured
// off /System/Applications/Utilities/Terminal.app's icns: 824 of 1024, and a
// pixel or two of slack at the sizes too small to spare one.
let margins: [Int: CGFloat] = [16: 1, 32: 3, 64: 6, 128: 12, 256: 25, 512: 50, 1024: 100]

// The corner Apple actually draws is not a circular arc: it is a continuous
// curve that starts bending well before the arc would. Tracing the alpha edge
// of Terminal's, Notes' and Finder's icns (identical to the pixel, all three)
// and fitting a superellipse corner |dx/R|^n + |dy/R|^n = 1 lands on R = 0.3013
// of the body and n = 2.85, within 1.1px rms across the whole edge. A circular
// radius of 185.4, which is what the grid documents, is 3x worse and reads
// visibly tighter at the corners.
let cornerBoxRatio: CGFloat = 0.3013
let cornerExponent: CGFloat = 2.85

func squirclePath(in rect: CGRect) -> CGPath {
    let R = min(rect.width, rect.height) * cornerBoxRatio
    let steps = 96
    // one corner quadrant, from the axis to the diagonal, as (u, v) in 0...1
    let quadrant: [(CGFloat, CGFloat)] = (0...steps).map { i in
        let t = CGFloat(i) / CGFloat(steps) * .pi / 2
        return (pow(cos(t), 2 / cornerExponent), pow(sin(t), 2 / cornerExponent))
    }
    // corner centres and the (u, v) -> offset mapping that walks each corner
    // counter-clockwise into the next edge
    let corners: [(CGPoint, (CGFloat, CGFloat) -> CGPoint)] = [
        (CGPoint(x: rect.maxX - R, y: rect.maxY - R), { CGPoint(x:  $0 * R, y:  $1 * R) }),
        (CGPoint(x: rect.minX + R, y: rect.maxY - R), { CGPoint(x: -$1 * R, y:  $0 * R) }),
        (CGPoint(x: rect.minX + R, y: rect.minY + R), { CGPoint(x: -$0 * R, y: -$1 * R) }),
        (CGPoint(x: rect.maxX - R, y: rect.minY + R), { CGPoint(x:  $1 * R, y: -$0 * R) }),
    ]
    let points = corners.flatMap { centre, offset in
        quadrant.map { u, v in
            CGPoint(x: centre.x + offset(u, v).x, y: centre.y + offset(u, v).y)
        }
    }
    let path = CGMutablePath()
    path.move(to: points[0])
    path.addLines(between: Array(points.dropFirst()))
    path.closeSubpath()
    return path
}

func makeImage(size: Int) -> CGImage {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high

    let canvas = CGFloat(size)
    let m = margins[size] ?? (canvas * 100.0 / 1024.0).rounded()
    let body = CGRect(x: m, y: m, width: canvas - 2 * m, height: canvas - 2 * m)
    let shape = squirclePath(in: body)

    // Fill the body opaquely to cast the shadow, then draw the scene over it.
    // Below 256px Apple's icons carry no shadow — there is no room for one.
    if size >= 256 {
        ctx.setShadow(offset: CGSize(width: 0, height: -canvas * 0.008),
                      blur: canvas * 0.010,
                      color: CGColor(gray: 0, alpha: 0.32))
        ctx.addPath(shape); ctx.setFillColor(hex(0x1a1a1a)); ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
    }

    // clip everything to the rounded square to keep the edges clean
    ctx.addPath(shape); ctx.clip()
    // flip to SVG-style y-down coords, then scale the 1024 scene into the body
    ctx.translateBy(x: body.minX, y: body.maxY)
    ctx.scaleBy(x: body.width / 1024.0, y: -body.height / 1024.0)
    drawIcon(ctx, size: size)
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let args = CommandLine.arguments
guard args.count >= 2 else { fputs("usage: swift render_icon.swift <out.iconset>\n", stderr); exit(1) }
let outDir = URL(fileURLWithPath: args[1], isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, px) in specs {
    let img = makeImage(size: px)
    writePNG(img, to: outDir.appendingPathComponent(name))
    print("wrote \(name) (\(px)px)")
}

// Outline the same glyphs for displays without the bundled font installed.
func svgPath(_ ink: Ink) -> String {
    var d = ""
    ink.path.applyWithBlock { pointer in
        let element = pointer.pointee
        func point(_ i: Int) -> String {
            let p = element.points[i]
            return String(format: "%.2f %.2f ", locale: Locale(identifier: "en_US_POSIX"), Double(p.x), Double(p.y))
        }
        switch element.type {
        case .moveToPoint: d += "M" + point(0)
        case .addLineToPoint: d += "L" + point(0)
        case .addQuadCurveToPoint: d += "Q" + point(0) + point(1)
        case .addCurveToPoint: d += "C" + point(0) + point(1) + point(2)
        case .closeSubpath: d += "Z"
        @unknown default: fatalError("Unknown path element")
        }
    }
    let color = String(format: "#%06x", ink.color)
    return #"<path fill="\#(color)" stroke="\#(color)" stroke-width="\#(ink.weight)" d="\#(d)"/>"#
}

if args.count > 2 {
    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" stroke-linejoin="round">
    <title>Mallorca — ASCII island in JetBrains Mono</title>
    <!-- Generated by render_icon.swift from the bundled font. -->
    <rect width="1024" height="1024" rx="260" fill="#141923"/>
    \(island(size: 1024).map(svgPath).joined(separator: "\n"))
    </svg>
    """
    try svg.write(toFile: args[2], atomically: true, encoding: .utf8)
}

// The text lockup retains the font's natural fixed advance for every cell.
if args.count > 3 {
    let rows = [
        #"   \|/    *  "#,
        #"  --+--      "#,
        #"   /|\   + . "#,
        #"    |        "#,
        #"  __|__  ~~~ "#,
        #" ~~~~~~~~~~~ "#,
        #"             "#,
        #"  mallorca   "#,
    ]
    let folder = URL(fileURLWithPath: args[3], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try (rows.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("mallorca.txt"), atomically: true, encoding: .utf8)
    let mono = CTFontCreateWithGraphicsFont(face, 112, nil, nil)
    let ctx = CGContext(data: nil, width: 1120, height: 1120, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(hex(night))
    ctx.fill(CGRect(x: 0, y: 0, width: 1120, height: 1120))
    for (r, row) in rows.enumerated() {
        for (c, scalar) in row.unicodeScalars.enumerated() {
            var code = UniChar(scalar.value), glyph = CGGlyph()
            precondition(CTFontGetGlyphsForCharacters(mono, &code, &glyph, 1))
            let color = r == 7 ? 0xf0f0ee : scalar == "*" ? amber : scalar == "~" || scalar == "." ? foam : r < 3 && c < 7 ? mint : sand
            ctx.setFillColor(hex(color))
            var pos = CGPoint(x: 560 + (CGFloat(c) - (r == 7 ? 6 : 6.5)) * 67.2, y: 900 - CGFloat(r) * 110)
            CTFontDrawGlyphs(mono, &glyph, &pos, 1, ctx)
        }
    }
    writePNG(ctx.makeImage()!, to: folder.appendingPathComponent("mallorca.png"))
}
