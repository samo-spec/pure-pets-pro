//
//  PPProviderProfileEditorView.swift
//  PurePetsPro
//
//  A provider-scoped draft with an adaptive customer preview.

import SwiftUI
import UIKit

// MARK: - Snapshot Model for Objective-C Bridge

@objc(PPProviderProfileEditorSnapshot)
public final class PPProviderProfileEditorSnapshot: NSObject {
    @objc public let displayName: String
    @objc public let phone: String
    @objc public let cityID: String
    @objc public let cityTitle: String
    @objc public let providerTypeTitle: String
    @objc public let avatarURL: String?
    @objc public let coverURLs: [String]
    @objc public let hasActiveProfile: Bool
    @objc public var loadingProfile = false
    @objc public var companyID = ""
    @objc public var companyTitles: [String] = []
    @objc public var companySubtitles: [String] = []
    @objc public var companySymbols: [String] = []
    @objc public var companyIDs: [String] = []
    @objc public let statusTitle: String
    @objc public let persistedDisplayName: String
    @objc public let persistedPhone: String
    @objc public let persistedCityID: String
    @objc public let persistedAvatarURL: String?
    @objc public let persistedCoverURLs: [String]
    @objc public let isUploadingAvatar: Bool
    @objc public let isUploadingCovers: Bool

    @objc public convenience init(
        displayName: String,
        phone: String,
        cityID: String,
        cityTitle: String,
        providerTypeTitle: String,
        avatarURL: String?,
        coverURLs: [String],
        hasActiveProfile: Bool,
        statusTitle: String
    ) {
        self.init(
            displayName: displayName,
            phone: phone,
            cityID: cityID,
            cityTitle: cityTitle,
            providerTypeTitle: providerTypeTitle,
            avatarURL: avatarURL,
            coverURLs: coverURLs,
            hasActiveProfile: hasActiveProfile,
            statusTitle: statusTitle,
            persistedDisplayName: displayName,
            persistedPhone: phone,
            persistedCityID: cityID,
            persistedAvatarURL: avatarURL,
            persistedCoverURLs: coverURLs,
            isUploadingAvatar: false,
            isUploadingCovers: false
        )
    }

    @objc public init(
        displayName: String,
        phone: String,
        cityID: String,
        cityTitle: String,
        providerTypeTitle: String,
        avatarURL: String?,
        coverURLs: [String],
        hasActiveProfile: Bool,
        statusTitle: String,
        persistedDisplayName: String,
        persistedPhone: String,
        persistedCityID: String,
        persistedAvatarURL: String?,
        persistedCoverURLs: [String],
        isUploadingAvatar: Bool,
        isUploadingCovers: Bool
    ) {
        self.displayName = displayName
        self.phone = phone
        self.cityID = cityID
        self.cityTitle = cityTitle
        self.providerTypeTitle = providerTypeTitle
        self.avatarURL = avatarURL
        self.coverURLs = coverURLs
        self.hasActiveProfile = hasActiveProfile
        self.statusTitle = statusTitle
        self.persistedDisplayName = persistedDisplayName
        self.persistedPhone = persistedPhone
        self.persistedCityID = persistedCityID
        self.persistedAvatarURL = persistedAvatarURL
        self.persistedCoverURLs = persistedCoverURLs
        self.isUploadingAvatar = isUploadingAvatar
        self.isUploadingCovers = isUploadingCovers
        super.init()
    }
}

// MARK: - View Model

@MainActor
final class PPProviderProfileEditorViewModel: ObservableObject {
    @Published var snapshot: PPProviderProfileEditorSnapshot
    @Published var editedDisplayName: String
    @Published var editedPhone: String
    @Published var editedCityID: String
    @Published var editedCityTitle: String
    @Published var isSaving: Bool = false
    @Published var selectedCoverIndex: Int = 0

    struct Cover: Identifiable {
        let id: String
        let path: String
        let index: Int
    }

    // Legacy profiles may reference one file twice. Retain both entries and
    // keep the identities of other covers unchanged when a neighbor is removed.
    var covers: [Cover] {
        var occurrences: [String: Int] = [:]
        return snapshot.coverURLs.enumerated().map { index, path in
            let ordinal = occurrences[path, default: 0]
            occurrences[path] = ordinal + 1
            return Cover(id: "\(ordinal):\(path)", path: path, index: index)
        }
    }

    var onRetry: (() -> Void)?
    var onSelectCompany: ((String) -> Void)?
    var onSave: ((String, String, String, String?, [String]) -> Void)?
    var onChangeAvatar: (() -> Void)?
    var onAddCover: (() -> Void)?
    var onRemoveCover: ((Int) -> Void)?
    var onChangeCity: (() -> Void)?
    var onDismiss: (() -> Void)?

    init(snapshot: PPProviderProfileEditorSnapshot) {
        self.snapshot = snapshot
        self.editedDisplayName = snapshot.displayName
        self.editedPhone = snapshot.phone
        self.editedCityID = snapshot.cityID
        self.editedCityTitle = snapshot.cityTitle
    }

    func updateSnapshot(_ newSnapshot: PPProviderProfileEditorSnapshot) {
        let nameEdited = editedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let phoneEdited = editedPhone.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cityEdited = editedCityID != snapshot.cityID
        let cityChangedInNewSnapshot = newSnapshot.cityID != snapshot.cityID

        let changedCompany = snapshot.companyID != newSnapshot.companyID
        let currentID = covers.first(where: { $0.index == selectedCoverIndex })?.id
        self.snapshot = newSnapshot
        if changedCompany {
            selectedCoverIndex = 0
            resetDraft()
            return
        }
        if !nameEdited {
            self.editedDisplayName = newSnapshot.displayName
        }
        if !phoneEdited {
            self.editedPhone = newSnapshot.phone
        }
        if !cityEdited || cityChangedInNewSnapshot {
            self.editedCityID = newSnapshot.cityID
            self.editedCityTitle = newSnapshot.cityTitle
        } else if newSnapshot.cityID == self.editedCityID {
            self.editedCityTitle = newSnapshot.cityTitle
        }

        if let currentID, let index = covers.firstIndex(where: { $0.id == currentID }) {
            selectedCoverIndex = index
        } else if newSnapshot.coverURLs.isEmpty {
            self.selectedCoverIndex = 0
        } else if self.selectedCoverIndex >= newSnapshot.coverURLs.count {
            self.selectedCoverIndex = newSnapshot.coverURLs.count - 1
        }
    }

    var isUploadingMedia: Bool {
        snapshot.isUploadingAvatar || snapshot.isUploadingCovers
    }

    var hasEdits: Bool {
        let nameChanged = editedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.persistedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let phoneChanged = editedPhone.trimmingCharacters(in: .whitespacesAndNewlines) != snapshot.persistedPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cityChanged = editedCityID != snapshot.persistedCityID
        let avatarChanged = (snapshot.avatarURL ?? "") != (snapshot.persistedAvatarURL ?? "")
        let coversChanged = snapshot.coverURLs != snapshot.persistedCoverURLs
        return nameChanged || phoneChanged || cityChanged || avatarChanged || coversChanged
    }

    func resetDraft() {
        editedDisplayName = snapshot.displayName
        editedPhone = snapshot.phone
        editedCityID = snapshot.cityID
        editedCityTitle = snapshot.cityTitle
    }

    var validationMessage: String? {
        if editedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "ProProfile_TradeRequired" }
        if editedPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "ProviderProfileEditor_PhoneRequired" }
        if editedCityID.isEmpty { return "ProviderProfileEditor_CityRequired" }
        return nil
    }

    func saveTriggered() {
        guard snapshot.hasActiveProfile, !snapshot.companyID.isEmpty, hasEdits, validationMessage == nil,
              !isSaving, !isUploadingMedia, let onSave else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        isSaving = true
        onSave(
            editedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines),
            editedPhone.trimmingCharacters(in: .whitespacesAndNewlines),
            editedCityID,
            snapshot.avatarURL,
            snapshot.coverURLs
        )
    }
}

// MARK: - Root View

public struct PPProviderProfileEditorView: View {
    private struct CompanySurface: ViewModifier {
        @Environment(\.colorSchemeContrast) private var contrast
        let radius: CGFloat

        init(radius: CGFloat = PPProRadius.card) {
            self.radius = radius
        }

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            return content
                .background(Color(uiColor: .ppSurface))
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Color(uiColor: .ppSurfaceBorder).opacity(contrast == .increased ? 1 : 0.72),
                                       lineWidth: contrast == .increased ? 1.3 : 0.8)
                        .allowsHitTesting(false)
                }
        }
    }

    @ObservedObject var viewModel: PPProviderProfileEditorViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sizeCategory) private var sizeCategory
    @State private var pendingExit: (() -> Void)?
    @State private var confirmExit = false
    @AccessibilityFocusState private var coverFocus: String?

    private func leave(_ action: @escaping () -> Void) {
        guard !viewModel.isSaving && !viewModel.isUploadingMedia else { return }
        guard viewModel.hasEdits else { action(); return }
        pendingExit = action
        confirmExit = true
    }

    init(viewModel: PPProviderProfileEditorViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                profileNavigationBar
                if !viewModel.snapshot.hasActiveProfile {
                    unavailableCompany
                } else if UIDevice.current.userInterfaceIdiom == .pad && geometry.size.width > 760 && !sizeCategory.isAccessibilityCategory {
                    wideLayout(geometry: geometry)
                } else {
                    compactLayout(width: geometry.size.width)
                }
            }
            .disabled(viewModel.isSaving || viewModel.isUploadingMedia)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if viewModel.snapshot.hasActiveProfile && (viewModel.hasEdits || viewModel.isSaving || viewModel.isUploadingMedia) {
                    PPProfileSaveBar(title: "ProProfile_SaveCompany", saving: viewModel.isSaving,
                                     uploading: viewModel.isUploadingMedia, validation: viewModel.validationMessage,
                                     save: viewModel.saveTriggered)
                }
            }
            .background(Color(uiColor: .ppBackground))
        }
        .interactiveDismissDisabled(viewModel.hasEdits || viewModel.isSaving || viewModel.isUploadingMedia)
        .alert(Language.get("ProProfile_DiscardCompany", alter: nil), isPresented: $confirmExit) {
            Button(Language.get("ProProfile_KeepEditing", alter: nil), role: .cancel) { pendingExit = nil }
            Button(Language.get("ProProfile_Discard", alter: nil), role: .destructive) {
                pendingExit?()
                pendingExit = nil
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear { PPBrandFont.registerIfNeeded() }
    }

    // MARK: - Availability and layout

    private var unavailableCompany: some View {
        ScrollView {
            VStack(spacing: 18) {
                if viewModel.snapshot.loadingProfile {
                    ProgressView(Language.get("ProProfile_Loading", alter: nil))
                } else {
                    Image(systemName: "building.2")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(Color(uiColor: .ppAccentText))
                    Text(Language.get("ProProfile_Unavailable", alter: nil))
                        .font(PPFont.medium(17, relativeTo: .body))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .multilineTextAlignment(.center)
                    Button { viewModel.onRetry?() } label: {
                        Label(Language.get("ProProfile_Retry", alter: nil), systemImage: "arrow.clockwise")
                            .font(PPFont.bold(17, relativeTo: .headline))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func compactLayout(width: CGFloat) -> some View {
        let cardWidth = max(0, width - 32)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                companyPreview
                mediaManagementStageCard
                brandIdentityCard
            }
            .frame(width: cardWidth)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .padding(.horizontal, 16)
            .frame(width: width)
        }
        .frame(width: width)
    }

    // MARK: - iPad

    private func wideLayout(geometry: GeometryProxy) -> some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    mediaManagementStageCard
                    brandIdentityCard
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .frame(width: max(geometry.size.width * 0.46, 340))

            ScrollView(.vertical, showsIndicators: false) {
                companyPreview
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Navigation

    private var profileNavigationBar: some View {
        HStack(spacing: 12) {
            Button { leave { viewModel.onDismiss?() } } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .frame(width: 44, height: 44)
                    .modifier(CompanySurface(radius: PPProRadius.control))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Language.get("Back", alter: nil))
            VStack(alignment: .leading, spacing: 3) {
                Text(Language.get("ProSettings_FacilityTitle", alter: nil))
                    .font(PPFont.bold(21, relativeTo: .title2))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .accessibilityAddTraits(.isHeader)
                if viewModel.snapshot.hasActiveProfile && !viewModel.snapshot.providerTypeTitle.isEmpty {
                    Text(viewModel.snapshot.providerTypeTitle)
                        .font(PPFont.medium(13, relativeTo: .footnote))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if viewModel.snapshot.companyIDs.count > 1 ||
                (!viewModel.snapshot.hasActiveProfile && !viewModel.snapshot.companyIDs.isEmpty) {
                Menu {
                    let snapshot = viewModel.snapshot
                    Section(Language.get("ProProfile_Switch", alter: nil)) {
                        ForEach(Array(snapshot.companyIDs.enumerated()), id: \.element) { index, id in
                            let title = snapshot.companyTitles.indices.contains(index) ? snapshot.companyTitles[index] : ""
                            let subtitle = snapshot.companySubtitles.indices.contains(index) ? snapshot.companySubtitles[index] : ""
                            let symbol = snapshot.companySymbols.indices.contains(index) && !snapshot.companySymbols[index].isEmpty
                                ? snapshot.companySymbols[index]
                                : "building.2.fill"
                            let isSelected = id == snapshot.companyID
                            Button {
                                if !isSelected {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    leave { viewModel.onSelectCompany?(id) }
                                }
                            } label: {
                                Text(title)
                                if !subtitle.isEmpty {
                                    Text(subtitle)
                                }
                                Image(systemName: isSelected ? "checkmark" : symbol)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .frame(width: 44, height: 44)
                        .modifier(CompanySurface(radius: PPProRadius.control))
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("ProProfile_Switch", alter: nil))
                .accessibilityValue(viewModel.snapshot.displayName)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .ppBackground))
    }

    // MARK: - Draft preview

    private var storefrontPreviewHeader: some View {
        HStack(spacing: 12) {
            if !sizeCategory.isAccessibilityCategory {
                Image(systemName: "eye")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color(uiColor: .ppAccentText))
                    .frame(width: 40, height: 40)
                    .background(Color(uiColor: .ppSurfaceOverlay), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Language.get("ProSettings_StorefrontPreview", alter: nil))
                    .font(PPFont.bold(18, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .accessibilityAddTraits(.isHeader)
                Text(Language.get(viewModel.hasEdits ? "ProProfile_Draft" : "ProSettings_StorefrontDraft", alter: nil))
                    .font(PPFont.medium(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(uiColor: viewModel.hasEdits ? .ppAccentText : .ppTextSecondary))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var companyPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            storefrontPreviewHeader
            let covers = viewModel.snapshot.coverURLs
            let activeCover = covers.indices.contains(viewModel.selectedCoverIndex) ? covers[viewModel.selectedCoverIndex] : covers.first
            VStack(alignment: .leading, spacing: 0) {
                Rectangle()
                    .fill(Color(uiColor: .ppElevatedSurface))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if let activeCover, let url = URL(string: activeCover), !activeCover.isEmpty {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image): image.resizable().scaledToFill()
                                case .empty: ProgressView().tint(Color(uiColor: .ppAccentText))
                                default: coverPlaceholder
                                }
                            }
                            .id(activeCover)
                        } else { coverPlaceholder }
                    }
                    .clipped()
                    .accessibilityHidden(true)
                if covers.count > 1 {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 44), spacing: 0),
                                            count: min(covers.count, 5)), spacing: 0) {
                        ForEach(viewModel.covers) { cover in
                            let index = cover.index
                            Button { viewModel.selectedCoverIndex = index } label: {
                                Capsule()
                                    .fill(index == viewModel.selectedCoverIndex ? Color(uiColor: .ppPrimary) : Color(uiColor: .ppTextSecondary).opacity(0.25))
                                    .frame(width: index == viewModel.selectedCoverIndex ? 18 : 7, height: 7)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(format: Language.get("ProSettings_CoverNumber", alter: nil), index + 1))
                            .accessibilityAddTraits(index == viewModel.selectedCoverIndex ? .isSelected : [])
                        }
                    }
                    .frame(maxWidth: 240)
                    .frame(maxWidth: .infinity)
                }
                let layout = sizeCategory.isAccessibilityCategory
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                layout {
                    companyLogo(side: 54)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewModel.editedDisplayName.isEmpty ? Language.get("ProSettings_StorefrontName", alter: nil) : viewModel.editedDisplayName)
                            .font(PPFont.bold(21, relativeTo: .title2))
                            .foregroundStyle(Color(uiColor: .ppTextPrimary))
                            .fixedSize(horizontal: false, vertical: true)
                        if !viewModel.editedCityTitle.isEmpty {
                            Label(viewModel.editedCityTitle, systemImage: "mappin")
                                .font(PPFont.medium(13, relativeTo: .footnote))
                                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                        }
                        if !viewModel.snapshot.providerTypeTitle.isEmpty {
                            Text(viewModel.snapshot.providerTypeTitle)
                                .font(PPFont.medium(13, relativeTo: .footnote))
                                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, covers.count > 1 ? 0 : 16)
                .padding(.bottom, 16)
                if !viewModel.editedPhone.isEmpty {
                    Divider().padding(.horizontal, 16)
                    Label {
                        Text(viewModel.editedPhone)
                            .font(PPFont.medium(16, relativeTo: .body))
                            .foregroundStyle(Color(uiColor: .ppTextPrimary))
                            .environment(\.layoutDirection, .leftToRight)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "phone")
                            .foregroundStyle(Color(uiColor: .ppAccentText))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .modifier(CompanySurface())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Cover placeholder

    private var coverPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Color(uiColor: .ppAccentText))
            Text(Language.get("ProSettings_StorefrontNoCover", alter: nil))
                .font(PPFont.medium(15, relativeTo: .subheadline))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .multilineTextAlignment(.center)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .ppElevatedSurface))
    }

    // MARK: - Company media

    private func companyLogo(side: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(uiColor: .ppElevatedSurface))
            if let path = viewModel.snapshot.avatarURL, !path.isEmpty, let url = URL(string: path) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .empty: ProgressView()
                    default: Image(systemName: "building.2")
                    }
                }
                .id(path)
            } else {
                Image(systemName: "building.2")
                    .font(.system(size: side * 0.38, weight: .medium))
            }
        }
        .foregroundStyle(Color(uiColor: .ppAccentText))
        .frame(width: side, height: side)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(Color(uiColor: .ppSurfaceBorder).opacity(0.7), lineWidth: 1) }
    }

    private var mediaManagementStageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { viewModel.onChangeAvatar?() } label: {
                HStack(spacing: 12) {
                    companyLogo(side: 56).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Language.get("ProProfile_Logo", alter: nil))
                            .font(PPFont.bold(17, relativeTo: .headline))
                            .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        Text(Language.get("ProProfile_ChangeLogo", alter: nil))
                            .font(PPFont.medium(14, relativeTo: .subheadline))
                            .foregroundStyle(Color(uiColor: .ppAccentText))
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !sizeCategory.isAccessibilityCategory {
                        Image(systemName: "camera")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color(uiColor: .ppAccentText))
                            .frame(width: 38, height: 38)
                            .background(Color(uiColor: .ppSurfaceOverlay), in: Circle())
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Language.get("ProProfile_ChangeLogo", alter: nil))
            Divider()
            coverControls
        }
        .padding(16)
        .modifier(CompanySurface())
    }

    private var coverControls: some View {
        let covers = viewModel.covers
        let inlineAdd = !covers.isEmpty && covers.count < 5 && !sizeCategory.isAccessibilityCategory
        let columns = covers.count == 1 && inlineAdd
            ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 112), spacing: 10)]
        let heading = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))

        return VStack(alignment: .leading, spacing: 10) {
            heading {
                Text(Language.get("ProProfile_Covers", alter: nil))
                    .font(PPFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Text(String(format: Language.get("ProProfile_CoverCount", alter: nil), covers.count, max(5, covers.count)))
                    .font(PPFont.medium(14, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(uiColor: .ppBackground), in: Capsule())
            }
            if !covers.isEmpty {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(covers) { cover in
                        coverTile(cover)
                    }
                    if inlineAdd { addCoverButton(asTile: true) }
                }
            }
            if covers.count < 5 {
                if !inlineAdd { addCoverButton(asTile: false) }
                Text(Language.get("ProProfile_CoverHint", alter: nil))
                    .font(PPFont.regular(14, relativeTo: .footnote))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func addCoverButton(asTile: Bool) -> some View {
        let layout = asTile ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return Button { viewModel.onAddCover?() } label: {
            ZStack {
                if asTile { Color.clear.aspectRatio(16 / 9, contentMode: .fit) }
                layout {
                    Image(systemName: "photo.badge.plus")
                        .font(.body.weight(.medium))
                        .accessibilityHidden(true)
                    Text(Language.get("ProProfile_AddCover", alter: nil))
                        .font(PPFont.bold(asTile ? 14 : 16, relativeTo: .subheadline))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Color(uiColor: .ppAccentText))
            .background(Color(uiColor: .ppPrimary).opacity(0.08), in: RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityFocused($coverFocus, equals: "add")
    }

    private func coverTile(_ cover: PPProviderProfileEditorViewModel.Cover) -> some View {
        let path = cover.path
        let index = cover.index
        let selected = viewModel.selectedCoverIndex == index
        return ZStack(alignment: .topTrailing) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    viewModel.selectedCoverIndex = index
                }
            } label: {
                RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                    .fill(Color(uiColor: .ppElevatedSurface))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: URL(string: path)) { phase in
                            if case .success(let image) = phase { image.resizable().scaledToFill() }
                            else { Image(systemName: "photo") }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: PPProRadius.control, style: .continuous)
                            .strokeBorder(Color(uiColor: selected ? .ppPrimary : .ppSurfaceBorder), lineWidth: selected ? 2.5 : 0.8)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color(uiColor: .ppPrimary))
                                .padding(7)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(format: Language.get("ProSettings_CoverNumber", alter: nil), index + 1))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityFocused($coverFocus, equals: cover.id)
            Button {
                guard let current = viewModel.covers.firstIndex(where: { $0.id == cover.id }) else { return }
                viewModel.onRemoveCover?(current)
                let remaining = viewModel.covers
                coverFocus = remaining.isEmpty ? "add" : remaining[min(current, remaining.count - 1)].id
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.72), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(format: Language.get("ProProfile_RemoveCover", alter: nil), index + 1))
        }
    }

    // MARK: - Published contact details

    private var brandIdentityCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Language.get("ProProfile_PublicDetails", alter: nil))
                .font(PPFont.bold(19, relativeTo: .headline))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)
            PPProfileField(title: "ProProfile_TradeName", symbol: "building.2", value: $viewModel.editedDisplayName)
            PPProfileField(title: "ProProfile_BusinessPhone", symbol: "phone", value: $viewModel.editedPhone, keyboard: .phonePad)
            Divider()
            geographicPresenceCard
        }
        .padding(16)
        .modifier(CompanySurface())
    }

    private var geographicPresenceCard: some View {
        PPProfileLink(title: "ProProfile_City",
                      detail: viewModel.editedCityTitle.isEmpty ? Language.get("ProProfile_SelectCity", alter: nil) : viewModel.editedCityTitle,
                      symbol: "mappin", inset: 0) {
            viewModel.onChangeCity?()
        }
    }
}

// MARK: - Hosting Controller & Bridge

@objc(PPProviderProfileEditorHostController)
public final class PPProviderProfileEditorHostController: UIViewController {
    private let viewModel: PPProviderProfileEditorViewModel
    private var hostingController: UIHostingController<PPProviderProfileEditorView>?

    init(viewModel: PPProviderProfileEditorViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .ppBackground
        view.semanticContentAttribute = Language
            .semanticAttributeForCurrentLanguage()

        let swiftUIView = PPProviderProfileEditorView(viewModel: viewModel)
        let host = UIHostingController(rootView: swiftUIView)
        host.view.backgroundColor = .clear
        host.view.semanticContentAttribute = Language
            .semanticAttributeForCurrentLanguage()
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

    @objc public func updateSnapshot(_ snapshot: PPProviderProfileEditorSnapshot) {
        viewModel.updateSnapshot(snapshot)
    }

    @objc public func didFinishSaving() {
        viewModel.isSaving = false
    }

    @objc public var onRetry: (() -> Void)? {
        get { viewModel.onRetry }
        set { viewModel.onRetry = newValue }
    }

    @objc public var onSelectCompany: ((String) -> Void)? {
        get { viewModel.onSelectCompany }
        set { viewModel.onSelectCompany = newValue }
    }

    @objc public func resetDraft() { viewModel.resetDraft() }
}

@objc(PPProviderProfileEditorHostingBridge)
@MainActor
public final class PPProviderProfileEditorHostingBridge: NSObject {
    @objc public static func makeViewController(
        snapshot: PPProviderProfileEditorSnapshot,
        onSave: @escaping (String, String, String, String?, [String]) -> Void,
        onChangeAvatar: @escaping () -> Void,
        onAddCover: @escaping () -> Void,
        onRemoveCover: @escaping (Int) -> Void,
        onChangeCity: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) -> PPProviderProfileEditorHostController {
        let vm = PPProviderProfileEditorViewModel(snapshot: snapshot)
        vm.onSave = onSave
        vm.onChangeAvatar = onChangeAvatar
        vm.onAddCover = onAddCover
        vm.onRemoveCover = onRemoveCover
        vm.onChangeCity = onChangeCity
        vm.onDismiss = onDismiss

        return PPProviderProfileEditorHostController(viewModel: vm)
    }
}
