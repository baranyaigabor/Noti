import NotiCore
import SwiftUI

/// Main screen: custom Noti brand header, 24h summary filter bar, channel list,
/// empty / filter-empty states, global snooze, and create channel flow.
struct ChannelListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ListDisplayMode: Equatable {
        case empty
        case filterEmpty
        case list
    }

    private var listDisplayMode: ListDisplayMode {
        if appModel.channels.isEmpty { return .empty }
        if appModel.visibleChannels.isEmpty { return .filterEmpty }
        return .list
    }

    @State private var openSwipeToken: String?
    @State private var showingCreateSheet = false
    @State private var showingDevicesSheet = false
    @State private var showingGlobalSnooze = false
    @State private var snoozeTargetChannel: LocalChannel?
    @State private var deleteTargetChannel: LocalChannel?

    var body: some View {
        ZStack {
            AmbientGridBackground()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                NotiHairlineDivider()

                ScrollView {
                    VStack(alignment: .leading, spacing: NotiMetrics.spacingMD) {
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
                    .padding(.horizontal, NotiMetrics.screenHorizontalPadding)
                    .padding(.top, NotiMetrics.spacingMD)
                    .padding(.bottom, NotiMetrics.spacingXL)
                }
                .refreshable {
                    await appModel.refresh()
                }
                .onTapGesture {
                    if openSwipeToken != nil {
                        openSwipeToken = nil
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingCreateSheet) {
            CreateChannelSheet()
        }
        .sheet(isPresented: $showingDevicesSheet) {
            ConnectDeviceSheet()
        }
        .sheet(isPresented: $showingGlobalSnooze) {
            SnoozePickerSheet(
                title: L10n.string("snooze.globalTitle"),
                subtitle: nil,
                currentUntil: appModel.globalSnoozeUntil,
                identifierPrefix: "globalSnooze"
            ) { preset in
                Task {
                    await appModel.setGlobalSnooze(preset)
                }
            }
        }
        .sheet(item: $snoozeTargetChannel) { channel in
            SnoozePickerSheet(
                title: L10n.string("snooze.channelTitle"),
                subtitle: channel.name,
                currentUntil: channel.snoozedUntil,
                identifierPrefix: "channelSnooze"
            ) { preset in
                Task {
                    await appModel.setSnooze(preset, for: channel.hookToken)
                }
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
                        _ = await appModel.deleteChannel(target.hookToken)
                    }
                }
            }
        } message: {
            Text(L10n.string("delete.confirmBody"))
        }
    }

    // MARK: - Custom Brand Header

    private var header: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        return HStack(spacing: NotiMetrics.spacingSM) {
            HStack(spacing: NotiMetrics.spacingSM) {
                NotiLogoView(color: NotiColor.textPrimary)
                    .frame(width: 20, height: 18)

                Text(L10n.string("app.name"))
                    .notiBrandStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: NotiMetrics.spacingSM)

            HStack(spacing: 6) {
                devicesButton(hairline: hairline)
                globalSnoozeButton(hairline: hairline)

                Button {
                    openSwipeToken = nil
                    showingCreateSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(NotiColor.actionPrimaryFg)
                        .frame(width: NotiMetrics.minHitTarget, height: NotiMetrics.minHitTarget)
                        .background(Rectangle().fill(NotiColor.actionPrimaryBg))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.notiPress(.solidFill))
                .accessibilityIdentifier("list.add")
                .accessibilityLabel(L10n.string("a11y.addChannel"))
            }
        }
        .padding(.horizontal, NotiMetrics.screenHorizontalPadding)
        .padding(.vertical, NotiMetrics.spacingSM)
        .background(NotiColor.bgPrimary)
    }

    private func devicesButton(hairline: CGFloat) -> some View {
        Button {
            openSwipeToken = nil
            showingDevicesSheet = true
        } label: {
            Image(systemName: "laptopcomputer.and.iphone")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NotiColor.textPrimary)
                .frame(width: NotiMetrics.minHitTarget, height: NotiMetrics.minHitTarget)
                .background(Rectangle().fill(NotiColor.bgElevated))
                .overlay(
                    Rectangle().strokeBorder(
                        appModel.isLinked ? NotiColor.borderActive : NotiColor.borderSubtle,
                        lineWidth: hairline
                    )
                )
                .contentShape(Rectangle())
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: appModel.isLinked)
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier("list.devices")
        .accessibilityLabel(
            appModel.isLinked
                ? L10n.format("a11y.devicesLinked", appModel.linkedDevices.count)
                : L10n.string("a11y.devices")
        )
    }

    private func globalSnoozeButton(hairline: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let isActive = SnoozeCalculator.isActive(appModel.globalSnoozeUntil, now: context.date)
            let remaining = appModel.globalSnoozeUntil.map {
                SnoozeCalculator.remainingText($0, now: context.date)
            }

            Button {
                openSwipeToken = nil
                showingGlobalSnooze = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isActive ? "bell.slash.fill" : "bell.slash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isActive ? NotiColor.statusYellow : NotiColor.textPrimary)

                    if isActive, let remaining {
                        Text(remaining)
                            .notiBadgeTextStyle()
                            .foregroundStyle(NotiColor.statusYellow)
                            .lineLimit(1)
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, isActive ? NotiMetrics.spacingMD : NotiMetrics.spacingSM)
                .frame(minWidth: NotiMetrics.minHitTarget, minHeight: NotiMetrics.minHitTarget)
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
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                    summaryTitle
                    summaryCounters
                }
            } else {
                HStack(spacing: NotiMetrics.spacingSM) {
                    summaryTitle
                    Spacer(minLength: NotiMetrics.spacingSM)
                    summaryCounters
                }
            }
        }
        .padding(.horizontal, NotiMetrics.spacingMD)
        .padding(.vertical, NotiMetrics.spacingSM)
        .notiPanel()
        .contentShape(Rectangle())
        .onTapGesture {
            if openSwipeToken != nil {
                openSwipeToken = nil
            }
        }
    }

    private var summaryTitle: some View {
        Text(L10n.string("summary.24h"))
            .notiBadgeTextStyle()
            .foregroundStyle(NotiColor.textSecondary)
            .lineLimit(1)
    }

    private var summaryCounters: some View {
        HStack(spacing: NotiMetrics.spacingSM) {
            summaryCounterButton(
                level: .red,
                filter: .red,
                count: appModel.summary.red,
                identifier: "summary.red"
            )
            summaryCounterButton(
                level: .yellow,
                filter: .yellow,
                count: appModel.summary.yellow,
                identifier: "summary.yellow"
            )
            summaryCounterButton(
                level: .green,
                filter: .green,
                count: appModel.summary.green,
                identifier: "summary.green"
            )
        }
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
            if openSwipeToken != nil {
                openSwipeToken = nil
                return
            }
            withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                appModel.toggleFilter(filter)
            }
        } label: {
            HStack(spacing: 6) {
                NotiStatusDot(level: level)
                Text("\(count)")
                    .font(.notiCounter)
                    .foregroundStyle(isSelected ? accent : NotiColor.textPrimary)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(NotiMotion.state(reduceMotion: reduceMotion), value: count)
            }
            .padding(.horizontal, NotiMetrics.spacingSM)
            .frame(minWidth: NotiMetrics.minHitTarget, minHeight: NotiMetrics.minHitTarget)
            .background(
                Rectangle().fill(
                    isSelected ? NotiColor.levelBackground(level) : Color.clear
                )
            )
            .overlay(
                Rectangle().strokeBorder(
                    isSelected ? accent : Color.clear,
                    lineWidth: hairline
                )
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
            LazyVStack(spacing: NotiMetrics.spacingSM) {
                ForEach(appModel.visibleChannels) { channel in
                    ChannelRowView(
                        channel: channel,
                        now: context.date,
                        openSwipeToken: $openSwipeToken,
                        onTap: {
                            appModel.path.append(channel.hookToken)
                        },
                        onSnooze: {
                            snoozeTargetChannel = channel
                        },
                        onDelete: {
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
        VStack(spacing: NotiMetrics.spacingLG) {
            NotiLogoView(color: NotiColor.textPrimary)
                .frame(width: 48, height: 44)

            VStack(spacing: NotiMetrics.spacingSM) {
                Text(L10n.string("empty.title"))
                    .notiTitleStyle()
                    .foregroundStyle(NotiColor.textPrimary)
                    .multilineTextAlignment(.center)

                Text(L10n.string("empty.subtitle"))
                    .font(.notiBody)
                    .foregroundStyle(NotiColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                showingCreateSheet = true
            } label: {
                Text(L10n.string("action.newChannel"))
            }
            .buttonStyle(.notiPrimary(fullWidth: true))
            .accessibilityIdentifier("empty.add")
        }
        .padding(NotiMetrics.spacingXL)
        .frame(maxWidth: .infinity)
        .notiPanel(chamfer: NotiMetrics.chamfer)
        .padding(.top, NotiMetrics.spacingXL)
    }

    private var filterEmptyState: some View {
        VStack(alignment: .leading, spacing: NotiMetrics.spacingMD) {
            Text(L10n.string("filter.empty"))
                .font(.notiBody)
                .foregroundStyle(NotiColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                withAnimation(NotiMotion.list(reduceMotion: reduceMotion)) {
                    appModel.filter = .all
                }
            } label: {
                Text(L10n.string("filter.clear"))
            }
            .buttonStyle(.notiOutlined(accent: NotiColor.textPrimary, borderColor: NotiColor.borderActive))
        }
        .padding(NotiMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .notiPanel()
    }
}

#if DEBUG
#Preview("Channel List — Filled") {
    NavigationStack {
        ChannelListView()
    }
    .environment(AppModel.preview(empty: false))
    .preferredColorScheme(.dark)
}

#Preview("Channel List — Empty") {
    NavigationStack {
        ChannelListView()
    }
    .environment(AppModel.preview(empty: true))
    .preferredColorScheme(.dark)
}
#endif
