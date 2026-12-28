import SwiftUI

/// Noti motion language: precise, quick, and quiet.
/// Opacity plus small offsets (4-8 pt), 0.09-0.22 s, ease-out or critically damped springs.
/// Under Reduce Motion, movement is removed and replaced with a short fade or instant change.
public enum NotiMotion: Sendable {
    // MARK: - Durations (seconds)

    /// 0.09 s — Tactile press feedback on buttons and rows.
    public static let pressDuration: Double = 0.09
    /// 0.14 s — Small state shifts: status dot color, copy -> COPIED, hover chrome, filter selection.
    public static let stateDuration: Double = 0.14
    /// 0.18 s — Content swaps: empty/list/filter-empty, step 1 -> step 2, pair code states, banners.
    public static let swapDuration: Double = 0.18
    /// 0.22 s — List insert/delete/reorder, inline action strip expand, swipe settle.
    public static let listDuration: Double = 0.22
    /// 0.20 s — Inline route push/pop inside the macOS menu bar panel.
    public static let routeDuration: Double = 0.20
    /// 0.12 s — Short opacity fade used when Reduce Motion is enabled.
    public static let reducedFadeDuration: Double = 0.12

    // MARK: - Offsets (pt)

    /// 4 pt — Subtle vertical nudge for banners and state swaps.
    public static let subtleOffset: CGFloat = 4
    /// 8 pt — Horizontal nudge for route push/pop and multi-step flows.
    public static let routeOffset: CGFloat = 8

    // MARK: - Animations

    /// Tactile press highlight (0.09 s ease-out; instant with Reduce Motion).
    public static func press(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: pressDuration)
    }

    /// Small state change: color, border, selection, badge swap (0.14 s ease-out; 0.12 s fade with Reduce Motion).
    public static func state(reduceMotion: Bool) -> Animation {
        .easeOut(duration: reduceMotion ? reducedFadeDuration : stateDuration)
    }

    /// Content swap: empty <-> list, step 1 <-> 2, banners, pair code states (0.18 s ease-out; 0.12 s fade with Reduce Motion).
    public static func swap(reduceMotion: Bool) -> Animation {
        .easeOut(duration: reduceMotion ? reducedFadeDuration : swapDuration)
    }

    /// List mutations and layout reflow: insert/delete/filter/inline strip (critically damped spring; 0.12 s fade with Reduce Motion).
    public static func list(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeOut(duration: reducedFadeDuration)
            : .snappy(duration: listDuration, extraBounce: 0)
    }

    /// Swipe row settle after release (critically damped spring with optional normalized velocity handoff; instant with Reduce Motion).
    public static func swipeSettle(reduceMotion: Bool, initialVelocity: CGFloat = 0) -> Animation? {
        guard !reduceMotion else { return nil }
        return .interpolatingSpring(duration: listDuration, bounce: 0, initialVelocity: initialVelocity)
    }

    /// Inline route push/pop inside the macOS menu bar panel (critically damped spring; 0.12 s fade with Reduce Motion).
    public static func route(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeOut(duration: reducedFadeDuration)
            : .snappy(duration: routeDuration, extraBounce: 0)
    }

    // MARK: - Transitions

    /// Banner or inline strip entrance and exit: opacity + 4 pt vertical offset (fade-only with Reduce Motion).
    public static func banner(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .opacity.combined(with: .offset(y: -subtleOffset))
    }

    /// Content swap transition: opacity + 4 pt vertical offset (fade-only with Reduce Motion).
    public static func contentSwap(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .opacity.combined(with: .offset(y: subtleOffset))
    }

    /// Small inline badge, pill, or icon appearing/leaving: pure opacity without layout jitter.
    public static func inlinePresence(reduceMotion: Bool) -> AnyTransition {
        .opacity
    }

    /// Step forward transition (step 1 -> step 2): enters slightly from right, exits slightly to left (fade-only with Reduce Motion).
    public static func stepForward(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: routeOffset)),
            removal: .opacity.combined(with: .offset(x: -routeOffset))
        )
    }

    /// The panel's list page. It sits to the left of every sub-page, so it leaves to the left and returns from there.
    /// Symmetric on purpose: SwiftUI removes a view with the transition of its last render, so a transition that
    /// depends on the direction would send the outgoing page the wrong way.
    public static func routeRoot(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -routeOffset))
    }

    /// A sub-page of the panel. It enters from the right and leaves to the right.
    public static func routePage(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: routeOffset))
    }
}
