// Xcode runs XCTest. Standalone Command Line Tools ship Swift Testing but not XCTest.
#if canImport(XCTest)
import XCTest
#else
import Testing
#endif

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ detail: String = "",
                               file: StaticString = #filePath, line: UInt = #line) {
    #if canImport(XCTest)
    XCTAssertEqual(actual, expected, detail, file: file, line: line)
    #else
    #expect(actual == expected, "\(file):\(line) \(detail)")
    #endif
}

func expectNear<T: BinaryFloatingPoint>(_ actual: T, _ expected: T, accuracy: T, _ detail: String = "",
                                        file: StaticString = #filePath, line: UInt = #line) {
    #if canImport(XCTest)
    XCTAssertEqual(actual, expected, accuracy: accuracy, detail, file: file, line: line)
    #else
    #expect(abs(actual - expected) <= accuracy, "\(file):\(line) \(detail): \(actual) vs \(expected)")
    #endif
}

func unwrap<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T {
    #if canImport(XCTest)
    return try XCTUnwrap(value, file: file, line: line)
    #else
    return try #require(value, "\(file):\(line)")
    #endif
}
