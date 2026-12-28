import NotiCore
import SwiftUI

/// Two-step sharp `#0A0A0A` modal sheet for creating a webhook channel and testing it immediately.
struct CreateChannelSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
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
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sheetHeader
                NotiHairlineDivider()

                if let channel = createdChannel {
                    stepTwoContent(channel)
                        .transition(NotiMotion.stepForward(reduceMotion: reduceMotion))
                } else {
                    stepOneContent
                        .transition(NotiMotion.stepForward(reduceMotion: reduceMotion))
                }
            }
            .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: createdChannel != nil)
        }
        .scrollDismissesKeyboard(.interactively)
        .notiSheetChrome()
        .presentationDetents([.height(380), .medium, .large])
        .onAppear {
            if createdChannel == nil {
                isNameFocused = true
            }
        }
        .onDisappear {
            copyFeedback.cancel()
            testResetTask?.cancel()
        }
    }

    // MARK: - Header

    private var sheetHeader: some View {
        HStack(alignment: .center, spacing: NotiMetrics.spacingSM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    createdChannel == nil
                        ? L10n.string("action.newChannel")
                        : L10n.string("create.step2Title")
                )
                .notiTitleStyle()
                .foregroundStyle(NotiColor.textPrimary)

                if let channel = createdChannel {
                    Text(channel.name)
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

    // MARK: - Step 1: Channel Name

    private var stepOneContent: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: NotiMetrics.spacingLG) {
            TextField(
                "",
                text: $name,
                prompt: Text(L10n.string("field.channelName"))
                    .foregroundStyle(NotiColor.textMuted)
            )
            .font(.notiHeadline)
            .foregroundStyle(NotiColor.textPrimary)
            .tint(NotiColor.textPrimary)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.return)
            .focused($isNameFocused)
            .disabled(isSubmitting)
            .onSubmit {
                submitChannel()
            }
            .padding(.horizontal, NotiMetrics.spacingMD)
            .frame(minHeight: 48)
            .background(Rectangle().fill(NotiColor.bgPrimary))
            .overlay(
                Rectangle().strokeBorder(
                    isNameFocused ? NotiColor.borderActive : NotiColor.borderSubtle,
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
                submitChannel()
            } label: {
                HStack(spacing: NotiMetrics.spacingSM) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(NotiColor.actionPrimaryFg)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                    Text(L10n.string("action.create"))
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSubmitting)
            }
            .buttonStyle(.notiPrimary())
            .disabled(trimmedName.isEmpty || isSubmitting)
            .accessibilityIdentifier("create.submit")
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: submitError != nil)
        .padding(NotiMetrics.screenHorizontalPadding)
    }

    // MARK: - Step 2: Generated Webhook URL + Test

    private func stepTwoContent(_ channel: LocalChannel) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(alignment: .leading, spacing: NotiMetrics.spacingLG) {
            VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                Text(L10n.string("create.webhookLabel"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)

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
                    .accessibilityIdentifier("create.url")
            }

            if let testError {
                NotiErrorBanner(message: testError) {
                    self.testError = nil
                }
                .transition(NotiMotion.banner(reduceMotion: reduceMotion))
            }

            VStack(spacing: NotiMetrics.spacingSM) {
                Button {
                    copyFeedback.copy(channel.webhookURL.absoluteString)
                } label: {
                    HStack(spacing: NotiMetrics.spacingSM) {
                        if copyFeedback.isCopied {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        }
                        Text(
                            copyFeedback.isCopied
                                ? L10n.string("action.copied")
                                : L10n.string("action.copyUrl")
                        )
                    }
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: copyFeedback.isCopied)
                }
                .buttonStyle(.notiPrimary())
                .accessibilityIdentifier("create.copy")

                Button {
                    sendTest(to: channel)
                } label: {
                    HStack(spacing: NotiMetrics.spacingSM) {
                        if isSendingTest {
                            ProgressView()
                                .controlSize(.small)
                                .tint(NotiColor.textPrimary)
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        } else if testSent {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        }
                        Text(
                            testSent
                                ? L10n.string("action.testSent")
                                : L10n.string("action.testPing")
                        )
                    }
                }
                .buttonStyle(
                    .notiOutlined(
                        accent: testSent ? NotiColor.statusGreen : NotiColor.textPrimary,
                        borderColor: testSent ? NotiColor.statusGreen : NotiColor.borderActive,
                        fullWidth: true
                    )
                )
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSendingTest)
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: testSent)
                .disabled(isSendingTest)
                .accessibilityIdentifier("create.test")

                Button {
                    dismiss()
                } label: {
                    Text(L10n.string("action.done"))
                }
                .buttonStyle(.notiOutlined(accent: NotiColor.textSecondary, fullWidth: true))
                .accessibilityIdentifier("create.done")
            }
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: testError != nil)
        .padding(NotiMetrics.screenHorizontalPadding)
    }

    // MARK: - Actions

    private func submitChannel() {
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
            } catch let apiError as NotiAPIError {
                submitError = apiError.localizedMessage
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
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
                testSent = true
                testResetTask?.cancel()
                testResetTask = Task {
                    try? await Task.sleep(for: .milliseconds(2000))
                    guard !Task.isCancelled else { return }
                    testSent = false
                }
            } catch let apiError as NotiAPIError {
                testError = apiError.localizedMessage
            } catch {
                testError = error.localizedDescription
            }
            isSendingTest = false
        }
    }
}

#if DEBUG
#Preview("Create Channel Sheet") {
    Color.black
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            CreateChannelSheet()
                .environment(AppModel.preview())
        }
}
#endif
