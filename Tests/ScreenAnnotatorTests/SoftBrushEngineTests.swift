import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class SoftBrushEngineTests: XCTestCase {}
#else
import Testing
struct SoftBrushEngineTests {}
#endif

extension SoftBrushEngineTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testOneEuroConvergenceAndReset() {
        let filter = OneEuroFilter2D()
        expectEqual(filter.filter(point: .zero, timestamp: 0), .zero)
        let target = CGPoint(x: 80, y: -60)
        var error: CGFloat = 100
        for i in 1...120 {
            let point = filter.filter(point: target, timestamp: Double(i) / 60)
            let distance = hypot(point.x - target.x, point.y - target.y)
            if i == 1 { expectEqual(distance > 1, true) }
            expectEqual(distance <= error + 1e-10, true)
            error = distance
        }
        expectEqual(error < 1e-5, true)
        filter.reset()
        expectEqual(filter.filter(point: .zero, timestamp: 3), .zero)
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testVelocityNarrowsStrokeUntilSaturation() {
        let widths = [60, 200, 600, 1000, 1360, 2000].map {
            SoftBrushEngine.computeWidth(baseWidth: 10, tool: .softBrush, velocity: CGFloat($0), pressure: 0, prevWidth: nil)
        }
        expectNear(widths[0], 12.8, accuracy: 1e-8)
        for i in 1...4 { expectEqual(widths[i] < widths[i - 1], true) }
        expectNear(widths[4], 5, accuracy: 1e-8)
        expectEqual(widths[5], widths[4])
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testTaperingAtBothEnds() {
        let points = (0...20).map {
            StrokePoint(location: CGPoint(x: $0 * 5, y: 0), timestamp: 0, pressure: 0, velocity: 0, width: 10)
        }
        let widths = SoftBrushEngine.applyTapering(to: points, tool: .softBrush).map(\.width)
        expectNear(widths[0], 3, accuracy: 1e-8)
        expectEqual(widths[0] < widths[1], true)
        expectEqual(widths[10], 10)
        expectEqual(widths[19] > widths[20], true)
        expectNear(widths[20], 1.2, accuracy: 1e-8)
        expectEqual(SoftBrushEngine.applyTapering(to: points, tool: .highlighter).map(\.width), points.map(\.width))
    }
}
