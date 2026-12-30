//
//  PPAddEditVetStudioScreen.swift
//  PurePetsPro
//
//  RUNA OMEGA Reinvention — Unified Veterinary Team Experience:
//  1. PPVetsRosterScreen: Living Clinical Roster with honest duty status,
//     progressive control disclosure, 0ms optimistic active/disabled toggle
//     with instant inline undo, permission-honest empty/error/no-match states,
//     and adaptive iPad split-view live inspector.
//  2. PPVetDetailScreen / PPVetDetailContentView: Cohesive clinical dossier
//     with permission-gated actions, labeled contact strip, and live refresh.
//  3. PPAddEditVetStudioScreen: Unified PurePets Pro credentialing studio
//     preserving 100% of PPVetModel and PPVetManager contracts.
//

import SwiftUI
import UIKit
import PhotosUI
import FirebaseFirestore

extension PPVetModel: @unchecked Sendable {}

// MARK: - Localization Helper

@MainActor
private func vetCopy(_ ar: String, _ en: String) -> String {
    Language.isRTL() ? ar : en
}

// MARK: - Specialty Catalog Token

public struct PPSpecialtyTagItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let titleAr: String
    public let titleEn: String
    public let symbol: String

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }
}

public enum PPSpecialtyCatalog {
    public static let items: [PPSpecialtyTagItem] = [
        PPSpecialtyTagItem(id: "surgery", titleAr: "#طب_وجراحة_عامة", titleEn: "#GeneralSurgery", symbol: "cross.case.fill"),
        PPSpecialtyTagItem(id: "internal", titleAr: "#باطنية_بيطرية", titleEn: "#InternalMedicine", symbol: "stethoscope"),
        PPSpecialtyTagItem(id: "dental", titleAr: "#أسنان_وجراحة_فم", titleEn: "#DentalSurgery", symbol: "mouth.fill"),
        PPSpecialtyTagItem(id: "dermatology", titleAr: "#جلدية_وحساسية", titleEn: "#Dermatology", symbol: "allergens"),
        PPSpecialtyTagItem(id: "vaccines", titleAr: "#لقاحات_وتحصين", titleEn: "#Vaccinations", symbol: "syringe.fill"),
        PPSpecialtyTagItem(id: "emergency", titleAr: "#طوارئ_وعناية_مركزة", titleEn: "#EmergencyCare", symbol: "staroflife.fill"),
        PPSpecialtyTagItem(id: "radiology", titleAr: "#سونار_وأشعة", titleEn: "#Ultrasound", symbol: "waveform.path.ecg"),
        PPSpecialtyTagItem(id: "nutrition", titleAr: "#تغذية_علاجية", titleEn: "#ClinicalNutrition", symbol: "leaf.fill"),
        PPSpecialtyTagItem(id: "ophthalmology", titleAr: "#عيون_بيطرية", titleEn: "#Ophthalmology", symbol: "eye.fill"),
        PPSpecialtyTagItem(id: "orthopedics", titleAr: "#عظام_ومفاصل", titleEn: "#Orthopedics", symbol: "figure.walk")
    ]

    public static func extractTags(from description: String) -> [PPSpecialtyTagItem] {
        items.filter { description.contains($0.titleAr) || description.contains($0.titleEn) }
    }

    public static func cleanBio(from description: String) -> String {
        var text = description
        for item in items {
            text = text.replacingOccurrences(of: item.titleAr, with: "")
            text = text.replacingOccurrences(of: item.titleEn, with: "")
        }
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

// MARK: - Species Target Item

public struct PPSpeciesTargetItem: Identifiable, Hashable, Sendable {
    public let id: Int
    public let emoji: String
    public let titleAr: String
    public let titleEn: String

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }
}

public enum PPSpeciesCatalog {
    public static let items: [PPSpeciesTargetItem] = [
        PPSpeciesTargetItem(id: 1, emoji: "🐶", titleAr: "الكلاب", titleEn: "Dogs"),
        PPSpeciesTargetItem(id: 2, emoji: "🐱", titleAr: "القطط", titleEn: "Cats"),
        PPSpeciesTargetItem(id: 3, emoji: "🦜", titleAr: "الطيور", titleEn: "Birds"),
        PPSpeciesTargetItem(id: 4, emoji: "🐰", titleAr: "القوارض والأرانب", titleEn: "Small Pets"),
        PPSpeciesTargetItem(id: 5, emoji: "🐎", titleAr: "الخيول", titleEn: "Horses"),
        PPSpeciesTargetItem(id: 6, emoji: "🦎", titleAr: "حيوانات نادرة", titleEn: "Exotics")
    ]

    public static func matchedSpecies(for vet: PPVetModel) -> [PPSpeciesTargetItem] {
        let rawIDs = Set(vet.animalTypes.compactMap { Int($0) })
        let ids = rawIDs.isEmpty ? (vet.petMainKindID > 0 ? Set([vet.petMainKindID]) : Set<Int>()) : rawIDs
        return items.filter { ids.contains($0.id) }
    }
}

// MARK: - Permissions & Contact Helpers

@MainActor
struct PPVetPermissions {
    let partnerUID: String
    let canManageWorkspace: Bool
    let canCreateProfiles: Bool
    let canEditProfiles: Bool

    static var current: PPVetPermissions {
        let user = UserManager.shared().currentUser
        let uid: String = {
            if let u = user?.uid, !u.isEmpty { return u }
            if let i = user?.id, !i.isEmpty { return i }
            return PPProSessionCoordinator.shared().activeUID ?? ""
        }()
        let canVet = user?.canVetFeature ?? false
        return PPVetPermissions(
            partnerUID: uid,
            canManageWorkspace: canVet && (user?.canManageVetPermission ?? false),
            canCreateProfiles: canVet && (user?.canPostVetProfilePermission ?? false),
            canEditProfiles: canVet && (user?.canEditVetInfoPermission ?? false)
        )
    }

    func owns(_ vet: PPVetModel) -> Bool {
        !partnerUID.isEmpty && vet.userID == partnerUID
    }
}

@MainActor
private enum PPVetContactAction {
    static func call(_ phone: String) {
        let cleaned = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        var components = URLComponents()
        components.scheme = "tel"
        components.path = cleaned
        guard let url = components.url else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        UIApplication.shared.open(url)
    }

    static func openWhatsApp(_ number: String) {
        let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let clean = trimmed
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: " ", with: "")
        var components = URLComponents()
        components.scheme = "https"
        components.host = "wa.me"
        components.path = "/\(clean)"
        guard let url = components.url else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        UIApplication.shared.open(url)
    }
}

// MARK: - Filter, Sort & Undo Models

enum PPVetRosterFilter: String, CaseIterable, Identifiable {
    case all, active, disabled
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .all: return Language.get("Vet_Filter_All", alter: vetCopy("الكل", "All"))
        case .active: return Language.get("Vet_Filter_Active", alter: vetCopy("نشط", "Active"))
        case .disabled: return Language.get("Vet_Filter_Disabled", alter: vetCopy("معطّل", "Disabled"))
        }
    }
}

enum PPVetRosterSort: String, CaseIterable, Identifiable {
    case activeFirst, alphabetical, newest, lowestFee
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .activeFirst: return vetCopy("النشطون أولًا", "Active first")
        case .alphabetical: return vetCopy("أبجديًا", "A–Z")
        case .newest: return vetCopy("الأحدث إضافةً", "Newest")
        case .lowestFee: return vetCopy("الأقل كشفية", "Lowest fee")
        }
    }
}

struct PPVetUndoNotice: Identifiable, Equatable {
    let id = UUID()
    let vetID: String
    let vetTitle: String
    let previousDisabled: Bool
    let message: String
    let isError: Bool
}

// MARK: - Roster ViewModel (Real-Time + 0ms Optimistic Mutations)

@MainActor
final class PPVetRosterViewModel: ObservableObject {
    @Published var allVets: [PPVetModel] = []
    @Published var isLoading: Bool = true
    @Published var loadError: String? = nil
    @Published var filter: PPVetRosterFilter = .all
    @Published var sortOrder: PPVetRosterSort = .activeFirst
    @Published var searchQuery: String = ""
    @Published var selectedVetID: String? = nil
    @Published var notice: PPVetUndoNotice? = nil
    @Published var pendingToggleIDs: Set<String> = []
    @Published var vetPendingDelete: PPVetModel? = nil
    @Published var isDeleting: Bool = false
    @Published var searchFocusTrigger: Int = 0

    nonisolated(unsafe) private var listener: ListenerRegistration?
    nonisolated(unsafe) private var noticeDismissTask: Task<Void, Never>?

    var permissions: PPVetPermissions { PPVetPermissions.current }

    var ownedVets: [PPVetModel] {
        let perms = permissions
        return allVets.filter { perms.owns($0) }
    }

    var totalCount: Int { ownedVets.count }
    var activeCount: Int { ownedVets.filter { !$0.isDisabled }.count }
    var disabledCount: Int { ownedVets.filter { $0.isDisabled }.count }

    func count(for filter: PPVetRosterFilter) -> Int {
        switch filter {
        case .all: return totalCount
        case .active: return activeCount
        case .disabled: return disabledCount
        }
    }

    var hasActiveFilters: Bool {
        filter != .all || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filteredVets: [PPVetModel] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = ownedVets.filter { vet in
            switch filter {
            case .all: break
            case .active: if vet.isDisabled { return false }
            case .disabled: if !vet.isDisabled { return false }
            }
            if !q.isEmpty {
                let name = vet.title.lowercased()
                let desc = vet.descriptionText.lowercased()
                let phone = vet.phone.lowercased()
                let wa = vet.whatsapp.lowercased()
                if !name.contains(q) && !desc.contains(q) && !phone.contains(q) && !wa.contains(q) {
                    return false
                }
            }
            return true
        }

        return filtered.sorted { a, b in
            switch sortOrder {
            case .activeFirst:
                if a.isDisabled != b.isDisabled { return !a.isDisabled }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            case .alphabetical:
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            case .newest:
                return (a.createdAt ?? .distantPast) > (b.createdAt ?? .distantPast)
            case .lowestFee:
                if a.vetCost != b.vetCost { return a.vetCost < b.vetCost }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
        }
    }

    var selectedVet: PPVetModel? {
        if let id = selectedVetID, let match = filteredVets.first(where: { $0.vetID == id }) {
            return match
        }
        return filteredVets.first
    }

    func startListening() {
        stopListening()
        isLoading = true
        loadError = nil
        let ownerID = permissions.partnerUID
        listener = PPVetManager.shared().observeVets(forOwnerID: ownerID) { [weak self] vets, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isLoading = false
                if let error {
                    self.loadError = error.localizedDescription
                    return
                }
                self.loadError = nil
                self.allVets = vets ?? []
                if let currentID = self.selectedVetID,
                   !self.allVets.contains(where: { $0.vetID == currentID }) {
                    self.selectedVetID = self.filteredVets.first?.vetID
                }
            }
        }
    }

    func stopListening() {
        listener?.remove()
        listener = nil
    }

    func refresh() async {
        let ownerID = permissions.partnerUID
        guard !ownerID.isEmpty else { return }
        await withCheckedContinuation { continuation in
            PPVetManager.shared().fetchVets(forUserID: ownerID) { [weak self] vets, error in
                Task { @MainActor [weak self] in
                    guard let self else {
                        continuation.resume()
                        return
                    }
                    if let error {
                        self.showNotice(PPVetUndoNotice(
                            vetID: "",
                            vetTitle: "",
                            previousDisabled: false,
                            message: error.localizedDescription,
                            isError: true
                        ))
                    } else if let vets {
                        self.loadError = nil
                        self.allVets = vets
                    }
                    continuation.resume()
                }
            }
        }
    }

    func resetFilters() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        filter = .all
        searchQuery = ""
    }

    // 0ms Optimistic Status Toggle + Instant Inline Undo (no blocking confirmation modal)
    func toggleDisabled(for vet: PPVetModel) {
        guard permissions.canManageWorkspace, !vet.vetID.isEmpty else { return }
        let vetID = vet.vetID
        let previousDisabled = vet.isDisabled
        let nextDisabled = !previousDisabled

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        applyLocalDisabled(nextDisabled, forVetID: vetID)
        pendingToggleIDs.insert(vetID)

        let displayName = vet.title.isEmpty ? vetCopy("الطبيب", "Doctor") : vet.title
        let msg = nextDisabled
            ? vetCopy("تم تعطيل \(displayName)", "Disabled \(displayName)")
            : vetCopy("تم تفعيل \(displayName)", "Enabled \(displayName)")
        showNotice(PPVetUndoNotice(
            vetID: vetID,
            vetTitle: displayName,
            previousDisabled: previousDisabled,
            message: msg,
            isError: false
        ))

        PPVetManager.shared().setDisabled(nextDisabled, forVetID: vetID) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingToggleIDs.remove(vetID)
                if let error {
                    self.applyLocalDisabled(previousDisabled, forVetID: vetID)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    self.showNotice(PPVetUndoNotice(
                        vetID: "",
                        vetTitle: "",
                        previousDisabled: previousDisabled,
                        message: error.localizedDescription,
                        isError: true
                    ))
                }
            }
        }
    }

    func undoLastToggle() {
        guard let active = notice, !active.isError, !active.vetID.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let vetID = active.vetID
        let revertTo = active.previousDisabled
        notice = nil
        noticeDismissTask?.cancel()

        applyLocalDisabled(revertTo, forVetID: vetID)
        pendingToggleIDs.insert(vetID)

        PPVetManager.shared().setDisabled(revertTo, forVetID: vetID) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingToggleIDs.remove(vetID)
                if let error {
                    self.applyLocalDisabled(!revertTo, forVetID: vetID)
                    self.showNotice(PPVetUndoNotice(
                        vetID: "",
                        vetTitle: "",
                        previousDisabled: revertTo,
                        message: error.localizedDescription,
                        isError: true
                    ))
                }
            }
        }
    }

    func confirmDelete(_ vet: PPVetModel) {
        guard permissions.canManageWorkspace, !isDeleting else { return }
        isDeleting = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let deletedID = vet.vetID
        let deletedTitle = vet.title.isEmpty ? vetCopy("الملف", "Profile") : vet.title

        PPVetManager.shared().deleteVet(vet) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isDeleting = false
                self.vetPendingDelete = nil
                if let error {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    self.showNotice(PPVetUndoNotice(
                        vetID: "",
                        vetTitle: "",
                        previousDisabled: false,
                        message: error.localizedDescription,
                        isError: true
                    ))
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.allVets.removeAll { $0.vetID == deletedID }
                    if self.selectedVetID == deletedID {
                        self.selectedVetID = self.filteredVets.first?.vetID
                    }
                    self.showNotice(PPVetUndoNotice(
                        vetID: "",
                        vetTitle: "",
                        previousDisabled: false,
                        message: vetCopy("تم حذف \(deletedTitle)", "Deleted \(deletedTitle)"),
                        isError: false
                    ))
                }
            }
        }
    }

    func selectPreviousVet() {
        let rows = filteredVets
        guard !rows.isEmpty else { return }
        if let id = selectedVetID, let idx = rows.firstIndex(where: { $0.vetID == id }), idx > 0 {
            selectedVetID = rows[idx - 1].vetID
        } else {
            selectedVetID = rows.first?.vetID
        }
    }

    func selectNextVet() {
        let rows = filteredVets
        guard !rows.isEmpty else { return }
        if let id = selectedVetID, let idx = rows.firstIndex(where: { $0.vetID == id }), idx + 1 < rows.count {
            selectedVetID = rows[idx + 1].vetID
        } else {
            selectedVetID = rows.first?.vetID
        }
    }

    private func applyLocalDisabled(_ disabled: Bool, forVetID vetID: String) {
        guard let idx = allVets.firstIndex(where: { $0.vetID == vetID }) else { return }
        let updated = (allVets[idx].copy() as? PPVetModel) ?? allVets[idx]
        updated.isDisabled = disabled
        var copy = allVets
        copy[idx] = updated
        allVets = copy
    }

    private func showNotice(_ next: PPVetUndoNotice) {
        noticeDismissTask?.cancel()
        notice = next
        noticeDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.notice?.id == next.id {
                    self?.notice = nil
                }
            }
        }
    }

    deinit {
        listener?.remove()
        noticeDismissTask?.cancel()
    }
}

// MARK: - Main Roster Screen (RUNA OMEGA)

public struct PPVetsRosterScreen: View {
    @ObservedObject var viewModel: PPVetRosterViewModel
    let onBack: () -> Void
    let onAddVet: () -> Void
    let onOpenDetail: (PPVetModel) -> Void
    let onEditVet: (PPVetModel) -> Void
    let onManageSubscription: (PPVetModel) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var filterNamespace
    @FocusState private var searchFocused: Bool

    private var isSplitLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            AdminSurface.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topNavigationBar

                if isSplitLayout {
                    HStack(spacing: 0) {
                        rosterColumn
                            .frame(width: 396)
                        Rectangle()
                            .fill(AdminSurface.hairline.opacity(0.65))
                            .frame(width: 1)
                            .ignoresSafeArea(edges: .bottom)
                        inspectorColumn
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    rosterColumn
                }
            }

            if let notice = viewModel.notice {
                undoToastBanner(notice)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84), value: viewModel.notice)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear {
            PPBrandFont.registerIfNeeded()
        }
        .onChange(of: viewModel.searchFocusTrigger) { _, _ in
            searchFocused = true
        }
        .confirmationDialog(
            Language.get("Vet_Confirm_Delete_Title", alter: vetCopy("حذف ملف الطبيب", "Delete Veterinarian")),
            isPresented: Binding(
                get: { viewModel.vetPendingDelete != nil },
                set: { if !$0 { viewModel.vetPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(Language.get("Delete", alter: vetCopy("حذف", "Delete")), role: .destructive) {
                if let vet = viewModel.vetPendingDelete {
                    viewModel.confirmDelete(vet)
                }
            }
            Button(Language.get("Cancel", alter: vetCopy("إلغاء", "Cancel")), role: .cancel) {
                viewModel.vetPendingDelete = nil
            }
        } message: {
            Text(Language.get(
                "Vet_Confirm_Delete_Msg",
                alter: vetCopy("سيتم حذف ملف الطبيب نهائيًا من فريق العيادة.", "This permanently removes the veterinarian profile from your clinic team.")
            ))
        }
    }

    // MARK: - Top Bar

    private var topNavigationBar: some View {
        HStack(spacing: 12) {
            AdminSquircleBackButton(action: onBack)

            Spacer(minLength: 0)

            Text(Language.get("Vet_Section_Title", alter: vetCopy("الأطباء البيطريون", "Veterinarians")))
                .font(PPBrandFont.bold(size: 20, relativeTo: .headline))
                .foregroundStyle(AdminSurface.primaryText)
                .lineLimit(1)

            Spacer(minLength: 0)

            if viewModel.permissions.canCreateProfiles {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onAddVet()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(AdminSurface.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: AdminSurface.primary.opacity(0.24), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Language.get("Vet_Add_Title", alter: vetCopy("إضافة طبيب بيطري", "Add Veterinarian")))
                .accessibilityIdentifier("pro.vets.add")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - Roster Column

    private var rosterColumn: some View {
        VStack(spacing: 0) {
            editorialDutyHeader
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, viewModel.totalCount > 0 ? 14 : 6)

            if viewModel.totalCount > 0 {
                progressiveControlBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }

            Group {
                if viewModel.isLoading && viewModel.allVets.isEmpty {
                    loadingStateView
                } else if let errorText = viewModel.loadError, viewModel.allVets.isEmpty {
                    errorStateView(errorText)
                } else if viewModel.totalCount == 0 {
                    trueEmptyStateView
                } else if viewModel.filteredVets.isEmpty {
                    noMatchesStateView
                } else {
                    rosterListView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Honest Cardless Editorial Duty Header

    private var editorialDutyHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Language.get("Vet_Roster_Title", alter: vetCopy("الفريق البيطري", "Veterinary Team")))
                    .font(PPBrandFont.bold(size: 26, relativeTo: .title2))
                    .foregroundStyle(AdminSurface.primaryText)
                    .accessibilityAddTraits(.isHeader)

                dutyStatusLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var dutyStatusLine: some View {
        if viewModel.isLoading && viewModel.allVets.isEmpty {
            Text(vetCopy("جارٍ تحميل الفريق البيطري…", "Loading veterinary roster…"))
                .font(AdminType.footnote)
                .foregroundStyle(AdminCommandInk.secondary)
        } else if viewModel.totalCount == 0 {
            Text(viewModel.permissions.canCreateProfiles
                 ? vetCopy("ابدأ بإضافة أول طبيب أو عيادة لفريقك.", "Add your first doctor or clinic to begin.")
                 : vetCopy("لا توجد ملفات بيطرية مسجّلة لهذا الحساب حاليًا.", "No veterinary profiles registered on this account yet."))
                .font(AdminType.footnote)
                .foregroundStyle(AdminCommandInk.secondary)
        } else if viewModel.activeCount > 0 {
            HStack(spacing: 6) {
                Circle()
                    .fill(AdminSurface.emerald)
                    .frame(width: 7, height: 7)
                Text(vetCopy(
                    "\(viewModel.activeCount.englishDigits) نشط · \(viewModel.totalCount.englishDigits) إجمالي",
                    "\(viewModel.activeCount.englishDigits) active · \(viewModel.totalCount.englishDigits) total"
                ))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminCommandInk.secondary)
                .monospacedDigit()
            }
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(AdminSurface.amber)
                    .frame(width: 7, height: 7)
                Text(vetCopy(
                    "لا يوجد أطباء نشطون حاليًا · \(viewModel.totalCount.englishDigits) معطّل",
                    "No active doctors · \(viewModel.totalCount.englishDigits) disabled"
                ))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.amber)
                .monospacedDigit()
            }
        }
    }

    // MARK: - Progressive Filter & Search Controls (Only Shown When Roster Has Items)

    private var progressiveControlBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(PPVetRosterFilter.allCases) { item in
                    let selected = viewModel.filter == item
                    let count = viewModel.count(for: item)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) {
                            viewModel.filter = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.title)
                                .font(selected ? AdminType.caption1Bold : AdminType.caption1)
                            Text(count.englishDigits)
                                .font(AdminType.caption2Bold)
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(
                                    selected ? AdminSurface.primary.opacity(0.14) : AdminSurface.hairline.opacity(0.5),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? AdminSurface.primary : AdminCommandInk.secondary)
                        }
                        .foregroundStyle(selected ? AdminSurface.primaryText : AdminCommandInk.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 36)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(AdminSurface.surface)
                                    .shadow(color: Color.black.opacity(0.05), radius: 4, y: 1)
                                    .matchedGeometryEffect(id: "vetFilterSelection", in: filterNamespace)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.6), lineWidth: 0.75))

            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AdminCommandInk.secondary)
                        .accessibilityHidden(true)

                    TextField(
                        Language.get("Vet_Search_Placeholder", alter: vetCopy("ابحث بالاسم أو التخصص أو الهاتف…", "Search name, specialty, or phone…")),
                        text: $viewModel.searchQuery
                    )
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("pro.vets.search")

                    if !viewModel.searchQuery.isEmpty {
                        Button {
                            viewModel.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(AdminCommandInk.tertiary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(vetCopy("مسح البحث", "Clear search"))
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 42)
                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.8), lineWidth: 0.8))

                Menu {
                    ForEach(PPVetRosterSort.allCases) { option in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                viewModel.sortOrder = option
                            }
                        } label: {
                            if viewModel.sortOrder == option {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdminSurface.primaryText)
                        .frame(width: 42, height: 42)
                        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.8), lineWidth: 0.8))
                }
                .accessibilityLabel(vetCopy("الترتيب", "Sort") + ": " + viewModel.sortOrder.title)
            }
        }
    }

    // MARK: - Roster List

    private var rosterListView: some View {
        List {
            ForEach(viewModel.filteredVets, id: \.vetID) { vet in
                let isSelected = isSplitLayout && (viewModel.selectedVet?.vetID == vet.vetID)
                PPVetRosterRow(
                    vet: vet,
                    isSelected: isSelected,
                    canManageStatus: viewModel.permissions.canManageWorkspace,
                    isPendingToggle: viewModel.pendingToggleIDs.contains(vet.vetID),
                    onSelect: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if isSplitLayout {
                            viewModel.selectedVetID = vet.vetID
                        } else {
                            onOpenDetail(vet)
                        }
                    },
                    onToggleStatus: { viewModel.toggleDisabled(for: vet) },
                    onCall: { PPVetContactAction.call(vet.phone) },
                    onWhatsApp: { PPVetContactAction.openWhatsApp(vet.whatsapp.isEmpty ? vet.phone : vet.whatsapp) }
                )
                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    if viewModel.permissions.canEditProfiles {
                        Button {
                            onEditVet(vet)
                        } label: {
                            Label(Language.get("Vet_Edit_Title", alter: vetCopy("تعديل", "Edit")), systemImage: "pencil")
                        }
                        .tint(AdminSurface.primary)
                    }
                    if viewModel.permissions.canManageWorkspace {
                        Button {
                            viewModel.toggleDisabled(for: vet)
                        } label: {
                            Label(
                                vet.isDisabled
                                    ? Language.get("Vet_Action_Enable", alter: vetCopy("تفعيل", "Enable"))
                                    : Language.get("Vet_Action_Disable", alter: vetCopy("تعطيل", "Disable")),
                                systemImage: vet.isDisabled ? "checkmark.circle" : "pause.circle"
                            )
                        }
                        .tint(vet.isDisabled ? AdminSurface.emerald : AdminSurface.amber)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if viewModel.permissions.canManageWorkspace {
                        Button(role: .destructive) {
                            viewModel.vetPendingDelete = vet
                        } label: {
                            Label(Language.get("Delete", alter: vetCopy("حذف", "Delete")), systemImage: "trash")
                        }
                    }
                }
                .contextMenu {
                    Button {
                        if isSplitLayout {
                            viewModel.selectedVetID = vet.vetID
                        } else {
                            onOpenDetail(vet)
                        }
                    } label: {
                        Label(Language.get("Vet_Detail_Title", alter: vetCopy("عرض الملف", "View Profile")), systemImage: "person.text.rectangle")
                    }

                    if viewModel.permissions.canEditProfiles {
                        Button {
                            onEditVet(vet)
                        } label: {
                            Label(Language.get("Vet_Edit_Title", alter: vetCopy("تعديل الملف", "Edit Profile")), systemImage: "pencil")
                        }
                    }

                    if viewModel.permissions.canManageWorkspace {
                        Button {
                            viewModel.toggleDisabled(for: vet)
                        } label: {
                            Label(
                                vet.isDisabled
                                    ? Language.get("Vet_Action_Enable", alter: vetCopy("تفعيل", "Enable"))
                                    : Language.get("Vet_Action_Disable", alter: vetCopy("تعطيل", "Disable")),
                                systemImage: vet.isDisabled ? "checkmark.circle" : "pause.circle"
                            )
                        }

                        Button {
                            onManageSubscription(vet)
                        } label: {
                            Label(Language.get("Vet_Subscription", alter: vetCopy("الاشتراك", "Subscription")), systemImage: "creditcard")
                        }
                    }

                    if !vet.phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            PPVetContactAction.call(vet.phone)
                        } label: {
                            Label(Language.get("Vet_Action_Call", alter: vetCopy("اتصال", "Call")), systemImage: "phone")
                        }
                    }

                    if viewModel.permissions.canManageWorkspace {
                        Divider()
                        Button(role: .destructive) {
                            viewModel.vetPendingDelete = vet
                        } label: {
                            Label(Language.get("Delete", alter: vetCopy("حذف", "Delete")), systemImage: "trash")
                        }
                    }
                }
            }

            Color.clear
                .frame(height: 76)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await viewModel.refresh()
        }
    }

    // MARK: - iPad Split Inspector Column

    @ViewBuilder
    private var inspectorColumn: some View {
        if let vet = viewModel.selectedVet {
            PPVetDetailContentView(
                vet: vet,
                canEdit: viewModel.permissions.canEditProfiles && viewModel.permissions.owns(vet),
                canManage: viewModel.permissions.canManageWorkspace && viewModel.permissions.owns(vet),
                isPendingToggle: viewModel.pendingToggleIDs.contains(vet.vetID),
                onEdit: { onEditVet(vet) },
                onSubscription: { onManageSubscription(vet) },
                onToggleDisabled: { viewModel.toggleDisabled(for: vet) },
                onDelete: { viewModel.vetPendingDelete = vet }
            )
        } else {
            VStack(spacing: 14) {
                Image(systemName: "stethoscope")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(AdminCommandInk.tertiary)
                Text(vetCopy("معاينة الملف البيطري", "Veterinarian Inspector"))
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                Text(vetCopy("اختر طبيبًا من القائمة لمعاينة بياناته وإدارة حالته.", "Select a veterinarian from the roster to inspect and manage their profile."))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - States (Loading, Error, Permission-Honest Empty, No Matches)

    private var loadingStateView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(AdminSurface.primary)
            Text(vetCopy("جارٍ تحميل الأطباء البيطريين…", "Loading veterinarians…"))
                .font(AdminType.footnote)
                .foregroundStyle(AdminCommandInk.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(_ message: String) -> some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(AdminSurface.crimson.opacity(0.10))
                    .frame(width: 60, height: 60)
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(AdminSurface.crimson)
            }
            VStack(spacing: 6) {
                Text(Language.get("Vet_Roster_Load_Error", alter: vetCopy("تعذّر تحميل قائمة الأطباء", "Couldn’t load veterinarians")))
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 290)
            }
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                viewModel.startListening()
            } label: {
                Label(
                    Language.get("Vet_Roster_Retry", alter: vetCopy("إعادة المحاولة", "Retry")),
                    systemImage: "arrow.clockwise"
                )
                .font(AdminType.calloutBold)
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .frame(minHeight: 46)
                .background(AdminSurface.primary, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trueEmptyStateView: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(AdminSurface.primary.opacity(0.09))
                    .frame(width: 76, height: 76)
                Image(systemName: "stethoscope")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(AdminSurface.primary)
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(viewModel.permissions.canCreateProfiles
                     ? vetCopy("لا يوجد أطباء بيطريون بعد", "No veterinarians yet")
                     : vetCopy("لا يوجد أطباء بيطريون مسجّلون", "No veterinarians registered"))
                    .font(PPBrandFont.bold(size: 22, relativeTo: .title3))
                    .foregroundStyle(AdminSurface.primaryText)
                    .multilineTextAlignment(.center)

                Text(viewModel.permissions.canCreateProfiles
                     ? vetCopy("أضف ملفات أطباء عيادتك وتخصصاتهم ورسوم الكشفية لتظهر لمالكي الحيوانات الأليفة.",
                               "Add your clinic’s doctors, specialties, and consultation fees so pet owners can reach them.")
                     : vetCopy("لا تملك صلاحية إضافة ملفات أطباء بيطريين في هذا الحساب.",
                               "This account does not have permission to add new veterinarian profiles."))
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if viewModel.permissions.canCreateProfiles {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onAddVet()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                        Text(Language.get("Vet_Add_Title", alter: vetCopy("إضافة طبيب بيطري", "Add Veterinarian")))
                            .font(AdminType.calloutBold)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 50)
                    .background(AdminSurface.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: AdminSurface.primary.opacity(0.24), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pro.vets.emptyAdd")
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchesStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(AdminCommandInk.tertiary)
            VStack(spacing: 6) {
                Text(vetCopy("لا توجد نتائج مطابقة", "No matching veterinarians"))
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                Text(vetCopy("جرّب تعديل البحث أو عرض جميع الأطباء.", "Try adjusting your search or showing all veterinarians."))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminCommandInk.secondary)
            }
            if viewModel.hasActiveFilters {
                Button {
                    viewModel.resetFilters()
                } label: {
                    Text(vetCopy("مسح التصفية", "Reset filters"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primary)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 42)
                        .background(AdminSurface.primary.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Inline Undo / Feedback Toast

    private func undoToastBanner(_ notice: PPVetUndoNotice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(notice.isError ? AdminSurface.crimson : AdminSurface.emerald)

            Text(notice.message)
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.primaryText)
                .lineLimit(2)

            Spacer(minLength: 4)

            if !notice.isError && !notice.vetID.isEmpty {
                Button {
                    viewModel.undoLastToggle()
                } label: {
                    Text(vetCopy("تراجع", "Undo"))
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(AdminSurface.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AdminSurface.primary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 0.9)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 14, y: 5)
    }
}

// MARK: - Roster Row (Quiet, Scannable, Direct-Object Status Toggle)

private struct PPVetRosterRow: View {
    let vet: PPVetModel
    let isSelected: Bool
    let canManageStatus: Bool
    let isPendingToggle: Bool
    let onSelect: () -> Void
    let onToggleStatus: () -> Void
    let onCall: () -> Void
    let onWhatsApp: () -> Void

    private var hasPhone: Bool {
        !vet.phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasWhatsApp: Bool {
        !vet.whatsapp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasPhone
    }

    private var feeText: String {
        if vet.vetCost > 0 {
            return "\(Int(vet.vetCost.rounded()).englishDigits) \(Language.get("QAR", alter: vetCopy("ر.ق", "QAR")))"
        }
        return vetCopy("مجانية", "Free")
    }

    private var secondarySummary: String {
        let tags = PPSpecialtyCatalog.extractTags(from: vet.descriptionText)
        if let firstTag = tags.first {
            let cleaned = firstTag.localizedTitle.replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "_", with: " ")
            if tags.count > 1 {
                return "\(cleaned) +\((tags.count - 1).englishDigits)"
            }
            return cleaned
        }
        let species = PPSpeciesCatalog.matchedSpecies(for: vet)
        if !species.isEmpty {
            return species.prefix(3).map { "\($0.emoji) \($0.localizedTitle)" }.joined(separator: " · ")
        }
        if hasPhone {
            return vet.phone
        }
        return vet.localizedTypeName()
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                AdminRemoteImage(urlString: vet.logoURL, contentMode: .fill, targetSize: CGSize(width: 54, height: 54)) {
                    ZStack {
                        AdminSurface.primary.opacity(0.09)
                        Image(systemName: vet.type == .company ? "building.2.fill" : "stethoscope")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(AdminSurface.primary)
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .opacity(vet.isDisabled ? 0.55 : 1.0)

                Circle()
                    .fill(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(AdminSurface.surface, lineWidth: 2))
                    .offset(x: 2, y: 2)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(vet.title.isEmpty ? vetCopy("طبيب بيطري", "Veterinarian") : vet.title)
                        .font(PPBrandFont.bold(size: 16.5, relativeTo: .headline))
                        .foregroundStyle(vet.isDisabled ? AdminCommandInk.secondary : AdminSurface.primaryText)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(feeText)
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(vet.vetCost > 0 ? AdminSurface.primaryText : AdminSurface.emerald)
                        .monospacedDigit()
                }

                HStack(spacing: 6) {
                    Text(vet.localizedTypeName())
                        .font(AdminType.caption2Bold)
                        .foregroundStyle(AdminCommandInk.secondary)
                    Text("·")
                        .foregroundStyle(AdminCommandInk.tertiary)
                    Text(secondarySummary)
                        .font(AdminType.caption1)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    if canManageStatus {
                        Button(action: onToggleStatus) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                                    .frame(width: 6, height: 6)
                                Text(vet.isDisabled
                                     ? Language.get("Vet_Filter_Disabled", alter: vetCopy("معطّل", "Disabled"))
                                     : Language.get("Vet_Filter_Active", alter: vetCopy("نشط", "Active")))
                                    .font(AdminType.caption2Bold)
                            }
                            .foregroundStyle(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                (vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald).opacity(0.10),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isPendingToggle)
                        .accessibilityLabel(vet.isDisabled
                            ? Language.get("Vet_Action_Enable", alter: vetCopy("تفعيل", "Enable"))
                            : Language.get("Vet_Action_Disable", alter: vetCopy("تعطيل", "Disable")))
                    } else {
                        Text(vet.isDisabled
                             ? Language.get("Vet_Filter_Disabled", alter: vetCopy("معطّل", "Disabled"))
                             : Language.get("Vet_Filter_Active", alter: vetCopy("نشط", "Active")))
                            .font(AdminType.caption2Bold)
                            .foregroundStyle(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                    }

                    Spacer(minLength: 0)

                    if hasPhone {
                        Button(action: onCall) {
                            Image(systemName: "phone.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AdminCommandInk.secondary)
                                .frame(width: 32, height: 32)
                                .background(AdminSurface.control, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Language.get("Vet_Action_Call", alter: vetCopy("اتصال", "Call")))
                    }

                    if hasWhatsApp {
                        Button(action: onWhatsApp) {
                            Image(systemName: "message.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AdminSurface.emerald)
                                .frame(width: 32, height: 32)
                                .background(AdminSurface.emerald.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Language.get("Vet_Action_WhatsApp", alter: vetCopy("واتساب", "WhatsApp")))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isSelected ? AdminSurface.primary.opacity(0.07) : AdminSurface.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isSelected ? AdminSurface.primary.opacity(0.45) : AdminSurface.hairline.opacity(0.75), lineWidth: isSelected ? 1.4 : 0.8)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture(perform: onSelect)
    }
}

// MARK: - Unified Vet Detail Screen & Reusable Content View

public struct PPVetDetailScreen: View {
    @State private var vet: PPVetModel
    @State private var isPendingToggle = false
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var toastMessage: String? = nil
    @State private var toastIsError = false

    let onBack: () -> Void
    let onEdit: (PPVetModel) -> Void
    let onSubscription: (PPVetModel) -> Void
    let onDeleted: () -> Void

    public init(
        vet: PPVetModel,
        onBack: @escaping () -> Void,
        onEdit: @escaping (PPVetModel) -> Void,
        onSubscription: @escaping (PPVetModel) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        _vet = State(initialValue: vet)
        self.onBack = onBack
        self.onEdit = onEdit
        self.onSubscription = onSubscription
        self.onDeleted = onDeleted
    }

    private var permissions: PPVetPermissions { PPVetPermissions.current }
    private var canEdit: Bool { permissions.canEditProfiles && permissions.owns(vet) }
    private var canManage: Bool { permissions.canManageWorkspace && permissions.owns(vet) }

    public var body: some View {
        ZStack(alignment: .bottom) {
            AdminSurface.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    AdminSquircleBackButton(action: onBack)
                    Spacer(minLength: 0)
                    Text(Language.get("Vet_Detail_Title", alter: vetCopy("ملف الطبيب", "Veterinarian")))
                        .font(PPBrandFont.bold(size: 19, relativeTo: .headline))
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if canEdit {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onEdit(vet)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(AdminSurface.primary)
                                .frame(width: 44, height: 44)
                                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.8), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Language.get("Vet_Edit_Title", alter: vetCopy("تعديل الملف", "Edit Profile")))
                    } else {
                        Color.clear.frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                PPVetDetailContentView(
                    vet: vet,
                    canEdit: canEdit,
                    canManage: canManage,
                    isPendingToggle: isPendingToggle,
                    onEdit: { onEdit(vet) },
                    onSubscription: { onSubscription(vet) },
                    onToggleDisabled: toggleDisabled,
                    onDelete: { showDeleteConfirm = true }
                )
            }

            if let toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toastIsError ? AdminSurface.crimson : AdminSurface.emerald)
                    Text(toastMessage)
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.primaryText)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.9))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear {
            PPBrandFont.registerIfNeeded()
            refreshVet()
        }
        .confirmationDialog(
            Language.get("Vet_Confirm_Delete_Title", alter: vetCopy("حذف ملف الطبيب", "Delete Veterinarian")),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(Language.get("Delete", alter: vetCopy("حذف", "Delete")), role: .destructive) {
                deleteVet()
            }
            Button(Language.get("Cancel", alter: vetCopy("إلغاء", "Cancel")), role: .cancel) {}
        } message: {
            Text(Language.get(
                "Vet_Confirm_Delete_Msg",
                alter: vetCopy("سيتم حذف ملف الطبيب نهائيًا من فريق العيادة.", "This permanently removes the veterinarian profile from your clinic team.")
            ))
        }
    }

    private func refreshVet() {
        guard !vet.vetID.isEmpty else { return }
        PPVetManager.shared().fetchVet(byID: vet.vetID) { latest, _ in
            Task { @MainActor in
                if let latest {
                    self.vet = latest
                }
            }
        }
    }

    private func toggleDisabled() {
        guard canManage, !isPendingToggle else { return }
        let previous = vet.isDisabled
        let next = !previous
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let copy = vet.copy() as? PPVetModel {
            copy.isDisabled = next
            vet = copy
        } else {
            vet.isDisabled = next
        }
        isPendingToggle = true
        PPVetManager.shared().setDisabled(next, forVetID: vet.vetID) { error in
            Task { @MainActor in
                self.isPendingToggle = false
                if let error {
                    if let rollback = self.vet.copy() as? PPVetModel {
                        rollback.isDisabled = previous
                        self.vet = rollback
                    }
                    self.showToast(error.localizedDescription, isError: true)
                } else {
                    self.showToast(
                        next ? vetCopy("تم تعطيل الملف", "Profile disabled") : vetCopy("تم تفعيل الملف", "Profile enabled"),
                        isError: false
                    )
                }
            }
        }
    }

    private func deleteVet() {
        guard canManage, !isDeleting else { return }
        isDeleting = true
        PPVetManager.shared().deleteVet(vet) { error in
            Task { @MainActor in
                self.isDeleting = false
                if let error {
                    self.showToast(error.localizedDescription, isError: true)
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.onDeleted()
                }
            }
        }
    }

    private func showToast(_ message: String, isError: Bool) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            toastIsError = isError
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
            withAnimation {
                if self.toastMessage == message {
                    self.toastMessage = nil
                }
            }
        }
    }
}

private struct PPVetDetailContentView: View {
    let vet: PPVetModel
    let canEdit: Bool
    let canManage: Bool
    let isPendingToggle: Bool
    let onEdit: () -> Void
    let onSubscription: () -> Void
    let onToggleDisabled: () -> Void
    let onDelete: () -> Void

    private var cleanBio: String {
        PPSpecialtyCatalog.cleanBio(from: vet.descriptionText)
    }

    private var tags: [PPSpecialtyTagItem] {
        PPSpecialtyCatalog.extractTags(from: vet.descriptionText)
    }

    private var species: [PPSpeciesTargetItem] {
        PPSpeciesCatalog.matchedSpecies(for: vet)
    }

    private var formattedDate: String {
        guard let date = vet.availableDate else { return vetCopy("متاح الآن", "Available now") }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private var hasPhone: Bool {
        !vet.phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var whatsappNumber: String {
        let wa = vet.whatsapp.trimmingCharacters(in: .whitespacesAndNewlines)
        return wa.isEmpty ? vet.phone.trimmingCharacters(in: .whitespacesAndNewlines) : wa
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    AdminRemoteImage(urlString: vet.logoURL, contentMode: .fill, targetSize: CGSize(width: 74, height: 74)) {
                        ZStack {
                            AdminSurface.primary.opacity(0.09)
                            Image(systemName: vet.type == .company ? "building.2.fill" : "stethoscope")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(AdminSurface.primary)
                        }
                    }
                    .frame(width: 74, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(vet.title.isEmpty ? vetCopy("طبيب بيطري", "Veterinarian") : vet.title)
                            .font(PPBrandFont.bold(size: 22, relativeTo: .title3))
                            .foregroundStyle(AdminSurface.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            Text(vet.localizedTypeName())
                                .font(AdminType.caption1Bold)
                                .foregroundStyle(AdminCommandInk.secondary)

                            HStack(spacing: 4) {
                                Circle()
                                    .fill(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                                    .frame(width: 6, height: 6)
                                Text(vet.isDisabled
                                     ? Language.get("Vet_Status_Disabled", alter: vetCopy("معطّل", "Disabled"))
                                     : Language.get("Vet_Status_Active", alter: vetCopy("نشط", "Active")))
                                    .font(AdminType.caption2Bold)
                            }
                            .foregroundStyle(vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((vet.isDisabled ? AdminSurface.crimson : AdminSurface.emerald).opacity(0.10), in: Capsule())
                        }

                        Text(vet.vetCost > 0
                             ? "\(Int(vet.vetCost.rounded()).englishDigits) \(Language.get("QAR", alter: vetCopy("ر.ق", "QAR"))) · \(vetCopy("رسوم الكشفية", "Consultation fee"))"
                             : vetCopy("استشارة مجانية", "Free consultation"))
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(vet.vetCost > 0 ? AdminSurface.primary : AdminSurface.emerald)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))

                if hasPhone || !whatsappNumber.isEmpty {
                    HStack(spacing: 10) {
                        if hasPhone {
                            Button {
                                PPVetContactAction.call(vet.phone)
                            } label: {
                                Label(Language.get("Vet_Action_Call", alter: vetCopy("اتصال مباشر", "Call")), systemImage: "phone.fill")
                                    .font(AdminType.calloutBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.8), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }

                        if !whatsappNumber.isEmpty {
                            Button {
                                PPVetContactAction.openWhatsApp(whatsappNumber)
                            } label: {
                                Label(Language.get("Vet_Action_WhatsApp", alter: vetCopy("واتساب", "WhatsApp")), systemImage: "message.fill")
                                    .font(AdminType.calloutBold)
                                    .foregroundStyle(AdminSurface.emerald)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(AdminSurface.emerald.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AdminSurface.emerald.opacity(0.24), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !cleanBio.isEmpty || !tags.isEmpty || !species.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(vetCopy("التخصص والنبذة الطبية", "Clinical Profile"))
                            .font(AdminType.caption1Bold)
                            .foregroundStyle(AdminCommandInk.secondary)

                        if !tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(tags) { tag in
                                        HStack(spacing: 4) {
                                            Image(systemName: tag.symbol)
                                                .font(.system(size: 10, weight: .semibold))
                                            Text(tag.localizedTitle.replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "_", with: " "))
                                                .font(AdminType.caption2Bold)
                                        }
                                        .foregroundStyle(AdminSurface.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(AdminSurface.primary.opacity(0.09), in: Capsule())
                                    }
                                }
                            }
                        }

                        if !cleanBio.isEmpty {
                            Text(cleanBio)
                                .font(AdminType.subheadline)
                                .foregroundStyle(AdminSurface.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !species.isEmpty {
                            Divider().overlay(AdminSurface.hairline.opacity(0.7))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(species) { sp in
                                        Text("\(sp.emoji) \(sp.localizedTitle)")
                                            .font(AdminType.caption1Bold)
                                            .foregroundStyle(AdminSurface.primaryText)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(AdminSurface.control, in: Capsule())
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
                }

                VStack(spacing: 0) {
                    detailRow(
                        label: Language.get("Vet_Field_AvailableDate", alter: vetCopy("موعد التوفر", "Available From")),
                        value: formattedDate
                    )
                    if hasPhone {
                        Divider().overlay(AdminSurface.hairline.opacity(0.6))
                        detailRow(
                            label: Language.get("Vet_Field_Phone", alter: vetCopy("الهاتف", "Phone")),
                            value: vet.phone,
                            forceLTR: true
                        )
                    }
                    if !vet.whatsapp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Divider().overlay(AdminSurface.hairline.opacity(0.6))
                        detailRow(
                            label: Language.get("Vet_Field_Whatsapp", alter: vetCopy("واتساب", "WhatsApp")),
                            value: vet.whatsapp,
                            forceLTR: true
                        )
                    }
                    Divider().overlay(AdminSurface.hairline.opacity(0.6))
                    detailRow(
                        label: Language.get("Vet_Subscription", alter: vetCopy("الاشتراك", "Subscription")),
                        value: vet.localizedSubscriptionTierName()
                    )
                    if let endDate = vet.subscriptionEndDate {
                        Divider().overlay(AdminSurface.hairline.opacity(0.6))
                        let dateStr = endDate.formatted(date: .abbreviated, time: .omitted)
                        let expired = vet.isSubscriptionExpired()
                        detailRow(
                            label: Language.get("Vet_Sub_EndDate", alter: vetCopy("انتهاء الاشتراك", "Subscription Ends")),
                            value: expired ? "\(dateStr) (\(Language.get("Vet_Sub_Expired", alter: vetCopy("منتهي", "Expired"))))" : dateStr,
                            valueColor: expired ? AdminSurface.crimson : AdminSurface.primaryText
                        )
                    }
                    if let created = vet.createdAt {
                        Divider().overlay(AdminSurface.hairline.opacity(0.6))
                        detailRow(
                            label: Language.get("Vet_Field_CreatedAt", alter: vetCopy("تاريخ الإضافة", "Added On")),
                            value: created.formatted(date: .abbreviated, time: .omitted)
                        )
                    }
                }
                .padding(.horizontal, 16)
                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))

                if canEdit || canManage {
                    VStack(spacing: 10) {
                        if canEdit {
                            managementRowButton(
                                title: Language.get("Vet_Edit_Title", alter: vetCopy("تعديل الملف الطبي", "Edit Profile")),
                                icon: "pencil",
                                tint: AdminSurface.primary,
                                action: onEdit
                            )
                        }
                        if canManage {
                            managementRowButton(
                                title: vet.isDisabled
                                    ? Language.get("Vet_Action_Enable", alter: vetCopy("تفعيل الطبيب", "Enable Veterinarian"))
                                    : Language.get("Vet_Action_Disable", alter: vetCopy("تعطيل الطبيب", "Disable Veterinarian")),
                                icon: vet.isDisabled ? "checkmark.circle.fill" : "pause.circle.fill",
                                tint: vet.isDisabled ? AdminSurface.emerald : AdminSurface.amber,
                                disabled: isPendingToggle,
                                action: onToggleDisabled
                            )

                            managementRowButton(
                                title: Language.get("Vet_Subscription", alter: vetCopy("إدارة الاشتراك", "Manage Subscription")),
                                icon: "creditcard.fill",
                                tint: AdminSurface.primaryText,
                                action: onSubscription
                            )

                            managementRowButton(
                                title: Language.get("Delete", alter: vetCopy("حذف الملف", "Delete Profile")),
                                icon: "trash.fill",
                                tint: AdminSurface.crimson,
                                action: onDelete
                            )
                        }
                    }
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }

    private func detailRow(label: String, value: String, valueColor: Color = AdminSurface.primaryText, forceLTR: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(AdminType.footnote)
                .foregroundStyle(AdminCommandInk.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(AdminType.calloutBold)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, forceLTR ? .leftToRight : (Language.isRTL() ? .rightToLeft : .leftToRight))
        }
        .padding(.vertical, 13)
    }

    private func managementRowButton(title: String, icon: String, tint: Color, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(title)
                    .font(AdminType.calloutBold)
                    .foregroundStyle(tint)
                Spacer(minLength: 0)
                Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdminCommandInk.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1.0)
    }
}

// MARK: - Unified Add / Edit Clinical Studio (PurePets Pro Design Language)

public struct PPAddEditVetStudioScreen: View {
    private let vetToEdit: PPVetModel?
    private let onDismiss: () -> Void

    @State private var type: PPVetType = .personal
    @State private var title: String = ""
    @State private var licenseNumber: String = ""
    @State private var descriptionText: String = ""
    @State private var phone: String = ""
    @State private var whatsapp: String = ""
    @State private var vetCost: String = ""
    @State private var availableDate: Date = Date()
    @State private var petMainKindID: Int = 1
    @State private var selectedSpecialtyTags: Set<String> = []
    @State private var selectedSpeciesIDs: Set<Int> = [1, 2]
    @State private var emergency247: Bool = false
    @State private var homeVisitAvailable: Bool = false

    @State private var selectedImage: UIImage? = nil
    @State private var existingLogoURL: String? = nil
    @State private var showPhotoPicker: Bool = false
    @State private var photoPickerItem: PhotosPickerItem? = nil

    @State private var isSaving: Bool = false
    @State private var errorMessage: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(vetToEdit: PPVetModel?, onDismiss: @escaping () -> Void) {
        self.vetToEdit = vetToEdit
        self.onDismiss = onDismiss

        if let vet = vetToEdit {
            _type = State(initialValue: vet.type)
            _title = State(initialValue: vet.title)
            _descriptionText = State(initialValue: PPSpecialtyCatalog.cleanBio(from: vet.descriptionText))
            _phone = State(initialValue: vet.phone)
            _whatsapp = State(initialValue: vet.whatsapp)
            _vetCost = State(initialValue: vet.vetCost > 0 ? String(format: "%.0f", vet.vetCost) : "")
            _petMainKindID = State(initialValue: vet.petMainKindID > 0 ? vet.petMainKindID : 1)
            _existingLogoURL = State(initialValue: vet.logoURL.isEmpty ? nil : vet.logoURL)
            if let date = vet.availableDate {
                _availableDate = State(initialValue: date)
            }

            let extracted = Set(PPSpecialtyCatalog.extractTags(from: vet.descriptionText).map(\.id))
            _selectedSpecialtyTags = State(initialValue: extracted)

            let animals = vet.animalTypes
            if !animals.isEmpty {
                let ids = Set(animals.compactMap { Int($0) })
                _selectedSpeciesIDs = State(initialValue: ids.isEmpty ? [vet.petMainKindID > 0 ? vet.petMainKindID : 1] : ids)
            } else {
                _selectedSpeciesIDs = State(initialValue: [vet.petMainKindID > 0 ? vet.petMainKindID : 1])
            }
        }
    }

    private var isEditing: Bool {
        guard let vet = vetToEdit else { return false }
        return !vet.vetID.isEmpty
    }

    private var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            AdminSurface.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 16) {
                        if let error = errorMessage {
                            errorBanner(error)
                        }

                        identityHeaderSection
                        archetypeSwitcher
                        contactSection
                        feeAndScheduleSection
                        specialtiesSection
                        bioSection
                        speciesSection

                        Color.clear.frame(height: 92)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
                .scrollDismissesKeyboard(.interactively)
            }

            saveDock
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear { PPBrandFont.registerIfNeeded() }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoPickerItem, matching: .images)
        .onChange(of: photoPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        self.selectedImage = image
                        self.photoPickerItem = nil
                    }
                }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            AdminSquircleBackButton(action: onDismiss)
            Spacer(minLength: 0)
            Text(isEditing
                 ? Language.get("Vet_Edit_Title", alter: vetCopy("تعديل ملف الطبيب", "Edit Veterinarian"))
                 : Language.get("Vet_Add_Title", alter: vetCopy("إضافة طبيب بيطري", "Add Veterinarian")))
                .font(PPBrandFont.bold(size: 19, relativeTo: .headline))
                .foregroundStyle(AdminSurface.primaryText)
                .lineLimit(1)
            Spacer(minLength: 0)
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var identityHeaderSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showPhotoPicker = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        if let img = selectedImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 68, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        } else {
                            AdminRemoteImage(urlString: existingLogoURL, contentMode: .fill, targetSize: CGSize(width: 68, height: 68)) {
                                ZStack {
                                    AdminSurface.primary.opacity(0.09)
                                    Image(systemName: type == .company ? "building.2.fill" : "stethoscope")
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(AdminSurface.primary)
                                }
                            }
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }

                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(AdminSurface.primary, in: Circle())
                            .overlay(Circle().stroke(AdminSurface.surface, lineWidth: 2))
                            .offset(x: 3, y: 3)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(vetCopy("تغيير صورة الطبيب", "Change doctor photo"))

                VStack(alignment: .leading, spacing: 6) {
                    Text(vetCopy("الاسم الكامل أو اسم العيادة *", "Doctor or Clinic Name *"))
                        .font(AdminType.caption1Bold)
                        .foregroundStyle(AdminCommandInk.secondary)
                    TextField(
                        vetCopy("د. محمد أحمد أو عيادة بيور بيتس", "Dr. Name or Clinic Name"),
                        text: $title
                    )
                    .font(PPBrandFont.bold(size: 16, relativeTo: .body))
                    .foregroundStyle(AdminSurface.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(vetCopy("رقم الترخيص البيطري (اختياري)", "Veterinary License (Optional)"))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(AdminCommandInk.secondary)
                TextField(vetCopy("مثال: QTR-VET-8842", "e.g. QTR-VET-8842"), text: $licenseNumber)
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private var archetypeSwitcher: some View {
        HStack(spacing: 8) {
            archetypePill(
                selected: type == .personal,
                title: vetCopy("طبيب شخصي", "Individual Doctor"),
                icon: "stethoscope"
            ) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                    type = .personal
                }
            }

            archetypePill(
                selected: type == .company,
                title: vetCopy("عيادة ومجمع", "Clinic / Hospital"),
                icon: "building.2.fill"
            ) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                    type = .company
                }
            }
        }
    }

    private func archetypePill(selected: Bool, title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(AdminType.calloutBold)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? AdminSurface.primary : AdminCommandInk.secondary)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected ? AdminSurface.primary.opacity(0.10) : AdminSurface.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? AdminSurface.primary : AdminSurface.hairline.opacity(0.8), lineWidth: selected ? 1.4 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private var contactSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vetCopy("التواصل المباشر", "Direct Contact"))
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminCommandInk.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text(vetCopy("رقم الهاتف *", "Phone Number *"))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(AdminSurface.primaryText)
                HStack(spacing: 8) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AdminSurface.primary)
                    TextField("+974 XXXXXXXX", text: $phone)
                        .keyboardType(.phonePad)
                        .font(AdminType.subheadline)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(vetCopy("رقم الواتساب (اختياري)", "WhatsApp (Optional)"))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(AdminSurface.primaryText)
                HStack(spacing: 8) {
                    Image(systemName: "message.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AdminSurface.emerald)
                    TextField("+974 XXXXXXXX", text: $whatsapp)
                        .keyboardType(.phonePad)
                        .font(AdminType.subheadline)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))
            }

            Toggle(isOn: $emergency247) {
                Text(vetCopy("استقبال طوارئ 24 ساعة", "24/7 Emergency Care"))
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
            }
            .tint(AdminSurface.primary)

            Toggle(isOn: $homeVisitAvailable) {
                Text(vetCopy("توفر الزيارات المنزلية", "Home Visits Available"))
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
            }
            .tint(AdminSurface.primary)
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private var feeAndScheduleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vetCopy("رسوم الكشفية والتوفر", "Consultation Fee & Availability"))
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminCommandInk.secondary)

            HStack(spacing: 8) {
                TextField("0", text: $vetCost)
                    .keyboardType(.decimalPad)
                    .font(PPBrandFont.bold(size: 20, relativeTo: .title3))
                    .foregroundStyle(AdminSurface.primaryText)
                    .monospacedDigit()
                Text(Language.get("QAR", alter: vetCopy("ر.ق", "QAR")))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(AdminSurface.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AdminSurface.primary.opacity(0.10), in: Capsule())
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))

            HStack(spacing: 8) {
                feeChip(label: vetCopy("مجاني", "Free")) { vetCost = "0" }
                feeChip(label: "+25") { bumpFee(25) }
                feeChip(label: "+50") { bumpFee(50) }
                feeChip(label: "+100") { bumpFee(100) }
            }

            Divider().overlay(AdminSurface.hairline.opacity(0.7))

            HStack {
                Text(vetCopy("متاح بدءًا من", "Available From"))
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
                Spacer()
                DatePicker("", selection: $availableDate, displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: Language.isRTL() ? "ar_QA" : "en_US"))
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private func feeChip(label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(label)
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminSurface.primaryText)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private func bumpFee(_ delta: Double) {
        let current = Double(vetCost.normalizedEnglishDigits) ?? 0
        vetCost = String(format: "%.0f", max(0, current + delta))
    }

    private var specialtiesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vetCopy("التخصصات الإكلينيكية", "Clinical Specialties"))
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminCommandInk.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 8)], spacing: 8) {
                ForEach(PPSpecialtyCatalog.items) { item in
                    let selected = selectedSpecialtyTags.contains(item.id)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if selected {
                            selectedSpecialtyTags.remove(item.id)
                        } else {
                            selectedSpecialtyTags.insert(item.id)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(item.localizedTitle.replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "_", with: " "))
                                .font(AdminType.caption2Bold)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                            }
                        }
                        .foregroundStyle(selected ? .white : AdminSurface.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(selected ? AdminSurface.primary : AdminSurface.control, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(selected ? AdminSurface.primary : AdminSurface.hairline.opacity(0.75), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private var bioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(vetCopy("النبذة الطبية", "Medical Bio"))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(AdminCommandInk.secondary)
                Spacer()
                Text("\(descriptionText.count.englishDigits) / 500")
                    .font(AdminType.caption2)
                    .foregroundStyle(descriptionText.count > 500 ? AdminSurface.crimson : AdminCommandInk.tertiary)
                    .monospacedDigit()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    promptChip(
                        title: vetCopy("+ سنوات الخبرة", "+ Experience"),
                        snippet: vetCopy("خبرة إكلينيكية في طب وجراحة الحيوانات الأليفة.", "Clinical experience in pet medicine and surgery.")
                    )
                    promptChip(
                        title: vetCopy("+ العمليات والتعقيم", "+ Surgery"),
                        snippet: vetCopy("عمليات تعقيم وجراحة عامة بأجهزة تخدير آمنة.", "Spay, neuter, and general surgery with safe anesthesia.")
                    )
                    promptChip(
                        title: vetCopy("+ الزيارات المنزلية", "+ Home Visits"),
                        snippet: vetCopy("تتوفر خدمة الكشف والرعاية المنزلية.", "Home veterinary visits available.")
                    )
                }
            }

            ZStack(alignment: .topLeading) {
                if descriptionText.isEmpty {
                    Text(vetCopy("اكتب نبذة مختصرة عن الخبرة والخدمات المتوفرة…", "Write a short summary of credentials and services…"))
                        .font(AdminType.subheadline)
                        .foregroundStyle(AdminCommandInk.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                TextEditor(text: $descriptionText)
                    .font(AdminType.subheadline)
                    .foregroundStyle(AdminSurface.primaryText)
                    .frame(minHeight: 92)
                    .padding(6)
                    .scrollContentBackground(.hidden)
            }
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AdminSurface.hairline, lineWidth: 0.8))
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private func promptChip(title: String, snippet: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                descriptionText = snippet
            } else {
                descriptionText += " " + snippet
            }
        } label: {
            Text(title)
                .font(AdminType.caption2Bold)
                .foregroundStyle(AdminSurface.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AdminSurface.primary.opacity(0.09), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var speciesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vetCopy("الفصائل المعتمدة", "Species Treated"))
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminCommandInk.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(PPSpeciesCatalog.items) { item in
                    let selected = selectedSpeciesIDs.contains(item.id)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if selected {
                            if selectedSpeciesIDs.count > 1 {
                                selectedSpeciesIDs.remove(item.id)
                            }
                        } else {
                            selectedSpeciesIDs.insert(item.id)
                        }
                        if let first = selectedSpeciesIDs.sorted().first {
                            petMainKindID = first
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(item.emoji).font(.system(size: 20))
                            Text(item.localizedTitle)
                                .font(AdminType.caption2Bold)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(selected ? AdminSurface.primary : AdminSurface.primaryText)
                        .background(selected ? AdminSurface.primary.opacity(0.10) : AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? AdminSurface.primary : AdminSurface.hairline.opacity(0.75), lineWidth: selected ? 1.4 : 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(AdminSurface.hairline.opacity(0.75), lineWidth: 0.8))
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AdminSurface.crimson)
            Text(text)
                .font(AdminType.footnote)
                .foregroundStyle(AdminSurface.crimson)
            Spacer(minLength: 0)
            Button { errorMessage = nil } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AdminSurface.crimson)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(AdminSurface.crimson.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var saveDock: some View {
        VStack(spacing: 0) {
            Divider().overlay(AdminSurface.hairline)
            Button(action: saveVeterinarian) {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                    }
                    Text(isSaving
                         ? vetCopy("جارٍ الحفظ…", "Saving…")
                         : (isEditing
                            ? vetCopy("حفظ التحديثات", "Save Changes")
                            : vetCopy("إضافة الطبيب البيطري", "Add Veterinarian")))
                        .font(AdminType.calloutBold)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    (isFormValid && !isSaving) ? AdminSurface.primary : AdminSurface.primary.opacity(0.38),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(!isFormValid || isSaving)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .background(.ultraThinMaterial)
    }

    private func saveVeterinarian() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            errorMessage = vetCopy("يرجى كتابة اسم الطبيب أو العيادة.", "Please enter the doctor or clinic name.")
            return
        }

        let model = vetToEdit != nil ? ((vetToEdit!.copy() as? PPVetModel) ?? PPVetModel()) : PPVetModel()
        model.title = trimmedTitle
        model.phone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        model.whatsapp = whatsapp.trimmingCharacters(in: .whitespacesAndNewlines)

        var finalDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedTags = PPSpecialtyCatalog.items.filter { selectedSpecialtyTags.contains($0.id) }
        let tagsHeader = selectedTags.map(\.localizedTitle).joined(separator: " ")
        if !tagsHeader.isEmpty && !finalDesc.contains(tagsHeader) {
            finalDesc = finalDesc.isEmpty ? tagsHeader : "\(tagsHeader)\n\(finalDesc)"
        }
        model.descriptionText = finalDesc

        model.vetCost = Double(vetCost.normalizedEnglishDigits) ?? 0
        model.availableDate = availableDate
        model.petMainKindID = petMainKindID
        model.type = type
        model.animalTypes = selectedSpeciesIDs.sorted().map { String($0) }
        model.readyToContact = (!model.phone.isEmpty || !model.whatsapp.isEmpty)

        if !isEditing {
            model.canEditProfile = true
            model.canPostServices = true
            model.canPostMedicines = false
            model.verificationStatus = "pending"
        }

        isSaving = true
        errorMessage = nil

        let completionBlock: (Error?) -> Void = { error in
            Task { @MainActor in
                self.isSaving = false
                if let error {
                    self.errorMessage = error.localizedDescription
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.onDismiss()
                }
            }
        }

        if isEditing {
            PPVetManager.shared().updateVet(model, image: selectedImage, completion: completionBlock)
        } else {
            PPVetManager.shared().addVet(model, image: selectedImage, completion: completionBlock)
        }
    }
}

// MARK: - Objective-C Hosting Controllers

@objc(PPVetsRosterHostingController)
public final class PPVetsRosterHostingController: UIViewController {
    private let viewModel = PPVetRosterViewModel()
    private let onBack: () -> Void
    private let onAddVet: () -> Void
    private let onOpenDetail: (PPVetModel) -> Void
    private let onEditVet: (PPVetModel) -> Void
    private let onManageSubscription: (PPVetModel) -> Void
    private var hostingController: UIHostingController<PPVetsRosterScreen>?

    @objc(initWithOnBack:onAddVet:onOpenDetail:onEditVet:onManageSubscription:)
    public init(
        onBack: @escaping () -> Void,
        onAddVet: @escaping () -> Void,
        onOpenDetail: @escaping (PPVetModel) -> Void,
        onEditVet: @escaping (PPVetModel) -> Void,
        onManageSubscription: @escaping (PPVetModel) -> Void
    ) {
        self.onBack = onBack
        self.onAddVet = onAddVet
        self.onOpenDetail = onOpenDetail
        self.onEditVet = onEditVet
        self.onManageSubscription = onManageSubscription
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.ppBackground
        let screen = PPVetsRosterScreen(
            viewModel: viewModel,
            onBack: onBack,
            onAddVet: onAddVet,
            onOpenDetail: onOpenDetail,
            onEditVet: onEditVet,
            onManageSubscription: onManageSubscription
        )
        let host = UIHostingController(rootView: screen)
        host.view.backgroundColor = .clear
        hostingController = host
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        viewModel.startListening()
    }

    @objc public func refreshRoster() {
        Task { @MainActor in
            await viewModel.refresh()
        }
    }

    @objc public func focusSearch() {
        viewModel.searchFocusTrigger += 1
    }

    @objc public func selectPreviousVet() {
        viewModel.selectPreviousVet()
    }

    @objc public func selectNextVet() {
        viewModel.selectNextVet()
    }
}

@objc(PPVetDetailHostingController)
public final class PPVetDetailHostingController: UIViewController {
    private let vet: PPVetModel
    private let onBack: () -> Void
    private let onEdit: (PPVetModel) -> Void
    private let onSubscription: (PPVetModel) -> Void
    private let onDeleted: () -> Void
    private var hostingController: UIHostingController<PPVetDetailScreen>?

    @objc(initWithVet:onBack:onEdit:onSubscription:onDeleted:)
    public init(
        vet: PPVetModel,
        onBack: @escaping () -> Void,
        onEdit: @escaping (PPVetModel) -> Void,
        onSubscription: @escaping (PPVetModel) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        self.vet = vet
        self.onBack = onBack
        self.onEdit = onEdit
        self.onSubscription = onSubscription
        self.onDeleted = onDeleted
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.ppBackground
        let screen = PPVetDetailScreen(
            vet: vet,
            onBack: onBack,
            onEdit: onEdit,
            onSubscription: onSubscription,
            onDeleted: onDeleted
        )
        let host = UIHostingController(rootView: screen)
        host.view.backgroundColor = .clear
        hostingController = host
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
}

@objc(PPAddEditVetStudioHostingController)
public final class PPAddEditVetStudioHostingController: UIViewController {
    private let vetToEdit: PPVetModel?
    private let onDismissHandler: (() -> Void)?
    private var hostingController: UIHostingController<PPAddEditVetStudioScreen>?

    @objc public init(vetToEdit: PPVetModel?, onDismiss: (() -> Void)? = nil) {
        self.vetToEdit = vetToEdit
        self.onDismissHandler = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.ppBackground

        let studioView = PPAddEditVetStudioScreen(
            vetToEdit: self.vetToEdit,
            onDismiss: { [weak self] in
                if let handler = self?.onDismissHandler {
                    handler()
                } else if let nav = self?.navigationController {
                    nav.popViewController(animated: true)
                } else {
                    self?.dismiss(animated: true, completion: nil)
                }
            }
        )

        let host = UIHostingController(rootView: studioView)
        host.view.backgroundColor = .clear
        self.hostingController = host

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
