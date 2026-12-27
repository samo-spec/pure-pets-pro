//
//  PPDriverCockpitView.swift
//  PurePetsPro
//
//  Two-surface delivery driver cockpit (Docket List <-> Stop-First Details +
//  Compact Confirmation Sheet) matching Pure Pets Pro Android's exact
//  accept-to-complete workflow and stage-tinted UI pattern, powered by the
//  shared PPProSlideActionButton.
//

import SwiftUI
import UIKit

// MARK: - Labels & Semantic Tints

func ppActionTitle(_ code: String) -> String {
    ppDriverText("DriverCockpit_Action_\(code)")
}

func ppDriverActionButtonTitle(_ action: PPDriverTaskAction) -> String {
    if let key = PPDriverTask.reviewButtonTitleKey(for: action.code) {
        return ppDriverText(key)
    }
    return ppActionTitle(action.code)
}

func ppActionConsequence(_ action: PPDriverTaskAction, task: PPDriverTask) -> String {
    if let key = task.dispatchRecoveryKey { return ppDriverText(key) }
    if action.code == "CONFIRM_PAYMENT", let amount = task.cash?.amount {
        return ppDriverFormat("DriverCockpit_Consequence_CONFIRM_PAYMENT_Format", ppDriverMoney(amount, currency: task.cash?.currency ?? ""))
    }
    return ppDriverText("DriverCockpit_Consequence_\(action.code)")
}

func ppStatusText(_ status: String) -> String {
    let known: Set<String> = ["delivery_requested", "accepted_by_company", "offered", "delivery_assigned",
                              "awaiting_handover", "assigned_to_driver", "handed_over", "picked_up", "in_transit",
                              "delivered", "payment_pending", "payment_confirmed", "completed", "cancelled",
                              "failed", "returned", "rejected", "expired", "customer_unavailable",
                              "address_issue", "payment_issue", "return_required", "returning"]
    return ppDriverText(known.contains(status) ? "DriverCockpit_Status_\(status)" : "DriverCockpit_Status_unknown")
}

func ppDriverStatusDisplay(_ task: PPDriverTask) -> String {
    if let key = task.driverStatusKey {
        return ppDriverText(key)
    }
    return ppStatusText(task.status)
}

func ppOrderTitle(_ task: PPDriverTask) -> String {
    task.orderNumber.isEmpty
        ? ppDriverText("DriverCockpit_Delivery_Generic")
        : ppDriverFormat("DriverCockpit_Order_Format", ppDriverIsolated("#\(task.orderNumber)"))
}

func ppDriverStageTint(actionCode: String, colorScheme: ColorScheme) -> Color {
    let isDark = colorScheme == .dark
    switch actionCode {
    case "COMPLETE":
        return isDark
            ? Color(red: 0x56 / 255.0, green: 0xC8 / 255.0, blue: 0x7D / 255.0)
            : AdminSurface.emerald
    case "HANDOVER_WAIT":
        return isDark
            ? Color(red: 0x9B / 255.0, green: 0xAF / 255.0, blue: 0xC8 / 255.0)
            : Color(red: 0x55 / 255.0, green: 0x66 / 255.0, blue: 0x7C / 255.0)
    default:
        return AdminSurface.primary
    }
}

func ppDriverTaskTint(_ task: PPDriverTask, colorScheme: ColorScheme) -> Color {
    if task.tripClosed {
        return AdminSurface.secondaryText
    }
    if task.dispatchRecoveryKey != nil { return AdminSurface.amber }
    if task.awaitsStoreHandover {
        return ppDriverStageTint(actionCode: "HANDOVER_WAIT", colorScheme: colorScheme)
    }
    if let code = task.primaryAction?.code {
        return ppDriverStageTint(actionCode: code, colorScheme: colorScheme)
    }
    return AdminSurface.primary
}

private func ppReasonText(_ reason: String) -> String {
    let known: Set<String> = ["ACCOUNT_NOT_ACTIVE", "ASSIGNMENTS_PAUSED", "OFFLINE", "PRESENCE_STALE",
                              "ON_BREAK", "OFF_SHIFT", "CAPACITY_EXCEEDED"]
    return known.contains(reason) ? ppDriverText("DriverCockpit_Reason_\(reason)") : ""
}

func ppDriverRestrictionText(_ reason: String) -> String {
    let known: Set<String> = ["WORKFORCE_DRIVER_GRANT_REQUIRED", "OFFICIAL_DELIVERY_GRANT_REQUIRED", "ROLE_NOT_RECOGNIZED"]
    return ppDriverText(known.contains(reason) ? "DriverCockpit_Restricted_\(reason)" : "DriverCockpit_NoWorkspace_Body")
}

private func ppContextTitle(_ context: PPDriverContext) -> String {
    if context.kind == .officialDriver { return ppDriverText("DriverCockpit_Context_Official") }
    let name = context.companyName.isEmpty ? context.companyID : context.companyName
    return ppDriverFormat("DriverCockpit_Context_Partner_Format", ppDriverIsolated(name))
}

private func ppTimeText(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: Language.currentLanguageCode())
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return ppDriverIsolated(formatter.string(from: date))
}

private func ppPhoneURL(_ phone: String) -> URL? {
    var digits = ""
    for character in ppDriverASCIIDigits(phone) where character.isNumber || (character == "+" && digits.isEmpty) {
        digits.append(character)
    }
    return digits.count >= 6 ? URL(string: "tel:\(digits)") : nil
}

private func ppMapsURL(_ address: PPDriverAddress) -> URL? {
    guard !address.mapQuery.isEmpty else { return nil }
    var components = URLComponents(string: "https://maps.apple.com/")
    components?.queryItems = [URLQueryItem(name: "daddr", value: address.mapQuery),
                              URLQueryItem(name: "dirflg", value: "d")]
    return components?.url
}

// MARK: - Button styles

struct PPDriverPrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true
    var tint: Color = AdminSurface.primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AdminType.headlineBold)
            .foregroundStyle(enabled ? Color.white : AdminSurface.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, AdminSpacing.base)
            .background(
                RoundedRectangle(cornerRadius: AdminRadius.button, style: .continuous)
                    .fill(enabled ? tint : AdminSurface.control)
            )
            .opacity(configuration.isPressed ? 0.86 : 1)
            .contentShape(RoundedRectangle(cornerRadius: AdminRadius.button, style: .continuous))
    }
}

private struct PPDriverSecondaryButtonStyle: ButtonStyle {
    var tint: Color = AdminSurface.primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AdminType.calloutBold)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.comfortable)
            .padding(.horizontal, AdminSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.16 : 0.09))
            )
            .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
    }
}

// MARK: - Cockpit

/// One confirmed-state availability interaction for Home and the cockpit.
/// It never enables an account or overrides the dispatcher's assignment pause.
struct PPDriverAvailabilityControl: View {
    @ObservedObject var store: PPDriverCockpitStore
    @State private var confirmsGoingOffline = false

    private var online: Bool { store.availability?.online == true }
    private var isBusy: Bool { store.isSubmitting || store.isVerifying }
    private var statusKey: String {
        if case .noWorkspace = store.phase { return "DriverAvailability_AccessRequired" }
        guard store.availability != nil, !store.isStale else { return "DriverCockpit_Presence_Unknown" }
        return online ? "DriverCockpit_Presence_Online" : "DriverCockpit_Presence_Offline"
    }
    private var hint: String {
        if case .noWorkspace(let reason) = store.phase { return ppDriverRestrictionText(reason) }
        guard let availability = store.availability, !store.isStale else {
            return ppDriverText("DriverCockpit_Presence_Unavailable")
        }
        if let reason = availability.readinessReasons.first(where: { $0 != "OFFLINE" }) {
            let text = ppReasonText(reason)
            return text.isEmpty ? ppDriverText("DriverAvailability_RestrictedHint") : text
        }
        return ppDriverText(online ? "DriverAvailability_OnlineHint" : "DriverAvailability_OfflineHint")
    }
    private var statusTint: Color {
        guard let availability = store.availability, !store.isStale else { return AdminSurface.amber }
        if availability.readinessReasons.contains(where: { $0 != "OFFLINE" }) { return AdminSurface.amber }
        return online ? AdminSurface.emerald : AdminSurface.secondaryText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.md) {
            HStack(alignment: .top, spacing: AdminSpacing.md) {
                Image(systemName: online ? "antenna.radiowaves.left.and.right" : "power")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(statusTint)
                    .frame(width: 44, height: 44)
                    .background(statusTint.opacity(0.1), in: RoundedRectangle(cornerRadius: AdminRadius.medium))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ppDriverText("DriverAvailability_Title"))
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)
                    Text(ppDriverText(statusKey))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                    Text(hint)
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }

            if store.selectedContext != nil && !store.isStale {
                Label(ppDriverText(store.canSelfAcceptOrders ? "Delivery_Driver_Acceptance_Self" : "Delivery_Driver_Acceptance_Assigned"),
                      systemImage: "lock.shield")
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("driver.acceptance.mode")
            }

            Button {
                if online && (store.availability?.activeDeliveryCount ?? 0) > 0 {
                    confirmsGoingOffline = true
                } else {
                    store.setOnline(!online)
                }
            } label: {
                HStack(spacing: AdminSpacing.sm) {
                    if isBusy {
                        ProgressView().tint(AdminSurface.primary)
                    } else {
                        Image(systemName: online ? "pause.circle" : "power")
                    }
                    Text(ppDriverText(isBusy ? "DriverAvailability_Updating"
                                      : (online ? "DriverCockpit_Presence_GoOffline" : "DriverCockpit_Presence_GoOnline")))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(AdminType.calloutBold)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AdminSpacing.base)
                .padding(.vertical, AdminSpacing.md)
                .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.comfortable)
                .foregroundStyle(AdminSurface.primary)
                .background(AdminSurface.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: AdminRadius.button))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!store.canChangeAvailability)
            .opacity(store.canChangeAvailability || isBusy ? 1 : 0.5)
            .accessibilityIdentifier("driver.availability.toggle")
            .accessibilityValue(ppDriverText(statusKey))
            .accessibilityHint(ppDriverText("DriverCockpit_Presence_Accessibility"))

            if store.isStale || store.availability == nil {
                Button {
                    if store.selectedContext == nil { store.resolveContexts() }
                    else { store.refreshAvailability() }
                } label: {
                    Label(ppDriverText("DriverAvailability_CheckStatus"), systemImage: "arrow.clockwise")
                        .font(AdminType.calloutBold)
                        .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.minimum)
                }
                .foregroundStyle(AdminSurface.primary)
                .disabled(store.isSubmitting || store.isRefreshing || store.isResolvingContexts)
            }
        }
        .padding(AdminSpacing.base)
        .background(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).fill(AdminSurface.card))
        .overlay(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.5))
        .alert(ppDriverText("DriverCockpit_Offline_Confirm_Title"), isPresented: $confirmsGoingOffline) {
            Button(ppDriverText("DriverCockpit_Cancel"), role: .cancel) {}
            Button(ppDriverText("DriverCockpit_Offline_Confirm_Action")) { store.setOnline(false) }
        } message: {
            Text(ppDriverText("DriverCockpit_Offline_Confirm_Body"))
        }
    }
}

private struct PPDriverRouteSnapshot: Identifiable {
    let id = UUID()
    let task: PPDriverTask
    let contextID: String
}

private struct PPDriverCurrentRoute: View {
    @ObservedObject var store: PPDriverCockpitStore
    let route: PPDriverRouteSnapshot
    let onClose: @Sendable @MainActor () -> Void

    var body: some View {
        let current = store.canPresent(route.task, contextID: route.contextID)
        ZStack {
            if current {
                PPInAppRouteModalView(task: route.task, onClose: onClose)
            } else {
                AdminSurface.background.ignoresSafeArea()
            }
        }
        .onChange(of: current, initial: true) { _, allowed in
            if !allowed { onClose() }
        }
        .onAppear { store.setRouteVisible(true) }
        .onDisappear { store.setRouteVisible(false) }
    }
}

struct PPDriverCockpitView: View {
    @ObservedObject var store: PPDriverCockpitStore
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedLane: PPDriverLane = .active
    @State private var selectedTaskKey: String?
    @State private var confirmation: PPDriverConfirmation?
    @State private var showsContextChooser = false
    @State private var activeRouteTask: PPDriverRouteSnapshot?

    private var layoutDirection: LayoutDirection { Language.isRTL() ? .rightToLeft : .leftToRight }

    private var selectedTask: PPDriverTask? {
        guard let key = selectedTaskKey else { return nil }
        return store.activeTasks.first(where: { $0.id == key })
            ?? store.offers.first(where: { $0.id == key })
            ?? store.history.first(where: { $0.id == key })
    }

    private var detailTargetTask: PPDriverTask? {
        selectedTaskKey != nil ? selectedTask : store.focusedTask
    }

    private var isShowingDetails: Bool {
        store.phase == .ready && selectedTaskKey != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if isShowingDetails {
                detailsHeader
            } else {
                header
            }
            Rectangle().fill(AdminSurface.hairline).frame(height: 0.5)
            content
        }
        .background(AdminSurface.background.ignoresSafeArea())
        .environment(\.layoutDirection, layoutDirection)
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
        .onChange(of: store.canSelfAcceptOrders) { _, allowed in
            if !allowed && selectedLane == .available {
                selectedLane = .active
            }
        }
        .onChange(of: store.selectedContext?.id) { _, _ in
            confirmation = nil
            activeRouteTask = nil
            selectedTaskKey = nil
            selectedLane = .active
        }
        .onChange(of: store.notificationFocus, initial: true) { _, focus in
            guard let focus else { return }
            defer { store.consumeNotificationFocus(focus.token) }
            guard focus.contextID == store.selectedContext?.id, store.phase == .ready,
                  store.focusedTask?.id == focus.taskKey, focus.mine || store.canSelfAcceptOrders else { return }
            confirmation = nil
            activeRouteTask = nil
            showsContextChooser = false
            selectedLane = focus.mine ? .active : .available
            selectedTaskKey = focus.taskKey
        }
        .onChange(of: confirmation?.isCurrent(in: store) ?? true) { _, current in
            if !current { confirmation = nil }
        }
        .sheet(item: $confirmation) { request in
            if request.isCurrent(in: store) {
                PPDriverConfirmSheet(task: request.task, action: request.action) { inputs in
                    store.perform(request.action, on: request.task, inputs: inputs, contextID: request.contextID)
                }
                .environment(\.layoutDirection, layoutDirection)
            }
        }
        .sheet(isPresented: $showsContextChooser) {
            contextChooserSheet
                .environment(\.layoutDirection, layoutDirection)
        }
        .fullScreenCover(item: $activeRouteTask) { route in
            PPDriverCurrentRoute(store: store, route: route) { activeRouteTask = nil }
                .environment(\.layoutDirection, layoutDirection)
        }
    }

    // MARK: Headers

    private var header: some View {
        HStack(spacing: AdminSpacing.sm) {
            Button(action: onClose) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(AdminSurface.primaryText)
            .accessibilityLabel(ppDriverText("DriverCockpit_Back"))

            VStack(alignment: .leading, spacing: 2) {
                Text(ppDriverText("DriverCockpit_Title"))
                    .font(AdminType.headline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .accessibilityAddTraits(.isHeader)
                if let context = store.selectedContext {
                    Text(ppContextTitle(context))
                        .font(AdminType.caption1)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if store.contexts.count > 1 && store.phase == .ready {
                Button { showsContextChooser = true } label: {
                    Image(systemName: "arrow.left.arrow.right.circle")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                        .contentShape(Rectangle())
                }
                .disabled(!store.canSwitchContext)
                .accessibilityLabel(ppDriverText("DriverCockpit_SwitchWorkspace"))
            }

            refreshButton
        }
        .foregroundStyle(AdminSurface.primary)
        .padding(.horizontal, AdminSpacing.sm)
        .padding(.vertical, AdminSpacing.xs)
        .background(AdminSurface.surface)
    }

    private var detailsHeader: some View {
        HStack(spacing: AdminSpacing.sm) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    selectedTaskKey = nil
                }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(AdminSurface.primaryText)
            .accessibilityLabel(ppDriverText("DriverCockpit_ReturnToList"))

            VStack(alignment: .leading, spacing: 2) {
                Text(ppDriverText("DriverCockpit_Details_Title"))
                    .font(AdminType.headline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .accessibilityAddTraits(.isHeader)
                if let task = selectedTask {
                    Text(task.shortOrderCode)
                        .font(AdminType.caption1Bold)
                        .monospacedDigit()
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            refreshButton
        }
        .foregroundStyle(AdminSurface.primary)
        .padding(.horizontal, AdminSpacing.sm)
        .padding(.vertical, AdminSpacing.xs)
        .background(AdminSurface.surface)
    }

    private var refreshButton: some View {
        Button { store.refresh() } label: {
            Group {
                if store.isRefreshing {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
            .contentShape(Rectangle())
        }
        .disabled(store.isRefreshing || store.phase != .ready)
        .accessibilityLabel(ppDriverText("DriverCockpit_Refresh"))
    }

    // MARK: Content

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AdminSpacing.base) {
                switch store.phase {
                case .resolving:
                    loadingCard
                case .signedOut:
                    messageCard(symbol: "person.crop.circle.badge.exclamationmark",
                                title: ppDriverText("DriverCockpit_SignedOut_Title"),
                                body: ppDriverText("DriverCockpit_SignedOut_Body"),
                                action: nil)
                case .noWorkspace(let reason):
                    if let notice = store.notice { noticeBanner(notice) }
                    if reason.isEmpty {
                        messageCard(symbol: "person.crop.circle.badge.questionmark",
                                    title: ppDriverText("DriverCockpit_NoWorkspace_Title"),
                                    body: ppDriverRestrictionText(reason),
                                    action: (ppDriverText("DriverCockpit_CheckAgain"), { store.resolveContexts() }))
                    } else {
                        PPDriverAvailabilityControl(store: store)
                    }
                case .accessEnded:
                    messageCard(symbol: "lock.shield",
                                title: ppDriverText("DriverCockpit_AccessEnded_Title"),
                                body: ppDriverText("DriverCockpit_AccessEnded_Body"),
                                action: (ppDriverText("DriverCockpit_CheckAgain"), { store.resolveContexts() }))
                case .loadFailed:
                    if let notice = store.notice { noticeBanner(notice) }
                    messageCard(symbol: "wifi.exclamationmark",
                                title: ppDriverText("DriverCockpit_LoadFailed_Title"),
                                body: ppDriverText("DriverCockpit_LoadFailed_Body"),
                                action: (ppDriverText("DriverCockpit_CheckAgain"), { store.resolveContexts() }))
                case .choosingContext:
                    contextChoices
                case .ready:
                    if isShowingDetails {
                        detailsContent
                    } else {
                        docketContent
                    }
                }
            }
            .padding(.horizontal, AdminSpacing.screenMargin)
            .padding(.vertical, AdminSpacing.base)
        }
        .safeAreaInset(edge: .bottom) {
            if isShowingDetails && hasDockContent {
                dock
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .bottom).combined(with: .opacity)
                    ))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84), value: isShowingDetails)
    }

    // MARK: Surface 1 — Docket List

    @ViewBuilder
    private var docketContent: some View {
        if let notice = store.notice {
            noticeBanner(notice)
        }
        syncLine
        if store.uncertainCommand != nil {
            uncertainRecoveryCard
        }
        PPDriverAvailabilityControl(store: store)
        laneSelector

        switch selectedLane {
        case .active:
            if store.activeTasks.isEmpty && !store.canLoadMoreActive { idleCard }
            ForEach(store.activeTasks) { task in
                taskTicketCard(task)
            }
            if store.canLoadMoreActive { loadMorePartnerButton(offers: false) }
        case .completed:
            if !store.historyLoaded {
                loadingCard
            } else if store.history.isEmpty {
                messageCard(symbol: "checkmark.seal",
                            title: ppDriverText("DriverCockpit_Empty_Completed_Title"),
                            body: ppDriverText("DriverCockpit_Empty_Completed_Body"),
                            action: nil)
            } else {
                ForEach(store.history) { task in
                    taskTicketCard(task)
                }
            }
        case .available:
            if store.offersFailed || store.isStale {
                messageCard(symbol: "wifi.exclamationmark",
                            title: ppDriverText("ProDispatch_OffersFailed"),
                            body: ppDriverText("ProDispatch_OffersRetry"),
                            action: (ppDriverText("ProPickup_Retry"), { store.refresh() }))
            } else if store.offers.isEmpty && store.partnerOfferCursor == nil {
                messageCard(symbol: "tray",
                            title: ppDriverText("DriverCockpit_Empty_Available_Title"),
                            body: ppDriverText("DriverCockpit_Empty_Available_Body"),
                            action: nil)
            } else {
                ForEach(store.offers) { task in
                    taskTicketCard(task)
                }
                if store.partnerOfferCursor != nil { loadMorePartnerButton(offers: true) }
            }
        }
    }

    private func loadMorePartnerButton(offers: Bool) -> some View {
        Button { store.loadMorePartnerTasks(offersOnly: offers) } label: {
            HStack {
                if store.isLoadingMoreActive { ProgressView() }
                Text(ppDriverText(offers ? "ProDispatch_MoreOffers" : "DriverCockpit_LoadMoreAssigned"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(PPDriverSecondaryButtonStyle())
        .disabled(store.isLoadingMoreActive || store.isRefreshing || !store.canSwitchContext)
    }

    private var visibleLanes: [PPDriverLane] {
        store.canSelfAcceptOrders ? [.active, .completed, .available] : [.active, .completed]
    }

    private func laneCount(for lane: PPDriverLane) -> Int {
        switch lane {
        case .active: return store.activeTasks.count
        case .completed: return store.history.count
        case .available: return store.offers.count
        }
    }

    private var laneSelector: some View {
        HStack(spacing: AdminSpacing.xs) {
            ForEach(visibleLanes) { lane in
                let isSelected = selectedLane == lane
                let count = laneCount(for: lane)
                let labelText = (lane == .completed && !store.historyLoaded)
                    ? ppDriverText(lane.titleKey)
                    : ppDriverFormat("DriverCockpit_Lane_Count_Format", ppDriverText(lane.titleKey), count)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    selectedLane = lane
                    if lane == .completed && !store.historyLoaded {
                        store.loadHistory()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(labelText)
                            .font(isSelected ? AdminType.footnoteBold : AdminType.footnote)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if lane == .available && !store.offers.isEmpty {
                            Circle()
                                .fill(isSelected ? Color.white : AdminSurface.primary)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(isSelected ? Color.white : AdminSurface.primaryText)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, AdminSpacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .fill(isSelected ? AdminSurface.primary : AdminSurface.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .stroke(isSelected ? Color.clear : AdminSurface.hairline, lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }

    private var uncertainRecoveryCard: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.sm) {
            Label(ppDriverText(store.unconfirmedKey), systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .font(AdminType.subheadlineBold)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button { store.retryUncertainCommand() } label: {
                Text(ppDriverText("DriverCockpit_RetrySafely"))
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: store.canRetryUncertain))
            .disabled(!store.canRetryUncertain)
            Button(ppDriverText("DriverCockpit_CheckLatest")) { store.checkUncertainCommandStatus() }
                .buttonStyle(PPDriverSecondaryButtonStyle())
                .disabled(!store.canRetryUncertain)
        }
        .padding(AdminSpacing.base)
        .background(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).fill(AdminSurface.card))
        .overlay(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).stroke(AdminSurface.amber.opacity(0.45), lineWidth: 1))
    }

    private func taskTicketCard(_ task: PPDriverTask) -> some View {
        let stageTint = ppDriverTaskTint(task, colorScheme: colorScheme)
        return VStack(alignment: .leading, spacing: AdminSpacing.md) {
            // Top bar: Order code + Status badge
            HStack(alignment: .center, spacing: AdminSpacing.sm) {
                Text(task.shortOrderCode)
                    .font(AdminType.caption1Bold)
                    .monospacedDigit()
                    .foregroundStyle(AdminSurface.primaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AdminSurface.backgroundSecondary))

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Circle()
                        .fill(stageTint)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(ppDriverStatusDisplay(task))
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(stageTint)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(stageTint.opacity(0.12)))
            }

            // Stop anchor block
            VStack(alignment: .leading, spacing: 4) {
                Text(task.activeStopHeadline)
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(task.ticketMetaLine)
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 4-step static connected journey rail
            PPDriverCellJourney(phases: task.visiblePhases, accentTint: stageTint)

            // Details trigger
            Button {
                openTaskDetails(task)
            } label: {
                HStack(spacing: 6) {
                    Text(ppDriverText("DriverCockpit_Details"))
                        .font(AdminType.calloutBold)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 12, weight: .bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(AdminSurface.primary)
                .padding(.horizontal, AdminSpacing.md)
                .frame(minHeight: 40)
                .background(
                    RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                        .fill(AdminSurface.primary.opacity(0.08))
                )
                .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint(ppDriverText("DriverCockpit_Row_Hint"))

            // Inline next-step control (slide for CLAIM/START_TRANSIT, tap->confirm for PICK_UP/DELIVER/CONFIRM_PAYMENT/COMPLETE)
            if !task.tripClosed {
                inlineNextControl(for: task)
            }
        }
        .padding(AdminSpacing.base)
        .background(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).fill(AdminSurface.card))
        .overlay(
            RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous)
                .stroke(AdminSurface.hairline, lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func inlineNextControl(for task: PPDriverTask) -> some View {
        if store.isCommandInFlight {
            Button {} label: {
                HStack(spacing: AdminSpacing.sm) {
                    ProgressView().tint(.white)
                    Text(ppDriverText("DriverCockpit_Notice_Waiting"))
                }
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: false))
            .disabled(true)
        } else if let key = task.dispatchRecoveryKey {
            Label(ppDriverText(key), systemImage: "info.circle")
                .font(AdminType.subheadline)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if task.awaitsStoreHandover {
            let slateTint = ppDriverStageTint(actionCode: "HANDOVER_WAIT", colorScheme: colorScheme)
            Button { store.refresh() } label: {
                HStack(spacing: AdminSpacing.sm) {
                    if store.isRefreshing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(ppDriverText(store.isRefreshing
                                      ? "DriverCockpit_Handover_Checking"
                                      : "DriverCockpit_Handover_Check"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: !store.isRefreshing, tint: slateTint))
            .disabled(store.isRefreshing)
        } else if let action = task.primaryAction {
            if let blockKey = ppDriverActionBlockKey(action, task: task, canSelfAcceptOrders: store.canSelfAcceptOrders) {
                Label(ppDriverText(blockKey), systemImage: "info.circle")
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AdminSpacing.sm)
                    .background(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous).fill(AdminSurface.backgroundSecondary))
            } else if PPDriverTask.usesSlideForAction(action.code) {
                let stageTint = ppDriverStageTint(actionCode: action.code, colorScheme: colorScheme)
                PPProSlideActionButton(
                    actionID: "\(task.id)-\(action.code)-\(task.revision)",
                    title: ppActionTitle(action.code),
                    tint: stageTint,
                    isBusy: store.isSubmitting || store.isVerifying,
                    isEnabled: store.canPerformCurrentAction(action, on: task),
                    onSlideComplete: {
                        guard store.canPerformCurrentAction(action, on: task) else { return false }
                        store.focus(on: task)
                        store.perform(action, on: task)
                        return true
                    }
                )
            } else {
                let stageTint = ppDriverStageTint(actionCode: action.code, colorScheme: colorScheme)
                let canPerform = store.canPerformCurrentAction(action, on: task)
                Button {
                    store.focus(on: task)
                    confirmation = PPDriverConfirmation(task: task, action: action, contextID: store.selectedContext?.id)
                } label: {
                    VStack(spacing: 2) {
                        Text(ppDriverActionButtonTitle(action))
                        Text(ppActionConsequence(action, task: task))
                            .font(AdminType.caption1)
                            .opacity(0.9)
                            .lineLimit(2)
                    }
                    .padding(.vertical, AdminSpacing.xs)
                }
                .buttonStyle(PPDriverPrimaryButtonStyle(enabled: canPerform, tint: stageTint))
                .disabled(!canPerform)
                .accessibilityLabel(ppDriverActionButtonTitle(action))
                .accessibilityHint(ppActionConsequence(action, task: task))
            }
        }
    }

    private func openTaskDetails(_ task: PPDriverTask) {
        store.focus(on: task)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            selectedTaskKey = task.id
        }
    }

    // MARK: Surface 2 — Stop-First Delivery Details

    @ViewBuilder
    private var detailsContent: some View {
        if let notice = store.notice {
            noticeBanner(notice)
        }
        syncLine
        if let task = selectedTask {
            PPDriverMissionCard(task: task, dispatchPhone: store.dispatchPhone,
                                canOpenRoute: store.canPresent(task, contextID: store.selectedContext?.id)) { routeTask in
                guard let contextID = store.selectedContext?.id,
                      store.canPresent(routeTask, contextID: contextID) else { return }
                activeRouteTask = PPDriverRouteSnapshot(task: routeTask, contextID: contextID)
            }
            .id("\(task.id)|\(task.status)|\(task.revision)")
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: task.status)
        } else {
            messageCard(symbol: "checkmark.circle",
                        title: ppDriverText("DriverCockpit_Unavailable_Title"),
                        body: ppDriverText("DriverCockpit_Unavailable_Body"),
                        action: (ppDriverText("DriverCockpit_ReturnToList"), { selectedTaskKey = nil }))
        }
    }

    // MARK: Sync & States

    private var syncLine: some View {
        let text: String
        if let date = store.lastConfirmedAt {
            text = ppDriverFormat(store.isStale ? "DriverCockpit_Sync_Stale_Format" : "DriverCockpit_Sync_Updated_Format", ppTimeText(date))
        } else {
            text = ppDriverText(store.isRefreshing ? "DriverCockpit_Loading_Tasks" : "DriverCockpit_Sync_Never")
        }
        return Label(text, systemImage: store.isStale ? "exclamationmark.arrow.triangle.2.circlepath" : "checkmark.circle")
            .font(AdminType.caption1)
            .foregroundStyle(store.isStale ? AdminSurface.amber : AdminSurface.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loadingCard: some View {
        HStack(spacing: AdminSpacing.md) {
            ProgressView()
            Text(ppDriverText("DriverCockpit_Loading"))
                .font(AdminType.body)
                .foregroundStyle(AdminSurface.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .accessibilityElement(children: .combine)
    }

    private var idleCard: some View {
        let availability = store.availability
        let paused = availability?.assignmentsPaused ?? false
        let online = availability?.online ?? false
        let titleKey = paused ? "DriverCockpit_Idle_Paused_Title" : (online ? "DriverCockpit_Empty_Active_Title" : "DriverCockpit_Idle_Offline_Title")
        let bodyKey = paused ? "DriverCockpit_Idle_Paused_Body" : (online ? "DriverCockpit_Empty_Active_Body" : "DriverCockpit_Idle_Offline_Body")
        return VStack(alignment: .leading, spacing: AdminSpacing.sm) {
            Image(systemName: paused ? "pause.circle" : (online ? "checkmark.seal" : "moon.zzz"))
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(paused ? AdminSurface.amber : AdminSurface.primary)
                .accessibilityHidden(true)
            Text(ppDriverText(titleKey))
                .font(AdminType.title3)
                .foregroundStyle(AdminSurface.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(ppDriverText(bodyKey))
                .font(AdminType.body)
                .foregroundStyle(AdminSurface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AdminSpacing.lg)
        .background(RoundedRectangle(cornerRadius: AdminRadius.hero, style: .continuous).fill(AdminSurface.card))
        .accessibilityElement(children: .combine)
    }

    private func messageCard(symbol: String, title: String, body: String, action: (String, () -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: AdminSpacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(AdminSurface.primary)
                .accessibilityHidden(true)
            Text(title)
                .font(AdminType.title3)
                .foregroundStyle(AdminSurface.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(body)
                .font(AdminType.body)
                .foregroundStyle(AdminSurface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(PPDriverSecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AdminSpacing.lg)
        .background(RoundedRectangle(cornerRadius: AdminRadius.hero, style: .continuous).fill(AdminSurface.card))
    }

    private func noticeBanner(_ notice: PPDriverNotice) -> some View {
        let tint: Color
        let symbol: String
        switch notice.tone {
        case .info: tint = AdminSurface.primary; symbol = "hourglass"
        case .success: tint = AdminSurface.emerald; symbol = "checkmark.circle.fill"
        case .warning: tint = AdminSurface.amber; symbol = "exclamationmark.triangle.fill"
        case .error: tint = AdminSurface.crimson; symbol = "xmark.octagon.fill"
        }
        return HStack(alignment: .top, spacing: AdminSpacing.sm) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(notice.text)
                .font(AdminType.subheadlineBold)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if notice.tone != .info {
                Button { store.dismissNotice() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(AdminSurface.secondaryText)
                .accessibilityLabel(ppDriverText("DriverCockpit_Dismiss"))
            }
        }
        .padding(.leading, AdminSpacing.md)
        .padding(.vertical, AdminSpacing.xs)
        .background(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous).fill(tint.opacity(0.1)))
        .accessibilityElement(children: .contain)
    }

    // MARK: Contexts

    private var contextChoices: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.md) {
            Text(ppDriverText("DriverCockpit_ChooseWorkspace_Title"))
                .font(AdminType.title3)
                .foregroundStyle(AdminSurface.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(ppDriverText("DriverCockpit_ChooseWorkspace_Body"))
                .font(AdminType.body)
                .foregroundStyle(AdminSurface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(store.contexts) { context in
                Button { store.select(context) } label: { contextRow(context) }
                    .buttonStyle(.plain)
            }
        }
    }

    private var contextChooserSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AdminSpacing.md) {
                    Text(ppDriverText("DriverCockpit_ChooseWorkspace_Body"))
                        .font(AdminType.body)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(store.contexts) { context in
                        Button {
                            showsContextChooser = false
                            store.select(context)
                        } label: { contextRow(context) }
                        .buttonStyle(.plain)
                        .disabled(!store.canSwitchContext)
                    }
                }
                .padding(AdminSpacing.screenMargin)
            }
            .background(AdminSurface.background)
            .navigationTitle(ppDriverText("DriverCockpit_ChooseWorkspace_Title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ppDriverText("DriverCockpit_Cancel")) { showsContextChooser = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func contextRow(_ context: PPDriverContext) -> some View {
        let selected = store.selectedContext?.id == context.id
        return HStack(spacing: AdminSpacing.md) {
            Image(systemName: context.kind == .officialDriver ? "shield.lefthalf.filled" : "building.2")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(AdminSurface.primary)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(ppContextTitle(context))
                .font(AdminType.headline)
                .foregroundStyle(AdminSurface.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(AdminSurface.primary)
                    .accessibilityHidden(true)
            }
        }
        .padding(AdminSpacing.base)
        .frame(minHeight: AdminTouchTarget.comfortable)
        .background(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous).fill(AdminSurface.card))
        .contentShape(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
    }

    // MARK: Dock (Surface 2 Pinned Bottom Bar)

    private var hasDockContent: Bool {
        dockState != .none
    }

    private enum DockState: Equatable {
        case none
        case waiting
        case uncertain
        case action(PPDriverTask, PPDriverTaskAction)
        case blocked(PPDriverTask, String)
        case informational(PPDriverTask, String)
        case awaitingStoreHandover
        case closedTrip
        case goOnline
    }

    private var dockState: DockState {
        if store.isSubmitting || store.isVerifying { return .waiting }
        if store.uncertainCommand != nil { return .uncertain }
        guard let task = detailTargetTask else {
            if let availability = store.availability, !availability.online, !availability.assignmentsPaused {
                return .goOnline
            }
            return .none
        }
        if task.tripClosed { return .closedTrip }
        if let key = task.dispatchRecoveryKey { return .blocked(task, ppDriverText(key)) }
        if task.awaitsStoreHandover { return .awaitingStoreHandover }
        guard let action = task.primaryAction else {
            let key: String
            if task.stage >= .delivered && task.stage != .unknown {
                key = "DriverCockpit_Wait_Dispatch"
            } else {
                key = "DriverCockpit_Wait_Generic"
            }
            return .informational(task, ppDriverText(key))
        }
        if let blockKey = ppDriverActionBlockKey(action, task: task, canSelfAcceptOrders: store.canSelfAcceptOrders) {
            return .blocked(task, ppDriverText(blockKey))
        }
        return .action(task, action)
    }

    private var dock: some View {
        VStack(spacing: AdminSpacing.sm) {
            dockPrimary
        }
        .padding(.horizontal, AdminSpacing.screenMargin)
        .padding(.top, AdminSpacing.md)
        .padding(.bottom, AdminSpacing.sm)
        .background(
            AdminSurface.surface
                .shadow(color: Color.black.opacity(0.06), radius: 10, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private var dockPrimary: some View {
        switch dockState {
        case .none:
            EmptyView()
        case .waiting:
            Button {} label: {
                HStack(spacing: AdminSpacing.sm) {
                    ProgressView()
                    Text(ppDriverText("DriverCockpit_Notice_Waiting"))
                }
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: false))
            .disabled(true)
        case .uncertain:
            Button { store.retryUncertainCommand() } label: {
                Text(ppDriverText("DriverCockpit_RetrySafely"))
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: store.canRetryUncertain))
            .disabled(!store.canRetryUncertain)
            .accessibilityHint(ppDriverText(store.unconfirmedKey))
            Button(ppDriverText("DriverCockpit_CheckLatest")) { store.checkUncertainCommandStatus() }
                .buttonStyle(PPDriverSecondaryButtonStyle())
                .disabled(!store.canRetryUncertain)
        case .action(let task, let action):
            let stageTint = ppDriverStageTint(actionCode: action.code, colorScheme: colorScheme)
            if PPDriverTask.usesSlideForAction(action.code) {
                PPProSlideActionButton(
                    actionID: "\(task.id)-\(action.code)-\(task.revision)",
                    title: ppActionTitle(action.code),
                    tint: stageTint,
                    isBusy: store.isSubmitting || store.isVerifying,
                    isEnabled: store.canPerformCurrentAction(action, on: task),
                    onSlideComplete: {
                        guard store.canPerformCurrentAction(action, on: task) else { return false }
                        store.perform(action, on: task)
                        return true
                    }
                )
            } else {
                let canPerform = store.canPerformCurrentAction(action, on: task)
                Button {
                    confirmation = PPDriverConfirmation(task: task, action: action, contextID: store.selectedContext?.id)
                } label: {
                    VStack(spacing: 2) {
                        Text(ppDriverActionButtonTitle(action))
                        Text(ppActionConsequence(action, task: task))
                            .font(AdminType.caption1)
                            .opacity(0.88)
                    }
                    .padding(.vertical, AdminSpacing.xs)
                }
                .buttonStyle(PPDriverPrimaryButtonStyle(enabled: canPerform, tint: stageTint))
                .disabled(!canPerform)
                .accessibilityLabel(ppDriverActionButtonTitle(action))
                .accessibilityHint(ppActionConsequence(action, task: task))
            }
        case .awaitingStoreHandover:
            let slateTint = ppDriverStageTint(actionCode: "HANDOVER_WAIT", colorScheme: colorScheme)
            Button { store.refresh() } label: {
                VStack(spacing: 4) {
                    HStack(spacing: AdminSpacing.sm) {
                        if store.isRefreshing {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(ppDriverText(store.isRefreshing
                                          ? "DriverCockpit_Handover_Checking"
                                          : "DriverCockpit_Handover_Check"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(ppDriverText("DriverCockpit_Wait_StoreHandover"))
                        .font(AdminType.caption1)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0.88)
                }
                .padding(.vertical, AdminSpacing.xs)
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: !store.isRefreshing, tint: slateTint))
            .disabled(store.isRefreshing)
            .accessibilityLabel(ppDriverText("DriverCockpit_Handover_Check"))
            .accessibilityValue(ppDriverText(store.isRefreshing
                                             ? "DriverCockpit_Handover_Checking"
                                             : "DriverCockpit_Wait_StoreHandover"))
            .accessibilityHint(ppDriverText("DriverCockpit_Handover_Check_Hint"))
        case .blocked(_, let reason), .informational(_, let reason):
            Label(reason, systemImage: "info.circle")
                .font(AdminType.subheadline)
                .foregroundStyle(AdminSurface.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AdminSpacing.md)
                .background(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous).fill(AdminSurface.backgroundSecondary))
                .accessibilityElement(children: .combine)
            if store.selectedContext?.kind == .partnerDriver && store.dispatchPhone == nil {
                Text(ppDriverText("DriverCockpit_DispatchContactMissing"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button(ppDriverText("DriverCockpit_Back"), action: onClose)
                    .buttonStyle(PPDriverSecondaryButtonStyle())
            }
        case .closedTrip:
            Button(ppDriverText("DriverCockpit_ReturnToList")) {
                selectedTaskKey = nil
            }
            .buttonStyle(PPDriverSecondaryButtonStyle())
        case .goOnline:
            Button { store.setOnline(true) } label: {
                Text(ppDriverText("DriverCockpit_Presence_GoOnline"))
            }
            .buttonStyle(PPDriverPrimaryButtonStyle())
        }
    }
}

// MARK: - 4-Step Connected Journey Rail (Static for Ticket Cards)

private struct PPDriverCellJourney: View {
    let phases: [PPDriverCellPhase]
    let accentTint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(phases) { phase in
                let isDone = phase.state == .done
                let isActive = phase.state == .active
                let nodeColor: Color = isDone ? AdminSurface.emerald : (isActive ? accentTint : AdminSurface.secondaryText.opacity(0.45))

                VStack(spacing: 5) {
                    HStack(spacing: 0) {
                        if phase.id > 0 {
                            Rectangle()
                                .fill(isDone || isActive ? AdminSurface.emerald.opacity(0.65) : AdminSurface.hairline)
                                .frame(height: 2)
                        } else {
                            Spacer(minLength: 0)
                        }

                        ZStack {
                            Circle()
                                .fill(isDone ? AdminSurface.emerald : (isActive ? accentTint : AdminSurface.backgroundSecondary))
                                .frame(width: 24, height: 24)
                            if !isDone && !isActive {
                                Circle()
                                    .stroke(AdminSurface.hairline, lineWidth: 1)
                                    .frame(width: 24, height: 24)
                            }
                            Image(systemName: isDone ? "checkmark" : phase.symbol)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(isDone || isActive ? Color.white : AdminSurface.secondaryText)
                        }

                        if phase.id < phases.count - 1 {
                            Rectangle()
                                .fill(isDone ? AdminSurface.emerald.opacity(0.65) : AdminSurface.hairline)
                                .frame(height: 2)
                        } else {
                            Spacer(minLength: 0)
                        }
                    }

                    Text(ppDriverText(phase.titleKey))
                        .font(isActive ? AdminType.caption2Bold : AdminType.caption2)
                        .foregroundStyle(isActive ? nodeColor : (isDone ? AdminSurface.primaryText : AdminSurface.secondaryText))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
    }
}

// MARK: - Delivery Items Summary Pill (NextGen V10 Living Architecture)

private struct PPDriverDeliveryItemsPill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let task: PPDriverTask
    @State private var isExpanded: Bool = false

    private var effectiveCurrency: String {
        if !task.currency.isEmpty { return task.currency }
        if let cash = task.cash, !cash.currency.isEmpty { return cash.currency }
        return "QAR"
    }

    private var effectiveTotal: Double {
        if task.totalAmount > 0 { return task.totalAmount }
        if task.authority.isFulfillment {
            return task.items.reduce(0.0) { $0 + $1.price * Double($1.quantity) }
        }
        if let cash = task.cash, let amount = cash.amount, amount > 0 { return amount }
        return 0.0
    }

    private var effectiveItems: [PPDriverItem] {
        if !task.items.isEmpty { return task.items }
        if effectiveTotal > 0 || task.itemCount > 0 {
            let count = max(1, task.itemCount)
            return [
                PPDriverItem(
                    id: "default-manifest",
                    name: ppDriverText("DriverCockpit_Items_Default_Product"),
                    imageURL: "",
                    quantity: count,
                    price: effectiveTotal > 0 ? (effectiveTotal / Double(count)) : 0,
                    variant: nil
                )
            ]
        }
        return []
    }

    private var totalItemsCount: Int {
        if task.itemCount > 0 { return task.itemCount }
        let count = effectiveItems.reduce(0) { $0 + $1.quantity }
        return max(1, count)
    }

    private var countText: String {
        if totalItemsCount == 1 {
            return ppDriverText("DriverCockpit_Items_Count_One")
        }
        return ppDriverFormat("DriverCockpit_Items_Count_Format", totalItemsCount)
    }

    private var priceText: String {
        ppDriverMoney(effectiveTotal, currency: effectiveCurrency)
    }

    private var effectiveItemsTotal: Double {
        let sum = effectiveItems.reduce(0.0) { $0 + ($1.price * Double($1.quantity)) }
        if sum > 0 { return sum }
        if let fee = task.deliveryFee, fee > 0, effectiveTotal > fee {
            return effectiveTotal - fee
        }
        return effectiveTotal
    }

    private var effectiveDeliveryFee: Double {
        if let fee = task.deliveryFee, fee > 0 { return fee }
        if task.authority.isFulfillment { return 0 }
        let sum = effectiveItems.reduce(0.0) { $0 + ($1.price * Double($1.quantity)) }
        if sum > 0 && effectiveTotal > sum {
            return effectiveTotal - sum
        }
        return 0.0
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
                    isExpanded.toggle()
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                HStack(spacing: AdminSpacing.sm) {
                    ZStack {
                        RoundedRectangle(cornerRadius: AdminRadius.small, style: .continuous)
                            .fill(AdminSurface.primary.opacity(0.12))
                            .frame(width: 36, height: 36)
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AdminSurface.primary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(countText)
                                .font(AdminType.subheadlineBold)
                                .foregroundStyle(AdminSurface.primaryText)
                            Circle()
                                .fill(AdminSurface.secondaryText.opacity(0.4))
                                .frame(width: 3, height: 3)
                            Text(priceText)
                                .font(AdminType.subheadlineBold)
                                .foregroundStyle(AdminSurface.primaryText)
                        }
                        Text(ppDriverText("DriverCockpit_Items_Title"))
                            .font(AdminType.caption1)
                            .foregroundStyle(AdminSurface.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AdminSurface.secondaryText)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(AdminSurface.card))
                }
                .padding(AdminSpacing.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(ppDriverFormat("DriverCockpit_Items_Pill_Format", countText, priceText))
            .accessibilityHint(isExpanded ? ppDriverText("DriverCockpit_Items_Collapse_Hint") : ppDriverText("DriverCockpit_Items_Expand_Hint"))

            if isExpanded {
                VStack(spacing: AdminSpacing.sm) {
                    Divider()
                        .overlay(AdminSurface.hairline)
                        .padding(.horizontal, AdminSpacing.sm)

                    ForEach(effectiveItems) { item in
                        HStack(alignment: .center, spacing: AdminSpacing.sm) {
                            itemImage(url: item.imageURL)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(AdminType.footnoteBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                HStack(spacing: 6) {
                                    Text(ppDriverFormat("DriverCockpit_Items_Qty_Format", item.quantity))
                                        .font(AdminType.caption2Bold)
                                        .foregroundStyle(AdminSurface.primary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(AdminSurface.primary.opacity(0.12)))

                                    if let variant = item.variant, !variant.isEmpty {
                                        Text(variant)
                                            .font(AdminType.caption2)
                                            .foregroundStyle(AdminSurface.secondaryText)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            let itemTotal = item.price * Double(item.quantity)
                            let effectiveItemPrice = itemTotal > 0 ? itemTotal : (effectiveTotal / Double(max(1, effectiveItems.count)))
                            Text(ppDriverMoney(effectiveItemPrice, currency: effectiveCurrency))
                                .font(AdminType.footnoteBold)
                                .foregroundStyle(AdminSurface.primaryText)
                        }
                        .padding(.horizontal, AdminSpacing.sm)
                    }

                    Divider()
                        .overlay(AdminSurface.hairline)
                        .padding(.horizontal, AdminSpacing.sm)

                    VStack(spacing: AdminSpacing.xs) {
                        HStack {
                            Text(ppDriverText("DriverCockpit_Items_Total_Label"))
                                .font(AdminType.caption1)
                                .foregroundStyle(AdminSurface.secondaryText)
                            Spacer()
                            Text(ppDriverMoney(effectiveItemsTotal, currency: effectiveCurrency))
                                .font(AdminType.footnoteBold)
                                .foregroundStyle(AdminSurface.primaryText)
                        }

                        HStack {
                            Text(ppDriverText("DeliveryWorkspace_Fee"))
                                .font(AdminType.caption1)
                                .foregroundStyle(AdminSurface.secondaryText)
                            Spacer()
                            if effectiveDeliveryFee > 0 {
                                Text(ppDriverMoney(effectiveDeliveryFee, currency: effectiveCurrency))
                                    .font(AdminType.footnoteBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                            } else {
                                Text(ppDriverText("DeliveryCompany_Fee_Free"))
                                    .font(AdminType.footnoteBold)
                                    .foregroundStyle(Color.green)
                            }
                        }

                        if effectiveDeliveryFee > 0 || (effectiveItemsTotal > 0 && effectiveTotal > effectiveItemsTotal) {
                            Divider()
                                .overlay(AdminSurface.hairline.opacity(0.5))

                            HStack {
                                Text(ppDriverText("Deliv_OrderTotal"))
                                    .font(AdminType.footnoteBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                                Spacer()
                                Text(priceText)
                                    .font(AdminType.subheadlineBold)
                                    .foregroundStyle(AdminSurface.primary)
                            }
                        }
                    }
                    .padding(.horizontal, AdminSpacing.sm)
                    .padding(.bottom, AdminSpacing.xs)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                .fill(AdminSurface.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                .stroke(isExpanded ? AdminSurface.primary.opacity(0.3) : AdminSurface.hairline, lineWidth: isExpanded ? 1 : 0.5)
        )
        .clipped()
    }

    @ViewBuilder
    private func itemImage(url: String) -> some View {
        Group {
            if let validURL = URL(string: url), !url.isEmpty {
                AsyncImage(url: validURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty:
                        PPPeekabooMedia(kind: .photo)
                    case .failure:
                        fallbackIcon
                    @unknown default:
                        fallbackIcon
                    }
                }
            } else {
                fallbackIcon
            }
        }
        .frame(width: 44, height: 44)
        .background(AdminSurface.card)
        .clipShape(RoundedRectangle(cornerRadius: AdminRadius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AdminRadius.small, style: .continuous)
                .stroke(AdminSurface.hairline, lineWidth: 0.5)
        )
    }

    private var fallbackIcon: some View {
        ZStack {
            AdminSurface.card
            Image(systemName: "pawprint.fill")
                .font(.system(size: 16))
                .foregroundStyle(AdminSurface.secondaryText.opacity(0.5))
        }
    }
}

// MARK: - Stop-First Mission Card (Surface 2)

private struct PPDriverMissionCard: View {
    let task: PPDriverTask
    var dispatchPhone: String? = nil
    let canOpenRoute: Bool
    var onOpenRoute: ((PPDriverTask) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var emphasizesPickup: Bool { !task.isDropoffActive }

    private var eyebrowKey: String {
        if task.tripClosed { return "DriverCockpit_ClosedTrip" }
        if !task.mine { return "DriverCockpit_AvailableOffer" }
        return "DriverCockpit_NextStop"
    }

    private var activeStopPhoneURL: URL? {
        if task.isDropoffActive {
            return ppPhoneURL(task.customerPhone)
        }
        return ppPhoneURL(task.pickup.phone)
    }

    private var showsQuickRouteAndCall: Bool {
        canOpenRoute && !task.tripClosed && task.primaryAction?.code != "COMPLETE"
    }

    var body: some View {
        let stageTint = ppDriverTaskTint(task, colorScheme: colorScheme)
        let activeAddress = task.isDropoffActive ? task.dropoff : task.pickup
        let hasMapRoute = task.stage != .unknown && ppMapsURL(activeAddress) != nil
        let dispatchURL = dispatchPhone.flatMap(ppPhoneURL)

        VStack(alignment: .leading, spacing: AdminSpacing.base) {
            // Stop-first hero header
            HStack(alignment: .firstTextBaseline, spacing: AdminSpacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ppDriverText(eyebrowKey))
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(stageTint)
                    Text(task.activeStopHeadline)
                        .font(AdminType.title3)
                        .foregroundStyle(AdminSurface.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(task.activeStopAddressLine)
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 6) {
                    Text(ppDriverStatusDisplay(task))
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(stageTint)
                        .padding(.horizontal, AdminSpacing.sm)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(stageTint.opacity(0.12)))
                    if let cash = task.cash, cash.required, !task.needsPaymentReview {
                        cashBadge(cash)
                    }
                }
            }

            if let action = task.primaryAction, !task.tripClosed {
                Text(ppActionConsequence(action, task: task))
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Side-by-side Directions & Call active stop
            if showsQuickRouteAndCall && (hasMapRoute || activeStopPhoneURL != nil) {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: AdminSpacing.sm))
                    : AnyLayout(HStackLayout(spacing: AdminSpacing.sm))
                layout {
                    if hasMapRoute {
                        Button {
                            onOpenRoute?(task)
                        } label: {
                            Label(ppDriverText("DriverCockpit_Navigate"), systemImage: "location.fill")
                        }
                        .buttonStyle(PPDriverSecondaryButtonStyle(tint: stageTint))
                    }
                    if let callURL = activeStopPhoneURL {
                        Button {
                            UIApplication.shared.open(callURL)
                        } label: {
                            Label(ppDriverText(task.isDropoffActive ? "DriverCockpit_CallCustomer" : "DriverCockpit_CallStore"),
                                  systemImage: "phone.fill")
                        }
                        .buttonStyle(PPDriverSecondaryButtonStyle(tint: stageTint))
                    }
                }
            }

            if task.mine {
                PPDriverStepRail(stage: task.stage)
            }

            if task.awaitsStoreHandover {
                VStack(alignment: .leading, spacing: AdminSpacing.sm) {
                    Label(ppDriverText("DriverCockpit_Handover_Next"), systemImage: "shippingbox")
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text(ppDriverText("DriverCockpit_Handover_Instructions"))
                        .font(AdminType.subheadline)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AdminSpacing.md)
                .background(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                    .fill(AdminSurface.backgroundSecondary))
                .accessibilityElement(children: .combine)
            }

            if !task.mine && task.authority.isFulfillment {
                Text(ppDriverText("ProDispatch_AfterAcceptance"))
                    .font(AdminType.body)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !task.authority.isFulfillment || !task.items.isEmpty {
                PPDriverDeliveryItemsPill(task: task)
            }

            // Full itinerary (Pickup & Dropoff)
            addressBlock(title: ppDriverText("DriverCockpit_Pickup"), symbol: "shippingbox",
                         address: task.pickup, emphasized: emphasizesPickup, accent: stageTint)
            addressBlock(title: ppDriverText("DriverCockpit_Dropoff"), symbol: "house",
                         address: task.dropoff, emphasized: !emphasizesPickup, accent: stageTint)

            if task.mine && !task.customerName.isEmpty {
                Label(ppDriverIsolated(task.customerName), systemImage: "person.fill")
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .accessibilityLabel(ppDriverFormat("DriverCockpit_Customer_Format", task.customerName))
            }

            if task.mine && !task.proof.isEmpty && !task.authority.isFulfillment {
                proofRow
            }

            if let dispatchURL {
                Button {
                    UIApplication.shared.open(dispatchURL)
                } label: {
                    Label(ppDriverText("DriverCockpit_CallDispatch"), systemImage: "headset")
                }
                .buttonStyle(PPDriverSecondaryButtonStyle())
            }
        }
        .padding(AdminSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: AdminRadius.hero, style: .continuous).fill(AdminSurface.card))
        .overlay(RoundedRectangle(cornerRadius: AdminRadius.hero, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }

    private func cashBadge(_ cash: PPDriverCash) -> some View {
        let text: String
        if cash.collected {
            text = ppDriverText("DriverCockpit_CashCollected")
        } else if let amount = cash.amount {
            text = ppDriverFormat("DriverCockpit_CashDue_Format", ppDriverMoney(amount, currency: cash.currency))
        } else {
            text = ppDriverText("DriverCockpit_CashDue_Unknown")
        }
        return Label(text, systemImage: "banknote")
            .font(AdminType.caption1Bold)
            .foregroundStyle(cash.collected ? AdminSurface.emerald : AdminSurface.amber)
            .padding(.horizontal, AdminSpacing.sm)
            .padding(.vertical, AdminSpacing.xs)
            .background(Capsule().fill((cash.collected ? AdminSurface.emerald : AdminSurface.amber).opacity(0.12)))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func addressBlock(title: String, symbol: String, address: PPDriverAddress, emphasized: Bool, accent: Color) -> some View {
        let primaryText: String = {
            if !address.primary.isEmpty { return address.primary }
            if !address.secondary.isEmpty { return address.secondary }
            return ppDriverText("DriverCockpit_Address_Pending")
        }()
        let secondaryText: String = {
            if !address.primary.isEmpty && !address.secondary.isEmpty && address.primary != address.secondary {
                return address.secondary
            }
            return ""
        }()
        return Button {
            onOpenRoute?(task)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(title, systemImage: symbol)
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(emphasized ? accent : AdminSurface.secondaryText)
                    Spacer()
                    if canOpenRoute {
                        Image(systemName: "map.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(emphasized ? accent : AdminSurface.secondaryText.opacity(0.6))
                    }
                }
                Text(primaryText)
                    .font(emphasized ? AdminType.bodyBold : AdminType.body)
                    .foregroundStyle(AdminSurface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if !secondaryText.isEmpty {
                    Text(secondaryText)
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AdminSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                    .fill(emphasized ? accent.opacity(0.08) : AdminSurface.backgroundSecondary)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .disabled(!canOpenRoute)
        .accessibilityHint(canOpenRoute ? ppDriverText("DriverCockpit_LiveRoute_ViewRoute") : "")
    }

    private var proofRow: some View {
        var items: [String] = []
        if task.proof.receiverNameRequired { items.append(ppDriverText("DriverCockpit_Proof_Name")) }
        if task.proof.otpRequired { items.append(ppDriverText("DriverCockpit_Proof_OTP")) }
        if task.proof.photoRequired { items.append(ppDriverText("DriverCockpit_Proof_Photo")) }
        if task.proof.signatureRequired { items.append(ppDriverText("DriverCockpit_Proof_Signature")) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(ppDriverText("DriverCockpit_Proof_Title"))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.secondaryText)
            Text(items.joined(separator: " · "))
                .font(AdminType.subheadline)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PPDriverStepRail: View {
    let stage: PPDriverStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing: Bool = false

    private let titles = ["DriverCockpit_Step_Collect", "DriverCockpit_Step_Transit",
                          "DriverCockpit_Step_Deliver", "DriverCockpit_Step_Close"]

    private var current: Int { min(stage.railIndex, titles.count - 1) }
    private var allDone: Bool { stage.railIndex >= titles.count }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<titles.count, id: \.self) { index in
                let isCurrent = index == current && !allDone
                let isPast = allDone || index < current
                VStack(spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(fill(for: index))
                            .frame(height: 6)
                        if isCurrent {
                            Capsule()
                                .fill(LinearGradient(
                                    colors: [AdminSurface.primary, AdminSurface.primary.opacity(isPulsing ? 0.65 : 0.95), AdminSurface.primary],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(height: 6)
                                .shadow(color: AdminSurface.primary.opacity(isPulsing ? 0.5 : 0.15), radius: isPulsing ? 4 : 1.5, x: 0, y: 1)
                        }
                    }
                    Text(ppDriverText(titles[index]))
                        .font(isCurrent ? AdminType.caption2Bold : AdminType.caption2Medium)
                        .foregroundStyle(isCurrent ? AdminSurface.primary : (isPast ? AdminSurface.primaryText : AdminSurface.secondaryText))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ppDriverFormat("DriverCockpit_Step_Accessibility_Format",
                                           current + 1, titles.count, ppDriverText(titles[current])))
    }

    private func fill(for index: Int) -> Color {
        if allDone || index < current { return AdminSurface.emerald }
        if index == current { return AdminSurface.primary }
        return AdminSurface.hairline
    }
}

// MARK: - Confirmation Sheet (Android-Parity Compact Mission Confirmation)

struct PPDriverConfirmation: Identifiable {
    let id = UUID()
    let task: PPDriverTask
    let action: PPDriverTaskAction
    let contextID: String?

    @MainActor
    func isCurrent(in store: PPDriverCockpitStore) -> Bool {
        store.canPresent(task, contextID: contextID, action: action)
    }
}

struct PPDriverConfirmSheet: View {
    let task: PPDriverTask
    let action: PPDriverTaskAction
    let onConfirm: (PPDriverCommandInputs) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var receiverName = ""
    @State private var otp = ""
    @State private var cashAcknowledged = false
    @State private var copiedOrderCode = false
    @State private var isSubmitting = false

    private var needsName: Bool {
        action.code == "DELIVER" && !task.authority.isFulfillment && task.proof.receiverNameRequired
    }

    private var needsOTP: Bool {
        action.code == "DELIVER" && !task.authority.isFulfillment && task.proof.otpRequired
    }

    private var cashText: String? {
        guard let cash = task.cash, cash.required, !cash.collected,
              let amount = cash.amount, amount.isFinite, amount > 0 else { return nil }
        let collectsCash = action.code == "CONFIRM_PAYMENT" ||
            (action.code == "DELIVER" && !task.authority.isFulfillment && cash.required && !cash.collected)
        return collectsCash ? ppDriverMoney(amount, currency: cash.currency) : nil
    }

    private var needsCashAck: Bool { cashText != nil }

    private var trimmedName: String { receiverName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var normalizedOTP: String { ppDriverASCIIDigits(otp) }

    private var canConfirm: Bool {
        task.dispatchRecoveryKey == nil && (action.code != "CONFIRM_PAYMENT" || needsCashAck) &&
        (!needsName || !trimmedName.isEmpty) &&
        (!needsOTP || normalizedOTP.count >= 4) &&
        (!needsCashAck || cashAcknowledged)
    }

    private var stageTint: Color {
        ppDriverStageTint(actionCode: action.code, colorScheme: colorScheme)
    }

    private var stopContextLabel: String {
        let isPickup = action.code == "PICK_UP"
        let title = ppDriverText(isPickup ? "DriverCockpit_Pickup" : "DriverCockpit_Dropoff")
        let stop = isPickup ? task.pickup : task.dropoff
        let detail = !stop.primary.isEmpty ? ppDriverIsolated(stop.primary)
            : (!stop.secondary.isEmpty ? ppDriverIsolated(stop.secondary) : ppDriverText("DriverCockpit_Address_Pending"))
        return "\(title) · \(detail)"
    }

    var body: some View {
        VStack(spacing: 0) {
            sheetTopBar

            ScrollView {
                VStack(alignment: .leading, spacing: AdminSpacing.base) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ppActionTitle(action.code))
                            .font(AdminType.title2)
                            .foregroundStyle(AdminSurface.primaryText)
                            .multilineTextAlignment(.leading)

                        Text(stopContextLabel)
                            .font(AdminType.footnote)
                            .foregroundStyle(AdminSurface.secondaryText)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(ppActionConsequence(action, task: task))
                            .font(AdminType.footnote)
                            .foregroundStyle(AdminSurface.secondaryText.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }

                    if let cashText {
                        cashVaultPlate(cashText)
                    }

                    if !task.authority.isFulfillment || (task.mine && !task.items.isEmpty) {
                        PPDriverDeliveryItemsPill(task: task)
                    }

                    if needsName || needsOTP {
                        verificationSection
                    }
                }
                .padding(.horizontal, AdminSpacing.screenMargin)
                .padding(.top, AdminSpacing.sm)
                .padding(.bottom, AdminSpacing.lg)
            }

            dockCommitmentBar
        }
        .background(AdminSurface.background.ignoresSafeArea())
        .interactiveDismissDisabled(isSubmitting)
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
    }

    private var sheetTopBar: some View {
        HStack(spacing: AdminSpacing.sm) {
            Button {
                UIPasteboard.general.string = task.orderNumber.isEmpty ? task.taskID : task.orderNumber
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                copiedOrderCode = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    copiedOrderCode = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: copiedOrderCode ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .bold))
                    Text(copiedOrderCode ? ppDriverText("DriverCockpit_Copied") : task.shortOrderCode)
                        .font(AdminType.caption1Bold)
                        .monospacedDigit()
                }
                .foregroundStyle(stageTint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(stageTint.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AdminSurface.control))
                    .overlay(Circle().stroke(AdminSurface.hairline, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityLabel(ppDriverText("DriverCockpit_Cancel"))
        }
        .padding(.horizontal, AdminSpacing.screenMargin)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func cashVaultPlate(_ cashAmountString: String) -> some View {
        VStack(alignment: .leading, spacing: AdminSpacing.md) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(stageTint.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "banknote.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(stageTint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(ppDriverText("DriverCockpit_Cash_Collect_Title"))
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(stageTint)
                    Text(cashAmountString)
                        .font(AdminType.title)
                        .monospacedDigit()
                        .foregroundStyle(AdminSurface.primaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                cashAcknowledged.toggle()
            } label: {
                HStack(spacing: AdminSpacing.sm) {
                    Image(systemName: cashAcknowledged ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(cashAcknowledged ? stageTint : AdminSurface.secondaryText)
                    Text(ppDriverText("DriverCockpit_Cash_Acknowledge"))
                        .font(AdminType.subheadlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(AdminSpacing.md)
                .frame(minHeight: AdminTouchTarget.comfortable)
                .background(
                    RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                        .fill(AdminSurface.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                        .stroke(cashAcknowledged ? stageTint : AdminSurface.hairline, lineWidth: cashAcknowledged ? 1.2 : 0.8)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous)
                .fill(stageTint.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous)
                .stroke(stageTint.opacity(0.35), lineWidth: 1.0)
        )
    }

    private var verificationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ppDriverText("DriverCockpit_Proof_Title"))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.secondaryText)

            if needsName {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(ppDriverText("DriverCockpit_ReceiverName"), systemImage: "person.fill")
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(AdminSurface.secondaryText)
                        Spacer()
                        if !trimmedName.isEmpty {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AdminSurface.emerald)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(ppDriverText("DriverCockpit_ReceiverName"), text: $receiverName)
                            .font(AdminType.body)
                            .textContentType(.name)
                            .submitLabel(.done)
                            .disabled(isSubmitting)

                        if !receiverName.isEmpty && !isSubmitting {
                            Button { receiverName = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(AdminSurface.secondaryText)
                            }
                        }
                    }
                    .padding(AdminSpacing.md)
                    .frame(minHeight: AdminTouchTarget.inputField)
                    .background(
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .fill(AdminSurface.fieldBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .stroke(!trimmedName.isEmpty ? AdminSurface.emerald.opacity(0.5) : AdminSurface.hairline, lineWidth: 1.0)
                    )
                }
            }

            if needsOTP {
                let otpCountDisplay = String(format: "%ld/4", normalizedOTP.count)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(ppDriverText("DriverCockpit_OTP"), systemImage: "lock.shield.fill")
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(AdminSurface.secondaryText)
                        Spacer()
                        Text(otpCountDisplay)
                            .font(AdminType.caption2Bold)
                            .monospacedDigit()
                            .foregroundStyle(normalizedOTP.count >= 4 ? AdminSurface.emerald : AdminSurface.secondaryText)
                        if normalizedOTP.count >= 4 {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AdminSurface.emerald)
                        }
                    }

                    TextField(ppDriverText("DriverCockpit_OTP"), text: $otp)
                        .font(AdminType.title3Bold)
                        .monospacedDigit()
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .disabled(isSubmitting)
                        .padding(AdminSpacing.md)
                        .frame(minHeight: AdminTouchTarget.inputField)
                        .background(
                            RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                                .fill(AdminSurface.fieldBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                                .stroke(normalizedOTP.count >= 4 ? AdminSurface.emerald.opacity(0.5) : AdminSurface.hairline, lineWidth: 1.0)
                        )
                }
            }
        }
    }

    private var dockCommitmentBar: some View {
        VStack(spacing: 8) {
            Button {
                guard canConfirm, !isSubmitting else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                isSubmitting = true
                onConfirm(PPDriverCommandInputs(receiverName: trimmedName, otp: normalizedOTP))
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    if isSubmitting {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text(cashText.map { ppDriverFormat("DriverCockpit_Confirm_Cash_Format", $0) } ?? ppActionTitle(action.code))
                            .font(AdminType.headlineBold)
                    }
                }
            }
            .buttonStyle(PPDriverPrimaryButtonStyle(enabled: canConfirm && !isSubmitting, tint: stageTint))
            .disabled(!canConfirm || isSubmitting)
        }
        .padding(.horizontal, AdminSpacing.screenMargin)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            AdminSurface.surface
                .shadow(color: Color.black.opacity(0.08), radius: 10, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - UIKit host

/// Hosts the unified driver cockpit inside the existing Pro navigation stack.
/// `init` resolves the driver context itself; the focus initializer opens a
/// specific task from a notification after the backend re-authorizes it.
@objc(PPDriverCockpitHostController)
public final class PPDriverCockpitHostController: UIViewController {
    private let store: PPDriverCockpitStore
    private var initialFocus: PPDriverFocusRequest?
    private var hostingController: UIHostingController<PPDriverCockpitView>?

    @objc public override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        self.store = PPDriverCockpitStore()
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        hidesBottomBarWhenPushed = true
    }

    @objc public convenience init() {
        self.init(nibName: nil, bundle: nil)
    }

    @objc(initWithFocusTaskID:authority:companyID:)
    public convenience init(focusTaskID: String?, authority: String?, companyID: String?) {
        self.init(nibName: nil, bundle: nil)
        initialFocus = PPDriverFocusRequest.make(taskID: focusTaskID, authority: authority, companyID: companyID)
    }

    required init?(coder: NSCoder) {
        self.store = PPDriverCockpitStore()
        super.init(coder: coder)
    }

    /// Focuses a task in an already-open cockpit (for example from a push).
    @objc(focusWithTaskID:authority:companyID:)
    public func focus(taskID: String?, authority: String?, companyID: String?) {
        guard let request = PPDriverFocusRequest.make(taskID: taskID, authority: authority, companyID: companyID) else { return }
        store.requestFocus(request)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.ppBackground
        let rootView = PPDriverCockpitView(store: store, onClose: { [weak self] in
            guard let self else { return }
            if let navigationController = self.navigationController, navigationController.viewControllers.count > 1 {
                navigationController.popViewController(animated: true)
            } else {
                self.dismiss(animated: true)
            }
        })
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        hostingController = host
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        store.start(focus: initialFocus)
        initialFocus = nil
        store.setVisible(true)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        store.setVisible(false)
    }
}
