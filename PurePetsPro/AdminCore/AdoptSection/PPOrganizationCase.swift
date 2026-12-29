import SwiftUI
import CryptoKit

func orgCaseReference(_ id: String) -> String {
    SHA256.hash(data: Data(id.utf8)).prefix(4).map { String(format: "%02X", $0) }.joined()
}

func orgCaseStatus(_ handover: [String: Any], fallback: String) -> String {
    if handover["held"] as? Bool == true { return orgText("held") }
    switch handover.orgString("state") {
    case "proposed", "reschedule_requested", "accepted", "handover", "released", "completed", "cancelled":
        return orgText("pickup_" + handover.orgString("state"))
    default: return fallback
    }
}

private struct PPOrgReview {
    let application: PPAdoptApplicationModel
    let organization: String
    let pet: String
    let listingVersion: Int
    let actions: [String]
    let handover: [String: Any]
    let events: [[String: Any]]
    let chatAvailable: Bool
    let mayReadChat: Bool
    let applicant: String
    let question: [String: Any]
    let meeting: [String: Any]
    let homeCheck: [String: Any]
    let reference: String
    let lastReply: [String: Any]

    init(_ response: [String: Any], id: String, organizationID: String, member: PPOrgMembership, uid: String) throws {
        let item = response.orgMap("item")
        let listing = response.orgMap("listing")
        guard response.orgString("accessRole") == "organization_operator",
              member.id == organizationID, member.canReview,
              item.orgString("id") == id, item.orgString("organizationId") == organizationID,
              item["organizationProtocol"] as? Int == 1, item.orgString("status") != "draft",
              item.orgString("applicantUid") != uid, let version = item["version"] as? Int, version > 0,
              listing.isEmpty || (listing.orgString("id") == item.orgString("listingId") &&
                                  listing.orgString("organizationId") == organizationID),
              let parsed = PPAdoptApplicationModel(dict: item, documentID: id) else { throw PPOrgError.unavailable }
        application = parsed
        organization = member.name
        let names = [item.orgMap("pet").orgString("name"), listing.orgMap("pet").orgString("name"), listing.orgString("title"), item.orgString("listingTitle")]
        pet = names.first { !$0.isEmpty } ?? orgText("application")
        reference = orgCaseReference(id)
        listingVersion = item["listingVersion"] as? Int ?? listing["version"] as? Int ?? 0
        let pickup = item.orgMap("handover")
        handover = pickup
        events = response.orgRows("events")
        lastReply = item.orgMap("latestQuestionResponse")
        question = item.orgMap("activeQuestionRequest")
        applicant = item.orgMap("applicant").orgString("displayName")
        meeting = item.orgMap("meetingDetails")
        homeCheck = item.orgMap("homeCheckDetails")
        chatAvailable = member.operational && item["chatAvailable"] as? Bool == true
        mayReadChat = chatAvailable || (member.operational && item["chatHistoryAvailable"] as? Bool == true)
        let allowed = Set(item["permittedActions"] as? [String] ?? [])
        let state = pickup.orgString("state")
        let releaseAllowed = member.permissions.contains("listing.manage") && ["owner","manager"].contains(member.role)
        let ordering = ["start_review","approve","start_handover","record_release","propose_pickup",
                        "request_questions","schedule_meet_and_greet","request_home_check",
                        "reject","cancel_handover","report_handover_issue"]
        let canChange = listingVersion > 0 && pickup["held"] as? Bool != true
        actions = ordering.filter { action in
            guard canChange, allowed.contains(action) else { return false }
            if action == "report_handover_issue" { return state != "completed" }
            guard member.operational, !["released","completed","cancelled"].contains(state) else { return false }
            if action == "start_handover" { return state == "accepted" }
            if action == "record_release" { return releaseAllowed && state == "handover" }
            if action == "reject" { return parsed.status != "handover" }
            if action == "cancel_handover" { return parsed.status == "handover" }
            return true
        }
    }

    var headline: String {
        orgCaseStatus(handover, fallback: application.statusDisplay)
    }
}

private func orgDate(_ value: String) -> String {
    guard !value.isEmpty else { return "" }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return "" }
    let local = DateFormatter()
    local.locale = Locale(identifier: Language.isRTL() ? "ar" : "en")
    local.dateStyle = .medium
    local.timeStyle = .short
    return local.string(from: date) + " · " + orgIdentifier(TimeZone.current.identifier)
}

@MainActor
struct PPOrganizationCaseView: View {
    @StateObject private var operations = PPOrgOperations()
    let applicationID: String
    let organizationID: String
    var openChat = false
    var close: (() -> Void)? = nil
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PPAdoptProStore.shared
    @State private var session = PPOrgSession()
    @State private var review: PPOrgReview?
    @State private var busy = false
    @State private var problem: String?
    @State private var showingChat = false
    @State private var consumedChatIntent = false
    @State private var selectedAction = ""
    @State private var note = ""
    @State private var place = ""
    @State private var when = Date().addingTimeInterval(86400)
    @State private var released = false
    @State private var revision = UUID()
    @State private var confirmedUpdate = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            Form {
                if let review {
                    Section {
                        Text(review.pet).font(PPBrandFont.bold(26, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                        Text(review.organization).foregroundStyle(.secondary)
                        Text(orgText("reference") + " " + orgIdentifier(review.reference)).font(PPBrandFont.regular(15, relativeTo: .subheadline))
                        Text(review.headline).font(PPBrandFont.bold(18, relativeTo: .headline))
                        if !review.applicant.isEmpty { Text(review.applicant) }
                        if confirmedUpdate { Label(orgText("saved"), systemImage: "checkmark.circle") }
                    }
                    if !review.handover.isEmpty { appointment(review.handover) }
                    if !review.actions.isEmpty || review.mayReadChat { controls(review) }
                    if let problem { PPOrgProblem(message: problem, retry: { operations.run { await reload() } }) }
                    answers(review)
                    if !review.events.isEmpty {
                        Section {
                            DisclosureGroup(orgText("timeline")) {
                                ForEach(review.events, id: \.selfDescription) { event in
                                    eventSummary(event)
                                }
                            }
                        }
                    }
                } else if let problem {
                    PPOrgProblem(message: problem, retry: { operations.run { await reload() } })
                }
                if busy { ProgressView().frame(maxWidth: .infinity) }
            }
            .font(PPBrandFont.regular(17, relativeTo: .body))
            .disabled(busy)
            .privacySensitive()
            .navigationTitle(orgText("application")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(orgText("back")) { if let close { close() } else { dismiss() } }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { operations.run { await reload() } } label: { Label(orgText("refresh"), systemImage: "arrow.clockwise") }
                        .disabled(busy)
                }
            }
            .refreshable { await reload() }
            .sheet(isPresented: $showingChat, onDismiss: { operations.run { await reload() } }) {
                if let review, review.mayReadChat {
                    PPOrgCaseChat(applicationID: applicationID, organizationID: organizationID, pet: review.pet, session: session, allowSend: review.chatAvailable)
                }
            }
        }
        .tint(PPProPalette.resolve(scheme).accentText)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onDisappear { operations.cancel() }
        .task {
            await reload()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)) } catch { break }
                if phase == .active && !showingChat && !busy { await reload(silent: true) }
            }
        }
        .onChange(of: phase) { _, value in
            if value == .background { invalidate() }
            else if value == .active { operations.run { await reload() } }
        }
        .onChange(of: store.organizationEpoch) { _, _ in invalidate(); problem = orgText("unavailable") }
    }

    @ViewBuilder private func appointment(_ data: [String: Any]) -> some View {
        Section(orgText("pickup")) {
            let time = orgDate(data.orgString("startsAt"))
            if !time.isEmpty { Text(time) }
            if !data.orgString("timeZone").isEmpty && data.orgString("timeZone") != TimeZone.current.identifier {
                LabeledContent(orgText("originalZone"), value: orgIdentifier(data.orgString("timeZone")))
            }
            if !data.orgString("place").isEmpty { Label(data.orgString("place"), systemImage: "mappin") }
            if !data.orgString("instructions").isEmpty { Text(data.orgString("instructions")) }
            if !data.orgString("releasedAt").isEmpty {
                LabeledContent(orgText("releasedAt"), value: orgDate(data.orgString("releasedAt")))
            }
            if !data.orgString("completedAt").isEmpty { Text(orgDate(data.orgString("completedAt"))) }
            if !data.orgString("receiptId").isEmpty {
                LabeledContent(orgText("receipt"), value: orgIdentifier(data.orgString("receiptId")))
            }
        }
    }

    @ViewBuilder private func controls(_ value: PPOrgReview) -> some View {
        Section {
            if selectedAction.isEmpty {
                let primary = value.actions.first { !["reject","cancel_handover","report_handover_issue"].contains($0) }
                if let primary {
                    PPOrgPrimary(title: orgText(primary)) { choose(primary) }
                }
                let others = value.actions.filter { $0 != primary && $0 != "report_handover_issue" }
                if !others.isEmpty {
                    Menu(orgText("actions")) {
                        ForEach(others, id: \.self) { action in
                            Button(orgText(action), role: ["reject","cancel_handover"].contains(action) ? .destructive : nil) {
                                choose(action)
                            }
                        }
                    }.frame(minHeight: 44)
                }
                if value.actions.contains("report_handover_issue") {
                    Button(orgText("report_handover_issue")) { choose("report_handover_issue") }
                        .frame(minHeight: 44)
                }
                if value.mayReadChat {
                    Button { showingChat = true } label: { Label(orgText(value.chatAvailable ? "chat" : "history"), systemImage: "bubble.left").frame(minHeight: 44) }
                }
            } else if value.actions.contains(selectedAction) {
                Text(orgText(selectedAction)).font(PPBrandFont.bold(18, relativeTo: .headline))
                if selectedAction == "approve" { Text(orgText("reserveHint")) }
                if selectedAction == "record_release" {
                    Toggle(orgText("physical"), isOn: $released)
                    Text(orgText("releaseHint")).foregroundStyle(.secondary)
                }
                if needsDate {
                    DatePicker(orgText("date"), selection: $when, in: Date()...)
                    Text(orgIdentifier(TimeZone.current.identifier)).foregroundStyle(.secondary)
                    TextField(orgText("place"), text: $place, axis: .vertical)
                }
                if needsNote || needsDate {
                    TextField(orgText(noteLabel), text: $note, axis: .vertical).lineLimit(2...8)
                }
                PPOrgPrimary(title: orgText("confirm"), busy: busy) { operations.run { await submit(value) } }
                    .disabled(!valid)
                Button(orgText("cancel")) { choose("") }.frame(minHeight: 44)
            }
        }
    }

    private var needsDate: Bool { ["propose_pickup","schedule_meet_and_greet","request_home_check"].contains(selectedAction) }
    private var needsNote: Bool { ["request_questions","request_home_check","reject","cancel_handover","report_handover_issue"].contains(selectedAction) }
    private var noteLabel: String { selectedAction == "request_questions" ? "question" : needsDate ? "instructions" : "reason" }
    private var trimmedPlace: String { place.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var valid: Bool {
        let message = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let location = trimmedPlace
        let placeLimit = selectedAction == "propose_pickup" ? 300 : 240
        let messageLimit: Int
        switch selectedAction {
        case "request_questions": messageLimit = 300
        case "propose_pickup": messageLimit = 800
        case "request_home_check": messageLimit = 1000
        case "schedule_meet_and_greet": messageLimit = 500
        default: messageLimit = 600
        }
        return (!needsDate || (!location.isEmpty && location.utf16.count <= placeLimit && when > Date())) &&
            (!needsNote || message.count >= (selectedAction == "request_questions" ? 3 : 10)) &&
            message.utf16.count <= messageLimit &&
            (selectedAction != "record_release" || released)
    }

    private func choose(_ action: String) {
        selectedAction = action; note = ""; place = ""; released = false; confirmedUpdate = false
        when = Date().addingTimeInterval(86400)
    }

    @ViewBuilder private func answers(_ value: PPOrgReview) -> some View {
        let application = value.application
        if !application.message.isEmpty || !application.questionAnswers.isEmpty || !application.answers.isEmpty {
            Section(orgText("answers")) {
                if !application.message.isEmpty { Text(application.message) }
                ForEach(application.questionAnswers, id: \.questionId) { answer in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(answer.label).foregroundStyle(.secondary)
                        Text(answer.answer)
                    }
                }
                if application.questionAnswers.isEmpty {
                    ForEach(application.answers.keys.sorted(), id: \.self) { key in
                        LabeledContent(key, value: application.answers[key] ?? "")
                    }
                }
            }
        }
        if !value.question.isEmpty {
            Section(orgText("openQuestion")) {
                ForEach(value.question.orgRows("questions"), id: \.selfDescription) { item in
                    Text(item.orgString("prompt"))
                }
            }
        }
        if !value.meeting.isEmpty {
            Section(orgText("meeting")) {
                Text(orgDate(value.meeting.orgString("startsAt")))
                Text(value.meeting.orgString("location"))
                if !value.meeting.orgString("message").isEmpty { Text(value.meeting.orgString("message")) }
            }
        }
        if !value.homeCheck.isEmpty {
            Section(orgText("homeCheck")) {
                Text(orgDate(value.homeCheck.orgString("proposedAt")))
                Text(value.homeCheck.orgString("location"))
                if !value.homeCheck.orgString("instructions").isEmpty { Text(value.homeCheck.orgString("instructions")) }
            }
        }
        if !value.lastReply.isEmpty {
            Section(orgText("reply")) {
                ForEach(value.lastReply.orgRows("answers"), id: \.selfDescription) { answer in
                    Text(answer.orgString("answer"))
                }
            }
        }
    }

    private func eventSummary(_ event: [String: Any]) -> some View {
        let status = event.orgString("afterStatus")
        let model = PPAdoptApplicationModel(dict: ["status": status], documentID: "")
        return VStack(alignment: .leading, spacing: 4) {
            Text(status.isEmpty ? orgText("saved") : model?.statusDisplay ?? orgText("saved"))
            let timestamp = orgDate(event.orgString("createdAt"))
            if !timestamp.isEmpty { Text(timestamp).font(.footnote).foregroundStyle(.secondary) }
            if !event.orgString("message").isEmpty { Text(event.orgString("message")).foregroundStyle(.secondary) }
            ForEach(event.orgRows("answers"), id: \.selfDescription) { answer in
                Text(answer.orgString("answer"))
            }
        }
    }

    private func invalidate() {
        revision = UUID(); busy = false; review = nil; showingChat = false
        choose("")
    }

    private func reload(silent: Bool = false, update: Bool = false) async {
        guard !busy else { return }
        let token = UUID()
        revision = token
        if !silent { busy = true }
        defer { if revision == token { busy = false } }
        do {
            let access = try await PPOrgAccess.load(session)
            guard let member = access.memberships.first(where: { $0.id == organizationID && $0.canReview }) else {
                throw PPOrgError.unavailable
            }
            let result = try await store.organizationRequest("communityBrowse",
                ["action": "adoption_application_detail", "id": applicationID], session: session)
            let next = try PPOrgReview(result, id: applicationID, organizationID: organizationID, member: member, uid: session.uid)
            guard revision == token else { return }
            if let review, review.application.version != next.application.version ||
                review.listingVersion != next.listingVersion || !next.actions.contains(selectedAction) {
                choose("")
            }
            review = next; problem = nil
            if update {
                confirmedUpdate = true
                UIAccessibility.post(notification: .announcement, argument: next.headline)
            }
            if openChat && !consumedChatIntent {
                consumedChatIntent = true
                if next.mayReadChat { showingChat = true } else { problem = orgText("chatUnavailable") }
            }
        } catch {
            guard revision == token else { return }
            invalidate()
            problem = orgRecovery(error)
        }
    }

    private func submit(_ value: PPOrgReview) async {
        guard !busy, !selectedAction.isEmpty, valid, value.actions.contains(selectedAction),
              review?.application.version == value.application.version else { return }
        var payload: [String: Any] = [
            "applicationId": applicationID, "organizationId": organizationID, "expectedVersion": value.application.version,
            "expectedListingVersion": value.listingVersion, "action": selectedAction
        ]
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = ISO8601DateFormatter().string(from: when)
        switch selectedAction {
        case "propose_pickup":
            payload["startsAt"] = date
            payload["timeZone"] = TimeZone.current.identifier
            payload["place"] = trimmedPlace
            payload["instructions"] = trimmed
        case "start_handover", "record_release":
            guard let revision = value.handover["revision"] as? Int else { problem = orgText("conflict"); return }
            payload["appointmentRevision"] = revision
            if selectedAction == "record_release" { payload["released"] = true }
        case "request_questions":
            payload["message"] = trimmed
            payload["questions"] = [["prompt": trimmed, "required": true] as [String: Any]]
        case "schedule_meet_and_greet":
            payload["meetingDetails"] = ["mode":"in_person", "startsAt":date, "location":trimmedPlace, "message":trimmed]
        case "request_home_check":
            payload["homeCheckDetails"] = ["mode":"in_person", "proposedAt":date, "location":trimmedPlace, "instructions":trimmed]
        case "report_handover_issue", "cancel_handover", "reject":
            payload["reason"] = trimmed
        case "start_review", "approve": break
        default: return
        }
        let token = UUID()
        revision = token
        busy = true
        var failure: String?
        do {
            _ = try await store.organizationRequest("transitionAdoptionApplication", payload, session: session, mutation: true)
        } catch { failure = orgRecovery(error) }
        guard token == revision else { return }
        busy = false
        if failure == nil { choose("") }
        await reload(update: failure == nil)
        if let failure, review?.application.version == value.application.version { problem = failure }
    }
}

@MainActor
private struct PPOrgCaseChat: View {
    @StateObject private var operations = PPOrgOperations()
    let applicationID: String
    let organizationID: String
    let pet: String
    let session: PPOrgSession
    let allowSend: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var rows = [[String: Any]]()
    @State private var text = ""
    @State private var readOnly = true
    @State private var busy = false
    @State private var problem: String?
    @State private var reason = ""
    @State private var report = false
    @State private var confirmBlock = false
    @State private var cursor: String?

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                List {
                    if let problem { PPOrgProblem(message: problem, retry: { operations.run { await perform("list") } }) }
                    if let cursor { Button(orgText("older")) { operations.run { await perform("list", older: cursor) } } }
                    if rows.isEmpty && !busy && problem == nil { Text(orgText("emptyChat")).foregroundStyle(.secondary) }
                    ForEach(rows, id: \.selfDescription) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(orgText(record["mine"] as? Bool == true ? "you" : "applicant")).font(.headline)
                            Text(record.orgString("text"))
                            Text(orgDate(record.orgString("createdAt"))).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if busy { ProgressView() }
                }
                .onChange(of: rows.last?.orgString("id")) { _, latest in
                    if let latest, !latest.isEmpty { reader.scrollTo(latest, anchor: .bottom) }
                }
            }
            .privacySensitive()
            .navigationTitle(pet).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(orgText("back")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(orgText("report")) { report = true }
                        Button(orgText("block"), role: .destructive) { confirmBlock = true }
                    } label: { Label(orgText("actions"), systemImage: "ellipsis.circle") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if readOnly {
                    if problem == nil && !busy { Text(orgText("readOnly")).padding() }
                } else {
                    HStack {
                        TextField(orgText("message"), text: $text, axis: .vertical).lineLimit(1...5)
                            .textFieldStyle(.roundedBorder)
                        Button(orgText("send")) { operations.run { await perform("send") } }
                            .frame(minHeight: 44).disabled(busy || text.utf16.count > 2000 || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.padding().background(Color(uiColor: .ppSurface))
                }
            }
            .refreshable { await perform("list") }
            .alert(orgText("report"), isPresented: $report) {
                TextField(orgText("reason"), text: $reason)
                Button(orgText("report")) { operations.run { await perform("report") } }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 || reason.utf16.count > 600)
                Button(orgText("cancel"), role: .cancel) {}
            }
            .confirmationDialog(orgText("block"), isPresented: $confirmBlock) {
                Button(orgText("block"), role: .destructive) { operations.run { await perform("block") } }
            }
        }
        .onDisappear { operations.cancel() }
        .task {
            while !Task.isCancelled {
                if phase == .active { await perform("list", refreshing: true) }
                do { try await Task.sleep(for: .seconds(20)) } catch { break }
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { rows = []; text = ""; reason = ""; readOnly = true; cursor = nil }
            if newPhase == .active { operations.run { await perform("list") } }
        }
    }

    private func request(_ operation: String, older: String? = nil) async throws -> [String: Any] {
        var fields: [String: Any] = ["applicationId": applicationID, "organizationId": organizationID, "action": "adoption_case", "operation": operation]
        var intent: String?
        if operation == "list" { fields["limit"] = 40; fields["cursor"] = older }
        if operation == "report" { fields["reason"] = reason }
        let key = "org-chat-" + SHA256.hash(data: Data((session.uid + "/" + organizationID + "/" + applicationID).utf8)).map { String(format:"%02x", $0) }.joined()
        if operation == "send" {
            fields["text"] = text.trimmingCharacters(in: .whitespacesAndNewlines)
            intent = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
            UserDefaults.standard.set(intent, forKey: key)
        }
        if operation == "read" { intent = rows.last?.orgString("id") }
        let result = try await PPAdoptProStore.shared.organizationRequest("chatMessageCommand", fields, session: session,
            mutation: operation != "list", intent: intent)
        if operation == "send" { UserDefaults.standard.removeObject(forKey: key) }
        return result
    }

    private func perform(_ operation: String, older: String? = nil, refreshing: Bool = false) async {
        guard !busy, session.current, !Task.isCancelled else { return }
        guard operation != "send" || !readOnly else { return }
        busy = true
        defer { busy = false }
        do {
            if operation != "list" {
                _ = try await request(operation)
                if operation == "send" { text = "" }
                if operation == "report" { reason = "" }
                if operation == "block" { rows = []; readOnly = true; dismiss(); return }
            }
            let result = try await request("list", older: older)
            guard phase != .background else { return }
            let page = result.orgRows("items")
            let keepEarlier = refreshing && !rows.isEmpty && !page.isEmpty &&
                rows.contains { $0.orgString("id") == page.first?.orgString("id") }
            var seen = Set<String>()
            let source = keepEarlier ? rows + page : (older == nil ? page : page + rows)
            rows = source.filter { item in
                let id = item.orgString("id")
                return !id.isEmpty && seen.insert(id).inserted
            }
            let next = result.orgString("nextCursor")
            if !keepEarlier { cursor = next.isEmpty || next == older ? nil : next }
            readOnly = !allowSend || result["readOnly"] as? Bool != false
            if readOnly { text = "" }
            problem = nil
            if (result["unreadCount"] as? Int ?? 0) > 0 { _ = try await request("read") }
        } catch {
            rows = []; readOnly = true; cursor = nil
            if [5,7,16].contains((error as NSError).code) { text = ""; reason = "" }
            problem = orgRecovery(error)
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    var selfDescription: String { orgString("id").isEmpty ? orgString("questionId") : orgString("id") }
}
