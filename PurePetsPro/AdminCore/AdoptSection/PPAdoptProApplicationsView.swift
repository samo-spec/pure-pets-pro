//
//  PPAdoptProApplicationsView.swift
//  PurePetsPro
//
//  NextGen V10 Category-Defining Applications Workspace for Pure Pets Pro.
//  Enables thorough review of family questionnaires, household suitability, and verified transitions.
//

import SwiftUI
import UIKit

@MainActor
public struct PPAdoptProApplicationsView: View {
    let listing: PPAdoptListingModel
    let focusedApplicationID: String?
    @StateObject private var store = PPAdoptProStore.shared
    @State private var didApplyInitialFocus = false
    @Environment(\.dismiss) private var dismiss
    @State private var selectedStatusFilter: String = ""
    @State private var selectedAppForAction: PPAdoptApplicationModel?
    @State private var pendingAction: String = ""
    @State private var transitionReason: String = ""
    @State private var showingActionAlert = false
    @State private var showingChatSheet = false
    @State private var showingStructuredActionSheet = false
    @State private var structuredAction = ""
    @State private var showingTimelineSheet = false
    @State private var timelineEvents: [[String: Any]] = []
    @State private var timelineApplicantName = ""
    @State private var loadingTimelineApplicationID: String?
    @State private var activeChatThread: ChatThreadModel?
    @State private var openingChatApplicationID: String?

    public init(listing: PPAdoptListingModel, focusedApplicationID: String? = nil) {
        self.listing = listing
        self.focusedApplicationID = focusedApplicationID
    }

    private var filteredApplications: [PPAdoptApplicationModel] {
        if selectedStatusFilter.isEmpty {
            return store.selectedApplications
        }
        return store.selectedApplications.filter { $0.status.lowercased() == selectedStatusFilter }
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AdminSurface.background.ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            heroSummaryCard
                            statusFilterRibbon

                            if store.selectedApplications.isEmpty || filteredApplications.isEmpty {
                                emptyStateCard
                            } else {
                                ForEach(filteredApplications) { application in
                                    applicationCard(application)
                                        .id(application.id)
                                }
                            }
                        }
                        .padding(16)
                        .padding(.bottom, 30)
                    }
                    .onAppear {
                        guard let focusedApplicationID else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.32)) {
                                proxy.scrollTo(focusedApplicationID, anchor: .top)
                            }
                        }
                    }
                    .onChange(of: store.selectedApplications.map(\.id)) { identifiers in
                        guard !didApplyInitialFocus,
                              let focusedApplicationID,
                              identifiers.contains(focusedApplicationID) else { return }
                        didApplyInitialFocus = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.32)) {
                                proxy.scrollTo(focusedApplicationID, anchor: .top)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Language.isRTL() ? "طلبات التبني المقدمة" : "Adoption Applications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(Language.isRTL() ? "إغلاق" : "Done") {
                        dismiss()
                    }
                    .font(AdminType.calloutBold)
                    .foregroundStyle(AdminSurface.primary)
                }
            }
            .sheet(isPresented: $showingChatSheet) {
                if let activeChatThread {
                    PPAdoptProChatHost(thread: activeChatThread)
                        .ignoresSafeArea()
                }
            }
            .sheet(isPresented: $showingTimelineSheet) {
                PPAdoptProApplicationTimelineSheet(applicantName: timelineApplicantName, events: timelineEvents)
            }
            .sheet(isPresented: $showingStructuredActionSheet) {
                if let selectedAppForAction {
                    PPAdoptProApplicationActionSheet(
                        action: structuredAction,
                        applicantName: selectedAppForAction.applicantName,
                        onCancel: { showingStructuredActionSheet = false },
                        onSubmit: { reason, payload in
                            showingStructuredActionSheet = false
                            Task {
                                _ = await store.transitionApplication(
                                    id: selectedAppForAction.id,
                                    action: structuredAction,
                                    reason: reason,
                                    expectedVersion: selectedAppForAction.version,
                                    additionalPayload: payload
                                )
                            }
                        }
                    )
                }
            }
            .alert(
                Language.isRTL() ? "تأكيد الإجراء على الطلب" : "Confirm Application Action",
                isPresented: $showingActionAlert
            ) {
                TextField(Language.isRTL() ? "سبب أو ملاحظة القرار (اختياري)…" : "Reason / Note (optional)…", text: $transitionReason)
                Button(Language.isRTL() ? "إلغاء" : "Cancel", role: .cancel) {}
                Button(Language.isRTL() ? "تأكيد" : "Confirm") {
                    if let app = selectedAppForAction {
                        Task {
                            let note = transitionReason.trimmingCharacters(in: .whitespacesAndNewlines)
                            if ["reject", "cancel_handover"].contains(pendingAction) && note.count < 10 {
                                store.errorMessage = Language.isRTL()
                                    ? "اكتب سبب رفض واضحاً (10 أحرف على الأقل)."
                                    : "Enter a meaningful rejection reason (at least 10 characters)."
                                return
                            }
                            if pendingAction == "request_questions" && note.isEmpty {
                                store.errorMessage = Language.isRTL()
                                    ? "اكتب رسالة أو سؤالاً للمتقدم."
                                    : "Enter a message or question for the applicant."
                                return
                            }
                            let extra: [String: Any] = pendingAction == "request_questions" ? ["message": note] : [:]
                            _ = await store.transitionApplication(
                                id: app.id,
                                action: pendingAction,
                                reason: note,
                                expectedVersion: app.version,
                                additionalPayload: extra
                            )
                        }
                    }
                }
            } message: {
                Text(actionConfirmationMessage)
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear {
            if focusedApplicationID != nil { selectedStatusFilter = "" }
            store.observeApplications(for: listing.id)
        }
        .overlay(alignment: .top) {
            if let message = store.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(message).font(AdminType.captionBold)
                    Spacer()
                    Button { store.clearMessages() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                    }
                }
                .foregroundStyle(AdminSurface.primaryText)
                .padding(12)
                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AdminSurface.hairline, lineWidth: 1))
                .padding(12)
            }
        }
    }

    private var actionConfirmationMessage: String {
        switch pendingAction {
        case "approve":
            return Language.isRTL() ? "هل أنت متأكد من قبول هذا الطلب وتأهيل الأسرة لاستلام الأليف؟" : "Approve this applicant for pet placement?"
        case "reject":
            return Language.isRTL() ? "اكتب سبب الرفض قبل التأكيد." : "Enter a reason before rejecting this application."
        case "request_questions":
            return Language.isRTL() ? "اكتب الرسالة أو الأسئلة التي تريد إرسالها للأسرة." : "Write the message or follow-up questions for the family."
        case "start_handover":
            return Language.isRTL() ? "بدء مرحلة التسليم الفعلي للأليف للأسرة المختارة؟" : "Start the physical handover stage for the selected family?"
        case "cancel_handover":
            return Language.isRTL() ? "اكتب سبب إلغاء المطابقة قبل التأكيد." : "Enter a reason for cancelling the handover."
        default:
            return Language.isRTL() ? "تأكيد تغيير حالة الطلب؟" : "Confirm status transition?"
        }
    }

    // MARK: - Hero Summary Card

    private var heroSummaryCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.indigo.opacity(0.12))
                    .frame(width: 52, height: 52)
                Image(systemName: "person.2.circle.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Color.indigo)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(listing.title)
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                Text(String(format: Language.isRTL() ? "إجمالي الطلبات المسجلة: %d" : "Total Applications: %d", store.selectedApplications.count))
                    .font(AdminType.caption)
                    .foregroundStyle(AdminSurface.secondaryText)
            }
            Spacer()
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }

    // MARK: - Status Filter Ribbon

    private var statusFilterRibbon: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(id: "", title: Language.isRTL() ? "الكل" : "All", count: store.selectedApplications.count)
                filterPill(id: "submitted", title: Language.isRTL() ? "جديدة" : "Submitted", count: store.selectedApplications.filter { $0.status == "submitted" }.count)
                filterPill(id: "under_review", title: Language.isRTL() ? "قيد المراجعة" : "Under Review", count: store.selectedApplications.filter { $0.status == "under_review" }.count)
                filterPill(id: "questions", title: Language.isRTL() ? "أسئلة" : "Questions", count: store.selectedApplications.filter { $0.status == "questions" }.count)
                filterPill(id: "meet_and_greet", title: Language.isRTL() ? "لقاء" : "Meet & Greet", count: store.selectedApplications.filter { $0.status == "meet_and_greet" }.count)
                filterPill(id: "home_check", title: Language.isRTL() ? "فحص المنزل" : "Home Check", count: store.selectedApplications.filter { $0.status == "home_check" }.count)
                filterPill(id: "approved", title: Language.isRTL() ? "مقبولة" : "Approved", count: store.selectedApplications.filter { $0.status == "approved" }.count)
                filterPill(id: "handover", title: Language.isRTL() ? "التسليم" : "Handover", count: store.selectedApplications.filter { $0.status == "handover" }.count)
                filterPill(id: "completed", title: Language.isRTL() ? "مكتملة" : "Completed", count: store.selectedApplications.filter { $0.status == "completed" }.count)
            }
            .padding(.vertical, 2)
        }
    }

    private func filterPill(id: String, title: String, count: Int) -> some View {
        let isSelected = selectedStatusFilter == id
        return Button {
            selectedStatusFilter = id
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(isSelected ? AdminType.captionBold : AdminType.caption)
                if count > 0 {
                    Text("\(count)")
                        .font(AdminType.caption2Bold.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(isSelected ? Color.white.opacity(0.25) : Color.indigo.opacity(0.12), in: Capsule())
                }
            }
            .foregroundStyle(isSelected ? Color.white : AdminSurface.secondaryText)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(isSelected ? Color.indigo : AdminSurface.surface, in: Capsule())
            .overlay(Capsule().stroke(isSelected ? Color.clear : AdminSurface.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Application Card

    private func applicationCard(_ application: PPAdoptApplicationModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header Row: Applicant name, Status badge
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.indigo)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(application.applicantName)
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.primaryText)
                        if let date = application.createdAt {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(AdminType.caption2)
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                Spacer()
                Text(application.statusDisplay)
                    .font(AdminType.caption2Bold)
                    .foregroundStyle(application.statusTone)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(application.statusTone.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 10) {
                Button {
                    openTimeline(for: application)
                } label: {
                    HStack(spacing: 6) {
                        if loadingTimelineApplicationID == application.id {
                            ProgressView().tint(AdminSurface.primary)
                        } else {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        Text(Language.isRTL() ? "السجل" : "History")
                    }
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.primary)
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(AdminSurface.control, in: Capsule())
                }
                .disabled(loadingTimelineApplicationID != nil)
                Spacer(minLength: 0)
                if !["completed", "rejected", "withdrawn", "not_selected", "listing_closed"].contains(application.status.lowercased()) {
                HStack(spacing: 10) {
                Image(systemName: "lock.message.fill")
                    .foregroundStyle(Color(hex: "#10B981"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.isRTL() ? "محادثة طلب التبني" : "Adoption case conversation")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.primaryText)
                    Text(Language.isRTL() ? "التواصل داخل محادثة موثقة مرتبطة بهذا الطلب" : "Private messaging linked to this exact application")
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminSurface.secondaryText)
                }
                Spacer()
                Button {
                    openChat(for: application)
                } label: {
                    HStack(spacing: 5) {
                        if openingChatApplicationID == application.id {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                        }
                        Text(Language.isRTL() ? "مراسلة" : "Message")
                    }
                    .font(AdminType.captionBold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Color(hex: "#10B981"), in: Capsule())
                }
                .disabled(store.isLoadingChat)
            }
            }
            }

            // Message
            if !application.message.isEmpty {
                Text(application.message)
                    .font(AdminType.callout)
                    .foregroundStyle(AdminSurface.primaryText)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Questionnaire answers
            if !application.questionAnswers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Language.isRTL() ? "إجابات الاستبيان والملاءمة:" : "Questionnaire Answers:")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    ForEach(application.questionAnswers, id: \.self) { qa in
                        HStack(alignment: .top, spacing: 6) {
                            Text(qa.label)
                                .font(AdminType.caption)
                                .foregroundStyle(AdminSurface.secondaryText)
                                .frame(minWidth: 90, alignment: .leading)
                            Text(qa.answer)
                                .font(AdminType.captionBold)
                                .foregroundStyle(AdminSurface.primaryText)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AdminSurface.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if !application.answers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Language.isRTL() ? "إجابات الاستبيان والملاءمة:" : "Questionnaire Answers:")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    ForEach(Array(application.answers.keys.sorted()), id: \.self) { key in
                        if let val = application.answers[key], !val.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Text(localizedQuestionKey(key))
                                    .font(AdminType.caption)
                                    .foregroundStyle(AdminSurface.secondaryText)
                                    .frame(minWidth: 90, alignment: .leading)
                                Text(val)
                                    .font(AdminType.captionBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AdminSurface.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Divider().overlay(AdminSurface.hairline)

            // Action Buttons
            HStack(spacing: 8) {
                if application.status == "submitted" {
                    actionButton(title: Language.isRTL() ? "بدء المراجعة" : "Start Review", action: "start_review", tone: .indigo, app: application)
                }

                if ["under_review", "submitted", "questions", "meet_and_greet", "home_check"].contains(application.status) {
                    actionButton(title: Language.isRTL() ? "طلب إجابات إضافية" : "Ask Questions", action: "request_questions", tone: .blue, app: application)
                    actionButton(title: Language.isRTL() ? "لقاء تعارف" : "Meet & Greet", action: "schedule_meet_and_greet", tone: .indigo, app: application)
                    actionButton(title: Language.isRTL() ? "فحص المنزل" : "Home Check", action: "request_home_check", tone: .orange, app: application)
                    actionButton(title: Language.isRTL() ? "قبول الطلب" : "Approve", action: "approve", tone: Color(hex: "#10B981"), app: application)
                    actionButton(title: Language.isRTL() ? "رفض" : "Reject", action: "reject", tone: Color(hex: "#EF4444"), app: application)
                }

                if application.status == "approved" {
                    actionButton(title: Language.isRTL() ? "بدء التسليم" : "Start Handover", action: "start_handover", tone: .blue, app: application)
                    actionButton(title: Language.isRTL() ? "إلغاء المطابقة" : "Cancel Match", action: "cancel_handover", tone: .red, app: application)
                }

                if application.status == "handover" {
                    actionButton(title: Language.isRTL() ? "إلغاء التسليم" : "Cancel Handover", action: "cancel_handover", tone: .red, app: application)
                }

                if ["questions", "meet_and_greet", "home_check"].contains(application.status) {
                    actionButton(title: Language.isRTL() ? "إعادة للمراجعة" : "Back to Review", action: "start_review", tone: .indigo, app: application)
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.02), radius: 6, x: 0, y: 2)
    }

    private func actionButton(title: String, action: String, tone: Color, app: PPAdoptApplicationModel) -> some View {
        Button {
            selectedAppForAction = app
            pendingAction = action
            transitionReason = ""
            if action == "schedule_meet_and_greet" || action == "request_home_check" {
                structuredAction = action
                showingStructuredActionSheet = true
            } else {
                showingActionAlert = true
            }
        } label: {
            Text(title)
                .font(AdminType.captionBold)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(tone, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func openTimeline(for application: PPAdoptApplicationModel) {
        guard loadingTimelineApplicationID == nil else { return }
        loadingTimelineApplicationID = application.id
        Task {
            defer { loadingTimelineApplicationID = nil }
            do {
                let detail = try await store.loadApplicationDetail(id: application.id)
                timelineEvents = detail["events"] as? [[String: Any]] ?? []
                timelineApplicantName = application.applicantName
                showingTimelineSheet = true
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
    }

    private func openChat(for application: PPAdoptApplicationModel) {
        guard openingChatApplicationID == nil else { return }
        openingChatApplicationID = application.id
        Task {
            defer { openingChatApplicationID = nil }
            do {
                activeChatThread = try await store.createChatThread(for: application)
                showingChatSheet = true
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
    }

    private func localizedQuestionKey(_ key: String) -> String {
        switch key {
        case "householdType": return Language.isRTL() ? "نوع السكن" : "Housing"
        case "householdMembers": return Language.isRTL() ? "أفراد المنزل" : "Members"
        case "children": return Language.isRTL() ? "الأطفال" : "Children"
        case "existingPets": return Language.isRTL() ? "حيوانات أخرى" : "Pets"
        case "petExperience": return Language.isRTL() ? "الخبرة السابقة" : "Experience"
        case "dailyRoutine": return Language.isRTL() ? "الروتين اليومي" : "Routine"
        case "carePlan": return Language.isRTL() ? "خطة الرعاية" : "Care Plan"
        default: return key
        }
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 38))
                .foregroundStyle(Color.indigo.opacity(0.5))
                .padding(.top, 16)
            Text(Language.isRTL() ? "لا توجد طلبات تبني مسجلة بعد" : "No Applications Yet")
                .font(AdminType.calloutBold)
                .foregroundStyle(AdminSurface.primaryText)
            Text(Language.isRTL()
                 ? "ستظهر هنا جميع طلبات الأسر الراغبة في تبني هذا الأليف بمجرد تقديمها."
                 : "Applications submitted for this pet will appear here for review.")
                .font(AdminType.caption)
                .foregroundStyle(AdminSurface.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }
}

fileprivate extension Color {
    init(hex: String) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 206, 17, 85)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}


private struct PPAdoptProChatHost: UIViewControllerRepresentable {
    let thread: ChatThreadModel

    func makeUIViewController(context: Context) -> UINavigationController {
        let chat = PPUserMessagesViewController(chatThread: thread)
        return UINavigationController(rootViewController: chat)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}


private struct PPAdoptProApplicationActionSheet: View {
    let action: String
    let applicantName: String
    let onCancel: () -> Void
    let onSubmit: (String, [String: Any]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var mode = "in_person"
    @State private var proposedDate = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
    @State private var location = ""
    @State private var meetingLink = ""
    @State private var instructions = ""

    private var isMeeting: Bool { action == "schedule_meet_and_greet" }
    private var canSubmit: Bool {
        proposedDate > Date() &&
        (mode != "in_person" || !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) &&
        (action != "request_home_check" || instructions.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10) &&
        (mode != "video" || !meetingLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(applicantName)
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                    Picker(Language.isRTL() ? "الطريقة" : "Format", selection: $mode) {
                        Text(Language.isRTL() ? "حضوري" : "In person").tag("in_person")
                        if isMeeting {
                            Text(Language.isRTL() ? "مرئي" : "Video").tag("video")
                            Text(Language.isRTL() ? "هاتف" : "Phone").tag("phone")
                        } else {
                            Text(Language.isRTL() ? "عن بُعد" : "Virtual").tag("virtual")
                        }
                    }
                    .pickerStyle(.segmented)
                    DatePicker(
                        Language.isRTL() ? "الموعد المقترح" : "Proposed date and time",
                        selection: $proposedDate,
                        in: Date().addingTimeInterval(60)...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    if mode == "in_person" {
                        TextField(Language.isRTL() ? "الموقع أو العنوان" : "Location or address", text: $location)
                            .textFieldStyle(.roundedBorder)
                    }
                    if isMeeting && mode == "video" {
                        TextField(Language.isRTL() ? "رابط اللقاء" : "Meeting link", text: $meetingLink)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .textFieldStyle(.roundedBorder)
                    }
                    if !isMeeting {
                        TextEditor(text: $instructions)
                            .frame(minHeight: 110)
                            .padding(8)
                            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(Language.isRTL() ? "تعليمات واضحة لا تقل عن 10 أحرف." : "Clear instructions are required (at least 10 characters).")
                            .font(AdminType.caption)
                            .foregroundStyle(AdminSurface.secondaryText)
                    } else {
                        TextEditor(text: $note)
                            .frame(minHeight: 80)
                            .padding(8)
                            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(18)
            }
            .background(AdminSurface.background)
            .navigationTitle(isMeeting ? (Language.isRTL() ? "جدولة لقاء" : "Schedule Meet & Greet") : (Language.isRTL() ? "طلب فحص المنزل" : "Request Home Check"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Language.isRTL() ? "إلغاء" : "Cancel") { onCancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Language.isRTL() ? "إرسال" : "Send") {
                        let formatter = ISO8601DateFormatter()
                        if isMeeting {
                            var details: [String: Any] = [
                                "mode": mode,
                                "startsAt": formatter.string(from: proposedDate),
                                "message": note.trimmingCharacters(in: .whitespacesAndNewlines)
                            ]
                            if !location.isEmpty { details["location"] = location }
                            if !meetingLink.isEmpty { details["meetingLink"] = meetingLink }
                            onSubmit(note, ["meetingDetails": details])
                        } else {
                            var details: [String: Any] = [
                                "mode": mode,
                                "proposedAt": formatter.string(from: proposedDate),
                                "instructions": instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                            ]
                            if !location.isEmpty { details["location"] = location }
                            onSubmit(instructions, ["homeCheckDetails": details])
                        }
                        dismiss()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }
}


private struct PPAdoptProApplicationTimelineSheet: View {
    let applicantName: String
    let events: [[String: Any]]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(applicantName)
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if events.isEmpty {
                        VStack(spacing: 9) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 26))
                                .foregroundStyle(AdminSurface.secondaryText)
                            Text(Language.isRTL() ? "لا يوجد سجل بعد" : "No history yet")
                                .font(AdminType.calloutBold)
                                .foregroundStyle(AdminSurface.primaryText)
                            Text(Language.isRTL() ? "ستظهر هنا تحديثات الطلب." : "Application updates will appear here.")
                                .font(AdminType.caption)
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(28)
                    } else {
                        ForEach(Array(events.reversed().enumerated()), id: \.offset) { _, event in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(eventTitle(event))
                                        .font(AdminType.calloutBold)
                                        .foregroundStyle(AdminSurface.primaryText)
                                    Spacer()
                                    Text((event["afterStatus"] as? String ?? "").replacingOccurrences(of: "_", with: " "))
                                        .font(AdminType.caption2)
                                        .foregroundStyle(AdminSurface.secondaryText)
                                }
                                let detail = eventDetail(event)
                                if !detail.isEmpty {
                                    Text(detail)
                                        .font(AdminType.callout)
                                        .foregroundStyle(AdminSurface.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AdminSurface.hairline, lineWidth: 0.8))
                        }
                    }
                }
                .padding(16)
            }
            .background(AdminSurface.background)
            .navigationTitle(Language.isRTL() ? "سجل الطلب" : "Application History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Language.isRTL() ? "تم" : "Done") { dismiss() }
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    private func eventTitle(_ event: [String: Any]) -> String {
        switch event["type"] as? String ?? "" {
        case "questions_requested": return Language.isRTL() ? "طلب معلومات إضافية" : "Questions requested"
        case "questions_responded": return Language.isRTL() ? "تم استلام الإجابات" : "Answers received"
        case "meeting_scheduled": return Language.isRTL() ? "تم تحديد لقاء" : "Meet & greet scheduled"
        case "home_check_requested": return Language.isRTL() ? "طلب فحص المنزل" : "Home check requested"
        case "adoption_completed": return Language.isRTL() ? "اكتمل التبني" : "Adoption completed"
        default:
            let status = (event["afterStatus"] as? String ?? "").replacingOccurrences(of: "_", with: " ")
            return status.isEmpty ? (Language.isRTL() ? "تحديث الطلب" : "Application updated") : status.capitalized
        }
    }

    private func eventDetail(_ event: [String: Any]) -> String {
        let meeting = event["meetingDetails"] as? [String: Any] ?? [:]
        let home = event["homeCheckDetails"] as? [String: Any] ?? [:]
        return [
            event["message"] as? String ?? "",
            meeting["location"] as? String ?? "",
            meeting["meetingLink"] as? String ?? "",
            home["instructions"] as? String ?? "",
            home["location"] as? String ?? ""
        ]
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }
}


// MARK: - Authorized notification deep-link host

@objc(PPAdoptProApplicationRouteHostController)
public final class PPAdoptProApplicationRouteHostController: UIViewController {
    private let applicationID: String
    // A delayed push or retry may only resolve within the session that created this route.
    private let routeSession = PPOrgSession()
    @objc public var expectedListingID = ""
    @objc public var expectedOrganizationID = ""
    @objc public var openCaseChat = false
    private let activityIndicator = UIActivityIndicatorView(style: .large)
    private let messageLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private var isLoadingApplication = false

    @objc public init(applicationID: String) {
        self.applicationID = applicationID.trimmingCharacters(in: .whitespacesAndNewlines)
        super.init(nibName: nil, bundle: nil)
        self.title = Language.isRTL() ? "طلب التبني" : "Adoption application"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.systemGroupedBackground
        setupLoadingState()
        loadAuthorizedApplication()
    }

    private func setupLoadingState() {
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.startAnimating()
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.font = UIFont.preferredFont(forTextStyle: .body)
        messageLabel.textColor = .secondaryLabel
        messageLabel.text = Language.isRTL() ? "جارٍ تحميل طلب التبني بأمان…" : "Securely loading the adoption application…"
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.setTitle(Language.isRTL() ? "إعادة المحاولة" : "Try again", for: .normal)
        retryButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .headline)
        retryButton.isHidden = true
        retryButton.addTarget(self, action: #selector(retryLoading), for: .touchUpInside)
        view.addSubview(activityIndicator)
        view.addSubview(messageLabel)
        view.addSubview(retryButton)
        NSLayoutConstraint.activate([
            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            messageLabel.topAnchor.constraint(equalTo: activityIndicator.bottomAnchor, constant: 18),
            messageLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            messageLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            retryButton.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 18),
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
    }

    @objc private func retryLoading() {
        loadAuthorizedApplication()
    }

    private func loadAuthorizedApplication() {
        guard !isLoadingApplication, !applicationID.isEmpty else { return }
        isLoadingApplication = true
        retryButton.isHidden = true
        activityIndicator.startAnimating()
        messageLabel.text = Language.isRTL() ? "جارٍ تحميل طلب التبني بأمان…" : "Securely loading the adoption application…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            let requestingUID = PPProSessionCoordinator.shared().activeUID ?? ""
            let scope = self.routeSession
            do {
                try scope.check()
                guard !requestingUID.isEmpty else { throw NSError(domain: "PPAdoptProApplicationRoute", code: 1) }
                let response = try await PPAdoptProStore.shared.loadApplicationDetail(id: applicationID)
                guard PPProSessionCoordinator.shared().activeUID == requestingUID else {
                    throw NSError(domain: "PPAdoptProApplicationRoute", code: 1)
                }
                let application = response["item"] as? [String: Any] ?? [:]
                try scope.check()
                if application["organizationProtocol"] as? Int == 1 || !expectedOrganizationID.isEmpty {
                    let id = application.orgString("organizationId")
                    guard application["organizationProtocol"] as? Int == 1, !id.isEmpty,
                          expectedOrganizationID.isEmpty || expectedOrganizationID == id,
                          expectedListingID.isEmpty || expectedListingID == application.orgString("listingId"),
                          application.orgString("id") == applicationID,
                          response.orgString("accessRole") == "organization_operator" else { throw PPOrgError.unavailable }
                    PPAdoptProStore.shared.invalidateOrganizationScope()
                    let screen = PPOrganizationCaseView(applicationID: applicationID, organizationID: id,
                        expectedListingID: expectedListingID.isEmpty ? nil : expectedListingID,
                        openChat: openCaseChat, close: { [weak self] in self?.navigationController?.popViewController(animated: true) })
                    let host = UIHostingController(rootView: screen)
                    self.isLoadingApplication = false
                    self.activityIndicator.stopAnimating()
                    self.messageLabel.isHidden = true
                    self.addChild(host)
                    host.view.frame = self.view.bounds
                    host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    self.view.addSubview(host.view)
                    host.didMove(toParent: self)
                    return
                }
                let listingData = response["listing"] as? [String: Any] ?? [:]
                let listingID = (application["listingId"] as? String)
                    ?? (listingData["id"] as? String)
                    ?? (listingData["listingId"] as? String)
                    ?? ""
                guard !listingID.isEmpty,
                      let listing = PPAdoptListingModel(dict: listingData, documentID: listingID) else {
                    throw NSError(domain: "PPAdoptProApplicationRoute", code: 1)
                }
                await PPAdoptProStore.shared.refresh()
                try scope.check()
                guard PPProSessionCoordinator.shared().activeUID == requestingUID,
                      PPAdoptProStore.shared.applications.contains(where: { $0.id == applicationID }) else {
                    throw NSError(domain: "PPAdoptProApplicationRoute", code: 1)
                }
                self.isLoadingApplication = false
                self.activityIndicator.stopAnimating()
                let screen = PPAdoptProApplicationsView(listing: listing, focusedApplicationID: applicationID)
                let host = UIHostingController(rootView: screen)
                host.view.backgroundColor = UIColor.systemGroupedBackground
                self.addChild(host)
                host.view.translatesAutoresizingMaskIntoConstraints = false
                self.view.addSubview(host.view)
                NSLayoutConstraint.activate([
                    host.view.topAnchor.constraint(equalTo: self.view.topAnchor),
                    host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
                    host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
                    host.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
                ])
                host.didMove(toParent: self)
            } catch {
                self.isLoadingApplication = false
                self.activityIndicator.stopAnimating()
                self.messageLabel.text = Language.isRTL()
                    ? "تعذر فتح هذا الطلب. قد تكون صلاحية المراجعة قد تغيرت أو تم تحديث الطلب."
                    : "This application could not be opened. Your review access may have changed, or the application may have been updated."
                self.retryButton.isHidden = false
            }
        }
    }
}
