import AppKit

/// Keep each preference independent: one invalid value must not discard the rest.
struct Preferences {
    let defaults: UserDefaults

    enum Key: String {
        case activeTool, selectedColor, lineWidth, isDashed, holdToSnapEnabled
        case angleSnapEnabled, snapToGrid, mathOverlay, toolbarOrigin
    }

    func set(_ value: Any?, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    func string(_ key: Key) -> String? {
        defaults.object(forKey: key.rawValue) as? String
    }

    func bool(_ key: Key) -> Bool? {
        guard let n = defaults.object(forKey: key.rawValue) as? NSNumber,
              CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    private func number(_ value: Any?) -> CGFloat? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return CGFloat(n.doubleValue)
    }

    var lineWidth: CGFloat? { number(defaults.object(forKey: Key.lineWidth.rawValue)) }

    private func numbers(_ key: Key, count: Int) -> [CGFloat]? {
        guard let values = defaults.array(forKey: key.rawValue), values.count == count else { return nil }
        let numbers = values.compactMap(number)
        return numbers.count == count ? numbers : nil
    }

    var color: NSColor? {
        guard let rgba = numbers(.selectedColor, count: 4), rgba.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return NSColor(srgbRed: rgba[0], green: rgba[1], blue: rgba[2], alpha: rgba[3])
    }

    func saveColor(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        set([rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent], for: .selectedColor)
    }

    var toolbarOrigin: CGPoint? {
        guard let xy = numbers(.toolbarOrigin, count: 2) else { return nil }
        return CGPoint(x: xy[0], y: xy[1])
    }
}
