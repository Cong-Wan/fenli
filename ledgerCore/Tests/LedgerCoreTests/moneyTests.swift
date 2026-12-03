/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 验证金额解析、精度、边界和区域格式。
*/
import XCTest
import Foundation
@testable import LedgerCore

final class moneyTests: XCTestCase {

    // MARK: 拒绝项

    func testEmptyAndWhitespaceRejected() {
        XCTAssertNil(Money.parse(""))
        XCTAssertNil(Money.parse("   "))
        XCTAssertNil(Money.parse("\n\t "))
    }

    func testZeroRejected() {
        XCTAssertNil(Money.parse("0"))
        XCTAssertNil(Money.parse("0.00"))
        XCTAssertNil(Money.parse("0.0"))
    }

    func testThirdDecimalRejected() {
        XCTAssertNil(Money.parse("1.234"))
        XCTAssertNil(Money.parse("0.001"))
    }

    func testSeparatorMixOrRepeatRejected() {
        XCTAssertNil(Money.parse("1.2,3"))
        XCTAssertNil(Money.parse("1,2.3"))
        XCTAssertNil(Money.parse("1..2"))
        XCTAssertNil(Money.parse("1,,2"))
    }

    func testBareSeparatorRejected() {
        XCTAssertNil(Money.parse("."))
        XCTAssertNil(Money.parse(","))
    }

    func testGroupingSignsExponentAndInnerWhitespaceRejected() {
        XCTAssertNil(Money.parse("1,000"))
        XCTAssertNil(Money.parse("+1.5"))
        XCTAssertNil(Money.parse("-1.5"))
        XCTAssertNil(Money.parse("1.5e2"))
        XCTAssertNil(Money.parse("1 5"))
        XCTAssertNil(Money.parse("1.5 5"))
        XCTAssertNil(Money.parse("1a5"))
        XCTAssertNil(Money.parse("15%"))
    }

    // MARK: 接受项

    func testBasicParsing() {
        XCTAssertEqual(Money.parse("5"), 500)
        XCTAssertEqual(Money.parse(".5"), 50)
        XCTAssertEqual(Money.parse("1."), 100)
        XCTAssertEqual(Money.parse("1.5"), 150)
        XCTAssertEqual(Money.parse("123.45"), 12345)
        XCTAssertEqual(Money.parse(" 42.10 "), 4210)
    }

    func testUnicodeDecimalDigits() {
        // 扩展阿拉伯-印度数字 ١٢٣ 应规范化为 123。
        XCTAssertEqual(Money.parse("\u{661}\u{662}\u{663}"), 12300)
        XCTAssertEqual(Money.parse("\u{661}.\u{662}\u{663}"), 123)
        XCTAssertEqual(Money.parse("１２.３４"), 1234)
        XCTAssertEqual(Money.parse("१२.३४"), 1234)
        XCTAssertNil(Money.parse("①.②"))
    }

    func testGermanLocaleBothSeparators() {
        let de = Locale(identifier: "de_DE")
        XCTAssertEqual(Money.parse("1,25", locale: de), 125)
        XCTAssertEqual(Money.parse("1.25", locale: de), 125)
    }

    // MARK: 边界与显示

    func testMaxInt64RoundTrip() {
        // 92233720368547758.07 精确回填
        let text = "92233720368547758.07"
        let parsed = Money.parse(text)
        XCTAssertEqual(parsed, 9223372036854775807)
        let money = Money(minorUnits: 9223372036854775807)
        XCTAssertEqual(money.formatted(locale: Locale(identifier: "en_US_POSIX")),
                       "92233720368547758.07")
        XCTAssertEqual(money.displayed(currency: .cny, signed: .expense),
                       "-¥92233720368547758.07")
        XCTAssertEqual(money.displayed(currency: .usd, signed: .income),
                       "+$92233720368547758.07")
    }

    func testOverflowRejected() {
        // 同整数部分 .08 溢出
        XCTAssertNil(Money.parse("92233720368547758.08"))
        XCTAssertNil(Money.parse("92233720368547759.00"))
    }

    func test2ToThe53RetainsFrac() {
        // 2^53 = 9007199254740992；同整数部分末位分保留
        let text = "90071992547409.93"
        XCTAssertEqual(Money.parse(text), 9007199254740993)
        let money = Money(minorUnits: 9007199254740993)
        XCTAssertEqual(money.formatted(locale: Locale(identifier: "en_US_POSIX")),
                       "90071992547409.93")
    }

    func testMainUnitsDecimalPrecision() {
        let money = Money(minorUnits: 125)
        XCTAssertEqual(money.mainUnits, Decimal(string: "1.25")!)
        let big = Money(minorUnits: 9223372036854775807)
        XCTAssertEqual(big.mainUnits, Decimal(string: "92233720368547758.07")!)
    }
}
