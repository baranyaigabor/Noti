import SwiftUI

/// Metric progress bar with clamped value fill, clamped threshold tick, and collision-free scale labels.
struct NotiCardBarView: View {
    let bar: NotiCard.Bar
    let level: AlertLevel

    @Environment(\.displayScale) private var displayScale

    private var range: Double {
        max(bar.max - bar.min, .leastNonzeroMagnitude)
    }

    private var valueRatio: CGFloat {
        let clamped = min(max(bar.value, bar.min), bar.max)
        return CGFloat((clamped - bar.min) / range)
    }

    private var limitRatio: CGFloat? {
        guard let limit = bar.limit, limit.isFinite else { return nil }
        let clamped = min(max(limit, bar.min), bar.max)
        return CGFloat((clamped - bar.min) / range)
    }

    private var minText: String {
        NotiCardNumberFormat.format(bar.min, unit: bar.unit)
    }

    private var maxText: String {
        NotiCardNumberFormat.format(bar.max, unit: bar.unit)
    }

    private var limitText: String? {
        guard let limit = bar.limit, limit.isFinite else { return nil }
        return NotiCardNumberFormat.format(limit, unit: bar.unit)
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(alignment: .leading, spacing: 6) {
            // Track with fill and optional threshold tick extending 4 pt above and below.
            GeometryReader { geo in
                let width = max(geo.size.width, 0)
                let fillWidth = max(0, min(width, width * valueRatio))

                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(NotiColor.bgElevated)
                        .frame(height: 8)

                    if fillWidth > 0 {
                        Rectangle()
                            .fill(NotiColor.level(level))
                            .frame(width: fillWidth, height: 8)
                    }

                    Rectangle()
                        .strokeBorder(NotiColor.borderSubtle, lineWidth: hairline)
                        .frame(height: 8)

                    if let ratio = limitRatio {
                        let tickWidth: CGFloat = 2
                        let tickX = min(max(width * ratio - tickWidth / 2, 0), max(width - tickWidth, 0))
                        Rectangle()
                            .fill(NotiColor.textPrimary)
                            .frame(width: tickWidth, height: 16)
                            .offset(x: tickX)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: 16)

            // Scale labels: min on left, max on right, limit positioned near tick without colliding.
            NotiBarScaleLayout(limitRatio: limitRatio) {
                Text(minText)
                    .font(NotiCardFont.barScale)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)

                Text(maxText)
                    .font(NotiCardFont.barScale)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)

                if let limitText {
                    Text(limitText)
                        .font(NotiCardFont.barScale)
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(1)
                }
            }
        }
    }
}

/// Places `min` on the leading edge, `max` on the trailing edge, and optional `limit` near `limitRatio`
/// while guaranteeing a minimum gap so `limit` never collides with `min` or `max`.
/// If all three cannot fit on one row (e.g. Accessibility Dynamic Type), `limit` wraps cleanly onto a second row.
struct NotiBarScaleLayout: Layout {
    let limitRatio: CGFloat?
    let minGap: CGFloat = 10
    let rowSpacing: CGFloat = 2

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let width = proposal.width ?? 300
        guard subviews.count >= 2 else { return .zero }

        let minSize = subviews[0].sizeThatFits(.unspecified)
        let maxSize = subviews[1].sizeThatFits(.unspecified)
        let firstRowHeight = max(minSize.height, maxSize.height)

        guard subviews.count >= 3 else {
            return CGSize(width: width, height: firstRowHeight)
        }

        let limitSize = subviews[2].sizeThatFits(.unspecified)
        let fitsOneRow = (minSize.width + minGap + limitSize.width + minGap + maxSize.width) <= width
        if fitsOneRow {
            return CGSize(width: width, height: max(firstRowHeight, limitSize.height))
        } else {
            return CGSize(width: width, height: firstRowHeight + rowSpacing + limitSize.height)
        }
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count >= 2 else { return }

        let minSize = subviews[0].sizeThatFits(.unspecified)
        let maxSize = subviews[1].sizeThatFits(.unspecified)
        let firstRowHeight = max(minSize.height, maxSize.height)

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(minSize)
        )

        subviews[1].place(
            at: CGPoint(x: max(bounds.minX, bounds.maxX - maxSize.width), y: bounds.minY),
            proposal: ProposedViewSize(maxSize)
        )

        guard subviews.count >= 3 else { return }
        let limitSize = subviews[2].sizeThatFits(.unspecified)
        let ratio = limitRatio ?? 0.5
        let idealCenterX = bounds.minX + bounds.width * ratio
        let idealX = idealCenterX - limitSize.width / 2

        let lowerBound = bounds.minX + minSize.width + minGap
        let upperBound = bounds.maxX - maxSize.width - minGap - limitSize.width

        if lowerBound <= upperBound {
            let clampedX = min(max(idealX, lowerBound), upperBound)
            subviews[2].place(
                at: CGPoint(x: clampedX, y: bounds.minY),
                proposal: ProposedViewSize(limitSize)
            )
        } else {
            let clampedX = min(
                max(idealX, bounds.minX),
                max(bounds.minX, bounds.maxX - limitSize.width)
            )
            subviews[2].place(
                at: CGPoint(x: clampedX, y: bounds.minY + firstRowHeight + rowSpacing),
                proposal: ProposedViewSize(limitSize)
            )
        }
    }
}

enum NotiCardNumberFormat {
    static func format(_ value: Double, unit: String?) -> String {
        let number: String
        if value.isFinite {
            if value.rounded() == value && abs(value) < 1_000_000_000 {
                number = String(Int(value))
            } else {
                number = String(format: "%.1f", value)
            }
        } else {
            number = "0"
        }

        guard let unit = unit?.trimmingCharacters(in: .whitespacesAndNewlines), !unit.isEmpty else {
            return number
        }
        return "\(number)\(unit)"
    }
}
