import UIKit
import SwiftUI
import SafariServices

// MARK: - Pro root navigation artwork
// UITabBarController remains the only navigation owner. Its native bar is a
// safe-area/visibility host; PPProCustomDockView owns the visible interaction.

@MainActor
private enum PPProDockArt: Int, CaseIterable {
    case pulse, manage, connect, business

    var symbol: String {
        switch self {
        case .pulse: return "pawprint"
        case .manage: return "square.stack.3d.up"
        case .connect: return "bubble.left.and.text.bubble.right"
        case .business: return "building.2"
        }
    }

    var selectedSymbol: String {
        switch self {
        case .pulse: return "pawprint.fill"
        case .manage: return "square.stack.3d.up.fill"
        case .connect: return "bubble.left.and.text.bubble.right.fill"
        case .business: return "building.2.fill"
        }
    }

    static func item(_ lane: PPProDockArt, title: String) -> UITabBarItem {
        let item = UITabBarItem(title: title, image: nil, tag: lane.rawValue)
        item.accessibilityLabel = title
        return item
    }
}

@objcMembers
public final class PPProRootTabBarController: UITabBarController, UITabBarControllerDelegate {

    // MARK: State
    private var dashboardVC: UIViewController!
    private var manageHostNav: UINavigationController!
    private var connectHostNav: UINavigationController!
    private var businessHostNav: UINavigationController!

    private var pulseBadgeCount: Int = 0
    private var menuBadgeCount: Int = 0
    private var notificationBadgeCount: Int = 0
    private var businessBadgeCount: Int = 0
    private var tabTransition: PPProTabTransitionAnimator?
    @nonobjc private var customDock: PPProCustomDockView?
    @nonobjc private var lastDockSelectedIndex: Int?
    @nonobjc private var dockTransitionOverlay: PPProCustomDockView?
    @nonobjc private var dockTransitionToken: UInt64 = 0
    @nonobjc private weak var dockTransitionOwner: UIViewController?

    // MARK: Lifecycle

    public override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = .ppBackground
        configureAppearance()
        buildTabs()
        installCustomDock()
        observeLanguageChanges()
        NotificationCenter.default.addObserver(self, selector: #selector(dockTypeSizeChanged),
                                               name: UIContentSizeCategory.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(finishTabTransition),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(finishTabTransition),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        // Semantic for RTL
        view.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        tabBar.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        finishTabTransition()
        super.viewWillDisappear(animated)
    }

    public override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        finishTabTransition()
        cancelCustomDockTransitionOverlay()
        super.viewWillTransition(to: size, with: coordinator)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if dockTransitionOverlay != nil {
            tabBar.alpha = 0
        }
        guard !tabBar.isHidden else { return }

        // Do not fight UIKit's hide animation for a pushed destination that
        // explicitly owns a hidden bottom bar.
        if !selectedDestinationHidesDock {
            if dockTransitionOverlay == nil {
                enforceBottomDockSafeArea()
            }
        }
        guard let customDock else { return }
        tabBar.bringSubviewToFront(customDock)
        tabBar.accessibilityElements = customDock.accessibilityControls
        syncDockSelection(animated: false)
        customDock.setNeedsLayout()
    }

    private var selectedDestinationHidesDock: Bool {
        let topController = (selectedViewController as? UINavigationController)?.topViewController
            ?? selectedViewController
        return topController?.hidesBottomBarWhenPushed ?? false
    }

    private func enforceBottomDockSafeArea() {
        guard view.bounds.width > 0, view.bounds.height > 0,
              let window = view.window else { return }
        let safeBottom = window.safeAreaInsets.bottom
        let minimumDockContentHeight = customDock?.preferredContentHeight(forWidth: view.bounds.width) ?? 68
        let desiredHeight = minimumDockContentHeight + max(10, safeBottom)
        let current = tabBar.frame
        let targetHeight = desiredHeight
        let targetFrame = CGRect(
            x: 0,
            y: view.bounds.height - targetHeight,
            width: view.bounds.width,
            height: targetHeight
        )
        guard abs(current.minX - targetFrame.minX) > 0.5 ||
              abs(current.minY - targetFrame.minY) > 0.5 ||
              abs(current.width - targetFrame.width) > 0.5 ||
              abs(current.height - targetFrame.height) > 0.5 else { return }
        tabBar.frame = targetFrame
        tabBar.setNeedsLayout()
    }

    @objc private func finishTabTransition() {
        tabTransition?.finishImmediately()
    }

    // MARK: Custom Dock Push/Pop Fade & Slide

    private func expectedBottomDockFrame() -> CGRect {
        let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        let minimumDockContentHeight = customDock?.preferredContentHeight(forWidth: view.bounds.width) ?? 68
        let targetHeight = minimumDockContentHeight + max(10, safeBottom)
        return CGRect(
            x: 0,
            y: view.bounds.height - targetHeight,
            width: view.bounds.width,
            height: targetHeight
        )
    }

    private func makeTransitionDockOverlay(frame: CGRect) -> PPProCustomDockView {
        let overlay = PPProCustomDockView(frame: frame)
        overlay.backgroundColor = .ppSurface
        overlay.isUserInteractionEnabled = false
        overlay.accessibilityElementsHidden = true
        if let controllers = viewControllers, controllers.count >= 4 {
            let titles = controllers.prefix(4).map { $0.tabBarItem.title ?? "" }
            let symbols = PPProDockArt.allCases.map { $0.symbol }
            let selectedSymbols = PPProDockArt.allCases.map { $0.selectedSymbol }
            overlay.configure(
                titles: titles,
                symbols: symbols,
                selectedSymbols: selectedSymbols,
                isRTL: Language.isRTL()
            )
            overlay.setSelectedIndex(selectedIndex, animated: false)
            for (index, controller) in controllers.prefix(4).enumerated() {
                overlay.setBadgeValue(controller.tabBarItem.badgeValue, for: index)
            }
        }
        return overlay
    }

    private func cancelCustomDockTransitionOverlay() {
        guard dockTransitionOverlay != nil || dockTransitionOwner != nil || tabBar.alpha < 1 else { return }
        dockTransitionToken &+= 1
        dockTransitionOverlay?.layer.removeAllAnimations()
        dockTransitionOverlay?.removeFromSuperview()
        dockTransitionOverlay = nil
        dockTransitionOwner = nil
        tabBar.alpha = 1
        view.setNeedsLayout()
    }

    @objc(animateCustomDockHiddenForPushOfController:animated:alongsideTransitionCoordinator:)
    public func animateCustomDockHidden(
        forPushOf controller: UIViewController,
        animated: Bool,
        alongsideTransitionCoordinator coordinator: UIViewControllerTransitionCoordinator?
    ) {
        guard controller.hidesBottomBarWhenPushed,
              let nav = controller.navigationController,
              selectedViewController === nav else { return }

        let priorControllers: [UIViewController]
        if let index = nav.viewControllers.firstIndex(where: { $0 === controller }) {
            priorControllers = Array(nav.viewControllers.prefix(upTo: index))
        } else {
            priorControllers = nav.viewControllers
        }
        guard !priorControllers.isEmpty,
              !priorControllers.contains(where: { $0.hidesBottomBarWhenPushed }),
              !tabBar.isHidden else { return }

        guard animated else {
            cancelCustomDockTransitionOverlay()
            return
        }

        runCustomDockSlideTransition(hiding: true, owner: controller, coordinator: coordinator)
    }

    @objc(animateCustomDockVisibleForPopOfController:animated:alongsideTransitionCoordinator:)
    public func animateCustomDockVisible(
        forPopOf controller: UIViewController,
        animated: Bool,
        alongsideTransitionCoordinator coordinator: UIViewControllerTransitionCoordinator?
    ) {
        guard controller.hidesBottomBarWhenPushed,
              let nav = controller.navigationController ?? (selectedViewController as? UINavigationController),
              selectedViewController === nav else { return }

        let remainingControllers = nav.viewControllers.filter { $0 !== controller }
        guard !remainingControllers.isEmpty,
              !remainingControllers.contains(where: { $0.hidesBottomBarWhenPushed }) else { return }

        guard animated else {
            cancelCustomDockTransitionOverlay()
            return
        }

        runCustomDockSlideTransition(hiding: false, owner: controller, coordinator: coordinator)
    }

    @objc(finishCustomDockTransitionForController:)
    public func finishCustomDockTransition(for controller: UIViewController) {
        guard dockTransitionOwner === controller,
              controller.transitionCoordinator == nil else { return }
        cancelCustomDockTransitionOverlay()
    }

    private func runCustomDockSlideTransition(
        hiding: Bool,
        owner: UIViewController,
        coordinator: UIViewControllerTransitionCoordinator?
    ) {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }

        dockTransitionToken &+= 1
        let token = dockTransitionToken
        dockTransitionOverlay?.layer.removeAllAnimations()
        dockTransitionOverlay?.removeFromSuperview()
        dockTransitionOverlay = nil
        dockTransitionOwner = owner

        let dockFrame = expectedBottomDockFrame()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let slideDistance: CGFloat = reduceMotion ? 0 : (dockFrame.height + 8)
        let hiddenTransform = CGAffineTransform(translationX: 0, y: slideDistance)

        let overlay = makeTransitionDockOverlay(frame: dockFrame)
        dockTransitionOverlay = overlay

        UIView.performWithoutAnimation {
            self.view.addSubview(overlay)
            overlay.setNeedsLayout()
            overlay.layoutIfNeeded()
            overlay.alpha = hiding ? 1 : 0
            overlay.transform = hiding ? .identity : hiddenTransform
            self.tabBar.alpha = 0
        }

        let applyTargetState: @MainActor () -> Void = {
            UIView.performWithoutAnimation {
                self.tabBar.alpha = 0
            }
            overlay.alpha = hiding ? 0 : 1
            overlay.transform = hiding ? hiddenTransform : .identity
        }

        let finalize: @MainActor (Bool) -> Void = { [weak self] cancelled in
            guard let self, self.dockTransitionToken == token else { return }
            let endedVisible = hiding ? cancelled : !cancelled

            if endedVisible {
                UIView.performWithoutAnimation {
                    if self.dockTransitionOverlay === overlay {
                        self.dockTransitionOverlay = nil
                    }
                    self.dockTransitionOwner = nil
                    if !self.tabBar.isHidden && !self.selectedDestinationHidesDock {
                        self.enforceBottomDockSafeArea()
                        self.tabBar.layoutIfNeeded()
                        self.customDock?.layoutIfNeeded()
                    }
                    self.tabBar.alpha = 1
                    overlay.removeFromSuperview()
                }
            } else {
                UIView.performWithoutAnimation {
                    overlay.removeFromSuperview()
                    if self.dockTransitionOverlay === overlay {
                        self.dockTransitionOverlay = nil
                    }
                    self.dockTransitionOwner = nil
                    self.tabBar.alpha = 0
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.dockTransitionToken == token else { return }
                    self.tabBar.alpha = 1
                }
            }
        }

        if let coordinator {
            coordinator.animate(
                alongsideTransition: { _ in
                    applyTargetState()
                },
                completion: { context in
                    finalize(context.isCancelled)
                }
            )
        } else {
            UIView.animate(
                withDuration: reduceMotion ? 0.16 : 0.28,
                delay: 0,
                options: [.beginFromCurrentState, .curveEaseInOut],
                animations: applyTargetState,
                completion: { finished in
                    finalize(!finished)
                }
            )
        }
    }

    // MARK: Appearance

    private func configureAppearance() {
        let metrics = UIFontMetrics(forTextStyle: .caption2)
        let hiddenTitleAttributes: [NSAttributedString.Key: Any] = [
            .font: metrics.scaledFont(for: Styling.fontMedium(10), maximumPointSize: 10, compatibleWith: traitCollection),
            .foregroundColor: UIColor.clear
        ]
        let hiddenBadgeAttributes: [NSAttributedString.Key: Any] = [
            .font: Styling.fontBold(10),
            .foregroundColor: UIColor.clear
        ]

        // The native bar stays in place for UITabBarController's safe-area,
        // selection and hidesBottomBarWhenPushed contracts. Only its artwork
        // is suppressed; the custom dock is rendered above it.
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = .ppSurface
        appearance.shadowColor = .clear

        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                       appearance.compactInlineLayoutAppearance] {
            layout.normal.titleTextAttributes = hiddenTitleAttributes
            layout.normal.iconColor = .clear
            layout.selected.titleTextAttributes = hiddenTitleAttributes
            layout.selected.iconColor = .clear
            for state in [layout.normal, layout.selected] {
                state.badgeBackgroundColor = .clear
                state.badgeTextAttributes = hiddenBadgeAttributes
            }
        }

        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = .clear
        tabBar.unselectedItemTintColor = .clear
        tabBar.isTranslucent = false
        tabBar.backgroundColor = .ppSurface
        tabBar.clipsToBounds = false
        tabBar.layer.masksToBounds = false
    }

    @objc private func dockTypeSizeChanged() {
        configureAppearance()
        customDock?.refreshForContentSizeCategory()
        view.setNeedsLayout()
    }

    private func installCustomDock() {
        guard customDock == nil else { return }
        let dock = PPProCustomDockView()
        dock.translatesAutoresizingMaskIntoConstraints = false
        dock.onSelectIndex = { [weak self] index in
            self?.selectDockItem(at: index)
        }
        tabBar.addSubview(dock)
        NSLayoutConstraint.activate([
            dock.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor),
            dock.topAnchor.constraint(equalTo: tabBar.topAnchor),
            dock.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor)
        ])
        customDock = dock
        refreshDockContent()
        tabBar.accessibilityElements = dock.accessibilityControls
    }

    private func refreshDockContent() {
        guard let controllers = viewControllers, controllers.count >= 4 else { return }
        let titles = controllers.prefix(4).map { $0.tabBarItem.title ?? "" }
        let symbols = PPProDockArt.allCases.map { $0.symbol }
        let selectedSymbols = PPProDockArt.allCases.map { $0.selectedSymbol }
        customDock?.configure(
            titles: titles,
            symbols: symbols,
            selectedSymbols: selectedSymbols,
            isRTL: Language.isRTL()
        )
        tabBar.accessibilityElements = customDock?.accessibilityControls
        lastDockSelectedIndex = nil
        syncDockSelection(animated: false)
        refreshDockBadges()
    }

    private func syncDockSelection(animated: Bool) {
        guard lastDockSelectedIndex != selectedIndex else { return }
        lastDockSelectedIndex = selectedIndex
        customDock?.setSelectedIndex(selectedIndex, animated: animated)
    }

    private func refreshDockBadges() {
        guard let controllers = viewControllers else { return }
        for (index, controller) in controllers.prefix(4).enumerated() {
            customDock?.setBadgeValue(controller.tabBarItem.badgeValue, for: index)
        }
    }

    private func selectDockItem(at index: Int) {
        guard let controllers = viewControllers,
              controllers.indices.contains(index),
              tabBarController(self, shouldSelect: controllers[index]) else { return }
        guard selectedIndex != index else {
            customDock?.setSelectedIndex(selectedIndex, animated: false)
            return
        }
        selectedIndex = index
        syncDockSelection(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: Tabs

    private func buildTabs() {
        // --- Pulse / Dashboard ---
        // Use NSClassFromString so we avoid hard import dependency in Swift
        let dashClass: UIViewController.Type? = NSClassFromString("AdminDashboardViewController") as? UIViewController.Type
        let dashVCInstance: UIViewController = dashClass?.init() ?? UIViewController()
        dashboardVC = dashVCInstance

        let dashNav = UINavigationController(rootViewController: dashboardVC)
        dashNav.view.backgroundColor = .ppBackground
        // Apply nav appearance if the category exists
        if dashNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            dashNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        let pulseTitle = Language.get("PulseCommand_Dock_Pulse", alter: "Pulse")
        dashNav.tabBarItem = PPProDockArt.item(.pulse, title: pulseTitle)
        dashNav.tabBarItem.tag = 0
        dashNav.tabBarItem.accessibilityLabel = pulseTitle

        // --- Tab 1: Manage (Operations Studio) ---
        // Driven exclusively by the dashboard's permission-derived command-center
        // store so unauthorized capabilities are never rendered (fail-closed).
        let manageTitle = Language.get("ProDock_Tab_Manage", alter: "Manage")
        let manageHost = PPProSurfaceTabController()
        manageHost.title = manageTitle
        manageHost.restorationIdentifier = "PPProManageTabRoot"
        manageHost.navigationItem.largeTitleDisplayMode = .never
        manageHost.dashboardProvider = { [weak self] in self?.dashboardVC }
        let manageNav = UINavigationController(rootViewController: manageHost)
        manageNav.view.backgroundColor = .ppBackground
        manageHost.makeChild = { [weak self, weak manageNav] surface in
            surface.makeOperationsStudioViewController { route in
                self?.pushRoute(route, in: manageNav)
            }
        }
        if manageNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            manageNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        manageNav.tabBarItem = PPProDockArt.item(.manage, title: manageTitle)
        manageNav.tabBarItem.tag = 1
        manageNav.tabBarItem.accessibilityLabel = manageTitle
        manageHostNav = manageNav

        // --- Tab 2: Connect (Unified Client Chats, Alerts & Priority Triage) ---
        let connectTitle = Language.get("ProDock_Tab_Connect", alter: "Connect")
        let connectHost = PPProSurfaceTabController()
        connectHost.title = connectTitle
        connectHost.restorationIdentifier = "PPProConnectTabRoot"
        connectHost.navigationItem.largeTitleDisplayMode = .never
        connectHost.dashboardProvider = { [weak self] in self?.dashboardVC }
        let connectNav = UINavigationController(rootViewController: connectHost)
        connectNav.view.backgroundColor = .ppBackground
        connectHost.makeChild = { [weak self, weak connectNav] surface in
            surface.makeConnectHubViewController { route in
                self?.pushRoute(route, in: connectNav)
            }
        }
        if connectNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            connectNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        connectNav.tabBarItem = PPProDockArt.item(.connect, title: connectTitle)
        connectNav.tabBarItem.tag = 2
        connectNav.tabBarItem.accessibilityLabel = connectTitle
        connectHostNav = connectNav

        // --- Tab 3: Business (Facility Identity, Plan & Account Governance) ---
        let businessTitle = Language.get("ProDock_Tab_Business", alter: "Business")
        let businessHost = PPProSurfaceTabController()
        businessHost.title = businessTitle
        businessHost.restorationIdentifier = "PPProBusinessTabRoot"
        businessHost.navigationItem.largeTitleDisplayMode = .never
        businessHost.dashboardProvider = { [weak self] in self?.dashboardVC }
        let businessNav = UINavigationController(rootViewController: businessHost)
        businessNav.view.backgroundColor = .ppBackground
        businessHost.makeChild = { [weak self, weak businessNav] surface in
            surface.makeBusinessHubViewController(
                onRoute: { route in
                    self?.pushRoute(route, in: businessNav)
                },
                onProfile: {
                    self?.pushRoute("profileSettings", in: businessNav)
                }
            )
        }
        if businessNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            businessNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        businessNav.tabBarItem = PPProDockArt.item(.business, title: businessTitle)
        businessNav.tabBarItem.tag = 3
        businessNav.tabBarItem.accessibilityLabel = businessTitle
        businessHostNav = businessNav

        viewControllers = [dashNav, manageNav, connectNav, businessNav]

        // Restore badges if already known
        applyBadges()

        // Ensure selected is Pulse on first build
        selectedIndex = 0
    }

    // MARK: Language

    private func observeLanguageChanges() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleLanguageChange),
                                               name: NSNotification.Name("LanguageDidChangeNotification"),
                                               object: nil)
    }

    @objc private func handleLanguageChange() {
        finishTabTransition()
        cancelCustomDockTransitionOverlay()
        // Rebuild titles and semantic
        view.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        tabBar.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        // Update titles in place without recreating stack to preserve nav history
        let pulseTitle = Language.get("PulseCommand_Dock_Pulse", alter: "Pulse")
        let manageTitle = Language.get("ProDock_Tab_Manage", alter: "Manage")
        let connectTitle = Language.get("ProDock_Tab_Connect", alter: "Connect")
        let businessTitle = Language.get("ProDock_Tab_Business", alter: "Business")
        viewControllers?[0].tabBarItem.title = pulseTitle
        viewControllers?[1].tabBarItem.title = manageTitle
        viewControllers?[2].tabBarItem.title = connectTitle
        viewControllers?[3].tabBarItem.title = businessTitle
        // Titles on hosted VCs also need refresh for nav bar visible title
        manageHostNav?.viewControllers.first?.title = manageTitle
        connectHostNav?.viewControllers.first?.title = connectTitle
        businessHostNav?.viewControllers.first?.title = businessTitle
        refreshDockContent()
        applyBadges()
    }

    @objc public func refreshForLanguageChange() {
        handleLanguageChange()
    }

    // MARK: Badges

    private func formattedBadge(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99+" : "\(count)"
    }

    private func applyBadges() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let vcs = self.viewControllers, vcs.count >= 4 else { return }

            let counts = [self.pulseBadgeCount, self.menuBadgeCount, self.notificationBadgeCount, self.businessBadgeCount]
            for (index, count) in counts.enumerated() {
                let item = vcs[index].tabBarItem
                if let text = self.formattedBadge(count) {
                    item?.badgeValue = text
                    item?.badgeColor = UIColor.ppPrimary
                } else {
                    item?.badgeValue = nil
                }
            }
            self.refreshDockBadges()
        }
    }

    @objc(updatePulseBadge:)
    public func updatePulseBadge(_ count: Int) {
        pulseBadgeCount = max(0, count)
        applyBadges()
    }

    @objc(updateMenuBadge:)
    public func updateMenuBadge(_ count: Int) {
        menuBadgeCount = max(0, count)
        applyBadges()
    }

    @objc(updateNotificationBadge:)
    public func updateNotificationBadge(_ count: Int) {
        notificationBadgeCount = max(0, count)
        applyBadges()
    }

    @objc(updateBusinessBadge:)
    public func updateBusinessBadge(_ count: Int) {
        businessBadgeCount = max(0, count)
        applyBadges()
    }

    @objc(updateAllTabBadgesWithUpdates:workspaces:unread:)
    public func updateAllTabBadges(updates: Int, workspaces: Int, unread: Int) {
        pulseBadgeCount = max(0, updates)
        menuBadgeCount = max(0, workspaces)
        notificationBadgeCount = max(0, unread)
        applyBadges()
    }

    @objc(updateAllTabBadgesWithUpdates:workspaces:unread:business:)
    public func updateAllTabBadges(updates: Int, workspaces: Int, unread: Int, business: Int) {
        pulseBadgeCount = max(0, updates)
        menuBadgeCount = max(0, workspaces)
        notificationBadgeCount = max(0, unread)
        businessBadgeCount = max(0, business)
        applyBadges()
    }

    @objc public func updateCombinedBadge(inbox: Int, support: Int) {
        updateNotificationBadge(inbox + support)
    }

    @objc public func updateNotificationBadgeNumber(_ number: NSNumber) {
        updateNotificationBadge(number.intValue)
    }

    @objc public func updateCombinedBadgeNumber(inbox: NSNumber, support: NSNumber) {
        updateCombinedBadge(inbox: inbox.intValue, support: support.intValue)
    }

    // MARK: Routing

    // Reuse the signed-in dashboard's checks for pickup/fleet recovery. A sheet
    // must never instantiate a management screen from a server-provided string.
    @objc(canOpenFulfillmentSetup:)
    public func canOpenFulfillmentSetup(_ route: String) -> Bool {
        guard route == "branchesManagement" || route == "deliveryCompany",
              let host = dashboardVC as? PPProCommandCenterDashboardHost else { return false }
        return host.pp_allowsDashboardRoute(route)
    }

    @objc(openFulfillmentSetup:inNavigationController:)
    public func openFulfillmentSetup(_ route: String, in navigation: UINavigationController) {
        guard navigation.tabBarController === self, canOpenFulfillmentSetup(route) else { return }
        pushRoute(route, in: navigation)
    }

    private func pushRoute(_ route: String, in nav: UINavigationController?) {
        guard let nav, !route.isEmpty else { return }
        finishTabTransition()

        switch route {
        case "__dockPopToRoot":
            selectedIndex = 0
            if let dashNav = viewControllers?.first as? UINavigationController {
                dashNav.popToRootViewController(animated: true)
            }
            return
        case "__menuMap", "__manage":
            selectedIndex = 1
            return
        case "__connect":
            selectedIndex = 2
            return
        case "__more", "__business":
            selectedIndex = 3
            return
        default:
            break
        }

        // Single authoritative, permission-gated route dispatcher owned by
        // AdminDashboardViewController. Pushes directly onto the active tab's
        // UINavigationController so Manage, Connect, and Business never bypass
        // permission gates or flicker back to tab 0.
        if let host = dashboardVC as? PPProCommandCenterDashboardHost {
            host.pp_routeCommandCenterRoute(route, inNavigationController: nav)
            return
        }

        // Fail-closed compatibility path if a custom harness injects a non-host
        // dashboard controller without the typed routing protocol.
        if let dashVC = dashboardVC as? NSObject,
           dashVC.responds(to: Selector(("pp_routeCommandCenterRoute:"))) {
            selectedIndex = 0
            DispatchQueue.main.async {
                _ = dashVC.perform(Selector(("pp_routeCommandCenterRoute:")), with: route)
            }
        }
    }

    private func pushDestination(_ vc: UIViewController, in nav: UINavigationController) {
        vc.hidesBottomBarWhenPushed = true
        nav.pushViewController(vc, animated: true)
    }

    // MARK: UITabBarControllerDelegate

    public func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        // Settle the current destination before a rapid retap starts another
        // transition. UIKit remains the only selection/navigation owner.
        finishTabTransition()
        UISelectionFeedbackGenerator().selectionChanged()
        return true
    }

    public func tabBarController(_ tabBarController: UITabBarController,
                                 animationControllerForTransitionFrom fromVC: UIViewController,
                                 to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        finishTabTransition()
        guard fromVC !== toVC, viewIfLoaded?.window != nil,
              UIApplication.shared.applicationState == .active,
              let controllers = viewControllers,
              let fromIndex = controllers.firstIndex(of: fromVC),
              let toIndex = controllers.firstIndex(of: toVC) else { return nil }

        let logicalDirection: CGFloat = toIndex > fromIndex ? 1 : -1
        let animator = PPProTabTransitionAnimator(
            direction: Language.isRTL() ? -logicalDirection : logicalDirection,
            reduceMotion: UIAccessibility.isReduceMotionEnabled
        )
        tabTransition = animator
        return animator
    }

    public func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        // Programmatic route selection and custom dock taps both converge here
        // or through viewDidLayoutSubviews; UIKit remains the state owner.
        cancelCustomDockTransitionOverlay()
        syncDockSelection(animated: !UIAccessibility.isReduceMotionEnabled)
    }
}


// MARK: - Admin V6 matched bottom dock

/// UIKit rendering of Admin's V6GlobalTabBar command rail.
/// UITabBarController remains the sole navigation and visibility owner.
@MainActor
private final class PPProCustomDockView: UIView {
    private let materialSurface = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private let hairline = UIView()
    private let scrollView = UIScrollView()
    private let itemsStack = UIStackView()
    private let selectionPlate = UIView()
    private let selectionSignature = UIView()
    private var buttons: [PPProDockItemControl] = []
    private var fillStackWidthConstraint: NSLayoutConstraint!
    private var fixedStackWidthConstraint: NSLayoutConstraint!
    private var selectedIndex = 0
    private var isScrollingRail = false

    private let railSpacing: CGFloat = 4
    private let phoneHorizontalInset: CGFloat = 12
    private let wideHorizontalInset: CGFloat = 20
    private let wideRailMaximum: CGFloat = 760

    var onSelectIndex: ((Int) -> Void)?
    var accessibilityControls: [Any] { buttons }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        clipsToBounds = false

        materialSurface.translatesAutoresizingMaskIntoConstraints = false
        materialSurface.clipsToBounds = true
        materialSurface.layer.cornerRadius = 0
        addSubview(materialSurface)

        // The scroll viewport is laid out from the Admin rail's measured
        // horizontal geometry; its content remains Auto Layout driven.
        scrollView.backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.clipsToBounds = true
        scrollView.isAccessibilityElement = false
        materialSurface.contentView.addSubview(scrollView)

        itemsStack.axis = .horizontal
        itemsStack.alignment = .fill
        itemsStack.distribution = .fillEqually
        itemsStack.spacing = railSpacing
        itemsStack.translatesAutoresizingMaskIntoConstraints = false
        itemsStack.clipsToBounds = false
        itemsStack.isAccessibilityElement = false
        scrollView.addSubview(itemsStack)

        selectionPlate.layer.cornerRadius = 15
        selectionPlate.layer.cornerCurve = .continuous
        selectionPlate.isUserInteractionEnabled = false
        selectionPlate.isAccessibilityElement = false
        itemsStack.insertSubview(selectionPlate, at: 0)
        selectionSignature.layer.cornerRadius = 1
        selectionSignature.isUserInteractionEnabled = false
        selectionSignature.isAccessibilityElement = false
        selectionPlate.addSubview(selectionSignature)

        hairline.isAccessibilityElement = false
        materialSurface.contentView.addSubview(hairline)

        fillStackWidthConstraint = itemsStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        fixedStackWidthConstraint = itemsStack.widthAnchor.constraint(equalToConstant: 0)
        fixedStackWidthConstraint.isActive = false

        NSLayoutConstraint.activate([
            materialSurface.leadingAnchor.constraint(equalTo: leadingAnchor),
            materialSurface.trailingAnchor.constraint(equalTo: trailingAnchor),
            materialSurface.topAnchor.constraint(equalTo: topAnchor),
            materialSurface.bottomAnchor.constraint(equalTo: bottomAnchor),

            itemsStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            itemsStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            itemsStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            itemsStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            itemsStack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            fillStackWidthConstraint
        ])

        refreshAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(titles: [String], symbols: [String], selectedSymbols: [String], isRTL: Bool) {
        guard titles.count == symbols.count, titles.count == selectedSymbols.count else { return }

        for arranged in itemsStack.arrangedSubviews {
            itemsStack.removeArrangedSubview(arranged)
            arranged.removeFromSuperview()
        }
        buttons.removeAll(keepingCapacity: true)

        for (index, values) in zip(titles, zip(symbols, selectedSymbols)).enumerated() {
            let button = PPProDockItemControl(
                index: index,
                title: values.0,
                symbol: values.1.0,
                selectedSymbol: values.1.1
            )
            button.addTarget(self, action: #selector(didTapItem(_:)), for: .touchUpInside)
            button.onHighlightChanged = { [weak self, weak button] highlighted in
                guard let self, let button, button.index == self.selectedIndex else { return }
                self.setSelectionPlateHighlighted(highlighted)
            }
            buttons.append(button)
            itemsStack.addArrangedSubview(button)
        }

        let direction: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        semanticContentAttribute = direction
        scrollView.semanticContentAttribute = direction
        itemsStack.semanticContentAttribute = direction
        accessibilityElements = buttons
        selectedIndex = min(selectedIndex, max(0, buttons.count - 1))
        setNeedsLayout()
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        guard buttons.indices.contains(index) else { return }
        selectedIndex = index
        for (buttonIndex, button) in buttons.enumerated() {
            button.setDockSelected(buttonIndex == index)
        }

        scrollView.layoutIfNeeded()
        itemsStack.layoutIfNeeded()
        if isScrollingRail {
            let target = buttons[index].frame.insetBy(dx: -2, dy: 0)
            scrollView.scrollRectToVisible(target, animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }
        updateSelectionPlate(animated: animated)
    }

    func setBadgeValue(_ value: String?, for index: Int) {
        guard buttons.indices.contains(index) else { return }
        buttons[index].setBadgeValue(value)
    }

    func preferredContentHeight(forWidth width: CGFloat) -> CGFloat {
        let layout = railLayout(for: width)
        let labelWidth = max(1, layout.itemWidth - 6)
        let labelHeight = buttons.map { $0.preferredTitleHeight(for: labelWidth) }.max() ?? 16
        let rowHeight = max(48, ceil(25 + 3 + labelHeight + 12))
        return ceil(8 + rowHeight + 4)
    }

    func refreshForContentSizeCategory() {
        buttons.forEach { $0.refreshTypography() }
        setNeedsLayout()
        superview?.setNeedsLayout()
    }

    private func railLayout(for width: CGFloat) -> (originX: CGFloat, width: CGFloat, itemWidth: CGFloat, needsScrolling: Bool, widePad: Bool) {
        let widePad = UIDevice.current.userInterfaceIdiom == .pad && width >= 880
        let railWidth = widePad
            ? min(wideRailMaximum, max(0, width - wideHorizontalInset * 2))
            : max(0, width - phoneHorizontalInset * 2)
        let count = max(1, buttons.count)
        let accessibilitySize = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let minimumScrollableWidth = CGFloat(count) * 60 + CGFloat(max(0, count - 1)) * railSpacing
        let needsScrolling = accessibilitySize || railWidth < minimumScrollableWidth
        let itemWidth = needsScrolling
            ? (accessibilitySize ? 104 : 76)
            : max(0, (railWidth - CGFloat(max(0, count - 1)) * railSpacing) / CGFloat(count))
        return ((width - railWidth) / 2, railWidth, itemWidth, needsScrolling, widePad)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        // Match Admin's 8pt top / 4pt bottom rail rhythm and preserve the
        // window's real home-indicator inset beneath the full-width material.
        let bottomInset = min(bounds.height, window?.safeAreaInsets.bottom ?? safeAreaInsets.bottom)
        let bottomSpacer = max(10, bottomInset)
        let rowHeight = max(48, bounds.height - bottomSpacer - 12)
        let layout = railLayout(for: bounds.width)
        let wasScrolling = isScrollingRail
        isScrollingRail = layout.needsScrolling

        scrollView.frame = CGRect(x: layout.originX, y: 8, width: layout.width, height: rowHeight)
        itemsStack.layoutMargins = layout.needsScrolling
            ? UIEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            : .zero
        itemsStack.isLayoutMarginsRelativeArrangement = layout.needsScrolling

        if layout.needsScrolling {
            fillStackWidthConstraint.isActive = false
            fixedStackWidthConstraint.constant = ceil(
                layout.itemWidth * CGFloat(buttons.count) +
                CGFloat(max(0, buttons.count - 1)) * railSpacing + 4
            )
            fixedStackWidthConstraint.isActive = true
        } else {
            fixedStackWidthConstraint.isActive = false
            fillStackWidthConstraint.isActive = true
        }

        let highContrast = traitCollection.accessibilityContrast == .high
        hairline.frame = CGRect(x: 0, y: 0, width: bounds.width, height: highContrast ? 1 : 0.5)
        scrollView.layoutIfNeeded()
        itemsStack.layoutIfNeeded()
        if layout.needsScrolling, !wasScrolling, buttons.indices.contains(selectedIndex) {
            scrollView.scrollRectToVisible(buttons[selectedIndex].frame, animated: false)
        }
        updateSelectionPlate(animated: false)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let appearanceChanged = previousTraitCollection == nil ||
            previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true ||
            previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast
        let typeChanged = previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
        if appearanceChanged { refreshAppearance() }
        if typeChanged { refreshForContentSizeCategory() }
    }

    private func refreshAppearance() {
        let highContrast = traitCollection.accessibilityContrast == .high
        let reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
        if reduceTransparency || highContrast {
            materialSurface.effect = nil
            materialSurface.contentView.backgroundColor = .ppSurface
        } else {
            materialSurface.effect = UIBlurEffect(style: .systemMaterial)
            let alpha: CGFloat = traitCollection.userInterfaceStyle == .dark ? 0.88 : 0.94
            materialSurface.contentView.backgroundColor = UIColor.ppSurface.withAlphaComponent(alpha)
        }

        hairline.backgroundColor = UIColor.ppSurfaceBorder.withAlphaComponent(highContrast ? 1 : 0.55)
        selectionPlate.backgroundColor = UIColor.ppPrimary.withAlphaComponent(
            traitCollection.userInterfaceStyle == .dark ? 0.23 : 0.10
        )
        selectionPlate.layer.borderWidth = highContrast ? 1.5 : 0
        selectionPlate.layer.borderColor = UIColor.ppPrimary.cgColor
        selectionSignature.backgroundColor = .ppPrimary
        setNeedsLayout()
    }

    private func setSelectionPlateHighlighted(_ highlighted: Bool) {
        let changes = {
            self.selectionPlate.transform = highlighted
                ? CGAffineTransform(scaleX: 0.96, y: 0.96)
                : .identity
            self.selectionPlate.alpha = highlighted ? 0.76 : 1
        }
        if UIAccessibility.isReduceMotionEnabled {
            changes()
        } else {
            UIView.animate(
                withDuration: 0.12,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                animations: changes
            )
        }
    }

    private func updateSelectionPlate(animated: Bool) {
        guard buttons.indices.contains(selectedIndex) else {
            selectionPlate.isHidden = true
            return
        }
        selectionPlate.isHidden = false
        let targetFrame = buttons[selectedIndex].frame
        let highContrast = traitCollection.accessibilityContrast == .high
        let changes = {
            self.selectionPlate.frame = targetFrame
            self.selectionPlate.transform = .identity
            self.selectionPlate.alpha = 1
            self.selectionPlate.layer.cornerRadius = 15
            self.selectionSignature.frame = CGRect(
                x: (targetFrame.width - 20) / 2,
                y: 2,
                width: 20,
                height: highContrast ? 3 : 2
            )
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.32,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: changes
            )
        } else {
            changes()
        }
    }

    @objc private func didTapItem(_ sender: PPProDockItemControl) {
        onSelectIndex?(sender.index)
    }
}

@MainActor
private final class PPProDockItemControl: UIControl {
    let index: Int
    private var title: String
    private let symbol: String
    private let selectedSymbol: String
    private let contentStack = UIStackView()
    private let iconPlate = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let badgePill = UIView()
    private let badgeLabel = UILabel()
    private var iconWidth: NSLayoutConstraint!
    private var iconHeight: NSLayoutConstraint!
    private var dockSelected = false
    var onHighlightChanged: ((Bool) -> Void)?

    override init(frame: CGRect) {
        index = 0
        title = ""
        symbol = "circle"
        selectedSymbol = "circle.fill"
        super.init(frame: frame)
        configureControl()
    }

    init(index: Int, title: String, symbol: String, selectedSymbol: String) {
        self.index = index
        self.title = title
        self.symbol = symbol
        self.selectedSymbol = selectedSymbol
        super.init(frame: .zero)
        configureControl()
        updateTitle(title)
        applyDockSelection(false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureControl() {
        isAccessibilityElement = true
        accessibilityTraits = .button
        layer.cornerCurve = .continuous
        backgroundColor = .clear

        iconPlate.backgroundColor = .clear
        iconPlate.layer.cornerRadius = 8
        iconPlate.layer.cornerCurve = .continuous
        iconPlate.translatesAutoresizingMaskIntoConstraints = false
        iconPlate.addSubview(iconView)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWidth = iconView.widthAnchor.constraint(equalToConstant: 20)
        iconHeight = iconView.heightAnchor.constraint(equalToConstant: 20)
        NSLayoutConstraint.activate([
            iconPlate.widthAnchor.constraint(equalToConstant: 25),
            iconPlate.heightAnchor.constraint(equalToConstant: 25),
            iconView.centerXAnchor.constraint(equalTo: iconPlate.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconPlate.centerYAnchor),
            iconWidth,
            iconHeight
        ])

        contentStack.axis = .vertical
        contentStack.alignment = .center
        contentStack.distribution = .fill
        contentStack.spacing = 3
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(iconPlate)

        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.adjustsFontSizeToFitWidth = false
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        contentStack.addArrangedSubview(titleLabel)
        addSubview(contentStack)

        badgePill.backgroundColor = .ppPrimary
        badgePill.layer.cornerRadius = 7.5
        badgePill.clipsToBounds = true
        badgePill.isHidden = true
        badgePill.translatesAutoresizingMaskIntoConstraints = false
        badgePill.addSubview(badgeLabel)
        badgeLabel.font = Styling.fontBold(9)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgePill)

        NSLayoutConstraint.activate([
            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 3),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -3),

            badgePill.heightAnchor.constraint(equalToConstant: 15),
            badgePill.widthAnchor.constraint(greaterThanOrEqualToConstant: 15),
            badgePill.topAnchor.constraint(equalTo: iconPlate.topAnchor, constant: -3),
            badgePill.trailingAnchor.constraint(equalTo: iconPlate.trailingAnchor, constant: 7),
            badgeLabel.leadingAnchor.constraint(equalTo: badgePill.leadingAnchor, constant: 4),
            badgeLabel.trailingAnchor.constraint(equalTo: badgePill.trailingAnchor, constant: -4),
            badgeLabel.topAnchor.constraint(equalTo: badgePill.topAnchor),
            badgeLabel.bottomAnchor.constraint(equalTo: badgePill.bottomAnchor)
        ])
        refreshTypography()
        applyDockSelection(false)
    }

    func updateTitle(_ value: String) {
        title = value
        titleLabel.text = value
        accessibilityLabel = value
        accessibilityIdentifier = "pro.rootTab.\(index)"
        refreshTypography()
    }

    func setBadgeValue(_ value: String?) {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        badgeLabel.text = normalized
        badgePill.isHidden = normalized?.isEmpty != false
        accessibilityValue = normalized
    }

    func preferredTitleHeight(for width: CGFloat) -> CGFloat {
        titleLabel.preferredMaxLayoutWidth = width
        let measured = titleLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return max(titleLabel.font.lineHeight, ceil(measured))
    }

    func refreshTypography() {
        let baseFont = dockSelected ? Styling.fontBold(13) : Styling.fontMedium(13)
        titleLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: baseFont,
            compatibleWith: traitCollection
        )
        titleLabel.numberOfLines = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 0 : 2
        setNeedsLayout()
    }

    func setDockSelected(_ selected: Bool) {
        guard dockSelected != selected else { return }
        dockSelected = selected
        accessibilityTraits = selected ? [.button, .selected] : .button
        applyDockSelection(selected)
    }

    private func applyDockSelection(_ selected: Bool) {
        iconView.tintColor = selected ? .ppPrimary : .ppTextSecondary
        titleLabel.textColor = selected ? .ppTextPrimary : .ppTextSecondary
        let symbolName = selected ? selectedSymbol : symbol
        iconView.image = UIImage(
            systemName: symbolName,
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 20,
                weight: selected ? .semibold : .medium
            )
        )
        refreshTypography()
    }

    override var isHighlighted: Bool {
        didSet {
            onHighlightChanged?(isHighlighted)
            let changes = {
                self.transform = self.isHighlighted
                    ? CGAffineTransform(scaleX: 0.96, y: 0.96)
                    : .identity
                self.alpha = self.isHighlighted ? 0.76 : 1
            }
            if UIAccessibility.isReduceMotionEnabled {
                changes()
            } else {
                UIView.animate(
                    withDuration: 0.12,
                    delay: 0,
                    options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                    animations: changes
                )
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            refreshTypography()
        }
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true {
            applyDockSelection(dockSelected)
        }
    }
}


/// Animates only the tab content. The system tab bar keeps its own selection
/// treatment, safe areas and accessibility; each navigation stack stays alive.
@MainActor
private final class PPProTabTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let direction: CGFloat
    private let reduceMotion: Bool
    private var propertyAnimator: UIViewPropertyAnimator?

    init(direction: CGFloat, reduceMotion: Bool) {
        self.direction = direction
        self.reduceMotion = reduceMotion
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        reduceMotion ? 0.14 : 0.26
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        interruptibleAnimator(using: transitionContext).startAnimation()
    }

    func interruptibleAnimator(using transitionContext: UIViewControllerContextTransitioning) -> UIViewImplicitlyAnimating {
        if let propertyAnimator { return propertyAnimator }

        let animator = UIViewPropertyAnimator(duration: transitionDuration(using: transitionContext), curve: .easeOut)
        propertyAnimator = animator
        guard let fromView = transitionContext.view(forKey: .from),
              let toView = transitionContext.view(forKey: .to),
              let toVC = transitionContext.viewController(forKey: .to) else {
            animator.addCompletion { _ in transitionContext.completeTransition(false) }
            return animator
        }

        let fromAlpha = fromView.alpha
        let toAlpha = toView.alpha
        let fromTransform = fromView.transform
        let toTransform = toView.transform
        let distance: CGFloat = reduceMotion ? 0 : 16 * direction
        toView.frame = transitionContext.finalFrame(for: toVC)
        transitionContext.containerView.addSubview(toView)
        toView.layoutIfNeeded()
        toView.alpha = 0
        toView.transform = toTransform.translatedBy(x: distance, y: 0)

        animator.addAnimations {
            fromView.alpha = 0
            fromView.transform = fromTransform.translatedBy(x: -distance, y: 0)
            toView.alpha = toAlpha
            toView.transform = toTransform
        }
        animator.addCompletion { _ in
            let completed = !transitionContext.transitionWasCancelled
            fromView.alpha = fromAlpha
            fromView.transform = fromTransform
            toView.alpha = toAlpha
            toView.transform = toTransform
            if !completed { toView.removeFromSuperview() }
            transitionContext.completeTransition(completed)
        }
        return animator
    }

    func finishImmediately() {
        guard let propertyAnimator, propertyAnimator.state == .active else { return }
        propertyAnimator.stopAnimation(false)
        propertyAnimator.finishAnimation(at: .end)
    }

    func animationEnded(_ transitionCompleted: Bool) {
        propertyAnimator = nil
    }
}


// MARK: - Typed Dashboard Host Bridge

@objc public protocol PPProCommandCenterDashboardHost: AnyObject {
    @objc(pp_allowsDashboardRoute:) func pp_allowsDashboardRoute(_ route: String) -> Bool
    @objc func pp_routeCommandCenterRoute(_ route: String, inNavigationController navigationController: UINavigationController?)
    @objc func pp_commandCenterSurfaceController() -> PPProCommandCenterSurfaceController?
}

// MARK: - Surface-backed tab host
//
// Embeds a store-driven surface owned by the dashboard's
// `PPProCommandCenterSurfaceController`, so a tab lists only what Objective-C
// actually granted. Uses the typed `PPProCommandCenterDashboardHost` protocol
// rather than KVC. If unreachable this shows the existing locked copy rather
// than an ungated list — fail closed.
private final class PPProSurfaceTabController: UIViewController {
    var dashboardProvider: (() -> UIViewController?)?
    var makeChild: ((PPProCommandCenterSurfaceController) -> UIViewController)?

    private var embedded: UIViewController?
    private let lockedLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.ppBackground

        lockedLabel.text = Language.get("MenuMap_Locked_Subtitle", alter: nil)
        lockedLabel.textColor = UIColor.ppTextSecondary
        lockedLabel.numberOfLines = 0
        lockedLabel.textAlignment = .center
        let baseFont = Styling.fontRegular(14) ?? UIFont.systemFont(ofSize: 14)
        lockedLabel.font = Styling.scaledFont(for: baseFont, textStyle: .subheadline) ?? baseFont
        lockedLabel.adjustsFontForContentSizeCategory = true
        lockedLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lockedLabel)
        NSLayoutConstraint.activate([
            lockedLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            lockedLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            lockedLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        embedIfPossible()
    }

    private func embedIfPossible() {
        guard embedded == nil, let makeChild else { return }
        guard let host = dashboardProvider?() as? PPProCommandCenterDashboardHost,
              let surface = host.pp_commandCenterSurfaceController()
        else { return }

        let child = makeChild(surface)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(child)
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
        embedded = child
        lockedLabel.isHidden = true
    }
}


// ═══════════════════════════════════════════════════════════════════════════
// MARK: - LUMA Root Tab Screens (Manage · Connect · Business)
//
// Invented from first principles to replace Menu, Notifications, and More
// while preserving Tab 0 (Pulse) and Objective-C fail-closed route authority.
// ═══════════════════════════════════════════════════════════════════════════

private struct PPProTabCardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct PPProTabDegradedBanner: View {
    let canRetry: Bool
    let palette: PPProPalette
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(uiColor: .ppWarning))
                .accessibilityHidden(true)

            Text(Language.get("ProManage_Degraded_Title", alter: "Some live counts could not refresh"))
                .font(PPProType.medium(14, relativeTo: .subheadline))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if canRetry {
                Button(action: onRetry) {
                    Text(Language.get("ProManage_Degraded_Retry", alter: "Retry"))
                        .font(PPProType.bold(13, relativeTo: .footnote))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.accent, in: Capsule())
                }
                .buttonStyle(PPProTabCardPressStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(uiColor: .ppWarning).opacity(palette.isDark ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                .stroke(Color(uiColor: .ppWarning).opacity(0.35), lineWidth: 1)
        )
    }
}

private struct PPProTabLoadingCard: View {
    let title: String
    let subtitle: String
    let palette: PPProPalette

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(palette.accent)
            Text(title)
                .font(PPProType.bold(17, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(PPProType.regular(14, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: 0.8)
        )
    }
}

private struct PPProTabSectionHeader: View {
    let title: String
    var subtitle: String? = nil
    let palette: PPProPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(PPProType.bold(18, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(PPProType.regular(13, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PPProTabActionRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var badgeCount: Int = 0
    var isDestructive: Bool = false
    let palette: PPProPalette
    let onTap: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(palette.isDark ? 0.22 : 0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(PPProType.bold(15, relativeTo: .body))
                        .foregroundStyle(isDestructive ? Color(uiColor: .ppError) : palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(PPProType.regular(13, relativeTo: .footnote))
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if badgeCount > 0 {
                    Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(tint, in: Capsule())
                }

                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(contrast == .increased ? 1 : 0.7))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
        .accessibilityElement(children: .combine)
    }
}

private struct PPProBusinessAvatarBadge: View {
    let urlString: String
    let displayName: String
    let palette: PPProPalette
    var size: CGFloat = 58

    private var initials: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "P" }
        let parts = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        if parts.count >= 2, let first = parts[0].first, let second = parts[1].first {
            return "\(first)\(second)".uppercased()
        }
        return String(trimmed.prefix(1)).uppercased()
    }

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty:
                        PPPeekabooAvatar(name: displayName)
                    default:
                        monogram
                    }
                }
            } else {
                monogram
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.hairline, lineWidth: 1)
        )
        .accessibilityHidden(true)
    }

    private var monogram: some View {
        ZStack {
            LinearGradient(
                colors: [palette.accent, palette.accentStrong],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(initials)
                .font(PPProType.bold(size * 0.36, relativeTo: .title3))
                .foregroundStyle(.white)
        }
    }
}

// MARK: - Tab 1: Manage (Operations Studio)

struct PPProOperationsStudioDestinationView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        PPProOperationsStudioView(
            snapshot: snapshot,
            palette: palette,
            onRoute: onRoute
        )
        .environment(\.layoutDirection, snapshot.isRTL ? .rightToLeft : .leftToRight)
    }
}

private struct PPProOperationsStudioView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all, active, commerce, logistics
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return Language.get("ProManage_Filter_All", alter: "All")
            case .active: return Language.get("ProManage_Filter_Active", alter: "Needs Action")
            case .commerce: return Language.get("ProManage_Filter_Commerce", alter: "Commerce & Care")
            case .logistics: return Language.get("ProManage_Filter_Logistics", alter: "Logistics")
            }
        }
    }

    let snapshot: PPProCommandCenterSnapshot
    let palette: PPProPalette
    let onRoute: (String) -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var selectedFilter: Filter = .all

    private var activeQueues: [PPProCommandCapability] {
        snapshot.capabilities
            .filter { $0.actionCount > 0 }
            .sorted { $0.actionCount > $1.actionCount }
    }

    private var filteredCapabilities: [PPProCommandCapability] {
        switch selectedFilter {
        case .all:
            return snapshot.capabilities
        case .active:
            return snapshot.capabilities.filter { $0.actionCount > 0 }
        case .commerce:
            return snapshot.capabilities.filter { !isLogistics($0) }
        case .logistics:
            return snapshot.capabilities.filter(isLogistics)
        }
    }

    private func isLogistics(_ capability: PPProCommandCapability) -> Bool {
        ["delivery", "deliveryCompany", "driverCockpit", "fulfillment"].contains(capability.id)
    }

    private var canViewDeliveryMembers: Bool {
        snapshot.capabilities.contains(where: { $0.id == "deliveryCompany" }) &&
        PPDeliveryCompanyService.shared().verifiedProfile?.canViewMembers() == true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroHeader

                if snapshot.isOperationalDegraded {
                    PPProTabDegradedBanner(
                        canRetry: snapshot.canRetryOperationalData,
                        palette: palette,
                        onRetry: { onRoute("__retryCommandData") }
                    )
                }

                if snapshot.isOperationalLoading && snapshot.capabilities.isEmpty {
                    PPProTabLoadingCard(
                        title: Language.get("ProManage_Loading_Title", alter: "Syncing workspaces…"),
                        subtitle: Language.get("ProManage_Loading_Subtitle", alter: "Loading your authorized modules and live queues."),
                        palette: palette
                    )
                } else if snapshot.capabilities.isEmpty {
                    lockedCard
                } else {
                    if !activeQueues.isEmpty {
                        liveQueueSection
                    }

                    modulesSection

                    if snapshot.canAccessBranches || canViewDeliveryMembers {
                        fieldSupportSection
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: 880)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.get("ProManage_Eyebrow", alter: "Operations Studio"))
                        .font(PPProType.medium(13, relativeTo: .footnote))
                        .foregroundStyle(palette.accent)
                    Text(Language.get("ProManage_Title", alter: "Manage"))
                        .font(PPProType.bold(28, relativeTo: .largeTitle))
                        .foregroundStyle(palette.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                let isBusy = snapshot.actionCount > 0
                let statusColor = Color(uiColor: isBusy ? .ppWarning : .ppSuccess)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(Language.get(isBusy ? "ProManage_Status_Active" : "ProManage_Status_Calm", alter: isBusy ? "Live" : "Clear"))
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .foregroundStyle(statusColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(statusColor.opacity(palette.isDark ? 0.20 : 0.12), in: Capsule())
            }

            let metricLayout = sizeCategory.isAccessibilityCategory
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))

            metricLayout {
                metricTile(
                    value: "\(snapshot.workspaceCount)",
                    label: Language.get("ProManage_Metric_Modules", alter: "Modules"),
                    symbol: "square.stack.3d.up.fill",
                    tint: palette.accent
                )
                metricTile(
                    value: "\(snapshot.actionCount)",
                    label: Language.get("ProManage_Metric_Queue", alter: "In Queue"),
                    symbol: "bolt.fill",
                    tint: snapshot.actionCount > 0 ? Color(uiColor: .ppWarning) : Color(uiColor: .ppSuccess)
                )
            }
        }
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.4 : 0.8)
        )
    }

    private func metricTile(value: String, label: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(palette.isDark ? 0.22 : 0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(PPProType.bold(20, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                Text(label)
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.canvas, in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var liveQueueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProManage_LiveQueue_Title", alter: "Live Demand"),
                subtitle: Language.get("ProManage_LiveQueue_Subtitle", alter: "Active queues requiring immediate handling"),
                palette: palette
            )

            VStack(spacing: 10) {
                ForEach(activeQueues) { capability in
                    let theme = PPProCapabilityTheme.resolve(for: capability, isDark: palette.isDark)
                    Button {
                        onRoute(capability.routeTag)
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LinearGradient(colors: theme.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 44, height: 44)
                                Image(systemName: capability.symbolName)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(capability.title)
                                    .font(PPProType.bold(16, relativeTo: .headline))
                                    .foregroundStyle(palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(capability.subtitle)
                                    .font(PPProType.regular(13, relativeTo: .footnote))
                                    .foregroundStyle(palette.secondary)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .trailing, spacing: 4) {
                                Text(capability.actionCount > 99 ? "99+" : "\(capability.actionCount)")
                                    .font(PPProType.bold(14, relativeTo: .subheadline))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(theme.accent, in: Capsule())

                                Text(Language.get("ProManage_OpenQueue", alter: "Open"))
                                    .font(PPProType.medium(12, relativeTo: .caption))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .padding(14)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                                .stroke(theme.accent.opacity(contrast == .increased ? 0.8 : 0.35), lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(PPProTabCardPressStyle())
                }
            }
        }
    }

    private var modulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProManage_Modules_Title", alter: "Authorized Workspaces"),
                subtitle: Language.get("ProManage_Modules_Subtitle", alter: "Server-verified modules active on your account"),
                palette: palette
            )

            if snapshot.capabilities.count >= 3 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases) { filter in
                            let isSelected = selectedFilter == filter
                            Button {
                                guard selectedFilter != filter else { return }
                                UISelectionFeedbackGenerator().selectionChanged()
                                if reduceMotion {
                                    selectedFilter = filter
                                } else {
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                        selectedFilter = filter
                                    }
                                }
                            } label: {
                                Text(filter.title)
                                    .font(isSelected ? PPProType.bold(13, relativeTo: .footnote) : PPProType.medium(13, relativeTo: .footnote))
                                    .foregroundStyle(isSelected ? Color.white : palette.text)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .frame(minHeight: 36)
                                    .background(
                                        isSelected ? palette.accent : palette.surface,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                isSelected
                                                    ? (contrast == .increased ? Color.white.opacity(0.85) : palette.accentStrong.opacity(0.35))
                                                    : palette.hairline,
                                                lineWidth: contrast == .increased ? 1.3 : 0.8
                                            )
                                    )
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(PPProTabCardPressStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if filteredCapabilities.isEmpty {
                VStack(spacing: 10) {
                    Text(Language.get("ProManage_FilterEmpty_Title", alter: "No modules match this filter"))
                        .font(PPProType.medium(15, relativeTo: .body))
                        .foregroundStyle(palette.secondary)
                    Button {
                        selectedFilter = .all
                    } label: {
                        Text(Language.get("ProManage_FilterEmpty_Reset", alter: "Show all"))
                            .font(PPProType.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(palette.accent)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
            } else {
                let columns: [GridItem] = (horizontalSizeClass == .regular && !sizeCategory.isAccessibilityCategory)
                    ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                    : [GridItem(.flexible())]

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(filteredCapabilities) { capability in
                        moduleCard(capability)
                    }
                }
            }
        }
    }

    private func moduleCard(_ capability: PPProCommandCapability) -> some View {
        let theme = PPProCapabilityTheme.resolve(for: capability, isDark: palette.isDark)
        return Button {
            onRoute(capability.routeTag)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.soft)
                        .frame(width: 46, height: 46)
                    Image(systemName: capability.symbolName)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(capability.title)
                            .font(PPProType.bold(16, relativeTo: .headline))
                            .foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if capability.isReadOnly {
                            Text(Language.get("ProManage_ReadOnly_Badge", alter: "Read-only"))
                                .font(PPProType.medium(11, relativeTo: .caption2))
                                .foregroundStyle(palette.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.canvas, in: Capsule())
                        }
                    }
                    Text(capability.subtitle)
                        .font(PPProType.regular(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if capability.actionCount > 0 {
                    Text(capability.actionCount > 99 ? "99+" : "\(capability.actionCount)")
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.accent, in: Capsule())
                }

                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
        .buttonStyle(PPProTabCardPressStyle())
    }

    private var fieldSupportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProManage_FieldSupport_Title", alter: "Locations & Crew"),
                palette: palette
            )

            VStack(spacing: 0) {
                if snapshot.canAccessBranches {
                    PPProTabActionRow(
                        title: Language.get("MarketplaceBranches_Manage", alter: "Pickup Branches"),
                        subtitle: Language.get("ProMore_Branches_Subtitle", alter: "Pickup hubs, branch schedules & locations"),
                        symbol: "mappin.and.ellipse",
                        tint: Color(uiColor: .ppInfo),
                        palette: palette,
                        onTap: { onRoute("branchesManagement") }
                    )
                }

                if canViewDeliveryMembers {
                    if snapshot.canAccessBranches {
                        Divider().overlay(palette.hairline).padding(.leading, 68)
                    }
                    PPProTabActionRow(
                        title: Language.get("DeliveryCompany_Tab_Members", alter: "Delivery Team"),
                        subtitle: Language.get("ProMore_DeliveryMembers_Subtitle", alter: "Active dispatchers, couriers & routes"),
                        symbol: "person.2.fill",
                        tint: Color(uiColor: .ppQuickActionServices),
                        palette: palette,
                        onTap: { onRoute("deliveryCompanyMembers") }
                    )
                }
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
    }

    private var lockedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)

            Text(Language.get("ProManage_Locked_Title", alter: "No active workspaces yet"))
                .font(PPProType.bold(19, relativeTo: .title3))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)

            Text(Language.get("ProManage_Locked_Subtitle", alter: "Workspaces unlock automatically once your provider application is approved."))
                .font(PPProType.regular(14, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let card = snapshot.subscriptionCard, !card.actionRoute.isEmpty, !card.actionTitle.isEmpty {
                Button {
                    onRoute(card.actionRoute)
                } label: {
                    Text(card.actionTitle)
                        .font(PPProType.bold(15, relativeTo: .body))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(palette.accent, in: Capsule())
                }
                .buttonStyle(PPProTabCardPressStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: 0.8)
        )
    }
}

// MARK: - Tab 2: Connect (Unified Communications, Alerts & Priority Triage)

struct PPProConnectHubDestinationView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        PPProConnectHubView(
            snapshot: snapshot,
            signals: store.visibleSignals,
            palette: palette,
            onRoute: onRoute
        )
        .environment(\.layoutDirection, snapshot.isRTL ? .rightToLeft : .leftToRight)
    }
}

private struct PPProConnectHubView: View {
    let snapshot: PPProCommandCenterSnapshot
    let signals: [PPProCommandSignal]
    let palette: PPProPalette
    let onRoute: (String) -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.colorSchemeContrast) private var contrast

    private var totalUnread: Int {
        snapshot.inboxUnreadCount + snapshot.supportUnreadCount
    }

    private var hasProviderWorkspace: Bool {
        !snapshot.capabilities.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                connectHero

                if snapshot.isOperationalDegraded {
                    PPProTabDegradedBanner(
                        canRetry: snapshot.canRetryOperationalData,
                        palette: palette,
                        onRetry: { onRoute("__retryCommandData") }
                    )
                }

                channelsSection

                triageSection

                if hasProviderWorkspace {
                    preferencesCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: 880)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private var connectHero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.get("ProConnect_Eyebrow", alter: "Communications & Triage"))
                        .font(PPProType.medium(13, relativeTo: .footnote))
                        .foregroundStyle(palette.accent)
                    Text(Language.get("ProConnect_Title", alter: "Connect"))
                        .font(PPProType.bold(28, relativeTo: .largeTitle))
                        .foregroundStyle(palette.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                let badgeTint = totalUnread > 0 ? palette.accent : Color(uiColor: .ppSuccess)
                Image(systemName: totalUnread > 0 ? "bubble.left.and.text.bubble.right.fill" : "checkmark.seal.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(badgeTint)
                    .frame(width: 44, height: 44)
                    .background(badgeTint.opacity(palette.isDark ? 0.20 : 0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
            }

            if totalUnread > 0 {
                let format = Language.get("ProConnect_Hero_PendingFormat", alter: "%d waiting for attention")
                Text(String(format: format, totalUnread))
                    .font(PPProType.bold(17, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                Text(Language.get("ProConnect_Hero_PendingSubtitle", alter: "Client inquiries and system alerts in one place."))
                    .font(PPProType.regular(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(Language.get("ProConnect_Hero_CaughtUp", alter: "All caught up"))
                    .font(PPProType.bold(17, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppSuccess))
                Text(Language.get("ProConnect_Hero_CaughtUpSubtitle", alter: "No unread client chats or system alerts right now."))
                    .font(PPProType.regular(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.4 : 0.8)
        )
    }

    private var channelsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProConnect_Channels_Title", alter: "Live Channels"),
                palette: palette
            )

            let layout = (sizeCategory.isAccessibilityCategory || !hasProviderWorkspace)
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

            layout {
                if hasProviderWorkspace {
                    channelCard(
                        title: Language.get("ProConnect_Channel_Chats_Title", alter: "Client Chats"),
                        subtitle: Language.get("ProConnect_Channel_Chats_Subtitle", alter: "Direct customer inquiries and active threads"),
                        symbol: "bubble.left.and.bubble.right.fill",
                        tint: palette.accent,
                        unreadCount: snapshot.supportUnreadCount,
                        route: "providerSupportChats"
                    )
                }

                channelCard(
                    title: Language.get("ProConnect_Channel_Alerts_Title", alter: "Alert Feed"),
                    subtitle: Language.get("ProConnect_Channel_Alerts_Subtitle", alter: "Orders, approvals, and system updates"),
                    symbol: "bell.badge.fill",
                    tint: Color(uiColor: .ppInfo),
                    unreadCount: snapshot.inboxUnreadCount,
                    route: "notificationsInbox"
                )
            }
        }
    }

    private func channelCard(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        unreadCount: Int,
        route: String
    ) -> some View {
        Button {
            onRoute(route)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(tint.opacity(palette.isDark ? 0.22 : 0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .accessibilityHidden(true)

                    Spacer()

                    if unreadCount > 0 {
                        Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                            .font(PPProType.bold(13, relativeTo: .footnote))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(tint, in: Capsule())
                    } else {
                        Text(Language.get("ProConnect_Channel_Clear", alter: "Clear"))
                            .font(PPProType.medium(12, relativeTo: .caption))
                            .foregroundStyle(Color(uiColor: .ppSuccess))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(uiColor: .ppSuccess).opacity(palette.isDark ? 0.20 : 0.12), in: Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(PPProType.bold(16, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(PPProType.regular(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .stroke(unreadCount > 0 ? tint.opacity(0.45) : palette.hairline, lineWidth: unreadCount > 0 ? 1.2 : 0.8)
            )
        }
        .buttonStyle(PPProTabCardPressStyle())
    }

    private var triageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProConnect_Triage_Title", alter: "Priority Signals"),
                subtitle: Language.get("ProConnect_Triage_Subtitle", alter: "Urgent compliance, order, and fleet items"),
                palette: palette
            )

            if signals.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .ppSuccess))
                        .accessibilityHidden(true)
                    Text(Language.get("ProConnect_Triage_EmptyTitle", alter: "No active escalations"))
                        .font(PPProType.bold(16, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Text(Language.get("ProConnect_Triage_EmptySubtitle", alter: "Critical alerts, expiring documents, and urgent queues appear here automatically."))
                        .font(PPProType.regular(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 18)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                        .stroke(palette.hairline, lineWidth: 0.8)
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(signals) { signal in
                        signalRow(signal)
                    }
                }
            }
        }
    }

    private func signalRow(_ signal: PPProCommandSignal) -> some View {
        let tint: Color = {
            switch signal.priority {
            case .critical: return Color(uiColor: .ppError)
            case .elevated: return Color(uiColor: .ppWarning)
            case .normal: return palette.accent
            }
        }()
        let severityLabel: String = {
            switch signal.priority {
            case .critical: return Language.get("ProConnect_Severity_Critical", alter: "Urgent")
            case .elevated: return Language.get("ProConnect_Severity_Elevated", alter: "Action")
            case .normal: return Language.get("ProConnect_Severity_Normal", alter: "Update")
            }
        }()

        return Button {
            onRoute(signal.routeTag)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint)
                    .frame(width: 4)
                    .padding(.vertical, 4)
                    .accessibilityHidden(true)

                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(palette.isDark ? 0.22 : 0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: signal.symbolName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(severityLabel)
                            .font(PPProType.bold(11, relativeTo: .caption2))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(tint.opacity(palette.isDark ? 0.22 : 0.12), in: Capsule())
                        if signal.badgeCount > 0 {
                            Text("\(signal.badgeCount)")
                                .font(PPProType.bold(11, relativeTo: .caption2))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(tint, in: Capsule())
                        }
                    }

                    Text(signal.title)
                        .font(PPProType.bold(15, relativeTo: .body))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if !signal.subtitle.isEmpty {
                        Text(signal.subtitle)
                            .font(PPProType.regular(13, relativeTo: .footnote))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
        .buttonStyle(PPProTabCardPressStyle())
    }

    private var preferencesCard: some View {
        VStack(spacing: 0) {
            PPProTabActionRow(
                title: Language.get("ProConnect_Preferences_Title", alter: "Alert Controls"),
                subtitle: Language.get("ProConnect_Preferences_Subtitle", alter: "Sounds, push channels, and quiet preferences"),
                symbol: "slider.horizontal.3",
                tint: palette.accent,
                palette: palette,
                onTap: { onRoute("notificationSettings") }
            )
        }
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
        )
    }
}

// MARK: - Tab 3: Business (Facility Identity, Plan & Account Governance)

struct PPProBusinessHubDestinationView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void
    let onProfile: () -> Void
    let onLanguageChange: () -> Void
    let onLogout: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        PPProBusinessHubView(
            snapshot: snapshot,
            palette: palette,
            onRoute: onRoute,
            onProfile: onProfile,
            onLanguageChange: onLanguageChange,
            onLogout: onLogout
        )
        .environment(\.layoutDirection, snapshot.isRTL ? .rightToLeft : .leftToRight)
    }
}

private struct PPProBusinessHubView: View {
    let snapshot: PPProCommandCenterSnapshot
    let palette: PPProPalette
    let onRoute: (String) -> Void
    let onProfile: () -> Void
    let onLanguageChange: () -> Void
    let onLogout: () -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.colorSchemeContrast) private var contrast

    private var hasProviderWorkspace: Bool { !snapshot.capabilities.isEmpty }

    private var resolvedDisplayName: String {
        guard hasProviderWorkspace else { return snapshot.displayName }
        return snapshot.companyName.isEmpty ? Language.get("ProSettings_FacilityTitle", alter: nil) : snapshot.companyName
    }

    private var canViewDeliveryMembers: Bool {
        snapshot.capabilities.contains(where: { $0.id == "deliveryCompany" }) &&
        PPDeliveryCompanyService.shared().verifiedProfile?.canViewMembers() == true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                identityCard

                if snapshot.isOperationalDegraded {
                    PPProTabDegradedBanner(
                        canRetry: snapshot.canRetryOperationalData,
                        palette: palette,
                        onRetry: { onRoute("__retryCommandData") }
                    )
                }

                if let subscriptionCard = snapshot.subscriptionCard {
                    planSection(subscriptionCard)
                }

                if hasProviderWorkspace {
                    facilitySection
                }

                legalSection

                accountSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: 880)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            let identityLayout = sizeCategory.isAccessibilityCategory
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
            identityLayout {
                PPProBusinessAvatarBadge(
                    urlString: hasProviderWorkspace ? snapshot.companyLogoURL : snapshot.avatarURLString,
                    displayName: resolvedDisplayName,
                    palette: palette,
                    size: 60
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.get(hasProviderWorkspace ? "ProSettings_FacilityTitle" : "ProSettings_ProfileTitle", alter: nil))
                        .font(PPProType.bold(13, relativeTo: .footnote))
                        .foregroundStyle(palette.accentText)
                    Text(resolvedDisplayName)
                        .font(PPProType.bold(23, relativeTo: .title2))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if hasProviderWorkspace && !snapshot.displayName.isEmpty {
                        Text(String(format: Language.get("ProProfile_Operator", alter: nil), snapshot.displayName))
                            .font(PPProType.regular(14, relativeTo: .footnote))
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }

            let roles = snapshot.capabilities.filter { !$0.title.isEmpty }
            if !roles.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(roles) { role in
                            Text(role.title)
                                .font(PPProType.medium(13, relativeTo: .caption))
                                .foregroundStyle(palette.accentText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.accentSoft, in: Capsule())
                        }
                    }
                    .fixedSize()
                    Text(snapshot.roleSummary)
                        .font(PPProType.medium(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if hasProviderWorkspace {
                businessButton(Language.get("ProBusiness_EditFacility", alter: nil), symbol: "square.and.pencil") {
                    onRoute("companyProfile")
                }
            }
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.4 : 0.8)
        )
    }

    private func businessButton(_ title: String, symbol: String? = nil,
                                foreground: Color = .white, fill: Color? = nil,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(PPProType.bold(16, relativeTo: .subheadline))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(fill ?? palette.accent, in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
    }

    private func planSection(_ card: PPProSubscriptionSummary) -> some View {
        let needsAttention = card.attentionCount > 0 || card.pendingCount > 0
        let statusTint = needsAttention ? Color(uiColor: .ppWarning)
            : (card.activeCount > 0 ? Color(uiColor: .ppSuccess) : palette.secondary)

        return VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProBusiness_Plan_Title", alter: "Plan & Applications"),
                palette: palette
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(statusTint.opacity(palette.isDark ? 0.22 : 0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: card.symbolName.isEmpty ? "rectangle.stack" : card.symbolName)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(statusTint)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.title.isEmpty ? Language.get("ProBusiness_Plan_Title", alter: "Plan & Applications") : card.title)
                            .font(PPProType.bold(17, relativeTo: .headline))
                            .foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !card.status.isEmpty {
                            Text(card.status)
                                .font(PPProType.medium(14, relativeTo: .footnote))
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if card.isLoading {
                        ProgressView()
                            .tint(palette.accent)
                    }
                }

                if !card.message.isEmpty || card.activeCount > 0 || card.attentionCount > 0 {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { planDetails(card) }
                        VStack(alignment: .leading, spacing: 8) { planDetails(card) }
                    }
                }

                if sizeCategory.isAccessibilityCategory {
                    VStack(spacing: 8) { planActions(card) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { planActions(card) }
                        VStack(spacing: 8) { planActions(card) }
                    }
                }
            }
            .padding(16)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func planDetails(_ card: PPProSubscriptionSummary) -> some View {
        if !card.message.isEmpty {
            Text(card.message)
                .font(PPProType.regular(15, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if card.activeCount > 0 {
            let format = Language.get("ProBusiness_Plan_ActiveFormat", alter: "%d Active")
            planCount(String(format: format, card.activeCount), tint: Color(uiColor: .ppSuccess))
        }
        if card.attentionCount > 0 {
            let format = Language.get("ProBusiness_Plan_AttentionFormat", alter: "%d Attention")
            planCount(String(format: format, card.attentionCount), tint: Color(uiColor: .ppWarning))
        }
    }

    private func planCount(_ title: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(title)
                .font(PPProType.bold(13, relativeTo: .footnote))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(palette.isDark ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: PPProRadius.chip, style: .continuous))
    }

    @ViewBuilder
    private func planActions(_ card: PPProSubscriptionSummary) -> some View {
        if !card.actionRoute.isEmpty, !card.actionTitle.isEmpty {
            businessButton(card.actionTitle) { onRoute(card.actionRoute) }
        }
        if !card.pendingActionRoute.isEmpty, !card.pendingActionTitle.isEmpty {
            businessButton(card.pendingActionTitle, foreground: palette.text,
                           fill: Color(uiColor: .ppWarning).opacity(palette.isDark ? 0.20 : 0.12)) {
                onRoute(card.pendingActionRoute)
            }
        } else if !card.additionalActionRoute.isEmpty, !card.additionalActionTitle.isEmpty {
            businessButton(card.additionalActionTitle, foreground: palette.accentText, fill: palette.accentSoft) {
                onRoute(card.additionalActionRoute)
            }
        }
    }

    private var facilitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProBusiness_Facility_Section", alter: "Facility & Network"),
                palette: palette
            )

            VStack(spacing: 0) {
                PPProTabActionRow(
                    title: Language.get("ProBusiness_Facility_ProfileTitle", alter: "Company & Facility Profile"),
                    subtitle: Language.get("ProBusiness_Facility_ProfileSubtitle", alter: "Trade name, logo, showcase, and service area"),
                    symbol: "building.2.crop.circle.fill",
                    tint: palette.accent,
                    palette: palette,
                    onTap: { onRoute("companyProfile") }
                )

                if snapshot.canAccessBranches {
                    Divider().overlay(palette.hairline).padding(.leading, 68)

                    PPProTabActionRow(
                        title: Language.get("MarketplaceBranches_Manage", alter: "Pickup Branches"),
                        subtitle: Language.get("ProMore_Branches_Subtitle", alter: "Pickup hubs, branch schedules & locations"),
                        symbol: "mappin.and.ellipse",
                        tint: Color(uiColor: .ppInfo),
                        palette: palette,
                        onTap: { onRoute("branchesManagement") }
                    )
                }

                if canViewDeliveryMembers {
                    Divider().overlay(palette.hairline).padding(.leading, 68)
                    PPProTabActionRow(
                        title: Language.get("DeliveryCompany_Tab_Members", alter: "Delivery Team"),
                        subtitle: Language.get("ProMore_DeliveryMembers_Subtitle", alter: "Active dispatchers, couriers & routes"),
                        symbol: "person.2.fill",
                        tint: Color(uiColor: .ppQuickActionServices),
                        palette: palette,
                        onTap: { onRoute("deliveryCompanyMembers") }
                    )
                }
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
    }

    private var legalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProBusiness_Legal_Section", alter: "Legal & Policies"),
                palette: palette
            )

            VStack(spacing: 0) {
                PPProTabActionRow(
                    title: Language.get("ProBusiness_Legal_PrivacyTitle", alter: "Privacy Policy"),
                    subtitle: Language.get("ProBusiness_Legal_PrivacySubtitle", alter: "How Pure Pets Pro handles partner, facility, and order data"),
                    symbol: "hand.raised.fill",
                    tint: Color(uiColor: .ppSuccess),
                    palette: palette,
                    onTap: { PPProLegalPresenter.openPrivacyPolicy() }
                )
                .accessibilityIdentifier("pro.business.legal.privacy")

                Divider().overlay(palette.hairline).padding(.leading, 68)

                PPProTabActionRow(
                    title: Language.get("ProBusiness_Legal_TermsTitle", alter: "Terms of Use"),
                    subtitle: Language.get("ProBusiness_Legal_TermsSubtitle", alter: "Commercial, clinical, and operational rules for Pure Pets Pro"),
                    symbol: "doc.text.fill",
                    tint: Color(uiColor: .ppInfo),
                    palette: palette,
                    onTap: { PPProLegalPresenter.openTermsOfUse() }
                )
                .accessibilityIdentifier("pro.business.legal.terms")
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PPProTabSectionHeader(
                title: Language.get("ProBusiness_Account_Section", alter: "Account & App"),
                palette: palette
            )

            VStack(spacing: 0) {
                PPProTabActionRow(
                    title: Language.get("ProBusiness_Account_PersonalTitle", alter: "Personal Account"),
                    subtitle: Language.get("ProBusiness_Account_PersonalSubtitle", alter: "Profile details, appearance, and security"),
                    symbol: "person.crop.circle.fill",
                    tint: palette.accent,
                    palette: palette,
                    onTap: onProfile
                )

                if hasProviderWorkspace {
                    Divider().overlay(palette.hairline).padding(.leading, 68)
                    PPProTabActionRow(
                        title: Language.get("NotificationSettings", alter: "Notification Settings"),
                        subtitle: Language.get("ProMore_Notifications_Subtitle", alter: "Real-time alerts, chime signals & preferences"),
                        symbol: "bell.badge.fill",
                        tint: Color(uiColor: .ppWarning),
                        palette: palette,
                        onTap: { onRoute("notificationSettings") }
                    )
                }

                Divider().overlay(palette.hairline).padding(.leading, 68)

                PPProTabActionRow(
                    title: Language.get("ProBusiness_Account_LanguageTitle", alter: "App Language"),
                    subtitle: Language.get("ProBusiness_Account_LanguageSubtitle", alter: "Switch between English and Arabic"),
                    symbol: "globe",
                    tint: Color(uiColor: .ppInfo),
                    palette: palette,
                    onTap: onLanguageChange
                )

                Divider().overlay(palette.hairline).padding(.leading, 68)

                PPProTabActionRow(
                    title: Language.get("ProBusiness_Account_SignOut", alter: "Sign Out"),
                    subtitle: Language.get("ProBusiness_Account_SignOutSubtitle", alter: "End your current session on this device"),
                    symbol: "rectangle.portrait.and.arrow.right",
                    tint: Color(uiColor: .ppError),
                    isDestructive: true,
                    palette: palette,
                    onTap: onLogout
                )
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .stroke(palette.hairline, lineWidth: contrast == .increased ? 1.3 : 0.8)
            )
        }
    }
}


// MARK: - In-App Legal Document Presenter

@MainActor
private enum PPProLegalPresenter {
    static let privacyPolicyURLString = "https://pure-pets.net/pro/privacy"
    static let termsOfUseURLString = "https://pure-pets.net/pro/terms"

    static func openPrivacyPolicy() {
        open(urlString: privacyPolicyURLString)
    }

    static func openTermsOfUse() {
        open(urlString: termsOfUseURLString)
    }

    private static func open(urlString: String) {
        guard let url = URL(string: urlString) else { return }

        if let presenter = topPresenterViewController() {
            guard !(presenter is SFSafariViewController),
                  presenter.transitionCoordinator == nil else { return }
            let configuration = SFSafariViewController.Configuration()
            configuration.entersReaderIfAvailable = false
            configuration.barCollapsingEnabled = true

            let safari = SFSafariViewController(url: url, configuration: configuration)
            safari.preferredControlTintColor = .ppPrimary
            safari.dismissButtonStyle = .done
            safari.modalPresentationStyle = .pageSheet
            presenter.present(safari, animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }

        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private static func topPresenterViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .sorted { lhs, rhs in
                (lhs.activationState == .foregroundActive ? 0 : 1) < (rhs.activationState == .foregroundActive ? 0 : 1)
            }

        for scene in scenes {
            let rootWindow = scene.windows.first(where: \.isKeyWindow)
                ?? scene.windows.first(where: { !$0.isHidden && $0.windowLevel == .normal })
            guard var current = rootWindow?.rootViewController else { continue }
            while let presented = current.presentedViewController, !presented.isBeingDismissed {
                current = presented
            }
            return current
        }
        return nil
    }
}

// MARK: - Menu Table (superseded by the surface-backed Menu tab)
//
// Retained rather than deleted per the platform no-removal invariant. It is no
// longer wired to a tab: its entry list is not permission-derived, so using it
// would re-open the gap documented in `buildTabs()`.
private final class PPProMenuTableViewController: UITableViewController {
    var onRoute: ((String) -> Void)?
    private struct Entry { let title: String; let subtitle: String; let route: String; let symbol: String }
    private let entries: [Entry] = [
        Entry(title: Language.get("Market_Title", alter: "Marketplace"), subtitle: Language.get("Market_EmptySubtitle", alter: "Manage items"), route: "marketItems", symbol: "bag.fill"),
        Entry(title: Language.get("Pharmacy_Section_Title", alter: "Pharmacy"), subtitle: Language.get("Pharmacy_Manage_Subtitle", alter: "Medicines"), route: "managePharmacy", symbol: "pills.fill"),
        Entry(title: Language.get("ManageServices", alter: "Services"), subtitle: Language.get("ProviderTypeServiceSubtitle", alter: "Grooming & training"), route: "manageServices", symbol: "scissors"),
        Entry(title: Language.get("ProviderTypeVetTitle", alter: "Veterinary"), subtitle: Language.get("Vet_Manage_Subtitle", alter: "Clinics"), route: "__vet", symbol: "cross.case.fill"),
        Entry(title: Language.get("DeliveryCompany_Title", alter: "Delivery Company"), subtitle: Language.get("DeliveryCompany_DashboardShell_OpenCompanySubtitle", alter: "Fleet"), route: "deliveryCompany", symbol: "truck.box.fill"),
        Entry(title: Language.get("DeliveryManagement", alter: "Delivery"), subtitle: Language.get("DeliveryManagementSubtitle", alter: "Orders to deliver"), route: "delivery", symbol: "shippingbox.fill"),
        Entry(title: Language.get("AdoptPetsTitle", alter: "Adoption"), subtitle: Language.get("AdoptPetsSubtitle", alter: "Adoptable pets"), route: "adoptPetsList", symbol: "heart.fill"),
        Entry(title: Language.get("Fulfillment_Title", alter: "Fulfillment"), subtitle: Language.get("Fulfillment_EmptySubtitle", alter: "Orders to fulfill"), route: "fulfillmentOrders", symbol: "shippingbox.fill"),
        Entry(title: Language.get("NotificationsTitle", alter: "Notifications"), subtitle: Language.get("MenuMap_Notifications_Subtitle", alter: "Inbox"), route: "notificationsInbox", symbol: "bell.badge.fill"),
        Entry(title: Language.get("ch_provider_support_chats_title", alter: "Support Chats"), subtitle: Language.get("ch_provider_support_chats_subtitle", alter: "Messages"), route: "providerSupportChats", symbol: "bubble.left.and.bubble.right.fill"),
    ]
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = UIColor.ppBackground
        tableView.separatorStyle = .none
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.rowHeight = 68
        tableView.contentInset = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let e = entries[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var cfg = cell.defaultContentConfiguration()
        cfg.text = e.title
        cfg.secondaryText = e.subtitle
        cfg.image = UIImage(systemName: e.symbol)
        cfg.imageProperties.tintColor = UIColor.ppPrimary
        cell.contentConfiguration = cfg
        cell.backgroundColor = UIColor.ppSurface
        cell.layer.cornerRadius = 18
        cell.layer.cornerCurve = .continuous
        cell.clipsToBounds = true
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onRoute?(entries[indexPath.row].route)
    }
    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        cell.backgroundColor = UIColor.ppSurface
    }
}

// MARK: - More Table (superseded by the surface-backed More tab)
//
// Retained rather than deleted per the no-removal invariant; unwired because its
// entry list is not permission-derived.
private final class PPProMoreTableViewController: UITableViewController {
    var onRoute: ((String) -> Void)?
    var onProfile: (() -> Void)?
    private struct Entry { let title: String; let route: String; let symbol: String }
    private let entries: [Entry] = [
        Entry(title: Language.get("ch_provider_support_chats_title", alter: "Support Chats"), route: "providerSupportChats", symbol: "bubble.left.and.bubble.right.fill"),
        Entry(title: Language.get("Fulfillment_Title", alter: "Fulfillment"), route: "fulfillmentOrders", symbol: "shippingbox.fill"),
        Entry(title: Language.get("MarketplaceBranches_Manage", alter: "Branches"), route: "branchesManagement", symbol: "building.2.fill"),
        Entry(title: Language.get("DeliveryCompany_Tab_Members", alter: "Company Members"), route: "deliveryCompanyMembers", symbol: "person.2.fill"),
        Entry(title: Language.get("NotificationSettings", alter: "Notification Settings"), route: "notificationSettings", symbol: "bell.badge.fill"),
        Entry(title: Language.get("ProfileSettings", alter: "Profile Settings"), route: "profileSettings", symbol: "gearshape.fill"),
    ]
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = UIColor.ppBackground
        tableView.separatorStyle = .none
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.rowHeight = 56
        tableView.contentInset = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let e = entries[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var cfg = cell.defaultContentConfiguration()
        cfg.text = e.title
        cfg.image = UIImage(systemName: e.symbol)
        cfg.imageProperties.tintColor = UIColor.ppPrimary
        cell.contentConfiguration = cfg
        cell.backgroundColor = UIColor.ppSurface
        cell.layer.cornerRadius = 18
        cell.layer.cornerCurve = .continuous
        cell.clipsToBounds = true
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let r = entries[indexPath.row].route
        if r == "profileSettings" { onProfile?() } else { onRoute?(r) }
    }
}
