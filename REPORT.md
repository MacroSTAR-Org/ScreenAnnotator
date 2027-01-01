# ScreenAnnotator v1.1.0 验收报告

基线 `2c7305485d2a111719d76acc35e52b0b38acba55`，内层 `main`。本机 macOS 15.7.1、Intel x86_64、Apple Swift 6.1.2、Command Line Tools。首次克隆，未执行 pull；未提交、未推送、未打 tag。改动前定位见 [AUDIT.md](AUDIT.md)，设计取舍见 [DECISIONS.md](DECISIONS.md)。

## 1. 逐项变更

下表 `S/` 表示 `Sources/ScreenAnnotator/`，`T/` 表示 `Tests/ScreenAnnotatorTests/`。

| 项目 | 文件 | 结果 |
| --- | --- | --- |
| 测试地基 | `Package.swift`、`S/ShapeRecognizer.swift`、`S/MathRenderer.swift`、`T/Assertions.swift`、`T/ShapeRecognizerTests.swift`、`T/MathExpressionEvaluatorTests.swift`、`T/SoftBrushEngineTests.swift`、`T/AppStateTests.swift` | 增加测试目标；直接验证识别几何、吸附、RDP、运算与非法输入、滤波、速度、笔锋、增删与 60 层历史。非法数字和非有限结果不再误作合法值。 |
| 屏幕自适应 | `S/OverlayWindowController.swift`、`S/ScreenLayout.swift`、`T/ScreenLayoutTests.swift` | 监听屏幕参数变化，重设主屏画布、失效缓存、约束底栏。用画布屏幕 ID 匹配 SCDisplay 并在异步截图后复核。 |
| 导出 | `S/CanvasView.swift`、`S/OverlayWindowController.swift`、`S/ExportError.swift`、`T/ExportTests.swift` | 指定像素尺寸，背景一次、批注隔离，排除临时 UI 和激光。重算遮罩；截图、剪贴板、编码和写入错误可见，疑似录屏权限问题可打开隐私设置。 |
| 持久化 | `S/Preferences.swift`、`S/Models.swift`、`S/ScreenLayout.swift`、`S/OverlayWindowController.swift`、`S/FloatingToolbarView.swift`、`T/PreferencesTests.swift`、`T/AppStateTests.swift`、`T/ExportTests.swift` | 逐字段验证恢复工具、色值、笔宽、虚实线、三项吸附与数学底图，按各屏可见区域恢复底栏；测试隔离真实用户偏好。 |
| 编辑修正 | `S/Models.swift`、`S/FloatingToolbarView.swift`、`S/CanvasView.swift`、`T/AppStateTests.swift` | 先算宽度比例，失效路径；滑杆一次手势一次快照，撤销重做同步检查器。定格模糊不再使用过时的图元缓存。 |
| 单键 | `S/CanvasView.swift`、`S/Models.swift`、`S/FloatingToolbarView.swift`、`T/ShortcutTests.swift`、`README.md` | 工具按键与帮助共用映射，方括号步长 1 pt，文本编辑优先。AppKit 事件实测同一组按键在输入框写入 `p]`，在画布切钢笔、笔宽由 6 变 7。 |
| 发布准备 | `build_app.sh`、`.github/workflows/build.yml`、`README.md` | 双版本 1.1.0；Universal 构建前执行 swift test；加入更新日志、快捷键表、测试命令及项目结构。 |

## 2. 实际测试

首轮直接导入 XCTest 失败：`error: no such module 'XCTest'`。`xcrun --find xctest` 返回 `xcrun: error: unable to find utility "xctest", not a developer tool or in PATH`。本机仅安装 CLT。现在完整 Xcode 通过 `canImport(XCTest)` 选择 XCTestCase 和 XCTest 断言；本机选择 Apple Swift Testing 并执行相同测试体。**本机的绿色结果是 Swift Testing，不是 XCTest 运行器结果。** 没有 mock、stub 或第三方依赖。

以下是各轮 `swift test` 退出码 0 的真实末行；最后一轮的完整输出在 [evidence/swift-test.log](evidence/swift-test.log)。

```text
测试地基: ✔ Test run with 13 tests passed after 0.007 seconds.
屏幕: ✔ Test run with 15 tests passed after 0.003 seconds.
导出: ✔ Test run with 16 tests passed after 0.163 seconds.
持久化: ✔ Test run with 18 tests passed after 0.129 seconds.
编辑撤销: ✔ Test run with 20 tests passed after 0.133 seconds.
单键: ✔ Test run with 22 tests passed after 0.134 seconds.
AppKit输入复核: ✔ Test run with 23 tests passed after 0.620 seconds.
收尾: ✔ Test run with 24 tests passed after 0.268 seconds.
```

最后一轮共 8 组。1× 框选与激光测试发送真实 AppKit 鼠标事件并对比导出前后 PNG；2× 测试用 100×60 pt 画布生成 200×120 px PNG，解码检查笔迹、擦除区域、选区手柄位置和半透明背景的颜色及 alpha。布局测试覆盖负坐标、窄屏、Dock 边界、副屏恢复与断开回退；不是物理屏幕热插拔记录。

## 3. 打包、启动、退出

`./build_app.sh` 退出码 0，产物为内层根目录的 `ScreenAnnotator.app`，受 `.gitignore` 忽略。`plutil -lint` 通过，两项版本均为 `1.1.0`。`codesign --verify --deep --strict --verbose=2` 返回 `valid on disk`、`satisfies its Designated Requirement`。`lipo -archs` 为 `x86_64`。

```text
Building for production...
[0/4] Write sources
[1/4] Write swift-version--1AB21518FC5DEDBE.txt
[3/5] Compiling ScreenAnnotator CanvasView.swift
[3/5] Write Objects.LinkFileList
[4/5] Linking ScreenAnnotator
Build complete! (144.38s)
Packaged: ScreenAnnotator.app
open -n ScreenAnnotator.app: 0
PID: 49252 alive after 3 s: true finishedLaunching: true
On-screen window: 1695 level: 1000 bounds: ["Width": 1162.0, "Y": 942.0, "Height": 46.0, "X": 379.0] alpha: 1.0
On-screen window: 1693 level: 25 bounds: ["Width": 38.0, "Y": 0.0, "Height": 24.0, "X": 1301.0] alpha: 1.0
On-screen window: 1694 level: 3 bounds: ["Width": 1920.0, "Y": 0.0, "Height": 1080.0, "X": 0.0] alpha: 1.0
Toolbar window: 1695 screen capture preflight: true
Window-only screenshot exit: 0
NSRunningApplication.terminate(): true
Exited: true remaining bundle instances: 0
```

从应用包路径匹配进程，启动 3 秒后进程存活且完成启动。WindowServer 按 PID 筛出屏幕上可见的 1920×1080 画布和 1162×46 底栏（level 1000，alpha 1）。仅用 `screencapture -x -o -l` 抓取该工具栏窗口，未截取整张桌面。PNG 可解码；每隔 2 像素采样得到 13,363 个点，其中 13,303 个 alpha > 0.5，204 种亮度值。通过 NSRunningApplication 正常退出，实例数归零，`pgrep -x ScreenAnnotator` 无输出。[启动日志](evidence/launch.log) · [工具栏截图](evidence/toolbar.png)

![实际运行的浮动工具栏](evidence/toolbar.png)

## 4. 未实测的边界

- 本机只有一块 1920×1080、1× 屏幕。未改变用户显示器和 Dock 配置，未实测换主屏、多屏插拔、分辨率切换、跨倍率截图或不同显示器下的定格。
- 未截取用户实时桌面来测试应用内 ScreenCaptureKit、实际剪贴板写入和保存面板；未强制拒绝录屏、制造磁盘写入失败、点击设置跳转。工具栏截图仅证明外部窗口抓取成功，不代表应用自身的录屏授权。
- 已验证真实偏好 suite 的读写及恢复、AppKit 英文键盘路由和滑杆事务方法，未手动逐项拖动 SwiftUI 滑杆、切换中文输入法或重启应用验证底栏恢复。截图为程序化窗口及像素验证，未做人工目视对照。
- 没有完整 Xcode，未实跑 XCTest 分支、GitHub Actions、Universal 构建、Apple Silicon 或 macOS 14 真机。

## 5. 仓库状态与边界

`git diff --check` 通过。外层根目录仅有原 `.git` 和新增的 `ScreenAnnotator/`；外层 `git status --porcelain --untracked-files=all -- . ':(exclude)ScreenAnnotator'` 为空。未修改子目录外项目文件。以下是内层实际状态；未跟踪文件不计入普通 `git diff --stat`，未暂存任何文件。

```text
$ git status --short --branch -uall
## main...origin/main
 M .github/workflows/build.yml
 M Package.swift
 M README.md
 M Sources/ScreenAnnotator/CanvasView.swift
 M Sources/ScreenAnnotator/FloatingToolbarView.swift
 M Sources/ScreenAnnotator/MathRenderer.swift
 M Sources/ScreenAnnotator/Models.swift
 M Sources/ScreenAnnotator/OverlayWindowController.swift
 M Sources/ScreenAnnotator/ShapeRecognizer.swift
 M build_app.sh
?? AUDIT.md
?? DECISIONS.md
?? REPORT.md
?? Sources/ScreenAnnotator/ExportError.swift
?? Sources/ScreenAnnotator/Preferences.swift
?? Sources/ScreenAnnotator/ScreenLayout.swift
?? Tests/ScreenAnnotatorTests/AppStateTests.swift
?? Tests/ScreenAnnotatorTests/Assertions.swift
?? Tests/ScreenAnnotatorTests/ExportTests.swift
?? Tests/ScreenAnnotatorTests/MathExpressionEvaluatorTests.swift
?? Tests/ScreenAnnotatorTests/PreferencesTests.swift
?? Tests/ScreenAnnotatorTests/ScreenLayoutTests.swift
?? Tests/ScreenAnnotatorTests/ShapeRecognizerTests.swift
?? Tests/ScreenAnnotatorTests/ShortcutTests.swift
?? Tests/ScreenAnnotatorTests/SoftBrushEngineTests.swift
?? evidence/launch.log
?? evidence/swift-test.log
?? evidence/toolbar.png

$ git diff --stat
 .github/workflows/build.yml                        |   3 +
 Package.swift                                      |   3 +-
 README.md                                          |  21 +++
 Sources/ScreenAnnotator/CanvasView.swift           |  84 ++++++---
 Sources/ScreenAnnotator/FloatingToolbarView.swift  |  32 ++--
 Sources/ScreenAnnotator/MathRenderer.swift         |  20 +-
 Sources/ScreenAnnotator/Models.swift               | 140 +++++++++++---
 .../ScreenAnnotator/OverlayWindowController.swift  | 207 +++++++++++++--------
 Sources/ScreenAnnotator/ShapeRecognizer.swift      |   2 +-
 build_app.sh                                       |   4 +-
 10 files changed, 350 insertions(+), 166 deletions(-)
```
