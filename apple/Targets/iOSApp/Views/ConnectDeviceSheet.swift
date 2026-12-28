import NotiCore
import SwiftUI

/// Sharp `#0A0A0A` modal sheet for pairing a Mac with an 8-character code and managing linked devices.
/// The pair code lives only in local view state and is wiped when the sheet closes or leaves the foreground.
struct ConnectDeviceSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum PairCodeDisplayState: Equatable {
        case loading
        case active(String)
        case expired(String)
        case empty
    }

    @State private var pairCode: PairCode?
    @State private var isLoadingCode = false
    @State private var codeError: String?
    @State private var codeTask: Task<Void, Never>?

    @State private var unlinkTarget: LinkedDevice?
    @State private var isUnlinking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sheetHeader
                NotiHairlineDivider()

                VStack(alignment: .leading, spacing: NotiMetrics.spacingXL) {
                    if let errorMessage = appModel.errorMessage {
                        NotiErrorBanner(message: errorMessage) {
                            appModel.errorMessage = nil
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    pairCodeSection
                    linkedDevicesSection

                    Button {
                        clearSensitiveCode()
                        dismiss()
                    } label: {
                        Text(L10n.string("action.done"))
                    }
                    .buttonStyle(.notiOutlined(accent: NotiColor.textPrimary, borderColor: NotiColor.borderActive, fullWidth: true))
                    .accessibilityIdentifier("devices.done")
                }
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
                .padding(NotiMetrics.screenHorizontalPadding)
            }
        }
        .notiSheetChrome()
        .presentationDetents([.large])
        .task {
            async let devicesLoad: Void = appModel.loadLinkedDevices()
            requestNewCode()
            _ = await devicesLoad
            // Shows a device that links while the sheet is open, even when no silent push arrives.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, scenePhase == .active else { continue }
                await appModel.loadLinkedDevices()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                clearSensitiveCode()
            }
        }
        .onDisappear {
            clearSensitiveCode()
        }
        .alert(
            unlinkTarget.map { L10n.format("devices.unlinkConfirmTitle", $0.displayName) } ?? "",
            isPresented: Binding(
                get: { unlinkTarget != nil },
                set: { if !$0 { unlinkTarget = nil } }
            )
        ) {
            Button(L10n.string("action.cancel"), role: .cancel) {
                unlinkTarget = nil
            }
            Button(L10n.string("devices.unlink"), role: .destructive) {
                if let target = unlinkTarget {
                    unlinkTarget = nil
                    performUnlink(target)
                }
            }
        } message: {
            if let target = unlinkTarget {
                Text(
                    target.isCurrent
                        ? L10n.string("devices.unlinkConfirmBodySelf")
                        : L10n.string("devices.unlinkConfirmBodyOther")
                )
            }
        }
    }

    // MARK: - Header

    private var sheetHeader: some View {
        HStack(alignment: .center, spacing: NotiMetrics.spacingSM) {
            Text(L10n.string("devices.title"))
                .notiTitleStyle()
                .foregroundStyle(NotiColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                clearSensitiveCode()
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

    // MARK: - Pair Code Section

    private var pairCodeSection: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let isExpired = pairCode.map { $0.expiresAt <= now } ?? false
            let remaining = pairCode.map { max(0, Int($0.expiresAt.timeIntervalSince(now).rounded(.up))) } ?? 0

            VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                HStack(spacing: NotiMetrics.spacingSM) {
                    Text(L10n.string("devices.codeSection"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)

                    Spacer(minLength: NotiMetrics.spacingSM)

                    if let pairCode {
                        if isExpired {
                            NotiStatusBadge(
                                L10n.string("devices.expired"),
                                accent: NotiColor.statusYellow,
                                showsDot: true
                            )
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        } else {
                            Text(L10n.format("devices.expiresIn", formattedCountdown(remaining)))
                                .notiBadgeTextStyle()
                                .foregroundStyle(
                                    remaining <= 30 ? NotiColor.statusYellow : NotiColor.textSecondary
                                )
                                .accessibilityLabel(
                                    L10n.format("devices.expiresIn", formattedCountdown(remaining))
                                )
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        }
                        let _ = pairCode
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isExpired)

                VStack(alignment: .leading, spacing: NotiMetrics.spacingMD) {
                    codeDisplayBox(isExpired: isExpired, hairline: hairline)

                    if let codeError {
                        NotiErrorBanner(message: codeError) {
                            self.codeError = nil
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    Text(L10n.string("devices.codeHint"))
                        .font(.notiBody)
                        .foregroundStyle(NotiColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if isExpired || codeError != nil {
                        Button {
                            requestNewCode()
                        } label: {
                            HStack(spacing: NotiMetrics.spacingSM) {
                                if isLoadingCode {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(NotiColor.actionPrimaryFg)
                                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                                }
                                Text(L10n.string("devices.renew"))
                            }
                            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isLoadingCode)
                        }
                        .buttonStyle(.notiPrimary(chamfer: 0, fullWidth: true))
                        .disabled(isLoadingCode)
                        .accessibilityIdentifier("devices.renew")
                    } else if pairCode != nil {
                        Button {
                            requestNewCode()
                        } label: {
                            HStack(spacing: NotiMetrics.spacingSM) {
                                if isLoadingCode {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(NotiColor.textPrimary)
                                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                                }
                                Text(L10n.string("devices.renew"))
                            }
                            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isLoadingCode)
                        }
                        .buttonStyle(.notiOutlined(accent: NotiColor.textSecondary, borderColor: NotiColor.borderSubtle, fullWidth: true))
                        .disabled(isLoadingCode)
                        .accessibilityIdentifier("devices.renew")
                    }
                }
                .padding(NotiMetrics.cardPadding)
                .notiPanel(borderColor: isExpired ? NotiColor.statusYellow : NotiColor.borderSubtle)
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isExpired)
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: codeError != nil)
            }
        }
    }

    @ViewBuilder
    private func codeDisplayBox(isExpired: Bool, hairline: CGFloat) -> some View {
        let displayState: PairCodeDisplayState = {
            if let pairCode {
                return isExpired ? .expired(pairCode.code) : .active(pairCode.code)
            }
            return isLoadingCode ? .loading : .empty
        }()

        ZStack {
            switch displayState {
            case .active(let code), .expired(let code):
                Text(code)
                    .font(.notiPairCode)
                    .tracking(3.0)
                    .foregroundStyle(isExpired ? NotiColor.textMuted : NotiColor.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .privacySensitive()
                    .accessibilityIdentifier("devices.code")
                    .accessibilityLabel(L10n.format("a11y.pairCode", spokenCode(code)))
                    .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            case .loading:
                HStack(spacing: NotiMetrics.spacingSM) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(NotiColor.textSecondary)
                    Text(L10n.string("devices.loadingCode"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)
                }
                .accessibilityIdentifier("devices.code")
                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
            case .empty:
                Text("---- ----")
                    .font(.notiPairCode)
                    .tracking(3.0)
                    .foregroundStyle(NotiColor.textMuted)
                    .accessibilityIdentifier("devices.code")
                    .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 74)
        .padding(.horizontal, NotiMetrics.spacingMD)
        .background(Rectangle().fill(NotiColor.bgPrimary))
        .overlay(
            Rectangle().strokeBorder(
                isExpired ? NotiColor.statusYellow : NotiColor.borderActive,
                lineWidth: hairline
            )
        )
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: displayState)
    }

    // MARK: - Linked Devices Section

    private var linkedDevicesSection: some View {
        VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
            Text(L10n.string("devices.listSection"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            if appModel.linkedDevices.isEmpty {
                HStack(spacing: NotiMetrics.spacingSM) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(NotiColor.textSecondary)
                    Text(L10n.string("devices.listSection"))
                        .font(.notiBody)
                        .foregroundStyle(NotiColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(NotiMetrics.cardPadding)
                .notiPanel()
                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(spacing: NotiMetrics.spacingSM) {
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
                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
            }
        }
        .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.linkedDevices.isEmpty)
    }

    private func deviceRow(_ device: LinkedDevice, now: Date) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let canUnlink = appModel.linkedDevices.count > 1

        return HStack(spacing: NotiMetrics.spacingMD) {
            Image(systemName: platformSymbol(for: device.platform))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(NotiColor.textPrimary)
                .frame(width: 22, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: NotiMetrics.spacingSM) {
                    Text(device.displayName)
                        .font(.notiHeadline)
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
                .font(.notiMono)
                .foregroundStyle(NotiColor.textSecondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canUnlink {
                Button {
                    unlinkTarget = device
                } label: {
                    Text(L10n.string("devices.unlink"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.statusRed)
                        .padding(.horizontal, NotiMetrics.spacingSM)
                        .frame(minHeight: NotiMetrics.minHitTarget)
                        .background(Rectangle().fill(NotiColor.bgPrimary))
                        .overlay(Rectangle().strokeBorder(NotiColor.statusRed, lineWidth: hairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.notiPress())
                .disabled(isUnlinking)
                .accessibilityIdentifier("devices.unlink.\(device.platform)")
                .accessibilityLabel(L10n.format("a11y.unlinkDevice", device.displayName))
            }
        }
        .padding(.leading, NotiMetrics.cardPadding)
        .padding(.trailing, canUnlink ? NotiMetrics.spacingSM : NotiMetrics.cardPadding)
        .padding(.vertical, NotiMetrics.spacingSM)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(Rectangle().fill(NotiColor.bgPrimary))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("devices.row.\(device.platform)")
    }

    // MARK: - Actions

    private func requestNewCode() {
        codeTask?.cancel()
        isLoadingCode = true
        codeError = nil

        codeTask = Task {
            do {
                let code = try await appModel.requestPairCode()
                guard !Task.isCancelled else { return }
                pairCode = code
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                codeError = error.localizedDescription
            }
            isLoadingCode = false
        }
    }

    private func clearSensitiveCode() {
        codeTask?.cancel()
        codeTask = nil
        pairCode = nil
        codeError = nil
        isLoadingCode = false
    }

    private func performUnlink(_ device: LinkedDevice) {
        guard !isUnlinking else { return }
        isUnlinking = true
        Task {
            _ = await appModel.unlinkDevice(device.id)
            isUnlinking = false
        }
    }

    // MARK: - Formatting

    private func formattedCountdown(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }

    private func spokenCode(_ code: String) -> String {
        code.map { character in
            character == "-" ? "," : String(character)
        }.joined(separator: " ")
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

#if DEBUG
#Preview("Connect Device — Linked") {
    Color.black
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            ConnectDeviceSheet()
                .environment(AppModel.preview(empty: false))
        }
}

#Preview("Connect Device — Solo") {
    Color.black
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            ConnectDeviceSheet()
                .environment(AppModel.preview(empty: true))
        }
}
#endif
