import UIKit
import SwiftUI

// MARK: - Pro root navigation artwork
// UITabBarController remains the only navigation owner. Its native bar is a
// safe-area/visibility host; PPProCustomDockView owns the visible interaction.

@MainActor
private enum PPProDockArt: Int, CaseIterable {
    case pulse, menu, inbox, more

    var symbol: String {
        switch self {
        case .pulse: return "waveform.path.ecg"
        case .menu: return "square.grid.2x2"
        case .inbox: return "bell"
        case .more: return "ellipsis"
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
    private var menuHostNav: UINavigationController!
    private var notifNav: UINavigationController!
    private var moreHostNav: UINavigationController!

    private var pulseBadgeCount: Int = 0
    private var menuBadgeCount: Int = 0
    private var notificationBadgeCount: Int = 0
    private var tabTransition: PPProTabTransitionAnimator?
    @nonobjc private var customDock: PPProCustomDockView?
    @nonobjc private var lastDockSelectedIndex: Int?

    // MARK: Lifecycle

    public override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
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
        super.viewWillTransition(to: size, with: coordinator)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !tabBar.isHidden else { return }

        // Do not fight UIKit's hide animation for a pushed destination that
        // explicitly owns a hidden bottom bar.
        if !selectedDestinationHidesDock {
            enforceBottomDockSafeArea()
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
        let scaledDockLabelFont = UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: Styling.fontMedium(10),
            compatibleWith: traitCollection
        )
        let minimumDockContentHeight = max(48, ceil(24 + scaledDockLabelFont.pointSize + 6))
        let desiredHeight = minimumDockContentHeight + safeBottom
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
        appearance.shadowColor = UIColor.ppSeparator.withAlphaComponent(0.28)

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
        customDock?.setNeedsLayout()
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
        customDock?.configure(titles: titles, symbols: symbols, isRTL: Language.isRTL())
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
        // Apply nav appearance if the category exists
        if dashNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            dashNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        let pulseTitle = Language.get("PulseCommand_Dock_Pulse", alter: "Pulse")
        dashNav.tabBarItem = PPProDockArt.item(.pulse, title: pulseTitle)
        dashNav.tabBarItem.tag = 0
        dashNav.tabBarItem.accessibilityLabel = pulseTitle

        // --- Menu / Atlas ---
        //
        // This tab used to be `PPProMenuTableViewController`: a **static**
        // ten-entry array — Marketplace, Pharmacy, Services, Veterinary, Delivery
        // Company, Delivery, Adoption, Fulfillment, Notifications, Support — shown
        // to every provider regardless of capability, each row pushing its
        // controller straight through `NSClassFromString`.
        //
        // Before this tab bar existed, Menu was `PPProMenuMapView`, which renders
        // only `snapshot.capabilities`: the set `pp_refreshCommandCenterSnapshot`
        // built behind `pp_canManageMarketplace`, `pp_canManagePharmacy`,
        // `pp_canManageServices`, `pp_canManageVets`, `pp_canManageDelivery`
        // (including the `PPProviderTypeIsEnabledInProApp` kill switch),
        // `pp_hasDeliveryCompanyWorkspaceForUser:` and `pp_canManageAdoption`.
        // The static array silently dropped every one of those gates.
        //
        // The container below restores the permission-derived source, and fails
        // closed: until the dashboard's command-center surface exists there is
        // nothing to list, and it does not fall back to the ungated array.
        let menuHost = PPProSurfaceTabController()
        menuHost.title = Language.get("PulseCommand_Dock_MenuMap", alter: "Menu")
        menuHost.navigationItem.largeTitleDisplayMode = .never
        menuHost.dashboardProvider = { [weak self] in self?.dashboardVC }
        let menuNav = UINavigationController(rootViewController: menuHost)
        menuHost.makeChild = { [weak self, weak menuNav] surface in
            surface.makeMenuMapViewController { route in
                self?.pushRoute(route, in: menuNav)
            }
        }
        if menuNav.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            menuNav.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        let menuTitle = Language.get("PulseCommand_Dock_MenuMap", alter: "Menu")
        menuNav.tabBarItem = PPProDockArt.item(.menu, title: menuTitle)
        menuNav.tabBarItem.tag = 1
        menuNav.tabBarItem.accessibilityLabel = menuTitle
        menuHostNav = menuNav

        // --- Notifications / Inbox ---
        let notifClass: UIViewController.Type? = NSClassFromString("NotificationsListViewController") as? UIViewController.Type
        let notifVC = notifClass?.init() ?? UIViewController()
        let notifNavInstance = UINavigationController(rootViewController: notifVC)
        if notifNavInstance.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            notifNavInstance.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        let notifTitle = Language.get("NotificationsTitle", alter: "Inbox")
        notifNavInstance.tabBarItem = PPProDockArt.item(.inbox, title: notifTitle)
        notifNavInstance.tabBarItem.tag = 2
        notifNavInstance.tabBarItem.accessibilityLabel = notifTitle
        notifNav = notifNavInstance

        // --- More ---
        //
        // Same correction as the Menu tab: the static `PPProMoreTableViewController`
        // listed Support Chats, Fulfillment, Branches, Company Members and both
        // settings rows unconditionally, while `buildLoginForm` builds those rows
        // only behind `isAnyActiveProvider` / `canManageServices ||
        // canManageMarketplace`. The store-driven `PPProMoreView` now derives its
        // entries from the granted capability set instead.
        let moreHost = PPProSurfaceTabController()
        moreHost.title = Language.get("PulseCommand_Dock_More", alter: "More")
        moreHost.navigationItem.largeTitleDisplayMode = .never
        moreHost.dashboardProvider = { [weak self] in self?.dashboardVC }
        let moreNavInstance = UINavigationController(rootViewController: moreHost)
        moreHost.makeChild = { [weak self, weak moreNavInstance] surface in
            surface.makeMoreViewController(
                onRoute: { route in
                    self?.pushRoute(route, in: moreNavInstance)
                },
                onProfile: {
                    self?.pushRoute("profileSettings", in: moreNavInstance)
                }
            )
        }
        if moreNavInstance.responds(to: Selector(("pp_applyPurePetsNavAppearance"))) {
            moreNavInstance.perform(Selector(("pp_applyPurePetsNavAppearance")))
        }
        let moreTitle = Language.get("PulseCommand_Dock_More", alter: "More")
        moreNavInstance.tabBarItem = PPProDockArt.item(.more, title: moreTitle)
        moreNavInstance.tabBarItem.tag = 3
        moreNavInstance.tabBarItem.accessibilityLabel = moreTitle
        moreHostNav = moreNavInstance

        viewControllers = [dashNav, menuNav, notifNavInstance, moreNavInstance]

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
        // Rebuild titles and semantic
        view.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        tabBar.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        // Update titles in place without recreating stack to preserve nav history
        let pulseTitle = Language.get("PulseCommand_Dock_Pulse", alter: "Pulse")
        let menuTitle = Language.get("PulseCommand_Dock_MenuMap", alter: "Menu")
        let notifTitle = Language.get("NotificationsTitle", alter: "Inbox")
        let moreTitle = Language.get("PulseCommand_Dock_More", alter: "More")
        viewControllers?[0].tabBarItem.title = pulseTitle
        viewControllers?[1].tabBarItem.title = menuTitle
        viewControllers?[2].tabBarItem.title = notifTitle
        viewControllers?[3].tabBarItem.title = moreTitle
        // Titles on hosted VCs also need refresh for nav bar visible title
        (menuHostNav?.viewControllers.first as? UIViewController)?.title = menuTitle
        (moreHostNav?.viewControllers.first as? UIViewController)?.title = moreTitle
        refreshDockContent()
        applyBadges()
    }

    @objc public func refreshForLanguageChange() {
        handleLanguageChange()
    }

    // MARK: Badges

    private func applyBadges() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let vcs = self.viewControllers, vcs.count >= 3 else { return }

            // Tab 0: Pulse / Updates
            let pulseItem = vcs[0].tabBarItem
            if self.pulseBadgeCount > 0 {
                pulseItem!.badgeValue = self.pulseBadgeCount > 99 ? "99+" : "\(self.pulseBadgeCount)"
                pulseItem!.badgeColor = UIColor.ppPrimary
            } else {
                pulseItem!.badgeValue = nil
            }

            // Tab 1: Menu / Workspaces
            let menuItem = vcs[1].tabBarItem
            if self.menuBadgeCount > 0 {
                menuItem!.badgeValue = self.menuBadgeCount > 99 ? "99+" : "\(self.menuBadgeCount)"
                menuItem!.badgeColor = UIColor.ppPrimary
            }
            else {
                menuItem!.badgeValue = nil
            }

            // Tab 2: Notifications / Unread
            let notifItem = vcs[2].tabBarItem
            if self.notificationBadgeCount > 0 {
                notifItem!.badgeValue = self.notificationBadgeCount > 99 ? "99+" : "\(self.notificationBadgeCount)"
                notifItem!.badgeColor = UIColor.ppPrimary
            } else {
                notifItem!.badgeValue = nil
            }
            self.refreshDockBadges()
        }
    }

    @objc(updatePulseBadge:)
    public func updatePulseBadge(_ count: Int) {
        pulseBadgeCount = max(0, count)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.viewControllers?.count ?? 0 > 0 else { return }
            let item = self.viewControllers?[0].tabBarItem
            if self.pulseBadgeCount > 0 {
                item?.badgeValue = self.pulseBadgeCount > 99 ? "99+" : "\(self.pulseBadgeCount)"
                item?.badgeColor = UIColor.ppPrimary
            } else {
                item?.badgeValue = nil
            }
            self.refreshDockBadges()
        }
    }

    @objc(updateMenuBadge:)
    public func updateMenuBadge(_ count: Int) {
        menuBadgeCount = max(0, count)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.viewControllers?.count ?? 0 > 1 else { return }
            let item = self.viewControllers?[1].tabBarItem
            if self.menuBadgeCount > 0 {
                item?.badgeValue = self.menuBadgeCount > 99 ? "99+" : "\(self.menuBadgeCount)"
                item?.badgeColor = UIColor.ppPrimary
            } else {
                item?.badgeValue = nil
            }
            self.refreshDockBadges()
        }
    }

    @objc(updateNotificationBadge:)
    public func updateNotificationBadge(_ count: Int) {
        notificationBadgeCount = max(0, count)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.viewControllers?.count ?? 0 > 2 else { return }
            let item = self.viewControllers?[2].tabBarItem
            if self.notificationBadgeCount > 0 {
                item?.badgeValue = self.notificationBadgeCount > 99 ? "99+" : "\(self.notificationBadgeCount)"
                item?.badgeColor = UIColor.ppPrimary
            } else {
                item?.badgeValue = nil
            }
            self.refreshDockBadges()
        }
    }

    @objc(updateAllTabBadgesWithUpdates:workspaces:unread:)
    public func updateAllTabBadges(updates: Int, workspaces: Int, unread: Int) {
        pulseBadgeCount = max(0, updates)
        menuBadgeCount = max(0, workspaces)
        notificationBadgeCount = max(0, unread)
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

    private func pushRoute(_ route: String, in nav: UINavigationController?) {
        guard let nav, !route.isEmpty else { return }
        finishTabTransition()
        // Special routes that are handled by dashboard's dispatcher
        if route == "__menuMap" || route == "__more" || route == "__dockPopToRoot" || route == "__retryCommandData" {
            // Menu/more tabs are themselves those destinations; for other special routes,
            // forward to dashboard's dispatcher if possible.
            if route == "__dockPopToRoot" {
                selectedIndex = 0
                if let dashNav = viewControllers?.first as? UINavigationController {
                    dashNav.popToRootViewController(animated: true)
                }
                return
            }
            // Unsupported special: ignore
            return
        }
        // Handle vet alias
        let normalized = route == "__vet" ? "vetList" : route
        if let vc = viewController(forRoute: normalized) ?? viewController(forRoute: route) {
            vc.hidesBottomBarWhenPushed = true
            nav.pushViewController(vc, animated: true)
        } else {
            // Fallback: try to route through dashboard's XLForm dispatcher if available
            if let dashVC = dashboardVC as? NSObject,
               dashVC.responds(to: Selector(("pp_routeCommandCenterRoute:"))) {
                // Switch to Pulse tab and forward
                selectedIndex = 0
                // Delay so tab switch completes
                DispatchQueue.main.async {
                    _ = dashVC.perform(Selector(("pp_routeCommandCenterRoute:")), with: route)
                }
            }
        }
    }

    private func viewController(forRoute route: String) -> UIViewController? {
        // Map route tags to concrete view controller class names.
        // Uses NSClassFromString so no hard import dependency is required.
        let mapping: [String: String] = [
            "marketItems": "PPProviderMarketItemsViewController",
            "managePharmacy": "PPPharmacyMedicinesViewController",
            "manageServices": "PPServicesListViewController",
            "vetList": "PPVetsListViewController",
            "__vet": "PPVetsListViewController",
            "veterinary": "PPVetsListViewController",
            "delivery": "PPDeliveryDriverDashboardHostController",
            "deliveryCompany": "PPDeliveryListHostController",
            "driverCockpit": "PPDriverCockpitHostController",
            "adoptPetsList": "PPAdoptPetsListViewController",
            "fulfillmentOrders": "PPFulfillmentListViewController",
            "notificationsInbox": "NotificationsListViewController",
            "providerSupportChats": "PPProviderSupportChatsViewController",
            "profileSettings": "PPProProfileSettingsViewController",
            "companyProfile": "PPProviderProfileEditorViewController",
            "providerProfile": "PPProviderProfileEditorViewController",
            "branchesManagement": "PPMarketplaceBranchesViewController",
            "notificationSettings": "NotificationSettingsViewController",
            "deliveryCompanyMembers": "PPDeliveryCompanyMembersViewController",
            "PPProviderSupportChatsViewController": "PPProviderSupportChatsViewController",
        ]
        let className = mapping[route] ?? route
        // Try direct class name first
        if let vcType = NSClassFromString(className) as? UIViewController.Type {
            return vcType.init()
        }
        // Try with module prefix (PurePetsPro)
        if let vcType = NSClassFromString("PurePetsPro.\(className)") as? UIViewController.Type {
            return vcType.init()
        }
        // Unknown route: return nil to allow fallback to dashboard dispatcher
        return nil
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
        syncDockSelection(animated: !UIAccessibility.isReduceMotionEnabled)
    }
}


// MARK: - Custom Pro bottom dock

@MainActor
private final class PPProCustomDockView: UIView {
    private let shadowShell = UIView()
    private let materialSurface = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let itemsStack = UIStackView()
    private var buttons: [PPProDockItemControl] = []

    var onSelectIndex: ((Int) -> Void)?
    var accessibilityControls: [Any] { buttons }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        layer.masksToBounds = false

        shadowShell.backgroundColor = .clear
        shadowShell.layer.cornerRadius = 24
        shadowShell.layer.cornerCurve = .continuous
        shadowShell.layer.shadowColor = UIColor.ppShadow.cgColor
        shadowShell.layer.shadowOpacity = 0.16
        shadowShell.layer.shadowRadius = 12
        shadowShell.layer.shadowOffset = CGSize(width: 0, height: 4)
        addSubview(shadowShell)

        materialSurface.layer.cornerRadius = 24
        materialSurface.layer.cornerCurve = .continuous
        materialSurface.clipsToBounds = true
        materialSurface.layer.borderWidth = 1
        materialSurface.layer.borderColor = UIColor.ppSeparator.withAlphaComponent(0.78).cgColor
        materialSurface.contentView.backgroundColor = UIColor.ppSurfaceElevated.withAlphaComponent(0.78)
        shadowShell.addSubview(materialSurface)

        itemsStack.axis = .horizontal
        itemsStack.alignment = .fill
        itemsStack.distribution = .fillEqually
        itemsStack.spacing = 2
        itemsStack.translatesAutoresizingMaskIntoConstraints = false
        materialSurface.contentView.addSubview(itemsStack)
        NSLayoutConstraint.activate([
            itemsStack.leadingAnchor.constraint(equalTo: materialSurface.contentView.leadingAnchor, constant: 5),
            itemsStack.trailingAnchor.constraint(equalTo: materialSurface.contentView.trailingAnchor, constant: -5),
            itemsStack.topAnchor.constraint(equalTo: materialSurface.contentView.topAnchor),
            itemsStack.bottomAnchor.constraint(equalTo: materialSurface.contentView.bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(titles: [String], symbols: [String], isRTL: Bool) {
        guard titles.count == symbols.count else { return }
        for arranged in itemsStack.arrangedSubviews {
            itemsStack.removeArrangedSubview(arranged)
            arranged.removeFromSuperview()
        }

        buttons.removeAll(keepingCapacity: true)
        for (index, pair) in zip(titles, symbols).enumerated() {
            let button = PPProDockItemControl(index: index, title: pair.0, symbol: pair.1)
            button.addTarget(self, action: #selector(didTapItem(_:)), for: .touchUpInside)
            buttons.append(button)
            itemsStack.addArrangedSubview(button)
        }

        let direction: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        semanticContentAttribute = direction
        itemsStack.semanticContentAttribute = direction
        accessibilityElements = buttons
        setNeedsLayout()
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        for (buttonIndex, button) in buttons.enumerated() {
            button.setDockSelected(buttonIndex == index, animated: animated)
        }
    }

    func setBadgeValue(_ value: String?, for index: Int) {
        guard buttons.indices.contains(index) else { return }
        buttons[index].setBadgeValue(value)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        // UITabBarController extends its bar through the home-indicator region.
        // The capsule ends at the safe-area boundary; the native bar's semantic
        // background continues beneath the home indicator.
        let bottomInset = min(bounds.height, window?.safeAreaInsets.bottom ?? safeAreaInsets.bottom)
        let contentBottom = max(0, bounds.height - bottomInset)
        let compact = contentBottom < 44
        let surfaceHeight = max(44, contentBottom - 2)
        let horizontalInset: CGFloat = bounds.width >= 700 ? 24 : 12
        let surfaceWidth = min(620, max(0, bounds.width - horizontalInset * 2))
        let surfaceX = (bounds.width - surfaceWidth) / 2
        let surfaceY = max(0, contentBottom - surfaceHeight - 1)

        shadowShell.frame = CGRect(x: surfaceX, y: surfaceY, width: surfaceWidth, height: surfaceHeight)
        materialSurface.frame = shadowShell.bounds
        buttons.forEach { $0.setCompact(compact) }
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
        shadowShell.layer.shadowColor = UIColor.ppShadow.cgColor
        materialSurface.layer.borderColor = UIColor.ppSeparator.withAlphaComponent(0.78).cgColor
        materialSurface.contentView.backgroundColor = UIColor.ppSurfaceElevated.withAlphaComponent(0.78)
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
    private let selectedSurface = UIView()
    private let contentStack = UIStackView()
    private let iconPlate = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let badgePill = UIView()
    private let badgeLabel = UILabel()
    private var iconWidth: NSLayoutConstraint!
    private var iconHeight: NSLayoutConstraint!
    private var compact = false

    override init(frame: CGRect) {
        index = 0
        title = ""
        symbol = "circle"
        super.init(frame: frame)
        configureControl()
    }

    init(index: Int, title: String, symbol: String) {
        self.index = index
        self.title = title
        self.symbol = symbol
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

        selectedSurface.backgroundColor = UIColor.ppPrimaryShiner
        selectedSurface.layer.cornerRadius = 16
        selectedSurface.layer.cornerCurve = .continuous
        selectedSurface.isUserInteractionEnabled = false
        selectedSurface.alpha = 0
        selectedSurface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(selectedSurface)

        iconPlate.backgroundColor = .clear
        iconPlate.layer.cornerRadius = 8
        iconPlate.layer.cornerCurve = .continuous
        iconPlate.translatesAutoresizingMaskIntoConstraints = false
        iconPlate.addSubview(iconView)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWidth = iconView.widthAnchor.constraint(equalToConstant: 18)
        iconHeight = iconView.heightAnchor.constraint(equalToConstant: 18)
        NSLayoutConstraint.activate([
            iconPlate.widthAnchor.constraint(equalToConstant: 24),
            iconPlate.heightAnchor.constraint(equalToConstant: 24),
            iconView.centerXAnchor.constraint(equalTo: iconPlate.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconPlate.centerYAnchor),
            iconWidth,
            iconHeight
        ])

        contentStack.axis = .vertical
        contentStack.alignment = .center
        contentStack.distribution = .fill
        contentStack.spacing = 1
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(iconPlate)

        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.72
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contentStack.addArrangedSubview(titleLabel)
        addSubview(contentStack)

        badgePill.backgroundColor = UIColor.ppPrimary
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
            selectedSurface.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            selectedSurface.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            selectedSurface.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            selectedSurface.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            badgePill.heightAnchor.constraint(equalToConstant: 15),
            badgePill.widthAnchor.constraint(greaterThanOrEqualToConstant: 15),
            badgePill.topAnchor.constraint(equalTo: iconPlate.topAnchor, constant: -3),
            badgePill.trailingAnchor.constraint(equalTo: iconPlate.trailingAnchor, constant: 7),

            badgeLabel.leadingAnchor.constraint(equalTo: badgePill.leadingAnchor, constant: 4),
            badgeLabel.trailingAnchor.constraint(equalTo: badgePill.trailingAnchor, constant: -4),
            badgeLabel.topAnchor.constraint(equalTo: badgePill.topAnchor),
            badgeLabel.bottomAnchor.constraint(equalTo: badgePill.bottomAnchor)
        ])
        applyDockSelection(false)
    }

    func updateTitle(_ value: String) {
        title = value
        titleLabel.text = value
        accessibilityLabel = value
        accessibilityIdentifier = "pro.rootTab.\(index)"
        applyTypography()
    }

    func setBadgeValue(_ value: String?) {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        badgeLabel.text = normalized
        badgePill.isHidden = normalized?.isEmpty != false
        accessibilityValue = normalized
    }

    func setCompact(_ value: Bool) {
        guard compact != value else { return }
        compact = value
        titleLabel.isHidden = value
        iconWidth.constant = value ? 20 : 18
        iconHeight.constant = value ? 20 : 18
        contentStack.spacing = value ? 0 : 1
        setNeedsLayout()
    }

    func setDockSelected(_ selected: Bool, animated: Bool) {
        guard isSelected != selected else { return }
        isSelected = selected
        accessibilityTraits = selected ? [.button, .selected] : .button
        applyDockSelection(selected, animated: animated)
    }

    private func applyTypography() {
        let baseFont = isSelected ? Styling.fontBold(10) : Styling.fontMedium(10)
        titleLabel.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: baseFont,
            compatibleWith: traitCollection
        )
    }

    private func applyDockSelection(_ selected: Bool, animated: Bool = false) {
        let changes = {
            self.selectedSurface.alpha = selected ? 1 : 0
            self.iconPlate.backgroundColor = selected ? UIColor.ppPrimary : .clear
            self.iconView.tintColor = selected ? .white : UIColor.ppTextSecondary
            self.titleLabel.textColor = selected ? UIColor.ppTextPrimary : UIColor.ppTextSecondary
            self.iconView.image = UIImage(
                systemName: self.symbol,
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: 17,
                    weight: selected ? .semibold : .medium
                )
            )
            self.applyTypography()
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.22,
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

    override var isHighlighted: Bool {
        didSet {
            let scale: CGFloat = isHighlighted ? 0.96 : 1
            UIView.animate(
                withDuration: UIAccessibility.isReduceMotionEnabled ? 0.01 : 0.12,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyDockSelection(isSelected)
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


// MARK: - Surface-backed tab host
//
// Embeds a store-driven surface owned by the dashboard's
// `PPProCommandCenterSurfaceController`, so a tab lists only what Objective-C
// actually granted.
//
// Reaching the surface: `AdminDashboardViewController` holds it on its private
// `commandCenterSurfaceController` property, installed in that controller's
// `viewDidLoad`. Tab 0 is selected at build time, so the surface exists well
// before another tab can be tapped; the embed is retried on every appearance in
// case of a different ordering. If it is ever unreachable this shows the existing
// locked copy rather than an ungated list — fail closed.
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
        guard let dashboard = dashboardProvider?() as? NSObject,
              dashboard.responds(to: Selector(("commandCenterSurfaceController"))),
              let surface = dashboard.value(forKey: "commandCenterSurfaceController")
                  as? PPProCommandCenterSurfaceController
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
