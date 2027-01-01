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
    private var toolbarSize = CGSize.zero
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
        // The first screen owns the menu bar; NSScreen.main follows the key window.
        let screen = NSScreen.screens.first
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
        canvasWindow.makeFirstResponder(canvasView)

        // 2. Fixed-position Bottom Floating Toolbar Panel positioned ABOVE the Dock
        let toolbarView = FloatingToolbarView(appState: appState) { [weak self] in
            guard let self, let event = NSApp.currentEvent else { return }
            self.toolbarPanel.performDrag(with: event)
        }
        let toolbarHost = NSHostingView(rootView: toolbarView)
        toolbarSize = toolbarHost.fittingSize
        let toolbarRect = ScreenLayout.restoredToolbarFrame(
            size: toolbarSize, origin: appState.preferences?.toolbarOrigin,
            visibleFrames: NSScreen.screens.map(\.visibleFrame), primary: visibleFrame
        )
        let container = NSView(frame: CGRect(origin: .zero, size: toolbarRect.size))
        container.autoresizesSubviews = false
        container.bounds.size = toolbarSize
        toolbarHost.frame = container.bounds
        container.addSubview(toolbarHost)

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
        toolbarPanel.contentView = container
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

    private func updateScreenLayout() {
        guard let primary = NSScreen.screens.first else { return }
        canvasWindow.setFrame(primary.frame, display: true)
        canvasView.invalidateCache()
        placeToolbar(in: toolbarPanel.screen ?? primary)
    }

    private func placeToolbar(in screen: NSScreen) {
        let frame = ScreenLayout.toolbarFrame(size: toolbarSize, origin: toolbarPanel.frame.origin,
                                              in: screen.visibleFrame)
        if frame != toolbarPanel.frame { toolbarPanel.setFrame(frame, display: true) }
        toolbarPanel.contentView?.bounds.size = toolbarSize
        repositionAccessoryPanels()
    }

    private func observePanelStates() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateScreenLayout() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: toolbarPanel)
            .sink { [weak self] _ in self?.repositionAccessoryPanels() }
            .store(in: &cancellables)

        // Persist the settled position, not every frame of a drag or hide/show animation.
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: toolbarPanel)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, !self.appState.isHidden,
                      let screen = self.toolbarPanel.screen ?? NSScreen.screens.first else { return }
                self.placeToolbar(in: screen)
                let origin = self.toolbarPanel.frame.origin
                self.appState.preferences?.set([origin.x, origin.y], for: .toolbarOrigin)
            }
            .store(in: &cancellables)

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
            if let screen = toolbarPanel.screen ?? NSScreen.screens.first { placeToolbar(in: screen) }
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

        do {
            let captured = try await captureScreenExcludingSelf(target: captureTarget())
            appState.frozenImage = captured
            appState.isFrozen = true
            if appState.isHidden {
                toggleHideShow()
            }
            if appState.isClickThrough {
                toggleClickThrough()
            }
            canvasView.invalidateCache()
        } catch {
            showFailure("定格截图失败", error: error)
        }
    }

    private func showFailure(_ title: String, error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        if case ExportError.permissionDenied = error {
            alert.addButton(withTitle: "打开屏幕录制设置")
        }
        alert.window.level = .screenSaver
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func exportToClipboard() async {
        do {
            let bitmap = try await renderCompositeImage()
            let image = NSImage(size: bitmap.size)
            image.addRepresentation(bitmap)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.writeObjects([image]) else { throw ExportError.clipboard }
        } catch {
            showFailure("复制图片失败", error: error)
        }
    }

    private func saveToFile() async {
        do {
            let bitmap = try await renderCompositeImage()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw ExportError.png }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "ScreenAnnotation_\(Int(Date().timeIntervalSince1970)).png"
            panel.level = .screenSaver
            NSApp.activate()
            guard await panel.begin() == .OK else { return }
            guard let url = panel.url else { throw ExportError.destination }
            try png.write(to: url, options: .atomic)
        } catch {
            showFailure("保存 PNG 失败", error: error)
        }
    }

    private func captureTarget() throws -> CaptureTarget {
        guard let target = CaptureTarget(screen: canvasWindow.screen) else { throw ExportError.screenUnavailable }
        return target
    }

    private func renderCompositeImage() async throws -> NSBitmapImageRep {
        let target = try captureTarget()
        let background: NSImage
        if appState.isFrozen {
            guard let frozen = appState.frozenImage else { throw ExportError.bitmap }
            background = frozen
        } else {
            background = try await captureScreenExcludingSelf(target: target)
        }
        guard canvasView.bounds.size == target.size else { throw ExportError.screenChanged }
        return try canvasView.renderCompositeBitmap(background: background, scale: target.scale)
    }

    private func captureScreenExcludingSelf(target: CaptureTarget) async throws -> NSImage {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == target.displayID }) else {
                throw ExportError.screenUnavailable
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            let excluded = content.windows.filter { $0.owningApplication?.processID == pid }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            config.width = target.pixelWidth
            config.height = target.pixelHeight
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard CaptureTarget(screen: canvasWindow.screen) == target,
                  image.width == target.pixelWidth, image.height == target.pixelHeight else {
                throw ExportError.screenChanged
            }
            return NSImage(cgImage: image, size: target.size)
        } catch let error as ExportError {
            throw error
        } catch {
            let failure = error as NSError
            if !CGPreflightScreenCaptureAccess() ||
                (failure.domain == SCStreamErrorDomain && failure.code == SCStreamError.Code.userDeclined.rawValue) {
                throw ExportError.permissionDenied(failure.localizedDescription)
            }
            throw ExportError.capture(failure.localizedDescription)
        }
    }
}
