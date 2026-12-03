/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 启动本地账本并向 SwiftUI 查询提供同一存储容器。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 启动视图：先构造并播种本地存储，成功后挂载三标签壳。
///
/// 启动失败时显示错误与重试按钮，重试继续使用原有路径，保留已有数据。
struct LedgerStartupView: View {
    @State private var store: LedgerStore?
    @State private var error: Error?

    var body: some View {
        if let store {
            AppTabs(store: store)
                .modelContainer(store.container)
                .preferredColorScheme(colorScheme(for: store.settings?.appearance))
        } else if let error {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            startupErrorView(message: message)
        } else {
            ProgressView("加载中…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { await launch() }
        }
    }

    private func colorScheme(for appearance: LedgerAppearance?) -> ColorScheme? {
        switch appearance {
        case .light: .light
        case .dark: .dark
        default: nil
        }
    }

    private func launch() async {
        // 冷启动清理：删除应用自己的遗留导出目录（覆盖异常退出后的文件）。
        CSVExport.cleanupOnLaunch()
        do {
            let newStore = try makeStore()
            try newStore.bootstrap()
            store = newStore
        } catch {
            self.error = error
        }
    }

    private func makeStore() throws -> LedgerStore {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["FENLI_UI_TEST_STORE"].flatMap(UUID.init(uuidString:)) {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("fenliUiTests", isDirectory: true)
                .appendingPathComponent(id.uuidString, isDirectory: true)
                .appendingPathComponent("Ledger.sqlite")
            return try LedgerStore.makeFileContainer(url: url)
        }
        #endif
        return try LedgerStore.makeProduction()
    }

    @ViewBuilder
    private func startupErrorView(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("启动失败")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") {
                error = nil
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
