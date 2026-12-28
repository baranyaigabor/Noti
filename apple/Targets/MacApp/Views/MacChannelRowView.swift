import NotiCore
import SwiftUI

/// Single channel card for the 360 pt macOS menu bar panel.
/// Supports hover state, one-click copy, inline hover action bar (no glassy popover), and right-click context menu.
struct MacChannelRowView: View {
    let channel: LocalChannel
    let now: Date
    let isMenuExpanded: Bool
    let onToggleMenu: () -> Void
    let onOpen: () -> Void
    let onSendTest: () -> Void
    let onSnooze: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var copyFeedback = CopyFeedbackState()
    @State private var isSendingTest = false
    @State private var testSent = false
    @State private var testResetTask: Task<Void, Never>?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isSnoozed = channel.isSnoozed(at: now)
        let subtitle = rowSubtitle

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onOpen) {
                    HStack(alignment: .top, spacing: 10) {
                        NotiStatusDot(status: channel.lastLevel)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .center, spacing: 6) {
                                Text(channel.name)
                                    .font(.custom(NotiFonts.chakraPetchSemiBold, size: 14))
                                    .foregroundStyle(NotiColor.textPrimary)
                                    .lineLimit(1)
                                    .layoutPriority(1)

                                if isSnoozed, let until = channel.snoozedUntil {
                                    NotiStatusBadge(
                                        SnoozeCalculator.untilText(until, timeZone: .current),
                                        accent: NotiColor.statusYellow
                                    )
                                    .fixedSize()
                                    .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                                }
                            }
                            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSnoozed)

                            Text(subtitle)
                                .font(hasMessage ? .custom(NotiFonts.chakraPetchRegular, size: 12) : .custom(NotiFonts.jetBrainsMonoRegular, size: 11))
                                .foregroundStyle(NotiColor.textSecondary)
                                .lineLimit(1)
                                .truncationMode(hasMessage ? .tail : .middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 9)
                    .padding(.leading, 10)
                    .padding(.trailing, 6)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.notiPress())
                .accessibilityIdentifier("channel.row.\(channel.name)")
                .accessibilityLabel(rowAccessibilityLabel(isSnoozed: isSnoozed, subtitle: subtitle))

                if isHovered || isMenuExpanded {
                    Button(action: onToggleMenu) {
                        Image(systemName: isMenuExpanded ? "xmark" : "ellipsis")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isMenuExpanded ? NotiColor.textPrimary : NotiColor.textSecondary)
                            .frame(width: NotiMetrics.macHitTarget, height: NotiMetrics.macHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.notiPress())
                    .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    .accessibilityLabel(L10n.format("a11y.mac.channelActions", channel.name))
                }

                Rectangle()
                    .fill(NotiColor.borderSubtle)
                    .frame(width: hairline)
                    .accessibilityHidden(true)

                copyButton
            }

            if isMenuExpanded {
                NotiHairlineDivider(color: NotiColor.borderSubtle)
                inlineActionStrip(hairline: hairline)
                    .transition(NotiMotion.banner(reduceMotion: reduceMotion))
            }
        }
        .clipped()
        .background(
            Rectangle().fill(
                (isHovered || isMenuExpanded) ? NotiColor.bgSurfaceActive : NotiColor.bgElevated
            )
        )
        .overlay(
            Rectangle().strokeBorder(
                (isHovered || isMenuExpanded) ? NotiColor.borderActive : NotiColor.borderSubtle,
                lineWidth: hairline
            )
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button(L10n.string("mac.menu.copyUrl")) {
                copyFeedback.copy(channel.webhookURL.absoluteString)
            }
            Button(L10n.string("mac.menu.copyCurl")) {
                copyFeedback.copy(NotiCurlFormatter.command(for: channel.webhookURL))
            }
            Divider()
            Button(L10n.string("mac.menu.sendTest")) {
                triggerSendTest()
            }
            Button(L10n.string("mac.menu.snooze")) {
                onSnooze()
            }
            Divider()
            Button(L10n.string("mac.menu.delete"), role: .destructive) {
                onDelete()
            }
        }
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isHovered)
        .animation(NotiMotion.list(reduceMotion: reduceMotion), value: isMenuExpanded)
        .onDisappear {
            copyFeedback.cancel()
            testResetTask?.cancel()
        }
    }

    private var copyButton: some View {
        Button {
            copyFeedback.copy(channel.webhookURL.absoluteString)
        } label: {
            Group {
                if copyFeedback.isCopied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(NotiColor.statusGreen)
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                } else {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NotiColor.textPrimary)
                        .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                }
            }
            .frame(width: 34)
            .frame(maxHeight: .infinity)
            .background(
                Rectangle().fill(
                    copyFeedback.isCopied
                        ? NotiColor.statusGreen.opacity(NotiMetrics.badgeBackgroundOpacity)
                        : Color.clear
                )
            )
            .contentShape(Rectangle())
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: copyFeedback.isCopied)
        }
        .buttonStyle(.notiPress())
        .accessibilityIdentifier("channel.copy.\(channel.name)")
        .accessibilityLabel(
            copyFeedback.isCopied
                ? L10n.string("action.copied")
                : L10n.format("a11y.copyChannelUrl", channel.name)
        )
    }

    private func inlineActionStrip(hairline: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button {
                triggerSendTest()
            } label: {
                HStack(spacing: 4) {
                    if testSent {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .transition(NotiMotion.inlinePresence(reduceMotion: reduceMotion))
                    }
                    Text(testSent ? L10n.string("action.testSent") : L10n.string("action.testPing"))
                        .notiBadgeTextStyle()
                }
                .foregroundStyle(testSent ? NotiColor.statusGreen : NotiColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: NotiMetrics.macHitTarget)
                .contentShape(Rectangle())
                .animation(NotiMotion.state(reduceMotion: reduceMotion), value: testSent)
            }
            .buttonStyle(.notiPress())
            .disabled(isSendingTest)

            Rectangle()
                .fill(NotiColor.borderSubtle)
                .frame(width: hairline)

            Button {
                onSnooze()
            } label: {
                Text(L10n.string("action.snooze"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.statusYellow)
                    .frame(maxWidth: .infinity, minHeight: NotiMetrics.macHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())

            Rectangle()
                .fill(NotiColor.borderSubtle)
                .frame(width: hairline)

            Button {
                onDelete()
            } label: {
                Text(L10n.string("action.delete"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.statusRed)
                    .frame(maxWidth: .infinity, minHeight: NotiMetrics.macHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.notiPress())
        }
        .background(NotiColor.bgPrimary)
    }

    private func triggerSendTest() {
        guard !isSendingTest else { return }
        isSendingTest = true
        onSendTest()
        testSent = true
        testResetTask?.cancel()
        testResetTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            testSent = false
            isSendingTest = false
        }
    }

    private var hasMessage: Bool {
        guard let message = channel.lastMessage?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !message.isEmpty
    }

    private var rowSubtitle: String {
        if let message = channel.lastMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
           !message.isEmpty {
            return message
        }
        let host = channel.webhookURL.host() ?? ""
        let path = channel.webhookURL.path()
        let combined = host + path
        return combined.isEmpty ? channel.webhookURL.absoluteString : combined
    }

    private func rowAccessibilityLabel(isSnoozed: Bool, subtitle: String) -> String {
        var parts: [String] = [
            NotiStatusAccessibility.label(for: channel.lastLevel),
            channel.name,
            subtitle
        ]
        if isSnoozed, let until = channel.snoozedUntil {
            parts.append("\(L10n.string("action.snooze")) \(SnoozeCalculator.untilText(until, timeZone: .current))")
        }
        return parts.joined(separator: ", ")
    }
}
