import AppKit
import Metal
import QuartzCore

/// Kite: a small cloud. One shader draws the live one, the startup animation and the app icon
/// (tools/make-icon.swift), so they are always the same Kite.
struct Sprite: Sendable {
    /// Matches `Look` in the shader.
    struct Look: Sendable {
        var time: Float = 0
        var level: Float = 0                     // loudness, 0...1
        var thinking: Float = 0, speaking: Float = 0
        var squish: Float = 0                    // above 0 flatter and wider, below 0 taller and thinner
        var body: Float = 1                      // her size
        var open: Float = 1                      // eyes: 0 shut, 1 open
        var pixel: Float = 0.01                  // size of a pixel, for antialiasing
        var gaze: SIMD2<Float> = .zero           // where she looks, -1...1, y up
        var wave: Float = 0                      // a puff comes out and waves
        var perk: Float = 0                      // stretches up to listen
    }

    private let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
    /// Waiting for a drawable can block, so it never happens on the main thread.
    private let painter = DispatchQueue(label: "sprite", qos: .userInteractive)
    private let busy = DispatchSemaphore(value: 1)

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "cover")
        d.fragmentFunction = library.makeFunction(name: "sprite")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    func layer(size: CGFloat) -> CAMetalLayer {
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.isOpaque = false
        layer.framebufferOnly = true
        layer.bounds.size = CGSize(width: size, height: size)
        return layer
    }

    /// Skips the frame if the last one is still waiting for the display.
    func draw(_ look: Look, on layer: CAMetalLayer) {
        guard busy.wait(timeout: .now()) == .success else { return }
        nonisolated(unsafe) let layer = layer // CAMetalLayer vends drawables from any thread
        painter.async {
            defer { busy.signal() }
            autoreleasepool {
                guard let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
                encode(look, into: drawable.texture, buffer)
                buffer.present(drawable)
                buffer.commit()
            }
        }
    }

    func image(_ look: Look, side: Int) -> CGImage? {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: side, height: side, mipmapped: false)
        t.usage = .renderTarget
        t.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: t), let buffer = queue.makeCommandBuffer() else { return nil }
        encode(look, into: texture, buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var pixels = Data(count: side * side * 4)
        pixels.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGDataProvider(data: pixels as CFData).flatMap {
            CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: $0,
                    decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    private func encode(_ look: Look, into texture: MTLTexture, _ buffer: MTLCommandBuffer) {
        var look = look
        look.pixel = 2 / Float(texture.width)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(pipeline)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// A tiny ray marcher: a real 3D body, so it can turn, squash and flow in one smooth skin.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Look { float time, level, thinking, speaking, squish, body, open, pixel; float2 gaze; float wave, perk; };
    struct Spot { float4 position [[position]]; float2 p; };

    vertex Spot cover(uint i [[vertex_id]]) {
        float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
        return { float4(p, 0, 1), p };
    }

    static float egg(float3 p, float3 r) {
        float k0 = length(p / r), k1 = length(p / (r * r));
        return k0 * (k0 - 1) / max(k1, 1e-4);
    }
    static float egg(float2 p, float2 r) { return egg(float3(p, 0), float3(r, 1)); }
    static float melt(float a, float b, float k) {               // smooth union
        float h = max(k - abs(a - b), 0.0) / k;
        return min(a, b) - h * h * k * 0.25;
    }
    static float limb(float3 p, float3 a, float3 b, float ra, float rb) {
        float3 d = b - a; float u = saturate(dot(p - a, d) / dot(d, d));
        return length(p - a - d * u) - mix(ra, rb, u);
    }

    // Five puffs that drift on their own and melt together. They swell with a voice, one after the other,
    // and roll around each other in thought.
    static float skin(float3 p, constant Look &k) {
        float t = k.time, roll = k.thinking, loud = k.level * (0.4 + 0.6 * k.speaking);
        p.x -= (0.030 * sin(t * 1.3) + roll * 0.05 * sin(t * 2.6)) * (p.y + 0.5);              // the top lags behind
        #define DRIFT(a, b, c) float3(0.022 * sin(t * a + c), 0.020 * sin(t * b + c * 2.0), 0)
        #define SWELL(c) (1.0 + 0.09 * loud * (0.5 + 0.5 * sin(t * 9.0 - c)) + 0.012 * sin(t * 1.7 + c))
        float3 spin = float3(0.10 * sin(t * 3.0), 0.045 * cos(t * 3.0), 0) * roll;
        float d = egg(p - float3(0, -0.17, 0), float3(0.51, 0.30, 0.37) * SWELL(0.0));
        d = melt(d, length(p - float3(-0.35, -0.20, 0.02) - DRIFT(1.1, 0.8, 1.0)) - 0.250 * SWELL(1.0), 0.125);
        d = melt(d, length(p - float3(0.37, -0.19, 0.02) - DRIFT(0.9, 1.2, 4.0)) - 0.262 * SWELL(4.0), 0.125);
        d = melt(d, length(p - float3(-0.15, 0.13, 0) - DRIFT(0.8, 1.1, 2.0) - spin) - 0.295 * SWELL(2.0), 0.125);
        d = melt(d, length(p - float3(0.20, 0.07, 0) - DRIFT(1.2, 0.9, 3.0) + spin) - 0.255 * SWELL(3.0), 0.125);
        if (k.wave > 0.01) d = melt(d, length(p - mix(float3(0.40, -0.05, 0.05), float3(0.62, 0.17 + 0.05 * sin(t * 11), 0.08), k.wave)) - 0.125, 0.22);   // a puff says hello
        return -melt(-d, p.y + 0.50, 0.20);
    }

    fragment float4 sprite(Spot in [[stage_in]], constant Look &k [[buffer(0)]]) {
        const float reach = 0.84, floor = -0.56;
        float t = k.time, px = k.pixel * reach;
        float2 p = in.p * reach + float2(0, -0.02);
        // Keeps her volume: flatter is wider. Breathes, stretches to listen, bounces with a voice.
        float flat = clamp(k.squish + 0.018 * sin(t * 2.1) + k.level * 0.075 * sin(t * 12) - 0.07 * k.perk, -0.45, 0.6);
        float grown = max(k.body, 0.001), exists = smoothstep(0.02, 0.10, k.body);
        // Splatting, stretching or waving can take more room than the picture has. Then she is drawn a little smaller, never cut off.
        float wide = mix(0.72, 0.86, k.wave) * (1 + 0.8 * flat) * grown, tall = 1.10 * (1 - flat) * grown;
        float fit = max(1.0, max(wide / 0.82, tall / 1.36));
        p = float2(p.x, p.y - floor) * fit + float2(0, floor); px *= fit;
        float2 b = float2(p.x / (1 + 0.8 * flat), (p.y - floor) / (1 - flat)) / grown; b.y += floor;

        float yaw = k.gaze.x * 0.42 + k.thinking * 0.18 * sin(t * 1.7), pitch = k.gaze.y * 0.24 + k.thinking * 0.16;
        float cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch);
        float3x3 turn = float3x3(float3(cy, 0, sy), float3(0, 1, 0), float3(-sy, 0, cy)) * float3x3(float3(1, 0, 0), float3(0, cp, sp), float3(0, -sp, cp));
        float3 from = turn * float3(b, 0.85), ray = turn * float3(0, 0, -1);
        float edge = px / grown, near = 1e3, at = 0;
        if (exists > 0) {
            float z = 0;
            for (int i = 0; i < 48 && z < 1.5; i++) {
                float d = skin(from + ray * z, k);
                if (d < near) { near = d; at = z; }
                if (d < 0.0008) { near = 0; break; }
                z += d * 0.90;
            }
        }
        if (near > edge * 1.5) return float4(0);
        float3 q = from + ray * at;
        float2 e = float2(1, -1) * 0.004;
        float3 n = normalize(e.xyy * skin(q + e.xyy, k) + e.yyx * skin(q + e.yyx, k) + e.yxy * skin(q + e.yxy, k) + e.xxx * skin(q + e.xxx, k));
        float open = saturate(skin(q + n * 0.16, k) / 0.16);
        float3 v = n * turn;

        float3 top = float3(0.91, 0.955, 1.0), low = float3(0.36, 0.58, 1.0), rim = float3(0.72, 0.84, 1.0);
        // White on top, sky below, light leaking through the edges.
        float3 sun = normalize(float3(-0.45, 0.85, 0.60));
        float height = smoothstep(-0.52, 0.42, q.y + 0.10 * v.y), day = smoothstep(-0.7, 0.9, dot(v, sun));
        float3 paint = mix(low, top, saturate(height * 0.75 + day * 0.35 - 0.05));
        paint *= mix(0.72, 1.04, day) * mix(0.82, 1.0, open);
        float thin = pow(1 - saturate(v.z), 2.2);
        paint = mix(paint, rim, 0.55 * thin * (0.45 + 0.55 * saturate(0.5 - v.y)));
        paint += top * 0.16 * exp(-dot(q.xy - float2(0.10, -0.36), q.xy - float2(0.10, -0.36)) * 9.0);
        float shine = dot(v, normalize(float3(-0.42, 0.66, 0.62)));
        paint = mix(paint, float3(1), 0.16 * smoothstep(0.80, 1.0, shine) + 0.70 * smoothstep(0.9900, 0.9945, shine));

        float2 f = q.xy + float2(0, 0.02), g = float2(abs(f.x), f.y);
        float awake = smoothstep(0.55, 0.95, k.body) * step(0.1, q.z), ink = edge / max(v.z, 0.35);
        float3 dark = mix(low * 0.10, float3(0.03, 0.012, 0.03), 0.5);
        #define PAINT(c, w) paint = mix(paint, (c), saturate(w) * awake)
        float2 eyeAt = float2(0.200, -0.070);
        float2 blush = (g - eyeAt - float2(0.095, -0.088)) / float2(0.080, 0.050);
        PAINT(mix(low, float3(1.0, 0.20, 0.35), 0.65), exp(-pow(dot(blush, blush), 1.3)) * 0.26);
        float lid = max(k.open, 0.0);
        float2 o = g - eyeAt; float2 s = float2(f.x > 0 ? o.x : -o.x, o.y);
        float shut = max(abs(length(o - float2(0, -0.030)) - 0.052) - 0.012, -(o.y + 0.018));
        float eye = lid > 0.25 ? egg(o, float2(0.056, 0.074 * lid)) : shut;
        PAINT(dark, smoothstep(ink, -ink, eye));
        PAINT(float3(1), smoothstep(ink, -ink, min(length(s - float2(-0.017, 0.030)) - 0.021, length(s - float2(0.018, -0.028)) - 0.010)) * smoothstep(0.7, 1.0, lid));

        // A tiny smile that opens to speak and turns into an "o" in thought.
        float2 l = f - float2(0, -0.105), c = float2(l.x, l.y);
        float smile = c.y < 0 ? abs(length(c) - 0.036) - 0.0095 : length(float2(abs(c.x) - 0.036, c.y)) - 0.0095;
        float gape = 0.014 + 0.055 * k.level * k.speaking + 0.010 * k.thinking, talk = smoothstep(0.3, 0.7, max(k.speaking, k.thinking));
        float mouth = egg(l - float2(0, -0.012 - gape * 0.5), float2(mix(0.044, 0.021, k.thinking), gape));
        PAINT(dark, smoothstep(ink, -ink, mix(smile, mouth, talk)));
        PAINT(float3(1.0, 0.36, 0.42), smoothstep(ink, -ink, max(mouth + 0.007, egg(l - float2(0, -0.012 - gape * 1.4), float2(0.036, gape * 0.8)))) * k.speaking);

        return float4(saturate(paint), 1) * (1 - smoothstep(0.0, edge * 1.5, near)) * exists;
    }
    """
}
