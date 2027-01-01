import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class PreferencesTests: XCTestCase {}
#else
import Testing
struct PreferencesTests {}
#endif

@MainActor
extension PreferencesTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testRoundTripAndInvalidValues() throws {
        let name = "ScreenAnnotatorTests.\(UUID())"
        let defaults = try unwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        state.selectTool(.pen)
        state.selectedColor = NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 0.8)
        state.lineWidth = 12.5
        state.isDashed = true
        state.holdToSnapEnabled = false
        state.angleSnapEnabled = false
        state.snapToGrid = true
        state.mathOverlay = .polar
        state.preferences?.set([-1400, 90], for: .toolbarOrigin)
        let restored = AppState(defaults: defaults)
        expectEqual(restored.activeTool, .pen)
        expectNear(restored.selectedColor.greenComponent, 0.4, accuracy: 0.001)
        expectNear(restored.selectedColor.alphaComponent, 0.8, accuracy: 0.001)
        expectEqual(restored.lineWidth, 12.5)
        expectEqual(restored.isDashed, true)
        expectEqual(restored.holdToSnapEnabled, false)
        expectEqual(restored.angleSnapEnabled, false)
        expectEqual(restored.snapToGrid, true)
        expectEqual(restored.mathOverlay, .polar)
        expectEqual(restored.preferences?.toolbarOrigin, CGPoint(x: -1400, y: 90))

        defaults.set("unknown", forKey: "activeTool")
        defaults.set("unknown", forKey: "mathOverlay")
        defaults.set(23, forKey: "lineWidth")
        defaults.set([0, 1, 2, 1], forKey: "selectedColor")
        defaults.set("false", forKey: "angleSnapEnabled")
        defaults.set([1], forKey: "toolbarOrigin")
        let validated = AppState(defaults: defaults)
        expectEqual(validated.activeTool, .softBrush)
        expectEqual(validated.mathOverlay, MathOverlayMode.none)
        expectEqual(validated.lineWidth, 6)
        expectEqual(validated.selectedColor, validated.presetColors[0])
        expectEqual(validated.angleSnapEnabled, true)
        expectEqual(validated.isDashed, true)
        expectEqual(validated.preferences?.toolbarOrigin, nil)
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testRestoreOnSecondaryAndFallbackAfterDisconnect() {
        let primary = CGRect(x: 0, y: 50, width: 1200, height: 800)
        let secondary = CGRect(x: -1500, y: 0, width: 1500, height: 900)
        let saved = CGPoint(x: -1300, y: 95)
        let size = CGSize(width: 1000, height: 42)
        let restored = ScreenLayout.restoredToolbarFrame(size: size, origin: saved, visibleFrames: [primary, secondary], primary: primary)
        expectEqual(restored.origin, saved)
        let fallback = ScreenLayout.restoredToolbarFrame(size: size, origin: saved, visibleFrames: [primary], primary: primary)
        expectEqual(fallback.origin, CGPoint(x: 100, y: 64))
    }
}
