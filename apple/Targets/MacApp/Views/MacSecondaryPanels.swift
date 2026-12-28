import NotiCore
import SwiftUI

// Inline macOS panels rendered inside the 360 x 480 pt menu bar panel (no rounded sheets or popovers).

// MARK: - Shared Sub-Panel Header

struct MacSubPanelHeader: View {
    let title: String
    let subtitle: String?
    let onBack: () -> Void

    init(title: String, subtitle: String? = nil, onBack: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .frame(width: NotiMetrics.macHitTarget, height: NotiMetrics.macHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
            .accessibilityLabel(L10n.string("action.back"))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.custom(NotiFonts.chakraPetchSemiBold, size: 14))
                    .tracking(NotiTracking.title)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 10))
                        .foregroundStyle(NotiColor.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: 40)
        .background(NotiColor.bgPrimary)
    }
}

// MARK: - Create Channel Panel

struct MacCreatePanel: View {
    let onDone: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var isSubmitting = false
    @State private var submitError: String?
    @State private var createdChannel: LocalChannel?

    @State private var isSendingTest = false
    @State private var testSent = false
    @State private var testError: String?
    @State private var testResetTask: Task<Void, Never>?
    @State private var copyFeedback = CopyFeedbackState()
    @FocusState private var isNameFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            MacSubPanelHeader(
                title: createdChannel == nil
                    ? L10n.string("action.newChannel")
                    : L10n.string("create.step2Title"),
                subtitle: createdChannel?.name,
                onBack: onDone
            )
            NotiHairlineDivider()

            ScrollView {
                Group {
                    if let channel = createdChannel {
                        stepTwo(channel)
                            .transition(NotiMotion.stepForward(reduceMotion: reduceMotion))
                    } else {
                        stepOne
                            .transition(NotiMotion.stepForward(reduceMotion: reduceMotion))
                    }
                }
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: createdChannel != nil)
            }
        }
        // Not in onAppear: the field is not in the window yet then, and with full keyboard access the focus would go
        // to the Back button, where typing a space closes this page.
        .task {
            try? await Task.sleep(for: .milliseconds(60))
            if createdChannel == nil {
                isNameFocused = true
            }
        }
        .onDisappear {
            copyFeedback.cancel()
            testResetTask?.cancel()
        }
    }

    private var stepOne: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: 12) {
            TextField(
                "",
                text: $name,
                prompt: Text(L10n.string("field.channelName"))
                    .foregroundStyle(NotiColor.textMuted)
            )
            .textFieldStyle(.plain)
            .font(.custom(NotiFonts.chakraPetchSemiBold, size: 14))
            .foregroundStyle(NotiColor.textPrimary)
            .focused($isNameFocused)
            .disabled(isSubmitting)
            .onSubmit {
                submit()
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Rectangle().fill(NotiColor.bgPrimary))
            .overlay(
                Rectangle().strokeBorder(
                    isNameFocused ? NotiColor.textPrimary : NotiColor.borderSubtle,
                    lineWidth: hairline
                )
            )
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isNameFocused)
            .accessibilityIdentifier("create.name")

            if let submitError {
                NotiErrorBanner(message: submitError) {
                    self.submitError = nil
                }
                .transition(NotiMotion.banner(reduceMotion: reduceMotion))
            }

            Button {
                submit()
            } label: {
                HStack(spacing: 6) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                    Text(L10n.string("action.create"))
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSubmitting)
            }
            .buttonStyle(NotiMacPrimaryButtonStyle(fullWidth: true, height: 32))
            .disabled(trimmedName.isEmpty || isSubmitting)
            .accessibilityIdentifier("create.submit")
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: submitError != nil)
        .padding(14)
    }

    private func stepTwo(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.string("create.webhookLabel"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)

                Text(channel.webhookURL.absoluteString)
                    .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 11))
                    .lineSpacing(3)
                    .foregroundStyle(NotiColor.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Rectangle().fill(NotiColor.bgPrimary))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
                    .accessibilityIdentifier("create.url")
            }

            if let testError {
                NotiErrorBanner(message: testError) {
                    self.testError = nil
                }
                .transition(NotiMotion.banner(reduceMotion: reduceMotion))
            }

            VStack(spacing: 8) {
                Button {
                    copyFeedback.copy(channel.webhookURL.absoluteString)
                } label: {
                    Text(copyFeedback.isCopied ? L10n.string("action.copied") : L10n.string("action.copyUrl"))
                }
                .buttonStyle(NotiMacPrimaryButtonStyle(fullWidth: true, height: 32))
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: copyFeedback.isCopied)
                .accessibilityIdentifier("create.copy")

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
                    }
                }
                .buttonStyle(
                    NotiMacOutlinedButtonStyle(
                        accent: testSent ? NotiColor.statusGreen : NotiColor.textPrimary,
                        borderColor: testSent ? NotiColor.statusGreen : NotiColor.borderActive,
                        fullWidth: true,
                        height: 30
                    )
                )
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSendingTest)
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: testSent)
                .disabled(isSendingTest)
                .accessibilityIdentifier("create.test")

                Button(action: onDone) {
                    Text(L10n.string("action.done"))
                }
                .buttonStyle(NotiMacOutlinedButtonStyle(accent: NotiColor.textSecondary, fullWidth: true, height: 30))
                .accessibilityIdentifier("create.done")
            }
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: testError != nil)
        .padding(14)
    }

    private func submit() {
        let candidate = trimmedName
        guard !candidate.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        submitError = nil
        isNameFocused = false

        Task {
            do {
                let channel = try await appModel.createChannel(name: candidate)
                withAnimation(NotiMotion.swap(reduceMotion: reduceMotion)) {
                    createdChannel = channel
                }
            } catch {
                submitError = error.localizedDescription
            }
            isSubmitting = false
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

// MARK: - Snooze Choice Panel

enum MacSnoozeTarget: Equatable {
    case global
    case channel(LocalChannel)
}

struct MacSnoozePanel: View {
    let target: MacSnoozeTarget
    let currentUntil: Date?
    let onSelect: (SnoozePreset) -> Void
    let onBack: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        switch target {
        case .global: return L10n.string("snooze.globalTitle")
        case .channel: return L10n.string("snooze.channelTitle")
        }
    }

    private var subtitle: String? {
        switch target {
        case .global: return nil
        case .channel(let ch): return ch.name
        }
    }

    private var identifierPrefix: String {
        switch target {
        case .global: return "globalSnooze"
        case .channel: return "channelSnooze"
        }
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(spacing: 0) {
            MacSubPanelHeader(title: title, subtitle: subtitle, onBack: onBack)
            NotiHairlineDivider()

            TimelineView(.periodic(from: .now, by: 15)) { context in
                let isActive = SnoozeCalculator.isActive(currentUntil, now: context.date)

                VStack(alignment: .leading, spacing: 0) {
                    if isActive, let currentUntil {
                        HStack(spacing: 8) {
                            NotiStatusBadge(
                                SnoozeCalculator.untilText(currentUntil, timeZone: .current),
                                accent: NotiColor.statusYellow,
                                showsDot: true
                            )
                            Text(SnoozeCalculator.remainingText(currentUntil, now: context.date))
                                .notiBadgeTextStyle()
                                .foregroundStyle(NotiColor.statusYellow)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))

                        NotiHairlineDivider()
                    }

                    ForEach(SnoozePreset.allCases) { preset in
                        let isOffSelected = preset == .off && !isActive

                        Button {
                            onSelect(preset)
                            onBack()
                        } label: {
                            HStack(spacing: 10) {
                                NotiStatusDot(
                                    color: preset == .off
                                        ? (isOffSelected ? NotiColor.textPrimary : NotiColor.borderActive)
                                        : NotiColor.statusYellow,
                                    size: 6
                                )
                                Text(L10n.string(preset.titleKey))
                                    .font(.custom(NotiFonts.chakraPetchBold, size: 12))
                                    .tracking(NotiTracking.button)
                                    .foregroundStyle(
                                        preset == .off
                                            ? (isOffSelected ? NotiColor.textPrimary : NotiColor.textSecondary)
                                            : NotiColor.textPrimary
                                    )
                                Spacer()
                                if isOffSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(NotiColor.textPrimary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                            .background(
                                Rectangle().fill(isOffSelected ? NotiColor.bgSurfaceActive : NotiColor.bgElevated)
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

                        if preset != SnoozePreset.allCases.last {
                            NotiHairlineDivider()
                        }
                    }

                    Spacer(minLength: 0)
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isActive)
            }
        }
    }
}

// MARK: - Pair Panel (Enter Code from iPhone)

struct MacPairPanel: View {
    let onLinked: () -> Void
    let onBack: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var codeInput = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @FocusState private var isCodeFocused: Bool

    private var canSubmit: Bool {
        PairCode.normalized(codeInput) != nil && !isSubmitting
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(spacing: 0) {
            MacSubPanelHeader(title: L10n.string("mac.pair.title"), onBack: onBack)
            NotiHairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L10n.string("mac.pair.subtitle"))
                        .font(.custom(NotiFonts.chakraPetchRegular, size: 13))
                        .foregroundStyle(NotiColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField(
                        "",
                        text: $codeInput,
                        prompt: Text(L10n.string("mac.pair.placeholder"))
                            .foregroundStyle(NotiColor.textMuted)
                    )
                    .textFieldStyle(.plain)
                    .font(.custom(NotiFonts.jetBrainsMonoBold, size: 22).monospacedDigit())
                    .tracking(2.5)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(NotiColor.textPrimary)
                    .focused($isCodeFocused)
                    .disabled(isSubmitting)
                    .onChange(of: codeInput) { _, newValue in
                        let formatted = MacPairCodeFormatter.format(newValue)
                        if formatted != newValue {
                            codeInput = formatted
                        }
                        if errorMessage != nil {
                            errorMessage = nil
                        }
                    }
                    .onSubmit {
                        submit()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 52)
                    .background(Rectangle().fill(NotiColor.bgPrimary))
                    .overlay(
                        Rectangle().strokeBorder(
                            errorMessage != nil
                                ? NotiColor.statusRed
                                : (isCodeFocused ? NotiColor.textPrimary : NotiColor.borderActive),
                            lineWidth: hairline
                        )
                    )
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isCodeFocused)
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: errorMessage != nil)
                    .accessibilityIdentifier("mac.pair.code")

                    if let errorMessage {
                        NotiErrorBanner(message: errorMessage) {
                            self.errorMessage = nil
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 6) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                    .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                            }
                            Text(L10n.string("mac.pair.submit"))
                        }
                        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSubmitting)
                    }
                    .buttonStyle(NotiMacPrimaryButtonStyle(fullWidth: true, height: 34))
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("mac.pair.submit")
                }
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: errorMessage != nil)
                .padding(14)
            }
        }
        // Not in onAppear, for the same reason as in `MacCreatePanel`.
        .task {
            try? await Task.sleep(for: .milliseconds(60))
            isCodeFocused = true
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil

        Task {
            do {
                try await appModel.claimPairCode(codeInput)
                codeInput = ""
                onLinked()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSubmitting = false
        }
    }
}

// MARK: - Linked Devices Panel

struct MacDevicesPanel: View {
    let onOpenPair: () -> Void
    let onRequestUnlink: (LinkedDevice) -> Void
    let onBack: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            MacSubPanelHeader(title: L10n.string("devices.linkedTitle"), onBack: onBack)
            NotiHairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let errorMessage = appModel.errorMessage {
                        NotiErrorBanner(message: errorMessage) {
                            appModel.errorMessage = nil
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    Text(L10n.string("devices.listSection"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)

                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        VStack(spacing: 6) {
                            ForEach(appModel.linkedDevices) { device in
                                deviceRow(device, now: context.date)
                                    .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                            }
                        }
                        .animation(
                            NotiMotion.list(reduceMotion: reduceMotion),
                            value: appModel.linkedDevices.map(\.id)
                        )
                    }

                    Button(action: onOpenPair) {
                        Text(L10n.string("mac.pair.linkAnother"))
                    }
                    .buttonStyle(
                        NotiMacOutlinedButtonStyle(
                            accent: NotiColor.textPrimary,
                            borderColor: NotiColor.borderActive,
                            fullWidth: true,
                            height: 30
                        )
                    )
                    .padding(.top, 4)
                }
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
                .padding(12)
            }
        }
        .task {
            await appModel.loadLinkedDevices()
        }
    }

    private func deviceRow(_ device: LinkedDevice, now: Date) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let canUnlink = appModel.linkedDevices.count > 1

        return HStack(spacing: 8) {
            Image(systemName: platformSymbol(for: device.platform))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(NotiColor.textPrimary)
                .frame(width: 18, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.displayName)
                        .font(.custom(NotiFonts.chakraPetchSemiBold, size: 13))
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(1)

                    if device.isCurrent {
                        NotiStatusBadge(
                            L10n.string("devices.thisDevice"),
                            accent: NotiColor.textSecondary
                        )
                    }
                }

                Text(
                    L10n.format(
                        "devices.linkedAt",
                        NotiRelativeTimeFormatter.string(from: device.linkedAt, now: now)
                    )
                )
                .font(.custom(NotiFonts.jetBrainsMonoRegular, size: 10))
                .foregroundStyle(NotiColor.textSecondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canUnlink {
                Button {
                    onRequestUnlink(device)
                } label: {
                    Text(L10n.string("devices.unlink"))
                }
                .buttonStyle(
                    NotiMacOutlinedButtonStyle(
                        accent: NotiColor.statusRed,
                        borderColor: NotiColor.statusRed,
                        height: NotiMetrics.macHitTarget
                    )
                )
                .accessibilityIdentifier("devices.unlink.\(device.platform)")
                .accessibilityLabel(L10n.format("a11y.unlinkDevice", device.displayName))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("devices.row.\(device.platform)")
    }

    private func platformSymbol(for platform: String) -> String {
        switch platform {
        case "ios": return "iphone"
        case "macos": return "laptopcomputer"
        case "watchos": return "applewatch"
        default: return "display"
        }
    }
}
