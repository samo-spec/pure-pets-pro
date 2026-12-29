//
//  PPBecomePartnerStudioSheet.swift
//  PurePetsPro
//
//  First-Principles Category-Defining Invention: SwiftyMax NextGen V10.
//  The Authoritative Become a Partner & Provider Onboarding Studio Sheet.
//  Tactile archetype switching, dynamic plan selection matrix, holographic legal pass,
//  document scanning, and resilient Cloud Function submission.
//

import SwiftUI
import UIKit
import VisionKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import FirebaseStorage
import FirebaseAuth

// MARK: - Archetype Catalog Token

public struct PPProviderArchetypeItem: Identifiable, Hashable, Sendable {
    public let id: Int
    public let providerType: PPProviderType
    public let titleAr: String
    public let titleEn: String
    public let subtitleAr: String
    public let subtitleEn: String
    public let symbol: String
    public let badgeAr: String
    public let badgeEn: String
    public let accentColorHex: String

    public var localizedTitle: String {
        if providerType == .organization { return orgText("activity") }
        if providerType == .vet { return Language.get("ProApply_Vet_Activity", alter: nil) }
        if providerType == .pharmacy { return Language.get("ProviderTypePharmacyTitle", alter: nil) }
        return Language.isRTL() ? titleAr : titleEn
    }
    public var localizedSubtitle: String {
        if providerType == .organization { return orgText("activityHint") }
        if providerType == .pharmacy || providerType == .vet {
            return Language.get(providerType == .pharmacy ? "ProviderTypePharmacySubtitle" : "ProviderTypeVetSubtitle", alter: nil)
        }
        return Language.isRTL() ? subtitleAr : subtitleEn
    }
    public var localizedBadge: String { Language.isRTL() ? badgeAr : badgeEn }
}

public enum PPProviderArchetypeCatalog {
    public static let allItems: [PPProviderArchetypeItem] = [
        PPProviderArchetypeItem(
            id: 0,
            providerType: .deliverySubscription,
            titleAr: "مندوب توصيل مستقل",
            titleEn: "Delivery Partner",
            subtitleAr: "توصيل طلبات واشتراكات متكررة للعملاء",
            subtitleEn: "Deliver recurring pet orders & missions",
            symbol: "bicycle",
            badgeAr: "عوائد أسبوعية",
            badgeEn: "Weekly Payouts",
            accentColorHex: "#3B82F6"
        ),
        PPProviderArchetypeItem(
            id: 1,
            providerType: .service,
            titleAr: "صالونات واستضافة ورعاية",
            titleEn: "Pet Salons & Boarding",
            subtitleAr: "خدمات تزيين، إيواء، رعاية وتدريب الحيوانات",
            subtitleEn: "Grooming, daycare, boarding & training",
            symbol: "sparkles",
            badgeAr: "حجوزات فورية",
            badgeEn: "Instant Booking",
            accentColorHex: "#EC4899"
        ),
        PPProviderArchetypeItem(
            id: 2,
            providerType: .vet,
            titleAr: "طبيب أو عيادة بيطرية",
            titleEn: "Veterinary Clinic",
            subtitleAr: "استشارات طبية، جراحة، ورعاية سريرية معتمدة",
            subtitleEn: "Consultations, clinical care & diagnostics",
            symbol: "stethoscope",
            badgeAr: "اعتماد طبي",
            badgeEn: "Medical Pass",
            accentColorHex: "#10B981"
        ),
        PPProviderArchetypeItem(
            id: 6, providerType: .organization, titleAr: "", titleEn: "",
            subtitleAr: "", subtitleEn: "", symbol: "person.3.fill",
            badgeAr: "", badgeEn: "", accentColorHex: "#7356B3"
        ),
        PPProviderArchetypeItem(
            id: 3,
            providerType: .pharmacy,
            titleAr: "صيدلية بيطرية ومكملات",
            titleEn: "Veterinary Pharmacy",
            subtitleAr: "صرف أدوية ومستلزمات طبية وغذائية مرخصة",
            subtitleEn: "Dispense licensed meds & clinical supplies",
            symbol: "pills.fill",
            badgeAr: "ترخيص رسمي",
            badgeEn: "Licensed Rx",
            accentColorHex: "#8B5CF6"
        ),
        PPProviderArchetypeItem(
            id: 4,
            providerType: .marketplace,
            titleAr: "متجر ومستلزمات الحيوانات",
            titleEn: "Marketplace Merchant",
            subtitleAr: "بيع أطعمة، إكسسوارات، ومستلزمات الحيوانات في السوق",
            subtitleEn: "Sell accessories, food & lifestyle items",
            symbol: "cart.fill",
            badgeAr: "سوق متكامل",
            badgeEn: "Direct Sales",
            accentColorHex: "#F59E0B"
        ),
        PPProviderArchetypeItem(
            id: 5,
            providerType: .deliveryCompany,
            titleAr: "شركة أسطول توصيل لوجستي",
            titleEn: "Logistics Fleet Company",
            subtitleAr: "إدارة مناديب ومركبات وتوزيع لوجستي للطلبات",
            subtitleEn: "Manage delivery fleets & driver rosters",
            symbol: "shippingbox.fill",
            badgeAr: "إدارة أسطول",
            badgeEn: "Fleet Dispatch",
            accentColorHex: "#6366F1"
        )
    ]

    public static func item(for type: PPProviderType) -> PPProviderArchetypeItem? {
        allItems.first { $0.providerType == type }
    }
}

// MARK: - Country Dial Code Token

public struct PPCountryDialOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let nameAr: String
    public let nameEn: String
    public let flag: String

    public var localizedName: String { Language.isRTL() ? nameAr : nameEn }
}

public enum PPCountryDialCatalog {
    public static let defaults: [PPCountryDialOption] = [
        PPCountryDialOption(id: "QA", code: "+974", nameAr: "قطر", nameEn: "Qatar", flag: "🇶🇦"),
        PPCountryDialOption(id: "SA", code: "+966", nameAr: "السعودية", nameEn: "Saudi Arabia", flag: "🇸🇦"),
        PPCountryDialOption(id: "AE", code: "+971", nameAr: "الإمارات", nameEn: "UAE", flag: "🇦🇪"),
        PPCountryDialOption(id: "KW", code: "+965", nameAr: "الكويت", nameEn: "Kuwait", flag: "🇰🇼"),
        PPCountryDialOption(id: "BH", code: "+973", nameAr: "البحرين", nameEn: "Bahrain", flag: "🇧🇭"),
        PPCountryDialOption(id: "OM", code: "+968", nameAr: "عُمان", nameEn: "Oman", flag: "🇴🇲")
    ]
}

// MARK: - Qatar Municipality / City Token

public struct PPQatarCityItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let nameAr: String
    public let nameEn: String
    public let areas: [String]

    public var localizedName: String { Language.isRTL() ? nameAr : nameEn }
}

public enum PPQatarCityCatalog {
    public static let cities: [PPQatarCityItem] = [
        PPQatarCityItem(id: "15001", nameAr: "الدوحة", nameEn: "Doha", areas: [
            "مشيرب", "الخليج الغربي", "الدفنة", "السد", "بن محمود", "نجمة", "المنصورة", "المطار القديم", "اللؤلؤة"
        ]),
        PPQatarCityItem(id: "15004", nameAr: "الريان", nameEn: "Al Rayyan", areas: [
            "المدينة التعليمية", "الوعب", "معيذر", "الغرافة", "اللقطة", "العزيزية", "عين خالد", "أبو سدرة", "روضة القديم"
        ]),
        PPQatarCityItem(id: "15002", nameAr: "الوكرة", nameEn: "Al Wakrah", areas: [
            "مدينة الوكرة", "الوكير", "مسيعيد", "إزدان أواسيس", "المشاف", "قرية بروة", "رأس أبو فنطاس"
        ]),
        PPQatarCityItem(id: "15003", nameAr: "الخور", nameEn: "Al Khor", areas: [
            "مدينة الخور", "الذخيرة", "رأس لفان", "الغويرية", "أم بركة"
        ]),
        PPQatarCityItem(id: "15005", nameAr: "الشمال", nameEn: "Al Shamal", areas: [
            "مدينة الشمال", "الرويس", "أبو ظلوف", "فويرط", "الزبارة"
        ]),
        PPQatarCityItem(id: "15007", nameAr: "أم صلال", nameEn: "Umm Salal", areas: [
            "أم صلال علي", "أم صلال محمد", "أم العمد", "إزغوى", "الخريطيات"
        ]),
        PPQatarCityItem(id: "15006", nameAr: "الضعاين", nameEn: "Al Daayen", areas: [
            "لوسيل", "أم قرن", "روضة الحمامة", "العِب", "لعبيب", "وادي البنات", "جريان جنيحات"
        ]),
        PPQatarCityItem(id: "15008", nameAr: "الشحانية", nameEn: "Al Shahaniya", areas: [
            "مدينة الشحانية", "دخان", "أم باب", "روضة راشد", "النصرانية", "الجميلية"
        ])
    ]

    public static func city(for id: String) -> PPQatarCityItem? {
        cities.first { $0.id == id }
    }
}

// MARK: - Studio Steps

public enum PPPartnerStudioStep: Int, CaseIterable, Identifiable {
    case archetype = 0
    case plan = 1
    case identity = 2
    case credentials = 3
    case review = 4

    public var id: Int { rawValue }

    public var titleAr: String {
        switch self {
        case .archetype: return "نوع الشريك"
        case .plan: return "باقة الاشتراك"
        case .identity: return "البيانات التجارية"
        case .credentials: return "التراخيص"
        case .review: return "المراجعة والاعتماد"
        }
    }

    public var titleEn: String {
        switch self {
        case .archetype: return "Partner Type"
        case .plan: return "Plan Tier"
        case .identity: return "Commercial Info"
        case .credentials: return "Licenses"
        case .review: return "Review & Submit"
        }
    }

    public var localizedTitle: String { Language.isRTL() ? titleAr : titleEn }
    public var symbol: String {
        switch self {
        case .archetype: return "person.crop.circle.badge.plus"
        case .plan: return "sparkles.rectangle.stack.fill"
        case .identity: return "building.2.crop.circle.fill"
        case .credentials: return "doc.badge.gearshape.fill"
        case .review: return "checkmark.seal.fill"
        }
    }
}

// MARK: - Main SwiftUI Studio Sheet

public struct PPBecomePartnerStudioSheet: View {
    private let state: PPProviderOnboardingState?
    private let eligibleTypes: [PPProviderType]
    private let onSubmitted: () -> Void
    private let onDismiss: () -> Void
    private let sessionGeneration: UInt
    @State private var activityChoice: PPProviderType
    @State private var activeType: PPProviderType

    public init(
        state: PPProviderOnboardingState?,
        eligibleTypes: [PPProviderType],
        preferredType: PPProviderType,
        onSubmitted: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.state = state
        self.eligibleTypes = eligibleTypes
        let choice = eligibleTypes.contains(preferredType) ? preferredType : (eligibleTypes.first ?? .unspecified)
        let direct = eligibleTypes.count == 1 && (choice == .pharmacy || choice == .vet || choice == .organization)
        _activityChoice = State(initialValue: choice)
        _activeType = State(initialValue: direct ? choice : .unspecified)
        sessionGeneration = PPProSessionCoordinator.shared().sessionGeneration
        self.onSubmitted = onSubmitted
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if activeType == .organization {
            PPOrganizationApplicationView(onBack: {
                if eligibleTypes.count == 1 { onDismiss() } else { activeType = .unspecified }
            }, onSubmitted: { onSubmitted(); onDismiss() })
        } else {
        // A new provider gets its own form, plan request, scanner and image previews.
        PPPartnerApplicationFlow(state: state, eligibleTypes: eligibleTypes, selectedType: activeType,
                                 sessionGeneration: sessionGeneration, activityChoice: $activityChoice,
                                 onOpenType: { activeType = $0 }, onSubmitted: onSubmitted, onDismiss: onDismiss)
            .id(activeType.rawValue)
        }
    }
}

private struct PPPartnerApplicationFlow: View {
    let state: PPProviderOnboardingState?
    let eligibleTypes: [PPProviderType]
    let selectedType: PPProviderType
    let sessionGeneration: UInt
    @Binding var activityChoice: PPProviderType
    let onOpenType: (PPProviderType) -> Void
    let onSubmitted: () -> Void
    let onDismiss: () -> Void

    init(state: PPProviderOnboardingState?, eligibleTypes: [PPProviderType], selectedType: PPProviderType,
         sessionGeneration: UInt, activityChoice: Binding<PPProviderType>,
         onOpenType: @escaping (PPProviderType) -> Void, onSubmitted: @escaping () -> Void,
         onDismiss: @escaping () -> Void) {
        self.state = state
        self.eligibleTypes = eligibleTypes
        self.selectedType = selectedType
        self.sessionGeneration = sessionGeneration
        self._activityChoice = activityChoice
        self.onOpenType = onOpenType
        self.onSubmitted = onSubmitted
        self.onDismiss = onDismiss
    }

    @State private var formStep: PPPartnerStudioStep = .plan
    private var currentStep: PPPartnerStudioStep { selectedType == .unspecified ? .archetype : formStep }
    private var fixedTrack: Bool {
        eligibleTypes.count == 1 && (selectedType == .pharmacy || selectedType == .vet)
    }
    private var steps: [PPPartnerStudioStep] {
        PPPartnerStudioStep.allCases.filter { !fixedTrack || $0 != .archetype }
    }
    private var sessionIsCurrent: Bool {
        let session = PPProSessionCoordinator.shared()
        guard let uid = state?.uid, !uid.isEmpty else { return false }
        return uid == session.activeUID && uid == session.currentUser()?.uid &&
            sessionGeneration == session.sessionGeneration
    }

    private func trackText(_ field: String, fallback: @autoclosure () -> String) -> String {
        switch selectedType {
        case .pharmacy: return Language.get("ProApply_Pharmacy_" + field, alter: nil)
        case .vet: return Language.get("ProApply_Vet_" + field, alter: nil)
        default: return fallback()
        }
    }

    private var trackSymbol: String {
        switch selectedType {
        case .pharmacy: return "pills.fill"
        case .vet: return "stethoscope"
        default: return "person.text.rectangle"
        }
    }

    private func go(to step: PPPartnerStudioStep) {
        guard !isSubmitting, !documentWorkInProgress, steps.contains(step) else { return }
        if step == .archetype {
            planRequestID = UUID()
            saveCurrentDraftLocally()
            onOpenType(.unspecified)
        } else {
            formStep = step
        }
    }

    // Plans State
    @State private var availablePlans: [PPProviderPlan] = []
    @State private var selectedPlan: PPProviderPlan? = nil
    @State private var isLoadingPlans: Bool = false
    @State private var plansError: String? = nil
    @State private var planRequestID = UUID()
    @State private var restoredPlanID: String?

    // Identity Fields
    @State private var fullName: String = ""
    @State private var selectedCountryCode: String = "+974"
    @State private var phoneLocalNumber: String = ""
    @State private var email: String = ""
    @State private var businessName: String = ""
    @State private var companyName: String = ""
    @State private var legalName: String = ""
    @State private var address: String = ""
    @State private var selectedCityID: String = "15001"
    @State private var selectedAreas: Set<String> = []

    // Credentials & Documents
    @State private var licenseNumber: String = ""
    @State private var commercialRegistrationNumber: String = ""
    @State private var licenseDocURL: String = ""
    @State private var crDocURL: String = ""
    @State private var notes: String = ""

    // Media Upload & Scan State
    @State private var licenseLocalImage: UIImage? = nil
    @State private var crLocalImage: UIImage? = nil
    @State private var isUploadingLicense: Bool = false
    @State private var isUploadingCR: Bool = false
    @State private var documentRequest: PPPartnerDocumentRequest?
    @State private var scannerResult: PPPartnerDocumentScanResult?
    @State private var isPreparingDocument = false
    @State private var didSetupInitialData = false
    @State private var documentUploadTask: StorageUploadTask?
    @State private var showPhotoPicker: Bool = false
    @State private var showDocumentScanner: Bool = false
    @State private var photoPickerItem: PhotosPickerItem? = nil

    // Submission & UI State
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                onboardingHeader
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            Color.clear.frame(height: 0).id("partner.step.top")
                            switch currentStep {
                            case .archetype: archetypeStepView
                            case .plan: planStepView
                            case .identity: identityStepView
                            case .credentials: credentialsStepView
                            case .review: reviewStepView
                            }
                        }
                        .frame(maxWidth: 640, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: currentStep) { _, _ in
                        proxy.scrollTo("partner.step.top", anchor: .top)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomActionBar }
            }
            .foregroundStyle(palette.text)
            .background(palette.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                PPBrandFont.registerIfNeeded()
                if !didSetupInitialData {
                    didSetupInitialData = true
                    setupInitialData()
                }
            }
            .onChange(of: photoPickerItem) { _, newItem in
                guard let newItem, let request = documentRequest else { return }
                isPreparingDocument = true
                Task { @MainActor in
                    defer {
                        if documentRequest?.id == request.id {
                            photoPickerItem = nil
                            isPreparingDocument = false
                        }
                    }
                    do {
                        guard let data = try await newItem.loadTransferable(type: Data.self),
                              let image = UIImage(data: data) else {
                            throw PPPartnerDocumentError.invalidImage
                        }
                        guard isCurrentDocumentRequest(request) else { return }
                        uploadDocumentImage(image, request: request)
                    } catch {
                        if isCurrentDocumentRequest(request) {
                            errorMessage = Language.get("ProDocumentInvalidImage", alter: nil)
                        }
                    }
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoPickerItem, matching: .images)
            .fullScreenCover(isPresented: $showDocumentScanner, onDismiss: finishDocumentScan) {
                PPPartnerNativeDocumentScanner { result in
                    scannerResult = result
                    showDocumentScanner = false
                }
                .ignoresSafeArea()
                .interactiveDismissDisabled()
            }
            .alert(isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Alert(
                    title: Text(Language.isRTL() ? "تنبيه" : "Notice"),
                    message: Text(errorMessage ?? ""),
                    dismissButton: .default(Text(Language.isRTL() ? "حسناً" : "OK"))
                )
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(palette.accentText)
    }

    private func stepTitle(_ step: PPPartnerStudioStep) -> String {
        switch step {
        case .identity: return trackText("Details", fallback: step.localizedTitle)
        case .credentials: return trackText("Documents", fallback: step.localizedTitle)
        default: return step.localizedTitle
        }
    }

    private var onboardingHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    planRequestID = UUID()
                    if currentStep != .archetype { saveCurrentDraftLocally() }
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(documentWorkInProgress || isSubmitting)
                .accessibilityLabel(Language.get("Close", alter: nil))
                VStack(alignment: .leading, spacing: 2) {
                    Text(trackText("Title", fallback: Language.isRTL() ? "طلب الشراكة" : "Partner application"))
                        .font(PPBrandFont.bold(17, relativeTo: .headline))
                    Text(stepTitle(currentStep))
                        .font(PPBrandFont.medium(13, relativeTo: .subheadline))
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 0)
                Text(String(format: Language.isRTL() ? "%d من %d" : "%d of %d", (steps.firstIndex(of: currentStep) ?? 0) + 1, steps.count))
                    .font(PPBrandFont.bold(13, relativeTo: .caption))
                    .foregroundStyle(palette.accentText)
                    .monospacedDigit()
            }
            PPStudioStepBar(steps: steps, currentStep: currentStep)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(palette.canvas)
    }

    private func stepHeading(_ title: String, _ detail: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(palette.accentText)
                .frame(width: 52, height: 52)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)
            Text(title)
                .font(PPBrandFont.bold(28, relativeTo: .title))
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(PPBrandFont.regular(16, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Initial Prefill

    private func setupInitialData() {
        guard sessionIsCurrent, let state else {
            errorMessage = Language.get("ProviderSubmitSessionFailed", alter: nil)
            return
        }
        guard eligibleTypes.contains(selectedType) else { return }
        fullName = state.displayName
        email = state.email
        restorePhone(state.phone)

        if let draft = PPProviderApplicationManager.shared().savedDraft(for: selectedType),
           draft.providerType == selectedType {
            // Empty values in a draft can represent deliberate removal of a document.
            fullName = draft.fullName
            restorePhone(draft.phone)
            email = draft.email
            businessName = draft.businessName
            companyName = draft.companyName
            legalName = draft.legalName
            address = draft.address
            if !draft.city.isEmpty { selectedCityID = draft.city }
            selectedAreas = Set(draft.coverageAreas)
            licenseNumber = draft.licenseNumber
            commercialRegistrationNumber = draft.commercialRegistrationNumber
            licenseDocURL = draft.licenseDocumentURL
            crDocURL = draft.commercialRegistrationDocumentURL
            notes = draft.notes
            restoredPlanID = draft.selectedPlanId
        } else if let application = state.application(for: selectedType), application.providerType == selectedType {
            prefillFromForm(application.form)
            restoredPlanID = application.planID
        } else if let profile = state.profile(for: selectedType), profile.providerType == selectedType {
            prefillFromForm(profile.form)
        }
        reloadPlansForSelectedType()
    }

    private func restorePhone(_ phone: String) {
        if let country = PPCountryDialCatalog.defaults.first(where: { phone.hasPrefix($0.code) }) {
            selectedCountryCode = country.code
            phoneLocalNumber = String(phone.dropFirst(country.code.count))
        } else {
            phoneLocalNumber = phone
        }
    }

    private func prefillFromForm(_ form: [AnyHashable: Any]) {
        if let name = form["fullName"] as? String, !name.isEmpty { fullName = name }
        if let phone = form["phone"] as? String, !phone.isEmpty { restorePhone(phone) }
        if let value = form["email"] as? String, !value.isEmpty { email = value }
        if let areas = form["coverageAreas"] as? [String] { selectedAreas = Set(areas) }
        if let value = form["notes"] as? String { notes = value }
        if let bName = form["businessName"] as? String, !bName.isEmpty { businessName = bName }
        if let cName = form["companyName"] as? String, !cName.isEmpty { companyName = cName }
        if let lName = form["legalName"] as? String, !lName.isEmpty { legalName = lName }
        if let addr = form["address"] as? String, !addr.isEmpty { address = addr }
        if let city = form["city"] as? String, !city.isEmpty { selectedCityID = city }
        if let lic = form["licenseNumber"] as? String, !lic.isEmpty { licenseNumber = lic }
        if let cr = form["commercialRegistrationNumber"] as? String, !cr.isEmpty { commercialRegistrationNumber = cr }
        if let licURL = form["licenseDocumentURL"] as? String, !licURL.isEmpty { licenseDocURL = licURL }
        if let crURL = form["commercialRegistrationDocumentURL"] as? String, !crURL.isEmpty { crDocURL = crURL }
    }

    private func reloadPlansForSelectedType() {
        guard eligibleTypes.contains(selectedType), sessionIsCurrent else { onDismiss(); return }
        isLoadingPlans = true
        plansError = nil
        let previousPlanID = selectedPlan?.planID ?? restoredPlanID
        availablePlans = []
        selectedPlan = nil
        let requestID = UUID()
        planRequestID = requestID
        let requestedType = selectedType
        // The manager's declared main-actor completion matches its main-queue
        // delivery contract, so mutable plan models remain on that actor.
        PPProviderApplicationManager.shared().fetchPlans(for: requestedType) { plans, error in
            guard planRequestID == requestID, selectedType == requestedType else { return }
            guard sessionIsCurrent else { onDismiss(); return }
            isLoadingPlans = false
            if let error {
                plansError = error.localizedDescription
                return
            }
            availablePlans = (plans ?? []).filter { $0.providerType == requestedType && !$0.planID.isEmpty }
            guard !availablePlans.isEmpty else {
                plansError = Language.isRTL() ? "لا توجد باقات متاحة لهذا المسار حالياً" : "No plans currently available for this category"
                return
            }
            if let previousPlanID, !previousPlanID.isEmpty {
                // A retired plan needs a new choice before the applicant can continue.
                selectedPlan = availablePlans.first { $0.planID == previousPlanID }
            } else {
                selectedPlan = availablePlans.first(where: { $0.recommended }) ?? availablePlans.first
            }
        }
    }

    // MARK: - Step 1: Archetype Selection

    private var archetypeStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(Language.isRTL() ? "ما نشاطك التجاري؟" : "What does your business do?",
                        Language.isRTL() ? "اختر نشاطاً متاحاً لحسابك لعرض الباقات المناسبة." : "Choose an eligible activity to explore its available plans.", symbol: "building.2")
            ForEach(PPProviderArchetypeCatalog.allItems.filter { eligibleTypes.contains($0.providerType) }) { item in
                let selected = activityChoice == item.providerType
                Button {
                    guard eligibleTypes.contains(item.providerType) else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    activityChoice = item.providerType
                } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Color(hex: item.accentColorHex))
                            .frame(width: 50, height: 50)
                            .background(Color(hex: item.accentColorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.localizedTitle).font(PPBrandFont.bold(18, relativeTo: .headline))
                            Text(item.localizedSubtitle).font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 21))
                            .foregroundStyle(selected ? palette.accentText : palette.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? palette.accentSoft : palette.surface, in: RoundedRectangle(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(selected ? palette.accent : palette.hairline.opacity(0.25), lineWidth: selected ? 1.5 : 0.5) }
                }
                .buttonStyle(PPProHomeControlStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("pro.onboarding.activity.\(item.id)")
            }
        }
    }

    // MARK: - Step 2: Plan Selection
    private var planStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(trackText("Plans", fallback: Language.isRTL() ? "اختر الباقة المناسبة" : "Choose your plan"),
                        Language.isRTL() ? "راجع التكلفة والمزايا قبل الاختيار." : "Compare the actual price, billing terms and included features.", symbol: "rectangle.stack")
            if !isLoadingPlans, !availablePlans.isEmpty, selectedPlan == nil {
                Label(Language.get("ProApply_ReselectPlan", alter: nil), systemImage: "info.circle")
                    .font(PPBrandFont.medium(15, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            if isLoadingPlans {
                ProgressView().frame(maxWidth: .infinity).padding(32)
            } else if let error = plansError, availablePlans.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(error).font(PPBrandFont.regular(15, relativeTo: .body))
                    Button(Language.get("TryAgain", alter: nil), action: reloadPlansForSelectedType)
                        .font(PPBrandFont.bold(16, relativeTo: .body))
                        .frame(minHeight: 44)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
            } else {
                ForEach(availablePlans, id: \.planID) { plan in
                    let selected = selectedPlan?.planID == plan.planID
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        selectedPlan = plan
                    } label: {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 5) {
                                    if plan.recommended {
                                        Label(Language.isRTL() ? "موصى بها" : "Recommended", systemImage: "star.fill")
                                            .font(PPBrandFont.medium(12, relativeTo: .caption))
                                            .foregroundStyle(palette.accentText)
                                    }
                                    Text(plan.localizedName()).font(PPBrandFont.bold(22, relativeTo: .title2))
                                    Text(plan.localizedDescriptionText()).font(PPBrandFont.regular(14, relativeTo: .body)).foregroundStyle(palette.secondary)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 23))
                                    .foregroundStyle(selected ? palette.accentText : palette.secondary)
                                    .accessibilityHidden(true)
                            }
                            Text(plan.localizedPriceLine())
                                .font(PPBrandFont.bold(24, relativeTo: .title2))
                                .foregroundStyle(palette.accentText)
                                .fixedSize(horizontal: false, vertical: true)
                            if !plan.features.isEmpty {
                                Divider()
                                ForEach(Array(plan.features.enumerated()), id: \.offset) { _, feature in
                                    Label(feature, systemImage: "checkmark")
                                        .font(PPBrandFont.regular(15, relativeTo: .body))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
                        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(selected ? palette.accent : palette.hairline.opacity(0.3), lineWidth: selected ? 1.5 : 0.5) }
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("pro.onboarding.plan." + plan.planID)
                }
            }
        }
    }

    // MARK: - Step 3: Identity & Commercial Details

    private var identityStepView: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(trackText("Details", fallback: Language.isRTL() ? "عرّفنا بمنشأتك" : "Tell us about your business"),
                        Language.isRTL() ? "بيانات المسؤول والمنشأة ومناطق العمل." : "Your representative, business and service coverage.", symbol: trackSymbol)

            // Section 1: Contact
            VStack(alignment: .leading, spacing: 14) {
                Text(Language.isRTL() ? "بيانات المسؤول المباشر" : "Authorized Person")
                    .font(PPBrandFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(.secondaryLabel))

                // Full Name
                PPStudioTextField(
                    title: Language.isRTL() ? "الاسم الكامل *" : "Full Name *",
                    placeholder: Language.isRTL() ? "أدخل الاسم الثلاثي" : "Enter full legal name",
                    text: $fullName,
                    symbol: "person.fill"
                )

                // Phone with Qatar Flag Selector
                VStack(alignment: .leading, spacing: 6) {
                    Text(Language.isRTL() ? "رقم الجوال *" : "Contact Phone *")
                        .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(.secondaryLabel))

                    HStack(spacing: 8) {
                        // Country Selector Pill
                        Menu {
                            ForEach(PPCountryDialCatalog.defaults) { country in
                                Button("\(country.flag) \(country.localizedName) (\(country.code))") {
                                    selectedCountryCode = country.code
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(selectedCountryCode)
                                    .font(PPBrandFont.bold(14, relativeTo: .subheadline))
                                    .foregroundStyle(Color(.label))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 14)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        // Local Phone Number
                        TextField(Language.isRTL() ? "مثال: 55123456" : "e.g. 55123456", text: $phoneLocalNumber)
                            .keyboardType(.phonePad)
                            .environment(\.layoutDirection, .leftToRight)
                            .font(PPBrandFont.medium(15, relativeTo: .body))
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(palette.hairline.opacity(0.3), lineWidth: 0.5)
                            )
                    }
                }

                // Email
                PPStudioTextField(
                    title: Language.isRTL() ? "البريد الإلكتروني" : "Email Address",
                    placeholder: "contact@purepets.qa",
                    text: $email,
                    symbol: "envelope.fill",
                    keyboardType: .emailAddress
                )
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))

            // Section 2: Business & Legal Entity
            VStack(alignment: .leading, spacing: 14) {
                Text(trackText("Details", fallback: Language.isRTL() ? "الكيان التجاري والمنشأة" : "Business & Entity"))
                    .font(PPBrandFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(.secondaryLabel))

                PPStudioTextField(
                    title: trackText("Name", fallback: Language.isRTL() ? "اسم النشاط التجاري *" : "Business Trade Name *"),
                    placeholder: trackText("NameHint", fallback: Language.get("ProApply_BusinessNameHint", alter: nil)),
                    text: $businessName,
                    symbol: selectedType == .pharmacy || selectedType == .vet ? trackSymbol : "storefront.fill"
                )

                if selectedType == .deliveryCompany || selectedType == .service {
                    PPStudioTextField(
                        title: Language.isRTL() ? "اسم الشركة المسجل" : "Registered Company Name",
                        placeholder: Language.isRTL() ? "اسم الشركة المسجل في وزارة التجارة" : "Company legal name",
                        text: $companyName,
                        symbol: "building.2.fill"
                    )

                    PPStudioTextField(
                        title: Language.isRTL() ? "الاسم القانوني للكيان" : "Legal Entity Name",
                        placeholder: Language.isRTL() ? "الكيان القانوني ذ.م.م" : "e.g. Pure Pets W.L.L",
                        text: $legalName,
                        symbol: "doc.text.fill"
                    )
                }

                PPStudioTextField(
                    title: Language.isRTL() ? "العنوان والموقع الجغرافي" : "Physical Address / Location",
                    placeholder: Language.isRTL() ? "الشارع، المنطقة، رقم المبنى" : "Street, Zone, Building No.",
                    text: $address,
                    symbol: "mappin.circle.fill"
                )
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))

            // Section 3: Qatar City & Coverage
            VStack(alignment: .leading, spacing: 14) {
                Text(Language.isRTL() ? "المدينة ومناطق التغطية في قطر" : "Qatar Municipality & Coverage")
                    .font(PPBrandFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(.secondaryLabel))

                // Municipality Selector
                VStack(alignment: .leading, spacing: 6) {
                    Text(Language.isRTL() ? "البلدية / المدينة *" : "Municipality / City *")
                        .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(.secondaryLabel))

                    Menu {
                        ForEach(PPQatarCityCatalog.cities) { city in
                            Button(city.localizedName) {
                                selectedCityID = city.id
                                selectedAreas.removeAll()
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "building.columns.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(PPQatarCityCatalog.city(for: selectedCityID)?.localizedName ?? (Language.isRTL() ? "اختر المدينة" : "Select City"))
                                .font(PPBrandFont.bold(15, relativeTo: .body))
                                .foregroundStyle(Color(.label))
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(palette.hairline.opacity(0.3), lineWidth: 0.5)
                        )
                    }
                }

                // Coverage Areas Chips
                if let activeCity = PPQatarCityCatalog.city(for: selectedCityID), !activeCity.areas.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(Language.isRTL() ? "المناطق المشمولة بالخدمة" : "Service Coverage Areas")
                                .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                                .foregroundStyle(Color(.secondaryLabel))
                            Spacer()
                            Button(Language.isRTL() ? "تحديد الكل" : "Select All") {
                                selectedAreas = Set(activeCity.areas)
                            }
                            .font(PPBrandFont.bold(11.5, relativeTo: .caption2))
                        }

                        // Flow chips
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                            ForEach(activeCity.areas, id: \.self) { area in
                                let isIncluded = selectedAreas.contains(area)
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    if isIncluded {
                                        selectedAreas.remove(area)
                                    } else {
                                        selectedAreas.insert(area)
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isIncluded ? "checkmark" : "plus")
                                            .font(.system(size: 10, weight: .bold))
                                        Text(area)
                                            .font(isIncluded ? PPBrandFont.bold(12, relativeTo: .caption) : PPBrandFont.medium(12, relativeTo: .caption))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(isIncluded ? Color.accentColor : Color(.tertiarySystemFill))
                                    .foregroundStyle(isIncluded ? Color.white : Color(.label))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    // MARK: - Step 4: Licenses & Credentials

    private var credentialsStepView: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(trackText("Documents", fallback: Language.isRTL() ? "مستندات المنشأة" : "Business documents"),
                        Language.isRTL() ? "أرفق صوراً واضحة للسجل والترخيص. يخضع الاعتماد لمراجعة الفريق." : "Attach clear registration and license documents for the team's review.", symbol: "doc.viewfinder")

            // CR Card
            PPStudioDocumentUploadCard(
                title: Language.isRTL() ? "السجل التجاري (CR)" : "Commercial Registration (CR)",
                numberPlaceholder: Language.isRTL() ? "رقم السجل التجاري" : "Enter CR Number",
                number: $commercialRegistrationNumber,
                documentURL: $crDocURL,
                localImage: crLocalImage,
                isUploading: isUploadingCR,
                interactionsDisabled: documentWorkInProgress,
                documentTag: 200,
                onScanTapped: { triggerDocumentScanner(forTag: 200) },
                onPickPhotoTapped: { triggerDocumentPhotoPicker(forTag: 200) },
                onDeleteTapped: {
                    crLocalImage = nil
                    crDocURL = ""
                }
            )

            // License Card
            PPStudioDocumentUploadCard(
                title: trackText("License", fallback: Language.isRTL() ? "رخصة النشاط أو المزاولة الطبية" : "Trade / Medical License"),
                numberPlaceholder: Language.isRTL() ? "رقم الترخيص الرسمي" : "Enter License Number",
                number: $licenseNumber,
                documentURL: $licenseDocURL,
                localImage: licenseLocalImage,
                isUploading: isUploadingLicense,
                interactionsDisabled: documentWorkInProgress,
                documentTag: 100,
                onScanTapped: { triggerDocumentScanner(forTag: 100) },
                onPickPhotoTapped: { triggerDocumentPhotoPicker(forTag: 100) },
                onDeleteTapped: {
                    licenseLocalImage = nil
                    licenseDocURL = ""
                }
            )

            // Notes View
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.isRTL() ? "ملاحظات تشغيلية إضافية" : "Operational Remarks & Notes")
                    .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                    .foregroundStyle(Color(.secondaryLabel))

                TextEditor(text: $notes)
                    .font(PPBrandFont.regular(14, relativeTo: .body))
                    .frame(height: 90)
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color(.separator).opacity(0.6), lineWidth: 0.8)
                    )
            }
        }
    }

    // MARK: - Step 5: Review & Holographic Pass

    private var reviewStepView: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(trackText("Review", fallback: Language.isRTL() ? "راجع طلب الشراكة" : "Review your application"),
                        Language.isRTL() ? "تأكد من بياناتك قبل إرسال الطلب للمراجعة." : "Confirm your details before submitting for review.", symbol: "checklist")
            reviewSection(.archetype) {
                PPReviewRow(title: currentActivityLabel, value: PPProviderArchetypeCatalog.item(for: selectedType)?.localizedTitle ?? "")
            }
            reviewSection(.plan) {
                PPReviewRow(title: selectedPlan?.localizedName() ?? "", value: selectedPlan?.localizedPriceLine() ?? "")
            }
            reviewSection(.identity) {
                PPReviewRow(title: Language.isRTL() ? "المسؤول" : "Representative", value: fullName)
                PPReviewRow(title: Language.isRTL() ? "الجوال" : "Phone", value: phoneLocalNumber.hasPrefix("+") ? phoneLocalNumber : selectedCountryCode + phoneLocalNumber)
                PPReviewRow(title: Language.isRTL() ? "البريد" : "Email", value: email)
                PPReviewRow(title: trackText("Name", fallback: Language.isRTL() ? "النشاط" : "Business"), value: businessName)
                if !companyName.isEmpty { PPReviewRow(title: Language.isRTL() ? "الشركة" : "Company", value: companyName) }
                if !legalName.isEmpty { PPReviewRow(title: Language.isRTL() ? "الاسم القانوني" : "Legal name", value: legalName) }
                PPReviewRow(title: Language.isRTL() ? "العنوان" : "Address", value: address)
                PPReviewRow(title: Language.isRTL() ? "المدينة" : "City", value: PPQatarCityCatalog.city(for: selectedCityID)?.localizedName ?? "")
                PPReviewRow(title: Language.isRTL() ? "مناطق التغطية" : "Coverage", value: selectedAreas.sorted().joined(separator: " · "))
            }
            reviewSection(.credentials) {
                PPReviewRow(title: Language.isRTL() ? "رقم السجل التجاري" : "CR number", value: commercialRegistrationNumber)
                PPReviewRow(title: Language.isRTL() ? "مرفق السجل" : "CR attachment", value: attachmentStatus(crDocURL))
                PPReviewRow(title: trackText("License", fallback: Language.isRTL() ? "رقم الترخيص" : "License number"), value: licenseNumber)
                PPReviewRow(title: Language.isRTL() ? "مرفق الترخيص" : "License attachment", value: attachmentStatus(licenseDocURL))
                if !notes.isEmpty { PPReviewRow(title: Language.isRTL() ? "ملاحظات" : "Notes", value: notes) }
            }
            Label(Language.isRTL() ? "إرسال الطلب لا يعني الموافقة أو تفعيل الاشتراك." : "Submitting does not mean approval or subscription activation.", systemImage: "info.circle")
                .font(PPBrandFont.regular(15, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }
    }

    private var currentActivityLabel: String { Language.isRTL() ? "النشاط المختار" : "Selected activity" }
    private func attachmentStatus(_ url: String) -> String {
        url.isEmpty ? (Language.isRTL() ? "غير مرفق" : "Not attached") : (Language.isRTL() ? "تم الرفع" : "Uploaded")
    }
    private func reviewSection<Content: View>(_ step: PPPartnerStudioStep, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(stepTitle(step)).font(PPBrandFont.bold(18, relativeTo: .headline))
                Spacer()
                if steps.contains(step) {
                    Button(Language.isRTL() ? "تعديل" : "Edit") { go(to: step) }
                        .font(PPBrandFont.bold(15, relativeTo: .body))
                        .frame(minHeight: 44)
                        .disabled(documentWorkInProgress || isSubmitting)
                }
            }
            Divider()
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - Floating Bottom Dock

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if currentStep != steps.first {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            if let prev = PPPartnerStudioStep(rawValue: currentStep.rawValue - 1) {
                                go(to: prev)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.backward")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color(.label))
                            .frame(width: 52, height: 52)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Language.get("PulseCommand_Back", alter: nil))
                    .disabled(documentWorkInProgress || isSubmitting)
                }

                // Primary Next / Submit Button
                Button {
                    handlePrimaryAction()
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(primaryButtonTitle)
                                .font(PPBrandFont.bold(16, relativeTo: .headline))
                            Image(systemName: primaryButtonSymbol)
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(palette.accentStrong)
                    .foregroundStyle(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                }
                .buttonStyle(.plain)
                .disabled(isSubmitting || documentWorkInProgress || !isCurrentStepValid)
                .opacity(isCurrentStepValid && !documentWorkInProgress ? 1.0 : 0.5)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(
            Color(.systemGroupedBackground)
                .ignoresSafeArea(edges: .bottom)
                .overlay(
                    Rectangle()
                        .frame(height: 0.75)
                        .foregroundStyle(Color(.separator).opacity(0.35)),
                    alignment: .top
                )
                .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: -4)
        )
    }

    private var primaryButtonTitle: String {
        if currentStep == .review {
            return trackText("Submit", fallback: Language.isRTL() ? "إرسال طلب الاعتماد الآن" : "Submit Partner Application")
        } else {
            return Language.isRTL() ? "المتابعة للخطوة التالية" : "Continue"
        }
    }

    private var primaryButtonSymbol: String {
        if currentStep == .review {
            return "paperplane.fill"
        } else {
            return "arrow.forward"
        }
    }

    private var hasCurrentPlan: Bool {
        guard !isLoadingPlans, let plan = selectedPlan, plan.providerType == selectedType else { return false }
        return availablePlans.contains { $0 === plan }
    }

    private var isCurrentStepValid: Bool {
        switch currentStep {
        case .archetype:
            return eligibleTypes.contains(activityChoice)
        case .plan:
            return hasCurrentPlan
        case .identity:
            let hasName = !fullName.trimmingCharacters(in: .whitespaces).isEmpty
            let hasPhone = !phoneLocalNumber.trimmingCharacters(in: .whitespaces).isEmpty
            let hasBusinessName = selectedType != .service || !businessName.trimmingCharacters(in: .whitespaces).isEmpty
            return hasName && hasPhone && hasBusinessName
        case .credentials:
            return true // licenses are strongly encouraged but draft can save partials
        case .review:
            return eligibleTypes.contains(selectedType) && hasCurrentPlan &&
                !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !phoneLocalNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func handlePrimaryAction() {
        guard !documentWorkInProgress, !isSubmitting else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard sessionIsCurrent else {
            errorMessage = Language.get("ProviderSubmitSessionFailed", alter: nil)
            return
        }
        if currentStep == .archetype {
            guard eligibleTypes.contains(activityChoice) else { return }
            onOpenType(activityChoice)
        } else if currentStep == .review {
            submitApplication()
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                if let next = PPPartnerStudioStep(rawValue: currentStep.rawValue + 1) {
                    go(to: next)
                }
            }
            saveCurrentDraftLocally()
        }
    }

    // MARK: - Save Draft & Submit

    private func buildCurrentDraft() -> PPProviderApplicationDraft {
        let draft = PPProviderApplicationDraft()
        draft.providerType = selectedType
        draft.selectedPlanId = selectedPlan?.planID ?? restoredPlanID
        draft.fullName = fullName.trimmingCharacters(in: .whitespaces)

        let cleanPhone = phoneLocalNumber.trimmingCharacters(in: .whitespaces)
        if cleanPhone.hasPrefix("+") {
            draft.phone = cleanPhone
        } else {
            draft.phone = cleanPhone.isEmpty ? "" : "\(selectedCountryCode)\(cleanPhone)"
        }

        draft.email = email.trimmingCharacters(in: .whitespaces)
        draft.businessName = businessName.trimmingCharacters(in: .whitespaces)
        draft.companyName = companyName.trimmingCharacters(in: .whitespaces)
        draft.legalName = legalName.trimmingCharacters(in: .whitespaces)
        draft.address = address.trimmingCharacters(in: .whitespaces)
        draft.city = selectedCityID
        draft.coverageAreas = Array(selectedAreas)
        draft.licenseNumber = licenseNumber.trimmingCharacters(in: .whitespaces)
        draft.commercialRegistrationNumber = commercialRegistrationNumber.trimmingCharacters(in: .whitespaces)
        draft.licenseDocumentURL = licenseDocURL
        draft.commercialRegistrationDocumentURL = crDocURL
        draft.notes = notes.trimmingCharacters(in: .whitespaces)
        return draft
    }

    private func saveCurrentDraftLocally() {
        guard sessionIsCurrent, eligibleTypes.contains(selectedType), didSetupInitialData else { return }
        let draft = buildCurrentDraft()
        PPProviderApplicationManager.shared().save(draft, for: selectedType)
    }

    private func submitApplication() {
        guard !documentWorkInProgress, !isSubmitting, eligibleTypes.contains(selectedType),
              !isLoadingPlans else { return }
        guard hasCurrentPlan, let plan = selectedPlan else {
            errorMessage = Language.isRTL() ? "يرجى اختيار باقة قبل الإرسال." : "Please select a plan before submitting."
            return
        }

        let draft = buildCurrentDraft()
        let validationError = PPProviderApplicationManager.shared().validate(draft, selectedPlan: plan)
        if let error = validationError {
            errorMessage = error.localizedDescription
            return
        }

        // Duplicate check
        if let blocking = state?.blockingApplication(for: selectedType, planID: plan.planID) {
            errorMessage = String(format: Language.isRTL() ? "يوجد لديك طلب سابق بحالة (%@). يرجى انتظار استكمال مراجعة الطلب الحالي." : "You already have an active application in status (%@).", blocking.status)
            return
        }

        isSubmitting = true
        errorMessage = nil

        PPProviderApplicationManager.shared().submitDraft(draft, selectedPlan: plan) { response, error in
            DispatchQueue.main.async {
                self.isSubmitting = false
                guard self.sessionIsCurrent else { self.onDismiss(); return }
                if let error = error {
                    self.errorMessage = error.localizedDescription
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    PPProviderApplicationManager.shared().clearDraft(for: self.selectedType)
                    self.onSubmitted()
                    self.onDismiss()
                }
            }
        }
    }

    // MARK: - NextGen V10 document capture and account-scoped upload

    private var documentWorkInProgress: Bool {
        isPreparingDocument || showDocumentScanner || showPhotoPicker || isUploadingLicense || isUploadingCR
    }

    private func makeDocumentRequest(tag: Int) -> PPPartnerDocumentRequest? {
        guard !documentWorkInProgress, !isSubmitting, tag == 100 || tag == 200 else { return nil }
        let session = PPProSessionCoordinator.shared()
        guard sessionIsCurrent, let uid = session.activeUID, !uid.isEmpty,
              session.currentUser()?.uid == uid, state?.uid == nil || state?.uid == uid else {
            errorMessage = Language.get("ProDocumentSessionChanged", alter: nil)
            return nil
        }
        let request = PPPartnerDocumentRequest(tag: tag, uid: uid,
                                               generation: session.sessionGeneration, providerType: selectedType)
        documentRequest = request
        return request
    }

    private func isCurrentDocumentRequest(_ request: PPPartnerDocumentRequest) -> Bool {
        let session = PPProSessionCoordinator.shared()
        return documentRequest?.id == request.id && request.uid == session.activeUID &&
            request.generation == session.sessionGeneration && request.providerType == selectedType &&
            session.currentUser()?.uid == request.uid
    }

    private func triggerDocumentScanner(forTag tag: Int) {
        guard let request = makeDocumentRequest(tag: tag) else { return }
        guard VNDocumentCameraViewController.isSupported else {
            errorMessage = Language.get("ProDocumentScanUnavailable", alter: nil)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            scannerResult = nil
            showDocumentScanner = true
        case .notDetermined:
            isPreparingDocument = true
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard documentRequest?.id == request.id else { return }
                    isPreparingDocument = false
                    guard isCurrentDocumentRequest(request) else { return }
                    if granted {
                        scannerResult = nil
                        showDocumentScanner = true
                    } else {
                        errorMessage = Language.get("ProDocumentCameraDenied", alter: nil)
                    }
                }
            }
        default:
            errorMessage = Language.get("ProDocumentCameraDenied", alter: nil)
        }
    }

    private func triggerDocumentPhotoPicker(forTag tag: Int) {
        guard makeDocumentRequest(tag: tag) != nil else { return }
        photoPickerItem = nil
        showPhotoPicker = true
    }

    private func finishDocumentScan() {
        let result = scannerResult
        scannerResult = nil
        guard let request = documentRequest, isCurrentDocumentRequest(request), let result else { return }
        switch result {
        case .cancelled:
            documentRequest = nil
        case .failure(let key):
            errorMessage = Language.get(key, alter: nil)
            documentRequest = nil
        case .scanned(let image):
            uploadDocumentImage(image, request: request)
        }
    }

    private nonisolated static func encodeBoundedDocumentJPEG(_ image: UIImage) -> Data? {
        let maxUploadBytes = 7_500_000
        let maxStorageBytes = 8 * 1024 * 1024
        let pixelWidth = CGFloat(image.cgImage?.width ?? Int(image.size.width * image.scale))
        let pixelHeight = CGFloat(image.cgImage?.height ?? Int(image.size.height * image.scale))
        let longestEdge = max(pixelWidth, pixelHeight)
        let pointEdge = max(image.size.width, image.size.height)
        guard longestEdge > 0, pointEdge > 0 else { return nil }

        for maxEdge: CGFloat in [2400, 1800] {
            let targetEdge = min(longestEdge, maxEdge)
            let scale = targetEdge / pointEdge
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
            let normalized = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            for quality: CGFloat in [0.88, 0.78, 0.68, 0.56] {
                if let data = normalized.jpegData(compressionQuality: quality),
                   !data.isEmpty,
                   data.count < maxUploadBytes {
                    return data
                }
            }
            if maxEdge == 1800,
               let fallback = normalized.jpegData(compressionQuality: 0.45),
               !fallback.isEmpty,
               fallback.count < maxStorageBytes {
                return fallback
            }
        }
        return nil
    }

    private static func isRetryableDocumentStorageAuthError(_ error: Error?) -> Bool {
        guard let nsError = error as NSError? else { return false }
        if nsError.domain == StorageErrorDomain,
           let code = StorageErrorCode(rawValue: nsError.code) {
            switch code {
            case .unauthenticated, .unauthorized, .unknown, .retryLimitExceeded:
                return true
            default:
                return false
            }
        }
        return false
    }

    private static func logSanitizedDocumentUploadFailure(stage: String, error: Error?) {
        #if DEBUG
        if let nsError = error as NSError? {
            print("[PartnerOnboardingUpload] stage=\(stage) domain=\(nsError.domain) code=\(nsError.code)")
        } else {
            print("[PartnerOnboardingUpload] stage=\(stage) reason=missing_session_or_payload")
        }
        #endif
    }

    private func uploadDocumentImage(_ image: UIImage, request: PPPartnerDocumentRequest) {
        guard isCurrentDocumentRequest(request) else {
            errorMessage = Language.get("ProDocumentSessionChanged", alter: nil)
            return
        }
        let isLicense = request.tag == 100
        if isLicense { isUploadingLicense = true } else { isUploadingCR = true }

        // Preserve fine print and seals: normalize to a bounded <=2400-pixel JPEG (<8 MB).
        DispatchQueue.global(qos: .userInitiated).async {
            let jpegData = Self.encodeBoundedDocumentJPEG(image)

            DispatchQueue.main.async {
                guard documentRequest?.id == request.id else { return }
                // Resolve the account-scoped, non-Sendable Firebase instance only
                // after returning to the main actor. Never capture it in the encoder.
                guard isCurrentDocumentRequest(request), let jpegData,
                      let activeStorage = PPProSessionCoordinator.shared().activeStorage() else {
                    Self.logSanitizedDocumentUploadFailure(stage: "preflight", error: nil)
                    finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
                    return
                }
                _ = activeStorage
                performDocumentStoragePut(
                    jpegData: jpegData,
                    image: image,
                    request: request,
                    isLicense: isLicense,
                    didRefreshSession: false
                )
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            guard documentRequest?.id == request.id,
                  isUploadingLicense || isUploadingCR else { return }
            documentUploadTask?.cancel()
            finishDocumentUpload(request, errorKey: "ProDocumentUploadTimeout")
        }
    }

    private func performDocumentStoragePut(
        jpegData: Data,
        image: UIImage,
        request: PPPartnerDocumentRequest,
        isLicense: Bool,
        didRefreshSession: Bool
    ) {
        guard documentRequest?.id == request.id,
              isCurrentDocumentRequest(request),
              let activeStorage = PPProSessionCoordinator.shared().activeStorage() else {
            Self.logSanitizedDocumentUploadFailure(stage: "put_resolve_storage", error: nil)
            finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
            return
        }
        let suffix = isLicense ? "license" : "commercial_reg"
        let path = "provider_applications/\(request.uid)/\(suffix)_\(UUID().uuidString).jpg"
        let storageRef = activeStorage.reference().child(path)
        let meta = StorageMetadata()
        meta.contentType = "image/jpeg"
        meta.customMetadata = ["uploaded_by": request.uid]

        documentUploadTask = storageRef.putData(jpegData, metadata: meta) { _, error in
            DispatchQueue.main.async {
                guard documentRequest?.id == request.id else { return }
                guard isCurrentDocumentRequest(request) else {
                    finishDocumentUpload(request, errorKey: "ProDocumentSessionChanged")
                    return
                }
                if let error {
                    Self.logSanitizedDocumentUploadFailure(stage: didRefreshSession ? "put_retry" : "put", error: error)
                    if !didRefreshSession, Self.isRetryableDocumentStorageAuthError(error) {
                        PPProviderApplicationManager.shared().refreshActiveAuthSession { _ in
                            guard documentRequest?.id == request.id, isCurrentDocumentRequest(request) else {
                                finishDocumentUpload(request, errorKey: "ProDocumentSessionChanged")
                                return
                            }
                            performDocumentStoragePut(
                                jpegData: jpegData,
                                image: image,
                                request: request,
                                isLicense: isLicense,
                                didRefreshSession: true
                            )
                        }
                        return
                    }
                    finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
                    return
                }
                resolveUploadedDocumentDownloadURL(
                    path: path,
                    image: image,
                    request: request,
                    isLicense: isLicense,
                    didRefreshSession: didRefreshSession
                )
            }
        }
    }

    private func resolveUploadedDocumentDownloadURL(
        path: String,
        image: UIImage,
        request: PPPartnerDocumentRequest,
        isLicense: Bool,
        didRefreshSession: Bool
    ) {
        guard documentRequest?.id == request.id,
              isCurrentDocumentRequest(request),
              let currentStorage = PPProSessionCoordinator.shared().activeStorage() else {
            Self.logSanitizedDocumentUploadFailure(stage: "url_resolve_storage", error: nil)
            finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
            return
        }
        // Re-resolve after the account fence instead of capturing
        // a non-Sendable StorageReference in the SDK callback.
        currentStorage.reference().child(path).downloadURL { url, error in
            DispatchQueue.main.async {
                guard documentRequest?.id == request.id else { return }
                guard isCurrentDocumentRequest(request) else {
                    finishDocumentUpload(request, errorKey: "ProDocumentSessionChanged")
                    return
                }
                if let error {
                    Self.logSanitizedDocumentUploadFailure(stage: didRefreshSession ? "url_retry" : "url", error: error)
                    if !didRefreshSession, Self.isRetryableDocumentStorageAuthError(error) {
                        PPProviderApplicationManager.shared().refreshActiveAuthSession { _ in
                            guard documentRequest?.id == request.id, isCurrentDocumentRequest(request) else {
                                finishDocumentUpload(request, errorKey: "ProDocumentSessionChanged")
                                return
                            }
                            resolveUploadedDocumentDownloadURL(
                                path: path,
                                image: image,
                                request: request,
                                isLicense: isLicense,
                                didRefreshSession: true
                            )
                        }
                        return
                    }
                    finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
                    return
                }
                guard let abs = url?.absoluteString, !abs.isEmpty else {
                    Self.logSanitizedDocumentUploadFailure(stage: "url_empty", error: nil)
                    finishDocumentUpload(request, errorKey: "ProDocumentUploadFailed")
                    return
                }
                // A local image is not a ready attachment until Storage confirms the URL.
                if isLicense {
                    self.licenseLocalImage = image
                    self.licenseDocURL = abs
                } else {
                    self.crLocalImage = image
                    self.crDocURL = abs
                }
                finishDocumentUpload(request, errorKey: nil)
                saveCurrentDraftLocally()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    private func finishDocumentUpload(_ request: PPPartnerDocumentRequest, errorKey: String?) {
        guard documentRequest?.id == request.id else { return }
        let current = isCurrentDocumentRequest(request)
        documentUploadTask = nil
        documentRequest = nil
        isPreparingDocument = false
        if request.tag == 100 { isUploadingLicense = false } else { isUploadingCR = false }
        if current, let errorKey {
            errorMessage = Language.get(errorKey, alter: nil)
        }
    }
}

private struct PPPartnerDocumentRequest {
    let id = UUID()
    let tag: Int
    let uid: String
    let generation: UInt
    let providerType: PPProviderType
}

private enum PPPartnerDocumentError: Error { case invalidImage }

enum PPPartnerDocumentScanResult {
    case cancelled
    case failure(String)
    case scanned(UIImage)
}

// VisionKit supplies edge detection, automatic/manual capture, crop correction,
// page review and document filters. SwiftUI owns presentation and dismissal.
struct PPPartnerNativeDocumentScanner: UIViewControllerRepresentable {
    let onResult: (PPPartnerDocumentScanResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onResult: (PPPartnerDocumentScanResult) -> Void
        private var didFinish = false

        init(onResult: @escaping (PPPartnerDocumentScanResult) -> Void) { self.onResult = onResult }

        private func finish(_ result: PPPartnerDocumentScanResult) {
            guard !didFinish else { return }
            didFinish = true
            onResult(result)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish(.cancelled)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            finish(.failure("ProDocumentScanFailed"))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // Current application schema has one URL per credential, not a page array.
            guard scan.pageCount == 1 else {
                finish(.failure("ProDocumentScanSinglePage"))
                return
            }
            finish(.scanned(scan.imageOfPage(at: 0)))
        }
    }
}

// MARK: - Reusable Studio Subviews

struct PPStudioStepBar: View {
    let steps: [PPPartnerStudioStep]
    let currentStep: PPPartnerStudioStep
    var activeColor: Color = Color(uiColor: .ppPrimary)
    var body: some View {
        HStack(spacing: 6) {
            ForEach(steps) { step in
                Capsule()
                    .fill(step.rawValue <= currentStep.rawValue ? activeColor : Color(.tertiarySystemFill))
                    .frame(height: step == currentStep ? 7 : 4)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PPStudioTextField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var symbol: String? = nil
    var keyboardType: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(PPBrandFont.medium(12.5, relativeTo: .caption))
                .foregroundStyle(Color(.secondaryLabel))

            HStack(spacing: 10) {
                if let symbol = symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.accentColor.opacity(0.8))
                        .frame(width: 20)
                }

                TextField(placeholder, text: $text)
                    .font(PPBrandFont.medium(15, relativeTo: .body))
                    .keyboardType(keyboardType)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.6), lineWidth: 0.8)
            )
        }
    }
}

private struct PPStudioDocumentUploadCard: View {
    
    let title: String
    let numberPlaceholder: String
    @Binding var number: String
    @Binding var documentURL: String
    var localImage: UIImage? = nil
    let isUploading: Bool
    let interactionsDisabled: Bool
    let documentTag: Int
    let onScanTapped: () -> Void
    let onPickPhotoTapped: () -> Void
    let onDeleteTapped: () -> Void

    private var hasDocument: Bool {
        !documentURL.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(PPBrandFont.bold(14, relativeTo: .subheadline))
                .foregroundStyle(Color(.label))

            TextField(numberPlaceholder, text: $number)
                .font(PPBrandFont.medium(15, relativeTo: .body))
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color(.separator).opacity(0.6), lineWidth: 0.8)
                )

            // Attachment Zone
            if hasDocument {
                HStack(spacing: 12) {
                    // Preview Thumbnail
                    ZStack(alignment: .bottomTrailing) {
                        if let img = localImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.2)
                                )
                                .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
                        } else if let url = URL(string: documentURL), !documentURL.isEmpty {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                case .failure(_):
                                    Color(.tertiarySystemFill)
                                        .overlay(Image(systemName: "doc.text.fill").font(.system(size: 20)).foregroundStyle(Color(.secondaryLabel)))
                                case .empty:
                                    ProgressView().scaleEffect(0.7)
                                @unknown default:
                                    Color(.tertiarySystemFill)
                                }
                            }
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.2)
                            )
                            .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
                        }

                        // Status pill badge
                        if isUploading {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                        .scaleEffect(0.5)
                                )
                                .offset(x: 4, y: 4)
                        } else {
                            Circle()
                                .fill(Color(hex: "#10B981"))
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Color.white)
                                )
                                .offset(x: 4, y: 4)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(Language.isRTL() ? "تم إرفاق المستند" : "Document Attached")
                                .font(PPBrandFont.bold(13.5, relativeTo: .subheadline))
                                .foregroundStyle(Color(.label))

                            if isUploading {
                                Text(Language.isRTL() ? "جارٍ الرفع..." : "Uploading...")
                                    .font(PPBrandFont.medium(11, relativeTo: .caption2))
                                    .foregroundStyle(Color.orange)
                            } else {
                                Text(Language.isRTL() ? "جاهز" : "Ready")
                                    .font(PPBrandFont.bold(10.5, relativeTo: .caption2))
                                    .foregroundStyle(Color(hex: "#10B981"))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: "#10B981").opacity(0.12), in: Capsule())
                            }
                        }

                        Text(Language.isRTL() ? "انقر على أيقونة الحذف لإعادة الاختيار" : "Tap trash icon to replace")
                            .font(PPBrandFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button(action: onDeleteTapped) {
                        ZStack {
                            Circle()
                                .fill(Color.red.opacity(0.12))
                                .frame(width: 44, height: 44)
                            Image(systemName: "trash.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.red)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(interactionsDisabled)
                    .accessibilityLabel(Language.isRTL() ? "حذف المستند" : "Delete document")
                    .accessibilityIdentifier("pro.credentials.delete.\(documentTag)")
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: "#10B981").opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color(hex: "#10B981").opacity(0.25), lineWidth: 0.8)
                )
            } else if isUploading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(Language.isRTL() ? "جارٍ معالجة المستند..." : "Processing document...")
                        .font(PPBrandFont.medium(13, relativeTo: .body))
                        .foregroundStyle(Color(.secondaryLabel))
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(Color(.tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Language.get("ProDocumentScanHint", alter: nil))
                        .font(PPBrandFont.regular(13, relativeTo: .subheadline))
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: onScanTapped) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.viewfinder.fill")
                            Text(Language.get("ProDocumentScanAction", alter: nil))
                                .font(PPBrandFont.bold(13, relativeTo: .subheadline))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .frame(minHeight: 48)
                        .background(Color(uiColor: .ppPrimary))
                        .foregroundStyle(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .disabled(interactionsDisabled)
                    .accessibilityIdentifier("pro.credentials.scan.\(documentTag)")

                    Button(action: onPickPhotoTapped) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus")
                            Text(Language.isRTL() ? "اختيار صورة" : "Pick Photo")
                                .font(PPBrandFont.bold(13, relativeTo: .subheadline))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .frame(minHeight: 48)
                        .background(Color(.tertiarySystemFill))
                        .foregroundStyle(Color(.label))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .disabled(interactionsDisabled)
                    .accessibilityIdentifier("pro.credentials.photo.\(documentTag)")
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct PPReviewRow: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(PPBrandFont.medium(13, relativeTo: .subheadline)).foregroundStyle(Color(.secondaryLabel))
            Text(value.isEmpty ? "—" : value)
                .font(PPBrandFont.bold(16, relativeTo: .body))
                .foregroundStyle(Color(.label))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Objective-C UIHostingController Bridge

@objc(PPBecomePartnerStudioHostingController)
public final class PPBecomePartnerStudioHostingController: UIViewController {
    private let state: PPProviderOnboardingState?
    private let eligibleTypes: [NSNumber]
    private let preferredType: PPProviderType
    private var onSubmittedHandler: (() -> Void)?
    private var onDismissHandler: (() -> Void)?

    @objc public init(
        state: PPProviderOnboardingState?,
        eligibleTypes: [NSNumber],
        preferredType: PPProviderType,
        onSubmitted: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.state = state
        self.eligibleTypes = eligibleTypes
        self.preferredType = preferredType
        self.onSubmittedHandler = onSubmitted
        self.onDismissHandler = onDismiss
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.systemGroupedBackground

        let mappedTypes: [PPProviderType] = eligibleTypes.compactMap {
            PPProviderType(rawValue: $0.intValue)
        }

        let studioView = PPBecomePartnerStudioSheet(
            state: self.state,
            eligibleTypes: mappedTypes,
            preferredType: self.preferredType,
            onSubmitted: { [weak self] in
                self?.onSubmittedHandler?()
            },
            onDismiss: { [weak self] in
                if let dismiss = self?.onDismissHandler {
                    dismiss()
                } else {
                    self?.dismiss(animated: true, completion: nil)
                }
            }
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
