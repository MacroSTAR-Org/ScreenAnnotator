import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class ShapeRecognizerTests: XCTestCase {}
#else
import Testing
struct ShapeRecognizerTests {}
#endif

extension ShapeRecognizerTests {
    private func recognize(_ path: [CGPoint], snap: Bool = false) throws -> RecognizedShapeResult {
        let points = path.map { StrokePoint(location: $0, timestamp: 0, pressure: 0, velocity: 0, width: 6) }
        return try unwrap(ShapeRecognizer.recognize(points: points, angleSnap: snap))
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testLineSnapPreservesLengthAndHonorsThreshold() throws {
        let path = (0...5).map { CGPoint(x: $0 * 20, y: $0) }
        let line = try recognize(path)
        expectEqual(line.kind, .line)
        expectEqual(line.geometry, [.zero, CGPoint(x: 100, y: 5)])
        let snapped = try recognize(path, snap: true)
        expectEqual(snapped.kind, .line)
        expectEqual(snapped.geometry.count, 2)
        expectNear(snapped.geometry[1].x, hypot(100.0, 5.0), accuracy: 1e-8)
        expectNear(snapped.geometry[1].y, 0, accuracy: 1e-8)
        let outside = (0...5).map { CGPoint(x: $0 * 20, y: $0 * 3) }
        expectEqual(try recognize(outside, snap: true).geometry.last, outside.last)
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testClosedPolygons() throws {
        let a = CGPoint.zero, b = CGPoint(x: 120, y: 0), c = CGPoint(x: 120, y: 70)
        let rect = try recognize([a, b, c, CGPoint(x: 0, y: 70), a])
        expectEqual(rect.kind, .rectangle)
        expectEqual(rect.geometry, [a, c])
        let top = CGPoint(x: 60, y: 90)
        let triangle = try recognize([a, CGPoint(x: 60, y: 1), b, top, a])
        expectEqual(triangle.kind, .triangle)
        expectEqual(triangle.geometry, [a, b, top])
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testEllipse() throws {
        let path = (0...64).map { i -> CGPoint in
            let t = Double(i) * .pi / 32
            return CGPoint(x: 100 + 90 * cos(t), y: 80 + 50 * sin(t))
        }
        let ellipse = try recognize(path)
        expectEqual(ellipse.kind, .ellipse)
        expectEqual(ellipse.geometry, [CGPoint(x: 10, y: 30), CGPoint(x: 190, y: 130)])
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testRDPPreservesCornersAndDropsNoise() {
        let corner = CGPoint(x: 50, y: 0), end = CGPoint(x: 50, y: 50)
        let path: [CGPoint] = [.zero, CGPoint(x: 20, y: 1), corner, CGPoint(x: 49, y: 20), end]
        expectEqual(ShapeRecognizer.ramerDouglasPeucker(path, epsilon: 2), [.zero, corner, end])
        expectEqual(ShapeRecognizer.ramerDouglasPeucker(path, epsilon: 36), [.zero, end])
    }
}
