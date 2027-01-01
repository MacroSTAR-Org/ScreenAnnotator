# v1.1 改动前审计

基线：`main` / `2c7305485d2a111719d76acc35e52b0b38acba55`。外层根目录原先仅有 `.git`，首次克隆后内层工作树干净；两层都没有磁盘上的 AGENTS.md。已通读 Swift 源码、打包与图标脚本、README 和 CI。以下行号均指该基线，未注明路径的 Swift 文件位于 `Sources/ScreenAnnotator/`。

1. **测试缺口**：`Package.swift:12–24` 只有 executableTarget，没有 Tests 目录。`ShapeRecognizer.swift:12–106,110–127,165–196` 包含识别、5.5° 阈值和私有 RDP；`MathRenderer.swift:205–401` 的初始化验证为空操作，251–254 会跳过坏数字，336、390–393 用 NaN 表示非法结果。`SoftBrushEngine.swift:6–74,79–116,119–161` 分别是滤波、速度笔宽及收锋；`Models.swift:179–184,222–257,342–349` 的历史是 60 份图元数组快照，清空、删除还重置选区。
2. **屏幕**：`OverlayWindowController.swift:34–70` 只在启动时用 NSScreen.main 建窗，121–130 只观察底栏移动，191–201 仅重排数学抽屉。`CanvasView.swift:71–75,935–954` 缓存没有屏幕变化触发器。`OverlayWindowController.swift:419–438,493–523` 定格和导出取第一台 SCDisplay，尺寸却来自另一处的 main，失败还退到不排除自身的系统截图。
3. **导出**：`OverlayWindowController.swift:440–472` 忽略剪贴板返回值、编码失败和写盘错误；474–491 允许缺失背景，lockFocus 未显式指定像素尺寸。`CanvasView.swift:1299–1306` 缓存整个视图，包括 960–965 的定格背景、994–1034 的激光、选区和框选；背景还会在合成时再画。1048–1067 的 clear 橡皮要求背景和批注隔离；110–147、1251–1260 的实况模糊是子视图，不能只跳过子视图而漏掉遮罩。
4. **持久化**：`main.swift:6,9–13` 每次新建状态；`Models.swift:156–177,214–220` 仅有内存默认值，`FloatingToolbarView.swift:78–121,253–297` 直接绑定这些属性，笔宽 2…22。`OverlayWindowController.swift:58–85,332–401` 总是底部居中，隐藏/显示动画也会改变窗口坐标，不能把动画中间位置当成拖动结果。
5. **编辑**：`Models.swift:291–327` 在 296 覆盖 baseWidth，298 再除以新值；两项更新都没有快照，模糊也未刷新定格缓存。`FloatingToolbarView.swift:350–353,374–384,405–415` 两个滑杆逐值调用 onChange。`CanvasView.swift:476–484,616–620,633–659,1251–1260` 仅创建和移动时生成模糊缓存，创建与更新的半径公式不一致。
6. **按键**：`CanvasView.swift:151–191` 只有 Command 系列、Esc 与删除；718–778 使用 NSTextField 和输入法，`FloatingToolbarView.swift:305–311` 还有函数输入框。`OverlayWindowController.swift:270–330` 已有全局 Option 热键，不应在这里注册单键。`FloatingToolbarView.swift:121,195–223` 和 `README.md:35–46` 都缺单键说明。

收尾：`build_app.sh:58–61` 版本为 1.0.0 / 1；`.github/workflows/build.yml:26–34` 检查环境后直接构建。README 无 v1.1 更新日志。
