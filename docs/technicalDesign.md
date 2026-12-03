# fenli MVP 技术实现方案

版本 1.0 · 实施基线

## 1. 产品口径与原型差异

fenli 是面向 iPhone／iOS 27 的简体中文单人离线账本，App 最低部署目标为 iOS 27.0。采用原型六屏、三个底部标签页和醒目的新增按钮。MVP 交付账单、类别、统计、设置、CSV 和本地存储。JSON 备份与恢复列入 P1。需求和视觉依据分别为 [PRD](../prd.html) 与 [UI 原型](../ui.html)。

| 1.0 决定 | 实施口径与依据 |
| --- | --- |
| 首页采用月份导航 | 展示年月，支持上月、下月和回到本月。用月份导航落实 PRD 账单首页的要求，对应原型首页右上角的搜索图标位置。[PRD §5.1](../prd.html#screens) [原型首页](../ui.html#home) |
| 表单使用系统输入 | `decimalPad` 带收起入口，系统日期选择器可改日期和时间至分钟。新建为支出、空金额、未选类别，以打开表单时的当前时间为默认值。切换收支清空类别选择。[PRD §4.1](../prd.html#functions) [PRD §5.2](../prd.html#screens) [原型表单](../ui.html#add) |
| 保留六屏的视觉结构 | 蓝色总览卡、带底色图标、红色支出、绿色收入、浮动新增按钮。列表、图表和 CSV 读取实际存储。采用系统状态栏、安全区、导航、轻量弹层与分享面板。[PRD §3](../prd.html#navigation) [PRD §9](../prd.html#design) [原型统计](../ui.html#stats) |
| 按 PRD 播种 11 个支出和 6 个收入类别 | 支出为餐饮、交通、购物、住房、生活缴费、娱乐、医疗、教育、旅行、礼物、其他。收入为工资、奖金、退款、礼金、利息、其他。图标与配色参考原型，编辑器目录覆盖实际播种图标和颜色。[PRD §4.3](../prd.html#functions) [原型分类](../ui.html#categories) |
| MVP 固定周一与单一账本货币 | 设置展示周一规则。默认 CNY，可选 CNY、USD、EUR，整库有账单时锁定，清空后可改。外观有跟随系统、浅色、深色三种。[PRD §5.4](../prd.html#screens) [PRD §7](../prd.html#statistics) [PRD §8](../prd.html#data) [原型设置](../ui.html#settings) |
| CSV 使用 PRD 的六列 | 日期、类型、金额、货币、类别、备注。第 6 节规定完整快照、精确文本与转义。[PRD §4.5](../prd.html#functions) [原型导出](../ui.html#settings) |

## 2. 工程边界与视图观察

`fenli.xcodeproj` 提供共享 `fenli` Scheme，使用 SwiftUI、SwiftData 和 Swift Charts，无第三方依赖。`ledgerCore` 是 App 直接链接的本地 Swift Package。Package 使用 Xcode 26.4 支持的 Swift tools 6.2，iOS 包下限为 26.0，供 App 兼容编译使用。macOS 包下限为 14.0，Core 采用该平台版本可用的 SwiftData API。iOS 文件保护代码以平台编译条件隔离。公共入口和具体文件分工见 [执行计划](executionPlan.md)。

| 路径 | 职责 |
| --- | --- |
| `fenli/app/` | `@main`、存储启动、三标签、共享主题和组件 |
| `fenli/ledger/` | 月查询、分组列表、详情、新增与编辑表单、可复用交易行 |
| `fenli/categories/` | 类别管理、编辑器、图标目录与色板 |
| `fenli/statistics/` | 周期状态、区间查询、统计图表、明细路由 |
| `fenli/settings/` | 类别入口、货币和外观、版本、临时 CSV 与系统分享 |
| `ledgerCore/Sources/LedgerCore/` | 可读模型、唯一写入口、金额与日历、查询与统计、CSV 编码 |
| `ledgerCore/Tests/LedgerCoreTests/` | macOS Host 测试和独立存储夹具 |

启动先构造本地 `ModelContainer` 并成功播种，再显示 `TabView`。账单、统计和设置各有独立 `NavigationStack`。数据库不可用时显示错误和重试，重试继续使用原有路径，保留已有数据。

**1.0 决定。** SwiftUI 根视图提供与 `LedgerStore` 同一实例的 `container.mainContext`。每个账单月、统计周期和明细查询子视图分别用对应 `FetchDescriptor` 初始化 `@Query`。同时观察完整类别集合（含归档）及单例设置。子视图在 `body` 中读取账单的金额、日期、类型、类别和备注，类别的名称、图标、颜色、顺序和归档状态，以及当前货币和外观，以这些属性生成值快照。

月份或周期变化只替换查询子视图当次的谓词。导航栈、周期锚点、类型选择与表单草稿保存在外层。若 iOS 回归发现同一成员集合内的属性更新漏刷，`LedgerStore` 在成功提交后发出观察信号，使用原描述符显式重取受影响查询并更新值快照。Host 验证存储与查询，iOS 验证界面第一次显示及前后变化。保存失败后由 iOS 用例断言页面维持提交前的状态。

## 3. 持久化与写入

| 模型 | V1 持久化字段 |
| --- | --- |
| `LedgerEntry` | 唯一 `id: UUID`、`typeRaw: String`、`amountMinorUnits: Int64`、`categoryId: UUID`、`occurredAt: Date`、`note: String?`、`createdAt: Date`、`updatedAt: Date` |
| `LedgerCategory` | 唯一 `id: UUID`、`typeRaw`、`name`、`iconTypeRaw`、`iconValue`、`colorHex`、`sortOrder: Int`、`isDefault: Bool`、`isArchived: Bool` |
| `LedgerSettings` | 固定主键、`currencyCode`、`appearanceRaw`。每周起始日由 `LedgerCalendar` 提供 |

使用 `VersionedSchema` 标识 V1，关闭 CloudKit。生产 SQLite 的明确 URL 为应用 Application Support 目录下的 `SaveMoney/Ledger.sqlite`，由 `makeContainer` 传给 SwiftData，另提供内存或指定独立文件 URL 的测试容器。iOS 创建目录时配置 `.completeUntilFirstUserAuthentication`。保护的对象包括实际 SQLite 文件及存在的 `Ledger.sqlite-wal`、`Ledger.sqlite-shm`。真机在创建、写入和重开后通过 `FileManager.attributesOfItem(atPath:)` 读取实际文件的 `.protectionKey`。若属性不符，给实际文件及后续创建路径配置同级保护，并用相同步骤复核。数据留在本地，CSV 由用户操作打开系统分享面板。[PRD §10.3](../prd.html#technical)

**提交边界。** 模型持久化属性对 App 公开为只读，供构造 `@Query` 和快照。修改入口集中在 `@MainActor` 的 `LedgerStore`，关闭 `mainContext.autosaveEnabled`。每次变更检查 `mainContext.hasChanges`，已有待保存改动即返回状态错误。检查通过后在一次同步、无挂起的调用内校验引用、修改并显式 `save()`。本轮失败则 `rollback()` 并返回可显示的 `LocalizedError`。测试在模型已改动、写盘之前注入同步保存失败，分别比对原主上下文和同一临时文件的新容器中的字段、成员和顺序。覆盖新增、编辑、删除、首次播种、类别顺序和设置保存。播种在一次保存中同时写入设置与默认类别，设置行是完成标记。重复启动、清空账单与归档类别均以已保存的设置为准。

**类别引用与排序。** 类别按 UUID 关联，允许同名，名称去首尾空白，创建后类型固定。新单和重新选类仅可选匹配类型的活动类别。编辑原历史账单时可保留同类型的原归档类别，详情、统计和 CSV 按 UUID 显示其当前名称、图标和颜色。删除确认后由 Store 重新检查整库引用，决定归档或实体删除，并返回实际结果。每个类型的活动 `sortOrder` 从 0 连续编号，新增和恢复均追加到同类型活动列表末尾，移除后重新编号。重排输入必须是当前类型活动 UUID 的完整排列，缺项、重复、跨类型或归档 UUID 均报错。弹层打开后有引用或列表发生变化时，使用提交时的实际数据判断。

**币种保护。** `EntryDraft` 保留用户看到并确认的 `expectedCurrency`。`saveEntry` 先比较单例货币再修改或插入。币种冲突携带当前货币，表单保留原金额、类别、时间和备注并显示当前币种，经用户明确确认后才更新 `expectedCurrency` 并按新币种重提。`updateCurrency` 在同一写调用内检查整库已保存账单数并保存。一笔成功的账单会锁定货币，最后一笔删除失败仍锁定，成功删除后可改币。货币只定义正整数最小单位的账本解释。[PRD §8.4](../prd.html#data)

| 跨任务公开入口 | 输入与结果 |
| --- | --- |
| `LedgerStore.makeContainer`、`bootstrap` | 创建生产、测试文件或内存容器。`bootstrap` 在同一主上下文读取单例设置或首次原子播种（T01 → T02） |
| `EntryDraft`、`saveEntry`、`deleteEntry` | 草稿包含可选原账单 `id`、`LedgerType`、原始金额文本、类别 UUID、日期、备注、`expectedCurrency`。保存使用输入 Locale 按 `Money` 校验，成功返回 `SavedEntry(id, occurredAt)`。编辑按原 UUID 重取，找不到即报错。删除按 UUID 执行（T02 → T04、T06） |
| `CategoryDraft`、`saveCategory`、`reorderCategories`、`removeCategory`、`restoreCategory` | 值草稿携带 `LedgerType`、`LedgerIconType` 等字段。保存返回类别 UUID，重排接受类型与完整活动 UUID 排列，移除返回归档或已删除结果（T02 → T05） |
| `updateCurrency`、`updateAppearance` | 在同一设置上提交 `LedgerCurrency`（CNY、USD、EUR）和 `LedgerAppearance`（`system`、`light`、`dark`），错误走同一回执（T02 → T07） |
| `exportSnapshot` | 在同一 Store 调用中读取已提交的账本货币、全部账单和完整类别映射，返回值快照（T07） |

`LedgerType` 使用 `expense`、`income`，`LedgerIconType` 使用 `symbol`、`emoji`。App 的表单快速校验复用同一个金额解析和类别资格规则，提交时以 Store 重验的结果为准。

## 4. 金额、日历与统计

### 精确金额

`Money` 先去除输入首尾空白，接受 Unicode 十进制数字（逐位规范化为 0–9）与可选的一个小数分隔符。分隔符允许当前 Locale 的小数符或 `.`，两种符号混用或重复均拒绝。至少有一个数字，小数部分最多两位。`.5` 解析为 50 最小单位，`1.` 解析为 100。裸分隔符、正负号、指数、分组符和内部空白均非法。`de_DE` 的 `1,25` 与 `1.25` 均为 125，`.` 在此规则中按小数符解释。用检查溢出的整数乘加和小数补位得到正 Int64，空、纯空白、零、超限输入返回错误。

输入回填用整数商和余数生成当前 Locale 的小数符与两位小数，无千分组。币种显示从 Int64 精确构造 `Decimal`，换算主要单位后以 `NSDecimalNumber` 传给 `NumberFormatter`，显示两位小数。账单收入加正号，支出加负号。三种币种均使用两位精度，CSV 使用整数商和余数输出 `.` 和两位小数。覆盖 `92233720368547758.07` 的精确回填、显示及导出，同整数部分 `.08` 溢出，`90071992547409.93` 末位分保留。

收入、支出按类型用 `Decimal` 最小单位累计，净额用收入减支出。类别占比以类别金额除以当前类型总额乘 100，平均日支出以支出除以周期自然日数。两项只在显示时进行十进制四舍五入，平均金额两位小数、百分比一位小数。零总额给空状态，保留零时间桶。仅图表绘制和图形命中进入 `Double` 域。

### 日历、区间与查询

**PRD §7.4 在 1.0 的解释。** 自然日和统计边界采用设备当前时区，在 Gregorian 日历下按设备 Locale 显示。固定 Gregorian 保证自然年 1–12 月、周一至周日和公历闰日与 PRD §7.1、§11 一致。`LedgerCalendar` 配置周一为首日、首周至少 4 天。选择器、分组标题、周期标题与查询都显式使用该日历及时区。存储为绝对 `Date`，未改日期的编辑保留原时刻，日期控件确认修改时直接使用控件返回的有效 `Date`。[PRD §7](../prd.html#statistics)

`LedgerPeriod` 支持日、周、月、年。月份和周期内部统一 `start <= date && date < end`。前后导航从周期起点按日历移动，周期粒度切换保留锚点，标题使用真实开始日和截止前最后一个自然日。首页默认本月，统计默认本月支出。导航状态区分跟随本期与锁定历史锚点。App 活跃时安排下一个本地日界的刷新，返回前台或收到系统时区变化通知时重新取设备时区并计算区间与后续日界。历史浏览保留选定的 Gregorian 年月日锚点，以当前时区计算父页范围。回到本月／本期重新跟随当前时间。

SwiftData 区间查询由 Core 返回 `FetchDescriptor<LedgerEntry>`，可直接初始化 App `@Query`。月、周期查询按 `occurredAt` 和 `createdAt` 降序，值层对相同时间键按 UUID 字符串升序收尾，确保排序稳定。账单按自然日归组，用该日全量收支生成小计，再对账单行应用全部、支出、收入筛选，隐藏无匹配的组。月汇总取月全量。`List` 或 `LazyVStack` 负责惰性渲染。

### 统计桶与深钻范围

| 周期 | 整数桶键及查询范围 |
| --- | --- |
| 日 | 0–23 时，共 24 桶。每桶范围是该自然日的绝对半开区间，再按本地小时过滤。DST 前拨跳过的小时保留零桶，回拨重复的钟面小时合并 |
| 周 | 周一到周日，共 7 桶。每桶使用自身自然日的半开区间 |
| 月 | 从 1 日到月底，含闰日。每桶使用自身自然日的半开区间 |
| 年 | 1–12 月，共 12 桶。每桶使用自身自然月的半开区间 |

`LedgerScope` 在点击时捕获绝对半开区间、收支类型、可选 `categoryId` 或本地小时键，以及建立范围时的 `LedgerCalendar`（含具体 `Calendar` 与时区）。类别明细使用整个选中周期的范围。SwiftData 描述符谓词捕获开始和结束 `Date`、类型原始值和适用的类别 UUID 标量，本地小时由聚合与明细共用的纯函数在取数后过滤。Core 提供月／周期描述符、明细描述符和内存明细过滤函数，并用同一文件夹具验证取数与聚合的 UUID 和金额一致。明细打开时范围、时区和标题固定，继续观察范围内的账单、类别和设置。返回统计父页时按设备当时的时区重算。

`LedgerTotals`、`LedgerDayGroup`、`StatisticsSnapshot` 从 `EntrySnapshot` 等值数据生成。统计预建类别 ID 映射及各桶，遍历交易一次生成全量三项总览、当前类型趋势、类别占比和金额排行。归档类别参与排行，按金额降序、同额按 UUID 稳定排序。类型切换改变趋势、类别分布和排行，全量收支净额及平均日支出仍按范围计算。Host 可注入时间、Locale 与时区，记录 10,000 条的纯聚合耗时。T08 补齐实际查询与界面测量。

### 图表命中

`BarMark` 从当前统计的整数桶键路由，小时、日期或月份键直接生成 `LedgerScope`。提供按同一桶键可点的列表，零高度桶可打开相应空明细。仅绘图区内有效柱位或等效列表项触发该桶导航。

`SectorMark` 和点击映射共用同一份有序绘制区段，每段对应类别 UUID。使用相同角度域与环形半径，绘制域每段采用 `[lower, upper)`，内部边界进入下一可见扇区，首尾接缝归一到 0 并命中首个可见扇区。仅实绘环带内的可见扇区接受点击，半径命中域为 `[innerRadius, outerRadius)`。转换导致边界重合的正金额类别从图形命中移除，仍有按 UUID 可点的排行项。排行和图例继续用精确金额与占比。覆盖依次为 `2^53` 与 `1` 最小单位的类别，按可见范围验扇区，按排行验全部类别。柱图与环图都有 VoiceOver 可操作入口，切换类型时同步更新数据和命中区段，清空上一类型的选择。

## 5. 页面、表单结果与导航

| 页面 | SwiftUI 入口及结果 |
| --- | --- |
| 账单首页 | `LedgerRootView` 是默认标签根。月份导航、月汇总、收支筛选、日期组、浮动 `+`。新库或当前月无账单给提示和新增入口，有账单但筛选无匹配时提示该筛选为空。行打开详情，滑动删除需确认 |
| 详情及新增／编辑 | `EntryDetailView` 与 `EntryEditorView` 由首页及统计明细复用。按 UUID 打开详情和加载编辑，金额自动聚焦，类别网格可滚动，日期使用同一 Gregorian 及时区的系统日期时间控件，备注可空。无有效类别提供空态和可注入的管理入口，打开管理页及返回时保留原草稿 |
| 统计与明细 | `StatisticsRootView` 提供日周月年、上一期／本期／下一期、收入支出净额、平均日支出、类型、图表和排行。按 `LedgerScope` 推入明细，复用账单详情、编辑和确认删除 |
| 设置 | `SettingsRootView` 使用原生分组列表。进入类别管理，选择货币和外观，显示周一规则与应用版本，导出 CSV |
| 类别管理 | 按支出／收入切换，默认支出，提供新增、编辑、各自拖动排序、归档或删除以及恢复入口 |
| 类别编辑 | 名称、可搜索的 SF Symbols 与 Emoji、命名色板、实时预览、保存和取消。目录以中文关键词与图标名称检索，复用图标渲染 |

保存按钮在金额或类别无效时禁用。表单进入提交中即禁用重复提交，成功后保持已保存状态直到关闭，向调用方仅回传一次 `SavedEntry`。失败恢复可编辑和重试状态，保留草稿。首页新增成功定位发生月份并重置为全部，编辑跨月也定位到发生月份。统计调用方保存后返回原明细并刷新，移出该 `LedgerScope` 的账单从明细消失。详情和滑动删除均以确认结果调用 Store，取消时维持现状。

采用系统动态字体与浅深色背景，控件可换行或变列，触控目标至少 44 pt。颜色、类型、已选类别和归档同时具有可访问文字或选中状态。VoiceOver 读出金额、日期并能操作等效图表入口。[PRD §9.3](../prd.html#design)

## 6. CSV 快照、编码与文件生命周期

`LedgerStore.exportSnapshot()` 在主线程同一次无挂起的读取中捕获单例货币、全库已提交账单和完整类别映射，包括归档项。后续编码只使用值快照，按 `occurredAt`、`createdAt` 降序和 UUID 升序输出，涵盖全部月份与两类记账。

CSV 为 UTF-8 带 BOM（`EF BB BF`），空库仍有表头。列顺序为日期、类型、金额、货币、类别、备注。日期使用 UTC RFC 3339，类型为中文“收入”或“支出”，金额以整数商和余数输出正值、`.` 和两位小数，货币取快照中的代码，空备注输出空字段。记录以 CRLF 结束。含逗号、双引号、回车或换行的字段用双引号包裹，内部双引号加倍，保留原字段的逗号、引号和换行。

类别和备注若首个非空白字符是 `=`、`+`、`-`、`@`，或第一个字符是制表、回车、换行，则先在原值前添加一个 ASCII 单引号（`0x27`），再执行 CSV 转义。断言原有前导空白保留。例 `  +1` 的解析值为 `'  +1`。表格软件复核大额时，将金额列按文本导入。

App 为每次导出在 `temporaryDirectory/SaveMoneyExports/<UUID>/` 写入 `SaveMoney.csv`，实际文件设置 `.completeUntilFirstUserAuthentication` 后才把 URL 交给 `UIActivityViewController`。分享完成、取消以及生成或分享失败时清理该次子目录，失败提示允许重试。冷启动清理应用自己的遗留导出目录，覆盖异常退出留下的文件。真机回执同时核对实际 CSV 属性以及各退出路径的清理结果。[PRD §4.5](../prd.html#functions) [PRD §10.3](../prd.html#technical)

## 7. 目标验证与发布门槛

| 验证 | 基线要求 |
| --- | --- |
| macOS Host | 实际运行 Package 测试。覆盖精确金额、存储并发边界的两种提交顺序、失败回滚和重开、排序、各自然周期、临时文件查询与聚合、10,000 条纯聚合和 CSV |
| iOS 27 SDK 目标编译 | 使用含 iOS 27 SDK 的 Xcode，设备平台构建成功，`-showBuildSettings` 确认实际 SDK 与 `IPHONEOS_DEPLOYMENT_TARGET=27.0` |
| iOS 27 模拟器运行 | 使用可用 iOS 27 模拟器的 UDID 单独构建模拟器 App，安装、启动并运行 iOS 功能和视图观察回归 |
| 签名真机复核 | 在 iOS 27 iPhone 上用签名 App 复核核心路径、离线、成功保存后强制终止、文件保护与性能，逐项记录环境和结果 |
| 26.x 本地兼容 | 26.4 SDK 可用命令行部署目标覆盖 26.0 作设备平台兼容编译，26.x 模拟器另构建和冒烟。项目设置保持 27.0 |

目标 SDK 编译、目标模拟器运行和签名真机复核分别出具结果。缺少对应工具链、运行时或签名真机时标为「环境未验证」，发布验收待完成。T08 逐项记录 PRD §11、快速记账 10 秒和可访问性结果。环境采集、可复跑命令与验收矩阵见 [执行计划](executionPlan.md)。

本次文档核对实测 Xcode 26.4（17E192）、Swift 6.3、设备和模拟器 SDK 26.4。`simctl list runtimes` 当时未列出运行时，`devicectl list devices` 未发现设备。Apple 官方 iOS 27 Simulator Runtime 已开始后台下载，安装与目的地可用性在 T01、T08 复查。工程与构建设置在 T01 建立后采集。

Apple 框架参考。[SwiftData](https://developer.apple.com/documentation/swiftdata) [Swift Charts](https://developer.apple.com/documentation/charts) [Protecting the user’s privacy](https://developer.apple.com/documentation/uikit/protecting-the-user-s-privacy)
