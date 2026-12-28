import NotiCore
import SwiftUI

/// Inline channel detail panel for macOS: webhook URL + copy/curl/test, snooze chips, recent alerts, and delete.
struct MacDetailView: View {
    let hookToken: String
    let onBack: () -> Void
    let onRequestDelete: (LocalChannel) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(MacShell.self) private var macShell
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var events: [LocalEvent] = []
    @State private var selectedPreset: SnoozePreset?
    @State private var expectedSnoozeUntil: Date?
    @State private var urlCopy = CopyFeedbackState()
    @State private var curlCopy = CopyFeedbackState()
    @State private var isSendingTest = false
    @State private var testSent = false
    @State private var testError: String?
    @State private var testResetTask: Task<Void, Never>?

    private var channel: LocalChannel? {
        appModel.channels.first { $0.hookToken == hookToken }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            NotiHairlineDivider()

            if let channel {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let errorMessage = appModel.errorMessage {
                            NotiErrorBanner(message: errorMessage) {
                                appModel.errorMessage = nil
                            }
                            .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                        }

                        if let testError {
                            NotiErrorBanner(message: testError) {
                                self.testError = nil
                            }
                            .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                        }

                        webhookSection(channel)
                        snoozeSection(channel)
                        eventsSection
                        deleteSection(channel)
                    }
                    .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
                    .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: testError != nil)
                    .padding(12)
                }
            } else {
                Spacer()
            }
        }
        .task(id: [appModel.revision, macShell.isPanelOpen ? 1 : 0]) {
            // Loading events marks them as read. While the panel fades out nobody sees them.
            guard macShell.isPanelOpen else { return }
            events = await appModel.events(for: hookToken)
            syncSelectedPresetWithChannel()
        }
        .onDisappear {
            urlCopy.cancel()
            curlCopy.cancel()
            testResetTask?.cancel()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .frame(width: NotiMetrics.macHitTarget, height: NotiMetrics.macHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("detail.back")
            .accessibilityLabel(L10n.string("action.back"))

            if let channel {
                NotiStatusDot(status: channel.lastLevel)
                    .accessibilityLabel(NotiStatusAccessibility.label(for: channel.lastLevel))

                Text(channel.name)
                    .font(.custom(NotiFonts.chakraPetchSemiBold, size: 15))
                    .tracking(NotiTracking.title)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: 40)
        .background(NotiColor.bgPrimary)
    }

    // MARK: - Webhook Section

    private func webhookSection(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.string("detail.webhookSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            VStack(alignment: .leading, spacing: 8) {
                Text(channel.webhookURL.absoluteString)
                    .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 11))
                    .lineSpacing(3)
                    .foregroundStyle(NotiColor.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Rectangle().fill(NotiColor.bgPrimary))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))

                HStack(spacing: 6) {
                    Button {
                        urlCopy.copy(channel.webhookURL.absoluteString)
                    } label: {
                        Text(urlCopy.isCopied ? L10n.string("action.copied") : L10n.string("action.copyUrl"))
                            .lineLimit(1)
                    }
                    .buttonStyle(NotiMacPrimaryButtonStyle(chamfer: 0, fullWidth: true, height: NotiMetrics.macHitTarget))
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: urlCopy.isCopied)
                    .accessibilityIdentifier("detail.copyUrl")

                    Button {
                        curlCopy.copy(NotiCurlFormatter.command(for: channel.webhookURL))
                    } label: {
                        Text(curlCopy.isCopied ? L10n.string("action.copied") : L10n.string("action.copyCurl"))
                            .lineLimit(1)
                    }
                    .buttonStyle(
                        NotiMacOutlinedButtonStyle(
                            accent: curlCopy.isCopied ? NotiColor.statusGreen : NotiColor.textPrimary,
                            borderColor: curlCopy.isCopied ? NotiColor.statusGreen : NotiColor.borderActive,
                            fullWidth: true
                        )
                    )
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: curlCopy.isCopied)
                    .accessibilityIdentifier("detail.copyCurl")
                }

                Button {
                    sendTest(to: channel)
                } label: {
                    HStack(spacing: 5) {
                        if isSendingTest {
                            ProgressView()
                                .controlSize(.mini)
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        } else if testSent {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        }
                        Text(testSent ? L10n.string("action.testSent") : L10n.string("action.testPing"))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(
                    NotiMacOutlinedButtonStyle(
                        accent: testSent ? NotiColor.statusGreen : NotiColor.textSecondary,
                        borderColor: testSent ? NotiColor.statusGreen : NotiColor.borderSubtle,
                        fullWidth: true
                    )
                )
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSendingTest)
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: testSent)
                .disabled(isSendingTest)
            }
            .padding(10)
            .notiPanel()
        }
    }

    // MARK: - Snooze Section

    private func snoozeSection(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return TimelineView(.periodic(from: .now, by: 15)) { context in
            let isSnoozed = channel.isSnoozed(at: context.date)
            let isUnknownActivePreset = isSnoozed && selectedPreset == nil

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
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

                NotiFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(SnoozePreset.allCases) { preset in
                        let isSelected: Bool = {
                            if preset == .off { return !isSnoozed }
                            return isSnoozed && selectedPreset == preset
                        }()

                        Button {
                            applySnooze(preset, currentChannel: channel)
                        } label: {
                            Text(L10n.string(preset.titleKey))
                        }
                        .buttonStyle(
                            NotiMacChipButtonStyle(
                                isSelected: isSelected,
                                accent: preset == .off ? NotiColor.textPrimary : NotiColor.statusYellow
                            )
                        )
                        .accessibilityIdentifier("detail.snooze.\(preset.rawValue)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(8)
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
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isUnknownActivePreset)
            }
        }
    }

    // MARK: - Recent Alerts

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.string("detail.eventsSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            if events.isEmpty {
                Text(L10n.string("detail.noEvents"))
                    .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                    .foregroundStyle(NotiColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .notiPanel()
                    .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    LazyVStack(spacing: 6) {
                        ForEach(Array(events.prefix(20).enumerated()), id: \.element.id) { index, event in
                            eventRow(event, index: index, now: context.date)
                                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                        }
                    }
                    .animation(
                        NotiMotion.list(reduceMotion: reduceMotion),
                        value: events.prefix(20).map(\.id)
                    )
                }
                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            }
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: events.isEmpty)
    }

    @ViewBuilder
    private func eventRow(_ event: LocalEvent, index: Int, now: Date) -> some View {
        let rowBody = HStack(alignment: .top, spacing: 8) {
            NotiStatusDot(level: event.level, size: 6)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(event.title)
                        .font(.custom(NotiFonts.chakraPetchMedium, size: 13))
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(NotiRelativeTimeFormatter.string(from: event.receivedAt, now: now))
                        .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 10))
                        .foregroundStyle(NotiColor.textSecondary)
                        .fixedSize()
                }

                if !event.body.isEmpty {
                    Text(event.body)
                        .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                        .foregroundStyle(NotiColor.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if event.url != nil {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .padding(.top, 3)
                    .accessibilityHidden(true)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .notiPanel()

        if let url = event.url {
            Button {
                openURL(url)
            } label: {
                rowBody
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("detail.event.\(index)")
            .accessibilityHint(L10n.string("detail.openLink"))
        } else {
            rowBody
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("detail.event.\(index)")
        }
    }

    // MARK: - Delete

    private func deleteSection(_ channel: LocalChannel) -> some View {
        Button {
            onRequestDelete(channel)
        } label: {
            Text(L10n.string("action.deleteChannel"))
        }
        .buttonStyle(
            NotiMacOutlinedButtonStyle(
                accent: NotiColor.statusRed,
                borderColor: NotiColor.statusRed,
                fullWidth: true,
                height: 30
            )
        )
        .accessibilityIdentifier("detail.delete")
    }

    // MARK: - Actions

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

    private func sendTest(to channel: LocalChannel) {
        guard !isSendingTest else { return }
        isSendingTest = true
        testError = nil
        Task {
            do {
                try await appModel.sendTest(to: channel)
                testSent = true
                testResetTask?.cancel()
                testResetTask = Task {
                    try? await Task.sleep(for: .milliseconds(1800))
                    guard !Task.isCancelled else { return }
                    testSent = false
                }
            } catch {
                testError = error.localizedDescription
            }
            isSendingTest = false
        }
    }
}
