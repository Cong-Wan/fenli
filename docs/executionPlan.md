# fenli MVP 执行计划

版本 1.1 · 实施基线与验证约定

当前开发与验证遵循 [项目指令](../AGENTS.md) 中的真机 SDK 和测试要求。

## 交付顺序与公共约定

从项目根目录运行。按 T01～T08 顺序交接写入，每个任务使用前序已交付的入口和公共接口。原实施配置为 `magpie/101/qwen3.8-pi`，thinking 为 `off`。需求、视觉和技术契约见 [PRD](../prd.html)、[UI 原型](../ui.html) 和 [技术方案](technicalDesign.md)。

| 任务 | 依赖 | 需求映射 | 阶段产物 |
| --- | --- | --- | --- |
| T01 工程与入口 | 1.0 文档基线 | PRD §3、§9、§10 | 工程、共享 Scheme、App 链接的 Swift Package、三标签壳 |
| T02 存储与规则 | T01 | TR-01～07、CA-01～08、PRD §8、§10.3 | V1 模型、公开读写接口、原子播种、回滚、安全文件路径和 Host 回归 |
| T03 日历与统计数据 | T02 | PRD §4.4、§7、§11 | 周期与导航状态、描述符、聚合、明细过滤及查询一致性测试 |
| T04 账单流程 | T03 | TR-01～07、PRD §4.4、§5.1～5.2 | 月列表、详情、表单、删除确认和类别管理回调 |
| T05 类别管理 | T04 | CA-01～08、PRD §5.5～5.6 | 类别列表、编辑、排序、归档与恢复，接通两个管理入口 |
| T06 统计与深钻 | T05 | PRD §5.3、§7 | 四周期图表、收支总览、图表命中与动态账单明细 |
| T07 设置与导出 | T06 | PRD §4.5、§5.4、§9、§10.3 | 货币、外观、完整 CSV 和受保护的系统分享文件 |
| T08 整体验收 | T07 | PRD §11、§2.1、§9.3、§10.3 | 全量回归、三项发布门槛证据、性能与设备验收回执 |

项目不引入第三方包。Swift 源文件用小驼峰，类型遵循 Swift 命名习惯，用户界面使用简体中文。各阶段回执记录修改路径、接口签名及调用方、实际环境、执行命令、结果和剩余项。Host 测试使用内存或独立临时文件。阶段内修复功能边界缺陷并重测。缺少设备或运行时时逐项记录「环境未验证」并交给 T08 复核。发布状态以 T08 的实际证据判定。

### 共用环境采集与命令

从工作目录用当次选中的 Xcode 运行。T01 创建工程及共享 Scheme 后和 T08 验收前，各记录以下命令的输出，选择可用 SDK、运行时和目的地。后台下载的 Apple 官方 iOS 27 Simulator Runtime 在 `simctl` 列出且 Scheme 有可用目的地后再安排运行。可用性按实际 Xcode 与运行时组合确认。

```sh
xcodebuild -version
xcodebuild -showsdks
xcrun --sdk iphoneos --show-sdk-version
xcrun simctl list runtimes
xcodebuild -showdestinations -project fenli.xcodeproj -scheme fenli
```

**Host 测试与 26.x 设备平台兼容编译。** App 工程的部署目标保持 27.0，26.0 仅是选用本机 Xcode 26.4 时的单次覆盖。

```sh
swift test --package-path ledgerCore
xcodebuild -project fenli.xcodeproj -scheme fenli -sdk iphoneos \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO \
  IPHONEOS_DEPLOYMENT_TARGET=26.0 build
```

**iOS 27 SDK 目标编译。** 选择包含 iOS 27 SDK 的 Xcode。记录 App target 的 `SDK_NAME` 或 `SDK_VERSION`、`PLATFORM_NAME` 与 `IPHONEOS_DEPLOYMENT_TARGET`，确认实际使用 iOS 27 系列 SDK、`iphoneos` 平台和 27.0 部署目标。

```sh
xcodebuild -project fenli.xcodeproj -scheme fenli -sdk iphoneos \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project fenli.xcodeproj -scheme fenli -sdk iphoneos \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -showBuildSettings
```

**iOS 27 模拟器构建、安装和启动。** 用 `xcrun simctl list devices available` 和 `-showdestinations` 选定 iOS 27 的 iPhone UDID，填入变量。记录安装启动、运行时版本和设备型号。

```sh
fenliSimUdid='<iOS 27 模拟器 UDID>'
fenliSimBuild=$(mktemp -d "${TMPDIR:-/tmp}/fenli-sim27.XXXXXX") &&
xcrun simctl bootstatus "$fenliSimUdid" -b &&
xcodebuild -project fenli.xcodeproj -scheme fenli -configuration Debug \
  -destination "platform=iOS Simulator,id=$fenliSimUdid" \
  -derivedDataPath "$fenliSimBuild" CODE_SIGNING_ALLOWED=NO build &&
xcrun simctl install "$fenliSimUdid" \
  "$fenliSimBuild/Build/Products/Debug-iphonesimulator/fenli.app" &&
xcrun simctl launch "$fenliSimUdid" com.wilbur.fenli
```

**26.x 模拟器兼容冒烟。** 支持的 26.x 运行时可临时使用以下命令。选择该运行时的独立 UDID 和构建目录，结果记入兼容回执。

```sh
fenliCompatUdid='<iOS 26.x 模拟器 UDID>'
fenliCompatBuild=$(mktemp -d "${TMPDIR:-/tmp}/fenli-sim26.XXXXXX") &&
xcrun simctl bootstatus "$fenliCompatUdid" -b &&
xcodebuild -project fenli.xcodeproj -scheme fenli -configuration Debug \
  -destination "platform=iOS Simulator,id=$fenliCompatUdid" \
  -derivedDataPath "$fenliCompatBuild" CODE_SIGNING_ALLOWED=NO \
  IPHONEOS_DEPLOYMENT_TARGET=26.0 build &&
xcrun simctl install "$fenliCompatUdid" \
  "$fenliCompatBuild/Build/Products/Debug-iphonesimulator/fenli.app" &&
xcrun simctl launch "$fenliCompatUdid" com.wilbur.fenli
```

## T01 工程和 App 外壳

- **入口与文件。** 建立 `fenli.xcodeproj`、共享 `fenli` Scheme 与 `fenli/app/fenliApp.swift`。生成 Info.plist，产品名 `fenli`，中文显示名，版本 1.0，部署目标 27.0，iPhone target，本地调试 Bundle ID `com.wilbur.fenli`。按原型配置 AppIcon，加入相应 target。
- **接口。** `fenli/app/appTabs.swift` 在三个独立 `NavigationStack` 中挂载 `fenli/ledger/ledgerRootView.swift` 的 `LedgerRootView`、`fenli/statistics/statisticsRootView.swift` 的 `StatisticsRootView`、`fenli/settings/settingsRootView.swift` 的 `SettingsRootView`。`appTheme.swift`、`summaryCard.swift`、`categoryBadge.swift` 提供共享主题、卡片和类别视觉入口。`ledgerCore/Package.swift` 采用 Swift tools 6.2、iOS 26.0、macOS 14.0。`ledgerCore/Sources/LedgerCore/` 定义最小公开符号，App 引用该符号验证链接。iOS 专用文件保护实现在适用条件编译中供 T02 使用。
- **验证。** 运行环境采集、`xcodebuild -list -project fenli.xcodeproj`、共用 Host 测试和 26.x 设备平台兼容编译。`ledgerCore/Tests/LedgerCoreTests/packageSmokeTests.swift` 至少有一个实际运行并断言该公开符号的测试。在目标环境可用时复跑目标编译和可用模拟器的启动。
- **交接。** 提供选中工具链、SDK、运行时与目的地输出，工程和共享 Scheme、三个根视图接入点，以及 Host 测试（含运行数）与设备平台兼容编译的两份实际结果。目标环境初查结果留给 T08 复跑。

## T02 SwiftData、金额与写入接口

- **入口与文件。** 在 `ledgerCore/Sources/LedgerCore/` 实现 `ledgerModels.swift`（三模型、V1、值枚举）、`ledgerStore.swift`（草稿、结果、错误、容器及唯一写入口）、`defaultCategories.swift` 与 `money.swift`。生产明确使用 Application Support 下的 `SaveMoney/Ledger.sqlite`，提供内存或独立文件 URL 用于回归。iOS 容器配置落实技术方案的实际数据文件保护。由 `fenli/app/fenliApp.swift` 挂载同目录的 `ledgerStartupView.swift`，接入启动、重试和播种。根视图与 Store 共用 `container.mainContext` 并关闭自动保存，通过单例设置接入 `preferredColorScheme`。
- **接口。** App 的 `@Query` 使用公开的 SwiftData 模型及只读属性。`LedgerStore` 提供跨模块可调用的 `makeContainer`、`bootstrap`、`saveEntry`、`deleteEntry`、`saveCategory`、`reorderCategories`、`removeCategory`、`restoreCategory`、`updateCurrency`、`updateAppearance`。保存从干净上下文开始，同步校验、修改并保存。`EntryDraft.expectedCurrency` 与单例不符时在修改前返回携带当前币种的错误。更新币种在同一次提交中检查整库账单数。`saveEntry` 返回 `SavedEntry(id, occurredAt)`，缺少原编辑 UUID 时返回错误。`removeCategory` 以整库引用返回归档或实际删除。重排校验当前类型完整活动 UUID 集合，恢复追加末尾并连续重编号。
- **金额验证。** `moneyTests.swift` 覆盖空和纯空白、`0`／`0.00`、第三位小数、分隔符混用或重复、裸分隔符、分组、符号、Unicode 十进制数字、`.5` 与 `1.`。`de_DE` 的 `1,25`、`1.25` 均为 125。验证 `92233720368547758.07` 的精确回填及货币显示，同整数部分 `.08` 溢出，`90071992547409.93` 保留末位。
- **存储验证。** `ledgerStoreTests.swift` 用独立临时文件验证 11/6 默认类别和原子播种，重开后核对账单 UUID、类别、顺序、设置。覆盖错类、历史归档关联保留、新单或重选归档拒绝、未引用删除、归档后重排、恢复与重开、重复／缺项／跨类型／归档 UUID，以及确认打开后活动集合或引用变化。验证草稿和币种改动的两种提交顺序。若先成功保存，则改币被拒绝，即使账单发生于其他月份。若先改币，则旧草稿被拒绝，明确确认重提才成功。最后一笔删除失败仍锁定，成功删除可改币，重开核对币种。
- **失败验证与交接。** 在模型已改变、写盘前注入保存错误。对账单新增、修改、删除、播种、类别顺序以及货币和外观设置写入，断言主上下文和同一文件新容器的字段、成员与顺序均为提交前状态，主上下文没有遗留改动。播种失败后设置标记与默认类别都为空，重试只播种一次。校验失败、原编辑 UUID 已消失及保存失败均验证错误回执。通过 Host 和 iOS 编译，交付公开接口、错误、受保护的存储路径和播种图标／色板清单供 T03～T07 使用。

## T03 日历、分组、聚合与查询

- **入口与文件。** 在 Core 的 `ledgerCalendar.swift` 提供 Gregorian `LedgerCalendar`、`LedgerPeriod`、半开区间与导航状态。在 `ledgerQueries.swift` 提供 `LedgerScope`、月／周期及明细的 `FetchDescriptor<LedgerEntry>` 与同源纯过滤。在 `ledgerStatistics.swift` 提供 `EntrySnapshot`、`CategorySnapshot`、`LedgerTotals`、`LedgerDayGroup`、`StatisticsSnapshot` 与整数桶键。沿用 Core 金额与排序规则。
- **接口。** App 可用描述符直接初始化 `@Query`。`LedgerScope` 带绝对区间、`LedgerType`、可选类别 UUID 或本地小时，以及创建时的 Gregorian 日历与时区。SwiftData 谓词捕获日期、类型原始值和适用的 UUID 标量。聚合与明细共用取数后的本地小时函数。导航区分跟随本期和锁定历史锚点，按日历前后移动，切换粒度保留锚点，环境变化按技术方案重算。提供在设备本地午夜触发更新所需的下一个日界。
- **周期夹具。** 在纽约时区使用临时 SwiftData 文件存入四笔账单，记录 `saveEntry` 返回的 UUID 供查询与纯聚合比对。

  | 本地时刻 | 类型 | 金额 |
  | --- | --- | --- |
  | 2024-02-29 12:00 | 支出 | 1.25 |
  | 2024-02-29 12:00 | 收入 | 3.00 |
  | 2024-03-01 00:00 | 支出 | 2.75 |
  | 2025-01-01 00:00 | 支出 | 5.00 |

  闰日与 2024 年 2 月的收入、支出、净额依次是 `3.00 / 1.25 / 1.75`，含闰日的周与 2024 年依次是 `3.00 / 4.00 / −1.00`。断言 2 月的 29 桶、平均支出以 29 天作分母，3 月与 2025 年起点各只归到新周期。同一存储比对查询结果、纯聚合、类型筛选、日期组全量小计与深钻结果。周和月逐日、年逐月核对桶的明细 UUID 集、类型与金额，周期结束整点排除。
- **边界与精度验证。** `ledgerCalendarTests.swift` 和 `ledgerStatisticsTests.swift` 覆盖非 Gregorian 系统偏好、跨年周、午夜跨期、切换时区后跨日交易及零桶。纽约 2025-03-09 的自然日长 23 小时且仍有 24 桶，02 桶为 0。纽约 2025-11-02 的 `05:30Z`、`06:30Z` 两笔进入同一 01 桶和同一明细。两笔 Int64 上限支出加 `0.01` 收入时支出 `184467440737095516.14`、净额 `−184467440737095516.13`。覆盖平均支出 `0.005` 显示为 `0.01`，类别占比 `0.25%` 显示为 `0.3%`，聚合值保留精度。
- **交接。** 在 Host 记录 10,000 条纯聚合夹具、耗时和环境，执行 Host 和 iOS 编译。交给 T04 和 T06 可直接使用的查询构造方式、固定 `LedgerScope` 的明细过滤、桶键、周期导航及四周期／DST 夹具。

## T04 账单首页、详情与表单

- **入口与文件。** 在 `fenli/ledger/` 接管 `ledgerRootView.swift`，实现 `ledgerMonthQueryView.swift`、`entryRow.swift`、`entryDetailView.swift`、`entryEditorView.swift`。根视图持有月份、类型筛选和导航，显示上月、下月和回到本月，默认跟随本月。按 T03 的导航状态处理前后台、当地午夜和时区变化。月查询子视图使用 T03 描述符、完整类别及单例设置，随观察输入生成行、日组全量小计和月收支汇总。无账单与无匹配筛选各有提示，`+` 可从首页打开表单。
- **接口。** 按 UUID 打开详情、编辑及删除确认。`EntryEditorView` 以值草稿提交，提供 `onSaved(SavedEntry)` 和可注入的 `onManageCategories(LedgerType)`，交付无活动类别空态和回调挂载点。T05 提供实际类别管理页面。首页保存回调按发生时刻定位月份，新增时筛选重置为全部。T06 复用表单、行与详情，负责自身保存返回行为。
- **交互。** 系统 `decimalPad`、关闭键盘、默认当前时间、日期时间可改、备注可空、取消及删除确认。编辑回填全部字段。支出切收入清空选择，仅显示收入活动类别，按 UUID 区分同名类别。日期控件使用共享 Gregorian、设备时区及 Locale，未改日期保留原 `Date`。提交中锁定保存，成功回传一次并保持禁用直至关闭，失败可重试并保留草稿，币种冲突启动明确确认流程。
- **验证与交接。** 通过 Host、iOS 编译及可用 iOS 运行时测试。断言快速双击只新增一笔且只回传一次，注入失败后查询及 UI 仍是提交前的行集、表单保留草稿，重试只新增一笔。核对确认与取消删除、同日改金额立即更新小计、同月换日与跨月编辑的旧组／新组及月份定位。非 Gregorian 系统偏好下选择器和标题符合共享日历，回拨日第二次 `01:30` 的旧单未改日期仍为 `2025-11-02T06:30:00Z`。交付 T05 的管理回调、T06 的详情和表单参数及结果、iOS 实测及环境缺项。

## T05 类别管理与编辑

- **入口与文件。** 在 `fenli/categories/` 实现 `categoryManagementView.swift`、`categoryEditorView.swift`、`categoryIconCatalog.swift`、`categoryPalette.swift`。在 `ledgerRootView.swift` 给 T04 的 `onManageCategories` 注入管理入口，在 `settingsRootView.swift` 接入同一 `CategoryManagementView`。从表单按草稿类型打开并回到原草稿。T06 复用该入口，T07 在既有设置根继续接入其余设置项。
- **接口。** 以 Core 类别 UUID、值草稿、活动类别顺序和实际删除／归档结果驱动 UI。拖动按类型提交完整顺序，集合变动导致提交拒绝时刷新视图并显示错误。撤回确认保留旧数据。渲染复用 T01 类别组件，含选中、活动和归档状态，供 T06 复用。
- **验证。** 双目录用中文关键词和图标名搜索，覆盖 T02 播种的每个 SF Symbol 或 Emoji 及配色，编辑回填和色板实时预览。用 CA-01～08 与 11/6 预设核对新增、改名、图标和颜色、按类型独立拖动、引用归档与未引用删除、恢复末尾、重开及历史详情。验证弹层期间活动集合或引用改变，回执与提交时的实际结果一致。验证从空类别表单进入管理、建类并返回仍保留类型、金额、日期和备注。通过 Host、iOS 编译及可用 iOS 操作。
- **交接。** 移交类别入口及参数、实际删除结果接法、共享样式、统计和 CSV 可复用的归档类别数据、运行证据及环境缺项。

## T06 统计页、图表与明细

- **入口与文件。** 在 `fenli/statistics/` 接管 `statisticsRootView.swift`，补 `statisticsQueryView.swift`、`statisticsCharts.swift`、`scopedEntriesView.swift`。根持有四个周期、日期导航、类型选择与导航栈。查询子视图使用 T03 区间描述符并读取完整类别、单例设置的相关字段。全量收入、支出、净额与平均日支出始终可见，类型切换更新趋势、环图和排行。前后台、当地午夜和时区变化按跟随本期／历史锚点规则刷新。
- **接口。** 柱图从整数桶键生成 `LedgerScope`，零桶通过同键可点列表进入。环图与命中共用绘制区段和相同角度域，按半开边界、首尾接缝、内外半径及图外规则路由可见扇区。每个类别在排行中均有按 UUID 的入口。提供 VoiceOver 等效路径。明细按固定范围及时区查询，使用 T03 的小时纯过滤与固定标题，继续观察账单、类别、设置。复用 T04 详情、表单、确认删除及 T05 类别管理入口，保存后回到原明细并刷新，账单移出范围时消失。返回父统计页时按设备当前时区重算。
- **图表验证。** 用 T03 四周期和纽约 DST 夹具核对轴、所有零桶、类别占比和排行。按小时、日、月及类别对照实际明细 UUID、类型和金额。验 `2^53` 与 `1` 最小单位的类别、边界点、首尾接缝、内孔、图外、零桶、归档及类型切换后的路由，且每个类别能从排行和 VoiceOver 进入。深钻中切换时区，编辑与删除后核对原范围与标题，返回父统计页时按新时区核对范围。
- **iOS 观察验证与交接。** 在 iOS 上断言新增后首次切统计立即有值，同日改金额后日小计和统计更新，编辑跨月后旧查询移除且新查询出现，归档或改名后账单和图例更新，在明细删除后父页总额及首页同步，失败时 UI 保持提交前状态。需要时使用技术方案规定的提交后刷新信号。通过 Host 与 iOS 编译，交付深钻规则、实际 iOS 记录和环境缺项给 T08。

## T07 设置和 CSV

- **入口与文件。** 扩充 `fenli/settings/settingsRootView.swift`，复用 T05 类别入口，接入 T02 的单例设置和根外观。`fenli/settings/csvExport.swift` 负责保护临时文件、系统分享及清理，`fenli/app/ledgerStartupView.swift` 调用冷启动清理。Core 在 `ledgerStore.swift` 增加 `exportSnapshot`，`ledgerCSV.swift` 定义值快照和纯编码。
- **接口。** 同一 Store 调用捕获已提交货币、所有账单和完整类别。按六列编码的真实文件 URL 交给 `UIActivityViewController`。采用应用临时目录下的独立导出子目录，实际 CSV 设 `.completeUntilFirstUserAuthentication`，完成、取消、失败及异常退出后的下次启动均清理应用自己的临时导出文件。写盘或分享错误可重试。
- **验证。** `ledgerCSVTests.swift` 解析 BOM 与 CRLF 的 CSV，覆盖跨月、收支两类、归档类别、货币、真实行数和列顺序、倒序、空库表头、中文、空备注、逗号、双引号、嵌入 CR/LF。分别用 `=`、`+`、`-`、`@`、带前导空白的公式和以制表／回车／换行起始的文本验证前置字节 `0x27` 及解析字段。验证 `92233720368547758.07`、`90071992547409.93` 的金额列逐字精确，表格软件复核时按文本导入金额列。
- **交接。** 通过 Host、iOS 编译和可用 iOS 设置／分享操作。实测空账本三币种、新增后锁定说明、周一规则、三种外观、版本，以及分享保存、取消和失败的文件生命周期。交付整库 CSV 解析夹具、输出路径及清理测试办法供 T08 真机复跑。

## T08 装配、发布门槛与整体验收

- **入口与文件。** 从共享 `fenli` Scheme 和三个已接通的标签根运行。修复验收发现的缺陷时修改对应 T01～T07 的文件，保留公开接口契约并记录重测。新增回归以未覆盖的缺陷为限。iOS 自动化如使用 XCUITest，流程用例位于 `fenliUiTests/`，用既有入口和账单 UUID 等稳定标识核对结果。10,000 条端到端夹具通过 `ledgerCore/Tests/LedgerCoreTests/acceptanceFixtureTests.swift` 调用 `makeFileContainer`、`bootstrap` 与 `saveEntry` 写独立文件存储，重开后由正常查询读取。
- **发布硬门槛。** 复跑 Host 与公共环境采集，留存已运行的 26.x 设备平台兼容回执与 26.x 模拟器兼容回执。单独确认 **iOS 27 SDK 目标编译**及 `-showBuildSettings` 实际部署目标 27.0，**iOS 27 模拟器运行**的单独构建、安装启动和功能回归，以及 **iOS 27 签名 iPhone 复核**的签名构建、安装启动、核心功能和设备专属用例。目标三项分别记录命令、SDK、系统、构建配置、签名或目的地与结果。缺工具链、运行时或设备／签名时对应项为「环境未验证」，实际执行出现不符则为「失败」。三项通过且必验项均有通过证据后才能完成发布验收。
- **持久化、离线与保护。** 常规重启后核对已有账单 UUID、金额、类别、设置与汇总。另做异常退出用例，在保存成功的新增行可见后立即强制终止进程，再冷启动比对同一 UUID、金额、类别和汇总。真机开启飞行模式并关闭 Wi-Fi 后冷启动，分别完成新增、编辑、删除、类别管理、统计、经系统分享保存到“在我的 iPhone 上”并解析 CSV。三种场景独立记结果。签名真机在创建、写入、重开后，从 App 沙盒读取实际 `Ledger.sqlite` 及存在的 `-wal`、`-shm` 的 `.protectionKey`，记录文件存在性与实值。属性不符时设置 `.completeUntilFirstUserAuthentication`，修正实际文件及创建路径后复跑。实际 CSV 暂存文件也核对保护，分别记录完成、取消、失败及强制退出后冷启动的清理证据。
- **体验。** 对照原型的六屏及 PRD 的详情、删除确认和统计明细。验证小屏安全区、键盘、动态字体布局、VoiceOver 路径和不少于 44 pt 的操作目标。验证三种外观。可访问性、性能及仅在真机可验证的条目分别记实际环境。
- **10,000 条可复跑夹具。** 使用 `America/New_York`，固定两类各一个活动类别，每对记录为支出 `1.00`、收入 `2.00`。生成 4,000 对分布在 2024 年 6 月（从 1 日起按 `k % 30` 轮转到自然日，当地中午），另 1,000 对从 2022 年 7 月起的 20 个自然月（按 `k % 20` 轮转到月首当地中午）。各组从 `k = 0` 按索引递增写入。持久化至独立文件后关闭并重开，核对整库 10,000 行、收入 `10000.00`、支出 `5000.00`、净额 `5000.00`。核对 6 月区间 8,000 行、30 个日期组和 30 个日期桶、收入 `8000.00`、支出 `4000.00`、净额 `4000.00`。抽查跨期区间与柱／类别明细行数和金额。回执提供实际生成、重开、查询和启动的复跑方式。
- **Release 测量。** 从 `fenli` Scheme 用 `-configuration Release` 或对应 Xcode 构建配置打开已重开的同一存储，固定设备、系统、时区和数据分布。从点账单、统计或设置标签计时至第一组正确账单、可交互图表或可用设置项显示。切换周期计至目标区间可交互图表，点桶或类别计至明细首行或对应空态显示。对密集月份的首页和明细重复滚动，用 Instruments 或录屏时间线记录卡顿次数及持续时间。每项至少重复三次，报告动作、各次耗时和与 1 秒目标是否相符。常规快速记账自点 `+` 到新增行可见，包括输金额、选类及保存，以同样方法对照 10 秒目标。设备和配置分列，保留 T03 纯聚合结果作为补充。报告列表和图表流畅性的实测结果。
- **最终回执。** 除发布硬门槛外，下面每行都记录 PRD 行、测试环境、夹具、步骤、实际结果／证据以及「通过」「失败」或「环境未验证」。失败项修正后保留重测证据。缺环境的常规重启、异常退出、离线、实时刷新、文件保护、性能及辅助功能均逐项记录。补录 TR-01～07、CA-01～08、设置及体验标准的实测记录，余项注明阻塞的具体 SDK、运行时、签名或设备。

### PRD §11 验收矩阵

原文行号对应 [PRD §11](../prd.html#acceptance)。表中阶段提供验证入口与夹具，T08 执行并逐项出具结果。

| PRD 行 | 验收项 | 阶段与可观察断言 |
| --- | --- | --- |
| 772 | 新增支出 | T02/T04。默认支出，选活动类别后保存，出现负向金额和新行 |
| 773 | 新增收入 | T02/T04。切至收入、选收入类别并保存，出现正向金额、账单和更新的收入汇总 |
| 774 | 修改与删除账单 | T04。回填并更改金额、类别、日期、备注，重开核对，验证取消及确认删除 |
| 775 | 自定义名称、图标与颜色 | T05。创建后改名，分别选择 SF Symbols、Emoji 和颜色，核对搜索、预览、历史及重开 |
| 776 | 归档并保留历史 | T02/T05/T06/T07。新单隐藏归档类，旧单可保留归档关联，账单、统计和 CSV 保留类别 |
| 777 | 按日期正确分组 | T03/T04。跨当地午夜与同一时刻记录验证分组、倒序、稳定排序和两类全量日小计 |
| 778 | 收支独立筛选 | T04。全部、支出、收入的行和日期组准确，日组小计和月汇总均取完整收支 |
| 779 | 日周月年统计正确 | T03/T06。共用四周期夹具断言收入、支出、净额、平均日支出、各轴时间桶和类别排行 |
| 780 | 柱图与类别环图正确 | T06。核对四种横轴、零桶、金额、占比和排行，切换类型后图和排行同步，覆盖极端权重 |
| 781 | 图表定位对应账单 | T03/T06。按小时、日、月和类别核对明细 UUID 集、类型与金额，覆盖 DST、类型切换、归档和 VoiceOver |
| 782 | 重启后保留数据 | T02/T08。独立文件关闭重开、App 正常冷启动均核对账单、类别及单例设置 |
| 783 | 导出完整 CSV | T07/T08。系统分享保存后解析，比对跨月整库记录数、六列、中文、货币、归档类别、精确金额和备注转义 |
| 789 | 空金额禁止保存 | T02/T04。空和纯空白禁用按钮，直接提交也被拒绝 |
| 790 | 零金额禁止保存 | T02/T04。`0`、`0.00` 均被拒绝，查询无新增行 |
| 791 | 支出切收入展示收入类别 | T04。先选支出类再切换，清空选择，只显示收入活动类，核对同名类别的 UUID |
| 792 | 已引用类别归档后历史正常 | T05/T06/T07。对同一历史关联核对详情、编辑、统计、CSV |
| 793 | 跨月正确归入月份 | T03/T04。月末最后一分钟和下月起点各归一月，旧区间排除结束值 |
| 794 | 跨年正确归入年份 | T03/T06。12 月末和 1 月起点各归对应年和月，同组校验跨年自然周 |
| 795 | 闰日正确统计 | T03/T06。闰日录入和汇总正确，2 月 29 桶，平均日支出按 29 天 |
| 796 | 无账单的空状态 | T03/T04/T06。新库、筛选无匹配、有数据周期切到零周期，核对提示、可用新增入口和零桶 |
| 797 | 删除后统计同步扣除 | T06/T08。确认删除后逐项核对明细、类别、时间桶、净额和账单首页 |
| 798 | 改日期后重新分组 | T04/T06/T08。同月跨日和跨月分别核对旧组移除、新组加入、目标月份与统计 |
| 799 | 大量账单列表和图表流畅 | T03/T08。10,000 条持久化，Release 环境实测列表和图表响应、滚动卡顿与流畅性 |
| 804 | 常规切换 1 秒内 | T08。按指定动作起止测标签、周期和明细，逐项对照 1 秒目标 |
| 805 | 新增即更新列表与统计 | T04/T06/T08。核对成功保存后首次显示的数据和失败后的 UI |
| 806 | 至少 10,000 条正常查询与统计 | T03/T08。独立文件重开，核对范围、桶和分组数量、金额、实际列表与图表 |
| 807 | 离线可用 MVP 核心功能 | T08。真机离线冷启动，逐项完成账单、类别、统计和本机 CSV 保存 |
| 808 | 异常退出仍保留已保存数据 | T08。新增行可见即强制终止，冷启动核对同一 UUID、金额、类别及汇总 |
