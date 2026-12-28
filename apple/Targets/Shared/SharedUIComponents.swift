import NotiCore
import SwiftUI
import UIKit

// MARK: - Flow Layout (Wrapping Snooze Chips)

/// Wraps subviews onto multiple rows when horizontal space runs out (iPhone SE, large Dynamic Type).
struct NotiFlowLayout: Layout {
    var horizontalSpacing: CGFloat = NotiMetrics.spacingSM
    var verticalSpacing: CGFloat = NotiMetrics.spacingSM

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            totalWidth = max(totalWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }

        let finalWidth = proposal.width ?? totalWidth
        return CGSize(width: finalWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}

// MARK: - Interactive Swipe-Back Enabler

/// Keeps the native left-edge swipe-back gesture active when the navigation bar is hidden.
struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> PopHostViewController {
        let controller = PopHostViewController()
        controller.coordinator = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PopHostViewController, context: Context) {
        uiViewController.coordinator = context.coordinator
        uiViewController.attachIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1
        }
    }

    @MainActor
    final class PopHostViewController: UIViewController {
        weak var coordinator: Coordinator?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let nav = navigationController, let coordinator else { return }
            coordinator.navigationController = nav
            nav.interactivePopGestureRecognizer?.isEnabled = true
            nav.interactivePopGestureRecognizer?.delegate = coordinator
        }
    }
}

// MARK: - Sharp Sheet Chrome (No Liquid Glass)

/// Forces sharp 0 pt corners, opaque `#0A0A0A` background, and crisp 1 px `#222222` framing:
/// complete 4-sided border on partial-height (inset) sheets and top hairline only on full-height sheets.
struct NotiSheetChromeModifier: ViewModifier {
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(NotiColor.bgElevated)
            .overlay {
                GeometryReader { proxy in
                    let hairline = NotiMetrics.hairline(for: displayScale)
                    if proxy.size.height < 560 {
                        Rectangle()
                            .strokeBorder(NotiColor.borderSubtle, lineWidth: hairline)
                            .ignoresSafeArea()
                    } else {
                        VStack(spacing: 0) {
                            NotiHairlineDivider(color: NotiColor.borderSubtle)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .presentationCornerRadius(0)
            .presentationBackground(NotiColor.bgElevated)
            .presentationDragIndicator(.hidden)
            .preferredColorScheme(.dark)
            .tint(NotiColor.textPrimary)
    }
}

extension View {
    func notiSheetChrome() -> some View {
        modifier(NotiSheetChromeModifier())
    }
}

// MARK: - Copy Feedback Controller

/// Manages clipboard writes, haptic feedback, and a cleanly restartable 1.5 s `COPIED` confirmation.
@MainActor
@Observable
final class CopyFeedbackState {
    private(set) var isCopied = false
    private var resetTask: Task<Void, Never>?

    func copy(_ text: String) {
        UIPasteboard.general.string = text
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()

        resetTask?.cancel()
        isCopied = true
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            self?.isCopied = false
        }
    }

    func cancel() {
        resetTask?.cancel()
        resetTask = nil
        isCopied = false
    }
}

// MARK: - Curl Formatter

enum NotiCurlFormatter {
    /// Builds a single-line, shell-safe `curl` command using single-quoted arguments.
    static func command(for url: URL) -> String {
        let escapedURL = url.absoluteString.replacingOccurrences(of: "'", with: "'\\''")
        return "curl -X POST '\(escapedURL)' -H 'Content-Type: application/json' -d '{\"level\":\"green\",\"title\":\"Noti\",\"body\":\"Test\"}'"
    }
}

// MARK: - Relative Time Formatter

enum NotiRelativeTimeFormatter {
    @MainActor
    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.locale = Locale(identifier: "en")
        return formatter
    }()

    @MainActor
    static func string(from date: Date, now: Date) -> String {
        let delta = now.timeIntervalSince(date)
        if abs(delta) < 60 {
            return L10n.string("time.now")
        }
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

// MARK: - Accessibility Helpers

enum NotiStatusAccessibility {
    static func label(for status: ChannelStatus) -> String {
        switch status {
        case .idle: return L10n.string("a11y.status.idle")
        case .green: return L10n.string("a11y.status.green")
        case .yellow: return L10n.string("a11y.status.yellow")
        case .red: return L10n.string("a11y.status.red")
        }
    }

    static func label(for level: AlertLevel) -> String {
        switch level {
        case .red: return L10n.string("a11y.status.red")
        case .yellow: return L10n.string("a11y.status.yellow")
        case .green: return L10n.string("a11y.status.green")
        }
    }

    static func filterLabel(for level: AlertLevel, count: Int) -> String {
        switch level {
        case .red: return L10n.format("a11y.filter.red", count)
        case .yellow: return L10n.format("a11y.filter.yellow", count)
        case .green: return L10n.format("a11y.filter.green", count)
        }
    }
}

// MARK: - Inline Error Banner

/// Dry, square, dismissible error banner with 1 px `#FF453A` border.
struct NotiErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        HStack(alignment: .center, spacing: NotiMetrics.spacingSM) {
            NotiStatusDot(color: NotiColor.statusRed)
            Text(message)
                .font(.notiBody)
                .foregroundStyle(NotiColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NotiColor.textPrimary)
                    .notiMinHitTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("a11y.dismissError"))
        }
        .padding(.leading, NotiMetrics.spacingMD)
        .padding(.trailing, NotiMetrics.spacingXS)
        .padding(.vertical, NotiMetrics.spacingXS)
        .background(Rectangle().fill(NotiColor.statusRed.opacity(NotiMetrics.badgeBackgroundOpacity)))
        .overlay(Rectangle().strokeBorder(NotiColor.statusRed, lineWidth: hairline))
    }
}

// MARK: - Notifications Denied Notice

/// Compact notice shown when system push notification permission is denied.
struct NotiNotificationsDeniedBanner: View {
    let onOpenSettings: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: NotiMetrics.spacingSM) {
                    noticeLabel
                    settingsButton
                }
            } else {
                HStack(spacing: NotiMetrics.spacingSM) {
                    noticeLabel
                    Spacer(minLength: NotiMetrics.spacingSM)
                    settingsButton
                }
            }
        }
        .padding(.horizontal, NotiMetrics.spacingMD)
        .padding(.vertical, NotiMetrics.spacingSM)
        .background(Rectangle().fill(NotiColor.bgElevated))
        .overlay(Rectangle().strokeBorder(NotiColor.statusYellow, lineWidth: hairline))
    }

    private var noticeLabel: some View {
        HStack(spacing: NotiMetrics.spacingSM) {
            NotiStatusDot(color: NotiColor.statusYellow)
            Text(L10n.string("banner.notificationsDenied"))
                .font(.notiBody)
                .foregroundStyle(NotiColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var settingsButton: some View {
        Button(action: onOpenSettings) {
            Text(L10n.string("action.settings"))
                .notiBadgeTextStyle()
                .foregroundStyle(NotiColor.statusYellow)
                .padding(.horizontal, NotiMetrics.spacingSM)
                .frame(minHeight: NotiMetrics.minHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
