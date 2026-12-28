import SwiftUI
import UserNotifications
import UserNotificationsUI
import NotiCore

#if os(iOS)
import UIKit
typealias ContentBaseController = UIViewController
typealias ContentHostController = UIHostingController<NotificationContentRoot>
#else
import AppKit
typealias ContentBaseController = NSViewController
typealias ContentHostController = NSHostingController<NotificationContentRoot>
#endif

/// The expanded notification (docs/CONTRACT-RICH.md, section 8). One implementation for iOS and macOS.
///
/// It works from the notification alone, so it needs no App Group: the payload carries the card, the level and
/// the channel name, and the image is the attachment that `NotificationService` added. The first button takes its
/// title from `card.open`, and "Snooze 1h" is the second. Both are forwarded to the app, which runs them like a tap
/// or a snooze, so the rules live in one place.
final class NotificationViewController: ContentBaseController {
    private var host: ContentHostController?

    #if os(macOS)
    /// There is no nib. Without this, AppKit looks for one named after the class.
    override func loadView() {
        view = NSView()
    }
    #endif

    /// Black from the first frame, so the card does not flash white while the extension loads.
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .black
        overrideUserInterfaceStyle = .dark
        #else
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.appearance = NSAppearance(named: .darkAqua)
        #endif
    }

    /// Asks the system for the height the card needs at the width it gave us.
    private func fitToWidth() {
        guard let host else { return }
        let width = view.bounds.width > 1 ? view.bounds.width : 320
        let height = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)
        guard height > 1, abs(preferredContentSize.height - height) > 0.5 || abs(preferredContentSize.width - width) > 0.5
        else { return }
        preferredContentSize = CGSize(width: width, height: height)
    }

    #if os(iOS)
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitToWidth()
    }
    #else
    override func viewDidLayout() {
        super.viewDidLayout()
        fitToWidth()
    }
    #endif

    /// Draws the card. Separate from `didReceive`, because a `UNNotification` cannot be made in a test.
    func show(event: LocalEvent?, image: Image?) {
        install(NotificationContentRoot(event: event, image: image))
        fitToWidth()
    }

    private func install(_ root: NotificationContentRoot) {
        if let host {
            host.rootView = root
            return
        }
        let host = ContentHostController(rootView: root)
        #if os(iOS)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        #else
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        #endif
        self.host = host
    }

    /// The attachment written by `NotificationService`, decoded for SwiftUI. Nil when there is none or it does not decode.
    private static func image(from attachments: [UNNotificationAttachment]) -> Image? {
        guard let url = attachments.first?.url else { return nil }
        // The file belongs to the system. Without this the extension may not read it. The data is loaded at once.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #else
        guard let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
        #endif
    }
}

extension NotificationViewController: @preconcurrency UNNotificationContentExtension {
    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        let event = PushPayload.event(from: content.userInfo, now: Date())
        show(event: event, image: Self.image(from: content.attachments))

        let openTitle = event?.card?.open ?? L10n.string("push.action.open")
        extensionContext?.notificationActions = [
            UNNotificationAction(identifier: "OPEN_EVENT", title: openTitle, options: [.foreground]),
            UNNotificationAction(identifier: "SNOOZE_1H", title: L10n.string("push.action.snooze1h"), options: []),
        ]
    }

    /// Forwarded to the app: its `didReceive response` handles the Open action like a tap and the snooze like the banner.
    func didReceive(
        _ response: UNNotificationResponse,
        completionHandler completion: @escaping (UNNotificationContentExtensionResponseOption) -> Void
    ) {
        completion(.dismissAndForwardAction)
    }
}
