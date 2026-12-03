/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 定义类别编辑器使用的预设色板。
*/
import SwiftUI

/// 类别编辑器的预设底色与旧底色映射。
enum CategoryPalette {
    /// 全部预设色（顺序即 UI 展示顺序）。
    static let swatches: [String] = [
        "FFF0E6", // 暖米
        "EAF1FF", // 浅蓝
        "FFF3DD", // 浅黄
        "E9F4EC", // 浅绿
        "F0EAFF", // 浅紫
        "DFE9FF", // 雾蓝
        "E4F5F5", // 浅青
        "DCEBFF", // 冰蓝
        "EDF0F5", // 浅灰
        "DFF4ED", // 薄荷
    ]

    /// 名称映射（搜索与 VoiceOver 用）。
    static let names: [String: String] = [
        "FFF0E6": "暖米",
        "EAF1FF": "浅蓝",
        "FFF3DD": "浅黄",
        "E9F4EC": "浅绿",
        "F0EAFF": "浅紫",
        "DFE9FF": "雾蓝",
        "E4F5F5": "浅青",
        "DCEBFF": "冰蓝",
        "EDF0F5": "浅灰",
        "DFF4ED": "薄荷",
    ]

    static func displayHex(for hex: String) -> String {
        switch hex.uppercased() {
        case "FCEAFA": "DFE9FF"
        case "FFE7EB": "DCEBFF"
        default: hex
        }
    }
}
