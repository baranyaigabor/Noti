import NotiCore
import SwiftUI

/// The iPhone's "TAP OPENS" editor (docs/CONTRACT-RICH.md, section 3). The user enters a web address or an app
/// link. The same validation as the store applies: https, or an app link with a plain scheme. javascript, file
/// and Noti links are refused. Test tries the target now, the way a tap would. Reset goes back to Noti.
struct TapTargetSheet: View {
    let channel: LocalChannel

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var testResult: String?
    @State private var isBusy = false

    /// The validated link, or nil while the text is empty or not allowed.
    private var candidate: ChannelTarget? {
        (try? ChannelTarget.validatedLink(text)).map { ChannelTarget.link($0) }
    }

    private var showsValidationError: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && candidate == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NotiMetrics.spacingLG) {
            Text(L10n.string("detail.target.label"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            Text(L10n.string("detail.target.help"))
                .font(.notiBody)
                .foregroundStyle(NotiColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                Text(L10n.string("detail.target.linkField"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)

                TextField(
                    L10n.string("detail.target.linkField"),
                    text: $text,
                    prompt: Text(L10n.string("detail.target.linkPlaceholder"))
                )
                .font(.notiMono)
                .foregroundStyle(NotiColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(NotiMetrics.cardPadding)
                .notiPanel()
                .accessibilityIdentifier("detail.target.edit")
            }

            if showsValidationError {
                Text(L10n.string("detail.target.invalid"))
                    .font(.notiBody)
                    .foregroundStyle(NotiColor.statusRed)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let testResult {
                Text(testResult)
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)
            }

            Button {
                save()
            } label: {
                Text(L10n.string("detail.target.save"))
            }
            .buttonStyle(.notiPrimary())
            .disabled(candidate == nil || isBusy)
            .accessibilityIdentifier("detail.target.save")

            Button {
                test()
            } label: {
                Text(L10n.string("detail.target.test"))
            }
            .buttonStyle(.notiOutlined(accent: NotiColor.textSecondary, fullWidth: true))
            .disabled(candidate == nil || isBusy)
            .accessibilityIdentifier("detail.target.test")

            Button {
                reset()
            } label: {
                Text(L10n.string("detail.target.reset"))
            }
            .buttonStyle(.notiOutlined(accent: NotiColor.textSecondary, fullWidth: true))
            .disabled(isBusy)
            .accessibilityIdentifier("detail.target.reset")
        }
        .padding(NotiMetrics.screenHorizontalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if case .link(let url)? = channel.target {
                text = url.absoluteString
            }
        }
    }

    private func save() {
        guard let candidate else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await appModel.setTarget(candidate, for: channel.hookToken)
                dismiss()
            } catch {
                testResult = error.localizedDescription
            }
        }
    }

    private func test() {
        guard let candidate else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            let opened = await appModel.openTarget(candidate)
            testResult = opened ? L10n.string("detail.target.testOpened") : L10n.string("detail.target.testFailed")
        }
    }

    private func reset() {
        isBusy = true
        Task {
            defer { isBusy = false }
            await appModel.clearTarget(for: channel.hookToken)
            dismiss()
        }
    }
}
