import SwiftUI

/// Sharp hairline-separated key-value grid (1 to 6 fields).
/// Adapts between 1, 2, and 3 columns based on field count, value length, and Dynamic Type size.
struct NotiCardFieldsGrid: View {
    let fields: [NotiCard.Field]
    let isFocal: Bool

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let rows = layoutRows()

        VStack(spacing: hairline) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: hairline) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, field in
                        cell(field)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(NotiColor.borderSubtle)
        .padding(hairline)
        .background(NotiColor.borderSubtle)
    }

    private func cell(_ field: NotiCard.Field) -> some View {
        let verticalPadding: CGFloat = isFocal ? 9 : 7
        let horizontalPadding: CGFloat = isFocal ? 10 : 9
        let valueTopMargin: CGFloat = isFocal ? 3 : 2

        return VStack(alignment: .leading, spacing: valueTopMargin) {
            Text(field.k)
                .font(NotiCardFont.fieldKey)
                .tracking(0.88)
                .textCase(.uppercase)
                .foregroundStyle(NotiColor.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(field.v)
                .font(isFocal ? NotiCardFont.focalFieldValue : NotiCardFont.fieldValue)
                .foregroundStyle(NotiColor.textPrimary)
                .lineSpacing(1.5)
                .lineLimit(2)
                .truncationMode(Self.shouldMiddleTruncate(field.v) ? .middle : .tail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, horizontalPadding)
        .background(NotiColor.bgElevated)
    }

    private func layoutRows() -> [[NotiCard.Field]] {
        let items = Array(fields.prefix(6))
        guard !items.isEmpty else { return [] }

        if dynamicTypeSize.isAccessibilitySize || items.count == 1 {
            return items.map { [$0] }
        }

        let columns = columnCount(for: items)
        var result: [[NotiCard.Field]] = []
        var index = 0
        while index < items.count {
            let end = min(index + columns, items.count)
            result.append(Array(items[index..<end]))
            index = end
        }
        return result
    }

    private func columnCount(for items: [NotiCard.Field]) -> Int {
        if items.count == 3 || items.count == 6 {
            let allCompact = items.allSatisfy { field in
                field.k.count <= 9 && field.v.count <= 11 && !field.v.contains("-")
            }
            if allCompact {
                return 3
            }
        }
        return 2
    }

    /// Uses middle truncation for paths, identifiers, emails, and long unbroken tokens.
    static func shouldMiddleTruncate(_ value: String) -> Bool {
        if value.contains("/") || value.contains("\\") || value.contains("@") || value.contains("_") {
            return true
        }
        if value.contains(":") && !value.contains(" ") && value.count > 8 {
            return true
        }
        // Long unbroken token (e.g. UUID, hash, commit SHA, container ID).
        if !value.contains(" ") && value.count >= 16 {
            return true
        }
        return false
    }
}
