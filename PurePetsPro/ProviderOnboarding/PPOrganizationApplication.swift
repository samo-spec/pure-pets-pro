import SwiftUI
import PhotosUI
import VisionKit
import AVFoundation
import UniformTypeIdentifiers
import CryptoKit

extension Notification.Name {
    static let ppOrganizationCaseChanged = Notification.Name("PPOrganizationCaseChanged")
}


private extension Notification.Name {
    static let ppOrgTransition = Notification.Name("PPProSessionTransitionWillBeginNotification")
}

private enum PPOrgStudio {
    static let purple = Color(red: 115.0/255, green: 86.0/255, blue: 179.0/255)
    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.81, green: 0.74, blue: 1) : purple
    }
}

private struct PPOrgCorrection: View {
    let note: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(orgText("correctionTitle"), systemImage: "pencil")
                .font(PPBrandFont.bold(17, relativeTo: .headline))
                .foregroundStyle(PPOrgStudio.ink(scheme))
            Text(verbatim: note.isEmpty ? orgText("termsChanged") : note)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(PPOrgStudio.ink(scheme).opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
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

    private var accent: Color { PPOrgStudio.ink(scheme) }
    private let states = ["providerStatus", "organizationStatus", "verificationStatus", "operationalState", "termStatus"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !summary.isEmpty || hasAccess || problem != nil {
                VStack(alignment: .leading, spacing: 16) {
                    if !summary.isEmpty {
                        let name = summary.orgMap("organization").orgString("name")
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "person.3.fill").foregroundStyle(accent).accessibilityHidden(true)
                                .frame(width: 44, height: 44).background(accent.opacity(0.10), in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name.isEmpty ? orgText("activity") : name)
                                    .font(PPBrandFont.bold(23, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                                Text(orgText("next_" + next)).foregroundStyle(palette.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Button { operations.run { await refresh() } } label: {
                                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                            }.accessibilityLabel(orgText("refresh")).buttonStyle(PPProHomeControlStyle())
                        }
                        if next == "correct" {
                            PPOrgCorrection(note: summary.orgString("correction"))
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(states, id: \.self) { key in
                                Divider().accessibilityHidden(true)
                                let value = status(summary.orgString(key))
                                ViewThatFits(in: .horizontal) {
                                    HStack {
                                        Text(orgText(key)).foregroundStyle(palette.secondary).fixedSize()
                                        Spacer(minLength: 12)
                                        Text(value).font(PPBrandFont.bold(16, relativeTo: .body)).fixedSize()
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(orgText(key)).foregroundStyle(palette.secondary)
                                        Text(value).font(PPBrandFont.bold(16, relativeTo: .body))
                                    }
                                }
                                .padding(.vertical, 9)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        if !enabled {
                            Text(orgText("limited")).foregroundStyle(palette.secondary)
                        } else if next == "correct" || next == "submit" {
                            PPOrgPrimary(title: orgText(next), action: onApply)
                        } else if next == "activate" {
                            Toggle(orgText("ready"), isOn: $ready).tint(PPOrgStudio.purple)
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
                    } else if pending && next != "activate" {
                        ProgressView().accessibilityLabel(orgText("refresh"))
                    }
                }
                .font(PPBrandFont.medium(16, relativeTo: .body))
                .fixedSize(horizontal: false, vertical: true)
                .padding(18)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else if pending {
                ProgressView().frame(maxWidth: .infinity).accessibilityLabel(orgText("checkStatus"))
            }
        }
        .foregroundStyle(palette.text)
        .tint(accent)
        .disabled(pending)
        .onReceive(NotificationCenter.default.publisher(for: .ppOrgTransition)) { _ in
            operations.cancel()
            showTerm = false
            ready = false
            summary = [:]
            hasAccess = false
            enabled = false
            problem = nil
        }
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
            if summary.orgString("organizationId") != access.summary.orgString("organizationId") ||
                (summary["version"] as? Int) != (access.summary["version"] as? Int) ||
                access.summary.orgString("nextAction") != "activate" { ready = false }
            summary = access.summary
            enabled = access.enabled
            hasAccess = !access.memberships.isEmpty
            if next != "active" { problem = outcome }
        } catch {
            enabled = false; ready = false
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
        evidence = evidence.filter { key, value in
            guard !value.isEmpty, let start = uploadedAt[key] else { return false }
            return start > cutoff && start <= Date()
        }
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.verticalSizeClass) private var heightClass
    @FocusState private var fieldFocus: String?
    @AccessibilityFocusState private var atHeading: Bool
    @State private var attempted = false
    @State private var refreshing = false
    @State private var wasInBackground = false
    @State private var invalidated = false
    @State private var reportingError = false

    private var accent: Color { PPOrgStudio.ink(scheme) }
    private var locked: Bool { busy || refreshing || invalidated }
    private var inlineDock: Bool { size.isAccessibilitySize || heightClass == .compact }
    private var steps: [PPPartnerStudioStep] { [.plan, .identity, .credentials, .review] }
    private var stepLabel: String { String(format: orgText("studioStep"), stage + 1, stages.count) }

    private var studio: some View {
        VStack(spacing: 0) {
            topBar
            if let access, ready {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(orgText(stages[stage]))
                                .font(PPBrandFont.bold(29, relativeTo: .title))
                                .accessibilityAddTraits(.isHeader).accessibilityFocused($atHeading)
                                .accessibilityValue(stepLabel)
                            if stage == 0 && access.summary.orgString("nextAction") == "correct" {
                                PPOrgCorrection(note: access.summary.orgString("correction"))
                            }
                            switch stage {
                            case 0: plans(access)
                            case 1: profile
                            case 2: privateDetails
                            default: review
                            }
                            if let problem {
                                PPOrgProblem(message: problem).id("problem")
                            }
                            if inlineDock { dock }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
                    }
                    .id(stage)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: reportingError) { _, _ in
                        if problem != nil { proxy.scrollTo("problem", anchor: .bottom) }
                    }
                    .onChange(of: problem) { _, value in
                        if value != nil { proxy.scrollTo("problem", anchor: .bottom) }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !inlineDock { dock.padding(.horizontal, 20).padding(.vertical, 10).background(palette.canvas) }
                }
            } else if let problem {
                ScrollView {
                    PPOrgProblem(message: problem, retry: { operations.run { await load() } }).padding(24)
                }
            } else {
                ProgressView(orgText("preparing")).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .font(PPBrandFont.regular(17, relativeTo: .body))
        .foregroundStyle(palette.text)
        .background(palette.canvas.ignoresSafeArea())
        .tint(accent)
        .disabled(locked)
    }

    var body: some View {
        studio
        .interactiveDismissDisabled(locked || stage > 0)
        .onChange(of: stage) { _, _ in
            attempted = false; fieldFocus = nil; atHeading = true
        }
        .task(id: draft.evidence) {
            while let oldest = draft.evidence.keys.compactMap({ draft.uploadedAt[$0] }).min() {
                let remaining = oldest.addingTimeInterval(86400).timeIntervalSinceNow
                do { try await Task.sleep(for: .seconds(max(1, min(remaining, 86400)))) }
                catch { return }
                guard !Task.isCancelled && session.current && !invalidated else { return }
                guard !busy && !refreshing else { continue }
                let before = draft.evidence.count
                draft.removeExpiredEvidence()
                if before != draft.evidence.count {
                    if stage == 3 { returnTo(2) }
                    accepted = false; problem = orgText("missingEvidence")
                    _ = save()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ppOrgTransition)) { _ in abandonSession() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionDidChangeActiveRuntimeNotification"))) { _ in
            if !session.current { abandonSession() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionDidSuspendNotification"))) { _ in
            abandonSession()
        }
        .onDisappear { if !scanning && !importing { operations.cancel() } }
        .task { if !ready && !invalidated { await load() } }
        .onChange(of: phase) { _, value in
            if value == .background {
                wasInBackground = true
                if ready { _ = save() }
            }
            guard value == .active else { return }
            guard session.current else { abandonSession(); return }
            // Photo, document and camera permission sheets can briefly make the app inactive.
            // Do not start a competing refresh while their completion is delivering an upload.
            guard wasInBackground else { return }
            wasInBackground = false
            if ready && !locked && !importing && !scanning && picker == nil && !draft.id.isEmpty {
                operations.run {
                    guard !locked else { return }
                    refreshing = true
                    defer { refreshing = false }
                    await recheck()
                }
            }
        }
        .onChange(of: picker) { _, item in
            if let item, !invalidated { operations.run { await uploadLogo(item) } }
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

    private func abandonSession() {
        guard !invalidated else { return }
        invalidated = true
        operations.cancel()
        line1 = ""
        privateCity = ""
        email = ""
        phone = ""
        draft = PPOrganizationDraft()
        preview = nil
        picker = nil
        access = nil
        accepted = false
        ready = false
        importing = false
        scanning = false
        problem = nil
        onBack()
    }

    private func returnTo(_ index: Int) {
        guard !locked, index < stage, index >= 0 else { return }
        fieldFocus = nil; accepted = false; problem = nil
        stage = index
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    if stage == 0 { onBack() } else { returnTo(stage - 1) }
                } label: {
                    Image(systemName: stage == 0 ? "xmark" : "chevron.backward")
                        .font(.body.weight(.semibold)).frame(width: 44, height: 44)
                        .background(palette.surface, in: Circle())
                }
                .accessibilityLabel(orgText(stage == 0 ? "cancel" : "back"))
                .buttonStyle(PPProHomeControlStyle())
                if size.isAccessibilitySize {
                    Text(stepLabel).font(PPBrandFont.medium(15, relativeTo: .subheadline))
                } else {
                    Text(orgText("apply")).font(PPBrandFont.bold(17, relativeTo: .headline))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if ready && !draft.id.isEmpty {
                    Menu {
                        if stage > 0 {
                            ForEach(0..<stage, id: \.self) { index in
                                Button(orgText(stages[index])) { returnTo(index) }
                            }
                            Divider()
                        }
                        Button(orgText("saveExit")) {
                            guard websiteOK else {
                                problem = orgText("studioURL")
                                reportingError.toggle()
                                return
                            }
                            if save() { onBack() }
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                            .background(palette.surface, in: Circle())
                    }.accessibilityLabel(orgText("studioOptions"))
                }
            }
            if ready {
                PPStudioStepBar(steps: steps, currentStep: steps[stage], activeColor: accent)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: stage)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10).frame(maxWidth: 680)
    }

    @ViewBuilder private var dock: some View {
        if access?.plans.isEmpty == false {
            VStack(spacing: 6) {
                if refreshing {
                    ProgressView().accessibilityLabel(orgText("refresh"))
                } else if !size.isAccessibilitySize {
                    Text(stepLabel).font(PPBrandFont.medium(14, relativeTo: .footnote))
                        .foregroundStyle(palette.secondary).accessibilityHidden(true)
                }
                PPOrgPrimary(title: orgText(stage == 3 ? "submitNow" : "continue"), busy: busy && stage == 3) {
                    fieldFocus = nil
                    attempted = true
                    let source = stage
                    operations.run {
                        guard stage == source && !locked else { return }
                        await advance()
                        if problem != nil { reportingError.toggle() }
                    }
                }
                .disabled(selected == nil || (stage == 3 && !accepted))
            }.frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func planDetails(_ plan: PPProviderPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(plan.localizedName()).font(PPBrandFont.bold(20, relativeTo: .headline))
            Text(plan.localizedPriceLine()).font(PPBrandFont.medium(18, relativeTo: .body))
            Text(plan.localizedDescriptionText()).font(PPBrandFont.regular(16, relativeTo: .body))
                .foregroundStyle(palette.secondary)
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func plans(_ access: PPOrgAccess) -> some View {
        if access.plans.isEmpty {
            PPOrgProblem(message: orgText("noPlans"), retry: { operations.run { await load() } })
        } else {
            Label(orgText("activityHint"), systemImage: "person.3.fill").foregroundStyle(palette.secondary)
            ForEach(access.plans, id: \.planID) { plan in
                let chosen = selected?.planID == plan.planID && draft.hash == plan.subscriptionPlanHash
                Button {
                    draft.plan = plan.planID; draft.hash = plan.subscriptionPlanHash
                    accepted = false; problem = nil
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        planDetails(plan).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(chosen ? accent : palette.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(18)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(chosen ? accent : palette.hairline.opacity(0.3), lineWidth: chosen ? 2 : 0.5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PPProHomeControlStyle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    private var websiteOK: Bool {
        if draft.website.isEmpty { return true }
        guard let url = URLComponents(string: draft.website),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
        return !host.contains(where: { $0.isWhitespace }) && url.url != nil
    }

    private var countryOK: Bool {
        draft.country.utf16.count == 2 &&
            draft.country.range(of: "^[A-Za-z]{2}$", options: .regularExpression) != nil
    }

    private func input(_ key: String, _ value: Binding<String>, _ limit: Int, optional: Bool = false,
                       keyboard: UIKeyboardType = .default, ltr: Bool = false, valid: Bool = true) -> some View {
        let count = value.wrappedValue.utf16.count
        let missing = !optional && value.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let invalid = count > limit || (missing && attempted) || (!valid && (count > 0 || attempted))
        let notes = key == "description"
        let color = invalid ? Color(uiColor: .systemRed) : (fieldFocus == key ? accent : palette.hairline)
        return VStack(alignment: .leading, spacing: 6) {
            Text(orgText(key)).font(PPBrandFont.medium(15, relativeTo: .subheadline)).accessibilityHidden(true)
            TextField("", text: value, axis: notes ? .vertical : .horizontal)
                .lineLimit(notes ? 3...12 : 1...1)
                .keyboardType(keyboard)
                .autocorrectionDisabled(ltr || key == "address" || key == "privateCity")
                .textInputAutocapitalization(key == "country" ? .characters : (ltr ? .never : .sentences))
                .environment(\.layoutDirection, ltr ? .leftToRight : (Language.isRTL() ? .rightToLeft : .leftToRight))
                .focused($fieldFocus, equals: key)
                .accessibilityLabel(orgText(key))
                .padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 48)
                .background(palette.canvas, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(color, lineWidth: invalid || fieldFocus == key ? 1.5 : 0.5)
                        .allowsHitTesting(false)
                }
            if notes || invalid || count > limit * 4 / 5 {
                HStack(spacing: 6) {
                    if invalid {
                        Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                        Text(orgText(count > limit ? "studioTooLong" : (missing ? "studioRequired" :
                            (key == "country" ? "country" : "studioURL"))))
                    }
                    Spacer(minLength: 0)
                    Text(orgIdentifier("\(count) / \(limit)")).monospacedDigit().fixedSize()
                }
                .font(PPBrandFont.medium(13, relativeTo: .caption))
                .foregroundStyle(invalid ? color : palette.secondary)
            }
        }
    }

    private var existingLogo: URL? {
        guard let profile = access?.summary.orgMap("organization"), !draft.logo.isEmpty,
              profile.orgString("logoAssetId") == draft.logo,
              let url = URL(string: profile.orgString("logoURL")), url.scheme == "https",
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private func identity(full: Bool) -> some View {
        let place = [draft.city, draft.district, draft.country.uppercased()].filter { !$0.isEmpty }
        let stacked = size.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 12) {
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
                AnyLayout(HStackLayout(alignment: .center, spacing: 14))
            layout {
                Group {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                    } else if let existingLogo {
                        AsyncImage(url: existingLogo) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            Image(systemName: "person.3.fill").font(.title).foregroundStyle(accent)
                        }
                    } else {
                        Image(systemName: "person.3.fill").font(.title).foregroundStyle(accent)
                    }
                }
                .frame(width: 72, height: 72)
                .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: draft.name.isEmpty ? orgText("name") : draft.name)
                        .font(PPBrandFont.bold(22, relativeTo: .title2))
                        .lineLimit(full ? nil : 2)
                    if types.contains(draft.type) { Text(orgText(draft.type)) }
                    if !place.isEmpty { Text(verbatim: place.joined(separator: " · ")).foregroundStyle(palette.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if !draft.logo.isEmpty && preview == nil && existingLogo == nil {
                Label(orgText("studioLogoSaved"), systemImage: "checkmark.circle")
                    .font(PPBrandFont.medium(14, relativeTo: .footnote)).foregroundStyle(palette.secondary)
            }
            if full {
                Text(verbatim: draft.description).fixedSize(horizontal: false, vertical: true)
                if !draft.website.isEmpty {
                    Text(verbatim: orgIdentifier(draft.website)).environment(\.layoutDirection, .leftToRight)
                        .font(PPBrandFont.medium(15, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
                }
            }
        }
    }

    @ViewBuilder private var profile: some View {
        panel {
            identity(full: false)
            PhotosPicker(selection: $picker, matching: .images) {
                Label(orgText("logo"), systemImage: "photo").frame(minHeight: 44)
                    .foregroundStyle(accent)
            }
            if busy && target == "logo" { ProgressView(orgText("uploading")) }
            Text(orgText("publicHint")).foregroundStyle(palette.secondary)
        }
        panel {
            input("name", $draft.name, 140)
            Text(orgText("type")).font(PPBrandFont.medium(15, relativeTo: .subheadline))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: size.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 132), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                ForEach(types, id: \.self) { type in
                    let chosen = draft.type == type
                    Button { draft.type = type } label: {
                        HStack(spacing: 6) {
                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                            Text(orgText(type)).font(PPBrandFont.medium(15, relativeTo: .body))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .foregroundStyle(chosen ? accent : palette.text)
                        .background(chosen ? accent.opacity(0.10) : palette.canvas, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                    }.buttonStyle(PPProHomeControlStyle()).accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            input("description", $draft.description, 2400)
            input("website", $draft.website, 1000, optional: true, keyboard: .URL, ltr: true, valid: websiteOK)
        }
        panel {
            Text(orgText("publicArea")).font(PPBrandFont.bold(19, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
            input("country", $draft.country, 2, keyboard: .asciiCapable, ltr: true, valid: countryOK)
            input("city", $draft.city, 100)
            input("district", $draft.district, 100, optional: true)
        }
    }

    private func documentRow(_ kind: String, editable: Bool) -> some View {
        let attached = draft.evidence[kind] != nil
        return VStack(alignment: .leading, spacing: 5) {
            Label(documentTitle(kind), systemImage: attached ? "checkmark.circle.fill" : "doc")
                .font(PPBrandFont.bold(17, relativeTo: .headline))
                .foregroundStyle(attached ? accent : palette.text)
            if let uploaded = draft.uploadedAt[kind], attached {
                let expiry = uploaded.addingTimeInterval(86400)
                Text(String(format: orgText("studioExpiry"), expiry.formatted(date: .abbreviated, time: .shortened)))
                    .font(PPBrandFont.regular(15, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
            } else {
                Text(orgText("studioRequired")).foregroundStyle(palette.secondary)
            }
            if editable {
                if busy && target == kind {
                    ProgressView(orgText("uploading"))
                } else {
                    Menu {
                        Button(orgText("chooseFile")) { target = kind; importing = true }
                        if VNDocumentCameraViewController.isSupported {
                            Button(orgText("scan")) {
                                target = kind
                                operations.run {
                                    guard await AVCaptureDevice.requestAccess(for: .video) else {
                                        problem = orgText("camera"); return
                                    }
                                    if !Task.isCancelled && session.current && !locked && target == kind && stage == 2 {
                                        scanning = true
                                    }
                                }
                            }
                        }
                    } label: {
                        Label(orgText(attached ? "replace" : "attach"), systemImage: "paperclip")
                            .foregroundStyle(accent).frame(minHeight: 44)
                    }
                    .accessibilityHint(documentTitle(kind))
                }
                if uploadFailure == kind { Text(orgText("retryFile")).foregroundStyle(palette.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var privateDetails: some View {
        panel {
            Label(orgText("privacy"), systemImage: "lock.shield.fill").foregroundStyle(accent)
            input("address", $line1, 200)
            input("privateCity", $privateCity, 100)
            Divider()
            Text(orgText("studioContact")).font(PPBrandFont.medium(16, relativeTo: .body))
            input("email", $email, 160, optional: true, keyboard: .emailAddress, ltr: true)
            input("phone", $phone, 80, optional: true, keyboard: .phonePad, ltr: true)
        }.privacySensitive()
        panel {
            Text(orgText("evidence")).font(PPBrandFont.bold(19, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
            Text(orgText("fileHint")).foregroundStyle(palette.secondary)
            Text(orgText("evidenceExpiry")).foregroundStyle(palette.secondary)
            ForEach(required, id: \.self) { kind in
                Divider()
                documentRow(kind, editable: true)
            }
        }.privacySensitive()
    }

    private func documentTitle(_ kind: String) -> String {
        switch kind {
        case "registration", "commercial_registration", "registration_certificate": return orgText("registration")
        case "license", "organization_license", "rescue_license": return orgText("license")
        case "identity", "owner_id": return orgText("identity")
        default: return orgIdentifier(kind.replacingOccurrences(of: "_", with: " "))
        }
    }

    private func reviewHeading(_ key: String, index: Int) -> some View {
        HStack(alignment: .center) {
            Text(orgText(key)).font(PPBrandFont.bold(18, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            Button { returnTo(index) } label: {
                Image(systemName: "pencil").foregroundStyle(accent).frame(width: 44, height: 44)
            }.accessibilityLabel(String(format: orgText("studioEdit"), orgText(stages[index])))
        }
    }

    @ViewBuilder private var review: some View {
        panel {
            reviewHeading("preview", index: 1)
            identity(full: true)
        }
        panel {
            reviewHeading("evidence", index: 2)
            Label(orgText("privateReady"), systemImage: "lock.shield.fill").foregroundStyle(accent)
            DisclosureGroup(orgText("checkFiles")) {
                ForEach(required, id: \.self) { kind in
                    Divider()
                    documentRow(kind, editable: false).padding(.vertical, 6)
                }
            }
        }.privacySensitive()
        if let selected {
            panel {
                reviewHeading("studioPlan", index: 0)
                planDetails(selected)
                Divider()
                Toggle(orgText("terms"), isOn: $accepted).tint(PPOrgStudio.purple)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func load() async {
        guard !locked else { return }
        guard session.current else { abandonSession(); return }
        busy = true; problem = nil; ready = false
        stage = 0; accepted = false; preview = nil; target = ""; uploadFailure = nil
        defer { busy = false }
        do {
            let value = try await PPOrgAccess.load(session)
            guard value.enabled, !value.documents.isEmpty else { throw PPOrgError.unavailable }
            let summary = value.summary
            guard summary.isEmpty || ["submit","correct"].contains(summary.orgString("nextAction")) else {
                throw PPOrgError.conflict
            }
            access = value
            if value.plans.isEmpty {
                draft = PPOrganizationDraft()
                ready = true
                return
            }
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
                if !websiteOK {
                    draft.website = ""
                    problem = orgText("studioURL")
                    _ = save()
                }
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
        // A pasted credential-bearing URL must never become part of the public draft.
        var safe = draft
        if !websiteOK { safe.website = "" }
        do { try safe.save(session.uid); return true }
        catch { problem = orgText("draftError"); return false }
    }

    private func advance() async {
        guard ready, session.current, !locked, selected != nil else { return }
        problem = nil
        if stage == 1 {
            guard types.contains(draft.type), !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  draft.name.utf16.count <= 140, !draft.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  draft.description.utf16.count <= 2400, countryOK,
                  !draft.city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, draft.city.utf16.count <= 100,
                  draft.district.utf16.count <= 100, draft.website.utf16.count <= 1000,
                  websiteOK else {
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
            guard save() else { return }
            stage += 1
            return
        }
        guard accepted, !required.isEmpty else { return }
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
        guard ready, stage == 1, !locked, session.current else { return }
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
            try session.check()
            guard let asset = assets.first else { throw PPOrgError.invalidFile }
            draft.logo = asset; preview = image
            _ = save()
        } catch { problem = orgRecovery(error) }
    }

    private func uploadFile(_ url: URL) async {
        guard ready, stage == 2, !locked, session.current, required.contains(target) else { return }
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
        guard ready, stage == 2, session.current, !locked, required.contains(target) else { return }
        let kind = target
        busy = true; problem = nil; uploadFailure = nil
        defer { busy = false }
        do {
            guard !data.isEmpty, data.count <= 2 * 1024 * 1024 else { throw PPOrgError.invalidFile }
            try session.check()
            // Never restart a staged file's clock when retrying a lost response.
            let now = Date()
            let prior = draft.uploadedAt[kind] ?? .distantPast
            let replay = draft.uploadIntents[kind] != nil && prior <= now && prior > now.addingTimeInterval(-86400)
            let intent = (replay ? draft.uploadIntents[kind] : nil) ?? UUID().uuidString
            draft.uploadIntents[kind] = intent
            draft.evidence[kind] = nil
            draft.uploadedAt[kind] = replay ? prior : now
            guard save() else { return }
            let result = try await PPAdoptProStore.shared.organizationRequest("submitProviderApplication", [
                "organizationAction": "upload_document", "organizationId": draft.id, "expectedVersion": draft.version,
                "documentType": kind, "contentType": content, "contentBase64": data.base64EncodedString()
            ], session: session, mutation: true, intent: intent)
            let documentID = result.orgString("documentId")
            guard !documentID.isEmpty, result.orgString("type") == kind else { throw PPOrgError.invalidFile }
            draft.evidence[kind] = documentID
            draft.uploadIntents[kind] = nil
            draft.removeExpiredEvidence()
            _ = save()
        } catch { uploadFailure = kind; problem = orgRecovery(error) }
    }
}
