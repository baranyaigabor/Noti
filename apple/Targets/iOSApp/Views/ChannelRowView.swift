import NotiCore
import SwiftUI

/// Single channel card with custom square swipe actions (`SZUNDI`, `TÖRLÉS`),
/// live snooze badge, and independent 1-tap copy button.
struct ChannelRowView: View {
    let channel: LocalChannel
    let now: Date
    @Binding var openSwipeToken: String?
    let onTap: () -> Void
    let onSnooze: () -> Void
    let onDelete: () -> Void

    @State private var copyFeedback = CopyFeedbackState()
    @State private var dragOffset: CGFloat = 0
    @State private var isHorizontalDrag: Bool?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let actionButtonWidth: CGFloat = 78
    private var totalActionsWidth: CGFloat { actionButtonWidth * 2 }
    private var isOpen: Bool { openSwipeToken == channel.hookToken }

    private var effectiveOffset: CGFloat {
        let base: CGFloat = isOpen ? -totalActionsWidth : 0
        let raw = base + dragOffset
        return min(0, max(-totalActionsWidth - 20, raw))
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        ZStack(alignment: .trailing) {
            swipeActionsTray

            cardContent(hairline: hairline)
                .offset(x: effectiveOffset)
                .simultaneousGesture(horizontalSwipeGesture)
        }
        .clipped()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isOpen)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: copyFeedback.isCopied)
        .onDisappear {
            copyFeedback.cancel()
        }
    }

    // MARK: - Swipe Actions Tray

    private var swipeActionsTray: some View {
        HStack(spacing: 0) {
            Button {
                openSwipeToken = nil
                onSnooze()
            } label: {
                Text(L10n.string("action.snooze"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.actionPrimaryFg)
                    .frame(width: actionButtonWidth)
                    .frame(maxHeight: .infinity)
                    .background(NotiColor.statusYellow)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                openSwipeToken = nil
                onDelete()
            } label: {
                Text(L10n.string("action.delete"))
                    .notiBadgeTextStyle()
                    .foregroundStyle(NotiColor.actionPrimaryFg)
                    .frame(width: actionButtonWidth)
                    .frame(maxHeight: .infinity)
                    .background(NotiColor.statusRed)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Card Foreground

    private func cardContent(hairline: CGFloat) -> some View {
        let isSnoozed = channel.isSnoozed(at: now)
        let subtitleText = rowSubtitle

        return HStack(spacing: 0) {
            Button {
                if openSwipeToken != nil {
                    openSwipeToken = nil
                } else {
                    onTap()
                }
            } label: {
                HStack(alignment: .top, spacing: NotiMetrics.spacingMD) {
                    NotiStatusDot(status: channel.lastLevel)
                        .padding(.top, 6)

                    VStack(alignment: .leading, spacing: NotiMetrics.spacingXS) {
                        headerLine(isSnoozed: isSnoozed)

                        Text(subtitleText)
                            .font(hasMessage ? .notiBody : .notiMono)
                            .foregroundStyle(NotiColor.textSecondary)
                            .lineLimit(1)
                            .truncationMode(hasMessage ? .tail : .middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, NotiMetrics.cardPadding)
                .padding(.leading, NotiMetrics.cardPadding)
                .padding(.trailing, NotiMetrics.spacingSM)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ChannelRowPressStyle())
            .accessibilityIdentifier("channel.row.\(channel.name)")
            .accessibilityLabel(rowAccessibilityLabel(isSnoozed: isSnoozed, subtitle: subtitleText))
            .accessibilityAction(named: L10n.string("action.snooze")) {
                onSnooze()
            }
            .accessibilityAction(named: L10n.string("action.delete")) {
                onDelete()
            }
            .accessibilityAction(named: L10n.string("action.copyUrl")) {
                copyFeedback.copy(channel.webhookURL.absoluteString)
            }

            Rectangle()
                .fill(NotiColor.borderSubtle)
                .frame(width: hairline)
                .accessibilityHidden(true)

            copyButton
        }
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
    }

    @ViewBuilder
    private func headerLine(isSnoozed: Bool) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: NotiMetrics.spacingXS) {
                channelNameText
                if isSnoozed, let until = channel.snoozedUntil {
                    NotiStatusBadge(
                        SnoozeCalculator.untilText(until, timeZone: .current),
                        accent: NotiColor.statusYellow
                    )
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: NotiMetrics.spacingSM) {
                channelNameText
                    .layoutPriority(1)
                if isSnoozed, let until = channel.snoozedUntil {
                    NotiStatusBadge(
                        SnoozeCalculator.untilText(until, timeZone: .current),
                        accent: NotiColor.statusYellow
                    )
                    .fixedSize()
                }
            }
        }
    }

    private var channelNameText: some View {
        Text(channel.name)
            .font(.notiHeadline)
            .foregroundStyle(NotiColor.textPrimary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var copyButton: some View {
        Button {
            if openSwipeToken != nil {
                openSwipeToken = nil
            }
            copyFeedback.copy(channel.webhookURL.absoluteString)
        } label: {
            Group {
                if copyFeedback.isCopied {
                    VStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                        Text(L10n.string("action.copied"))
                            .notiBadgeTextStyle()
                            .lineLimit(1)
                    }
                    .foregroundStyle(NotiColor.statusGreen)
                    .padding(.horizontal, NotiMetrics.spacingSM)
                } else {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(NotiColor.textPrimary)
                        .padding(.horizontal, NotiMetrics.spacingMD)
                }
            }
            .frame(minWidth: 52, maxHeight: .infinity)
            .background(
                Rectangle().fill(
                    copyFeedback.isCopied
                        ? NotiColor.statusGreen.opacity(NotiMetrics.badgeBackgroundOpacity)
                        : Color.clear
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("channel.copy.\(channel.name)")
        .accessibilityLabel(
            copyFeedback.isCopied
                ? L10n.string("action.copied")
                : L10n.format("a11y.copyChannelUrl", channel.name)
        )
    }

    // MARK: - Horizontal Swipe Gesture (Scroll-Friendly)

    private var horizontalSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if isHorizontalDrag == nil {
                    if abs(dx) > abs(dy) * 1.25 && abs(dx) > 10 {
                        isHorizontalDrag = true
                        if openSwipeToken != nil && openSwipeToken != channel.hookToken {
                            openSwipeToken = nil
                        }
                    } else if abs(dy) > abs(dx) {
                        isHorizontalDrag = false
                        return
                    } else {
                        return
                    }
                }

                guard isHorizontalDrag == true else { return }
                dragOffset = dx
            }
            .onEnded { value in
                defer {
                    dragOffset = 0
                    isHorizontalDrag = nil
                }
                guard isHorizontalDrag == true else { return }

                let projected = (isOpen ? -totalActionsWidth : 0) + value.predictedEndTranslation.width
                if projected < -totalActionsWidth * 0.45 {
                    openSwipeToken = channel.hookToken
                } else if isOpen {
                    openSwipeToken = nil
                }
            }
    }

    // MARK: - Helpers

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
            parts.append(
                "\(L10n.string("action.snooze")) \(SnoozeCalculator.untilText(until, timeZone: .current))"
            )
        }
        return parts.joined(separator: ", ")
    }
}

private struct ChannelRowPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? NotiColor.bgSurfaceActive : Color.clear)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
