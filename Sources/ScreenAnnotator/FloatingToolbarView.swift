import SwiftUI
import AppKit

struct FloatingToolbarView: View {
    @ObservedObject var appState: AppState
    var onStartDrag: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            // Explicit Drag Handle
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(width: 16, height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { _ in
                            onStartDrag?()
                        }
                )
                .help("按住此处拖动工具栏位置")

            // Click-through vs Annotate Toggle (ONLY toggles click-through, never hides toolbar)
            Button {
                appState.onToggleClickThrough?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: appState.isClickThrough ? "cursorarrow.click.2" : "pencil.and.outline")
                        .frame(width: 14)
                    Text(appState.isClickThrough ? "穿透" : "批注")
                        .font(.system(size: 11, weight: .semibold))
                }
                .frame(width: 56, height: 24)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(appState.isClickThrough ? Color.orange.opacity(0.88) : Color.accentColor)
                )
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .help("仅切换鼠标穿透桌面（⌥A 隐藏/显示全部）")

            Divider().frame(height: 22)

            // Drawing & Annotation Tools
            ForEach(ToolKind.allCases) { tool in
                toolButton(tool)
            }

            Divider().frame(height: 22)

            // Math Tools Drawer Toggle
            Button {
                appState.showMathDrawer.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "function")
                        .font(.system(size: 13, weight: .semibold))
                    Text("数学")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(appState.showMathDrawer || appState.mathOverlay != .none ? Color.cyan.opacity(0.32) : Color.clear)
                )
                .foregroundColor(appState.showMathDrawer || appState.mathOverlay != .none ? .cyan : .primary)
            }
            .buttonStyle(.plain)
            .help("数学绘图与几何优化面板")

            Divider().frame(height: 22)

            // Color Presets
            HStack(spacing: 4) {
                ForEach(0..<appState.presetColors.count, id: \.self) { idx in
                    let nsColor = appState.presetColors[idx]
                    let isSelected = colorsEqual(appState.selectedColor, nsColor)
                    Circle()
                        .fill(Color(nsColor: nsColor))
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(Color.white, lineWidth: isSelected ? 2 : 0.6)
                        )
                        .scaleEffect(isSelected ? 1.18 : 1.0)
                        .animation(.spring(response: 0.20, dampingFraction: 0.68), value: isSelected)
                        .contentShape(Circle())
                        .onTapGesture {
                            appState.selectedColor = nsColor
                        }
                }
            }

            // Dynamic Slider: Blur Intensity when Gaussian Blur is active, otherwise Line Width
            if appState.activeTool == .mosaic {
                HStack(spacing: 4) {
                    Image(systemName: "drop.halffull")
                        .font(.system(size: 11))
                        .foregroundColor(.cyan)
                        .frame(width: 16, height: 16)
                    Slider(value: $appState.blurIntensity, in: 0.35...1.00)
                        .frame(width: 58)
                }
                .help("高斯模糊程度: \(Int(appState.blurIntensity * 100))%")
            } else {
                HStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(Color(nsColor: appState.selectedColor))
                            .frame(width: max(4, min(14, appState.lineWidth)), height: max(4, min(14, appState.lineWidth)))
                    }
                    .frame(width: 16, height: 16)
                    Slider(value: $appState.lineWidth, in: AppState.widthRange)
                        .frame(width: 58)
                }
                .help("笔触粗细: \(Int(appState.lineWidth))pt（[ 减小，] 增大）")
            }

            Divider().frame(height: 22)

            // Actions: Undo, Redo, Clear All, Freeze, Copy, Save, Quit
            actionButton(icon: "arrow.uturn.backward", help: "撤销 (⌘Z)", disabled: !appState.canUndo) {
                appState.undo()
            }
            actionButton(icon: "arrow.uturn.forward", help: "重做 (⌘⇧Z)", disabled: !appState.canRedo) {
                appState.redo()
            }

            Button {
                appState.clearAll()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                    Text("清空")
                        .font(.system(size: 10, weight: .medium))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
                .foregroundColor(appState.items.isEmpty ? .secondary.opacity(0.45) : .primary)
            }
            .buttonStyle(.plain)
            .disabled(appState.items.isEmpty)
            .help("一键清空全部批注 (⌥C)")

            actionButton(icon: "doc.on.doc", help: "复制批注到剪贴板 (⌘C)") {
                appState.onExportToClipboard?()
            }
            actionButton(icon: "square.and.arrow.down", help: "保存为 PNG 图片 (⌘S)") {
                appState.onSaveToFile?()
            }

            Divider().frame(height: 22)

            // Hide Button (same as Option+A)
            Button {
                appState.onToggleHideShow?()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 11, weight: .semibold))
                    Text("隐藏")
                        .font(.system(size: 10, weight: .medium))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.10)))
                .foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            .help("隐藏批注与底栏 (⌥A 恢复)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 12, x: 0, y: 5)
        .fixedSize()
    }

    private func toolButton(_ tool: ToolKind) -> some View {
        let isSelected = appState.activeTool == tool
        return Button {
            appState.selectTool(tool)
        } label: {
            VStack(spacing: 1) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 12.5))
                Text(tool.rawValue)
                    .font(.system(size: 8.5))
                    .lineLimit(1)
            }
            .frame(width: 36, height: 32)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? Color.accentColor.opacity(0.30) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
            .foregroundColor(isSelected ? .white : .primary)
            .scaleEffect(isSelected ? 1.05 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isSelected)
        }
        .buttonStyle(.plain)
        .help(tool.help)
    }

    private func actionButton(icon: String, help: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .frame(width: 24, height: 26)
                .contentShape(Rectangle())
                .foregroundColor(disabled ? .secondary.opacity(0.45) : .primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }

    private func colorsEqual(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return false }
        return abs(ca.redComponent - cb.redComponent) < 0.02 &&
               abs(ca.greenComponent - cb.greenComponent) < 0.02 &&
               abs(ca.blueComponent - cb.blueComponent) < 0.02
    }
}

struct MathDrawerView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(MathOverlayMode.allCases) { mode in
                        Button {
                            appState.mathOverlay = mode
                            appState.onCanvasCacheInvalidated?()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11))
                                Text(mode.rawValue)
                                    .font(.system(size: 11))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(appState.mathOverlay == mode ? Color.cyan.opacity(0.35) : Color.white.opacity(0.06))
                            )
                            .foregroundColor(appState.mathOverlay == mode ? .cyan : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 18)

                Toggle("停顿规整", isOn: $appState.holdToSnapEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("手绘几何图形或曲线后停顿 0.4 秒自动拉直/规整")

                Toggle("角度吸附", isOn: $appState.angleSnapEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("直线自动吸附至 0°/30°/45°/60°/90°")

                Toggle("格点磁吸", isOn: $appState.snapToGrid)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("开启网格或坐标系时，直线/图形端点自动吸附格点")

                Toggle("虚线", isOn: $appState.isDashed)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("绘制几何辅助虚线")

                Divider().frame(height: 18)

                HStack(spacing: 4) {
                    Text("y =")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.cyan)
                    TextField("sin(x)", text: $appState.functionExpression)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .font(.system(size: 11, design: .monospaced))
                        .onSubmit {
                            appState.onPlotFunction?(appState.functionExpression)
                        }
                    Button("绘曲线") {
                        appState.onPlotFunction?(appState.functionExpression)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 4) {
                Text("符号:")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                ForEach(appState.mathSymbols, id: \.self) { sym in
                    Button(sym) {
                        appState.onInsertSymbol?(sym)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.cyan.opacity(0.28), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 4)
    }
}

struct SelectionInspectorView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        HStack(spacing: 8) {
            if appState.selectedHasStrokeOrShape {
                HStack(spacing: 4) {
                    ForEach(0..<appState.presetColors.count, id: \.self) { idx in
                        let nsColor = appState.presetColors[idx]
                        Circle()
                            .fill(Color(nsColor: nsColor))
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.8))
                            .contentShape(Circle())
                            .onTapGesture {
                                appState.updateSelectedColor(nsColor)
                            }
                    }
                }

                Divider().frame(height: 18)

                HStack(spacing: 4) {
                    Image(systemName: "lineweight")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Slider(value: Binding(
                        get: { appState.selectedLineWidth ?? appState.lineWidth },
                        set: { appState.updateSelectedLineWidth($0) }
                    ), in: AppState.widthRange, onEditingChanged: { editing in
                        appState.setAdjusting(.width, editing: editing)
                    })
                    .frame(width: 64)
                }
                .help("调整选中项粗细")

                Button {
                    appState.toggleSelectedDashed()
                } label: {
                    Image(systemName: "line.diagonal")
                        .font(.system(size: 11))
                    Text("虚/实")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.10)))
            }

            if appState.selectedHasBlur {
                if appState.selectedHasStrokeOrShape {
                    Divider().frame(height: 18)
                }
                HStack(spacing: 4) {
                    Image(systemName: "drop.halffull")
                        .font(.system(size: 11))
                        .foregroundColor(.cyan)
                    Slider(value: Binding(
                        get: { appState.selectedBlurIntensity ?? appState.blurIntensity },
                        set: { appState.updateSelectedBlurIntensity($0) }
                    ), in: 0.35...1.00, onEditingChanged: { editing in
                        appState.setAdjusting(.blur, editing: editing)
                    })
                    .frame(width: 68)
                }
                .help("调整选中模糊块强度")
            }

            Divider().frame(height: 18)

            Button {
                appState.deleteSelectedItems()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                    Text("删除")
                        .font(.system(size: 10, weight: .medium))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.22)))
                .foregroundColor(.red)
            }
            .buttonStyle(.plain)
            .help("删除选中内容 (Delete)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.cyan.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 3)
        .fixedSize()
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
