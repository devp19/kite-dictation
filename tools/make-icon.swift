import AppKit

/// Draws Kite's icon layer and a sheet of her moods from the live shader. make-icon <folder>
@main enum MakeIcon {
    static func main() {
        let out = URL(filePath: CommandLine.arguments[1]), kite = Sprite()!
        // The icon: just her.
        let icon = canvas(1024, 1024)
        icon.draw(kite.image(Sprite.Look(time: 0.4, gaze: SIMD2(0.08, 0)), side: 2400)!, in: CGRect(x: -48, y: -39, width: 1098, height: 1098))
        save(icon, out.appending(path: "kite.png"))

        var looks: [Sprite.Look] = []
        for (squish, open, wave) in [(-0.3, 0, 0), (0.46, 0, 0), (-0.2, 0, 0), (0.05, 1, 0), (0, 1, 1), (0, 0.5, 0)] as [(Float, Float, Float)] {
            looks.append(Sprite.Look(time: Float(looks.count) / 5, squish: squish, open: open, wave: wave))
        }
        looks += [0.2, 0.6, 1].map { Sprite.Look(time: $0 * 3, level: $0, speaking: $0 > 0.5 ? 1 : 0, gaze: SIMD2(-0.8, -0.6), perk: $0 > 0.5 ? 0 : 1) }
        looks += [0.1, 0.8, 1.5].map { Sprite.Look(time: $0, thinking: 1) }
        let sheet = canvas(1800, 600)
        for (row, gray) in [(1, 0.95), (0, 0.12)] { sheet.setFillColor(CGColor(gray: gray, alpha: 1)); sheet.fill(CGRect(x: 0, y: row * 300, width: 1800, height: 300)) }
        for (i, look) in looks.enumerated() { sheet.draw(kite.image(look, side: 600)!, in: CGRect(x: i % 6 * 300, y: 300 - i / 6 * 300, width: 300, height: 300)) }
        save(sheet, out.appending(path: "moods.png"))
    }

    static func canvas(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        return c
    }

    static func save(_ c: CGContext, _ url: URL) {
        try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
    }
}
