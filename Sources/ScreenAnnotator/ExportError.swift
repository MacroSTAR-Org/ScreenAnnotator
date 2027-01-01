import AppKit

enum ExportError: LocalizedError {
    case screenUnavailable, screenChanged, permissionDenied(String), capture(String)
    case bitmap, blur, clipboard, png, destination

    var errorDescription: String? {
        switch self {
        case .screenUnavailable: return "找不到画布所在的显示器，请检查显示器连接后重试。"
        case .screenChanged: return "截图期间显示器配置发生变化，请重试。"
        case .permissionDenied(let reason): return "请在系统设置的隐私与安全性中允许屏幕批注录制屏幕，然后重新打开应用。\n\(reason)"
        case .capture(let reason): return "无法截取桌面：\(reason)"
        case .bitmap: return "无法创建合成图像，请检查画布尺寸和可用内存。"
        case .blur: return "无法渲染模糊遮罩，为避免泄露未遮挡的内容，已取消导出。"
        case .clipboard: return "系统剪贴板未能写入图片，请重试。"
        case .png: return "无法将合成图像编码为 PNG。"
        case .destination: return "无法取得保存位置，请重新选择文件。"
        }
    }
}
