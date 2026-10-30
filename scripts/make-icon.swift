// Dessine l'icône de Lucarne (1024 × 1024) : l'encoche, comme une lucarne, laisse entrer
// un rayon de lumière chaude sur un fond clair.
// Usage : swift scripts/make-icon.swift Resources/AppIcon.png (ou ./scripts/make-icon.sh)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

/// Super-ellipse proche du « squircle » des icônes macOS.
func squircle(in rect: CGRect, exponent: Double = 5) -> CGPath {
    let path = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2
    for i in 0...720 {
        let t = Double(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let point = CGPoint(x: rect.midX + pow(abs(c), 2 / exponent) * a * (c < 0 ? -1 : 1),
                            y: rect.midY + pow(abs(s), 2 / exponent) * b * (s < 0 ? -1 : 1))
        i == 0 ? path.move(to: point) : path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

/// L'encoche, collée au bord haut (y vers le haut), avec ses petites « oreilles » concaves.
func notch(centerX: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, radius: CGFloat, ear: CGFloat) -> CGPath {
    let left = centerX - width / 2, right = centerX + width / 2, bottom = top - height
    let path = CGMutablePath()
    path.move(to: CGPoint(x: left - ear, y: top))
    path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: left, y: bottom), radius: ear)
    path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
    path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: top), radius: radius)
    path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right + ear, y: top), radius: ear)
    path.addLine(to: CGPoint(x: right + ear, y: top + 40))
    path.addLine(to: CGPoint(x: left - ear, y: top + 40))
    path.closeSubpath()
    return path
}

let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Fond : squircle (grille macOS, 824 px de contenu centrés) avec une ombre portée discrète.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = squircle(in: tile)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.28))
ctx.addPath(tilePath)
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient([color(0xFFFFFF), color(0xE9E5DD)]), start: CGPoint(x: 512, y: tile.maxY),
                       end: CGPoint(x: 512, y: tile.minY), options: [])

// Le rayon de lumière qui tombe de l'encoche.
let notchWidth: CGFloat = 280, notchHeight: CGFloat = 92
let beamTop = tile.maxY - notchHeight
let beam = CGMutablePath()
beam.move(to: CGPoint(x: 512 - notchWidth / 2 + 30, y: beamTop + 10))
beam.addLine(to: CGPoint(x: 512 + notchWidth / 2 - 30, y: beamTop + 10))
beam.addLine(to: CGPoint(x: 830, y: 230))
beam.addLine(to: CGPoint(x: 194, y: 230))
beam.closeSubpath()
ctx.saveGState()
ctx.addPath(beam)
ctx.clip()
ctx.drawRadialGradient(gradient([color(0xFFB443, 0.75), color(0xFFC86B, 0.25), color(0xFFD9A0, 0)], [0, 0.55, 1]),
                       startCenter: CGPoint(x: 512, y: beamTop), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: beamTop), endRadius: 640, options: [])
ctx.restoreGState()

// La flaque de lumière au sol.
ctx.saveGState()
ctx.translateBy(x: 512, y: 262)
ctx.scaleBy(x: 1, y: 0.16)
ctx.drawRadialGradient(gradient([color(0xFFB443, 0.35), color(0xFFB443, 0)]), startCenter: .zero, startRadius: 0,
                       endCenter: .zero, endRadius: 330, options: [])
ctx.restoreGState()

// L'encoche.
ctx.addPath(notch(centerX: 512, top: tile.maxY, width: notchWidth, height: notchHeight, radius: 46, ear: 22))
ctx.setFillColor(color(0x121212))
ctx.fillPath()
ctx.restoreGState()

let image = ctx.makeImage()!
let url = URL(fileURLWithPath: output)
let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
CGImageDestinationFinalize(destination)
print("Icône : \(url.path)")
