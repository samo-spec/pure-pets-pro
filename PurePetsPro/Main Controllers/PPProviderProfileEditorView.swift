//
//  PPProviderProfileEditorView.swift
//  PurePetsPro
//
//  First-Principles Category-Defining Reinvention: Commercial Company & Facility Studio (NextGen V9).
//  Built to flagship Apple standards:
//  - Sovereign Non-Clipping Navigation Bar with live adaptive status & tactile RTL glass back button
//  - Photorealistic Qatar Consumer Storefront Hologram with artistic branded empty states & live customer simulator
//  - Integrated Visual Identity & Media Studio unifying Official Brand Logo & Multi-Cover Showcase Reel
//  - Fluid Commercial Identity Console (Trade Name, Official Hotline, Verified Classification Card)
//  - Geographic Coverage & Interactive Qatar City Selection Chamber
//  - Dedicated Personal User Profile Gateway Card (one-tap bridge to operator settings)
//  - Intelligent Floating Command Dock with radiant primary save action & certified status reassurance
//  - iPad: 2-Column Spatial Cockpit (46% Media & Identity Studio, 54% Sticky Consumer Hologram)
//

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

    var onSave: ((String, String, String, String?, [String]) -> Void)?
    var onChangeAvatar: (() -> Void)?
    var onAddCover: (() -> Void)?
    var onRemoveCover: ((Int) -> Void)?
    var onChangeCity: (() -> Void)?
    var onOpenUserProfile: (() -> Void)?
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

        self.snapshot = newSnapshot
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

        if newSnapshot.coverURLs.isEmpty {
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

    var canSave: Bool {
        !editedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!snapshot.hasActiveProfile || (!editedPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !editedCityID.isEmpty))
    }

    func saveTriggered() {
        guard canSave, !isSaving, !isUploadingMedia, let onSave else { return }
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
    @ObservedObject var viewModel: PPProviderProfileEditorViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(viewModel: PPProviderProfileEditorViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                sovereignNavigationBar
                if UIDevice.current.userInterfaceIdiom == .pad && geometry.size.width > 760 {
                    iPadSpatialCockpitLayout(geometry: geometry)
                } else {
                    iPhoneSensoryDeckLayout(width: geometry.size.width)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { stickyCommandDock }
            .background(Color(uiColor: .ppBackground))
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear { PPBrandFont.registerIfNeeded() }
    }

    // MARK: - Ambient Atmospheric Lighting

    private func ambientAtmosphericLighting(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(uiColor: .ppPrimary).opacity(colorScheme == .dark ? 0.16 : 0.08), Color.clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 200
                    )
                )
                .frame(width: min(width * 0.9, 360), height: min(width * 0.9, 360))
                .offset(x: Language.isRTL() ? 60 : -60, y: -180)
                .allowsHitTesting(false)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.purple.opacity(colorScheme == .dark ? 0.12 : 0.05), Color.clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 180
                    )
                )
                .frame(width: min(width * 0.8, 300), height: min(width * 0.8, 300))
                .offset(x: Language.isRTL() ? -50 : 50, y: 220)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    // MARK: - iPhone Sensory Deck Layout

    private func iPhoneSensoryDeckLayout(width: CGFloat) -> some View {
        let cardWidth = max(0, width - 32)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 18) {
                // 1. Live Customer Storefront Hologram (Mirrors Consumer App)
                liveStorefrontMirrorCard
                    .padding(.top, 4)

                // 2. Integrated Visual Identity & Media Studio
                mediaManagementStageCard

                // 3. Commercial Brand Identity & Credentials Deck
                brandIdentityCard

                // 4. Geographic Coverage & Qatar City Selector
                geographicPresenceCard

                // 5. Dedicated Personal User Profile Bridge Card
                userProfileGatewayCard

                // Generous Breathing Space for Sticky Save Dock
                Spacer().frame(height: 24)
            }
            .frame(width: cardWidth)
            .padding(.horizontal, 16)
            .frame(width: width)
        }
        .frame(width: width)
    }

    // MARK: - iPad Spatial Cockpit Layout

    private func iPadSpatialCockpitLayout(geometry: GeometryProxy) -> some View {
        HStack(alignment: .top, spacing: 20) {
            // Leading Wing: Media Studio, Brand Identity, City & Personal Bridge (46%)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    mediaManagementStageCard
                    brandIdentityCard
                    geographicPresenceCard
                    userProfileGatewayCard
                    Spacer().frame(height: 24)
                }
                .padding(.top, 4)
            }
            .frame(width: max(geometry.size.width * 0.46, 340))

            // Trailing Wing: Live Customer Storefront Hologram (54%)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    liveStorefrontMirrorCard
                    Spacer().frame(height: 24)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Sovereign Navigation Bar (Resilient, Non-Clipping)

    private var sovereignNavigationBar: some View {
        HStack(spacing: 12) {
            Button { viewModel.onDismiss?() } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .frame(width: 44, height: 44)
                    .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Language.get("Back", alter: nil))
            VStack(alignment: .leading, spacing: 3) {
                Text(Language.get("ProSettings_FacilityTitle", alter: nil))
                    .font(PPFont.bold(21, relativeTo: .title2))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .accessibilityAddTraits(.isHeader)
                if !viewModel.snapshot.providerTypeTitle.isEmpty {
                    Text(viewModel.snapshot.providerTypeTitle)
                        .font(PPFont.medium(13, relativeTo: .footnote))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .ppBackground))
    }

    // MARK: - 1. Live Customer Storefront Hologram (Mirrors Consumer App)

    private var storefrontPreviewHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(Language.get("ProSettings_StorefrontPreview", alter: nil), systemImage: "eye")
                .font(PPFont.bold(19, relativeTo: .headline))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)
            Text(Language.get("ProSettings_StorefrontDraft", alter: nil))
                .font(PPFont.regular(14, relativeTo: .subheadline))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var liveStorefrontMirrorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            storefrontPreviewHeader
            let covers = viewModel.snapshot.coverURLs
            let activeCover = covers.indices.contains(viewModel.selectedCoverIndex) ? covers[viewModel.selectedCoverIndex] : covers.first
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if let activeCover, let url = URL(string: activeCover), !activeCover.isEmpty {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image): image.resizable().scaledToFill()
                            case .empty: simulatorCoverArtisticPlaceholder.overlay { ProgressView() }
                            default: simulatorCoverArtisticPlaceholder
                            }
                        }
                        .id(activeCover)
                    } else { simulatorCoverArtisticPlaceholder }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 164)
                .clipped()
                if covers.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(covers.indices, id: \.self) { index in
                            Button { viewModel.selectedCoverIndex = index } label: {
                                Circle()
                                    .fill(index == viewModel.selectedCoverIndex ? Color(uiColor: .ppPrimary) : Color(uiColor: .ppTextSecondary).opacity(0.25))
                                    .frame(width: 7, height: 7)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(format: Language.get("ProSettings_CoverNumber", alter: nil), index + 1))
                            .accessibilityAddTraits(index == viewModel.selectedCoverIndex ? .isSelected : [])
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                HStack(alignment: .center, spacing: 12) {
                    Group {
                        if let avatar = viewModel.snapshot.avatarURL, let url = URL(string: avatar), !avatar.isEmpty {
                            AsyncImage(url: url) { phase in
                                if case .success(let image) = phase { image.resizable().scaledToFill() }
                                else { facilityAvatarFallback }
                            }
                        } else { facilityAvatarFallback }
                    }
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 15))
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
                    Spacer(minLength: 0)
                }
                .padding(14)
                if !viewModel.editedPhone.isEmpty {
                    Divider().padding(.horizontal, 14)
                    Label(viewModel.editedPhone, systemImage: "phone")
                        .font(PPFont.medium(15, relativeTo: .body))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(14)
                }
            }
            .background(Color(uiColor: .ppSurface))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color(uiColor: .ppSurfaceBorder).opacity(0.35), lineWidth: 0.5).allowsHitTesting(false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Artistic Empty State for Storefront Cover

    private var simulatorCoverArtisticPlaceholder: some View {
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

    // MARK: - 2. Integrated Visual Identity & Media Studio

    private var mediaManagementStageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeaderView(
                title: Language.isRTL() ? "الهوية البصرية ومعرض المتجر" : "Visual Identity & Showcase",
                subtitle: Language.isRTL() ? "إدارة الشعار التجاري وصور الغلاف الترويجية" : "Manage official commercial logo and promotional covers",
                symbol: "photo.stack.fill"
            )

            // A. Official Commercial Logo Module
            HStack(spacing: 14) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    viewModel.onChangeAvatar?()
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        ZStack {
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color(uiColor: .ppPrimary), Color.purple],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 2.2
                                )
                                .frame(width: 70, height: 70)

                            if let avatarStr = viewModel.snapshot.avatarURL, let url = URL(string: avatarStr), !avatarStr.isEmpty {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img.resizable().scaledToFill()
                                    case .empty:
                                        ZStack {
                                            facilityAvatarFallback
                                            ProgressView().scaleEffect(0.8)
                                        }
                                    default:
                                        facilityAvatarFallback
                                    }
                                }
                                .id(avatarStr)
                                .frame(width: 62, height: 62)
                                .clipShape(Circle())
                            } else {
                                facilityAvatarFallback
                                    .frame(width: 62, height: 62)
                            }

                            if viewModel.snapshot.isUploadingAvatar {
                                Circle()
                                    .fill(Color.black.opacity(0.45))
                                    .frame(width: 62, height: 62)
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .scaleEffect(0.85)
                            }
                        }

                        // Floating Camera Badge
                        ZStack {
                            Circle().fill(Color(uiColor: .ppPrimary))
                            Image(systemName: "camera.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color(uiColor: .ppSurface), lineWidth: 2))
                        .offset(x: 2, y: 2)
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(viewModel.snapshot.isUploadingAvatar)

                VStack(alignment: .leading, spacing: 3) {
                    Text(Language.isRTL() ? "الشعار التجاري الرسمي للمنشأة" : "Official Commercial Logo")
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundColor(Color(uiColor: .ppTextPrimary))

                    Text(Language.isRTL()
                         ? "يظهر في بطاقات البحث والواجهة الرئيسية لمتجرك."
                         : "Appears in search results and customer storefront header."
                    )
                    .font(PPFont.regular(11, relativeTo: .caption2))
                    .foregroundColor(Color(uiColor: .ppTextSecondary))
                    .lineLimit(2)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.onChangeAvatar?()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.isRTL() ? "تغيير الشعار" : "Change Logo")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                        }
                        .foregroundColor(Color(uiColor: .ppPrimary))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Color(uiColor: .ppPrimary).opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(viewModel.snapshot.isUploadingAvatar)
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.7), lineWidth: 0.8)
            )

            // B. Showcase Covers Reel
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(Language.isRTL() ? "صور الغلاف الترويجية" : "Promotional Cover Photos")
                        .font(PPFont.bold(13, relativeTo: .subheadline))
                        .foregroundColor(Color(uiColor: .ppTextPrimary))

                    if viewModel.snapshot.isUploadingCovers {
                        ProgressView()
                            .scaleEffect(0.7)
                    }

                    Spacer()

                    Text(String(format: Language.isRTL() ? "(%d / 5 صور)" : "(%d / 5 photos)", viewModel.snapshot.coverURLs.count))
                        .font(PPFont.medium(11, relativeTo: .caption2))
                        .foregroundColor(Color(uiColor: .ppTextSecondary))
                }

                if !viewModel.snapshot.coverURLs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(viewModel.snapshot.coverURLs.enumerated()), id: \.offset) { index, urlStr in
                                ZStack(alignment: .topTrailing) {
                                    if let url = URL(string: urlStr) {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image.resizable().scaledToFill()
                                            case .empty:
                                                ZStack {
                                                    coverThumbnailFallback
                                                    ProgressView().scaleEffect(0.8)
                                                }
                                            default:
                                                coverThumbnailFallback
                                            }
                                        }
                                        .id(urlStr)
                                        .frame(width: 140, height: 86)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    } else {
                                        coverThumbnailFallback
                                            .frame(width: 140, height: 86)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }

                                    // Delete Cover Badge
                                    Button {
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                        viewModel.onRemoveCover?(index)
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(Color.red)
                                                .frame(width: 22, height: 22)
                                                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .black))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    .padding(6)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(
                                            viewModel.selectedCoverIndex == index
                                                ? Color(uiColor: .ppPrimary)
                                                : Color(uiColor: .ppSurfaceBorder).opacity(0.8),
                                            lineWidth: viewModel.selectedCoverIndex == index ? 2 : 1
                                        )
                                )
                                .onTapGesture {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    viewModel.selectedCoverIndex = index
                                }
                            }

                            // Add More Card if under limit
                            if viewModel.snapshot.coverURLs.count < 5 {
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    viewModel.onAddCover?()
                                } label: {
                                    VStack(spacing: 5) {
                                        ZStack {
                                            Circle()
                                                .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                                                .frame(width: 32, height: 32)
                                            Image(systemName: "plus")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundColor(Color(uiColor: .ppPrimary))
                                        }
                                        Text(Language.isRTL() ? "إضافة غلاف" : "Add Cover")
                                            .font(PPFont.bold(11, relativeTo: .caption2))
                                            .foregroundColor(Color(uiColor: .ppPrimary))
                                    }
                                    .frame(width: 110, height: 86)
                                    .background(Color(uiColor: .ppPrimary).opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(
                                                Color(uiColor: .ppPrimary).opacity(0.35),
                                                style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                                            )
                                    )
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(viewModel.snapshot.isUploadingCovers)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    // Welcoming Hero Add Cover Banner (No duplicate 180pt box!)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.onAddCover?()
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                                    .frame(width: 44, height: 44)
                                if viewModel.snapshot.isUploadingCovers {
                                    ProgressView()
                                } else {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 20))
                                        .foregroundColor(Color(uiColor: .ppPrimary))
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(viewModel.snapshot.isUploadingCovers
                                     ? Language.get("ProviderProfileEditor_UploadingCovers", alter: Language.isRTL() ? "جارٍ رفع صور الغلاف" : "Uploading cover photos")
                                     : (Language.isRTL() ? "إضافة أول صورة غلاف للمنشأة" : "Add First Storefront Cover")
                                )
                                    .font(PPFont.bold(13.5, relativeTo: .subheadline))
                                    .foregroundColor(Color(uiColor: .ppTextPrimary))

                                Text(Language.isRTL()
                                     ? "أبعاد الغلاف الموصى بها: 16:9 لعرض جذاب أمام العملاء."
                                     : "Recommended ratio: 16:9 for optimal customer presentation."
                                )
                                .font(PPFont.regular(10.5, relativeTo: .caption2))
                                .foregroundColor(Color(uiColor: .ppTextSecondary))
                            }

                            Spacer(minLength: 0)

                            Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(uiColor: .ppTextSecondary))
                        }
                        .padding(12)
                        .background(Color(uiColor: .ppPrimary).opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    Color(uiColor: .ppPrimary).opacity(0.35),
                                    style: StrokeStyle(lineWidth: 1.2, dash: [6, 4])
                                )
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(viewModel.snapshot.isUploadingCovers)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.25), lineWidth: 0.5))

    }

    private var coverThumbnailFallback: some View {
        ZStack {
            Color(uiColor: .ppElevatedSurface)
            Image(systemName: "photo")
                .font(.system(size: 20))
                .foregroundColor(Color(uiColor: .ppTextSecondary))
        }
    }

    private var facilityAvatarFallback: some View {
        ZStack {
            Circle()
                .fill(Color(uiColor: .ppPrimary).opacity(0.15))
            Image(systemName: "building.2.fill")
                .font(.system(size: 24))
                .foregroundColor(Color(uiColor: .ppPrimary))
        }
    }

    // MARK: - 3. Commercial Brand Identity & Credentials Deck

    private var brandIdentityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeaderView(
                title: Language.isRTL() ? "الهوية التجارية وبيانات الاتصال" : "Commercial Identity & Contact",
                subtitle: Language.isRTL() ? "الاسم التجاري المعتمد ورقم هاتف خدمة العملاء" : "Official trade name and public customer service phone",
                symbol: "briefcase.fill"
            )

            // Trade Name Input
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(Language.isRTL() ? "الاسم التجاري المعتمد للمنشأة" : "Official Commercial Trade Name")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundColor(Color(uiColor: .ppTextPrimary))
                    Text("*")
                        .foregroundColor(Color(uiColor: .ppPrimary))
                }

                HStack(spacing: 10) {
                    Image(systemName: "building.2.fill")
                        .font(.system(size: 14))
                        .foregroundColor(Color(uiColor: .ppPrimary))
                        .frame(width: 20)

                    TextField(
                        Language.isRTL() ? "مثال: مجمع بيور بتس البيطري" : "e.g. PurePets Veterinary Center",
                        text: $viewModel.editedDisplayName
                    )
                    .font(PPFont.medium(14, relativeTo: .body))
                    .foregroundColor(Color(uiColor: .ppTextPrimary))

                    if !viewModel.editedDisplayName.isEmpty {
                        Button {
                            viewModel.editedDisplayName = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundColor(Color(uiColor: .ppTextSecondary))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.7), lineWidth: 0.8))
            }

            // Public Hotline / Phone Input
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.isRTL() ? "رقم الهاتف المعتمد للتواصل مع العملاء" : "Customer Support Hotline")
                    .font(PPFont.bold(12, relativeTo: .caption))
                    .foregroundColor(Color(uiColor: .ppTextPrimary))

                HStack(spacing: 10) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 14))
                        .foregroundColor(Color(uiColor: .ppPrimary))
                        .frame(width: 20)

                    TextField(
                        "+974 XXXXXXXX",
                        text: $viewModel.editedPhone
                    )
                    .font(PPFont.medium(14, relativeTo: .body))
                    .foregroundColor(Color(uiColor: .ppTextPrimary))
                    .keyboardType(.phonePad)
                    .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.7), lineWidth: 0.8))
            }

            // Official Classification Verified Banner
            if !viewModel.snapshot.providerTypeTitle.isEmpty {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                            .frame(width: 28, height: 28)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color(uiColor: .ppPrimary))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(Language.isRTL() ? "تصنيف المنشأة" : "Facility classification")
                            .font(PPFont.medium(10.5, relativeTo: .caption2))
                            .foregroundColor(Color(uiColor: .ppTextSecondary))
                        Text(viewModel.snapshot.providerTypeTitle)
                            .font(PPFont.bold(12.5, relativeTo: .caption))
                            .foregroundColor(Color(uiColor: .ppTextPrimary))
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.25), lineWidth: 0.5))

    }

    // MARK: - 4. Geographic Coverage & Qatar City Selector

    private var geographicPresenceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeaderView(
                title: Language.isRTL() ? "نطاق التغطية والفرع الرئيسي" : "Geographic Location & Main Branch",
                subtitle: Language.isRTL() ? "المدينة وموقع الفرع الرئيسي داخل دولة قطر" : "Select operating city and delivery coverage in Qatar",
                symbol: "mappin.and.ellipse"
            )

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                viewModel.onChangeCity?()
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(Color(uiColor: .ppPrimary))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.editedCityTitle.isEmpty
                             ? (Language.isRTL() ? "اختر المدينة في قطر" : "Select City in Qatar")
                             : viewModel.editedCityTitle
                        )
                        .font(PPFont.bold(14.5, relativeTo: .body))
                        .foregroundColor(Color(uiColor: .ppTextPrimary))

                        Text(Language.isRTL() ? "انقر لاختيار المدينة ونطاق الخدمات المعتمد" : "Tap to change service coverage area")
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundColor(Color(uiColor: .ppTextSecondary))
                    }

                    Spacer()

                    Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(uiColor: .ppTextSecondary))
                }
                .padding(12)
                .background(Color(uiColor: .ppElevatedSurface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.8), lineWidth: 0.8))
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.25), lineWidth: 0.5))

    }

    // MARK: - 5. Dedicated Personal User Profile Bridge Card

    private var userProfileGatewayCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            viewModel.onOpenUserProfile?()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color(uiColor: .ppPrimary).opacity(0.25), lineWidth: 1)
                        )

                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(Color(uiColor: .ppPrimary))
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(Language.isRTL() ? "الحساب والإعدادات الشخصية" : "User Profile & Account")
                            .font(PPFont.bold(14, relativeTo: .subheadline))
                            .foregroundColor(Color(uiColor: .ppTextPrimary))

                        Text(Language.isRTL() ? "مدخل مستقل" : "Separate Entry")
                            .font(PPFont.bold(9, relativeTo: .caption2))
                            .foregroundColor(Color(uiColor: .ppPrimary))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(uiColor: .ppPrimary).opacity(0.10), in: Capsule())
                    }

                    Text(Language.isRTL()
                         ? "تعديل اسم المشغل، البريد، تفضيلات المظهر واللغة"
                         : "Manage operator credentials, theme, language and account security")
                        .font(PPFont.regular(10.5, relativeTo: .caption2))
                        .foregroundColor(Color(uiColor: .ppTextSecondary))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(uiColor: .ppTextSecondary))
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .ppSurface), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color(uiColor: .ppSurfaceBorder).opacity(0.25), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.04), radius: 6, y: 2)
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Reusable Section Header

    private func sectionHeaderView(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .ppPrimary).opacity(0.12))
                    .frame(width: 30, height: 30)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(uiColor: .ppPrimary))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(PPFont.bold(14.5, relativeTo: .headline))
                    .foregroundColor(Color(uiColor: .ppTextPrimary))
                Text(subtitle)
                    .font(PPFont.regular(10.5, relativeTo: .caption2))
                    .foregroundColor(Color(uiColor: .ppTextSecondary))
            }
            Spacer()
        }
    }

    // MARK: - Intelligent Sticky Command Save Dock

    private var stickyCommandDock: some View {
        VStack(spacing: 8) {
            Divider()
            if viewModel.isUploadingMedia {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(Language.get("ProSettings_UploadingMedia", alter: nil))
                        .font(PPFont.medium(15, relativeTo: .subheadline))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else if viewModel.hasEdits || viewModel.isSaving {
                Button { viewModel.saveTriggered() } label: {
                    HStack(spacing: 8) {
                        if viewModel.isSaving { ProgressView().tint(.white) }
                        Text(Language.get(viewModel.isSaving ? "ProSettings_Saving" : "ProSettings_Save", alter: nil))
                            .font(PPFont.bold(17, relativeTo: .headline))
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color(uiColor: .ppPrimary), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canSave || viewModel.isSaving || viewModel.isUploadingMedia)
            } else {
                Label(Language.get("ProSettings_NoUnsavedChanges", alter: nil), systemImage: "checkmark.circle")
                    .font(PPFont.medium(15, relativeTo: .subheadline))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color(uiColor: .ppBackground))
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

    @objc public var currentEditedDisplayName: String {
        viewModel.editedDisplayName
    }

    @objc public var currentEditedPhone: String {
        viewModel.editedPhone
    }

    @objc public var currentEditedCityID: String {
        viewModel.editedCityID
    }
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
        onOpenUserProfile: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) -> PPProviderProfileEditorHostController {
        let vm = PPProviderProfileEditorViewModel(snapshot: snapshot)
        vm.onSave = onSave
        vm.onChangeAvatar = onChangeAvatar
        vm.onAddCover = onAddCover
        vm.onRemoveCover = onRemoveCover
        vm.onChangeCity = onChangeCity
        vm.onOpenUserProfile = onOpenUserProfile
        vm.onDismiss = onDismiss

        return PPProviderProfileEditorHostController(viewModel: vm)
    }
}
