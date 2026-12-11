import AppKit
import SwiftUI

enum ToolKind: String, CaseIterable, Identifiable {
    case pointer = "选择"
    case softBrush = "软笔"
    case pen = "钢笔"
    case highlighter = "荧光笔"
    case laser = "激光笔"
    case line = "直线"
    case arrow = "箭头"
    case rectangle = "矩形"
    case ellipse = "椭圆"
    case text = "文字"
    case mosaic = "高斯模糊"
    case strokeEraser = "线擦"
    case pixelEraser = "像素擦"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .pointer: return "cursorarrow"
        case .softBrush: return "paintbrush.pointed.fill"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .laser: return "wand.and.stars"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .mosaic: return "drop.halffull"
        case .strokeEraser: return "eraser"
        case .pixelEraser: return "eraser.fill"
        }
    }
}

enum MathOverlayMode: String, CaseIterable, Identifiable {
    case none = "无网格"
    case grid = "方格纸"
    case cartesian = "坐标系"
    case polar = "极坐标"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .none: return "square.dashed"
        case .grid: return "grid"
        case .cartesian: return "plus.viewfinder"
        case .polar: return "scope"
        }
    }
}

struct StrokePoint {
    var location: CGPoint
    var timestamp: TimeInterval
    var pressure: CGFloat
    var velocity: CGFloat
    var width: CGFloat
}

enum SnappedShapeKind: Equatable {
    case line
    case arrow
    case rectangle
    case ellipse
    case triangle
    case smoothedCurve
}

struct StrokeItem: Identifiable {
    let id = UUID()
    var points: [StrokePoint]
    var color: NSColor
    var baseWidth: CGFloat
    var toolKind: ToolKind
    var isDashed: Bool = false
    var snappedKind: SnappedShapeKind? = nil
    var snappedGeometry: [CGPoint] = []
    var cachedPath: CGPath? = nil
}

enum ShapeKind {
    case line
    case arrow
    case rectangle
    case ellipse
    case triangle
}

struct ShapeItem: Identifiable {
    let id = UUID()
    var kind: ShapeKind
    var start: CGPoint
    var end: CGPoint
    var extraPoints: [CGPoint] = []
    var color: NSColor
    var lineWidth: CGFloat
    var isDashed: Bool = false
}

struct TextItem: Identifiable {
    let id = UUID()
    var position: CGPoint
    var text: String
    var color: NSColor
    var fontSize: CGFloat
}

struct FunctionItem: Identifiable {
    let id = UUID()
    var expression: String
    var points: [[CGPoint]]
    var color: NSColor
    var lineWidth: CGFloat
}

struct MosaicItem: Identifiable {
    let id = UUID()
    var rect: CGRect
    var blurRadius: CGFloat = 8.0
    var blurIntensity: CGFloat = 0.65
    var cachedBlurImage: NSImage? = nil
}

struct PixelEraserItem: Identifiable {
    let id = UUID()
    var points: [CGPoint]
    var width: CGFloat
}

enum AnnotationItem: Identifiable {
    case stroke(StrokeItem)
    case shape(ShapeItem)
    case text(TextItem)
    case functionCurve(FunctionItem)
    case mosaic(MosaicItem)
    case pixelEraser(PixelEraserItem)

    var id: UUID {
        switch self {
        case .stroke(let s): return s.id
        case .shape(let s): return s.id
        case .text(let t): return t.id
        case .functionCurve(let f): return f.id
        case .mosaic(let m): return m.id
        case .pixelEraser(let p): return p.id
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var activeTool: ToolKind = .softBrush
    @Published var selectedColor: NSColor = NSColor(srgbRed: 0.96, green: 0.26, blue: 0.21, alpha: 1.0)
    @Published var lineWidth: CGFloat = 6.0
    @Published var blurIntensity: CGFloat = 0.88 // Adjustable 0.35 ... 1.00 with .hudWindow material
    @Published var isDashed: Bool = false

    @Published var selectedItemIDs: Set<UUID> = []
    @Published var selectionBoundingBox: CGRect? = nil

    @Published var isHidden: Bool = false       // Option+A: hide/show both annotations & toolbar
    @Published var isClickThrough: Bool = false // Toolbar button: click-through only, toolbar stays visible
    @Published var isFrozen: Bool = false
    @Published var frozenImage: NSImage? = nil

    @Published var holdToSnapEnabled: Bool = true
    @Published var angleSnapEnabled: Bool = true
    @Published var snapToGrid: Bool = false
    @Published var mathOverlay: MathOverlayMode = .none
    @Published var showMathDrawer: Bool = false
    @Published var functionExpression: String = "sin(x)"

    @Published var items: [AnnotationItem] = []
    private var undoStack: [[AnnotationItem]] = []
    private var redoStack: [[AnnotationItem]] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    let presetColors: [NSColor] = [
        NSColor(srgbRed: 0.96, green: 0.26, blue: 0.21, alpha: 1.0),
        NSColor(srgbRed: 0.13, green: 0.59, blue: 0.95, alpha: 1.0),
        NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1.0),
        NSColor(srgbRed: 1.00, green: 0.76, blue: 0.03, alpha: 1.0),
        NSColor(srgbRed: 0.68, green: 0.32, blue: 0.87, alpha: 1.0),
        NSColor.white,
        NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1.0)
    ]

    let mathSymbols: [String] = [
        "∠", "⊥", "∥", "△", "≅", "∼", "∴", "∵",
        "∑", "∫", "√", "∞", "π", "θ", "α", "β",
        "→", "±", "≠", "≤", "≥", "°"
    ]

    var onCanvasCacheInvalidated: (() -> Void)?
    var onCanvasNeedsDisplay: (() -> Void)?
    var onToggleFreeze: (() -> Void)?
    var onExportToClipboard: (() -> Void)?
    var onSaveToFile: (() -> Void)?
    var onToggleClickThrough: (() -> Void)?
    var onToggleHideShow: (() -> Void)?
    var onInsertSymbol: ((String) -> Void)?
    var onPlotFunction: ((String) -> Void)?
    var onToolChanged: ((ToolKind) -> Void)?
    var onQuit: (() -> Void)?

    func selectTool(_ tool: ToolKind) {
        activeTool = tool
        onToolChanged?(tool)
        if isClickThrough {
            onToggleClickThrough?()
        }
    }

    func pushUndoSnapshot() {
        undoStack.append(items)
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    func addItem(_ item: AnnotationItem) {
        pushUndoSnapshot()
        items.append(item)
        onCanvasCacheInvalidated?()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(items)
        items = previous
        onCanvasCacheInvalidated?()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(items)
        items = next
        onCanvasCacheInvalidated?()
    }

    func clearAll() {
        guard !items.isEmpty else { return }
        pushUndoSnapshot()
        items.removeAll()
        selectedItemIDs.removeAll()
        selectionBoundingBox = nil
        onCanvasCacheInvalidated?()
    }

    var selectedHasBlur: Bool {
        items.contains { item in
            if case .mosaic = item, selectedItemIDs.contains(item.id) { return true }
            return false
        }
    }

    var selectedHasStrokeOrShape: Bool {
        items.contains { item in
            guard selectedItemIDs.contains(item.id) else { return false }
            switch item {
            case .stroke, .shape, .text, .functionCurve: return true
            default: return false
            }
        }
    }

    func updateSelectedColor(_ color: NSColor) {
        guard !selectedItemIDs.isEmpty else { return }
        pushUndoSnapshot()
        for i in 0..<items.count where selectedItemIDs.contains(items[i].id) {
            switch items[i] {
            case .stroke(var s): s.color = color; items[i] = .stroke(s)
            case .shape(var sh): sh.color = color; items[i] = .shape(sh)
            case .text(var t): t.color = color; items[i] = .text(t)
            case .functionCurve(var f): f.color = color; items[i] = .functionCurve(f)
            default: break
            }
        }
        onCanvasCacheInvalidated?()
    }

    func updateSelectedLineWidth(_ width: CGFloat) {
        guard !selectedItemIDs.isEmpty else { return }
        for i in 0..<items.count where selectedItemIDs.contains(items[i].id) {
            switch items[i] {
            case .stroke(var s):
                s.baseWidth = width
                for j in 0..<s.points.count {
                    s.points[j].width = width * (s.points[j].width / max(s.baseWidth, 1))
                }
                s.cachedPath = nil
                items[i] = .stroke(s)
            case .shape(var sh):
                sh.lineWidth = width
                items[i] = .shape(sh)
            case .text(var t):
                t.fontSize = max(width * 3.2, 16)
                items[i] = .text(t)
            case .functionCurve(var f):
                f.lineWidth = max(width * 0.65, 2.0)
                items[i] = .functionCurve(f)
            default: break
            }
        }
        onCanvasCacheInvalidated?()
    }

    func updateSelectedBlurIntensity(_ intensity: CGFloat) {
        guard !selectedItemIDs.isEmpty else { return }
        for i in 0..<items.count where selectedItemIDs.contains(items[i].id) {
            if case .mosaic(var m) = items[i] {
                m.blurIntensity = intensity
                m.blurRadius = 2.0 + intensity * 16.0
                items[i] = .mosaic(m)
            }
        }
        onCanvasCacheInvalidated?()
    }

    func toggleSelectedDashed() {
        guard !selectedItemIDs.isEmpty else { return }
        pushUndoSnapshot()
        for i in 0..<items.count where selectedItemIDs.contains(items[i].id) {
            switch items[i] {
            case .stroke(var s): s.isDashed.toggle(); s.cachedPath = nil; items[i] = .stroke(s)
            case .shape(var sh): sh.isDashed.toggle(); items[i] = .shape(sh)
            default: break
            }
        }
        onCanvasCacheInvalidated?()
    }

    func deleteSelectedItems() {
        guard !selectedItemIDs.isEmpty else { return }
        pushUndoSnapshot()
        items.removeAll { selectedItemIDs.contains($0.id) }
        selectedItemIDs.removeAll()
        selectionBoundingBox = nil
        onCanvasCacheInvalidated?()
    }
}
