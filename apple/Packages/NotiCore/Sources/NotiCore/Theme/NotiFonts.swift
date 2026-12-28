import CoreText
import Foundation
import os
import SwiftUI

/// Registers and exposes Noti's bundled Google Fonts (`Chakra Petch` and `JetBrains Mono`).
public enum NotiFonts: Sendable {
    public static let chakraPetchRegular = "ChakraPetch-Regular"
    public static let chakraPetchMedium = "ChakraPetch-Medium"
    public static let chakraPetchSemiBold = "ChakraPetch-SemiBold"
    public static let chakraPetchBold = "ChakraPetch-Bold"

    public static let jetBrainsMonoRegular = "JetBrainsMono-Regular"
    public static let jetBrainsMonoMedium = "JetBrainsMono-Medium"
    public static let jetBrainsMonoBold = "JetBrainsMono-Bold"

    /// All seven bundled PostScript font names in deterministic order.
    public static let postScriptNames: [String] = [
        chakraPetchRegular,
        chakraPetchMedium,
        chakraPetchSemiBold,
        chakraPetchBold,
        jetBrainsMonoRegular,
        jetBrainsMonoMedium,
        jetBrainsMonoBold
    ]

    private static let registrationLock = OSAllocatedUnfairLock<Bool>(initialState: false)

    /// Registers all bundled fonts with CoreText for the current process.
    /// Idempotent and thread-safe under Swift 6 concurrency.
    public static func register() {
        registrationLock.withLock { isRegistered in
            guard !isRegistered else { return }

            for name in postScriptNames {
                guard let url = fontURL(for: name) else { continue }
                var errorRef: Unmanaged<CFError>?
                let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &errorRef)
                if !registered, let cfError = errorRef?.takeRetainedValue() {
                    let errorCode = CFErrorGetCode(cfError)
                    // CTFontManagerError.alreadyRegistered == 105; treat as idempotent success.
                    if errorCode != CTFontManagerError.alreadyRegistered.rawValue {
                        continue
                    }
                }
            }

            isRegistered = true
        }
    }

    private static func fontURL(for postScriptName: String) -> URL? {
        if let url = Bundle.module.url(forResource: postScriptName, withExtension: "ttf", subdirectory: "Fonts") {
            return url
        }
        if let url = Bundle.module.url(forResource: postScriptName, withExtension: "ttf", subdirectory: "Resources/Fonts") {
            return url
        }
        return Bundle.module.url(forResource: postScriptName, withExtension: "ttf")
    }
}

// MARK: - Semantic Fonts (SPEC 2.3, Dynamic Type Scaling)

public extension Font {
    /// App header / brand: `Chakra Petch Bold`, 20 pt, scales with `.title2`.
    static var notiBrand: Font {
        .custom(NotiFonts.chakraPetchBold, size: 20, relativeTo: .title2)
    }

    /// Screen / sheet title: `Chakra Petch SemiBold`, 18 pt, scales with `.title3`.
    static var notiTitle: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 18, relativeTo: .title3)
    }

    /// Channel name / list headline: `Chakra Petch SemiBold`, 16 pt, scales with `.headline`.
    static var notiHeadline: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 16, relativeTo: .headline)
    }

    /// CTA button label: `Chakra Petch Bold`, 14 pt, scales with `.subheadline`.
    static var notiButton: Font {
        .custom(NotiFonts.chakraPetchBold, size: 14, relativeTo: .subheadline)
    }

    /// Message body: `Chakra Petch Regular`, 14 pt, scales with `.body`.
    static var notiBody: Font {
        .custom(NotiFonts.chakraPetchRegular, size: 14, relativeTo: .body)
    }

    /// Emphasized message body: `Chakra Petch Medium`, 14 pt, scales with `.body`.
    static var notiBodyMedium: Font {
        .custom(NotiFonts.chakraPetchMedium, size: 14, relativeTo: .body)
    }

    /// 24h summary counters: `JetBrains Mono Bold`, 15 pt, monospaced digits, scales with `.subheadline`.
    static var notiCounter: Font {
        .custom(NotiFonts.jetBrainsMonoBold, size: 15, relativeTo: .subheadline).monospacedDigit()
    }

    /// Section / status badge: `JetBrains Mono Medium`, 11 pt, scales with `.caption2`.
    static var notiBadge: Font {
        .custom(NotiFonts.jetBrainsMonoMedium, size: 11, relativeTo: .caption2).monospacedDigit()
    }

    /// Webhook URL / curl / timestamp: `JetBrains Mono Regular`, 12 pt, monospaced digits, scales with `.caption`.
    static var notiMono: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 12, relativeTo: .caption).monospacedDigit()
    }

    /// Emphasized monospace text: `JetBrains Mono Medium`, 12 pt, monospaced digits.
    static var notiMonoMedium: Font {
        .custom(NotiFonts.jetBrainsMonoMedium, size: 12, relativeTo: .caption).monospacedDigit()
    }

    /// Large across-the-desk pair code: `JetBrains Mono Bold`, 30 pt, monospaced digits.
    static var notiPairCode: Font {
        .custom(NotiFonts.jetBrainsMonoBold, size: 30, relativeTo: .largeTitle).monospacedDigit()
    }
}

// MARK: - Typography View Modifiers

public extension View {
    /// Applies brand wordmark typography (`Chakra Petch Bold 20 pt`, tracking `1.8`, uppercase).
    func notiBrandStyle() -> some View {
        self
            .font(.notiBrand)
            .tracking(NotiTracking.brand)
            .textCase(.uppercase)
    }

    /// Applies screen/sheet title typography (`Chakra Petch SemiBold 18 pt`, tracking `0.6`).
    func notiTitleStyle() -> some View {
        self
            .font(.notiTitle)
            .tracking(NotiTracking.title)
    }

    /// Applies CTA button label typography (`Chakra Petch Bold 14 pt`, tracking `1.2`, uppercase).
    func notiButtonLabelStyle() -> some View {
        self
            .font(.notiButton)
            .tracking(NotiTracking.button)
            .textCase(.uppercase)
    }

    /// Applies section/status badge typography (`JetBrains Mono Medium 11 pt`, tracking `1.2`, uppercase).
    func notiBadgeTextStyle() -> some View {
        self
            .font(.notiBadge)
            .tracking(NotiTracking.badge)
            .textCase(.uppercase)
    }

    /// Applies webhook URL / curl / timestamp typography (`JetBrains Mono Regular 12 pt`, 1.35× line height).
    func notiMonoStyle() -> some View {
        self
            .font(.notiMono)
            .lineSpacing(4.2)
    }
}
