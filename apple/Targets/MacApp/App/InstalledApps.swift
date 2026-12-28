import AppKit
import NotiCore

/// Finds an installed Mac app by name, for the automatic tap target (docs/CONTRACT-RICH.md, section 3).
///
/// Sandboxed: it only reads the bundles of the three app folders. A folder or bundle it cannot read is skipped,
/// so a missing match costs nothing more than the channel opening in Noti.
enum InstalledApps {
    static let folders: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        URL(fileURLWithPath: "/Users/\(NSUserName())/Applications", isDirectory: true),
    ]

    /// The app whose display name or file name equals `name` (case-insensitive).
    static func target(named name: String, in folders: [URL] = folders) -> ChannelTarget? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        return apps(in: folders).first { app in
            app.names.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        }?.target
    }

    /// Every app of the three folders, by name. Reads about a hundred bundles, so call it off the main thread.
    static func all(in folders: [URL] = folders) -> [ChannelTarget] {
        var seen = Set<ChannelTarget>()
        return apps(in: folders).map(\.target).filter { seen.insert($0).inserted }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Up to four apps for what the user typed: names that start with it first, then names that contain it.
    static func matching(_ text: String, in apps: [ChannelTarget]) -> [ChannelTarget] {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty, !wanted.contains("/") else { return [] }
        let starts = apps.filter { $0.displayName.lowercased().hasPrefix(wanted) }
        let contains = apps.filter { !$0.displayName.lowercased().hasPrefix(wanted) && $0.displayName.lowercased().contains(wanted) }
        return Array((starts + contains).prefix(4))
    }

    private static func apps(in folders: [URL]) -> some Sequence<(target: ChannelTarget, names: [String])> {
        folders.lazy.flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )) ?? []
        }
        .lazy.compactMap { item -> (target: ChannelTarget, names: [String])? in
            guard item.pathExtension == "app", let bundle = Bundle(url: item), let bundleID = bundle.bundleIdentifier else {
                return nil
            }
            let fileName = item.deletingPathExtension().lastPathComponent
            let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? fileName
            return (.app(bundleID: bundleID, name: displayName), [displayName, fileName])
        }
    }
}
