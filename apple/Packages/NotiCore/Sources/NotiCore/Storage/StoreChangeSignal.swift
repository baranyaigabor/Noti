import CoreFoundation
import Foundation

/// Tells other processes of the same app that the shared store changed. The notification extension posts it
/// after saving an event, so a running app can show the event at once (for example the Mac's menu bar dot).
/// It is a Darwin notification: it carries no data, and it is lost when nobody listens, which is fine because
/// every app reads the store when it becomes active.
public enum StoreChangeSignal {
    public static func post(appGroup: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name(appGroup) as CFString),
            nil,
            nil,
            true
        )
    }

    /// Yields once per signal. Signals that arrive faster than they are read collapse into one.
    public static func changes(appGroup: String) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observer = Observer(continuation)
            // Retained for the C callback, released when the stream ends.
            let address = UInt(bitPattern: Unmanaged.passRetained(observer).toOpaque())
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                UnsafeRawPointer(bitPattern: address),
                { _, pointer, _, _, _ in
                    guard let pointer else { return }
                    Unmanaged<Observer>.fromOpaque(pointer).takeUnretainedValue().continuation.yield()
                },
                name(appGroup) as CFString,
                nil,
                .deliverImmediately
            )
            continuation.onTermination = { _ in
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), pointer)
                Unmanaged<Observer>.fromOpaque(pointer).release()
            }
        }
    }

    private static func name(_ appGroup: String) -> String {
        "\(appGroup).store-changed"
    }

    private final class Observer: Sendable {
        let continuation: AsyncStream<Void>.Continuation
        init(_ continuation: AsyncStream<Void>.Continuation) { self.continuation = continuation }
    }
}
