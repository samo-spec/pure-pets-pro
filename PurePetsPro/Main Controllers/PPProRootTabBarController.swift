import UIKit
import SwiftUI
import SafariServices

// MARK: - Shared Pro destination artwork

/// Mirrors the feature identifiers, never localized titles or row positions.
/// Original colors and reading direction are independent of the button tint.
enum PPProFeatureArt: String {
    case pulse
    case fulfillment, marketplace, pharmacy, services, veterinary, adoption
    case deliveryCompany, driverCockpit, delivery
    case providerSupportChats, notificationsInbox
    case applications, subscriptions, facility, branches, members, personal, policies

    var assetName: String {
        "proFeature" + rawValue.prefix(1).uppercased() + String(rawValue.dropFirst())
    }

    static func lens(_ id: String) -> Self? {
        switch id {
        case "all": return .pulse
        case PPProWorkspaceLens.deliveryID: return .delivery
        default: return Self(rawValue: id)
        }
    }

    @MainActor
    func icon(_ side: CGFloat) -> some View {
        Image(decorative: assetName)
            .resizable()
            .renderingMode(.original)
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

extension PPProCommandCapability {
    var featureArt: PPProFeatureArt? {
        // A driver-only membership can carry the fleet identifier.
        if routeTag == "driverCockpit" || routeTag == "deliveryCockpit" { return .driverCockpit }
        return PPProFeatureArt(rawValue: id)
    }
}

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

    func badgeDescription(_ value: String) -> String {
        let key: String
        switch self {
        case .pulse: key = "pro.round.dock.updates"
        case .manage: key = "pro.round.dock.tasks"
        case .connect: key = "pro.round.dock.unread"
        case .business: key = "pro.round.dock.review"
        }
        return String(format: Language.get(key, alter: nil), value)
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
        guard view.bounds.width > 0, view.bounds.height > 0, view.window != nil else { return }
        // Match the transient overlay exactly, including the enlarged type layout.
        let current = tabBar.frame
        let targetFrame = expectedBottomDockFrame()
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
        let minimumDockContentHeight = customDock?.preferredContentHeight(forWidth: view.bounds.width)
            ?? PPProCustomDockView.minimumContentHeight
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
        overlay.backgroundColor = .ppBackground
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
        appearance.backgroundColor = .ppBackground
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
        tabBar.backgroundColor = .ppBackground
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
                self?.openFromRoot(route, in: manageNav)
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
                self?.openFromRoot(route, in: connectNav)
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
                    self?.openFromRoot(route, in: businessNav)
                },
                onProfile: {
                    self?.openFromRoot("profileSettings", in: businessNav)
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

        PPSwipe.shared.enable(on: dashNav)
        PPSwipe.shared.enable(on: manageNav)
        PPSwipe.shared.enable(on: connectNav)
        PPSwipe.shared.enable(on: businessNav)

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
                    item?.badgeColor = .clear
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

    private func openFromRoot(_ route: String, in nav: UINavigationController?) {
        // Ignore a second tap after the first has already pushed a destination.
        guard let nav, nav.topViewController is PPProSurfaceTabController,
              nav.presentedViewController == nil else { return }
        pushRoute(route, in: nav)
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


// MARK: - Pro inset tab bar

/// A single, inset selection surface inside the native safe-area host.
/// UITabBarController remains the sole navigation and visibility owner.
@MainActor
private final class PPProCustomDockView: UIView {
    private let surface = UIView()
    private let scrollView = UIScrollView()
    private let itemsStack = UIStackView()
    private let selectionPlate = UIView()
    private var buttons: [PPProDockItemControl] = []
    private var fillStackWidthConstraint: NSLayoutConstraint!
    private var fixedStackWidthConstraint: NSLayoutConstraint!
    private var selectedIndex = 0
    private var isScrollingRail = false

    private static let rowMinimum: CGFloat = 64
    private static let topGap: CGFloat = 6
    private static let innerInset: CGFloat = 5
    static let minimumContentHeight = topGap + rowMinimum + 2 * innerInset
    private let railSpacing: CGFloat = 2
    private let phoneHorizontalInset: CGFloat = 13
    private let wideHorizontalInset: CGFloat = 20
    private let wideRailMaximum: CGFloat = 760

    var onSelectIndex: ((Int) -> Void)?
    var accessibilityControls: [Any] { buttons }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // This backing covers the transparent system items even in the
        // margins. An opaque surface also respects Reduce Transparency.
        backgroundColor = .ppBackground
        isAccessibilityElement = false
        clipsToBounds = false

        surface.backgroundColor = .ppSurface
        surface.isAccessibilityElement = false
        surface.layer.cornerCurve = .continuous
        surface.layer.cornerRadius = 24
        surface.clipsToBounds = true
        addSubview(surface)

        scrollView.backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.clipsToBounds = true
        scrollView.isAccessibilityElement = false
        surface.addSubview(scrollView)

        itemsStack.axis = .horizontal
        itemsStack.alignment = .fill
        itemsStack.distribution = .fillEqually
        itemsStack.spacing = railSpacing
        itemsStack.translatesAutoresizingMaskIntoConstraints = false
        itemsStack.clipsToBounds = false
        itemsStack.isAccessibilityElement = false
        scrollView.addSubview(itemsStack)

        selectionPlate.layer.cornerRadius = 19
        selectionPlate.layer.cornerCurve = .continuous
        selectionPlate.isUserInteractionEnabled = false
        selectionPlate.isAccessibilityElement = false
        itemsStack.insertSubview(selectionPlate, at: 0)

        fillStackWidthConstraint = itemsStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        fixedStackWidthConstraint = itemsStack.widthAnchor.constraint(equalToConstant: 0)
        fixedStackWidthConstraint.isActive = false

        NSLayoutConstraint.activate([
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
        isScrollingRail = false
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
        let rowHeight = max(Self.rowMinimum, ceil(25 + 3 + labelHeight + 16))
        return Self.topGap + rowHeight + 2 * Self.innerInset
    }

    func refreshForContentSizeCategory() {
        buttons.forEach { $0.refreshTypography() }
        setNeedsLayout()
        superview?.setNeedsLayout()
    }

    private func railLayout(for width: CGFloat) -> (originX: CGFloat, width: CGFloat, itemWidth: CGFloat, needsScrolling: Bool) {
        let widePad = UIDevice.current.userInterfaceIdiom == .pad && width >= 880
        let insets = window?.safeAreaInsets ?? safeAreaInsets
        let gutter = widePad ? wideHorizontalInset : phoneHorizontalInset
        let available = max(0, width - insets.left - insets.right)
        let surfaceWidth = min(wideRailMaximum, max(0, available - 2 * gutter))
        let rowWidth = max(0, surfaceWidth - 2 * Self.innerInset)
        let count = CGFloat(max(1, buttons.count))
        let itemWidth = max(0, (rowWidth - (count - 1) * railSpacing) / count)
        // Reserve the bold width even before selection. Rotating or choosing
        // another tab must not move the other labels or change the safe area.
        let desiredWidth = buttons.map { $0.preferredItemWidth }.max() ?? 68
        let needsScrolling = itemWidth < desiredWidth
        return (insets.left + (available - surfaceWidth) * 0.5, surfaceWidth,
                max(itemWidth, desiredWidth), needsScrolling)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bottomSpacer = max(10, window?.safeAreaInsets.bottom ?? safeAreaInsets.bottom)
        let surfaceHeight = max(0, bounds.height - bottomSpacer - Self.topGap)
        let layout = railLayout(for: bounds.width)
        let previousWidth = scrollView.bounds.width
        let previousContentWidth = fixedStackWidthConstraint.constant
        let wasScrolling = isScrollingRail
        isScrollingRail = layout.needsScrolling

        surface.frame = CGRect(x: layout.originX, y: Self.topGap, width: layout.width, height: surfaceHeight)
        scrollView.frame = CGRect(
            x: Self.innerInset, y: Self.innerInset,
            width: max(0, layout.width - 2 * Self.innerInset),
            height: max(0, surfaceHeight - 2 * Self.innerInset)
        )
        if scrollView.isScrollEnabled != layout.needsScrolling {
            scrollView.isScrollEnabled = layout.needsScrolling
        }
        if layout.needsScrolling {
            fillStackWidthConstraint.isActive = false
            fixedStackWidthConstraint.constant = ceil(
                layout.itemWidth * CGFloat(buttons.count) +
                CGFloat(max(0, buttons.count - 1)) * railSpacing
            )
            fixedStackWidthConstraint.isActive = true
        } else {
            fixedStackWidthConstraint.isActive = false
            fillStackWidthConstraint.isActive = true
        }

        scrollView.layoutIfNeeded()
        itemsStack.layoutIfNeeded()
        let resized = previousWidth != scrollView.bounds.width ||
            previousContentWidth != fixedStackWidthConstraint.constant
        if layout.needsScrolling, !wasScrolling || resized, buttons.indices.contains(selectedIndex) {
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
        let border = highContrast ? UIColor.ppTextSecondary : UIColor.ppSurfaceBorder
        surface.layer.borderColor = border.resolvedColor(with: traitCollection).cgColor
        surface.layer.borderWidth = highContrast ? 1.5 : 1
        selectionPlate.backgroundColor = UIColor.ppPrimary.withAlphaComponent(
            traitCollection.userInterfaceStyle == .dark ? 0.18 : 0.09
        )
        selectionPlate.layer.borderWidth = highContrast ? 1.5 : 0
        selectionPlate.layer.borderColor = UIColor.ppTextPrimary.resolvedColor(with: traitCollection).cgColor
        setNeedsLayout()
    }

    private func setSelectionPlateHighlighted(_ highlighted: Bool) {
        let changes = {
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
        let changes = {
            self.selectionPlate.frame = targetFrame
            self.selectionPlate.alpha = 1
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.23,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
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
    private(set) var preferredItemWidth: CGFloat = 68
    private var displayedBadge: String?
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
        NSLayoutConstraint.activate([
            iconPlate.widthAnchor.constraint(equalToConstant: 25),
            iconPlate.heightAnchor.constraint(equalToConstant: 25),
            iconView.centerXAnchor.constraint(equalTo: iconPlate.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconPlate.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 23),
            iconView.heightAnchor.constraint(equalToConstant: 23)
        ])

        contentStack.isUserInteractionEnabled = false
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

        badgePill.isUserInteractionEnabled = false
        badgePill.backgroundColor = .ppTextPrimary
        badgePill.layer.cornerRadius = 9
        badgePill.clipsToBounds = true
        badgePill.isHidden = true
        badgePill.translatesAutoresizingMaskIntoConstraints = false
        badgePill.addSubview(badgeLabel)
        badgeLabel.textColor = .ppSurface
        badgeLabel.semanticContentAttribute = .forceLeftToRight
        badgeLabel.textAlignment = .center
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgePill)

        // Prefer the outside corner. Longer counts move inward just enough
        // to stay inside their own button at the narrowest phone width.
        let badgePosition = badgePill.leadingAnchor.constraint(equalTo: iconPlate.trailingAnchor, constant: -4)
        badgePosition.priority = .defaultHigh
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 3),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -3),

            badgePill.heightAnchor.constraint(equalToConstant: 18),
            badgePill.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            badgePill.centerYAnchor.constraint(equalTo: iconPlate.topAnchor, constant: 3),
            badgePosition,
            badgePill.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -1),
            badgeLabel.centerXAnchor.constraint(equalTo: badgePill.centerXAnchor),
            badgePill.widthAnchor.constraint(equalTo: badgeLabel.widthAnchor, constant: 8),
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
        accessibilityLanguage = Language.currentLanguageCode()
        accessibilityIdentifier = "pro.rootTab.\(index)"
        refreshTypography()
    }

    func setBadgeValue(_ value: String?) {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized != displayedBadge else { return }
        displayedBadge = normalized
        guard let normalized, !normalized.isEmpty, normalized != "0" else {
            badgeLabel.text = nil
            badgePill.isHidden = true
            accessibilityValue = nil
            return
        }
        // Keep the native badge contract (including 99+) independent of the
        // selected app language and localize only its visible representation.
        let display: String
        if Language.isRTL(), let count = Int(normalized.prefix(while: { $0.isNumber })) {
            let locale = Locale(identifier: "ar@numbers=arab")
            display = count.formatted(.number.locale(locale)) + (normalized.hasSuffix("+") ? "+" : "")
        } else {
            display = normalized
        }
        badgeLabel.text = display
        badgePill.isHidden = false
        accessibilityValue = PPProDockArt(rawValue: index)?.badgeDescription(display) ?? display
    }

    func preferredTitleHeight(for width: CGFloat) -> CGFloat {
        titleLabel.preferredMaxLayoutWidth = width
        let measured = titleLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return max(titleLabel.font.lineHeight, ceil(measured))
    }

    func refreshTypography() {
        let metrics = UIFontMetrics(forTextStyle: .caption1)
        let bold = metrics.scaledFont(for: Styling.fontBold(16), compatibleWith: traitCollection)
        let normal = metrics.scaledFont(for: Styling.fontMedium(16), compatibleWith: traitCollection)
        titleLabel.font = dockSelected ? bold : normal
        let text = title as NSString
        preferredItemWidth = max(68, ceil(max(text.size(withAttributes: [.font: bold]).width,
                                              text.size(withAttributes: [.font: normal]).width)) + 8)
        badgeLabel.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 11.5, weight: .bold),
            maximumPointSize: 14,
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
        let highContrast = traitCollection.accessibilityContrast == .high
        let active: UIColor = highContrast ? .ppTextPrimary : .ppAccentText
        let inactive: UIColor = highContrast ? .ppTextPrimary : .ppTextSecondary
        iconView.tintColor = selected ? active : inactive
        titleLabel.textColor = selected ? active : inactive
        let symbolName = selected ? selectedSymbol : symbol
        iconView.image = UIImage(
            systemName: symbolName,
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 22,
                weight: selected ? .semibold : .regular
            )
        )
        refreshTypography()
    }

    override var isHighlighted: Bool {
        didSet {
            onHighlightChanged?(isHighlighted)
            let changes = {
                self.contentStack.transform = self.isHighlighted && !UIAccessibility.isReduceMotionEnabled
                    ? CGAffineTransform(scaleX: 0.97, y: 0.97)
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
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true ||
            previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast {
            applyDockSelection(dockSelected)
        }
    }
}


/// Animates only the tab content. The dock remains anchored while each
/// navigation stack stays alive.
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
        // The SwiftUI root supplies its own heading. Retain the UIKit title
        // for back navigation and for the locked fallback before embedding.
        navigationController?.setNavigationBarHidden(embedded != nil, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let nav = navigationController, nav.topViewController !== self {
            nav.setNavigationBarHidden(false, animated: animated)
        }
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
// MARK: - Provider tab roots and shared controls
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
    @Environment(\.sizeCategory) private var sizeCategory

    var body: some View {
        let layout = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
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
                        .frame(minWidth: 44, minHeight: 44)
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

private struct PPProTabActionRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var artwork: PPProFeatureArt? = nil
    var badgeCount: Int = 0
    var isDestructive: Bool = false
    let palette: PPProPalette
    let onTap: () -> Void

    @Environment(\.sizeCategory) private var sizeCategory

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                if !sizeCategory.isAccessibilityCategory {
                    if let artwork {
                        artwork.icon(42)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(tint)
                            .frame(width: 25)
                            .accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(PPProType.bold(19))
                        .foregroundStyle(isDestructive ? Color(uiColor: .ppError) : palette.text)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(PPProType.regular(16, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                    }
                    if badgeCount > 0 && sizeCategory.isAccessibilityCategory { count }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if badgeCount > 0 && !sizeCategory.isAccessibilityCategory { count }
                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
        .accessibilityElement(children: .combine)
    }

    private var count: some View {
        Text(badgeCount, format: .number)
            .font(PPProType.bold(17, relativeTo: .subheadline))
            .foregroundStyle(palette.text)
            .fixedSize()
    }
}

private struct PPProTabPrimaryAction: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let title: String
    let palette: PPProPalette
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(PPProType.bold(20, relativeTo: .headline))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 46)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, minHeight: 53)
                .overlay(alignment: .trailing) {
                    Image(systemName: "arrow.forward")
                        .font(.system(size: 18, weight: .semibold))
                        .padding(.trailing, 18)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .background(contrast == .increased ? palette.accentStrong : palette.accent,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
    }
}

private struct PPProRootHeading: View {
    let title: String
    var subtitle: String?
    let palette: PPProPalette
    var actionLabel: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                    .font(PPProType.bold(36, relativeTo: .largeTitle))
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if let action, let actionLabel {
                    Button(action: action) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(palette.text)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(actionLabel))
                    .buttonStyle(PPProTabCardPressStyle())
                }
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(PPProType.bold(18, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var selectedFilter: Filter = .all
    @State private var selectedID: String?
    @State private var showDirectory = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var canViewDeliveryMembers: Bool {
        snapshot.capabilities.contains(where: { $0.id == "deliveryCompany" }) &&
        PPDeliveryCompanyService.shared().canViewDashboardFleetMembers
    }

    private func isLogistics(_ capability: PPProCommandCapability) -> Bool {
        ["delivery", "deliveryCompany", "driverCockpit", "fulfillment"].contains(capability.id)
    }

    // Preserve the actual route of every workspace, including driver-only and read-only accounts.
    // The three shortcuts stay in the same order as counts refresh.
    private var shortcuts: [PPProCommandCapability] {
        let capabilities = snapshot.capabilities
        let groups = [
            ["marketplace", "pharmacy"],
            ["fulfillment", "deliveryCompany", "driverCockpit", "delivery"],
            ["services", "veterinary", "adoption"]
        ]
        var result: [PPProCommandCapability] = []
        for group in groups {
            for id in group {
                if let item = capabilities.first(where: { $0.id == id }) {
                    result.append(item)
                    break
                }
            }
        }
        // Fulfillment and fleet dispatch are independent jobs. Keep Fleet in
        // the remaining slot ahead of a second catalog or a personal route.
        if result.count < 3, let fleet = capabilities.first(where: { $0.routeTag == "deliveryCompany" }),
           !result.contains(where: { $0.id == fleet.id }) {
            result.append(fleet)
        }
        for item in capabilities where result.count < 3 && !result.contains(where: { $0.id == item.id }) {
            result.append(item)
        }
        return result
    }

    private func taskLabel(_ item: PPProCommandCapability) -> String {
        switch item.id {
        case "marketplace": return Language.get("pro.round.manage.catalog", alter: "Catalog")
        case "fulfillment": return Language.get("pro.round.manage.fulfill", alter: "Fulfill")
        case "services": return Language.get("pro.round.manage.care", alter: "Care")
        case "veterinary": return Language.get("pro.round.manage.vet", alter: "Vet care")
        case "deliveryCompany" where item.routeTag == "driverCockpit":
            return Language.get("pro.round.manage.driver", alter: "My route")
        case "deliveryCompany": return Language.get("pro.round.manage.fleet", alter: "Fleet")
        case "driverCockpit": return Language.get("pro.round.manage.driver", alter: "My route")
        case "delivery": return Language.get("pro.round.manage.delivery", alter: "Delivery")
        default: return item.title
        }
    }

    private func openLabel(_ item: PPProCommandCapability) -> String {
        if item.id == "fulfillment", item.actionCount > 0, !item.isReadOnly {
            return Language.get("pro.round.reviewOrders", alter: "Review orders")
        }
        let format: String = Language.get("pro.round.open", alter: "Open %@")
        return String(format: format, item.title)
    }

    private func detail(_ item: PPProCommandCapability) -> String {
        var parts: [String] = []
        if item.isReadOnly { parts.append(Language.get("ProManage_ReadOnly_Badge", alter: "Read-only")) }
        if item.actionCount > 0 {
            let number = item.actionCount.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode())))
            let label: String
            if item.id == "fulfillment" {
                label = item.actionCount == 1
                    ? Language.get("pro.round.pulse.order", alter: "Order to review")
                    : Language.get("pro.round.ordersToReview", alter: "Orders to review")
            } else {
                label = Language.get("ProManage_Filter_Active", alter: "Needs Action")
            }
            parts.append(number + " · " + label)
        } else if item.id == "marketplace" {
            parts.append(Language.get("pro.round.pulse.catalog", alter: "Products and food"))
        } else if !item.subtitle.isEmpty {
            parts.append(item.subtitle)
        }
        return parts.joined(separator: " · ")
    }

    private var directoryOpen: Bool { showDirectory || searchFocused || !query.isEmpty }

    private func matches(_ values: String...) -> Bool {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || values.contains { $0.localizedStandardContains(value) }
    }

    private var filteredCapabilities: [PPProCommandCapability] {
        let results = snapshot.capabilities.filter { item in
            guard matches(item.title, item.subtitle, taskLabel(item), detail(item)) else { return false }
            switch selectedFilter {
            case .all: return true
            case .active: return item.actionCount > 0
            case .commerce: return !isLogistics(item)
            case .logistics: return isLogistics(item)
            }
        }
        return selectedFilter == .active ? results.sorted { $0.actionCount > $1.actionCount } : results
    }

    private var branchTitle: String { Language.get("MarketplaceBranches_Manage", alter: "Pickup Branches") }
    private var branchDetail: String { Language.get("ProMore_Branches_Subtitle", alter: "Pickup hubs, branch schedules & locations") }
    private var teamTitle: String { Language.get("DeliveryCompany_Tab_Members", alter: "Delivery Team") }
    private var teamDetail: String { Language.get("ProMore_DeliveryMembers_Subtitle", alter: "Active dispatchers, couriers & routes") }

    private func resetSearch() {
        query = ""
        searchFocused = false
        selectedFilter = .all
        showDirectory = false
    }

    private func open(_ route: String) {
        guard !route.isEmpty else { return }
        searchFocused = false
        onRoute(route)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PPProRootHeading(title: Language.get("ProManage_Title", alter: "Manage"), palette: palette)
                        .id("manage.top")
                    if !snapshot.capabilities.isEmpty { search }
                    if snapshot.isOperationalDegraded {
                        PPProTabDegradedBanner(canRetry: snapshot.canRetryOperationalData, palette: palette) {
                            onRoute("__retryCommandData")
                        }
                    }
                    if snapshot.isOperationalLoading && snapshot.capabilities.isEmpty {
                        PPProTabLoadingCard(
                            title: Language.get("ProManage_Loading_Title", alter: "Syncing workspaces…"),
                            subtitle: Language.get("ProManage_Loading_Subtitle", alter: "Loading your authorized modules and live queues."),
                            palette: palette
                        )
                    } else if snapshot.capabilities.isEmpty {
                        if !snapshot.isOperationalDegraded {
                            lockedCard
                        } else if let card = snapshot.subscriptionCard,
                                  !card.actionRoute.isEmpty, !card.actionTitle.isEmpty {
                            PPProTabPrimaryAction(title: card.actionTitle, palette: palette) {
                                open(card.actionRoute)
                            }
                        }
                    } else if directoryOpen {
                        directory
                    } else {
                        workspace {
                            showDirectory = true
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                proxy.scrollTo("manage.top", anchor: .top)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: 740)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background((palette.isDark ? palette.canvas : palette.surface).ignoresSafeArea())
            .onDisappear { searchFocused = false }
            .onChange(of: snapshot.capabilities.map(\.id)) { _, ids in
                if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
                if ids.isEmpty { resetSearch() }
            }
        }
    }

    private var search: some View {
        let label: String = Language.get("pro.round.manage.search", alter: "Search your tools")
        let layout = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 1) {
                Button { searchFocused = true } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(label))
                TextField(label, text: $query)
                    .focused($searchFocused)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(PPProType.regular(20))
                    .foregroundStyle(palette.text)
                    .onChange(of: searchFocused) { _, focused in
                        if focused { showDirectory = true }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text(Language.get("pro.round.clear", alter: "Clear search")))
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .frame(minHeight: 53)
            .background(palette.isDark ? palette.surface : palette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(searchFocused ? palette.accentText : palette.hairline, lineWidth: searchFocused || contrast == .increased ? 1.5 : 0.5))
            if directoryOpen {
                Button(action: resetSearch) {
                    Text(Language.get("Common_Done", alter: "Done"))
                        .font(PPProType.bold(18))
                        .foregroundStyle(palette.accentText)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }

    @ViewBuilder
    private func workspace(showAll: @escaping () -> Void) -> some View {
        let items = shortcuts
        let selected = items.first { $0.id == selectedID } ?? items.first { $0.id == "fulfillment" } ?? items.first
        if let selected {
            if items.count > 1 {
                VStack(alignment: .leading, spacing: 15) {
                    Text(Language.get("pro.round.manage.question", alter: "What do you need to do?"))
                        .font(PPProType.bold(24, relativeTo: .title2))
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                    let layout = sizeCategory >= .extraExtraLarge
                        ? AnyLayout(VStackLayout(spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 9))
                    layout {
                        ForEach(items) { item in
                            taskButton(item, isSelected: selected.id == item.id)
                        }
                    }
                }
                .padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                if items.count == 1, !sizeCategory.isAccessibilityCategory, let artwork = selected.featureArt {
                    artwork.icon(56)
                }
                Text(selected.title)
                    .font(PPProType.bold(30, relativeTo: .title))
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text(detail(selected))
                    .font(PPProType.regular(19))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PPProTabPrimaryAction(title: openLabel(selected), palette: palette) {
                    open(selected.routeTag)
                }.padding(.top, 14)
            }
            .padding(.top, 10)
            .accessibilityIdentifier("pro.manage.selection")
            related(to: selected, showAll: showAll)
        }
    }

    private func taskButton(_ item: PPProCommandCapability, isSelected: Bool) -> some View {
        let stack = sizeCategory >= .extraExtraLarge
            ? AnyLayout(HStackLayout(spacing: 14))
            : AnyLayout(VStackLayout(spacing: 8))
        let color = isSelected ? palette.accentText : palette.secondary
        return Button {
            guard !isSelected else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { selectedID = item.id }
        } label: {
            stack {
                if let artwork = item.featureArt, !sizeCategory.isAccessibilityCategory {
                    artwork.icon(sizeCategory >= .extraExtraLarge ? 40 : 52)
                } else {
                    Image(systemName: item.symbolName)
                        .font(.system(size: 22, weight: .regular))
                        .accessibilityHidden(true)
                }
                Text(taskLabel(item))
                    .font(PPProType.bold(18, relativeTo: .callout))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if sizeCategory >= .extraExtraLarge && isSelected {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
            }
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: sizeCategory >= .extraExtraLarge ? 56 : 92)
            .background(isSelected ? palette.accentSoft : (palette.isDark ? palette.surface : palette.canvas),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(alignment: .bottom) {
                if isSelected && sizeCategory < .extraExtraLarge {
                    Capsule().fill(palette.accentText).frame(width: 32, height: 3).padding(.bottom, 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("pro.manage.task.\(item.id)")
    }

    @ViewBuilder
    private func related(to selected: PPProCommandCapability, showAll: @escaping () -> Void) -> some View {
        let rest = snapshot.capabilities.filter { $0.id != selected.id }
        let branch = snapshot.canAccessBranches
        let team = canViewDeliveryMembers
        if !rest.isEmpty || branch || team {
            VStack(alignment: .leading, spacing: 0) {
                let layout = sizeCategory >= .extraExtraLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(Language.get("pro.round.manage.related", alter: "Related tools"))
                        .font(PPProType.bold(23, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    Button(action: showAll) {
                        Text(Language.get("pro.round.tools", alter: "All tools"))
                            .font(PPProType.bold(18, relativeTo: .callout))
                            .foregroundStyle(palette.accentText)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                let locationsFirst = isLogistics(selected) || selected.id == "marketplace"
                if locationsFirst { fieldRows(branch: branch, team: team) }
                ForEach(rest) { item in
                    moduleRow(item)
                }
                if !locationsFirst { fieldRows(branch: branch, team: team) }
            }
        }
    }

    private var artworkInset: CGFloat { sizeCategory.isAccessibilityCategory ? 0 : 42 + 14 }

    private func moduleRow(_ item: PPProCommandCapability) -> some View {
        VStack(spacing: 0) {
            PPProTabActionRow(title: item.title, subtitle: detail(item), symbol: item.symbolName,
                              tint: palette.text, artwork: item.featureArt, palette: palette) {
                open(item.routeTag)
            }
            Divider().padding(.leading, artworkInset)
        }
    }

    @ViewBuilder
    private func fieldRows(branch: Bool, team: Bool) -> some View {
        if branch {
            PPProTabActionRow(title: branchTitle, subtitle: branchDetail, symbol: "mappin.and.ellipse",
                              tint: palette.text, artwork: .branches, palette: palette) { open("branchesManagement") }
            Divider().padding(.leading, artworkInset)
        }
        if team {
            PPProTabActionRow(title: teamTitle, subtitle: teamDetail, symbol: "person.2",
                              tint: palette.text, artwork: .members, palette: palette) { open("deliveryCompanyMembers") }
            Divider().padding(.leading, artworkInset)
        }
    }

    private var directory: some View {
        let modules = filteredCapabilities
        let support = selectedFilter == .all || selectedFilter == .logistics
        let branch = support && snapshot.canAccessBranches && matches(branchTitle, branchDetail)
        let team = support && canViewDeliveryMembers && matches(teamTitle, teamDetail)
        let header = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 2) {
            header {
                Text(Language.get("pro.round.tools", alter: "All tools"))
                    .font(PPProType.bold(23, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Menu {
                    Picker(selection: $selectedFilter) {
                        ForEach(Filter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    } label: {
                        Text(Language.get("pro.round.manage.filter", alter: "Filter tools"))
                    }
                } label: {
                    Label(selectedFilter.title, systemImage: "line.3.horizontal.decrease.circle")
                        .font(PPProType.bold(17))
                        .foregroundStyle(palette.accentText)
                        .frame(minHeight: 44)
                }.accessibilityLabel(Text(Language.get("pro.round.manage.filter", alter: "Filter tools")))
                .accessibilityValue(Text(selectedFilter.title))
            }
            if modules.isEmpty && !branch && !team {
                Text(Language.get("pro.round.manage.none", alter: "No matching tools"))
                    .font(PPProType.bold(20)).foregroundStyle(palette.text).padding(.top, 26)
                Button {
                    selectedFilter = .all
                    query = ""
                } label: {
                    Text(Language.get("ProManage_FilterEmpty_Reset", alter: "Show all"))
                        .foregroundStyle(palette.accentText)
                        .font(PPProType.bold(18)).frame(minHeight: 44)
                }
            } else {
                ForEach(modules) { item in moduleRow(item) }
                fieldRows(branch: branch, team: team)
            }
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
                        .font(PPProType.bold(17, relativeTo: .body))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .frame(minHeight: 44)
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
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
    }
}

private struct PPProConnectHubView: View {
    let snapshot: PPProCommandCenterSnapshot
    let signals: [PPProCommandSignal]
    let palette: PPProPalette
    let onRoute: (String) -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Channel?
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 46

    private enum Channel: String, Identifiable {
        case chats = "providerSupportChats"
        case alerts = "notificationsInbox"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .chats: return Language.get("ProConnect_Channel_Chats_Title", alter: "Client chats")
            case .alerts: return Language.get("ProConnect_Channel_Alerts_Title", alter: "Alert feed")
            }
        }

        var heading: String {
            switch self {
            case .chats: return Language.get("pro.round.connect.clients", alter: "Customer inquiries")
            case .alerts: return Language.get("pro.round.connect.updates", alter: "System updates")
            }
        }

        var action: String {
            switch self {
            case .chats: return Language.get("pro.round.connect.chats", alter: "Open chats")
            case .alerts: return Language.get("pro.round.connect.alerts", alter: "View alerts")
            }
        }
    }

    private var hasProviderWorkspace: Bool { !snapshot.capabilities.isEmpty }
    private var channels: [Channel] { hasProviderWorkspace ? [.chats, .alerts] : [.alerts] }
    private var current: Channel {
        guard hasProviderWorkspace else { return .alerts }
        return selection ?? .chats
    }

    private var prioritySignals: [PPProCommandSignal] {
        // Messages are already represented by the two channel counters.
        signals.filter { !$0.routeTag.isEmpty && Channel(rawValue: $0.routeTag) == nil }
    }

    private var controls: String {
        Language.get("ProConnect_Preferences_Title", alter: "Alert controls")
    }

    private func unread(_ channel: Channel) -> Int {
        max(0, channel == .chats ? snapshot.supportUnreadCount : snapshot.inboxUnreadCount)
    }

    private func countText(_ channel: Channel, compact: Bool = false) -> String {
        let count = unread(channel)
        if count == 0 {
            if snapshot.isOperationalLoading { return "…" }
            if snapshot.isOperationalDegraded { return "—" }
        }
        let locale = Locale(identifier: snapshot.isRTL ? "ar@numbers=arab" : "en")
        // The tile has limited width. Keep full counts for details and VoiceOver.
        if compact && count > 99 { return 99.formatted(.number.locale(locale)) + "+" }
        return count.formatted(.number.locale(locale))
    }

    private func detail(_ channel: Channel) -> String {
        if unread(channel) == 0 {
            if snapshot.isOperationalLoading { return Language.get("pro.round.connect.refresh", alter: "Checking for updates…") }
            if snapshot.isOperationalDegraded { return Language.get("pro.round.connect.stale", alter: "Count unavailable") }
            return channel == .chats
                ? Language.get("pro.round.connect.noChats", alter: "No unread chats")
                : Language.get("pro.round.connect.noAlerts", alter: "No unread alerts")
        }
        let format: String = channel == .chats
            ? Language.get("pro.round.connect.unreadChats", alter: "Unread conversations: %@")
            : Language.get("pro.round.connect.unreadAlerts", alter: "Unread alerts: %@")
        return String(format: format, countText(channel))
    }

    private func open(_ channel: Channel) {
        guard channels.contains(channel) else { return }
        onRoute(channel.rawValue)
    }

    private func openControls() {
        guard hasProviderWorkspace else { return }
        onRoute("notificationSettings")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PPProRootHeading(title: Language.get("ProConnect_Title", alter: "Connect"),
                                 subtitle: Language.get("pro.round.connect.inbox", alter: "Your inbox"),
                                 palette: palette, actionLabel: controls,
                                 action: hasProviderWorkspace ? { openControls() } : nil)
                    .padding(.horizontal, 4)
                if snapshot.isOperationalDegraded {
                    PPProTabDegradedBanner(canRetry: snapshot.canRetryOperationalData, palette: palette) {
                        onRoute("__retryCommandData")
                    }
                }
                if snapshot.isOperationalLoading && !hasProviderWorkspace && snapshot.inboxUnreadCount == 0 && snapshot.displayName.isEmpty {
                    PPProTabLoadingCard(title: Language.get("pro.round.connect.refresh", alter: "Checking for updates…"),
                                        subtitle: Language.get("ProConnect_Channel_Alerts_Subtitle", alter: nil),
                                        palette: palette)
                } else {
                    if channels.count > 1 { channelPicker }
                    selectedChannel
                    if hasProviderWorkspace {
                        PPProTabActionRow(title: controls,
                                          subtitle: Language.get("ProConnect_Preferences_Subtitle", alter: nil),
                                          symbol: "slider.horizontal.3", tint: palette.text,
                                          palette: palette, onTap: openControls)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 32)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas.ignoresSafeArea())
        .onChange(of: hasProviderWorkspace) { _, available in
            if !available { selection = nil }
        }
    }

    private var channelPicker: some View {
        let layout = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            ForEach(channels) { channel in
                channelButton(channel)
            }
        }
    }

    private func channelButton(_ channel: Channel) -> some View {
        let active = current == channel
        let ink = active ? Color.white : palette.text
        let count = Text(countText(channel, compact: true))
            .font(.system(size: countSize, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
        let countOnly = count.minimumScaleFactor(0.66)
            .frame(maxWidth: .infinity, alignment: .leading)
        let selectedSurface = palette.isDark
            ? Color(red: 0.32, green: 0.19, blue: 0.24)
            : Color(red: 0.196, green: 0.157, blue: 0.188)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button {
            if !active { UISelectionFeedbackGenerator().selectionChanged() }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { selection = channel }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                // A narrow tile should drop the decoration before shrinking its count.
                if !sizeCategory.isAccessibilityCategory, let artwork = PPProFeatureArt(rawValue: channel.id) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            count.fixedSize(horizontal: true, vertical: false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            artwork.icon(sizeCategory >= .extraExtraLarge ? 48 : 38)
                        }
                        countOnly
                    }
                } else {
                    countOnly
                }
                Text(channel.title)
                    .font(PPProType.bold(20, relativeTo: .headline))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(ink)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
            .background(active ? selectedSurface : palette.surface, in: shape)
            .overlay {
                if active {
                    shape.strokeBorder(contrast == .increased ? palette.accentText : Color.clear, lineWidth: 2)
                    VStack {
                        Spacer()
                        Capsule().fill(Color.white).frame(width: 26, height: 3).padding(.bottom, 8)
                    }
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PPProTabCardPressStyle())
        .accessibilityLabel(Text(channel.title))
        .accessibilityValue(Text(detail(channel)))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("pro.connect.\(channel.id)")
    }

    private var selectedChannel: some View {
        let channel = current
        let layout = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Text(Language.get("pro.round.connect.selected", alter: "Selected channel"))
                    .font(PPProType.bold(23, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Menu {
                    ForEach(channels) { option in
                        Button { open(option) } label: { Text(option.action) }
                    }
                    if hasProviderWorkspace {
                        Button(action: openControls) { Text(controls) }
                    }
                    ForEach(prioritySignals) { signal in
                        Button { onRoute(signal.routeTag) } label: { Text(signal.title) }
                    }
                } label: {
                    Text(Language.get("pro.round.tools", alter: "All tools"))
                        .font(PPProType.bold(18, relativeTo: .callout))
                        .foregroundStyle(palette.accentText)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 6) {
                if channels.count == 1, !sizeCategory.isAccessibilityCategory {
                    PPProFeatureArt.notificationsInbox.icon(44)
                }
                Text(channel.heading)
                    .font(PPProType.bold(25, relativeTo: .title2))
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text(detail(channel))
                    .font(PPProType.regular(18))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PPProTabPrimaryAction(title: channel.action, palette: palette) {
                    open(channel)
                }
                .padding(.top, 10)
                if !prioritySignals.isEmpty || !snapshot.isOperationalDegraded {
                    triageSection.padding(.top, 22)
                }
            }
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var triageSection: some View {
        let items = prioritySignals
        return VStack(alignment: .leading, spacing: 3) {
            Text(Language.get("ProConnect_Triage_Title", alter: "Priority signals"))
                .font(PPProType.bold(18, relativeTo: .headline))
                .foregroundStyle(contrast == .increased ? palette.text : palette.secondary)
                .accessibilityAddTraits(.isHeader)
            if items.isEmpty {
                if snapshot.isOperationalLoading {
                    ProgressView().tint(palette.accentText).padding(.vertical, 10)
                } else {
                    Text(Language.get("ProConnect_Triage_EmptyTitle", alter: "No active escalations"))
                        .font(PPProType.regular(17))
                        .foregroundStyle(palette.secondary)
                        .padding(.vertical, 6)
                }
            } else {
                ForEach(items) { signal in
                    if signal.id != items.first?.id { Divider().padding(.leading, 39) }
                    signalRow(signal)
                }
            }
        }
    }

    private func signalRow(_ signal: PPProCommandSignal) -> some View {
        let severity: String
        switch signal.priority {
        case .critical: severity = Language.get("ProConnect_Severity_Critical", alter: "Urgent")
        case .elevated: severity = Language.get("ProConnect_Severity_Elevated", alter: "Action")
        case .normal: severity = Language.get("ProConnect_Severity_Normal", alter: "Update")
        }
        return PPProTabActionRow(title: signal.title,
                                 subtitle: [severity, signal.subtitle].filter { !$0.isEmpty }.joined(separator: " · "),
                                 symbol: signal.symbolName,
                                 tint: signal.priority == .critical ? Color(uiColor: .ppError) : palette.text,
                                 badgeCount: signal.badgeCount, palette: palette) {
            onRoute(signal.routeTag)
        }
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
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Topic: String {
        case applications, subscriptions, facility, branches, members, personal, policies
    }

    // Keep the selection only. A new snapshot must always replace old labels,
    // counts and permitted destinations, including inside the shortcuts menu.
    @State private var selection: Topic?
    @State private var hasSelected = false

    private struct Tool: Identifiable {
        let id: String
        let title: String
        var destructive = false
        let action: () -> Void
    }

    private struct BusinessEntry: Identifiable {
        let id: Topic
        let title: String
        var count = 0
        var detail = ""
        var loading = false
        let tools: [Tool]
    }

    private var hasProviderWorkspace: Bool { !snapshot.capabilities.isEmpty }

    private var resolvedDisplayName: String {
        guard hasProviderWorkspace else { return snapshot.displayName }
        return snapshot.companyName.isEmpty ? Language.get("ProSettings_FacilityTitle", alter: nil) : snapshot.companyName
    }

    private var canViewDeliveryMembers: Bool {
        snapshot.capabilities.contains(where: { $0.id == "deliveryCompany" }) &&
        PPDeliveryCompanyService.shared().canViewDashboardFleetMembers
    }

    private var secondary: Color { contrast == .increased ? palette.text : palette.secondary }

    var body: some View {
        let plans = planEntries
        let account = accountEntries
        let preferred = plans.first?.id ?? account.first?.id
        let active = hasSelected ? selection : preferred

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if snapshot.isOperationalDegraded {
                    PPProTabDegradedBanner(
                        canRetry: snapshot.canRetryOperationalData,
                        palette: palette,
                        onRetry: { onRoute("__retryCommandData") }
                    )
                }

                if let title = snapshot.subscriptionCard?.marketplaceActionTitle, !title.isEmpty {
                    PPProTabPrimaryAction(title: title, palette: palette) {
                        onRoute("__marketplaceSetup")
                    }
                    .accessibilityIdentifier("pro.business.marketplace.setup")
                }
                if !plans.isEmpty {
                    section(Language.get("pro.round.business.plan", alter: "Plan and applications"),
                            entries: plans, active: active, shortcuts: plans + account)
                }
                section(hasProviderWorkspace
                            ? Language.get("pro.round.business.account", alter: "Facility and account")
                            : Language.get("ProBusiness_Account_Section", alter: nil),
                        entries: account, active: active, shortcuts: plans.isEmpty ? account : [])
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 32)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background((palette.isDark ? palette.canvas : palette.surface).ignoresSafeArea())
        .onChange(of: (plans + account).map(\.id)) { _, available in
            if let selection, !available.contains(selection) {
                self.selection = nil
                hasSelected = false
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                Text(Language.get("ProDock_Tab_Business", alter: "Business"))
                    .font(PPProType.bold(36, relativeTo: .largeTitle))
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                Button(action: onProfile) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(palette.text)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PPProTabCardPressStyle())
                .accessibilityLabel(Language.get("ProBusiness_Account_PersonalTitle", alter: nil))
                .accessibilityIdentifier("pro.business.profile")
            }
            if !resolvedDisplayName.isEmpty {
                Text(resolvedDisplayName)
                    .font(PPProType.bold(18, relativeTo: .headline))
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // The onboarding application and a subscription change request are
    // different records. Never derive one from the other's badge.
    private var planEntries: [BusinessEntry] {
        guard let card = snapshot.subscriptionCard else { return [] }
        var entries: [BusinessEntry] = []
        var tools: [Tool] = []
        if !card.actionRoute.isEmpty, !card.actionTitle.isEmpty {
            tools.append(Tool(id: "subscription", title: card.actionTitle) { onRoute(card.actionRoute) })
        }
        if !card.pendingActionRoute.isEmpty, !card.pendingActionTitle.isEmpty {
            entries.append(BusinessEntry(
                id: .applications,
                title: Language.get("pro.round.business.applications", alter: "Service applications"),
                count: card.pendingCount,
                detail: Language.get("pro.round.business.awaiting", alter: "Awaiting review"),
                tools: [Tool(id: "application.status", title: Language.get("pro.round.business.status", alter: "Review status")) {
                    onRoute(card.pendingActionRoute)
                }]
            ))
        } else if !card.additionalActionRoute.isEmpty, !card.additionalActionTitle.isEmpty {
            tools.append(Tool(id: "subscription.additional", title: card.additionalActionTitle) {
                onRoute(card.additionalActionRoute)
            })
        }

        var status = [card.status]
        if card.activeCount > 0 {
            status.append(String(format: Language.get("ProBusiness_Plan_ActiveFormat", alter: nil), card.activeCount))
        }
        if card.attentionCount > 0 {
            status.append(String(format: Language.get("ProBusiness_Plan_AttentionFormat", alter: nil), card.attentionCount))
        }
        if card.reviewCount > 0 {
            status.append(Language.get("ProSubscriptions_UnderReview", alter: nil) + " " + number(card.reviewCount))
        }
        let summary = status.filter { !$0.isEmpty }.joined(separator: " · ")
        let details = [summary, card.message, card.detail].filter { !$0.isEmpty }.joined(separator: "\n")
        entries.append(BusinessEntry(id: .subscriptions,
                             title: Language.get("ProHomeFocus_Plans", alter: "Subscriptions"),
                             count: card.attentionCount, detail: details, loading: card.isLoading, tools: tools))
        return entries
    }

    private var accountEntries: [BusinessEntry] {
        var entries: [BusinessEntry] = []
        if hasProviderWorkspace {
            entries.append(BusinessEntry(
                id: .facility,
                title: Language.get("pro.round.business.facility", alter: "Facility profile"),
                detail: Language.get("ProBusiness_Facility_ProfileSubtitle", alter: nil),
                tools: [Tool(id: "facility.edit", title: Language.get("ProBusiness_EditFacility", alter: nil)) {
                    onRoute("companyProfile")
                }]
            ))
            if snapshot.canAccessBranches {
                entries.append(BusinessEntry(
                    id: .branches,
                    title: Language.get("pro.round.business.branches", alter: "Pickup branches"),
                    detail: Language.get("ProMore_Branches_Subtitle", alter: nil),
                    tools: [Tool(id: "branches.open", title: Language.get("MarketplaceBranches_Manage", alter: nil)) {
                        onRoute("branchesManagement")
                    }]
                ))
            }
            if canViewDeliveryMembers {
                entries.append(BusinessEntry(
                    id: .members,
                    title: Language.get("DeliveryCompany_Tab_Members", alter: "Delivery Team"),
                    detail: Language.get("ProMore_DeliveryMembers_Subtitle", alter: nil),
                    tools: [Tool(id: "members.open", title: Language.get("pro.round.business.team", alter: "View team")) {
                        onRoute("deliveryCompanyMembers")
                    }]
                ))
            }
        }
        var personal = [Tool(id: "personal.edit", title: Language.get("ProfileSettings", alter: nil), action: onProfile)]
        if hasProviderWorkspace {
            personal.append(Tool(id: "notifications", title: Language.get("NotificationSettings", alter: nil)) {
                onRoute("notificationSettings")
            })
        }
        personal.append(Tool(id: "language", title: Language.get("ProBusiness_Account_LanguageTitle", alter: nil),
                             action: onLanguageChange))
        personal.append(Tool(id: "signout", title: Language.get("ProBusiness_Account_SignOut", alter: nil),
                             destructive: true, action: onLogout))
        entries.append(BusinessEntry(
            id: .personal,
            title: Language.get("ProBusiness_Account_PersonalTitle", alter: nil),
            detail: Language.get("ProBusiness_Account_PersonalSubtitle", alter: nil),
            tools: personal
        ))
        entries.append(BusinessEntry(
            id: .policies,
            title: Language.get("pro.round.business.policies", alter: "Policies"),
            tools: [
                Tool(id: "legal.privacy", title: Language.get("ProBusiness_Legal_PrivacyTitle", alter: nil)) {
                    PPProLegalPresenter.openPrivacyPolicy()
                },
                Tool(id: "legal.terms", title: Language.get("ProBusiness_Legal_TermsTitle", alter: nil)) {
                    PPProLegalPresenter.openTermsOfUse()
                }
            ]
        ))
        return entries
    }

    private func section(_ title: String, entries: [BusinessEntry], active: Topic?, shortcuts: [BusinessEntry]) -> some View {
        let heading = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return VStack(alignment: .leading, spacing: 0) {
            heading {
                Text(title)
                    .font(PPProType.bold(18, relativeTo: .headline))
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if !shortcuts.isEmpty {
                    Menu {
                        ForEach(shortcuts) { entry in
                            if !entry.tools.isEmpty {
                                Section {
                                    ForEach(entry.tools) { tool in
                                        Button(role: tool.destructive ? .destructive : nil, action: tool.action) {
                                            Text(tool.title)
                                        }
                                    }
                                } header: {
                                    Text(entry.title)
                                }
                            }
                        }
                    } label: {
                        Text(Language.get("pro.round.tools", alter: "All tools"))
                            .font(PPProType.bold(18, relativeTo: .headline))
                            .foregroundStyle(palette.accentText)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("pro.business.tools")
                }
            }
            ForEach(entries) { entry in
                if entry.id != entries.first?.id {
                    Rectangle()
                        .fill(contrast == .increased ? secondary : palette.hairline)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
                disclosure(entry, expanded: entry.id == active)
            }
        }
    }

    private func disclosure(_ entry: BusinessEntry, expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    hasSelected = true
                    selection = expanded ? nil : entry.id
                }
            } label: {
                HStack(spacing: 12) {
                    if !sizeCategory.isAccessibilityCategory, let artwork = PPProFeatureArt(rawValue: entry.id.rawValue) {
                        artwork.icon(42)
                    }
                    Text(entry.title)
                        .font(PPProType.bold(22, relativeTo: .title3))
                        .foregroundStyle(expanded ? palette.accentText : palette.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if entry.loading {
                        ProgressView().tint(palette.accentText)
                    } else if entry.count > 0 {
                        Text(number(entry.count))
                            .font(.body.weight(.semibold).monospacedDigit())
                            .foregroundStyle(secondary)
                            .fixedSize()
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(expanded ? palette.accentText : secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 8)
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(PPProTabCardPressStyle())
            .accessibilityValue(Language.get(expanded ? "Expanded" : "Collapsed", alter: nil))
            .accessibilityIdentifier("pro.business.row." + entry.id.rawValue)

            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    if entry.id == .facility || entry.id == .personal {
                        identity(facility: entry.id == .facility)
                    }
                    if !entry.detail.isEmpty {
                        Text(entry.detail)
                            .font(PPProType.regular(18, relativeTo: .body))
                            .foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(entry.tools) { tool in
                        actionRow(tool)
                    }
                }
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
    }

    private func identity(facility: Bool) -> some View {
        let layout = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        let name = facility ? resolvedDisplayName : snapshot.displayName
        let roles = snapshot.capabilities.map(\.title).filter { !$0.isEmpty }.joined(separator: " · ")
        return layout {
            PPProBusinessAvatarBadge(urlString: facility ? snapshot.companyLogoURL : snapshot.avatarURLString,
                                     displayName: name, palette: palette, size: 50)
            VStack(alignment: .leading, spacing: 3) {
                if !name.isEmpty {
                    Text(name).font(PPProType.bold(19, relativeTo: .headline)).foregroundStyle(palette.text)
                }
                if facility && !roles.isEmpty {
                    Text(roles).font(PPProType.medium(16, relativeTo: .subheadline)).foregroundStyle(secondary)
                }
                if facility && !snapshot.displayName.isEmpty {
                    Text(String(format: Language.get("ProProfile_Operator", alter: nil), snapshot.displayName))
                        .font(PPProType.regular(16, relativeTo: .subheadline))
                        .foregroundStyle(secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
        .padding(.bottom, 6)
    }

    private func actionRow(_ tool: Tool) -> some View {
        Button(role: tool.destructive ? .destructive : nil, action: tool.action) {
            HStack(spacing: 10) {
                Text(tool.title)
                    .font(PPProType.bold(20, relativeTo: .headline))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: tool.destructive ? "rectangle.portrait.and.arrow.right" : "arrow.forward")
                    .font(.body.weight(.medium))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(tool.destructive ? Color(uiColor: .ppError) : palette.accentText)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProTabCardPressStyle())
        .accessibilityIdentifier("pro.business." + tool.id)
    }

    private func number(_ count: Int) -> String {
        count.formatted(.number.locale(Locale(identifier: snapshot.isRTL ? "ar" : "en")))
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
