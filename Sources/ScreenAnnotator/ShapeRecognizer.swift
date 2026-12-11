import CoreGraphics
import Foundation

struct RecognizedShapeResult {
    let kind: SnappedShapeKind
    let geometry: [CGPoint] // Meaning depends on kind: line=[start,end], rect=[minX/minY, maxX/maxY], ellipse=[minX/minY, maxX/maxY], triangle=[p1,p2,p3], smoothedCurve=[pts...]
    let toastMessage: String
}

enum ShapeRecognizer {

    static func recognize(
        points rawStrokePoints: [StrokePoint],
        angleSnap: Bool
    ) -> RecognizedShapeResult? {
        let pts = rawStrokePoints.map { $0.location }
        guard pts.count >= 5 else { return nil }

        let totalLength = polylineLength(pts)
        guard totalLength > 22 else { return nil }

        let start = pts.first!
        let end = pts.last!
        let directDist = hypot(end.x - start.x, end.y - start.y)
        let box = boundingBox(of: pts)
        let boxDiag = hypot(box.width, box.height)

        // 1. Check Straight Line (open stroke where points stay close to start->end chord)
        if directDist > 20 && directDist / totalLength > 0.86 {
            let maxDev = maxPerpendicularDistance(points: pts, lineStart: start, lineEnd: end)
            if maxDev / directDist < 0.095 || maxDev < 10.0 {
                let snappedEnd = angleSnap ? snapAngle(from: start, to: end) : end
                return RecognizedShapeResult(
                    kind: .line,
                    geometry: [start, snappedEnd],
                    toastMessage: "已自动拉直为直线"
                )
            }
        }

        // 2. Check Closed Shapes (Circle, Ellipse, Triangle, Rectangle)
        let isClosed = directDist < max(38.0, boxDiag * 0.28)
        if isClosed && boxDiag > 28 {
            // Try Polygon simplification first (Triangle / Rectangle)
            let closedPts = pts + [start]
            let epsilon = max(10.0, boxDiag * 0.055)
            let simplified = ramerDouglasPeucker(closedPts, epsilon: epsilon)
            // Remove duplicate closing point if very close to first
            var vertices = simplified
            if vertices.count > 1, hypot(vertices.last!.x - vertices.first!.x, vertices.last!.y - vertices.first!.y) < epsilon * 1.2 {
                vertices.removeLast()
            }

            if vertices.count == 3 {
                return RecognizedShapeResult(
                    kind: .triangle,
                    geometry: vertices,
                    toastMessage: "已规整为三角形"
                )
            }

            if vertices.count == 4 && isRoughlyRectangular(vertices) {
                // Snap to axis-aligned rectangle (or square if close)
                var rect = box
                if abs(rect.width - rect.height) / max(rect.width, rect.height) < 0.12 {
                    let side = (rect.width + rect.height) / 2
                    let cx = rect.midX
                    let cy = rect.midY
                    rect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
                }
                return RecognizedShapeResult(
                    kind: .rectangle,
                    geometry: [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)],
                    toastMessage: abs(rect.width - rect.height) < 1 ? "已规整为正方形" : "已规整为矩形"
                )
            }

            // Try Circle / Ellipse fit
            if isRoughlyElliptical(pts, in: box) {
                var rect = box
                let ratio = rect.width / max(rect.height, 1)
                let isCircle = ratio > 0.82 && ratio < 1.22
                if isCircle {
                    let d = (rect.width + rect.height) / 2
                    rect = CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)
                }
                return RecognizedShapeResult(
                    kind: .ellipse,
                    geometry: [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)],
                    toastMessage: isCircle ? "已规整为正圆" : "已规整为椭圆"
                )
            }
        }

        // 3. Fallback: Smooth / Straighten open math curve (e.g. parabola, sine wave, arc)
        let smoothed = smoothCurve(pts, tolerance: max(3.5, boxDiag * 0.015))
        if smoothed.count >= 3 {
            return RecognizedShapeResult(
                kind: .smoothedCurve,
                geometry: smoothed,
                toastMessage: "已平滑规整曲线"
            )
        }

        return nil
    }

    // MARK: - Helpers

    private static func snapAngle(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = hypot(dx, dy)
        guard len > 1 else { return end }

        let angle = atan2(dy, dx)
        let snapAnglesDeg: [CGFloat] = [0, 30, 45, 60, 90, 120, 135, 150, 180, -30, -45, -60, -90, -120, -135, -150, -180]
        let thresholdRad: CGFloat = 5.5 * .pi / 180.0

        for deg in snapAnglesDeg {
            let target = deg * .pi / 180.0
            if abs(angle - target) < thresholdRad {
                return CGPoint(x: start.x + len * cos(target), y: start.y + len * sin(target))
            }
        }
        return end
    }

    private static func polylineLength(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count >= 2 else { return 0 }
        var sum: CGFloat = 0
        for i in 1..<pts.count {
            sum += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        return sum
    }

    private static func boundingBox(of pts: [CGPoint]) -> CGRect {
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for p in pts {
            minX = min(minX, p.x)
            minY = min(minY, p.y)
            maxX = max(maxX, p.x)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
    }

    private static func maxPerpendicularDistance(points: [CGPoint], lineStart: CGPoint, lineEnd: CGPoint) -> CGFloat {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y
        let len = hypot(dx, dy)
        guard len > 0.001 else { return 0 }
        var maxD: CGFloat = 0
        for p in points {
            let d = abs(dy * p.x - dx * p.y + lineEnd.x * lineStart.y - lineEnd.y * lineStart.x) / len
            if d > maxD { maxD = d }
        }
        return maxD
    }

    private static func ramerDouglasPeucker(_ pts: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard pts.count >= 3 else { return pts }
        var maxDist: CGFloat = 0
        var index = 0
        let first = pts.first!
        let last = pts.last!

        let dx = last.x - first.x
        let dy = last.y - first.y
        let len = hypot(dx, dy)

        for i in 1..<(pts.count - 1) {
            let d: CGFloat
            if len < 0.001 {
                d = hypot(pts[i].x - first.x, pts[i].y - first.y)
            } else {
                d = abs(dy * pts[i].x - dx * pts[i].y + last.x * first.y - last.y * first.x) / len
            }
            if d > maxDist {
                maxDist = d
                index = i
            }
        }

        if maxDist > epsilon {
            let left = ramerDouglasPeucker(Array(pts[0...index]), epsilon: epsilon)
            let right = ramerDouglasPeucker(Array(pts[index..<pts.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        } else {
            return [first, last]
        }
    }

    private static func isRoughlyRectangular(_ vertices: [CGPoint]) -> Bool {
        guard vertices.count == 4 else { return false }
        var rightAngleCount = 0
        for i in 0..<4 {
            let pPrev = vertices[(i + 3) % 4]
            let pCurr = vertices[i]
            let pNext = vertices[(i + 1) % 4]

            let v1 = CGPoint(x: pPrev.x - pCurr.x, y: pPrev.y - pCurr.y)
            let v2 = CGPoint(x: pNext.x - pCurr.x, y: pNext.y - pCurr.y)
            let l1 = hypot(v1.x, v1.y)
            let l2 = hypot(v2.x, v2.y)
            guard l1 > 5 && l2 > 5 else { return false }
            let cosAngle = abs((v1.x * v2.x + v1.y * v2.y) / (l1 * l2))
            if cosAngle < 0.36 { // within ~21 degrees of 90°
                rightAngleCount += 1
            }
        }
        return rightAngleCount >= 3
    }

    private static func isRoughlyElliptical(_ pts: [CGPoint], in box: CGRect) -> Bool {
        let cx = box.midX
        let cy = box.midY
        let rx = max(box.width / 2, 1)
        let ry = max(box.height / 2, 1)

        var errorSum: CGFloat = 0
        for p in pts {
            let nx = (p.x - cx) / rx
            let ny = (p.y - cy) / ry
            let r = hypot(nx, ny)
            errorSum += abs(r - 1.0)
        }
        let meanError = errorSum / CGFloat(pts.count)
        return meanError < 0.20
    }

    private static func smoothCurve(_ pts: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        let simplified = ramerDouglasPeucker(pts, epsilon: tolerance)
        guard simplified.count >= 3 else { return simplified }
        // Apply 2 passes of Chaikin corner cutting while preserving endpoints
        var current = simplified
        for _ in 0..<2 {
            var next: [CGPoint] = [current.first!]
            for i in 0..<(current.count - 1) {
                let p0 = current[i]
                let p1 = current[i + 1]
                let q = CGPoint(x: 0.75 * p0.x + 0.25 * p1.x, y: 0.75 * p0.y + 0.25 * p1.y)
                let r = CGPoint(x: 0.25 * p0.x + 0.75 * p1.x, y: 0.25 * p0.y + 0.75 * p1.y)
                next.append(q)
                next.append(r)
            }
            next.append(current.last!)
            current = next
        }
        return current
    }
}
