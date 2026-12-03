# 目录改名检查

2026-12-03 · `fenli`

## 结论

Xcode 的源文件组、`Info.plist`、共享 Scheme 和 `ledgerCore` 依赖都以工程为基准解析。App 运行时从自身的 Application Support 定位账本，与 Mac 上的项目路径无关。目录改名所需的修正集中在执行计划和本地构建缓存。

| 级别 | 发现 | 处理 |
| --- | --- | --- |
| 中 | `ledgerCore/.build` 的预编译模块记录了旧绝对路径。直接运行 `swift build --package-path ledgerCore` 时，Swift 报告 `SwiftShims` 模块缓存路径不匹配 | 把旧 `.build` 移到 Git 忽略的 `build/swiftpmCacheBeforeRename.gKqlpt/`，从新项目路径重建 |
| 低 | 执行计划的开头写死了原工作目录 | 改成从项目根目录运行。[执行计划](../executionPlan.md) |

## 验证

- 从 `fenli` 运行 `swift build --package-path ledgerCore`，构建完成。
- 目录更名后，使用共享 Scheme 构建 iOS 设备平台目标，关闭签名，构建成功。Xcode 26.4 对 iOS 27.0 部署目标给出支持范围警告。[当前 Xcode 工程](../../fenli.xcodeproj/project.pbxproj)
- 账本文件由 `LedgerStore.productionStoreURL()` 在 App 的 Application Support 下定位。iPhone 桌面名称取自 `CFBundleDisplayName`。[存储路径](../../ledgerCore/Sources/LedgerCore/ledgerStore.swift) · [App 配置](../../fenli/Info.plist)
