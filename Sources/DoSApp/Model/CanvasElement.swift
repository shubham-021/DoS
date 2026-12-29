import CoreGraphics
import Foundation

enum ElementKind: String, Codable, Sendable {
    case freehand
    case rectangle
    case ellipse
    case diamond
    case line
    case arrow
    case text
    case stickyNote
    case frame
}

struct ArrowBinding: Codable, Equatable, Sendable {
    var elementID: UUID
    /// Normalized [0, 1] anchor in target bounding box.
    var normalizedAnchor: CGPoint
}

struct CanvasElement: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var kind: ElementKind
    var seed: UInt64

    var frame: CGRect
    var startPoint: CGPoint
    var endPoint: CGPoint
    var points: [InkSample]

    var text: String
    var fontSize: CGFloat

    var strokeColor: RGBAColor
    var fillColor: RGBAColor
    var fillPattern: FillPattern
    var strokeWidth: CGFloat
    var strokeStyle: StrokeStyleKind
    var opacity: CGFloat
    var roughness: CGFloat

    var arrowRouting: ArrowRouting
    var controlOffset: CGSize
    var hasStartArrowhead: Bool
    var hasEndArrowhead: Bool

    var startBinding: ArrowBinding?
    var endBinding: ArrowBinding?

    init(
        id: UUID = UUID(),
        kind: ElementKind,
        seed: UInt64 = UInt64.random(in: 1...UInt64.max),
        frame: CGRect = .zero,
        startPoint: CGPoint = .zero,
        endPoint: CGPoint = .zero,
        points: [InkSample] = [],
        text: String = "",
        fontSize: CGFloat = 20,
        strokeColor: RGBAColor = .coral,
        fillColor: RGBAColor = .clear,
        fillPattern: FillPattern = .none,
        strokeWidth: CGFloat = 3.0,
        strokeStyle: StrokeStyleKind = .sketchy,
        opacity: CGFloat = 1.0,
        roughness: CGFloat = 1.4,
        arrowRouting: ArrowRouting = .straight,
        controlOffset: CGSize = .zero,
        hasStartArrowhead: Bool = false,
        hasEndArrowhead: Bool? = nil,
        startBinding: ArrowBinding? = nil,
        endBinding: ArrowBinding? = nil
    ) {
        self.id = id
        self.kind = kind
        self.seed = seed
        self.frame = frame.standardized
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.points = points
        self.text = text
        self.fontSize = fontSize
        self.strokeColor = strokeColor
        self.fillColor = fillColor
        self.fillPattern = fillPattern
        self.strokeWidth = strokeWidth
        self.strokeStyle = strokeStyle
        self.opacity = opacity
        self.roughness = roughness
        self.arrowRouting = arrowRouting
        self.controlOffset = controlOffset
        self.hasStartArrowhead = hasStartArrowhead
        self.hasEndArrowhead = hasEndArrowhead ?? (kind == .arrow)
        self.startBinding = startBinding
        self.endBinding = endBinding
    }

    // Default missing fields for backward-compatible JSON decoding.
    enum CodingKeys: String, CodingKey {
        case id, kind, seed, frame, startPoint, endPoint, points, text, fontSize
        case strokeColor, fillColor, fillPattern, strokeWidth, strokeStyle, opacity, roughness
        case arrowRouting, controlOffset, hasStartArrowhead, hasEndArrowhead
        case startBinding, endBinding
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(ElementKind.self, forKey: .kind)
        seed = try c.decode(UInt64.self, forKey: .seed)
        frame = try c.decode(CGRect.self, forKey: .frame)
        startPoint = try c.decode(CGPoint.self, forKey: .startPoint)
        endPoint = try c.decode(CGPoint.self, forKey: .endPoint)
        points = try c.decode([InkSample].self, forKey: .points)
        text = try c.decode(String.self, forKey: .text)
        fontSize = try c.decode(CGFloat.self, forKey: .fontSize)
        strokeColor = try c.decode(RGBAColor.self, forKey: .strokeColor)
        fillColor = try c.decode(RGBAColor.self, forKey: .fillColor)
        fillPattern = try c.decode(FillPattern.self, forKey: .fillPattern)
        strokeWidth = try c.decode(CGFloat.self, forKey: .strokeWidth)
        strokeStyle = try c.decode(StrokeStyleKind.self, forKey: .strokeStyle)
        opacity = try c.decode(CGFloat.self, forKey: .opacity)
        roughness = try c.decode(CGFloat.self, forKey: .roughness)
        arrowRouting = try c.decodeIfPresent(ArrowRouting.self, forKey: .arrowRouting) ?? .straight
        controlOffset = try c.decodeIfPresent(CGSize.self, forKey: .controlOffset) ?? .zero
        hasStartArrowhead = try c.decodeIfPresent(Bool.self, forKey: .hasStartArrowhead) ?? false
        hasEndArrowhead = try c.decodeIfPresent(Bool.self, forKey: .hasEndArrowhead) ?? (kind == .arrow)
        startBinding = try c.decodeIfPresent(ArrowBinding.self, forKey: .startBinding)
        endBinding = try c.decodeIfPresent(ArrowBinding.self, forKey: .endBinding)
    }

    var isTwoPointShape: Bool {
        kind == .line || kind == .arrow
    }

    var isBindableShape: Bool {
        kind == .rectangle || kind == .ellipse || kind == .diamond || kind == .text || kind == .stickyNote
    }

    var supportsTextEditing: Bool {
        kind == .text || kind == .stickyNote || kind == .frame
    }

    var frameLabelRect: CGRect {
        let labelText = text.isEmpty ? "Frame" : text
        let estWidth = max(72, min(frame.width, CGFloat(labelText.count) * 8.5 + 24))
        return CGRect(x: frame.minX, y: frame.minY - 24, width: estWidth, height: 22)
    }

    var effectiveCurveControlPoint: CGPoint {
        let mid = CGPoint(x: (startPoint.x + endPoint.x) * 0.5, y: (startPoint.y + endPoint.y) * 0.5)
        if hypot(controlOffset.width, controlOffset.height) > 0.5 {
            return CGPoint(x: mid.x + controlOffset.width, y: mid.y + controlOffset.height)
        }
        let dx = endPoint.x - startPoint.x
        let dy = endPoint.y - startPoint.y
        let len = hypot(dx, dy)
        guard len > 1 else { return mid }
        let bow = min(len * 0.22, 56.0)
        return CGPoint(x: mid.x - (dy / len) * bow, y: mid.y + (dx / len) * bow)
    }

    /// Quadratic Bezier point at t = 0.5.
    var curveMidpointHandle: CGPoint {
        let c = effectiveCurveControlPoint
        return CGPoint(
            x: 0.25 * startPoint.x + 0.5 * c.x + 0.25 * endPoint.x,
            y: 0.25 * startPoint.y + 0.5 * c.y + 0.25 * endPoint.y
        )
    }

    mutating func setCurveMidpointHandle(to targetMidpoint: CGPoint) {
        arrowRouting = .curved
        let c = CGPoint(
            x: 2.0 * targetMidpoint.x - 0.5 * (startPoint.x + endPoint.x),
            y: 2.0 * targetMidpoint.y - 0.5 * (startPoint.y + endPoint.y)
        )
        let linearMid = CGPoint(x: (startPoint.x + endPoint.x) * 0.5, y: (startPoint.y + endPoint.y) * 0.5)
        controlOffset = CGSize(width: c.x - linearMid.x, height: c.y - linearMid.y)
    }

    var effectiveElbowPoints: [CGPoint] {
        let dx = abs(endPoint.x - startPoint.x)
        let dy = abs(endPoint.y - startPoint.y)
        if dx >= dy {
            let midX = (startPoint.x + endPoint.x) * 0.5
            return [
                startPoint,
                CGPoint(x: midX, y: startPoint.y),
                CGPoint(x: midX, y: endPoint.y),
                endPoint
            ]
        } else {
            let midY = (startPoint.y + endPoint.y) * 0.5
            return [
                startPoint,
                CGPoint(x: startPoint.x, y: midY),
                CGPoint(x: endPoint.x, y: midY),
                endPoint
            ]
        }
    }

    var boundingBox: CGRect {
        switch kind {
        case .rectangle, .ellipse, .diamond, .text, .stickyNote, .frame:
            return frame.standardized
        case .line, .arrow:
            var pts = [startPoint, endPoint]
            if arrowRouting == .curved {
                pts.append(curveMidpointHandle)
                pts.append(effectiveCurveControlPoint)
            } else if arrowRouting == .elbow {
                pts.append(contentsOf: effectiveElbowPoints)
            }
            var minX = pts[0].x
            var minY = pts[0].y
            var maxX = pts[0].x
            var maxY = pts[0].y
            for p in pts {
                minX = min(minX, p.x)
                minY = min(minY, p.y)
                maxX = max(maxX, p.x)
                maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
        case .freehand:
            guard let first = points.first else { return .zero }
            var minX = first.x
            var minY = first.y
            var maxX = first.x
            var maxY = first.y
            for sample in points {
                minX = min(minX, sample.x)
                minY = min(minY, sample.y)
                maxX = max(maxX, sample.x)
                maxY = max(maxY, sample.y)
            }
            return CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
        }
    }

    func translated(by delta: CGSize) -> CanvasElement {
        var copy = self
        switch kind {
        case .rectangle, .ellipse, .diamond, .text, .stickyNote, .frame:
            copy.frame = frame.offsetBy(dx: delta.width, dy: delta.height)
        case .line, .arrow:
            copy.startPoint = CGPoint(x: startPoint.x + delta.width, y: startPoint.y + delta.height)
            copy.endPoint = CGPoint(x: endPoint.x + delta.width, y: endPoint.y + delta.height)
        case .freehand:
            copy.points = points.map { sample in
                var s = sample
                s.x += delta.width
                s.y += delta.height
                return s
            }
        }
        return copy
    }

    func resized(to newBox: CGRect) -> CanvasElement {
        let target = newBox.standardized
        var copy = self
        switch kind {
        case .rectangle, .ellipse, .diamond, .text, .stickyNote, .frame:
            copy.frame = target
        case .line, .arrow:
            let oldBox = boundingBox
            let scaleX = oldBox.width > 0.5 ? target.width / oldBox.width : 1
            let scaleY = oldBox.height > 0.5 ? target.height / oldBox.height : 1
            copy.startPoint = CGPoint(
                x: target.minX + (startPoint.x - oldBox.minX) * scaleX,
                y: target.minY + (startPoint.y - oldBox.minY) * scaleY
            )
            copy.endPoint = CGPoint(
                x: target.minX + (endPoint.x - oldBox.minX) * scaleX,
                y: target.minY + (endPoint.y - oldBox.minY) * scaleY
            )
            copy.controlOffset = CGSize(
                width: controlOffset.width * scaleX,
                height: controlOffset.height * scaleY
            )
        case .freehand:
            let oldBox = boundingBox
            let scaleX = oldBox.width > 0.5 ? target.width / oldBox.width : 1
            let scaleY = oldBox.height > 0.5 ? target.height / oldBox.height : 1
            copy.points = points.map { sample in
                var s = sample
                s.x = target.minX + (sample.x - oldBox.minX) * scaleX
                s.y = target.minY + (sample.y - oldBox.minY) * scaleY
                return s
            }
        }
        return copy
    }

    func anchorPoint(for normalizedAnchor: CGPoint) -> CGPoint {
        let box = boundingBox
        return CGPoint(
            x: box.minX + normalizedAnchor.x * box.width,
            y: box.minY + normalizedAnchor.y * box.height
        )
    }

    func nearestAnchor(to worldPoint: CGPoint) -> ArrowBinding {
        let box = boundingBox
        let clampedX = min(max(worldPoint.x, box.minX), box.maxX)
        let clampedY = min(max(worldPoint.y, box.minY), box.maxY)

        let distLeft = abs(clampedX - box.minX)
        let distRight = abs(box.maxX - clampedX)
        let distTop = abs(clampedY - box.minY)
        let distBottom = abs(box.maxY - clampedY)
        let minDist = min(distLeft, distRight, distTop, distBottom)

        var edgePoint = CGPoint(x: clampedX, y: clampedY)
        if minDist == distLeft { edgePoint.x = box.minX }
        else if minDist == distRight { edgePoint.x = box.maxX }
        else if minDist == distTop { edgePoint.y = box.minY }
        else { edgePoint.y = box.maxY }

        let nx = box.width > 0.5 ? (edgePoint.x - box.minX) / box.width : 0.5
        let ny = box.height > 0.5 ? (edgePoint.y - box.minY) / box.height : 0.5
        return ArrowBinding(elementID: id, normalizedAnchor: CGPoint(x: nx, y: ny))
    }

    func hitTest(point: CGPoint, tolerance: CGFloat) -> Bool {
        let hitTol = max(tolerance, strokeWidth * 0.5 + 6.0)
        switch kind {
        case .rectangle:
            let expanded = frame.insetBy(dx: -hitTol, dy: -hitTol)
            guard expanded.contains(point) else { return false }
            if fillPattern != .none && fillColor.alpha > 0.01 { return true }
            let inner = frame.insetBy(dx: hitTol, dy: hitTol)
            return inner.isNull || !inner.contains(point)

        case .stickyNote, .text:
            return frame.insetBy(dx: -hitTol, dy: -hitTol).contains(point)

        case .frame:
            if frameLabelRect.insetBy(dx: -4, dy: -4).contains(point) { return true }
            let expanded = frame.insetBy(dx: -hitTol, dy: -hitTol)
            guard expanded.contains(point) else { return false }
            let inner = frame.insetBy(dx: hitTol, dy: hitTol)
            return inner.isNull || !inner.contains(point)

        case .ellipse:
            let box = frame
            guard box.width > 1, box.height > 1 else { return false }
            let rx = box.width * 0.5
            let ry = box.height * 0.5
            let dx = point.x - box.midX
            let dy = point.y - box.midY
            let normOuter = (dx * dx) / ((rx + hitTol) * (rx + hitTol)) + (dy * dy) / ((ry + hitTol) * (ry + hitTol))
            guard normOuter <= 1.0 else { return false }
            if fillPattern != .none && fillColor.alpha > 0.01 { return true }
            let innerRx = max(rx - hitTol, 0.5)
            let innerRy = max(ry - hitTol, 0.5)
            let normInner = (dx * dx) / (innerRx * innerRx) + (dy * dy) / (innerRy * innerRy)
            return rx <= hitTol || ry <= hitTol || normInner >= 1.0

        case .diamond:
            let box = frame
            guard box.width > 1, box.height > 1 else { return false }
            let expanded = box.insetBy(dx: -hitTol, dy: -hitTol)
            guard expanded.contains(point) else { return false }
            let top = CGPoint(x: box.midX, y: box.minY)
            let right = CGPoint(x: box.maxX, y: box.midY)
            let bottom = CGPoint(x: box.midX, y: box.maxY)
            let left = CGPoint(x: box.minX, y: box.midY)
            if fillPattern != .none && fillColor.alpha > 0.01 {
                let norm = abs(point.x - box.midX) / (box.width * 0.5 + hitTol) + abs(point.y - box.midY) / (box.height * 0.5 + hitTol)
                return norm <= 1.05
            }
            return Self.distanceToSegment(point, top, right) <= hitTol
                || Self.distanceToSegment(point, right, bottom) <= hitTol
                || Self.distanceToSegment(point, bottom, left) <= hitTol
                || Self.distanceToSegment(point, left, top) <= hitTol

        case .line, .arrow:
            switch arrowRouting {
            case .straight:
                return Self.distanceToSegment(point, startPoint, endPoint) <= hitTol
            case .curved:
                let c = effectiveCurveControlPoint
                let steps = 16
                var prev = startPoint
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let u = 1.0 - t
                    let pt = CGPoint(
                        x: u * u * startPoint.x + 2 * u * t * c.x + t * t * endPoint.x,
                        y: u * u * startPoint.y + 2 * u * t * c.y + t * t * endPoint.y
                    )
                    if Self.distanceToSegment(point, prev, pt) <= hitTol {
                        return true
                    }
                    prev = pt
                }
                return false
            case .elbow:
                let pts = effectiveElbowPoints
                for i in 1..<pts.count {
                    if Self.distanceToSegment(point, pts[i - 1], pts[i]) <= hitTol {
                        return true
                    }
                }
                return false
            }

        case .freehand:
            guard !points.isEmpty else { return false }
            let expanded = boundingBox.insetBy(dx: -hitTol, dy: -hitTol)
            guard expanded.contains(point) else { return false }
            if points.count == 1 {
                return hypot(point.x - points[0].x, point.y - points[0].y) <= hitTol
            }
            for idx in 1..<points.count {
                if Self.distanceToSegment(point, points[idx - 1].point, points[idx].point) <= hitTol {
                    return true
                }
            }
            return false
        }
    }

    static func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let wx = p.x - a.x
        let wy = p.y - a.y
        let lenSq = vx * vx + vy * vy
        if lenSq <= 0.0001 {
            return hypot(wx, wy)
        }
        let t = min(max((wx * vx + wy * vy) / lenSq, 0), 1)
        let projX = a.x + t * vx
        let projY = a.y + t * vy
        return hypot(p.x - projX, p.y - projY)
    }
}
