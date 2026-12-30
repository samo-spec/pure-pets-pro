//
//  PPAdoptGuidedEditor.swift
//  PurePetsPro
//

import SwiftUI

@MainActor
struct PPAdoptGuidedEditor: View {
    private typealias Page = PPAdoptEditorPage

    private enum DraftOperation: Hashable {
        case restore, save, discard
    }

    // The detail screen can refresh while this sheet is open. Keep the version
    // that was actually edited, along with its matching discard baseline.
    @State private var prior: PPAdoptListingModel?
    @State private var original: PPAdoptListingGuide
    @State private var guide: PPAdoptListingGuide
    @State private var page = Page.chapter(.pet)
    @State private var history: [Page] = []
    @State private var selectedPhoto: String?
    @State private var loadingPhotos = false
    @State private var validating = false
    @State private var showingExitPrompt = false
    @State private var draftOperation: DraftOperation? = .restore
    @State private var restoredDraft = false
    @State private var cleanupFailed = false
    @State private var failure: String?
    @State private var receipt: String?
    @State private var eligibleKinds: [PPAdoptMainKindOption] = []
    @State private var loadingKinds = false
    @State private var kindsError: String?
    @State private var showingBreedPicker = false
    @State private var session = PPOrgSession()
    @ObservedObject private var store = PPAdoptProStore.shared
    @FocusState private var focus: PPAdoptField?
    @AccessibilityFocusState private var readingTitle: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSize

    init(draft: PPAdoptListingDraft, prior: PPAdoptListingModel?) {
        _prior = State(initialValue: prior)
        let initial = PPAdoptListingGuide(draft: draft, prior: prior)
        _original = State(initialValue: initial)
        _guide = State(initialValue: initial)
    }

    private var busy: Bool { draftOperation != nil || loadingPhotos || page == .sending }
    private var correcting: Bool { history.last == .review }
    private var needsExitPrompt: Bool { page != .sent && (restoredDraft || guide != original) }
    private var draftKey: PPAdoptDraftStore.Key { .init(uid: session.uid, listingID: prior?.id) }
    private var large: Bool { typeSize.isAccessibilitySize }
    private var chapter: PPAdoptChapter? {
        if case .chapter(let current) = page { return current }
        return nil
    }
    private var pageTitle: String {
        switch page {
        case .chapter: adoptText(prior == nil ? "createTitle" : "edit")
        case .photos: adoptText("photos")
        case .sections: adoptText("sections")
        case .review: adoptText("beforeSubmit")
        case .sending, .sent: adoptText("adoption")
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !large || page.canResume { topBar }
                if let chapter, verticalSize != .compact, !large {
                    steps(current: chapter)
                }
                ScrollViewReader { proxy in
                    editorContent(proxy)
                }
            }
            .font(PPBrandFont.medium(19))
            .foregroundStyle(AdminSurface.primaryText)
            .background(AdminSurface.surface.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(adoptText("done")) { focus = nil }
                }
            }
        }
        .disabled(draftOperation != nil)
        .overlay {
            if let draftOperation {
                ProgressView(adoptText(draftOperation == .restore ? "openingDraft" : "updatingDraft"))
                    .padding(20)
                    .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .interactiveDismissDisabled(busy || needsExitPrompt)
        .background {
            if needsExitPrompt && !busy {
                PPAdoptDismissAttempt(onAttempt: requestExit)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAction(.escape) { requestExit() }
        .task(id: draftOperation) {
            if let draftOperation { await performDraftOperation(draftOperation) }
        }
        .task {
            await loadEligibleKinds()
        }
        .sheet(isPresented: $showingBreedPicker) {
            if let selectedKind {
                PPAdoptBreedPickerSheet(
                    kind: selectedKind,
                    selectedBreedId: guide.draft.breedId,
                    selectedBreedName: guide.draft.breed,
                    onSelect: { subKind in
                        guide.draft.breedId = subKind.id
                        guide.draft.breed = subKind.localizedName
                    },
                    onClear: {
                        guide.draft.breedId = 0
                        guide.draft.breed = ""
                    }
                )
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(.adoptionInk)
        .onChange(of: store.organizationEpoch) { _, _ in dismiss() }
        .task(id: page) {
            if page == .sending {
                await submit()
            } else {
                await Task.yield()
                guard !Task.isCancelled, draftOperation == nil, !validating, failure == nil else { return }
                readingTitle = true
            }
        }
    }

    private func editorContent(_ proxy: ScrollViewProxy) -> some View {
        let inlineAction = large || verticalSize == .compact
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if large { editorTitle }
                    pageContent
                    if inlineAction { bottomAction(proxy) }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
            .id(page)
            .task(id: page) {
                guard validating, let chapter, let issue = guide.issue(in: chapter) else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(issue.field, anchor: .center)
                UIAccessibility.post(notification: .announcement, argument: issue.message)
            }
            .scrollDismissesKeyboard(.interactively)
            .clipped()

            // Keep the viewport above the deck. Only the deck's surface extends under the home indicator.
            if !inlineAction && page != .photos && page != .sending {
                bottomAction(proxy)
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 22)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                    .frame(maxWidth: .infinity)
                    .background {
                        AdminSurface.surface
                            .ignoresSafeArea(.container, edges: .bottom)
                            .shadow(color: .black.opacity(0.05), radius: 10, y: -3)
                    }
            }
        }
    }

    private func requestExit() {
        guard !busy, !showingExitPrompt else { return }
        guard needsExitPrompt else { dismiss(); return }
        focus = nil
        showingExitPrompt = true
        PPAlertHelper.showThreeActionConfirmation(
            in: nil, title: adoptText("leave"), subtitle: adoptText("loseChanges"),
            primaryButton: adoptText("saveLater"), primaryStyle: .default,
            secondaryButton: adoptText("discard"), secondaryStyle: .destructive,
            tertiaryButton: adoptText("keepEditing"), tertiaryStyle: .cancel,
            primaryBlock: { finishPrompt(.save) },
            secondaryBlock: { finishPrompt(.discard) },
            tertiaryBlock: { finishPrompt(nil) }
        )
    }

    private func finishPrompt(_ operation: DraftOperation?) {
        guard showingExitPrompt else { return }
        showingExitPrompt = false
        draftOperation = operation
    }

    private func performDraftOperation(_ operation: DraftOperation) async {
        do {
            try session.check()
            switch operation {
            case .restore:
                if let saved = try await PPAdoptDraftStore.shared.read(draftKey) {
                    try session.check()
                    let restored = try await saved.restore(over: original, prior: prior)
                    try session.check()
                    if prior == nil, store.listings.contains(where: { $0.id == restored.draft.id }) {
                        throw PPAdoptEditorDraft.DraftError.stale
                    }
                    guide = restored
                    restoredDraft = true
                    history = saved.history
                    page = saved.page
                    if let index = saved.selectedPhotoIndex, restored.photos.indices.contains(index) {
                        selectedPhoto = restored.photos[index].id
                    }
                    syncSelectedKindFromCatalog()
                }
                draftOperation = nil
                readingTitle = true
            case .save:
                let snapshot = try PPAdoptEditorDraft(guide: guide, version: prior?.version, page: page,
                                                      history: history, selectedPhoto: selectedPhoto)
                try await PPAdoptDraftStore.shared.save(snapshot, for: draftKey)
                try session.check()
                dismiss()
            case .discard:
                if restoredDraft { try await PPAdoptDraftStore.shared.remove(draftKey) }
                try session.check()
                dismiss()
            }
        } catch {
            guard !Task.isCancelled else { return }
            draftOperation = nil
            guard session.current else { dismiss(); return }
            switch operation {
            case .restore:
                let stale = (error as? PPAdoptEditorDraft.DraftError) == .stale
                await PPAlertHelper
                    .showWarning(in: nil, title: adoptText("draftNotOpened"),
                                          subtitle: adoptText(stale ? "draftOutdated" : "draftReadError"))
            case .save, .discard:
                await PPAlertHelper.showError(in: nil,
                                        title: adoptText(operation == .save ? "draftSaveError" : "draftDiscardError"),
                                        subtitle: adoptText("draftStillOpen"))
            }
        }
    }

    private var editorTitle: some View {
        VStack(spacing: 2) {
            Text(pageTitle).font(PPBrandFont.bold(20, relativeTo: .headline))
            if restoredDraft && page.canResume {
                Text(adoptText("localDraft"))
                    .font(PPBrandFont.medium(15, relativeTo: .caption))
                    .foregroundStyle(AdminSurface.secondaryText)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($readingTitle)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            if page.canResume {
                PPAdoptTopButton(symbol: history.isEmpty ? "xmark" : "chevron.backward",
                                 label: adoptText(history.isEmpty ? "close" : "back")) {
                    if history.isEmpty { requestExit() } else { back() }
                }
            }
            if large { Spacer() } else { editorTitle }
            if chapter != nil {
                PPAdoptTopButton(symbol: "checklist", label: adoptText("sections")) { go(.sections) }
            } else if page == .photos {
                PPAdoptTopButton(symbol: "checkmark", label: adoptText("done")) { back() }
            } else if !large && (page == .sections || page == .review) {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
        }
        .disabled(busy)
        .frame(minHeight: 44)
        .padding(.horizontal, 22)
        .padding(.vertical, verticalSize == .compact ? 4 : 8)
    }

    private func steps(current: PPAdoptChapter) -> some View {
        HStack(spacing: 6) {
            ForEach(PPAdoptChapter.allCases) { step in
                let active = current == step
                Button {
                    guard !active else { return }
                    if correcting {
                        show(.chapter(step))
                    } else {
                        history = PPAdoptChapter.allCases.prefix(step.rawValue).map { .chapter($0) }
                        show(.chapter(step))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule()
                            .fill(step.rawValue <= current.rawValue ? Color.adoptionInk : AdminSurface.hairline)
                            .opacity(step.rawValue < current.rawValue ? 0.6 : 1)
                            .frame(height: 4)
                        Text(step.shortTitle)
                            .font(active ? PPBrandFont.bold(16, relativeTo: .subheadline) : PPBrandFont.medium(16, relativeTo: .subheadline))
                            .foregroundStyle(active ? Color.adoptionInk : AdminSurface.secondaryText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(step.title)
                .accessibilityValue(String(format: adoptText("stepOfFour"), step.rawValue + 1))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .padding(.horizontal, 22)
        .padding(.top, 8)
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .chapter(let chapter):
            heading(chapter)
            switch chapter {
            case .pet: petFields
            case .care: careFields
            case .home: homeFields
            case .place: locationFields
            }
        case .photos:
            Text(adoptText("chooseCover")).font(PPBrandFont.bold(29, relativeTo: .title))
            Text(adoptText("firstPhoto")).foregroundStyle(AdminSurface.secondaryText)
            photos(expanded: true)
            hint("photoPrivacy", symbol: "photo.stack")
        case .sections:
            sections
        case .review:
            review
        case .sending, .sent:
            submissionState
        }
    }

    private func heading(_ chapter: PPAdoptChapter) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                if large || verticalSize == .compact {
                    Text(String(format: adoptText("stepOfFour"), chapter.rawValue + 1))
                        .font(PPBrandFont.bold(16, relativeTo: .footnote))
                        .foregroundStyle(Color.adoptionInk)
                }
                Text(chapter.heading)
                    .font(PPBrandFont.bold(30, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                if chapter == .pet || chapter == .care {
                    Text(adoptText(chapter == .pet ? "intro" : "careIntro"))
                        .font(PPBrandFont.medium(18, relativeTo: .subheadline))
                        .foregroundStyle(AdminSurface.secondaryText)
                }
            }
            if chapter == .pet && !large {
                Spacer(minLength: 0)
                PPAdoptHeartTrail()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func go(_ destination: Page) {
        guard !busy, destination != page else { return }
        if page == .sections && destination != .photos {
            let caller = history.popLast()
            if history.last == .review && destination == .review {
                _ = history.popLast()
            } else if destination == .review, let caller {
                history.append(caller)
            } else if history.last != .review, case .chapter(let target) = destination {
                history = PPAdoptChapter.allCases.prefix(target.rawValue).map { .chapter($0) }
            }
        } else {
            history.append(page)
        }
        show(destination)
    }

    private func back() {
        guard !busy, let destination = history.popLast() else { return }
        show(destination)
    }

    private func show(_ destination: Page) {
        focus = nil
        validating = false
        readingTitle = false
        failure = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            page = destination
        }
    }

    private func openPhotos(_ id: String?) {
        selectedPhoto = id
        go(.photos)
    }

    private func photos(expanded: Bool) -> some View {
        PPAdoptListingPhotos(photos: $guide.photos, loading: $loadingPhotos, expanded: expanded,
                             open: { openPhotos($0) }, selectedID: $selectedPhoto)
    }

    private var nextTitle: String {
        switch page {
        case .chapter(let chapter):
            if correcting { return adoptText("backReview") }
            switch chapter {
            case .pet: return adoptText("nextCare")
            case .care: return adoptText("nextHome")
            case .home: return adoptText("nextPlace")
            case .place: return adoptText("review")
            }
        case .sections: return adoptText("review")
        case .review:
            if guide.firstIssue != nil { return adoptText("fixMissing") }
            if failure != nil { return adoptText("retry") }
            return adoptText(prior == nil ? "submit" : "save")
        case .sent: return adoptText(prior == nil ? "returnDesk" : "done")
        case .photos, .sending: return ""
        }
    }

    @ViewBuilder private func bottomAction(_ proxy: ScrollViewProxy) -> some View {
        if page != .photos && page != .sending {
            VStack(spacing: 9) {
                if page == .review && guide.firstIssue == nil {
                    Text(adoptText("moderation"))
                        .font(PPBrandFont.medium(16, relativeTo: .footnote))
                        .foregroundStyle(AdminSurface.secondaryText)
                        .multilineTextAlignment(.center)
                }
                PPAdoptAction(title: nextTitle, symbol: page == .review && guide.firstIssue == nil ? "paperplane" : "arrow.forward") {
                    advance(proxy)
                }
                .disabled(busy)
                .accessibilityIdentifier("adoption.guide.primary")
            }
        }
    }

    private func advance(_ proxy: ScrollViewProxy) {
        guard !busy else { return }
        focus = nil
        switch page {
        case .chapter(let chapter):
            if let issue = guide.issue(in: chapter) {
                validating = true
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    proxy.scrollTo(issue.field, anchor: .center)
                }
                UIAccessibility.post(notification: .announcement, argument: issue.message)
            } else if correcting { back() }
            else if let next = PPAdoptChapter(rawValue: chapter.rawValue + 1) { go(.chapter(next)) }
            else { go(.review) }
        case .sections: go(.review)
        case .review:
            if let issue = guide.firstIssue {
                go(.chapter(issue.chapter))
                validating = true
            } else {
                show(.sending)
            }
        case .sent: dismiss()
        case .photos, .sending: break
        }
    }

    private func submit() async {
        guard page == .sending, guide.firstIssue == nil else { return }
        guard session.current else {
            show(.review)
            failure = adoptText("unavailable")
            return
        }
        let draft = guide.submission()
        let images = guide.photos.compactMap(\.data)
        let success: Bool
        if let prior {
            success = await store.updateListing(id: prior.id, draft: draft, expectedVersion: prior.version, mediaData: images)
        } else {
            success = await store.createListing(draft: draft, mediaData: images)
        }
        // Once the server accepts a listing, never send it again to retry local cleanup.
        if success && restoredDraft {
            do {
                try await PPAdoptDraftStore.shared.remove(draftKey)
                restoredDraft = false
            } catch {
                cleanupFailed = true
            }
        }
        guard !Task.isCancelled else { return }
        guard session.current else {
            show(.review)
            failure = adoptText("unavailable")
            return
        }
        if success {
            receipt = store.successMessage ?? adoptText(prior == nil ? "submitted" : "saved")
            if store.errorMessage == nil { store.clearMessages() }
            show(.sent)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            let message = store.errorMessage ?? adoptText("tryAgain")
            store.clearMessages()
            show(.review)
            failure = message
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }
}

// SwiftUI can prevent an interactive dismissal but doesn't expose its attempt.
// Observe only this edited sheet, leaving clean sheets and nested photo pickers alone.
private struct PPAdoptDismissAttempt: UIViewControllerRepresentable {
    let onAttempt: () -> Void

    func makeUIViewController(context: Context) -> Observer { Observer() }

    func updateUIViewController(_ observer: Observer, context: Context) {
        observer.onAttempt = onAttempt
        // SwiftUI can update its presentation delegate at the end of this transaction.
        DispatchQueue.main.async { observer.attach() }
    }

    static func dismantleUIViewController(_ observer: Observer, coordinator: ()) {
        observer.onAttempt = nil
        observer.detach()
    }

    final class Observer: UIViewController, UIAdaptivePresentationControllerDelegate {
        var onAttempt: (() -> Void)?
        private weak var presentation: UIPresentationController?
        private weak var previousDelegate: (any UIAdaptivePresentationControllerDelegate)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attach()
        }

        func attach() {
            guard onAttempt != nil, viewIfLoaded?.window != nil else { return }
            var ancestor = parent
            while let host = ancestor {
                if host.presentingViewController != nil, let controller = host.presentationController,
                   controller.presentedViewController === host {
                    if presentation !== controller { detach() }
                    if controller.delegate !== self {
                        previousDelegate = controller.delegate
                        presentation = controller
                        controller.delegate = self
                    }
                    return
                }
                ancestor = host.parent
            }
        }

        func detach() {
            if presentation?.delegate === self { presentation?.delegate = previousDelegate }
            presentation = nil
            previousDelegate = nil
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            false
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            onAttempt?()
        }
    }
}

// MARK: - Chapters

private extension PPAdoptGuidedEditor {
    @ViewBuilder
    func input<Content: View>(_ field: PPAdoptField, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
            if validating, let chapter, let issue = guide.issue(in: chapter), issue.field == field {
                Label(issue.message, systemImage: "exclamationmark.circle")
                    .font(PPBrandFont.bold(16, relativeTo: .footnote))
                    .foregroundStyle(Color.adoptionInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .id(field)
    }

    func caption(_ key: String, required: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(adoptText(key))
            if required {
                Text(verbatim: "*").foregroundStyle(Color.adoptionInk)
                    .accessibilityLabel(adoptText("required"))
            }
        }
        .font(PPBrandFont.bold(18, relativeTo: .subheadline))
        .accessibilityElement(children: .combine)
    }

    func field(_ id: PPAdoptField, _ key: String, _ text: Binding<String>, required: Bool = false,
               lines: Int = 1, hint: String? = nil) -> some View {
        input(id) {
            caption(key, required: required)
            TextField(adoptText(key + "Hint"), text: text, axis: lines == 1 ? .horizontal : .vertical)
                .lineLimit(lines...max(lines, lines == 1 ? 1 : 10))
                .focused($focus, equals: id)
                .font(PPBrandFont.medium(19))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(focus == id ? Color.adoptionInk : AdminSurface.hairline, lineWidth: focus == id ? 1.5 : 1)
                }
                .accessibilityLabel(adoptText(key))
                .accessibilityHint(required ? adoptText("required") : "")
                .accessibilityIdentifier("adoption.input." + key)
            if let hint {
                Text(adoptText(hint))
                    .font(PPBrandFont.medium(16, relativeTo: .footnote))
                    .foregroundStyle(AdminSurface.secondaryText)
            }
        }
    }

    var selectedKind: PPAdoptMainKindOption? {
        eligibleKinds.first { $0.id == guide.draft.categoryId }
    }

    func loadEligibleKinds(force: Bool = false) async {
        guard !loadingKinds else { return }
        loadingKinds = true
        kindsError = nil
        defer { loadingKinds = false }
        do {
            let kinds = try await store.fetchEligibleAdoptionKinds(forceRefresh: force)
            guard !Task.isCancelled else { return }
            eligibleKinds = kinds
            syncSelectedKindFromCatalog()
        } catch {
            guard !Task.isCancelled else { return }
            kindsError = adoptText("kindsLoadError")
        }
    }

    func syncSelectedKindFromCatalog() {
        guard !eligibleKinds.isEmpty else { return }
        let untouched = !restoredDraft && guide == original
        var updated = guide

        if updated.draft.categoryId > 0,
           let match = eligibleKinds.first(where: { $0.id == updated.draft.categoryId }) {
            updated.draft.categoryName = match.localizedName
            updated.draft.species = match.derivedSpecies
            if updated.draft.breedId > 0,
               let sub = match.subKinds.first(where: { $0.id == updated.draft.breedId }) {
                updated.draft.breed = sub.localizedName
            } else if updated.draft.breedId == 0 {
                let trimmedBreed = updated.draft.breed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedBreed.isEmpty,
                   let sub = match.subKinds.first(where: {
                       $0.nameAr.caseInsensitiveCompare(trimmedBreed) == .orderedSame ||
                       $0.nameEn.caseInsensitiveCompare(trimmedBreed) == .orderedSame
                   }) {
                    updated.draft.breedId = sub.id
                    updated.draft.breed = sub.localizedName
                }
            }
        } else if updated.draft.categoryId <= 0 && updated.draft.species != .all,
                  let match = eligibleKinds.first(where: { $0.derivedSpecies == updated.draft.species }) {
            updated.draft.categoryId = match.id
            updated.draft.categoryName = match.localizedName
            let trimmedBreed = updated.draft.breed.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedBreed.isEmpty,
               let sub = match.subKinds.first(where: {
                   $0.nameAr.caseInsensitiveCompare(trimmedBreed) == .orderedSame ||
                   $0.nameEn.caseInsensitiveCompare(trimmedBreed) == .orderedSame
               }) {
                updated.draft.breedId = sub.id
                updated.draft.breed = sub.localizedName
            }
        }

        guide = updated
        if untouched {
            original = updated
        }
    }

    @ViewBuilder var petFields: some View {
        input(.photos) {
            photos(expanded: false)
            if guide.photos.isEmpty && prior?.mediaURLs.isEmpty == false && prior?.mediaAssetIDs.isEmpty == true {
                hint("replaceLegacy", symbol: "photo")
            }
        }
        field(.title, "name", $guide.draft.title, required: true)
        input(.species) {
            caption("species", required: true)
            if loadingKinds && eligibleKinds.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().tint(.adoptionInk)
                    Text(adoptText("loadingKinds"))
                        .font(PPBrandFont.medium(17, relativeTo: .callout))
                        .foregroundStyle(AdminSurface.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
                .padding(.horizontal, 14)
                .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
            } else if eligibleKinds.isEmpty {
                HStack(spacing: 12) {
                    Label(kindsError ?? adoptText("kindsEmpty"), systemImage: "exclamationmark.circle")
                        .font(PPBrandFont.medium(16, relativeTo: .callout))
                        .foregroundStyle(AdminSurface.secondaryText)
                    Spacer(minLength: 8)
                    Button(adoptText("retry")) {
                        Task { await loadEligibleKinds(force: true) }
                    }
                    .font(PPBrandFont.bold(16, relativeTo: .callout))
                    .foregroundStyle(Color.adoptionInk)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
            } else {
                let columns = large ? 1 : (typeSize >= .xxLarge ? 2 : 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(eligibleKinds) { kind in
                        kindButton(kind)
                    }
                }
            }
        }
        breedField
        input(.gender) {
            caption("gender", required: true)
            choices(["male", "female"], selected: guide.draft.gender, title: { adoptText($0) }) {
                guide.draft.gender = $0
            }
        }
        field(.age, "age", $guide.age, required: true, hint: "ageRange")
            .keyboardType(.numberPad)
        field(.story, "story", $guide.draft.descriptionText, required: true, lines: 3, hint: "minTen")
        if guide.hasSeparateStory {
            field(.additionalStory, "additionalStory", $guide.draft.story, lines: 3)
        }
    }

    @ViewBuilder var breedField: some View {
        if let kind = selectedKind, kind.subKinds.isEmpty {
            field(.breed, "breed", Binding(
                get: { guide.draft.breed },
                set: {
                    guide.draft.breed = $0
                    guide.draft.breedId = 0
                }
            ))
        } else {
            input(.breed) {
                caption("breed")
                let hasSelection = !guide.draft.breed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let placeholder = selectedKind == nil ? adoptText("selectSpeciesFirst") : adoptText("chooseBreed")
                Button {
                    focus = nil
                    if selectedKind != nil {
                        showingBreedPicker = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Text(hasSelection ? guide.draft.breed : placeholder)
                            .font(PPBrandFont.medium(19))
                            .foregroundStyle(hasSelection ? AdminSurface.primaryText : AdminSurface.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote)
                            .foregroundStyle(selectedKind == nil ? AdminSurface.secondaryText.opacity(0.6) : Color.adoptionInk)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(AdminSurface.hairline, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selectedKind == nil)
                .accessibilityLabel(adoptText("breed"))
                .accessibilityValue(hasSelection ? guide.draft.breed : placeholder)
                .accessibilityIdentifier("adoption.input.breed")
            }
        }
    }

    func kindButton(_ kind: PPAdoptMainKindOption) -> some View {
        let selected = kind.id == guide.draft.categoryId
        return Button {
            let changed = guide.draft.categoryId != kind.id
            guide.draft.categoryId = kind.id
            guide.draft.categoryName = kind.localizedName
            guide.draft.species = kind.derivedSpecies
            if changed {
                let breedStillValid = guide.draft.breedId > 0 && kind.subKinds.contains { $0.id == guide.draft.breedId }
                if !breedStillValid {
                    guide.draft.breedId = 0
                    guide.draft.breed = ""
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: kind.symbol).font(.title3)
                Text(kind.localizedName)
                    .font(PPBrandFont.bold(17, relativeTo: .callout))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 70)
            .foregroundStyle(selected ? Color.adoptionInk : AdminSurface.secondaryText)
            .background(selected ? Color.adoptionInk.opacity(0.09) : AdminSurface.surface,
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.adoptionInk : AdminSurface.hairline)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15, weight: .bold))
                        .padding(5).foregroundStyle(Color.adoptionInk)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.localizedName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    func choices<Value: Hashable>(_ values: [Value], selected: Value?,
                                  title: @escaping (Value) -> String,
                                  select: @escaping (Value) -> Void) -> some View {
        let stack = large || typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        return stack {
            ForEach(values, id: \.self) { value in
                let active = selected == value
                Button { select(value) } label: {
                    Text(title(value))
                        .font(active ? PPBrandFont.bold(17) : PPBrandFont.medium(17))
                        .foregroundStyle(active ? AdminSurface.primaryText : AdminSurface.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(active ? AdminSurface.surface : .clear, in: RoundedRectangle(cornerRadius: 11))
                        .overlay {
                            if active {
                                RoundedRectangle(cornerRadius: 11).stroke(AdminSurface.hairline)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AdminSurface.primaryText.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder var careFields: some View {
        VStack(spacing: 0) {
            ForEach(PPAdoptCareFact.allCases, id: \.self) { fact in
                VStack(alignment: .leading, spacing: 10) {
                    Label(fact.title, systemImage: fact.symbol)
                        .font(PPBrandFont.bold(19))
                    choices(PPAdoptCareAnswer.allCases, selected: guide.answers[fact], title: { $0.title }) { value in
                        guide.answers[fact] = guide.answers[fact] == value ? nil : value
                        if guide.careSummary.isEmpty { guide.includeAnswers = false }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(fact.title)
                }
                .padding(.vertical, 13)
                Divider()
            }
        }
        field(.notes, "notes", $guide.draft.medicalNotes, lines: 2)
        if !guide.careSummary.isEmpty {
            Toggle(isOn: $guide.includeAnswers) {
                Text(adoptText("include")).font(PPBrandFont.bold(18))
            }
            .toggleStyle(.switch)
            if guide.includeAnswers {
                Text(guide.careSummary)
                    .font(PPBrandFont.medium(17))
                    .foregroundStyle(AdminSurface.secondaryText)
            }
        }
        hint("carePrivacy", symbol: "info.circle")
    }

    @ViewBuilder var homeFields: some View {
        field(.reason, "reason", $guide.draft.adoptionReason, required: true, lines: 2, hint: "minTen")
        field(.requirements, "requirements", $guide.draft.requirementsText, lines: 2, hint: "conditions")
        VStack(alignment: .leading, spacing: 0) {
            Label(adoptText("compatibility"), systemImage: "house")
                .font(PPBrandFont.bold(23, relativeTo: .title3))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 10)
            ForEach(PPAdoptHousehold.allCases, id: \.self) { item in
                household(item)
                Divider()
            }
        }
    }

    func household(_ item: PPAdoptHousehold) -> some View {
        let keyPath = item.field
        let value = guide.draft[keyPath: keyPath]
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return Menu {
            ForEach(item.options, id: \.self) { option in
                Button {
                    guide.draft[keyPath: keyPath] = option
                } label: {
                    if option == value {
                        Label(item.label(option), systemImage: "checkmark")
                    } else {
                        Text(item.label(option))
                    }
                }
            }
        } label: {
            layout {
                Label(item.title, systemImage: item.symbol)
                    .foregroundStyle(AdminSurface.primaryText)
                if !large { Spacer(minLength: 4) }
                HStack(spacing: 6) {
                    Text(item.label(value)).font(PPBrandFont.bold(18))
                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                }
                .foregroundStyle(Color.adoptionInk)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(item.title)
        .accessibilityValue(item.label(value))
    }

    @ViewBuilder var locationFields: some View {
        Label(guide.location.isEmpty ? adoptText("approximate") : guide.location, systemImage: "mappin.and.ellipse")
            .font(PPBrandFont.bold(22, relativeTo: .title3))
            .foregroundStyle(Color.adoptionInk)
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.adoptionInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) :
            AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            field(.country, "country", $guide.draft.countryCode, required: true)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .frame(maxWidth: large ? .infinity : 128)
            field(.city, "city", $guide.draft.city)
        }
        field(.district, "district", $guide.draft.district)
        hint("privacy", symbol: "lock")
    }

    func hint(_ key: String, symbol: String) -> some View {
        Label(adoptText(key), systemImage: symbol)
            .font(PPBrandFont.medium(17, relativeTo: .footnote))
            .foregroundStyle(AdminSurface.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 15))
    }
}

// MARK: - Section shortcuts and final review

private extension PPAdoptGuidedEditor {
    @ViewBuilder var sections: some View {
        identity(largePhoto: false)
        VStack(spacing: 0) {
            row("photo.stack", adoptText("photos"), String(format: adoptText("photoCount"), guide.photos.count)) {
                openPhotos(guide.photos.first?.id)
            }
            ForEach(PPAdoptChapter.allCases) { step in
                row(step.icon, step.title, guide.summary(step)) { go(.chapter(step)) }
            }
        }
    }

    @ViewBuilder var review: some View {
        if let failure {
            notice(adoptText("failed"), message: failure, allowSave: needsExitPrompt && session.current)
        }
        if let issue = guide.firstIssue {
            notice(adoptText("missing"), message: issue.message)
        }
        identity(largePhoto: true)
        VStack(spacing: 0) {
            Divider()
            row("pawprint", adoptText("profileStory"),
                [guide.draft.breed, guide.draft.descriptionText, guide.hasSeparateStory ? guide.draft.story : ""]
                    .filter { !$0.isEmpty }.joined(separator: "\n")) {
                go(.chapter(.pet))
            }
            row("heart", adoptText("reasonTitle"), guide.draft.adoptionReason) { go(.chapter(.home)) }
            row("house", adoptText("home"), guide.homeSummary) { go(.chapter(.home)) }
            row("heart.text.square", adoptText("notes"), guide.summary(.care)) { go(.chapter(.care)) }
            row("mappin.and.ellipse", adoptText("place"),
                [guide.location, guide.country].filter { !$0.isEmpty }.joined(separator: " · ")) {
                go(.chapter(.place))
            }
        }
        hint("privacy", symbol: "lock")
    }

    func notice(_ title: String, message: String, allowSave: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: "exclamationmark.circle").font(PPBrandFont.bold(19))
                Text(message).font(PPBrandFont.medium(17))
            }
            .accessibilityElement(children: .combine)
            if allowSave {
                Button {
                    guard !busy, !showingExitPrompt else { return }
                    draftOperation = .save
                } label: {
                    Label(adoptText("saveLater"), systemImage: "tray.and.arrow.down")
                        .font(PPBrandFont.bold(18, relativeTo: .body))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .foregroundStyle(Color.adoptionInk)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.adoptionInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    func identity(largePhoto: Bool) -> some View {
        let side: CGFloat = largePhoto ? 116 : 64
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Button { openPhotos(guide.photos.first?.id) } label: {
                PPAdoptPortrait(photo: guide.photos.first, radius: largePhoto ? 22 : 16)
                    .frame(width: side, height: side)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.caption).padding(6).foregroundStyle(.white)
                            .background(.black.opacity(0.6), in: Circle()).padding(5)
                    }
            }
            .accessibilityLabel(adoptText("managePhotos"))
            .accessibilityValue(String(format: adoptText("photoCount"), guide.photos.count))
            VStack(alignment: .leading, spacing: 4) {
                if largePhoto {
                    Text(adoptText("preview")).foregroundStyle(Color.adoptionInk)
                        .font(PPBrandFont.bold(16, relativeTo: .caption))
                }
                Text(guide.name)
                    .font(PPBrandFont.bold(28, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                if !guide.traits.isEmpty {
                    Text(guide.traits).foregroundStyle(AdminSurface.secondaryText)
                }
                if largePhoto && !guide.location.isEmpty {
                    Label(guide.location, systemImage: "mappin.and.ellipse")
                        .foregroundStyle(Color.adoptionInk)
                }
            }
            .font(PPBrandFont.medium(17))
        }
        .buttonStyle(.plain)
    }

    func row(_ symbol: String, _ title: String, _ details: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 13) {
                    Image(systemName: symbol).frame(width: 24).foregroundStyle(Color.adoptionInk)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(PPBrandFont.bold(20))
                        if !details.isEmpty {
                            Text(details).font(PPBrandFont.medium(17))
                                .foregroundStyle(AdminSurface.secondaryText)
                                .lineLimit(page == .sections && !large ? 2 : nil)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: page == .review ? "pencil" : "chevron.forward")
                        .font(.callout)
                        .foregroundStyle(AdminSurface.secondaryText)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider()
        }
    }

    var submissionState: some View {
        VStack(spacing: 18) {
            PPAdoptPortrait(photo: guide.photos.first, radius: 42)
                .frame(width: 155, height: 155)
                .rotationEffect(.degrees(-5))
                .padding(.top, 48)
            if page == .sending {
                ProgressView().controlSize(.large).tint(.adoptionInk)
                Text(adoptText("sending")).font(PPBrandFont.bold(27, relativeTo: .title2))
                Text(adoptText("wait")).foregroundStyle(AdminSurface.secondaryText)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40)).foregroundStyle(Color.adoptionInk)
                Text(receipt ?? adoptText("submitted")).font(PPBrandFont.bold(28, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                Text(adoptText("track")).foregroundStyle(AdminSurface.secondaryText)
                if cleanupFailed {
                    Text(adoptText("draftCleanupError")).foregroundStyle(AdminSurface.secondaryText)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct PPAdoptBreedPickerSheet: View {
    let kind: PPAdoptMainKindOption
    let selectedBreedId: Int
    let selectedBreedName: String
    let onSelect: (PPAdoptSubKindOption) -> Void
    let onClear: () -> Void

    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    private var filteredSubKinds: [PPAdoptSubKindOption] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return kind.subKinds }
        return kind.subKinds.filter {
            $0.nameAr.localizedCaseInsensitiveContains(query) ||
            $0.nameEn.localizedCaseInsensitiveContains(query)
        }
    }

    private var hasSelection: Bool {
        selectedBreedId > 0 || !selectedBreedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(AdminSurface.secondaryText)
                    TextField(adoptText("searchBreed"), text: $searchText)
                        .font(PPBrandFont.medium(18))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 12)

                if filteredSubKinds.isEmpty {
                    ContentUnavailableView {
                        Label(adoptText("noMatchingBreeds"), systemImage: "pawprint")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        if hasSelection {
                            Button(role: .destructive) {
                                onClear()
                                dismiss()
                            } label: {
                                Label(adoptText("clearBreed"), systemImage: "xmark.circle")
                                    .font(PPBrandFont.medium(17))
                            }
                        }
                        ForEach(filteredSubKinds) { subKind in
                            let isSelected = (selectedBreedId > 0 && subKind.id == selectedBreedId)
                                || (selectedBreedId == 0 && subKind.localizedName.caseInsensitiveCompare(selectedBreedName) == .orderedSame)
                            Button {
                                onSelect(subKind)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Text(subKind.localizedName)
                                        .font(isSelected ? PPBrandFont.bold(18) : PPBrandFont.medium(18))
                                        .foregroundStyle(isSelected ? Color.adoptionInk : AdminSurface.primaryText)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(Color.adoptionInk)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(AdminSurface.surface.ignoresSafeArea())
            .navigationTitle(adoptText("breed"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AdminSurface.primaryText)
                    }
                    .accessibilityLabel(adoptText("close"))
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(.adoptionInk)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct PPAdoptHeartTrail: View {
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 5, y: 37))
                path.addCurve(to: CGPoint(x: 22, y: 28), control1: CGPoint(x: -3, y: 20), control2: CGPoint(x: 22, y: 19))
                path.addCurve(to: CGPoint(x: 16, y: 25), control1: CGPoint(x: 22, y: 36), control2: CGPoint(x: 10, y: 32))
                path.addCurve(to: CGPoint(x: 55, y: 19), control1: CGPoint(x: 23, y: 14), control2: CGPoint(x: 37, y: 25))
            }
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 4]))
            Image(systemName: "heart.fill").font(.system(size: 27)).rotationEffect(.degrees(-9))
                .position(x: 62, y: 16)
            Path { path in
                for x: CGFloat in [54, 63, 72] {
                    path.move(to: CGPoint(x: x, y: 34))
                    path.addLine(to: CGPoint(x: x + (x - 63) * 0.42, y: x == 63 ? 41 : 39))
                }
            }.stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .frame(width: 82, height: 45)
        .environment(\.layoutDirection, .leftToRight)
        .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
        .foregroundStyle(Color.adoptionInk)
        .accessibilityHidden(true)
    }
}
