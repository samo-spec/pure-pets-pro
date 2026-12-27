import SwiftUI
import UIKit
import Combine

// ============================================================================
// Pure Pets Pro — Identity Gate + Pulse Command Center
// Repo-targeted replacement for the existing PPProLoginSurfaceController.swift.
//
// Backend rule:
// - This file does NOT authenticate against Firebase.
// - AdminLoginViewController remains the owner of phone OTP, Apple, Google,
//   provider-access gating, App Check handling, and root routing.
// - AdminDashboardViewController remains the owner of permissions, listeners,
//   Firebase/Firestore state, routing, subscription state, and business logic.
//
// This Swift file is presentation + an Objective-C-compatible dashboard bridge.
// Minimum UI API level used here: iOS 15.
// ============================================================================

// MARK: - Shared Pure Pets Pro design primitives

enum PPProType {
    static func regular(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Beiruti-Regular", size: size, relativeTo: style)
    }

    static func medium(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Beiruti-Medium", size: size, relativeTo: style)
    }

    static func bold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Beiruti-Bold", size: size, relativeTo: style)
    }
}

struct PPProPalette {
    let canvas: Color
    let surface: Color
    let surfaceElevated: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let accentText: Color
    let accentStrong: Color
    let accentSoft: Color
    let hairline: Color
    let shadow: Color
    let isDark: Bool

    static func resolve(_ scheme: ColorScheme) -> PPProPalette {
        let dark = scheme == .dark
        let accentUIColor = UIColor.ppPrimary
        let accentTextUIColor = UIColor.ppAccentText
        let strongUIColor = UIColor.ppPressedAction
        let foregroundUIColor = UIColor.ppSurface
        let backgroundUIColor = UIColor.ppBackground
        let elevatedUIColor = UIColor.ppElevatedSurface
        let textUIColor = UIColor.ppTextPrimary
        let secondaryUIColor = UIColor.ppTextSecondary
        let borderUIColor = UIColor.ppSurfaceBorder
        let shadowUIColor = UIColor.ppShadow

        return PPProPalette(
            canvas: Color(uiColor: backgroundUIColor),
            surface: Color(uiColor: foregroundUIColor),
            surfaceElevated: Color(uiColor: elevatedUIColor),
            text: Color(uiColor: textUIColor),
            secondary: Color(uiColor: secondaryUIColor),
            accent: Color(uiColor: accentUIColor),
            accentText: Color(uiColor: accentTextUIColor),
            accentStrong: Color(uiColor: strongUIColor),
            accentSoft: Color(uiColor: accentUIColor.withAlphaComponent(dark ? 0.15 : 0.09)),
            hairline: Color(uiColor: borderUIColor).opacity(dark ? 0.72 : 0.58),
            shadow: Color(uiColor: shadowUIColor).opacity(dark ? 0.26 : 0.07),
            isDark: dark
        )
    }
}

private struct PPProPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private extension View {
    func ppProMaterialSurface(
        radius: CGFloat,
        palette: PPProPalette,
        interactive: Bool = false
    ) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(palette.hairline, lineWidth: 0.8)
            }
            .shadow(color: interactive ? palette.shadow : .clear, radius: interactive ? 18 : 0, x: 0, y: interactive ? 9 : 0)
    }
}

// ============================================================================
// MARK: - LOGIN — repository-compatible public contract
// ============================================================================

private struct ProCountry: Identifiable, Equatable {
    let id: String
    let name: String
    let localizedName: String
    let phoneCode: String
    let flag: String

    // Offline phone dial-code catalog, based on the platform location seed and
    // existing Android Pro dialing options. It is intentionally independent of
    // authenticated Firestore, which cannot be accessed before phone sign-in.
    // This catalog is not a service-country authorization policy.
    static let all: [ProCountry] = [
        entry("AE", "United Arab Emirates", "الإمارات العربية المتحدة", "+971"),
        entry("BH", "Bahrain", "البحرين", "+973"),
        entry("CA", "Canada", "كندا", "+1"),
        entry("DE", "Germany", "ألمانيا", "+49"),
        entry("DZ", "Algeria", "الجزائر", "+213"),
        entry("EG", "Egypt", "مصر", "+20"),
        entry("ES", "Spain", "إسبانيا", "+34"),
        entry("FR", "France", "فرنسا", "+33"),
        entry("GB", "United Kingdom", "المملكة المتحدة", "+44"),
        entry("IN", "India", "الهند", "+91"),
        entry("IQ", "Iraq", "العراق", "+964"),
        entry("IT", "Italy", "إيطاليا", "+39"),
        entry("JO", "Jordan", "الأردن", "+962"),
        entry("KW", "Kuwait", "الكويت", "+965"),
        entry("LB", "Lebanon", "لبنان", "+961"),
        entry("LY", "Libya", "ليبيا", "+218"),
        entry("MA", "Morocco", "المغرب", "+212"),
        entry("OM", "Oman", "عُمان", "+968"),
        entry("PH", "Philippines", "الفلبين", "+63"),
        entry("PK", "Pakistan", "باكستان", "+92"),
        entry("QA", "Qatar", "قطر", "+974"),
        entry("SA", "Saudi Arabia", "المملكة العربية السعودية", "+966"),
        entry("SD", "Sudan", "السودان", "+249"),
        entry("SY", "Syria", "سوريا", "+963"),
        entry("TN", "Tunisia", "تونس", "+216"),
        entry("TR", "Turkey", "تركيا", "+90"),
        entry("US", "United States", "الولايات المتحدة", "+1"),
        entry("YE", "Yemen", "اليمن", "+967"),
    ]

    private static func entry(_ iso: String, _ english: String, _ arabic: String, _ code: String) -> ProCountry {
        let flag = iso.unicodeScalars.compactMap { UnicodeScalar($0.value + 127397) }.map(String.init).joined()
        return ProCountry(id: iso, name: english, localizedName: arabic, phoneCode: code, flag: flag)
    }

    static func sorted(for isRTL: Bool) -> [ProCountry] {
        all.sorted {
            (isRTL ? $0.localizedName : $0.name)
                .localizedCaseInsensitiveCompare(isRTL ? $1.localizedName : $1.name) == .orderedAscending
        }
    }
}

private struct PPCountryPickerView: View {
    @Environment(\.presentationMode) private var presentationMode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.sizeCategory) private var sizeCategory

    let isRTL: Bool
    let selectedCode: String
    let onSelect: (ProCountry) -> Void

    @State private var searchText = ""

    private var palette: PPProPalette { .resolve(colorScheme) }

    private var filtered: [ProCountry] {
        let countries = ProCountry.sorted(for: isRTL)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return countries }
        return countries.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.localizedName.localizedCaseInsensitiveContains(query) ||
            $0.phoneCode.localizedCaseInsensitiveContains(query) ||
            $0.id.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.secondary)
                    TextField(localized("PPBottomSearch_Accessibility"), text: $searchText)
                        .accessibilityIdentifier("pro.login.country.search")
                        .font(PPProType.medium(16))
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                .padding(.horizontal, 15)
                .frame(minHeight: 48)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        if filtered.isEmpty {
                            VStack(spacing: 10) {
                                Text(localized("ProviderCountriesNoMatches"))
                                    .font(PPProType.regular(15))
                                    .foregroundStyle(palette.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            ForEach(filtered) { country in
                                Button {
                                    onSelect(country)
                                    presentationMode.wrappedValue.dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(country.flag)
                                            .font(.system(size: 25))
                                            .frame(width: 34)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(isRTL ? country.localizedName : country.name)
                                                .font(PPProType.medium(16))
                                                .foregroundStyle(palette.text)
                                                .lineLimit(sizeCategory.isAccessibilityCategory ? nil : 2)
                                            Text(country.phoneCode)
                                                .font(PPProType.regular(13))
                                                .foregroundStyle(palette.secondary)
                                        }

                                        Spacer(minLength: 8)

                                        if country.phoneCode == selectedCode {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(palette.accent)
                                        }
                                    }
                                    .padding(.horizontal, 17)
                                    .frame(minHeight: 58)
                                    .background(
                                        country.phoneCode == selectedCode
                                        ? palette.accentSoft
                                        : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("pro.login.country.option."+country.id)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 20)
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationBarTitle(localized("ProviderCountryPickerTitle"), displayMode: .inline)
            .navigationBarItems(
                trailing: Button(localized("Cancel")) {
                    presentationMode.wrappedValue.dismiss()
                }
                .font(PPProType.medium(15))
                .accessibilityIdentifier("pro.login.country.cancel")
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)

    }

    private func localized(_ key: String) -> String {
        Language.get(key, alter: nil)
    }
}

private struct PPPhoneNumberTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let isEnabled: Bool
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused, onChange: onChange)
    }

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField(frame: .zero)
        textField.delegate = context.coordinator
        textField.keyboardType = .phonePad
        textField.textContentType = .telephoneNumber
        textField.accessibilityIdentifier = "pro.login.phone"
        let baseFont = UIFont(name: "Beiruti-Medium", size: 17) ?? .systemFont(ofSize: 17, weight: .medium)
        textField.font = Styling.scaledFont(for: baseFont, textStyle: .body) ?? baseFont
        textField.textAlignment = .left
        textField.semanticContentAttribute = .forceLeftToRight
        textField.adjustsFontForContentSizeCategory = true
        textField.borderStyle = .none
        textField.backgroundColor = .clear
        textField.clearButtonMode = .never
        textField.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        return textField
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.isFocused = $isFocused
        context.coordinator.onChange = onChange
        if uiView.text != text { uiView.text = text }
        uiView.isEnabled = isEnabled
        uiView.accessibilityLabel = placeholder
        uiView.textColor = UIColor.ppTextPrimary
        uiView.tintColor = UIColor.ppPrimary
        let baseFont = UIFont(name: "Beiruti-Medium", size: 17) ?? .systemFont(ofSize: 17, weight: .medium)
        let scaledFont = Styling.scaledFont(for: baseFont, textStyle: .body) ?? baseFont
        uiView.font = scaledFont
        uiView.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: UIColor.ppTextSecondary,
                .font: scaledFont
            ]
        )
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var onChange: (String) -> Void

        init(text: Binding<String>, isFocused: Binding<Bool>, onChange: @escaping (String) -> Void) {
            self.text = text
            self.isFocused = isFocused
            self.onChange = onChange
        }

        @objc func textDidChange(_ sender: UITextField) {
            let value = Self.normalizeArabicDigits(sender.text ?? "")
            if text.wrappedValue != value { text.wrappedValue = value }
            onChange(value)
            if sender.text != value { sender.text = value }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            isFocused.wrappedValue = true
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            isFocused.wrappedValue = false
        }

        private static func normalizeArabicDigits(_ input: String) -> String {
            let map: [Character: Character] = [
                "٠":"0", "١":"1", "٢":"2", "٣":"3", "٤":"4",
                "٥":"5", "٦":"6", "٧":"7", "٨":"8", "٩":"9",
                "۰":"0", "۱":"1", "۲":"2", "۳":"3", "۴":"4",
                "۵":"5", "۶":"6", "۷":"7", "۸":"8", "۹":"9"
            ]
            return String(input.map { map[$0] ?? $0 })
        }
    }
}

@objc public protocol PPProLoginSurfaceControllerDelegate: AnyObject {
    func proLoginSurface(_ controller: PPProLoginSurfaceController, didChangePhoneText text: String)
    func proLoginSurface(_ controller: PPProLoginSurfaceController, didChangeCountryCode code: String)
    func proLoginSurfaceDidRequestCountryCode(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapPhoneContinue(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapApple(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapGoogle(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapSupport(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapLanguage(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapProviderApplication(_ controller: PPProLoginSurfaceController)
    @objc optional func proLoginSurfaceDidCancelProviderApplication(_ controller: PPProLoginSurfaceController)
    func proLoginSurfaceDidTapRecoveryRetry(_ controller: PPProLoginSurfaceController)
    func proLoginSurface(_ controller: PPProLoginSurfaceController, didRequestRemoveRememberedAccount uid: String)
    @objc optional func proLoginSurface(_ controller: PPProLoginSurfaceController, didRequestQuickSwitchToUID uid: String)
    @objc optional func proLoginSurfaceDidTapCancelAddAccount(_ controller: PPProLoginSurfaceController)
    @objc optional func proLoginSurfaceDidTapSignOutAll(_ controller: PPProLoginSurfaceController)
}

@MainActor
private final class PPProLoginSurfaceModel: ObservableObject {
    var presentationTestMode = false
    @Published var rememberedAccounts: [[String: String]] = []
    @Published var selectedRememberedAccountUID: String?
    @Published var isAddAccountFlow = false
    @Published var requiresTransitionRecovery = false
    @Published var recoveryStillRunning = false
    @Published var phoneText = ""
    @Published var countryCode = "+974"
    @Published var isBusy = false
    @Published var isRemovingRememberedAccount = false
    @Published var isPhoneContinueEnabled = false
    @Published var showsAppleButton = true
    @Published var isRTL = Language.isRTL()
    @Published var refreshToken = UUID()
    @Published var loginFormFocusToken = 0
    @Published var providerApplicationIntent = false
}

@MainActor
@objcMembers
public final class PPProLoginSurfaceController: UIViewController {
    public weak var delegate: PPProLoginSurfaceControllerDelegate?

    public var presentationTestMode = false
    public var providerApplicationIntent: Bool {
        get { model.providerApplicationIntent }
        set { model.providerApplicationIntent = newValue }
    }


    public var rememberedAccounts: [[String: String]] = [] {
        didSet {
            model.rememberedAccounts = rememberedAccounts.filter {
                !($0["uid"] ?? "").isEmpty && !($0["label"] ?? "").isEmpty
            }
            if let selected = model.selectedRememberedAccountUID,
               !model.rememberedAccounts.contains(where: { $0["uid"] == selected }) {
                model.selectedRememberedAccountUID = nil
            }
        }
    }

    public var selectedRememberedAccountUID: String? {
        get { model.selectedRememberedAccountUID }
        set { model.selectedRememberedAccountUID = newValue }
    }

    public var isAddAccountFlow: Bool = false {
        didSet {
            if model.isAddAccountFlow != isAddAccountFlow {
                model.isAddAccountFlow = isAddAccountFlow
            }
        }
    }

    public var requiresTransitionRecovery: Bool = false {
        didSet {
            if model.requiresTransitionRecovery != requiresTransitionRecovery {
                model.requiresTransitionRecovery = requiresTransitionRecovery
            }
        }
    }

    public var recoveryStillRunning: Bool = false {
        didSet { model.recoveryStillRunning = recoveryStillRunning }
    }

    public var phoneText: String = "" {
        didSet {
            if model.phoneText != phoneText { model.phoneText = phoneText }
        }
    }

    public var countryCode: String = "+974" {
        didSet {
            if model.countryCode != countryCode { model.countryCode = countryCode }
        }
    }

    public var isBusy: Bool = false {
        didSet {
            if model.isBusy != isBusy { model.isBusy = isBusy }
        }
    }

    public var isRemovingRememberedAccount: Bool = false {
        didSet { model.isRemovingRememberedAccount = isRemovingRememberedAccount }
    }

    public var isPhoneContinueEnabled: Bool = false {
        didSet {
            if model.isPhoneContinueEnabled != isPhoneContinueEnabled {
                model.isPhoneContinueEnabled = isPhoneContinueEnabled
            }
        }
    }

    public var showsAppleButton: Bool = true {
        didSet {
            if model.showsAppleButton != showsAppleButton { model.showsAppleButton = showsAppleButton }
        }
    }

    private let model = PPProLoginSurfaceModel()
    private var host: UIHostingController<PPProIdentityGateView>?

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        model.presentationTestMode = presentationTestMode

        model.phoneText = phoneText
        model.countryCode = countryCode
        model.isBusy = isBusy
        model.isAddAccountFlow = isAddAccountFlow
        model.requiresTransitionRecovery = requiresTransitionRecovery
        model.recoveryStillRunning = recoveryStillRunning
        model.isPhoneContinueEnabled = isPhoneContinueEnabled
        model.showsAppleButton = showsAppleButton
        model.isRTL = Language.isRTL()

        let root = PPProIdentityGateView(
            model: model,
            onPhoneChange: { [weak self] text in
                guard let self else { return }
                if self.phoneText != text { self.phoneText = text }
                self.delegate?.proLoginSurface(self, didChangePhoneText: text)
            },
            onCountryChanged: { [weak self] code in
                guard let self else { return }
                // Keep the child-controller public property in sync. The Objective-C
                // host reads controller.countryCode immediately before phone auth.
                self.countryCode = code
                self.delegate?.proLoginSurface(self, didChangeCountryCode: code)
            },
            onPhoneContinue: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapPhoneContinue(self)
            },
            onApple: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapApple(self)
            },
            onGoogle: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapGoogle(self)
            },
            onSupport: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapSupport(self)
            },
            onLanguage: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapLanguage(self)
            },
            onProviderApplication: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapProviderApplication(self)
            },
            onCancelProviderApplication: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidCancelProviderApplication?(self)
            },
            onRecoveryRetry: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapRecoveryRetry(self)
            },
            onRemoveRememberedAccount: { [weak self] uid in
                guard let self else { return }
                self.delegate?.proLoginSurface(self, didRequestRemoveRememberedAccount: uid)
            },
            onReauthenticateAccount: { [weak self] uid in
                self?.continueRememberedAccount(uid: uid)
            },
            onQuickSwitchAccount: { [weak self] uid in
                guard let self else { return }
                self.delegate?.proLoginSurface?(self, didRequestQuickSwitchToUID: uid)
            },
            onCancelAddAccount: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapCancelAddAccount?(self)
            },
            onSignOutAll: { [weak self] in
                guard let self else { return }
                self.delegate?.proLoginSurfaceDidTapSignOutAll?(self)
            }
        )

        let host = UIHostingController(rootView: root)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.host = host
    }

    public func refreshLocalizationContext() {
        view.semanticContentAttribute = Language.isRTL() ? .forceRightToLeft : .forceLeftToRight
        model.isRTL = Language.isRTL()
        model.refreshToken = UUID()
    }

    public func focusLoginFormCard() {
        model.loginFormFocusToken &+= 1
    }

    // One action for a remembered identity, including fast-switch fallback.
    // Bind the UID before calling the existing authentication owner; the owner
    // still verifies credentials, the expected UID and Pro eligibility.
    @objc(continueRememberedAccountWithUID:)
    public func continueRememberedAccount(uid: String) {
        guard !model.isBusy, !model.requiresTransitionRecovery,
              let account = model.rememberedAccounts.first(where: { $0["uid"] == uid }) else { return }
        model.selectedRememberedAccountUID = uid
        switch account["method"] ?? "" {
        case "google.com":
            guard !model.presentationTestMode else { return }
            delegate?.proLoginSurfaceDidTapGoogle(self)
        case "apple.com":
            guard !model.presentationTestMode else { return }
            delegate?.proLoginSurfaceDidTapApple(self)
        case "phone":
            // Stored labels are masked, never reconstruct or auto-submit a phone number.
            focusLoginFormCard()
        default:
            focusLoginFormCard()
        }
    }
}

private struct PPProIdentityGateView: View {
    @ObservedObject var model: PPProLoginSurfaceModel
    let onPhoneChange: (String) -> Void
    let onCountryChanged: (String) -> Void
    let onPhoneContinue: () -> Void
    let onApple: () -> Void
    let onGoogle: () -> Void
    let onSupport: () -> Void
    let onLanguage: () -> Void
    let onProviderApplication: () -> Void
    let onCancelProviderApplication: () -> Void
    let onRecoveryRetry: () -> Void
    let onRemoveRememberedAccount: (String) -> Void
    let onReauthenticateAccount: (String) -> Void
    let onQuickSwitchAccount: (String) -> Void
    let onCancelAddAccount: () -> Void
    let onSignOutAll: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sizeCategory) private var sizeCategory
    @State private var phoneFocused = false
    @State private var showCountryPicker = false
    @State private var showProviderIntroduction = false
    @State private var continueAfterProviderIntroduction = false
    @State private var handledFocusToken = 0
    @AccessibilityFocusState private var authenticationFocused: Bool

    private var palette: PPProPalette { .resolve(colorScheme) }
    private var isRTL: Bool { model.isRTL }
    private var interactionsDisabled: Bool { model.isBusy || model.requiresTransitionRecovery }

    var body: some View {
        let _ = model.refreshToken
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    utilityBar
                    brandStage
                    if model.isAddAccountFlow {
                        addAccountBanner
                    }
                    if model.requiresTransitionRecovery {
                        transitionRecoveryBanner
                    }
                    if !model.rememberedAccounts.isEmpty {
                        rememberedAccountSection
                    }
                    authenticationPanel.id("authentication-panel")
                    providerAccess
                    securityNote
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(sovereignEntryCanvas)
            .onReceive(model.$loginFormFocusToken) { token in
                guard token != 0, token != handledFocusToken else { return }
                handledFocusToken = token
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                    proxy.scrollTo("authentication-panel", anchor: .top)
                }
                authenticationFocused = true
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .sheet(isPresented: $showProviderIntroduction, onDismiss: {
            let shouldContinue = continueAfterProviderIntroduction
            continueAfterProviderIntroduction = false
            if shouldContinue && !interactionsDisabled { onProviderApplication() }
        }) {
            providerIntroduction
                .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var utilityBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Spacer(minLength: 4)
            utility(localized("ProLoginSupportChip"), symbol: "questionmark.circle", id: "pro.login.support", action: onSupport)
            utility(Language.languageVal() == 0 ? "AR" : "EN", symbol: "globe", id: "pro.login.language", action: onLanguage)
        }
    }

    // SOV11 — identity atelier: one real brand seal across entry states.
    private var sovereignEntryCanvas: some View {
        ZStack {
            palette.canvas
            RadialGradient(colors: [palette.accent.opacity(palette.isDark ? 0.15 : 0.12), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 380)
            RadialGradient(colors: [palette.accent.opacity(0.06), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 280)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var sovereignIdentitySeal: some View {
        ZStack {
            Circle().strokeBorder(palette.accent.opacity(0.16), lineWidth: 1)
            Circle().trim(from: 0.08, to: 0.36)
                .stroke(palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(palette.surface)
                .padding(10)
            Image("AD_LOGO").resizable().scaledToFit()
                .frame(width: 56, height: 56)
        }
        .frame(width: 94, height: 94)
        .accessibilityHidden(true)
    }

    private var brandStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                sovereignIdentitySeal
                VStack(alignment: .leading, spacing: 3) {
                    Text(localized("ProLoginTitle"))
                        .font(PPProType.bold(19, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "lock.shield")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.accentText)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }
            Text(localized("ProIdentityPortalTitle"))
                .font(PPProType.bold(32, relativeTo: .largeTitle))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("pro.login.screen")
            Text(localized("ProIdentityPortalSubtitle"))
                .font(PPProType.regular(16))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var transitionRecoveryBanner: some View {
        let warningColor = Color(uiColor: UIColor.ppWarning)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(warningColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(localized("ProIdentityRecoveryTitle"))
                        .font(PPProType.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(localized(model.recoveryStillRunning ? "ProIdentityRecoveryTimeout" : "ProIdentityRecoveryMessage"))
                        .font(PPProType.regular(15))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(action: onRecoveryRetry) {
                HStack(spacing: 8) {
                    if model.isBusy {
                        ProgressView().tint(.white).accessibilityHidden(true)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    Text(localized(model.isBusy ? "ProIdentityRecoveryInProgress" : "ProIdentityRecoveryRetry"))
                        .font(PPProType.bold(16))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 14)
                .background(warningColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            .accessibilityIdentifier("pro.login.recoveryRetry")
        }
        .padding(14)
        .background(warningColor.opacity(palette.isDark ? 0.16 : 0.10),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(warningColor.opacity(0.45), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pro.login.recoveryBanner")
    }

    private var addAccountBanner: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(localized("ProIdentityAddAccountTitle"))
                        .font(PPProType.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(localized("ProIdentityAddAccountSubtitle"))
                        .font(PPProType.regular(15))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(action: onCancelAddAccount) {
                HStack(spacing: 8) {
                    Image(systemName: isRTL ? "arrow.right" : "arrow.left")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(localized("ProIdentityCancelAddAccount"))
                        .font(PPProType.bold(15))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 14)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.accent.opacity(0.35), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            .accessibilityIdentifier("pro.login.cancelAddAccount")
        }
        .padding(14)
        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.accent.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pro.login.addAccountBanner")
    }

    private func isQuickSwitchEligible(_ account: [String: String]) -> Bool {
        let status = account["sessionStatus"] ?? ""
        return status == "active" || status == "available"
    }

    private func methodSymbol(for account: [String: String]) -> String {
        switch account["method"] ?? "" {
        case "phone":
            return "phone.fill"
        case "apple.com":
            return "applelogo"
        default:
            return "person.crop.circle.fill"
        }
    }

    // Identity roster: one shared surface, one account action per row, and
    // separate destructive controls. Session truth remains in the existing model.
    private var rememberedAccountSection: some View {
        let hasQuickSwitchable = model.rememberedAccounts.contains(where: isQuickSwitchEligible)
        let showSignOutAll = model.rememberedAccounts.count > 1 || hasQuickSwitchable
        let accounts = model.rememberedAccounts.compactMap { account -> String? in account["uid"] }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(localized("ProIdentityRememberedAccounts"))
                    .font(PPProType.bold(23, relativeTo: .title2))
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Text(model.rememberedAccounts.count, format: .number)
                    .font(PPProType.medium(15, relativeTo: .subheadline))
                    .monospacedDigit()
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            Text(localized("ProIdentityReauthenticationHint"))
                .font(PPProType.regular(15))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(accounts, id: \.self) { uid in
                    if let account = model.rememberedAccounts.first(where: { $0["uid"] == uid }) {
                        if uid != accounts.first {
                            Divider().padding(.horizontal, 14)
                        }
                        rememberedIdentityRow(account: account, uid: uid)
                    }
                }
                Divider().padding(.horizontal, 14)
                rememberedAccountActions(showSignOutAll: showSignOutAll)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .padding(.vertical, 4)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func rememberedIdentityRow(account: [String: String], uid: String) -> some View {
        let selected = model.selectedRememberedAccountUID == uid
        let canSwitch = isQuickSwitchEligible(account)

        return HStack(alignment: .center, spacing: 6) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if canSwitch {
                    onQuickSwitchAccount(uid)
                } else {
                    onReauthenticateAccount(uid)
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    if !sizeCategory.isAccessibilityCategory {
                        Image(systemName: methodSymbol(for: account))
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(selected ? palette.accentText : palette.secondary)
                            .frame(width: 36, height: 36)
                            .background(selected ? palette.accentSoft : palette.canvas,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text(account["label"] ?? "")
                            .font(PPProType.bold(17, relativeTo: .body))
                            .foregroundStyle(palette.text)
                            .environment(\.layoutDirection, .leftToRight)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if sizeCategory.isAccessibilityCategory {
                            VStack(alignment: .leading, spacing: 6) {
                                rememberedAccountStatus(account: account, canSwitch: canSwitch)
                                rememberedAccountAction(canSwitch: canSwitch)
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) {
                                    rememberedAccountStatus(account: account, canSwitch: canSwitch)
                                        .fixedSize(horizontal: true, vertical: false)
                                    Spacer(minLength: 4)
                                    rememberedAccountAction(canSwitch: canSwitch)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                VStack(alignment: .leading, spacing: 7) {
                                    rememberedAccountStatus(account: account, canSwitch: canSwitch)
                                    rememberedAccountAction(canSwitch: canSwitch)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .background(selected ? palette.accentSoft : Color.clear,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(interactionsDisabled)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(canSwitch ? "pro.login.quickSwitchAccount" : "pro.login.rememberedAccount")

            // Keep removal independently discoverable without a competing card.
            Button(role: .destructive) {
                onRemoveRememberedAccount(uid)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(interactionsDisabled)
            .accessibilityLabel(String(format: localized("ProIdentityRemoveAccountAccessibility"), account["label"] ?? ""))
            .accessibilityIdentifier("pro.login.removeRememberedAccount")
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
    }

    private func rememberedAccountStatus(account: [String: String], canSwitch: Bool) -> some View {
        let provider = rememberedProviderTitle(account)
        let needsReauthBadge = !(account["sessionStatus"] ?? "").isEmpty && !canSwitch
        return VStack(alignment: .leading, spacing: 3) {
            if !provider.isEmpty {
                Text(provider)
                    .font(PPProType.medium(13, relativeTo: .footnote))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if canSwitch || needsReauthBadge {
                HStack(spacing: 5) {
                    Image(systemName: canSwitch ? "checkmark.circle.fill" : "lock.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(uiColor: canSwitch ? .ppSuccess : .ppWarning))
                        .accessibilityHidden(true)
                    Text(localized(canSwitch ? "ProIdentityStatusActive" : "ProIdentityStatusReauth"))
                        .font(PPProType.medium(13, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary)
                }
            }
        }
    }

    private func rememberedProviderTitle(_ account: [String: String]) -> String {
        switch account["method"] ?? "" {
        case "google.com": return localized("ProIdentitySignInProviderGoogle")
        case "apple.com": return localized("ProIdentitySignInProviderApple")
        case "phone": return localized("ProIdentitySignInProviderPhone")
        default: return ""
        }
    }

    private func rememberedAccountAction(canSwitch: Bool) -> some View {
        HStack(spacing: 6) {
            Text(localized(canSwitch ? "ProIdentitySwitchAction" : "ProIdentitySignInAction"))
                .font(PPProType.bold(15, relativeTo: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.forward")
                .font(.system(size: 11, weight: .semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(palette.accentText)
    }

    private func rememberedAccountActions(showSignOutAll: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                rememberedAnotherAccountButton
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 6)
                if showSignOutAll {
                    rememberedSignOutAllButton
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                rememberedAnotherAccountButton
                if showSignOutAll { rememberedSignOutAllButton }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rememberedAnotherAccountButton: some View {
        Button {
            model.selectedRememberedAccountUID = nil
            model.loginFormFocusToken &+= 1
        } label: {
            Label(localized("ProIdentityUseAnotherAccount"), systemImage: "person.badge.plus")
                .font(PPProType.medium(15))
                .foregroundStyle(palette.accentText)
                .frame(minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(interactionsDisabled)
        .accessibilityIdentifier("pro.login.anotherAccount")
    }

    private var rememberedSignOutAllButton: some View {
        Button(role: .destructive) { onSignOutAll() } label: {
            Text(localized("ProIdentitySignOutAll"))
                .font(PPProType.medium(14))
                .foregroundStyle(Color(uiColor: .ppError))
                .frame(minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(interactionsDisabled)
        .accessibilityIdentifier("pro.login.signOutAll")
    }

    private var authenticationPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.providerApplicationIntent {
                providerIntentBanner
            }
            Text(localized("ProIdentitySignInMethods"))
                .font(PPProType.bold(21, relativeTo: .title3))
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($authenticationFocused)
            phoneEntry
            continueButton
            if model.isBusy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(localized(model.isRemovingRememberedAccount ? "ProIdentityRemovingAccount" : "ProIdentityVerifying")).font(PPProType.regular(15))
                }
                .foregroundStyle(palette.secondary)
                .accessibilityIdentifier("pro.login.busy")
            }
            HStack(spacing: 12) {
                Rectangle().fill(palette.hairline).frame(height: 1)
                Text(localized("ProLoginOr"))
                    .font(PPProType.regular(14, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                Rectangle().fill(palette.hairline).frame(height: 1)
            }
            if model.showsAppleButton {
                providerButton(localized("ProLoginSignInWithApple"), symbol: "applelogo", id: "pro.login.apple", action: onApple)
            }
            providerButton(localized("ProLoginSignInWithGoogle"), symbol: "google", id: "pro.login.google", action: onGoogle)
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(palette.hairline.opacity(0.65), lineWidth: 0.7)
                .allowsHitTesting(false)
        }
    }

    private var countryControl: some View {
        let country = ProCountry.sorted(for: isRTL).first { $0.phoneCode == model.countryCode }
        return Button { showCountryPicker = true } label: {
            HStack(spacing: 6) {
                if let country { Text(country.flag).accessibilityHidden(true) }
                Text(model.countryCode).font(PPProType.medium(16))
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(palette.text)
            .padding(.horizontal, 12)
            .frame(minHeight: 54)
        }
        .buttonStyle(.plain)
        .disabled(interactionsDisabled)
        .accessibilityLabel(localized("ProLoginCountryCode"))
        .accessibilityValue(model.countryCode)
        .accessibilityIdentifier("pro.login.country")
    }

    private var phoneField: some View {
        PPPhoneNumberTextField(
            text: Binding(get: { model.phoneText }, set: { model.phoneText = $0 }),
            isFocused: $phoneFocused,
            placeholder: localized("ProLoginPhonePlaceholder"),
            isEnabled: !interactionsDisabled,
            onChange: onPhoneChange
        )
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .accessibilityIdentifier("pro.login.phone")
    }

    private var phoneEntry: some View {
        Group {
            if sizeCategory.isAccessibilityCategory {
                VStack(alignment: .leading, spacing: 0) {
                    countryControl
                    Divider()
                    phoneField
                }
            } else {
                HStack(spacing: 0) {
                    countryControl
                    Rectangle().fill(palette.hairline).frame(width: 1, height: 28)
                    phoneField
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(phoneFocused ? palette.accent : palette.hairline, lineWidth: phoneFocused ? 1.5 : 0.7)
                .allowsHitTesting(false)
        }
        .sheet(isPresented: $showCountryPicker) {
            PPCountryPickerView(isRTL: isRTL, selectedCode: model.countryCode) { country in
                model.countryCode = country.phoneCode
                onCountryChanged(country.phoneCode)
            }
        }
    }

    private var continueButton: some View {
        let disabled = interactionsDisabled || !model.isPhoneContinueEnabled
        return Button(action: onPhoneContinue) {
            HStack(spacing: 12) {
                Text(localized("ProLoginContinuePhone"))
                    .font(PPProType.bold(18, relativeTo: .headline))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if !model.isBusy {
                    Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(disabled ? palette.secondary : Color.white)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 56)
            .background {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(LinearGradient(colors: disabled ? [palette.accentSoft, palette.accentSoft] : [palette.accentStrong, palette.accent],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier("pro.login.continue")
    }

    private func providerButton(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if id == "pro.login.google" {
                    if let url = Bundle.main.url(forResource: "GoogleSignIn", withExtension: "bundle"),
                       let bundle = Bundle(url: url),
                       let logo = UIImage(named: "google", in: bundle, compatibleWith: nil) {
                        Image(uiImage: logo).resizable().scaledToFit()
                            .frame(width: 24, height: 24).accessibilityHidden(true)
                    }
                } else {
                    Image(systemName: symbol).font(.system(size: 21, weight: .medium))
                        .frame(width: 28).accessibilityHidden(true)
                }
                Text(title).font(PPProType.medium(17))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(palette.text)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 54)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.hairline, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .disabled(interactionsDisabled)
        .opacity(interactionsDisabled ? 0.55 : 1)
        .accessibilityIdentifier(id)
    }

    private var providerAccess: some View {
        Button {
            phoneFocused = false
            continueAfterProviderIntroduction = false
            showProviderIntroduction = true
        } label: {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "building.2.crop.circle")
                    .font(.system(size: 27, weight: .medium))
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(localized("ProLoginProviderHeadline"))
                        .font(PPProType.bold(18, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Text(localized("ProLoginProviderSubtitle"))
                        .font(PPProType.regular(15))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .foregroundStyle(palette.secondary).accessibilityHidden(true)
            }
            .padding(16)
            .frame(minHeight: 64)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18).strokeBorder(palette.hairline.opacity(0.5))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .disabled(interactionsDisabled)
        .accessibilityIdentifier("pro.login.providerApplication")
    }

    private var providerIntentBanner: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(localized("ProLoginProviderIntentTitle"), systemImage: "briefcase")
                .font(PPProType.bold(17, relativeTo: .headline))
                .foregroundStyle(palette.accentText)
                .accessibilityAddTraits(.isHeader)
            Text(localized("ProLoginProviderIntentBody"))
                .font(PPProType.regular(15))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onCancelProviderApplication) {
                Text(localized("ProLoginProviderIntentCancel"))
                    .font(PPProType.medium(15, relativeTo: .subheadline))
                    .foregroundStyle(palette.accentText)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(interactionsDisabled)
            .accessibilityIdentifier("pro.login.providerIntent.cancel")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("pro.login.providerIntent")
    }

    private var providerIntroduction: some View {
        VStack(spacing: 0) {
            HStack {
                Text(localized("ProLoginProviderEyebrow"))
                    .font(PPProType.medium(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                Spacer()
                Button {
                    continueAfterProviderIntroduction = false
                    showProviderIntroduction = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.text)
                        .frame(width: 46, height: 46)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localized("Close"))
                .accessibilityIdentifier("pro.login.providerIntroduction.close")
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image(systemName: "building.2")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 64, height: 64)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 20))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(localized("ProLoginProviderIntroTitle"))
                            .font(PPProType.bold(32, relativeTo: .largeTitle))
                            .foregroundStyle(palette.text)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("pro.login.providerIntroduction.title")
                        Text(localized("ProLoginProviderIntroBody"))
                            .font(PPProType.regular(17))
                            .foregroundStyle(palette.secondary)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        providerIntroductionStep("1", title: "ProLoginProviderStepIdentity", detail: "ProLoginProviderStepIdentityBody")
                        Divider()
                        providerIntroductionStep("2", title: "ProLoginProviderStepActivity", detail: "ProLoginProviderStepActivityBody")
                        Divider()
                        providerIntroductionStep("3", title: "ProLoginProviderStepReview", detail: "ProLoginProviderNote")
                    }
                    .padding(18)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    continueAfterProviderIntroduction = true
                    showProviderIntroduction = false
                } label: {
                    Label(localized("ProLoginProviderCTA"), systemImage: "arrow.forward")
                        .font(PPProType.bold(18, relativeTo: .headline))
                        .foregroundStyle(Color.white)
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(interactionsDisabled)
                .accessibilityIdentifier("pro.login.providerIntroduction.continue")
            }
            .padding(24)
            .background(palette.canvas)
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func providerIntroductionStep(_ number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(PPProType.bold(16, relativeTo: .body))
                .foregroundStyle(palette.accentText)
                .frame(width: 36, height: 36)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(localized(title))
                    .font(PPProType.bold(17, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                Text(localized(detail))
                    .font(PPProType.regular(15))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var securityNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield").accessibilityHidden(true)
            Text(localized("ProLoginStatusNote"))
                .font(PPProType.regular(14, relativeTo: .footnote))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(palette.secondary)
    }

    private func utility(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title).font(PPProType.medium(14, relativeTo: .caption))
            }
            .foregroundStyle(palette.text)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy)
        .accessibilityIdentifier(id)
    }

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }
}

// ============================================================================
// MARK: - PULSE COMMAND CENTER — Objective-C bridge descriptors
// ============================================================================

@objcMembers
public final class PPProCommandCapabilityDescriptor: NSObject {
    public var identifier: String = ""
    public var title: String = ""
    public var subtitle: String = ""
    public var symbolName: String = "circle.grid.2x2.fill"
    public var routeTag: String = ""
    public var actionCount: Int = 0
    public var isReadOnly: Bool = false
}

@objcMembers
public final class PPProCommandDetailDescriptor: NSObject {
    public var identifier: String = ""
    public var title: String = ""
    public var value: String = ""
    public var symbolName: String = "info.circle.fill"
}

@objcMembers
public final class PPProCommandQuickActionDescriptor: NSObject {
    public var identifier: String = ""
    public var title: String = ""
    public var symbolName: String = "bolt.fill"
    public var isDestructive: Bool = false
}

@objcMembers
public final class PPProCommandActionDescriptor: NSObject {
    // Semantic action data only. UIKit remains the owner of validation and routing.
    public var signalIdentifier: String = ""
    public var capabilityIdentifier: String = ""
    public var actionKind: String = ""
    public var entityID: String = ""
    public var requestID: String = ""
    public var orderID: String = ""
    public var fulfillmentID: String = ""
    public var companyID: String = ""
    public var expectedStatus: String = ""
    public var priorityRawValue: Int = 0
    public var primaryActionTitle: String = ""
    public var workspaceActionTitle: String = ""
    public var workspaceRouteTag: String = ""
    public var detailsActionTitle: String = ""
    public var interactionKind: String = "primary"
    public var detailRows: [PPProCommandDetailDescriptor] = []
    public var quickActions: [PPProCommandQuickActionDescriptor] = []
    public var isConcreteTarget: Bool = false
    public var isPrimaryActionPermitted: Bool = false
}

@objcMembers
public final class PPProCommandSignalDescriptor: NSObject {
    public var identifier: String = ""
    public var capabilityIdentifiers: [String] = []
    public var title: String = ""
    public var subtitle: String = ""
    public var symbolName: String = "bolt.fill"
    public var routeTag: String = ""
    public var badgeCount: Int = 0
    /// 0 = normal, 1 = elevated, 2 = critical. Production bridge currently
    /// uses 0/1 unless the backend owns a real critical-state definition.
    public var priorityRawValue: Int = 0
    public var isUnseen: Bool = false
    public var actionTarget: PPProCommandActionDescriptor?
}

@objcMembers
public final class PPProSubscriptionCardDescriptor: NSObject {
    public var title = ""
    public var status = ""
    public var message = ""
    public var detail = ""
    public var symbolName = "rectangle.stack.badge.person.crop"
    public var isLoading = true
    public var actionTitle = ""
    public var actionRoute = "__subscription"
    public var additionalActionTitle = ""
    public var additionalActionRoute = "__providerApplication"
    public var pendingCount: Int = 0
    public var pendingActionTitle = ""
    public var pendingActionRoute = "__providerApplicationStatus"
    public var subscriptionCount = 0
    public var activeCount = 0
    public var unrecordedTermCount = 0
    public var attentionCount = 0
    public var reviewCount = 0
}

@objcMembers
public final class PPProCommandCenterSnapshotDescriptor: NSObject {
    public var workspaceEyebrow: String = ""
    public var greeting: String = ""
    public var displayName: String = ""
    public var roleSummary: String = ""
    public var avatarURLString: String = ""
    public var companyName: String = ""
    public var companyLogoURL: String = ""
    public var isRTL: Bool = false
    public var workspaceCount: Int = 0
    public var actionCount: Int = 0
    public var inboxUnreadCount: Int = 0
    public var supportUnreadCount: Int = 0
    public var isOperationalLoading: Bool = true
    public var isOperationalDegraded: Bool = false
    public var canRetryOperationalData: Bool = false
    public var canAccessBranches: Bool = false
    public var capabilities: [PPProCommandCapabilityDescriptor] = []
    public var signals: [PPProCommandSignalDescriptor] = []
    public var subscriptionCard: PPProSubscriptionCardDescriptor?
}

struct PPProCommandCapability: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let symbolName: String
    let routeTag: String
    let actionCount: Int
    let isReadOnly: Bool
}

enum PPProCommandPriority: Int, Equatable {
    case normal = 0
    case elevated = 1
    case critical = 2

    var gravityPull: CGFloat {
        switch self {
        case .normal: return 0
        case .elevated: return 14
        case .critical: return 28
        }
    }
}

struct PPProCommandDetail: Identifiable, Equatable {
    let id: String
    let title: String
    let value: String
    let symbolName: String
}

struct PPProCommandQuickAction: Identifiable, Equatable {
    let id: String
    let title: String
    let symbolName: String
    let isDestructive: Bool
}

struct PPProCommandActionTarget: Equatable {
    let signalIdentifier: String
    let capabilityIdentifier: String
    let actionKind: String
    let entityID: String
    let requestID: String
    let orderID: String
    let fulfillmentID: String
    let companyID: String
    let expectedStatus: String
    let priorityRawValue: Int
    let primaryActionTitle: String
    let workspaceActionTitle: String
    let workspaceRouteTag: String
    let detailsActionTitle: String
    let interactionKind: String
    let detailRows: [PPProCommandDetail]
    let quickActions: [PPProCommandQuickAction]
    let isConcreteTarget: Bool
    let isPrimaryActionPermitted: Bool

    init(descriptor: PPProCommandActionDescriptor?, fallbackWorkspaceRouteTag: String) {
        let resolvedWorkspaceRouteTag = descriptor?.workspaceRouteTag.isEmpty == false
            ? descriptor?.workspaceRouteTag ?? ""
            : fallbackWorkspaceRouteTag

        signalIdentifier = descriptor?.signalIdentifier ?? ""
        capabilityIdentifier = descriptor?.capabilityIdentifier ?? ""
        actionKind = descriptor?.actionKind ?? "workspace"
        entityID = descriptor?.entityID ?? ""
        requestID = descriptor?.requestID ?? ""
        orderID = descriptor?.orderID ?? ""
        fulfillmentID = descriptor?.fulfillmentID ?? ""
        companyID = descriptor?.companyID ?? ""
        expectedStatus = descriptor?.expectedStatus ?? ""
        priorityRawValue = descriptor?.priorityRawValue ?? 0
        primaryActionTitle = descriptor?.primaryActionTitle ?? ""
        workspaceActionTitle = descriptor?.workspaceActionTitle ?? ""
        workspaceRouteTag = resolvedWorkspaceRouteTag
        detailsActionTitle = descriptor?.detailsActionTitle ?? ""
        interactionKind = descriptor?.interactionKind ?? "primary"
        detailRows = descriptor?.detailRows.compactMap { detail in
            guard !detail.identifier.isEmpty, !detail.title.isEmpty, !detail.value.isEmpty else { return nil }
            return PPProCommandDetail(
                id: detail.identifier,
                title: detail.title,
                value: detail.value,
                symbolName: detail.symbolName
            )
        } ?? []
        quickActions = descriptor?.quickActions.compactMap { action in
            guard !action.identifier.isEmpty, !action.title.isEmpty else { return nil }
            return PPProCommandQuickAction(
                id: action.identifier,
                title: action.title,
                symbolName: action.symbolName,
                isDestructive: action.isDestructive
            )
        } ?? []
        isConcreteTarget = descriptor?.isConcreteTarget ?? false
        isPrimaryActionPermitted = descriptor?.isPrimaryActionPermitted ?? !resolvedWorkspaceRouteTag.isEmpty
    }

    var hasDetailsNavigation: Bool {
        isConcreteTarget || !detailsActionTitle.isEmpty
    }

    var hasWorkspaceNavigation: Bool {
        isConcreteTarget && !workspaceActionTitle.isEmpty && !workspaceRouteTag.isEmpty
    }

    var hasFocusMenu: Bool {
        hasDetailsNavigation || hasWorkspaceNavigation || !quickActions.isEmpty
    }

    func makeDescriptor() -> PPProCommandActionDescriptor {
        let descriptor = PPProCommandActionDescriptor()
        descriptor.signalIdentifier = signalIdentifier
        descriptor.capabilityIdentifier = capabilityIdentifier
        descriptor.actionKind = actionKind
        descriptor.entityID = entityID
        descriptor.requestID = requestID
        descriptor.orderID = orderID
        descriptor.fulfillmentID = fulfillmentID
        descriptor.companyID = companyID
        descriptor.expectedStatus = expectedStatus
        descriptor.priorityRawValue = priorityRawValue
        descriptor.primaryActionTitle = primaryActionTitle
        descriptor.workspaceActionTitle = workspaceActionTitle
        descriptor.workspaceRouteTag = workspaceRouteTag
        descriptor.detailsActionTitle = detailsActionTitle
        descriptor.interactionKind = interactionKind
        descriptor.detailRows = detailRows.map { detail in
            let descriptor = PPProCommandDetailDescriptor()
            descriptor.identifier = detail.id
            descriptor.title = detail.title
            descriptor.value = detail.value
            descriptor.symbolName = detail.symbolName
            return descriptor
        }
        descriptor.quickActions = quickActions.map { action in
            let descriptor = PPProCommandQuickActionDescriptor()
            descriptor.identifier = action.id
            descriptor.title = action.title
            descriptor.symbolName = action.symbolName
            descriptor.isDestructive = action.isDestructive
            return descriptor
        }
        descriptor.isConcreteTarget = isConcreteTarget
        descriptor.isPrimaryActionPermitted = isPrimaryActionPermitted
        return descriptor
    }

    func makeWorkspaceDescriptor() -> PPProCommandActionDescriptor {
        let descriptor = makeDescriptor()
        descriptor.actionKind = "workspace"
        descriptor.interactionKind = "workspace"
        descriptor.primaryActionTitle = workspaceActionTitle
        descriptor.isConcreteTarget = false
        descriptor.isPrimaryActionPermitted = !workspaceRouteTag.isEmpty
        return descriptor
    }

    func makeDetailsDescriptor() -> PPProCommandActionDescriptor {
        let descriptor = makeDescriptor()
        descriptor.interactionKind = "details"
        descriptor.primaryActionTitle = detailsActionTitle
        return descriptor
    }

    func makeQuickActionDescriptor(_ action: PPProCommandQuickAction) -> PPProCommandActionDescriptor {
        let descriptor = makeDescriptor()
        descriptor.actionKind = action.id
        descriptor.interactionKind = "quickAction"
        descriptor.primaryActionTitle = action.title
        return descriptor
    }
}

struct PPProCommandSignal: Identifiable, Equatable {
    let id: String
    let capabilityIDs: [String]
    let title: String
    let subtitle: String
    let symbolName: String
    let routeTag: String
    let badgeCount: Int
    let priority: PPProCommandPriority
    let isUnseen: Bool
    let actionTarget: PPProCommandActionTarget
}

struct PPProSubscriptionSummary: Equatable {
    let title: String
    let status: String
    let message: String
    let detail: String
    let symbolName: String
    let isLoading: Bool
    let actionTitle: String
    let actionRoute: String
    let additionalActionTitle: String
    let additionalActionRoute: String
    let pendingCount: Int
    let pendingActionTitle: String
    let pendingActionRoute: String
    let subscriptionCount: Int
    let activeCount: Int
    let unrecordedTermCount: Int
    let attentionCount: Int
    let reviewCount: Int
}

struct PPProCommandCenterSnapshot: Equatable {
    var workspaceEyebrow = ""
    var greeting = ""
    var displayName = ""
    var roleSummary = ""
    var avatarURLString = ""
    var companyName = ""
    var companyLogoURL = ""
    var isRTL = Language.isRTL()
    var workspaceCount = 0
    var actionCount = 0
    var inboxUnreadCount = 0
    var supportUnreadCount = 0
    var isOperationalLoading = true
    var isOperationalDegraded = false
    var canRetryOperationalData = false
    var canAccessBranches = false
    var capabilities: [PPProCommandCapability] = []
    var signals: [PPProCommandSignal] = []
    var subscriptionCard: PPProSubscriptionSummary? = nil

    static var placeholder: PPProCommandCenterSnapshot { PPProCommandCenterSnapshot() }
}

private extension PPProCommandCenterSnapshotDescriptor {
    func makeValue() -> PPProCommandCenterSnapshot {
        PPProCommandCenterSnapshot(
            workspaceEyebrow: workspaceEyebrow,
            greeting: greeting,
            displayName: displayName,
            roleSummary: roleSummary,
            avatarURLString: avatarURLString,
            companyName: companyName,
            companyLogoURL: companyLogoURL,
            isRTL: isRTL,
            workspaceCount: workspaceCount,
            actionCount: actionCount,
            inboxUnreadCount: inboxUnreadCount,
            supportUnreadCount: supportUnreadCount,
            isOperationalLoading: isOperationalLoading,
            isOperationalDegraded: isOperationalDegraded,
            canRetryOperationalData: canRetryOperationalData,
            canAccessBranches: canAccessBranches,
            capabilities: capabilities.map {
                PPProCommandCapability(
                    id: $0.identifier,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    symbolName: $0.symbolName,
                    routeTag: $0.routeTag,
                    actionCount: $0.actionCount,
                    isReadOnly: $0.isReadOnly
                )
            },
            signals: Array(signals.prefix(6)).map {
                PPProCommandSignal(
                    id: $0.identifier,
                    capabilityIDs: $0.capabilityIdentifiers,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    symbolName: $0.symbolName,
                    routeTag: $0.routeTag,
                    badgeCount: $0.badgeCount,
                    priority: PPProCommandPriority(rawValue: $0.priorityRawValue) ?? .normal,
                    isUnseen: $0.isUnseen,
                    actionTarget: PPProCommandActionTarget(
                        descriptor: $0.actionTarget,
                        fallbackWorkspaceRouteTag: $0.routeTag
                    )
                )
            },
            subscriptionCard: subscriptionCard.map {
                let pendingTitle: String
                if !$0.pendingActionTitle.isEmpty {
                    pendingTitle = $0.pendingActionTitle
                } else if $0.pendingCount > 0 {
                    pendingTitle = Language.isRTL() ? "\($0.pendingCount) قيد الانتظار" : "\($0.pendingCount) pending"
                } else {
                    pendingTitle = ""
                }
                return PPProSubscriptionSummary(
                    title: $0.title,
                    status: $0.status,
                    message: $0.message,
                    detail: $0.detail,
                    symbolName: $0.symbolName,
                    isLoading: $0.isLoading,
                    actionTitle: $0.actionTitle,
                    actionRoute: $0.actionRoute,
                    additionalActionTitle: $0.additionalActionTitle,
                    additionalActionRoute: $0.additionalActionRoute,
                    pendingCount: $0.pendingCount,
                    pendingActionTitle: pendingTitle,
                    pendingActionRoute: $0.pendingActionRoute.isEmpty ? "__providerApplicationStatus" : $0.pendingActionRoute,
                    subscriptionCount: $0.subscriptionCount,
                    activeCount: $0.activeCount,
                    unrecordedTermCount: $0.unrecordedTermCount,
                    attentionCount: $0.attentionCount,
                    reviewCount: $0.reviewCount
                )
            }
        )
    }
}

/// Home-only grouping. These identifiers never become route or permission grants.
struct PPProWorkspaceLens: Identifiable, Equatable {
    static let deliveryID = "deliveryWorkspace"
    let id: String
    let title: String
    let symbolName: String
    let actionCount: Int
    let isReadOnly: Bool

    static func isDelivery(_ capability: PPProCommandCapability) -> Bool {
        ["delivery", "deliveryCompany", "driverCockpit"].contains(capability.id) ||
        ["delivery", "deliveryCompany", "deliveryCockpit", "driverCockpit"].contains(capability.routeTag)
    }

    static func capabilityIDs(for lensID: String, in snapshot: PPProCommandCenterSnapshot) -> Set<String> {
        if lensID == "all" { return Set(snapshot.capabilities.map(\.id)) }
        if lensID == deliveryID || snapshot.capabilities.contains(where: { $0.id == lensID && isDelivery($0) }) {
            return Set(snapshot.capabilities.filter(isDelivery).map(\.id))
        }
        return Set(snapshot.capabilities.filter { $0.id == lensID }.map(\.id))
    }

    static func lenses(in snapshot: PPProCommandCenterSnapshot) -> [Self] {
        let delivery = snapshot.capabilities.filter(isDelivery)
        var result: [Self] = []
        if !delivery.isEmpty {
            let ids = Set(delivery.map(\.id))
            // Signals are the work identity; multiple doors may describe the same work.
            var counted = Set<String>()
            let count = snapshot.signals.reduce(0) { total, signal in
                guard !ids.isDisjoint(with: signal.capabilityIDs), counted.insert(signal.id).inserted else { return total }
                return total + max(signal.badgeCount, 0)
            }
            result.append(Self(id: deliveryID, title: Language.get("DeliverySection", alter: nil),
                               symbolName: "truck.box", actionCount: count,
                               isReadOnly: delivery.allSatisfy(\.isReadOnly)))
        }
        result += snapshot.capabilities.filter { !isDelivery($0) }.map {
            Self(id: $0.id, title: $0.title, symbolName: $0.symbolName,
                 actionCount: $0.actionCount, isReadOnly: $0.isReadOnly)
        }
        return result
    }
}

@MainActor
final class PPProCommandCenterStore: ObservableObject {
    @Published private(set) var snapshot: PPProCommandCenterSnapshot = .placeholder
    @Published var selectedCapabilityID = "all"
    @Published var focusedSignalID: String?

    /// Which dock lane is currently selected. Mirrors a UITabBarController's
    /// `selectedIndex`: the active destination stays selected while it is on
    /// top of the navigation stack, and reverts to `.pulse` (the root) once the
    /// user navigates back. The Objective-C navigation owner keeps this in sync
    /// via the surface controller because it — not SwiftUI — owns the stack.
    @Published var selectedDockTab: PPProDockTab = .pulse

    func apply(_ snapshot: PPProCommandCenterSnapshot) {
        self.snapshot = snapshot
        if selectedCapabilityID != "all",
           !snapshot.capabilities.contains(where: { $0.id == selectedCapabilityID }),
           !workspaceLenses.contains(where: { $0.id == selectedCapabilityID }) {
            selectedCapabilityID = "all"
        }
        if let focusedSignalID,
           !snapshot.signals.contains(where: { $0.id == focusedSignalID }) {
            self.focusedSignalID = nil
        }
    }

    var selectedCapability: PPProCommandCapability? {
        snapshot.capabilities.first(where: { $0.id == selectedCapabilityID })
    }

    var workspaceLenses: [PPProWorkspaceLens] { PPProWorkspaceLens.lenses(in: snapshot) }

    var selectedWorkspaceID: String {
        if let selectedCapability, PPProWorkspaceLens.isDelivery(selectedCapability) {
            return PPProWorkspaceLens.deliveryID
        }
        return selectedCapabilityID
    }

    var visibleSignals: [PPProCommandSignal] {
        let source: [PPProCommandSignal]
        if selectedCapabilityID == "all" {
            source = snapshot.signals
        } else {
            let ids = PPProWorkspaceLens.capabilityIDs(for: selectedWorkspaceID, in: snapshot)
            source = snapshot.signals.filter {
                $0.capabilityIDs.isEmpty || !ids.isDisjoint(with: $0.capabilityIDs)
            }
        }
        return source.sorted(by: Self.signalSort)
    }

    var focusedSignal: PPProCommandSignal? {
        guard let focusedSignalID else { return nil }
        return snapshot.signals.first(where: { $0.id == focusedSignalID })
    }

    private static func signalSort(_ lhs: PPProCommandSignal, _ rhs: PPProCommandSignal) -> Bool {
        if lhs.priority.rawValue != rhs.priority.rawValue {
            return lhs.priority.rawValue > rhs.priority.rawValue
        }
        if lhs.isUnseen != rhs.isUnseen { return lhs.isUnseen && !rhs.isUnseen }
        return lhs.badgeCount > rhs.badgeCount
    }
}

@objc public protocol PPProCommandCenterSurfaceControllerDelegate: AnyObject {
    func commandCenterSurface(_ controller: PPProCommandCenterSurfaceController, didActivateRoute route: String)
    func commandCenterSurface(_ controller: PPProCommandCenterSurfaceController, didActivateActionTarget target: PPProCommandActionDescriptor)
    func commandCenterSurfaceDidRequestProfile(_ controller: PPProCommandCenterSurfaceController)
    @objc optional func commandCenterSurfaceDidRequestLanguageChange(_ controller: PPProCommandCenterSurfaceController)
    @objc optional func commandCenterSurfaceDidRequestLogout(_ controller: PPProCommandCenterSurfaceController)
    @objc optional func commandCenterSurfaceDidRequestChangePhoto(_ controller: PPProCommandCenterSurfaceController)
    @objc optional func commandCenterSurfaceAccountSwitcherSnapshot(_ controller: PPProCommandCenterSurfaceController) -> [String: Any]
    @objc optional func commandCenterSurface(_ controller: PPProCommandCenterSurfaceController, didRequestSwitchAccountUID uid: String, expectedActiveUID: String)
    @objc optional func commandCenterSurface(_ controller: PPProCommandCenterSurfaceController, didRequestAddAccountForActiveUID expectedActiveUID: String)

}

@MainActor
@objcMembers
public final class PPProCommandCenterSurfaceController: UIViewController {
    public weak var delegate: PPProCommandCenterSurfaceControllerDelegate?

    private let store = PPProCommandCenterStore()
    private var host: UIHostingController<PPProPulseView>?

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        installHostIfNeeded()
    }

    public func applySnapshot(_ descriptor: PPProCommandCenterSnapshotDescriptor, animated: Bool) {
        let value = descriptor.makeValue()
        if animated && !UIAccessibility.isReduceMotionEnabled {
            withAnimation(.easeInOut(duration: 0.22)) {
                store.apply(value)
            }
        } else {
            store.apply(value)
        }
        let unread = value.inboxUnreadCount + value.supportUnreadCount
        let updates = value.actionCount > 0 ? value.actionCount : value.signals.count
        let workspaces = value.actionCount
        let expiringDocsCount = value.signals.first(where: { $0.id == "expiringDocs" })?.badgeCount ?? 0
        let businessAttention = (value.subscriptionCard?.attentionCount ?? 0)
            + (value.subscriptionCard?.pendingCount ?? 0)
            + expiringDocsCount
        DispatchQueue.main.async { [weak self] in
            let tabBar = (self?.tabBarController as? PPProRootTabBarController)
                ?? (self?.navigationController?.tabBarController as? PPProRootTabBarController)
                ?? (self?.view.window?.rootViewController as? PPProRootTabBarController)
            tabBar?.updateAllTabBadges(updates: updates, workspaces: workspaces, unread: unread, business: businessAttention)
        }
    }

    public func resetToUnifiedPulseAnimated(_ animated: Bool) {
        let change = {
            self.store.selectedCapabilityID = "all"
            self.store.focusedSignalID = nil
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.86)) { change() }
        } else {
            change()
        }
    }

    /// Syncs the dock's selected lane with whatever the Objective-C navigation
    /// owner has on top of the stack, so the custom dock behaves like a
    /// `UITabBarController`: the tapped lane stays selected while its pushed
    /// screen is visible and reverts to Pulse when the user navigates back.
    ///
    /// `identifier` is the pushed destination's `restorationIdentifier`
    /// (e.g. `PPProCommandCenterMenuMap`). Anything unrecognized — including the
    /// Pulse root itself — resolves to `.pulse`.
    @objc public func syncSelectedDockTab(forTopRestorationIdentifier identifier: String?) {
        let resolved: PPProDockTab
        switch identifier {
        case "PPProCommandCenterMenuMap": resolved = .menuMap
        case "PPProCommandCenterMore": resolved = .more
        case "PPProCommandCenterNotifications": resolved = .notifications
        default: resolved = .pulse
        }
        guard store.selectedDockTab != resolved else { return }
        if UIAccessibility.isReduceMotionEnabled {
            store.selectedDockTab = resolved
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                store.selectedDockTab = resolved
            }
        }
    }

    /// Menu Map for a host that owns its own navigation stack — the root
    /// `UITabBarController` — rather than pushing onto the dashboard's stack.
    ///
    /// Same `store`, therefore the same Objective-C-gated capability set. Only
    /// the route sink differs. This exists so the Menu tab can render the
    /// permission-derived map instead of a hand-written list.
    /// Tab 1 (Manage) — Live Operations & Authorized Workspaces Studio.
    func makeOperationsStudioViewController(onRoute: @escaping (String) -> Void) -> UIViewController {
        let root = PPProOperationsStudioDestinationView(store: store, onRoute: onRoute)
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .clear
        return controller
    }

    /// Tab 2 (Connect) — Unified Client Chats, Live Alerts & Priority Triage Hub.
    func makeConnectHubViewController(onRoute: @escaping (String) -> Void) -> UIViewController {
        let root = PPProConnectHubDestinationView(store: store, onRoute: onRoute)
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .clear
        return controller
    }

    /// Tab 3 (Business) — Facility Identity, Plan & Account Governance Hub.
    func makeBusinessHubViewController(
        onRoute: @escaping (String) -> Void,
        onProfile: @escaping () -> Void
    ) -> UIViewController {
        let root = PPProBusinessHubDestinationView(
            store: store,
            onRoute: onRoute,
            onProfile: onProfile,
            onLanguageChange: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestLanguageChange?(self)
            },
            onLogout: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestLogout?(self)
            }
        )
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .clear
        return controller
    }

    func makeMenuMapViewController(onRoute: @escaping (String) -> Void) -> UIViewController {
        makeOperationsStudioViewController(onRoute: onRoute)
    }

    public func makeCommandCenterMenuMapViewController() -> UIViewController {
        let controller = makeOperationsStudioViewController { [weak self] route in
            guard let self else { return }
            self.delegate?.commandCenterSurface(self, didActivateRoute: route)
        }
        configurePushedDestination(
            controller,
            titleKey: "ProDock_Tab_Manage",
            restorationIdentifier: "PPProCommandCenterMenuMap"
        )
        return controller
    }

    /// Compatibility bridge retained for existing ObjC push callers.
    func makeMoreViewController(
        onRoute: @escaping (String) -> Void,
        onProfile: @escaping () -> Void
    ) -> UIViewController {
        makeBusinessHubViewController(onRoute: onRoute, onProfile: onProfile)
    }

    public func makeCommandCenterMoreViewController() -> UIViewController {
        let controller = makeBusinessHubViewController(
            onRoute: { [weak self] route in
                guard let self else { return }
                self.delegate?.commandCenterSurface(self, didActivateRoute: route)
            },
            onProfile: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestProfile(self)
            }
        )
        configurePushedDestination(
            controller,
            titleKey: "ProDock_Tab_Business",
            restorationIdentifier: "PPProCommandCenterMore"
        )
        return controller
    }

    private func configurePushedDestination(
        _ controller: UIViewController,
        titleKey: String,
        restorationIdentifier: String
    ) {
        controller.title = Language.get(titleKey, alter: nil)
        controller.navigationItem.largeTitleDisplayMode = .never
        controller.hidesBottomBarWhenPushed = true
        controller.restorationIdentifier = restorationIdentifier
        controller.view.backgroundColor = .systemBackground
    }

    private func installHostIfNeeded() {
        guard host == nil else { return }

        let root = PPProPulseView(
            store: store,
            onRoute: { [weak self] route in
                guard let self else { return }
                self.delegate?.commandCenterSurface(self, didActivateRoute: route)
            },
            onActionTarget: { [weak self] descriptor in
                guard let self else { return }
                self.delegate?.commandCenterSurface(self, didActivateActionTarget: descriptor)
            },
            onWorkspaceTarget: { [weak self] descriptor in
                guard let self else { return }
                self.delegate?.commandCenterSurface(self, didActivateActionTarget: descriptor)
            },
            onProfile: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestProfile(self)
            },
            onLanguage: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestLanguageChange?(self)
            },
            onLogout: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestLogout?(self)
            },
            onChangePhoto: { [weak self] in
                guard let self else { return }
                self.delegate?.commandCenterSurfaceDidRequestChangePhoto?(self)
            },
            onAccountRoster: { [weak self] in
                guard let self else { return [:] }
                return self.delegate?.commandCenterSurfaceAccountSwitcherSnapshot?(self) ?? [:]
            },
            onSwitchAccount: { [weak self] uid, expectedUID in
                guard let self else { return }
                self.delegate?.commandCenterSurface?(self, didRequestSwitchAccountUID: uid, expectedActiveUID: expectedUID)
            },
            onAddAccount: { [weak self] expectedUID in
                guard let self else { return }
                self.delegate?.commandCenterSurface?(self, didRequestAddAccountForActiveUID: expectedUID)
            }
        )

        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.host = host
    }
}

struct PPProCommandPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PPProCommandSurfaceModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let radius: CGFloat
    let palette: PPProPalette
    let elevated: Bool
    let material: Bool

    func body(content: Content) -> some View {
        let border = colorSchemeContrast == .increased
            ? palette.secondary.opacity(0.62)
            : palette.hairline

        content
            .background {
                if material && !reduceTransparency {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.thinMaterial)
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(palette.surface)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(border, lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.8)
            }
            .shadow(color: elevated ? palette.shadow : .clear, radius: elevated ? 12 : 0, x: 0, y: elevated ? 6 : 0)
    }
}

extension View {
    func ppProCommandSurface(
        radius: CGFloat,
        palette: PPProPalette,
        elevated: Bool = false,
        material: Bool = false
    ) -> some View {
        modifier(PPProCommandSurfaceModifier(
            radius: radius,
            palette: palette,
            elevated: elevated,
            material: material
        ))
    }
}

// MARK: - Capability prism dropdown plumbing (NextGen V6)

private struct PPProPrismAnchorPreferenceKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private enum PPProPrismMetrics {
    static let verticalPadding: CGFloat = 10
    static let allRowHeight: CGFloat = 54
    static let rowHeight: CGFloat = 58
    static let dividerHeight: CGFloat = 1
    static let sectionDividerBlock: CGFloat = 13
    static let topGap: CGFloat = 10
    static let maxWidth: CGFloat = 380
}

enum PPProCommandRhythm {
    /// Breathing room between independent command sections.
    static let sectionGap: CGFloat = 24
    /// Gap between tightly related groups inside one section.
    static let groupGap: CGFloat = 16
    /// Gap inside a section (header to content).
    static let innerGap: CGFloat = 12
}

private struct PPProCommandCenterView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void
    let onActionTarget: (PPProCommandActionDescriptor) -> Void
    let onWorkspaceTarget: (PPProCommandActionDescriptor) -> Void
    let onProfile: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Namespace private var focusNamespace
    @State private var isPrismExpanded: Bool = false

    private var palette: PPProPalette { .resolve(colorScheme) }
    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var isRTL: Bool { snapshot.isRTL }
    private var isInitialLoading: Bool {
        snapshot.isOperationalLoading && snapshot.displayName.isEmpty && snapshot.capabilities.isEmpty
    }
    private var usesWideComposition: Bool {
        horizontalSizeClass == .regular && !sizeCategory.isAccessibilityCategory
    }
    private var scopeActionCount: Int {
        store.selectedCapability?.actionCount ?? snapshot.actionCount
    }
    private var commandHairline: Color {
        colorSchemeContrast == .increased ? palette.secondary.opacity(0.62) : palette.hairline
    }
    private var commandHairlineWidth: CGFloat {
        colorSchemeContrast == .increased ? 1.2 : 0.8
    }

    var body: some View {
        ZStack {
            commandBackground

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    commandHeader
                        .padding(.top, 10)

                    if isInitialLoading {
                        commandLoadingState
                            .padding(.top, 20)
                    } else {
                        if !snapshot.capabilities.isEmpty {
                            capabilityPrism
                                .padding(.top, PPProCommandRhythm.groupGap)
                        }

                        commandComposition
                            .padding(.top, PPProCommandRhythm.sectionGap)
                    }
                }
                .padding(.horizontal, usesWideComposition ? 24 : 16)
                .padding(.bottom, 32)
            }
            .accessibilityHidden(store.focusedSignal != nil || isPrismExpanded)

            if let signal = store.focusedSignal {
                focusLayer(signal)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .scale(scale: 0.97).combined(with: .opacity),
                        removal: .opacity
                    ))
                    .accessibilityAddTraits(.isModal)
                    .zIndex(10)
            }
        }
        // Dock hidden: official UITabBarController owns bottom navigation
        .overlayPreferenceValue(PPProPrismAnchorPreferenceKey.self) { anchor in
            prismOverlay(anchor: anchor)
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    private var commandBackground: some View {
        palette.canvas.ignoresSafeArea()
    }

    private var commandHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            PPProAvatarView(urlString: snapshot.avatarURLString, fallback: avatarInitials)
                .frame(width: 42, height: 42)
                .overlay {
                    Circle().stroke(commandHairline, lineWidth: commandHairlineWidth)
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.greeting.isEmpty ? localized("PulseCommand_Workspace_Eyebrow") : snapshot.greeting)
                    .font(PPProType.regular(11, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                Text(snapshot.displayName.isEmpty ? localized("PulseCommand_BrandName") : snapshot.displayName)
                    .font(PPProType.bold(19, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Button(action: onProfile) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .frame(width: 44, height: 44)
                    .background(palette.surfaceElevated, in: Circle())
                    .overlay {
                        Circle().stroke(commandHairline, lineWidth: commandHairlineWidth)
                    }
                    .shadow(color: palette.shadow, radius: 8, x: 0, y: 3)
                    .contentShape(Circle())
            }
            .buttonStyle(PPProCommandPressStyle())
            .disabled(isInitialLoading)
            .accessibilityHidden(isInitialLoading)
            .accessibilityLabel(localized("ProfileSettings"))
            .accessibilityHint(localized("ProfileSettingsSubtitle"))
        }
        .frame(minHeight: 44)
    }

    private var capabilityPrism: some View {
        Button {
            togglePrism()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: store.selectedCapability?.symbolName ?? "scope")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedCapabilityTitle)
                        .font(PPProType.bold(15, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(scopeSubtitle)
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isPrismExpanded ? palette.accentText : palette.secondary)
                    .rotationEffect(.degrees(isPrismExpanded ? 180 : 0))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
            .ppProCommandSurface(radius: 18, palette: palette, material: true)
        }
        .buttonStyle(PPProCommandPressStyle())
        .anchorPreference(key: PPProPrismAnchorPreferenceKey.self, value: .bounds) { $0 }
        .accessibilityLabel(localized("PulseCommand_AllCapabilities"))
        .accessibilityValue(selectedCapabilityTitle)
        .accessibilityHint(localized("PulseCommand_CapabilityPrism_Subtitle"))
    }

    private func togglePrism() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) {
            isPrismExpanded.toggle()
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func collapsePrism() {
        guard isPrismExpanded else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.40, dampingFraction: 0.90)) {
            isPrismExpanded = false
        }
    }

    private func choosePrismCapability(_ identifier: String) {
        collapsePrism()
        selectCapability(identifier)
    }

    private var prismAllRowHeight: CGFloat {
        sizeCategory.isAccessibilityCategory ? 60 : PPProPrismMetrics.allRowHeight
    }

    private var prismRowHeight: CGFloat {
        sizeCategory.isAccessibilityCategory ? 66 : PPProPrismMetrics.rowHeight
    }

    private var prismPanelContentHeight: CGFloat {
        let rowCount = CGFloat(snapshot.capabilities.count)
        return PPProPrismMetrics.verticalPadding * 2
            + prismAllRowHeight
            + PPProPrismMetrics.sectionDividerBlock
            + rowCount * prismRowHeight
            + max(0, rowCount - 1) * PPProPrismMetrics.dividerHeight
    }

    @ViewBuilder
    private func prismOverlay(anchor: Anchor<CGRect>?) -> some View {
        GeometryReader { proxy in
            if isPrismExpanded, let anchor {
                let trigger = proxy[anchor]
                let panelWidth = min(proxy.size.width - 32, PPProPrismMetrics.maxWidth)
                let availableHeight = max(260, proxy.size.height - trigger.maxY - PPProPrismMetrics.topGap - 16)
                let panelHeight = min(prismPanelContentHeight, availableHeight)

                ZStack(alignment: .top) {
                    Button {
                        collapsePrism()
                    } label: {
                        Color.black
                            .opacity(palette.isDark ? 0.42 : 0.22)
                            .ignoresSafeArea()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(localized("Cancel"))
                    .transition(.opacity)

                    prismPanel
                        .frame(width: panelWidth, height: panelHeight)
                        .offset(y: trigger.maxY + PPProPrismMetrics.topGap)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)),
                            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                        ))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .accessibilityAddTraits(.isModal)
            }
        }
    }

    private var prismPanel: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                prismRow(
                    symbol: "square.grid.2x2",
                    title: localized("PulseCommand_AllCapabilities"),
                    subtitle: "",
                    isSelected: store.selectedCapabilityID == "all",
                    badgeCount: 0,
                    isReadOnly: false,
                    rowHeight: prismAllRowHeight,
                    action: { choosePrismCapability("all") }
                )

                Rectangle()
                    .fill(commandHairline)
                    .frame(height: PPProPrismMetrics.dividerHeight)
                    .padding(.vertical, (PPProPrismMetrics.sectionDividerBlock - PPProPrismMetrics.dividerHeight) / 2)
                    .padding(.horizontal, 14)
                    .accessibilityHidden(true)

                ForEach(Array(snapshot.capabilities.enumerated()), id: \.element.id) { index, capability in
                    prismRow(
                        symbol: capability.symbolName,
                        title: capability.title,
                        subtitle: capability.subtitle,
                        isSelected: store.selectedCapabilityID == capability.id,
                        badgeCount: capability.actionCount,
                        isReadOnly: capability.isReadOnly,
                        rowHeight: prismRowHeight,
                        action: { choosePrismCapability(capability.id) }
                    )

                    if index < snapshot.capabilities.count - 1 {
                        Rectangle()
                            .fill(commandHairline)
                            .frame(height: PPProPrismMetrics.dividerHeight)
                            .padding(.leading, 62)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.vertical, PPProPrismMetrics.verticalPadding)
        }
        .ppProCommandSurface(radius: 26, palette: palette, elevated: true, material: true)
    }

    private func prismRow(
        symbol: String,
        title: String,
        subtitle: String,
        isSelected: Bool,
        badgeCount: Int,
        isReadOnly: Bool,
        rowHeight: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : palette.accentText)
                    .frame(width: 36, height: 36)
                    .background(
                        isSelected ? palette.accent : palette.accentSoft,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(PPProType.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(PPProType.regular(11, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if isReadOnly {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                } else if badgeCount > 0 {
                    Text(badgeCount, format: .number)
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .foregroundStyle(palette.accentText)
                        .monospacedDigit()
                        .frame(minWidth: 28, minHeight: 24)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var commandComposition: some View {
        if usesWideComposition {
            HStack(alignment: .top, spacing: PPProCommandRhythm.groupGap) {
                VStack(spacing: 0) {
                    decisionSpine
                    if !snapshot.isOperationalLoading || !store.visibleSignals.isEmpty {
                        operationHorizon
                            .padding(.top, PPProCommandRhythm.groupGap)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)

                capabilityLane
                    .frame(maxWidth: 420, alignment: .top)
            }
        } else {
            VStack(spacing: 0) {
                decisionSpine
                if !snapshot.isOperationalLoading || !store.visibleSignals.isEmpty {
                    operationHorizon
                        .padding(.top, PPProCommandRhythm.groupGap)
                }
                capabilityLane
                    .padding(.top, PPProCommandRhythm.sectionGap)
            }
        }
    }

    private var commandLoadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(palette.accentText)
                .controlSize(.large)
            Text(localized("Loading"))
                .font(PPProType.medium(15, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .accessibilityElement(children: .combine)
    }

    private var decisionSpine: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("PulseCommand_Workspace_Eyebrow"))
                        .font(PPProType.medium(11, relativeTo: .caption))
                        .foregroundStyle(palette.accentText)
                    Text(selectedCapabilityTitle)
                        .font(PPProType.bold(22, relativeTo: .title2))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                VStack(alignment: .trailing, spacing: 0) {
                    Text(snapshot.isOperationalLoading && store.visibleSignals.isEmpty ? "—" : "\(scopeActionCount)")
                        .font(PPProType.bold(32, relativeTo: .largeTitle))
                        .foregroundStyle(palette.text)
                        .monospacedDigit()
                    Text(pulseState)
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Rectangle()
                .fill(commandHairline)
                .frame(height: 1)
                .accessibilityHidden(true)

            if snapshot.isOperationalLoading {
                operationalLoadingCommand

                if !store.visibleSignals.isEmpty {
                    Rectangle()
                        .fill(commandHairline)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                    visibleSignalRows
                }
            } else {
                if snapshot.isOperationalDegraded {
                    operationalDegradedCommand

                    if !store.visibleSignals.isEmpty {
                        Rectangle()
                            .fill(commandHairline)
                            .frame(height: 1)
                            .accessibilityHidden(true)
                    }
                }

                if !store.visibleSignals.isEmpty {
                    visibleSignalRows
                } else if !snapshot.isOperationalDegraded {
                    allClearCommand
                }
            }
        }
        .ppProCommandSurface(radius: 24, palette: palette, elevated: true)
    }

    private var operationalLoadingCommand: some View {
        HStack(alignment: .center, spacing: 13) {
            ProgressView()
                .tint(palette.accentText)
                .controlSize(.regular)
                .frame(width: 40, height: 40)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(localized("PulseCommand_LoadingOperational"))
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                Text(localized("PulseCommand_LoadingOperationalSubtitle"))
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var operationalDegradedCommand: some View {
        if snapshot.canRetryOperationalData {
            Button { activate("__retryCommandData") } label: {
                operationalDegradedLabel
                    .contentShape(Rectangle())
            }
            .buttonStyle(PPProCommandPressStyle())
            .accessibilityLabel(localized("PulseCommand_DegradedTitle"))
            .accessibilityValue(localized("PulseCommand_DegradedSubtitle"))
            .accessibilityHint(localized("PulseCommand_Retry"))
        } else {
            operationalDegradedLabel
                .accessibilityElement(children: .combine)
        }
    }

    private var operationalDegradedLabel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accentText)
                Text(localized("PulseCommand_DegradedTitle"))
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .foregroundStyle(palette.text)
            }

            Text(localized("PulseCommand_DegradedSubtitle"))
                .font(PPProType.regular(12, relativeTo: .caption))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if snapshot.canRetryOperationalData {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text(localized("PulseCommand_Retry"))
                        .font(PPProType.bold(12, relativeTo: .caption))
                }
                .foregroundStyle(palette.accentText)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(palette.accentSoft)
    }

    @ViewBuilder
    private var visibleSignalRows: some View {
        if let primary = store.visibleSignals.first {
            primarySignalRow(primary)

            ForEach(Array(store.visibleSignals.dropFirst())) { signal in
                Rectangle()
                    .fill(commandHairline)
                    .frame(height: 1)
                    .padding(.leading, 64)
                    .accessibilityHidden(true)
                secondarySignalRow(signal)
            }
        }
    }

    private func primarySignalRow(_ signal: PPProCommandSignal) -> some View {
        Button { focusSignal(signal) } label: {
            HStack(alignment: .center, spacing: 13) {
                PPProSignalIcon(signal: signal, palette: palette)
                    .matchedGeometryEffect(
                        id: reduceMotion ? "pulse-\(signal.id)" : "signal-\(signal.id)",
                        in: focusNamespace
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(localized("PulseCommand_PriorityNow"))
                        .font(PPProType.medium(10, relativeTo: .caption2))
                        .foregroundStyle(palette.accentText)
                    Text(signal.title)
                        .font(PPProType.bold(17, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(signal.subtitle)
                        .font(PPProType.regular(12, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                signalTrailingMetric(signal, prominent: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            .background(palette.accentSoft)
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(signal.title)
        .accessibilityValue(signalAccessibilityValue(signal, isPrimary: true))
        .accessibilityHint(localized("PulseCommand_OpenFocusHint"))
    }

    private func secondarySignalRow(_ signal: PPProCommandSignal) -> some View {
        Button { focusSignal(signal) } label: {
            HStack(alignment: .center, spacing: 13) {
                PPProSignalIcon(signal: signal, palette: palette)
                    .matchedGeometryEffect(
                        id: reduceMotion ? "pulse-\(signal.id)" : "signal-\(signal.id)",
                        in: focusNamespace
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(signal.title)
                        .font(PPProType.medium(15, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                    Text(signal.subtitle)
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                signalTrailingMetric(signal, prominent: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(signal.title)
        .accessibilityValue(signalAccessibilityValue(signal, isPrimary: false))
        .accessibilityHint(localized("PulseCommand_OpenFocusHint"))
    }

    private func signalTrailingMetric(_ signal: PPProCommandSignal, prominent: Bool) -> some View {
        HStack(spacing: 8) {
            if signal.badgeCount > 0 {
                Text(signal.badgeCount > 99 ? "99+" : "\(signal.badgeCount)")
                    .font(PPProType.bold(prominent ? 14 : 12, relativeTo: .caption))
                    .foregroundStyle(palette.accentText)
                    .monospacedDigit()
                    .frame(minWidth: prominent ? 34 : 28, minHeight: prominent ? 34 : 28)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }

            Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.secondary)
        }
    }

    @ViewBuilder
    private var allClearCommand: some View {
        if let capability = store.selectedCapability ?? snapshot.capabilities.first {
            Button { activate(capability.routeTag) } label: {
                HStack(spacing: 13) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 40, height: 40)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(localized("PulseCommand_NoPendingDecisions"))
                            .font(PPProType.bold(16, relativeTo: .headline))
                            .foregroundStyle(palette.text)
                        Text(capability.title)
                            .font(PPProType.regular(12, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.accentText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(PPProCommandPressStyle())
            .accessibilityLabel(localized("PulseCommand_NoPendingDecisions"))
            .accessibilityValue(capability.title)
            .accessibilityHint(localized("PulseCommand_OpenExecutionWorkspace"))
        } else {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 40, height: 40)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text(localized("StatusNoPartnerAccess"))
                    .font(PPProType.regular(14, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .accessibilityElement(children: .combine)
        }
    }

    private var operationHorizon: some View {
        operationHorizonContent
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(commandHairline, lineWidth: commandHairlineWidth)
        }
    }

    @ViewBuilder
    private var operationHorizonContent: some View {
        if sizeCategory.isAccessibilityCategory {
            VStack(spacing: 0) {
                horizonMetric(value: "\(snapshot.workspaceCount)", title: localized("DashboardHero_Metric_Workspaces"))
                horizonDivider
                horizonMetric(value: "\(snapshot.signals.count)", title: localized("PulseCommand_LiveSignal"))
                horizonDivider
                horizonMetric(value: "\(snapshot.inboxUnreadCount + snapshot.supportUnreadCount)", title: localized("Unread"))
            }
        } else {
            HStack(spacing: 14) {
                horizonMetric(value: "\(snapshot.workspaceCount)", title: localized("DashboardHero_Metric_Workspaces"))
                horizonMetric(value: "\(snapshot.signals.count)", title: localized("PulseCommand_LiveSignal"))
                horizonMetric(value: "\(snapshot.inboxUnreadCount + snapshot.supportUnreadCount)", title: localized("Unread"))
            }
        }
    }

    private var horizonDivider: some View {
        Rectangle()
            .fill(commandHairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func horizonMetric(value: String, title: String) -> some View {
        if sizeCategory.isAccessibilityCategory {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(PPProType.regular(15, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 12)

                Text(value)
                    .font(PPProType.bold(22, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                    .monospacedDigit()
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title)
            .accessibilityValue(value)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(PPProType.bold(20, relativeTo: .title3))
                    .foregroundStyle(palette.text)
                    .monospacedDigit()
                Text(title)
                    .font(PPProType.regular(10, relativeTo: .caption2))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
    }

    @ViewBuilder
    private var capabilityLane: some View {
        if !snapshot.capabilities.isEmpty {
            VStack(alignment: .leading, spacing: PPProCommandRhythm.innerGap) {
                HStack {
                    Text(localized("PulseCommand_EnabledCapabilities"))
                        .font(PPProType.bold(15, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Spacer()
                    Text(snapshot.workspaceCount, format: .number)
                        .font(PPProType.medium(12))
                        .foregroundStyle(palette.secondary)
                }

                // Priority Fulfillment Card
                VStack(alignment: .leading, spacing: 14) {
                    // Top Row
                    HStack(alignment: .center, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .fill(Color(red: 0.306, green: 0.529, blue: 0.549))
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .frame(width: 54, height: 54)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(localized("PriorityFulfillmentEyebrow"))
                                .font(PPProType.bold(12.5))
                                .foregroundColor(Color(red: 0.306, green: 0.529, blue: 0.549))
                            Text(localized("Fulfillment_Title"))
                                .font(PPProType.bold(20))
                                .foregroundColor(palette.text)
                        }

                        Spacer()

                        Text("جديد")
                            .font(PPProType.bold(13))
                            .foregroundColor(Color(red: 0.306, green: 0.529, blue: 0.549))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Color(red: 0.83, green: 0.90, blue: 0.91).opacity(colorScheme == .dark ? 0.35 : 1.0), in: Capsule())
                    }

                    // Subtitle
                    Text(localized("PriorityFulfillmentSubtitle"))
                        .font(PPProType.medium(14))
                        .foregroundColor(palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    // Action Button
                    Button {
                        activate("fulfillmentOrders")
                    } label: {
                        HStack {
                            Text(localized("ReviewFulfillment"))
                                .font(PPProType.bold(15.5))
                                .foregroundColor(.white)
                            Spacer()
                            Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Color(red: 0.306, green: 0.529, blue: 0.549), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }
                    .buttonStyle(PPProCommandPressStyle())
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(colorScheme == .dark ? Color(red: 0.125, green: 0.176, blue: 0.192) : Color(red: 0.894, green: 0.937, blue: 0.941))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(colorScheme == .dark ? Color(red: 0.20, green: 0.28, blue: 0.30) : Color(red: 0.81, green: 0.88, blue: 0.89), lineWidth: 1)
                )

                VStack(spacing: 0) {
                    ForEach(Array(snapshot.capabilities.enumerated()), id: \.element.id) { index, capability in
                        Button { activate(capability.routeTag) } label: {
                            HStack(alignment: .center, spacing: 12) {
                                Image(systemName: capability.symbolName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(palette.accentText)
                                    .frame(width: 36, height: 36)
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(capability.title)
                                        .font(PPProType.bold(15, relativeTo: .subheadline))
                                        .foregroundStyle(palette.text)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(capability.subtitle)
                                        .font(PPProType.regular(11, relativeTo: .caption))
                                        .foregroundStyle(palette.secondary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 8)

                                if capability.isReadOnly {
                                    Image(systemName: "eye.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.secondary)
                                } else if capability.actionCount > 0 {
                                    Text(capability.actionCount, format: .number)
                                        .font(PPProType.bold(12, relativeTo: .caption))
                                        .foregroundStyle(palette.accentText)
                                        .monospacedDigit()
                                        .frame(minWidth: 28, minHeight: 28)
                                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(palette.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .frame(minHeight: 58)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PPProCommandPressStyle())
                        .disabled(capability.routeTag.isEmpty)
                        .accessibilityLabel(capability.title)
                        .accessibilityValue(capabilityAccessibilityValue(capability))

                        if index < snapshot.capabilities.count - 1 {
                            Rectangle()
                                .fill(commandHairline)
                                .frame(height: 1)
                                .padding(.leading, 62)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(commandHairline, lineWidth: commandHairlineWidth)
                }
            }
        }
    }

    private func capabilityAccessibilityValue(_ capability: PPProCommandCapability) -> String {
        if capability.isReadOnly {
            return localized("DeliveryCompany_DashboardShell_Status_ReadOnly")
        }
        return capability.actionCount > 0 ? "\(capability.actionCount)" : ""
    }

    private var commandDock: some View {
        commandDockContent
        .padding(6)
        .ppProCommandSurface(radius: 22, palette: palette, elevated: true, material: true)
    }

    @ViewBuilder
    private var commandDockContent: some View {
        if sizeCategory.isAccessibilityCategory {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    pulseDockButton
                    workDockButton
                }
                HStack(spacing: 6) {
                    notificationsDockButton
                    moreDockButton
                }
            }
        } else {
            HStack(spacing: 6) {
                pulseDockButton
                workDockButton
                notificationsDockButton
                moreDockButton
            }
        }
    }

    private var pulseDockButton: some View {
        dockButton(title: localized("PulseCommand_Dock_Pulse"), symbol: "pawprint.fill", active: true) {
            withAnimation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86)) {
                store.selectedCapabilityID = "all"
            }
        }
    }

    private var workDockButton: some View {
        dockButton(title: localized("PulseCommand_Dock_Work"), symbol: "bolt.fill", active: false) {
            if let signal = store.visibleSignals.first { focusSignal(signal) }
            else if let capability = store.selectedCapability ?? snapshot.capabilities.first { activate(capability.routeTag) }
        }
    }

    private var notificationsDockButton: some View {
        dockButton(
            title: localized("NotificationsTitle"),
            symbol: "bell.fill",
            active: false,
            badge: snapshot.inboxUnreadCount
        ) {
            activate("notificationsInbox")
        }
    }

    private var moreDockButton: some View {
        dockButton(title: localized("PulseCommand_Dock_More"), symbol: "ellipsis", active: false) {
            activate("__more")
        }
    }

    private func dockButton(
        title: String,
        symbol: String,
        active: Bool,
        badge: Int = 0,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 2) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                    Text(title)
                        .font(PPProType.medium(10, relativeTo: .caption2))
                        .lineLimit(sizeCategory.isAccessibilityCategory ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(active ? palette.accentText : palette.secondary)
                .frame(maxWidth: .infinity, minHeight: sizeCategory.isAccessibilityCategory ? 58 : 44)
                .background(active ? palette.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 15, style: .continuous))

                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minHeight: 16)
                        .background(palette.accent, in: Capsule())
                        .offset(x: 1, y: -2)
                }
            }
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(badge > 0 ? "\(badge)" : "")
    }

    private func focusLayer(_ signal: PPProCommandSignal) -> some View {
        PPProCommandFocusView(
            signal: signal,
            capabilityTitle: capabilityTitle(for: signal),
            actionTarget: signal.actionTarget,
            isRTL: isRTL,
            palette: palette,
            reduceMotion: reduceMotion,
            namespace: focusNamespace,
            onBack: dismissFocus,
            onExecute: {
                dismissFocus()
                onActionTarget(signal.actionTarget.makeDescriptor())
            },
            onOpenDetails: {
                dismissFocus()
                onActionTarget(signal.actionTarget.makeDetailsDescriptor())
            },
            onOpenWorkspace: {
                dismissFocus()
                onWorkspaceTarget(signal.actionTarget.makeWorkspaceDescriptor())
            },
            onQuickAction: { action in
                onActionTarget(signal.actionTarget.makeQuickActionDescriptor(action))
            }
        )
    }

    private func focusSignal(_ signal: PPProCommandSignal) {
        collapsePrism()
        withAnimation(reduceMotion ? nil : .spring(response: 0.50, dampingFraction: 0.86)) {
            store.focusedSignalID = signal.id
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func selectCapability(_ identifier: String) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.86)) {
            store.selectedCapabilityID = identifier
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func dismissFocus() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.88)) {
            store.focusedSignalID = nil
        }
    }

    private func activate(_ route: String) {
        guard !route.isEmpty else { return }
        onRoute(route)
    }

    private var selectedCapabilityTitle: String {
        if store.selectedCapabilityID == "all" {
            return localized("PulseCommand_AllCapabilities")
        }
        return store.selectedCapability?.title ?? localized("PulseCommand_AllCapabilities")
    }

    private var scopeSubtitle: String {
        if let capability = store.selectedCapability, !capability.subtitle.isEmpty {
            return capability.subtitle
        }
        return snapshot.roleSummary
    }

    private var pulseState: String {
        if snapshot.capabilities.isEmpty {
            return localized("StatusAccessDenied")
        }
        if snapshot.isOperationalLoading {
            return localized("PulseCommand_LoadingOperational")
        }
        if snapshot.isOperationalDegraded {
            return localized("PulseCommand_DegradedTitle")
        }
        if scopeActionCount > 0 {
            return localized("DashboardHero_Status_Action")
        }
        return snapshot.workspaceCount > 1
            ? localized("DashboardHero_Status_MultiWorkspace")
            : localized("DashboardHero_Status_Live")
    }

    private var avatarInitials: String {
        let words = snapshot.displayName
            .split(separator: " ")
            .prefix(2)
        let result = words.compactMap(\.first).map(String.init).joined()
        return result.isEmpty ? "PP" : result.uppercased()
    }

    private func capabilityTitle(for signal: PPProCommandSignal) -> String {
        guard let id = signal.capabilityIDs.first,
              let capability = snapshot.capabilities.first(where: { $0.id == id }) else {
            return snapshot.workspaceEyebrow
        }
        return capability.title
    }

    private func signalAccessibilityValue(_ signal: PPProCommandSignal, isPrimary: Bool) -> String {
        var components: [String] = []
        if isPrimary {
            components.append(localized("PulseCommand_PriorityNow"))
        }
        if signal.isUnseen {
            components.append(localized("New"))
        }
        if !signal.subtitle.isEmpty {
            components.append(signal.subtitle)
        }
        if signal.badgeCount > 0 {
            components.append(String(
                format: localized("PulseCommand_CountFormat"),
                "\(signal.badgeCount)"
            ))
        }
        return components.joined(separator: isRTL ? "، " : ", ")
    }

    private func localized(_ key: String) -> String {
        Language.get(key, alter: nil)
    }
}

struct PPProSignalIcon: View {
    let signal: PPProCommandSignal
    let palette: PPProPalette

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: signal.symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(signal.priority == .critical ? Color.white : palette.accentText)
                .frame(width: 36, height: 36)
                .background(
                    signal.priority == .critical ? palette.accent : palette.accentSoft,
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )

            if signal.isUnseen {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 7, height: 7)
                    .overlay { Circle().stroke(Color.white.opacity(0.75), lineWidth: 1) }
                    .offset(x: 2, y: -2)
            }
        }
        .accessibilityHidden(true)
    }
}

struct PPProCommandFocusView: View {
    let signal: PPProCommandSignal
    let capabilityTitle: String
    let actionTarget: PPProCommandActionTarget
    let isRTL: Bool
    let palette: PPProPalette
    let reduceMotion: Bool
    let namespace: Namespace.ID
    let onBack: () -> Void
    let onExecute: () -> Void
    let onOpenDetails: () -> Void
    let onOpenWorkspace: () -> Void
    let onQuickAction: (PPProCommandQuickAction) -> Void

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.sizeCategory) private var sizeCategory
    @AccessibilityFocusState private var isHeadingFocused: Bool

    private var focusHairline: Color {
        colorSchemeContrast == .increased ? palette.secondary.opacity(0.62) : palette.hairline
    }

    private var focusHairlineWidth: CGFloat {
        colorSchemeContrast == .increased ? 1.2 : 0.8
    }

    /// At accessibility text sizes the action zone stops competing for one line
    /// and stacks instead, so neither the CTA nor the overflow control truncates.
    private var usesAccessibilityLayout: Bool { sizeCategory.isAccessibilityCategory }

    /// Every current primary Focus CTA is navigation into an existing, revalidated
    /// UIKit workflow. The true transition controls remain in those workflows.
    private var hasFullWorkspaceNavigation: Bool {
        !actionTarget.workspaceActionTitle.isEmpty && !actionTarget.workspaceRouteTag.isEmpty
    }

    /// The persistent bottom dock owns workspace navigation; the overflow keeps
    /// only target details and guarded/destructive secondary actions.
    private var hasOverflowActions: Bool {
        actionTarget.hasDetailsNavigation || !actionTarget.quickActions.isEmpty
    }

    private var workspacePrompt: String {
        switch signal.id {
        case "notifications": return localized("PulseCommand_AllNotificationsPrompt")
        case "fulfillment": return localized("PulseCommand_AllFulfillmentPrompt")
        case "delivery": return localized("PulseCommand_AllDeliveriesPrompt")
        case "deliveryCompany": return localized("PulseCommand_AllCompanyDeliveriesPrompt")
        case "supportChats": return localized("PulseCommand_AllSupportChatsPrompt")
        case "expiringDocs": return localized("PulseCommand_AllExpiringDocsPrompt")
        case "stockAlerts": return localized("PulseCommand_AllStockAlertsPrompt")
        default: return localized("PulseCommand_AllWorkspacePrompt")
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Button(action: onBack) {
                            Image(systemName: isRTL ? "chevron.right" : "chevron.left")
                                .font(.system(size: PPProGlyph.medium, weight: .bold))
                                .foregroundStyle(palette.text)
                                .frame(width: 44, height: 44)
                                .ppProCommandSurface(radius: 22, palette: palette, elevated: true)
                        }
                        .buttonStyle(PPProCommandPressStyle())
                        .accessibilityLabel(localized("PulseCommand_Back"))

                        Spacer(minLength: 0)

                        VStack(spacing: 0) {
                            Text(localized("PulseCommand_CommandFocus"))
                                .font(PPProType.bold(9, relativeTo: .caption2))
                                .tracking(isRTL ? 0 : 0.8)
                                .foregroundStyle(palette.secondary)
                            Text(capabilityTitle)
                                .font(PPProType.medium(13, relativeTo: .subheadline))
                                .foregroundStyle(palette.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .accessibilityElement(children: .combine)

                        Spacer(minLength: 0)

                        // Balances the back control so the eyebrow stays optically
                        // centred, and carries the count when there is one.
                        Group {
                            if signal.badgeCount > 0 {
                                Text(signal.badgeCount > 99 ? "99+" : "\(signal.badgeCount)")
                                    .font(PPProType.bold(13, relativeTo: .subheadline))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 8)
                                    .frame(minWidth: 44, minHeight: 30)
                                    .background(Capsule().fill(palette.accent))
                                    .accessibilityLabel(String(
                                        format: localized("PulseCommand_CountFormat"),
                                        "\(signal.badgeCount)"
                                    ))
                            } else {
                                Color.clear.frame(width: 44, height: 1)
                            }
                        }
                    }

                    focusHero
                        .padding(.top, PPProPulseRhythm.spineGap)

                    if !actionTarget.detailRows.isEmpty {
                        focusDetails
                            .padding(.top, PPProPulseRhythm.stackGap)
                    }

                    actionZone
                        .padding(.top, PPProPulseRhythm.spineGap)
                }
                .padding(.horizontal, PPProPulseRhythm.screenMargin)
                .padding(.top, 4)
                .padding(.bottom, 36)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }

        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            focusWorkspaceDock
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .onAppear {
            isHeadingFocused = true
        }
    }

    /// Hero: rank, capability, title and subtitle. The priority beacon replaces
    /// the flat icon so the focused item carries the same rank encoding as the
    /// stage it came from.
    private var focusHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 11) {
                PPProPriorityBeacon(
                    priority: signal.priority,
                    symbol: signal.symbolName,
                    // Same emphasis rule as the stage this was opened from, so a
                    // focused item does not change rank on the way in.
                    emphatic: PPProPulseScope.isActionable(signal),
                    palette: palette
                )
                .matchedGeometryEffect(id: "focus-\(signal.id)", in: namespace)

                VStack(alignment: .leading, spacing: 2) {
                    if !capabilityTitle.isEmpty {
                        Text(capabilityTitle)
                            .font(PPProType.medium(12, relativeTo: .caption))
                            .foregroundStyle(palette.accentText)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        Text(localized("PulseCommand_PriorityNow"))
                            .font(PPProType.bold(10, relativeTo: .caption2))
                            .tracking(isRTL ? 0 : 0.6)
                            .foregroundStyle(signal.priority.tint(palette))
                        if signal.isUnseen {
                            Text(localized("New"))
                                .font(PPProType.bold(10, relativeTo: .caption2))
                                .foregroundStyle(palette.accentText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.accentSoft))
                        }
                    }
                }

                Spacer(minLength: 0)
            }

            Text(signal.title)
                .font(PPProType.bold(30, relativeTo: .largeTitle))
                .foregroundStyle(palette.text)
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 15)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isHeadingFocused)

            if !signal.subtitle.isEmpty {
                Text(signal.subtitle)
                    .font(PPProType.regular(15, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                .stroke(focusHairline, lineWidth: focusHairlineWidth)
        }
        .overlay(alignment: .leading) {
            // Same rank edge vocabulary as the queue: rank is felt, not read.
            Capsule()
                .fill(signal.priority.tint(palette))
                .frame(width: signal.priority.edgeWidth)
                .padding(.vertical, 20)
        }
        .shadow(color: palette.shadow, radius: 22, x: 0, y: 12)
    }

    /// Action zone. The CTA keeps its 56pt target and reflows above the overflow
    /// control at accessibility sizes instead of compressing beside it.
    @ViewBuilder
    private var actionZone: some View {
        if usesAccessibilityLayout {
            VStack(alignment: .leading, spacing: PPProPulseRhythm.stackGap) {
                primaryCTA
                if hasOverflowActions {
                    focusMoreMenu
                }
            }
        } else {
            HStack(spacing: 10) {
                primaryCTA
                if hasOverflowActions {
                    focusMoreMenu
                }
            }
        }
    }

    private var primaryCTA: some View {
        Button(action: onExecute) {
            HStack(spacing: 10) {
                Text(primaryActionTitle)
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .lineLimit(usesAccessibilityLayout ? 3 : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: actionTarget.isPrimaryActionPermitted
                    ? (isRTL ? "arrow.left" : "arrow.right")
                    : "lock.fill")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, usesAccessibilityLayout ? 14 : 0)
            .frame(minHeight: 56)
            .frame(maxWidth: usesAccessibilityLayout ? CGFloat.infinity : nil)
            .background(palette.accent, in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(!actionTarget.isPrimaryActionPermitted)
        .opacity(actionTarget.isPrimaryActionPermitted ? 1 : 0.48)
        .accessibilityLabel(primaryActionTitle)
        .accessibilityValue(actionTarget.isPrimaryActionPermitted ? "" : localized("StatusAccessDenied"))
        .accessibilityHint(localized("PulseCommand_NativeExecution_Subtitle"))
    }

    @ViewBuilder
    private var focusWorkspaceDock: some View {
        if hasFullWorkspaceNavigation {
            Button(action: onOpenWorkspace) {
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.system(size: PPProGlyph.medium, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: PPProGlyph.plateMedium, height: PPProGlyph.plateMedium)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: PPProRadius.chip, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(workspacePrompt)
                            .font(PPProType.medium(12, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                        Text(actionTarget.workspaceActionTitle)
                            .font(PPProType.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.text)
                            .lineLimit(usesAccessibilityLayout ? 2 : 1)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                        .font(.system(size: PPProGlyph.small, weight: .bold))
                        .foregroundStyle(palette.accentText)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, PPProPulseRhythm.screenMargin)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                .background(palette.surfaceElevated)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(focusHairline)
                        .frame(height: focusHairlineWidth)
                }
            }
            .buttonStyle(PPProCommandPressStyle())
            .accessibilityHint(actionTarget.workspaceActionTitle)
        }
    }

    private var focusDetails: some View {
        VStack(spacing: 0) {
            ForEach(actionTarget.detailRows) { detail in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: detail.symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: PPProGlyph.plateSmall, height: PPProGlyph.plateSmall)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: PPProRadius.chip, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(detail.title)
                            .font(PPProType.medium(11, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(detail.value)
                            .font(PPProType.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) {
                    if detail.id != actionTarget.detailRows.last?.id {
                        Rectangle()
                            .fill(focusHairline)
                            .frame(height: focusHairlineWidth)
                            .padding(.leading, usesAccessibilityLayout ? 16 : 58)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .background(palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                .stroke(focusHairline, lineWidth: focusHairlineWidth)
        }
    }

    private var focusMoreMenu: some View {
        Menu {
            if actionTarget.hasDetailsNavigation {
                Button(action: onOpenDetails) {
                    Label(
                        actionTarget.detailsActionTitle.isEmpty ? localized("PulseCommand_ViewDetails", fallback: "View details") : actionTarget.detailsActionTitle,
                        systemImage: "doc.text.magnifyingglass"
                    )
                }
            }

            if !actionTarget.quickActions.isEmpty {
                Divider()
                ForEach(actionTarget.quickActions) { action in
                    Button(role: action.isDestructive ? .destructive : nil) {
                        onQuickAction(action)
                    } label: {
                        Label(action.title, systemImage: action.symbolName)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .bold))
                if usesAccessibilityLayout {
                    Text(localized("PulseCommand_TargetActions"))
                        .font(PPProType.medium(15, relativeTo: .subheadline))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .foregroundStyle(palette.text)
            .padding(.horizontal, usesAccessibilityLayout ? 18 : 0)
            .frame(width: usesAccessibilityLayout ? nil : 56, height: 56)
            .frame(maxWidth: usesAccessibilityLayout ? CGFloat.infinity : nil, alignment: .leading)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .stroke(focusHairline, lineWidth: focusHairlineWidth)
            }
            .shadow(color: palette.shadow, radius: 10, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
        }
        .accessibilityLabel(localized("PulseCommand_TargetActions"))
    }

    private var primaryActionTitle: String {
        actionTarget.primaryActionTitle.isEmpty
            ? localized("PulseCommand_OpenExecutionWorkspace")
            : actionTarget.primaryActionTitle
    }

    private func localized(_ key: String, fallback: String? = nil) -> String {
        let text = Language.get(key, alter: nil)
        if text == key, let fallback = fallback {
            return fallback
        }
        return text ?? ""
    }
}

struct PPProAvatarView: View {
    let urlString: String
    let fallback: String

    var body: some View {
        ZStack {
            Circle().fill(Color(uiColor: UIColor.ppSurfaceOverlay))
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        PPPeekabooAvatar(name: fallback)
                    default:
                        fallbackView
                    }
                }
                .id(urlString)
            } else {
                fallbackView
            }
        }
        .clipShape(Circle())
    }

    private var fallbackView: some View {
        Text(fallback)
            .font(PPProType.bold(13))
            .foregroundStyle(Color(uiColor: UIColor.ppTextPrimary))
    }
}


// ═══════════════════════════════════════════════════════════════════════════
// MARK: - Pulse Redesign · Design System Scales
//
// The Pro target previously had no radius / motion / elevation / icon scale in
// Swift — those values were literals at ~100 call sites. These namespaces are
// the single Swift-side source for the redesigned surfaces. Colors still come
// from PPDesignTokens.h via PPProPalette, so there remains exactly one color
// authority.
// ═══════════════════════════════════════════════════════════════════════════

/// Continuous-curvature radius scale. Every radius in the redesign resolves here.
enum PPProRadius {
    static let chip: CGFloat = 11
    static let control: CGFloat = 14
    static let tile: CGFloat = 18
    static let card: CGFloat = 22
    static let stage: CGFloat = 28
    static let dock: CGFloat = 26
}

/// Vertical rhythm for the pulse spine. Extends PPProCommandRhythm rather than
/// competing with it: the existing sectionGap/groupGap/innerGap remain valid.
enum PPProPulseRhythm {
    static let spineGap: CGFloat = 18
    static let stackGap: CGFloat = 10
    static let hairInset: CGFloat = 14
    static let railGap: CGFloat = 10
    static let screenMargin: CGFloat = 18
}

/// Motion scale. All springs stay inside the established 0.80–0.90 damping band
/// so the redesign feels continuous with the login surface.
enum PPProMotion {
    static let press = Animation.easeOut(duration: 0.12)
    static let workspaceShift = Animation.spring(response: 0.38, dampingFraction: 0.84)
    static let lensSwap = Animation.spring(response: 0.40, dampingFraction: 0.86)
    static let dockMorph = Animation.spring(response: 0.38, dampingFraction: 0.84)
    static let stageChange = Animation.spring(response: 0.46, dampingFraction: 0.86)
    static let entrance = Animation.spring(response: 0.58, dampingFraction: 0.90)

    /// Staggered entrance delay, capped so a full queue never feels slow.
    static func entranceDelay(_ index: Int) -> Double {
        min(Double(index) * 0.045, 0.27)
    }
}

/// Glyph metrics, so icon weight/geometry is consistent rather than ad hoc.
enum PPProGlyph {
    static let micro: CGFloat = 10
    static let small: CGFloat = 12
    static let medium: CGFloat = 15
    static let large: CGFloat = 18

    static let plateSmall: CGFloat = 30
    static let plateMedium: CGFloat = 38
    static let plateLarge: CGFloat = 46
}

// MARK: - Priority semantics

extension PPProCommandPriority {
    /// Ranked accent. `.elevated` is the highest rank any Objective-C signal
    /// builder actually emits today (`pp_commandSignalWithIdentifier:` clamps to
    /// 0…2, but no builder passes 2), so `.elevated` — not `.critical` — has to
    /// be the one that reads as *the* decision. Binding the strongest treatment
    /// to `.critical` made the strong branch unreachable.
    func tint(_ palette: PPProPalette) -> Color {
        switch self {
        case .critical, .elevated: return palette.accent
        default: return palette.accentText.opacity(0.55)
        }
    }

    /// Whether this rank earns the emphatic plate/edge treatment. `.critical`
    /// stays included so a future builder that emits 2 is already handled.
    var isEmphatic: Bool { self != .normal }

    /// Width of the rank edge. The former 2/3/4 scale put a single point between
    /// adjacent ranks, which is not a perceptible difference on a 34–40pt edge —
    /// "rank is felt, not read" only works if the delta is visible.
    var edgeWidth: CGFloat {
        switch self {
        case .critical: return 7
        case .elevated: return 5
        default: return 3
        }
    }
}

// MARK: - Derived pulse scope

/// The single derived model behind every region of the Pulse shell.
///
/// The previous shell computed its regions independently and they disagreed:
/// `PPProVitalsStrip` was handed `snapshot.signals.count` (unfiltered) while the
/// queue rendered `store.visibleSignals` (lens-filtered), and
/// `PPProCapabilityActionBoard` was handed `snapshot.capabilities` and
/// `snapshot.signals` — both unfiltered — so the lens rail visibly changed the
/// queue while silently doing nothing to the board or the counts. Deriving all
/// of it once, here, makes that class of disagreement unrepresentable.
///
/// Nothing is authorized, filtered for permission, or routed here.
/// `capabilities`, `signals`, `routeTag`, `isConcreteTarget` and
/// `isPrimaryActionPermitted` all arrive already decided by Objective-C, and the
/// lens remains local presentation state that never fetches.
struct PPProPulseScope {

    /// How much urgency the snapshot actually justifies.
    ///
    /// The legacy stage rendered `PulseCommand_PriorityNow`, a glowing accent
    /// dot and a full accent-gradient CTA *unconditionally* — so an account whose
    /// only signal was unread notifications (`priority = 0`, no concrete target)
    /// was shown the most alarming chrome the design system owns. Tier is derived
    /// from the target the server produced, so the chrome can no longer overstate
    /// the data.
    enum Tier: Equatable {
        /// At least one in-scope signal carries a concrete, server-permitted
        /// primary action. This is the only tier that earns full accent.
        case act
        /// Signals exist, but none is a concrete permitted action — this is
        /// reading, not deciding.
        case review
        /// Nothing in scope.
        case clear
    }

    let lensID: String
    let lens: PPProCommandCapability?
    /// Lens-scoped signals, in the store's established rank order.
    let signals: [PPProCommandSignal]
    /// The signal the stage renders. For `.act` this is the highest-ranked
    /// *actionable* signal, so the stage's CTA is always a real one.
    let leadSignal: PPProCommandSignal?
    /// Everything below the stage.
    let ledger: [PPProCommandSignal]
    let tier: Tier
    let workspaceCount: Int
    let unreadCount: Int
    /// Denominator for the ledger's proportional meter. Never zero.
    let peakBadge: Int
    /// Capabilities holding pending work, promoted out of the grid.
    let activeCapabilities: [PPProCommandCapability]
    /// Idle doors, collapsed into a quiet grid.
    let idleCapabilities: [PPProCommandCapability]

    var isScoped: Bool { lensID != "all" }
    var lensTitle: String? {
        lensID == PPProWorkspaceLens.deliveryID ? Language.get("DeliverySection", alter: nil) : lens?.title
    }
    var hasCapabilities: Bool { !activeCapabilities.isEmpty || !idleCapabilities.isEmpty }
    var capabilityCount: Int { activeCapabilities.count + idleCapabilities.count }

    /// - Parameter scopedSignals: `PPProCommandCenterStore.visibleSignals`, which
    ///   already applies the lens and the established sort. Passing it in rather
    ///   than re-deriving it keeps the store the one owner of both rules —
    ///   including the invariant that a signal with empty `capabilityIDs`
    ///   (notifications, support chats) stays visible under every lens.
    init(
        snapshot: PPProCommandCenterSnapshot,
        lensID: String,
        scopedSignals: [PPProCommandSignal]
    ) {
        self.lensID = lensID
        self.lens = snapshot.capabilities.first { $0.id == lensID }
        self.signals = scopedSignals
        self.workspaceCount = snapshot.workspaceCount
        self.unreadCount = snapshot.inboxUnreadCount + snapshot.supportUnreadCount
        self.peakBadge = max(scopedSignals.map(\.badgeCount).max() ?? 1, 1)

        // Tier and lead are decided together so the stage can never present a
        // CTA the server did not mark concrete and permitted.
        let actionable = scopedSignals.filter { Self.isActionable($0) }
        if scopedSignals.isEmpty {
            self.tier = .clear
            self.leadSignal = nil
        } else if let first = actionable.first {
            self.tier = .act
            self.leadSignal = first
        } else {
            self.tier = .review
            self.leadSignal = scopedSignals.first
        }

        let leadID = self.leadSignal?.id
        self.ledger = scopedSignals.filter { $0.id != leadID }

        // Work ownership stays capability-bound. The selected lens filters the
        // displayed doors; their weights still come from the authoritative snapshot.
        func ownedWeight(_ capability: PPProCommandCapability) -> Int {
            snapshot.signals
                .filter { $0.capabilityIDs.contains(capability.id) }
                .reduce(0) { $0 + max($1.badgeCount, 1) }
        }

        var active: [PPProCommandCapability] = []
        var idle: [PPProCommandCapability] = []
        let visibleIDs = PPProWorkspaceLens.capabilityIDs(for: lensID, in: snapshot)
        for capability in snapshot.capabilities where visibleIDs.contains(capability.id) {
            // The focused capability is always promoted, so choosing a lens has
            // a visible effect on this band instead of none.
            if capability.actionCount > 0 || ownedWeight(capability) > 0 || capability.id == lensID {
                active.append(capability)
            } else {
                idle.append(capability)
            }
        }

        self.activeCapabilities = active.sorted { lhs, rhs in
            if (lhs.id == lensID) != (rhs.id == lensID) { return lhs.id == lensID }
            let lw = ownedWeight(lhs), rw = ownedWeight(rhs)
            if lw != rw { return lw > rw }
            if lhs.actionCount != rhs.actionCount { return lhs.actionCount > rhs.actionCount }
            if lhs.isReadOnly != rhs.isReadOnly { return !lhs.isReadOnly }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        self.idleCapabilities = idle
    }

    /// A signal is actionable only when Objective-C resolved a concrete target,
    /// marked its primary action permitted, and supplied a title for it.
    static func isActionable(_ signal: PPProCommandSignal) -> Bool {
        let target = signal.actionTarget
        return target.isConcreteTarget
            && target.isPrimaryActionPermitted
            && !target.primaryActionTitle.isEmpty
    }

    /// Fraction of the scope's peak this signal represents, for the ledger meter.
    func meterFraction(_ signal: PPProCommandSignal) -> CGFloat {
        guard signal.badgeCount > 0 else { return 0 }
        return min(max(CGFloat(signal.badgeCount) / CGFloat(peakBadge), 0.18), 1.0)
    }

    func capabilityTitle(for signal: PPProCommandSignal, in snapshot: PPProCommandCenterSnapshot) -> String {
        guard let first = signal.capabilityIDs.first else { return "" }
        return snapshot.capabilities.first { $0.id == first }?.title ?? ""
    }
}

// MARK: - Capability Theme (Domain Semantic Palette)

enum PPProCapabilityTheme {
    static func resolve(for capability: PPProCommandCapability, isDark: Bool) -> (accent: Color, soft: Color, gradient: [Color]) {
        let key = (capability.id + " " + capability.title).lowercased()
        let symbol = capability.symbolName.lowercased()
        let softAlpha: Double = isDark ? 0.22 : 0.12

        if key.contains("pharmacy") || key.contains("صيدلي") || symbol.contains("cross") || symbol.contains("pills") {
            let c = Color(uiColor: UIColor.ppSuccess)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else if key.contains("deliver") || key.contains("توصيل") || symbol.contains("box") || symbol.contains("shipping") || symbol.contains("truck") {
            let c = Color(uiColor: UIColor.ppWarning)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else if key.contains("vet") || key.contains("بيطري") || symbol.contains("stethoscope") {
            let c = Color(uiColor: UIColor.ppInfo)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else if key.contains("service") || key.contains("خدم") || symbol.contains("scissors") || symbol.contains("wrench") {
            let c = Color(uiColor: UIColor.ppQuickActionServices)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else if key.contains("adopt") || key.contains("تبني") || symbol.contains("paw") || symbol.contains("heart") {
            let c = Color(uiColor: UIColor.ppAdoptionAccent)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else if key.contains("product") || key.contains("منتج") || symbol.contains("bag") || symbol.contains("cart") {
            let c = Color(uiColor: UIColor.ppQuickActionShopping)
            return (c, c.opacity(softAlpha), [c, c.opacity(isDark ? 0.78 : 0.86)])
        } else {
            let c = Color(uiColor: UIColor.ppPrimary)
            return (c, c.opacity(softAlpha), [c, Color(uiColor: UIColor.ppPressedAction)])
        }
    }
}

// MARK: - Home readout

/// Snapshot totals remain global; the update count follows the current Home scope.
private struct PPProVitalsStrip: View {
    let workspaceCount: Int
    let signalCount: Int
    let unreadCount: Int
    let isScoped: Bool
    let palette: PPProPalette

    @Environment(\.sizeCategory) private var sizeCategory

    var body: some View {
        Group {
            if sizeCategory.isAccessibilityCategory {
                VStack(spacing: 12) {
                    reading(workspaceCount, label: Language.get("DashboardHero_Metric_Workspaces", alter: nil))
                    reading(signalCount, label: updateLabel)
                    reading(unreadCount, label: Language.get("Unread", alter: nil))
                }
            } else {
                HStack(spacing: 12) {
                    reading(workspaceCount, label: Language.get("DashboardHero_Metric_Workspaces", alter: nil))
                    separator
                    reading(signalCount, label: updateLabel)
                    separator
                    reading(unreadCount, label: Language.get("Unread", alter: nil))
                }
            }
        }
    }

    private var updateLabel: String {
        Language.get(isScoped ? "ProHome_UpdatesInView" : "ProHome_Updates", alter: nil)
    }

    private var separator: some View {
        Rectangle().fill(palette.hairline).frame(width: 1, height: 20)
            .accessibilityHidden(true)
    }

    private func reading(_ value: Int, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if sizeCategory.isAccessibilityCategory {
                Text(label).font(PPProType.regular(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                Spacer(minLength: 12)
            }
            Text(value, format: .number)
                .font(PPProType.bold(20, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(palette.text)
            if !sizeCategory.isAccessibilityCategory {
                Text(label).font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Text(value, format: .number))
    }
}

/// Touch feedback stays bound to the button's pressed state, so cancellation
/// and rapid taps never leave a delayed animation or a second selection owner.
public struct PPProHomeControlStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion && scenePhase == .active ? 0.97 : 1)
            .animation(reduceMotion || scenePhase != .active ? nil : .easeOut(duration: 0.12),
                       value: configuration.isPressed)
    }
}

// MARK: - Home workspace focus

/// A lens changes only what is in focus. Every destination still comes from
/// the current account's capability descriptors, including the two fleet roles.
private struct PPProHomeFocus {
    let primary: PPProCommandCapability?
    let nextActions: [PPProCommandCapability]
    let workspaceSignals: [PPProCommandSignal]
    let accountSignals: [PPProCommandSignal]

    init(snapshot: PPProCommandCenterSnapshot, selectedID: String, driverRoute: String?,
         visibleSignals: [PPProCommandSignal]) {
        let ids = PPProWorkspaceLens.capabilityIDs(for: selectedID, in: snapshot)
        let choices = snapshot.capabilities.filter { ids.contains($0.id) && !$0.routeTag.isEmpty }
        // A driver-only account can arrive with id "deliveryCompany". Route
        // identity is the distinction between personal and dispatch work.
        let driver = driverRoute.flatMap { route in choices.first { $0.routeTag == route } }
        // An explicit destination wins within a grouped workspace. Choosing
        // All or Delivery from the picker still defaults to personal work.
        let first = choices.first { $0.id == selectedID } ?? driver ?? choices.first
        primary = first
        // Preserve the dashboard's order. The selected lens scopes work
        // signals while the list still offers every other authorized route.
        var seen = Set<String>()
        nextActions = snapshot.capabilities.filter {
            !$0.routeTag.isEmpty && $0.routeTag != first?.routeTag && seen.insert($0.routeTag).inserted
        }
        accountSignals = visibleSignals.filter { $0.capabilityIDs.isEmpty }
        workspaceSignals = visibleSignals.filter { !$0.capabilityIDs.isEmpty }
    }
}

private enum PPProHomeLabel {
    static func title(_ id: String, fallback: String) -> String {
        let key: String
        switch id {
        case "fulfillment": key = "ProHomeFocus_Orders"
        case "marketplace": key = "ProHomeFocus_Products"
        case "pharmacy": key = "ProHomeFocus_Pharmacy"
        case "services": key = "ProHomeFocus_Services"
        case "veterinary": key = "ProHomeFocus_Veterinary"
        case "adoption": key = "ProHomeFocus_Adoption"
        default: return fallback
        }
        return Language.get(key, alter: nil)
    }

    static func symbol(_ id: String, fallback: String) -> String {
        switch id {
        case "fulfillment": return "shippingbox"
        case "marketplace": return "bag"
        case "pharmacy": return "pills"
        case "services": return "scissors"
        case "veterinary": return "stethoscope"
        case "adoption": return "heart"
        case PPProWorkspaceLens.deliveryID, "deliveryCompany": return "truck.box"
        default: return fallback
        }
    }

    static func count(_ number: Int) -> String {
        number.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode())))
    }
}

/// The title and subtitle share one destination. The row below the divider
/// stays independent so a driver can inspect status without opening a route.
struct PPProNowCard<Detail: View>: View {
    let context: String
    let symbol: String
    let title: String
    let subtitle: String
    let openLabel: String
    let identifier: String
    let openDisabled: Bool
    let onOpen: () -> Void
    @ViewBuilder let detail: () -> Detail

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var palette: PPProPalette { .resolve(scheme) }
    private var secondaryInk: Color { contrast == .increased ? palette.text : palette.secondary }

    // Match the preview tint in both appearances. Keep normal text on
    // the semantic ink colors and reserve solid rose for the open action.
    private var tint: Color {
        scheme == .dark ? Color(red: 0.224, green: 0.129, blue: 0.169)
                        : Color(red: 0.976, green: 0.918, blue: 0.941)
    }

    private var contextLine: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .accessibilityHidden(true)
            Text(context)
                .font(PPProType.bold(16, relativeTo: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(secondaryInk)
        .accessibilityAddTraits(.isHeader)
    }

    private var action: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(PPProType.bold(29, relativeTo: .title))
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(reduceMotion ? .identity : .opacity)
                HStack(alignment: .center, spacing: 12) {
                    Text(subtitle)
                        .font(PPProType.medium(16, relativeTo: .subheadline))
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.forward")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 44, height: 44)
                        .background(palette.accent, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(openDisabled)
        .opacity(openDisabled ? 0.56 : 1)
        .accessibilityLabel(openLabel)
        .accessibilityValue(title == openLabel ? subtitle : [title, subtitle].joined(separator: "\n"))
        .accessibilityIdentifier(identifier)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            contextLine
                .padding(.bottom, 8)
            action
            Divider()
                .padding(.top, 12)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            detail()
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(PPProHomeControlStyle())
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 17)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background(tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Workspace index

/// The scope title and the filtered list share a single permission-aware picker.
private struct PPProLensRail: View {
    let workspaces: [PPProWorkspaceLens]
    let selectedID: String
    let palette: PPProPalette
    let isRTL: Bool
    let reduceMotion: Bool
    let onSelect: (String) -> Void

    @State private var presented = false
    @Namespace private var selectionNamespace
    @Environment(\.sizeCategory) private var sizeCategory
    @AccessibilityFocusState private var headingFocused: Bool

    private var title: String {
        guard let item = workspaces.first(where: { $0.id == selectedID }) else {
            return Language.get("ProHome_AllWorkspaces", alter: nil)
        }
        return PPProHomeLabel.title(item.id, fallback: item.title)
    }

    var body: some View {
        let layout = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(Language.get("ProHomeFocus_Now", alter: nil))
                .font(PPProType.bold(35, relativeTo: .largeTitle))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
            Button { presented = true } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .font(PPProType.bold(17, relativeTo: .body))
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(palette.accentText)
                .multilineTextAlignment(.leading)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Language.get("ProHome_Workspaces", alter: nil))
            .accessibilityValue(title)
            .accessibilityHint(Language.get("ProHome_ScopeHint", alter: nil))
            .accessibilityIdentifier("pro.home.scope")
        }
        .padding(.horizontal, PPProPulseRhythm.screenMargin)
        .padding(.top, 8)
        .buttonStyle(PPProHomeControlStyle())
        .sheet(isPresented: $presented, onDismiss: { headingFocused = true }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(Language.get("ProHome_Workspaces", alter: nil))
                            .font(PPProType.bold(23, relativeTo: .title2))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        Button { presented = false } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Language.get("ProHome_AccountMenu_Close", alter: nil))
                    }
                    choice("all", title: Language.get("ProHomeFocus_AllWorkspaces", alter: nil),
                           symbol: "square.grid.2x2")
                    ForEach(workspaces) { item in
                        Divider()
                        choice(item.id, title: PPProHomeLabel.title(item.id, fallback: item.title),
                               symbol: PPProHomeLabel.symbol(item.id, fallback: item.symbolName))
                    }
                }
                .foregroundStyle(palette.text)
                .padding(20)
            }
            .presentationDragIndicator(.visible)
            .presentationDetents(sizeCategory.isAccessibilityCategory ? [.large] : [.medium, .large])
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            .transaction { transaction in
                if reduceMotion {
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
        }
    }

    private func choice(_ id: String, title: String, symbol: String) -> some View {
        let selected = selectedID == id
        return Button {
            onSelect(id)
            presented = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24).accessibilityHidden(true)
                Text(title)
                    .font(PPProType.medium(18, relativeTo: .body))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(palette.accentText)
                        .matchedGeometryEffect(id: "workspaceSelection", in: selectionNamespace)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Attention stage

/// The lead signal rendered *as* the stage, with chrome proportional to the tier
/// the snapshot actually justifies.
///
/// The previous stage applied one fixed presentation to every signal: the
/// `PulseCommand_PriorityNow` eyebrow, a glowing accent dot, an accent-gradient
/// count capsule and a full accent-gradient CTA — regardless of priority or
/// whether a concrete permitted target existed. Because no Objective-C signal
/// builder ever emits priority 2, and the notifications/support builders emit
/// priority 0 with no concrete target, the single most alarming presentation in
/// the app was in practice bound to its *least* urgent signal class: an account
/// whose only pending item was unread mail was shown maximum urgency.
///
/// Two other structural problems are fixed here. The whole card used to be one
/// button whose label happened to contain something shaped exactly like a
/// primary CTA — so the CTA was decorative and everything opened the same focus
/// sheet. And the "CTA" label degraded to a workspace title while still wearing
/// full accent. Now the context region and the action are two real, separately
/// labelled controls, and the action's appearance states which kind it is:
///
/// - `.act`   — filled accent, carries the server's `primaryActionTitle`, and
///              executes through the existing `onExecute` descriptor path.
/// - `.review`— tinted, carries the workspace title, and opens the workspace
///              through the existing workspace descriptor path.
private struct PPProAttentionStage: View {
    let signal: PPProCommandSignal
    let tier: PPProPulseScope.Tier
    let capabilityTitle: String
    let palette: PPProPalette
    let isRTL: Bool
    let reduceMotion: Bool
    let namespace: Namespace.ID
    /// Opens command focus for context, details and guarded quick actions.
    let onFocus: () -> Void
    /// `.act` only. Sends the concrete descriptor; Objective-C re-fetches the
    /// target, re-checks ownership/scope/permission/status and decides.
    let onExecute: () -> Void
    /// `.review` only. Opens the authoritative workspace for this signal.
    let onWorkspace: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.sizeCategory) private var sizeCategory

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }

    private var isAct: Bool { tier == .act }
    private var isAccessibilitySize: Bool { sizeCategory.isAccessibilityCategory }

    /// Eyebrow states the tier rather than asserting urgency unconditionally.
    private var eyebrow: String {
        isAct ? localized("PulseCommand_PriorityNow") : localized("PulseCommand_LiveSignal")
    }

    private var actionTitle: String {
        let target = signal.actionTarget
        if isAct { return target.primaryActionTitle }
        if !target.workspaceActionTitle.isEmpty { return target.workspaceActionTitle }
        return localized("PulseCommand_OpenExecutionWorkspace")
    }

    var body: some View {
        Group {
            if signal.id == "fulfillment" {
                fulfillmentStage
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    contextControl
                    actionControl
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(stageBackground)
                .overlay(stageBorder)
            }
        }
        .matchedGeometryEffect(
            id: reduceMotion ? "stage-static-\(signal.id)" : "signal-\(signal.id)",
            in: namespace
        )
    }

    private var fulfillmentTargetPreview: String {
        guard isAct else { return "" }
        let rows = signal.actionTarget.detailRows
        let orderValue = rows.first(where: { $0.id == "order" })?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let itemsAmount = rows.first(where: { $0.id == "itemsAmount" })?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let formattedOrder = orderValue.isEmpty ? "" : (orderValue.hasPrefix("#") ? orderValue : "#\(orderValue)")
        return [formattedOrder, itemsAmount].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Fulfillment — compact dispatch ticket
    // Presentation-only: keep the two original controls and their descriptor routing.
    private var fulfillmentStage: some View {
        let preview = fulfillmentTargetPreview
        return VStack(alignment: .leading, spacing: 12) {
            Button(action: onFocus) {
                VStack(alignment: .leading, spacing: 7) {
                    if isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            fulfillmentIdentity
                            fulfillmentCount
                        }
                    } else {
                        HStack(alignment: .center, spacing: 12) {
                            fulfillmentIdentity
                            Spacer(minLength: 4)
                            fulfillmentCount
                        }
                    }

                    if !signal.subtitle.isEmpty {
                        Text(signal.subtitle)
                            .font(PPProType.regular(13, relativeTo: .body))
                            .foregroundStyle(palette.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !preview.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.accentText)
                                .accessibilityHidden(true)
                            Text(preview)
                                .font(PPProType.medium(12, relativeTo: .caption))
                                .monospacedDigit()
                                .foregroundStyle(palette.text)
                                .lineLimit(isAccessibilitySize ? 3 : 1)
                                .minimumScaleFactor(0.85)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            palette.canvas,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(palette.hairline.opacity(0.65), lineWidth: 0.7)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PPProCommandPressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([signal.title, signal.subtitle, preview].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityValue([eyebrow, signal.badgeCount > 0
                ? String(format: localized("PulseCommand_CountFormat"), String(signal.badgeCount))
                : ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint(localized("PulseCommand_OpenFocusHint"))

            Rectangle()
                .fill(palette.hairline.opacity(0.65))
                .frame(height: 1)
                .accessibilityHidden(true)

            Button(action: isAct ? onExecute : onWorkspace) {
                HStack(spacing: 10) {
                    Text(actionTitle)
                        .font(PPProType.bold(16, relativeTo: .headline))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(isAct ? Color.white : palette.accentText)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(isAct ? palette.accent : palette.accentSoft)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PPProCommandPressStyle())
            .accessibilityLabel(actionTitle)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            palette.surfaceElevated,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(palette.hairline.opacity(0.7), lineWidth: 0.8)
        }
    }

    private var fulfillmentIdentity: some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: signal.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.accentText)
                .frame(width: 36, height: 36)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow)
                    .font(PPProType.medium(11, relativeTo: .caption))
                    .foregroundStyle(isAct ? palette.accentText : palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(signal.title)
                    .font(PPProType.bold(22, relativeTo: .title2))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var fulfillmentCount: some View {
        if signal.badgeCount > 0 {
            HStack(spacing: 7) {
                if !isAccessibilitySize {
                    Capsule()
                        .fill(isAct ? palette.accent : palette.hairline)
                        .frame(width: 2, height: 27)
                }
                Text(signal.badgeCount > 99 ? "99+" : String(signal.badgeCount))
                    .font(PPProType.bold(32, relativeTo: .title))
                    .monospacedDigit()
                    .foregroundStyle(isAct ? palette.accentText : palette.text)
                    .fixedSize()
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: Context — opens focus

    private var contextControl: some View {
        Button(action: onFocus) {
            HStack(alignment: .top, spacing: 13) {
                PPProPriorityBeacon(
                    priority: signal.priority,
                    symbol: signal.symbolName,
                    emphatic: isAct,
                    palette: palette
                )

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(eyebrow)
                            .font(PPProType.bold(10, relativeTo: .caption2))
                            .tracking(isRTL ? 0 : 0.6)
                            .foregroundStyle(isAct ? palette.accentText : palette.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 20)
                            .background(
                                Capsule().fill(isAct ? palette.accentSoft : palette.hairline.opacity(0.5))
                            )

                        if !capabilityTitle.isEmpty && !isAccessibilitySize {
                            Text(capabilityTitle)
                                .font(PPProType.medium(10, relativeTo: .caption2))
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)

                        if signal.badgeCount > 0 {
                            Text(signal.badgeCount > 99 ? "99+" : "\(signal.badgeCount)")
                                .font(PPProType.bold(13, relativeTo: .subheadline))
                                .monospacedDigit()
                                .foregroundStyle(isAct ? Color.white : palette.accentText)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 24)
                                .background(
                                    Capsule().fill(isAct ? palette.accent : palette.accentSoft)
                                )
                        }
                    }

                    Text(signal.title)
                        .font(PPProType.bold(19, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if !signal.subtitle.isEmpty {
                        Text(signal.subtitle)
                            .font(PPProType.regular(12, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineSpacing(1.5)
                            .lineLimit(isAccessibilitySize ? 6 : 3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(signal.title)
        .accessibilityHint(localized("PulseCommand_OpenFocusHint"))
    }

    // MARK: Action — executes or opens the workspace

    private var actionControl: some View {
        Button(action: isAct ? onExecute : onWorkspace) {
            HStack(spacing: 9) {
                Text(actionTitle)
                    .font(PPProType.bold(15, relativeTo: .subheadline))
                    .lineLimit(isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
            }
            .foregroundStyle(isAct ? Color.white : palette.accentText)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(
                        isAct
                            ? LinearGradient(colors: [palette.accent, palette.accentStrong], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [palette.accentSoft, palette.accentSoft], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .strokeBorder(
                        isAct ? Color.white.opacity(0.24) : palette.accent.opacity(0.28),
                        lineWidth: 0.8
                    )
            )
            .shadow(color: isAct ? palette.accent.opacity(palette.isDark ? 0.35 : 0.20) : .clear, radius: 8, x: 0, y: 3)
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(actionTitle)
    }

    // MARK: Chrome

    private var stageBackground: some View {
        RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
            .fill(palette.surfaceElevated)
            .overlay {
                // Accent wash belongs to `.act` only. `.review` stays a plain
                // surface so the two tiers are distinguishable at a glance.
                if isAct {
                    RadialGradient(
                        colors: [palette.accent.opacity(colorScheme == .dark ? 0.18 : 0.08), .clear],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: 260
                    )
                    .clipShape(RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous))
                }
            }
            .shadow(color: palette.shadow, radius: isAct ? 14 : 8, x: 0, y: isAct ? 6 : 3)
    }

    private var stageBorder: some View {
        RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
            .strokeBorder(
                isAct ? palette.accent.opacity(0.38) : palette.hairline,
                lineWidth: isAct ? 1.0 : 0.8
            )
    }
}

/// Rank plate for the stage with radiant beacon aura.
private struct PPProPriorityBeacon: View {
    let priority: PPProCommandPriority
    let symbol: String
    let emphatic: Bool
    let palette: PPProPalette

    var body: some View {
        ZStack {
            if emphatic {
                RoundedRectangle(cornerRadius: PPProRadius.control + 2, style: .continuous)
                    .fill(palette.accent.opacity(palette.isDark ? 0.28 : 0.16))
                    .frame(width: PPProGlyph.plateLarge + 6, height: PPProGlyph.plateLarge + 6)
            }

            RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                .fill(
                    emphatic
                        ? LinearGradient(colors: [palette.accent, palette.accentStrong], startPoint: .topLeading, endPoint: .bottomTrailing)
                        : LinearGradient(colors: [palette.accentSoft, palette.accentSoft], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .strokeBorder(
                            emphatic ? Color.white.opacity(0.28) : palette.accent.opacity(0.22),
                            lineWidth: 0.8
                        )
                )

            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(emphatic ? Color.white : palette.accentText)
        }
        .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
        .shadow(color: emphatic ? palette.accent.opacity(palette.isDark ? 0.38 : 0.20) : .clear, radius: 6, x: 0, y: 3)
        .accessibilityHidden(true)
    }
}

// MARK: - Ledger row

/// A signal below the stage.
///
/// Replaces the queue row's two dead encodings. Depth opacity
/// (`max(1 - depth * 0.06, 0.76)`) spread 0.06–0.18 of alpha across a list that
/// can hold at most four rows — only five signal builders exist — so the
/// de-emphasis was imperceptible. And the priority edge differed by one point
/// between adjacent ranks.
///
/// The leading element is now a proportional meter: a fixed track whose filled
/// portion is this signal's `badgeCount` as a fraction of the scope's peak. That
/// varies with real data, so relative weight is visible without reading numbers,
/// and it is a quantity rather than a decoration.
private struct PPProLedgerRow: View {
    let signal: PPProCommandSignal
    let fraction: CGFloat
    let isActionable: Bool
    let palette: PPProPalette
    let isRTL: Bool
    let reduceMotion: Bool
    let namespace: Namespace.ID
    let onOpen: () -> Void

    @Environment(\.sizeCategory) private var sizeCategory

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }
    private var isAccessibilitySize: Bool { sizeCategory.isAccessibilityCategory }

    private var trackHeight: CGFloat { isAccessibilitySize ? 52 : 38 }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                meter

                ZStack {
                    RoundedRectangle(cornerRadius: PPProRadius.chip, style: .continuous)
                        .fill(isActionable ? palette.accent : palette.accentSoft)
                    Image(systemName: signal.symbolName)
                        .font(.system(size: PPProGlyph.medium, weight: .semibold))
                        .foregroundStyle(isActionable ? Color.white : palette.accentText)
                }
                .frame(width: PPProGlyph.plateSmall, height: PPProGlyph.plateSmall)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(signal.title)
                        .font(PPProType.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 3 : 1)
                        .multilineTextAlignment(.leading)
                    if !signal.subtitle.isEmpty {
                        Text(signal.subtitle)
                            .font(PPProType.regular(11, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(isAccessibilitySize ? 3 : 1)
                            .multilineTextAlignment(.leading)
                    }
                }

                Spacer(minLength: 0)

                if signal.badgeCount > 0 {
                    Text(signal.badgeCount > 99 ? "99+" : "\(signal.badgeCount)")
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(palette.accentText)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 22)
                        .background(Capsule().fill(palette.accentSoft))
                        .accessibilityHidden(true)
                }

                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: PPProGlyph.micro, weight: .bold))
                    .foregroundStyle(palette.secondary.opacity(0.6))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .ppProCommandSurface(radius: PPProRadius.tile, palette: palette)
            .matchedGeometryEffect(
                id: reduceMotion ? "ledger-static-\(signal.id)" : "signal-\(signal.id)",
                in: namespace
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(signal.title)
        .accessibilityValue(
            signal.badgeCount > 0
                ? String(format: localized("PulseCommand_CountFormat"), "\(signal.badgeCount)")
                : ""
        )
        .accessibilityHint(localized("PulseCommand_OpenFocusHint"))
    }

    /// Bottom-anchored proportional fill inside a fixed track. Anchoring the
    /// fill vertically keeps it correct in both layout directions without a
    /// manual RTL flip.
    private var meter: some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(palette.hairline.opacity(0.55))
            Capsule()
                .fill(signal.priority.tint(palette))
                .frame(height: max(trackHeight * fraction, fraction > 0 ? 6 : 0))
        }
        .frame(width: signal.priority.edgeWidth, height: trackHeight)
        .animation(reduceMotion ? nil : PPProMotion.stageChange, value: fraction)
        .accessibilityHidden(true)
    }
}

// MARK: - Capability rail

// MARK: - Capability console

/// # Capability console
///
/// Third iteration, and the first two are recorded because they were both wrong
/// for the same underlying reason:
///
/// 1. *Rail of tiles* — icon + title only. A capability with pending work looked
///    identical to an idle one; `subtitle` was never drawn; ~60% dead space.
/// 2. *Stack of sections* — every capability got its own full-width crimson
///    "Open execution workspace" button and its own "No pending decisions" line.
///    With six capabilities that is six identical primary CTAs and six identical
///    idle strings. When everything shouts, nothing is primary — and the section
///    grew past a full screen height.
///
/// The essential purpose was never "render a list of capabilities". It is:
/// *which of my capabilities needs me, and how do I get into it now?*
///
/// So this is not a list. It is an **inspector**: one focused detail panel plus a
/// dense selector mosaic. Consequences that fall out of that choice:
///
/// - **Exactly one primary action exists on screen**, ever — it belongs to the
///   focused capability, not to all six.
/// - **The idle string appears once**, in the section summary, not per row.
/// - **Rank is spatial.** The mosaic is ordered by pending attention, so the
///   capability that needs work is first and carries a live load meter; idle ones
///   recede into quiet cells instead of demanding equal visual weight.
/// - **Density instead of scroll.** Six capabilities occupy one compact mosaic
///   rather than six screen-height cards.
///
/// Presentation only. Signals and counts come from the snapshot, the action emits
/// an existing `routeTag`, focus and selection are local state. No permission is
/// re-derived and no route string is invented.
private struct PPProCapabilityBoard: View {
    let capabilities: [PPProCommandCapability]
    /// Unfiltered snapshot signals, so a capability reports its own work
    /// regardless of which lens is active.
    let signals: [PPProCommandSignal]
    let selectedCapabilityID: String
    let palette: PPProPalette
    let isRTL: Bool
    let reduceMotion: Bool
    let onOpen: (String) -> Void
    let onFocusSignal: (PPProCommandSignal) -> Void
    let onSelectLens: (String) -> Void

    @Environment(\.sizeCategory) private var sizeCategory

    /// Which capability the inspector is showing. `nil` means "follow the rank",
    /// so the busiest capability is focused on first paint without the operator
    /// choosing anything.
    @State private var inspectedID: String?

    @Namespace private var consoleNamespace

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }

    private var isAccessibilitySize: Bool { sizeCategory.isAccessibilityCategory }

    // MARK: Derivation

    /// Signals with no capability identity (notifications, support chats) belong
    /// to no capability — they stay queue-visible under every lens, which is the
    /// documented snapshot invariant.
    private func ownedSignals(_ capability: PPProCommandCapability) -> [PPProCommandSignal] {
        signals.filter { $0.capabilityIDs.contains(capability.id) }
    }

    /// Pending weight for ranking and for the load meter.
    private func attention(_ capability: PPProCommandCapability) -> Int {
        max(capability.actionCount, ownedSignals(capability).count)
    }

    /// Ordered by what needs the operator, not by declaration order.
    private var ranked: [PPProCommandCapability] {
        capabilities.sorted { lhs, rhs in
            let l = attention(lhs), r = attention(rhs)
            if l != r { return l > r }
            if lhs.isReadOnly != rhs.isReadOnly { return !lhs.isReadOnly }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private var inspected: PPProCommandCapability? {
        if let inspectedID, let match = capabilities.first(where: { $0.id == inspectedID }) {
            return match
        }
        return ranked.first
    }

    private var totalAttention: Int {
        capabilities.reduce(0) { $0 + attention($1) }
    }

    private var peakAttention: Int {
        max(capabilities.map { attention($0) }.max() ?? 0, 1)
    }

    private var columns: [GridItem] {
        // One column at accessibility sizes; otherwise a dense adaptive mosaic.
        [GridItem(.adaptive(minimum: isAccessibilitySize ? 240 : 104), spacing: 8)]
    }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: PPProPulseRhythm.stackGap) {
            summary

            if let inspected {
                inspector(inspected)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ranked) { capability in
                    selectorCell(capability)
                }
            }
        }
        .padding(.horizontal, PPProPulseRhythm.screenMargin)
        .animation(reduceMotion ? nil : PPProMotion.stageChange, value: inspectedID)
    }

    /// The idle state is stated **once** here instead of once per capability.
    private var summary: some View {
        HStack(spacing: 7) {
            Text(localized("PulseCommand_EnabledCapabilities"))
                .font(PPProType.bold(14, relativeTo: .subheadline))
                .foregroundStyle(palette.text)

            Text("\(capabilities.count)")
                .font(PPProType.medium(11, relativeTo: .caption))
                .monospacedDigit()
                .foregroundStyle(palette.secondary)

            Spacer(minLength: 0)

            if totalAttention > 0 {
                Text(String(format: localized("PulseCommand_CountFormat"), "\(totalAttention)"))
                    .font(PPProType.bold(11, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundStyle(palette.accentText)
                    .lineLimit(1)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: PPProGlyph.micro, weight: .semibold))
                    Text(localized("PulseCommand_NoPendingDecisions"))
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(palette.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Inspector — the only place a primary action exists

    private func inspector(_ capability: PPProCommandCapability) -> some View {
        let owned = ownedSignals(capability)
        let load = attention(capability)
        let isLensed = selectedCapabilityID == capability.id

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .fill(load > 0 ? palette.accent : palette.accentSoft)
                    Image(systemName: capability.symbolName)
                        .font(.system(size: PPProGlyph.large, weight: .semibold))
                        .foregroundStyle(load > 0 ? Color.white : palette.accentText)
                }
                .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(capability.title)
                        .font(PPProType.bold(19, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if !capability.subtitle.isEmpty {
                        Text(capability.subtitle)
                            .font(PPProType.regular(12, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)

                if capability.isReadOnly {
                    Image(systemName: "eye.fill")
                        .font(.system(size: PPProGlyph.small, weight: .bold))
                        .foregroundStyle(palette.secondary)
                        .accessibilityHidden(true)
                } else if load > 0 {
                    Text(load > 99 ? "99+" : "\(load)")
                        .font(PPProType.bold(15, relativeTo: .headline))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .frame(minWidth: 30, minHeight: 26)
                        .background(Capsule().fill(palette.accent))
                        .accessibilityHidden(true)
                }
            }

            // Load meter: this capability's share of everything pending. A thin
            // quantitative mark rather than another badge to read.
            if load > 0 {
                loadMeter(load)
            }

            if owned.isEmpty {
                readyRow(capability)
            } else {
                VStack(spacing: 6) {
                    ForEach(owned.prefix(3)) { signal in
                        signalRow(signal)
                    }
                }
                if owned.count > 3 {
                    Text(String(format: localized("PulseCommand_CountFormat"), "\(owned.count)"))
                        .font(PPProType.regular(10, relativeTo: .caption2))
                        .foregroundStyle(palette.secondary)
                }
            }

            actionRow(capability, owned: owned, isLensed: isLensed)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                .fill(palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                .stroke(load > 0 ? palette.accent.opacity(0.28) : palette.hairline,
                        lineWidth: load > 0 ? 1.2 : 0.8)
        )
        .shadow(color: palette.shadow, radius: 18, x: 0, y: 10)
    }

    private func loadMeter(_ load: Int) -> some View {
        GeometryReader { proxy in
            let fraction = min(max(CGFloat(load) / CGFloat(peakAttention), 0.08), 1)
            ZStack(alignment: isRTL ? .trailing : .leading) {
                Capsule()
                    .fill(palette.secondary.opacity(0.16))
                Capsule()
                    .fill(palette.accent)
                    .frame(width: max(proxy.size.width * fraction, 8))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func readyRow(_ capability: PPProCommandCapability) -> some View {
        HStack(spacing: 7) {
            Image(systemName: capability.isReadOnly ? "eye.fill" : "checkmark.circle.fill")
                .font(.system(size: PPProGlyph.small, weight: .semibold))
                .foregroundStyle(palette.secondary.opacity(0.7))
            Text(capability.isReadOnly
                 ? localized("DeliveryCompany_DashboardShell_Status_ReadOnly")
                 : localized("PulseCommand_NoPendingDecisions"))
                .font(PPProType.regular(11, relativeTo: .caption))
                .foregroundStyle(palette.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Tapping a signal opens command focus — the same local focus state the
    /// queue uses, not a second navigation path.
    private func signalRow(_ signal: PPProCommandSignal) -> some View {
        Button {
            onFocusSignal(signal)
        } label: {
            HStack(spacing: 9) {
                Capsule()
                    .fill(signal.priority.tint(palette))
                    .frame(width: signal.priority.edgeWidth)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 1) {
                    Text(signal.title)
                        .font(PPProType.medium(13, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 3 : 1)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !signal.subtitle.isEmpty {
                        Text(signal.subtitle)
                            .font(PPProType.regular(10, relativeTo: .caption2))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(isAccessibilitySize ? 3 : 1)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)

                if signal.badgeCount > 0 {
                    Text(signal.badgeCount > 99 ? "99+" : "\(signal.badgeCount)")
                        .font(PPProType.bold(11, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(palette.accentText)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 20)
                        .background(Capsule().fill(palette.accentSoft))
                }

                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: PPProGlyph.micro, weight: .bold))
                    .foregroundStyle(palette.secondary.opacity(0.7))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.chip, style: .continuous)
                    .fill(palette.canvas)
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(localized("PulseCommand_OpenFocusHint"))
    }

    @ViewBuilder
    private func actionRow(_ capability: PPProCommandCapability,
                           owned: [PPProCommandSignal],
                           isLensed: Bool) -> some View {
        if isAccessibilitySize {
            VStack(spacing: 8) {
                workspaceButton(capability, owned: owned)
                if !owned.isEmpty { lensButton(capability, isLensed: isLensed, wide: true) }
            }
        } else {
            HStack(spacing: 8) {
                workspaceButton(capability, owned: owned)
                if !owned.isEmpty { lensButton(capability, isLensed: isLensed, wide: false) }
            }
        }
    }

    /// Uses the server-supplied workspace title when present so the button never
    /// promises a specific action Objective-C would refuse.
    private func workspaceLabel(_ owned: [PPProCommandSignal]) -> String {
        if let title = owned.first?.actionTarget.workspaceActionTitle, !title.isEmpty {
            return title
        }
        return localized("PulseCommand_OpenExecutionWorkspace")
    }

    private func workspaceButton(_ capability: PPProCommandCapability,
                                 owned: [PPProCommandSignal]) -> some View {
        Button {
            onOpen(capability.routeTag)
        } label: {
            HStack(spacing: 8) {
                Text(workspaceLabel(owned))
                    .font(PPProType.bold(14, relativeTo: .subheadline))
                    .lineLimit(isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(palette.accent)
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(capability.routeTag.isEmpty)
        .opacity(capability.routeTag.isEmpty ? 0.48 : 1)
        .accessibilityLabel(workspaceLabel(owned))
    }

    /// Narrows the shared lens to this capability without fetching and without
    /// re-entering Objective-C. Tapping while lensed returns to all capabilities.
    private func lensButton(_ capability: PPProCommandCapability,
                            isLensed: Bool,
                            wide: Bool) -> some View {
        Button {
            onSelectLens(isLensed ? "all" : capability.id)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: isLensed ? "scope" : "line.3.horizontal.decrease.circle")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
                if wide {
                    Text(localized("PulseCommand_CapabilityPrism"))
                        .font(PPProType.medium(13, relativeTo: .subheadline))
                        .lineLimit(2)
                }
            }
            .foregroundStyle(isLensed ? Color.white : palette.accentText)
            .padding(.horizontal, wide ? 14 : 0)
            .frame(width: wide ? nil : 46, height: 46)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(isLensed ? palette.accent : palette.accentSoft)
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(localized("PulseCommand_CapabilityPrism"))
        .accessibilityValue(capability.title)
        .accessibilityAddTraits(isLensed ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Selector mosaic — quiet, dense, no competing CTAs

    private func selectorCell(_ capability: PPProCommandCapability) -> some View {
        let isInspecting = inspected?.id == capability.id
        let load = attention(capability)

        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            inspectedID = capability.id
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: capability.symbolName)
                        .font(.system(size: PPProGlyph.small, weight: .semibold))
                        .foregroundStyle(isInspecting ? palette.accentText : palette.secondary)

                    Spacer(minLength: 0)

                    if capability.isReadOnly {
                        Image(systemName: "eye.fill")
                            .font(.system(size: PPProGlyph.micro, weight: .bold))
                            .foregroundStyle(palette.secondary.opacity(0.8))
                    } else if load > 0 {
                        // Quiet quantitative mark; the inspector carries the detail.
                        Text(load > 99 ? "99+" : "\(load)")
                            .font(PPProType.bold(10, relativeTo: .caption2))
                            .monospacedDigit()
                            .foregroundStyle(palette.accentText)
                    }
                }

                Text(capability.title)
                    .font(PPProType.medium(12, relativeTo: .caption))
                    .foregroundStyle(isInspecting ? palette.text : palette.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(minHeight: isAccessibilitySize ? 0 : 64, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .fill(isInspecting ? palette.accentSoft : palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .stroke(isInspecting ? palette.accent.opacity(0.45) : palette.hairline,
                            lineWidth: isInspecting ? 1.2 : 0.8)
            )
            // Unread work gets a leading rank edge, the same encoding the queue
            // uses, so attention is felt in the mosaic without reading numbers.
            .overlay(alignment: isRTL ? .trailing : .leading) {
                if load > 0 {
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: 3)
                        .padding(.vertical, 12)
                }
            }
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(capability.title)
        .accessibilityValue(capability.isReadOnly
            ? localized("DeliveryCompany_DashboardShell_Status_ReadOnly")
            : (load > 0 ? String(format: localized("PulseCommand_CountFormat"), "\(load)") : ""))
        .accessibilityAddTraits(isInspecting ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Dock

/// Real tab identity, so the dock can express position. The legacy dock
/// hardcoded `active: true` on Pulse, meaning no other tab could ever appear
/// selected.
enum PPProDockTab: String, CaseIterable, Identifiable {
    case pulse
    case menuMap
    case work
    case notifications
    case more

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .pulse: return "PulseCommand_Dock_Pulse"
        case .menuMap: return "PulseCommand_Dock_MenuMap"
        case .work: return "PulseCommand_Dock_Work"
        case .notifications: return "NotificationsTitle"
        case .more: return "PulseCommand_Dock_More"
        }
    }

    var symbol: String {
        switch self {
        case .pulse: return "pawprint.fill"
        case .menuMap: return "square.grid.2x2.fill"
        case .work: return "bolt.fill"
        case .notifications: return "bell.fill"
        case .more: return "ellipsis"
        }
    }
}

/// Pro action dock, rendered with the Admin V6 dock grammar: an anchored
/// surface, one-pixel top separator, a quiet equal-width lane, and a selected
/// 20×3 indicator. It deliberately keeps Pro's dock actions as callbacks rather
/// than pretending each item is a persistent content tab.
private struct PPProPulseDock: View {
    let selected: PPProDockTab
    let notificationBadge: Int
    let palette: PPProPalette
    let reduceMotion: Bool
    let onSelect: (PPProDockTab) -> Void

    @Environment(\.sizeCategory) private var sizeCategory

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }

    var body: some View {
        VStack(spacing: 0) {
            // Admin's grounded separator replaces Pro's detached glass capsule.
            Rectangle()
                .fill(palette.hairline)
                .frame(height: 1 / UIScreen.main.scale)
                .accessibilityHidden(true)

            Group {
                if sizeCategory.isAccessibilityCategory {
                    // Wrap every tab into rows of two so no item is dropped when
                    // the tab count changes. A trailing odd item spans the row.
                    let tabs = PPProDockTab.allCases
                    let rows = stride(from: 0, to: tabs.count, by: 2).map { start in
                        Array(tabs[start..<min(start + 2, tabs.count)])
                    }
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { rowIndex in
                            HStack(spacing: 0) {
                                ForEach(rows[rowIndex]) { tab in
                                    dockButton(tab)
                                }
                            }
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        ForEach(PPProDockTab.allCases) { tab in
                            dockButton(tab)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, sizeCategory.isAccessibilityCategory ? 10 : 8)
        }
        .background(palette.surface.ignoresSafeArea(edges: .bottom))
    }

    private func dockButton(_ tab: PPProDockTab) -> some View {
        let isActive = tab == selected
        let badge = tab == .notifications ? notificationBadge : 0
        return Button {
            onSelect(tab)
        } label: {
            VStack(spacing: 3) {
                // Reserve the indicator geometry for every item. This keeps
                // captions optically aligned without a matched-geometry source.
                Capsule()
                    .fill(isActive ? palette.accentStrong : Color.clear)
                    .frame(width: 20, height: 3)
                    .accessibilityHidden(true)

                ZStack(alignment: .topTrailing) {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .frame(height: 20)

                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(PPProType.bold(9, relativeTo: .caption2))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 4)
                            .frame(minHeight: 14)
                            .background(Capsule().fill(palette.accent))
                            .offset(x: 12, y: -6)
                            .accessibilityHidden(true)
                    }
                }

                Text(localized(tab.titleKey))
                    .font(isActive
                        ? PPProType.bold(10, relativeTo: .caption2)
                        : PPProType.medium(10, relativeTo: .caption2))
                    .lineLimit(sizeCategory.isAccessibilityCategory ? 2 : 1)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(isActive ? palette.text : palette.secondary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: sizeCategory.isAccessibilityCategory ? 62 : 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(localized(tab.titleKey))
        .accessibilityValue(badge > 0 ? "\(badge)" : "")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}


// ═══════════════════════════════════════════════════════════════════════════
// MARK: - Pulse Shell (redesign)
//
// Phone: identity, current work, alternate workspaces, then account activity.
// iPad retains the separate operations and workspace desks.
//
// Presentation only. Routing, permissions and data stay in
// AdminDashboardViewController.m; this view consumes the same snapshot and emits
// the same three delegate calls as the surface it replaces.
// ═══════════════════════════════════════════════════════════════════════════

/// Account-level provider information. The dashboard snapshot owns every fact;
/// this view neither infers entitlements nor starts another subscription listener.
private struct PPProSubscriptionHomeCard: View {
    let summary: PPProSubscriptionSummary
    let palette: PPProPalette
    let onRoute: (String) -> Void
    var studio = false
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: summary.actionRoute == "__retrySubscription" ? "exclamationmark.shield" : summary.symbolName)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 46, height: 46)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary.title)
                            .font(PPProType.medium(13, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if summary.isLoading { ProgressView().tint(palette.accentText) }
                            Text(summary.status)
                                .font(PPProType.bold(studio ? 24 : 19, relativeTo: .headline))
                                .foregroundStyle(palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !summary.message.isEmpty {
                    Text(summary.message)
                        .font(PPProType.regular(14, relativeTo: .body))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if summary.subscriptionCount > 0 {
                    if studio {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeCategory.isAccessibilityCategory ? 200 : 128), spacing: 10)], alignment: .leading, spacing: 10) { metrics }
                    } else if sizeCategory.isAccessibilityCategory || visibleMetricCount > 3 {
                        VStack(alignment: .leading, spacing: 10) { metrics }
                    } else {
                        HStack(alignment: .top, spacing: 12) { metrics }
                    }
                }
                if !summary.detail.isEmpty {
                    Text(summary.detail)
                        .font(PPProType.medium(13, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.accentSoft.opacity(0.60), in: RoundedRectangle(cornerRadius: 12))
                }
                Button { onRoute(summary.actionRoute) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: summary.actionRoute == "__retrySubscription" ? "arrow.clockwise" : "rectangle.stack")
                            .accessibilityHidden(true)
                        Text(summary.actionTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: layoutDirection == .rightToLeft ? "arrow.left" : "arrow.right").accessibilityHidden(true)
                    }
                    .font(PPProType.bold(14, relativeTo: .headline))
                    .foregroundStyle(palette.accentText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(summary.isLoading)
                .accessibilityIdentifier("pro.home.subscription.manage")
            }
            .padding(studio ? 18 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            if summary.pendingCount > 0 || !summary.additionalActionTitle.isEmpty {
                Rectangle().fill(palette.hairline).frame(height: 1).padding(.horizontal, 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if summary.pendingCount > 0 && !summary.pendingActionTitle.isEmpty {
                        Button { onRoute(summary.pendingActionRoute) } label: {
                            Label(summary.pendingActionTitle, systemImage: "clock")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("pro.home.subscription.pendingRequest")
                    }
                    if !summary.additionalActionTitle.isEmpty {
                        Button { onRoute(summary.additionalActionRoute) } label: {
                            Label(summary.additionalActionTitle, systemImage: "plus.circle")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("pro.home.subscription.addFeature")
                    }
                }
                .font(PPProType.medium(15, relativeTo: .body))
                .foregroundStyle(palette.secondary)
                .buttonStyle(PPProHomeControlStyle())
                .padding(.horizontal, 22).padding(.vertical, 10)
            }
        }
        .background(studio ? palette.canvas : palette.surface, in: RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous).stroke(palette.hairline, lineWidth: 1)
        }
        .accessibilityIdentifier("pro.home.subscription")
    }

    private var visibleMetricCount: Int {
        [summary.activeCount, summary.unrecordedTermCount, summary.attentionCount, summary.reviewCount]
            .filter { $0 > 0 }.count
    }

    @ViewBuilder private var metrics: some View {
        if summary.activeCount > 0 { metric(summary.activeCount, key: "ProSubscriptions_ActiveTerms") }
        if summary.unrecordedTermCount > 0 { metric(summary.unrecordedTermCount, key: "ProSubscriptions_TermsNotSet") }
        if summary.attentionCount > 0 { metric(summary.attentionCount, key: "ProSubscriptions_NeedsAttention") }
        if summary.reviewCount > 0 { metric(summary.reviewCount, key: "ProSubscriptions_UnderReview") }
    }

    private func metric(_ count: Int, key: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count, format: .number.locale(Locale(identifier: Language.isRTL() ? "ar" : "en")))
                .font(PPProType.bold(20, relativeTo: .title3))
                .foregroundStyle(palette.text)
            Text(Language.get(key, alter: nil))
                .font(PPProType.regular(13, relativeTo: .caption))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(studio ? 12 : 0)
        .background(studio ? palette.surface : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct PPProPulseView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void
    let onActionTarget: (PPProCommandActionDescriptor) -> Void
    let onWorkspaceTarget: (PPProCommandActionDescriptor) -> Void
    let onProfile: () -> Void
    var onLanguage: (() -> Void)? = nil
    var onLogout: (() -> Void)? = nil
    var onChangePhoto: (() -> Void)? = nil

    var onAccountRoster: (() -> [String: Any])? = nil
    var onSwitchAccount: ((String, String) -> Void)? = nil
    var onAddAccount: ((String) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.scenePhase) private var scenePhase

    private enum AccountMenuAction {
        case profile, photo, language, logout, addAccount
        case switchAccount(String)
    }
    @State private var accountMenuPresented = false
    @State private var accountMenuActiveUID = ""
    @State private var accountMenuRoster: [[String: String]] = []
    @State private var accountMenuSwitcherEnabled = false
    @State private var pendingAccountMenuAction: AccountMenuAction?

    @State private var appeared = false
    @State private var isOnScreen = false
    // Above the size-class branches: changing tabs or rotating cannot discard
    // a delivery command whose outcome still needs verification.
    @State private var driverHomeStore: PPDriverCockpitStore?
    /// Set once the first-paint spinner has been up long enough that leaving it
    /// there would be dishonest. See `phase`.
    @State private var bootStalled = false

    @Namespace private var pulseNamespace
    @Namespace private var sectionNamespace

    /// How long the boot spinner is allowed to represent "still working".
    private static let bootPatience: TimeInterval = 6

    private var palette: PPProPalette { .resolve(colorScheme) }
    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var isRTL: Bool { snapshot.isRTL }
    private var isAccessibilitySize: Bool { sizeCategory.isAccessibilityCategory }

    private func localized(_ key: String, alter: String? = nil) -> String {
        Language.get(key, alter: alter)
    }

    /// Single derived model for every region, so the counts, the stage, the
    /// ledger and the workspace band cannot contradict each other.
    private var scope: PPProPulseScope {
        PPProPulseScope(
            snapshot: snapshot,
            lensID: store.selectedWorkspaceID,
            scopedSignals: store.visibleSignals
        )
    }

    private var hasDeliveryCapability: Bool {
        snapshot.capabilities.contains(where: PPProWorkspaceLens.isDelivery)
    }

    private var showsDeliverySection: Bool {
        guard let driverRoute = driverWorkspaceRoute else { return false }
        if UIDevice.current.userInterfaceIdiom == .pad {
            return store.selectedWorkspaceID == "all" || store.selectedWorkspaceID == PPProWorkspaceLens.deliveryID
        }
        return phoneFocus.primary?.routeTag == driverRoute
    }

    private var showsWorkspaceRail: Bool {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return store.workspaceLenses.count > 1 || hasDeliveryCapability
        }
        return !snapshot.capabilities.isEmpty
    }
    private var allowsWorkspaceMotion: Bool { !reduceMotion && isOnScreen && scenePhase == .active }
    private var workspaceAnimation: Animation? {
        guard allowsWorkspaceMotion else { return nil }
        return UIDevice.current.userInterfaceIdiom == .pad ? PPProMotion.workspaceShift : .easeOut(duration: 0.18)
    }
    private var workspaceContentTransition: AnyTransition {
        allowsWorkspaceMotion
            ? .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: 6)),
                removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
            )
            : .opacity
    }

    private enum HomeSection: String, Hashable { case delivery, attention, workspaces }
    // The persistent delivery owner is never replaced by a lens change.
    private var sectionOrder: [HomeSection] { [.delivery, .attention, .workspaces] }

    private func sectionGap(after section: HomeSection, in sections: [HomeSection]) -> CGFloat {
        section == .attention && sections.last == .workspaces && !phoneFocus.nextActions.isEmpty ? 17 : 0
    }

    /// The route comes from the membership-gated Objective-C snapshot. A
    /// marketplace delivery feature alone is never treated as a fleet grant.
    private var driverWorkspaceRoute: String? {
        snapshot.capabilities.first {
            $0.routeTag == "driverCockpit" || $0.routeTag == "deliveryCockpit"
        }?.routeTag
    }

    // MARK: State ladder

    private enum Phase: Equatable {
        /// First paint, still within the patience window.
        case booting
        /// First paint has not resolved. Previously this state did not exist and
        /// the spinner simply stayed up forever.
        case stalled
        /// Objective-C finished and granted no capability.
        case locked
        case ready
    }

    /// The legacy gate was
    /// `isOperationalLoading && displayName.isEmpty && capabilities.isEmpty`,
    /// which is *exactly* what `pp_refreshCommandCenterSnapshot` emits on its
    /// locked / no-user path — that branch sets `isOperationalLoading = YES` with
    /// an empty name and no capabilities. So a provider with no partner access,
    /// or a locked session, fell into the spinner and could never reach
    /// `lockedState`, because `lockedState` required *not* loading. The spinner
    /// had no exit. The ladder below always terminates.
    private var phase: Phase {
        let hasNoCapabilities = snapshot.capabilities.isEmpty
        if hasNoCapabilities && !snapshot.isOperationalLoading && snapshot.subscriptionCard == nil { return .locked }
        let isFirstPaint = snapshot.isOperationalLoading
            && snapshot.displayName.isEmpty
            && hasNoCapabilities
        if isFirstPaint { return bootStalled ? .stalled : .booting }
        return .ready
    }

    var body: some View {
        ZStack {
            (UIDevice.current.userInterfaceIdiom == .pad ? palette.canvas : palette.surface).ignoresSafeArea()

            switch phase {
            case .booting: bootingState
            case .stalled: stalledState
            case .locked: lockedState
            case .ready: content
            }

            if let focused = store.focusedSignal {
                focusLayer(focused)
            }
        }
        // The official root UITabBarController owns bottom navigation, so this
        // surface deliberately renders no dock of its own.
        .onAppear {
            isOnScreen = true
            reconcileDriverHomeStore()
            appeared = true
        }
        .task(id: phase == .booting) {
            guard phase == .booting else {
                bootStalled = false
                return
            }
            try? await Task.sleep(nanoseconds: UInt64(Self.bootPatience * 1_000_000_000))
            guard !Task.isCancelled else { return }
            bootStalled = true
        }
        .onDisappear {
            isOnScreen = false
            driverHomeStore?.setVisible(false)
        }
        .onChange(of: hasDeliveryCapability) { _, _ in reconcileDriverHomeStore() }
        .onChange(of: driverWorkspaceRoute) { _, _ in reconcileDriverHomeStore() }
        .onChange(of: PPDeliveryCompanyService.currentAccountUID()) { _, _ in reconcileDriverHomeStore() }
        .onChange(of: PPProSessionCoordinator.shared().activeUID) { _, currentUID in
            if accountMenuPresented, currentUID != accountMenuActiveUID {
                pendingAccountMenuAction = nil
                accountMenuPresented = false
            }
        }
        .transaction { transaction in
            if reduceMotion || !isOnScreen || scenePhase != .active {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    // MARK: Content — Deliberately composed for iPhone & iPad

    @ViewBuilder
    private var content: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            padContent
        } else {
            ScrollViewReader { proxy in
                phoneContent
                    .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
                    .onChange(of: store.selectedCapabilityID) { _, _ in
                        // Inherit the picker animation. A direct push should
                        // leave Pulse at the new hero without a second animation.
                        proxy.scrollTo("pro.home.top", anchor: .top)
                    }
            }
        }
    }

    // MARK: iPhone — one workspace at a time in either width class

    private var phoneContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                commandBar
                    .padding(.horizontal, PPProPulseRhythm.screenMargin)

                // Delivery remains an explicit destination even for a driver-only account.
                if showsWorkspaceRail {
                    PPProLensRail(
                        workspaces: store.workspaceLenses,
                        selectedID: store.selectedWorkspaceID,
                        palette: palette,
                        isRTL: isRTL,
                        reduceMotion: !allowsWorkspaceMotion,
                        onSelect: selectLens
                    )
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sectionOrder, id: \.self) { section in
                        homeSection(section)
                            .padding(.bottom, sectionGap(after: section, in: sectionOrder))
                            .matchedGeometryEffect(id: section, in: sectionNamespace, properties: .position)
                    }
                }
                .animation(workspaceAnimation, value: store.selectedWorkspaceID)
                .padding(.horizontal, PPProPulseRhythm.screenMargin)

                subscriptionCard
                    .padding(.horizontal, PPProPulseRhythm.screenMargin)
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .accessibilityHidden(store.focusedSignal != nil)
    }

    // MARK: iPad (Regular Width) — The Dual-Surface Command Studio

    private var padContent: some View {
        GeometryReader { geometry in
            let margin: CGFloat = geometry.size.width >= 1000 ? 32 : (geometry.size.width >= 600 ? 24 : 16)
            let width = max(0, min(geometry.size.width - margin * 2, 1360))
            let split = width >= 850 && !isAccessibilitySize
            let gap: CGFloat = 20
            let deskWidth = max(0, (width - gap) * 0.48)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    padHeader(width: width)
                    if showsWorkspaceRail {
                        padLensDeck
                    }
                    if split {
                        HStack(alignment: .top, spacing: gap) {
                            VStack(alignment: .leading, spacing: 18) {
                                padOperationsDesk
                            }
                            .frame(width: deskWidth, alignment: .topLeading)
                            VStack(alignment: .leading, spacing: 18) {
                                padWorkspaceDesk
                                padSubscriptionDesk
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            padOperationsDesk
                            padWorkspaceDesk
                            padSubscriptionDesk
                        }
                    }
                }
                .frame(maxWidth: width, alignment: .leading)
                .padding(.horizontal, margin)
                .padding(.top, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(store.focusedSignal != nil)
    }

    private func padHeader(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if isAccessibilitySize || width < 520 {
                HStack {
                    avatarMenu
                    Spacer(minLength: 0)
                    headerActionCluster
                }
                accountIdentity
            } else {
                HStack(alignment: .center, spacing: 16) {
                    avatarMenu
                    accountIdentity
                    Spacer(minLength: 0)
                    headerActionCluster
                }
            }
            if !snapshot.isOperationalLoading && !snapshot.isOperationalDegraded {
                Divider().overlay(palette.hairline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: isAccessibilitySize ? 180 : 140), spacing: 12)], alignment: .leading, spacing: 12) {
                    padMetric(symbol: "square.grid.2x2", value: scope.capabilityCount,
                              label: localized("PulseCommand_EnabledCapabilities"))
                    padMetric(symbol: "waveform.path", value: scope.signals.count,
                              label: localized("PulseCommand_LiveSignal"))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(alignment: .topLeading) {
            Capsule().fill(palette.accent).frame(width: 48, height: 3)
                .padding(.leading, 24).accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.8))
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
    }

    private func padMetric(symbol: String, value: Int, label: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.accentText)
                .frame(width: 38, height: 38)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(value.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode()))))
                    .font(PPProType.bold(24, relativeTo: .title2))
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
                Text(label)
                    .font(PPProType.medium(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.canvas, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var padLensDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(localized("ProHome_Workspaces"))
                .font(PPProType.bold(17, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: isAccessibilitySize ? 220 : 148), spacing: 10)], alignment: .leading, spacing: 10) {
                padLensButton(id: "all", title: localized("ProHome_AllWorkspaces"), symbol: "square.grid.2x2", count: 0, readOnly: false)
                ForEach(store.workspaceLenses) { lens in
                    padLensButton(id: lens.id, title: lens.title, symbol: lens.symbolName, count: lens.actionCount, readOnly: lens.isReadOnly)
                }
            }
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(palette.hairline, lineWidth: 0.8))
        .animation(workspaceAnimation, value: store.selectedWorkspaceID)
    }

    private func padLensButton(id: String, title: String, symbol: String, count: Int, readOnly: Bool) -> some View {
        let selected = store.selectedWorkspaceID == id
        return Button { selectLens(id) } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(PPProType.medium(13, relativeTo: .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if readOnly {
                    Image(systemName: "eye").accessibilityHidden(true)
                } else if count > 0 {
                    Text(count.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode()))))
                        .font(PPProType.bold(11, relativeTo: .caption))
                        .monospacedDigit()
                }
                if selected {
                    Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? palette.accentText : palette.text)
            .padding(12)
            .frame(minHeight: 52)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.accentSoft : palette.canvas, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? palette.accent.opacity(0.75) : palette.hairline, lineWidth: selected ? 1.4 : 0.8))
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(readOnly ? localized("MenuMap_ReadOnly") : (count > 0 ? String(format: localized("ProHome_PendingCount"), count.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode())))) : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func padDesk<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.accentText)
                    .accessibilityHidden(true)
                Text(title)
                    .font(PPProType.bold(18, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(palette.hairline, lineWidth: 0.8))
    }

    private var padOperationsDesk: some View {
        let order: [HomeSection] = store.selectedWorkspaceID == PPProWorkspaceLens.deliveryID
            ? [.delivery, .attention] : [.attention, .delivery]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(order, id: \.self) { section in
                switch section {
                case .delivery:
                    padDeliveryDesk
                        .padding(.bottom, showsDeliverySection && order.first == .delivery ? 18 : 0)
                        .matchedGeometryEffect(id: section, in: sectionNamespace, properties: .position)
                case .attention:
                    padAttentionDesk
                        .padding(.bottom, showsDeliverySection && order.first == .attention ? 18 : 0)
                        .matchedGeometryEffect(id: section, in: sectionNamespace, properties: .position)
                case .workspaces:
                    EmptyView()
                }
            }
        }
        .animation(workspaceAnimation, value: store.selectedWorkspaceID)
    }

    @ViewBuilder
    private var padAttentionDesk: some View {
        if snapshot.isOperationalDegraded || snapshot.isOperationalLoading || scope.leadSignal != nil || scope.hasCapabilities {
            padDesk(title: localized("ProHome_iPadAttention", alter: isRTL ? "مركز المتابعة" : "Attention desk"), symbol: "waveform.path") {
                attentionBand
            }
        }
    }

    @ViewBuilder
    private var padDeliveryDesk: some View {
        if hasDeliveryCapability, driverWorkspaceRoute != nil, let driverHomeStore,
           driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID() {
            padDesk(title: localized("DeliverySection"), symbol: "truck.box") {
                deliverySection
            }
            .frame(height: showsDeliverySection ? nil : 0)
            .opacity(showsDeliverySection ? 1 : 0)
            .clipped()
            .allowsHitTesting(showsDeliverySection)
            .accessibilityHidden(!showsDeliverySection)
        }
    }

    private var padWorkspaceDesk: some View {
        padDesk(title: localized("PulseCommand_EnabledCapabilities"), symbol: "square.grid.2x2") {
            if scope.hasCapabilities {
                // Preserve the domain-ranked active/idle ordering and route authority.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: isAccessibilitySize ? 240 : 174), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(scope.activeCapabilities) { capability in
                        padWorkspaceTile(capability)
                    }
                    ForEach(scope.idleCapabilities) { capability in
                        padWorkspaceTile(capability)
                    }
                }
                .animation(workspaceAnimation, value: scope.activeCapabilities.map(\.id) + ["idle"] + scope.idleCapabilities.map(\.id))
            } else {
                lockedNotice
            }
        }
    }

    private func padWorkspaceTile(_ capability: PPProCommandCapability) -> some View {
        let theme = PPProCapabilityTheme.resolve(for: capability, isDark: palette.isDark)
        let owned = snapshot.signals.filter { $0.capabilityIDs.contains(capability.id) }
        let pending = max(capability.actionCount, owned.reduce(0) { $0 + $1.badgeCount })
        return Button {
            guard !capability.routeTag.isEmpty else { return }
            activate(capability.routeTag)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: capability.symbolName)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    if capability.isReadOnly {
                        Image(systemName: "eye.fill").foregroundStyle(palette.secondary).accessibilityHidden(true)
                    } else if pending > 0 {
                        Text(pending.formatted(.number.locale(Locale(identifier: Language.currentLanguageCode()))))
                            .font(PPProType.bold(12, relativeTo: .caption))
                            .monospacedDigit()
                            .foregroundStyle(palette.accentText)
                            .padding(6)
                            .background(palette.accentSoft, in: Capsule())
                    }
                }
                Text(capability.title)
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if !capability.subtitle.isEmpty {
                    Text(capability.subtitle)
                        .font(PPProType.regular(12, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer(minLength: 0)
                    Image(systemName: isRTL ? "arrow.left" : "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 134, alignment: .topLeading)
            .background(palette.canvas, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(pending > 0 ? theme.accent.opacity(0.48) : palette.hairline, lineWidth: 0.8))
            .opacity(capability.routeTag.isEmpty ? 0.48 : 1)
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(capability.routeTag.isEmpty)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(capability.title)
        .accessibilityValue(capability.isReadOnly ? localized("MenuMap_ReadOnly") : (pending > 0 ? String(format: localized("PulseCommand_CountFormat"), "\(pending)") : ""))
        .accessibilityHint(capability.subtitle + " " + localized("PulseCommand_OpenExecutionWorkspace"))
    }

    @ViewBuilder
    private var padSubscriptionDesk: some View {
        if snapshot.subscriptionCard != nil {
            padDesk(title: localized("ProHome_iPadSubscription", alter: isRTL ? "الاشتراكات" : "Subscriptions"), symbol: "rectangle.stack") {
                if let summary = snapshot.subscriptionCard {
                    PPProSubscriptionHomeCard(summary: summary, palette: palette, onRoute: activate, studio: true)
                }
            }
        }
    }

    private var phoneFocus: PPProHomeFocus {
        PPProHomeFocus(snapshot: snapshot, selectedID: store.selectedCapabilityID,
                       driverRoute: driverWorkspaceRoute, visibleSignals: store.visibleSignals)
    }

    @ViewBuilder
    private var subscriptionCard: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            if let summary = snapshot.subscriptionCard {
                PPProSubscriptionHomeCard(summary: summary, palette: palette, onRoute: activate)
            }
        } else {
            accountActivity
        }
    }

    @ViewBuilder
    private func homeSection(_ section: HomeSection) -> some View {
        switch section {
        case .delivery:
            deliverySection
        case .attention:
            workspaceFocus
        case .workspaces:
            workspaceBand
        }
    }

    @ViewBuilder
    private var workspaceFocus: some View {
        let focus = phoneFocus
        VStack(alignment: .leading, spacing: 0) {
            if showsDeliverySection {
                if driverHomeStore?.boundUID != PPDeliveryCompanyService.currentAccountUID() {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 140)
                }
            } else if let item = focus.primary {
                providerFocus(item)
            } else if snapshot.isOperationalLoading {
                streamingState
            } else if !snapshot.isOperationalDegraded {
                lockedNotice
            }

            if snapshot.isOperationalDegraded {
                degradedBanner.padding(.vertical, 8)
            }
            // Keep the server's ranked, actionable targets and their focus menus
            // reachable without promoting global notifications above the workspace.
            ForEach(focus.workspaceSignals) { signal in
                if signal.actionTarget.hasFocusMenu || PPProPulseScope.isActionable(signal)
                    || (signal.routeTag != focus.primary?.routeTag
                        && !focus.nextActions.contains(where: { $0.routeTag == signal.routeTag })) {
                    signalRow(signal)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }

    private func providerFocus(_ item: PPProCommandCapability) -> some View {
        let context = PPProHomeLabel.title(item.id, fallback: item.title)
        let action = workspaceAction(item)
        let info = workspaceInfo(item)
        return PPProNowCard(
            context: context,
            symbol: PPProHomeLabel.symbol(item.id, fallback: item.symbolName),
            title: action,
            subtitle: workspaceDetail(item),
            openLabel: action,
            identifier: "pro.home.primary.\(item.id)",
            openDisabled: item.routeTag.isEmpty,
            onOpen: { activate(item.routeTag) }
        ) {
            HStack(spacing: 10) {
                Image(systemName: info.symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.accentText)
                    .accessibilityHidden(true)
                Text(info.text)
                    .font(PPProType.medium(16, relativeTo: .body))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count = info.count {
                    Text(PPProHomeLabel.count(count))
                        .font(PPProType.bold(22, relativeTo: .title3))
                        .monospacedDigit()
                        .fixedSize()
                }
            }
            .foregroundStyle(palette.text)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pro.home.info.\(item.id)")
        }
        .transition(.opacity)
    }

    /// Only the fulfillment and delivery queues publish action counts.
    /// The other descriptors have a placeholder zero, even with active work.
    private func workspaceInfo(_ item: PPProCommandCapability) -> (symbol: String, text: String, count: Int?) {
        if item.isReadOnly {
            return ("eye", localized("MenuMap_ReadOnly"), nil)
        }
        switch item.id {
        case "fulfillment", "delivery", "deliveryCompany":
            if snapshot.isOperationalDegraded {
                return ("clock", localized("ProHomeFocus_CheckLatest"), nil)
            }
            if snapshot.isOperationalLoading {
                return ("arrow.triangle.2.circlepath", localized("ProHomeFocus_Updating"), nil)
            }
            if item.actionCount > 0 {
                let key = item.id == "fulfillment" ? "ProHomeFocus_OrderActions" : "ProHomeFocus_DeliveryActions"
                return ("checklist", localized(key), item.actionCount)
            }
            if item.id == "deliveryCompany" {
                return ("truck.box", localized("ProHomeFocus_FleetTip"), nil)
            }
            let key = item.id == "fulfillment" ? "ProHomeFocus_OrdersClear" : "ProHomeFocus_DeliveriesClear"
            return ("checkmark.circle", localized(key), nil)
        case "pharmacy":
            return ("calendar.badge.clock", localized("ProHomeFocus_PharmacyTip"), nil)
        case "marketplace":
            return ("tag", localized("ProHomeFocus_ProductTip"), nil)
        case "services":
            return ("calendar", localized("ProHomeFocus_ServiceTip"), nil)
        case "veterinary":
            return ("clock", localized("ProHomeFocus_VetTip"), nil)
        case "adoption":
            return ("heart", localized("ProHomeFocus_AdoptionTip"), nil)
        default:
            return ("info.circle", localized("ProHomeFocus_CheckLatest"), nil)
        }
    }

    private func workspaceDetail(_ item: PPProCommandCapability) -> String {
        switch item.id {
        case "fulfillment": return localized("ProHomeFocus_OrderDetail")
        case "marketplace": return localized("ProHomeFocus_ProductDetail")
        case "pharmacy": return localized("ProHomeFocus_PharmacyDetail")
        case "services": return localized("ProHomeFocus_ServiceDetail")
        case "veterinary": return localized("ProHomeFocus_VetDetail")
        case "adoption": return localized("ProHomeFocus_AdoptionDetail")
        case "deliveryCompany": return localized("ProHomeFocus_CompanyDetail")
        default: return item.subtitle
        }
    }

    private func workspaceAction(_ item: PPProCommandCapability) -> String {
        if item.routeTag == driverWorkspaceRoute { return localized("ProHomeFocus_SeeMine") }
        if item.isReadOnly && item.routeTag == "deliveryCompany" { return localized("ProHomeFocus_ReadCompany") }
        switch item.id {
        case "fulfillment": return localized("ProHomeFocus_ViewOrders")
        case "marketplace": return localized("ProHomeFocus_ViewProducts")
        case "pharmacy": return localized("ProHomeFocus_OpenPharmacy")
        case "services": return localized("ProHomeFocus_ViewServices")
        case "veterinary": return localized("ProHomeFocus_ViewVet")
        case "adoption": return localized("ProHomeFocus_ViewAdoption")
        case "deliveryCompany": return localized("ProHomeFocus_ViewCompany")
        default: return item.title
        }
    }

    private func groupTitle(_ key: String) -> some View {
        Text(localized(key))
            .font(PPProType.bold(22, relativeTo: .title3))
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var accountActivity: some View {
        let signals = phoneFocus.accountSignals
        return VStack(alignment: .leading, spacing: 0) {
            groupTitle("ProHomeFocus_FollowUp").padding(.top, 5)
            if let summary = snapshot.subscriptionCard {
                subscriptionRows(summary)
            }
            ForEach(signals.filter { $0.id != "notifications" }) { signal in
                signalRow(signal)
            }
            focusRow(localized("NotificationsTitle"), symbol: "bell", count: snapshot.inboxUnreadCount) {
                openNotifications()
            }
            .accessibilityIdentifier("pro.home.notifications")
        }
    }

    @ViewBuilder
    private func subscriptionRows(_ summary: PPProSubscriptionSummary) -> some View {
        let retry = summary.actionRoute == "__retrySubscription"
        focusRow(retry ? summary.actionTitle : localized("ProHomeFocus_Plans"),
                 detail: subscriptionDetail(summary),
                 symbol: retry ? "arrow.clockwise" : "rectangle.stack", loading: summary.isLoading) {
            activate(summary.actionRoute)
        }
        .disabled(summary.isLoading || summary.actionRoute.isEmpty)
        .accessibilityIdentifier("pro.home.subscription.manage")

        if summary.pendingCount > 0, !summary.pendingActionTitle.isEmpty, !summary.pendingActionRoute.isEmpty {
            focusRow(summary.pendingActionTitle, symbol: "clock") { activate(summary.pendingActionRoute) }
                .accessibilityIdentifier("pro.home.subscription.pendingRequest")
        }
        if !summary.additionalActionTitle.isEmpty, !summary.additionalActionRoute.isEmpty {
            focusRow(summary.additionalActionTitle, symbol: "plus.circle") { activate(summary.additionalActionRoute) }
                .accessibilityIdentifier("pro.home.subscription.addFeature")
        }
    }

    private func subscriptionDetail(_ summary: PPProSubscriptionSummary) -> String {
        if summary.isLoading { return summary.status }
        if summary.subscriptionCount == 0 || summary.actionRoute == "__retrySubscription" {
            return [summary.status, summary.message, summary.detail].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        if summary.attentionCount > 0 {
            return String(format: localized("ProHomeFocus_ReviewFormat"),
                          PPProHomeLabel.count(summary.attentionCount),
                          PPProHomeLabel.count(summary.subscriptionCount))
        }
        return [summary.status, summary.detail].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func openNotifications() {
        if let signal = snapshot.signals.first(where: { $0.id == "notifications" }) {
            focusSignal(signal)
        } else {
            activate("notificationsInbox")
        }
    }

    private func signalRow(_ signal: PPProCommandSignal) -> some View {
        focusRow(signal.title, detail: signal.subtitle, symbol: signal.symbolName, count: signal.badgeCount) {
            focusSignal(signal)
        }
        .accessibilityIdentifier("pro.home.signal.\(signal.id)")
    }

    private func focusRow(_ title: String, detail: String = "", symbol: String, count: Int = 0,
                          loading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(PPProType.medium(18, relativeTo: .headline))
                    if !detail.isEmpty {
                        Text(detail)
                            .font(PPProType.medium(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                    }
                    if isAccessibilitySize && count > 0 {
                        Text(PPProHomeLabel.count(count)).font(PPProType.bold(16))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if loading {
                    ProgressView().controlSize(.small)
                } else if !isAccessibilitySize && count > 0 {
                    Text(count > 99 ? "\(PPProHomeLabel.count(99))+" : PPProHomeLabel.count(count))
                        .font(PPProType.bold(16, relativeTo: .body))
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityLabel(PPProHomeLabel.count(count))
                }
                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { Divider() }
        }
        .buttonStyle(PPProHomeControlStyle())
    }

    @ViewBuilder
    private var deliverySection: some View {
        if hasDeliveryCapability, let driverRoute = driverWorkspaceRoute, let driverHomeStore,
           driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID() {
            PPDriverHomeAvailabilitySection(
                store: driverHomeStore,
                isActive: showsDeliverySection,
                workspaceFocus: UIDevice.current.userInterfaceIdiom != .pad,
                onOpenCockpit: { activate(driverRoute) }
            )
            .id(PPDeliveryCompanyService.currentAccountUID())
            .frame(height: showsDeliverySection ? nil : 0)
            .opacity(showsDeliverySection ? 1 : 0)
            .clipped()
            .allowsHitTesting(showsDeliverySection)
            .accessibilityHidden(!showsDeliverySection)
            .animation(workspaceAnimation, value: showsDeliverySection)
        }
    }

    @ViewBuilder
    private var workspaceBand: some View {
        let intents = phoneFocus.nextActions
        if !intents.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                groupTitle("ProHomeFocus_WhatsNext")
                    .padding(.bottom, 6)
                ForEach(intents, id: \.routeTag) { item in
                    intentRow(item, showsDivider: item.routeTag != intents.first?.routeTag)
                }
            }
        }
    }

    /// Selection stays local to Pulse. Navigation uses the same gated route
    /// as the hero, even when several destinations share the Delivery picker.
    private func openNextWorkspace(_ item: PPProCommandCapability) {
        guard phoneFocus.nextActions.contains(where: {
            $0.id == item.id && $0.routeTag == item.routeTag
        }) else { return }
        if item.routeTag == driverWorkspaceRoute {
            guard let driverHomeStore, driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID(),
                  !driverHomeStore.isCommandInFlight else { return }
        }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            store.selectedCapabilityID = item.id
        }
        activate(item.routeTag)
    }

    // The driver store outlives workspace switches. Observe its command here
    // as well as in the hero, without invalidating every other destination.
    private struct DriverEntryAvailability: ViewModifier {
        @ObservedObject var store: PPDriverCockpitStore

        func body(content: Content) -> some View {
            content
                .disabled(store.isCommandInFlight)
                .opacity(store.isCommandInFlight ? 0.56 : 1)
        }
    }

    @ViewBuilder
    private func intentRow(_ item: PPProCommandCapability, showsDivider: Bool) -> some View {
        let personal = item.routeTag == driverWorkspaceRoute
        let symbol = personal ? "point.topleft.down.to.point.bottomright.curvepath"
            : PPProHomeLabel.symbol(item.id, fallback: item.symbolName)
        let row = Button {
            openNextWorkspace(item)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 25)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspaceAction(item))
                        .font(PPProType.medium(20, relativeTo: .body))
                        .foregroundStyle(palette.text)
                    if item.actionCount > 0 && !personal && !snapshot.isOperationalLoading && !snapshot.isOperationalDegraded {
                        Text(String(format: localized("ProHomeFocus_RecentPending"), PPProHomeLabel.count(item.actionCount)))
                            .font(PPProType.medium(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                    }
                    if item.isReadOnly {
                        Text(localized("MenuMap_ReadOnly"))
                            .font(PPProType.medium(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if showsDivider { Divider().padding(.leading, 38) }
            }
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityHint(localized("ProHomeFocus_OpenHint"))
        .accessibilityIdentifier("pro.home.workspace.\(item.id)")

        if personal, let driverHomeStore, driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID() {
            row.modifier(DriverEntryAvailability(store: driverHomeStore))
        } else {
            row.disabled(personal)
        }
    }

    private func reconcileDriverHomeStore() {
        let uid = PPDeliveryCompanyService.currentAccountUID()
        guard hasDeliveryCapability, driverWorkspaceRoute != nil, !uid.isEmpty else {
            driverHomeStore?.setVisible(false)
            driverHomeStore = nil
            return
        }
        guard driverHomeStore?.boundUID != uid else { return }
        driverHomeStore?.setVisible(false)
        driverHomeStore = PPDriverCockpitStore(loadsOffers: false)
    }

    // MARK: Command bar — identity plus the scope's own counts

    private var avatarMenu: some View {
        Button {
            guard !accountMenuPresented else { return }
            let state = onAccountRoster?() ?? [:]
            accountMenuActiveUID = PPProSessionCoordinator.shared().activeUID ?? ""
            accountMenuSwitcherEnabled = (state["enabled"] as? Bool == true)
                && (state["activeUID"] as? String == accountMenuActiveUID)
                && !accountMenuActiveUID.isEmpty
            accountMenuRoster = accountMenuSwitcherEnabled ? (state["accounts"] as? [[String: String]] ?? []) : []
            pendingAccountMenuAction = nil
            accountMenuPresented = true
        } label: {
            if UIDevice.current.userInterfaceIdiom == .pad {
                avatarContainer
            } else {
                phoneIdentity
            }
        }
        .buttonStyle(PPProCommandPressStyle())
        .accessibilityLabel(localized("ProHome_AccountOptions"))
        .accessibilityValue(snapshot.displayName)
        .accessibilityIdentifier("pro.home.accountMenu")
        .sheet(isPresented: $accountMenuPresented, onDismiss: performAccountMenuAction) {
            sovereignAccountMenu
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationContentInteraction(.scrolls)
                .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        }
    }

    private var sovereignAccountMenu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 12) {
                    PPProAvatarView(urlString: snapshot.avatarURLString, fallback: avatarInitials)
                        .frame(width: 52, height: 52)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(localized("ProHome_AccountOptions"))
                            .font(PPProType.medium(14, relativeTo: .subheadline))
                            .foregroundStyle(palette.secondary)
                        Text(snapshot.displayName.isEmpty ? localized("PulseCommand_BrandName") : snapshot.displayName)
                            .font(PPProType.bold(24, relativeTo: .title2))
                            .foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 0)
                    Button { accountMenuPresented = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .frame(width: 44, height: 44)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(localized("ProHome_AccountMenu_Close"))
                }
                .padding(16)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 22))

                if accountMenuSwitcherEnabled {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(localized("ProHome_AccountMenu_Switch"))
                            .font(PPProType.bold(19, relativeTo: .headline))
                            .foregroundStyle(palette.text)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(accountMenuRoster, id: \.self) { account in
                            if let uid = account["uid"], let label = account["label"], !uid.isEmpty, !label.isEmpty {
                                let isCurrent = uid == accountMenuActiveUID
                                let isReady = ["active", "available"].contains(account["sessionStatus"] ?? "")
                                accountMenuRow(
                                    title: label,
                                    subtitle: localized(isCurrent ? "ProIdentityCurrentAccountBadge" : (isReady ? "ProIdentityStatusActive" : "ProIdentityStatusReauth")),
                                    symbol: isCurrent ? "checkmark.seal" : "person.crop.circle",
                                    trailing: isCurrent ? "checkmark" : "chevron.forward",
                                    accent: isCurrent,
                                    enabled: !isCurrent && onSwitchAccount != nil,
                                    identifier: "pro.home.accountMenu.switch"
                                ) { chooseAccountMenuAction(.switchAccount(uid)) }
                            }
                        }
                        if onAddAccount != nil {
                            accountMenuRow(title: localized("ProIdentityAddAccountTitle"), symbol: "person.badge.plus",
                                           accent: true, identifier: "pro.home.accountMenu.add") {
                                chooseAccountMenuAction(.addAccount)
                            }
                        }
                    }
                }

                VStack(spacing: 4) {
                    accountMenuRow(title: localized("PulseCommand_Action_Profile"), symbol: "person.crop.circle", identifier: "pro.home.accountMenu.profile") {
                        chooseAccountMenuAction(.profile)
                    }
                    if onChangePhoto != nil {
                        accountMenuRow(title: localized("PulseCommand_Action_ChangePhoto"), symbol: "camera", identifier: "pro.home.accountMenu.photo") {
                            chooseAccountMenuAction(.photo)
                        }
                    }
                    if onLanguage != nil {
                        accountMenuRow(title: localized("PulseCommand_Action_Language"), symbol: "globe", identifier: "pro.home.accountMenu.language") {
                            chooseAccountMenuAction(.language)
                        }
                    }
                }
                if onLogout != nil {
                    accountMenuRow(title: localized("Logout"), symbol: "rectangle.portrait.and.arrow.right",
                                   destructive: true, identifier: "pro.home.accountMenu.logout") {
                        chooseAccountMenuAction(.logout)
                    }
                }
            }
            .padding(20)
            .padding(.top, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func accountMenuRow(title: String, subtitle: String? = nil, symbol: String,
                                trailing: String = "chevron.forward", accent: Bool = false,
                                destructive: Bool = false, enabled: Bool = true, identifier: String,
                                action: @escaping () -> Void) -> some View {
        let tint: Color = destructive ? Color(uiColor: .ppError) : palette.accentText
        return Button(role: destructive ? .destructive : nil, action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 42, height: 42)
                    .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(PPProType.bold(17, relativeTo: .body))
                        .foregroundStyle(destructive ? tint : palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(PPProType.medium(13, relativeTo: .footnote))
                            .foregroundStyle(palette.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: trailing)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(accent ? palette.accentSoft : palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(palette.hairline, lineWidth: 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }

    private func chooseAccountMenuAction(_ action: AccountMenuAction) {
        guard accountMenuPresented, pendingAccountMenuAction == nil else { return }
        pendingAccountMenuAction = action
        accountMenuPresented = false
    }

    private func performAccountMenuAction() {
        let action = pendingAccountMenuAction
        let expectedUID = accountMenuActiveUID
        let switcherEnabled = accountMenuSwitcherEnabled
        pendingAccountMenuAction = nil
        accountMenuRoster = []
        accountMenuActiveUID = ""
        accountMenuSwitcherEnabled = false
        guard let action, !expectedUID.isEmpty,
              PPProSessionCoordinator.shared().activeUID == expectedUID else { return }
        switch action {
        case .profile: onProfile()
        case .photo: onChangePhoto?()
        case .language: onLanguage?()
        case .logout: onLogout?()
        case .switchAccount(let uid):
            guard switcherEnabled, uid != expectedUID else { return }
            onSwitchAccount?(uid, expectedUID)
        case .addAccount:
            guard switcherEnabled else { return }
            onAddAccount?(expectedUID)
        }
    }

    private var avatarContainer: some View {
        PPProAvatarView(urlString: snapshot.avatarURLString, fallback: avatarInitials)
            .frame(width: 56, height: 56)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.text)
                    .frame(width: 20, height: 20)
                    .background(palette.surface, in: Circle())
                    .overlay(Circle().stroke(palette.canvas, lineWidth: 2))
                    .accessibilityHidden(true)
            }
            .contentShape(Circle())
    }

    private var headerActionCluster: some View {
        HStack(spacing: 2) {
            if let onLanguage {
                Button(action: onLanguage) {
                    Image(systemName: "globe")
                        .font(.system(size: 18, weight: .medium))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(palette.accentSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(localized("PulseCommand_Action_Language"))
            }
            Button(action: onProfile) {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .frame(minWidth: 44, minHeight: 44)
                    .background(palette.accentSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(localized("Settings"))
        }
        .foregroundStyle(palette.secondary)
        .buttonStyle(PPProHomeControlStyle())
        .fixedSize(horizontal: true, vertical: false)
    }

    private var headerGreeting: String {
        snapshot.greeting.isEmpty ? snapshot.workspaceEyebrow : snapshot.greeting
    }

    private var formattedRoleSummary: String {
        snapshot.roleSummary
            .components(separatedBy: " & ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var accountIdentity: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !headerGreeting.isEmpty {
                Text(headerGreeting)
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
            }
            Text(snapshot.displayName.isEmpty ? localized("PulseCommand_BrandName") : snapshot.displayName)
                .font(PPProType.bold(26, relativeTo: .title2))
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !snapshot.workspaceEyebrow.isEmpty && snapshot.workspaceEyebrow != headerGreeting {
                Text(snapshot.workspaceEyebrow)
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !formattedRoleSummary.isEmpty {
                Text(formattedRoleSummary)
                    .font(PPProType.medium(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(isAccessibilitySize ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }

    private var phoneIdentity: some View {
        HStack(spacing: 9) {
            PPProAvatarView(urlString: snapshot.avatarURLString, fallback: avatarInitials)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if !headerGreeting.isEmpty {
                    Text(headerGreeting)
                        .font(PPProType.medium(14, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }
                HStack(spacing: 5) {
                    Text(snapshot.displayName.isEmpty ? localized("PulseCommand_BrandName") : snapshot.displayName)
                        .font(PPProType.bold(19, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var phoneUtilities: some View {
        HStack(spacing: 0) {
            Button(action: openNotifications) {
                Image(systemName: "bell")
                    .overlay(alignment: .topTrailing) {
                        if snapshot.inboxUnreadCount > 0 {
                            Circle().fill(palette.accent)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().stroke(palette.surface, lineWidth: 1))
                                .offset(y: -3)
                        }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(localized("NotificationsTitle"))
            .accessibilityValue(PPProHomeLabel.count(snapshot.inboxUnreadCount))
            .accessibilityIdentifier("pro.home.header.notifications")
            if let onLanguage {
                Button(action: onLanguage) {
                    Image(systemName: "globe").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(localized("PulseCommand_Action_Language"))
            }
            Button(action: onProfile) {
                Image(systemName: "gearshape").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(localized("Settings"))
        }
        .font(.system(size: 19, weight: .regular))
        .foregroundStyle(palette.secondary)
        .buttonStyle(PPProHomeControlStyle())
        .fixedSize()
    }

    private var commandBar: some View {
        let layout = sizeCategory >= .extraExtraLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            avatarMenu.frame(maxWidth: .infinity, alignment: .leading)
            phoneUtilities
        }
        .padding(.top, 6)
        .environment(\.locale, Locale(identifier: Language.currentLanguageCode()))
        .id("pro.home.top")
    }

    private var avatarInitials: String {
        let parts = snapshot.displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map(String.init)
        let joined = parts.joined().uppercased()
        return joined.isEmpty ? "PP" : joined
    }

    // MARK: Attention band

    @ViewBuilder
    private var attentionBand: some View {
        let scope = self.scope

        VStack(alignment: .leading, spacing: PPProPulseRhythm.stackGap) {
            if snapshot.isOperationalDegraded {
                degradedBanner
            }

            if let lead = scope.leadSignal {
                PPProAttentionStage(
                    signal: lead,
                    tier: scope.tier,
                    capabilityTitle: scope.capabilityTitle(for: lead, in: snapshot),
                    palette: palette,
                    isRTL: isRTL,
                    reduceMotion: !allowsWorkspaceMotion,
                    namespace: pulseNamespace,
                    onFocus: { focusSignal(lead) },
                    onExecute: { onActionTarget(lead.actionTarget.makeDescriptor()) },
                    onWorkspace: { onWorkspaceTarget(lead.actionTarget.makeWorkspaceDescriptor()) }
                )
                .id(lead.id)
                .transition(workspaceContentTransition)
                .opacity(appeared || !allowsWorkspaceMotion ? 1 : 0)
                .offset(y: appeared || !allowsWorkspaceMotion ? 0 : 10)
                .animation(allowsWorkspaceMotion ? PPProMotion.entrance : nil, value: appeared)

                ForEach(Array(scope.ledger.enumerated()), id: \.element.id) { index, signal in
                    PPProLedgerRow(
                        signal: signal,
                        fraction: scope.meterFraction(signal),
                        isActionable: PPProPulseScope.isActionable(signal),
                        palette: palette,
                        isRTL: isRTL,
                        reduceMotion: !allowsWorkspaceMotion,
                        namespace: pulseNamespace,
                        onOpen: { focusSignal(signal) }
                    )
                    .transition(workspaceContentTransition)
                    .opacity(appeared || !allowsWorkspaceMotion ? 1 : 0)
                    .offset(y: appeared || !allowsWorkspaceMotion ? 0 : 8)
                    .animation(
                        allowsWorkspaceMotion ? PPProMotion.entrance.delay(PPProMotion.entranceDelay(index + 1)) : nil,
                        value: appeared
                    )
                }
            } else if snapshot.isOperationalLoading {
                streamingState
                    .transition(.opacity)
            } else if scope.hasCapabilities && !snapshot.isOperationalDegraded {
                allClearNotice
                    .transition(.opacity)
            }
        }
        // Rank/lead changes animate by domain identity; badge-only refreshes
        // never replay the entrance or create replacement command state.
        .animation(workspaceAnimation, value: [scope.leadSignal?.id ?? ""] + scope.ledger.map(\.id))
    }

    private var streamingState: some View {
        HStack(spacing: 11) {
            ProgressView().tint(palette.accentText)
            VStack(alignment: .leading, spacing: 2) {
                Text(localized("PulseCommand_LoadingOperational"))
                    .font(PPProType.medium(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.text)
                Text(localized("PulseCommand_LoadingOperationalSubtitle"))
                    .font(PPProType.regular(11, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(isAccessibilitySize ? 5 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette)
        .accessibilityElement(children: .combine)
    }

    /// All-clear is a statement, not a control.
    ///
    /// It used to be a full-width button routing to
    /// `store.selectedCapability ?? snapshot.capabilities.first`. Under the
    /// default "all" lens `selectedCapability` is nil, so a card reading "no
    /// pending decisions" silently opened whichever capability Objective-C
    /// happened to append first — marketplace. The destination was an artifact of
    /// array order. Every real destination is one tap away in the band directly
    /// below, so this no longer pretends to be one.
    private var allClearNotice: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(palette.accentSoft)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: PPProGlyph.large, weight: .semibold))
                    .foregroundStyle(palette.accentText)
            }
            .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(localized("PulseCommand_NoPendingDecisions"))
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                    .lineLimit(isAccessibilitySize ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                // Names the lens when one is applied, so "nothing pending" is
                // scoped rather than an unqualified claim about everything.
                if let lensTitle = scope.lensTitle {
                    Text(lensTitle)
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette)
        .accessibilityElement(children: .combine)
    }

    private var degradedBanner: some View {
        let canRetry = snapshot.canRetryOperationalData
        return Button {
            guard canRetry else { return }
            activate("__retryCommandData")
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: PPProGlyph.medium, weight: .semibold))
                    .foregroundStyle(palette.accentText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(localized("PulseCommand_DegradedTitle"))
                        .font(PPProType.bold(13, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(localized("PulseCommand_DegradedSubtitle"))
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if canRetry {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: PPProGlyph.small, weight: .bold))
                        .foregroundStyle(palette.accentText)
                        .accessibilityHidden(true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: canRetry ? 44 : 0)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .fill(palette.accentSoft)
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(!canRetry)
        .accessibilityElement(children: .combine)
        .accessibilityHint(canRetry ? localized("PulseCommand_Retry") : "")
    }

    // MARK: Terminal states

    private var bootingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(palette.accentText)
                .controlSize(.large)
            Text(localized("PulseCommand_LoadingOperational"))
                .font(PPProType.medium(13, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .accessibilityElement(children: .combine)
    }

    /// Reachable only because the boot spinner is now time-bounded. Offers the
    /// existing `__retryCommandData` route, which restarts the Objective-C
    /// listeners — a client-side refresh, not a mutation.
    private var stalledState: some View {
        centeredNotice(
            symbol: "arrow.triangle.2.circlepath",
            title: localized("PulseCommand_DegradedTitle"),
            message: localized("PulseCommand_DegradedSubtitle"),
            actionTitle: localized("PulseCommand_Retry"),
            action: { activate("__retryCommandData") }
        )
    }

    /// Objective-C resolved and granted nothing. Previously unreachable.
    private var lockedState: some View {
        centeredNotice(
            symbol: "lock.fill",
            title: localized("MenuMap_Locked_Title"),
            message: localized("MenuMap_Locked_Subtitle"),
            actionTitle: nil,
            action: nil
        )
    }

    /// Inline variant, for when the operator has a session but no capability.
    private var lockedNotice: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(palette.accentSoft)
                Image(systemName: "lock.fill")
                    .font(.system(size: PPProGlyph.large, weight: .semibold))
                    .foregroundStyle(palette.secondary)
            }
            .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
            .accessibilityHidden(true)

            Text(localized("StatusNoPartnerAccess"))
                .font(PPProType.medium(14, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette)
        .accessibilityElement(children: .combine)
    }

    private func centeredNotice(
        symbol: String,
        title: String,
        message: String,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: PPProRadius.card, style: .continuous)
                    .fill(palette.accentSoft)
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(palette.accentText)
            }
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)

            VStack(spacing: 5) {
                Text(title)
                    .font(PPProType.bold(17, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(PPProType.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 46)
                        .background(
                            Capsule().fill(palette.accent)
                        )
                }
                .buttonStyle(PPProCommandPressStyle())
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Focus layer

    private func focusLayer(_ signal: PPProCommandSignal) -> some View {
        PPProCommandFocusView(
            signal: signal,
            capabilityTitle: scope.capabilityTitle(for: signal, in: snapshot),
            actionTarget: signal.actionTarget,
            isRTL: isRTL,
            palette: palette,
            reduceMotion: reduceMotion,
            namespace: pulseNamespace,
            onBack: dismissFocus,
            onExecute: { onActionTarget(signal.actionTarget.makeDescriptor()) },
            onOpenDetails: { onActionTarget(signal.actionTarget.makeDetailsDescriptor()) },
            onOpenWorkspace: { onWorkspaceTarget(signal.actionTarget.makeWorkspaceDescriptor()) },
            onQuickAction: { action in
                onActionTarget(signal.actionTarget.makeQuickActionDescriptor(action))
            }
        )
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .scale(scale: 0.97).combined(with: .opacity),
            removal: .opacity
        ))
        .accessibilityAddTraits(.isModal)
        .zIndex(2)
    }

    // MARK: Behaviour

    /// The workspace picker changes scope without pushing a destination.
    private func selectLens(_ id: String) {
        guard id != store.selectedCapabilityID,
              id == "all" || store.workspaceLenses.contains(where: { $0.id == id }) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(workspaceAnimation) {
            store.selectedCapabilityID = id
        }
    }

    private func focusSignal(_ signal: PPProCommandSignal) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        if signal.id == "notifications" {
            let route = signal.routeTag.isEmpty ? "notificationsInbox" : signal.routeTag
            activate(route)
            return
        }
        withAnimation(reduceMotion ? nil : PPProMotion.stageChange) {
            store.focusedSignalID = signal.id
        }
    }

    private func dismissFocus() {
        withAnimation(reduceMotion ? nil : PPProMotion.stageChange) {
            store.focusedSignalID = nil
        }
    }

    /// Emits an existing Objective-C route tag. `pp_routeCommandCenterRoute:`
    /// re-checks it at dispatch and still requires the permission-built XLForm
    /// row to exist, so nothing here can reach an unauthorized destination.
    private func activate(_ route: String) {
        guard !route.isEmpty else { return }
        onRoute(route)
    }
}

private struct PPProMoreDestinationView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void
    let onProfile: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        PPProMoreView(
            capabilities: snapshot.capabilities,
            canAccessBranches: snapshot.canAccessBranches,
            displayName: snapshot.displayName,
            roleSummary: snapshot.roleSummary,
            avatarURLString: snapshot.avatarURLString,
            supportUnreadCount: snapshot.supportUnreadCount,
            inboxUnreadCount: snapshot.inboxUnreadCount,
            workspaceCount: snapshot.workspaceCount,
            palette: palette,
            isRTL: snapshot.isRTL,
            onRoute: onRoute,
            onProfile: onProfile
        )
        .environment(\.layoutDirection, snapshot.isRTL ? .rightToLeft : .leftToRight)
    }
}

private struct PPProMenuMapDestinationView: View {
    @ObservedObject var store: PPProCommandCenterStore
    let onRoute: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var snapshot: PPProCommandCenterSnapshot { store.snapshot }
    private var palette: PPProPalette { .resolve(colorScheme) }

    var body: some View {
        PPProMenuMapView(
            capabilities: snapshot.capabilities,
            displayName: snapshot.displayName,
            roleSummary: snapshot.roleSummary,
            inboxUnreadCount: snapshot.inboxUnreadCount,
            supportUnreadCount: snapshot.supportUnreadCount,
            palette: palette,
            isRTL: snapshot.isRTL,
            reduceMotion: reduceMotion,
            onRoute: onRoute
        )
        .environment(\.layoutDirection, snapshot.isRTL ? .rightToLeft : .leftToRight)
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// MARK: - More Destination · Sovereign Command & Governance Deck (NextGen V6)
//
// Reinvented from first principles as a dual-console command deck for iPhone & iPad.
// Routes remain owned by ObjC: emits existing route tags to AdminDashboardViewController.
// Preserves exact authorization gating while elevating provider identity, live telemetry,
// and deliberate ergonomic separation between handheld iPhone and widescreen iPadOS.
// ═══════════════════════════════════════════════════════════════════════════

private struct PPProMoreView: View {
    let capabilities: [PPProCommandCapability]
    let canAccessBranches: Bool
    var displayName: String = ""
    var roleSummary: String = ""
    var avatarURLString: String = ""
    var supportUnreadCount: Int = 0
    var inboxUnreadCount: Int = 0
    var workspaceCount: Int = 0
    let palette: PPProPalette
    let isRTL: Bool
    let onRoute: (String) -> Void
    let onProfile: () -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }

    // MARK: Entry & Section Models

    private struct MoreEntry: Identifiable, Equatable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let badgeCount: Int
        let domainColor: Color
        let isPrimaryAction: Bool
    }

    private struct MoreSection: Identifiable {
        let id: String
        let title: String
        let eyebrow: String
        let symbol: String
        let entries: [MoreEntry]
    }

    // MARK: Role Tag Derivation

    private var roleTags: [String] {
        guard !roleSummary.isEmpty else { return [] }
        return roleSummary
            .components(separatedBy: CharacterSet(charactersIn: "&,•·|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var avatarInitials: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "P" }
        let parts = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        if parts.count >= 2, let first = parts[0].first, let second = parts[1].first {
            return "\(first)\(second)"
        } else if let first = trimmed.first {
            return String(first)
        }
        return "P"
    }

    private var resolvedDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return isRTL ? "منشأة بيور بيتس المعتمدة" : "Verified PurePets Provider"
    }

    // MARK: Section Derivations (Protected Gates Preserved)

    private var operationalEntries: [MoreEntry] {
        let ids = Set(capabilities.map(\.id))
        let hasAnyWorkspace = !capabilities.isEmpty
        let hasFulfillment = ids.contains("fulfillment")
        var list: [MoreEntry] = []

        if hasAnyWorkspace {
            list.append(MoreEntry(
                id: "providerSupportChats",
                title: localized("ch_provider_support_chats_title"),
                subtitle: Language.get("ProMore_SupportChats_Subtitle", alter: "الرد الفوري على استفسارات ورسائل العملاء"),
                symbol: "bubble.left.and.bubble.right.fill",
                badgeCount: supportUnreadCount,
                domainColor: palette.accent,
                isPrimaryAction: true
            ))
        }

        if hasFulfillment {
            list.append(MoreEntry(
                id: "fulfillmentOrders",
                title: localized("Fulfillment_Title"),
                subtitle: Language.get("ProMore_Fulfillment_Subtitle", alter: "تجهيز وفحص وتسليم طلبات المنتجات والخدمات"),
                symbol: "shippingbox.fill",
                badgeCount: 0,
                domainColor: Color(uiColor: .ppQuickActionShopping),
                isPrimaryAction: true
            ))
        }

        if canAccessBranches {
            list.append(MoreEntry(
                id: "branchesManagement",
                title: localized("MarketplaceBranches_Manage"),
                subtitle: Language.get("ProMore_Branches_Subtitle", alter: "فروع الاستلام ومواقع التسليم وساعات العمل المعتمدة"),
                symbol: "building.2.fill",
                badgeCount: 0,
                domainColor: Color(uiColor: .ppInfo),
                isPrimaryAction: false
            ))
        }

        if ids.contains("deliveryCompany"),
           PPDeliveryCompanyService.shared().verifiedProfile?.canViewMembers() == true {
            list.append(MoreEntry(
                id: "deliveryCompanyMembers",
                title: localized("DeliveryCompany_Tab_Members"),
                subtitle: Language.get("ProMore_DeliveryMembers_Subtitle", alter: "طاقم التوصيل وتوزيع خطوط السير الميدانية"),
                symbol: "person.2.fill",
                badgeCount: 0,
                domainColor: Color(uiColor: .ppQuickActionAnimals),
                isPrimaryAction: false
            ))
        }

        return list
    }

    private var governanceEntries: [MoreEntry] {
        guard !capabilities.isEmpty else { return [] }
        return [
            MoreEntry(
                id: "companyProfile",
                title: Language.isRTL() ? "ملف المنشأة التجاري" : "Company & Facility Profile",
                subtitle: Language.isRTL() ? "الاسم التجاري، الشعار، معرض الصور ونطاق الخدمة في قطر" : "Trade name, logo, cover showcase and location in Qatar",
                symbol: "building.2.crop.circle.fill",
                badgeCount: 0,
                domainColor: palette.accent,
                isPrimaryAction: true
            ),
            MoreEntry(
                id: "profileSettings",
                title: Language.isRTL() ? "الحساب والإعدادات الشخصية" : "User Profile & Account",
                subtitle: Language.isRTL() ? "البيانات الشخصية، تفضيلات المظهر واللغة وإدارة الجلسة" : "Personal details, theme, language and session security",
                symbol: "person.crop.circle.fill",
                badgeCount: 0,
                domainColor: Color(uiColor: .ppQuickActionCommunity),
                isPrimaryAction: false
            ),
            MoreEntry(
                id: "notificationSettings",
                title: localized("NotificationSettings"),
                subtitle: Language.get("ProMore_Notifications_Subtitle", alter: "قنوات التنبيه الفوري والأصوات وتحديثات الحساب"),
                symbol: "bell.badge.fill",
                badgeCount: 0,
                domainColor: Color(uiColor: .ppCareAccent),
                isPrimaryAction: false
            )
        ]
    }

    private var sections: [MoreSection] {
        var result: [MoreSection] = []
        let ops = operationalEntries
        if !ops.isEmpty {
            result.append(MoreSection(
                id: "operations",
                title: Language.get("ProMore_Section_Operations", alter: "مركز العمليات الميدانية والتجارية"),
                eyebrow: Language.get("ProMore_Section_Operations_Eyebrow", alter: "العمليات الحية والخدمات"),
                symbol: "bolt.horizontal.circle.fill",
                entries: ops
            ))
        }
        let gov = governanceEntries
        if !gov.isEmpty {
            result.append(MoreSection(
                id: "governance",
                title: Language.get("ProMore_Section_System", alter: "المنظومة والتهيئة المعتمدة"),
                eyebrow: Language.get("ProMore_Section_System_Eyebrow", alter: "إدارة الحساب والمنشأة"),
                symbol: "shield.lefthalf.filled",
                entries: gov
            ))
        }
        return result
    }

    // MARK: Body

    var body: some View {
        GeometryReader { proxy in
            let isWideStudio = proxy.size.width >= 640 && horizontalSizeClass == .regular

            ZStack {
                palette.canvas.ignoresSafeArea()

                if capabilities.isEmpty {
                    lockedState
                } else if isWideStudio {
                    iPadStudioLayout(containerWidth: proxy.size.width)
                } else {
                    iPhoneCompactLayout
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            guard !appeared else { return }
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(PPProMotion.entrance) {
                    appeared = true
                }
            }
        }
    }

    // MARK: - iPhone Compact Composition

    private var iPhoneCompactLayout: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: PPProPulseRhythm.spineGap) {
                sovereignMastheadCompact

                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    sectionView(section, isGrid: false)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared || reduceMotion ? 0 : 16)
                        .animation(reduceMotion ? .none : PPProMotion.entrance.delay(PPProMotion.entranceDelay(index + 1)), value: appeared)
                }
            }
            .padding(.horizontal, PPProPulseRhythm.screenMargin)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
    }

    // MARK: - iPad Studio Composition (Dual-Wing Console)

    private func iPadStudioLayout(containerWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 20) {
            // Leading Wing: Sovereign Dossier Card
            ScrollView(.vertical, showsIndicators: false) {
                iPadDossierCard
                    .padding(.top, 14)
                    .padding(.bottom, 28)
            }
            .frame(width: min(max(containerWidth * 0.36, 320), 380))

            // Trailing Wing: Tactical Operations & Governance Grids
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 22) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        sectionView(section, isGrid: true)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared || reduceMotion ? 0 : 18)
                            .animation(reduceMotion ? .none : PPProMotion.entrance.delay(PPProMotion.entranceDelay(index + 1)), value: appeared)
                    }
                }
                .padding(.top, 14)
                .padding(.bottom, 36)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Sovereign Masthead (iPhone Compact)

    private var sovereignMastheadCompact: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    PPProAvatarView(urlString: avatarURLString, fallback: avatarInitials)
                        .frame(width: 54, height: 54)
                        .overlay {
                            Circle().stroke(palette.hairline, lineWidth: 1.2)
                        }

                    ZStack {
                        Circle()
                            .fill(Color(uiColor: .systemBackground))
                            .frame(width: 19, height: 19)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .offset(x: isRTL ? -2 : 2, y: 2)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(resolvedDisplayName)
                            .font(PPProType.bold(18, relativeTo: .headline))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(uiColor: .ppSuccess))
                                .frame(width: 6, height: 6)
                            Text(Language.get("ProMore_Verified_Partner", alter: "مزود معتمد"))
                                .font(PPProType.bold(10, relativeTo: .caption2))
                                .foregroundStyle(Color(uiColor: .ppSuccess))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(uiColor: .ppSuccess).opacity(0.12), in: Capsule())
                    }

                    Text(String(format: Language.get("ProMore_Active_Workspaces_Format", alter: "%d مساحات عمل مفعلة"), workspaceCount))
                        .font(PPProType.medium(12, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }

                Spacer(minLength: 0)

                Button(action: onProfile) {
                    ZStack {
                        RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                            .fill(palette.surfaceElevated)
                        RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                            .stroke(palette.hairline, lineWidth: 0.8)
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.text)
                    }
                    .frame(width: 42, height: 42)
                    .shadow(color: palette.shadow, radius: 6, y: 2)
                }
                .buttonStyle(PPProCommandPressStyle())
                .accessibilityLabel(localized("ProfileSettings"))
                .accessibilityHint(localized("ProfileSettings"))
            }

            if !roleTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(roleTags, id: \.self) { tag in
                            Text(tag)
                                .font(PPProType.medium(11, relativeTo: .caption2))
                                .foregroundStyle(palette.text.opacity(0.85))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(palette.hairline.opacity(0.5), lineWidth: 0.5)
                                }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(roleSummary)
            }
        }
        .padding(16)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette, elevated: true)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 12)
        .animation(reduceMotion ? .none : PPProMotion.entrance, value: appeared)
    }

    // MARK: - iPad Dossier Card (Leading Wing)

    private var iPadDossierCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Identity Masthead
            VStack(alignment: .center, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(palette.accentSoft)
                        .frame(width: 82, height: 82)

                    PPProAvatarView(urlString: avatarURLString, fallback: avatarInitials)
                        .frame(width: 74, height: 74)
                        .overlay {
                            Circle().stroke(palette.accent, lineWidth: 1.8)
                        }

                    ZStack {
                        Circle()
                            .fill(Color(uiColor: .systemBackground))
                            .frame(width: 26, height: 26)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(palette.accent)
                    }
                    .offset(x: isRTL ? -3 : 3, y: 3)
                }

                VStack(spacing: 4) {
                    Text(resolvedDisplayName)
                        .font(PPProType.bold(20, relativeTo: .title3))
                        .foregroundStyle(palette.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(uiColor: .ppSuccess))
                            .frame(width: 7, height: 7)
                        Text(Language.get("ProMore_Verified_Partner", alter: "مزود معتمد"))
                            .font(PPProType.bold(11, relativeTo: .caption))
                            .foregroundStyle(Color(uiColor: .ppSuccess))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(uiColor: .ppSuccess).opacity(0.12), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)

            Divider()
                .background(palette.hairline)

            // Telemetry & Vitals
            VStack(alignment: .leading, spacing: 10) {
                Text(Language.get("ProMore_Dossier_Title", alter: "ملف الاعتماد والسيادة"))
                    .font(PPProType.bold(12, relativeTo: .caption))
                    .foregroundStyle(palette.accentText)
                    .textCase(.uppercase)

                HStack(spacing: 12) {
                    vitalBadge(
                        title: Language.get("ProMore_Active_Workspaces_Format", alter: "%d مساحات"),
                        value: "\(workspaceCount)",
                        symbol: "square.grid.2x2.fill",
                        tint: palette.accent
                    )

                    vitalBadge(
                        title: Language.get("ProMore_Support_Badge_Format", alter: "%d استفسارات"),
                        value: "\(supportUnreadCount)",
                        symbol: "bubble.left.and.bubble.right.fill",
                        tint: supportUnreadCount > 0 ? Color(uiColor: .ppWarning) : palette.secondary
                    )
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(uiColor: .ppSuccess))
                        .frame(width: 6, height: 6)
                    Text(Language.get("ProMore_Operational_Status", alter: "المنظومة السيادية نشطة"))
                        .font(PPProType.medium(11, relativeTo: .caption2))
                        .foregroundStyle(palette.secondary)
                }
                .padding(.top, 4)
            }

            // Tag Cloud
            if !roleTags.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Language.get("PulseCommand_RoleFamily", alter: "القدرات المعتمدة"))
                        .font(PPProType.bold(11, relativeTo: .caption2))
                        .foregroundStyle(palette.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(roleTags, id: \.self) { tag in
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                Text(tag)
                                    .font(PPProType.medium(12, relativeTo: .caption))
                                    .foregroundStyle(palette.text)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(palette.hairline.opacity(0.6), lineWidth: 0.8)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 12)

            // Direct Support Trigger
            Button(action: {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onRoute("providerSupportChats")
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(Language.get("ProMore_Fast_Support_Action", alter: "فتح محادثات الدعم الفوري"))
                        .font(PPProType.bold(13, relativeTo: .subheadline))
                    Spacer(minLength: 0)
                    if supportUnreadCount > 0 {
                        Text("\(supportUnreadCount)")
                            .font(PPProType.bold(11, relativeTo: .caption))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.25), in: Capsule())
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
                .shadow(color: palette.accent.opacity(0.3), radius: 8, y: 3)
            }
            .buttonStyle(PPProCommandPressStyle())
            .hoverEffect(.lift)
        }
        .padding(20)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette, elevated: true)
        .opacity(appeared ? 1 : 0)
        .offset(x: appeared || reduceMotion ? 0 : (isRTL ? 20 : -20))
        .animation(reduceMotion ? .none : PPProMotion.entrance, value: appeared)
    }

    private func vitalBadge(title: String, value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(0.12))
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(PPProType.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(palette.text)
                    .monospacedDigit()
                Text(title)
                    .font(PPProType.regular(10, relativeTo: .caption2))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.hairline, lineWidth: 0.6)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Section View

    private func sectionView(_ section: MoreSection, isGrid: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Section Header
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(palette.accentSoft)
                    Image(systemName: section.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.accentText)
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(section.eyebrow)
                        .font(PPProType.bold(10, relativeTo: .caption2))
                        .tracking(isRTL ? 0 : 0.5)
                        .foregroundStyle(palette.accentText)
                        .lineLimit(1)

                    Text(section.title)
                        .font(PPProType.bold(16, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)

            // Items Layout
            if isGrid {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 14),
                        GridItem(.flexible(), spacing: 14)
                    ],
                    spacing: 14
                ) {
                    ForEach(section.entries) { entry in
                        entryCard(entry, isGrid: true)
                    }
                }
            } else {
                VStack(spacing: PPProPulseRhythm.stackGap) {
                    ForEach(section.entries) { entry in
                        entryCard(entry, isGrid: false)
                    }
                }
            }
        }
    }

    // MARK: - Entry Card

    private func entryCard(_ entry: MoreEntry, isGrid: Bool) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if entry.id == "profileSettings" {
                onProfile()
            } else {
                onRoute(entry.id)
            }
        } label: {
            HStack(spacing: 14) {
                // Domain Accent Icon Plate
                ZStack {
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .fill(entry.domainColor.opacity(palette.isDark ? 0.22 : 0.12))

                    Image(systemName: entry.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(entry.domainColor)
                }
                .frame(width: 44, height: 44)
                .overlay {
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .stroke(entry.domainColor.opacity(0.20), lineWidth: 0.8)
                }

                // Title & Subtitle Stack
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.title)
                            .font(PPProType.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)

                        if entry.badgeCount > 0 {
                            Text("\(entry.badgeCount)")
                                .font(PPProType.bold(11, relativeTo: .caption2))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.accent, in: Capsule())
                        }
                    }

                    Text(entry.subtitle)
                        .font(PPProType.regular(12, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(isGrid ? 2 : 1)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                // Trailing Navigation Indicator
                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
                    .foregroundStyle(palette.secondary.opacity(0.55))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, isGrid ? 14 : 12)
            .frame(minHeight: sizeCategory.isAccessibilityCategory ? 70 : 60)
            .ppProCommandSurface(radius: PPProRadius.tile, palette: palette, elevated: entry.isPrimaryAction)
            .contentShape(RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous))
        }
        .buttonStyle(PPProCommandPressStyle())
        .hoverEffect(.lift)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.title)
        .accessibilityValue(entry.badgeCount > 0 ? "\(entry.badgeCount)" : entry.subtitle)
        .accessibilityHint(entry.title)
    }

    // MARK: - Locked / Empty State

    private var lockedState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(palette.accentSoft)
                    .frame(width: 72, height: 72)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(palette.accent)
            }

            VStack(spacing: 6) {
                Text(localized("PulseCommand_Dock_More"))
                    .font(PPProType.bold(20, relativeTo: .title3))
                    .foregroundStyle(palette.text)

                Text(localized("MenuMap_Locked_Subtitle"))
                    .font(PPProType.regular(14, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 60)
        .accessibilityAddTraits(.isStaticText)
    }
}


// ═══════════════════════════════════════════════════════════════════════════
// MARK: - Menu Map (خريطة القدرات)
//
// A pushed atlas of every ENABLED capability, grouped by domain
// identity. Where the Pulse board renders one uniform rose grid, the Menu Map
// gives each domain family its own accent, spine, and plate so Marketplace,
// Delivery, Pharmacy, Care, Notifications and Community each read as a distinct
// world while staying inside the Pure Pets Pro design language.
//
// Contract preservation:
//   • It renders ONLY `snapshot.capabilities` — the same ObjC-gated live set.
//     No capability is invented, hidden, or reordered by authorization here.
//   • Every entry emits its real `routeTag` through `onRoute`, which flows to
//     AdminDashboardViewController's dispatcher. No new routing, no fake data.
//   • The single Notifications entry is derived from the real inbox/support
//     unread counts and routes to the established `notificationsInbox` tag.
//   • Colors resolve through PPDesignTokens domain accents; `isReadOnly` stays
//     a presentation hint, never an authorization decision.
// ═══════════════════════════════════════════════════════════════════════════

/// Domain families. Each is a distinct visual identity built only from existing
/// PPDesignTokens accent colors, so the map never invents brand color.
private enum PPProMenuDomain: String, CaseIterable {
    case notifications
    case commerce      // marketplace / my products
    case pharmacy      // medicine & supplies
    case services      // grooming, training, cleaning…
    case care          // veterinary
    case logistics     // delivery + company deliveries
    case community     // adoption
    case workspace     // anything unmapped stays first-class, never dropped

    /// Section headline localization key.
    var titleKey: String {
        switch self {
        case .notifications: return "MenuMap_Domain_Notifications"
        case .commerce: return "MenuMap_Domain_Commerce"
        case .pharmacy: return "MenuMap_Domain_Pharmacy"
        case .services: return "MenuMap_Domain_Services"
        case .care: return "MenuMap_Domain_Care"
        case .logistics: return "MenuMap_Domain_Logistics"
        case .community: return "MenuMap_Domain_Community"
        case .workspace: return "MenuMap_Domain_Workspace"
        }
    }

    /// Short family caption above the headline.
    var eyebrowKey: String {
        switch self {
        case .notifications: return "MenuMap_Family_Signal"
        case .commerce: return "MenuMap_Family_Storefront"
        case .pharmacy: return "MenuMap_Family_Clinical"
        case .services: return "MenuMap_Family_Studio"
        case .care: return "MenuMap_Family_Medical"
        case .logistics: return "MenuMap_Family_Movement"
        case .community: return "MenuMap_Family_Belonging"
        case .workspace: return "MenuMap_Family_Operations"
        }
    }

    var symbol: String {
        switch self {
        case .notifications: return "bell.badge.fill"
        case .commerce: return "bag.fill"
        case .pharmacy: return "cross.vial.fill"
        case .services: return "scissors"
        case .care: return "cross.case.fill"
        case .logistics: return "shippingbox.fill"
        case .community: return "heart.fill"
        case .workspace: return "square.grid.2x2.fill"
        }
    }

    /// The single authority color for the family — an existing token only.
    var accentUIColor: UIColor {
        switch self {
        case .notifications: return .ppPrimary
        case .commerce: return .ppQuickActionShopping
        case .pharmacy: return .ppInfo
        case .services: return .ppQuickActionServices
        case .care: return .ppCareAccent
        case .logistics: return .ppQuickActionAnimals
        case .community: return .ppAdoptionAccent
        case .workspace: return .ppQuickActionCommunity
        }
    }

    /// Rank so families read in a deliberate hierarchy: what is live and
    /// signal-bearing first, then storefront, clinical, studio, medical,
    /// movement, belonging, and finally any unmapped operations door.
    var order: Int {
        switch self {
        case .notifications: return 0
        case .commerce: return 1
        case .pharmacy: return 2
        case .services: return 3
        case .care: return 4
        case .logistics: return 5
        case .community: return 6
        case .workspace: return 7
        }
    }

    /// Maps a live capability identifier to its domain family. Unknown ids fall
    /// back to `.workspace` so a future capability is still shown, never hidden.
    static func domain(forCapabilityID id: String) -> PPProMenuDomain {
        switch id {
        case "marketplace", "fulfillment": return .commerce
        case "pharmacy": return .pharmacy
        case "services": return .services
        case "veterinary": return .care
        case "delivery", "deliveryCompany": return .logistics
        case "adoption": return .community
        default: return .workspace
        }
    }
}

/// One rendered row inside a Menu Map section. Wraps the live capability so the
/// synthetic Notifications entry (which has no capability descriptor) can share
/// exactly the same row grammar.
private struct PPProMenuEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let symbolName: String
    let routeTag: String
    let badgeCount: Int
    let isReadOnly: Bool
}

private struct PPProMenuSection: Identifiable, Equatable {
    let domain: PPProMenuDomain
    let entries: [PPProMenuEntry]
    var id: String { domain.rawValue }
}

private struct PPProMenuMapView: View {
    let capabilities: [PPProCommandCapability]
    let displayName: String
    let roleSummary: String
    let inboxUnreadCount: Int
    let supportUnreadCount: Int
    let palette: PPProPalette
    let isRTL: Bool
    let reduceMotion: Bool
    let onRoute: (String) -> Void

    @Environment(\.sizeCategory) private var sizeCategory
    @State private var appeared = false

    private func localized(_ key: String) -> String { Language.get(key, alter: nil) }
    private var isAccessibilitySize: Bool { sizeCategory.isAccessibilityCategory }

    /// Groups the live capabilities plus the synthetic Notifications entry into
    /// ordered, identity-distinct sections. Pure derivation — no side effects.
    private var sections: [PPProMenuSection] {
        var buckets: [PPProMenuDomain: [PPProMenuEntry]] = [:]

        // Synthetic Notifications entry, from the real unread signal counts.
        let notificationBadge = inboxUnreadCount + supportUnreadCount
        buckets[.notifications, default: []].append(
            PPProMenuEntry(
                id: "notificationsInbox",
                title: localized("NotificationsTitle"),
                subtitle: localized("MenuMap_Notifications_Subtitle"),
                symbolName: "bell.badge.fill",
                routeTag: "notificationsInbox",
                badgeCount: notificationBadge,
                isReadOnly: false
            )
        )

        for capability in capabilities {
            let domain = PPProMenuDomain.domain(forCapabilityID: capability.id)
            buckets[domain, default: []].append(
                PPProMenuEntry(
                    id: capability.id,
                    title: capability.title,
                    subtitle: capability.subtitle,
                    symbolName: capability.symbolName,
                    routeTag: capability.routeTag,
                    badgeCount: capability.actionCount,
                    isReadOnly: capability.isReadOnly
                )
            )
        }

        return buckets
            .map { PPProMenuSection(domain: $0.key, entries: $0.value) }
            .sorted { $0.domain.order < $1.domain.order }
    }

    /// Total addressable entries, shown as a quiet vitals count in the header.
    private var totalEntries: Int {
        sections.reduce(0) { $0 + $1.entries.count }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                LazyVStack(alignment: .leading, spacing: PPProPulseRhythm.spineGap) {
                    if sections.count <= 1 {
                        // Only the synthetic Notifications family exists: no
                        // provider capability is enabled for this account.
                        lockedState
                    }

                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        sectionView(section, index: index)
                    }
                }
                .padding(.horizontal, PPProPulseRhythm.screenMargin)
                .padding(.top, PPProPulseRhythm.spineGap)
                .padding(.bottom, 28)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .onAppear {
            guard !appeared else { return }
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(PPProMotion.entrance) { appeared = true }
            }
        }
    }

    private var formattedRoleSummary: String {
        roleSummary
            .components(separatedBy: " & ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(localized("MenuMap_Eyebrow"))
                    .font(PPProType.bold(10, relativeTo: .caption2))
                    .tracking(isRTL ? 0 : 0.6)
                    .foregroundStyle(palette.accentText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Quiet vitals pill: how many doors across how many families.
                HStack(spacing: 5) {
                    Text("\(totalEntries)")
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(palette.text)
                    Text(localized("MenuMap_ActiveEntries"))
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                    Text("·")
                        .foregroundStyle(palette.secondary.opacity(0.6))
                    Text("\(sections.count)")
                        .font(PPProType.bold(12, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(palette.text)
                    Text(localized("MenuMap_Families"))
                        .font(PPProType.regular(11, relativeTo: .caption))
                        .foregroundStyle(palette.secondary)
                }
                .accessibilityElement(children: .combine)
            }

            if !displayName.isEmpty || !formattedRoleSummary.isEmpty {
                Text(formattedRoleSummary.isEmpty ? displayName : formattedRoleSummary)
                    .font(PPProType.regular(12, relativeTo: .caption))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(isAccessibilitySize ? 3 : 1)
            }
        }
        .padding(.horizontal, PPProPulseRhythm.screenMargin)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(
            palette.surface
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(palette.hairline)
                        .frame(height: 1 / UIScreen.main.scale)
                }
        )
    }

    // MARK: Section

    private func sectionView(_ section: PPProMenuSection, index: Int) -> some View {
        let accent = Color(uiColor: section.domain.accentUIColor)
        let accentSoft = Color(uiColor: section.domain.accentUIColor
            .withAlphaComponent(palette.isDark ? 0.24 : 0.12))

        return Group {
            if section.entries.count == 1, let entry = section.entries.first {
                singleEntrySectionCard(section: section, entry: entry, accent: accent, accentSoft: accentSoft)
            } else {
                VStack(alignment: .leading, spacing: PPProPulseRhythm.stackGap) {
                    sectionHeader(section, accent: accent, accentSoft: accentSoft)

                    VStack(spacing: 8) {
                        ForEach(section.entries) { entry in
                            entryRow(entry, accent: accent, accentSoft: accentSoft)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                        .fill(palette.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                        .stroke(accent.opacity(palette.isDark ? 0.32 : 0.22), lineWidth: 1)
                )
                .overlay(alignment: isRTL ? .trailing : .leading) {
                    // Domain identity spine: a soft vertical accent edge.
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(accent)
                        .frame(width: 3)
                        .padding(.vertical, 18)
                        .opacity(0.9)
                }
                .shadow(color: palette.shadow, radius: 12, x: 0, y: 6)
                .accessibilityElement(children: .contain)
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 14)
        .animation(
            reduceMotion ? nil : PPProMotion.entrance.delay(PPProMotion.entranceDelay(index)),
            value: appeared
        )
    }

    private func singleEntrySectionCard(
        section: PPProMenuSection,
        entry: PPProMenuEntry,
        accent: Color,
        accentSoft: Color
    ) -> some View {
        let isDisabled = entry.routeTag.isEmpty

        return Button {
            guard !isDisabled else { return }
            onRoute(entry.routeTag)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .fill(accent)
                    Image(systemName: entry.symbolName)
                        .font(.system(size: PPProGlyph.medium, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
                .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(localized(section.domain.eyebrowKey))
                        .font(PPProType.bold(9, relativeTo: .caption2))
                        .tracking(isRTL ? 0 : 0.55)
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    Text(entry.title)
                        .font(PPProType.bold(16, relativeTo: .headline))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 3 : 1)
                        .multilineTextAlignment(.leading)
                    if !entry.subtitle.isEmpty {
                        Text(entry.subtitle)
                            .font(PPProType.regular(11, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(isAccessibilitySize ? 4 : 2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)

                if entry.isReadOnly {
                    Image(systemName: "eye.fill")
                        .font(.system(size: PPProGlyph.small, weight: .bold))
                        .foregroundStyle(palette.secondary)
                        .accessibilityHidden(true)
                } else if entry.badgeCount > 0 {
                    Text(entry.badgeCount > 99 ? "99+" : "\(entry.badgeCount)")
                        .font(PPProType.bold(11, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 22)
                        .background(Capsule().fill(accent))
                        .accessibilityHidden(true)
                }

                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
                    .foregroundStyle(accent.opacity(0.8))
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: isAccessibilitySize ? 80 : 68, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.stage, style: .continuous)
                    .stroke(accent.opacity(palette.isDark ? 0.32 : 0.22), lineWidth: 1)
            )
            .overlay(alignment: isRTL ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent)
                    .frame(width: 3)
                    .padding(.vertical, 16)
                    .opacity(0.9)
            }
            .shadow(color: palette.shadow, radius: 12, x: 0, y: 6)
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.title)
        .accessibilityValue(
            entry.isReadOnly
                ? localized("MenuMap_ReadOnly")
                : (entry.badgeCount > 0 ? "\(entry.badgeCount)" : "")
        )
        .accessibilityHint(entry.subtitle)
    }

    private func sectionHeader(
        _ section: PPProMenuSection,
        accent: Color,
        accentSoft: Color
    ) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(accent)
                Image(systemName: section.domain.symbol)
                    .font(.system(size: PPProGlyph.medium, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: PPProGlyph.plateMedium, height: PPProGlyph.plateMedium)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(localized(section.domain.eyebrowKey))
                    .font(PPProType.bold(9, relativeTo: .caption2))
                    .tracking(isRTL ? 0 : 0.55)
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Text(localized(section.domain.titleKey))
                    .font(PPProType.bold(16, relativeTo: .headline))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 0)

            Text("\(section.entries.count)")
                .font(PPProType.bold(12, relativeTo: .caption))
                .monospacedDigit()
                .foregroundStyle(accent)
                .padding(.horizontal, 9)
                .frame(minHeight: 24)
                .background(Capsule().fill(accentSoft))
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(localized(section.domain.titleKey))
        .accessibilityValue("\(section.entries.count)")
    }

    // MARK: Entry row

    private func entryRow(
        _ entry: PPProMenuEntry,
        accent: Color,
        accentSoft: Color
    ) -> some View {
        let isDisabled = entry.routeTag.isEmpty

        return Button {
            guard !isDisabled else { return }
            // Server re-checks ownership/scope/permission on the pushed screen;
            // this only emits the established route tag.
            onRoute(entry.routeTag)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                        .fill(accentSoft)
                    Image(systemName: entry.symbolName)
                        .font(.system(size: PPProGlyph.medium, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: PPProGlyph.plateLarge, height: PPProGlyph.plateLarge)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(PPProType.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(palette.text)
                        .lineLimit(isAccessibilitySize ? 3 : 1)
                        .multilineTextAlignment(.leading)
                    if !entry.subtitle.isEmpty {
                        Text(entry.subtitle)
                            .font(PPProType.regular(11, relativeTo: .caption))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(isAccessibilitySize ? 4 : 2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)

                if entry.isReadOnly {
                    Image(systemName: "eye.fill")
                        .font(.system(size: PPProGlyph.small, weight: .bold))
                        .foregroundStyle(palette.secondary)
                        .accessibilityHidden(true)
                } else if entry.badgeCount > 0 {
                    Text(entry.badgeCount > 99 ? "99+" : "\(entry.badgeCount)")
                        .font(PPProType.bold(11, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 22)
                        .background(Capsule().fill(accent))
                        .accessibilityHidden(true)
                }

                Image(systemName: isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: PPProGlyph.small, weight: .bold))
                    .foregroundStyle(accent.opacity(0.8))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: isAccessibilitySize ? 72 : 60)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .fill(palette.canvas.opacity(palette.isDark ? 0.5 : 0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PPProRadius.tile, style: .continuous)
                    .stroke(palette.hairline, lineWidth: 0.8)
            )
        }
        .buttonStyle(PPProCommandPressStyle())
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.title)
        .accessibilityValue(
            entry.isReadOnly
                ? localized("MenuMap_ReadOnly")
                : (entry.badgeCount > 0 ? "\(entry.badgeCount)" : "")
        )
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Empty / locked

    private var lockedState: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 26, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(palette.secondary)
            Text(localized("MenuMap_Locked_Title"))
                .font(PPProType.bold(15, relativeTo: .headline))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
            Text(localized("MenuMap_Locked_Subtitle"))
                .font(PPProType.regular(12, relativeTo: .caption))
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 18)
        .ppProCommandSurface(radius: PPProRadius.card, palette: palette)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#if DEBUG
struct PPProPulseView_Previews: PreviewProvider {
    static var mockStore: PPProCommandCenterStore {
        let store = PPProCommandCenterStore()
        let capabilities = [
            PPProCommandCapability(
                id: "products",
                title: "منتجاتي",
                subtitle: "إدارة المخزون والتسعير",
                symbolName: "bag.fill",
                routeTag: "products",
                actionCount: 0,
                isReadOnly: false
            ),
            PPProCommandCapability(
                id: "pharmacy",
                title: "الصيدلية",
                subtitle: "الوصفات الطبية والأدوية",
                symbolName: "cross.case.fill",
                routeTag: "pharmacy",
                actionCount: 0,
                isReadOnly: false
            ),
            PPProCommandCapability(
                id: "services",
                title: "طلبات الخدمة",
                subtitle: "حجوزات وخدمات العناية",
                symbolName: "scissors",
                routeTag: "services",
                actionCount: 0,
                isReadOnly: false
            ),
            PPProCommandCapability(
                id: "veterinarian",
                title: "طبيب بيطري",
                subtitle: "الاستشارات والفحوصات",
                symbolName: "stethoscope",
                routeTag: "vet",
                actionCount: 0,
                isReadOnly: false
            ),
            PPProCommandCapability(
                id: "deliveries",
                title: "توصيلات الشركة",
                subtitle: "المهام اللوجستية وتتبع الشحنات",
                symbolName: "shippingbox.fill",
                routeTag: "deliveries",
                actionCount: 0,
                isReadOnly: false
            ),
            PPProCommandCapability(
                id: "adoption",
                title: "إدارة التبني",
                subtitle: "طلبات وعروض التبني",
                symbolName: "pawprint.fill",
                routeTag: "adoption",
                actionCount: 0,
                isReadOnly: false
            )
        ]

        let signal = PPProCommandSignal(
            id: "notif-1",
            capabilityIDs: [],
            title: "الإشعارات",
            subtitle: "لديك ٧ إشعار غير مقروء في مركز التنبيهات. تفقّد التحديثات وطلبات العمل الجديدة.",
            symbolName: "bell.fill",
            routeTag: "notifications",
            badgeCount: 7,
            priority: .elevated,
            isUnseen: true,
            actionTarget: PPProCommandActionTarget(descriptor: nil, fallbackWorkspaceRouteTag: "notifications")
        )

        let snapshot = PPProCommandCenterSnapshot(
            workspaceEyebrow: "مشغّل معتمد",
            greeting: "مساء الخير",
            displayName: "mohamed samray",
            roleSummary: "منتجاتي & الصيدلية & طلبات الخدمة & طبيب بيطري & توصيلات الشركة & إدارة التبني",
            avatarURLString: "",
            isRTL: true,
            workspaceCount: 6,
            actionCount: 1,
            inboxUnreadCount: 7,
            supportUnreadCount: 0,
            isOperationalLoading: false,
            isOperationalDegraded: false,
            canRetryOperationalData: false,
            capabilities: capabilities,
            signals: [signal]
        )

        store.apply(snapshot)
        return store
    }

    static var previews: some View {
        Group {
            // iPhone Compact — Arabic RTL
            PPProPulseView(
                store: mockStore,
                onRoute: { _ in },
                onActionTarget: { _ in },
                onWorkspaceTarget: { _ in },
                onProfile: {}
            )
            .previewDevice("iPhone 15 Pro")
            .previewDisplayName("iPhone Compact (Arabic RTL)")
            .environment(\.layoutDirection, .rightToLeft)

            // iPad Dual-Surface — Arabic RTL
            PPProPulseView(
                store: mockStore,
                onRoute: { _ in },
                onActionTarget: { _ in },
                onWorkspaceTarget: { _ in },
                onProfile: {}
            )
            .previewDevice("iPad Pro (11-inch) (4th generation)")
            .previewDisplayName("iPad Dual-Surface (Arabic RTL)")
            .environment(\.horizontalSizeClass, .regular)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

struct PPProMoreView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            // iPhone Compact — Arabic RTL
            PPProMoreDestinationView(
                store: PPProPulseView_Previews.mockStore,
                onRoute: { _ in },
                onProfile: {}
            )
            .previewDevice("iPhone 15 Pro")
            .previewDisplayName("More — iPhone Compact (Arabic RTL)")
            .environment(\.layoutDirection, .rightToLeft)

            // iPhone Compact — English LTR
            PPProMoreDestinationView(
                store: PPProPulseView_Previews.mockStore,
                onRoute: { _ in },
                onProfile: {}
            )
            .previewDevice("iPhone 15 Pro")
            .previewDisplayName("More — iPhone Compact (English LTR)")
            .environment(\.layoutDirection, .leftToRight)

            // iPad Pro Studio Console — Arabic RTL
            PPProMoreDestinationView(
                store: PPProPulseView_Previews.mockStore,
                onRoute: { _ in },
                onProfile: {}
            )
            .previewDevice("iPad Pro (11-inch) (4th generation)")
            .previewDisplayName("More — iPad Studio Console (Arabic RTL)")
            .environment(\.horizontalSizeClass, .regular)
            .environment(\.layoutDirection, .rightToLeft)

            // iPad Pro Studio Console — English LTR
            PPProMoreDestinationView(
                store: PPProPulseView_Previews.mockStore,
                onRoute: { _ in },
                onProfile: {}
            )
            .previewDevice("iPad Pro (11-inch) (4th generation)")
            .previewDisplayName("More — iPad Studio Console (English LTR)")
            .environment(\.horizontalSizeClass, .regular)
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}
#endif

// MARK: - AION verification station
// One real input keeps SMS autofill, paste, selection and VoiceOver intact.
private struct PPProOTPStation: View {
    let phone: String
    let resendAt: Date
    let onVerify: (String) -> Void
    let onResend: () -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    @State private var code = ""
    @State private var now = Date()
    @State private var consumed = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var palette: PPProPalette { .resolve(scheme) }
    private var remaining: Int { max(0, Int(ceil(resendAt.timeIntervalSince(now)))) }
    private func l(_ key: String) -> String { Language.get(key, alter: nil) }
    private func finish(_ action: () -> Void) {
        guard !consumed else { return }
        consumed = true
        focused = false
        action()
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 52, height: 52)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 17))
                        .accessibilityHidden(true)
                    Spacer()
                    Button { finish(onCancel) } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).accessibilityLabel(l("Cancel"))
                }
                Text(l("ProLoginEnterCode")).font(PPProType.bold(30, relativeTo: .largeTitle)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 5) {
                    Text(l("ProLoginCodeSentTo")).foregroundStyle(palette.secondary)
                    Text(phone).font(PPProType.bold(19)).environment(\.layoutDirection, .leftToRight)
                        .accessibilityLabel(phone)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(l("ProLoginOTPInstruction")).font(PPProType.medium(15)).foregroundStyle(palette.secondary)
                    TextField("000000", text: $code)
                        .font(PPProType.bold(32, relativeTo: .title))
                        .monospacedDigit().multilineTextAlignment(.center)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .environment(\.layoutDirection, .leftToRight)
                        .focused($focused)
                        .padding(.horizontal, 12).frame(minHeight: 64)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 17))
                        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(focused ? palette.accent : palette.hairline, lineWidth: focused ? 1.5 : 1))
                        .accessibilityLabel(l("ProLoginEnterCode")).accessibilityIdentifier("pro.otp.code")
                        .onChange(of: code) { _, value in
                            code = String(value.compactMap { ch -> String? in
                                guard let n = ch.wholeNumberValue, (0...9).contains(n), ch.unicodeScalars.count == 1,
                                      ch.unicodeScalars.first?.properties.numericType == .decimal else { return nil }
                                return String(n)
                            }.prefix(6).joined())
                        }
                    HStack(spacing: 5) {
                        ForEach(0..<6, id: \.self) { index in
                            Capsule().fill(index < code.count ? palette.accent : palette.hairline).frame(height: 3)
                        }
                    }.environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
                }
                Button { finish { onVerify(code) } } label: {
                    Label(l("ProLoginVerify"), systemImage: "arrow.forward")
                        .font(PPProType.bold(18))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(code.count == 6 ? Color.white : palette.secondary)
                        .background(code.count == 6 ? palette.accentStrong : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain).disabled(code.count != 6 || consumed)
                    .accessibilityIdentifier("pro.otp.verify")
                Button { finish(onResend) } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text(l("ProLoginResendCode"))
                        if remaining > 0 { Text(String(format: "%d:%02d", remaining / 60, remaining % 60)).monospacedDigit().environment(\.layoutDirection, .leftToRight) }
                    }.font(PPProType.medium(16)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(remaining == 0 ? palette.accentText : palette.secondary)
                }.buttonStyle(.plain).disabled(remaining > 0 || consumed).accessibilityIdentifier("pro.otp.resend")
            }
            .padding(24).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }.background(palette.canvas)
            .foregroundStyle(palette.text)
            .font(PPProType.regular(16))
            .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
            .onReceive(timer) { now = $0 }
            .task { focused = true }
            .accessibilityAction(.escape) { finish(onCancel) }
    }
}

@objc(PPProOTPHostingController)
final class PPProOTPHostingController: UIViewController {
    private let phone: String
    private let resendAt: Date
    private let verify: (String) -> Void
    private let resend: () -> Void
    private let cancel: () -> Void
    @objc(initWithPhone:resendAt:onVerify:onResend:onCancel:)
    init(phone: String, resendAt: Date, onVerify: @escaping (String) -> Void, onResend: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.phone = phone; self.resendAt = resendAt; self.verify = onVerify; self.resend = onResend; self.cancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        let controller = UIHostingController(rootView: PPProOTPStation(phone: phone, resendAt: resendAt,
            onVerify: { [weak self] code in guard let self else { return }; self.dismiss(animated: true) { self.verify(code) } },
            onResend: { [weak self] in guard let self else { return }; self.dismiss(animated: true, completion: self.resend) },
            onCancel: { [weak self] in guard let self else { return }; self.dismiss(animated: true, completion: self.cancel) }))
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        controller.didMove(toParent: self)
        view.backgroundColor = .ppBackground
        sheetPresentationController?.detents = [.large()]
        sheetPresentationController?.prefersGrabberVisible = false
    }
}
