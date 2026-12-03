/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 在类别选择、账单和统计中展示类别图标与名称。
*/
import SwiftUI
import LedgerCore

struct CategoryIcon: View {
    let icon: String
    let iconType: LedgerIconType
    let colorHex: String
    let size: CGFloat

    init(icon: String, iconType: LedgerIconType, colorHex: String, size: CGFloat = 40) {
        self.icon = icon
        self.iconType = iconType
        self.colorHex = colorHex
        self.size = size
    }

    init(category: LedgerCategory?, size: CGFloat = 40) {
        self.init(icon: category?.iconValue ?? "questionmark",
                  iconType: category?.iconType ?? .symbol,
                  colorHex: category?.colorHex ?? "EDF0F5",
                  size: size)
    }

    var body: some View {
        Group {
            switch iconType {
            case .symbol:
                Image(systemName: icon)
                    .font(.system(size: size * 0.46, weight: .medium))
                    .foregroundStyle(Color(hex: "243C70"))
            case .emoji:
                Text(icon)
                    .font(.system(size: size * 0.49))
            case .asset:
                Image(icon)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.78, height: size * 0.78)
            }
        }
        .frame(width: size, height: size)
        .background(Color(hex: CategoryPalette.displayHex(for: colorHex)), in: Circle())
        .accessibilityHidden(true)
    }
}

struct CategoryBadge: View {
    let category: LedgerCategory

    var body: some View {
        VStack(spacing: 5) {
            CategoryIcon(category: category)
            Text(category.name)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
    }
}
