/*
Author: wilbur
Version: 1.1
Date: 2026-12-17
Description: 定义账单、统计和设置三个标签页，并按设置应用外观。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 三标签壳：账单、统计、设置。
///
/// 每个 Tab 只使用其内部根视图提供的单一 NavigationStack，
/// 避免壳层与根视图重复嵌套。外观由单例设置驱动，设置页切换后立即生效。
struct AppTabs: View {
    /// 共享的账本存储，供子视图通过 Environment 或参数使用。
    let store: LedgerStore

    /// 单例设置（外观）。
    @Query private var settings: [LedgerSettings]

    init(store: LedgerStore) {
        self.store = store
        _settings = Query(FetchDescriptor<LedgerSettings>())
    }

    var body: some View {
        TabView {
            LedgerRootView(store: store)
                .tabItem {
                    Label("账单", systemImage: "list.bullet.rectangle")
                }

            StatisticsRootView(store: store)
                .tabItem {
                    Label("统计", systemImage: "chart.bar")
                }

            SettingsRootView(store: store)
                .tabItem {
                    Label("设置", systemImage: "gear")
                }
        }
        .tint(AppTheme.accent)
        .preferredColorScheme(colorScheme(for: settings.first?.appearance ?? .system))
    }

    private func colorScheme(for appearance: LedgerAppearance) -> ColorScheme? {
        switch appearance {
        case .light: .light
        case .dark: .dark
        default: nil
        }
    }
}
