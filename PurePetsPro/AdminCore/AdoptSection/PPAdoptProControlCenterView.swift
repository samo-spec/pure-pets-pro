//
//  PPAdoptProControlCenterView.swift
//  PurePetsPro
//

import SwiftUI

@MainActor
public struct PPAdoptProControlCenterView: View {
    private let close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var presented
    @StateObject private var store = PPAdoptProStore.shared
    @State private var showingCreateSheet = false
    @State private var selectedForDetail: PPAdoptListingModel?
    @State private var showingFilters = false
    @FocusState private var searching: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    public init() { close = nil }
    init(close: (() -> Void)?) { self.close = close }

    private var firstListing: Bool {
        store.listings.isEmpty && !store.isLoading && !store.overviewStats.isEmpty && store.errorMessage == nil
    }
    private var inlineAction: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }
    private var filtered: Bool { !store.statusFilter.isEmpty || !store.speciesFilter.isEmpty }

    public var body: some View {
        NavigationStack {
            GeometryReader { area in
                ScrollView {
                    if store.listings.isEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            title
                            Spacer(minLength: 0)
                            initialState
                            Spacer(minLength: 0)
                            if firstListing && inlineAction { firstAction }
                        }
                        .frame(minHeight: max(0, area.size.height - 36))
                        .frame(maxWidth: 640)
                        .padding(.vertical, 18)
                        .padding(.horizontal, 22)
                        .frame(maxWidth: .infinity)
                    } else {
                        desk
                            .frame(maxWidth: 720)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 18)
                            .frame(maxWidth: .infinity)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await store.refresh() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if firstListing && !inlineAction {
                    firstAction.frame(maxWidth: 640)
                        .padding(.horizontal, 22).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(AdminSurface.surface)
                }
            }
            .background(AdminSurface.surface.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingCreateSheet) { PPAdoptProEditSheet(mode: .create) }
            .sheet(item: $selectedForDetail) { PPAdoptProDetailView(listing: $0) }
            .sheet(isPresented: $showingFilters) { PPAdoptFilters(store: store) }
        }
        .font(PPBrandFont.medium(19))
        .foregroundStyle(AdminSurface.primaryText)
        .tint(.adoptionInk)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear { store.start() }
        .onChange(of: store.organizationEpoch) { _, _ in
            showingCreateSheet = false
            showingFilters = false
            selectedForDetail = nil
        }
    }

    private var title: some View {
        HStack(spacing: 8) {
            if close != nil || presented {
                PPAdoptTopButton(symbol: close == nil ? "xmark" : "chevron.backward",
                                 label: adoptText(close == nil ? "close" : "back")) {
                    if let close { close() } else { dismiss() }
                }
            }
            Text(adoptText("desk"))
                .font(PPBrandFont.bold(38, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var initialState: some View {
        if store.isLoading || (store.overviewStats.isEmpty && store.errorMessage == nil) {
            ProgressView(adoptText("loading"))
                .frame(maxWidth: .infinity, minHeight: 180)
        } else if let message = store.errorMessage {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.circle").font(.largeTitle).foregroundStyle(Color.adoptionInk)
                Text(adoptText("couldNotLoad")).font(PPBrandFont.bold(25, relativeTo: .title2))
                Text(message).foregroundStyle(AdminSurface.secondaryText)
                retry
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 16) {
                PPAdoptWelcomeArt()
                Text(adoptText("welcome"))
                    .font(PPBrandFont.bold(30, relativeTo: .title))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(adoptText("welcomeDetail"))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 260)
                VStack(alignment: .leading, spacing: 12) {
                    Divider().padding(.bottom, 4)
                    preparation("camera", "prepPhoto")
                    preparation("pawprint", "prepCare")
                    preparation("house", "prepHome")
                }
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 242)
            }
            .font(PPBrandFont.medium(18))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
    }

    private func preparation(_ icon: String, _ key: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: icon).font(.callout).foregroundStyle(Color.adoptionInk)
                .frame(width: 23).accessibilityHidden(true)
            Text(adoptText(key))
        }
    }

    private var firstAction: some View {
        VStack(spacing: 12) {
            Text(adoptText("phone"))
                .font(PPBrandFont.medium(16, relativeTo: .footnote))
                .foregroundStyle(AdminSurface.secondaryText)
                .multilineTextAlignment(.center)
            PPAdoptAction(title: adoptText("first"), symbol: "plus") {
                resetFilters()
                showingCreateSheet = true
            }
            .accessibilityIdentifier("adoption.create.first")
        }
    }

    private var desk: some View {
        let results = store.filteredListings
        return LazyVStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    title.fixedSize()
                    Spacer(minLength: 0)
                    create.fixedSize()
                }
                VStack(alignment: .leading, spacing: 12) {
                    title
                    create
                }
            }
            .padding(.bottom, 24)
            feedback
            Divider()
            metrics.padding(.vertical, 16)
            Divider()
            search.padding(.top, 22)
            if filtered {
                VStack(alignment: .leading, spacing: 0) {
                    if let species = PPAdoptSpecies(rawValue: store.speciesFilter), species != .all {
                        removeFilter(species.localizedTitle) { store.speciesFilter = "" }
                    }
                    if let status = PPAdoptListingStatus(rawValue: store.statusFilter), status != .all {
                        removeFilter(status.deskTitle) { store.statusFilter = "" }
                    }
                }
                .padding(.top, 8)
            }
            HStack(spacing: 9) {
                Text(adoptText("listings")).font(PPBrandFont.bold(25, relativeTo: .title2))
                Text(results.count.formatted()).font(PPBrandFont.bold(17, relativeTo: .caption))
                    .padding(.horizontal, 9).padding(.vertical, 2)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .background(AdminSurface.primaryText.opacity(0.07), in: Capsule())
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 22)
            .padding(.bottom, 7)
            if results.isEmpty {
                noMatches
            } else {
                ForEach(results) { listing in
                    PPAdoptProCardView(listing: listing) {
                        searching = false
                        selectedForDetail = listing
                    }
                    if listing.id != results.last?.id { Divider() }
                }
            }
        }
    }

    private var create: some View {
        Button {
            searching = false
            showingCreateSheet = true
        } label: {
            Label(adoptText("new"), systemImage: "plus")
                .font(PPBrandFont.bold(18, relativeTo: .headline))
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 7)
                .frame(minHeight: 44)
                .background(AdminSurface.primary, in: Capsule())
        }
        .buttonStyle(ScaleCardButtonStyle())
        .accessibilityIdentifier("adoption.create")
    }

    private var metrics: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : 4)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 15) {
            metric(store.totalCount, "total", divided: columns > 1)
            metric(store.publishedCount, "published", divided: columns == 4)
            metric(store.pendingCount, "pending", divided: columns > 1)
            metric(store.adoptedCount, "adopted", divided: false)
        }
    }

    private func metric(_ count: Int, _ key: String, divided: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 2))
        return layout {
            Text(count.formatted()).font(PPBrandFont.bold(27, relativeTo: .title2)).monospacedDigit()
            Text(adoptText(key)).font(PPBrandFont.medium(16, relativeTo: .footnote))
                .foregroundStyle(AdminSurface.secondaryText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            if divided { Rectangle().fill(AdminSurface.hairline).frame(width: 1).padding(.vertical, 3) }
        }
        .accessibilityElement(children: .combine)
    }

    private var search: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.body).accessibilityHidden(true)
                TextField(adoptText("search"), text: $store.searchText)
                    .foregroundStyle(AdminSurface.primaryText)
                    .font(PPBrandFont.medium(17))
                    .submitLabel(.search)
                    .focused($searching)
                    .accessibilityLabel(adoptText("search"))
                if !store.searchText.isEmpty {
                    Button { store.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel(adoptText("clearSearch"))
                }
            }
            .foregroundStyle(AdminSurface.secondaryText)
            .padding(.leading, 13)
            .padding(.trailing, store.searchText.isEmpty ? 12 : 0)
            .frame(minHeight: 48)
            .background(AdminSurface.primaryText.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
            Button {
                searching = false
                showingFilters = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body)
                    .foregroundStyle(filtered ? Color.adoptionInk : AdminSurface.primaryText)
                    .frame(minWidth: 48, minHeight: 48)
                    .background(AdminSurface.primaryText.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
            }
            .accessibilityLabel(adoptText("filters"))
            .accessibilityIdentifier("adoption.filters")
        }
        .buttonStyle(.plain)
    }

    private func removeFilter(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                Image(systemName: "xmark").font(.caption)
            }
            .font(PPBrandFont.bold(16))
            .foregroundStyle(Color.adoptionInk)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.adoptionInk.opacity(0.08), in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityHint(adoptText("removeFilter"))
    }

    private var noMatches: some View {
        VStack(spacing: 11) {
            Image(systemName: "magnifyingglass").font(.title).foregroundStyle(Color.adoptionInk)
            Text(adoptText("noMatches")).font(PPBrandFont.bold(23, relativeTo: .title3))
            Text(adoptText("tryFilters")).foregroundStyle(AdminSurface.secondaryText)
            Button(adoptText("reset"), action: resetFilters)
                .font(PPBrandFont.bold(19)).frame(minHeight: 44)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 38)
        .frame(maxWidth: .infinity)
    }

    private func resetFilters() {
        searching = false
        store.searchText = ""
        store.statusFilter = ""
        store.speciesFilter = ""
    }

    private var retry: some View {
        Button { Task { await store.refresh() } } label: {
            Label(adoptText("retry"), systemImage: "arrow.clockwise")
                .font(PPBrandFont.bold(19)).frame(minHeight: 44)
        }
        .disabled(store.isRefreshing)
    }

    @ViewBuilder private var feedback: some View {
        if let message = store.errorMessage ?? store.successMessage {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message).frame(maxWidth: .infinity, alignment: .leading)
                    Button { store.clearMessages() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel(adoptText("close"))
                }
                if store.errorMessage != nil { retry }
            }
            .padding(.leading, 14).padding(.vertical, 5)
            .background(AdminSurface.background, in: RoundedRectangle(cornerRadius: 14))
            .padding(.bottom, 14)
        }
    }
}

// MARK: - Filtering

private extension PPAdoptListingStatus {
    var deskTitle: String {
        switch self {
        case .published: adoptText("published")
        case .pendingReview: adoptText("underReview")
        case .needsChanges: adoptText("needsChanges")
        default: localizedTitle
        }
    }
}

private struct PPAdoptFilters: View {
    @ObservedObject var store: PPAdoptProStore
    @State private var status: String
    @State private var species: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    init(store: PPAdoptProStore) {
        self.store = store
        _status = State(initialValue: store.statusFilter)
        _species = State(initialValue: store.speciesFilter)
    }

    private var inlineAction: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading("petType", "pawprint")
                    ForEach(PPAdoptSpecies.allCases) { choice in
                        option(choice == .all ? adoptText("allTypes") : choice.localizedTitle,
                               chosen: choice.rawValue == species) {
                            species = choice.rawValue
                        }
                    }
                    heading("status", "line.3.horizontal.decrease")
                    ForEach(PPAdoptListingStatus.allCases) { choice in
                        option(choice.deskTitle, chosen: choice.rawValue == status) {
                            status = choice.rawValue
                        }
                    }
                    if inlineAction { apply.padding(.top, 18) }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
                .frame(maxWidth: 640)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !inlineAction {
                    apply.padding(.horizontal, 22).padding(.vertical, 10)
                        .frame(maxWidth: 640)
                        .background(AdminSurface.surface)
                }
            }
            .background(AdminSurface.surface.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward")
                            .frame(width: 44, height: 44).foregroundStyle(AdminSurface.primaryText)
                    }
                    .accessibilityLabel(adoptText("back"))
                }
                ToolbarItem(placement: .principal) {
                    Text(adoptText("filters")).font(PPBrandFont.bold(20, relativeTo: .headline))
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(adoptText("clearAll")) {
                        species = ""
                        status = ""
                    }
                    .font(PPBrandFont.bold(18))
                }
            }
        }
        .tint(.adoptionInk)
    }

    private func heading(_ key: String, _ icon: String) -> some View {
        Label {
            Text(adoptText(key)).font(PPBrandFont.bold(23, relativeTo: .title3))
        } icon: {
            Image(systemName: icon).foregroundStyle(Color.adoptionInk)
        }
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 28).padding(.bottom, 10)
    }

    private func option(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack {
                    Text(title).font(PPBrandFont.medium(19))
                        .multilineTextAlignment(.leading)
                    Spacer()
                    if chosen { Image(systemName: "checkmark").font(.body) }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(chosen ? Color.adoptionInk : AdminSurface.primaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            Divider()
        }
    }

    private var apply: some View {
        PPAdoptAction(title: adoptText("showResults"), symbol: "checkmark") {
            store.speciesFilter = species
            store.statusFilter = status
            dismiss()
        }
    }
}

// MARK: - Listing row

public struct PPAdoptProCardView: View {
    let listing: PPAdoptListingModel
    let onSelect: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        return Button(action: onSelect) {
            HStack(spacing: 8) {
                layout {
                    PPAdoptPortrait(photo: PPAdoptPhoto(assetID: listing.id, url: listing.primaryMediaURL?.absoluteString ?? ""),
                                    radius: 22)
                        .frame(width: 92, height: 92)
                    VStack(alignment: .leading, spacing: 4) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 9) {
                                name.fixedSize()
                                badge.fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                name
                                badge
                            }
                        }
                        if !listing.breed.isEmpty || listing.species != .all {
                            Text(listing.breed.isEmpty ? listing.species.individualName : listing.breed)
                        }
                        if !listing.locationDisplay.isEmpty {
                            Label(listing.locationDisplay, systemImage: "mappin.and.ellipse")
                                .font(PPBrandFont.medium(16, relativeTo: .footnote))
                        }
                        if listing.isFeatured {
                            Label(adoptText("featured"), systemImage: "star.fill")
                                .font(PPBrandFont.bold(16, relativeTo: .footnote))
                        }
                        if listing.applicationCount > 0 {
                            Label(String(format: adoptText("requests"), listing.applicationCount), systemImage: "person.2")
                                .font(PPBrandFont.bold(16, relativeTo: .footnote))
                                .foregroundStyle(Color.adoptionInk)
                        }
                    }
                    .font(PPBrandFont.medium(17, relativeTo: .subheadline))
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AdminSurface.secondaryText)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 17)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleCardButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(adoptText("openDetails"))
    }

    private var name: some View {
        Text(listing.title).font(PPBrandFont.bold(23, relativeTo: .title3))
            .foregroundStyle(AdminSurface.primaryText)
    }

    private var badge: some View {
        let tone: Color
        switch listing.status {
        case .needsChanges, .pendingReview: tone = AdminSurface.amber
        case .published, .adopted: tone = AdminSurface.emerald
        case .rejected: tone = AdminSurface.crimson
        default: tone = AdminSurface.secondaryText
        }
        return Text(listing.status.deskTitle)
            .font(PPBrandFont.bold(15, relativeTo: .caption))
            .foregroundStyle(AdminSurface.primaryText)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(tone.opacity(scheme == .dark ? 0.24 : 0.14), in: RoundedRectangle(cornerRadius: 9))
    }
}

// MARK: - Shared desk and editor controls

struct PPAdoptTopButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(AdminSurface.primaryText)
                .frame(width: 44, height: 44)
                .background(AdminSurface.primaryText.opacity(0.065), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct PPAdoptAction: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(PPBrandFont.bold(21, relativeTo: .headline))
                    .multilineTextAlignment(.center)
                Image(systemName: symbol).font(.body.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(AdminSurface.primary, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .opacity(enabled ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleCardButtonStyle())
    }
}

public struct ScaleCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// The two brand portraits meet at the front door. Mirror the whole scene once.
private struct PPAdoptWelcomeArt: View {
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        ZStack {
            house.fill(Color.adoptionInk.opacity(0.09))
            Circle().fill(AdminSurface.surface).frame(width: 126, height: 126).position(x: 125, y: 113)
            house.stroke(Color.adoptionInk, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
            Path { path in
                path.move(to: CGPoint(x: 178, y: 53))
                path.addLine(to: CGPoint(x: 178, y: 26))
                path.addLine(to: CGPoint(x: 194, y: 26))
                path.addLine(to: CGPoint(x: 194, y: 67))
                path.move(to: CGPoint(x: 199, y: 174))
                path.addLine(to: CGPoint(x: 195, y: 153))
                path.addLine(to: CGPoint(x: 220, y: 153))
                path.addLine(to: CGPoint(x: 215, y: 174))
            }
            .stroke(Color.adoptionInk, lineWidth: 1.7)
            Group {
                Image(systemName: "leaf.fill").font(.system(size: 26))
                    .rotationEffect(.degrees(-10)).position(x: 216, y: 135)
                Image(systemName: "leaf.fill").font(.system(size: 17))
                    .rotationEffect(.degrees(70)).position(x: 29, y: 104)
                Image(systemName: "sparkle").font(.system(size: 19)).position(x: 31, y: 38)
                Image(systemName: "sparkle").font(.system(size: 15)).position(x: 224, y: 82)
            }
            Image(systemName: "heart.fill").font(.system(size: 24))
                .rotationEffect(.degrees(-7))
                .foregroundStyle(AdminSurface.surface)
                .frame(width: 49, height: 49).background(Color.adoptionInk, in: Circle())
                .position(x: 125, y: 42)
            Image("homeHeroCat").resizable().scaledToFit()
                .frame(width: 122, height: 92).position(x: 80, y: 129)
            Image("homeHeroDog").resizable().scaledToFit()
                .frame(width: 124, height: 124)
                .scaleEffect(x: -1, y: 1)
                .position(x: 157, y: 113)
            Capsule().fill(Color.adoptionInk).frame(width: 241, height: 1.7)
                .position(x: 124, y: 175)
        }
        .foregroundStyle(Color.adoptionInk)
        .frame(width: 248, height: 185)
        .environment(\.layoutDirection, .leftToRight)
        .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
        .accessibilityHidden(true)
    }

    private var house: Path {
        Path { path in
            path.move(to: CGPoint(x: 43, y: 175))
            path.addLine(to: CGPoint(x: 43, y: 82))
            path.addLine(to: CGPoint(x: 125, y: 14))
            path.addLine(to: CGPoint(x: 207, y: 82))
            path.addLine(to: CGPoint(x: 207, y: 175))
            path.closeSubpath()
        }
    }
}
