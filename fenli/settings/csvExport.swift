/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 写入受保护的 CSV 文件，打开系统分享面板并清理暂存文件。
*/
import Foundation
import UIKit
import LedgerCore

/// CSV 导出文件管理器：
///
/// - 每次导出在 `temporaryDirectory/SaveMoneyExports/<UUID>/` 写入 `SaveMoney.csv`，
///   实际文件设 `.completeUntilFirstUserAuthentication` 后才把 URL 交给
///   `UIActivityViewController`。
/// - 分享完成、取消以及生成或分享失败时清理该次子目录。
/// - 冷启动清理应用自己的遗留导出目录（覆盖异常退出留下的文件）。
enum CSVExport {
    private enum ShareError: LocalizedError {
        case unavailable

        var errorDescription: String? { "暂时无法打开分享面板，请重试。" }
    }
    /// 导出子目录名称。
    static let subdirectoryName = "SaveMoneyExports"
    /// 导出文件名。
    static let fileName = "SaveMoney.csv"

    // MARK: 文件写入

    /// 将 CSV 字节写入受保护的临时文件，返回文件 URL。
    ///
    /// 目录和文件均设 `.completeUntilFirstUserAuthentication`。
    @MainActor
    static func writeCSV(bytes: [UInt8]) throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
        let exportDir = tempDir
            .appendingPathComponent(subdirectoryName, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        // 创建目录并设保护。
        try FileManager.default.createDirectory(
            at: exportDir,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )

        let fileURL = exportDir.appendingPathComponent(fileName)
        do {
            try Data(bytes).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return fileURL
        } catch {
            cleanup(fileURL: fileURL)
            throw error
        }
    }

    // MARK: 清理

    /// 清理单次导出的子目录。
    static func cleanup(fileURL: URL) {
        // 删除文件所在子目录（即 <UUID>/ 目录）。
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: dir)
    }

    /// 冷启动清理：删除 `temporaryDirectory/SaveMoneyExports/` 下所有子目录。
    ///
    /// 覆盖完成、取消、失败及异常退出后遗留的导出文件。
    @MainActor
    static func cleanupOnLaunch() {
        let tempDir = FileManager.default.temporaryDirectory
        let exportDir = tempDir.appendingPathComponent(subdirectoryName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: exportDir.path) else { return }
        // 逐个删除子目录（而非整个 exportDir，避免误删其他应用文件）。
        if let contents = try? FileManager.default.contentsOfDirectory(
            at: exportDir,
            includingPropertiesForKeys: nil
        ) {
            for item in contents {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }

    // MARK: 系统分享

    /// 呈现系统分享面板（UIActivityViewController）。
    ///
    /// 完成或取消时清理该次导出。
    @MainActor
    static func presentSharePanel(fileURL: URL) throws {
        let activity = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        activity.excludedActivityTypes = [.print]

        // 查找当前 key window 的根视图控制器。
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
            let root = window.rootViewController
        else {
            cleanup(fileURL: fileURL)
            throw ShareError.unavailable
        }

        activity.completionWithItemsHandler = { _, _, _, _ in
            CSVExport.cleanup(fileURL: fileURL)
        }
        root.present(activity, animated: true)
    }
}
