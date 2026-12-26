import SwiftUI
import PhotosUI
import VisionKit
import AVFoundation
import UniformTypeIdentifiers
import CryptoKit

extension Notification.Name {
    static let ppOrganizationCaseChanged = Notification.Name("PPOrganizationCaseChanged")
}

@MainActor
struct PPOrganizationStatusSection: View {
    @StateObject private var operations = PPOrgOperations()
    let uid: String
    let onApply: () -> Void
    let onWorkspace: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var summary = [String: Any]()
    @State private var session = PPOrgSession()
    @State private var pending = false
    @State private var problem: String?
    @State private var showTerm = false
    @State private var ready = false
    @State private var hasAccess = false
    @State private var enabled = false
    private var next: String { summary.orgString("nextAction") }
    private var palette: PPProPalette { .resolve(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !summary.isEmpty {
                let name = summary.orgMap("organization").orgString("name")
                Text(name.isEmpty ? orgText("activity") : name)
                    .font(PPBrandFont.bold(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                Text(orgText("next_" + next)).font(PPBrandFont.medium(17, relativeTo: .body))
                ForEach(["providerStatus","organizationStatus","verificationStatus","operationalState","termStatus"], id: \.self) { field in
                    LabeledContent(orgText(field)) { Text(status(summary.orgString(field))) }
                        .font(PPBrandFont.regular(16, relativeTo: .body))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if next == "correct", !summary.orgString("correction").isEmpty {
                    Label(summary.orgString("correction"), systemImage: "pencil")
                }
                if !enabled {
                    Text(orgText("limited")).foregroundStyle(.secondary)
                } else if next == "correct" || next == "submit" {
                    PPOrgPrimary(title: orgText(next), action: onApply)
                } else if next == "activate" {
                    Toggle(orgText("ready"), isOn: $ready)
                    PPOrgPrimary(title: orgText("activate"), busy: pending) {
                        operations.run { await refresh(activate: true) }
                    }.disabled(!ready)
                } else if next == "term" && !summary.orgString("profileId").isEmpty {
                    PPOrgPrimary(title: orgText("term")) { showTerm = true }
                }
            }
            if hasAccess {
                if summary.isEmpty || next == "active" || next == "restricted" {
                    PPOrgPrimary(title: orgText("workspace"), action: onWorkspace)
                } else {
                    Button(orgText("workspace"), action: onWorkspace).frame(minHeight: 44)
                }
            }
            if let problem {
                PPOrgProblem(message: problem, retry: { operations.run { await refresh() } })
            } else if !summary.isEmpty {
                Button(orgText("refresh")) { operations.run { await refresh() } }.frame(minHeight: 44)
            }
            if pending { ProgressView() }
        }
        .foregroundStyle(palette.text)
        .tint(palette.accentText)
        .disabled(pending)
        .onDisappear { operations.cancel() }
        .task(id: uid) { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .ppOrganizationCaseChanged)) { _ in
            operations.run { await refresh() }
        }
        .onChange(of: phase) { _, phase in if phase == .active { operations.run { await refresh() } } }
        .sheet(isPresented: $showTerm, onDismiss: { operations.run { await refresh() } }) {
            PPProviderSubscriptionStudioView(selectedProfileID: summary.orgString("profileId"), workforceOnly: false,
                onSelect: { _ in }, onApplications: { _ in showTerm = false },
                onMessage: { _, message in problem = message; showTerm = false }, onClose: { showTerm = false })
        }
    }

    private func status(_ value: String) -> String {
        switch value {
        case "pending", "submitted", "under_review", "resubmitted": return orgText("pending")
        case "setup_required", "not_started", "pending_activation", "ready_for_activation": return orgText("setup")
        case "needs_information", "changes_requested": return orgText("correct")
        case "verified", "active", "approved", "rejected", "restricted", "suspended", "expired", "paused", "cancelled", "revoked":
            return orgText(value)
        default: return orgText("notReady")
        }
    }

    private func refresh(activate: Bool = false) async {
        let current = PPOrgSession()
        guard !pending, !Task.isCancelled, uid == current.uid, session.generation == current.generation else { return }
        if !session.current { session = current }
        pending = true
        problem = nil
        defer { pending = false }
        var outcome: String?
        if enabled && activate && ready && next == "activate", let version = summary["version"] as? Int {
            do {
                _ = try await PPAdoptProStore.shared.organizationRequest("submitProviderApplication", [
                    "organizationAction": "activate", "organizationId": summary.orgString("organizationId"),
                    "expectedVersion": version, "teamReady": true
                ], session: session, mutation: true)
            } catch { outcome = orgRecovery(error) }
        }
        do {
            let access = try await PPOrgAccess.load(session)
            summary = access.summary
            enabled = access.enabled
            hasAccess = !access.memberships.isEmpty
            if next != "active" { problem = outcome }
        } catch {
            enabled = false
            summary = [:]
            hasAccess = false
            if session.current { problem = orgRecovery(error) }
        }
    }
}

// Private address, contact and original evidence bytes are never written to disk.
// Resume only the public draft and opaque upload references for the same account and revision.
private struct PPOrganizationDraft: Codable, Sendable {
    var id = ""
    var version = -1
    var plan = ""
    var hash = ""
    var type = ""
    var name = ""
    var description = ""
    var country = ""
    var city = ""
    var district = ""
    var website = ""
    var logo = ""
    var evidence: [String: String] = [:]
    var uploadedAt: [String: Date] = [:]
    var uploadIntents: [String: String] = [:]

    mutating func removeExpiredEvidence() {
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        evidence = evidence.filter { (uploadedAt[$0.key] ?? .distantPast) > cutoff }
    }

    mutating func prefill(_ summary: [String: Any]) {
        let profile = summary.orgMap("organization")
        let area = profile.orgMap("publicArea")
        name = profile.orgString("name")
        type = profile.orgString("type")
        description = profile.orgString("description")
        country = area.orgString("countryCode")
        city = area.orgString("city")
        district = area.orgString("district")
        website = profile.orgString("websiteURL")
        logo = profile.orgString("logoAssetId")
    }

    static func url(_ uid: String) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let digest = SHA256.hash(data: Data(uid.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent("organization-" + digest + ".json")
    }

    static func readEvidence(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: 2 * 1024 * 1024 + 1) ?? Data()
        try Task.checkCancellation()
        return data
    }

    static func restore(_ uid: String) async throws -> Self {
        try Task.checkCancellation()
        let file = try FileHandle(forReadingFrom: url(uid))
        defer { try? file.close() }
        let data = try file.read(upToCount: 128 * 1024) ?? Data()
        try Task.checkCancellation()
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func save(_ uid: String) throws {
        var url = try Self.url(uid)
        try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}

@MainActor
struct PPOrganizationApplicationView: View {
    @StateObject private var operations = PPOrgOperations()
    let onBack: () -> Void
    let onSubmitted: () -> Void
    @State private var session = PPOrgSession()
    @State private var access: PPOrgAccess?
    @State private var draft = PPOrganizationDraft()
    @State private var reservedApplicationID = ""
    @State private var line1 = ""
    @State private var privateCity = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var accepted = false
    @State private var stage = 0
    @State private var busy = false
    @State private var problem: String?
    @State private var target = ""
    @State private var picker: PhotosPickerItem?
    @State private var importing = false
    @State private var scanning = false
    @State private var preview: UIImage?
    @State private var uploadFailure: String?
    @State private var ready = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    private let types = ["animal_rescue", "shelter", "charity", "veterinary_partner", "foster_group"]
    private let stages = ["choosePlan", "publicProfile", "private", "review"]
    private var selected: PPProviderPlan? {
        access?.plans.first { $0.planID == draft.plan && $0.subscriptionPlanHash == draft.hash }
    }
    private var required: [String] { access?.documents ?? [] }
    private var palette: PPProPalette { .resolve(scheme) }

    var body: some View {
        NavigationStack {
            Form {
                if let access, ready {
                    Section {
                        Text(orgText(stages[stage])).font(PPBrandFont.bold(24, relativeTo: .title2))
                            .accessibilityAddTraits(.isHeader)
                        ProgressView(value: Double(stage + 1), total: Double(stages.count))
                        if !access.summary.orgString("correction").isEmpty {
                            Label(access.summary.orgString("correction"), systemImage: "pencil")
                        }
                    }
                    switch stage {
                    case 0: plans(access)
                    case 1: profile
                    case 2: privateDetails
                    default: review
                    }
                    if let problem { PPOrgProblem(message: problem) }
                    if !access.plans.isEmpty {
                        PPOrgPrimary(title: orgText(stage == 3 ? "submitNow" : "continue"), busy: busy) {
                            operations.run { await advance() }
                        }.disabled(selected == nil || (stage == 3 && !accepted))
                    }
                    if !draft.id.isEmpty { Button(orgText("saveExit")) { if save() { onBack() } }.frame(minHeight: 44) }
                } else if let problem {
                    PPOrgProblem(message: problem, retry: { operations.run { await load() } })
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .id(stage)
            .disabled(busy)
            .font(PPBrandFont.regular(17, relativeTo: .body))
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(orgText("apply")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(orgText(stage == 0 ? "cancel" : "back")) {
                        if stage == 0 { onBack() } else { stage -= 1; accepted = false; problem = nil }
                    }.disabled(busy)
                }
            }
        }
        .tint(palette.accentText)
        .interactiveDismissDisabled(busy || stage > 0)
        .onDisappear { operations.cancel() }
        .task { await load() }
        .onChange(of: phase) { _, value in
            if value == .background && ready { _ = save() }
            if value == .active && ready && !busy && !importing && !scanning { operations.run { await recheck() } }
        }
        .onChange(of: picker) { _, item in
            if let item { operations.run { await uploadLogo(item) } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .jpeg, .png]) { result in
            if case .success(let url) = result { operations.run { await uploadFile(url) } }
            else if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
                uploadFailure = target; problem = orgText("invalidFile")
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            PPPartnerNativeDocumentScanner { result in
                scanning = false
                switch result {
                case .scanned(let image):
                    guard let data = image.jpegData(compressionQuality: 0.7) else { problem = orgText("invalidFile"); return }
                    operations.run { await uploadEvidence(data, content: "image/jpeg") }
                case .failure(let key): problem = Language.get(key, alter: nil)
                case .cancelled: break
                }
            }.ignoresSafeArea()
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder private func plans(_ access: PPOrgAccess) -> some View {
        if access.plans.isEmpty {
            PPOrgProblem(message: orgText("noPlans"), retry: { operations.run { await load() } })
        } else {
            ForEach(access.plans, id: \.planID) { plan in
                Button {
                    draft.plan = plan.planID
                    draft.hash = plan.subscriptionPlanHash
                    accepted = false
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(plan.localizedName(), systemImage: draft.plan == plan.planID ? "checkmark.circle.fill" : "circle")
                            .font(PPBrandFont.bold(18, relativeTo: .headline))
                        Text(plan.localizedPriceLine()).foregroundStyle(palette.text)
                        Text(plan.localizedDescriptionText()).foregroundStyle(palette.secondary)
                    }.fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
                }.accessibilityAddTraits(draft.plan == plan.planID ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var profile: some View {
        Section(orgText("publicHint")) {
            Picker(orgText("type"), selection: $draft.type) {
                Text(orgText("select")).tag("")
                ForEach(types, id: \.self) { Text(orgText($0)).tag($0) }
            }
            TextField(orgText("name"), text: $draft.name)
            TextField(orgText("description"), text: $draft.description, axis: .vertical).lineLimit(3...12)
            TextField(orgText("website"), text: $draft.website)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            PhotosPicker(selection: $picker, matching: .images) {
                Label(orgText("logo"), systemImage: draft.logo.isEmpty ? "photo" : "checkmark.circle").frame(minHeight: 44)
            }
            if busy && target == "logo" { ProgressView(orgText("uploading")) }
        }
        Section(orgText("publicArea")) {
            TextField(orgText("country"), text: $draft.country).textInputAutocapitalization(.characters).autocorrectionDisabled()
            TextField(orgText("city"), text: $draft.city)
            TextField(orgText("district"), text: $draft.district)
        }
    }

    @ViewBuilder private var privateDetails: some View {
        Section {
            Label(orgText("privacy"), systemImage: "lock")
            TextField(orgText("address"), text: $line1)
            TextField(orgText("privateCity"), text: $privateCity)
            TextField(orgText("email"), text: $email)
                .keyboardType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never)
                .environment(\.layoutDirection, .leftToRight)
            TextField(orgText("phone"), text: $phone).keyboardType(.phonePad).environment(\.layoutDirection, .leftToRight)
        }.privacySensitive()
        Section(orgText("evidence")) {
            Text(orgText("fileHint")).foregroundStyle(palette.secondary)
            Text(orgText("evidenceExpiry")).foregroundStyle(palette.secondary)
            ForEach(required, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 8) {
                    Label(documentTitle(kind), systemImage: draft.evidence[kind] == nil ? "doc" : "checkmark.circle.fill")
                    if busy && target == kind {
                        ProgressView(orgText("uploading"))
                    } else {
                        Menu(orgText(draft.evidence[kind] == nil ? "attach" : "replace")) {
                            Button(orgText("chooseFile")) { target = kind; importing = true }
                            if VNDocumentCameraViewController.isSupported {
                                Button(orgText("scan")) {
                                    target = kind
                                    operations.run {
                                        guard await AVCaptureDevice.requestAccess(for: .video) else {
                                            problem = orgText("camera"); return
                                        }
                                        if session.current && target == kind && stage == 2 { scanning = true }
                                    }
                                }
                            }
                        }.frame(minHeight: 44)
                    }
                    if uploadFailure == kind { Text(orgText("retryFile")).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func documentTitle(_ kind: String) -> String {
        switch kind {
        case "registration", "commercial_registration", "registration_certificate": return orgText("registration")
        case "license", "organization_license": return orgText("license")
        case "identity", "owner_id": return orgText("identity")
        default: return orgIdentifier(kind.replacingOccurrences(of: "_", with: " "))
        }
    }

    @ViewBuilder private var review: some View {
        Section(orgText("preview")) {
            if let preview { Image(uiImage: preview).resizable().scaledToFit().frame(height: 72).accessibilityHidden(true) }
            Text(draft.name).font(PPBrandFont.bold(24, relativeTo: .title2))
            Text(orgText(draft.type))
            Text([draft.city, draft.district, draft.country].filter { !$0.isEmpty }.joined(separator: " · "))
            Text(draft.description)
            if !draft.website.isEmpty { Text(orgIdentifier(draft.website)) }
        }
        Section {
            Label(orgText("privateReady"), systemImage: "lock")
            DisclosureGroup(orgText("checkFiles")) {
                ForEach(required, id: \.self) { kind in
                    Label(documentTitle(kind), systemImage: draft.evidence[kind] == nil ? "doc" : "checkmark.circle")
                }
            }
            if let selected {
                Text(selected.localizedName()).font(PPBrandFont.bold(18, relativeTo: .headline))
                Text(selected.localizedPriceLine())
                Text(selected.localizedDescriptionText())
            }
            Toggle(orgText("terms"), isOn: $accepted)
        }
    }

    private func load() async {
        guard !busy else { return }
        busy = true; problem = nil; ready = false
        defer { busy = false }
        do {
            let value = try await PPOrgAccess.load(session)
            guard value.enabled, !value.documents.isEmpty else { throw PPOrgError.unavailable }
            let summary = value.summary
            guard summary.isEmpty || ["submit","correct"].contains(summary.orgString("nextAction")) else {
                throw PPOrgError.conflict
            }
            access = value
            if value.plans.isEmpty { ready = true; return }
            let reservation = try await PPAdoptProStore.shared.organizationRequest("submitProviderApplication", [
                "organizationAction": "reserve"
            ], session: session, mutation: true, intent: "reserve-" + String(summary["version"] as? Int ?? 0))
            let id = reservation.orgString("organizationId")
            let applicationID = reservation.orgString("applicationId")
            guard !id.isEmpty, !applicationID.isEmpty, let version = reservation["version"] as? Int,
                  summary.isEmpty || (id == summary.orgString("organizationId") &&
                    applicationID == summary.orgString("applicationId") && version == summary["version"] as? Int) else {
                throw PPOrgError.conflict
            }
            reservedApplicationID = applicationID
            draft = PPOrganizationDraft()
            let restored = try? await PPOrganizationDraft.restore(session.uid)
            try session.check()
            if let saved = restored, saved.id == id, saved.version == version {
                draft = saved
                draft.removeExpiredEvidence()
                if selected == nil && !draft.plan.isEmpty {
                    draft.hash = ""; draft.plan = ""; problem = orgText("termsChanged")
                }
            } else {
                draft.id = id
                draft.version = version
                draft.prefill(summary)
            }
            ready = true
        } catch { problem = orgRecovery(error) }
    }

    private func recheck() async {
        do {
            let value = try await PPOrgAccess.load(session)
            guard value.enabled, !value.documents.isEmpty else { throw PPOrgError.unavailable }
            let current = value.summary
            guard current.orgString("organizationId") == draft.id,
                  current.orgString("applicationId") == reservedApplicationID,
                  current["version"] as? Int == draft.version,
                  ["submit","correct"].contains(current.orgString("nextAction")) else { throw PPOrgError.conflict }
            access = value
            if selected == nil && !draft.plan.isEmpty {
                stage = 0; accepted = false; draft.plan = ""; draft.hash = ""; problem = orgText("termsChanged")
            }
            draft.removeExpiredEvidence()
            if stage == 3 && !required.allSatisfy({ draft.evidence[$0] != nil }) {
                stage = 2; accepted = false; problem = orgText("missingEvidence")
            }
        } catch {
            accepted = false; ready = false; problem = orgRecovery(error)
            NotificationCenter.default.post(name: .ppOrganizationCaseChanged, object: nil)
        }
    }

    private func save() -> Bool {
        guard session.current, !draft.id.isEmpty else { return false }
        do { try draft.save(session.uid); return true }
        catch { problem = orgText("draftError"); return false }
    }

    private func advance() async {
        guard session.current, !busy, selected != nil else { return }
        problem = nil
        if stage == 1 {
            let url = URLComponents(string: draft.website)
            guard types.contains(draft.type), !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  draft.name.utf16.count <= 140, !draft.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  draft.description.utf16.count <= 2400, draft.country.range(of: "^[A-Za-z]{2}$", options: .regularExpression) != nil,
                  !draft.city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, draft.city.utf16.count <= 100,
                  draft.district.utf16.count <= 100, draft.website.utf16.count <= 1000,
                  draft.website.isEmpty || (["https","http"].contains(url?.scheme ?? "") && url?.host != nil &&
                                             url?.user == nil && url?.password == nil) else {
                problem = orgText("publicValidation"); return
            }
        }
        if stage == 2 {
            let trimmed = [line1, privateCity, email, phone].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !trimmed[0].isEmpty, !trimmed[1].isEmpty, !trimmed[2].isEmpty || !trimmed[3].isEmpty,
                  line1.utf16.count <= 200, privateCity.utf16.count <= 100, email.utf16.count <= 160, phone.utf16.count <= 80 else {
                problem = orgText("privateValidation"); return
            }
            draft.removeExpiredEvidence()
            guard required.allSatisfy({ draft.evidence[$0] != nil }) else { problem = orgText("missingEvidence"); return }
        }
        if stage < 3 {
            _ = save()
            stage += 1
            return
        }
        guard accepted else { return }
        busy = true
        defer { busy = false }
        await recheck()
        guard ready, stage == 3, accepted, let selected else { return }
        let organization: [String: Any] = [
            "name": draft.name, "type": draft.type, "description": draft.description, "websiteURL": draft.website,
            "logoAssetId": draft.logo,
            "publicArea": ["countryCode": draft.country.uppercased(), "city": draft.city, "district": draft.district],
            "privateAddress": ["line1": line1, "city": privateCity],
            "contactInfo": ["email": email, "phone": phone]
        ]
        let documents = required.map { ["type": $0, "documentId": draft.evidence[$0] ?? ""] }
        do {
            let result = try await PPAdoptProStore.shared.organizationRequest("submitProviderApplication", [
                "organizationAction": "submit", "organizationId": draft.id, "expectedVersion": draft.version,
                "planId": selected.planID, "expectedPlanHash": selected.subscriptionPlanHash,
                "termsAccepted": true, "organization": organization, "documents": documents
            ], session: session, mutation: true)
            guard result.orgString("organizationId") == draft.id, result.orgString("applicationId") == reservedApplicationID,
                  result["version"] as? Int == draft.version + 1 else { throw PPOrgError.uncertain }
        } catch {
            // A lost reply is resolved only by the same owner, revision, plan and documents.
            let failure = orgRecovery(error)
            guard !Task.isCancelled, session.current else { return }
            guard let refreshed = try? await PPOrgAccess.load(session),
                  refreshed.summary.orgString("organizationId") == draft.id,
                  refreshed.summary.orgString("applicationId") == reservedApplicationID,
                  refreshed.summary["version"] as? Int == draft.version + 1,
                  refreshed.summary.orgString("planId") == selected.planID,
                  refreshed.summary.orgString("providerStatus") == "pending",
                  refreshed.summary.orgString("verificationStatus") == "pending",
                  Set(refreshed.summary.orgRows("documents").map { $0.orgString("documentId") }) ==
                    Set(documents.compactMap { $0["documentId"] }) else {
                problem = failure
                await recheck()
                return
            }
        }
        guard session.current, !Task.isCancelled else { return }
        if let url = try? PPOrganizationDraft.url(session.uid) { try? FileManager.default.removeItem(at: url) }
        NotificationCenter.default.post(name: .ppOrganizationCaseChanged, object: nil)
        UIAccessibility.post(notification: .announcement, argument: orgText("submitted"))
        onSubmitted()
    }

    private func uploadLogo(_ item: PhotosPickerItem) async {
        guard !busy else { return }
        busy = true; target = "logo"; problem = nil
        defer { busy = false; picker = nil }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else { throw PPOrgError.photo }
            let data = try await PPAdoptProStore.organizationPhoto(original)
            guard let image = UIImage(data: data) else {
                throw PPOrgError.invalidFile
            }
            try session.check()
            let assets = try await PPAdoptProStore.shared.uploadMedia([data], contextID: draft.id,
                organizationID: draft.id, contextType: "organization_logo")
            guard let asset = assets.first else { throw PPOrgError.invalidFile }
            draft.logo = asset; preview = image
            _ = save()
        } catch { problem = orgRecovery(error) }
    }

    private func uploadFile(_ url: URL) async {
        guard !busy, session.current, required.contains(target) else { return }
        let selectedKind = target
        busy = true
        defer { busy = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try await PPOrganizationDraft.readEvidence(url)
            let type: String
            if data.starts(with: [0xff,0xd8,0xff]) { type = "image/jpeg" }
            else if data.starts(with: [0x89,0x50,0x4e,0x47]) { type = "image/png" }
            else if data.starts(with: Data("%PDF-".utf8)) { type = "application/pdf" }
            else { throw PPOrgError.invalidFile }
            try session.check()
            guard target == selectedKind else { return }
            busy = false
            await uploadEvidence(data, content: type)
        } catch { uploadFailure = target; problem = orgText("invalidFile") }
    }

    private func uploadEvidence(_ data: Data, content: String) async {
        guard !busy, required.contains(target) else { return }
        let kind = target
        busy = true; problem = nil; uploadFailure = nil
        defer { busy = false }
        do {
            guard !data.isEmpty, data.count <= 2 * 1024 * 1024 else { throw PPOrgError.invalidFile }
            let intent = draft.uploadIntents[kind] ?? UUID().uuidString
            draft.uploadIntents[kind] = intent
            draft.evidence[kind] = nil
            draft.uploadedAt[kind] = nil
            guard save() else { return }
            let result = try await PPAdoptProStore.shared.organizationRequest("submitProviderApplication", [
                "organizationAction": "upload_document", "organizationId": draft.id, "expectedVersion": draft.version,
                "documentType": kind, "contentType": content, "contentBase64": data.base64EncodedString()
            ], session: session, mutation: true, intent: intent)
            let documentID = result.orgString("documentId")
            guard !documentID.isEmpty, result.orgString("type") == kind else { throw PPOrgError.invalidFile }
            draft.evidence[kind] = documentID
            draft.uploadedAt[kind] = Date()
            draft.uploadIntents[kind] = nil
            _ = save()
        } catch { uploadFailure = kind; problem = orgRecovery(error) }
    }
}
