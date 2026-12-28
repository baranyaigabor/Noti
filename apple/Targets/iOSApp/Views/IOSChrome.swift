import NotiCore
import SwiftUI
import UIKit

// iPhone-only chrome. The platform-neutral helpers live in Targets/Shared/SharedUIComponents.swift.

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
