import CoreGraphics
import Foundation
import AppKit

/// One-Euro Filter for low-latency mouse jitter removal.
final class OneEuroFilter2D {
    private var minCutoff: Double
    private var beta: Double
    private var dCutoff: Double

    private var prevX: Double?
    private var prevY: Double?
    private var prevDX: Double = 0
    private var prevDY: Double = 0
    private var prevTime: TimeInterval?

    init(minCutoff: Double = 1.4, beta: Double = 0.025, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    func reset() {
        prevX = nil
        prevY = nil
        prevDX = 0
        prevDY = 0
        prevTime = nil
    }

    func filter(point: CGPoint, timestamp: TimeInterval) -> CGPoint {
        guard let px = prevX, let py = prevY, let pt = prevTime else {
            prevX = Double(point.x)
            prevY = Double(point.y)
            prevTime = timestamp
            return point
        }

        let dt = max(timestamp - pt, 1.0 / 240.0)
        let x = Double(point.x)
        let y = Double(point.y)

        let dx = (x - px) / dt
        let dy = (y - py) / dt

        let alphaD = smoothingFactor(dt: dt, cutoff: dCutoff)
        let edx = lowPass(value: dx, prev: prevDX, alpha: alphaD)
        let edy = lowPass(value: dy, prev: prevDY, alpha: alphaD)

        let speed = hypot(edx, edy)
        let cutoff = minCutoff + beta * speed
        let alpha = smoothingFactor(dt: dt, cutoff: cutoff)

        let fx = lowPass(value: x, prev: px, alpha: alpha)
        let fy = lowPass(value: y, prev: py, alpha: alpha)

        prevX = fx
        prevY = fy
        prevDX = edx
        prevDY = edy
        prevTime = timestamp

        return CGPoint(x: fx, y: fy)
    }

    private func smoothingFactor(dt: TimeInterval, cutoff: Double) -> Double {
        let r = 2.0 * Double.pi * cutoff * dt
        return r / (r + 1.0)
    }

    private func lowPass(value: Double, prev: Double, alpha: Double) -> Double {
        alpha * value + (1.0 - alpha) * prev
    }
}

enum SoftBrushEngine {

    /// Computes dynamic stroke width tuned for mouse + optional pressure.
    static func computeWidth(
        baseWidth: CGFloat,
        tool: ToolKind,
        velocity: CGFloat,
        pressure: CGFloat,
        prevWidth: CGFloat?
    ) -> CGFloat {
        let target: CGFloat
        switch tool {
        case .softBrush:
            // Mouse velocity in points/sec: slow (~80) -> thick, fast (~1400) -> thin
            let normalizedVel = min(max((velocity - 60.0) / 1300.0, 0.0), 1.0)
            // Ease-out curve for organic nib response
            let velocityFactor = 1.28 - 0.78 * pow(normalizedVel, 0.75)
            let pressureFactor: CGFloat = pressure > 0.05 && pressure < 0.99 ? (0.65 + 0.7 * pressure) : 1.0
            target = baseWidth * velocityFactor * pressureFactor

        case .pen:
            let normalizedVel = min(max((velocity - 100.0) / 1600.0, 0.0), 1.0)
            let velocityFactor = 1.04 - 0.18 * normalizedVel
            target = baseWidth * velocityFactor

        case .highlighter:
            target = baseWidth * 3.0

        case .laser:
            target = max(baseWidth * 0.9, 5.0)

        default:
            target = baseWidth
        }

        if let prev = prevWidth {
            // Smooth width transitions to avoid sudden bulges
            return prev * 0.65 + target * 0.35
        }
        return target
    }

    /// Applies natural start & end tapering (笔锋) to a soft brush stroke.
    static func applyTapering(to points: [StrokePoint], tool: ToolKind) -> [StrokePoint] {
        guard points.count >= 3, tool == .softBrush || tool == .pen else {
            return points
        }

        var result = points
        let n = result.count

        // Compute cumulative arc length
        var lengths = [CGFloat](repeating: 0, count: n)
        for i in 1..<n {
            lengths[i] = lengths[i - 1] + hypot(
                result[i].location.x - result[i - 1].location.x,
                result[i].location.y - result[i - 1].location.y
            )
        }
        let totalLength = lengths.last ?? 0
        guard totalLength > 4 else { return result }

        let startTaperLen: CGFloat = tool == .softBrush ? min(18.0, totalLength * 0.25) : min(8.0, totalLength * 0.15)
        let endTaperLen: CGFloat = tool == .softBrush ? min(30.0, totalLength * 0.35) : min(14.0, totalLength * 0.20)

        for i in 0..<n {
            var factor: CGFloat = 1.0
            let distFromStart = lengths[i]
            let distFromEnd = totalLength - lengths[i]

            if distFromStart < startTaperLen && startTaperLen > 0 {
                let t = distFromStart / startTaperLen
                let minRatio: CGFloat = tool == .softBrush ? 0.30 : 0.65
                factor = min(factor, minRatio + (1.0 - minRatio) * sin(t * .pi / 2))
            }
            if distFromEnd < endTaperLen && endTaperLen > 0 {
                let t = distFromEnd / endTaperLen
                let minRatio: CGFloat = tool == .softBrush ? 0.12 : 0.45
                factor = min(factor, minRatio + (1.0 - minRatio) * pow(t, 0.75))
            }

            result[i].width = max(result[i].width * factor, 0.7)
        }

        return result
    }

    /// Subdivides points using Catmull-Rom spline interpolation for silky curves.
    static func catmullRomSubdivide(_ points: [StrokePoint], stepsPerSegment: Int = 4) -> [StrokePoint] {
        guard points.count >= 3 else { return points }

        var output: [StrokePoint] = []
        output.reserveCapacity(points.count * stepsPerSegment)

        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]

            let dist = hypot(p2.location.x - p1.location.x, p2.location.y - p1.location.y)
            let steps = dist < 3.0 ? 1 : min(max(Int(dist / 3.0), 2), stepsPerSegment * 2)

            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                let loc = catmullRomPoint(p0.location, p1.location, p2.location, p3.location, t: t)
                let w = p1.width + (p2.width - p1.width) * t
                output.append(StrokePoint(
                    location: loc,
                    timestamp: p1.timestamp,
                    pressure: p1.pressure,
                    velocity: p1.velocity,
                    width: w
                ))
            }
        }
        if let last = points.last {
            output.append(last)
        }
        return output
    }

    private static func catmullRomPoint(
        _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, t: CGFloat
    ) -> CGPoint {
        let t2 = t * t
        let t3 = t2 * t
        let x = 0.5 * (
            (2 * p1.x) +
            (-p0.x + p2.x) * t +
            (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 +
            (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3
        )
        let y = 0.5 * (
            (2 * p1.y) +
            (-p0.y + p2.y) * t +
            (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 +
            (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3
        )
        return CGPoint(x: x, y: y)
    }

    /// Builds a variable-width closed ribbon CGPath from spline points.
    static func buildVariableWidthPath(from rawPoints: [StrokePoint], tool: ToolKind) -> CGPath? {
        let tapered = applyTapering(to: rawPoints, tool: tool)
        let points = catmullRomSubdivide(tapered)
        guard !points.isEmpty else { return nil }

        if points.count == 1 {
            let p = points[0]
            let r = max(p.width / 2, 1.0)
            return CGPath(ellipseIn: CGRect(x: p.location.x - r, y: p.location.y - r, width: r * 2, height: r * 2), transform: nil)
        }

        var leftPoints: [CGPoint] = []
        var rightPoints: [CGPoint] = []
        leftPoints.reserveCapacity(points.count)
        rightPoints.reserveCapacity(points.count)

        for i in 0..<points.count {
            let curr = points[i].location
            let prev = points[max(i - 1, 0)].location
            let next = points[min(i + 1, points.count - 1)].location

            var dx = next.x - prev.x
            var dy = next.y - prev.y
            let len = hypot(dx, dy)
            if len < 0.0001 {
                dx = 1
                dy = 0
            } else {
                dx /= len
                dy /= len
            }

            // Normal vector (-dy, dx)
            let nx = -dy
            let ny = dx
            let r = max(points[i].width * 0.5, 0.4)

            leftPoints.append(CGPoint(x: curr.x + nx * r, y: curr.y + ny * r))
            rightPoints.append(CGPoint(x: curr.x - nx * r, y: curr.y - ny * r))
        }

        let path = CGMutablePath()
        path.move(to: leftPoints[0])
        for i in 1..<leftPoints.count {
            path.addLine(to: leftPoints[i])
        }

        // Smooth end cap
        if let lastCenter = points.last?.location, let lastWidth = points.last?.width {
            let r = max(lastWidth * 0.5, 0.4)
            let pPrev = points[points.count - 2].location
            let angle = atan2(lastCenter.y - pPrev.y, lastCenter.x - pPrev.x)
            path.addArc(center: lastCenter, radius: r, startAngle: angle + .pi / 2, endAngle: angle - .pi / 2, clockwise: true)
        }

        for i in stride(from: rightPoints.count - 1, through: 0, by: -1) {
            path.addLine(to: rightPoints[i])
        }

        // Smooth start cap
        if let firstCenter = points.first?.location, let firstWidth = points.first?.width {
            let r = max(firstWidth * 0.5, 0.4)
            let pNext = points[1].location
            let angle = atan2(pNext.y - firstCenter.y, pNext.x - firstCenter.x)
            path.addArc(center: firstCenter, radius: r, startAngle: angle - .pi / 2, endAngle: angle + .pi / 2, clockwise: true)
        }

        path.closeSubpath()
        return path
    }
}
