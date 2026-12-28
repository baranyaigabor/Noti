import SwiftUI

/// Top header row of a `.notification` card: Noti mark, uppercase source name, and level-coloured badge.
struct NotiCardHeader: View {
    let source: String
    let badge: String?
    let level: AlertLevel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var trimmedBadge: String? {
        guard let raw = badge?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    sourceLabel
                    if let trimmedBadge {
                        NotiStatusBadge(trimmedBadge, level: level, showsDot: true)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    sourceLabel
                    Spacer(minLength: 8)
                    if let trimmedBadge {
                        NotiStatusBadge(trimmedBadge, level: level, showsDot: true)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            NotiHairlineDivider()
                .padding(.top, 10)
        }
    }

    private var sourceLabel: some View {
        HStack(spacing: 7) {
            NotiLogoView(color: NotiColor.textPrimary)
                .frame(width: 13, height: 12)

            if !source.isEmpty {
                Text(source)
                    .font(NotiCardFont.source)
                    .tracking(0.96)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(minWidth: 0, alignment: .leading)
    }
}
