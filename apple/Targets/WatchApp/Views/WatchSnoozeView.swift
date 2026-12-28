import NotiCore
import SwiftUI

/// watchOS Global Snooze picker with sharp 15M / 1H / 8H / OFF chips on pure OLED black.
struct WatchSnoozeView: View {
    var onBack: () -> Void = {}

    @Environment(AppModel.self) private var appModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let presets: [SnoozePreset] = [.m15, .h1, .h8, .off]

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        ScrollView {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let isActive = SnoozeCalculator.isActive(appModel.globalSnoozeUntil, now: context.date)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(NotiColor.textPrimary)
                                .frame(width: 28, height: 28)
                                .background(Rectangle().fill(NotiColor.bgElevated))
                                .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.notiPress())
                        .accessibilityLabel(L10n.string("action.back"))

                        Text(L10n.string("snooze.globalTitle"))
                            .font(.custom(NotiFonts.chakraPetchSemiBold, size: 13))
                            .tracking(NotiTracking.title)
                            .foregroundStyle(NotiColor.textPrimary)
                            .lineLimit(1)
                    }

                    if isActive, let until = appModel.globalSnoozeUntil {
                        HStack(spacing: 6) {
                            NotiStatusBadge(
                                SnoozeCalculator.untilText(until, timeZone: .current),
                                accent: NotiColor.statusYellow,
                                showsDot: true
                            )
                            Text(SnoozeCalculator.remainingText(until, now: context.date))
                                .font(.custom(NotiFonts.jetBrainsMonoMedium, size: 10).monospacedDigit())
                                .foregroundStyle(NotiColor.statusYellow)
                        }
                        .transition(.opacity)
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                        spacing: 6
                    ) {
                        ForEach(Self.presets) { preset in
                            let isSelected = preset == .off && !isActive
                            let accent = preset == .off ? NotiColor.textPrimary : NotiColor.statusYellow

                            Button {
                                Task {
                                    await appModel.setGlobalSnooze(preset)
                                }
                                onBack()
                            } label: {
                                Text(L10n.string(preset.titleKey))
                                    .notiBadgeTextStyle()
                                    .foregroundStyle(isSelected ? accent : NotiColor.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(
                                        Rectangle().fill(
                                            isSelected
                                                ? accent.opacity(NotiMetrics.badgeBackgroundOpacity)
                                                : NotiColor.bgElevated
                                        )
                                    )
                                    .overlay(
                                        Rectangle().strokeBorder(
                                            isSelected ? accent : NotiColor.borderSubtle,
                                            lineWidth: hairline
                                        )
                                    )
                                    .contentShape(Rectangle())
                                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSelected)
                            }
                            .buttonStyle(.notiPress())
                            .accessibilityIdentifier("globalSnooze.\(preset.rawValue)")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isActive)
                .padding(.horizontal, 6)
                .padding(.bottom, 12)
            }
        }
        .background(NotiColor.bgPrimary.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}

#if DEBUG
#Preview("Watch — Global Snooze") {
    WatchSnoozeView()
        .environment(AppModel.preview(empty: false))
}
#endif
