import Foundation
import AppKit
import AVFoundation
import CoreGraphics

let args = CommandLine.arguments
let scheme = args.count > 1 ? args[1] : "blue"
let OUT = args.count > 2 ? args[2] : "/tmp/flow-\(scheme).mp4"

let W: CGFloat = 1280, H: CGFloat = 720
let FPS = 20
let FRAMES = 240          // 12 s, seamless: every motion term is periodic over 2*pi

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r/255, green: g/255, blue: b/255, alpha: a)
}
func makeGradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}
func drawRadialGlow(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor, _ a: CGFloat) {
    c.saveGState()
    c.setBlendMode(.screen)
    let g = makeGradient([(0, color.copy(alpha: a)!), (0.55, color.copy(alpha: a*0.28)!), (1, color.copy(alpha: 0)!)])
    c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                         endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    c.restoreGState()
}
func drawRibbon(_ c: CGContext, _ t: CGFloat,
                baseY: CGFloat, amp: CGFloat, thickness: CGFloat,
                freq: CGFloat, phase: Int, offset: CGFloat,
                stops: [(CGFloat, CGColor)], edge: CGColor, edgeAlpha: CGFloat) {
    let step: CGFloat = 12
    var upper: [CGPoint] = [], lower: [CGPoint] = [], mid: [CGPoint] = []
    for x in stride(from: CGFloat(0), through: W + step, by: step) {
        let u = x / W
        let w1 = 2 * CGFloat.pi * freq * u + t * CGFloat(phase) + offset
        let w2 = 2 * CGFloat.pi * (freq * 1.5) * u - t * CGFloat(phase) + offset * 1.7
        let w3 = 2 * CGFloat.pi * 0.5 * u + t + offset * 0.6
        let y = baseY + amp * sin(w1) + amp * 0.30 * sin(w2) + amp * 0.22 * cos(w3)
        let half = thickness * (0.68 + 0.32 * sin(w1 + 0.8))
        upper.append(CGPoint(x: x, y: y + half)); lower.append(CGPoint(x: x, y: y - half)); mid.append(CGPoint(x: x, y: y + half * 0.78))
    }
    c.saveGState()
    c.setBlendMode(.screen)
    c.beginPath(); c.move(to: upper[0])
    for p in upper.dropFirst() { c.addLine(to: p) }
    for p in lower.reversed() { c.addLine(to: p) }
    c.closePath()
    c.drawLinearGradient(makeGradient(stops), start: CGPoint(x: 0, y: baseY + thickness * 1.4),
                         end: CGPoint(x: 0, y: baseY - thickness * 1.4), options: [])
    c.restoreGState()
    c.saveGState()
    c.setBlendMode(.screen)
    c.setStrokeColor(edge.copy(alpha: edgeAlpha)!)
    c.setLineWidth(2.2)
    c.beginPath(); c.move(to: mid[0])
    for p in mid.dropFirst() { c.addLine(to: p) }
    c.strokePath()
    c.restoreGState()
}

/// Palette: (base top, base mid, base bottom), three ambient glow colours, ribbon list.
struct Look {
    let bgTop: CGColor, bgMid: CGColor, bgBot: CGColor
    let glows: [(CGColor, CGFloat)]           // colour, alpha
    let ribbonStops: [[(CGFloat, CGColor)]]   // per ribbon: gradient stops (alpha baked in)
    let edges: [(CGColor, CGFloat)]           // per ribbon: edge colour, alpha
}

func alpha(_ c: CGColor, _ a: CGFloat) -> CGColor { c.copy(alpha: a)! }

func look(_ scheme: String) -> Look {
    switch scheme {
    case "green":
        let deep = rgb(6, 40, 26), mid = rgb(30, 160, 95), jade = rgb(70, 225, 140), mint = rgb(180, 255, 210)
        return Look(
            bgTop: rgb(8, 28, 20), bgMid: rgb(4, 16, 13), bgBot: rgb(2, 8, 8),
            glows: [(rgb(20, 140, 85), 0.40), (rgb(50, 210, 125), 0.30), (rgb(10, 90, 70), 0.26)],
            ribbonStops: [
                [(0, alpha(mid, 0)), (0.38, alpha(deep, 0.34)), (0.58, alpha(jade, 0.42)), (1, alpha(rgb(4, 30, 22), 0))],
                [(0, alpha(rgb(5, 35, 24), 0)), (0.32, alpha(mid, 0.46)), (0.55, alpha(mint, 0.48)), (0.8, alpha(rgb(20, 120, 75), 0.24)), (1, alpha(rgb(3, 16, 12), 0))],
                [(0, alpha(mid, 0)), (0.40, alpha(deep, 0.36)), (0.62, alpha(jade, 0.40)), (1, alpha(rgb(3, 20, 15), 0))],
                [(0, alpha(jade, 0)), (0.45, alpha(mint, 0.22)), (0.65, alpha(rgb(40, 200, 120), 0.28)), (1, alpha(deep, 0))],
                [(0, alpha(mint, 0)), (0.5, alpha(rgb(120, 245, 180), 0.20)), (1, alpha(mid, 0))]
            ],
            edges: [(mint, 0.26), (rgb(210, 255, 235), 0.32), (mint, 0.22), (rgb(220, 255, 240), 0.20), (rgb(230, 255, 245), 0.16)]
        )
    default: // blue
        let deep = rgb(10, 34, 96), blue = rgb(28, 95, 220), azure = rgb(66, 160, 255), ice = rgb(170, 225, 255)
        return Look(
            bgTop: rgb(8, 16, 34), bgMid: rgb(4, 9, 22), bgBot: rgb(2, 5, 14),
            glows: [(rgb(28, 88, 205), 0.40), (rgb(0, 150, 255), 0.30), (rgb(12, 60, 140), 0.26)],
            ribbonStops: [
                [(0, alpha(blue, 0)), (0.38, alpha(deep, 0.34)), (0.58, alpha(azure, 0.42)), (1, alpha(rgb(4, 12, 40), 0))],
                [(0, alpha(rgb(5, 14, 46), 0)), (0.32, alpha(blue, 0.46)), (0.55, alpha(ice, 0.46)), (0.8, alpha(rgb(20, 70, 170), 0.24)), (1, alpha(rgb(3, 8, 26), 0))],
                [(0, alpha(blue, 0)), (0.40, alpha(deep, 0.36)), (0.62, alpha(azure, 0.40)), (1, alpha(rgb(3, 10, 32), 0))],
                [(0, alpha(azure, 0)), (0.45, alpha(ice, 0.20)), (0.65, alpha(rgb(40, 130, 250), 0.28)), (1, alpha(deep, 0))],
                [(0, alpha(ice, 0)), (0.5, alpha(rgb(120, 195, 255), 0.20)), (1, alpha(blue, 0))]
            ],
            edges: [(ice, 0.26), (rgb(210, 235, 255), 0.32), (ice, 0.22), (rgb(220, 240, 255), 0.20), (rgb(230, 245, 255), 0.16)]
        )
    }
}

let L = look(scheme)

func renderFrame(_ c: CGContext, _ t: CGFloat) {
    c.setFillColorSpace(CGColorSpaceCreateDeviceRGB())
    c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let bg = makeGradient([(0, L.bgTop), (0.45, L.bgMid), (1, L.bgBot)])
    c.saveGState(); c.drawLinearGradient(bg, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: []); c.restoreGState()

    // ambient glows drift on slow periodic paths
    let g = L.glows
    drawRadialGlow(c, W * (0.34 + 0.06 * cos(t)), H * (0.58 + 0.05 * sin(t)), 470, g[0].0, g[0].1)
    drawRadialGlow(c, W * (0.72 + 0.05 * sin(t)), H * (0.40 + 0.06 * cos(t)), 420, g[1].0, g[1].1)
    drawRadialGlow(c, W * (0.52 + 0.07 * sin(t + 1.2)), H * (0.25 + 0.04 * cos(t)), 360, g[2].0, g[2].1)

    // layered flowing silk ribbons
    let geo: [(CGFloat, CGFloat, CGFloat, CGFloat, Int, CGFloat)] = [
        (0.28, 95, 150, 1.0, 1, 0.4),
        (0.52, 110, 175, 1.0, -1, 2.1),
        (0.72, 85, 135, 1.5, 1, 4.0),
        (0.42, 130, 95, 2.0, -1, 1.1),
        (0.60, 70, 70, 2.5, 1, 5.2)
    ]
    for i in 0..<geo.count {
        let q = geo[i]
        drawRibbon(c, t, baseY: H * q.0, amp: q.1, thickness: q.2, freq: q.3, phase: q.4, offset: q.5,
                   stops: L.ribbonStops[i], edge: L.edges[i].0, edgeAlpha: L.edges[i].1)
    }

    // drifting motes
    let mote = g[1].0
    for i in 0..<18 {
        let a = CGFloat(i) * 0.349 + t * (i % 2 == 0 ? 1 : -1)
        let x = W * (0.5 + 0.46 * sin(a * 0.7 + CGFloat(i)))
        let y = H * (0.5 + 0.42 * cos(a * 0.5 + CGFloat(i) * 1.3))
        let r = 26 + CGFloat(i % 4) * 16
        drawRadialGlow(c, x, y, r, mote, 0.10 + 0.04 * sin(a))
    }

    // gentle vignette so clock and glass dock stay readable
    let vig = makeGradient([(0, rgb(0, 0, 0, 0)), (0.62, rgb(0, 0, 0, 0.05)), (1, rgb(0, 0, 0, 0.42))])
    c.saveGState()
    c.drawRadialGradient(vig, startCenter: CGPoint(x: W/2, y: H/2), startRadius: H * 0.15,
                         endCenter: CGPoint(x: W/2, y: H/2), endRadius: W * 0.72, options: [])
    c.restoreGState()
}

try? FileManager.default.removeItem(atPath: OUT)
let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: OUT), fileType: .mp4)
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: Int(W), AVVideoHeightKey: Int(H),
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 2_400_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoMaxKeyFrameIntervalKey: FPS * 2
    ]
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let attrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
]
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

for i in 0..<FRAMES {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, Int(W), Int(H), kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
    guard let buf = buffer else { fatalError("pixel buffer") }
    CVPixelBufferLockBaseAddress(buf, [])
    let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: Int(W), height: Int(H),
                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buf),
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    renderFrame(ctx, 2 * CGFloat.pi * CGFloat(i) / CGFloat(FRAMES))
    CVPixelBufferUnlockBaseAddress(buf, [])
    let pts = CMTime(value: CMTimeValue(i), timescale: CMTimeScale(FPS))
    while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
    if !adaptor.append(buf, withPresentationTime: pts) { print("append failed at \(i)"); exit(1) }
}
input.markAsFinished()
writer.finishWriting {}
while writer.status == .writing { Thread.sleep(forTimeInterval: 0.05) }
let size = (try? FileManager.default.attributesOfItem(atPath: OUT)[.size] as? NSNumber)?.intValue ?? 0
print("done \(scheme) status=\(writer.status.rawValue) size=\(size)")
