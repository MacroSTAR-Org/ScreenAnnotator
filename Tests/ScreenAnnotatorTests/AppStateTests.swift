import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class AppStateTests: XCTestCase {}
#else
import Testing
struct AppStateTests {}
#endif

@MainActor
extension AppStateTests {
    private func item() -> AnnotationItem {
        .text(TextItem(position: .zero, text: "ABC", color: .red, fontSize: 18))
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testAddUndoRedoAndBranch() {
        let state = AppState(defaults: nil)
        let first = item(), second = item()
        state.addItem(first)
        state.addItem(second)
        expectEqual(state.items.map(\.id), [first.id, second.id])
        state.undo()
        expectEqual(state.items.map(\.id), [first.id])
        expectEqual(state.canRedo, true)
        state.redo()
        expectEqual(state.items.map(\.id), [first.id, second.id])
        state.undo()
        state.addItem(item())
        expectEqual(state.canRedo, false)
        expectEqual(state.items.contains { $0.id == second.id }, false)
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testDeleteSelectionAndClearAreReversible() {
        let state = AppState(defaults: nil)
        let first = item(), second = item()
        state.addItem(first)
        state.addItem(second)
        state.selectedItemIDs = [second.id]
        state.selectionBoundingBox = .zero
        state.deleteSelectedItems()
        expectEqual(state.items.map(\.id), [first.id])
        expectEqual(state.selectedItemIDs.isEmpty, true)
        expectEqual(state.selectionBoundingBox, nil)
        state.undo()
        expectEqual(state.items.map(\.id), [first.id, second.id])
        state.selectedItemIDs = [first.id]
        state.selectionBoundingBox = .zero
        state.clearAll()
        expectEqual(state.items.isEmpty, true)
        expectEqual(state.selectedItemIDs.isEmpty, true)
        expectEqual(state.selectionBoundingBox, nil)
        state.undo()
        expectEqual(state.items.map(\.id), [first.id, second.id])
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testOnlyLatestSixtySnapshotsAreKept() {
        let state = AppState(defaults: nil)
        let first = item()
        state.addItem(first)
        for _ in 0..<60 { state.addItem(item()) }
        for _ in 0..<60 { state.undo() }
        expectEqual(state.canUndo, false)
        state.undo()
        expectEqual(state.items.map(\.id), [first.id])
        for _ in 0..<60 { state.redo() }
        expectEqual(state.items.count, 61)
        expectEqual(state.canRedo, false)
    }
}

@MainActor
extension AppStateTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testWidthGesturePreservesNibAndCreatesOneUndoStep() throws {
        let state = AppState(defaults: nil)
        let points = [1.5, 6.0, 3.0].map {
            StrokePoint(location: .zero, timestamp: 0, pressure: 0, velocity: 0, width: $0)
        }
        let stroke = StrokeItem(points: points, color: .red, baseWidth: 6, toolKind: .softBrush,
                                cachedPath: CGMutablePath())
        state.addItem(.stroke(stroke))
        state.selectedItemIDs = [stroke.id]
        func widths() -> [CGFloat] {
            guard case .stroke(let s) = state.items.first else { return [] }
            return [s.baseWidth] + s.points.map(\.width)
        }
        state.setAdjusting(.width, editing: true)
        for w in [8, 10, 12] { state.updateSelectedLineWidth(CGFloat(w)) }
        state.setAdjusting(.width, editing: false)
        expectEqual(widths(), [12, 3, 12, 6])
        if case .stroke(let modified) = state.items.first { expectEqual(modified.cachedPath == nil, true) }
        state.undo()
        expectEqual(state.selectedLineWidth, 6)
        expectEqual(widths(), [6, 1.5, 6, 3])
        state.redo()
        expectEqual(widths(), [12, 3, 12, 6])
        state.updateSelectedLineWidth(4)
        expectEqual(widths(), [4, 1, 4, 2])
        state.undo()
        expectEqual(widths(), [12, 3, 12, 6])
        state.undo()
        state.undo()
        expectEqual(state.items.isEmpty, true)
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testBlurGesturesUndoIndependently() {
        let state = AppState(defaults: nil)
        let blur = MosaicItem(rect: CGRect(x: 0, y: 0, width: 30, height: 20), blurIntensity: 0.5)
        state.addItem(.mosaic(blur))
        state.selectedItemIDs = [blur.id]
        func radius() -> CGFloat? {
            if case .mosaic(let m) = state.items.first { return m.blurRadius }
            return nil
        }
        for value: CGFloat in [1, 0.75] {
            state.setAdjusting(.blur, editing: true)
            state.updateSelectedBlurIntensity(0.6)
            state.updateSelectedBlurIntensity(value)
            state.setAdjusting(.blur, editing: false)
        }
        expectEqual(radius(), 12.5)
        state.undo()
        expectEqual(radius(), 16)
        state.undo()
        expectEqual(state.selectedBlurIntensity, 0.5)
        expectEqual(radius(), 9)
        state.redo()
        expectEqual(radius(), 16)
        state.updateSelectedBlurIntensity(0.5)
        expectEqual(state.canRedo, false)
        state.undo()
        expectEqual(radius(), 16)
    }
}
