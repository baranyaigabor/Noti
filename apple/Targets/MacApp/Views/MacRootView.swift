import NotiCore
import SwiftUI

/// 360 x 480 pt square macOS menu bar panel with 1 px `#222222` border.
/// All flows (detail, create, snooze, pairing, linked devices) render inline inside the panel.
/// Native alerts are used only for destructive confirmations (delete channel, unlink device).
struct MacRootView: View {
    enum Route: Equatable {
        case list
        case detail(String)
        case create
        case snooze(MacSnoozeTarget)
        case pair
        case devices
    }

    @Environment(AppModel.self) private var appModel
    @Environment(MacShell.self) private var macShell
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ListDisplayMode: Equatable {
        case empty
        case filterEmpty
        case list
    }

    @State private var route: Route
    @State private var expandedRowToken: String?
    @State private var deleteTargetChannel: LocalChannel?
    @State private var unlinkTargetDevice: LinkedDevice?

    private var listDisplayMode: ListDisplayMode {
        if appModel.channels.isEmpty { return .empty }
        if appModel.visibleChannels.isEmpty { return .filterEmpty }
        return .list
    }

    init(initialRoute: Route = .list) {
        _route = State(initialValue: initialRoute)
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        ZStack {
            routeContent
        }
        .frame(width: 360, height: 480)
        // Not inside the ZStack: a page that is leaving drops behind its siblings, so the opaque grid would hide it.
        .background(AmbientGridBackground())
        .clipped()
        .background(NotiColor.bgPrimary)
        .overlay(
            Rectangle()
                .strokeBorder(NotiColor.borderSubtle, lineWidth: hairline)
                .allowsHitTesting(false)
        )
        .preferredColorScheme(.dark)
        .tint(NotiColor.textPrimary)
        .onChange(of: macShell.isPanelOpen) { _, isOpen in
            if !isOpen, case .detail = route { leaveDetailAfterFade() }
        }
        .onChange(of: appModel.path) { _, newPath in
            if let token = newPath.last {
                navigate(to: .detail(token), animated: macShell.isPanelOpen)
            }
        }
        .onAppear {
            macShell.escapeHandler = { stepBack() }
            if let token = appModel.path.last {
                route = .detail(token)
            }
        }
        .alert(
            L10n.string("delete.confirmTitle"),
            isPresented: Binding(
                get: { deleteTargetChannel != nil },
                set: { if !$0 { deleteTargetChannel = nil } }
            )
        ) {
            Button(L10n.string("action.cancel"), role: .cancel) {
                deleteTargetChannel = nil
            }
            Button(L10n.string("action.delete"), role: .destructive) {
                if let target = deleteTargetChannel {
                    deleteTargetChannel = nil
                    Task {
                        let deleted = await appModel.deleteChannel(target.hookToken)
                        if deleted, case .detail(let current) = route, current == target.hookToken {
                            goHome()
                        }
                    }
                }
            }
        } message: {
            Text(L10n.string("delete.confirmBody"))
        }
        .alert(
            unlinkTargetDevice.map { L10n.format("devices.unlinkConfirmTitle", $0.displayName) } ?? "",
            isPresented: Binding(
                get: { unlinkTargetDevice != nil },
                set: { if !$0 { unlinkTargetDevice = nil } }
            )
        ) {
            Button(L10n.string("action.cancel"), role: .cancel) {
                unlinkTargetDevice = nil
            }
            Button(L10n.string("devices.unlink"), role: .destructive) {
                if let target = unlinkTargetDevice {
                    unlinkTargetDevice = nil
                    Task {
                        let removed = await appModel.unlinkDevice(target.id)
                        if removed && target.isCurrent {
                            goHome()
                        }
                    }
                }
            }
        } message: {
            if let target = unlinkTargetDevice {
                Text(
                    target.isCurrent
                        ? L10n.string("devices.unlinkConfirmBodySelf")
                        : L10n.string("devices.unlinkConfirmBodyOther")
                )
            }
        }
    }

    // MARK: - Route Content

    @ViewBuilder
    private var routeContent: some View {
        switch route {
        case .list:
            listContent
                .transition(NotiMotion.routeRoot(reduceMotion: reduceMotion))

        case .detail(let hookToken):
            MacDetailView(
                hookToken: hookToken,
                onBack: { goHome() },
                onRequestDelete: { channel in
                    deleteTargetChannel = channel
                }
            )
            .transition(NotiMotion.routePage(reduceMotion: reduceMotion))

        case .create:
            MacCreatePanel(onDone: { goHome() })
                .transition(NotiMotion.routePage(reduceMotion: reduceMotion))

        case .snooze(let target):
            MacSnoozePanel(
                target: target,
                currentUntil: currentSnoozeUntil(for: target),
                onSelect: { preset in
                    Task {
                        switch target {
                        case .global:
                            await appModel.setGlobalSnooze(preset)
                        case .channel(let ch):
                            await appModel.setSnooze(preset, for: ch.hookToken)
                        }
                    }
                },
                onBack: { goHome() }
            )
            .transition(NotiMotion.routePage(reduceMotion: reduceMotion))

        case .pair:
            MacPairPanel(
                onLinked: { goHome() },
                onBack: { goHome() }
            )
            .transition(NotiMotion.routePage(reduceMotion: reduceMotion))

        case .devices:
            MacDevicesPanel(
                onOpenPair: { navigate(to: .pair) },
                onRequestUnlink: { device in
                    unlinkTargetDevice = device
                },
                onBack: { goHome() }
            )
            .transition(NotiMotion.routePage(reduceMotion: reduceMotion))
        }
    }

    // MARK: - Main List View

    private var listContent: some View {
        VStack(spacing: 0) {
            header
            NotiHairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if appModel.notificationsDenied {
                        NotiNotificationsDeniedBanner {
                            appModel.openNotificationSettings()
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    if let errorMessage = appModel.errorMessage {
                        NotiErrorBanner(message: errorMessage) {
                            appModel.errorMessage = nil
                        }
                        .transition(NotiMotion.banner(reduceMotion: reduceMotion))
                    }

                    summaryBar

                    Group {
                        switch listDisplayMode {
                        case .empty:
                            emptyState
                                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                        case .filterEmpty:
                            filterEmptyState
                                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                        case .list:
                            channelList
                                .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                        }
                    }
                    .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: listDisplayMode)
                }
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.notificationsDenied)
                .animation(NotiMotion.swap(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
                .padding(12)
            }

            NotiHairlineDivider()
            footer
        }
    }

    // MARK: - Header

    private var header: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                NotiLogoView(color: NotiColor.textPrimary)
                    .frame(width: 16, height: 15)

                Text(L10n.string("app.name"))
                    .font(.custom(NotiFonts.chakraPetchBold, size: 15))
                    .tracking(NotiTracking.brand)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textPrimary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            globalSnoozeButton(hairline: hairline)

            Button {
                expandedRowToken = nil
                navigate(to: .create)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(NotiColor.actionPrimaryFg)
                    .frame(width: NotiMetrics.macHitTarget, height: NotiMetrics.macHitTarget)
                    .background(Rectangle().fill(NotiColor.actionPrimaryBg))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress(.solidFill))
            .accessibilityIdentifier("list.add")
            .accessibilityLabel(L10n.string("a11y.addChannel"))
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(NotiColor.bgPrimary)
    }

    private func globalSnoozeButton(hairline: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let isActive = SnoozeCalculator.isActive(appModel.globalSnoozeUntil, now: context.date)
            let remaining = appModel.globalSnoozeUntil.map {
                SnoozeCalculator.remainingText($0, now: context.date)
            }

            Button {
                expandedRowToken = nil
                navigate(to: .snooze(.global))
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isActive ? "bell.slash.fill" : "bell.slash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isActive ? NotiColor.statusYellow : NotiColor.textPrimary)

                    if isActive, let remaining {
                        Text(remaining)
                            .notiBadgeTextStyle()
                            .foregroundStyle(NotiColor.statusYellow)
                            .lineLimit(1)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, isActive ? 8 : 0)
                .frame(minWidth: NotiMetrics.macHitTarget, minHeight: NotiMetrics.macHitTarget)
                .background(
                    Rectangle().fill(
                        isActive
                            ? NotiColor.statusYellow.opacity(NotiMetrics.badgeBackgroundOpacity)
                            : NotiColor.bgElevated
                    )
                )
                .overlay(
                    Rectangle().strokeBorder(
                        isActive ? NotiColor.statusYellow : NotiColor.borderSubtle,
                        lineWidth: hairline
                    )
                )
                .contentShape(Rectangle())
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isActive)
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("list.globalSnooze")
            .accessibilityLabel(
                isActive && remaining != nil
                    ? L10n.format("a11y.globalSnoozeActive", remaining ?? "")
                    : L10n.string("a11y.globalSnooze")
            )
        }
    }

    // MARK: - 24h Summary Bar

    private var summaryBar: some View {
        HStack(spacing: 8) {
            Text(L10n.string("summary.24h"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.textSecondary)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                summaryCounterButton(level: .red, filter: .red, count: appModel.summary.red, identifier: "summary.red")
                summaryCounterButton(level: .yellow, filter: .yellow, count: appModel.summary.yellow, identifier: "summary.yellow")
                summaryCounterButton(level: .green, filter: .green, count: appModel.summary.green, identifier: "summary.green")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .notiPanel()
    }

    private func summaryCounterButton(
        level: AlertLevel,
        filter: SummaryFilter,
        count: Int,
        identifier: String
    ) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isSelected = appModel.filter == filter
        let accent = NotiColor.level(level)

        return Button {
            withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                appModel.toggleFilter(filter)
            }
        } label: {
            HStack(spacing: 5) {
                NotiStatusDot(level: level, size: 7)
                Text("\(count)")
                    .font(.custom(NotiFonts.jetBrainsMonoBold, size: 13).monospacedDigit())
                    .foregroundStyle(isSelected ? accent : NotiColor.textPrimary)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: count)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 42, minHeight: NotiMetrics.macHitTarget)
            .background(
                Rectangle().fill(isSelected ? NotiColor.levelBackground(level) : Color.clear)
            )
            .overlay(
                Rectangle().strokeBorder(isSelected ? accent : Color.clear, lineWidth: hairline)
            )
            .contentShape(Rectangle())
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSelected)
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(NotiStatusAccessibility.filterLabel(for: level, count: count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Channel List

    private var channelList: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            LazyVStack(spacing: 6) {
                ForEach(appModel.visibleChannels) { channel in
                    MacChannelRowView(
                        channel: channel,
                        now: context.date,
                        isMenuExpanded: expandedRowToken == channel.hookToken,
                        onToggleMenu: {
                            withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                                expandedRowToken = expandedRowToken == channel.hookToken ? nil : channel.hookToken
                            }
                        },
                        onOpen: {
                            expandedRowToken = nil
                            appModel.path = [channel.hookToken]
                            navigate(to: .detail(channel.hookToken))
                        },
                        onSendTest: {
                            Task {
                                do {
                                    try await appModel.sendTest(to: channel)
                                } catch {
                                    appModel.errorMessage = error.localizedDescription
                                }
                            }
                        },
                        onSnooze: {
                            expandedRowToken = nil
                            navigate(to: .snooze(.channel(channel)))
                        },
                        onDelete: {
                            expandedRowToken = nil
                            deleteTargetChannel = channel
                        }
                    )
                    .transition(NotiMotion.contentSwap(reduceMotion: reduceMotion))
                }
            }
            .animation(
                NotiMotion.list(reduceMotion: reduceMotion),
                value: appModel.visibleChannels.map(\.hookToken)
            )
        }
    }

    // MARK: - Empty States

    private var emptyState: some View {
        VStack(spacing: 14) {
            NotiLogoView(color: NotiColor.textPrimary)
                .frame(width: 34, height: 31)

            VStack(spacing: 6) {
                Text(L10n.string("empty.title"))
                    .font(.custom(NotiFonts.chakraPetchSemiBold, size: 15))
                    .tracking(NotiTracking.title)
                    .foregroundStyle(NotiColor.textPrimary)

                Text(L10n.string("empty.subtitle"))
                    .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                    .foregroundStyle(NotiColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                navigate(to: .create)
            } label: {
                Text(L10n.string("action.newChannel"))
            }
            .buttonStyle(NotiMacPrimaryButtonStyle(fullWidth: true, height: 34))
            .accessibilityIdentifier("empty.add")
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .notiPanel(chamfer: NotiMetrics.chamfer)
        .padding(.top, 18)
    }

    private var filterEmptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("filter.empty"))
                .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                .foregroundStyle(NotiColor.textSecondary)

            Button {
                withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                    appModel.filter = .all
                }
            } label: {
                Text(L10n.string("filter.clear"))
            }
            .buttonStyle(NotiMacOutlinedButtonStyle(accent: NotiColor.textPrimary, borderColor: NotiColor.borderActive))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .notiPanel()
    }

    // MARK: - Footer

    private var footer: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return HStack(spacing: 6) {
            Button {
                expandedRowToken = nil
                navigate(to: appModel.isLinked ? .devices : .pair)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "iphone")
                        .font(.system(size: 11, weight: .semibold))
                    Text(
                        appModel.isLinked
                            ? L10n.format("mac.footer.devices", appModel.linkedDevices.count)
                            : L10n.string("mac.footer.connect")
                    )
                    .notiBadgeTextStyle()
                    .lineLimit(1)
                }
                .foregroundStyle(NotiColor.textPrimary)
                .padding(.horizontal, 6)
                .frame(minHeight: NotiMetrics.macHitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("mac.footer.devices")

            Spacer(minLength: 4)

            Button {
                macShell.launchAtLogin.toggle()
            } label: {
                HStack(spacing: 5) {
                    ZStack {
                        Rectangle()
                            .fill(macShell.launchAtLogin ? NotiColor.textPrimary : Color.clear)
                            .frame(width: 11, height: 11)
                            .overlay(
                                Rectangle().strokeBorder(
                                    macShell.launchAtLogin ? NotiColor.textPrimary : NotiColor.textMuted,
                                    lineWidth: hairline
                                )
                            )
                        if macShell.launchAtLogin {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(NotiColor.actionPrimaryFg)
                                .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                        }
                    }

                    Text(L10n.string("mac.footer.login"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(macShell.launchAtLogin ? NotiColor.textPrimary : NotiColor.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .frame(minHeight: NotiMetrics.macHitTarget)
                .contentShape(Rectangle())
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: macShell.launchAtLogin)
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("mac.footer.login")
            .accessibilityLabel(L10n.string("mac.footer.loginA11y"))
            .accessibilityAddTraits(macShell.launchAtLogin ? .isSelected : [])

            Rectangle()
                .fill(NotiColor.borderSubtle)
                .frame(width: hairline, height: 14)
                .accessibilityHidden(true)

            Button {
                macShell.quit()
            } label: {
                Text(L10n.string("mac.footer.quit"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textSecondary)
                    .padding(.horizontal, 6)
                    .frame(minHeight: NotiMetrics.macHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
            .accessibilityIdentifier("mac.footer.quit")
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(NotiColor.bgElevated)
    }

    // MARK: - Helpers

    private func navigate(to destination: Route, animated: Bool = true) {
        if animated {
            withAnimation(NotiMotion.route(reduceMotion: reduceMotion)) {
                route = destination
            }
        } else {
            route = destination
        }
    }

    /// The panel closed on a channel. The channel stays drawn while the panel fades, so the list does not flash.
    /// `MacDetailView` stops reading events as soon as the panel is closed.
    private func leaveDetailAfterFade() {
        appModel.path = []
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !macShell.isPanelOpen, case .detail = route { goHome(animated: false) }
        }
    }

    private func goHome(animated: Bool = true) {
        if animated {
            withAnimation(NotiMotion.route(reduceMotion: reduceMotion)) {
                route = .list
            }
        } else {
            route = .list
        }
        if !appModel.path.isEmpty {
            appModel.path = []
        }
    }

    /// Esc: one step back. Returns false on the plain list, where Esc closes the panel.
    private func stepBack() -> Bool {
        if route != .list {
            goHome()
            return true
        }
        if expandedRowToken != nil {
            withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                expandedRowToken = nil
            }
            return true
        }
        return false
    }

    private func currentSnoozeUntil(for target: MacSnoozeTarget) -> Date? {
        switch target {
        case .global:
            return appModel.globalSnoozeUntil
        case .channel(let ch):
            return appModel.channels.first(where: { $0.hookToken == ch.hookToken })?.snoozedUntil ?? ch.snoozedUntil
        }
    }
}

#if DEBUG
#Preview("Mac Panel — Filled") {
    let model = AppModel.preview(empty: false)
    let shell = MacShell(model: model)
    return MacRootView()
        .environment(model)
        .environment(shell)
}

#Preview("Mac Panel — Empty") {
    let model = AppModel.preview(empty: true)
    let shell = MacShell(model: model)
    return MacRootView()
        .environment(model)
        .environment(shell)
}

#Preview("Mac Panel — Pair") {
    let model = AppModel.preview(empty: true)
    let shell = MacShell(model: model)
    return MacRootView(initialRoute: .pair)
        .environment(model)
        .environment(shell)
}
#endif
