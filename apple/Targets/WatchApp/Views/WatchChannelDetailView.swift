import NotiCore
import SwiftUI

/// watchOS channel detail: status + name, 15M/1H/8H/OFF snooze chips, 10 latest events, and delete with confirmation.
struct WatchChannelDetailView: View {
    let hookToken: String

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var events: [LocalEvent] = []
    @State private var selectedPreset: SnoozePreset?
    @State private var showDeleteAlert = false
    @State private var isDeleting = false

    private static let watchSnoozePresets: [SnoozePreset] = [.m15, .h1, .h8, .off]

    private var channel: LocalChannel? {
        appModel.channels.first { $0.hookToken == hookToken }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let channel {
                    titleHeader(channel)
                    snoozeGrid(channel)
                    eventsSection
                    deleteButton
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 16)
        }
        .background(NotiColor.bgPrimary.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task(id: appModel.revision) {
            events = await appModel.events(for: hookToken)
            if !SnoozeCalculator.isActive(channel?.snoozedUntil, now: Date()) {
                selectedPreset = nil
            }
        }
        .alert(L10n.string("watch.delete.confirmTitle"), isPresented: $showDeleteAlert) {
            Button(L10n.string("action.cancel"), role: .cancel) {}
            Button(L10n.string("action.delete"), role: .destructive) {
                performDelete()
            }
        } message: {
            Text(L10n.string("watch.delete.confirmBody"))
        }
    }

    private func titleHeader(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return HStack(spacing: 6) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Rectangle().fill(NotiColor.bgElevated))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("detail.back")
            .accessibilityLabel(L10n.string("action.back"))

            NotiStatusDot(status: channel.lastLevel, size: 7)
                .accessibilityLabel(NotiStatusAccessibility.label(for: channel.lastLevel))
            Text(channel.name)
                .font(.custom(NotiFonts.chakraPetchSemiBold, size: 15))
                .foregroundStyle(NotiColor.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func snoozeGrid(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return TimelineView(.periodic(from: .now, by: 30)) { context in
            let isSnoozed = channel.isSnoozed(at: context.date)
            let isUnknownActivePreset = isSnoozed && selectedPreset == nil

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(L10n.string("action.snooze"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)

                    if isSnoozed, let until = channel.snoozedUntil {
                        Text(SnoozeCalculator.remainingText(until, now: context.date))
                            .font(.custom(NotiFonts.jetBrainsMonoMedium, size: 10).monospacedDigit())
                            .foregroundStyle(NotiColor.statusYellow)
                            .transition(.opacity)
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSnoozed)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)],
                    spacing: 4
                ) {
                    ForEach(Self.watchSnoozePresets) { preset in
                        let isSelected: Bool = {
                            if preset == .off { return !isSnoozed }
                            return isSnoozed && selectedPreset == preset
                        }()
                        let accent = preset == .off ? NotiColor.textPrimary : NotiColor.statusYellow

                        Button {
                            selectedPreset = preset == .off ? nil : preset
                            Task {
                                await appModel.setSnooze(preset, for: channel.hookToken)
                            }
                        } label: {
                            Text(L10n.string(preset.titleKey))
                                .notiBadgeTextStyle()
                                .foregroundStyle(isSelected ? accent : NotiColor.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 34)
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
                        .accessibilityIdentifier("detail.snooze.\(preset.rawValue)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(isUnknownActivePreset ? 4 : 0)
                .background(
                    Rectangle().fill(
                        isUnknownActivePreset
                            ? NotiColor.statusYellow.opacity(NotiMetrics.badgeBackgroundOpacity)
                            : Color.clear
                    )
                )
                .overlay(
                    Rectangle().strokeBorder(
                        isUnknownActivePreset ? NotiColor.statusYellow : Color.clear,
                        lineWidth: hairline
                    )
                )
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isUnknownActivePreset)
            }
        }
    }

    private var eventsSection: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.string("detail.eventsSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            if events.isEmpty {
                Text(L10n.string("watch.events.empty"))
                    .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                    .foregroundStyle(NotiColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Rectangle().fill(NotiColor.bgElevated))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
                    .transition(.opacity)
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    LazyVStack(spacing: 6) {
                        ForEach(Array(events.prefix(10).enumerated()), id: \.element.id) { index, event in
                            eventCard(event, index: index, now: context.date, hairline: hairline)
                                .transition(.opacity)
                        }
                    }
                    .animation(
                        NotiMotion.state(reduceMotion: reduceMotion),
                        value: events.prefix(10).map(\.id)
                    )
                }
                .transition(.opacity)
            }
        }
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: events.isEmpty)
    }

    private func eventCard(_ event: LocalEvent, index: Int, now: Date, hairline: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                NotiStatusDot(level: event.level, size: 6)
                Text(event.title)
                    .font(.custom(NotiFonts.chakraPetchMedium, size: 13))
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !event.body.isEmpty {
                Text(event.body)
                    .font(.custom(NotiFonts.chakraPetchRegular, size: 11))
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(NotiRelativeTimeFormatter.string(from: event.receivedAt, now: now))
                .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 10).monospacedDigit())
                .foregroundStyle(NotiColor.textMuted)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.event.\(index)")
    }

    private var deleteButton: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return Button {
            showDeleteAlert = true
        } label: {
            Text(L10n.string("action.deleteChannel"))
                .font(.custom(NotiFonts.chakraPetchBold, size: 12))
                .tracking(NotiTracking.badge)
                .foregroundStyle(NotiColor.statusRed)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Rectangle().fill(NotiColor.bgElevated))
                .overlay(Rectangle().strokeBorder(NotiColor.statusRed, lineWidth: hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.notiPress())
        .disabled(isDeleting)
        .padding(.top, 4)
        .accessibilityIdentifier("detail.delete")
    }

    private func performDelete() {
        guard !isDeleting else { return }
        isDeleting = true
        Task {
            let deleted = await appModel.deleteChannel(hookToken)
            isDeleting = false
            if deleted {
                dismiss()
            }
        }
    }
}

#if DEBUG
#Preview("Watch — Channel Detail") {
    let model = AppModel.preview(empty: false)
    return NavigationStack {
        WatchChannelDetailView(hookToken: "wh_preview_0")
    }
    .environment(model)
}
#endif
