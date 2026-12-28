import NotiCore
import SwiftUI

/// Channel detail view: webhook URL + copy/curl actions, wrapping snooze chip row,
/// local notification history, and destructive channel deletion.
struct ChannelDetailView: View {
    let hookToken: String

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var events: [LocalEvent] = []
    @State private var selectedPreset: SnoozePreset?
    @State private var expectedSnoozeUntil: Date?
    @State private var showDeleteAlert = false
    @State private var isDeleting = false
    @State private var showTapTarget = false
    /// History rows whose inline card is open (docs/CONTRACT-RICH.md, section 10).
    @State private var expandedEventIDs: Set<UUID> = []

    @State private var urlCopyFeedback = CopyFeedbackState()
    @State private var curlCopyFeedback = CopyFeedbackState()

    private var channel: LocalChannel? {
        appModel.channels.first { $0.hookToken == hookToken }
    }

    var body: some View {
        ZStack {
            AmbientGridBackground()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                NotiHairlineDivider()

                if let channel {
                    ScrollView {
                        VStack(alignment: .leading, spacing: NotiMetrics.spacingXL) {
                            if let errorMessage = appModel.errorMessage {
                                NotiErrorBanner(message: errorMessage) {
                                    appModel.errorMessage = nil
                                }
                                .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                            }

                            webhookSection(channel)
                            tapTargetSection(channel)
                            snoozeSection(channel)
                            eventsSection
                            deleteSection
                        }
                        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
                        .padding(.horizontal, NotiMetrics.screenHorizontalPadding)
                        .padding(.vertical, NotiMetrics.spacingLG)
                    }
                    .refreshable {
                        await appModel.refresh()
                        events = await appModel.events(for: hookToken)
                    }
                } else {
                    Spacer()
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(InteractivePopEnabler())
        .task(id: appModel.revision) {
            events = await appModel.events(for: hookToken)
            syncSelectedPresetWithChannel()
        }
        .onDisappear {
            urlCopyFeedback.cancel()
            curlCopyFeedback.cancel()
        }
        .alert(L10n.string("delete.confirmTitle"), isPresented: $showDeleteAlert) {
            Button(L10n.string("action.cancel"), role: .cancel) {}
            Button(L10n.string("action.delete"), role: .destructive) {
                performDelete()
            }
        } message: {
            Text(L10n.string("delete.confirmBody"))
        }
    }

    // MARK: - Custom Header

    private var header: some View {
        HStack(spacing: NotiMetrics.spacingSM) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .notiMinHitTarget()
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("detail.back")
            .accessibilityLabel(L10n.string("action.back"))

            if let channel {
                NotiStatusDot(status: channel.lastLevel)
                    .accessibilityLabel(NotiStatusAccessibility.label(for: channel.lastLevel))

                Text(channel.name)
                    .notiTitleStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
            }
        }
        .padding(.leading, NotiMetrics.spacingXS)
        .padding(.trailing, NotiMetrics.screenHorizontalPadding)
        .padding(.vertical, NotiMetrics.spacingSM)
        .background(NotiColor.bgPrimary)
    }

    // MARK: - Webhook Section

    private func webhookSection(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
            Text(L10n.string("detail.webhookSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            VStack(alignment: .leading, spacing: NotiMetrics.spacingMD) {
                Text(channel.webhookURL.absoluteString)
                    .notiMonoStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                    .textSelection(.enabled)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NotiMetrics.spacingMD)
                    .background(Rectangle().fill(NotiColor.bgPrimary))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: NotiMetrics.spacingSM) {
                        copyURLButton(channel)
                        copyCurlButton(channel)
                    }
                } else {
                    HStack(spacing: NotiMetrics.spacingSM) {
                        copyURLButton(channel)
                        copyCurlButton(channel)
                    }
                }
            }
            .padding(NotiMetrics.cardPadding)
            .notiPanel()
        }
    }

    private func copyURLButton(_ channel: LocalChannel) -> some View {
        Button {
            urlCopyFeedback.copy(channel.webhookURL.absoluteString)
        } label: {
            HStack(spacing: NotiMetrics.spacingXS) {
                if urlCopyFeedback.isCopied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                }
                Text(
                    urlCopyFeedback.isCopied
                        ? L10n.string("action.copied")
                        : L10n.string("action.copyUrl")
                )
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: urlCopyFeedback.isCopied)
        }
        .buttonStyle(.notiPrimary(chamfer: 0, fullWidth: true))
        .accessibilityIdentifier("detail.copyUrl")
    }

    private func copyCurlButton(_ channel: LocalChannel) -> some View {
        Button {
            curlCopyFeedback.copy(NotiCurlFormatter.command(for: channel.webhookURL))
        } label: {
            HStack(spacing: NotiMetrics.spacingXS) {
                if curlCopyFeedback.isCopied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                }
                Text(
                    curlCopyFeedback.isCopied
                        ? L10n.string("action.copied")
                        : L10n.string("action.copyCurl")
                )
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(
            .notiOutlined(
                accent: curlCopyFeedback.isCopied ? NotiColor.statusGreen : NotiColor.textPrimary,
                borderColor: curlCopyFeedback.isCopied ? NotiColor.statusGreen : NotiColor.borderActive,
                fullWidth: true
            )
        )
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: curlCopyFeedback.isCopied)
        .accessibilityIdentifier("detail.copyCurl")
    }

    // MARK: - Tap Target Section

    /// "TAP OPENS  NodeStats": what a tap on this channel's notifications opens now (docs/CONTRACT-RICH.md, section 3).
    private func tapTargetSection(_ channel: LocalChannel) -> some View {
        Button {
            showTapTarget = true
        } label: {
            HStack(spacing: NotiMetrics.spacingMD) {
                Text(L10n.string("detail.target.label"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)

                Spacer(minLength: NotiMetrics.spacingSM)

                switch appModel.tapOpens(for: channel) {
                case .target(let target, let automatic):
                    Text(target.displayName)
                        .font(.notiBodyMedium)
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(1)
                    if automatic {
                        Text(L10n.string("detail.target.auto"))
                            .notiBadgeTextStyle()
                            .foregroundStyle(NotiColor.textSecondary)
                    }
                case .notiChannel:
                    Text(L10n.string("detail.target.notiDefault"))
                        .font(.notiBodyMedium)
                        .foregroundStyle(NotiColor.textPrimary)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NotiColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(NotiMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .notiPanel()
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier("detail.target")
        .accessibilityLabel(L10n.string("detail.target.label"))
        .sheet(isPresented: $showTapTarget) {
            TapTargetSheet(channel: channel)
                .presentationDetents([.medium, .large])
                .notiSheetChrome()
        }
    }

    // MARK: - Snooze Section

    private func snoozeSection(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return TimelineView(.periodic(from: .now, by: 15)) { context in
            let isSnoozed = channel.isSnoozed(at: context.date)
            let isUnknownActivePreset = isSnoozed && selectedPreset == nil

            VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                HStack(spacing: NotiMetrics.spacingSM) {
                    Text(L10n.string("action.snooze"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)

                    if isSnoozed, let until = channel.snoozedUntil {
                        NotiStatusBadge(
                            SnoozeCalculator.untilText(until, timeZone: .current),
                            accent: NotiColor.statusYellow,
                            showsDot: true
                        )
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        Text(SnoozeCalculator.remainingText(until, now: context.date))
                            .notiBadgeTextStyle()
                            .foregroundStyle(NotiColor.statusYellow)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSnoozed)

                NotiFlowLayout(horizontalSpacing: NotiMetrics.spacingSM, verticalSpacing: NotiMetrics.spacingXS) {
                    ForEach(SnoozePreset.allCases) { preset in
                        let isSelected: Bool = {
                            if preset == .off {
                                return !isSnoozed
                            }
                            return isSnoozed && selectedPreset == preset
                        }()

                        Button {
                            applySnooze(preset, currentChannel: channel)
                        } label: {
                            Text(L10n.string(preset.titleKey))
                        }
                        .buttonStyle(
                            .notiChip(
                                isSelected: isSelected,
                                accent: preset == .off ? NotiColor.textPrimary : NotiColor.statusYellow
                            )
                        )
                        .accessibilityIdentifier("detail.snooze.\(preset.rawValue)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, NotiMetrics.spacingSM)
                .padding(.vertical, NotiMetrics.spacingXS)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Rectangle().fill(
                        isUnknownActivePreset
                            ? NotiColor.statusYellow.opacity(NotiMetrics.badgeBackgroundOpacity)
                            : NotiColor.bgElevated
                    )
                )
                .overlay(
                    Rectangle().strokeBorder(
                        isUnknownActivePreset ? NotiColor.statusYellow : NotiColor.borderSubtle,
                        lineWidth: hairline
                    )
                )
                .overlay(alignment: .leading) {
                    if isUnknownActivePreset {
                        Rectangle()
                            .fill(NotiColor.statusYellow)
                            .frame(width: max(2, hairline * 2))
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isUnknownActivePreset)
            }
        }
    }

    private func applySnooze(_ preset: SnoozePreset, currentChannel: LocalChannel) {
        let previousPreset = selectedPreset
        let previousUntil = currentChannel.snoozedUntil
        selectedPreset = preset == .off ? nil : preset
        expectedSnoozeUntil = nil

        Task {
            await appModel.setSnooze(preset, for: currentChannel.hookToken)
            let updatedUntil = channel?.snoozedUntil
            let isNowActive = SnoozeCalculator.isActive(updatedUntil, now: Date())

            if preset == .off {
                if isNowActive {
                    selectedPreset = previousPreset
                    expectedSnoozeUntil = updatedUntil
                } else {
                    selectedPreset = nil
                    expectedSnoozeUntil = nil
                }
            } else {
                if !isNowActive {
                    selectedPreset = nil
                    expectedSnoozeUntil = nil
                } else if updatedUntil == previousUntil {
                    selectedPreset = previousPreset
                    expectedSnoozeUntil = updatedUntil
                } else {
                    expectedSnoozeUntil = updatedUntil
                }
            }
        }
    }

    private func syncSelectedPresetWithChannel() {
        let currentUntil = channel?.snoozedUntil
        if !SnoozeCalculator.isActive(currentUntil, now: Date()) {
            selectedPreset = nil
            expectedSnoozeUntil = nil
        } else if let expected = expectedSnoozeUntil, currentUntil != expected {
            selectedPreset = nil
            expectedSnoozeUntil = nil
        }
    }

    // MARK: - Recent Alerts Section

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
            Text(L10n.string("detail.eventsSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            if events.isEmpty {
                Text(L10n.string("detail.noEvents"))
                    .font(.notiBody)
                    .foregroundStyle(NotiColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NotiMetrics.cardPadding)
                    .notiPanel()
                    .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    LazyVStack(spacing: NotiMetrics.spacingSM) {
                        ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                            eventRow(event, index: index, now: context.date)
                                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                        }
                    }
                    .animation(NotiMotion.list(reduceMotion: reduceMotion), value: events.map(\.id))
                }
                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            }
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: events.isEmpty)
    }

    @ViewBuilder
    private func eventRow(_ event: LocalEvent, index: Int, now: Date) -> some View {
        let expanded = expandedEventIDs.contains(event.id)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // The row follows the tap resolver (docs/CONTRACT-RICH.md, section 3), not a fixed link.
                Button {
                    appModel.handleNotificationTap(event)
                } label: {
                    HStack(alignment: .top, spacing: NotiMetrics.spacingMD) {
                        NotiStatusDot(level: event.level)
                            .padding(.top, 6)

                        VStack(alignment: .leading, spacing: NotiMetrics.spacingXS) {
                            HStack(alignment: .firstTextBaseline, spacing: NotiMetrics.spacingSM) {
                                Text(event.title)
                                    .font(.notiBodyMedium)
                                    .foregroundStyle(NotiColor.textPrimary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(NotiRelativeTimeFormatter.string(from: event.receivedAt, now: now))
                                    .font(.notiMono)
                                    .foregroundStyle(NotiColor.textSecondary)
                                    .fixedSize()
                            }

                            if let subtitle = event.subtitle {
                                Text(subtitle)
                                    .notiBadgeTextStyle()
                                    .foregroundStyle(NotiColor.textSecondary)
                            }

                            if !event.body.isEmpty {
                                Text(event.body)
                                    .font(.notiBody)
                                    .foregroundStyle(NotiColor.textSecondary)
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(NotiMetrics.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.notiPress())
                .accessibilityIdentifier("detail.event.\(index)")
                .accessibilityLabel(eventAccessibilityLabel(event, now: now))
                .accessibilityHint(L10n.string("detail.openLink"))

                Button {
                    withAnimation(NotiMotion.swap(reduceMotion: reduceMotion)) {
                        if expanded {
                            expandedEventIDs.remove(event.id)
                        } else {
                            expandedEventIDs.insert(event.id)
                        }
                    }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotiColor.textPrimary)
                        .frame(width: NotiMetrics.minHitTarget, height: NotiMetrics.minHitTarget)
                }
                .buttonStyle(.notiPress())
                .accessibilityIdentifier("detail.event.expand.\(index)")
                .accessibilityLabel(L10n.string(expanded ? "detail.history.collapse" : "detail.history.expand"))
                .padding(.top, NotiMetrics.spacingXS)
                .padding(.trailing, NotiMetrics.spacingXS)
            }

            if expanded {
                // No image here: history keeps no image files (docs/CONTRACT-RICH.md, section 10).
                NotiCardView(
                    card: event.displayCard,
                    level: event.level,
                    sourceFallback: event.channelName,
                    receivedAt: event.receivedAt,
                    image: nil,
                    style: .inline
                )
                .padding(.horizontal, NotiMetrics.cardPadding)
                .padding(.bottom, NotiMetrics.cardPadding)
                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .notiPanel()
    }

    private func eventAccessibilityLabel(_ event: LocalEvent, now: Date) -> String {
        var parts = [
            NotiStatusAccessibility.label(for: event.level),
            event.title
        ]
        if !event.body.isEmpty {
            parts.append(event.body)
        }
        parts.append(NotiRelativeTimeFormatter.string(from: event.receivedAt, now: now))
        return parts.joined(separator: ", ")
    }

    // MARK: - Delete Section

    private var deleteSection: some View {
        Button {
            showDeleteAlert = true
        } label: {
            HStack(spacing: NotiMetrics.spacingSM) {
                if isDeleting {
                    ProgressView()
                        .controlSize(.small)
                        .tint(NotiColor.statusRed)
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                }
                Text(L10n.string("action.deleteChannel"))
            }
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isDeleting)
        }
        .buttonStyle(.notiDestructive())
        .disabled(isDeleting)
        .padding(.top, NotiMetrics.spacingSM)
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
#Preview("Channel Detail") {
    let model = AppModel.preview()
    return NavigationStack {
        ChannelDetailView(hookToken: "wh_preview_0")
    }
    .environment(model)
    .preferredColorScheme(.dark)
}
#endif
