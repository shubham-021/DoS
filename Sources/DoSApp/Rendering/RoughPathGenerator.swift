import AppKit
import CoreGraphics
import Foundation

struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> CGFloat {
        let v = nextUInt64() >> 11
        return CGFloat(Double(v) / Double(1 << 53))
    }

    mutating func signedOffset(magnitude: CGFloat) -> CGFloat {
        (nextUnit() * 2.0 - 1.0) * magnitude
    }
}

enum RoughPathGenerator {
    static func drawElement(_ element: CanvasElement, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setAlpha(element.opacity)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        var rng = SplitMix64(seed: element.seed)
        let isSketchy = element.strokeStyle == .sketchy
        let roughness = isSketchy ? element.roughness : 0

        switch element.kind {
        case .freehand:
            let path = InkStrokeBuilder.buildOutlinePath(
                samples: element.points,
                baseWidth: element.strokeWidth
            )
            ctx.addPath(path)
            ctx.setFillColor(element.strokeColor.cgColor)
            ctx.fillPath()

        case .rectangle:
            let rect = element.frame.standardized
            guard rect.width >= 0.5 || rect.height >= 0.5 else { break }
            let clipPath = CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            drawFill(for: element, clipPath: clipPath, boundingBox: rect, in: ctx, rng: &rng)
            let strokePath = isSketchy
                ? roughRectPath(rect, roughness: roughness, rng: &rng)
                : clipPath
            stroke(strokePath, element: element, in: ctx)

        case .diamond:
            let rect = element.frame.standardized
            guard rect.width >= 0.5 || rect.height >= 0.5 else { break }
            let clipPath = cleanDiamondPath(rect)
            drawFill(for: element, clipPath: clipPath, boundingBox: rect, in: ctx, rng: &rng)
            let strokePath = isSketchy
                ? roughDiamondPath(rect, roughness: roughness, rng: &rng)
                : clipPath
            stroke(strokePath, element: element, in: ctx)

        case .ellipse:
            let rect = element.frame.standardized
            guard rect.width >= 0.5 || rect.height >= 0.5 else { break }
            let clipPath = CGPath(ellipseIn: rect, transform: nil)
            drawFill(for: element, clipPath: clipPath, boundingBox: rect, in: ctx, rng: &rng)
            let strokePath = isSketchy
                ? roughEllipsePath(rect, roughness: roughness, rng: &rng)
                : clipPath
            stroke(strokePath, element: element, in: ctx)

        case .line, .arrow:
            drawConnector(element, roughness: roughness, in: ctx, rng: &rng)

        case .text:
            drawText(element, in: ctx)

        case .stickyNote:
            drawStickyNote(element, isSketchy: isSketchy, roughness: roughness, in: ctx, rng: &rng)

        case .frame:
            drawFrame(element, in: ctx)
        }

        ctx.restoreGState()
    }

    private static func stroke(_ path: CGPath, element: CanvasElement, in ctx: CGContext) {
        ctx.addPath(path)
        ctx.setStrokeColor(element.strokeColor.cgColor)
        ctx.setLineWidth(element.strokeWidth)
        ctx.strokePath()
    }

    private static func drawFill(
        for element: CanvasElement,
        clipPath: CGPath,
        boundingBox: CGRect,
        in ctx: CGContext,
        rng: inout SplitMix64
    ) {
        guard element.fillPattern != .none else { return }
        let effectiveColor = element.fillColor.alpha > 0.01
            ? element.fillColor
            : RGBAColor(
                red: element.strokeColor.red,
                green: element.strokeColor.green,
                blue: element.strokeColor.blue,
                alpha: 0.22
            )

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()

        switch element.fillPattern {
        case .none:
            break
        case .solid:
            ctx.setFillColor(effectiveColor.cgColor)
            ctx.fill(boundingBox.insetBy(dx: -4, dy: -4))
        case .hachure:
            let hatch = hachurePath(in: boundingBox, spacing: max(7, element.strokeWidth * 2.5), angleDeg: -42, roughness: element.strokeStyle == .sketchy ? element.roughness : 0, rng: &rng)
            ctx.addPath(hatch)
            ctx.setStrokeColor(effectiveColor.cgColor)
            ctx.setLineWidth(max(1.2, element.strokeWidth * 0.55))
            ctx.strokePath()
        case .crossHatch:
            let spacing = max(8, element.strokeWidth * 2.8)
            let rough = element.strokeStyle == .sketchy ? element.roughness : 0
            let h1 = hachurePath(in: boundingBox, spacing: spacing, angleDeg: -42, roughness: rough, rng: &rng)
            let h2 = hachurePath(in: boundingBox, spacing: spacing, angleDeg: 42, roughness: rough, rng: &rng)
            ctx.addPath(h1)
            ctx.addPath(h2)
            ctx.setStrokeColor(effectiveColor.cgColor)
            ctx.setLineWidth(max(1.1, element.strokeWidth * 0.5))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }

    private static func drawText(_ element: CanvasElement, in ctx: CGContext) {
        let displayText = element.text.isEmpty ? "Text" : element.text
        let font = NSFont(name: "Marker Felt", size: element.fontSize)
            ?? NSFont.systemFont(ofSize: element.fontSize, weight: .medium)
        let color = element.text.isEmpty
            ? element.strokeColor.nsColor.withAlphaComponent(0.45)
            : element.strokeColor.nsColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let drawRect = element.frame.insetBy(dx: 4, dy: 2)
        (displayText as NSString).draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawStickyNote(
        _ element: CanvasElement,
        isSketchy: Bool,
        roughness: CGFloat,
        in ctx: CGContext,
        rng: inout SplitMix64
    ) {
        let rect = element.frame.standardized
        guard rect.width >= 2, rect.height >= 2 else { return }
        let cardPath = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)

        let accent = element.strokeColor
        let paperColor = NSColor(
            srgbRed: 0.78 + accent.red * 0.21,
            green: 0.76 + accent.green * 0.20,
            blue: 0.66 + accent.blue * 0.24,
            alpha: 0.96
        )

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: NSColor.black.withAlphaComponent(0.24).cgColor)
        ctx.addPath(cardPath)
        ctx.setFillColor(paperColor.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        ctx.setFillColor(accent.nsColor.withAlphaComponent(0.32).cgColor)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(10, rect.height * 0.16)))
        ctx.restoreGState()

        let borderPath = isSketchy ? roughRectPath(rect, roughness: roughness * 0.65, rng: &rng) : cardPath
        ctx.addPath(borderPath)
        ctx.setStrokeColor(accent.nsColor.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(max(1.2, element.strokeWidth * 0.55))
        ctx.strokePath()

        let displayText = element.text.isEmpty ? "Sticky note..." : element.text
        let fontSize = max(13, element.fontSize * 0.85)
        let font = NSFont(name: "Marker Felt", size: fontSize)
            ?? NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let textColor = element.text.isEmpty
            ? RGBAColor.inkBlack.nsColor.withAlphaComponent(0.42)
            : RGBAColor.inkBlack.nsColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let insetRect = rect.insetBy(dx: 12, dy: 14)
        (displayText as NSString).draw(with: insetRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawFrame(_ element: CanvasElement, in ctx: CGContext) {
        let rect = element.frame.standardized
        guard rect.width >= 4, rect.height >= 4 else { return }

        let borderColor = element.strokeColor.nsColor.withAlphaComponent(0.75)
        let fillTint = element.strokeColor.nsColor.withAlphaComponent(0.05)

        let bodyPath = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.addPath(bodyPath)
        ctx.setFillColor(fillTint.cgColor)
        ctx.fillPath()

        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(max(1.5, element.strokeWidth * 0.6))
        ctx.setLineDash(phase: 0, lengths: [7, 5])
        ctx.strokePath()
        ctx.restoreGState()

        let labelRect = element.frameLabelRect
        let pillPath = CGPath(roundedRect: labelRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(element.strokeColor.nsColor.withAlphaComponent(0.85).cgColor)
        ctx.fillPath()

        let title = element.text.isEmpty ? "Frame" : element.text
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        (title as NSString).draw(
            in: labelRect.insetBy(dx: 8, dy: 3),
            withAttributes: attrs
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawConnector(
        _ element: CanvasElement,
        roughness: CGFloat,
        in ctx: CGContext,
        rng: inout SplitMix64
    ) {
        let path = CGMutablePath()
        let start = element.startPoint
        let end = element.endPoint

        var startTangentOrigin = end
        var endTangentOrigin = start

        switch element.arrowRouting {
        case .straight:
            if roughness > 0 {
                appendDoubleRoughLine(to: path, from: start, to: end, roughness: roughness, rng: &rng)
            } else {
                path.move(to: start)
                path.addLine(to: end)
            }
            startTangentOrigin = end
            endTangentOrigin = start

        case .curved:
            let ctrl = element.effectiveCurveControlPoint
            if roughness > 0 {
                let len = hypot(end.x - start.x, end.y - start.y)
                let jitter = min(roughness * 1.4, max(len * 0.04, 1.5))
                for pass in 0..<2 {
                    let scale: CGFloat = pass == 0 ? 1.0 : 0.72
                    let p0 = CGPoint(x: start.x + rng.signedOffset(magnitude: jitter * 0.5 * scale), y: start.y + rng.signedOffset(magnitude: jitter * 0.5 * scale))
                    let p1 = CGPoint(x: end.x + rng.signedOffset(magnitude: jitter * 0.5 * scale), y: end.y + rng.signedOffset(magnitude: jitter * 0.5 * scale))
                    let c = CGPoint(x: ctrl.x + rng.signedOffset(magnitude: jitter * 1.3 * scale), y: ctrl.y + rng.signedOffset(magnitude: jitter * 1.3 * scale))
                    path.move(to: p0)
                    path.addQuadCurve(to: p1, control: c)
                }
            } else {
                path.move(to: start)
                path.addQuadCurve(to: end, control: ctrl)
            }
            startTangentOrigin = ctrl
            endTangentOrigin = ctrl

        case .elbow:
            let pts = element.effectiveElbowPoints
            if roughness > 0 {
                for i in 1..<pts.count {
                    appendDoubleRoughLine(to: path, from: pts[i - 1], to: pts[i], roughness: roughness * 0.75, rng: &rng)
                }
            } else if let first = pts.first {
                path.move(to: first)
                for p in pts.dropFirst() {
                    path.addLine(to: p)
                }
            }
            if pts.count >= 2 {
                startTangentOrigin = pts[1]
                endTangentOrigin = pts[pts.count - 2]
            }
        }

        if element.hasStartArrowhead {
            var localRng: SplitMix64? = roughness > 0 ? rng : nil
            appendArrowHead(to: path, from: startTangentOrigin, to: start, strokeWidth: element.strokeWidth, roughness: roughness, rng: &localRng)
            if let updated = localRng { rng = updated }
        }
        if element.hasEndArrowhead {
            var localRng: SplitMix64? = roughness > 0 ? rng : nil
            appendArrowHead(to: path, from: endTangentOrigin, to: end, strokeWidth: element.strokeWidth, roughness: roughness, rng: &localRng)
            if let updated = localRng { rng = updated }
        }

        stroke(path, element: element, in: ctx)
    }

    private static func cleanDiamondPath(_ rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }

    private static func roughRectPath(_ rect: CGRect, roughness: CGFloat, rng: inout SplitMix64) -> CGPath {
        let path = CGMutablePath()
        let tl = CGPoint(x: rect.minX, y: rect.minY)
        let tr = CGPoint(x: rect.maxX, y: rect.minY)
        let br = CGPoint(x: rect.maxX, y: rect.maxY)
        let bl = CGPoint(x: rect.minX, y: rect.maxY)
        appendDoubleRoughLine(to: path, from: tl, to: tr, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: tr, to: br, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: br, to: bl, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: bl, to: tl, roughness: roughness, rng: &rng)
        return path
    }

    private static func roughDiamondPath(_ rect: CGRect, roughness: CGFloat, rng: inout SplitMix64) -> CGPath {
        let path = CGMutablePath()
        let top = CGPoint(x: rect.midX, y: rect.minY)
        let right = CGPoint(x: rect.maxX, y: rect.midY)
        let bottom = CGPoint(x: rect.midX, y: rect.maxY)
        let left = CGPoint(x: rect.minX, y: rect.midY)
        appendDoubleRoughLine(to: path, from: top, to: right, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: right, to: bottom, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: bottom, to: left, roughness: roughness, rng: &rng)
        appendDoubleRoughLine(to: path, from: left, to: top, roughness: roughness, rng: &rng)
        return path
    }

    private static func roughEllipsePath(_ rect: CGRect, roughness: CGFloat, rng: inout SplitMix64) -> CGPath {
        let path = CGMutablePath()
        let cx = rect.midX
        let cy = rect.midY
        let rx = max(rect.width * 0.5, 1)
        let ry = max(rect.height * 0.5, 1)
        let minDim = min(rx, ry)
        let jitter = min(roughness * 1.4, minDim * 0.14)

        for pass in 0..<2 {
            let steps = 18
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps + 2)
            let passScale = pass == 0 ? 1.0 : 0.75
            for i in 0...steps {
                let angle = (CGFloat(i) / CGFloat(steps)) * .pi * 2.0 + (pass == 0 ? 0.0 : 0.18)
                let x = cx + (rx + rng.signedOffset(magnitude: jitter * passScale)) * cos(angle)
                let y = cy + (ry + rng.signedOffset(magnitude: jitter * passScale)) * sin(angle)
                pts.append(CGPoint(x: x, y: y))
            }
            if let first = pts.first, let second = pts.dropFirst().first {
                pts.append(CGPoint(x: (first.x + second.x) * 0.5, y: (first.y + second.y) * 0.5))
            }
            appendSmoothCurve(to: path, points: pts)
        }
        return path
    }

    private static func appendArrowHead(
        to path: CGMutablePath,
        from start: CGPoint,
        to end: CGPoint,
        strokeWidth: CGFloat,
        roughness: CGFloat,
        rng: inout SplitMix64?
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = hypot(dx, dy)
        guard len > 6 else { return }

        let angle = atan2(dy, dx)
        let wingLen = min(max(12.0, strokeWidth * 4.5), len * 0.45)
        let spread: CGFloat = 0.50

        let leftWing = CGPoint(
            x: end.x - wingLen * cos(angle - spread),
            y: end.y - wingLen * sin(angle - spread)
        )
        let rightWing = CGPoint(
            x: end.x - wingLen * cos(angle + spread),
            y: end.y - wingLen * sin(angle + spread)
        )

        if roughness > 0, var localRng = rng {
            appendDoubleRoughLine(to: path, from: leftWing, to: end, roughness: roughness * 0.7, rng: &localRng)
            appendDoubleRoughLine(to: path, from: rightWing, to: end, roughness: roughness * 0.7, rng: &localRng)
            rng = localRng
        } else {
            path.move(to: leftWing)
            path.addLine(to: end)
            path.addLine(to: rightWing)
        }
    }

    private static func appendDoubleRoughLine(
        to mutable: CGMutablePath,
        from a: CGPoint,
        to b: CGPoint,
        roughness: CGFloat,
        rng: inout SplitMix64
    ) {
        let len = hypot(b.x - a.x, b.y - a.y)
        guard len > 0.5 else { return }
        let maxOffset = min(roughness * 1.4, len * 0.08)
        let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
        let nx = -(b.y - a.y) / len
        let ny = (b.x - a.x) / len

        for pass in 0..<2 {
            let scale: CGFloat = pass == 0 ? 1.0 : 0.75
            let p0 = CGPoint(
                x: a.x + rng.signedOffset(magnitude: maxOffset * 0.55 * scale),
                y: a.y + rng.signedOffset(magnitude: maxOffset * 0.55 * scale)
            )
            let p1 = CGPoint(
                x: b.x + rng.signedOffset(magnitude: maxOffset * 0.55 * scale),
                y: b.y + rng.signedOffset(magnitude: maxOffset * 0.55 * scale)
            )
            let bow = rng.signedOffset(magnitude: maxOffset * 1.2 * scale)
            let ctrl = CGPoint(x: mid.x + nx * bow, y: mid.y + ny * bow)

            mutable.move(to: p0)
            mutable.addQuadCurve(to: p1, control: ctrl)
        }
    }

    private static func appendSmoothCurve(to path: CGMutablePath, points: [CGPoint]) {
        guard points.count >= 3 else { return }
        path.move(to: points[0])
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(
                x: (points[i].x + points[i + 1].x) * 0.5,
                y: (points[i].y + points[i + 1].y) * 0.5
            )
            path.addQuadCurve(to: mid, control: points[i])
        }
        if let last = points.last {
            path.addLine(to: last)
        }
    }

    private static func hachurePath(
        in rect: CGRect,
        spacing: CGFloat,
        angleDeg: CGFloat,
        roughness: CGFloat,
        rng: inout SplitMix64
    ) -> CGPath {
        let path = CGMutablePath()
        let cx = rect.midX
        let cy = rect.midY
        let diag = hypot(rect.width, rect.height) * 0.7 + 16
        let rad = angleDeg * .pi / 180.0
        let cosA = cos(rad)
        let sinA = sin(rad)
        let perpX = -sinA
        let perpY = cosA

        var offset = -diag
        while offset <= diag {
            let px = cx + perpX * offset
            let py = cy + perpY * offset
            let p0 = CGPoint(x: px - cosA * diag, y: py - sinA * diag)
            let p1 = CGPoint(x: px + cosA * diag, y: py + sinA * diag)
            if roughness > 0 {
                let jitter = min(roughness * 0.8, 1.5)
                let mid = CGPoint(
                    x: (p0.x + p1.x) * 0.5 + rng.signedOffset(magnitude: jitter),
                    y: (p0.y + p1.y) * 0.5 + rng.signedOffset(magnitude: jitter)
                )
                path.move(to: p0)
                path.addQuadCurve(to: p1, control: mid)
            } else {
                path.move(to: p0)
                path.addLine(to: p1)
            }
            offset += spacing
        }
        return path
    }
}
