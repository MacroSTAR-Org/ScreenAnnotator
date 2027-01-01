import AppKit
@testable import ScreenAnnotator
#if canImport(XCTest)
import XCTest
@objcMembers final class MathExpressionEvaluatorTests: XCTestCase {}
#else
import Testing
struct MathExpressionEvaluatorTests {}
#endif

extension MathExpressionEvaluatorTests {
    #if !canImport(XCTest)
    @Test
    #endif
    func testPrecedenceAndRightAssociativePower() throws {
        for (expr, result) in [("8-3*4+12/2", 2.0), ("(2+3)^2", 25), ("2^3^2", 512), ("2^-2", 0.25)] {
            expectNear(try unwrap(MathExpressionEvaluator(expression: expr)?.evaluate(x: 0)), result, accuracy: 1e-9, expr)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testImplicitProductsAndFunctions() throws {
        let examples = [("2x(x+1)", 24.0), ("(x-2)(x+2)", 5), ("2sin(pi/2)+cos(0)+tan(0)", 3),
                        ("sqrt(x^2)+abs(-4)", 7), ("ln(e)+log(100)+exp(0)", 4), ("sqrt(x-2)", 1)]
        for (expr, result) in examples {
            expectNear(try unwrap(MathExpressionEvaluator(expression: expr)?.evaluate(x: 3)), result, accuracy: 1e-9, expr)
        }
    }

    #if !canImport(XCTest)
    @Test
    #endif
    func testInvalidOrUndefinedExpressionsReturnNil() {
        for expr in ["", "x+", "2**3", "(x", "x)", "sin()", "bad(x)", "x@2", "1..2x", "1/0", "sqrt(-1)", "ln(0)", "10^999"] {
            expectEqual(MathExpressionEvaluator(expression: expr)?.evaluate(x: 3), nil, expr)
        }
    }
}
