import AppKit

struct CaptureTarget: Equatable {
    let displayID: CGDirectDisplayID
    let size: CGSize
    let scale: CGFloat

    @MainActor
    init?(screen: NSScreen?) {
        guard let screen, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        displayID = number.uint32Value
        size = screen.frame.size
        scale = screen.backingScaleFactor
    }

    var pixelWidth: Int { Int((size.width * scale).rounded()) }
    var pixelHeight: Int { Int((size.height * scale).rounded()) }
}

enum ScreenLayout {
    static func restoredToolbarFrame(size: CGSize, origin: CGPoint?, visibleFrames: [CGRect], primary: CGRect) -> CGRect {
        if let origin, let screen = visibleFrames.first(where: { $0.contains(origin) }) {
            return toolbarFrame(size: size, origin: origin, in: screen)
        }
        return toolbarFrame(size: size, origin: nil, in: primary)
    }

    // Preserve the toolbar's natural size except on screens too narrow for the fixed row.
    static func toolbarFrame(size: CGSize, origin: CGPoint?, in visible: CGRect) -> CGRect {
        let factor = min(1, visible.width / size.width, visible.height / size.height)
        let width = size.width * factor, height = size.height * factor
        let point = origin ?? CGPoint(x: visible.midX - width / 2, y: visible.minY + 14)
        return CGRect(x: max(visible.minX, min(point.x, visible.maxX - width)),
                      y: max(visible.minY, min(point.y, visible.maxY - height)),
                      width: width, height: height)
    }
}
