import CoreGraphics
import Foundation

enum InkStrokeBuilder {
    static func buildOutlinePath(samples: [InkSample], baseWidth: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard !samples.isEmpty else { return path }

        let minRadius = max(0.7, baseWidth * 0.28)
        let maxRadius = max(1.4, baseWidth * 0.88)

        if samples.count == 1 {
            let r = baseWidth * 0.5
            let p = samples[0].point
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            return path
        }

        var radii = [CGFloat](repeating: baseWidth * 0.5, count: samples.count)
        var prevRadius = baseWidth * 0.5

        for i in samples.indices {
            let radiusTarget: CGFloat
            if i == 0 {
                radiusTarget = baseWidth * 0.48
            } else {
                let prev = samples[i - 1]
                let curr = samples[i]
                let dist = hypot(curr.x - prev.x, curr.y - prev.y)
                let dt = max(curr.timestamp - prev.timestamp, 0.004)
                let velocity = dist / CGFloat(dt)

                let speedNorm = min(max((velocity - 80.0) / 1600.0, 0.0), 1.0)
                let velocityRadius = maxRadius - speedNorm * (maxRadius - minRadius)

                if abs(curr.pressure - 0.5) > 0.05 {
                    let pressureRadius = minRadius + curr.pressure * (maxRadius - minRadius)
                    radiusTarget = velocityRadius * 0.4 + pressureRadius * 0.6
                } else {
                    radiusTarget = velocityRadius
                }
            }
            let smoothed = prevRadius * 0.55 + radiusTarget * 0.45
            radii[i] = smoothed
            prevRadius = smoothed
        }

        if samples.count >= 4 {
            radii[samples.count - 1] *= 0.62
            radii[samples.count - 2] *= 0.80
        }

        var leftEdge: [CGPoint] = []
        var rightEdge: [CGPoint] = []
        leftEdge.reserveCapacity(samples.count)
        rightEdge.reserveCapacity(samples.count)

        for i in samples.indices {
            let p = samples[i].point
            let prev = samples[max(i - 1, 0)].point
            let next = samples[min(i + 1, samples.count - 1)].point
            var tx = next.x - prev.x
            var ty = next.y - prev.y
            let len = hypot(tx, ty)
            if len > 0.0001 {
                tx /= len
                ty /= len
            } else {
                tx = 1
                ty = 0
            }
            let nx = -ty
            let ny = tx
            let r = radii[i]
            leftEdge.append(CGPoint(x: p.x + nx * r, y: p.y + ny * r))
            rightEdge.append(CGPoint(x: p.x - nx * r, y: p.y - ny * r))
        }

        path.move(to: leftEdge[0])
        appendSmoothedSegment(to: path, points: leftEdge)
        if let endL = leftEdge.last, let endR = rightEdge.last, let lastCenter = samples.last?.point {
            let endCtrl = CGPoint(
                x: lastCenter.x + (lastCenter.x - samples[max(samples.count - 2, 0)].x) * 0.25,
                y: lastCenter.y + (lastCenter.y - samples[max(samples.count - 2, 0)].y) * 0.25
            )
            _ = endL
            path.addQuadCurve(to: endR, control: endCtrl)
        }
        appendSmoothedSegment(to: path, points: rightEdge.reversed())
        if let startL = leftEdge.first, let firstCenter = samples.first?.point {
            let startCtrl = CGPoint(
                x: firstCenter.x - (samples[min(1, samples.count - 1)].x - firstCenter.x) * 0.25,
                y: firstCenter.y - (samples[min(1, samples.count - 1)].y - firstCenter.y) * 0.25
            )
            path.addQuadCurve(to: startL, control: startCtrl)
        }
        path.closeSubpath()
        return path
    }

    private static func appendSmoothedSegment(to path: CGMutablePath, points: [CGPoint]) {
        guard points.count >= 2 else { return }
        if points.count == 2 {
            path.addLine(to: points[1])
            return
        }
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
}
