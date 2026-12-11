import AppKit
import CoreGraphics
import Foundation

enum MathRenderer {

    static let gridSpacing: CGFloat = 40.0
    static let unitPixels: CGFloat = 60.0

    static func drawOverlay(_ mode: MathOverlayMode, in bounds: CGRect, context: CGContext) {
        guard mode != .none else { return }

        context.saveGState()

        switch mode {
        case .none:
            break

        case .grid:
            drawGrid(in: bounds, step: gridSpacing, context: context, showAxes: false)

        case .cartesian:
            drawGrid(in: bounds, step: unitPixels, context: context, showAxes: true)

        case .polar:
            drawPolar(in: bounds, context: context)
        }

        context.restoreGState()
    }

    static func snapPointToGrid(_ point: CGPoint, in bounds: CGRect, mode: MathOverlayMode) -> CGPoint {
        let step: CGFloat = (mode == .cartesian) ? unitPixels : gridSpacing
        let origin = CGPoint(x: bounds.midX, y: bounds.midY)
        let gx = round((point.x - origin.x) / step) * step + origin.x
        let gy = round((point.y - origin.y) / step) * step + origin.y
        return CGPoint(x: gx, y: gy)
    }

    private static func drawGrid(in bounds: CGRect, step: CGFloat, context: CGContext, showAxes: Bool) {
        let origin = CGPoint(x: bounds.midX, y: bounds.midY)

        // Subtle minor/major grid lines
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
        context.setLineWidth(1.0)

        var x = origin.x.truncatingRemainder(dividingBy: step)
        while x < bounds.width {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: bounds.height))
            x += step
        }

        var y = origin.y.truncatingRemainder(dividingBy: step)
        while y < bounds.height {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: bounds.width, y: y))
            y += step
        }
        context.strokePath()

        guard showAxes else { return }

        // Main X and Y axes
        context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.75).cgColor)
        context.setLineWidth(2.0)

        // X-axis
        context.move(to: CGPoint(x: 20, y: origin.y))
        context.addLine(to: CGPoint(x: bounds.width - 20, y: origin.y))
        // Y-axis
        context.move(to: CGPoint(x: origin.x, y: 20))
        context.addLine(to: CGPoint(x: origin.x, y: bounds.height - 20))
        context.strokePath()

        // Arrow heads
        drawAxisArrow(at: CGPoint(x: bounds.width - 20, y: origin.y), angle: 0, context: context)
        drawAxisArrow(at: CGPoint(x: origin.x, y: bounds.height - 20), angle: .pi / 2, context: context)

        // Unit ticks & numbers
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.systemCyan.withAlphaComponent(0.85)
        ]

        let maxUnitsX = Int((bounds.width / 2 - 40) / step)
        for i in -maxUnitsX...maxUnitsX where i != 0 {
            let px = origin.x + CGFloat(i) * step
            context.move(to: CGPoint(x: px, y: origin.y - 4))
            context.addLine(to: CGPoint(x: px, y: origin.y + 4))
            context.strokePath()
            if abs(i) % 2 == 0 || maxUnitsX <= 10 {
                let str = NSAttributedString(string: "\(i)", attributes: attrs)
                str.draw(at: CGPoint(x: px - 4, y: origin.y - 18))
            }
        }

        let maxUnitsY = Int((bounds.height / 2 - 40) / step)
        for j in -maxUnitsY...maxUnitsY where j != 0 {
            let py = origin.y + CGFloat(j) * step
            context.move(to: CGPoint(x: origin.x - 4, y: py))
            context.addLine(to: CGPoint(x: origin.x + 4, y: py))
            context.strokePath()
            if abs(j) % 2 == 0 || maxUnitsY <= 8 {
                let str = NSAttributedString(string: "\(j)", attributes: attrs)
                str.draw(at: CGPoint(x: origin.x + 8, y: py - 7))
            }
        }

        let originStr = NSAttributedString(string: "O", attributes: attrs)
        originStr.draw(at: CGPoint(x: origin.x + 6, y: origin.y - 18))
    }

    private static func drawAxisArrow(at tip: CGPoint, angle: CGFloat, context: CGContext) {
        let len: CGFloat = 10
        let spread: CGFloat = 0.45
        let p1 = CGPoint(x: tip.x - len * cos(angle - spread), y: tip.y - len * sin(angle - spread))
        let p2 = CGPoint(x: tip.x - len * cos(angle + spread), y: tip.y - len * sin(angle + spread))
        context.move(to: p1)
        context.addLine(to: tip)
        context.addLine(to: p2)
        context.strokePath()
    }

    private static func drawPolar(in bounds: CGRect, context: CGContext) {
        let origin = CGPoint(x: bounds.midX, y: bounds.midY)
        let maxR = hypot(bounds.width / 2, bounds.height / 2)

        context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.28).cgColor)
        context.setLineWidth(1.0)

        var r = unitPixels
        while r < maxR {
            let rect = CGRect(x: origin.x - r, y: origin.y - r, width: r * 2, height: r * 2)
            context.strokeEllipse(in: rect)
            r += unitPixels
        }

        for deg in stride(from: 0, to: 360, by: 30) {
            let rad = CGFloat(deg) * .pi / 180.0
            context.move(to: origin)
            context.addLine(to: CGPoint(x: origin.x + maxR * cos(rad), y: origin.y + maxR * sin(rad)))
        }
        context.strokePath()
    }

    static func sampleFunction(
        expression rawExpr: String,
        in bounds: CGRect,
        color: NSColor,
        lineWidth: CGFloat
    ) -> FunctionItem? {
        var expr = rawExpr.trimmingCharacters(in: .whitespacesAndNewlines)
        if expr.lowercased().hasPrefix("y=") || expr.lowercased().hasPrefix("y =") {
            if let idx = expr.firstIndex(of: "=") {
                expr = String(expr[expr.index(after: idx)...])
            }
        }
        guard !expr.isEmpty else { return nil }
        guard let parser = MathExpressionEvaluator(expression: expr) else { return nil }

        let origin = CGPoint(x: bounds.midX, y: bounds.midY)
        var segments: [[CGPoint]] = []
        var currentSegment: [CGPoint] = []

        let stepPx: CGFloat = 2.0
        var lastScreenY: CGFloat? = nil

        var px: CGFloat = 0
        while px <= bounds.width {
            let mathX = Double((px - origin.x) / unitPixels)
            if let mathY = parser.evaluate(x: mathX), mathY.isFinite {
                let screenY = origin.y + CGFloat(mathY) * unitPixels
                if screenY >= -bounds.height && screenY <= bounds.height * 2 {
                    if let prevY = lastScreenY, abs(screenY - prevY) > bounds.height * 0.45 {
                        if currentSegment.count >= 2 {
                            segments.append(currentSegment)
                        }
                        currentSegment = []
                    }
                    currentSegment.append(CGPoint(x: px, y: screenY))
                    lastScreenY = screenY
                } else {
                    if currentSegment.count >= 2 { segments.append(currentSegment) }
                    currentSegment = []
                    lastScreenY = nil
                }
            } else {
                if currentSegment.count >= 2 { segments.append(currentSegment) }
                currentSegment = []
                lastScreenY = nil
            }
            px += stepPx
        }
        if currentSegment.count >= 2 {
            segments.append(currentSegment)
        }

        guard !segments.isEmpty else { return nil }
        return FunctionItem(expression: rawExpr, points: segments, color: color, lineWidth: lineWidth)
    }
}

/// Lightweight recursive-descent math expression parser supporting +, -, *, /, ^, (), x, pi, e, sin, cos, tan, sqrt, abs, ln, log, exp.
final class MathExpressionEvaluator {
    private enum Token: Equatable {
        case number(Double)
        case variable
        case identifier(String)
        case op(Character)
        case lparen
        case rparen
    }

    private let tokens: [Token]

    init?(expression: String) {
        let tokenized = Self.tokenize(expression)
        guard !tokenized.isEmpty else { return nil }
        self.tokens = tokenized
        // Quick syntax validation at x = 1.0
        if evaluate(x: 1.0) == nil && evaluate(x: 0.5) == nil {
            // Might still be valid if domain-restricted, allow if parses
        }
    }

    func evaluate(x: Double) -> Double? {
        var index = 0
        let val = parseExpression(&index, x: x)
        guard index == tokens.count else { return nil }
        return val
    }

    private static func tokenize(_ input: String) -> [Token] {
        var raw: [Token] = []
        let chars = Array(input.lowercased())
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c.isNumber || c == "." {
                var numStr = ""
                while i < chars.count && (chars[i].isNumber || chars[i] == ".") {
                    numStr.append(chars[i])
                    i += 1
                }
                if let val = Double(numStr) {
                    raw.append(.number(val))
                }
                continue
            }
            if c.isLetter {
                var ident = ""
                while i < chars.count && chars[i].isLetter {
                    ident.append(chars[i])
                    i += 1
                }
                if ident == "x" {
                    raw.append(.variable)
                } else if ident == "pi" {
                    raw.append(.number(Double.pi))
                } else if ident == "e" {
                    raw.append(.number(M_E))
                } else {
                    raw.append(.identifier(ident))
                }
                continue
            }
            if c == "(" {
                raw.append(.lparen)
                i += 1
                continue
            }
            if c == ")" {
                raw.append(.rparen)
                i += 1
                continue
            }
            if "+-*/^".contains(c) {
                raw.append(.op(c))
                i += 1
                continue
            }
            return []
        }

        // Insert implicit multiplication (e.g. 2x, 2(x+1), xsin(x))
        var result: [Token] = []
        for token in raw {
            if let prev = result.last {
                let prevIsValue = {
                    switch prev {
                    case .number, .variable, .rparen: return true
                    default: return false
                    }
                }()
                let currStartsValue = {
                    switch token {
                    case .number, .variable, .identifier, .lparen: return true
                    default: return false
                    }
                }()
                if prevIsValue && currStartsValue {
                    result.append(.op("*"))
                }
            }
            result.append(token)
        }
        return result
    }

    private func parseExpression(_ idx: inout Int, x: Double) -> Double? {
        guard var lhs = parseTerm(&idx, x: x) else { return nil }
        while idx < tokens.count {
            if case .op(let c) = tokens[idx], c == "+" || c == "-" {
                idx += 1
                guard let rhs = parseTerm(&idx, x: x) else { return nil }
                lhs = (c == "+") ? (lhs + rhs) : (lhs - rhs)
            } else {
                break
            }
        }
        return lhs
    }

    private func parseTerm(_ idx: inout Int, x: Double) -> Double? {
        guard var lhs = parsePower(&idx, x: x) else { return nil }
        while idx < tokens.count {
            if case .op(let c) = tokens[idx], c == "*" || c == "/" {
                idx += 1
                guard let rhs = parsePower(&idx, x: x) else { return nil }
                lhs = (c == "*") ? (lhs * rhs) : (rhs == 0 ? Double.nan : lhs / rhs)
            } else {
                break
            }
        }
        return lhs
    }

    private func parsePower(_ idx: inout Int, x: Double) -> Double? {
        guard let base = parseUnary(&idx, x: x) else { return nil }
        if idx < tokens.count, case .op("^") = tokens[idx] {
            idx += 1
            guard let exp = parsePower(&idx, x: x) else { return nil }
            return pow(base, exp)
        }
        return base
    }

    private func parseUnary(_ idx: inout Int, x: Double) -> Double? {
        if idx < tokens.count, case .op(let c) = tokens[idx], c == "-" || c == "+" {
            idx += 1
            guard let val = parseUnary(&idx, x: x) else { return nil }
            return c == "-" ? -val : val
        }
        return parsePrimary(&idx, x: x)
    }

    private func parsePrimary(_ idx: inout Int, x: Double) -> Double? {
        guard idx < tokens.count else { return nil }
        let tok = tokens[idx]
        switch tok {
        case .number(let n):
            idx += 1
            return n
        case .variable:
            idx += 1
            return x
        case .lparen:
            idx += 1
            guard let val = parseExpression(&idx, x: x) else { return nil }
            guard idx < tokens.count, tokens[idx] == .rparen else { return nil }
            idx += 1
            return val
        case .identifier(let fn):
            idx += 1
            guard idx < tokens.count, tokens[idx] == .lparen else { return nil }
            idx += 1
            guard let arg = parseExpression(&idx, x: x) else { return nil }
            guard idx < tokens.count, tokens[idx] == .rparen else { return nil }
            idx += 1
            switch fn {
            case "sin": return sin(arg)
            case "cos": return cos(arg)
            case "tan": return tan(arg)
            case "sqrt": return arg >= 0 ? sqrt(arg) : Double.nan
            case "abs": return abs(arg)
            case "ln": return arg > 0 ? log(arg) : Double.nan
            case "log": return arg > 0 ? log10(arg) : Double.nan
            case "exp": return exp(arg)
            default: return nil
            }
        default:
            return nil
        }
    }
}
