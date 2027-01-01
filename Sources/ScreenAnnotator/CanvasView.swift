import AppKit
import CoreGraphics
import CoreImage

@MainActor
final class CanvasView: NSView, NSTextFieldDelegate {
    private let appState: AppState
    private let filter = OneEuroFilter2D(minCutoff: 1.4, beta: 0.025, dCutoff: 1.0)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var currentStroke: StrokeItem?
    private var currentShape: ShapeItem?
    private var currentMosaicRect: CGRect?
    private var currentPixelEraser: PixelEraserItem?
    private var dragStartPoint: CGPoint?

    // Pointer tool box-selection & 120fps drag-move state
    private var marqueeRect: CGRect?
    private var isDraggingSelection: Bool = false
    private var lastDragPoint: CGPoint = .zero
    private var dragOffset: CGPoint = .zero
    private var dragStartSelectionBox: CGRect?

    // Offscreen cache for committed items (120fps performance)
    private var cachedCommittedImage: NSImage?
    // Live-mode real-time WindowServer Gaussian blur views
    private var liveBlurViews: [UUID: NSVisualEffectView] = [:]

    // Hardware-accelerated CALayer for eraser ring (zero full-screen redraws on mouse move)
    private let eraserRingLayer = CAShapeLayer()

    // Laser pointer trail
    private var laserPoints: [(point: CGPoint, time: TimeInterval)] = []
    private var laserTimer: Timer?

    // Hold-to-Snap timer
    private var holdTimer: Timer?
    private var lastMovementPoint: CGPoint = .zero
    private var isCurrentlySnapped: Bool = false

    // Inline text editor
    private var activeTextField: NSTextField?
    private var pendingTextLocation: CGPoint?

    init(appState: AppState) {
        self.appState = appState
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        eraserRingLayer.fillColor = NSColor.white.withAlphaComponent(0.10).cgColor
        eraserRingLayer.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        eraserRingLayer.lineWidth = 1.5
        eraserRingLayer.isHidden = true
        eraserRingLayer.zPosition = 999
        layer?.addSublayer(eraserRingLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    func invalidateCache() {
        cachedCommittedImage = nil
        syncBlurSubviews()
        needsDisplay = true
    }

    func handleToolChanged(_ tool: ToolKind) {
        if activeTextField != nil && tool != .text {
            commitTextInput()
        }
        if tool != .strokeEraser && tool != .pixelEraser {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            eraserRingLayer.isHidden = true
            CATransaction.commit()
        }
        if tool != .pointer && !appState.selectedItemIDs.isEmpty {
            appState.selectedItemIDs.removeAll()
            appState.selectionBoundingBox = nil
            needsDisplay = true
        }
    }

    private func updateEraserRing(at point: CGPoint?, tool: ToolKind) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guard let point, !appState.isClickThrough, !appState.isHidden,
              (tool == .strokeEraser || tool == .pixelEraser) else {
            eraserRingLayer.isHidden = true
            CATransaction.commit()
            return
        }
        let r: CGFloat = (tool == .pixelEraser) ? max(appState.lineWidth * 1.8, 12.0) : 22.0
        eraserRingLayer.path = CGPath(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2), transform: nil)
        eraserRingLayer.strokeColor = (tool == .pixelEraser ? NSColor.systemCyan : NSColor.white).withAlphaComponent(0.85).cgColor
        eraserRingLayer.isHidden = false
        CATransaction.commit()
    }

    private func syncBlurSubviews() {
        if appState.isFrozen {
            for view in liveBlurViews.values {
                view.removeFromSuperview()
            }
            liveBlurViews.removeAll()
            return
        }

        let activeBlurItems = appState.items.compactMap { item -> MosaicItem? in
            if case .mosaic(let m) = item { return m }
            return nil
        }
        let activeIDs = Set(activeBlurItems.map { $0.id })

        for (id, view) in liveBlurViews where !activeIDs.contains(id) {
            view.removeFromSuperview()
            liveBlurViews.removeValue(forKey: id)
        }

        for item in activeBlurItems {
            if let existing = liveBlurViews[item.id] {
                existing.frame = item.rect
                existing.alphaValue = item.blurIntensity
            } else {
                let blurView = NSVisualEffectView(frame: item.rect)
                blurView.material = .hudWindow
                blurView.blendingMode = .behindWindow
                blurView.state = .active
                blurView.alphaValue = item.blurIntensity
                blurView.wantsLayer = true
                blurView.layer?.cornerRadius = 6
                blurView.layer?.masksToBounds = true
                addSubview(blurView, positioned: .below, relativeTo: activeTextField)
                liveBlurViews[item.id] = blurView
            }
        }
    }

    // MARK: - Keyboard Shortcuts

    override func keyDown(with event: NSEvent) {
        // Field editors (including IME marked text) own all typing and editing shortcuts.
        if activeTextField != nil || window?.firstResponder is NSTextView || NSApp.keyWindow?.firstResponder is NSTextView {
            super.keyDown(with: event)
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let key = event.charactersIgnoringModifiers,
           appState.handleToolShortcut(key, modifiers: flags) { return }
        if flags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z":
                if flags.contains(.shift) {
                    appState.redo()
                } else {
                    appState.undo()
                }
                return
            case "c":
                appState.onExportToClipboard?()
                return
            case "s":
                appState.onSaveToFile?()
                return
            default:
                break
            }
        }
        if event.keyCode == 53 { // ESC
            if !appState.selectedItemIDs.isEmpty {
                appState.selectedItemIDs.removeAll()
                appState.selectionBoundingBox = nil
                needsDisplay = true
                return
            }
        }
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Delete
            if !appState.selectedItemIDs.isEmpty {
                appState.deleteSelectedItems()
                return
            }
        }
        super.keyDown(with: event)
    }

    // MARK: - Mouse Handling

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        updateEraserRing(at: pt, tool: appState.activeTool)
    }

    override func mouseDown(with event: NSEvent) {
        if activeTextField != nil {
            commitTextInput()
            return
        }

        let rawLoc = convert(event.locationInWindow, from: nil)
        let loc = maybeSnapToGrid(rawLoc)
        let now = event.timestamp

        switch appState.activeTool {
        case .pointer:
            if let bbox = appState.selectionBoundingBox, bbox.insetBy(dx: -8, dy: -8).contains(rawLoc), !appState.selectedItemIDs.isEmpty {
                appState.pushUndoSnapshot()
                isDraggingSelection = true
                lastDragPoint = rawLoc
                dragOffset = .zero
                dragStartSelectionBox = bbox
                appState.selectionBoundingBox = nil // Hide inspector while dragging for 120fps
                cachedCommittedImage = nil
                needsDisplay = true
            } else if let idx = findTopmostItemIndex(near: rawLoc) {
                let hitID = appState.items[idx].id
                if event.modifierFlags.contains(.shift) {
                    if appState.selectedItemIDs.contains(hitID) {
                        appState.selectedItemIDs.remove(hitID)
                    } else {
                        appState.selectedItemIDs.insert(hitID)
                    }
                } else {
                    appState.selectedItemIDs = [hitID]
                }
                updateSelectionBoundingBox()
                appState.pushUndoSnapshot()
                isDraggingSelection = true
                lastDragPoint = rawLoc
                dragOffset = .zero
                dragStartSelectionBox = appState.selectionBoundingBox
                appState.selectionBoundingBox = nil
                cachedCommittedImage = nil
                needsDisplay = true
            } else {
                appState.selectedItemIDs.removeAll()
                appState.selectionBoundingBox = nil
                dragStartPoint = rawLoc
                marqueeRect = CGRect(origin: rawLoc, size: .zero)
                isDraggingSelection = false
                needsDisplay = true
            }

        case .softBrush, .pen, .highlighter:
            filter.reset()
            let filtered = filter.filter(point: rawLoc, timestamp: now)
            let pressure = CGFloat(event.pressure)
            let width = SoftBrushEngine.computeWidth(
                baseWidth: appState.lineWidth,
                tool: appState.activeTool,
                velocity: 120,
                pressure: pressure,
                prevWidth: nil
            )
            let pt = StrokePoint(location: filtered, timestamp: now, pressure: pressure, velocity: 120, width: width)
            currentStroke = StrokeItem(
                points: [pt],
                color: appState.selectedColor,
                baseWidth: appState.lineWidth,
                toolKind: appState.activeTool,
                isDashed: appState.isDashed
            )
            lastMovementPoint = filtered
            isCurrentlySnapped = false
            scheduleHoldToSnapTimer()
            needsDisplay = true

        case .laser:
            laserPoints.append((rawLoc, CACurrentMediaTime()))
            startLaserTimer()
            needsDisplay = true

        case .line, .arrow, .rectangle, .ellipse:
            let kind: ShapeKind
            switch appState.activeTool {
            case .line: kind = .line
            case .arrow: kind = .arrow
            case .rectangle: kind = .rectangle
            case .ellipse: kind = .ellipse
            default: kind = .line
            }
            dragStartPoint = loc
            currentShape = ShapeItem(
                kind: kind,
                start: loc,
                end: loc,
                color: appState.selectedColor,
                lineWidth: appState.lineWidth,
                isDashed: appState.isDashed
            )
            needsDisplay = true

        case .mosaic:
            dragStartPoint = rawLoc
            currentMosaicRect = CGRect(origin: rawLoc, size: .zero)
            needsDisplay = true

        case .text:
            beginTextInput(at: loc)

        case .strokeEraser:
            updateEraserRing(at: rawLoc, tool: .strokeEraser)
            appState.pushUndoSnapshot()
            eraseItems(near: rawLoc)

        case .pixelEraser:
            updateEraserRing(at: rawLoc, tool: .pixelEraser)
            let w = max(appState.lineWidth * 3.6, 24.0)
            currentPixelEraser = PixelEraserItem(points: [rawLoc], width: w)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let rawLoc = convert(event.locationInWindow, from: nil)
        let loc = maybeSnapToGrid(rawLoc)
        let now = event.timestamp

        switch appState.activeTool {
        case .pointer:
            if isDraggingSelection {
                let dx = rawLoc.x - lastDragPoint.x
                let dy = rawLoc.y - lastDragPoint.y
                lastDragPoint = rawLoc
                dragOffset.x += dx
                dragOffset.y += dy
                // Move live blur views directly without invalidating offscreen cache
                for item in appState.items where appState.selectedItemIDs.contains(item.id) {
                    if case .mosaic(let m) = item, let blurView = liveBlurViews[m.id] {
                        blurView.frame = m.rect.offsetBy(dx: dragOffset.x, dy: dragOffset.y)
                    }
                }
                needsDisplay = true
            } else if let start = dragStartPoint {
                let rect = CGRect(
                    x: min(start.x, rawLoc.x), y: min(start.y, rawLoc.y),
                    width: abs(rawLoc.x - start.x), height: abs(rawLoc.y - start.y)
                )
                marqueeRect = rect
                var newSelection = Set<UUID>()
                for item in appState.items {
                    if let box = boundingBox(of: item), box.intersects(rect) {
                        newSelection.insert(item.id)
                    }
                }
                appState.selectedItemIDs = newSelection
                needsDisplay = true
            }

        case .softBrush, .pen, .highlighter:
            guard var stroke = currentStroke else { return }

            if isCurrentlySnapped, stroke.snappedKind == .line, stroke.snappedGeometry.count == 2 {
                stroke.snappedGeometry[1] = rawLoc
                currentStroke = stroke
                needsDisplay = true
                return
            }

            let filtered = filter.filter(point: rawLoc, timestamp: now)
            let lastPt = stroke.points.last!
            let dist = hypot(filtered.x - lastPt.location.x, filtered.y - lastPt.location.y)

            if dist < 1.2 { return }

            let dt = max(now - lastPt.timestamp, 1.0 / 240.0)
            let instantVel = dist / CGFloat(dt)
            let smoothedVel = lastPt.velocity * 0.6 + instantVel * 0.4
            let pressure = CGFloat(event.pressure)
            let width = SoftBrushEngine.computeWidth(
                baseWidth: appState.lineWidth,
                tool: appState.activeTool,
                velocity: smoothedVel,
                pressure: pressure,
                prevWidth: lastPt.width
            )

            let pt = StrokePoint(location: filtered, timestamp: now, pressure: pressure, velocity: smoothedVel, width: width)
            stroke.points.append(pt)
            currentStroke = stroke

            if hypot(filtered.x - lastMovementPoint.x, filtered.y - lastMovementPoint.y) > 3.0 {
                lastMovementPoint = filtered
                if !isCurrentlySnapped {
                    scheduleHoldToSnapTimer()
                }
            }
            needsDisplay = true

        case .laser:
            laserPoints.append((rawLoc, CACurrentMediaTime()))
            needsDisplay = true

        case .line, .arrow, .rectangle, .ellipse:
            guard var shape = currentShape, let start = dragStartPoint else { return }
            let shiftHeld = event.modifierFlags.contains(.shift)
            shape.end = shiftHeld ? constrainPoint(from: start, to: loc, kind: shape.kind) : loc
            currentShape = shape
            needsDisplay = true

        case .mosaic:
            guard let start = dragStartPoint else { return }
            currentMosaicRect = CGRect(
                x: min(start.x, rawLoc.x),
                y: min(start.y, rawLoc.y),
                width: abs(rawLoc.x - start.x),
                height: abs(rawLoc.y - start.y)
            )
            needsDisplay = true

        case .strokeEraser:
            updateEraserRing(at: rawLoc, tool: .strokeEraser)
            eraseItems(near: rawLoc)

        case .pixelEraser:
            updateEraserRing(at: rawLoc, tool: .pixelEraser)
            if var eraser = currentPixelEraser {
                if let last = eraser.points.last, hypot(rawLoc.x - last.x, rawLoc.y - last.y) >= 1.5 {
                    eraser.points.append(rawLoc)
                    currentPixelEraser = eraser
                    needsDisplay = true
                }
            }

        case .text:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        cancelHoldToSnapTimer()

        switch appState.activeTool {
        case .pointer:
            if isDraggingSelection {
                if dragOffset.x != 0 || dragOffset.y != 0 {
                    for idx in 0..<appState.items.count where appState.selectedItemIDs.contains(appState.items[idx].id) {
                        translateItem(at: idx, dx: dragOffset.x, dy: dragOffset.y, invalidate: false)
                    }
                }
                isDraggingSelection = false
                dragOffset = .zero
                dragStartSelectionBox = nil
                invalidateCache()
            }
            dragStartPoint = nil
            marqueeRect = nil
            updateSelectionBoundingBox()
            needsDisplay = true

        case .softBrush, .pen, .highlighter:
            if var stroke = currentStroke {
                if stroke.snappedKind == nil && !stroke.isDashed && stroke.toolKind != .highlighter {
                    stroke.cachedPath = SoftBrushEngine.buildVariableWidthPath(from: stroke.points, tool: stroke.toolKind)
                }
                appState.addItem(.stroke(stroke))
                currentStroke = nil
                isCurrentlySnapped = false
            }

        case .line, .arrow, .rectangle, .ellipse:
            if let shape = currentShape {
                if hypot(shape.end.x - shape.start.x, shape.end.y - shape.start.y) > 3 {
                    appState.addItem(.shape(shape))
                }
                currentShape = nil
                dragStartPoint = nil
            }

        case .mosaic:
            if let rect = currentMosaicRect, rect.width > 8 && rect.height > 8 {
                let item = MosaicItem(rect: rect, blurIntensity: appState.blurIntensity)
                appState.addItem(.mosaic(item))
            }
            currentMosaicRect = nil
            dragStartPoint = nil

        case .pixelEraser:
            if let eraser = currentPixelEraser, !eraser.points.isEmpty {
                appState.addItem(.pixelEraser(eraser))
                currentPixelEraser = nil
            }

        default:
            break
        }
        needsDisplay = true
    }

    // MARK: - Pointer Selection, Bounding Box & Translation

    private func updateSelectionBoundingBox() {
        guard !appState.selectedItemIDs.isEmpty else {
            appState.selectionBoundingBox = nil
            return
        }
        var unionBox: CGRect?
        for item in appState.items where appState.selectedItemIDs.contains(item.id) {
            if let box = boundingBox(of: item) {
                unionBox = unionBox?.union(box) ?? box
            }
        }
        appState.selectionBoundingBox = unionBox?.insetBy(dx: -6, dy: -6)
    }

    private func boundingBox(of item: AnnotationItem) -> CGRect? {
        switch item {
        case .stroke(let s):
            let pts = s.snappedGeometry.isEmpty ? s.points.map(\.location) : s.snappedGeometry
            guard let first = pts.first else { return nil }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for p in pts {
                minX = min(minX, p.x); minY = min(minY, p.y)
                maxX = max(maxX, p.x); maxY = max(maxY, p.y)
            }
            let pad = max(s.baseWidth, 4)
            return CGRect(x: minX - pad, y: minY - pad, width: max(maxX - minX + pad * 2, 12), height: max(maxY - minY + pad * 2, 12))

        case .shape(let sh):
            let pts = sh.extraPoints.isEmpty ? [sh.start, sh.end] : sh.extraPoints
            guard let first = pts.first else { return nil }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for p in pts {
                minX = min(minX, p.x); minY = min(minY, p.y)
                maxX = max(maxX, p.x); maxY = max(maxY, p.y)
            }
            let pad = max(sh.lineWidth, 4)
            return CGRect(x: minX - pad, y: minY - pad, width: max(maxX - minX + pad * 2, 12), height: max(maxY - minY + pad * 2, 12))

        case .text(let t):
            let w = max(CGFloat(t.text.count) * t.fontSize * 0.78, 36)
            return CGRect(x: t.position.x - 4, y: t.position.y - 4, width: w + 8, height: t.fontSize + 10)

        case .functionCurve(let f):
            let allPts = f.points.flatMap { $0 }
            guard let first = allPts.first else { return nil }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for p in allPts {
                minX = min(minX, p.x); minY = min(minY, p.y)
                maxX = max(maxX, p.x); maxY = max(maxY, p.y)
            }
            return CGRect(x: minX - 4, y: minY - 4, width: max(maxX - minX + 8, 12), height: max(maxY - minY + 8, 12))

        case .mosaic(let m):
            return m.rect

        case .pixelEraser:
            return nil
        }
    }

    private func findTopmostItemIndex(near point: CGPoint) -> Int? {
        let hitRadius: CGFloat = 20.0
        for idx in stride(from: appState.items.count - 1, through: 0, by: -1) {
            if itemMatchesHit(appState.items[idx], point: point, radius: hitRadius) {
                return idx
            }
        }
        return nil
    }

    private func translateItem(at idx: Int, dx: CGFloat, dy: CGFloat, invalidate: Bool = true) {
        guard idx >= 0 && idx < appState.items.count else { return }
        switch appState.items[idx] {
        case .stroke(var s):
            for i in 0..<s.points.count {
                s.points[i].location.x += dx
                s.points[i].location.y += dy
            }
            for i in 0..<s.snappedGeometry.count {
                s.snappedGeometry[i].x += dx
                s.snappedGeometry[i].y += dy
            }
            if let path = s.cachedPath {
                var transform = CGAffineTransform(translationX: dx, y: dy)
                s.cachedPath = path.copy(using: &transform)
            }
            appState.items[idx] = .stroke(s)

        case .shape(var sh):
            sh.start.x += dx
            sh.start.y += dy
            sh.end.x += dx
            sh.end.y += dy
            for i in 0..<sh.extraPoints.count {
                sh.extraPoints[i].x += dx
                sh.extraPoints[i].y += dy
            }
            appState.items[idx] = .shape(sh)

        case .text(var t):
            t.position.x += dx
            t.position.y += dy
            appState.items[idx] = .text(t)

        case .functionCurve(var f):
            for segIdx in 0..<f.points.count {
                for ptIdx in 0..<f.points[segIdx].count {
                    f.points[segIdx][ptIdx].x += dx
                    f.points[segIdx][ptIdx].y += dy
                }
            }
            appState.items[idx] = .functionCurve(f)

        case .mosaic(var m):
            m.rect = m.rect.offsetBy(dx: dx, dy: dy)
            appState.items[idx] = .mosaic(m)

        case .pixelEraser:
            break
        }
        if invalidate {
            invalidateCache()
        }
    }

    // MARK: - Real Gaussian Blur (CoreImage CIGaussianBlur)

    private func generateGaussianBlur(from sourceImage: NSImage, rect: CGRect, radius: CGFloat) -> NSImage? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        guard let cgSource = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

        let scaleX = CGFloat(cgSource.width) / bounds.width
        let scaleY = CGFloat(cgSource.height) / bounds.height

        let ciRect = CGRect(
            x: rect.minX * scaleX,
            y: rect.minY * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )

        let ciImage = CIImage(cgImage: cgSource)
        let clamped = ciImage.clampedToExtent()
        guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return nil }
        blurFilter.setValue(clamped, forKey: kCIInputImageKey)
        blurFilter.setValue(radius * scaleX, forKey: kCIInputRadiusKey)

        guard let output = blurFilter.outputImage?.cropped(to: ciRect),
              let blurredCG = ciContext.createCGImage(output, from: ciRect) else {
            return nil
        }

        return NSImage(cgImage: blurredCG, size: rect.size)
    }

    // MARK: - Hold-to-Snap Logic

    private func scheduleHoldToSnapTimer() {
        cancelHoldToSnapTimer()
        guard appState.holdToSnapEnabled,
              appState.activeTool == .softBrush || appState.activeTool == .pen else {
            return
        }

        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerHoldToSnap()
            }
        }
    }

    private func cancelHoldToSnapTimer() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    private func triggerHoldToSnap() {
        guard var stroke = currentStroke, !isCurrentlySnapped else { return }
        guard let result = ShapeRecognizer.recognize(
            points: stroke.points,
            angleSnap: appState.angleSnapEnabled
        ) else { return }

        stroke.snappedKind = result.kind
        stroke.snappedGeometry = result.geometry
        currentStroke = stroke
        isCurrentlySnapped = true

        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        needsDisplay = true
    }

    // MARK: - Laser Timer

    private func startLaserTimer() {
        guard laserTimer == nil else { return }
        laserTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = CACurrentMediaTime()
                self.laserPoints.removeAll { now - $0.time > 0.65 }
                if self.laserPoints.isEmpty {
                    self.laserTimer?.invalidate()
                    self.laserTimer = nil
                }
                self.needsDisplay = true
            }
        }
    }

    // MARK: - Inline Text Input (with full macOS IME support)

    private func beginTextInput(at point: CGPoint) {
        cancelTextInput()
        let field = NSTextField(frame: NSRect(x: point.x, y: point.y - 16, width: 280, height: 34))
        field.font = NSFont.systemFont(ofSize: max(appState.lineWidth * 3.2, 18), weight: .medium)
        field.textColor = appState.selectedColor
        field.backgroundColor = NSColor.black.withAlphaComponent(0.48)
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.placeholderString = "输入文字，回车确认..."
        field.delegate = self
        addSubview(field)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(field)
        activeTextField = field
        pendingTextLocation = point
    }

    private func commitTextInput() {
        guard let field = activeTextField, let loc = pendingTextLocation else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        activeTextField = nil
        pendingTextLocation = nil
        window?.makeFirstResponder(self)
        if !text.isEmpty {
            let fontSize = max(appState.lineWidth * 3.2, 18)
            appState.addItem(.text(TextItem(position: loc, text: text, color: appState.selectedColor, fontSize: fontSize)))
        }
    }

    private func cancelTextInput() {
        activeTextField?.removeFromSuperview()
        activeTextField = nil
        pendingTextLocation = nil
        window?.makeFirstResponder(self)
    }

    func insertMathSymbol(_ symbol: String) {
        if let field = activeTextField {
            field.stringValue += symbol
        } else {
            let center = CGPoint(x: bounds.midX - 15, y: bounds.midY)
            appState.addItem(.text(TextItem(
                position: center,
                text: symbol,
                color: appState.selectedColor,
                fontSize: max(appState.lineWidth * 4.0, 26)
            )))
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitTextInput()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelTextInput()
            return true
        }
        return false
    }

    // MARK: - Helpers & Segment-Accurate Eraser

    private func maybeSnapToGrid(_ point: CGPoint) -> CGPoint {
        guard appState.snapToGrid, appState.mathOverlay != .none else { return point }
        return MathRenderer.snapPointToGrid(point, in: bounds, mode: appState.mathOverlay)
    }

    private func constrainPoint(from start: CGPoint, to end: CGPoint, kind: ShapeKind) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        switch kind {
        case .line, .arrow:
            let len = hypot(dx, dy)
            let angle = round(atan2(dy, dx) / (.pi / 4)) * (.pi / 4)
            return CGPoint(x: start.x + len * cos(angle), y: start.y + len * sin(angle))
        case .rectangle, .ellipse:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx >= 0 ? side : -side), y: start.y + (dy >= 0 ? side : -side))
        case .triangle:
            return end
        }
    }

    private func eraseItems(near point: CGPoint) {
        let hitRadius: CGFloat = 22.0
        let beforeCount = appState.items.count
        appState.items.removeAll { itemMatchesHit($0, point: point, radius: hitRadius) }
        if appState.items.count != beforeCount {
            invalidateCache()
        }
    }

    private func itemMatchesHit(_ item: AnnotationItem, point: CGPoint, radius: CGFloat) -> Bool {
        switch item {
        case .stroke(let s):
            if let snapped = s.snappedKind, !s.snappedGeometry.isEmpty {
                return hitTestSnappedGeometry(snapped, geometry: s.snappedGeometry, point: point, radius: radius)
            }
            let pts = s.points.map { $0.location }
            return hitTestPolyline(pts, point: point, radius: radius + s.baseWidth * 0.5)

        case .shape(let sh):
            switch sh.kind {
            case .line, .arrow:
                return distancePointToSegment(point, sh.start, sh.end) < radius + sh.lineWidth * 0.5
            case .rectangle:
                let r = CGRect(
                    x: min(sh.start.x, sh.end.x), y: min(sh.start.y, sh.end.y),
                    width: abs(sh.end.x - sh.start.x), height: abs(sh.end.y - sh.start.y)
                )
                return hitTestRectOutline(r, point: point, radius: radius)
            case .ellipse:
                let r = CGRect(
                    x: min(sh.start.x, sh.end.x), y: min(sh.start.y, sh.end.y),
                    width: abs(sh.end.x - sh.start.x), height: abs(sh.end.y - sh.start.y)
                )
                return hitTestEllipseOutline(r, point: point, radius: radius)
            case .triangle:
                return hitTestPolyline(sh.extraPoints + (sh.extraPoints.first.map { [$0] } ?? []), point: point, radius: radius)
            }

        case .text(let t):
            let width = max(CGFloat(t.text.count) * t.fontSize * 0.75, 40)
            let rect = CGRect(x: t.position.x - 10, y: t.position.y - 10, width: width + 20, height: t.fontSize + 24)
            return rect.contains(point)

        case .functionCurve(let f):
            return f.points.contains { seg in
                hitTestPolyline(seg, point: point, radius: radius)
            }

        case .mosaic(let m):
            return m.rect.insetBy(dx: -8, dy: -8).contains(point)

        case .pixelEraser:
            return false
        }
    }

    private func hitTestSnappedGeometry(_ kind: SnappedShapeKind, geometry: [CGPoint], point: CGPoint, radius: CGFloat) -> Bool {
        switch kind {
        case .line, .arrow:
            guard geometry.count >= 2 else { return false }
            return distancePointToSegment(point, geometry[0], geometry[1]) < radius
        case .rectangle:
            guard geometry.count >= 2 else { return false }
            let r = CGRect(
                x: min(geometry[0].x, geometry[1].x), y: min(geometry[0].y, geometry[1].y),
                width: abs(geometry[1].x - geometry[0].x), height: abs(geometry[1].y - geometry[0].y)
            )
            return hitTestRectOutline(r, point: point, radius: radius)
        case .ellipse:
            guard geometry.count >= 2 else { return false }
            let r = CGRect(
                x: min(geometry[0].x, geometry[1].x), y: min(geometry[0].y, geometry[1].y),
                width: abs(geometry[1].x - geometry[0].x), height: abs(geometry[1].y - geometry[0].y)
            )
            return hitTestEllipseOutline(r, point: point, radius: radius)
        case .triangle:
            guard geometry.count == 3 else { return false }
            return hitTestPolyline(geometry + [geometry[0]], point: point, radius: radius)
        case .smoothedCurve:
            return hitTestPolyline(geometry, point: point, radius: radius)
        }
    }

    private func hitTestPolyline(_ pts: [CGPoint], point: CGPoint, radius: CGFloat) -> Bool {
        guard !pts.isEmpty else { return false }
        if pts.count == 1 {
            return hypot(pts[0].x - point.x, pts[0].y - point.y) < radius
        }
        for i in 0..<(pts.count - 1) {
            if distancePointToSegment(point, pts[i], pts[i + 1]) < radius {
                return true
            }
        }
        return false
    }

    private func hitTestRectOutline(_ rect: CGRect, point: CGPoint, radius: CGFloat) -> Bool {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.minY)
        ]
        return hitTestPolyline(corners, point: point, radius: radius)
    }

    private func hitTestEllipseOutline(_ rect: CGRect, point: CGPoint, radius: CGFloat) -> Bool {
        let rx = max(rect.width / 2, 1)
        let ry = max(rect.height / 2, 1)
        let dx = (point.x - rect.midX) / rx
        let dy = (point.y - rect.midY) / ry
        let normalizedDist = hypot(dx, dy)
        let avgRadius = (rx + ry) / 2
        return abs(normalizedDist - 1.0) * avgRadius < radius
    }

    private func distancePointToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        if lenSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq))
        let proj = CGPoint(x: a.x + t * abx, y: a.y + t * aby)
        return hypot(p.x - proj.x, p.y - proj.y)
    }

    // MARK: - Rendering (Cached Offscreen Layer + Active Overlay)

    private func ensureCommittedCache() -> NSImage? {
        if let cached = cachedCommittedImage {
            return cached
        }
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let img = NSImage(size: bounds.size)
        img.lockFocus()
        if let context = NSGraphicsContext.current?.cgContext {
            MathRenderer.drawOverlay(appState.mathOverlay, in: bounds, context: context)
            for item in appState.items {
                if isDraggingSelection && appState.selectedItemIDs.contains(item.id) {
                    continue
                }
                drawItem(item, in: context)
            }
        }
        img.unlockFocus()
        cachedCommittedImage = img
        return img
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        if appState.isFrozen, let bg = appState.frozenImage {
            bg.draw(in: bounds)
        } else if !appState.isClickThrough {
            context.setFillColor(NSColor.black.withAlphaComponent(0.005).cgColor)
            context.fill(bounds)
        }

        if let committed = ensureCommittedCache() {
            committed.draw(in: bounds)
        }

        // Draw moving selected items with hardware-fast CGContext translation
        if isDraggingSelection {
            context.saveGState()
            context.translateBy(x: dragOffset.x, y: dragOffset.y)
            for item in appState.items where appState.selectedItemIDs.contains(item.id) {
                drawItem(item, in: context)
            }
            context.restoreGState()
        }

        if let stroke = currentStroke {
            drawStroke(stroke, in: context)
        }
        if let shape = currentShape {
            drawShape(shape, in: context)
        }
        if let mosaicRect = currentMosaicRect {
            drawBlurPreview(mosaicRect, in: context)
        }
        if let eraser = currentPixelEraser {
            drawPixelEraserPreview(eraser, in: context)
        }

        drawLaserTrail(in: context)

        // Selection bounding box & corner handles
        let activeSelBox: CGRect? = isDraggingSelection
            ? dragStartSelectionBox?.offsetBy(dx: dragOffset.x, dy: dragOffset.y)
            : appState.selectionBoundingBox
        if let selBox = activeSelBox, !appState.selectedItemIDs.isEmpty {
            context.saveGState()
            context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1.5)
            context.setLineDash(phase: 0, lengths: [5, 4])
            context.stroke(selBox)

            context.setLineDash(phase: 0, lengths: [])
            context.setFillColor(NSColor.white.cgColor)
            let handleSize: CGFloat = 7
            let corners = [
                CGPoint(x: selBox.minX, y: selBox.minY),
                CGPoint(x: selBox.maxX, y: selBox.minY),
                CGPoint(x: selBox.maxX, y: selBox.maxY),
                CGPoint(x: selBox.minX, y: selBox.maxY)
            ]
            for c in corners {
                let r = CGRect(x: c.x - handleSize / 2, y: c.y - handleSize / 2, width: handleSize, height: handleSize)
                context.fillEllipse(in: r)
                context.strokeEllipse(in: r)
            }
            context.restoreGState()
        }

        // Marquee drag box
        if let marquee = marqueeRect {
            context.saveGState()
            context.setFillColor(NSColor.systemCyan.withAlphaComponent(0.12).cgColor)
            context.fill(marquee)
            context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.85).cgColor)
            context.setLineWidth(1.2)
            context.setLineDash(phase: 0, lengths: [4, 3])
            context.stroke(marquee)
            context.restoreGState()
        }
    }

    private func drawItem(_ item: AnnotationItem, in context: CGContext) {
        switch item {
        case .stroke(let s): drawStroke(s, in: context)
        case .shape(let sh): drawShape(sh, in: context)
        case .text(let t): drawText(t)
        case .functionCurve(let f): drawFunctionCurve(f, in: context)
        case .mosaic(let m): drawBlurItem(m, in: context)
        case .pixelEraser(let p): drawPixelEraser(p, in: context)
        }
    }

    private func drawPixelEraser(_ item: PixelEraserItem, in context: CGContext) {
        guard !item.points.isEmpty else { return }
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(item.width)
        if item.points.count == 1 {
            let r = item.width / 2
            let p = item.points[0]
            context.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        } else {
            context.move(to: item.points[0])
            for i in 1..<item.points.count {
                context.addLine(to: item.points[i])
            }
            context.strokePath()
        }
        context.restoreGState()
    }

    private func drawPixelEraserPreview(_ item: PixelEraserItem, in context: CGContext) {
        guard !item.points.isEmpty else { return }
        context.saveGState()
        context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.35).cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(item.width)
        context.move(to: item.points[0])
        for i in 1..<item.points.count {
            context.addLine(to: item.points[i])
        }
        context.strokePath()
        context.restoreGState()
    }

    private func drawStroke(_ stroke: StrokeItem, in context: CGContext) {
        context.saveGState()
        let alpha: CGFloat = (stroke.toolKind == .highlighter) ? 0.36 : 1.0
        let color = stroke.color.withAlphaComponent(alpha)

        if let snapped = stroke.snappedKind, !stroke.snappedGeometry.isEmpty {
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(stroke.baseWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if stroke.isDashed {
                context.setLineDash(phase: 0, lengths: [stroke.baseWidth * 2.2, stroke.baseWidth * 1.6])
            }

            switch snapped {
            case .line:
                if stroke.snappedGeometry.count >= 2 {
                    context.move(to: stroke.snappedGeometry[0])
                    context.addLine(to: stroke.snappedGeometry[1])
                    context.strokePath()
                }
            case .rectangle:
                if stroke.snappedGeometry.count >= 2 {
                    let p0 = stroke.snappedGeometry[0]
                    let p1 = stroke.snappedGeometry[1]
                    context.stroke(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
                }
            case .ellipse:
                if stroke.snappedGeometry.count >= 2 {
                    let p0 = stroke.snappedGeometry[0]
                    let p1 = stroke.snappedGeometry[1]
                    context.strokeEllipse(in: CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
                }
            case .triangle:
                if stroke.snappedGeometry.count == 3 {
                    context.move(to: stroke.snappedGeometry[0])
                    context.addLine(to: stroke.snappedGeometry[1])
                    context.addLine(to: stroke.snappedGeometry[2])
                    context.closePath()
                    context.strokePath()
                }
            case .smoothedCurve:
                let pts = stroke.snappedGeometry
                if pts.count >= 2 {
                    context.move(to: pts[0])
                    for i in 1..<pts.count {
                        context.addLine(to: pts[i])
                    }
                    context.strokePath()
                }
            case .arrow:
                break
            }
            context.restoreGState()
            return
        }

        if stroke.isDashed || stroke.toolKind == .highlighter {
            let pts = SoftBrushEngine.catmullRomSubdivide(stroke.points, stepsPerSegment: 3)
            if pts.count >= 2 {
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(stroke.toolKind == .highlighter ? stroke.baseWidth * 3.0 : stroke.baseWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                if stroke.isDashed {
                    context.setLineDash(phase: 0, lengths: [stroke.baseWidth * 2.2, stroke.baseWidth * 1.6])
                }
                context.move(to: pts[0].location)
                for i in 1..<pts.count {
                    context.addLine(to: pts[i].location)
                }
                context.strokePath()
            }
        } else {
            let path = stroke.cachedPath ?? SoftBrushEngine.buildVariableWidthPath(from: stroke.points, tool: stroke.toolKind)
            if let path {
                context.setFillColor(color.cgColor)
                context.addPath(path)
                context.fillPath(using: .winding)
            }
        }
        context.restoreGState()
    }

    private func drawShape(_ shape: ShapeItem, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(shape.color.cgColor)
        context.setLineWidth(shape.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if shape.isDashed {
            context.setLineDash(phase: 0, lengths: [shape.lineWidth * 2.2, shape.lineWidth * 1.6])
        }

        let rect = CGRect(
            x: min(shape.start.x, shape.end.x),
            y: min(shape.start.y, shape.end.y),
            width: abs(shape.end.x - shape.start.x),
            height: abs(shape.end.y - shape.start.y)
        )

        switch shape.kind {
        case .line:
            context.move(to: shape.start)
            context.addLine(to: shape.end)
            context.strokePath()

        case .arrow:
            context.move(to: shape.start)
            context.addLine(to: shape.end)
            context.strokePath()

            context.setLineDash(phase: 0, lengths: [])
            let angle = atan2(shape.end.y - shape.start.y, shape.end.x - shape.start.x)
            let headLen = max(shape.lineWidth * 3.2, 14.0)
            let spread: CGFloat = 0.45
            let p1 = CGPoint(x: shape.end.x - headLen * cos(angle - spread), y: shape.end.y - headLen * sin(angle - spread))
            let p2 = CGPoint(x: shape.end.x - headLen * cos(angle + spread), y: shape.end.y - headLen * sin(angle + spread))
            context.move(to: p1)
            context.addLine(to: shape.end)
            context.addLine(to: p2)
            context.strokePath()

        case .rectangle:
            context.stroke(rect)

        case .ellipse:
            context.strokeEllipse(in: rect)

        case .triangle:
            if shape.extraPoints.count == 3 {
                context.move(to: shape.extraPoints[0])
                context.addLine(to: shape.extraPoints[1])
                context.addLine(to: shape.extraPoints[2])
                context.closePath()
                context.strokePath()
            }
        }
        context.restoreGState()
    }

    private func drawText(_ item: TextItem) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: item.fontSize, weight: .semibold),
            .foregroundColor: item.color
        ]
        let str = NSAttributedString(string: item.text, attributes: attrs)
        str.draw(at: item.position)
    }

    private func drawFunctionCurve(_ item: FunctionItem, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(item.color.cgColor)
        context.setLineWidth(item.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for seg in item.points where seg.count >= 2 {
            context.move(to: seg[0])
            for i in 1..<seg.count {
                context.addLine(to: seg[i])
            }
            context.strokePath()
        }
        context.restoreGState()
    }

    private func drawBlurItem(_ item: MosaicItem, in context: CGContext) {
        // The committed layer already caches this result. Never put a background in undo history.
        guard appState.isFrozen, let background = appState.frozenImage,
              let image = generateGaussianBlur(from: background, rect: item.rect, radius: item.blurRadius) else { return }
        drawBlurImage(image, in: item.rect, context: context)
    }

    private func drawBlurImage(_ image: NSImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
        context.clip()
        image.draw(in: rect)
        context.restoreGState()
    }

    private func drawBlurPreview(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.setFillColor(NSColor.white.withAlphaComponent(0.14).cgColor)
        context.fill(rect)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
        context.setLineWidth(1.5)
        context.setLineDash(phase: 0, lengths: [5, 4])
        context.stroke(rect)
        context.restoreGState()
    }

    private func drawLaserTrail(in context: CGContext) {
        guard laserPoints.count >= 2 else { return }
        let now = CACurrentMediaTime()
        context.saveGState()
        context.setLineCap(.round)

        for i in 1..<laserPoints.count {
            let age = now - laserPoints[i].time
            let alpha = max(0, 1.0 - age / 0.65)
            guard alpha > 0 else { continue }

            context.setStrokeColor(NSColor.systemRed.withAlphaComponent(alpha * 0.35).cgColor)
            context.setLineWidth(12.0 * CGFloat(alpha))
            context.move(to: laserPoints[i - 1].point)
            context.addLine(to: laserPoints[i].point)
            context.strokePath()

            context.setStrokeColor(NSColor.white.withAlphaComponent(alpha * 0.95).cgColor)
            context.setLineWidth(4.0 * CGFloat(alpha))
            context.move(to: laserPoints[i - 1].point)
            context.addLine(to: laserPoints[i].point)
            context.strokePath()
        }
        context.restoreGState()
    }

    /// Export committed graphics, never the editing view, subviews or transient previews.
    func renderCompositeBitmap(background: NSImage, scale: CGFloat) throws -> NSBitmapImageRep {
        let width = Int((bounds.width * scale).rounded())
        let height = Int((bounds.height * scale).rounded())
        guard width > 0, height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { throw ExportError.bitmap }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        let context = graphics.cgContext
        context.scaleBy(x: scale, y: scale)
        background.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)

        // Keep clear-blend pixel erasers inside the annotation layer, above the screenshot.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        MathRenderer.drawOverlay(appState.mathOverlay, in: bounds, context: context)
        for item in appState.items {
            if case .mosaic(let mosaic) = item {
                guard let blur = generateGaussianBlur(from: background, rect: mosaic.rect, radius: mosaic.blurRadius) else {
                    throw ExportError.blur
                }
                drawBlurImage(blur, in: mosaic.rect, context: context)
            } else {
                drawItem(item, in: context)
            }
        }
        bitmap.size = bounds.size
        return bitmap
    }
}
