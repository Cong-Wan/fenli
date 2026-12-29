/*
Author: wilbur
Version: 1.2
Date: 2026-12-29
Description: 定义账单、含自定义图片的类别、应用设置和 SwiftData V1 模式。
*/
import Foundation
import SwiftData

/// 账单记录类型。
public enum LedgerType: String, CaseIterable, Codable, Sendable {
    case expense
    case income

    /// 中文显示名称。
    public var displayName: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        }
    }
}

/// 类别图标类型。
public enum LedgerIconType: String, CaseIterable, Codable, Sendable {
    case symbol
    case emoji
    case asset
    case customImage
}

/// 账本货币（MVP 固定三种，均两位精度）。
public enum LedgerCurrency: String, CaseIterable, Codable, Sendable {
    case cny = "CNY"
    case usd = "USD"
    case eur = "EUR"

    /// 货币符号，用于金额显示。
    public var symbol: String {
        switch self {
        case .cny: "¥"
        case .usd: "$"
        case .eur: "€"
        }
    }
}

/// 应用外观。
public enum LedgerAppearance: String, CaseIterable, Codable, Sendable {
    case system
    case light
    case dark

    /// 中文显示名称。
    public var displayName: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

/// 账单记录（V1 持久化字段）。
@Model
public final class LedgerEntry {
    @Attribute(.unique) public var id: UUID
    public var typeRaw: String
    public var amountMinorUnits: Int64
    public var categoryId: UUID
    public var occurredAt: Date
    public var note: String?
    public var createdAt: Date
    public var updatedAt: Date

    /// 账单类型（只读，从原始值解码）。
    public var type: LedgerType { LedgerType(rawValue: typeRaw) ?? .expense }

    public init(id: UUID = UUID(),
                type: LedgerType,
                amountMinorUnits: Int64,
                categoryId: UUID,
                occurredAt: Date,
                note: String?,
                createdAt: Date = Date(),
                updatedAt: Date) {
        self.id = id
        self.typeRaw = type.rawValue
        self.amountMinorUnits = amountMinorUnits
        self.categoryId = categoryId
        self.occurredAt = occurredAt
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// 类别（V1 持久化字段）。
@Model
public final class LedgerCategory {
    @Attribute(.unique) public var id: UUID
    public var typeRaw: String
    public var name: String
    public var iconTypeRaw: String
    public var iconValue: String
    public var colorHex: String
    public var sortOrder: Int
    public var isDefault: Bool
    public var isArchived: Bool

    /// 类别所属类型（只读，从原始值解码）。
    public var type: LedgerType { LedgerType(rawValue: typeRaw) ?? .expense }

    /// 图标类型（只读，从原始值解码）。
    public var iconType: LedgerIconType { LedgerIconType(rawValue: iconTypeRaw) ?? .emoji }

    public init(id: UUID = UUID(),
                type: LedgerType,
                name: String,
                iconType: LedgerIconType,
                iconValue: String,
                colorHex: String,
                sortOrder: Int,
                isDefault: Bool,
                isArchived: Bool = false) {
        self.id = id
        self.typeRaw = type.rawValue
        self.name = name
        self.iconTypeRaw = iconType.rawValue
        self.iconValue = iconValue
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isDefault = isDefault
        self.isArchived = isArchived
    }
}

/// 应用设置单例（固定主键，V1 持久化字段）。
@Model
public final class LedgerSettings {
    @Attribute(.unique) public var id: String
    public var currencyCode: String
    public var appearanceRaw: String
    /// 旧账本通过默认值进入一次类别补齐，补齐后的版本随账本一起保存。
    var categoryPresetVersion: Int = 0

    /// 账本货币（只读，从原始值解码）。
    public var currency: LedgerCurrency { LedgerCurrency(rawValue: currencyCode) ?? .cny }

    /// 外观（只读，从原始值解码）。
    public var appearance: LedgerAppearance { LedgerAppearance(rawValue: appearanceRaw) ?? .system }

    public init(id: String = LedgerSettings.fixedID,
                currency: LedgerCurrency = .cny,
                appearance: LedgerAppearance = .system) {
        self.id = id
        self.currencyCode = currency.rawValue
        self.appearanceRaw = appearance.rawValue
    }

    /// 固定主键，保证单例。
    public static let fixedID = "saveMoneyLedgerSettings"
}

/// V1 持久化模式，供 `ModelContainer(for:)` 与 `ModelConfiguration` 使用。
public enum LedgerSchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { .init(1, 1, 0) }
    public static var models: [any PersistentModel.Type] {
        [LedgerEntry.self, LedgerCategory.self, LedgerSettings.self]
    }
}

public let ledgerSchema = Schema(versionedSchema: LedgerSchemaV1.self)
