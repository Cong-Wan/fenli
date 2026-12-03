# fenli MVP 验收记录

版本 1.1 · 2026-12-03

## 实现与交付

`magpie/codex/gpt-6.2-sol` 使用 `max` 评审并修订了 1.0 技术方案与执行计划。`magpie/101/qwen3.8-pi` 关闭 thinking 后按 T01～T08 实施，工程阶段因缺少 iOS 平台组件超时一次，组件安装完成后从已有工程续做。其余阶段依序交接。详细契约和任务边界见 [技术方案](technicalDesign.md) 和 [执行计划](executionPlan.md)。

最终整合在 iOS 交互测试中接上 SwiftUI 与写入仓储共用的 SwiftData 容器，使默认类别、账单和设置都从实际数据库读取。月份汇总与账单列表共用月范围。同一组汇总在类型筛选时仍使用全月数据。账单行全部可点，统计明细支持查看、编辑和确认删除，表单进入类别管理时保留草稿。周期继续使用设备时区与 Gregorian 日历，周一开始，已有账单时锁定基础货币。

App Icon 使用原始 `fenli-ios-app-icon.png`。源图与资产目录中的 PNG 字节一致，尺寸为 1024 × 1024，无透明通道。Release 产物的 `CFBundlePrimaryIcon` 指向 `AppIcon`。[图标资源](../fenli/Assets.xcassets/AppIcon.appiconset/Contents.json)

## 实测结果

| 检查 | 实际结果 |
| --- | --- |
| macOS Host 回归 | 94 项通过，覆盖金额精度及溢出、账单与类别持久化、币种锁定、失败回滚、跨期日历和夏令时、统计和 CSV |
| 10,000 条持久化与查询 | 独立 SQLite 文件写入、重开、整库与 8,000 条月份窗口查询、统计和深钻对账均通过。最后一次 Host 纯聚合样本为 0.020 秒 |
| iOS 设备平台 Release 构建 | Xcode 26.4（17E192）、`iphoneos26.4` SDK、部署目标 27.0，关闭签名构建成功 |
| iOS 27.0 模拟器 | iPhone 17e（24A434）安装和启动成功。2 条 XCUITest 交互流程通过 |
| Git | `origin` 为 `git@github.com:Cong-Wan/fenli.git`，已验证 SSH 访问。本地 `main` 尚无提交，暂存区为空 |

### iOS 界面回归

| 流程 | 实际操作 |
| --- | --- |
| 账单与统计 | 通过界面新增餐饮支出 12.34 和工资收入 50.00。切到上月得到零汇总，回本月恢复数值。终止 App 后重开读回两笔，进详情修改工资至 55.00。切换日、周、月、年，点环图内孔留在图表页，点环带或类别排行都进入餐饮明细。在明细中再次打开账单并确认删除，范围内账单随即清空 |
| 类别与导出 | 新增一笔支出后看到货币锁定提示，从设置进入真实类别列表并新增 `Books`。返回设置后打开系统分享面板，确认文件预览为 `SaveMoney.csv` |

UI 测试在 Debug 构建中为每个流程单独创建临时 SQLite 文件，同一流程重启继续使用该文件。测试覆盖真实读写和系统分享预览，可与生产账本并行使用。[界面测试](../fenliUiTests/fenliUiFlowTests.swift)

### 复跑命令

从项目根目录执行。iOS 27 模拟器已安装时可按设备名称选择对应目的地。

```sh
swift test --package-path ledgerCore
xcodebuild -project fenli.xcodeproj -scheme fenli -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project fenli.xcodeproj -scheme fenli -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17e,OS=27.0' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

本机测试结果可用 `xcrun xcresulttool get test-results summary --path build/acceptance/SaveMoneyUI.xcresult` 查看。Xcode 26.4 SDK 对 iOS 27.0 部署目标给出支持范围警告。项目保持 iOS 27.0。

## PRD 验收边界

| 项目 | 已获得的证据 |
| --- | --- |
| 账单 CRUD、月份切换、数据重启留存 | iOS 27 界面回归与 Host 存储回归 |
| 支出和收入类别隔离、类别新建、归档历史关联、同名类别、分类排序 | iOS 27 类别新建与收入／支出录入。Host 核对类型、归档、恢复、排序和同名标识 |
| 日期分组、空金额和零金额、跨月跨年、闰日和夏令时 | Host 边界测试。iOS 27 界面验证空表单、月份导航和恢复 |
| 日周月年、柱图零桶、环图与类别明细 | Host 四周期金额和桶／明细一致性。iOS 27 实际切换四周期并操作环带和排行 |
| CSV 六列与分享 | Host 验证全库、归档类别、精确金额、UTF-8 BOM、转义和 UTC 时间。iOS 27 验证实际分享预览 |
| 真机发布 | 当前只有 iOS 26.4 SDK，且本机无签名 iPhone。iOS 27 SDK 构建、签名真机安装、真机文件保护、飞行模式、强制退出及设备性能仍待验证 |
| 使用体验 | 10 秒记账、1 秒换页、万条滚动体验、VoiceOver 和极大动态字体属于设备体验验收。Host 聚合耗时和模拟器交互用于定位实现问题 |

需求验收项参见 [PRD §11](../prd.html#acceptance)。
