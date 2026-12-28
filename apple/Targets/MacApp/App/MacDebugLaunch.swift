#if DEBUG
import AppKit
import NotiCore
import SwiftUI

/// DEBUG-only launch switches, read from the command line:
/// - `-NotiPreviewData filled|empty` (read by `AppModel.debugPreviewMode`): sample data, no network.
/// - `-NotiOpenPanel`: opens the panel at launch.
/// - `-NotiSnapshotDir <dir>`: renders `MacRootView` at 360 x 480 pt to PNG (1x and 2x) in `<dir>`, prints each
///   path, and exits. Renders offscreen with `ImageRenderer`, so no screen recording permission is needed.
///   Inside the sandbox `<dir>` must be inside the app container (`~/Library/Containers/<bundle id>/Data/...`).
@MainActor
enum MacDebugLaunch {
    static var opensPanelAtLaunch: Bool {
        CommandLine.arguments.contains("-NotiOpenPanel")
    }

    /// Prints the model state three seconds after launch (stdout), so a run shows whether the store, the
    /// configuration and the first sync worked. Only with `-NotiOpenPanel`.
    static func reportStateAfterLaunch(model: AppModel) {
        Task {
            try? await Task.sleep(for: .seconds(3))
            fputs("state: errorMessage=\(model.errorMessage ?? "nil") revision=\(model.revision) channels=\(model.channels.count) linkedDevices=\(model.linkedDevices.count) notificationsDenied=\(model.notificationsDenied)\n", stderr)
        }
    }

    static var snapshotDirectory: URL? {
        guard let index = CommandLine.arguments.firstIndex(of: "-NotiSnapshotDir"),
              index + 1 < CommandLine.arguments.count
        else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
    }

    /// Writes the snapshots, then exits: status 0 on success, 1 on failure (message on stderr).
    static func renderSnapshots(model: AppModel, shell: MacShell, to directory: URL) {
        Task {
            // Preview data is seeded asynchronously. Wait for the first load (it bumps `revision`).
            for _ in 0..<200 where model.revision == 0 {
                try? await Task.sleep(for: .milliseconds(25))
            }
            let mode = AppModel.debugPreviewMode ?? "filled"
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for scale in [1.0, 2.0] {
                    let data = try render(model: model, shell: shell, scale: scale)
                    let suffix = scale == 1.0 ? "" : "@2x"
                    let url = directory.appendingPathComponent("mac-panel-\(mode)\(suffix).png")
                    try data.write(to: url, options: .atomic)
                    print("snapshot: \(url.path)")
                }
                exit(0)
            } catch {
                fputs("snapshot failed: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    private static func render(model: AppModel, shell: MacShell, scale: CGFloat) throws -> Data {
        let renderer = ImageRenderer(
            content: MacRootView()
                .environment(model)
                .environment(shell)
                .preferredColorScheme(.dark)
        )
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
#endif
