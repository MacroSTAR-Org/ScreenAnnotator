import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class ScreenLayoutTests: XCTestCase {}
#else
import Testing
struct ScreenLayoutTests {}
#endif

extension ScreenLayoutTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testDockAndNegativeScreenCoordinates() {
        let screen = CGRect(x: -1440, y: 80, width: 1440, height: 800)
        let size = CGSize(width: 1100, height: 50)
        expectEqual(ScreenLayout.toolbarFrame(size: size, origin: nil, in: screen).origin, CGPoint(x: -1270, y: 94))
        expectEqual(ScreenLayout.toolbarFrame(size: size, origin: .zero, in: screen).origin, CGPoint(x: -1100, y: 80))
        let upper = ScreenLayout.toolbarFrame(size: size, origin: CGPoint(x: -2000, y: 900), in: screen)
        expectEqual(upper.origin, CGPoint(x: -1440, y: 830))
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testNarrowScreenFitsEntireRow() {
        let screen = CGRect(x: 0, y: 40, width: 800, height: 560)
        let frame = ScreenLayout.toolbarFrame(size: CGSize(width: 1200, height: 60), origin: nil, in: screen)
        expectEqual(frame, CGRect(x: 0, y: 54, width: 800, height: 40))
    }
}
