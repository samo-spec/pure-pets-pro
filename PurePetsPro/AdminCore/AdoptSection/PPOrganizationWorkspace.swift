import SwiftUI
import UIKit

func orgText(_ suffix: String) -> String {
    Language.get("OrgAdopt_" + suffix, alter: nil)
}

func orgIdentifier(_ text: String) -> String { "\u{2068}" + text + "\u{2069}" }

extension Dictionary where Key == String, Value == Any {
    func orgString(_ key: String) -> String {
        (self[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    func orgMap(_ key: String) -> [String: Any] { self[key] as? [String: Any] ?? [:] }
    func orgRows(_ key: String) -> [[String: Any]] { self[key] as? [[String: Any]] ?? [] }
}

enum PPOrgError: Error { case unavailable, conflict, invalidFile, invalid, uncertain, photo, review }

func orgTransient(_ error: Error) -> Bool {
    let failure = error as NSError
    return failure.domain == NSURLErrorDomain || [4, 8, 13, 14].contains(failure.code)
}

func orgRecovery(_ error: Error) -> String {
    if let issue = error as? PPOrgError {
        switch issue {
        case .unavailable: return orgText("unavailable")
        case .conflict: return orgText("conflict")
        case .invalid: return orgText("invalid")
        case .invalidFile: return orgText("invalidFile")
        case .photo: return orgText("photoError")
        case .review: return orgText("photoReview")
        case .uncertain: return orgText("uncertain")
        }
    }
    switch (error as NSError).code {
    case 5, 7, 16: return orgText("unavailable")
    case 6, 9, 10: return orgText("conflict")
    case 3: return orgText("invalid")
    case 8: return orgText("quota")
    default: return orgText("uncertain")
    }
}

// Own button-triggered work until the presenting screen leaves.
// Session and server version checks continue to guard late callable replies.
@MainActor
final class PPOrgOperations: ObservableObject {
    private var tasks: [UUID: Task<Void, Never>] = [:]

    func run(_ operation: @escaping @MainActor () async -> Void) {
        let token = UUID()
        tasks[token] = Task { [weak self] in
            defer { self?.tasks.removeValue(forKey: token) }
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    func cancel() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }
}

@MainActor
struct PPOrgSession {
    let uid = PPProSessionCoordinator.shared().activeUID ?? ""
    let generation = PPProSessionCoordinator.shared().sessionGeneration
    let epoch = PPAdoptProStore.shared.organizationEpoch

    var current: Bool {
        !uid.isEmpty && !PPProSessionCoordinator.shared().isSuspendedOrLocked &&
        !PPProSessionCoordinator.shared().isTransitionInProgress && PPProSessionCoordinator.shared().activeUID == uid &&
        PPProSessionCoordinator.shared().sessionGeneration == generation &&
        PPAdoptProStore.shared.organizationEpoch == epoch
    }

    func check() throws {
        try Task.checkCancellation()
        guard current else { throw CancellationError() }
    }
}

struct PPOrgMembership: Identifiable, Equatable {
    let id: String
    let name: String
    let role: String
    let permissions: Set<String>
    let version: Int
    let operational: Bool
    let recoveryOnly: Bool
    var canReview: Bool { recoveryOnly || (operational && permissions.contains("application.review")) }
    let logo: URL?

    init?(_ record: [String: Any]) {
        id = record.orgString("organizationId")
        name = record.orgString("name")
        role = record.orgString("role")
        permissions = Set(record["permissions"] as? [String] ?? [])
        operational = record["operational"] as? Bool == true
        recoveryOnly = !operational && record["recoveryOnly"] as? Bool == true
        version = record["version"] as? Int ?? 0
        let url = URL(string: record.orgString("logoURL"))
        logo = url?.scheme == "https" ? url : nil
        guard !id.isEmpty, !name.isEmpty, ["owner","manager","reviewer","coordinator"].contains(role) else { return nil }
    }

    var sections: [String] {
        var result = [String]()
        if canReview { result.append("applications") }
        if operational && permissions.contains("listing.manage") { result.append("listings") }
        if operational && permissions.contains("organization.manage") { result.append("members") }
        return result
    }
}

@MainActor
struct PPOrgAccess {
    let enabled: Bool
    let memberships: [PPOrgMembership]
    let summary: [String: Any]
    let documents: [String]
    let plans: [PPProviderPlan]

    init(_ response: [String: Any]) {
        enabled = response["enabled"] as? Bool == true
        summary = response.orgMap("onboarding")
        memberships = response.orgRows("memberships").compactMap(PPOrgMembership.init).filter { !$0.sections.isEmpty }
        documents = response["requiredDocumentTypes"] as? [String] ?? []
        plans = response.orgRows("plans").compactMap { PPProviderPlan.organizationPlan($0) }
    }

    static func load(_ session: PPOrgSession) async throws -> PPOrgAccess {
        try session.check()
        let access: PPOrgAccess = try await withCheckedThrowingContinuation { continuation in
            PPProviderApplicationManager.organizationAccess { result, error in
                if let error { continuation.resume(throwing: error); return }
                guard let result = result as? [String: Any], result["ok"] as? Bool == true else {
                    continuation.resume(throwing: PPOrgError.unavailable)
                    return
                }
                continuation.resume(returning: PPOrgAccess(result))
            }
        }
        try session.check()
        return access
    }
}

struct PPOrgPrimary: View {
    let title: String
    var busy = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack {
                if busy { ProgressView().tint(.white) }
                Text(title).font(PPBrandFont.bold(17, relativeTo: .headline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(.white)
            .background(PPProPalette.resolve(scheme).accentStrong, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(PPProHomeControlStyle())
        .disabled(busy)
        .opacity(enabled ? 1 : 0.55)
    }
}

struct PPOrgProblem: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.circle")
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: message) }
            if let retry { Button(orgText("retry"), action: retry).frame(minHeight: 44) }
        }
    }
}

private struct PPOrgQueueRow: Identifiable {
    let id: String
    let item: [String: Any]
}

private enum PPOrgDestination: Identifiable {
    case edit(PPAdoptListingModel?), application(String), member([String: Any]), personal
    var id: String {
        switch self {
        case .edit(let model): return "listing/" + (model?.id ?? "new")
        case .application(let id): return "application/" + id
        case .member(let item): return "member/" + item.orgString("uid")
        case .personal: return "personal"
        }
    }
}

/// The original personal center remains independent of the selected team workspace.
@MainActor
struct PPOrganizationWorkspace: View {
    @StateObject private var operations = PPOrgOperations()
    let close: () -> Void
    @ObservedObject private var store = PPAdoptProStore.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var memberships = [PPOrgMembership]()
    @State private var member: PPOrgMembership?
    @State private var section = ""
    @State private var rows = [PPOrgQueueRow]()
    @State private var cursor: String?
    @State private var loading = false
    @State private var error: String?
    @State private var scope = PPOrgSession()
    @State private var revision = UUID()
    @State private var destination: PPOrgDestination?
    @State private var archive: PPAdoptListingModel?
    @State private var archiveReason = ""
    @State private var pendingScopeID: String?
    @State private var checkedAt: Date?
    @State private var queueStale = false
    private var palette: PPProPalette { .resolve(scheme) }

    var body: some View {
        NavigationStack {
            List {
                if let member {
                    Section {
                        identity(member)
                        if !member.operational { Label(orgText(member.recoveryOnly ? "recovery" : "limited"), systemImage: "lock") }
                        if member.sections.count > 1 {
                            Menu {
                                ForEach(member.sections, id: \.self) { tab in
                                    Button(orgText(tab)) { operations.run { await reload(id: member.id, tab: tab) } }
                                }
                            } label: {
                                Label(orgText(section), systemImage: "chevron.up.chevron.down").frame(minHeight: 44)
                            }
                        }
                    }
                } else if !memberships.isEmpty {
                    Section(orgText("chooseOrganization")) {
                        ForEach(memberships) { choice in
                            Button { operations.run { await reload(id: choice.id) } } label: { identity(choice) }
                        }
                    }
                }
                if let error {
                    PPOrgProblem(message: error, retry: { operations.run { await reload(id: pendingScopeID ?? member?.id) } })
                }
                if let member {
                    Section {
                        if section == "listings" {
                            Button { destination = .edit(nil) } label: {
                                Label(orgText("newPet"), systemImage: "plus").frame(minHeight: 44)
                            }
                        }
                        if section == "members" {
                            Button { destination = .member([:]) } label: {
                                Label(orgText("addMember"), systemImage: "person.badge.plus").frame(minHeight: 44)
                            }
                        }
                        ForEach(rows) { row in queueRow(row, member: member) }
                        if rows.isEmpty && !loading && error == nil {
                            Text(orgText("empty_" + section)).foregroundStyle(palette.secondary)
                        }
                        if let cursor, !loading {
                            Button(orgText("more")) { operations.run { await reload(id: member.id, after: cursor) } }
                                .frame(minHeight: 44)
                        }
                    } header: {
                        Text(orgText(section))
                    } footer: {
                        if section == "applications", let checkedAt {
                            if queueStale {
                                Text(orgText("queueStale"))
                            } else {
                                Text(orgText("checked") + " " + checkedAt.formatted(date: .omitted, time: .shortened))
                            }
                        }
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
            }
            .font(PPBrandFont.medium(17, relativeTo: .body))
            .privacySensitive()
            .scrollContentBackground(.hidden)
            .background(palette.canvas)
            .disabled(loading)
            .navigationTitle(orgText("activity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(orgText("back"), action: close) }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(memberships) { choice in
                            Button(choice.name) { operations.run { await reload(id: choice.id) } }
                        }
                        if PPProviderApplicationManager.canOpenPersonalAdoption() {
                            Button(orgText("personal")) { destination = .personal }
                        }
                    } label: { Label(orgText("switch"), systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(loading)
                }
            }
            .refreshable { await reload(id: member?.id) }
            .alert(orgText("archive"), isPresented: Binding(get: { archive != nil }, set: { if !$0 { archive = nil } }),
                   presenting: archive) { listing in
                TextField(orgText("reason"), text: $archiveReason)
                Button(orgText("archive"), role: .destructive) {
                    let reason = archiveReason
                    operations.run { await transition(listing, action: "archive", reason: reason) }
                }.disabled(archiveReason.trimmingCharacters(in: .whitespacesAndNewlines).count < 5)
                Button(orgText("cancel"), role: .cancel) {}
            }
            .sheet(item: $destination, onDismiss: {
                operations.run {
                    if section == "applications", member != nil { await revalidate() }
                    else { await reload(id: member?.id) }
                }
            }) { route in
                if case .personal = route {
                    PPAdoptProControlCenterView()
                } else if let member, scope.current {
                    switch route {
                    case .edit(let listing):
                        PPAdoptProEditSheet(mode: listing.map(PPAdoptEditMode.edit) ?? .create, organization: member)
                    case .application(let id):
                        PPOrganizationCaseView(applicationID: id, organizationID: member.id)
                    case .member(let record):
                        PPOrgMemberForm(member: member, record: record)
                    case .personal: EmptyView()
                    }
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(palette.accentText)
        .onDisappear { operations.cancel() }
        .task {
            await reload(id: nil)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)) } catch { break }
                if phase == .active && destination == nil && !loading { await revalidate() }
            }
        }
        .onChange(of: store.organizationEpoch) { _, _ in
            if !scope.current { destination = nil; rows = []; member = nil; memberships = [] }
        }
        .onChange(of: phase) { _, value in
            if value == .active && destination == nil { operations.run { await reload(id: member?.id) } }
            if value == .background { clearBackgroundData() }
        }
    }

    private func clearBackgroundData() {
        revision = UUID()
        loading = false
        rows = []
        cursor = nil
        archive = nil
    }

    private func revalidate() async {
        guard !loading, destination == nil, phase == .active else { return }
        let snapshot = scope
        let token = UUID()
        revision = token
        do {
            let access = try await PPOrgAccess.load(snapshot)
            guard token == revision, destination == nil else { return }
            if let member, !access.memberships.contains(member) {
                archive = nil
                archiveReason = ""
                rows = []
                cursor = nil
                checkedAt = nil
                self.member = nil
                memberships = access.memberships
                await reload(id: member.id)
            } else {
                memberships = access.memberships
                guard let selection = member, section == "applications", selection.canReview else { return }
                let page = try await store.organizationRequest("communityBrowse", [
                    "action": "organization_workspace", "organizationId": selection.id,
                    "section": "applications", "limit": 30
                ], session: snapshot)
                guard token == revision, destination == nil, phase == .active,
                      selection == member, !loading else { return }
                let first = pageRows(page, selection: selection, chosen: "applications")
                let ids = Set(first.map(\.id))
                // Retain the paged tail only when the two windows overlap.
                // The original cursor still points after the last loaded row.
                let more = page["hasMore"] as? Bool == true
                if more && rows.contains(where: { ids.contains($0.id) }) {
                    rows = first + rows.filter { !ids.contains($0.id) }
                } else {
                    rows = first
                    let next = page.orgString("nextCursor")
                    cursor = more && !next.isEmpty ? next : nil
                }
                checkedAt = Date()
                queueStale = false
                error = nil
            }
        } catch {
            guard token == revision, destination == nil else { return }
            if snapshot.current, section == "applications", checkedAt != nil, orgTransient(error) {
                queueStale = true
                return
            }
            rows = []; cursor = nil; memberships = []; member = nil; archive = nil
            self.error = orgRecovery(error)
        }
    }

    private func identity(_ choice: PPOrgMembership) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: choice.logo) { image in image.resizable().scaledToFill() }
                placeholder: { Image(systemName: "person.3.fill").foregroundStyle(palette.secondary) }
                .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(choice.name).font(PPBrandFont.bold(22, relativeTo: .title3))
                Text(orgText(choice.role)).foregroundStyle(palette.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func queueRow(_ row: PPOrgQueueRow, member: PPOrgMembership) -> some View {
        if section == "members" {
            let role = row.item.orgString("role")
            Button { destination = .member(row.item) } label: {
                VStack(alignment: .leading) {
                    Text(orgIdentifier(row.item.orgString("uid"))).foregroundStyle(palette.text)
                    Text(orgText(role)).foregroundStyle(palette.secondary)
                }.frame(minHeight: 44)
            }
            .disabled(role == "owner" || (role == "manager" && member.role != "owner") || row.id == scope.uid)
        } else if section == "applications", let application = PPAdoptApplicationModel(dict: row.item, documentID: row.id) {
            Button { destination = .application(row.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    let title = row.item.orgString("listingTitle")
                    Text(title.isEmpty ? application.applicantName : title)
                        .font(PPBrandFont.bold(18, relativeTo: .headline)).foregroundStyle(palette.text)
                    let name = row.item.orgMap("applicant").orgString("displayName")
                    let sharedReference = row.item.orgString("caseReference")
                    let code = orgIdentifier(sharedReference.isEmpty ? orgCaseReference(row.id) : sharedReference)
                    Text(name.isEmpty ? orgText("reference") + " " + code : name + " · " + code)
                        .font(PPBrandFont.regular(15, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
                    Text(queueStep(row.item, application: application))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
            }
        } else if section == "listings", let listing = PPAdoptListingModel(dict: row.item, documentID: row.id) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(listing.title).font(PPBrandFont.bold(18, relativeTo: .headline))
                    Label(listing.status.localizedTitle, systemImage: listing.status.symbol)
                        .foregroundStyle(palette.secondary)
                }
                Spacer()
                if ![.archived, .adopted, .matchInProgress].contains(listing.status) {
                    Menu {
                        if [.draft, .pendingReview, .needsChanges, .rejected, .published, .paused, .applicationsClosed].contains(listing.status) {
                            Button(orgText("edit")) { destination = .edit(listing) }
                        }
                        if listing.status == .published {
                            listingAction("pause", listing)
                            listingAction("close_applications", listing)
                        } else if listing.status == .paused { listingAction("resume", listing) }
                        else if listing.status == .applicationsClosed { listingAction("reopen_applications", listing) }
                        if listing.status != .draft {
                            Button(orgText("archive"), role: .destructive) { archiveReason = ""; archive = listing }
                        }
                    } label: {
                        Label(orgText("actions"), systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    }
                }
            }
        }
    }

    private func queueStep(_ item: [String: Any], application: PPAdoptApplicationModel) -> String {
        let handover = item.orgMap("handover")
        if handover["held"] as? Bool == true || !handover.orgString("state").isEmpty {
            return orgCaseStatus(handover, fallback: application.statusDisplay)
        }
        switch application.status {
        case "submitted": return orgText("reviewNew")
        case "under_review": return orgText(item["hasReply"] as? Bool == true ? "reviewReply" : "reviewNext")
        case "questions": return orgText("awaitingReply")
        case "approved": return orgText("arrangePickup")
        default: return application.statusDisplay
        }
    }

    private func pageRows(_ page: [String: Any], selection: PPOrgMembership, chosen: String) -> [PPOrgQueueRow] {
        var seen = Set<String>()
        return page.orgRows("items").compactMap { item in
            guard item.orgString("organizationId") == selection.id, item["organizationProtocol"] as? Int == 1 else { return nil }
            if chosen == "applications" && item.orgString("status") == "draft" { return nil }
            if chosen == "members" && item.orgString("status") != "active" { return nil }
            if chosen == "listings", PPAdoptListingStatus(rawValue: item.orgString("status")) == nil { return nil }
            let rowID = item.orgString(chosen == "members" ? "uid" : "id")
            guard !rowID.isEmpty, seen.insert(rowID).inserted else { return nil }
            return PPOrgQueueRow(id: rowID, item: item)
        }
    }

    private func listingAction(_ action: String, _ listing: PPAdoptListingModel) -> some View {
        Button(orgText(action)) { operations.run { await transition(listing, action: action) } }
    }

    private func transition(_ listing: PPAdoptListingModel, action: String, reason: String = "") async {
        guard !loading, let member, member.id == listing.organizationID, listing.organizationProtocol == 1,
              member.sections.contains("listings") else { return }
        loading = true
        let snapshot = scope
        var problem: String?
        do {
            _ = try await store.organizationRequest("transitionAdoptionListing", [
                "organizationId": member.id, "listingId": listing.id, "action": action,
                "expectedVersion": listing.version, "reason": reason
            ], session: snapshot, mutation: true)
        } catch { problem = orgRecovery(error) }
        guard snapshot.current else { return }
        loading = false
        await reload(id: member.id)
        if let problem { error = problem }
    }

    private func reload(id: String?, tab: String? = nil, after: String? = nil) async {
        let previous = member
        if let id, id != previous?.id {
            store.invalidateOrganizationScope()
            scope = PPOrgSession()
            member = nil
            rows = []
            destination = nil
            cursor = nil
        }
        pendingScopeID = id
        let token = UUID()
        revision = token
        let snapshot = scope
        loading = true
        error = nil
        defer { if token == revision { loading = false } }
        do {
            let result = try await PPOrgAccess.load(snapshot)
            guard token == revision else { return }
            memberships = result.memberships
            let selection = id.flatMap { key in memberships.first { $0.id == key } } ??
                (id == nil && memberships.count == 1 ? memberships.first : nil)
            guard let selection else {
                rows = []; member = nil; cursor = nil
                if id != nil || memberships.isEmpty { error = orgText("unavailable") }
                return
            }
            let desired = tab ?? (previous?.id == selection.id ? section : "")
            guard let chosen = selection.sections.contains(desired) ? desired : selection.sections.first else {
                throw PPOrgError.unavailable
            }
            let append = after != nil && chosen == section && selection == previous
            if !append { rows = []; cursor = nil; checkedAt = nil; queueStale = false }
            section = chosen
            member = selection
            var request: [String: Any] = ["action": "organization_workspace", "organizationId": selection.id,
                                          "section": chosen, "limit": 30]
            if append { request["cursor"] = after }
            let page = try await store.organizationRequest("communityBrowse", request, session: snapshot)
            guard token == revision else { return }
            let seen = Set(rows.map(\.id))
            rows.append(contentsOf: pageRows(page, selection: selection, chosen: chosen).filter { !seen.contains($0.id) })
            if chosen == "applications" && !append { checkedAt = Date() }
            let next = page.orgString("nextCursor")
            cursor = !next.isEmpty && next != after && page["hasMore"] as? Bool == true ? next : nil
        } catch {
            guard token == revision else { return }
            rows = []; cursor = nil; memberships = []; member = nil
            self.error = orgRecovery(error)
        }
    }
}

@MainActor
private struct PPOrgMemberForm: View {
    @StateObject private var operations = PPOrgOperations()
    let member: PPOrgMembership
    let record: [String: Any]
    @Environment(\.dismiss) private var dismiss
    @State private var session = PPOrgSession()
    @State private var target = ""
    @State private var role = "reviewer"
    @State private var confirming = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(orgText("account"), text: $target)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(!record.isEmpty)
                        .environment(\.layoutDirection, .leftToRight)
                    Picker(orgText("role"), selection: $role) {
                        ForEach(member.role == "owner" ? ["reviewer","coordinator","manager"] : ["reviewer","coordinator"], id: \.self) {
                            Text(orgText($0)).tag($0)
                        }
                    }
                    Text(orgText("role_" + role)).foregroundStyle(.secondary)
                }
                if let error { PPOrgProblem(message: error) }
                PPOrgPrimary(title: orgText("save"), busy: busy) { change("upsert") }
                    .disabled(target.isEmpty || target == session.uid)
                if !record.isEmpty {
                    Button(orgText("remove"), role: .destructive) { confirming = true }
                }
            }
            .privacySensitive()
            .disabled(busy)
            .navigationTitle(member.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(orgText("cancel")) { dismiss() } } }
            .confirmationDialog(orgText("remove"), isPresented: $confirming) {
                Button(orgText("remove"), role: .destructive) { change("remove") }
            }
        }
        .onDisappear { operations.cancel() }
        .onAppear { target = record.orgString("uid"); if !record.isEmpty { role = record.orgString("role") } }
    }

    private func change(_ action: String) {
        guard !busy, member.permissions.contains("organization.manage") else { return }
        busy = true
        operations.run {
            defer { busy = false }
            do {
                _ = try await PPAdoptProStore.shared.organizationRequest("communityOrganizationMemberCommand", [
                    "organizationId": member.id, "action": action, "targetUid": target.trimmingCharacters(in: .whitespacesAndNewlines),
                    "role": role, "expectedVersion": member.version
                ], session: session, mutation: true)
                dismiss()
            } catch { self.error = orgRecovery(error) }
        }
    }
}
