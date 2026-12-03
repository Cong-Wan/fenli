## 代码审核报告 — 分厘 1.1 真机反馈

2026-12-03 · Xcode 27.2 · iPhone 13 Pro 与 iPhone 17e 模拟器

### 总览

- 两处功能问题和一处安装配置问题已修复。跟进的界面改动覆盖记账表单、类别管理、账单首页和统计页。

### 问题清单

#### 高 · 记账类别点选后落到餐饮

原类别按钮共用一个表单行，按钮网格内还有一层滚动容器。调整后，记账页使用一个纵向滚动容器，每个类别有独立按钮和选中边框，保存按该按钮对应的 UUID 写入。模拟器先点「买菜」再点「山姆」，以 `8−3+12。50` 保存，重新查询得到山姆支出 `17.50` 和原备注。[记账表单](../../fenli/ledger/entryEditorView.swift) · [账单写入](../../ledgerCore/Sources/LedgerCore/ledgerStore.swift)

#### 中 · 手动返回本月后仍显示返回按钮

月份箭头原先每次都写入锁定锚点，页面按导航模式显示按钮。现在箭头抵达当前周期时恢复跟随，首页也根据正在展示的日期区间决定是否显示按钮。从上月和下月手动返回本月均已验证。[月份导航](../../ledgerCore/Sources/LedgerCore/ledgerCalendar.swift) · [账单首页](../../fenli/ledger/ledgerRootView.swift)

#### 中 · 安装包仍显示旧名

旧包的 `CFBundleDisplayName` 使用「记账本」。现在由 Info.plist 提供「分厘」，工程构建设置提供版本号。iPhone 13 Pro 查询到「分厘」1.1（构建 4），并从 Mac 成功启动。[应用元数据](../../fenli/Info.plist)

### 升级与交互验证

- 使用旧版实际创建的 SQLite 账本验证覆盖安装。保留账单 ID、金额、备注和类别关联，并补齐「买菜」和「山姆」。用独立 Swift 校验覆盖同名归档类别、写入回滚、重试和删除后重开。买菜使用系统胡萝卜图标，山姆使用官网品牌图标。[类别预设](../../ledgerCore/Sources/LedgerCore/defaultCategories.swift) · [山姆会员商店](https://www.samsclub.cn/assets/favicon.ico)
- 模拟器验证备注位置、正金额算式、所选类别、日期显示以及类别网格拖动排序、归档和恢复。日统计打开整日明细，月统计仍可按自然日查看趋势。[类别管理](../../fenli/categories/categoryManagementView.swift) · [统计视图](../../fenli/statistics/statisticsQueryView.swift)
- 真机验证覆盖安装和启动。录入样例与账本迁移明细在独立环境验证。
