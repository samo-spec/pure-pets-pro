//
//  PPBecomePartnerStudioSheet.swift
//  PurePetsPro
//
//  Shop Window partner application, hosted in the existing provider sheet.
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

// MARK: - Shop Window presentation

private func windowText(_ key: String) -> String {
    Language.get("ProApply_Window_" + key, alter: nil)
}

private extension PPProPalette {
    var windowPaper: Color { isDark ? Color(hex: "#2B2024") : Color(hex: "#F7F1ED") }
    var windowLine: Color { isDark ? Color(hex: "#493A3F") : Color(hex: "#E6DADD") }
    var windowSuccess: Color { isDark ? Color(hex: "#8FDAC4") : Color(hex: "#156960") }
}

private extension View {
    func windowGroup(_ palette: PPProPalette) -> some View {
        background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(palette.windowLine, lineWidth: 1) }
    }
}

private extension PPProviderArchetypeItem {
    var windowTitle: String {
        switch providerType {
        case .deliverySubscription: return windowText("delivery")
        case .service: return windowText("service")
        case .marketplace: return windowText("store")
        case .deliveryCompany: return windowText("fleet")
        default: return localizedTitle
        }
    }
    var windowSubtitle: String {
        switch providerType {
        case .deliverySubscription: return windowText("deliveryHint")
        case .service: return windowText("serviceHint")
        case .marketplace: return windowText("storeHint")
        case .deliveryCompany: return windowText("fleetHint")
        case .vet: return windowText("vetHint")
        case .pharmacy: return windowText("pharmacyHint")
        default: return localizedSubtitle
        }
    }
    var windowHint: String {
        switch providerType {
        case .deliverySubscription: return windowText("deliveryNeed")
        case .service: return windowText("serviceNeed")
        case .marketplace: return windowText("storeNeed")
        case .deliveryCompany: return windowText("fleetNeed")
        case .vet: return windowText("vetNeed")
        case .pharmacy: return windowText("pharmacyNeed")
        case .organization: return windowText("organizationNeed")
        default: return ""
        }
    }
    var windowSymbol: String {
        switch providerType {
        case .service: return "scissors"
        case .marketplace: return "storefront"
        case .deliveryCompany: return "box.truck"
        default: return symbol
        }
    }
    func windowTint(dark: Bool) -> Color {
        switch providerType {
        case .service: return Color(uiColor: .ppAccentText)
        case .vet: return Color(hex: dark ? "#8FDAC4" : "#156960")
        case .marketplace: return Color(hex: dark ? "#E6C87D" : "#995127")
        case .pharmacy, .deliveryCompany, .organization: return Color(hex: dark ? "#C6B3F8" : "#684BB2")
        default: return Color(hex: accentColorHex)
        }
    }
}

private extension PPQatarCityItem {
    // Keep the stored area identifiers stable in either language.
    func displayName(for area: String) -> String {
        guard let index = areas.firstIndex(of: area) else { return area }
        let labels = windowText("areas" + id).components(separatedBy: "،")
        return labels.count == areas.count ? labels[index] : area
    }
}

private struct PPPartnerShopWindow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.layoutDirection) private var direction
    private var palette: PPProPalette { .resolve(scheme) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text(windowText("activityTitle"))
                    .font(PPBrandFont.bold(29, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                Text(windowText("activityHint"))
                    .font(PPBrandFont.medium(17, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
            .padding(.leading, 22)
            .padding(.top, 18)
            .padding(.bottom, 34)
            if !size.isAccessibilitySize {
                storefront
                    .frame(maxWidth: 182)
                    .containerRelativeFrame(.horizontal) { width, _ in min(182, width * 0.42) }
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)
            }
        }
        .background(alignment: .bottom) {
            Canvas { context, bounds in
                let profile: [CGPoint] = [
                    .init(x: 0, y: 36), .init(x: 16, y: 36), .init(x: 16, y: 24), .init(x: 35, y: 24),
                    .init(x: 35, y: 44), .init(x: 56, y: 44), .init(x: 56, y: 35), .init(x: 75, y: 35),
                    .init(x: 75, y: 18), .init(x: 94, y: 18), .init(x: 94, y: 45), .init(x: 120, y: 45),
                    .init(x: 120, y: 31), .init(x: 135, y: 31), .init(x: 135, y: 9), .init(x: 149, y: 9),
                    .init(x: 149, y: 44), .init(x: 164, y: 44), .init(x: 164, y: 13), .init(x: 183, y: 0),
                    .init(x: 183, y: 43), .init(x: 195, y: 43), .init(x: 195, y: 28), .init(x: 206, y: 28),
                    .init(x: 206, y: 40), .init(x: 400, y: 40)
                ]
                var skyline = Path()
                skyline.addLines(profile)
                context.scaleBy(x: bounds.width / 400, y: 1)
                context.stroke(skyline, with: .color(Color(hex: "#D88063").opacity(0.3)), lineWidth: 1)
            }
            .frame(height: 53)
            .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
            .accessibilityHidden(true)
        }
        .background(palette.windowPaper)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 30, bottomTrailingRadius: 30))
        .accessibilityElement(children: .combine)
    }

    private var storefront: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 184, y: bounds.height / 138)
            func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                       _ color: String, _ radius: CGFloat = 0) {
                let rect = CGRect(x: x, y: y, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(Color(hex: color)))
            }
            block(14, 9, 156, 129, "#D88063", 14)
            block(19, 23, 146, 112, "#FFE5C4")
            block(27, 42, 130, 84, "#512133")
            block(31, 48, 122, 73, "#883D49")
            var shade = Path()
            shade.addLines([CGPoint(x: 31, y: 121), CGPoint(x: 110, y: 48),
                            CGPoint(x: 153, y: 48), CGPoint(x: 153, y: 121)])
            context.fill(shade, with: .color(Color(hex: "#672439")))
            block(37, 75, 19, 44, "#EDAE60")
            block(127, 65, 20, 54, "#EDAE60")
            let cat = context.resolve(Image("homeHeroCat"))
            let height = min(86, 96 * cat.size.height / max(1, cat.size.width))
            let width = height * cat.size.width / max(1, cat.size.height)
            context.draw(cat, in: CGRect(x: 92 - width / 2, y: 123 - height, width: width, height: height))
            block(17, 17, 150, 6, "#682437", 3)
            for i in 0..<9 {
                let x = 16 + CGFloat(i) * 17
                let edge = 6 + CGFloat(i) * 19
                var stripe = Path()
                stripe.move(to: CGPoint(x: x, y: 22))
                stripe.addLine(to: CGPoint(x: x + 17.5, y: 22))
                stripe.addLine(to: CGPoint(x: edge + 19.5, y: 46))
                stripe.addQuadCurve(to: CGPoint(x: edge, y: 46), control: CGPoint(x: edge + 9.5, y: 63))
                stripe.closeSubpath()
                context.fill(stripe, with: .color(Color(hex: i.isMultiple(of: 2) ? "#B31D47" : "#FFF3D8")))
            }
            block(7, 123, 170, 7, "#FFC882", 3)
            block(16, 130, 152, 5, "#A95338", 2)
        }
        .aspectRatio(184.0 / 138.0, contentMode: .fit)
        .scaleEffect(x: direction == .rightToLeft ? 1 : -1, y: 1)
    }
}

private struct PPPartnerFeeExample: View {
    let rate: Decimal
    let currency: String
    @State private var amount = 100
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var palette: PPProPalette { .resolve(scheme) }

    private func money(_ value: Decimal) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...2)))
        if currency.uppercased() == "QAR" { return String(format: windowText("riyal"), number) }
        return value.formatted(.currency(code: currency))
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let fee = money(Decimal(amount) * rate / 100)
        return VStack(alignment: .leading, spacing: 12) {
            Text(windowText("itemPrice")).font(PPBrandFont.bold(17, relativeTo: .headline))
            layout {
                ForEach([50, 100, 200], id: \.self) { price in
                    let chosen = amount == price
                    Button {
                        guard !chosen else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { amount = price }
                    } label: {
                        Text(money(Decimal(price)))
                            .font(PPBrandFont.bold(17, relativeTo: .body))
                            .foregroundStyle(chosen ? palette.accentText : palette.text)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(chosen ? palette.surface : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityValue(money(Decimal(price) * rate / 100) + " " + windowText("fee"))
                    .accessibilityIdentifier("pro.onboarding.example.\(price)")
                }
            }
            Rectangle()
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(palette.secondary.opacity(0.45))
                .frame(height: 1)
                .padding(.horizontal, -16)
                .accessibilityHidden(true)
            PPReviewRow(title: windowText("fee"), value: fee, accent: true)
        }
        .padding(16)
        .background(palette.windowPaper, in: RoundedRectangle(cornerRadius: 20))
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

    @State private var editingReview = false
    @State private var returnToSection: PPPartnerStudioStep?
    @State private var editingDocument: Int?
    @State private var receivedStatus: String?
    @State private var submissionUnconfirmed = false
    @State private var offerStatusCheck = false
    @State private var cameraFallbackTag: Int?
    @State private var retryImages: [Int: UIImage] = [:]
    @State private var retryErrors: [Int: String] = [:]
    @AccessibilityFocusState private var headingFocused: Bool
    @AccessibilityFocusState private var reviewFocus: PPPartnerStudioStep?
    @AccessibilityFocusState private var documentFocus: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.colorScheme) private var colorScheme
    private var palette: PPProPalette { .resolve(colorScheme) }
    private var opening: Bool { currentStep == .archetype }
    private var finished: Bool { receivedStatus != nil }
    private var useInlineActions: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }
    private var locked: Bool { documentWorkInProgress || isSubmitting }
    private var motion: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.2) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !useInlineActions { onboardingHeader }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 0).id("partner.step.top")
                            if useInlineActions { onboardingHeader }
                            pageContent
                                .disabled(isSubmitting)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 20)
                            if useInlineActions { bottomActionBar }
                        }
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: currentStep) { _, step in
                        if step == .review, let section = returnToSection {
                            proxy.scrollTo(section, anchor: .center)
                            reviewFocus = section
                            returnToSection = nil
                        } else if step == .credentials, let tag = editingDocument {
                            proxy.scrollTo(tag, anchor: .top)
                            documentFocus = tag
                            editingDocument = nil
                        } else {
                            proxy.scrollTo("partner.step.top", anchor: .top)
                            headingFocused = true
                        }
                    }
                    .onChange(of: finished || submissionUnconfirmed) { _, _ in
                        proxy.scrollTo("partner.step.top", anchor: .top)
                        headingFocused = true
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !useInlineActions { bottomActionBar }
                }
            }
            .foregroundStyle(palette.text)
            .background(palette.surface.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .interactiveDismissDisabled(locked)
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
                planRequestID = UUID()
                documentRequest = nil
                documentUploadTask?.cancel()
                documentUploadTask = nil
                retryImages.removeAll()
                retryErrors.removeAll()
                isSubmitting = false
                onDismiss()
            }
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
                if offerStatusCheck {
                    return Alert(title: Text(windowText("alert")), message: Text(errorMessage ?? ""),
                                 primaryButton: .default(Text(windowText("check"))) {
                                     offerStatusCheck = false
                                     close()
                                 },
                                 secondaryButton: .cancel(Text(Language.get("Edit", alter: nil))) {
                                     offerStatusCheck = false
                                 })
                }
                return Alert(title: Text(windowText("alert")), message: Text(errorMessage ?? ""),
                      dismissButton: .default(Text(Language.get("OK", alter: nil))))
            }
            .confirmationDialog(Language.get("ProDocumentCameraDenied", alter: nil),
                                isPresented: Binding(get: { cameraFallbackTag != nil },
                                                     set: { if !$0 { cameraFallbackTag = nil } }),
                                titleVisibility: .visible, presenting: cameraFallbackTag) { tag in
                Button(windowText("photo")) { triggerDocumentPhotoPicker(forTag: tag) }
                Button(Language.get("Cancel", alter: nil), role: .cancel) {}
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(palette.accentText)
    }

    @ViewBuilder private var pageContent: some View {
        if finished {
            submittedView
        } else {
            switch currentStep {
            case .archetype: archetypeStepView
            case .plan: planStepView
            case .identity: identityStepView
            case .credentials: credentialsStepView
            case .review: reviewStepView
            }
        }
    }

    private var activity: String {
        PPProviderArchetypeCatalog.item(for: selectedType)?.windowTitle ?? ""
    }

    private func stepTitle(_ step: PPPartnerStudioStep) -> String {
        switch step {
        case .archetype: return windowText("activity")
        case .plan: return windowText("plan")
        case .identity: return trackText("Details", fallback: windowText("details"))
        case .credentials: return trackText("Documents", fallback: windowText("documents"))
        case .review: return windowText("review")
        }
    }

    private var onboardingHeader: some View {
        let index = (steps.firstIndex(of: currentStep) ?? 0) + 1
        let count = String(format: windowText("step"), index, steps.count)
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(opening ? palette.surface : palette.canvas, in: Circle())
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(locked)
                .accessibilityLabel(Language.get("Close", alter: nil))
                Text(trackText("Title", fallback: windowText("title")))
                    .font(PPBrandFont.bold(18, relativeTo: .headline))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                if finished {
                    Color.clear.frame(width: 44, height: 1)
                } else {
                    Text(count)
                        .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(palette.accentText)
                        .monospacedDigit()
                        .frame(minWidth: 44)
                        .accessibilityLabel(stepTitle(currentStep) + ", " + count)
                }
            }
            if !finished {
                HStack(spacing: 5) {
                    ForEach(steps) { step in
                        Capsule()
                            .fill(step.rawValue <= currentStep.rawValue ? palette.accent : palette.hairline)
                            .frame(height: 4)
                    }
                }
                .animation(motion, value: currentStep)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background((opening ? palette.windowPaper : palette.surface).ignoresSafeArea(edges: .top))
    }

    private func stepHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(activity)
                    .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(palette.accentText)
                Text(title)
                    .font(PPBrandFont.bold(31, relativeTo: .largeTitle))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headingFocused)
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(palette.accentText)
                    .frame(width: 54, height: 56)
                    .background(palette.windowPaper, in: RoundedRectangle(cornerRadius: 15))
                    .rotationEffect(.degrees(Language.isRTL() ? -6 : 6))
                    .accessibilityHidden(true)
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 6)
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
                plansError = windowText("noPlans")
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

    // MARK: - Activity and plan

    private var archetypeStepView: some View {
        let choices = PPProviderArchetypeCatalog.allItems.filter { eligibleTypes.contains($0.providerType) }
        return VStack(spacing: 0) {
            PPPartnerShopWindow()
                .padding(.horizontal, -20)
                .padding(.bottom, 18)
                .accessibilityFocused($headingFocused)
            if choices.isEmpty {
                Text(windowText("empty"))
                    .font(PPBrandFont.medium(17, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
            }
            ForEach(choices) { item in
                let selected = activityChoice == item.providerType
                Button {
                    guard !locked, eligibleTypes.contains(item.providerType), !selected else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(motion) { activityChoice = item.providerType }
                } label: {
                    HStack(spacing: 12) {
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: item.windowSymbol)
                                .font(.system(size: 21, weight: .medium))
                                .foregroundStyle(item.windowTint(dark: palette.isDark))
                                .frame(width: 46, height: 46)
                                .background(item.windowTint(dark: palette.isDark).opacity(0.11),
                                            in: RoundedRectangle(cornerRadius: 15))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.windowTitle)
                                .font(PPBrandFont.bold(19, relativeTo: .headline))
                                .foregroundStyle(selected ? palette.accentText : palette.text)
                            Text(item.windowSubtitle)
                                .font(PPBrandFont.medium(16, relativeTo: .body))
                                .foregroundStyle(palette.secondary)
                            if selected {
                                Text(item.windowHint)
                                    .font(PPBrandFont.bold(15, relativeTo: .footnote))
                                    .foregroundStyle(palette.accentText)
                                    .transition(.opacity)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        choiceMark(selected)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 13)
                    .frame(minHeight: 84)
                    .background(selected ? palette.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(selected ? palette.accent : Color.clear, lineWidth: 1.25)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PPProHomeControlStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("pro.onboarding.activity.\(item.id)")
                if item.id != choices.last?.id {
                    Divider().opacity(selected ? 0 : 0.55)
                }
            }
        }
    }

    private func choiceMark(_ selected: Bool) -> some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(selected ? palette.accent : palette.secondary)
            .accessibilityHidden(true)
    }

    private var planStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(trackText("Plans", fallback: windowText("planTitle")), symbol: "tag")
            if isLoadingPlans {
                ProgressView(windowText("loading"))
                    .font(PPBrandFont.medium(16, relativeTo: .body))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
            } else if let error = plansError {
                VStack(alignment: .leading, spacing: 8) {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(PPBrandFont.medium(16, relativeTo: .body))
                    Button(Language.get("TryAgain", alter: nil), action: reloadPlansForSelectedType)
                        .font(PPBrandFont.bold(17, relativeTo: .body))
                        .frame(minHeight: 44)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .windowGroup(palette)
            } else if !availablePlans.isEmpty {
                if selectedPlan == nil {
                    Label(Language.get("ProApply_ReselectPlan", alter: nil), systemImage: "info.circle")
                        .font(PPBrandFont.medium(16, relativeTo: .body))
                        .foregroundStyle(palette.accentText)
                }
                VStack(spacing: 0) {
                    ForEach(availablePlans, id: \.planID) { plan in
                        if plan.planID != availablePlans.first?.planID { Divider() }
                        planRow(plan)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .windowGroup(palette)
                if let plan = selectedPlan, hasCurrentPlan, let rate = exampleRate(plan) {
                    PPPartnerFeeExample(rate: rate, currency: plan.currency)
                        .id(plan.planID)
                        .transition(.opacity)
                }
            }
        }
    }

    private func planRow(_ plan: PPProviderPlan) -> some View {
        let selected = selectedPlan?.planID == plan.planID
        let description = plan.localizedDescriptionText()
        return Button {
            guard !selected, !locked else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(motion) { selectedPlan = plan }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { planName(plan) }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { planName(plan) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    choiceMark(selected)
                }
                Text(plan.localizedPriceLine())
                    .font(PPBrandFont.bold(24, relativeTo: .title2))
                    .foregroundStyle(selected ? palette.accentText : palette.text)
                if !description.isEmpty {
                    Text(description)
                        .font(PPBrandFont.medium(16, relativeTo: .body))
                        .foregroundStyle(palette.secondary)
                }
                ForEach(Array(plan.features.enumerated()), id: \.offset) { _, feature in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.accentText)
                            .accessibilityHidden(true)
                        Text(feature).font(PPBrandFont.medium(16, relativeTo: .body))
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.accentSoft : palette.surface)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("pro.onboarding.plan." + plan.planID)
    }

    @ViewBuilder private func planName(_ plan: PPProviderPlan) -> some View {
        Text(plan.localizedName()).font(PPBrandFont.bold(21, relativeTo: .title3))
        if plan.recommended {
            Label(windowText("recommended"), systemImage: "sparkles")
                .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(palette.accentText)
        }
    }

    // Use the same display rate as PPProviderPlan.localizedPriceLine(). Never modify a billing field.
    private func exampleRate(_ plan: PPProviderPlan) -> Decimal? {
        guard plan.costType == .percentage, ["item", "product"].contains(plan.percentageBasis),
              !plan.currency.isEmpty else { return nil }
        let value = plan.costValue > 0 ? plan.costValue : plan.priceAmount
        guard value.isFinite, value > 0, value <= 100 else { return nil }
        return Decimal(string: String(value))
    }

    // MARK: - Representative, business and coverage

    private var isFleet: Bool { selectedType == .deliveryCompany }
    private var showsCompany: Bool { isFleet || selectedType == .service }
    private var businessLabel: String {
        trackText("Name", fallback: windowText(selectedType == .marketplace ? "storeName" : "businessName"))
    }
    private var city: PPQatarCityItem? { PPQatarCityCatalog.city(for: selectedCityID) }
    private var phone: String {
        let local = phoneLocalNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        return local.isEmpty || local.hasPrefix("+") ? local : selectedCountryCode + local
    }

    private var identityStepView: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeading(trackText("Details", fallback: windowText("identityTitle")), symbol: trackSymbol)
            fieldGroup(windowText("contact")) {
                PPStudioTextField(title: windowText("name"), placeholder: windowText("nameHint"),
                                  text: $fullName, required: true, content: .name)
                Divider()
                phoneField
                Divider()
                PPStudioTextField(title: windowText("email"), placeholder: windowText("emailHint"),
                                  text: $email, content: .emailAddress, keyboard: .emailAddress)
            }
            fieldGroup(windowText("businessSection")) {
                PPStudioTextField(title: businessLabel,
                                  placeholder: trackText("NameHint", fallback: Language.get("ProApply_BusinessNameHint", alter: nil)),
                                  text: $businessName, required: selectedType == .service, content: .organizationName)
                if showsCompany {
                    Divider()
                    PPStudioTextField(title: windowText("company"), placeholder: windowText("companyHint"),
                                      text: $companyName, required: isFleet, content: .organizationName)
                    Divider()
                    PPStudioTextField(title: windowText("legalName"), placeholder: windowText("legalHint"),
                                      text: $legalName, required: isFleet)
                }
                Divider()
                PPStudioTextField(title: windowText("address"), placeholder: windowText("addressHint"),
                                  text: $address, required: isFleet, content: .fullStreetAddress)
            }
            fieldGroup(windowText("serviceArea")) { serviceArea }
            Text(windowText("requiredHint"))
                .font(PPBrandFont.medium(15, relativeTo: .footnote))
                .foregroundStyle(palette.secondary)
                .accessibilityHidden(true)
        }
    }

    private func fieldGroup<Fields: View>(_ title: String, @ViewBuilder fields: () -> Fields) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(PPBrandFont.bold(19, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 3)
            VStack(alignment: .leading, spacing: 0, content: fields)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .windowGroup(palette)
        }
    }

    private var phoneField: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        return VStack(alignment: .leading, spacing: 4) {
            PPPartnerFieldCaption(title: windowText("phone"), required: true)
            layout {
                Menu {
                    ForEach(PPCountryDialCatalog.defaults) { country in
                        Button("\(country.flag) \(country.localizedName) (\(country.code))") {
                            selectedCountryCode = country.code
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedCountryCode)
                            .font(PPBrandFont.bold(17, relativeTo: .body))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 44)
                    .foregroundStyle(palette.text)
                    .background(palette.canvas, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel(windowText("prefix"))
                .accessibilityValue(selectedCountryCode)
                TextField(windowText("phoneHint"), text: $phoneLocalNumber)
                    .font(PPBrandFont.medium(18, relativeTo: .body))
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .frame(minHeight: 44)
                    .accessibilityLabel(windowText("phone") + ", " + windowText("required"))
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.vertical, 10)
    }

    private var serviceArea: some View {
        VStack(alignment: .leading, spacing: 5) {
            PPPartnerFieldCaption(title: windowText("municipality"), required: true)
            Menu {
                ForEach(PPQatarCityCatalog.cities) { location in
                    Button(location.localizedName) {
                        guard selectedCityID != location.id else { return }
                        selectedCityID = location.id
                        selectedAreas.removeAll()
                    }
                }
            } label: {
                HStack {
                    Text(city?.localizedName ?? windowText("chooseCity"))
                        .font(PPBrandFont.bold(18, relativeTo: .body))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
                .foregroundStyle(palette.text)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(windowText("municipality") + ", " + windowText("required"))
            .accessibilityValue(city?.localizedName ?? windowText("chooseCity"))
            if !selectedAreas.isEmpty {
                Text(windowText("cityChange"))
                    .font(PPBrandFont.medium(15, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
            }
            if let city, !city.areas.isEmpty {
                areaList(city)
            }
        }
        .padding(.vertical, 12)
    }

    private func areaList(_ city: PPQatarCityItem) -> some View {
        let all = Set(city.areas)
        let checked = all.isSubset(of: selectedAreas)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 6))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading),
                            count: typeSize >= .xxLarge ? 1 : 2)
        return VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(windowText("areas") + " · \(selectedAreas.count)")
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    if checked { selectedAreas.subtract(all) } else { selectedAreas.formUnion(all) }
                } label: {
                    Text(windowText(checked ? "clearAll" : "selectAll"))
                        .font(PPBrandFont.bold(16, relativeTo: .body))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(PPProHomeControlStyle())
                .foregroundStyle(palette.accentText)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                ForEach(city.areas, id: \.self) { area in
                    let included = selectedAreas.contains(area)
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        if included { selectedAreas.remove(area) } else { selectedAreas.insert(area) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: included ? "checkmark.square.fill" : "square")
                                .font(.system(size: 20))
                                .foregroundStyle(included ? palette.accent : palette.secondary)
                                .accessibilityHidden(true)
                            Text(city.displayName(for: area))
                                .font(included ? PPBrandFont.bold(16, relativeTo: .body) : PPBrandFont.medium(16, relativeTo: .body))
                                .foregroundStyle(included ? palette.accentText : palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .accessibilityAddTraits(included ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Documents

    private var registrationTitle: String { windowText("registration") }
    private var licenseTitle: String { trackText("License", fallback: windowText("license")) }

    // A first application may omit either document. Corrections must not reuse or
    // silently discard a credential that the review team has returned.
    private func needsReplacement(_ key: String, url: String, formKey: String) -> Bool {
        guard let application = state?.application(for: selectedType),
              application.providerType == selectedType,
              let record = application.documents?[key] as? [String: Any] else { return false }
        let status = record["status"] as? String ?? ""
        var failed = ["changes_required", "expired", "rejected"].contains(status)
        if !failed, let expiry = record["expiryDate"] as? String {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let date = parser.date(from: expiry) ?? ISO8601DateFormatter().date(from: expiry)
            failed = date.map { $0 <= Date() } ?? true
        }
        guard failed else { return false }
        let previous = (record["fileUrl"] as? String) ?? (application.form[formKey] as? String)
        guard !url.isEmpty, url != previous else { return true }
        // A new download token for the same object is not a new credential.
        if let path = record["storagePath"] as? String, !path.isEmpty,
           let current = URLComponents(string: url)?.percentEncodedPath.removingPercentEncoding {
            return current.hasSuffix("/o/" + path)
        }
        return false
    }

    private var replaceCR: Bool {
        needsReplacement("commercial_registration", url: crDocURL, formKey: "commercialRegistrationDocumentURL")
    }
    private var replaceLicense: Bool {
        needsReplacement(selectedType == .pharmacy ? "pharmacy_license" : "license",
                         url: licenseDocURL, formKey: "licenseDocumentURL")
    }
    private var documentsReady: Bool { !replaceCR && !replaceLicense && retryImages.isEmpty }

    private var credentialsStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(trackText("Documents", fallback: windowText("documentsTitle")), symbol: "doc.text")
            Text(windowText("documentHint"))
                .font(PPBrandFont.medium(16, relativeTo: .body))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            documentCard(200, title: registrationTitle, numberTitle: windowText("registrationNumber"),
                         number: $commercialRegistrationNumber, url: crDocURL, image: crLocalImage,
                         replacing: replaceCR)
            documentCard(100, title: licenseTitle, numberTitle: windowText("licenseNumber"),
                         number: $licenseNumber, url: licenseDocURL, image: licenseLocalImage,
                         replacing: replaceLicense)
            VStack(alignment: .leading, spacing: 6) {
                PPPartnerFieldCaption(title: windowText("notes"), required: false)
                TextField(windowText("notesHint"), text: $notes, axis: .vertical)
                    .lineLimit(3...10)
                    .font(PPBrandFont.medium(17, relativeTo: .body))
                    .accessibilityLabel(windowText("notes") + ", " + windowText("optional"))
            }
            .padding(16)
            .windowGroup(palette)
        }
    }

    // Restored draft URLs must describe this account's credential in the active bucket.
    private func credentialURL(_ raw: String, tag: Int) -> URL? {
        guard !raw.isEmpty, sessionIsCurrent, let uid = state?.uid,
              let link = URLComponents(string: raw), link.scheme == "https",
              link.host == "firebasestorage.googleapis.com", link.user == nil, link.password == nil,
              link.port == nil, link.fragment == nil,
              let path = link.percentEncodedPath.removingPercentEncoding,
              let bucket = PPProSessionCoordinator.shared().activeStorage()?.reference().bucket else { return nil }
        let prefix = "/v0/b/\(bucket)/o/provider_applications/\(uid)/"
        guard path.hasPrefix(prefix) else { return nil }
        let file = path.dropFirst(prefix.count)
        guard !file.contains("/"), file.hasSuffix(".jpg"),
              file.hasPrefix(tag == 100 ? "license_" : "commercial_reg_") else { return nil }
        return link.url
    }

    private func documentCard(_ tag: Int, title: String, numberTitle: String, number: Binding<String>,
                              url: String, image: UIImage?, replacing: Bool) -> some View {
        PPStudioDocumentUploadCard(
            title: title, numberTitle: numberTitle, number: number, documentURL: url, localImage: image,
            previewURL: image == nil ? credentialURL(url, tag: tag) : nil,
            replacing: replacing, uploadError: retryErrors[tag],
            isUploading: (tag == 100 ? isUploadingLicense : isUploadingCR) ||
                (isPreparingDocument && documentRequest?.tag == tag),
            interactionsDisabled: locked, documentTag: tag,
            onScanTapped: { triggerDocumentScanner(forTag: tag) },
            onPickPhotoTapped: { triggerDocumentPhotoPicker(forTag: tag) },
            onRetry: {
                guard let pending = retryImages[tag], let request = makeDocumentRequest(tag: tag) else { return }
                uploadDocumentImage(pending, request: request)
            },
            onDiscard: {
                retryImages[tag] = nil
                retryErrors[tag] = nil
            },
            onDeleteTapped: {
                guard sessionIsCurrent, !locked else { return }
                retryImages[tag] = nil
                retryErrors[tag] = nil
                if tag == 100 {
                    licenseLocalImage = nil
                    licenseDocURL = ""
                } else {
                    crLocalImage = nil
                    crDocURL = ""
                }
                saveCurrentDraftLocally()
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityFocused($documentFocus, equals: tag)
        .id(tag)
    }

    // MARK: - Review and confirmation

    private var coverage: String {
        selectedAreas.sorted().map { city?.displayName(for: $0) ?? $0 }
            .joined(separator: Language.isRTL() ? "، " : ", ")
    }
    private var omittedFields: String {
        var labels: [String] = []
        if !hasText(email) { labels.append(windowText("email")) }
        if !hasText(businessName) { labels.append(businessLabel) }
        if showsCompany {
            if !hasText(companyName) { labels.append(windowText("company")) }
            if !hasText(legalName) { labels.append(windowText("legalName")) }
        }
        if !hasText(address) { labels.append(windowText("address")) }
        if selectedAreas.isEmpty { labels.append(windowText("areas")) }
        return labels.joined(separator: Language.isRTL() ? "، " : ", ")
    }

    private var reviewStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeading(trackText("Review", fallback: windowText("reviewTitle")), symbol: "checklist")
            if submissionUnconfirmed {
                Label(windowText("unknown"), systemImage: "exclamationmark.circle")
                    .font(PPBrandFont.medium(16, relativeTo: .body))
                    .foregroundStyle(palette.accentText)
            }
            VStack(alignment: .leading, spacing: 0) {
                reviewSection(.archetype) {
                    Label(activity, systemImage: PPProviderArchetypeCatalog.item(for: selectedType)?.windowSymbol ?? "building.2")
                        .font(PPBrandFont.bold(17, relativeTo: .body))
                }
                Divider()
                reviewSection(.plan) {
                    PPReviewRow(title: selectedPlan?.localizedName() ?? "",
                                value: selectedPlan?.localizedPriceLine() ?? "", accent: true)
                }
                Divider()
                reviewSection(.identity) { reviewDetails }
                Divider()
                reviewSection(.credentials) {
                    reviewDocument(registrationTitle, status: attachmentStatus(crDocURL),
                                   number: commercialRegistrationNumber, attached: !crDocURL.isEmpty,
                                   replacing: replaceCR, uploadFailed: retryImages[200] != nil)
                    reviewDocument(licenseTitle, status: attachmentStatus(licenseDocURL),
                                   number: licenseNumber, attached: !licenseDocURL.isEmpty,
                                   replacing: replaceLicense, uploadFailed: retryImages[100] != nil)
                    PPReviewRow(title: windowText("notes"), value: notes)
                }
            }
            .padding(.horizontal, 16)
            .windowGroup(palette)
        }
    }

    private var reviewDetails: some View {
        VStack(alignment: .leading, spacing: 5) {
            PPReviewRow(title: windowText("name"), value: fullName)
            PPReviewRow(title: windowText("phone"), value: phone, leftToRight: true)
            PPReviewRow(title: windowText("email"), value: email, leftToRight: true)
            PPReviewRow(title: businessLabel, value: businessName)
            PPReviewRow(title: windowText("company"), value: companyName)
            PPReviewRow(title: windowText("legalName"), value: legalName)
            PPReviewRow(title: windowText("address"), value: address)
            PPReviewRow(title: windowText("city"), value: city?.localizedName ?? selectedCityID)
            PPReviewRow(title: windowText("areas"), value: coverage)
            if !omittedFields.isEmpty {
                Text(String(format: windowText("omitted"), omittedFields))
                    .font(PPBrandFont.medium(15, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
            }
        }
    }

    private func attachmentStatus(_ url: String) -> String {
        windowText(url.isEmpty ? "missing" : "attached")
    }

    private func reviewDocument(_ title: String, status: String, number: String, attached: Bool,
                                replacing: Bool, uploadFailed: Bool) -> some View {
        let message = uploadFailed ? windowText("resolveUpload") : replacing ? windowText("replacement") : status
        let detail = hasText(number) ? message + " · \u{2066}" + number + "\u{2069}" : message
        return PPReviewRow(title: title, value: detail, verifiedUpload: attached && !replacing && !uploadFailed)
    }

    private func reviewSection<Content: View>(_ step: PPPartnerStudioStep,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(stepTitle(step))
                    .font(PPBrandFont.bold(19, relativeTo: .headline))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($reviewFocus, equals: step)
                Spacer(minLength: 0)
                if steps.contains(step), !submissionUnconfirmed {
                    Button {
                        edit(step)
                    } label: {
                        Text(Language.get("Edit", alter: nil))
                            .font(PPBrandFont.bold(16, relativeTo: .body))
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .foregroundStyle(palette.accentText)
                    .accessibilityLabel(Language.get("Edit", alter: nil) + " " + stepTitle(step))
                    .accessibilityIdentifier("pro.onboarding.edit.\(step.rawValue)")
                }
            }
            .frame(minHeight: 44)
            content()
        }
        .padding(.bottom, 12)
        .id(step)
    }

    private var missingAttachment: String {
        if !retryImages.isEmpty { return windowText("resolveUpload") }
        if replaceCR || replaceLicense { return windowText("replacement") }
        if crDocURL.isEmpty && licenseDocURL.isEmpty { return windowText("neither") }
        if crDocURL.isEmpty { return String(format: windowText("absent"), registrationTitle) }
        if licenseDocURL.isEmpty { return String(format: windowText("absent"), licenseTitle) }
        return windowText("both")
    }

    private var reviewNotice: some View {
        HStack(alignment: .center, spacing: 10) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: "info.circle")
                    .foregroundStyle(palette.accentText)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(missingAttachment)
                    .font(PPBrandFont.bold(16, relativeTo: .subheadline))
                Text(windowText("notice"))
                    .font(PPBrandFont.medium(15, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if crDocURL.isEmpty || licenseDocURL.isEmpty || !documentsReady {
                Button {
                    let tag = retryImages.keys.sorted().first ?? (replaceCR ? 200 : replaceLicense ? 100 : crDocURL.isEmpty ? 200 : 100)
                    edit(.credentials, document: tag)
                } label: {
                    Text(windowText(documentsReady ? "attach" : "replace"))
                        .font(PPBrandFont.bold(16, relativeTo: .body))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(PPProHomeControlStyle())
                .foregroundStyle(palette.accentText)
                .disabled(locked)
                .accessibilityIdentifier("pro.onboarding.attachMissing")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var submittedView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(palette.accentSoft)
                Circle().inset(by: 6).strokeBorder(palette.accent.opacity(0.45), lineWidth: 1)
                Circle().inset(by: 13).strokeBorder(palette.accent, style: StrokeStyle(lineWidth: 2, dash: [1, 3]))
                Image(systemName: "clock")
                    .font(.system(size: 45, weight: .medium))
                    .foregroundStyle(palette.accentText)
            }
            .frame(width: 124, height: 124)
            .accessibilityHidden(true)
            Text(windowText("pendingTitle"))
                .font(PPBrandFont.bold(32, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
            Text(windowText(receivedStatus == "resubmitted" ? "resent" : "sent"))
                .font(PPBrandFont.medium(18, relativeTo: .body))
                .foregroundStyle(palette.secondary)
            Text([activity, selectedPlan?.localizedName()].compactMap { $0 }.joined(separator: " · "))
                .font(PPBrandFont.bold(18, relativeTo: .body))
            Label(windowText("notice"), systemImage: "info.circle")
                .font(PPBrandFont.medium(16, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.vertical, useInlineActions ? 20 : 80)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("pro.onboarding.submitted")
    }

    // MARK: - Navigation and validation

    private var bottomActionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if currentStep == .review, !finished, !submissionUnconfirmed { reviewNotice }
            if let hint = validationHint {
                Label(hint, systemImage: "info.circle")
                    .font(PPBrandFont.medium(15, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                if !finished, !submissionUnconfirmed, currentStep != steps.first || editingReview {
                    Button(action: goBack) {
                        Image(systemName: "arrow.backward")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .frame(width: 54, height: 54)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 17))
                    }
                    .buttonStyle(PPProHomeControlStyle())
                    .accessibilityLabel(Language.get("PulseCommand_Back", alter: nil))
                    .disabled(locked)
                }
                Button(action: handlePrimaryAction) {
                    HStack(spacing: 10) {
                        if isSubmitting { ProgressView().tint(.white) }
                        Text(primaryButtonTitle)
                            .font(PPBrandFont.bold(18, relativeTo: .headline))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if !isSubmitting && !finished && !typeSize.isAccessibilitySize {
                            Image(systemName: primaryButtonSymbol)
                                .font(.system(size: 17, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(canContinue || isSubmitting ? Color.white : palette.secondary)
                    .background(canContinue || isSubmitting ? palette.accentStrong : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(PPProHomeControlStyle())
                .accessibilityIdentifier("pro.onboarding.continue")
                .disabled(!canContinue)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(palette.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider() }
    }

    private var correcting: Bool { state?.application(for: selectedType)?.isChangesRequested() == true }
    private var primaryButtonTitle: String {
        if finished { return Language.get("Done", alter: nil) }
        if isSubmitting { return windowText("sending") }
        if submissionUnconfirmed { return windowText("check") }
        if editingReview && (!opening || activityChoice == selectedType) { return windowText("return") }
        switch currentStep {
        case .archetype: return windowText("seePlans")
        case .plan: return windowText("addDetails")
        case .identity: return windowText("addDocuments")
        case .credentials: return windowText(documentsReady && crDocURL.isEmpty && licenseDocURL.isEmpty ? "without" : "toReview")
        case .review:
            if correcting { return windowText("resubmit") }
            return trackText("Submit", fallback: windowText("submit"))
        }
    }

    private var primaryButtonSymbol: String {
        if currentStep == .review && !submissionUnconfirmed { return "paperplane" }
        return "arrow.forward"
    }

    private var hasCurrentPlan: Bool {
        guard !isLoadingPlans, let plan = selectedPlan, plan.providerType == selectedType else { return false }
        return availablePlans.contains { $0 === plan }
    }

    private func hasText(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var missingDetail: String? {
        if !hasText(fullName) { return Language.get("ProviderFullNameRequired", alter: nil) }
        if !hasText(phoneLocalNumber) { return Language.get("ProviderPhoneRequired", alter: nil) }
        if !hasText(selectedCityID) { return Language.get("ProviderCityRequired", alter: nil) }
        if selectedType == .service && !hasText(businessName) {
            return Language.get("ProviderBusinessNameRequired", alter: nil)
        }
        if isFleet {
            if !hasText(companyName) { return Language.get("ProviderCompanyNameRequired", alter: nil) }
            if !hasText(legalName) { return Language.get("ProviderLegalNameRequired", alter: nil) }
            if !hasText(address) { return Language.get("ProviderAddressRequired", alter: nil) }
        }
        return nil
    }

    private var validationHint: String? {
        if finished || submissionUnconfirmed || locked { return nil }
        if currentStep == .identity || currentStep == .review { return missingDetail }
        if currentStep == .credentials, !documentsReady {
            return retryImages.isEmpty ? windowText("replacement") : windowText("resolveUpload")
        }
        return nil
    }

    private var isCurrentStepValid: Bool {
        switch currentStep {
        case .archetype: return eligibleTypes.contains(activityChoice)
        case .plan: return hasCurrentPlan
        case .identity: return missingDetail == nil
        case .credentials: return documentsReady
        case .review:
            return eligibleTypes.contains(selectedType) && hasCurrentPlan && missingDetail == nil && documentsReady
        }
    }
    private var canContinue: Bool { !locked && (finished || submissionUnconfirmed || isCurrentStepValid) }

    private func close() {
        guard !locked else { return }
        planRequestID = UUID()
        if !finished && selectedType != .unspecified { saveCurrentDraftLocally() }
        onDismiss()
    }

    private func edit(_ step: PPPartnerStudioStep, document: Int? = nil) {
        guard steps.contains(step), !locked, !finished, !submissionUnconfirmed else { return }
        editingReview = true
        editingDocument = document
        activityChoice = selectedType
        withAnimation(motion) { formStep = step }
    }

    private func returnToReview() {
        returnToSection = currentStep
        activityChoice = selectedType
        editingReview = false
        saveCurrentDraftLocally()
        withAnimation(motion) { go(to: .review) }
    }

    private func goBack() {
        guard !locked, !finished, !submissionUnconfirmed else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        if editingReview {
            returnToReview()
        } else if let previous = PPPartnerStudioStep(rawValue: currentStep.rawValue - 1) {
            withAnimation(motion) { go(to: previous) }
        }
    }

    private func handlePrimaryAction() {
        guard canContinue else { return }
        if finished || submissionUnconfirmed { close(); return }
        guard sessionIsCurrent else {
            errorMessage = Language.get("ProviderSubmitSessionFailed", alter: nil)
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if editingReview && (!opening || activityChoice == selectedType) {
            returnToReview()
        } else if opening {
            guard eligibleTypes.contains(activityChoice) else { return }
            if selectedType != .unspecified {
                planRequestID = UUID()
                saveCurrentDraftLocally()
            }
            onOpenType(activityChoice)
        } else if currentStep == .review {
            submitApplication()
        } else if let next = PPPartnerStudioStep(rawValue: currentStep.rawValue + 1) {
            saveCurrentDraftLocally()
            withAnimation(motion) { go(to: next) }
        }
    }

    // MARK: - Save Draft & Submit

    private func buildCurrentDraft() -> PPProviderApplicationDraft {
        let draft = PPProviderApplicationDraft()
        draft.providerType = selectedType
        draft.selectedPlanId = selectedPlan?.planID ?? restoredPlanID
        draft.fullName = fullName.trimmingCharacters(in: .whitespaces)

        draft.phone = phone
        draft.email = email.trimmingCharacters(in: .whitespaces)
        draft.businessName = businessName.trimmingCharacters(in: .whitespaces)
        draft.companyName = companyName.trimmingCharacters(in: .whitespaces)
        draft.legalName = legalName.trimmingCharacters(in: .whitespaces)
        draft.address = address.trimmingCharacters(in: .whitespaces)
        draft.city = selectedCityID
        draft.coverageAreas = selectedAreas.sorted()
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
        guard !locked, !finished, !submissionUnconfirmed, sessionIsCurrent,
              eligibleTypes.contains(selectedType), !isLoadingPlans, documentsReady else { return }
        guard hasCurrentPlan, let plan = selectedPlan else {
            errorMessage = Language.get("ProviderPlanRequired", alter: nil)
            return
        }
        let draft = buildCurrentDraft()
        let manager = PPProviderApplicationManager.shared()
        if let error = manager.validate(draft, selectedPlan: plan) {
            errorMessage = error.localizedDescription
            return
        }
        if state?.blockingApplication(for: selectedType, planID: plan.planID) != nil {
            errorMessage = Language.get("ProviderSubmitDuplicate", alter: nil)
            return
        }

        let expectedPlan = plan.planID
        let expectedType = PPProviderTypeIdentifier(selectedType)
        isSubmitting = true
        errorMessage = nil
        manager.save(draft, for: selectedType)
        manager.submitDraft(draft, selectedPlan: plan) { response, error in
            // Cross the main-queue boundary with the receipt values, never the raw response.
            let status = response?["status"] as? String
            let applicationID = response?["applicationId"] as? String ?? ""
            let matches = response?["ok"] as? Bool == true && !applicationID.isEmpty &&
                response?["planId"] as? String == expectedPlan &&
                response?["providerType"] as? String == expectedType
            let message = error?.localizedDescription
            DispatchQueue.main.async {
                guard self.isSubmitting else { return }
                self.isSubmitting = false
                guard self.sessionIsCurrent else { self.onDismiss(); return }
                if let message {
                    self.errorMessage = message
                    self.offerStatusCheck = true
                    return
                }
                guard matches, let status, ["pending", "resubmitted"].contains(status) else {
                    self.submissionUnconfirmed = true
                    return
                }
                self.receivedStatus = status
                PPProviderApplicationManager.shared().clearDraft(for: self.selectedType)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.onSubmitted()
            }
        }
    }

    // MARK: - Document capture and account-scoped upload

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
            documentRequest = nil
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
                        documentRequest = nil
                        cameraFallbackTag = tag
                    }
                }
            }
        default:
            documentRequest = nil
            cameraFallbackTag = tag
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
        retryImages[request.tag] = image
        retryErrors[request.tag] = nil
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
            retryErrors[request.tag] = Language.get(errorKey, alter: nil)
        } else {
            retryImages[request.tag] = nil
            retryErrors[request.tag] = nil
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

private struct PPPartnerFieldCaption: View {
    let title: String
    let required: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = PPProPalette.resolve(scheme)
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title).font(PPBrandFont.medium(16, relativeTo: .subheadline))
            if required {
                Text(verbatim: "*").foregroundStyle(palette.accentText)
            } else {
                Text(windowText("optional")).font(PPBrandFont.regular(14, relativeTo: .footnote))
            }
        }
        .foregroundStyle(palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }
}

private struct PPStudioTextField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var required = false
    var content: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var identifier = false
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let literal = keyboard == .emailAddress || identifier
        VStack(alignment: .leading, spacing: 0) {
            PPPartnerFieldCaption(title: title, required: required)
            TextField(placeholder, text: $text, axis: literal ? .horizontal : .vertical)
                .font(PPBrandFont.medium(18, relativeTo: .body))
                .textContentType(content)
                .keyboardType(keyboard)
                .textInputAutocapitalization(literal ? .never : .words)
                .autocorrectionDisabled(literal)
                .environment(\.layoutDirection, literal && !text.isEmpty ? .leftToRight : direction)
                .frame(minHeight: 44)
                .accessibilityLabel(title + ", " + windowText(required ? "required" : "optional"))
        }
        .padding(.vertical, 10)
    }
}

private struct PPStudioDocumentUploadCard: View {
    let title: String
    let numberTitle: String
    @Binding var number: String
    let documentURL: String
    let localImage: UIImage?
    let previewURL: URL?
    let replacing: Bool
    let uploadError: String?
    let isUploading: Bool
    let interactionsDisabled: Bool
    let documentTag: Int
    let onScanTapped: () -> Void
    let onPickPhotoTapped: () -> Void
    let onRetry: () -> Void
    let onDiscard: () -> Void
    let onDeleteTapped: () -> Void
    @State private var showingPreview = false
    @State private var choosingReplacement = false
    @State private var confirmingRemoval = false
    @State private var previewID = UUID()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var palette: PPProPalette { .resolve(scheme) }
    private var attached: Bool { !documentURL.isEmpty }
    private var actionsLayout: AnyLayout {
        typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    thumbnail
                        .frame(width: 46, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(PPBrandFont.bold(19, relativeTo: .headline))
                        .accessibilityAddTraits(.isHeader)
                    if replacing {
                        Label(windowText("replacement"), systemImage: "exclamationmark.circle")
                            .foregroundStyle(palette.accentText)
                    } else if attached {
                        Label(windowText("attached"), systemImage: "checkmark.circle")
                            .foregroundStyle(palette.windowSuccess)
                    } else {
                        Text(windowText("missing")).foregroundStyle(palette.secondary)
                    }
                }
                .font(PPBrandFont.medium(15, relativeTo: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 14)
            Divider()
            PPStudioTextField(title: numberTitle, placeholder: windowText("numberHint"), text: $number, identifier: true)
            if isUploading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(windowText("uploading")).font(PPBrandFont.medium(16, relativeTo: .body))
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityElement(children: .combine)
            } else {
                if let uploadError { retryControls(uploadError) }
                if attached { attachedActions } else { addActions }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .windowGroup(palette)
        .sheet(isPresented: $showingPreview) { preview }
    }

    @ViewBuilder private var thumbnail: some View {
        if let localImage {
            Image(uiImage: localImage).resizable().scaledToFill()
        } else if attached, let url = previewURL {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { fileIcon }
        } else {
            fileIcon
        }
    }

    private var fileIcon: some View {
        Image(systemName: documentTag == 100 ? "checkmark.rectangle" : "doc.text")
            .font(.system(size: 23))
            .foregroundStyle(palette.accentText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.accentSoft)
    }

    private func retryControls(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(PPBrandFont.medium(16, relativeTo: .body))
                .foregroundStyle(palette.accentText)
            actionsLayout {
                Button(action: onRetry) {
                    actionLabel(Language.get("TryAgain", alter: nil), icon: "arrow.clockwise", prominent: true)
                }
                Button(action: onDiscard) {
                    actionLabel(Language.get("Cancel", alter: nil), icon: "xmark")
                }
            }
            .buttonStyle(PPProHomeControlStyle())
            .disabled(interactionsDisabled)
        }
        .padding(.bottom, 12)
    }

    private var addActions: some View {
        actionsLayout {
            Button(action: onScanTapped) {
                actionLabel(windowText("scan"), icon: "doc.viewfinder", prominent: true)
            }
            .accessibilityLabel(Language.get("ProDocumentScanAction", alter: nil) + ", " + title)
            .accessibilityIdentifier("pro.credentials.scan.\(documentTag)")
            Button(action: onPickPhotoTapped) {
                actionLabel(windowText("photo"), icon: "photo.badge.plus")
            }
            .accessibilityLabel(windowText("photo") + ", " + title)
            .accessibilityIdentifier("pro.credentials.photo.\(documentTag)")
        }
        .buttonStyle(PPProHomeControlStyle())
        .disabled(interactionsDisabled)
    }

    private var attachedActions: some View {
        actionsLayout {
            Button { showingPreview = true } label: {
                actionLabel(windowText("preview"), icon: "arrow.up.left.and.arrow.down.right")
            }
            .accessibilityLabel(windowText("preview") + ", " + title)
            .accessibilityIdentifier("pro.credentials.preview.\(documentTag)")
            Button { choosingReplacement = true } label: {
                actionLabel(windowText("replace"), icon: "arrow.triangle.2.circlepath", prominent: replacing)
            }
            .accessibilityLabel(windowText("replace") + ", " + title)
            .accessibilityIdentifier("pro.credentials.replace.\(documentTag)")
            .confirmationDialog(title, isPresented: $choosingReplacement, titleVisibility: .visible) {
                Button(Language.get("ProDocumentScanAction", alter: nil), action: onScanTapped)
                Button(windowText("photo"), action: onPickPhotoTapped)
                Button(Language.get("Cancel", alter: nil), role: .cancel) {}
            }
            Button(role: .destructive) { confirmingRemoval = true } label: {
                actionLabel(windowText("remove"), icon: "trash", destructive: true)
            }
            .accessibilityLabel(windowText("remove") + ", " + title)
            .accessibilityIdentifier("pro.credentials.delete.\(documentTag)")
            .confirmationDialog(String(format: windowText("confirmRemoval"), title),
                                isPresented: $confirmingRemoval, titleVisibility: .visible) {
                Button(windowText("remove"), role: .destructive, action: onDeleteTapped)
                Button(Language.get("Cancel", alter: nil), role: .cancel) {}
            }
        }
        .buttonStyle(PPProHomeControlStyle())
        .disabled(interactionsDisabled)
    }

    private func actionLabel(_ text: String, icon: String, prominent: Bool = false,
                             destructive: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).accessibilityHidden(true)
            Text(text).font(PPBrandFont.bold(16, relativeTo: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 46)
        .foregroundStyle(destructive ? (palette.isDark ? Color(hex: "#FF9F9D") : Color(hex: "#AA2133"))
                         : prominent ? palette.accentText : palette.text)
        .background(prominent ? palette.accentSoft : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13))
    }

    private var preview: some View {
        NavigationStack {
            Group {
                if let localImage {
                    Image(uiImage: localImage).resizable().scaledToFit()
                } else if let url = previewURL {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFit()
                        case .empty: ProgressView()
                        default: unavailablePreview
                        }
                    }
                    .id(previewID)
                } else {
                    unavailablePreview
                }
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Language.get("Done", alter: nil)) { showingPreview = false }
                }
            }
        }
        .privacySensitive()
    }

    private var unavailablePreview: some View {
        VStack(spacing: 12) {
            Label(windowText("previewError"), systemImage: "doc")
            if previewURL != nil {
                Button(Language.get("TryAgain", alter: nil)) { previewID = UUID() }
            }
        }
        .font(PPBrandFont.medium(17, relativeTo: .body))
    }
}

private struct PPReviewRow: View {
    let title: String
    let value: String
    var accent = false
    var leftToRight = false
    var verifiedUpload = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let palette = PPProPalette.resolve(scheme)
            let stack = typeSize >= .xxLarge || value.count > 32
            let layout = stack ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                               : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                Text(title)
                    .font(PPBrandFont.medium(16, relativeTo: .body))
                    .foregroundStyle(accent ? palette.text : palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !stack { Spacer(minLength: 0) }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if verifiedUpload {
                        Image(systemName: "checkmark.circle").font(.system(size: 14)).accessibilityHidden(true)
                    }
                    Text(verbatim: value)
                        .font(PPBrandFont.bold(accent ? 19 : 17, relativeTo: .body))
                        .multilineTextAlignment(stack ? .leading : .trailing)
                        .environment(\.layoutDirection, leftToRight ? .leftToRight : direction)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(verifiedUpload ? palette.windowSuccess : accent ? palette.accentText : palette.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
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
