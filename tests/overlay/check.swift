import AppKit

/// Draws Kite in every pose she can take and looks at the outermost pixels: anything there means she is cut off.
@main struct OverlayCheck {
    static func main() {
        guard let sprite = Sprite() else { print("no GPU"); exit(2) }
        let side = 256
        func edge(_ look: Sprite.Look) -> UInt8 {
            let data = sprite.image(look, side: side)!.dataProvider!.data! as Data
            var most: UInt8 = 0
            for i in 0..<side {
                for pixel in [i, side * (side - 1) + i, i * side, i * side + side - 1] { most = max(most, data[pixel * 4 + 3]) }
            }
            return most
        }
        var cut = 0
        for squish in stride(from: Float(-0.45), through: 0.61, by: 0.15) {
            for (name, wave, level, speaking, thinking) in [("still", 0, 0, 0, 0), ("listening", 0, 1, 0, 0), ("speaking", 0, 1, 1, 0), ("thinking", 0, 0, 0, 1), ("waving", 1, 0, 0, 0)] as [(String, Float, Float, Float, Float)] {
                var worst: UInt8 = 0
                for time in stride(from: Float(0), to: 40, by: 1.3) {
                    for gaze in [SIMD2<Float>(0, 0), [1, 0], [-1, 0], [0, 1]] {
                        var look = Sprite.Look()
                        (look.time, look.squish, look.gaze, look.wave) = (time, squish, gaze, wave)
                        (look.level, look.speaking, look.thinking) = (level, speaking, thinking)
                        worst = max(worst, edge(look))
                    }
                }
                if worst > 0 { cut += 1; print("  FAIL ", name, "squish", squish, "is cut off") }
            }
        }
        print(cut == 0 ? "All good" : "\(cut) poses cut off")
        exit(cut == 0 ? 0 : 1)
    }
}
