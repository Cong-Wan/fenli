/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 在独立的本地账本中验证记账、统计明细、类别和 CSV 分享。
*/
import XCTest

@MainActor
final class fenliUiFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLedgerAndStatistics() {
        let app = launchWithIsolatedStore()
        XCTAssertTrue(app.buttons["新增账单"].waitForExistence(timeout: 8))

        addEntry(app, amount: "12.34", category: "餐饮")
        let expense = button(in: app, containing: "餐饮，支出")
        XCTAssertTrue(expense.waitForExistence(timeout: 5))
        addEntry(app, amount: "50", category: "工资", income: true)
        let income = button(in: app, containing: "工资，收入")
        XCTAssertTrue(income.waitForExistence(timeout: 5))
        XCTAssertTrue(income.label.contains("50.00"))

        app.buttons["上月"].tap()
        XCTAssertTrue(app.staticTexts["¥0.00"].waitForExistence(timeout: 5))
        XCTAssertFalse(expense.exists)
        app.buttons["回到本月"].tap()
        XCTAssertTrue(app.staticTexts["¥12.34"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(income.waitForExistence(timeout: 8))
        XCTAssertTrue(expense.exists)
        income.tap()
        let edit = app.buttons["编辑"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
        edit.tap()
        let amountField = app.textFields["金额"].firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))
        let originalAmount = amountField.value as? String
        XCTAssertEqual(originalAmount, "50.00")
        let save = app.navigationBars["编辑账单"].buttons["保存"]
        XCTAssertTrue(save.isEnabled)
        amountField.tap()
        let deleteKey = XCUIKeyboardKey.delete.rawValue
        amountField.typeText(String(repeating: deleteKey, count: originalAmount?.count ?? 0) + "55")
        save.tap()
        XCTAssertTrue(app.staticTexts["+¥55.00"].waitForExistence(timeout: 5))
        app.navigationBars["账单详情"].buttons.firstMatch.tap()

        app.tabBars.buttons["统计"].tap()
        let periods = app.segmentedControls["statisticsPeriodSelector"]
        XCTAssertTrue(periods.waitForExistence(timeout: 5))
        for period in ["周", "月", "年", "月"] {
            periods.buttons[period].tap()
            XCTAssertTrue(periods.buttons[period].isSelected)
        }
        let chart = app.descendants(matching: .any)["categoryDonutChart"].firstMatch
        scrollTo(chart, in: app)
        XCTAssertTrue(chart.isHittable)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.navigationBars["餐饮"].exists)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(expense.waitForExistence(timeout: 5), app.debugDescription)
        app.navigationBars["餐饮"].buttons.firstMatch.tap()

        let category = button(in: app, containing: "餐饮，")
        scrollTo(category, in: app)
        XCTAssertTrue(category.isHittable)
        category.tap()
        XCTAssertTrue(expense.waitForExistence(timeout: 5))
        expense.tap()
        XCTAssertTrue(app.navigationBars["账单详情"].waitForExistence(timeout: 5))
        app.buttons["删除"].firstMatch.tap()
        let confirm = app.sheets.buttons["confirmEntryDeletion"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["该范围内没有账单"].waitForExistence(timeout: 5))
    }

    func testCategoriesAndShare() {
        let app = launchWithIsolatedStore()
        addEntry(app, amount: "2.50", category: "餐饮")
        let settings = app.tabBars.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.staticTexts["已有账单，不能修改币种。"].waitForExistence(timeout: 5))
        button(in: app, containing: "类别管理").tap()
        XCTAssertTrue(app.navigationBars["类别管理"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(in: app, containing: "餐饮").exists)
        let addCategory = button(in: app, containing: "添加新类别")
        scrollTo(addCategory, in: app)
        addCategory.tap()
        let name = app.textFields["类别名称"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Books")
        app.navigationBars["新增类别"].buttons["保存"].tap()
        let newCategory = button(in: app, containing: "Books")
        scrollTo(newCategory, in: app)
        XCTAssertTrue(newCategory.exists)
        app.navigationBars["类别管理"].buttons.firstMatch.tap()

        let export = button(in: app, containing: "导出 CSV")
        scrollTo(export, in: app)
        XCTAssertTrue(export.isHittable)
        export.tap()
        let filePreview = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "SaveMoney.csv")
        ).firstMatch
        XCTAssertTrue(filePreview.waitForExistence(timeout: 8), app.debugDescription)
    }

    private func launchWithIsolatedStore() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FENLI_UI_TEST_STORE"] = UUID().uuidString
        app.launchArguments += ["-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func button(in app: XCUIApplication, containing label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }

    private func addEntry(_ app: XCUIApplication, amount: String, category: String, income: Bool = false) {
        app.buttons["新增账单"].tap()
        let amountField = app.textFields["金额"].firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))
        let save = app.navigationBars["记一笔"].buttons["保存"]
        XCTAssertFalse(save.isEnabled)
        if income {
            app.segmentedControls["entryTypeSelector"].buttons["收入"].tap()
        }
        amountField.tap()
        amountField.typeText(amount)
        let pickCategory = button(in: app, containing: category)
        if !pickCategory.isHittable && app.buttons["完成"].firstMatch.exists {
            app.buttons["完成"].firstMatch.tap()
        }
        scrollTo(pickCategory, in: app)
        XCTAssertTrue(pickCategory.isHittable)
        pickCategory.tap()
        XCTAssertTrue(save.isEnabled)
        save.tap()
    }
}
