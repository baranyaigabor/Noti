import NotiCore
import SwiftUI

/// Sharp, flat snooze preset picker used for both Global Snooze and per-channel swipe Snooze.
struct SnoozePickerSheet: View {
    let title: String
    let subtitle: String?
    let currentUntil: Date?
    let identifierPrefix: String
    let onSelect: (SnoozePreset) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                NotiHairlineDivider()

                TimelineView(.periodic(from: .now, by: 15)) { context in
                    let isActive = SnoozeCalculator.isActive(currentUntil, now: context.date)

                    VStack(alignment: .leading, spacing: 0) {
                        if isActive, let currentUntil {
                            HStack(spacing: NotiMetrics.spacingSM) {
                                NotiStatusBadge(
                                    SnoozeCalculator.untilText(currentUntil, timeZone: .current),
                                    accent: NotiColor.statusYellow,
                                    showsDot: true
                                )
                                Text(SnoozeCalculator.remainingText(currentUntil, now: context.date))
                                    .notiBadgeTextStyle()
                                    .foregroundStyle(NotiColor.statusYellow)
                            }
                            .padding(.horizontal, NotiMetrics.screenHorizontalPadding)
                            .padding(.vertical, NotiMetrics.spacingMD)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))

                            NotiHairlineDivider()
                        }

                        ForEach(SnoozePreset.allCases) { preset in
                            presetRow(preset, isOffSelected: preset == .off && !isActive)
                            if preset != SnoozePreset.allCases.last {
                                NotiHairlineDivider()
                            }
                        }
                    }
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isActive)
                }
            }
        }
        .notiSheetChrome()
        .presentationDetents([.height(360), .medium])
    }

    private var header: some View {
        HStack(alignment: .center, spacing: NotiMetrics.spacingSM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .notiTitleStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.notiMono)
                        .foregroundStyle(NotiColor.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .notiMinHitTarget()
            }
            .buttonStyle(.notiPress())
            .accessibilityLabel(L10n.string("action.close"))
        }
        .padding(.leading, NotiMetrics.screenHorizontalPadding)
        .padding(.trailing, NotiMetrics.spacingXS)
        .padding(.vertical, NotiMetrics.spacingSM)
    }

    private func presetRow(_ preset: SnoozePreset, isOffSelected: Bool) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return Button {
            onSelect(preset)
            dismiss()
        } label: {
            HStack(spacing: NotiMetrics.spacingMD) {
                if preset == .off {
                    NotiStatusDot(
                        color: isOffSelected ? NotiColor.textPrimary : NotiColor.borderActive,
                        size: 6
                    )
                } else {
                    NotiStatusDot(color: NotiColor.statusYellow, size: 6)
                }

                Text(L10n.string(preset.titleKey))
                    .notiButtonLabelStyle()
                    .foregroundStyle(
                        preset == .off
                            ? (isOffSelected ? NotiColor.textPrimary : NotiColor.textSecondary)
                            : NotiColor.textPrimary
                    )

                Spacer(minLength: NotiMetrics.spacingSM)

                if isOffSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(NotiColor.textPrimary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, NotiMetrics.screenHorizontalPadding)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(
                Rectangle()
                    .fill(isOffSelected ? NotiColor.bgSurfaceActive : NotiColor.bgElevated)
            )
            .overlay(alignment: .leading) {
                if isOffSelected {
                    Rectangle()
                        .fill(NotiColor.textPrimary)
                        .frame(width: max(2, hairline * 2))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier("\(identifierPrefix).\(preset.rawValue)")
        .accessibilityAddTraits(isOffSelected ? .isSelected : [])
    }
}

#Preview("Global Snooze Sheet") {
    Color.black
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            SnoozePickerSheet(
                title: L10n.string("snooze.globalTitle"),
                subtitle: nil,
                currentUntil: Date().addingTimeInterval(45 * 60),
                identifierPrefix: "globalSnooze",
                onSelect: { _ in }
            )
        }
}
