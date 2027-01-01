//
//  PPSwipe.swift
//  PurePetsPro
//
//  Reusable interactive swipe-to-pop manager for UIKit and SwiftUI routes.
//

import SwiftUI
import UIKit

@objc(PPSwipe)
@objcMembers
public final class PPSwipe: NSObject, UIGestureRecognizerDelegate {
    public static let shared = PPSwipe()

    private let navigationControllers = NSMapTable<UIGestureRecognizer, UINavigationController>.weakToWeakObjects()

    private override init() {
        super.init()
    }

    /// Enables iOS's native interactive swipe-to-pop gesture on the given navigation controller,
    /// supporting RTL/Arabic, hidden navigation bars, and custom back buttons.
    @objc(enableOn:)
    public func enable(on navigationController: UINavigationController?) {
        guard let navigationController,
              let gesture = navigationController.interactivePopGestureRecognizer else {
            return
        }
        navigationControllers.setObject(navigationController, forKey: gesture)
        gesture.delegate = self
        gesture.isEnabled = true
    }

    // MARK: - UIGestureRecognizerDelegate

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav = resolveNavigationController(for: gestureRecognizer) else {
            return false
        }
        guard nav.viewControllers.count > 1 else {
            return false
        }
        if nav.transitionCoordinator != nil {
            return false
        }
        return true
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Avoid competing with horizontal scroll views unless at their leading edge.
        if let scrollView = otherGestureRecognizer.view as? UIScrollView,
           isHorizontallyScrollable(scrollView) {
            return isAtLeadingEdge(scrollView)
        }
        return false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if let scrollView = otherGestureRecognizer.view as? UIScrollView,
           isHorizontallyScrollable(scrollView) {
            return isAtLeadingEdge(scrollView)
        }
        return otherGestureRecognizer is UIPanGestureRecognizer
    }

    // MARK: - Helpers

    private func resolveNavigationController(for gestureRecognizer: UIGestureRecognizer) -> UINavigationController? {
        if let cached = navigationControllers.object(forKey: gestureRecognizer) {
            return cached
        }
        var responder: UIResponder? = gestureRecognizer.view
        while let current = responder {
            if let nav = current as? UINavigationController {
                navigationControllers.setObject(nav, forKey: gestureRecognizer)
                return nav
            }
            responder = current.next
        }
        return nil
    }

    private func isHorizontallyScrollable(_ scrollView: UIScrollView) -> Bool {
        guard scrollView.isScrollEnabled else { return false }
        return scrollView.contentSize.width > scrollView.bounds.width + 1.0
    }

    private func isAtLeadingEdge(_ scrollView: UIScrollView) -> Bool {
        let tolerance: CGFloat = 2.0
        let isRTL = scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        if isRTL {
            let maxX = max(
                -scrollView.adjustedContentInset.left,
                scrollView.contentSize.width - scrollView.bounds.width + scrollView.adjustedContentInset.right
            )
            return scrollView.contentOffset.x >= maxX - tolerance
                || scrollView.contentOffset.x <= -scrollView.adjustedContentInset.left + tolerance
        }
        return scrollView.contentOffset.x <= -scrollView.adjustedContentInset.left + tolerance
    }
}

// MARK: - SwiftUI Bridge

private final class PPSwipeBridgeViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        attachSwipeIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        attachSwipeIfNeeded()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachSwipeIfNeeded()
    }

    private func attachSwipeIfNeeded() {
        var current: UIViewController? = self
        while let vc = current {
            if let nav = vc.navigationController {
                PPSwipe.shared.enable(on: nav)
                return
            }
            current = vc.parent
        }
    }
}

private struct PPSwipeBridgeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PPSwipeBridgeViewController {
        PPSwipeBridgeViewController()
    }

    func updateUIViewController(_ uiViewController: PPSwipeBridgeViewController, context: Context) {
        if let nav = uiViewController.navigationController {
            PPSwipe.shared.enable(on: nav)
        }
    }
}

public extension View {
    /// Enables native interactive swipe-to-pop on the enclosing navigation stack,
    /// including when navigation bars or default back buttons are hidden.
    func ppSwipe() -> some View {
        background(
            PPSwipeBridgeView()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
    }
}
