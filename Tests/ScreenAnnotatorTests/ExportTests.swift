import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class ExportTests: XCTestCase {}
#else
import Testing
struct ExportTests {}
#endif

@MainActor
extension ExportTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testRetinaCompositionExcludesSelectionAndKeepsBackgroundUnderEraser() throws {
        let state = AppState(defaults: nil)
        let canvas = CanvasView(appState: state)
        canvas.frame = CGRect(x: 0, y: 0, width: 100, height: 60)
        let background = NSImage(size: canvas.bounds.size, flipped: false) { rect in
            NSColor.blue.withAlphaComponent(0.5).setFill()
            rect.fill()
            return true
        }
        state.isFrozen = true
        state.frozenImage = background
        let line = ShapeItem(kind: .line, start: CGPoint(x: 10, y: 30), end: CGPoint(x: 90, y: 30), color: .red, lineWidth: 6)
        state.addItem(.shape(line))
        state.addItem(.pixelEraser(PixelEraserItem(points: [CGPoint(x: 50, y: 30)], width: 14)))
        state.selectedItemIDs = [line.id]
        state.selectionBoundingBox = CGRect(x: 10, y: 10, width: 80, height: 40)
        let result = try canvas.renderCompositeBitmap(background: background, scale: 2)
        expectEqual(result.pixelsWide, 200)
        expectEqual(result.pixelsHigh, 120)
        expectEqual(result.size, canvas.bounds.size)
        let pixels = try unwrap(NSBitmapImageRep(data: try unwrap(result.representation(using: .png, properties: [:]))))
        expectEqual(pixels.pixelsWide, 200)
        expectNear(try unwrap(pixels.colorAt(x: 60, y: 60)).redComponent, 1, accuracy: 0.02)
        for (x, y) in [(20, 20), (100, 60), (5, 5)] {
            let pixel = try unwrap(pixels.colorAt(x: x, y: y))
            expectNear(pixel.blueComponent, 1, accuracy: 0.02)
            expectNear(pixel.alphaComponent, 0.5, accuracy: 0.02)
        }
    }
}

@MainActor
extension ExportTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testMarqueeAndLaserDoNotAlterExport() throws {
        _ = NSApplication.shared
        let state = AppState(defaults: nil)
        let canvas = CanvasView(appState: state)
        let window = KeyableOverlayWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 120),
                                          styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = canvas
        let background = NSImage(size: canvas.bounds.size, flipped: false) { bounds in
            NSColor.white.setFill()
            bounds.fill()
            return true
        }
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try unwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                                          clickCount: 1, pressure: 0))
        }
        func bitmap() throws -> Data {
            let image = try canvas.renderCompositeBitmap(background: background, scale: 1)
            return try unwrap(image.representation(using: .png, properties: [:]))
        }
        let baseline = try bitmap()
        let start = CGPoint(x: 20, y: 20), end = CGPoint(x: 140, y: 100)
        state.selectTool(.pointer)
        canvas.mouseDown(with: try event(.leftMouseDown, start))
        canvas.mouseDragged(with: try event(.leftMouseDragged, end))
        expectEqual(try bitmap(), baseline)
        canvas.mouseUp(with: try event(.leftMouseUp, end))
        state.selectTool(.laser)
        canvas.mouseDown(with: try event(.leftMouseDown, start))
        canvas.mouseDragged(with: try event(.leftMouseDragged, end))
        expectEqual(try bitmap(), baseline)
        canvas.mouseUp(with: try event(.leftMouseUp, end))
    }
}
