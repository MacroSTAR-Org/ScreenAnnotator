# ScreenAnnotator (屏幕批注)

一款基于 **Swift + AppKit + SwiftUI + CoreGraphics** 构建的原生 macOS 实时屏幕批注与数学绘图工具。主打**实时透明覆盖桌面**、**鼠标专属丝滑软笔触感**以及**手绘几何自动规整（Hold-to-Snap）**。

---

## v1.1 更新日志：可靠与多屏

- 更换主屏、调整分辨率或移动 Dock 后，画布跟随主屏，底栏回到可见区域。定格与导出按画布所在显示器截图。
- PNG 与剪贴板按屏幕像素分辨率合成，不含选区、框选框或激光拖尾。导出失败会显示原因；缺少录屏权限时可直接前往系统设置。
- 重新启动后恢复工具、颜色、笔宽、虚实线、停顿规整、角度吸附、格点磁吸、数学底图和工具栏位置。
- 调整选中笔画的宽度时保留笔锋比例；一次拖动笔宽或模糊度滑杆可一次撤销。新增画布单键快捷键，详见下表。
- 新增 SwiftPM 测试目标，CI 在打包前运行 `swift test`。完整 Xcode 使用 XCTest；仅有 Command Line Tools 时使用工具链内置的 Swift Testing 执行相同测试。

## 核心特性

### 1. 实时透明桌面批注 & 轻量底栏
- **实时透明覆盖**：直接在当前桌面与应用上方进行批注，支持**鼠标穿透模式**与**批注模式**自由切换。
- **避让 Dock 的毛玻璃底栏**：采用原生 `.hudWindow` 毛玻璃质感悬浮于 Dock 栏上方，支持通过左侧手柄自由拖拽位置。
- **一键显示/隐藏**：全局快捷键 `⌥A`（`Option + A`）可随时平滑隐藏或恢复所有批注画面与底栏。

### 2. 鼠标专属“丝滑软笔”触感引擎
- **One-Euro 滤波 + Catmull-Rom 样条插值**：实时过滤鼠标高频微抖，同时保持低延迟与顺滑曲线。
- **速度驱动动态笔宽 & 自然笔锋**：运笔快时线条收敛、慢时饱满，并在起笔与收笔处自动形成渐细笔锋（Tapering）。
- **120fps 离屏缓存**：已提交的笔画与路径缓存在离屏图层中，绘制、擦除与框选拖拽均保持流畅跟手。

### 3. 完整批注与框选编辑能力
- **书写与演示工具**：软笔、钢笔、荧光笔、激光笔（带渐隐拖尾）。
- **几何与文字工具**：直线、箭头、矩形、椭圆、文字输入（完整支持 macOS 中英文输入法）、实时高斯模糊遮罩（支持调节模糊强度）。
- **双模式橡皮擦**：
  - **线擦**：碰到整条笔画或图形即整条擦除；
  - **像素擦**：基于 `CGBlendMode.clear` 实现局部涂抹擦除。
- **框选与悬浮属性条**：使用「选择」工具单击或框选批注内容后，可整体拖拽移动，并在选区上方弹出悬浮属性面板，实时修改颜色、粗细、虚实线、模糊度或删除（`Delete` / `Backspace`）。
- **导出分享**：支持 `⌘C` 复制合成画面到剪贴板、`⌘S` 导出为 PNG 图片。

### 4. 数学绘图专项优化
- **手绘停顿自动规整（Hold-to-Snap）**：使用软笔或钢笔手绘直线、正圆、椭圆、三角形、矩形后停顿约 `0.42s`，自动规整为标准几何图形；非封闭自由曲线停顿后自动平滑规整。
- **角度与格点磁吸**：直线支持 `0° / 30° / 45° / 60° / 90°` 角度吸附；开启网格或坐标系后支持端点磁吸格点。
- **数学底图与函数绘图**：内置**方格纸 / 笛卡尔坐标系 / 极坐标**半透明底图，支持输入函数表达式（如 `sin(x)`、`x^2 - 2x`、`2x + 1`）直接生成曲线，以及常用数学符号（`∠ ⊥ ∥ △ ∑ ∫ π θ` 等）快捷插入。

---

## 快捷键一览

工具单键仅在批注画布获得键盘焦点时生效。输入文字或编辑数学表达式时，不会触发工具切换或更改笔宽。

| 快捷键 | 功能 |
| :--- | :--- |
| `⌥A` (`Option + A`) | 全局一键显示 / 隐藏批注画面与底栏 |
| `⌥C` (`Option + C`) | 清空当前画布 |
| `⌥S` (`Option + S`) | 切换定格截图批注模式 |
| `V` | 选择 |
| `B` / `P` / `H` / `L` | 软笔 / 钢笔 / 荧光笔 / 激光笔 |
| `A` / `R` / `O` | 箭头 / 矩形 / 椭圆 |
| `T` | 文字 |
| `E` / `Shift+E` | 线擦 / 像素擦 |
| `[` / `]` | 减小 / 增大画笔宽度，每次 1 pt（2–22 pt） |
| `⌘Z` / `⌘⇧Z` | 撤销 / 重做 |
| `⌘C` | 复制批注画面到剪贴板 |
| `⌘S` | 保存批注画面为 PNG 图片 |
| `Shift`（拖拽图形时） | 约束直线 45° 倍数、正方形、正圆 |
| `Delete` / `Backspace` | 删除当前框选内容 |

---

## 系统要求与构建运行

- **系统要求**：macOS 14.0+（已在 macOS 15.7.1 + Swift 6.1.2 验证）
- **开发依赖**：仅需 Xcode 或 Apple Command Line Tools（无需第三方包依赖）

### 本地构建并打包 `.app`

```zsh
git clone <your-repo-url>
cd ScreenAnnotator
swift test
./build_app.sh
```

脚本会自动通过 SwiftPM 编译 Release 版本，生成 `ScreenAnnotator.app` 并完成本地签名。你可以直接双击运行，或将其拖入 `/Applications`（应用程序）文件夹：

```zsh
cp -R ScreenAnnotator.app /Applications/
open /Applications/ScreenAnnotator.app
```

> 若需重新生成 `AppIcon.icns` 图标：
> ```zsh
> swift generate_icon.swift
> iconutil -c icns AppIcon.iconset -o AppIcon.icns
> rm -rf AppIcon.iconset
> ```

---

## 项目结构

```text
ScreenAnnotator/
├── Package.swift                       # SwiftPM 工程配置
├── build_app.sh                        # Release 编译与 .app 打包脚本
├── generate_icon.swift                 # 原生应用图标生成脚本
├── AppIcon.icns                        # 应用图标资源
├── LICENSE                             # MIT 开源协议
├── Tests/ScreenAnnotatorTests/         # 逻辑、事件与位图回归测试
└── Sources/ScreenAnnotator/
    ├── main.swift                      # AppDelegate 与顶部菜单栏入口
    ├── Models.swift                    # 数据模型与 AppState 状态管理
    ├── Preferences.swift               # 设置存储与校验
    ├── ScreenLayout.swift              # 显示器参数和底栏布局
    ├── ExportError.swift               # 导出错误说明
    ├── SoftBrushEngine.swift           # One-Euro 滤波、Catmull-Rom 样条与软笔笔锋引擎
    ├── ShapeRecognizer.swift           # Hold-to-Snap 几何识别与曲线平滑算法
    ├── MathRenderer.swift              # 数学网格/坐标系渲染与函数表达式解析器
    ├── CanvasView.swift                # 全屏画布视图、120fps 缓存与交互处理
    ├── FloatingToolbarView.swift       # 底部毛玻璃工具栏、数学抽屉与悬浮属性条
    └── OverlayWindowController.swift   # 多悬浮窗调度、Carbon 全局快捷键与导出
```

---

## License

本项目采用 [MIT License](LICENSE) 开源。
