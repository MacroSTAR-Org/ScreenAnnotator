import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class ShortcutTests: XCTestCase {}
#else
import Testing
struct ShortcutTests {}
#endif

@MainActor
extension ShortcutTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testToolKeysAndHelpShareMapping() {
        let state = AppState(defaults: nil)
        let keys: [(String, ToolKind)] = [("v", .pointer), ("b", .softBrush), ("p", .pen), ("h", .highlighter),
                                         ("l", .laser), ("a", .arrow), ("r", .rectangle), ("o", .ellipse),
                                         ("t", .text), ("e", .strokeEraser)]
        for (key, tool) in keys {
            expectEqual(state.handleToolShortcut(key, modifiers: []), true)
            expectEqual(state.activeTool, tool)
            expectEqual(tool.help.contains("(\(key.uppercased()))"), true)
        }
        expectEqual(state.handleToolShortcut("E", modifiers: .shift), true)
        expectEqual(state.activeTool, .pixelEraser)
        expectEqual(ToolKind.pixelEraser.help, "像素擦 (Shift+E)")
        for modifier: NSEvent.ModifierFlags in [.control, .command, .option, .shift, .function] {
            expectEqual(state.handleToolShortcut("a", modifiers: modifier), false)
            expectEqual(state.activeTool, .pixelEraser)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testWidthStepAndBounds() {
        let state = AppState(defaults: nil)
        expectEqual(state.handleToolShortcut("[", modifiers: []), true)
        expectEqual(state.lineWidth, 5)
        for _ in 0...24 { _ = state.handleToolShortcut("]", modifiers: []) }
        expectEqual(state.lineWidth, 22)
        for _ in 0...24 { _ = state.handleToolShortcut("[", modifiers: []) }
        expectEqual(state.lineWidth, 2)
        expectEqual(state.handleToolShortcut("]", modifiers: .command), false)
        expectEqual(state.lineWidth, 2)
    }
}

@MainActor
extension ShortcutTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testAppKitRoutesTypingToEditorAndShortcutsToCanvas() throws {
        _ = NSApplication.shared
        let state = AppState(defaults: nil)
        let window = KeyableOverlayWindow(contentRect: CGRect(x: 0, y: 0, width: 360, height: 100),
                                          styleMask: .borderless, backing: .buffered, defer: false)
        let canvas = CanvasView(appState: state)
        window.contentView = canvas
        let editor = NSTextField(frame: CGRect(x: 0, y: 0, width: 300, height: 30))
        canvas.addSubview(editor)
        expectEqual(window.makeFirstResponder(editor), true)
        let field = try unwrap(window.firstResponder as? NSTextView)
        func send(_ key: String, _ code: UInt16) throws {
            let event = try unwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                    characters: key, charactersIgnoringModifiers: key,
                                                    isARepeat: false, keyCode: code))
            window.sendEvent(event)
        }
        try send("p", 35)
        try send("]", 30)
        expectEqual(field.string, "p]")
        expectEqual(state.activeTool, .softBrush)
        expectEqual(state.lineWidth, 6)
        expectEqual(window.makeFirstResponder(canvas), true)
        try send("p", 35)
        try send("]", 30)
        expectEqual(state.activeTool, .pen)
        expectEqual(state.lineWidth, 7)
    }
}
