/*
Author: wilbur
Version: 1.2
Date: 2026-12-03
Description: 提供类别管理、货币和外观设置及 CSV 系统分享。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 设置标签根视图。
///
/// - 类别管理（T05）：推入 `CategoryManagementView`，按支出/收入切换、增改、
///   拖动排序、归档/删除与恢复。
/// - 货币（T07）：CNY/USD/EUR 三选一，有账单后锁定并显示说明。
/// - 外观（T07）：跟随系统、浅色、深色。
/// - CSV 导出（T07）：整库导出为六列 CSV，系统分享面板保存或发送。
struct SettingsRootView: View {
    let store: LedgerStore
    /// 货币锁定提示。
    @State private var currencyLockMessage: String?
    /// 外观更新提示。
    @State private var appearanceMessage: String?
    /// CSV 导出错误提示。
    @State private var csvErrorMessage: String?

    /// 单例设置（货币与外观）。
    @Query private var settings: [LedgerSettings]
    /// 任意一笔已保存账单，用于货币锁定。
    @Query private var existingEntries: [LedgerEntry]

    init(store: LedgerStore) {
        self.store = store
        _settings = Query(FetchDescriptor<LedgerSettings>())
        var descriptor = FetchDescriptor<LedgerEntry>()
        descriptor.fetchLimit = 1
        _existingEntries = Query(descriptor)
    }

    // MARK: 派生

    private var currentSettings: LedgerSettings? { settings.first }
    private var currency: LedgerCurrency { currentSettings?.currency ?? .cny }
    private var appearance: LedgerAppearance { currentSettings?.appearance ?? .system }
    private var hasEntries: Bool { !existingEntries.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        CategoryManagementView(store: store)
                            .toolbarVisibility(.visible, for: .navigationBar)
                    } label: {
                        Label("类别管理", systemImage: "square.grid.2x2")
                    }
                    .accessibilityHint("进入类别管理，按支出/收入切换、新增、编辑、排序、归档与恢复")

                    currencyRow
                    Picker("外观", selection: appearanceBinding) {
                        ForEach(LedgerAppearance.allCases, id: \.self) { appearance in
                            Text(appearance.displayName).tag(appearance)
                        }
                    }
                    .pickerStyle(.menu)

                    Button {
                        performCSVExport()
                    } label: {
                        Label("导出 CSV", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityHint("将全部账单导出为 CSV 文件，通过系统分享面板保存或发送")
                }
                Section {
                    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                    LabeledContent("版本", value: version)
                    LabeledContent("起始日", value: "周一")
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 8, for: .scrollContent)
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        // 货币锁定提示。
        .alert("货币已锁定", isPresented: Binding(
            get: { currencyLockMessage != nil },
            set: { if !$0 { currencyLockMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(currencyLockMessage ?? "")
        }
        .alert("外观设置失败", isPresented: Binding(
            get: { appearanceMessage != nil },
            set: { if !$0 { appearanceMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(appearanceMessage ?? "")
        }
        .alert("导出失败", isPresented: Binding(
            get: { csvErrorMessage != nil },
            set: { if !$0 { csvErrorMessage = nil } }
        )) {
            Button("重试") {
                csvErrorMessage = nil
                performCSVExport()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(csvErrorMessage ?? "")
        }
    }

    // MARK: 货币

    @ViewBuilder
    private var currencyRow: some View {
        if hasEntries {
            LabeledContent {
                Text(currency.rawValue)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("货币")
                    Text("已有账单，不能修改币种。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            Picker("货币", selection: currencyBinding) {
                ForEach(LedgerCurrency.allCases, id: \.self) { currency in
                    Text(currency.rawValue).tag(currency)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var currencyBinding: Binding<LedgerCurrency> {
        Binding(
            get: { currency },
            set: { newCurrency in
                do {
                    try store.updateCurrency(newCurrency)
                } catch {
                    currencyLockMessage = error.localizedDescription
                }
            }
        )
    }

    // MARK: 外观

    private var appearanceBinding: Binding<LedgerAppearance> {
        Binding(
            get: { appearance },
            set: { newAppearance in
                do {
                    try store.updateAppearance(newAppearance)
                } catch {
                    appearanceMessage = error.localizedDescription
                }
            }
        )
    }

    // MARK: CSV 导出

    /// 执行 CSV 导出：生成快照 → 写受保护文件 → 系统分享。
    private func performCSVExport() {
        do {
            let snapshot = try store.exportSnapshot()
            let bytes = LedgerCSV.export(snapshot)
            let fileURL = try CSVExport.writeCSV(bytes: bytes)
            try CSVExport.presentSharePanel(fileURL: fileURL)
        } catch {
            csvErrorMessage = error.localizedDescription
        }
    }
}
