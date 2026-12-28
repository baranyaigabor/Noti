import NotiCore
import SwiftUI

/// watchOS root view: automatic iPhone pairing screen, compact 24h summary with filters,
/// global snooze, and Digital Crown scrollable channel list on pure OLED black.
struct WatchRootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(WatchPairing.self) private var watchPairing
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ListDisplayMode: Equatable {
        case empty
        case filterEmpty
        case list
    }

    @State private var showingGlobalSnooze = false

    private var listDisplayMode: ListDisplayMode {
        if appModel.channels.isEmpty { return .empty }
        if appModel.visibleChannels.isEmpty { return .filterEmpty }
        return .list
    }

    var body: some View {
        @Bindable var model = appModel

        Group {
            if watchPairing.state == .linked {
                if showingGlobalSnooze {
                    WatchSnoozeView(onBack: {
                        withAnimation(NotiMotion.state(reduceMotion: reduceMotion)) {
                            showingGlobalSnooze = false
                        }
                    })
                    .transition(.opacity)
                } else {
                    NavigationStack(path: $model.path) {
                        mainList
                            .navigationDestination(for: String.self) { hookToken in
                                WatchChannelDetailView(hookToken: hookToken)
                            }
                    }
                    .transition(.opacity)
                }
            } else {
                pairingScreen
                    .transition(.opacity)
            }
        }
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: watchPairing.state == .linked)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: showingGlobalSnooze)
        .background(NotiColor.bgPrimary.ignoresSafeArea())
        .tint(NotiColor.textPrimary)
    }

    // MARK: - Pairing Screen

    private var pairingScreen: some View {
        ScrollView {
            VStack(spacing: 12) {
                NotiLogoView(color: NotiColor.textPrimary)
                    .frame(width: 28, height: 26)
                    .padding(.top, 8)

                switch watchPairing.state {
                case .checking:
                    ProgressView()
                        .tint(NotiColor.textSecondary)
                    Text(L10n.string("watch.pair.checking"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("watch.pair.status")

                case .waitingForPhone:
                    Text(L10n.string("watch.pair.waiting"))
                        .font(.custom(NotiFonts.chakraPetchSemiBold, size: 14))
                        .tracking(NotiTracking.title)
                        .foregroundStyle(NotiColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("watch.pair.status")

                    Text(L10n.string("watch.pair.waitingHint"))
                        .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                        .foregroundStyle(NotiColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                case .linking:
                    ProgressView()
                        .tint(NotiColor.textPrimary)
                    Text(L10n.string("watch.pair.linking"))
                        .notiBadgeTextStyle()
                        .foregroundStyle(NotiColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("watch.pair.status")

                case .failed(let message):
                    let headerText = L10n.string("watch.pair.failed")
                    let hasDetail = message.caseInsensitiveCompare(headerText) != .orderedSame

                    HStack(spacing: 6) {
                        NotiStatusDot(color: NotiColor.statusRed, size: 6)
                        Text(headerText)
                            .notiBadgeTextStyle()
                            .foregroundStyle(NotiColor.statusRed)
                    }
                    .accessibilityIdentifier(hasDetail ? "" : "watch.pair.status")

                    if hasDetail {
                        Text(message)
                            .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                            .foregroundStyle(NotiColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("watch.pair.status")
                    }

                    Button {
                        watchPairing.retry()
                    } label: {
                        Text(L10n.string("watch.pair.retry"))
                            .font(.custom(NotiFonts.chakraPetchBold, size: 13))
                            .tracking(NotiTracking.button)
                            .foregroundStyle(NotiColor.actionPrimaryFg)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Rectangle().fill(NotiColor.actionPrimaryBg))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.notiPress(.solidFill))
                    .accessibilityIdentifier("watch.pair.retry")

                case .linked:
                    EmptyView()
                }
            }
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: watchPairing.state)
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
        }
        .background(NotiColor.bgPrimary.ignoresSafeArea())
    }

    // MARK: - Main List

    private var mainList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                headerRow
                summaryFilterRow

                if let errorMessage = appModel.errorMessage {
                    watchErrorBanner(errorMessage)
                        .transition(.opacity)
                }

                Group {
                    switch listDisplayMode {
                    case .empty:
                        emptyState
                            .transition(.opacity)
                    case .filterEmpty:
                        filterEmptyState
                            .transition(.opacity)
                    case .list:
                        channelRows
                            .transition(.opacity)
                    }
                }
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: listDisplayMode)
            }
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: appModel.errorMessage != nil)
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .background(NotiColor.bgPrimary.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var headerRow: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return TimelineView(.periodic(from: .now, by: 30)) { context in
            let isSnoozed = SnoozeCalculator.isActive(appModel.globalSnoozeUntil, now: context.date)
            let remaining = appModel.globalSnoozeUntil.map {
                SnoozeCalculator.remainingText($0, now: context.date)
            }

            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    NotiLogoView(color: NotiColor.textPrimary)
                        .frame(width: 14, height: 13)
                    Text(L10n.string("app.name"))
                        .font(.custom(NotiFonts.chakraPetchBold, size: 14))
                        .tracking(1.4)
                        .foregroundStyle(NotiColor.textPrimary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 4)

                Button {
                    withAnimation(NotiMotion.state(reduceMotion: reduceMotion)) {
                        showingGlobalSnooze = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isSnoozed ? "bell.slash.fill" : "bell.slash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isSnoozed ? NotiColor.statusYellow : NotiColor.textPrimary)

                        if isSnoozed, let remaining {
                            Text(remaining)
                                .font(.custom(NotiFonts.jetBrainsMonoMedium, size: 10).monospacedDigit())
                                .foregroundStyle(NotiColor.statusYellow)
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, isSnoozed ? 6 : 8)
                    .frame(minWidth: 32, minHeight: 30)
                    .background(
                        Rectangle().fill(
                            isSnoozed
                                ? NotiColor.statusYellow.opacity(NotiMetrics.badgeBackgroundOpacity)
                                : NotiColor.bgElevated
                        )
                    )
                    .overlay(
                        Rectangle().strokeBorder(
                            isSnoozed ? NotiColor.statusYellow : NotiColor.borderSubtle,
                            lineWidth: hairline
                        )
                    )
                    .contentShape(Rectangle())
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSnoozed)
                }
                .buttonStyle(.notiPress())
                .accessibilityIdentifier("list.globalSnooze")
                .accessibilityLabel(
                    isSnoozed && remaining != nil
                        ? L10n.format("a11y.globalSnoozeActive", remaining ?? "")
                        : L10n.string("a11y.globalSnooze")
                )
            }
        }
    }

    private var summaryFilterRow: some View {
        HStack(spacing: 4) {
            summaryChip(level: .red, filter: .red, count: appModel.summary.red, id: "summary.red")
            summaryChip(level: .yellow, filter: .yellow, count: appModel.summary.yellow, id: "summary.yellow")
            summaryChip(level: .green, filter: .green, count: appModel.summary.green, id: "summary.green")
        }
    }

    private func summaryChip(level: AlertLevel, filter: SummaryFilter, count: Int, id: String) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isSelected = appModel.filter == filter
        let accent = NotiColor.level(level)

        return Button {
            withAnimation(NotiMotion.state(reduceMotion: reduceMotion)) {
                appModel.toggleFilter(filter)
            }
        } label: {
            HStack(spacing: 4) {
                NotiStatusDot(level: level, size: 6)
                Text("\(count)")
                    .font(.custom(NotiFonts.jetBrainsMonoBold, size: 13).monospacedDigit())
                    .foregroundStyle(isSelected ? accent : NotiColor.textPrimary)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: count)
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(
                Rectangle().fill(isSelected ? NotiColor.levelBackground(level) : NotiColor.bgElevated)
            )
            .overlay(
                Rectangle().strokeBorder(isSelected ? accent : NotiColor.borderSubtle, lineWidth: hairline)
            )
            .contentShape(Rectangle())
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSelected)
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier(id)
        .accessibilityLabel(NotiStatusAccessibility.filterLabel(for: level, count: count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var channelRows: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            LazyVStack(spacing: 6) {
                ForEach(appModel.visibleChannels) { channel in
                    watchChannelRow(channel, now: context.date)
                        .transition(.opacity)
                }
            }
            .animation(
                NotiMotion.state(reduceMotion: reduceMotion),
                value: appModel.visibleChannels.map(\.hookToken)
            )
        }
    }

    private func watchChannelRow(_ channel: LocalChannel, now: Date) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isSnoozed = channel.isSnoozed(at: now)
        let subtitle = channel.lastMessage?.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            appModel.path.append(channel.hookToken)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                NotiStatusDot(status: channel.lastLevel, size: 7)
                    .padding(.top, 5)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(channel.name)
                            .font(.custom(NotiFonts.chakraPetchSemiBold, size: 14))
                            .foregroundStyle(NotiColor.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        if isSnoozed {
                            Image(systemName: "bell.slash.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(NotiColor.statusYellow)
                                .accessibilityHidden(true)
                                .transition(.opacity)
                        }
                    }
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSnoozed)

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.custom(NotiFonts.chakraPetchRegular, size: 12))
                            .foregroundStyle(NotiColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Rectangle().fill(NotiColor.bgElevated))
            .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier("channel.row.\(channel.name)")
        .accessibilityLabel(watchRowAccessibilityLabel(channel, isSnoozed: isSnoozed, subtitle: subtitle))
    }

    private var emptyState: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(spacing: 6) {
            Text(L10n.string("watch.empty.title"))
                .font(.custom(NotiFonts.chakraPetchSemiBold, size: 13))
                .tracking(NotiTracking.title)
                .foregroundStyle(NotiColor.textPrimary)

            Text(L10n.string("watch.empty.subtitle"))
                .font(.custom(NotiFonts.chakraPetchRegular, size: 11))
                .foregroundStyle(NotiColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
    }

    private var filterEmptyState: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return VStack(spacing: 8) {
            Text(L10n.string("filter.empty"))
                .font(.custom(NotiFonts.chakraPetchRegular, size: 11))
                .foregroundStyle(NotiColor.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                withAnimation(NotiMotion.state(reduceMotion: reduceMotion)) {
                    appModel.filter = .all
                }
            } label: {
                Text(L10n.string("filter.clear"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Rectangle().fill(NotiColor.bgPrimary))
                    .overlay(Rectangle().strokeBorder(NotiColor.borderActive, lineWidth: hairline))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
    }

    private func watchErrorBanner(_ message: String) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return HStack(spacing: 6) {
            NotiStatusDot(color: NotiColor.statusRed, size: 6)
            Text(message)
                .font(.custom(NotiFonts.chakraPetchRegular, size: 11))
                .foregroundStyle(NotiColor.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(Rectangle().fill(NotiColor.statusRed.opacity(NotiMetrics.badgeBackgroundOpacity)))
        .overlay(Rectangle().strokeBorder(NotiColor.statusRed, lineWidth: hairline))
        .onTapGesture {
            appModel.errorMessage = nil
        }
    }

    private func watchRowAccessibilityLabel(_ channel: LocalChannel, isSnoozed: Bool, subtitle: String?) -> String {
        var parts = [
            NotiStatusAccessibility.label(for: channel.lastLevel),
            channel.name
        ]
        if let subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if isSnoozed, let until = channel.snoozedUntil {
            parts.append("\(L10n.string("action.snooze")) \(SnoozeCalculator.untilText(until, timeZone: .current))")
        }
        return parts.joined(separator: ", ")
    }
}

#if DEBUG
#Preview("Watch — Pairing") {
    let model = AppModel.preview(empty: true)
    let pairing = WatchPairing(model: model, usesWatchConnectivity: false)
    return WatchRootView()
        .environment(model)
        .environment(pairing)
}

#Preview("Watch — Filled") {
    let model = AppModel.preview(empty: false)
    let pairing = WatchPairing(model: model, usesWatchConnectivity: false)
    return WatchRootView()
        .environment(model)
        .environment(pairing)
}
#endif
