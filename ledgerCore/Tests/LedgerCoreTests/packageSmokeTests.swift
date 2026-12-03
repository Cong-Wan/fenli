/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 验证 LedgerCore 测试目标可链接核心库。
*/
import XCTest
@testable import LedgerCore

final class packageSmokeTests: XCTestCase {

    func testPackageSymbolIsLinked() {
        XCTAssertEqual(LedgerCore.packageVersion, 1)
    }
}
