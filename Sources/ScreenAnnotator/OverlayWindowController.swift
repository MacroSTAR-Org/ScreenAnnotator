import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox
@preconcurrency import ScreenCaptureKit

final class KeyableOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override var canBecomeMain: Bool { !ignoresMouseEvents }
}

@MainActor
final class OverlayWindowController {
    let appState: AppState
    private var canvasWindow: KeyableOverlayWindow!
    private var canvasView: CanvasView!

    private var toolbarPanel: NSPanel!
    private var mathDrawerPanel: NSPanel!
    private var selectionInspectorPanel: NSPanel!

    private var cancellables = Set<AnyCancellable>()
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?

    init(appState: AppState) {
        self.appState = appState
        setupWindows()
        wireCallbacks()
        observePanelStates()
        setupCarbonHotkeys()
    }

    private func setupWindows() {
        let screen = NSScreen.main
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? screenFrame

        // 1. Full-screen transparent keyable annotation canvas window (supports IME text input)
        canvasView = CanvasView(appState: appState)
        canvasView.frame = NSRect(origin: .zero, size: screenFrame.size)

        canvasWindow = KeyableOverlayWindow(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        canvasWindow.backgroundColor = .clear
        canvasWindow.isOpaque = false
        canvasWindow.hasShadow = false
        canvasWindow.level = .floating
        canvasWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canvasWindow.contentView = canvasView
        canvasWindow.ignoresMouseEvents = appState.isClickThrough
        canvasWindow.makeKeyAndOrderFront(nil)

        // 2. Fixed-position Bottom Floating Toolbar Panel positioned ABOVE the Dock
        let toolbarView = FloatingToolbarView(appState: appState) { [weak self] in
            guard let self, let event = NSApp.currentEvent else { return }
            self.toolbarPanel.performDrag(with: event)
        }
        let toolbarHost = NSHostingView(rootView: toolbarView)
        let toolbarSize = toolbarHost.fittingSize
        let toolbarRect = NSRect(
            x: visibleFrame.midX - toolbarSize.width / 2,
            y: visibleFrame.minY + 14,
            width: toolbarSize.width,
            height: toolbarSize.height
        )

        toolbarPanel = NSPanel(
            contentRect: toolbarRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toolbarPanel.backgroundColor = .clear
        toolbarPanel.isOpaque = false
        toolbarPanel.hasShadow = false
        toolbarPanel.level = .screenSaver
        toolbarPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        toolbarPanel.isMovableByWindowBackground = false
        toolbarPanel.contentView = toolbarHost
        toolbarPanel.orderFrontRegardless()

        // 3. Separate Math Drawer Panel
        let mathHost = NSHostingView(rootView: MathDrawerView(appState: appState))
        let mathSize = mathHost.fittingSize
        mathDrawerPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: mathSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        mathDrawerPanel.backgroundColor = .clear
        mathDrawerPanel.isOpaque = false
        mathDrawerPanel.hasShadow = false
        mathDrawerPanel.level = .screenSaver
        mathDrawerPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        mathDrawerPanel.isMovableByWindowBackground = false
        mathDrawerPanel.contentView = mathHost

        // 4. Floating Selection Inspector Panel
        let inspectorHost = NSHostingView(rootView: SelectionInspectorView(appState: appState))
        selectionInspectorPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: inspectorHost.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        selectionInspectorPanel.backgroundColor = .clear
        selectionInspectorPanel.isOpaque = false
        selectionInspectorPanel.hasShadow = false
        selectionInspectorPanel.level = .screenSaver
        selectionInspectorPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        selectionInspectorPanel.isMovableByWindowBackground = false
        selectionInspectorPanel.contentView = inspectorHost
    }

    private func observePanelStates() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: toolbarPanel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repositionAccessoryPanels()
            }
        }

        appState.$showMathDrawer
            .receive(on: RunLoop.main)
            .sink { [weak self] show in
                guard let self else { return }
                if show && !self.appState.isHidden {
                    self.repositionAccessoryPanels()
                    let targetFrame = self.mathDrawerPanel.frame
                    var startFrame = targetFrame
                    startFrame.origin.y -= 10
                    self.mathDrawerPanel.setFrame(startFrame, display: false)
                    self.mathDrawerPanel.alphaValue = 0
                    self.mathDrawerPanel.orderFrontRegardless()
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.22
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        self.mathDrawerPanel.animator().alphaValue = 1
                        self.mathDrawerPanel.animator().setFrame(targetFrame, display: true)
                    }
                } else if self.mathDrawerPanel.isVisible {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.16
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                        self.mathDrawerPanel.animator().alphaValue = 0
                    } completionHandler: {
                        Task { @MainActor [weak self] in
                            if self?.appState.showMathDrawer == false || self?.appState.isHidden == true {
                                self?.mathDrawerPanel.orderOut(nil)
                                self?.mathDrawerPanel.alphaValue = 1
                            }
                        }
                    }
                }
            }
            .store(in: &cancellables)

        appState.$selectionBoundingBox
            .receive(on: RunLoop.main)
            .sink { [weak self] box in
                guard let self else { return }
                guard let box, !self.appState.selectedItemIDs.isEmpty, !self.appState.isHidden, !self.appState.isClickThrough,
                      let content = self.selectionInspectorPanel.contentView else {
                    self.selectionInspectorPanel.orderOut(nil)
                    return
                }
                let size = content.fittingSize
                let screenOrigin = self.canvasWindow.frame.origin
                let screenSize = self.canvasWindow.frame.size
                var x = screenOrigin.x + box.midX - size.width / 2
                var y = screenOrigin.y + box.maxY + 10
                if y + size.height > screenOrigin.y + screenSize.height - 30 {
                    y = max(screenOrigin.y + 80, screenOrigin.y + box.minY - size.height - 10)
                }
                x = max(screenOrigin.x + 12, min(x, screenOrigin.x + screenSize.width - size.width - 12))
                self.selectionInspectorPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
                self.selectionInspectorPanel.orderFrontRegardless()
            }
            .store(in: &cancellables)
    }

    private func repositionAccessoryPanels() {
        let tbFrame = toolbarPanel.frame
        if let mathContent = mathDrawerPanel.contentView {
            let mathSize = mathContent.fittingSize
            let mathOrigin = NSPoint(
                x: tbFrame.midX - mathSize.width / 2,
                y: tbFrame.maxY + 8
            )
            mathDrawerPanel.setFrame(NSRect(origin: mathOrigin, size: mathSize), display: true)
        }
    }

    private func wireCallbacks() {
        appState.onCanvasCacheInvalidated = { [weak self] in
            self?.canvasView.invalidateCache()
        }

        appState.onCanvasNeedsDisplay = { [weak self] in
            self?.canvasView.needsDisplay = true
        }

        appState.onToolChanged = { [weak self] tool in
            self?.canvasView.handleToolChanged(tool)
        }

        appState.onToggleClickThrough = { [weak self] in
            self?.toggleClickThrough()
        }

        appState.onToggleHideShow = { [weak self] in
            self?.toggleHideShow()
        }

        appState.onToggleFreeze = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.toggleFreezeMode()
            }
        }

        appState.onExportToClipboard = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.exportToClipboard()
            }
        }

        appState.onSaveToFile = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.saveToFile()
            }
        }

        appState.onInsertSymbol = { [weak self] symbol in
            if self?.appState.isClickThrough == true {
                self?.toggleClickThrough()
            }
            self?.canvasView.insertMathSymbol(symbol)
        }

        appState.onPlotFunction = { [weak self] expr in
            guard let self else { return }
            if self.appState.mathOverlay == .none {
                self.appState.mathOverlay = .cartesian
            }
            if let item = MathRenderer.sampleFunction(
                expression: expr,
                in: self.canvasView.bounds,
                color: self.appState.selectedColor,
                lineWidth: max(self.appState.lineWidth * 0.65, 2.5)
            ) {
                self.appState.addItem(.functionCurve(item))
            }
        }

        appState.onQuit = {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Carbon Global Hotkeys

    private func setupCarbonHotkeys() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let controller = Unmanaged<OverlayWindowController>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    controller.handleCarbonHotKey(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        registerHotKey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey), id: 1)
        registerHotKey(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(optionKey), id: 2)
        registerHotKey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey), id: 3)
    }

    private func registerHotKey(keyCode: UInt32, modifiers: UInt32, id: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x53414E4E), id: id)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        hotKeyRefs.append(ref)
    }

    private func handleCarbonHotKey(id: UInt32) {
        switch id {
        case 1: // Option + A: strictly Show / Hide all (annotations + toolbar)
            toggleHideShow()
        case 2: // Option + S: Freeze screen
            Task { @MainActor [weak self] in
                await self?.toggleFreezeMode()
            }
        case 3: // Option + C: Clear canvas
            appState.clearAll()
        default:
            break
        }
    }

    /// Option + A: Hide/Show BOTH annotations and bottom toolbar
    func toggleHideShow() {
        appState.isHidden.toggle()

        if appState.isHidden {
            let tbTarget = toolbarPanel.frame
            var tbEnd = tbTarget
            tbEnd.origin.y -= 14

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.canvasWindow.animator().alphaValue = 0
                self.toolbarPanel.animator().alphaValue = 0
                self.toolbarPanel.animator().setFrame(tbEnd, display: true)
                if self.mathDrawerPanel.isVisible {
                    self.mathDrawerPanel.animator().alphaValue = 0
                }
                self.selectionInspectorPanel.orderOut(nil)
            } completionHandler: {
                Task { @MainActor [weak self] in
                    guard let self, self.appState.isHidden else { return }
                    self.canvasWindow.orderOut(nil)
                    self.toolbarPanel.orderOut(nil)
                    self.mathDrawerPanel.orderOut(nil)
                    self.toolbarPanel.setFrame(tbTarget, display: false)
                    self.canvasWindow.alphaValue = 1
                    self.toolbarPanel.alphaValue = 1
                    self.mathDrawerPanel.alphaValue = 1
                }
            }
            NSApp.deactivate()
        } else {
            let tbTarget = toolbarPanel.frame
            var tbStart = tbTarget
            tbStart.origin.y -= 14

            canvasWindow.alphaValue = 0
            if appState.isClickThrough {
                canvasWindow.ignoresMouseEvents = true
                canvasWindow.orderFront(nil)
            } else {
                NSApp.activate(ignoringOtherApps: true)
                canvasWindow.ignoresMouseEvents = false
                canvasWindow.makeKeyAndOrderFront(nil)
                canvasWindow.makeFirstResponder(canvasView)
            }

            toolbarPanel.setFrame(tbStart, display: false)
            toolbarPanel.alphaValue = 0
            toolbarPanel.orderFrontRegardless()

            if appState.showMathDrawer {
                repositionAccessoryPanels()
                mathDrawerPanel.alphaValue = 0
                mathDrawerPanel.orderFrontRegardless()
            }

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.canvasWindow.animator().alphaValue = 1
                self.toolbarPanel.animator().alphaValue = 1
                self.toolbarPanel.animator().setFrame(tbTarget, display: true)
                if self.appState.showMathDrawer {
                    self.mathDrawerPanel.animator().alphaValue = 1
                }
            }
        }
    }

    /// Toolbar Click-Through button: ONLY toggles mouse click-through, keeps toolbar & annotations visible
    func toggleClickThrough() {
        appState.isClickThrough.toggle()
        canvasWindow.ignoresMouseEvents = appState.isClickThrough

        if appState.isClickThrough {
            canvasWindow.orderFront(nil)
            NSApp.deactivate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            canvasWindow.makeKeyAndOrderFront(nil)
            canvasWindow.makeFirstResponder(canvasView)
        }
        canvasView.needsDisplay = true
    }

    private func toggleFreezeMode() async {
        if appState.isFrozen {
            appState.isFrozen = false
            appState.frozenImage = nil
            canvasView.invalidateCache()
            return
        }

        if let captured = await captureScreenExcludingSelf() {
            appState.frozenImage = captured
            appState.isFrozen = true
            if appState.isHidden {
                toggleHideShow()
            }
            if appState.isClickThrough {
                toggleClickThrough()
            }
            canvasView.invalidateCache()
        }
    }

    private func exportToClipboard() async {
        guard let image = await renderCompositeImage() else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    private func saveToFile() async {
        guard let image = await renderCompositeImage() else { return }

        let wasClickThrough = appState.isClickThrough
        if wasClickThrough {
            canvasWindow.ignoresMouseEvents = false
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "ScreenAnnotation_\(Int(Date().timeIntervalSince1970)).png"
        panel.level = .screenSaver

        let response = await panel.begin()
        if response == .OK, let url = panel.url {
            if let tiff = image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let pngData = rep.representation(using: .png, properties: [:]) {
                try? pngData.write(to: url)
            }
        }

        if wasClickThrough {
            canvasWindow.ignoresMouseEvents = true
        }
    }

    private func renderCompositeImage() async -> NSImage? {
        let size = canvasView.bounds.size
        let annotationOverlay = canvasView.renderAnnotationBitmap()

        let background: NSImage?
        if appState.isFrozen, let frozen = appState.frozenImage {
            background = frozen
        } else {
            background = await captureScreenExcludingSelf()
        }

        let result = NSImage(size: size)
        result.lockFocus()
        background?.draw(in: NSRect(origin: .zero, size: size))
        annotationOverlay?.draw(in: NSRect(origin: .zero, size: size))
        result.unlockFocus()
        return result
    }

    private func captureScreenExcludingSelf() async -> NSImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { return nil }

            let selfPID = ProcessInfo.processInfo.processIdentifier
            let excludedWindows = content.windows.filter { $0.owningApplication?.processID == selfPID }
            let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)

            let config = SCStreamConfiguration()
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return NSImage(cgImage: cgImage, size: NSScreen.main?.frame.size ?? NSSize(width: display.width, height: display.height))
        } catch {
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("sa_cap_\(UUID().uuidString).png")
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-x", "-t", "png", tmpURL.path]
            try? proc.run()
            proc.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: tmpURL) }
            if proc.terminationStatus == 0, let img = NSImage(contentsOf: tmpURL) {
                return img
            }
            return nil
        }
    }
}
