//
//  PPProviderApplicationStatusStudioView.swift
//  PurePetsPro
//
//  First-Principles Category-Defining Invention: SwiftyMax NextGen V10.
//  The Authoritative Provider Onboarding Cockpit & Application Lifecycle Studio.
//  Living state radar, real-time review milestone timeline, guided setup checklist,
//  and seamless partner activation engine.
//

import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFunctions
import CoreFoundation

// MARK: - Review Milestone Token

public struct PPReviewMilestoneItem: Identifiable, Hashable, Sendable {
    public let id: Int
    public let titleAr: String
    public let titleEn: String
    public let subtitleAr: String
    public let subtitleEn: String
    public let symbol: String
    public let status: PPReviewMilestoneStatus

    public var localizedTitle: String { Language.isRTL() ? titleAr : titleEn }
    public var localizedSubtitle: String { Language.isRTL() ? subtitleAr : subtitleEn }
}

public enum PPReviewMilestoneStatus: Hashable, Sendable {
    case completed
    case inProgress
    case pending
    case warning
}

// MARK: - Main SwiftUI Status Studio View

@MainActor
public struct PPProviderApplicationStatusStudioView: View {
    private let onPresentApply: (PPProviderType) -> Void
    private let onTransitionToDashboard: () -> Void
    private let onClose: () -> Void
    private let onAutomaticDashboardTransition: (() -> Void)?

    // Observed State
    @State private var state: PPProviderOnboardingState? = nil
    @State private var isLoading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var isActivating: Bool = false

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
        onAutomaticDashboardTransition: (() -> Void)? = nil
    ) {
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
                            if !boundUID.isEmpty {
                                applicationGateway(providerReady: false)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    mainContentScrollView
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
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
        .accessibilityIdentifier("pro.partner.status")
    }

    private var navigationHeader: some View {
        HStack(spacing: 12) {
            headerControl("xmark", title: text("Close"), action: onClose)
            Text(text("ProStatus_Navigation"))
                .font(PPBrandFont.bold(18, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            headerControl("arrow.clockwise", title: text("ProSubscriptions_Refresh"), action: refreshData)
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
        if boundUID != uid { state = nil; didAutoTransition = false }
        boundUID = uid
        isActivating = false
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
                if let error {
                    isLoading = false
                    errorMessage = error.localizedDescription
                    return
                }
                guard let newState, newState.uid == uid else { return }
                isLoading = !newState.initialDataAuthoritative
                state = newState
                errorMessage = nil
                if !didAutoTransition, let onAutomaticDashboardTransition,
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
        cancelObservation?()
        cancelObservation = nil
    }

    private func refreshData() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        startObservingState()
    }

    private func isFullyActiveAndReady(_ state: PPProviderOnboardingState) -> Bool {
        // Active when there's an active profile and setup is not required
        guard state.initialDataAuthoritative, !state.isBlocked, !state.isSetupRequired(),
              !isCurrentUnderReview else { return false }
        return !state.applications.contains(where: { $0.providerType == .organization }) && hasActiveProfile(state)
    }

    private var isCurrentUnderReview: Bool {
        guard let state = state else { return false }
        let partnerStatus = state.partnerApplicationStatus.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if partnerStatus == "pending" || partnerStatus == "under_review" || partnerStatus == "resubmitted" {
            return true
        }
        for app in state.applications where app.providerType != .organization {
            let s = app.status.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if s == "pending" || s == "under_review" || s == "resubmitted" {
                return true
            }
        }
        return false
    }

    // MARK: - Filtered Applications

    private var approvedApplications: [PPProviderApplication] {
        guard let state = state else { return [] }
        return state.applications.filter { $0.providerType != .organization && isApplicationApproved($0) }
    }

    private var nonApprovedApplications: [PPProviderApplication] {
        guard let state = state else { return [] }
        return state.applications.filter { $0.providerType != .organization && !isApplicationApproved($0) }
    }

    private func isApplicationApproved(_ app: PPProviderApplication) -> Bool {
        let s = app.status.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return s == "approved" || s == "active"
    }

    // MARK: - Main Scrollable Content

    private var hasDriverWorkspace: Bool {
        !boundUID.isEmpty && boundUID == PPDeliveryCompanyService.currentAccountUID() &&
        PPDeliveryCompanyService.shared().hasDiscoveredDriverWorkspace
    }

    private var mainContentScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let state, !state.isBlocked {
                    PPOrganizationStatusSection(uid: state.uid, onApply: { onPresentApply(.organization) },
                                                onWorkspace: onTransitionToDashboard)
                }
                if let state, !state.isBlocked, isCurrentUnderReview {
                    reviewTimelineCard
                }
                heroRadarCard
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .font(PPBrandFont.medium(15, relativeTo: .body))
                        .foregroundStyle(palette.secondary)
                }
                if let state {
                    if state.isBlocked {
                        blockedStateCard
                    } else {
                        if hasDriverWorkspace || hasActiveProfile(state) {
                            workspaceSection(state)
                        }
                        if state.initialDataAuthoritative && errorMessage == nil {
                            if !hasDriverWorkspace && !hasActiveProfile(state) {
                                applicationGateway(providerReady: !state.eligibleProviderTypes().isEmpty)
                            } else {
                                eligibleTracksSection(state)
                            }
                        } else {
                            Label(text("ProStatus_VerifyingEligibility"), systemImage: "arrow.clockwise")
                                .font(PPBrandFont.medium(15, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                            if !hasDriverWorkspace && !hasActiveProfile(state) {
                                applicationGateway(providerReady: false)
                            }
                        }
                        ForEach(state.applications.filter { $0.providerType != .organization && $0.status.lowercased() == "changes_requested" }, id: \.applicationID) { application in
                            changesRequestedCard(application)
                                .disabled(!state.initialDataAuthoritative || errorMessage != nil || isActivating)
                        }
                        if state.isSetupRequired() { guidedSetupCard(state: state).disabled(!state.initialDataAuthoritative || errorMessage != nil) }
                    }
                    if !approvedApplications.isEmpty { approvedSubscriptionsDeck(apps: approvedApplications) }
                    if !nonApprovedApplications.isEmpty { applicationsHistoryDeck(apps: nonApprovedApplications) }
                    identityDossierCard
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

    private var heroRadarCard: some View {
        let info = heroStatusPresentationInfo()
        return VStack(alignment: .leading, spacing: 10) {
            Label(info.badgeText, systemImage: info.symbol)
                .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(palette.accentText)
            Text(info.headline)
                .font(PPBrandFont.bold(30, relativeTo: .title))
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(info.subtitle)
                .font(PPBrandFont.regular(17, relativeTo: .body))
                .foregroundStyle(palette.secondary)
            if let name = state?.displayName, !name.isEmpty {
                Label(name, systemImage: "person.crop.circle")
                    .font(PPBrandFont.medium(15, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 24))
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

    private struct HeroPresentationInfo {
        let badgeText: String
        let headline: String
        let subtitle: String
        let symbol: String
        let accentColor: Color
    }

    private func heroStatusPresentationInfo() -> HeroPresentationInfo {
        guard let state = state else {
            return HeroPresentationInfo(
                badgeText: Language.isRTL() ? "جارٍ التحميل" : "Loading",
                headline: Language.isRTL() ? "جارٍ تجهيز مساحتك" : "Preparing Workspace",
                subtitle: Language.isRTL() ? "نتحقق من أهلية الحساب والاعتماد." : "Checking credentials.",
                symbol: "clock.fill",
                accentColor: .accentColor
            )
        }

        if state.isBlocked {
            return HeroPresentationInfo(
                badgeText: Language.isRTL() ? "الحساب مقيد" : "Restricted",
                headline: Language.isRTL() ? "التقديم غير متاح لهذا الحساب" : "Access Restricted",
                subtitle: Language.isRTL() ? "هذا الحساب مقيد حالياً من الانضمام كشريك. تواصل مع الدعم للمساعدة." : "This account is currently restricted from applying as a provider.",
                symbol: "hand.raised.fill",
                accentColor: .red
            )
        } else if hasChangesRequested(state) {
            return HeroPresentationInfo(
                badgeText: Language.isRTL() ? "مطلوب تعديلات" : "Action Required",
                headline: Language.isRTL() ? "مطلوب اتخاذ إجراء بشأن طلبك" : "Changes Requested",
                subtitle: Language.isRTL() ? "طلب فريق المراجعة تعديلات محددة على بياناتك أو مستنداتك المرفقة." : "Our review board requested specific corrections to your application.",
                symbol: "exclamationmark.triangle.fill",
                accentColor: .orange
            )
        } else if isCurrentUnderReview {
            return HeroPresentationInfo(
                badgeText: Language.isRTL() ? "قيد المراجعة" : "Under Review",
                headline: Language.isRTL() ? "طلبك قيد التدقيق والاعتماد" : "Application Under Review",
                subtitle: Language.isRTL() ? "فريق بيور بيتس يراجع بيانات السجل التجاري والتراخيص حالياً." : "Our compliance team is currently verifying your credentials.",
                symbol: "clock.badge.checkmark.fill",
                accentColor: .blue
            )
        } else if state.isSetupRequired() {
            return HeroPresentationInfo(
                badgeText: state.isReadyForActivation() ? (Language.isRTL() ? "جاهز للتفعيل" : "Ready for Launch") : (Language.isRTL() ? "إعداد الحساب" : "Setup Required"),
                headline: state.isReadyForActivation() ? (Language.isRTL() ? "حسابك جاهز للإطلاق الرسمي!" : "Ready to Launch!") : (Language.isRTL() ? "أكمل خطوات جاهزية الشريك" : "Complete Launch Checklist"),
                subtitle: Language.isRTL() ? "أكمل خطوات الإعداد لتفعيل المتجر واستقبال الحجوزات والطلبات." : "Complete the remaining steps to start receiving bookings and orders.",
                symbol: state.isReadyForActivation() ? "checkmark.seal.fill" : "checklist",
                accentColor: state.isReadyForActivation() ? .green : .accentColor
            )
        } else if hasDriverWorkspace {
            return HeroPresentationInfo(
                badgeText: text("ProStatus_DriverAccess"),
                headline: text("ProStatus_WorkspacesTitle"),
                subtitle: text("ProStatus_DriverSeparate"),
                symbol: "steeringwheel",
                accentColor: .accentColor
            )
        } else if hasActiveProfile(state) {
            return HeroPresentationInfo(
                badgeText: Language.isRTL() ? "شريك معتمد" : "Verified Partner",
                headline: Language.isRTL() ? "مرحباً بك في بيور بيتس برو" : "Welcome to Pure Pets Pro",
                subtitle: Language.isRTL() ? "حسابك نشط بالكامل ويمكنك إدارة أعمالك الآن." : "Your partner workspace is active and ready.",
                symbol: "sparkles",
                accentColor: .green
            )
        } else {
            return HeroPresentationInfo(
                badgeText: text("AccessGateway_signedIn"),
                headline: text("AccessGateway_welcome"),
                subtitle: text("AccessGateway_welcomeBody"),
                symbol: "sparkles",
                accentColor: .accentColor
            )
        }
    }

    private func hasChangesRequested(_ state: PPProviderOnboardingState) -> Bool {
        if state.partnerApplicationStatus.lowercased() == "changes_requested" { return true }
        return state.applications.contains { $0.status.lowercased() == "changes_requested" }
    }

    private func hasActiveProfile(_ state: PPProviderOnboardingState) -> Bool {
        let types: [PPProviderType] = [.marketplace, .deliveryCompany, .vet, .pharmacy, .service, .deliverySubscription]
        return types.contains { PPProviderTypeIsEnabledInProApp($0) && state.isActive(for: $0) }
    }

    // MARK: - 2. Changes Requested Banner

    private func changesRequestedCard(_ app: PPProviderApplication) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(PPProviderApplicationManager.localizedTitle(for: app.providerType),
                  systemImage: PPProviderApplicationManager.symbolName(for: app.providerType))
                .font(PPBrandFont.bold(18, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.orange)
                Text(Language.isRTL() ? "ملاحظات فريق التدقيق" : "Reviewer Findings")
                    .font(PPBrandFont.bold(16, relativeTo: .headline))
                    .foregroundStyle(Color(.label))
            }

            if !app.reviewNotes.isEmpty {
                Text(app.reviewNotes)
                    .font(PPBrandFont.medium(13.5, relativeTo: .subheadline))
                    .foregroundStyle(Color(.label).opacity(0.85))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text(Language.isRTL() ? "يرجى مراجعة وتحديث صور المستندات أو البيانات غير المطابقة." : "Please review and re-upload matching credentials or corrected details.")
                    .font(PPBrandFont.regular(13.5, relativeTo: .subheadline))
                    .foregroundStyle(Color(.secondaryLabel))
            }

            // CTA Button to re-open sheet
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onPresentApply(app.providerType)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                    Text(Language.isRTL() ? "تعديل الطلب وإعادة الإرسال" : "Update & Resubmit")
                        .font(PPBrandFont.bold(15, relativeTo: .body))
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(Color.orange)
                .foregroundStyle(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - 3. Review Timeline

    private var reviewTimelineCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Language.isRTL() ? "مسار تدقيق واعتماد الشريك" : "Verification Milestones")
                .font(PPBrandFont.bold(16, relativeTo: .headline))
                .foregroundStyle(Color(.label))
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 12) {
                PPMilestoneRow(
                    step: 1,
                    title: Language.isRTL() ? "استلام الطلب والبيانات" : "Application Received",
                    subtitle: Language.isRTL() ? "تم تسجيل بيانات الطلب وحفظها في المنصة" : "Form & contact details saved",
                    status: .completed
                )

                PPMilestoneRow(
                    step: 2,
                    title: Language.isRTL() ? "تدقيق السجل التجاري والتراخيص" : "Credential & CR Verification",
                    subtitle: Language.isRTL() ? "جارٍ مطابقة التراخيص مع وزارة التجارة والصناعة" : "Auditing credentials with authorities",
                    status: .inProgress
                )

                PPMilestoneRow(
                    step: 3,
                    title: Language.isRTL() ? "التفعيل والاعتماد الرسمي" : "Official Launch & Activation",
                    subtitle: Language.isRTL() ? "إتاحة لوحة التحكم ومساحة استقبال الطلبات" : "Unlock orders & management cockpit",
                    status: .pending
                )
            }

        }
        .padding(18)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - 4. Guided Setup Checklist

    private func guidedSetupCard(state: PPProviderOnboardingState) -> some View {
        let checklist = state.activationChecklist ?? [:]

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.isRTL() ? "خطوات الجاهزية للتشغيل" : "Launch Readiness Checklist")
                        .font(PPBrandFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(Color(.label))
                    Text(Language.isRTL() ? "أكمل هذه الخطوات لتفعيل المتجر وبدء استقبال العملاء." : "Complete these requirements to start receiving pet owners.")
                        .font(PPBrandFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(.secondaryLabel))
                }
                Spacer()
            }

            VStack(spacing: 10) {
                PPChecklistTaskRow(
                    title: Language.isRTL() ? "إكمال الملف التجاري وصورة الغلاف" : "Complete Business Profile & Cover",
                    isDone: checklist["profileCompleted"] as? Bool ?? false
                ) {
                    toggleChecklistKey("profileCompleted")
                }

                PPChecklistTaskRow(
                    title: Language.isRTL() ? "تحديد ساعات العمل وأوقات التواجد" : "Set Operating Hours & Availability",
                    isDone: checklist["operatingHoursSet"] as? Bool ?? false
                ) {
                    toggleChecklistKey("operatingHoursSet")
                }

                PPChecklistTaskRow(
                    title: Language.isRTL() ? "إضافة الحساب البنكي والآيبان للتحويلات" : "Add Bank Account & IBAN Payout",
                    isDone: checklist["payoutAccountLinked"] as? Bool ?? false
                ) {
                    toggleChecklistKey("payoutAccountLinked")
                }

                PPChecklistTaskRow(
                    title: Language.isRTL() ? "إضافة أول خدمة أو منتج في المتجر" : "Add First Catalog Item or Service",
                    isDone: checklist["firstItemAdded"] as? Bool ?? false
                ) {
                    toggleChecklistKey("firstItemAdded")
                }
            }

            // Activate Partner Account CTA
            Button {
                activateAccount()
            } label: {
                HStack(spacing: 8) {
                    if isActivating {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                        Text(Language.isRTL() ? "تفعيل حساب الشريك الآن" : "Activate Partner Account Now")
                            .font(PPBrandFont.bold(15, relativeTo: .body))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 50)
                .background(state.isReadyForActivation() ? Color.green : Color.accentColor)
                .foregroundStyle(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            }
            .buttonStyle(.plain)
            .disabled(isActivating)
        }
        .padding(18)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func toggleChecklistKey(_ key: String) {
        guard let state, state.initialDataAuthoritative, !state.isBlocked,
              boundUID == PPDeliveryCompanyService.currentAccountUID() else { return }
        let uid = boundUID
        let current = state.activationChecklist?[key] as? Bool ?? false
        PPProviderApplicationManager.shared().updateChecklistProgress(forKey: key, completed: !current) { _, error in
            DispatchQueue.main.async {
                guard uid == boundUID, uid == PPDeliveryCompanyService.currentAccountUID() else { return }
                if let error { errorMessage = error.localizedDescription }
            }
        }
    }

    private func activateAccount() {
        guard let state, state.initialDataAuthoritative, !state.isBlocked, !isActivating,
              boundUID == PPDeliveryCompanyService.currentAccountUID() else { return }
        let uid = boundUID
        let generation = observationGeneration
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        isActivating = true
        PPProviderApplicationManager.shared().activatePartnerAccount { success, error in
            DispatchQueue.main.async {
                guard generation == observationGeneration, uid == boundUID,
                      uid == PPDeliveryCompanyService.currentAccountUID() else { return }
                self.isActivating = false
                if success {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.onTransitionToDashboard()
                } else if let error = error {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Blocked Card

    private var blockedStateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.red)
                Text(Language.isRTL() ? "الحساب مقيد حالياً" : "Account Suspended")
                    .font(PPBrandFont.bold(16, relativeTo: .headline))
                    .foregroundStyle(Color(.label))
            }
            Text(Language.isRTL() ? "تم تقييد التقديم أو العمليات لهذا الحساب. يرجى التواصل مع فريق الدعم والامتثال في بيور بيتس لمعرفة التفاصيل." : "Operations and new applications are blocked. Please reach out to Pure Pets support.")
                .font(PPBrandFont.regular(13, relativeTo: .body))
                .foregroundStyle(Color(.secondaryLabel))
        }
        .padding(18)
        .background(Color.red.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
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

    // MARK: - Approved Subscriptions Deck (Top of Screen)

    private func approvedSubscriptionsDeck(apps: [PPProviderApplication]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.green)
                Text(text("ProStatus_ApprovedApplications"))
                    .font(PPBrandFont.bold(15, relativeTo: .headline))
                    .foregroundStyle(Color(.label))
                Spacer()
                if apps.count > 1 {
                    Text(Language.isRTL() ? "\(apps.count) معتمد" : "\(apps.count) Approved")
                        .font(PPBrandFont.bold(11, relativeTo: .caption2))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12))
                        .foregroundStyle(Color.green)
                        .clipShape(Capsule())
                }
            }

            ForEach(apps, id: \.applicationID) { app in
                HStack(spacing: 12) {
                    // Type Icon
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: PPProviderApplicationManager.symbolName(for: app.providerType))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(PPProviderApplicationManager.localizedTitle(for: app.providerType))
                            .font(PPBrandFont.bold(15, relativeTo: .body))
                            .foregroundStyle(Color(.label))
                        Text(app.localizedPlanName())
                            .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                            .foregroundStyle(Color(.secondaryLabel))
                    }

                    Spacer()

                    // Status Badge with checkmark
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                        Text(PPProviderApplicationManager.localizedStatusTitle(app.status))
                            .font(PPBrandFont.bold(11, relativeTo: .caption2))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.15))
                    .foregroundStyle(Color.green)
                    .clipShape(Capsule())
                }
                .padding(14)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.green.opacity(0.25), lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Applications History Deck

    private func applicationsHistoryDeck(apps: [PPProviderApplication]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Language.isRTL() ? "الطلبات والمسارات المسجلة" : "Submitted Applications")
                .font(PPBrandFont.bold(15, relativeTo: .headline))
                .foregroundStyle(Color(.label))

            ForEach(apps, id: \.applicationID) { app in
                HStack(spacing: 12) {
                    // Type Icon
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: PPProviderApplicationManager.symbolName(for: app.providerType))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(PPProviderApplicationManager.localizedTitle(for: app.providerType))
                            .font(PPBrandFont.bold(15, relativeTo: .body))
                            .foregroundStyle(Color(.label))
                        Text(app.localizedPlanName())
                            .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                            .foregroundStyle(Color(.secondaryLabel))
                    }

                    Spacer()

                    // Status Badge
                    Text(PPProviderApplicationManager.localizedStatusTitle(app.status))
                        .font(PPBrandFont.bold(11, relativeTo: .caption2))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(statusBadgeColor(for: app.status).opacity(0.15))
                        .foregroundStyle(statusBadgeColor(for: app.status))
                        .clipShape(Capsule())
                }
                .padding(14)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func statusBadgeColor(for status: String) -> Color {
        switch status.lowercased() {
        case "active", "approved": return .green
        case "under_review", "pending", "resubmitted": return .blue
        case "changes_requested": return .orange
        case "rejected", "blocked": return .red
        default: return .secondary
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

private struct PPMilestoneRow: View {
    let step: Int
    let title: String
    let subtitle: String
    let status: PPReviewMilestoneStatus

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusFillColor)
                    .frame(width: 32, height: 32)

                if status == .completed {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)
                } else if status == .inProgress {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(.white)
                } else {
                    Text("\(step)")
                        .font(PPBrandFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(.secondaryLabel))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(PPBrandFont.bold(14, relativeTo: .body))
                    .foregroundStyle(Color(.label))
                Text(subtitle)
                    .font(PPBrandFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(Color(.secondaryLabel))
            }
            Spacer()
        }
    }

    private var statusFillColor: Color {
        switch status {
        case .completed: return .green
        case .inProgress: return .blue
        case .pending: return Color(.tertiarySystemFill)
        case .warning: return .orange
        }
    }
}

private struct PPChecklistTaskRow: View {
    let title: String
    let isDone: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isDone ? Color.green : Color(.separator))

                Text(title)
                    .font(isDone ? PPBrandFont.bold(13.5, relativeTo: .body) : PPBrandFont.medium(13.5, relativeTo: .body))
                    .foregroundStyle(isDone ? Color(.label) : Color(.label).opacity(0.85))
                    .strikethrough(isDone, color: Color(.secondaryLabel))

                Spacer()
            }
            .padding(12)
            .background(isDone ? Color.green.opacity(0.08) : Color(.tertiarySystemFill).opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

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
            } : nil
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
