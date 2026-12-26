//
//  PPProProfileSettingsView.swift
//  PurePetsPro
//
//  Personal identity, preferences and signed-in account controls.

import SwiftUI
import UIKit

// MARK: - Snapshot Model for Objective-C Bridge

@objc(PPProProfileSnapshot)
public final class PPProProfileSnapshot: NSObject {
    @objc public let displayName: String
    @objc public let email: String
    @objc public let phone: String
    @objc public let roleName: String
    @objc public let avatarURL: String?
    @objc public var pendingPhotoURL: String?
    @objc public var companyName = ""
    @objc public let coverURLs: [String]
    @objc public let workspaceTitle: String
    @objc public let statusTitle: String
    @objc public let planSummary: String
    @objc public let currentThemeKey: String
    @objc public let currentLanguageCode: String

    @objc public init(
        displayName: String,
        email: String,
        phone: String,
        roleName: String,
        avatarURL: String?,
        coverURLs: [String],
        workspaceTitle: String,
        statusTitle: String,
        planSummary: String,
        currentThemeKey: String,
        currentLanguageCode: String
    ) {
        self.displayName = displayName
        self.email = email
        self.phone = phone
        self.roleName = roleName
        self.avatarURL = avatarURL
        self.coverURLs = coverURLs
        self.workspaceTitle = workspaceTitle
        self.statusTitle = statusTitle
        self.planSummary = planSummary
        self.currentThemeKey = currentThemeKey
        self.currentLanguageCode = currentLanguageCode
        super.init()
    }
}

// MARK: - View Model

@MainActor
final class PPProProfileSettingsViewModel: ObservableObject {
    @Published var snapshot: PPProProfileSnapshot
    @Published var editedName: String
    @Published var editedEmail: String
    @Published var editedPhone: String
    @Published var isSaving: Bool = false
    @Published var isUploadingAvatar: Bool = false
    @Published var showLogoutAlert: Bool = false
    @Published var multiAccountEnabled: Bool = false
    @Published var activeUID: String = ""
    @Published var rememberedAccounts: [[String: String]] = []
    @Published var showSignOutAllAlert: Bool = false
    @Published var accountPendingRemoval: [String: String]? = nil

    var onDiscard: (() -> Void)?
    var onSave: ((String, String, String) -> Void)?
    var onChangeAvatar: (() -> Void)?
    var onEditProviderProfile: (() -> Void)?
    var onOpenNotifications: (() -> Void)?
    var onSelectTheme: ((String) -> Void)?
    var onSelectLanguage: ((String) -> Void)?
    var onLogout: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onSwitchAccount: ((String) -> Void)?
    var onAddAccount: (() -> Void)?
    var onSignOutAll: (() -> Void)?
    var onRemoveRememberedAccount: ((String) -> Void)?

    init(snapshot: PPProProfileSnapshot) {
        self.snapshot = snapshot
        self.editedName = snapshot.displayName
        self.editedEmail = snapshot.email
        self.editedPhone = snapshot.phone
    }

    func updateSnapshot(_ newSnapshot: PPProProfileSnapshot) {
        let nameEdited = editedName != snapshot.displayName
        let emailEdited = editedEmail != snapshot.email
        let phoneEdited = editedPhone != snapshot.phone
        self.snapshot = newSnapshot
        if !nameEdited { editedName = newSnapshot.displayName }
        if !emailEdited { editedEmail = newSnapshot.email }
        if !phoneEdited { editedPhone = newSnapshot.phone }
    }

    var hasEdits: Bool {
        let nameChanged = editedName.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let emailChanged = editedEmail.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let phoneChanged = editedPhone.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        return nameChanged || emailChanged || phoneChanged || snapshot.pendingPhotoURL != nil
    }

    var validationMessage: String? {
        if editedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "ProfileSettings_NameRequired" }
        if !snapshot.email.isEmpty && editedEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "ProProfile_EmailRequired"
        }
        return nil
    }

    func resetDraft() {
        editedName = snapshot.displayName
        editedEmail = snapshot.email
        editedPhone = snapshot.phone
    }

    func saveTriggered() {
        guard validationMessage == nil, hasEdits, !isUploadingAvatar, !isSaving, let onSave else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        isSaving = true
        onSave(
            editedName.trimmingCharacters(in: .whitespacesAndNewlines),
            editedEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            editedPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

// MARK: - Shared editor controls

struct PPProfileField: View {
    let title: String
    let symbol: String
    @Binding var value: String
    var keyboard: UIKeyboardType = .default
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Language.get(title, alter: nil))
                .font(PPFont.medium(15, relativeTo: .subheadline))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .accessibilityHidden(true)
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(Color(uiColor: .ppAccentText))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                TextField(Language.get(title, alter: nil), text: $value)
                    .accessibilityLabel(Language.get(title, alter: nil))
                    .font(PPFont.medium(17, relativeTo: .body))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .default ? .words : .never)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, keyboard == .default ? direction : .leftToRight)
                    .padding(.vertical, 11)
                if keyboard == .default && !value.isEmpty {
                    Button { value = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(uiColor: .ppTextSecondary))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Language.get("ProProfile_ClearName", alter: nil))
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, keyboard == .default && !value.isEmpty ? 0 : 14)
            .frame(minHeight: 50)
            .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

struct PPProfileSaveBar: View {
    let title: String
    let saving: Bool
    let uploading: Bool
    let validation: String?
    let save: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            Divider()
            if let validation, !uploading {
                Label(Language.get(validation, alter: nil), systemImage: "exclamationmark.circle")
                    .font(PPFont.medium(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: save) {
                HStack(spacing: 10) {
                    if saving || uploading { ProgressView().tint(.white) }
                    Text(Language.get(uploading ? "ProSettings_UploadingMedia" : saving ? "ProSettings_Saving" : title, alter: nil))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(validation == nil || uploading ? Color.white : Color(uiColor: .ppTextSecondary))
                .background(validation == nil || uploading ? Color(uiColor: .ppPrimary) : Color(uiColor: .ppElevatedSurface),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(validation != nil || saving || uploading)
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .ppBackground))
    }
}

struct PPProfileLink: View {
    let title: String
    let detail: String
    let symbol: String
    var inset: CGFloat = 16
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color(uiColor: .ppAccentText))
                    .frame(width: 42, height: 42)
                    .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.get(title, alter: nil))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    Text(detail)
                        .font(PPFont.regular(15, relativeTo: .subheadline))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
            }
            .padding(inset)
            .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Root View

public struct PPProProfileSettingsView: View {
    @ObservedObject var viewModel: PPProProfileSettingsViewModel
    @Environment(\.sizeCategory) private var sizeCategory

    @State private var pendingExit: (() -> Void)?
    @State private var confirmExit = false

    private func leave(_ action: @escaping () -> Void) {
        guard !viewModel.isSaving && !viewModel.isUploadingAvatar else { return }
        guard viewModel.hasEdits else { action(); return }
        pendingExit = action
        confirmExit = true
    }

    init(viewModel: PPProProfileSettingsViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GeometryReader { geometry in
            let screenWidth = geometry.size.width
            let isPad = UIDevice.current.userInterfaceIdiom == .pad && screenWidth > 740 && !sizeCategory.isAccessibilityCategory

            ZStack(alignment: .top) {
                Color(uiColor: .ppBackground)
                    .ignoresSafeArea()

                if isPad {
                    wideLayout(geometry: geometry)
                } else {
                    compactLayout(width: screenWidth)
                }
            }
            .frame(width: screenWidth, alignment: .top)
        }
        .disabled(viewModel.isSaving || viewModel.isUploadingAvatar)
        .interactiveDismissDisabled(viewModel.hasEdits || viewModel.isSaving || viewModel.isUploadingAvatar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if viewModel.hasEdits || viewModel.isUploadingAvatar || viewModel.isSaving {
                PPProfileSaveBar(title: "ProProfile_SavePersonal", saving: viewModel.isSaving,
                                 uploading: viewModel.isUploadingAvatar, validation: viewModel.validationMessage,
                                 save: viewModel.saveTriggered)
            }
        }
        .alert(Language.get("ProProfile_DiscardPersonal", alter: nil), isPresented: $confirmExit) {
            Button(Language.get("ProProfile_KeepEditing", alter: nil), role: .cancel) { pendingExit = nil }
            Button(Language.get("ProProfile_Discard", alter: nil), role: .destructive) {
                viewModel.onDiscard?()
                viewModel.resetDraft()
                pendingExit?()
                pendingExit = nil
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .confirmationDialog(
            Language.get("ProProfile_SignOutTitle", alter: nil),
            isPresented: $viewModel.showLogoutAlert,
            titleVisibility: .visible
        ) {
            Button(Language.get("ProBusiness_Account_SignOut", alter: nil), role: .destructive) {
                viewModel.onLogout?()
            }
            Button(Language.get("Cancel", alter: nil), role: .cancel) {}
        } message: {
            Text(Language.get(viewModel.hasEdits ? "ProProfile_SignOutDraft" : "ProBusiness_Account_SignOutSubtitle", alter: nil))
        }
        .confirmationDialog(
            Language.get("ProIdentitySignOutAllTitle", alter: nil),
            isPresented: $viewModel.showSignOutAllAlert,
            titleVisibility: .visible
        ) {
            Button(Language.get("ProIdentitySignOutAll", alter: nil), role: .destructive) {
                viewModel.onSignOutAll?()
            }
            Button(Language.get("Cancel", alter: nil), role: .cancel) {}
        } message: {
            Text(Language.get("ProIdentitySignOutAllMessage", alter: nil))
            if viewModel.hasEdits { Text(Language.get("ProProfile_SignOutDraft", alter: nil)) }
        }
        .confirmationDialog(
            Language.get("ProIdentityRemoveAccountTitle", alter: nil),
            isPresented: Binding(
                get: { viewModel.accountPendingRemoval != nil },
                set: { if !$0 { viewModel.accountPendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(Language.get("ProIdentityRemoveAccount", alter: nil), role: .destructive) {
                if let uid = viewModel.accountPendingRemoval?["uid"], !uid.isEmpty {
                    viewModel.onRemoveRememberedAccount?(uid)
                }
                viewModel.accountPendingRemoval = nil
            }
            Button(Language.get("Cancel", alter: nil), role: .cancel) {
                viewModel.accountPendingRemoval = nil
            }
        } message: {
            let label = viewModel.accountPendingRemoval?["label"] ?? ""
            Text(String(format: Language.get("ProIdentityRemoveAccountMessage", alter: nil), label))
        }
    }

    // MARK: - Adaptive layout

    private func compactLayout(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            profileNavigationBar
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    personalHeader
                    personalFields
                    companyFacilityGatewayCard
                    appearanceSwitcherCard
                    languagePreferencesCard
                    notificationsChannelCard
                    sessionSecurityCard
                }
                .padding(16)
                .padding(.bottom, 50)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(width: width)
    }

    // MARK: - iPad

    private func wideLayout(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width
        let col1Width = max(min(width * 0.40, 400), 320)
        return VStack(spacing: 0) {
            profileNavigationBar
                .frame(width: width)

            HStack(alignment: .top, spacing: 20) {
                // Leading Column: Identity, Company Bridge & Security (40%)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        personalHeader
                        companyFacilityGatewayCard
                        sessionSecurityCard
                        Spacer().frame(height: 40)
                    }
                    .padding(.top, 4)
                    .frame(width: col1Width)
                }
                .frame(width: col1Width)

                // Trailing Column: Personal Credentials & Preferences (60%)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        personalFields
                        appearanceSwitcherCard
                        languagePreferencesCard
                        notificationsChannelCard
                        Spacer().frame(height: 40)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .frame(width: width)
        }
        .frame(width: width)
    }

    // MARK: - Sovereign Navigation Bar

    private var profileNavigationBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Button { leave { viewModel.onDismiss?() } } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .frame(width: 44, height: 44)
                    .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Language.get("Back", alter: nil))
            Text(Language.get("ProSettings_ProfileTitle", alter: nil))
                .font(PPFont.bold(21, relativeTo: .title2))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .ppBackground))
    }

    private var personalHeader: some View {
        let name = viewModel.editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let arrangement = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return arrangement {
            Button { viewModel.onChangeAvatar?() } label: {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let photo = viewModel.snapshot.pendingPhotoURL ?? viewModel.snapshot.avatarURL,
                           !photo.isEmpty, let url = URL(string: photo) {
                            AsyncImage(url: url) { phase in
                                if case .success(let image) = phase { image.resizable().scaledToFill() }
                                else { avatarInitialsFallback }
                            }
                            .id(photo)
                        } else { avatarInitialsFallback }
                    }
                    .frame(width: 82, height: 82)
                    .clipShape(Circle())
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 30, height: 30)
                        .background(Color(uiColor: .ppPrimary), in: Circle())
                        .overlay(Circle().stroke(Color(uiColor: .ppSurface), lineWidth: 2))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Language.get("PulseCommand_Action_ChangePhoto", alter: nil))
            VStack(alignment: .leading, spacing: 5) {
                Text(name.isEmpty ? Language.get("ProSettings_ProfileTitle", alter: nil) : name)
                    .font(PPFont.bold(24, relativeTo: .title2))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .accessibilityAddTraits(.isHeader)
                if !viewModel.snapshot.roleName.isEmpty {
                    Text(viewModel.snapshot.roleName)
                        .font(PPFont.medium(15, relativeTo: .subheadline))
                        .foregroundStyle(Color(uiColor: .ppAccentText))
                }
                Text(Language.get("ProProfile_PersonalScope", alter: nil))
                    .font(PPFont.regular(15, relativeTo: .subheadline))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22))
    }

    private var avatarInitialsFallback: some View {
        ZStack {
            Circle().fill(Color(uiColor: .ppElevatedSurface))
            let initial = viewModel.editedName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)
            if initial.isEmpty { Image(systemName: "person.fill") }
            else { Text(String(initial)).font(PPFont.bold(28, relativeTo: .title)).minimumScaleFactor(0.5) }
        }
        .foregroundStyle(Color(uiColor: .ppAccentText))
    }

    private var companyFacilityGatewayCard: some View {
        PPProfileLink(title: "ProSettings_FacilityTitle",
                      detail: viewModel.snapshot.companyName.isEmpty ? Language.get("ProProfile_CompanyLink", alter: nil) : viewModel.snapshot.companyName,
                      symbol: "building.2") {
            leave { viewModel.onEditProviderProfile?() }
        }
    }

    private var personalFields: some View {
        VStack(alignment: .leading, spacing: 16) {
            PPProfileField(title: "ProProfile_Name", symbol: "person", value: $viewModel.editedName)
            PPProfileField(title: "ProProfile_Mobile", symbol: "phone", value: $viewModel.editedPhone, keyboard: .phonePad)
            PPProfileField(title: "ProProfile_Email", symbol: "envelope", value: $viewModel.editedEmail, keyboard: .emailAddress)
        }
        .padding(16)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22))
    }

    // Preferences are applied independently of the personal draft.
    private var appearanceSwitcherCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(Language.get("ProProfile_Appearance", alter: nil), systemImage: "circle.lefthalf.filled")
                .font(PPFont.bold(17, relativeTo: .headline))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)
            let layout = sizeCategory.isAccessibilityCategory
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                themeOption("system", "ProProfile_System", "gearshape")
                themeOption("light", "ProProfile_Light", "sun.max")
                themeOption("dark", "ProProfile_Dark", "moon")
            }
        }
        .padding(16)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 20))
    }

    private func themeOption(_ key: String, _ title: String, _ symbol: String) -> some View {
        let selected = viewModel.snapshot.currentThemeKey.lowercased() == key
        return Button {
            guard !selected else { return }
            viewModel.onSelectTheme?(key)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: selected ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 16, weight: .medium))
                Text(Language.get(title, alter: nil))
                    .font(PPFont.medium(15, relativeTo: .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .foregroundStyle(selected ? Color.white : Color(uiColor: .ppTextPrimary))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color(uiColor: selected ? .ppPrimary : .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var languagePreferencesCard: some View {
        Menu {
            ForEach(["ar", "en"], id: \.self) { code in
                let current = (code == "ar") == Language.isRTL()
                let title = Language.get(code == "ar" ? "ProProfile_Arabic" : "ProProfile_English", alter: nil)
                Button {
                    if !current { leave { viewModel.onSelectLanguage?(code) } }
                } label: {
                    if current { Label(title, systemImage: "checkmark") }
                    else { Text(title) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Label(Language.get("ProBusiness_Account_LanguageTitle", alter: nil), systemImage: "globe")
                    .font(PPFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                Spacer(minLength: 0)
                Text(Language.get(Language.isRTL() ? "ProProfile_Arabic" : "ProProfile_English", alter: nil))
                    .font(PPFont.medium(16, relativeTo: .body))
                Image(systemName: "chevron.up.chevron.down")
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color(uiColor: .ppAccentText))
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
    }

    private var notificationsChannelCard: some View {
        PPProfileLink(title: "ProProfile_Notifications",
                      detail: Language.get("ProProfile_Alerts", alter: nil),
                      symbol: "bell") {
            viewModel.onOpenNotifications?()
        }
    }

    private var sessionSecurityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(Language.get("ProProfile_Security", alter: nil), systemImage: "shield")
                .font(PPFont.bold(17, relativeTo: .headline))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)

            if viewModel.multiAccountEnabled {
                multiAccountGovernanceSection
            }

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                viewModel.showLogoutAlert = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 15, weight: .bold))
                    Text(Language.get("ProBusiness_Account_SignOut", alter: nil))
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                }
                .foregroundColor(.red)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.red.opacity(0.24), lineWidth: 0.8))
            }
            .buttonStyle(PlainButtonStyle())
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.25), lineWidth: 0.5))

    }

    private func ppProAccountMethodSymbol(_ method: String?) -> String {
        switch method ?? "" {
        case "phone":
            return "phone.fill"
        case "apple.com":
            return "applelogo"
        default:
            return "person.crop.circle.fill"
        }
    }

    @ViewBuilder
    private var multiAccountGovernanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(Language.get("ProIdentityMultiAccountTitle", alter: nil))
                    .font(PPFont.bold(13, relativeTo: .subheadline))
                    .foregroundColor(Color(uiColor: .ppTextPrimary))
                Text(Language.get("ProIdentityMultiAccountSubtitle", alter: nil))
                    .font(PPFont.regular(14, relativeTo: .footnote))
                    .foregroundColor(Color(uiColor: .ppTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                ForEach(viewModel.rememberedAccounts.compactMap { $0["uid"] }, id: \.self) { uid in
                    if let account = viewModel.rememberedAccounts.first(where: { $0["uid"] == uid }) {
                        accountRosterRow(account, uid: uid)
                        if uid != viewModel.rememberedAccounts.last?["uid"] { Divider() }
                    }
                }
            }
            .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 16))
            let layout = sizeCategory.isAccessibilityCategory ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    leave { viewModel.onAddAccount?() }
                } label: {
                    Label(Language.get("ProIdentityAddAccountTitle", alter: nil), systemImage: "person.badge.plus")
                        .font(PPFont.bold(13, relativeTo: .subheadline))
                        .foregroundColor(Color(uiColor: .ppPrimary))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color(uiColor: .ppPrimary).opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityIdentifier("pro.profile.addAccount")

                if viewModel.rememberedAccounts.count > 1 {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        viewModel.showSignOutAllAlert = true
                    } label: {
                        Text(Language.get("ProIdentitySignOutAll", alter: nil))
                            .font(PPFont.bold(12.5, relativeTo: .caption))
                            .foregroundColor(.red)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .accessibilityIdentifier("pro.profile.signOutAll")
                }
            }
        }
    }

    private func accountRosterRow(_ account: [String: String], uid: String) -> some View {
        let isCurrent = !viewModel.activeUID.isEmpty && uid == viewModel.activeUID
        let status = account["sessionStatus"] ?? ""
        let isReady = status == "active" || status == "available"
        return HStack(alignment: .center, spacing: 8) {
            if !sizeCategory.isAccessibilityCategory {
                Image(systemName: ppProAccountMethodSymbol(account["method"]))
                    .foregroundStyle(Color(uiColor: .ppPrimary))
                    .frame(width: 36, height: 36)
                    .background(Color(uiColor: .ppPrimary).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(account["label"] ?? "")
                    .font(PPFont.bold(16, relativeTo: .body))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .environment(\.layoutDirection, .leftToRight)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Language.get(isCurrent ? "ProIdentityCurrentAccountBadge" : (isReady ? "ProIdentityStatusActive" : "ProIdentityStatusReauth"), alter: nil))
                    .font(PPFont.medium(13, relativeTo: .footnote))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                if !isCurrent {
                    Button { leave { viewModel.onSwitchAccount?(uid) } } label: {
                        Label(Language.get(isReady ? "ProIdentitySwitchAction" : "ProIdentityVerifyAction", alter: nil), systemImage: "chevron.forward")
                            .font(PPFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(Color(uiColor: .ppAccentText))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pro.profile.switchAccount")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isCurrent {
                Button(role: .destructive) { viewModel.accountPendingRemoval = account } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: Language.get("ProIdentityRemoveAccountAccessibility", alter: nil), account["label"] ?? ""))
                .accessibilityIdentifier("pro.profile.removeAccount")
            }
        }
        .padding(12)
        .background(isCurrent ? Color(uiColor: .ppPrimary).opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
    }


}

// MARK: - Hosting Controller & Bridge

@objc(PPProProfileSettingsHostController)
public final class PPProProfileSettingsHostController: UIViewController {
    private let viewModel: PPProProfileSettingsViewModel
    private var hostingController: UIHostingController<PPProProfileSettingsView>?

    init(viewModel: PPProProfileSettingsViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .ppBackground
        view.clipsToBounds = true

        let swiftUIView = PPProProfileSettingsView(viewModel: viewModel)
        let host = UIHostingController(rootView: swiftUIView)
        host.view.backgroundColor = .clear
        host.view.clipsToBounds = true
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    @objc public func updateSnapshot(_ snapshot: PPProProfileSnapshot) {
        viewModel.updateSnapshot(snapshot)
    }

    @objc public var savedName: String { viewModel.snapshot.displayName }

    @objc public var onDiscard: (() -> Void)? {
        get { viewModel.onDiscard }
        set { viewModel.onDiscard = newValue }
    }

    @objc public func resetDraft() { viewModel.resetDraft() }

    @objc public func didFinishSaving() {
        viewModel.isSaving = false
    }

    @objc public func setUploadingAvatar(_ uploading: Bool) {
        viewModel.isUploadingAvatar = uploading
    }

    @objc public func configureMultiAccountEnabled(
        _ enabled: Bool,
        activeUID: String,
        rememberedAccounts: [[String: String]],
        onSwitchAccount: @escaping (String) -> Void,
        onAddAccount: @escaping () -> Void,
        onSignOutAll: @escaping () -> Void,
        onRemoveRememberedAccount: @escaping (String) -> Void
    ) {
        viewModel.onSwitchAccount = onSwitchAccount
        viewModel.onAddAccount = onAddAccount
        viewModel.onSignOutAll = onSignOutAll
        viewModel.onRemoveRememberedAccount = onRemoveRememberedAccount
        updateRememberedAccounts(rememberedAccounts, activeUID: activeUID, multiAccountEnabled: enabled)
    }

    @objc public func updateRememberedAccounts(
        _ accounts: [[String: String]],
        activeUID: String,
        multiAccountEnabled: Bool
    ) {
        viewModel.multiAccountEnabled = multiAccountEnabled
        viewModel.activeUID = activeUID
        viewModel.rememberedAccounts = accounts.filter { !($0["uid"] ?? "").isEmpty && !($0["label"] ?? "").isEmpty }
    }
}

@objc(PPProProfileSettingsHostingBridge)
@MainActor
public final class PPProProfileSettingsHostingBridge: NSObject {
    @objc public static func makeViewController(
        snapshot: PPProProfileSnapshot,
        onSave: @escaping (String, String, String) -> Void,
        onChangeAvatar: @escaping () -> Void,
        onEditProviderProfile: @escaping () -> Void,
        onOpenNotifications: @escaping () -> Void,
        onSelectTheme: @escaping (String) -> Void,
        onSelectLanguage: @escaping (String) -> Void,
        onLogout: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) -> PPProProfileSettingsHostController {
        let vm = PPProProfileSettingsViewModel(snapshot: snapshot)
        vm.onSave = onSave
        vm.onChangeAvatar = onChangeAvatar
        vm.onEditProviderProfile = onEditProviderProfile
        vm.onOpenNotifications = onOpenNotifications
        vm.onSelectTheme = onSelectTheme
        vm.onSelectLanguage = onSelectLanguage
        vm.onLogout = onLogout
        vm.onDismiss = onDismiss

        return PPProProfileSettingsHostController(viewModel: vm)
    }
}
