import SwiftUI
import CryptoKit

func orgCaseReference(_ id: String) -> String {
    let data = Data(("adoption-case:" + id).utf8)
    return "PP-" + SHA256.hash(data: data).prefix(6).map { String(format: "%02X", $0) }.joined()
}

func orgCaseStatus(_ handover: [String: Any], fallback: String) -> String {
    if handover["held"] as? Bool == true {
        return orgText(handover["escalated"] as? Bool == true ? "escalatedHold" : "held")
    }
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
        let sharedReference = item.orgString("caseReference")
        reference = sharedReference.isEmpty ? orgCaseReference(id) : sharedReference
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

    var primaryAction: String? {
        // Leave the applicant's turn undisturbed. Alternative actions remain in the menu.
        guard question.isEmpty, handover.orgString("state") != "proposed" else { return nil }
        // A decision about a home is always an explicit choice, never the default.
        return actions.first { ["start_review", "propose_pickup", "start_handover", "record_release"].contains($0) }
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
    var expectedListingID: String? = nil
    var onListingChange: (() -> Void)? = nil
    var openChat = false
    var close: (() -> Void)? = nil
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PPAdoptProStore.shared
    @State private var session = PPOrgSession()
    @State private var review: PPOrgReview?
    @State private var reviewedMembership: PPOrgMembership?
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
    @State private var draftVersion: Int?
    @State private var draftListingVersion: Int?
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
                    if !review.handover.orgString("startsAt").isEmpty ||
                        !review.handover.orgString("releasedAt").isEmpty { appointment(review.handover) }
                    if !review.question.isEmpty {
                        Section(orgText("openQuestion")) {
                            ForEach(review.question.orgRows("questions"), id: \.selfDescription) { item in
                                Text(verbatim: item.orgString("prompt"))
                            }
                            Text(orgText("awaitingReply")).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if !review.lastReply.isEmpty { latestReply(review.lastReply) }
                    if !review.actions.isEmpty { controls(review) }
                    if review.mayReadChat && selectedAction.isEmpty {
                        Section {
                            Button { showingChat = true } label: {
                                Label(orgText(review.chatAvailable ? "chat" : "history"), systemImage: "bubble.left")
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("pro.adoption.case.chat")
                        } footer: {
                            Text(orgText(review.chatAvailable ? "chatPurpose" : "readOnly"))
                        }
                    }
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
            if value == .background { suspendDraft() }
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
                let primary = value.primaryAction
                if let primary {
                    PPOrgPrimary(title: orgText(primary)) { choose(primary) }
                }
                if value.actions.contains("request_questions") {
                    Button(orgText("request_questions")) { choose("request_questions") }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("pro.adoption.case.question")
                }
                ForEach(value.actions.filter { ["schedule_meet_and_greet", "request_home_check"].contains($0) }, id: \.self) { step in
                    Button(orgText(step)) { choose(step) }.frame(minHeight: 44)
                }
                if value.actions.contains("approve") {
                    Button(orgText("approve")) { choose("approve") }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("pro.adoption.case.select")
                }
                // Keep permitted alternatives reachable while a question or time is pending.
                let others = value.actions.filter {
                    $0 != primary && !["request_questions", "schedule_meet_and_greet", "request_home_check",
                                        "approve", "report_handover_issue"].contains($0)
                }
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
            } else if value.actions.contains(selectedAction) {
                Text(orgText(selectedAction)).font(PPBrandFont.bold(18, relativeTo: .headline))
                    .accessibilityAddTraits(.isHeader)
                if selectedAction == "approve" { Text(orgText("reserveHint")) }
                if selectedAction == "request_questions" { Text(orgText("formalQuestionHint")) }
                if selectedAction == "record_release" {
                    Toggle(orgText("physical"), isOn: $released)
                    Text(orgText("releaseHint")).foregroundStyle(.secondary)
                }
                if needsDate {
                    DatePicker(orgText("date"), selection: $when, in: Date()...)
                    Text(orgIdentifier(TimeZone.current.identifier)).foregroundStyle(.secondary)
                    if needsPlace {
                        TextField(orgText("place"), text: $place, axis: .vertical)
                    } else {
                        Text(orgText("homeCheckPrivacy")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if needsNote || needsDate {
                    TextField(orgText(noteLabel), text: $note, axis: .vertical).lineLimit(2...8)
                }
                if let validation {
                    Text(validation).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PPOrgPrimary(title: orgText(selectedAction == "request_questions" ? "sendQuestion" : selectedAction),
                             busy: busy) { operations.run { await submit(value) } }
                    .disabled(validation != nil)
                    .accessibilityIdentifier("pro.adoption.case.confirm")
                Button(orgText("cancel")) { choose("") }.frame(minHeight: 44)
            }
        } header: {
            Text(orgText(value.primaryAction == nil ? "reviewActions" : "nextStep"))
        }
    }

    private var needsDate: Bool { ["propose_pickup","schedule_meet_and_greet","request_home_check"].contains(selectedAction) }
    private var needsNote: Bool { ["request_questions","request_home_check","reject","cancel_handover","report_handover_issue"].contains(selectedAction) }
    private var noteLabel: String { selectedAction == "request_questions" ? "question" : needsDate ? "instructions" : "reason" }
    private var trimmedPlace: String { place.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var needsPlace: Bool { needsDate && selectedAction != "request_home_check" }

    private var validation: String? {
        let message = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let placeLimit = selectedAction == "propose_pickup" ? 300 : 240
        let messageLimit: Int
        switch selectedAction {
        case "request_questions": messageLimit = 300
        case "propose_pickup": messageLimit = 800
        case "request_home_check": messageLimit = 1000
        case "schedule_meet_and_greet": messageLimit = 500
        default: messageLimit = 600
        }
        if needsDate && when <= Date() { return orgText("futureDate") }
        if needsPlace && trimmedPlace.isEmpty { return orgText("requiredPlace") }
        if needsPlace && trimmedPlace.utf16.count > placeLimit {
            return String(format: orgText("shorterPlace"), placeLimit)
        }
        if needsNote && message.count < (selectedAction == "request_questions" ? 3 : 10) {
            return String(format: orgText("minimumNote"), selectedAction == "request_questions" ? 3 : 10)
        }
        if message.utf16.count > messageLimit {
            return String(format: orgText("shorterNote"), messageLimit)
        }
        if selectedAction == "record_release" && !released { return orgText("verifyFirst") }
        return nil
    }

    private func choose(_ action: String) {
        selectedAction = action; note = ""; place = ""; released = false; confirmedUpdate = false
        draftVersion = action.isEmpty ? nil : review?.application.version
        draftListingVersion = action.isEmpty ? nil : review?.listingVersion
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
                if !value.homeCheck.orgString("instructions").isEmpty { Text(value.homeCheck.orgString("instructions")) }
            }
        }
    }

    private func latestReply(_ reply: [String: Any]) -> some View {
        Section(orgText(review?.question.isEmpty == false ? "previousReply" : "reply")) {
            ForEach(reply.orgRows("answers"), id: \.selfDescription) { answer in
                VStack(alignment: .leading, spacing: 6) {
                    let prompt = answer.orgString("prompt")
                    if !prompt.isEmpty { Text(verbatim: prompt).foregroundStyle(.secondary) }
                    Text(verbatim: answer.orgString("answer")).font(.body)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            if !reply.orgString("message").isEmpty { Text(verbatim: reply.orgString("message")) }
        }
        .accessibilityIdentifier("pro.adoption.case.reply")
    }

    private func eventTitle(_ event: [String: Any]) -> String {
        switch event.orgString("type") {
        case "application_submitted": return orgText("sentApplication")
        case "start_review": return orgText("startedReview")
        case "request_questions": return orgText("askedQuestion")
        case "respond_to_questions": return orgText("answeredQuestion")
        case "schedule_meet_and_greet": return orgText("scheduledMeeting")
        case "request_home_check": return orgText("requestedCheck")
        case "approve": return orgText("selectedApplicant")
        case "propose_pickup": return orgText("proposedTime")
        case "accept_pickup": return orgText("acceptedTime")
        case "request_reschedule": return orgText("requestedTime")
        case "start_handover": return orgText("startedHandover")
        case "record_release": return orgText("releasedAt")
        case "report_handover_issue": return orgText("issueReported")
        case "escalate_hold": return orgText("escalatedIssue")
        case "resolve_hold": return orgText("liftedHold")
        case "cancel_handover": return orgText("pickup_cancelled")
        case "adoption_completed": return orgText("pickup_completed")
        case "withdraw": return orgText("withdrew")
        default:
            let status = event.orgString("afterStatus")
            let model = PPAdoptApplicationModel(dict: ["status": status], documentID: "")
            return status.isEmpty ? orgText("saved") : model?.statusDisplay ?? orgText("saved")
        }
    }

    private func eventSummary(_ event: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eventTitle(event))
            let timestamp = orgDate(event.orgString("createdAt"))
            if !timestamp.isEmpty { Text(timestamp).font(.footnote).foregroundStyle(.secondary) }
            if !event.orgString("message").isEmpty { Text(event.orgString("message")).foregroundStyle(.secondary) }
            ForEach(event.orgRows("answers"), id: \.selfDescription) { answer in
                VStack(alignment: .leading, spacing: 4) {
                    let prompt = answer.orgString("prompt")
                    if !prompt.isEmpty { Text(verbatim: prompt).foregroundStyle(.secondary) }
                    Text(verbatim: answer.orgString("answer"))
                }
            }
        }
    }

    // Keep unsent text in memory only. Never preserve a physical release attestation.
    private func suspendDraft() {
        revision = UUID(); busy = false; review = nil; showingChat = false
        confirmedUpdate = false
        released = false
        if selectedAction == "record_release" || !session.current { choose("") }
    }

    private func invalidate() {
        suspendDraft()
        reviewedMembership = nil
        choose("")
    }

    private func reload(silent: Bool = false, update: Bool = false) async {
        guard !busy, phase != .background else { return }
        let token = UUID()
        revision = token
        if !silent { busy = true }
        defer { if revision == token { busy = false } }
        do {
            let access = try await PPOrgAccess.load(session)
            guard revision == token, phase != .background else { return }
            guard let member = access.memberships.first(where: { $0.id == organizationID && $0.canReview }) else {
                throw PPOrgError.unavailable
            }
            if let prior = reviewedMembership, prior != member {
                // Never leave the old role’s actions enabled while replacing the case.
                choose("")
                review = nil
                showingChat = false
                busy = true
            }
            reviewedMembership = member
            let result = try await store.organizationRequest("communityBrowse",
                ["action": "adoption_application_detail", "id": applicationID], session: session)
            let next = try PPOrgReview(result, id: applicationID, organizationID: organizationID, member: member, uid: session.uid)
            guard revision == token else { return }
            if let expectedListingID, next.application.listingId != expectedListingID { throw PPOrgError.unavailable }
            let staleDraft = !selectedAction.isEmpty &&
                (draftVersion != next.application.version || draftListingVersion != next.listingVersion ||
                 !next.actions.contains(selectedAction))
            if staleDraft { choose("") }
            if review?.application.version != next.application.version { confirmedUpdate = false }
            review = next
            problem = staleDraft ? orgText("conflict") : nil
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
            if session.current && orgTransient(error) {
                suspendDraft()
            } else {
                invalidate()
            }
            problem = orgRecovery(error)
        }
    }

    private func submit(_ value: PPOrgReview) async {
        guard !busy, session.current, !selectedAction.isEmpty, validation == nil,
              value.actions.contains(selectedAction), draftVersion == value.application.version,
              draftListingVersion == value.listingVersion,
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
            payload["homeCheckDetails"] = ["mode":"in_person", "proposedAt":date, "instructions":trimmed]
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
        if failure == nil {
            if ["approve", "cancel_handover", "record_release"].contains(selectedAction) { onListingChange?() }
            choose("")
        }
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
    @State private var visible = Set<String>()
    @State private var readBoundarySupported = false
    @State private var unreadCount = 0
    @State private var acknowledgedID: String?
    @State private var pendingMessages = false
    @State private var requestEpoch = UUID()
    @State private var threadID: String?

    // Loading a page is not a read receipt. Only the highest actually visible
    // incoming message can move this reviewer's read position forward.
    private var readCandidate: String? {
        guard readBoundarySupported, unreadCount > 0, phase == .active, !report, !confirmBlock,
              !busy, session.current else { return nil }
        for row in rows.reversed() {
            let id = row.orgString("id")
            if id == acknowledgedID { break }
            if visible.contains(id), row["mine"] as? Bool == false { return id }
        }
        return nil
    }

    private func bubble(_ record: [String: Any]) -> some View {
        let id = record.orgString("id")
        return VStack(alignment: .leading, spacing: 4) {
            Text(orgText(record["mine"] as? Bool == true ? "you" : "applicant")).font(.headline)
            Text(verbatim: record.orgString("text"))
            Text(orgDate(record.orgString("createdAt"))).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .onGeometryChange(for: Bool.self) { proxy in
            guard let viewport = proxy.bounds(of: .named("orgChatViewport")) else { return false }
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let height = min(bounds.height, viewport.height)
            return height > 0 && bounds.intersection(viewport).height >= height * 0.65
        } action: { shown in
            if shown {
                visible.insert(id)
                if id == rows.last?.orgString("id") { pendingMessages = false }
            } else {
                visible.remove(id)
            }
        }
        .onDisappear { visible.remove(id) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                List {
                    if let problem { PPOrgProblem(message: problem, retry: { operations.run { await perform("list") } }) }
                    if let cursor { Button(orgText("older")) { operations.run { await perform("list", older: cursor) } } }
                    if rows.isEmpty && !busy && problem == nil { Text(orgText("emptyChat")).foregroundStyle(.secondary) }
                    ForEach(rows, id: \.selfDescription) { record in
                        bubble(record).id(record.orgString("id"))
                    }
                    if busy && rows.isEmpty { ProgressView() }
                }
                .coordinateSpace(name: "orgChatViewport")
                .onChange(of: rows.last?.orgString("id")) { previous, latest in
                    guard let latest, !latest.isEmpty else { return }
                    if previous == nil || previous.map({ visible.contains($0) }) == true {
                        reader.scrollTo(latest, anchor: .bottom)
                    } else {
                        pendingMessages = true
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if pendingMessages, let latest = rows.last?.orgString("id") {
                        Button(orgText("newMessages")) { reader.scrollTo(latest, anchor: .bottom) }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color(uiColor: .ppSurface))
                    }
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
                    .disabled(threadID?.isEmpty != false || busy)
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
        .onDisappear { operations.cancel(); resetConversation() }
        .onChange(of: session.current) { _, current in
            if !current { resetConversation(); dismiss() }
        }
        .task(id: readCandidate) { [candidate = readCandidate] in
            guard let candidate else { return }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            guard readCandidate == candidate, !Task.isCancelled else { return }
            await markVisibleRead(candidate)
        }
        .task {
            while !Task.isCancelled {
                if phase == .active { await perform("list") }
                do { try await Task.sleep(for: .seconds(20)) } catch { break }
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { resetConversation() }
            if newPhase == .active { operations.run { await perform("list") } }
        }
    }

    private func resetConversation() {
        requestEpoch = UUID()
        threadID = nil
        report = false
        confirmBlock = false
        visible.removeAll()
        readBoundarySupported = false
        acknowledgedID = nil
        unreadCount = 0
        pendingMessages = false
        rows = []; text = ""; reason = ""; readOnly = true; cursor = nil; busy = false
    }

    private func markVisibleRead(_ id: String) async {
        let epoch = requestEpoch
        do {
            let result = try await request("read", readThrough: id)
            guard epoch == requestEpoch, !Task.isCancelled, session.current else { return }
            acknowledgedID = id
            if let count = result["unreadCount"] as? Int { unreadCount = count }
        } catch {
            guard epoch == requestEpoch, !Task.isCancelled else { return }
            if !session.current || !orgTransient(error) {
                discardStaleThread(error)
            } else {
                // Leave the current thread and draft intact. The next list refresh retries.
                problem = orgText("readPending")
            }
        }
    }

    private func request(_ operation: String, older: String? = nil, readThrough: String? = nil) async throws -> [String: Any] {
        var fields: [String: Any] = ["applicationId": applicationID, "organizationId": organizationID, "action": "adoption_case", "operation": operation]
        var intent: String?
        if operation == "list" {
            fields["limit"] = 40
            fields["cursor"] = older
        } else {
            guard let threadID, !threadID.isEmpty else { throw PPOrgError.conflict }
            fields["expectedThreadId"] = threadID
        }
        if operation == "report" { fields["reason"] = reason }
        let intentScope = [session.uid, organizationID, applicationID, threadID ?? ""].joined(separator: "/")
        let key = "org-chat-" + SHA256.hash(data: Data(intentScope.utf8)).map { String(format:"%02x", $0) }.joined()
        if operation == "send" {
            fields["text"] = text.trimmingCharacters(in: .whitespacesAndNewlines)
            intent = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
            UserDefaults.standard.set(intent, forKey: key)
        }
        if operation == "read" {
            guard let readThrough, readCandidate == readThrough else { throw CancellationError() }
            fields["readThrough"] = readThrough
            intent = readThrough
        }
        let result = try await PPAdoptProStore.shared.organizationRequest("chatMessageCommand", fields, session: session,
            mutation: operation != "list", intent: intent)
        if operation != "list", result.orgString("threadId") != threadID { throw PPOrgError.conflict }
        if operation == "send" { UserDefaults.standard.removeObject(forKey: key) }
        return result
    }

    private func perform(_ operation: String, older: String? = nil) async {
        guard !busy, session.current, !Task.isCancelled else { return }
        guard operation != "send" || !readOnly else { return }
        let epoch = requestEpoch
        busy = true
        defer { if epoch == requestEpoch { busy = false } }
        do {
            if operation != "list" {
                let submitted = text
                _ = try await request(operation)
                guard epoch == requestEpoch, phase != .background else { return }
                if operation == "send" && text == submitted { text = "" }
                if operation == "report" { reason = "" }
                if operation == "block" { rows = []; readOnly = true; dismiss(); return }
            }
            let result = try await request("list", older: older)
            guard epoch == requestEpoch, phase != .background else { return }
            let incomingThread = result.orgString("threadId")
            // A reviewer change rotates the thread. Never merge pages or carry text
            // across assignments, even if this was an older-page response.
            guard threadID == nil || incomingThread == threadID else { throw PPOrgError.conflict }
            if older != nil && (threadID == nil || incomingThread.isEmpty) { throw PPOrgError.conflict }
            threadID = incomingThread
            let page = result.orgRows("items")
            let keepEarlier = !incomingThread.isEmpty && older == nil && !rows.isEmpty && !page.isEmpty &&
                rows.contains { $0.orgString("id") == page.first?.orgString("id") }
            var seen = Set<String>()
            let source = keepEarlier ? rows + page : (older == nil ? page : page + rows)
            rows = source.filter { item in
                let id = item.orgString("id")
                return !id.isEmpty && seen.insert(id).inserted
            }
            let next = result.orgString("nextCursor")
            if !keepEarlier { cursor = incomingThread.isEmpty || next.isEmpty || next == older ? nil : next }
            readOnly = incomingThread.isEmpty || !allowSend || result["readOnly"] as? Bool != false
            if readOnly { text = "" }
            problem = nil
            readBoundarySupported = !incomingThread.isEmpty && result["readBoundarySupported"] as? Bool == true
            unreadCount = result["unreadCount"] as? Int ?? 0
        } catch {
            guard epoch == requestEpoch else { return }
            if !session.current || !orgTransient(error) {
                discardStaleThread(error)
            } else {
                problem = orgRecovery(error)
            }
        }
    }

    private func discardStaleThread(_ error: Error) {
        let wasBound = threadID?.isEmpty == false
        resetConversation()
        problem = orgRecovery(error)
        // Reopen at most once from a clean state, never replay a mutation.
        if wasBound && phase == .active && session.current && !Task.isCancelled {
            let freshEpoch = requestEpoch
            operations.run {
                guard freshEpoch == requestEpoch, phase == .active, threadID == nil else { return }
                await perform("list")
            }
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    var selfDescription: String { orgString("id").isEmpty ? orgString("questionId") : orgString("id") }
}
