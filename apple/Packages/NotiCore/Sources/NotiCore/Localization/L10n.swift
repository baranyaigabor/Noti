import Foundation

/// Lookups into the package's `Localizable.xcstrings` (compiled to `.lproj` tables by the build).
/// Source language is `en`; `hu` is the primary product language. The system language picks.
public enum L10n {
    /// Returns the localised string, or the key itself when the key is missing.
    public static func string(_ key: String) -> String {
        Bundle.module.localizedString(forKey: key, value: key, table: nil)
    }

    /// Localised printf-style format with arguments, e.g. `format("snooze.untilFormat", "14:30")`.
    public static func format(_ key: String, _ args: any CVarArg...) -> String {
        String(format: string(key), arguments: args)
    }
}
