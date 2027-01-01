// Profile-scoped onboarding. Access comes from the observed server projection.
import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFunctions
import CoreFoundation

private struct PPPartnerAgreement: Identifiable {
    let id: String
    let uid: String
}

private struct PPPartnerProgress {
    let id: String
    let version: Int
    let key: String?
    let commandID: String
    var confirmedVersion: Int?
}

private enum PPPartnerDeclaration: String, CaseIterable {
    case profile = "profile_setup"
    case hours = "operating_hours"
    case settlement = "payout_account"

    func completed(in profile: PPProviderProfile) -> Bool {
        guard let item = profile.activationChecklist?[rawValue] as? [String: Any],
              let flag = item["completed"] as? NSNumber,
              CFGetTypeID(flag) == CFBooleanGetTypeID() else { return false }
        return flag.boolValue
    }
}

// MARK: - Main SwiftUI Status Studio View

@MainActor
public struct PPProviderApplicationStatusStudioView: View {
    private let onPresentApply: (PPProviderType) -> Void
    private let onTransitionToDashboard: () -> Void
    private let onClose: () -> Void
    private let onAutomaticDashboardTransition: (() -> Void)?
    private let focusedApplicationID: String?
    private let onOpenMarketplace: ((String) -> Bool)?
    private let onRefreshMarketplace: ((String) -> Void)?
    @State private var marketplaceNeedsRefresh = false
    @State private var marketplaceReviewUID: String?
    @State private var selectedMarketplaceID: String?

    // Observed State
    @State private var state: PPProviderOnboardingState? = nil
    @State private var isLoading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var change: PPPartnerProgress?
    @State private var agreement: PPPartnerAgreement?
    @State private var teamPresented = false
    @State private var setupErrorID: String?
    @State private var reviewMessage: String?
    @State private var completedProfileID: String?
    @State private var retryActivation: PPPartnerProgress?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isActivating: Bool { change != nil }
    private func flow(_ key: String) -> String { text("PartnerFlow_" + key) }

    // UI Feedback
    @State private var cancelObservation: (() -> Void)?
    @State private var observationGeneration = UUID()
    @State private var boundUID = ""
    @State private var didAutoTransition = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    private var palette: PPProPalette { .resolve(colorScheme) }
    private func text(_ key: String) -> String { Language.get(key, alter: nil) }

    public init(
        onPresentApply: @escaping (PPProviderType) -> Void,
        onTransitionToDashboard: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onAutomaticDashboardTransition: (() -> Void)? = nil,
        focusedApplicationID: String? = nil,
        onOpenMarketplace: ((String) -> Bool)? = nil,
        onRefreshMarketplace: ((String) -> Void)? = nil
    ) {
        self.focusedApplicationID = focusedApplicationID
        self.onOpenMarketplace = onOpenMarketplace
        self.onRefreshMarketplace = onRefreshMarketplace
        self.onPresentApply = onPresentApply
        self.onTransitionToDashboard = onTransitionToDashboard
        self.onClose = onClose
        self.onAutomaticDashboardTransition = onAutomaticDashboardTransition
    }

    public var body: some View {
        VStack(spacing: 0) {
            navigationHeader
            ZStack {
                palette.canvas.ignoresSafeArea()
                if isLoading && state == nil {
                    loadingCockpitView
                } else if let error = errorMessage, state == nil {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            errorCockpitView(error: error)
                            teamEntry
                            supportActionPill
                        }
                        .padding(20)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    if let focusedApplicationID = focusedApplicationID ?? selectedMarketplaceID, let state, !state.isBlocked {
                        applicationDetail(focusedApplicationID, state: state)
                    } else {
                        mainContentScrollView
                    }
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .tint(palette.accentText)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear {
            PPBrandFont.registerIfNeeded()
            startObservingState()
        }
        .onDisappear { stopObservingState() }
        .onChange(of: PPDeliveryCompanyService.currentAccountUID()) { _, _ in
            state = nil
            didAutoTransition = false
            startObservingState()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
            stopObservingState()
            boundUID = ""
            marketplaceReviewUID = nil
            selectedMarketplaceID = nil
            marketplaceNeedsRefresh = false
            teamPresented = false
            state = nil
            agreement = nil
            retryActivation = nil
            completedProfileID = nil
            setupErrorID = nil
            reviewMessage = nil
            isLoading = false
            errorMessage = text("ProSubscriptions_AccountChanged")
        }
        .sheet(isPresented: $teamPresented) {
            PPPartnerTeamSheet(uid: boundUID)
        }
        .sheet(item: $agreement, onDismiss: {
            guard let uid = marketplaceReviewUID else { return }
            marketplaceReviewUID = nil
            guard !uid.isEmpty, uid == boundUID, uid == PPDeliveryCompanyService.currentAccountUID(),
                  !isActivating, !isLoading, state?.isBlocked == false else { return }
            startObservingState()
        }) { route in
            if route.uid == boundUID && route.uid == PPDeliveryCompanyService.currentAccountUID() {
                PPProviderSubscriptionStudioView(selectedProfileID: route.id, workforceOnly: false,
                    onSelect: { _ in }, onApplications: { _ in agreement = nil },
                    onMessage: { title, body in
                        guard route.uid == boundUID else { return }
                        reviewMessage = title + "\n" + body
                        agreement = nil
                    }, onClose: { agreement = nil })
                .id(route.id)
            }
        }
        .accessibilityIdentifier("pro.partner.status")
    }

    private var teamEntry: some View {
        Button { teamPresented = true } label: {
            Label(text("PartnerTeam_title"), systemImage: "person.2")
                .font(PPBrandFont.bold(17, relativeTo: .headline))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 48).contentShape(Rectangle())
        }
        .disabled(boundUID.isEmpty || isActivating)
        .accessibilityIdentifier("pro.partner.team.open")
    }

    private var navigationHeader: some View {
        HStack(spacing: 12) {
            headerControl("xmark", title: text("Close")) {
                if selectedMarketplaceID != nil { selectedMarketplaceID = nil } else { onClose() }
            }
            Text(text("ProStatus_Navigation"))
                .font(PPBrandFont.bold(18, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            headerControl("arrow.clockwise", title: flow("refresh"), action: refreshData)
                .disabled(isActivating || isLoading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func headerControl(_ symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.accentText)
                .frame(width: 46, height: 46)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityLabel(title)
    }

    // One account-bound registration. Refresh replaces, never accumulates listeners.
    private func startObservingState() {
        stopObservingState()
        let uid = PPDeliveryCompanyService.currentAccountUID()
        marketplaceNeedsRefresh = false
        if boundUID != uid {
            marketplaceReviewUID = nil
            selectedMarketplaceID = nil
            didAutoTransition = false
            retryActivation = nil
            agreement = nil
            completedProfileID = nil
            reviewMessage = nil
        }
        boundUID = uid
        setupErrorID = nil
        state = nil
        isLoading = true
        errorMessage = nil
        guard !uid.isEmpty else {
            isLoading = false
            errorMessage = text("ProSubscriptions_AccountChanged")
            return
        }
        let generation = observationGeneration
        let registration = PPProviderApplicationManager.shared().observeProviderState(forCurrentUser: { newState, error in
            DispatchQueue.main.async {
                guard generation == observationGeneration, uid == boundUID,
                      uid == PPDeliveryCompanyService.currentAccountUID() else { return }
                if error != nil {
                    state = nil
                    change = nil
                    agreement = nil
                    isLoading = false
                    errorMessage = text("ProSubscription_LoadFailed")
                    return
                }
                guard let newState, newState.uid == uid else { return }
                if !newState.initialDataAuthoritative && state == nil { return }
                isLoading = false
                state = newState
                errorMessage = nil
                if newState.isBlocked { agreement = nil; change = nil; return }
                reconcileChange(using: newState)
                if !didAutoTransition, !teamPresented, !isActivating, agreement == nil, let onAutomaticDashboardTransition,
                   isFullyActiveAndReady(newState) {
                    didAutoTransition = true
                    onAutomaticDashboardTransition()
                }
            }
        })
        cancelObservation = { registration.remove() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            guard generation == observationGeneration, isLoading else { return }
            isLoading = false
            errorMessage = text("ProSubscription_LoadFailed")
        }
    }

    private func stopObservingState() {
        observationGeneration = UUID()
        change = nil
        cancelObservation?()
        cancelObservation = nil
    }

    private func refreshData() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        startObservingState()
    }

    private func isFullyActiveAndReady(_ state: PPProviderOnboardingState) -> Bool {
        guard state.initialDataAuthoritative, !state.isBlocked, !hasChangesRequested(state),
              !isUnderReview(state), !state.profilesByType.values.contains(where: { $0.isSetupRequired() }) else { return false }
        return !state.applications.contains(where: { $0.providerType == .organization }) && hasActiveProfile(state)
    }

    private func isUnderReview(_ state: PPProviderOnboardingState) -> Bool {
        state.applications.contains { $0.providerType != .organization && $0.isUnderReview() }
    }

    // MARK: - Filtered Applications

    private var profiles: [PPProviderProfile] {
        guard let state else { return [] }
        return state.profilesByType.values.sorted { left, right in
            if left.isSetupRequired() != right.isSetupRequired() { return left.isSetupRequired() }
            return left.providerType.rawValue < right.providerType.rawValue
        }
    }

    // MARK: - Main Scrollable Content

    private var hasDriverWorkspace: Bool {
        !boundUID.isEmpty && boundUID == PPDeliveryCompanyService.currentAccountUID() &&
        PPDeliveryCompanyService.shared().hasDiscoveredDriverWorkspace
    }

    private func applicationDetail(_ identifier: String, state: PPProviderOnboardingState) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !state.initialDataAuthoritative {
                    ProgressView(text("ProStatus_VerifyingEligibility"))
                    Button(text("TryAgain"), action: refreshData).frame(minHeight: 48)
                } else if state.uid == boundUID,
                          let application = state.applications.first(where: {
                              $0.applicationID == identifier && $0.providerType != .organization
                          }) {
                    Text(PPProviderApplicationManager.localizedTitle(for: application.providerType))
                        .font(PPBrandFont.bold(28, relativeTo: .title)).accessibilityAddTraits(.isHeader)
                    Text(PPProviderApplicationManager.localizedStatusTitle(application.status))
                        .font(PPBrandFont.medium(18, relativeTo: .body)).foregroundStyle(palette.accentText)
                    if let reviewMessage {
                        Text(reviewMessage).font(PPBrandFont.medium(16, relativeTo: .body))
                    }
                    if application.isChangesRequested() {
                        changesRequestedCard(application)
                    } else if application.isApproved() {
                        if let profile = profiles.first(where: { $0.providerType == application.providerType }) {
                            profileSection(profile, state: state)
                            if profile.providerType != .marketplace && state.isActive(for: profile.providerType) {
                                Button(text("ProStatus_OpenWorkspace"), action: onTransitionToDashboard)
                                    .frame(minHeight: 48).buttonStyle(.borderedProminent)
                            }
                        } else {
                            Text(flow("setupError")).foregroundStyle(palette.secondary)
                            Button(text("TryAgain"), action: refreshData).frame(minHeight: 48)
                        }
                    } else if application.isUnderReview() {
                        Text(flow("reviewBody")).foregroundStyle(palette.secondary)
                    } else if application.isRejected() && state.eligibleProviderTypes().contains(where: {
                        $0.intValue == application.providerType.rawValue
                    }) {
                        Button(flow("edit")) { onPresentApply(application.providerType) }
                            .frame(minHeight: 48).buttonStyle(.borderedProminent)
                    }
                } else if state.uid == boundUID, !boundUID.isEmpty,
                          boundUID == PPDeliveryCompanyService.currentAccountUID(),
                          identifier == boundUID + "_marketplace",
                          !state.applications.contains(where: { $0.providerType == .marketplace }),
                          let profile = state.profilesByType["marketplace"], profile.profileID == identifier,
                          profile.providerType == .marketplace {
                    // A verified owner profile may outlive the application history.
                    if let reviewMessage { Text(reviewMessage) }
                    profileSection(profile, state: state)
                } else {
                    Text(flow("missingApplication")).font(PPBrandFont.medium(17, relativeTo: .body))
                    Button(text("TryAgain"), action: refreshData).frame(minHeight: 48)
                }
                supportActionPill
            }
            .frame(maxWidth: 680, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .privacySensitive()
        .accessibilityIdentifier("pro.partner.application")
    }

    private var mainContentScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let state {
                    statusHeading(state)
                    if !state.isBlocked {
                        if let reviewMessage {
                            Text(reviewMessage).font(PPBrandFont.medium(16, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                                .accessibilityElement(children: .combine)
                        }
                        if !state.initialDataAuthoritative {
                            Label(text("ProStatus_VerifyingEligibility"), systemImage: "arrow.clockwise")
                                .font(PPBrandFont.medium(15, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                        }
                        ForEach(state.applications.filter { $0.providerType != .organization && $0.status.lowercased() == "changes_requested" }, id: \.applicationID) { application in
                            changesRequestedCard(application)
                                .disabled(!state.initialDataAuthoritative || isActivating)
                        }
                        let setup = profiles.first { $0.providerType == .marketplace &&
                            ($0.isSetupRequired() || completedProfileID == $0.profileID) }
                        if let setup { profileSection(setup, state: state) }
                        if hasDriverWorkspace || hasActiveProfile(state) { workspaceSection(state) }
                        teamEntry
                        ForEach(profiles.filter { $0.profileID != setup?.profileID }, id: \.profileID) { profile in
                            profileSection(profile, state: state)
                        }
                        PPOrganizationStatusSection(uid: state.uid, onApply: { onPresentApply(.organization) },
                                                    onWorkspace: onTransitionToDashboard)
                            .disabled(!state.initialDataAuthoritative || isActivating)
                        submittedApplications(state)
                        if state.initialDataAuthoritative {
                            if hasDriverWorkspace || hasActiveProfile(state) {
                                eligibleTracksSection(state)
                            } else if profiles.isEmpty && state.applications.isEmpty {
                                applicationGateway(providerReady: !state.eligibleProviderTypes().isEmpty)
                            } else {
                                DisclosureGroup(text("ProStatus_ExpandTitle")) {
                                    applicationGateway(providerReady: !state.eligibleProviderTypes().isEmpty)
                                        .padding(.top, 14)
                                }.font(PPBrandFont.bold(17, relativeTo: .headline))
                            }
                        }
                        DisclosureGroup(flow("account")) { identityDossierCard.privacySensitive() }
                            .font(PPBrandFont.medium(17, relativeTo: .body))
                    }
                }
                supportActionPill
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private func statusHeading(_ state: PPProviderOnboardingState) -> some View {
        let key: String
        if state.isBlocked { key = "blocked" }
        else if hasChangesRequested(state) { key = "correction" }
        else if profiles.contains(where: { $0.isSetupRequired() }) { key = "setup" }
        else if hasActiveProfile(state) || hasDriverWorkspace { key = "active" }
        else if isUnderReview(state) { key = "review" }
        else if !profiles.isEmpty { key = "inactive" }
        else { key = "start" }
        return VStack(alignment: .leading, spacing: 8) {
            if !state.displayName.isEmpty {
                Text(state.displayName).font(PPBrandFont.medium(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary).privacySensitive()
            }
            Text(flow(key + "Title")).font(PPBrandFont.bold(30, relativeTo: .title))
                .foregroundStyle(palette.text).accessibilityAddTraits(.isHeader)
            Text(flow(key + "Body")).font(PPBrandFont.regular(17, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func workspaceSection(_ state: PPProviderOnboardingState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text("ProStatus_WorkspacesTitle"))
                .font(PPBrandFont.bold(22, relativeTo: .title3))
                .accessibilityAddTraits(.isHeader)
            if hasDriverWorkspace {
                Label(text("ProStatus_DriverAccess"), systemImage: "steeringwheel")
                    .font(PPBrandFont.medium(17, relativeTo: .body))
                Text(text("ProStatus_DriverSeparate"))
                    .font(PPBrandFont.regular(15, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            ForEach(activeTypes(state), id: \.rawValue) { type in
                Label(PPProviderApplicationManager.localizedTitle(for: type),
                      systemImage: PPProviderApplicationManager.symbolName(for: type))
                    .font(PPBrandFont.medium(17, relativeTo: .body))
            }
            Button(action: onTransitionToDashboard) {
                Label(text("ProStatus_OpenWorkspace"), systemImage: "arrow.forward")
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(Color.white)
                    .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(PPProHomeControlStyle())
            .disabled(!state.initialDataAuthoritative || isActivating || errorMessage != nil)
            .accessibilityIdentifier("pro.partner.openWorkspace")
        }
        .foregroundStyle(palette.text)
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private func activeTypes(_ state: PPProviderOnboardingState) -> [PPProviderType] {
        let types: [PPProviderType] = [.marketplace, .deliveryCompany, .vet, .pharmacy, .service, .deliverySubscription]
        return types.filter { PPProviderTypeIsEnabledInProApp($0) && state.isActive(for: $0) }
    }

    // AION decision lanes: identity is already authenticated; privileges are not implied.
    private func applicationGateway(providerReady: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text("AccessGateway_choose"))
                .font(PPBrandFont.bold(23, relativeTo: .title2))
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(text("AccessGateway_explain"))
                .font(PPBrandFont.regular(15, relativeTo: .body))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { onPresentApply(.unspecified) } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "storefront")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(palette.accentText)
                            .frame(width: 48, height: 48)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 15))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(text("AccessGateway_provider"))
                                .font(PPBrandFont.bold(20, relativeTo: .title3))
                                .foregroundStyle(palette.text)
                            Text(text("AccessGateway_providerBody"))
                                .font(PPBrandFont.regular(15, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.secondary)
                            .accessibilityHidden(true)
                    }
                    Text(text(providerReady ? "AccessGateway_explore" : "AccessGateway_providerUnavailable"))
                        .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(providerReady ? palette.accentText : palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(PPProHomeControlStyle())
            .disabled(!providerReady || isActivating)
            .accessibilityIdentifier("pro.access.provider")
            PPDeliveryAccessApplicationCard(uid: boundUID, onVerify: onTransitionToDashboard)
                .id(boundUID)
            Button(action: onTransitionToDashboard) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 42, height: 42)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(text("AccessGateway_checkWorkspace"))
                            .font(PPBrandFont.bold(17, relativeTo: .body))
                            .foregroundStyle(palette.text)
                        Text(Language.isRTL() ? "راجع الصلاحيات المرتبطة بحسابك" : "Review the access linked to your account")
                            .font(PPBrandFont.regular(13, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .accessibilityHidden(true)
                }
                .padding(13)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(palette.hairline, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(PPProHomeControlStyle())
            .accessibilityIdentifier("pro.access.recheck")
        }
    }

    private func eligibleTracksSection(_ state: PPProviderOnboardingState) -> some View {
        let types = state.eligibleProviderTypes().compactMap { PPProviderType(rawValue: $0.intValue) }
        return VStack(alignment: .leading, spacing: 12) {
            Text(text("ProStatus_ExpandTitle"))
                .font(PPBrandFont.bold(22, relativeTo: .title3))
                .accessibilityAddTraits(.isHeader)
            Text(text(types.isEmpty ? "ProSubscription_NoFeaturesAvailable" : "ProStatus_ExpandBody"))
                .font(PPBrandFont.regular(16, relativeTo: .body))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(types, id: \.rawValue) { type in
                Button {
                    onPresentApply(type)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: PPProviderApplicationManager.symbolName(for: type))
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(PPProviderApplicationManager.localizedTitle(for: type))
                                .font(PPBrandFont.bold(17, relativeTo: .body))
                                .foregroundStyle(palette.text)
                            Text(text("ProStatus_Apply"))
                                .font(PPBrandFont.medium(14, relativeTo: .subheadline))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").accessibilityHidden(true)
                    }
                    .foregroundStyle(palette.accentText)
                    .padding(12)
                    .frame(minHeight: 52)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(isActivating || !state.initialDataAuthoritative)
                .accessibilityIdentifier("pro.partner.apply.\(type.rawValue)")
            }
        }
        .foregroundStyle(palette.text)
    }

    private func hasChangesRequested(_ state: PPProviderOnboardingState) -> Bool {
        state.applications.contains { $0.providerType != .organization && $0.isChangesRequested() }
    }

    private func hasActiveProfile(_ state: PPProviderOnboardingState) -> Bool {
        !activeTypes(state).isEmpty
    }

    // MARK: - 2. Changes Requested Banner

    private func changesRequestedCard(_ app: PPProviderApplication) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(PPProviderApplicationManager.localizedTitle(for: app.providerType),
                  systemImage: PPProviderApplicationManager.symbolName(for: app.providerType))
                .font(PPBrandFont.bold(18, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            Text(app.reviewNotes.isEmpty ? flow("correctionBody") : app.reviewNotes)
                .font(PPBrandFont.medium(16, relativeTo: .body))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
            Button {
                onPresentApply(app.providerType)
            } label: {
                Text(flow("edit")).font(PPBrandFont.bold(17, relativeTo: .headline))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(PPProHomeControlStyle())
        }
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    // A profile, not the user document, owns the subscription and setup revision.
    private func profileSection(_ profile: PPProviderProfile, state: PPProviderOnboardingState) -> some View {
        let activity = PPProviderApplicationManager.localizedTitle(for: profile.providerType)
        let term = profile.effectiveSubscriptionStatus()
        let current = term == "active"
        let restricted = profile.isRestricted() || profile.isSuspended()
        let market = profile.providerType == .marketplace && profile.profileID == boundUID + "_marketplace"
        return VStack(alignment: .leading, spacing: 14) {
            Text(activity).font(PPBrandFont.bold(22, relativeTo: .title3))
                .foregroundStyle(palette.text).accessibilityAddTraits(.isHeader)
            if !profile.companyName.isEmpty {
                Text(profile.companyName).font(PPBrandFont.medium(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            if restricted {
                Text(text("ProSubscriptions_Restricted")).font(PPBrandFont.regular(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            if market && !restricted && !current {
                marketplaceTermStep(profile, term: term, authoritative: state.initialDataAuthoritative)
            } else {
                subscriptionRow(profile, activity: activity, current: current, authoritative: state.initialDataAuthoritative)
            }
            if profile.operationalState == "setup_required" && !restricted {
                Divider()
                guidedSetup(profile, authoritative: state.initialDataAuthoritative)
            } else if market && current && !restricted && profile.operationalState == "active" {
                marketplaceDestination(profile, state: state)
            } else if completedProfileID == profile.profileID && profile.operationalState == "active" {
                Label(flow("activated"), systemImage: "checkmark.circle")
                    .font(PPBrandFont.medium(16, relativeTo: .body)).foregroundStyle(palette.accentText)
            }
        }
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        .privacySensitive()
    }

    private func presentTerms(_ profile: PPProviderProfile) {
        guard let state, state.initialDataAuthoritative, !state.isBlocked, !isActivating,
              !boundUID.isEmpty, boundUID == state.uid, boundUID == PPDeliveryCompanyService.currentAccountUID(),
              state.profilesByType.values.contains(where: { $0 === profile }) else { return }
        reviewMessage = nil
        marketplaceReviewUID = profile.providerType == .marketplace ? boundUID : nil
        agreement = PPPartnerAgreement(id: profile.profileID, uid: boundUID)
    }

    private func subscriptionRow(_ profile: PPProviderProfile, activity: String, current: Bool, authoritative: Bool) -> some View {
        Button {
            presentTerms(profile)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.localizedSubscriptionSummary()).font(PPBrandFont.medium(16, relativeTo: .body))
                        .foregroundStyle(palette.text)
                    Text(flow(current ? "manage" : "reviewTerm"))
                        .font(PPBrandFont.bold(16, relativeTo: .body)).foregroundStyle(palette.accentText)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").accessibilityHidden(true)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .disabled(isActivating || !authoritative)
        .accessibilityHint(activity)
        .accessibilityIdentifier("pro.partner.terms.\(profile.providerType.rawValue)")
    }

    private func marketplaceTermMessage(_ term: String) -> String {
        switch term {
        case "unmanaged": return flow("marketNoTerm")
        case "expired": return flow("marketExpired")
        case "cancelled": return flow("marketCancelled")
        case "paused": return text("ProSubscriptions_MarketPaused")
        default: return text("ProSubscriptions_MarketVerify")
        }
    }

    @ViewBuilder private func marketplaceTermStep(_ profile: PPProviderProfile, term: String, authoritative: Bool) -> some View {
        if authoritative {
            Text(marketplaceTermMessage(term))
                .font(PPBrandFont.medium(16, relativeTo: .body)).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if term == "unavailable" { refreshData() } else { presentTerms(profile) }
            } label: {
                Text(term == "unavailable" ? text("TryAgain") : flow("marketReview"))
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isActivating)
            .accessibilityIdentifier("pro.partner.marketplace.term")
        } else {
            ProgressView(text("ProStatus_VerifyingEligibility"))
        }
    }

    @ViewBuilder private func marketplaceDestination(_ profile: PPProviderProfile, state: PPProviderOnboardingState) -> some View {
        if completedProfileID == profile.profileID {
            Label(flow("activated"), systemImage: "checkmark.circle")
                .font(PPBrandFont.medium(16, relativeTo: .body)).foregroundStyle(palette.accentText)
        }
        if !state.isActive(for: .marketplace) || marketplaceNeedsRefresh {
            Text(flow("marketSync")).font(PPBrandFont.medium(16, relativeTo: .body))
                .foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true)
            Button(flow("marketRetry")) {
                guard !boundUID.isEmpty, boundUID == state.uid,
                      boundUID == PPDeliveryCompanyService.currentAccountUID() else { return }
                onRefreshMarketplace?(boundUID)
                refreshData()
            }
            .frame(minHeight: 48).disabled(isActivating)
            .accessibilityIdentifier("pro.partner.marketplace.retry")
        } else {
            Button {
                guard let live = self.state, live.uid == boundUID,
                      boundUID == PPDeliveryCompanyService.currentAccountUID(),
                      live.profilesByType["marketplace"] === profile,
                      live.isActive(for: .marketplace), !isActivating else { return }
                if let onOpenMarketplace {
                    marketplaceNeedsRefresh = !onOpenMarketplace(boundUID)
                } else {
                    onTransitionToDashboard()
                }
            } label: {
                Text(onOpenMarketplace == nil ? text("ProStatus_OpenWorkspace") : flow("marketInventory"))
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent).disabled(isActivating)
            .accessibilityIdentifier("pro.partner.marketplace.open")
        }
    }

    private func guidedSetup(_ profile: PPProviderProfile, authoritative: Bool) -> some View {
        let steps = PPPartnerDeclaration.allCases
        let count = steps.filter { $0.completed(in: profile) }.count
        let current = profile.effectiveSubscriptionStatus() == "active"
        let ready = current && count == steps.count && profile.isReadyForActivation()
        let busy = change?.id == profile.profileID
        return VStack(alignment: .leading, spacing: 12) {
            Text(flow("declare")).font(PPBrandFont.bold(18, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            Text(flow("declarationBody")).font(PPBrandFont.regular(15, relativeTo: .body))
                .foregroundStyle(palette.secondary)
            ProgressView(value: Double(count), total: Double(steps.count))
                .tint(palette.accentText)
                .accessibilityLabel(flow("declare"))
                .accessibilityValue(String(format: flow("progress"), count, steps.count))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: count)
            ForEach(steps, id: \.rawValue) { step in
                let done = step.completed(in: profile)
                Button {
                    submit(profile, step: step)
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if busy && change?.key == step.rawValue {
                                ProgressView()
                            } else {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(done ? palette.accentText : palette.secondary)
                            }
                        }.frame(width: 26).accessibilityHidden(true)
                        Text(flow(step.rawValue)).font(PPBrandFont.medium(16, relativeTo: .body))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(PPProHomeControlStyle())
                .accessibilityValue(text(done ? "PartnerSetupItemDone" : "PartnerSetupItemPending"))
                .accessibilityIdentifier("pro.partner.setup.\(step.rawValue)")
                .disabled(!authoritative || isActivating || profile.profileVersion < 1)
            }
            if profile.profileVersion < 1 || setupErrorID == profile.profileID {
                Text(flow("setupError")).foregroundStyle(palette.secondary)
                    .font(PPBrandFont.medium(16, relativeTo: .body))
                Button(text("TryAgain"), action: refreshData)
                    .frame(minHeight: 44).disabled(isActivating)
            }
            if !current && profile.providerType != .marketplace {
                Text(flow("termNeeded")).font(PPBrandFont.regular(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            } else if current {
                Button { submit(profile, step: nil) } label: {
                    HStack {
                        if busy && change?.key == nil { ProgressView().tint(.white) }
                        Text(flow("activate")).font(PPBrandFont.bold(17, relativeTo: .headline))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ready ? palette.accentStrong : palette.surfaceElevated,
                                in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(ready ? Color.white : palette.secondary)
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(!authoritative || isActivating || !ready || profile.profileVersion < 1)
                .accessibilityIdentifier("pro.partner.activate")
            }
        }
        .foregroundStyle(palette.text)
    }

    private func submit(_ profile: PPProviderProfile, step: PPPartnerDeclaration?) {
        guard let state, state.initialDataAuthoritative, !state.isBlocked, !isActivating,
              state.uid == boundUID, boundUID == PPDeliveryCompanyService.currentAccountUID(),
              state.profilesByType.values.contains(where: { $0 === profile }),
              profile.operationalState == "setup_required", profile.profileVersion > 0 else { return }
        if step == nil {
            guard profile.isReadyForActivation(), profile.effectiveSubscriptionStatus() == "active",
                  PPPartnerDeclaration.allCases.allSatisfy({ $0.completed(in: profile) }) else { return }
        }
        let uid = boundUID
        let generation = observationGeneration
        var pending = PPPartnerProgress(id: profile.profileID, version: profile.profileVersion,
                                        key: step?.rawValue, commandID: UUID().uuidString)
        if step == nil {
            if let retryActivation, retryActivation.id == pending.id, retryActivation.version == pending.version {
                pending = retryActivation
            }
            retryActivation = pending
        }
        setupErrorID = nil
        change = pending
        let commandID = pending.commandID
        let profileID = profile.profileID
        PPProviderApplicationManager.shared().submitSetup(profile: profile, key: step?.rawValue,
            completed: step.map { !$0.completed(in: profile) } ?? false, commandID: commandID) { version, error in
            guard generation == observationGeneration, uid == boundUID, change?.commandID == commandID,
                  uid == PPDeliveryCompanyService.currentAccountUID() else { return }
            guard let version, error == nil else {
                change = nil
                setupErrorID = profileID
                UIAccessibility.post(notification: .announcement, argument: flow("setupError"))
                return
            }
            change?.confirmedVersion = version.intValue
            if let latest = self.state { reconcileChange(using: latest) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                guard generation == observationGeneration, change?.commandID == commandID else { return }
                change = nil
                setupErrorID = profileID
            }
        }
    }

    // Either the command receipt or the Firestore projection can arrive first.
    private func reconcileChange(using state: PPProviderOnboardingState) {
        guard state.initialDataAuthoritative, state.uid == boundUID,
              let change, let version = change.confirmedVersion,
              let profile = state.profilesByType.values.first(where: { $0.profileID == change.id }),
              profile.profileVersion >= version else { return }
        self.change = nil
        if change.key == nil {
            retryActivation = nil
            guard profile.operationalState == "active" else { setupErrorID = profile.profileID; return }
            completedProfileID = profile.profileID
            if profile.providerType == .marketplace, profile.profileID == boundUID + "_marketplace" {
                onRefreshMarketplace?(boundUID)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIAccessibility.post(notification: .announcement, argument: flow("activated"))
        }
    }

    // MARK: - Identity Dossier Card

    private var identityDossierCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(palette.accentText)
                    .frame(width: 44, height: 44)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.isRTL() ? "بيانات الحساب المسجل" : "Registered account")
                        .font(PPBrandFont.bold(19, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(Language.isRTL() ? "الهوية المرتبطة بطلبك" : "Identity linked to your application")
                        .font(PPBrandFont.regular(13, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let name = state?.displayName, !name.isEmpty {
                PPStatusIdentityRow(title: Language.isRTL() ? "الاسم المعتمد" : "Name", value: name)
            }
            if let phone = state?.phone, !phone.isEmpty {
                PPStatusIdentityRow(title: Language.isRTL() ? "رقم الجوال" : "Phone", value: phone, leftToRightValue: true)
            }
            if let email = state?.email, !email.isEmpty {
                PPStatusIdentityRow(title: Language.isRTL() ? "البريد الإلكتروني" : "Email", value: email, leftToRightValue: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private func submittedApplications(_ state: PPProviderOnboardingState) -> some View {
        let records = state.applications.filter { $0.providerType != .organization && !$0.isChangesRequested() }
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(flow("submitted")).font(PPBrandFont.bold(20, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                ForEach(records, id: \.applicationID) { app in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(PPProviderApplicationManager.localizedTitle(for: app.providerType))
                            .font(PPBrandFont.bold(17, relativeTo: .headline))
                        Text(PPProviderApplicationManager.localizedStatusTitle(app.status))
                            .font(PPBrandFont.medium(16, relativeTo: .body)).foregroundStyle(palette.text)
                        if !app.localizedPlanName().isEmpty {
                            Text(app.localizedPlanName()).font(PPBrandFont.regular(15, relativeTo: .body))
                        }
                        if let date = app.submittedAt {
                            Text(date, style: .date).font(PPBrandFont.regular(15, relativeTo: .body))
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    if app.providerType == .marketplace, app.isApproved(),
                       app.applicationID == boundUID + "_marketplace" {
                        Button(text("ProSubscriptions_MarketStatus")) {
                            guard boundUID == state.uid, boundUID == PPDeliveryCompanyService.currentAccountUID(),
                                  state.initialDataAuthoritative, !state.isBlocked, !isActivating else { return }
                            selectedMarketplaceID = app.applicationID
                        }
                        .frame(minHeight: 48).disabled(!state.initialDataAuthoritative || isActivating)
                        .accessibilityIdentifier("pro.partner.marketplace.status")
                    }
                    if app.applicationID != records.last?.applicationID { Divider() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    // MARK: - Support Action Pill

    private var supportActionPill: some View {
        Button {
            if let url = URL(string: "https://purepets.qa/support") {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "headphones")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(palette.accentText)
                    .frame(width: 44, height: 44)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Language.isRTL() ? "دعم الشركاء" : "Partner support")
                        .font(PPBrandFont.bold(17, relativeTo: .body))
                        .foregroundStyle(palette.text)
                    Text(Language.isRTL() ? "هل تحتاج مساعدة بشأن طلبك؟" : "Need help with your application?")
                        .font(PPBrandFont.regular(13, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(palette.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityIdentifier("pro.access.partnerSupport")
    }

    // MARK: - Loading & Error States

    private var loadingCockpitView: some View {
        VStack(spacing: 18) {
            ProgressView()
                .scaleEffect(1.4)
            Text(Language.isRTL() ? "جارٍ تحميل حالة الحساب والاعتماد..." : "Loading partner state...")
                .font(PPBrandFont.medium(14, relativeTo: .body))
                .foregroundStyle(Color(.secondaryLabel))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorCockpitView(error: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(Color.red)
            Text(Language.isRTL() ? "تعذر تحميل حالة الشريك" : "Failed to load partner status")
                .font(PPBrandFont.bold(18, relativeTo: .title3))
                .foregroundStyle(Color(.label))
            Text(error)
                .font(PPBrandFont.regular(13.5, relativeTo: .body))
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button(Language.isRTL() ? "إعادة المحاولة" : "Retry") {
                refreshData()
            }
            .font(PPBrandFont.bold(14, relativeTo: .body))
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Subviews & Helpers

private struct PPStatusIdentityRow: View {
    let title: String
    let value: String
    var leftToRightValue: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    private var palette: PPProPalette { .resolve(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(PPBrandFont.medium(13, relativeTo: .caption))
                .foregroundStyle(palette.secondary)
            Text(value)
                .font(PPBrandFont.bold(17, relativeTo: .body))
                .foregroundStyle(palette.text)
                .environment(\.layoutDirection, leftToRightValue ? .leftToRight : direction)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Objective-C UIHostingController Bridge

@objc(PPProviderApplicationStatusStudioHostingController)
public final class PPProviderApplicationStatusStudioHostingController: UIViewController {
    private var onPresentApplyHandler: ((PPProviderType) -> Void)?
    private var onTransitionToDashboardHandler: (() -> Void)?
    private var onCloseHandler: (() -> Void)?
    @objc public var allowsAutomaticDashboardTransition = true
    @objc public var focusedApplicationID: String?
    @objc public var onOpenMarketplace: ((String) -> Bool)?
    @objc public var onRefreshMarketplace: ((String) -> Void)?
    @objc public var onAutomaticDashboardTransition: (() -> Void)?

    @objc public init(
        onPresentApply: ((PPProviderType) -> Void)? = nil,
        onTransitionToDashboard: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.onPresentApplyHandler = onPresentApply
        self.onTransitionToDashboardHandler = onTransitionToDashboard
        self.onCloseHandler = onClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.systemGroupedBackground

        let studioView = PPProviderApplicationStatusStudioView(
            onPresentApply: { [weak self] type in
                self?.onPresentApplyHandler?(type)
            },
            onTransitionToDashboard: { [weak self] in
                self?.onTransitionToDashboardHandler?()
            },
            onClose: { [weak self] in
                if let close = self?.onCloseHandler {
                    close()
                } else if let nav = self?.navigationController {
                    nav.popViewController(animated: true)
                } else {
                    self?.dismiss(animated: true, completion: nil)
                }
            },
            onAutomaticDashboardTransition: allowsAutomaticDashboardTransition ? { [weak self] in
                self?.onAutomaticDashboardTransition?()
            } : nil,
            focusedApplicationID: focusedApplicationID,
            onOpenMarketplace: onOpenMarketplace,
            onRefreshMarketplace: onRefreshMarketplace
        )

        let host = UIHostingController(rootView: studioView)
        self.addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(host.view)

        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: self.view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)
        ])

        host.didMove(toParent: self)
    }
}

// Delivery workforce requests are separate from commercial provider subscriptions.
// MARK: - Delivery access response contract
private struct PPDeliveryAccessResponse {
    struct Submission {
        let country: String
        let cities: [String]
        let transport: String
        let expectedRevision: Int?
    }

    let status: String
    let revision: Int
    let country: String
    let cities: [String]
    let transport: String
    let reason: String

    private static func invalid(_ code: Int) -> NSError {
        NSError(domain: "AccessGateway", code: code)
    }

    // Firebase callable responses bridge through NSNumber, including wrapped
    // protobuf integers. Booleans must never be accepted as revisions.
    private static func positiveRevision(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value.isFinite, value >= 1, value <= 9_007_199_254_740_991,
              value.rounded(.towardZero) == value else { return nil }
        return Int(exactly: value)
    }

    static func decode(_ data: Any, uid: String, submission: Submission?) throws -> Self? {
        guard !uid.isEmpty, let payload = data as? [String: Any] else { throw invalid(1) }
        let rows: [[String: Any]]
        if submission != nil {
            guard let row = payload["request"] as? [String: Any] else { throw invalid(2) }
            rows = [row]
        } else {
            guard let values = payload["requests"] as? [[String: Any]],
                  values.count <= 1 else { throw invalid(3) }
            rows = values
        }
        guard let row = rows.first else { return nil }
        guard row["uid"] as? String == uid,
              let status = row["status"] as? String,
              ["SUBMITTED", "UNDER_REVIEW", "INFORMATION_REQUIRED", "PROVISIONING", "ACTIVE", "REJECTED"].contains(status),
              let revision = positiveRevision(row["revision"]),
              let form = row["form"] as? [String: Any],
              let country = form["country"] as? String, !country.isEmpty,
              let city = form["city"] as? String,
              !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, city.count <= 100,
              let transport = form["transport"] as? String,
              ["car", "motorcycle", "bicycle", "other"].contains(transport) else { throw invalid(4) }

        // Read compatibility for older single-city records. Never infer
        // successful multi-city writes from a missing or null coverage array.
        let hasCoverage = form["cities"] != nil && !(form["cities"] is NSNull)
        let cities: [String]
        if hasCoverage {
            guard let values = form["cities"] as? [String],
                  (1...10).contains(values.count), values.first == city,
                  values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 100 }),
                  Set(values.map { $0.precomposedStringWithCompatibilityMapping.lowercased() }).count == values.count
            else { throw invalid(5) }
            cities = values
        } else {
            cities = [city]
        }

        if let submission {
            guard hasCoverage, cities == submission.cities, country == submission.country,
                  transport == submission.transport, status == "SUBMITTED"
            else { throw invalid(6) }
            if let expected = submission.expectedRevision {
                guard expected < 9_007_199_254_740_991,
                      revision == expected + 1 else { throw invalid(7) }
            }
        }
        return Self(status: status, revision: revision, country: country, cities: cities,
                    transport: transport, reason: row["reason"] as? String ?? "")
    }
}
// MARK: - End delivery access response contract

@MainActor
private struct PPDeliveryAccessApplicationCard: View {
    let uid: String
    let onVerify: () -> Void
    @State private var status: String? = nil
    @State private var reason = ""
    @State private var responseNote = ""
    @State private var revision: Int? = nil
    @State private var country = ""
    @State private var cities: [String] = []
    @State private var transport = "car"
    @State private var loaded = false
    @State private var busy = false
    @State private var failed = false
    @State private var showForm = false
    @State private var showCountrySelection = false
    @State private var showCitySelection = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme
    private var palette: PPProPalette { .resolve(scheme) }
    private var canSubmit: Bool { status == nil || status == "INFORMATION_REQUIRED" }
    private func l(_ key: String) -> String { Language.get("AccessGateway_" + key, alter: nil) }
    private var valid: Bool { Locale.Region.isoRegions.contains { $0.identifier == country } && (1...10).contains(cities.count) && cities.allSatisfy { !$0.isEmpty && $0.count <= 100 } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "steeringwheel")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(palette.accentText)
                    .frame(width: 48, height: 48)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(l("delivery"))
                        .font(PPBrandFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(l("body"))
                        .font(PPBrandFont.regular(15, relativeTo: .body))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if busy { ProgressView().accessibilityLabel(l("loading")) }
            if failed {
                Label(l("error"), systemImage: "exclamationmark.circle")
                    .foregroundStyle(palette.secondary)
                    .font(PPBrandFont.medium(14, relativeTo: .body))
            }
            if loaded {
                if let status {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(l(status), systemImage: status == "INFORMATION_REQUIRED" ? "exclamationmark.bubble" : status == "ACTIVE" ? "checkmark.shield" : "clock")
                            .font(PPBrandFont.bold(19, relativeTo: .headline))
                            .foregroundStyle(palette.accentText)
                            .accessibilityAddTraits(.isHeader)
                        if status == "INFORMATION_REQUIRED" {
                            Text(l("correctionInstructions"))
                                .font(PPBrandFont.medium(15, relativeTo: .body))
                                .foregroundStyle(palette.text)
                        } else if status == "UNDER_REVIEW" {
                            Text(l("reviewInProgress"))
                                .font(PPBrandFont.regular(15, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                        }
                        if !reason.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(l("reviewerMessage")).font(PPBrandFont.bold(14, relativeTo: .caption))
                                Text(reason).font(PPBrandFont.regular(16, relativeTo: .body))
                            }
                            .foregroundStyle(palette.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("pro.access.status")
                }
                if canSubmit {
                    if showForm {
                        applicationForm
                    } else {
                        Button { showForm = true } label: {
                            Text(l(status == "INFORMATION_REQUIRED" ? "respond" : "delivery"))
                                .font(.headline.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .foregroundStyle(busy ? palette.secondary : Color.white)
                                .background(busy ? palette.surfaceElevated : palette.accentStrong,
                                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PPProHomeControlStyle())
                        .disabled(busy)
                        .accessibilityIdentifier("pro.access.delivery")
                    }
                }
                if status == "ACTIVE" { Button(action: onVerify) { Text(l("verify")).frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.borderedProminent).disabled(busy) }
            }
            Button { Task { await perform(submit: false) } } label: {
                Label(l("refresh"), systemImage: "arrow.clockwise")
                    .font(PPBrandFont.medium(15, relativeTo: .body))
                    .foregroundStyle(palette.accentText)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.plain).disabled(busy)
        }
        .font(PPBrandFont.medium(16, relativeTo: .body))
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
        .task(id: uid) {
            await perform(submit: false)
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { break }
                if scenePhase == .active && !showForm { await perform(submit: false) }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && !showForm { Task { await perform(submit: false) } }
        }
        .sheet(isPresented: $showCountrySelection) {
            PPDeliveryCountrySelection(selected: country) { selection in
                if country != selection { cities = [] }
                country = selection
                showCountrySelection = false
            }
        }
        .sheet(isPresented: $showCitySelection) {
            PPDeliveryCitySelection(country: country, initial: cities) { selected in
                cities = selected
                showCitySelection = false
            }
        }
    }

    private var locale: Locale { Locale(identifier: Language.isRTL() ? "ar" : "en") }
    private func nameForCountry(_ code: String) -> String { locale.localizedString(forRegionCode: code) ?? code }
    private var applicationForm: some View {
        VStack(alignment: .leading, spacing: 15) {
            if status == "INFORMATION_REQUIRED" {
                VStack(alignment: .leading, spacing: 7) {
                    Text(l("responseTitle")).font(PPBrandFont.bold(17, relativeTo: .headline)).foregroundStyle(palette.text)
                    TextField(l("responsePlaceholder"), text: $responseNote, axis: .vertical)
                        .font(PPBrandFont.regular(16, relativeTo: .body))
                        .foregroundStyle(palette.text)
                        .lineLimit(3...6)
                        .padding(12)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                        .onChange(of: responseNote) { value in
                            if value.utf16.count > 1000 {
                                responseNote = String(decoding: value.utf16.prefix(1000), as: UTF16.self)
                            }
                        }
                        .disabled(busy)
                        .accessibilityIdentifier("pro.delivery.responseNote")
                    Text(l("responsePrivacy")).font(PPBrandFont.regular(13, relativeTo: .caption)).foregroundStyle(palette.secondary)
                }
            }
            Text(l("locationTitle")).font(PPBrandFont.bold(17, relativeTo: .headline)).foregroundStyle(palette.text)
            Button { showCountrySelection = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "globe").font(.system(size: 20, weight: .medium)).foregroundStyle(palette.accentText)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l("selectCountry")).font(PPBrandFont.medium(13, relativeTo: .caption)).foregroundStyle(palette.secondary)
                        Text(country.isEmpty ? l("chooseCountry") : nameForCountry(country))
                            .font(PPBrandFont.bold(17, relativeTo: .body)).foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.secondary)
                }.padding(13).frame(minHeight: 58).background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier("pro.delivery.country")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(Language.isRTL() ? "نطاق التغطية" : "Service coverage")
                        .font(PPBrandFont.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Spacer(minLength: 0)
                    Text("\(cities.count)/10")
                        .font(PPBrandFont.medium(13, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }
                ForEach(cities, id: \.self) { city in
                    HStack(spacing: 9) {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(palette.accentText).accessibilityHidden(true)
                        Text(city).font(PPBrandFont.medium(16, relativeTo: .body)).foregroundStyle(palette.text)
                        Spacer(minLength: 0)
                        if city == cities.first {
                            Text(Language.isRTL() ? "أساسية" : "Primary").font(PPBrandFont.medium(12, relativeTo: .caption)).foregroundStyle(palette.secondary)
                        }
                        Button { cities.removeAll { $0 == city } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(palette.secondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain).disabled(busy)
                        .accessibilityLabel((Language.isRTL() ? "إزالة " : "Remove ") + city)
                    }
                    .padding(.leading, 10)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                }
                Button { showCitySelection = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle").font(.system(size: 23, weight: .medium))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cities.isEmpty ? (Language.isRTL() ? "اختر مدن التوصيل" : "Choose delivery cities") : (Language.isRTL() ? "تعديل المدن" : "Edit cities"))
                                .font(PPBrandFont.bold(16, relativeTo: .body))
                            Text(country.isEmpty ? (Language.isRTL() ? "اختر الدولة أولاً" : "Choose a country first") : (Language.isRTL() ? "أضف حتى ١٠ مدن" : "Add up to 10 cities"))
                                .font(PPBrandFont.regular(13, relativeTo: .caption))
                                .foregroundStyle(palette.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentText)
                    .padding(12).frame(minHeight: 52)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).disabled(busy || country.isEmpty)
                .accessibilityIdentifier("pro.delivery.city")
            }
            Text(l("transport")).font(PPBrandFont.bold(17, relativeTo: .headline)).foregroundStyle(palette.text)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                ForEach(["car","motorcycle","bicycle","other"], id: \.self) { value in
                    let selected = transport == value
                    Button { transport = value } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: transportIcon(value)).font(.system(size: 20, weight: .medium)).accessibilityHidden(true)
                                Spacer(minLength: 0)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).accessibilityHidden(true)
                            }
                            Text(l(value)).font(PPBrandFont.medium(15, relativeTo: .body))
                                .fixedSize(horizontal: false, vertical: true)
                        }.foregroundStyle(selected ? palette.accentText : palette.text)
                            .padding(12).frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                            .background(selected ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? palette.accent : palette.hairline, lineWidth: 1))
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("pro.delivery.transport." + value).disabled(busy)
                }
            }
            Label(l("reviewNote"), systemImage: "shield.checkered")
                .font(PPBrandFont.regular(14, relativeTo: .body)).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { await perform(submit: true) } } label: {
                Label(l(status == "INFORMATION_REQUIRED" ? "resubmit" : "submit"), systemImage: "arrow.forward")
                    .font(PPBrandFont.bold(17, relativeTo: .body))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(valid && !busy ? Color.white : palette.secondary)
                    .background(valid && !busy ? palette.accentStrong : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 15))
            }.buttonStyle(.plain).disabled(busy || !valid || !loaded)
                .accessibilityIdentifier("pro.delivery.submit")
        }
    }
    private func transportIcon(_ value: String) -> String {
        switch value { case "car": return "car.side"; case "motorcycle": return "motorcycle"; case "bicycle": return "bicycle"; default: return "ellipsis.circle" }
    }
    private func perform(submit: Bool) async {
        let session = PPProSessionCoordinator.shared()
        guard !busy, !uid.isEmpty, session.activeUID == uid, session.currentUser()?.uid == uid, let functions = session.activeFunctions() else { return }
        if submit && (!loaded || !canSubmit || !valid) { return }
        let generation = session.sessionGeneration
        busy = true; failed = false
        defer { busy = false }
        do {
            // Snapshot the submitted fields before suspension so the returned
            // projection is compared with the actual command, not later edits.
            let expectedSubmission: PPDeliveryAccessResponse.Submission?
            let result: HTTPSCallableResult
            if submit {
                let correctionRevision: Int?
                if status == "INFORMATION_REQUIRED" {
                    guard let revision else { throw NSError(domain: "AccessGateway", code: 7) }
                    correctionRevision = revision
                } else {
                    correctionRevision = nil
                }
                let command = PPDeliveryAccessResponse.Submission(
                    country: country, cities: cities, transport: transport,
                    expectedRevision: correctionRevision
                )
                expectedSubmission = command
                var submission: [String: Any] = ["country": command.country, "city": command.cities.first ?? "", "cities": command.cities, "transport": command.transport]
                if let revision = correctionRevision {
                    submission["expectedRevision"] = revision
                    submission["responseNote"] = responseNote
                }
                result = try await functions.httpsCallable("submitDeliveryAccessRequest").call(submission)
            } else {
                expectedSubmission = nil
                result = try await functions.httpsCallable("getMyAccessRequests").call([String: Any]())
            }
            guard !Task.isCancelled, session.activeUID == uid, session.sessionGeneration == generation, session.currentUser()?.uid == uid else { return }
            if let row = try PPDeliveryAccessResponse.decode(result.data, uid: uid, submission: expectedSubmission) {
                if revision != row.revision { responseNote = "" }
                revision = row.revision
                status = row.status
                reason = row.reason
                country = row.country
                cities = row.cities
                transport = row.transport
            } else {
                status = nil; reason = ""; revision = nil; responseNote = ""
            }
            loaded = true; if submit { showForm = false }
        } catch {
            guard !Task.isCancelled, session.activeUID == uid,
                  session.sessionGeneration == generation, session.currentUser()?.uid == uid else { return }
            let failure = error as NSError
            // Diagnostic category only: never log identities, phone numbers,
            // reviewer notes, application payloads, or authentication tokens.
            NSLog("[ProAccess] %@ failed (%@:%ld)",
                  submit ? "submit" : "status",
                  failure.domain == "AccessGateway" ? "response-contract" : "callable",
                  failure.code)
            failed = true
            loaded = false
        }
    }
}

private struct PPDeliveryCitySelection: View {
    let country: String
    let onSelect: ([String]) -> Void
    @State private var selected: [String]
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var palette: PPProPalette { .resolve(scheme) }
    private var rtl: Bool { Language.isRTL() }
    init(country: String, initial: [String], onSelect: @escaping ([String]) -> Void) {
        self.country = country
        self.onSelect = onSelect
        _selected = State(initialValue: initial)
    }
    private var clean: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func key(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased()
    }
    private func contains(_ value: String) -> Bool { selected.contains { key($0) == key(value) } }
    private var suggestions: [String] {
        let values: [String]
        switch country {
        case "QA": values = rtl ? ["الدوحة", "الوكرة", "الريان", "لوسيل", "الخور", "دخان", "الشحانية", "أم صلال"] : ["Doha", "Al Wakrah", "Al Rayyan", "Lusail", "Al Khor", "Dukhan", "Al Shahaniya", "Umm Salal"]
        case "EG": values = rtl ? ["القاهرة", "الجيزة", "الإسكندرية", "المنصورة", "طنطا", "أسوان", "الأقصر"] : ["Cairo", "Giza", "Alexandria", "Mansoura", "Tanta", "Aswan", "Luxor"]
        default: values = []
        }
        return values.filter { !contains($0) && (clean.isEmpty || $0.localizedCaseInsensitiveContains(clean)) }
    }
    private func append(_ city: String) {
        guard !city.isEmpty, city.count <= 100, selected.count < 10, !contains(city) else { return }
        selected.append(city); query = ""
    }
    var body: some View {
        NavigationStack {
            List {
                Section(rtl ? "المدن المختارة" : "Selected cities") {
                    if selected.isEmpty {
                        Text(rtl ? "لم تختر مدناً بعد" : "No cities selected").foregroundStyle(palette.secondary)
                    }
                    ForEach(selected, id: \.self) { city in
                        Button { selected.removeAll { $0 == city } } label: {
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accentText)
                                Text(city).foregroundStyle(palette.text)
                                Spacer()
                                Image(systemName: "minus.circle").foregroundStyle(palette.secondary)
                            }.frame(minHeight: 44)
                        }.buttonStyle(.plain)
                        .accessibilityLabel((rtl ? "إزالة " : "Remove ") + city)
                    }
                }
                if !suggestions.isEmpty {
                    Section(rtl ? "مدن مقترحة" : "Suggested cities") {
                        ForEach(suggestions, id: \.self) { city in
                            Button { append(city) } label: {
                                HStack {
                                    Text(city).foregroundStyle(palette.text)
                                    Spacer()
                                    Image(systemName: "plus.circle").foregroundStyle(palette.accentText)
                                }.frame(minHeight: 44)
                            }.buttonStyle(.plain).disabled(selected.count >= 10)
                        }
                    }
                }
                Section {
                    TextField(rtl ? "اسم المدينة" : "City name", text: $query)
                        .font(PPBrandFont.medium(16, relativeTo: .body))
                        .onChange(of: query) { _, value in query = String(value.prefix(100)) }
                    Button { append(clean) } label: {
                        Label(rtl ? "إضافة مدينة" : "Add city", systemImage: "plus.circle")
                    }.disabled(clean.isEmpty || contains(clean) || selected.count >= 10)
                } header: { Text(rtl ? "ابحث أو أضف مدينة" : "Find or add a city") }
            }
            .font(PPBrandFont.medium(16, relativeTo: .body))
            .navigationTitle(rtl ? "مدن التوصيل" : "Delivery cities")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(rtl ? "إلغاء" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(rtl ? "تم" : "Done") { onSelect(selected) }
                }
            }
        }.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }
}

private struct PPDeliveryCountrySelection: View {
    let selected: String
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    private var palette: PPProPalette { .resolve(scheme) }
    private var locale: Locale { Locale(identifier: Language.isRTL() ? "ar" : "en") }
    private func l(_ key: String) -> String { Language.get("AccessGateway_" + key, alter: nil) }
    private func name(_ code: String) -> String { locale.localizedString(forRegionCode: code) ?? code }
    private var codes: [String] {
        Locale.Region.isoRegions.map(\.identifier).filter { code in
            code.count == 2 && (query.isEmpty || name(code).localizedCaseInsensitiveContains(query) ||
                code.localizedCaseInsensitiveContains(query) || (Locale(identifier: "en").localizedString(forRegionCode: code) ?? "").localizedCaseInsensitiveContains(query))
        }.sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
    }
    var body: some View {
        NavigationStack {
            List {
                ForEach(codes, id: \.self) { code in
                    Button { onSelect(code) } label: {
                        HStack(spacing: 12) {
                            Text(name(code)).font(PPBrandFont.medium(17, relativeTo: .body)).foregroundStyle(palette.text)
                            Spacer(minLength: 0)
                            Text(code).font(PPBrandFont.medium(13, relativeTo: .caption)).foregroundStyle(palette.secondary)
                            if selected == code { Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accentText) }
                        }.frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityAddTraits(selected == code ? .isSelected : [])
                }
            }.searchable(text: $query, prompt: l("chooseCountry"))
                .navigationTitle(l("selectCountry")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Language.get("Cancel", alter: nil)) { dismiss() }.font(PPBrandFont.medium(16, relativeTo: .body)) } }
        }.environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Partner teams

private struct PPTeamMember: Decodable, Identifiable {
    let memberUid: String
    let role: String
    let branchId: String
    let branchName: String?
    let status: String
    let version: Int
    let profileId: String?
    let providerType: String?
    let name: String?
    var id: String { profileId ?? memberUid }
    var isOwner: Bool { role == "owner" }
    static let roles = ["manager", "inventory_staff", "fulfillment_staff", "finance_viewer"]

    var valid: Bool {
        !memberUid.isEmpty && !memberUid.contains("/") &&
        (isOwner || Self.roles.contains(role)) &&
        ["invited", "active", "suspended", "removed"].contains(status) &&
        (isOwner ? version == 0 && status == "active" : version > 0) &&
        (role != "finance_viewer" || branchId.isEmpty)
    }
}

private struct PPTeamBranch: Decodable, Identifiable {
    let id: String
    let name: String
}

private struct PPTeamSummary: Decodable {
    struct Pending: Decodable {
        let currency: String
        let amount: Decimal
    }
    let products: Int?
    let units: Int?
    let openOrders: Int?
    let pending: [Pending]?
    let truncated: Bool
}

private struct PPTeamResponse: Decodable {
    let ok: Bool
    let contractVersion: Int
    let owned: [PPTeamMember]?
    let memberships: [PPTeamMember]?
    let shop: PPTeamMember?
    let branches: [PPTeamBranch]?
    let members: [PPTeamMember]?
    let summary: PPTeamSummary?
    let member: PPTeamMember?
    let nextCursor: String?
    let nextBranchCursor: String?
}

private struct PPTeamChange: Identifiable {
    let id = UUID().uuidString
    let action: String
    let profile: String
    let member: String
    let version: Int
    let role: String
    let branch: String
    let scope: String
    let business: String

    var payload: [String: any Sendable] {
        var values: [String: any Sendable] = ["action": action, "profileId": profile,
            "commandId": id, "expectedVersion": version]
        if !["accept", "decline"].contains(action) { values["memberUid"] = member }
        if ["invite", "change"].contains(action) {
            values["role"] = role
            values["branchId"] = branch
        }
        return values
    }

    var result: String {
        switch action {
        case "accept": return "active"
        case "remove", "decline": return "removed"
        case "suspend": return "suspended"
        default: return "invited"
        }
    }
}

@MainActor
struct PPPartnerTeamSheet: View {
    let uid: String
    private let generation: UInt
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus: String?
    @State private var owned: [PPTeamMember] = []
    @State private var memberships: [PPTeamMember] = []
    @State private var shop: PPTeamMember?
    @State private var members: [PPTeamMember] = []
    @State private var branches: [PPTeamBranch] = []
    @State private var summary: PPTeamSummary?
    @State private var cursor: String?
    @State private var branchCursor: String?
    @State private var memberUID = ""
    @State private var selectedRole = "inventory_staff"
    @State private var branchID = ""
    @State private var editing = false
    @State private var original: PPTeamMember?
    @State private var confirm: PPTeamChange?
    @State private var uncertain: PPTeamChange?
    @State private var loading = false
    @State private var loaded = false
    @State private var failure: String?
    @State private var success: String?
    @State private var epoch = UUID()
    @State private var copiedID = false
    @State private var copiedMemberID = false

    init(uid: String, profileID: String? = nil) {
        self.uid = uid
        generation = PPProSessionCoordinator.shared().sessionGeneration
        _focus = State(initialValue: profileID)
    }

    private var palette: PPProPalette { .resolve(colorScheme) }
    private var rtl: Bool { Language.isRTL() }
    private func ui(_ ar: String, _ en: String) -> String { rtl ? ar : en }
    private func t(_ key: String) -> String { Language.get("PartnerTeam_" + key, alter: nil) }
    private func label(_ value: String) -> String { "\u{2068}\(value)\u{2069}" }
    private func name(_ entry: PPTeamMember) -> String {
        if let value = entry.name, !value.isEmpty { return label(value) }
        let kind: PPProviderType = entry.providerType == "pharmacy" ? .pharmacy : .marketplace
        let title = PPProviderApplicationManager.localizedTitle(for: kind)
        return [title, label(entry.profileId ?? entry.memberUid)].joined(separator: " · ")
    }
    private func branchTitle(_ branch: PPTeamBranch) -> String {
        label(branch.name.isEmpty ? branch.id : branch.name)
    }
    private func scope(_ row: PPTeamMember) -> String {
        if row.branchId.isEmpty { return t("all") }
        if let name = row.branchName, !name.isEmpty { return label(name) }
        return label(row.branchId)
    }
    private var current: Bool {
        let session = PPProSessionCoordinator.shared()
        return !uid.isEmpty && session.activeUID == uid && session.currentUser()?.uid == uid &&
            session.sessionGeneration == generation && !session.isSuspendedOrLocked && !session.isTransitionInProgress
    }
    private var title: String {
        if editing { return t(original == nil ? "invite" : "edit") }
        if let shop { return name(shop) }
        return t("title")
    }

    private func roleIcon(_ role: String) -> String {
        switch role {
        case "owner": return "crown.fill"
        case "manager": return "person.badge.shield.checkmark.fill"
        case "inventory_staff": return "shippingbox.fill"
        case "fulfillment_staff": return "bag.fill"
        case "finance_viewer": return "chart.bar.doc.horizontal.fill"
        default: return "person.fill"
        }
    }

    private func businessIcon(_ entry: PPTeamMember) -> String {
        entry.providerType == "pharmacy" ? "cross.case.fill" : "storefront.fill"
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "active": return Color(uiColor: .systemGreen)
        case "invited": return Color(uiColor: .systemOrange)
        case "suspended": return Color(uiColor: .systemRed)
        default: return palette.secondary
        }
    }

    private func statusIcon(_ status: String) -> String {
        switch status {
        case "active": return "checkmark.circle.fill"
        case "invited": return "clock.badge.exclamationmark.fill"
        case "suspended": return "pause.circle.fill"
        default: return "xmark.circle.fill"
        }
    }

    private var pendingInvitations: [PPTeamMember] {
        memberships.filter { $0.status == "invited" }
    }

    private var otherMemberships: [PPTeamMember] {
        memberships.filter { $0.status != "invited" }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let failure {
                            failureCard(failure)
                        } else {
                            if let success {
                                successBanner(success)
                            }
                            if loading && !loaded {
                                loadingCard
                            }
                            if loaded {
                                if let shop {
                                    if editing { editor(shop) } else { detail(shop) }
                                } else {
                                    directory
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
                .refreshable {
                    guard !editing, uncertain == nil else { return }
                    await fetch()
                }
                .disabled(loading)

                if loading && loaded {
                    Color.black.opacity(0.08).ignoresSafeArea()
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(palette.accent)
                        Text(t("checking"))
                            .font(PPFont.medium(15, relativeTo: .callout))
                            .foregroundStyle(palette.text)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
                    .shadow(color: palette.shadow, radius: 14, y: 6)
                }
            }
            .privacySensitive()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Language.get(editing ? "Cancel" : "Close", alter: nil)) {
                        if editing { editing = false; original = nil; failure = nil; uncertain = nil }
                        else { dismiss() }
                    }
                    .font(PPFont.medium(16, relativeTo: .body))
                    .disabled(loading && editing)
                }
                ToolbarItem(placement: .primaryAction) {
                    if !editing {
                        Button { reload() } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .accessibilityLabel(t("refresh"))
                        .disabled(loading)
                    }
                }
            }
        }
        .tint(palette.accentText)
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .interactiveDismissDisabled(loading && uncertain != nil)
        .confirmationDialog(confirm.map { t($0.action) } ?? t("title"),
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible, presenting: confirm) { change in
            Button(t(change.action), role: ["suspend", "remove", "decline"].contains(change.action) ? .destructive : nil) {
                submit(change)
            }
            Button(Language.get("Cancel", alter: nil), role: .cancel) {}
        } message: { change in
            Text([change.business, label(change.member), t(change.role), change.scope, t(change.action + "Hint")].joined(separator: "\n"))
        }
        .task { if !loaded { await fetch() } }
        .onChange(of: scene) { _, phase in
            if phase == .active && !loading && !editing && uncertain == nil { reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
            epoch = UUID()
            clearPage()
            confirm = nil
            uncertain = nil
            dismiss()
        }
        .onDisappear { epoch = UUID() }
        .accessibilityIdentifier("pro.partner.team")
    }

    // MARK: - Surface Primitives

    private func studioCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 1 / UIScreen.main.scale)
        )
        .shadow(color: palette.isDark ? .clear : palette.shadow.opacity(0.6), radius: 10, y: 3)
    }

    private var fadedDivider: some View {
        LinearGradient(
            stops: [
                .init(color: palette.hairline.opacity(0), location: 0),
                .init(color: palette.hairline, location: 0.16),
                .init(color: palette.hairline, location: 0.84),
                .init(color: palette.hairline.opacity(0), location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 1)
        .accessibilityHidden(true)
    }

    private func sectionHeader(_ text: String, count: Int? = nil, accentColor: Color? = nil) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(PPFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text(count.formatted())
                    .font(PPFont.bold(12, relativeTo: .caption).monospacedDigit())
                    .foregroundStyle(accentColor ?? palette.accentText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background((accentColor ?? palette.accent).opacity(0.12), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func statusBadge(_ status: String) -> some View {
        let color = statusColor(status)
        return HStack(spacing: 5) {
            Image(systemName: statusIcon(status))
                .font(.system(size: 11, weight: .semibold))
            Text(t(status))
                .font(PPFont.bold(12, relativeTo: .caption))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }

    private func metaChip(icon: String, text: String, tint: Color? = nil) -> some View {
        let fg = tint ?? palette.secondary
        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(PPFont.medium(13, relativeTo: .caption))
                .lineLimit(1)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(palette.canvas, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 0.75))
    }

    private func copyText(_ value: String, flag: Binding<Bool>) {
        UIPasteboard.general.string = value
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8)) {
            flag.wrappedValue = true
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                flag.wrappedValue = false
            }
        }
    }

    // MARK: - Status Cards (Loading, Success, Failure)

    private var loadingCard: some View {
        studioCard {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(palette.accent)
                Text(t("checking"))
                    .font(PPFont.medium(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
        }
    }

    private func successBanner(_ key: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(uiColor: .systemGreen))
            Text(t(key))
                .font(PPFont.bold(15, relativeTo: .callout))
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { success = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(uiColor: .systemGreen).opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(uiColor: .systemGreen).opacity(0.28), lineWidth: 1)
        )
    }

    private func failureCard(_ key: String) -> some View {
        studioCard {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(uiColor: .systemOrange).opacity(0.14))
                        .frame(width: 42, height: 42)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .systemOrange))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(t(key))
                        .font(PPFont.medium(15, relativeTo: .body))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 10) {
                if let uncertain {
                    Button {
                        submit(uncertain)
                    } label: {
                        Label(t("retry"), systemImage: "arrow.clockwise")
                            .font(PPFont.bold(15, relativeTo: .callout))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
                HStack(spacing: 10) {
                    Button {
                        reload()
                    } label: {
                        Label(t("refresh"), systemImage: "arrow.triangle.2.circlepath")
                            .font(PPFont.bold(14, relativeTo: .callout))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    if focus != nil {
                        Button {
                            focus = nil
                            reload()
                        } label: {
                            Text(t("allTeams"))
                                .font(PPFont.bold(14, relativeTo: .callout))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    // MARK: - Directory (Account Pass + Invitations + Teams + Owned)

    @ViewBuilder private var directory: some View {
        accountPassCard

        if !pendingInvitations.isEmpty {
            sectionHeader(t("invited"), count: pendingInvitations.count, accentColor: Color(uiColor: .systemOrange))
            ForEach(pendingInvitations) { row in
                invitationCard(row)
            }
        }

        if !otherMemberships.isEmpty {
            sectionHeader(t("inbox"), count: otherMemberships.count)
            VStack(spacing: 12) {
                ForEach(otherMemberships) { row in
                    if row.status == "active" {
                        openShop(row)
                    } else {
                        inactiveMembershipCard(row)
                    }
                }
            }
        }

        if !owned.isEmpty {
            sectionHeader(t("owned"), count: owned.count)
            VStack(spacing: 12) {
                ForEach(owned) { row in
                    openShop(row)
                }
            }
        }

        if owned.isEmpty && memberships.isEmpty && cursor == nil {
            emptyDirectoryCard
        }

        if cursor != nil {
            more()
        }
    }

    private var accountPassCard: some View {
        studioCard {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.accent.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("myID"))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Text(t("about"))
                        .font(PPFont.regular(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            fadedDivider

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(verbatim: uid)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.text)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .environment(\.layoutDirection, .leftToRight)
                        .privacySensitive()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(palette.canvas, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )

                HStack(spacing: 10) {
                    Button {
                        copyText(uid, flag: $copiedID)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: copiedID ? "checkmark.circle.fill" : "doc.on.doc.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text(copiedID ? ui("تم النسخ", "Copied") : ui("نسخ المعرّف", "Copy ID"))
                                .font(PPFont.bold(14, relativeTo: .callout))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            (copiedID ? Color(uiColor: .systemGreen) : palette.accent),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: uid) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                            Text(ui("مشاركة", "Share"))
                                .font(PPFont.bold(14, relativeTo: .callout))
                        }
                        .foregroundStyle(palette.accentText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(palette.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func invitationCard(_ row: PPTeamMember) -> some View {
        studioCard {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(uiColor: .systemOrange).opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: businessIcon(row))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .systemOrange))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(name(row))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    HStack(spacing: 6) {
                        metaChip(icon: roleIcon(row.role), text: t(row.role), tint: palette.text)
                        metaChip(icon: "mappin.and.ellipse", text: scope(row))
                    }
                }
                Spacer(minLength: 0)
            }

            Text(t(row.role + "Hint"))
                .font(PPFont.regular(14, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            fadedDivider

            HStack(spacing: 10) {
                Button {
                    review("accept", row, shop: row)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text(t("accept"))
                            .font(PPFont.bold(15, relativeTo: .callout))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    review("decline", row, shop: row)
                } label: {
                    Text(t("decline"))
                        .font(PPFont.bold(14, relativeTo: .callout))
                        .foregroundStyle(Color(uiColor: .systemRed))
                        .frame(minHeight: 46)
                        .padding(.horizontal, 16)
                        .background(Color(uiColor: .systemRed).opacity(0.10), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func inactiveMembershipCard(_ row: PPTeamMember) -> some View {
        studioCard {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.canvas)
                        .frame(width: 42, height: 42)
                    Image(systemName: businessIcon(row))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(name(row))
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Text([t(row.role), scope(row)].joined(separator: " · "))
                        .font(PPFont.regular(13, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 8)
                statusBadge(row.status)
            }
        }
    }

    private var emptyDirectoryCard: some View {
        studioCard {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.10))
                        .frame(width: 64, height: 64)
                    Image(systemName: "person.2.wave.2.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                VStack(spacing: 6) {
                    Text(ui("لا توجد فرق أو دعوات بعد", "No teams or invitations yet"))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .multilineTextAlignment(.center)
                    Text(t("empty"))
                        .font(PPFont.regular(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }

    private func shopTitle(_ row: PPTeamMember) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name(row))
                .font(PPFont.bold(17, relativeTo: .headline))
                .foregroundStyle(palette.text)
            HStack(spacing: 6) {
                metaChip(icon: roleIcon(row.role), text: t(row.role), tint: row.isOwner ? palette.accentText : palette.text)
                metaChip(icon: "mappin.and.ellipse", text: scope(row))
            }
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func openShop(_ row: PPTeamMember) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            focus = row.profileId
            reload()
        } label: {
            studioCard {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill((row.isOwner ? palette.accent : Color(uiColor: .systemBlue)).opacity(0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: row.isOwner ? "crown.fill" : businessIcon(row))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(row.isOwner ? palette.accent : Color(uiColor: .systemBlue))
                    }
                    shopTitle(row)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 6) {
                        statusBadge(row.status)
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Workspace Detail Studio

    @ViewBuilder private func detail(_ row: PPTeamMember) -> some View {
        Button {
            focus = nil
            reload()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 12, weight: .bold))
                Text(t("allTeams"))
                    .font(PPFont.bold(14, relativeTo: .callout))
            }
            .foregroundStyle(palette.accentText)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(palette.accent.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)

        studioCard {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(palette.accent.opacity(0.12))
                        .frame(width: 50, height: 50)
                    Image(systemName: row.isOwner ? "crown.fill" : businessIcon(row))
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(name(row))
                        .font(PPFont.bold(19, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                    HStack(spacing: 6) {
                        statusBadge(row.status)
                        metaChip(icon: roleIcon(row.role), text: t(row.role), tint: palette.text)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                metaChip(icon: "mappin.and.ellipse", text: scope(row))
            }

            fadedDivider

            Text(t(row.role + "Hint"))
                .font(PPFont.regular(14, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let summary {
            sectionHeader(t("overview"))
            overviewDeck(summary)
        }

        if row.isOwner {
            sectionHeader(t("members"), count: members.count)

            Button {
                edit(nil)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 16, weight: .bold))
                    Text(t("invite"))
                        .font(PPFont.bold(15, relativeTo: .callout))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pro.partner.team.invite")

            if members.isEmpty {
                studioCard {
                    HStack(spacing: 12) {
                        Image(systemName: "person.3")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(palette.secondary)
                        Text(t("emptyMembers"))
                            .font(PPFont.regular(14, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 6)
                }
            } else {
                VStack(spacing: 12) {
                    ForEach(members) { member in
                        memberRowCard(member)
                    }
                }
            }

            if cursor != nil {
                more()
            }
        }
    }

    private func overviewDeck(_ summary: PPTeamSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let hasCounts = summary.products != nil || summary.units != nil || summary.openOrders != nil
            if hasCounts {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    if let count = summary.products {
                        kpiTile(title: t("products"), value: count.formatted(), icon: "shippingbox.fill", tint: Color(uiColor: .systemBlue))
                    }
                    if let count = summary.units {
                        kpiTile(title: t("units"), value: count.formatted(), icon: "cube.box.fill", tint: Color(uiColor: .systemTeal))
                    }
                    if let count = summary.openOrders {
                        kpiTile(title: t("orders"), value: count.formatted(), icon: "bag.fill", tint: palette.accent)
                    }
                }
            }

            if let payments = summary.pending {
                studioCard {
                    HStack(spacing: 8) {
                        Image(systemName: "banknote.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .systemGreen))
                        Text(t("pending"))
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.text)
                    }
                    if payments.isEmpty {
                        Text(t("noPending"))
                            .font(PPFont.regular(14, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(payments, id: \.currency) { balance in
                                HStack {
                                    Text(balance.currency)
                                        .font(PPFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(palette.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(palette.canvas, in: Capsule())
                                    Spacer()
                                    Text(balance.amount, format: .currency(code: balance.currency))
                                        .font(PPFont.bold(20, relativeTo: .title3).monospacedDigit())
                                        .foregroundStyle(palette.text)
                                }
                            }
                        }
                    }
                }
            }

            if summary.truncated {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .systemOrange))
                    Text(t("partial"))
                        .font(PPFont.regular(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .systemOrange).opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func kpiTile(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(PPFont.bold(24, relativeTo: .title2).monospacedDigit())
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(PPFont.medium(13, relativeTo: .footnote))
                .foregroundStyle(palette.secondary)
                .lineLimit(2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 1 / UIScreen.main.scale)
        )
    }

    private func memberRowCard(_ member: PPTeamMember) -> some View {
        Button {
            edit(member)
        } label: {
            studioCard {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.accent.opacity(0.10))
                            .frame(width: 42, height: 42)
                        Image(systemName: roleIcon(member.role))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(label(member.memberUid))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 6) {
                            metaChip(icon: roleIcon(member.role), text: t(member.role), tint: palette.text)
                            metaChip(icon: "mappin.and.ellipse", text: scope(member))
                        }
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 6) {
                        statusBadge(member.status)
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func more(branches: Bool = false) -> some View {
        Button {
            Task { await fetch(page: branches ? .branches : .people) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text(t(branches ? "moreBranches" : "more"))
                    .font(PPFont.bold(14, relativeTo: .callout))
            }
            .foregroundStyle(palette.accentText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Invite & Access Editor

    private func edit(_ member: PPTeamMember?) {
        success = nil
        original = member
        memberUID = member?.memberUid ?? ""
        selectedRole = member?.role ?? "inventory_staff"
        branchID = member?.branchId ?? ""
        editing = true
    }

    private var cleanUID: String { memberUID.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validInvite: Bool {
        !cleanUID.isEmpty && cleanUID != uid && !cleanUID.contains("/") && cleanUID.utf16.count <= 128 &&
            (branchID.isEmpty || branches.contains { $0.id == branchID })
    }

    @ViewBuilder private func editor(_ row: PPTeamMember) -> some View {
        let action = original == nil || original?.status == "removed" ? "invite" : "change"

        // Recipient Identity Card
        sectionHeader(name(row))
        studioCard {
            if let original {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("recipient"))
                            .font(PPFont.medium(13, relativeTo: .footnote))
                            .foregroundStyle(palette.secondary)
                        Text(verbatim: original.memberUid)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.text)
                            .textSelection(.enabled)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    Spacer(minLength: 8)
                    Button {
                        copyText(original.memberUid, flag: $copiedMemberID)
                    } label: {
                        Image(systemName: copiedMemberID ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(copiedMemberID ? Color(uiColor: .systemGreen) : palette.accentText)
                            .frame(width: 40, height: 40)
                            .background(palette.canvas, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                fadedDivider
                HStack {
                    Text(ui("الحالة الحالية", "Current status"))
                        .font(PPFont.medium(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                    Spacer()
                    statusBadge(original.status)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(t("recipient"))
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.text)
                        Spacer()
                        Button {
                            if let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                memberUID = pasted
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(ui("لصق", "Paste"))
                                    .font(PPFont.bold(13, relativeTo: .caption))
                            }
                            .foregroundStyle(palette.accentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.accent.opacity(0.11), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        TextField(t("recipient"), text: $memberUID)
                            .font(.system(size: 15, weight: .medium, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .environment(\.layoutDirection, .leftToRight)
                            .accessibilityIdentifier("pro.partner.team.uid")

                        if !memberUID.isEmpty {
                            Button {
                                memberUID = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(palette.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(palette.canvas, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(cleanUID == uid && !cleanUID.isEmpty ? Color(uiColor: .systemRed) : palette.hairline, lineWidth: 1)
                    )

                    Text(t("uidHint"))
                        .font(PPFont.regular(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        // Interactive Role Selection Cards
        sectionHeader(t("role"))
        VStack(spacing: 10) {
            ForEach(PPTeamMember.roles, id: \.self) { role in
                let isSelected = selectedRole == role
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                        selectedRole = role
                        if role == "finance_viewer" { branchID = "" }
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill((isSelected ? palette.accent : palette.secondary).opacity(isSelected ? 0.14 : 0.10))
                                .frame(width: 40, height: 40)
                            Image(systemName: roleIcon(role))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(isSelected ? palette.accent : palette.secondary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t(role))
                                .font(PPFont.bold(16, relativeTo: .headline))
                                .foregroundStyle(palette.text)
                            Text(t(role + "Hint"))
                                .font(PPFont.regular(13, relativeTo: .footnote))
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(isSelected ? palette.accent : palette.hairline)
                            .padding(.top, 2)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(isSelected ? palette.accent : palette.hairline, lineWidth: isSelected ? 1.5 : 1 / UIScreen.main.scale)
                    )
                }
                .buttonStyle(.plain)
            }
        }

        // Branch Scope Selector Card
        sectionHeader(t("scope"))
        studioCard {
            branchOptionRow(id: "", title: t("all"), icon: "building.2.fill")
            if !branchID.isEmpty && !branches.contains(where: { $0.id == branchID }) {
                fadedDivider
                branchOptionRow(id: branchID, title: original.map(scope) ?? label(branchID), icon: "mappin.and.ellipse")
            }
            ForEach(branches) { branch in
                fadedDivider
                branchOptionRow(id: branch.id, title: branchTitle(branch), icon: "mappin.and.ellipse")
            }
            if branchCursor != nil && selectedRole != "finance_viewer" {
                fadedDivider
                more(branches: true)
            }
        }
        .opacity(selectedRole == "finance_viewer" ? 0.58 : 1.0)
        .disabled(selectedRole == "finance_viewer")

        // Primary Action CTA
        VStack(alignment: .leading, spacing: 8) {
            Button {
                confirm = PPTeamChange(action: action, profile: row.id, member: cleanUID,
                    version: original?.version ?? 0, role: selectedRole, branch: branchID,
                    scope: branchID.isEmpty ? t("all") : (branches.first { $0.id == branchID }.map(branchTitle) ?? label(branchID)),
                    business: name(row))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: action == "invite" ? "paperplane.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 15, weight: .bold))
                    Text(t(action))
                        .font(PPFont.bold(16, relativeTo: .headline))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    (validInvite ? palette.accent : palette.secondary.opacity(0.35)),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(!validInvite)
            .accessibilityIdentifier("pro.partner.team.review")

            Text(t(action + "Hint"))
                .font(PPFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }

        // Destructive Access Controls
        if let original, original.status != "removed" {
            studioCard {
                if original.status == "active" {
                    Button {
                        review("suspend", original, shop: row)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "pause.circle.fill")
                                .font(.system(size: 17, weight: .semibold))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("suspend"))
                                    .font(PPFont.bold(15, relativeTo: .callout))
                                Text(t("suspendHint"))
                                    .font(PPFont.regular(12, relativeTo: .caption))
                                    .foregroundStyle(palette.secondary)
                            }
                            Spacer()
                        }
                        .foregroundStyle(Color(uiColor: .systemOrange))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    fadedDivider
                }
                Button {
                    review("remove", original, shop: row)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 16, weight: .semibold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("remove"))
                                .font(PPFont.bold(15, relativeTo: .callout))
                            Text(t("removeHint"))
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(palette.secondary)
                        }
                        Spacer()
                    }
                    .foregroundStyle(Color(uiColor: .systemRed))
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func branchOptionRow(id: String, title: String, icon: String) -> some View {
        let isSelected = branchID == id
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            branchID = id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.accent : palette.secondary)
                    .frame(width: 24)
                Text(title)
                    .font(isSelected ? PPFont.bold(15, relativeTo: .body) : PPFont.regular(15, relativeTo: .body))
                    .foregroundStyle(palette.text)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.accent : palette.hairline)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions & Networking (Contract-Preserved)

    private func review(_ action: String, _ member: PPTeamMember, shop: PPTeamMember) {
        confirm = PPTeamChange(action: action, profile: shop.id, member: member.memberUid,
            version: member.version, role: member.role, branch: member.branchId,
            scope: scope(member), business: name(shop))
    }

    private func clearPage() {
        owned = []; memberships = []; members = []; branches = []
        cursor = nil; branchCursor = nil; shop = nil; summary = nil
        loaded = false; editing = false; original = nil; memberUID = ""
    }

    private enum Page { case first, people, branches }
    private func reload() {
        guard !loading else { return }
        uncertain = nil; confirm = nil; success = nil
        Task { await fetch() }
    }

    private func request(_ payload: [String: any Sendable]) async throws -> PPTeamResponse {
        let session = PPProSessionCoordinator.shared()
        guard current, let functions = session.activeFunctions() else { throw CancellationError() }
        let token = epoch
        // The command contains only immutable strings and integer versions.
        // Its sendable values may cross the Firebase executor boundary.
        let response = try await functions.httpsCallable("partnerTeamCommand").call(payload)
        guard current, epoch == token, !Task.isCancelled else { throw CancellationError() }
        guard JSONSerialization.isValidJSONObject(response.data) else { throw URLError(.cannotParseResponse) }
        let data = try JSONSerialization.data(withJSONObject: response.data)
        let reply = try JSONDecoder().decode(PPTeamResponse.self, from: data)
        guard reply.ok, reply.contractVersion == 1 else { throw URLError(.cannotParseResponse) }
        return reply
    }

    private func merge<T: Identifiable>(_ previous: [T], _ fresh: [T]) -> [T] where T.ID == String {
        let replaced = Set(fresh.map(\.id))
        return previous.filter { !replaced.contains($0.id) } + fresh
    }

    private func fetch(page: Page = .first) async {
        guard !loading else { return }
        guard current else { dismiss(); return }
        let token = epoch
        loading = true; failure = nil
        if page == .first { clearPage() }
        defer { if epoch == token { loading = false } }
        var payload: [String: any Sendable] = ["action": focus == nil ? "list" : "detail"]
        if let focus { payload["profileId"] = focus }
        if page == .people, let cursor { payload["cursor"] = cursor }
        if page == .branches, let branchCursor { payload["branchCursor"] = branchCursor }
        do {
            let reply = try await request(payload)
            if let focus {
                guard let row = reply.shop, row.valid, row.profileId == focus, row.memberUid == uid,
                      row.status == "active", let summary = reply.summary,
                      let team = reply.members, let locations = reply.branches,
                      team.allSatisfy({ $0.valid && !$0.isOwner && $0.memberUid != uid }),
                      row.isOwner || (team.isEmpty && locations.isEmpty),
                      shop == nil || (row.version == shop?.version && row.role == shop?.role) else {
                    throw URLError(.cannotParseResponse)
                }
                shop = row
                self.summary = summary
                if page != .branches {
                    members = merge(members, team)
                    cursor = reply.nextCursor
                }
                if page != .people {
                    branches = merge(branches, locations)
                    branchCursor = reply.nextBranchCursor
                }
            } else {
                guard let shops = reply.owned, let inbox = reply.memberships,
                      (shops + inbox).allSatisfy({ $0.valid && $0.memberUid == uid && $0.profileId?.isEmpty == false }),
                      shops.allSatisfy({ $0.isOwner }), inbox.allSatisfy({ !$0.isOwner }) else {
                    throw URLError(.cannotParseResponse)
                }
                owned = merge(owned, shops)
                memberships = merge(memberships, inbox)
                cursor = reply.nextCursor
            }
            loaded = true
        } catch {
            guard epoch == token else { return }
            clearPage()
            if !current { dismiss(); return }
            failure = "failed"
        }
    }

    private func submit(_ change: PPTeamChange) {
        guard current, !loading, focus == nil || change.profile == focus else { return }
        let token = epoch
        loading = true; failure = nil; success = nil; uncertain = change
        Task {
            do {
                let reply = try await request(change.payload)
                guard let member = reply.member, member.valid, member.memberUid == change.member,
                      member.status == change.result, member.version > change.version,
                      member.role == change.role, member.branchId == change.branch else {
                    throw URLError(.cannotParseResponse)
                }
                uncertain = nil; loading = false; success = change.result
                UIAccessibility.post(notification: .announcement, argument: t(change.result))
                await fetch()
            } catch {
                guard epoch == token else { return }
                loading = false
                if !current { clearPage(); dismiss(); return }
                let ns = error as NSError
                if ns.domain == FunctionsErrorDomain && [3, 5, 6, 7, 9, 10, 16].contains(ns.code) {
                    uncertain = nil
                    failure = [6, 9, 10].contains(ns.code) ? "conflict" : "denied"
                    clearPage()
                } else {
                    failure = "uncertain"
                }
            }
        }
    }
}
