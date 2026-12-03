/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 启动 fenli 主场景。
*/
import SwiftUI
import LedgerCore

@main
struct fenliApp: App {
    var body: some Scene {
        WindowGroup {
            LedgerStartupView()
        }
    }
}
