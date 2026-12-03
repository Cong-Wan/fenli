/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 提供账本核心模块的版本标记。
*/
import Foundation
#if canImport(SwiftData)
import SwiftData
#endif

/// SaveMoney 账本核心模块，供 App 链接的最小公开符号。
///
/// T01 仅建立链接验证入口，T02 起在此模块内扩展模型、存储、金额、日历、
/// 查询、统计和 CSV 等公开接口。T02 将在此添加 `#if os(iOS)` 条件保护的
/// 文件保护（`completeUntilFirstUserAuthentication`）实现。
public enum LedgerCore {
    /// 包版本标识，供 App 链接验证与 Host 测试断言。
    public static let packageVersion = 1
}
