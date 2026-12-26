//
//  PPProviderServicesReinventionView.swift
//  PurePetsPro
//

import SwiftUI
import UIKit

private func serviceText(_ key: String, _ values: CVarArg...) -> String {
    let format: String = Language.get("pro_services_" + key, alter: nil)
    return values.isEmpty ? format : String(format: format, locale: ServiceFormat.locale, arguments: values)
}

private enum ServiceFormat {
    static var locale: Locale { Locale(identifier: Language.isRTL() ? "ar_QA" : "en_QA") }

    static func count(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }

    static func money(_ value: Double, _ currency: String) -> String {
        guard value.isFinite else { return serviceText("unknown_price") }
        return value.formatted(.currency(code: currency).locale(locale))
    }

    static func duration(_ minutes: Int) -> String {
        if minutes >= 480 { return serviceText("day") }
        return minutes > 0 ? serviceText("minutes", count(minutes)) : ""
    }
}

public enum PPServiceCategoryKind: String, CaseIterable, Identifiable, Hashable {
    case all, grooming, training, boarding, available, paused

    public var id: String { rawValue }

    public func title(isRTL: Bool) -> String {
        serviceText(rawValue)
    }
}

// MARK: - View Models

public struct PPServiceItemDisplayModel: Identifiable, Equatable {
    public let id: String
    public var serviceOwnerID: String
    public var title: String
    public var descriptionText: String
    public var price: Double
    public var currency: String
    public var category: String
    public var categoryID: String
    public var petMainKindID: Int
    public var type: Int // 0 = Training, 1 = Grooming
    public var imageURL: String
    public var isAvailable: Bool
    public var isLive: Bool
    var restricted = false
    public var durationText: String
    public var locationText: String
    public var audienceText: String

    public init(
        id: String = UUID().uuidString,
        serviceOwnerID: String = "",
        title: String,
        descriptionText: String = "",
        price: Double,
        currency: String = "QAR",
        category: String = "",
        categoryID: String = "",
        petMainKindID: Int = 0,
        type: Int = 1,
        imageURL: String = "",
        isAvailable: Bool = true,
        isLive: Bool = true,
        durationText: String = "",
        locationText: String = "",
        audienceText: String = ""
    ) {
        self.id = id
        self.serviceOwnerID = serviceOwnerID
        self.title = title
        self.descriptionText = descriptionText
        self.price = price
        self.currency = currency
        self.category = category
        self.categoryID = categoryID
        self.petMainKindID = petMainKindID
        self.type = type
        self.imageURL = imageURL
        self.isAvailable = isAvailable
        self.isLive = isLive
        self.durationText = durationText
        self.locationText = locationText
        self.audienceText = audienceText
    }
}

private func bookingText(_ key: String) -> String { Language.get("svc_" + key, alter: nil) }

public struct PPServiceBookingDisplayModel: Identifiable, Equatable {
    public let id: String
    public var serviceTitle: String
    public var petName: String
    public var petBreed: String
    public var customerName: String
    public var customerPhone: String
    public var bookingDateText: String
    public var locationText: String
    public var price: Double
    public var currency: String
    public var status: String // "new", "scheduled", "in_progress", "completed"
    public var petPhotoURL: String
    var serviceID = ""
    var revision = 0
    var owner = ""
    var instructions = ""
    var resolution = ""
    var displayStatus: String { isNew ? "requested" : isScheduled ? "accepted" : status }

    public init(
        id: String = UUID().uuidString,
        serviceTitle: String,
        petName: String,
        petBreed: String = "",
        customerName: String,
        customerPhone: String = "",
        bookingDateText: String = "",
        locationText: String = "",
        price: Double = 0.0,
        currency: String = "QAR",
        status: String = "new",
        petPhotoURL: String = ""
    ) {
        self.id = id
        self.serviceTitle = serviceTitle
        self.petName = petName
        self.petBreed = petBreed
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.bookingDateText = bookingDateText
        self.locationText = locationText
        self.price = price
        self.currency = currency
        self.status = status
        self.petPhotoURL = petPhotoURL
    }

    public var isNew: Bool { status == "new" }
    public var isScheduled: Bool { status == "scheduled" }
    public var isInProgress: Bool { status == "in_progress" }
    public var isCompleted: Bool { status == "completed" }
}

// MARK: - Provider offers and requests

@MainActor
public final class PPServiceCockpitStore: ObservableObject {
    @Published public private(set) var services: [PPServiceItemDisplayModel] = []
    @Published public private(set) var bookings: [PPServiceBookingDisplayModel] = []
    @Published public private(set) var bookingsLoaded = false
    @Published private(set) var bookingsFailed = false
    @Published private(set) var offersLoaded = false
    @Published private(set) var offersFailed = false
    @Published private(set) var offersReadDenied = false
    @Published private(set) var bookingsReadDenied = false
    @Published private(set) var sessionUnavailable = false
    @Published public var selectedHorizon = 0
    @Published public var selectedCategory: PPServiceCategoryKind = .all
    @Published public var searchQuery = ""
    @Published public var selectedBookingLane = "all"
    @Published var focusedBooking: String?
    @Published private(set) var bookingScope: PPServiceItemDisplayModel?
    private(set) var bookingCounts: [String: Int] = [:]
    private var models: [String: PPServiceModel] = [:]
    private let generation = PPProSessionCoordinator.shared().sessionGeneration

    // This preference belongs to this workspace session. Only an individual offer can change availability.
    @Published public var isMasterDutyOn = true
    @Published public var closingTimeText = ""
    @Published public var hoursRemainingText = ""
    @Published public var activePricingSheetService: PPServiceItemDisplayModel?
    @Published public var activeDetailService: PPServiceItemDisplayModel?
    @Published public var showScheduleSheet = false
    @Published public var showTemplatePickerSheet = false
    @Published public var toastMessage: String?
    @Published private(set) var pendingOffers = Set<String>()
    // A price preflight is pending, but has no write to hide from the listener yet.
    private var submitted: [String: (price: Double?, available: Bool)] = [:]
    @Published private(set) var failedChanges: [String: Bool] = [:]
    @Published private(set) var failedPrices: [String: String] = [:]
    @Published private(set) var pricingFailure: String? {
        didSet {
            if let pricingFailure { UIAccessibility.post(notification: .announcement, argument: pricingFailure) }
        }
    }
    @Published private(set) var updatingRequest: String?
    @Published private(set) var bookingFailure: (id: String, message: String)?
    private var toastID = UUID()
    var retryBookings: (() -> Void)?

    public init() {}

    private func owns(_ owner: String) -> Bool {
        let session = PPProSessionCoordinator.shared()
        return !sessionUnavailable && !owner.isEmpty && session.activeUID == owner &&
            !session.isSuspendedOrLocked && !session.isTransitionInProgress && session.sessionGeneration == generation
    }

    func sessionEnded() {
        sessionUnavailable = true
        models = [:]
        services = []
        bookings = []
        bookingCounts = [:]
        activePricingSheetService = nil
        activeDetailService = nil
        showTemplatePickerSheet = false
        showScheduleSheet = false
        bookingScope = nil
        focusedBooking = nil
        toastMessage = nil
        pendingOffers = []
        submitted = [:]
        failedChanges = [:]
        failedPrices = [:]
        updatingRequest = nil
        bookingFailure = nil
        pricingFailure = nil
    }

    func retryStarted() {
        if offersFailed { offersLoaded = false }
        if bookingsFailed { bookingsLoaded = false }
        offersFailed = false
        bookingsFailed = false
    }

    func offersUnavailable(denied: Bool = false) {
        offersReadDenied = denied
        if denied {
            activeDetailService = nil
            activePricingSheetService = nil
            bookingScope = nil
        }
        offersFailed = true
        offersLoaded = false
        services = []
        models = [:]
    }

    func bookingsUnavailable(denied: Bool = false) {
        bookingsReadDenied = denied
        bookingsFailed = true
        bookingsLoaded = false
        bookingCounts = [:]
        bookings = []
    }

    func editingModel(for item: PPServiceItemDisplayModel) -> PPServiceModel? {
        guard owns(item.serviceOwnerID), !pendingOffers.contains(item.id),
              let source = models[item.id], source.serviceOwnerID == item.serviceOwnerID,
              let copy = source.copy() as? PPServiceModel else {
            showToast(serviceText("missing"))
            return nil
        }
        return copy
    }

    public func updateFromServices(_ rawServices: [PPServiceModel]) {
        guard !sessionUnavailable else { return }
        var current: [String: PPServiceModel] = [:]
        var rows: [PPServiceItemDisplayModel] = []
        for s in rawServices where !s.serviceID.isEmpty && !s.isDeleted && owns(s.serviceOwnerID) {
            guard current[s.serviceID] == nil else { continue }
            current[s.serviceID] = s
            let audience: String
            switch s.petMainKindID {
            case 1: audience = serviceText("dogs")
            case 2: audience = serviceText("cats")
            case 3: audience = serviceText("birds")
            default: audience = serviceText("all_pets")
            }
            var row = PPServiceItemDisplayModel(
                id: s.serviceID, serviceOwnerID: s.serviceOwnerID, title: s.title,
                descriptionText: s.descriptionText, price: s.price, currency: s.currency.isEmpty ? "QAR" : s.currency,
                category: s.category, categoryID: s.categoryID, petMainKindID: s.petMainKindID,
                type: s.type == .grooming ? 1 : 0, imageURL: s.imageURL,
                isAvailable: s.isAvailable, isLive: s.isLive(),
                durationText: ServiceFormat.duration(s.durationMinutes),
                locationText: serviceText(s.isHomeVisit ? "home" : "center"), audienceText: audience
            )
            row.restricted = s.isBlocked || s.isDisabled
            // Hold only our own submitted values until acknowledgement. A switch never masks a new price.
            if let write = submitted[row.id], let saved = services.first(where: { $0.id == row.id }) {
                if let price = write.price, price == row.price, saved.currency == row.currency {
                    row.price = saved.price
                }
                if write.available == row.isAvailable {
                    row.isAvailable = saved.isAvailable
                    row.isLive = saved.isAvailable && !row.restricted
                }
                if let copy = s.copy() as? PPServiceModel {
                    copy.price = row.price
                    copy.isAvailable = row.isAvailable
                    current[row.id] = copy
                }
            }
            rows.append(row)
        }
        models = current
        services = rows
        failedPrices = failedPrices.filter { current[$0.key] != nil }
        failedChanges = failedChanges.filter { current[$0.key] != nil && current[$0.key]?.isAvailable != $0.value }
        offersFailed = false
        offersReadDenied = false
        offersLoaded = true
    }

    public var filteredServices: [PPServiceItemDisplayModel] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return services.filter { item in
            if !query.isEmpty && ![item.title, item.descriptionText, item.category].contains(where: {
                $0.localizedCaseInsensitiveContains(query)
            }) { return false }

            switch selectedCategory {
            case .all: return true
            case .grooming: return item.type == 1 || item.category.localizedCaseInsensitiveContains("groom")
                || item.category.contains("حلاقة") || item.category.contains("عناية")
            case .training: return item.type == 0 || item.category.localizedCaseInsensitiveContains("train")
                || item.category.contains("تدريب")
            case .boarding: return item.category.localizedCaseInsensitiveContains("board")
                || item.category.contains("فندق") || item.category.contains("استضافة")
            case .available: return item.isLive
            case .paused: return !item.isAvailable
            }
        }
    }

    var scopedBookings: [PPServiceBookingDisplayModel] {
        guard let scope = bookingScope else { return bookings }
        return bookings.filter { !$0.serviceID.isEmpty && $0.serviceID == scope.id && $0.owner == scope.serviceOwnerID }
    }

    public var filteredBookings: [PPServiceBookingDisplayModel] {
        var results = scopedBookings.filter { selectedBookingLane == "all" || $0.status == selectedBookingLane }
        if let focusedBooking, let index = results.firstIndex(where: { $0.id == focusedBooking }) {
            let item = results.remove(at: index)
            results.insert(item, at: 0)
        }
        return results
    }

    func openBookings(for service: PPServiceItemDisplayModel? = nil, focus: String? = nil) {
        bookingScope = service
        focusedBooking = focus
        selectedBookingLane = "all"
        selectedHorizon = 1
    }

    public var activeServicesCount: Int { services.filter(\.isLive).count }
    public var pausedServicesCount: Int { services.filter { !$0.isAvailable }.count }
    public var newBookingsCount: Int { bookings.filter(\.isNew).count }

    public var averagePriceFormatted: String {
        guard let currency = services.first?.currency else { return "—" }
        guard services.allSatisfy({ $0.currency == currency }) else { return serviceText("mixed") }
        return ServiceFormat.money(services.reduce(0.0) { $0 + $1.price } / Double(services.count), currency)
    }

    public func toggleServiceAvailability(id: String) {
        guard let offer = services.first(where: { $0.id == id }), owns(offer.serviceOwnerID),
              !offer.restricted, !pendingOffers.contains(id) else { return }
        let target = !offer.isAvailable
        let ownerID = offer.serviceOwnerID
        failedChanges[id] = nil
        pendingOffers.insert(id)
        submitted[id] = (nil, target)
        PPServiceManager.shared().toggleAvailability(target, forServiceID: id) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.owns(ownerID) else { return }
                self.submitted[id] = nil
                self.pendingOffers.remove(id)
                guard let index = self.services.firstIndex(where: { $0.id == id }) else { return }
                if error != nil {
                    self.failedChanges[id] = target
                    self.showToast(serviceText("switch_error"))
                    return
                }
                var updated = self.services[index]
                updated.isAvailable = target
                updated.isLive = target && !updated.restricted
                self.services[index] = updated
                self.models[id]?.isAvailable = target
                self.showToast(serviceText("saved"))
            }
        }
    }

    func openPricing(_ item: PPServiceItemDisplayModel) {
        guard let offer = services.first(where: { $0.id == item.id }), owns(offer.serviceOwnerID),
              !pendingOffers.contains(item.id) else {
            showToast(serviceText("missing"))
            return
        }
        pricingFailure = nil
        failedPrices[offer.id] = nil
        activePricingSheetService = offer
    }

    private func pricingFailed(for id: String, message: String) {
        submitted[id] = nil
        pendingOffers.remove(id)
        if activePricingSheetService?.id == id {
            pricingFailure = message
        } else {
            let title = services.first { $0.id == id }?.title ?? serviceText("price")
            let notice = serviceText("background_failure", title)
            failedPrices[id] = notice
            showToast(notice)
        }
    }

    public func quickUpdatePrice(serviceID: String, newPrice: Double, newAvailable: Bool) {
        guard let offer = activePricingSheetService, offer.id == serviceID, owns(offer.serviceOwnerID),
              !pendingOffers.contains(serviceID), newPrice.isFinite, newPrice > 0,
              services.contains(where: { $0.id == serviceID }) else {
            pricingFailure = serviceText("missing")
            return
        }
        let ownerID = offer.serviceOwnerID
        let expectedPrice = offer.price
        let expectedAvailable = offer.isAvailable
        let expectedCurrency = offer.currency
        pricingFailure = nil
        pendingOffers.insert(serviceID)
        PPServiceManager.shared().fetchService(byID: serviceID) { [weak self] fetchedService, error in
            guard let self, self.owns(ownerID), self.pendingOffers.contains(serviceID) else { return }
            guard let model = fetchedService, error == nil else {
                self.pricingFailed(for: serviceID, message: serviceText("pricing_error"))
                return
            }
            guard let index = self.services.firstIndex(where: { $0.id == serviceID }),
                  model.serviceID == serviceID, model.serviceOwnerID == ownerID, !model.isDeleted else {
                self.pricingFailed(for: serviceID, message: serviceText("missing"))
                return
            }
            let current = self.services[index]
            let currency = model.currency.isEmpty ? "QAR" : model.currency
            guard current.price == expectedPrice, current.isAvailable == expectedAvailable,
                  current.currency == expectedCurrency else {
                self.pricingFailed(for: serviceID, message: serviceText("changed"))
                return
            }
            guard model.price == expectedPrice, model.isAvailable == expectedAvailable, currency == expectedCurrency,
                  newAvailable == model.isAvailable || (!model.isDisabled && !model.isBlocked) else {
                // The fetch can arrive ahead of the listener. Reopening must start from its saved values.
                var latest = current
                latest.price = model.price
                latest.currency = currency
                latest.isAvailable = model.isAvailable
                latest.isLive = model.isLive()
                latest.restricted = model.isDisabled || model.isBlocked
                self.models[serviceID] = model
                self.services[index] = latest
                self.pricingFailed(for: serviceID, message: serviceText("changed"))
                return
            }
            self.submitted[serviceID] = (newPrice, newAvailable)
            model.price = newPrice
            model.isAvailable = newAvailable
            PPServiceManager.shared().updateService(model, image: nil) { [weak self] error in
                DispatchQueue.main.async {
                    guard let self, self.owns(ownerID) else { return }
                    if error != nil {
                        self.pricingFailed(for: serviceID, message: serviceText("pricing_error"))
                        return
                    }
                    self.submitted[serviceID] = nil
                    self.pendingOffers.remove(serviceID)
                    if let index = self.services.firstIndex(where: { $0.id == serviceID }) {
                        var updated = self.services[index]
                        updated.price = newPrice
                        updated.isAvailable = newAvailable
                        updated.isLive = newAvailable && !updated.restricted
                        self.services[index] = updated
                        self.models[serviceID]?.price = newPrice
                        self.models[serviceID]?.isAvailable = newAvailable
                    }
                    self.failedChanges[serviceID] = nil
                    self.failedPrices[serviceID] = nil
                    if self.activePricingSheetService?.id == serviceID {
                        self.activePricingSheetService = nil
                    }
                    self.showToast(serviceText("saved"))
                }
            }
        }
    }

    func submit(_ booking: PPServiceBookingDisplayModel, operation: String, reason: String) {
        guard updatingRequest == nil, owns(booking.owner),
              bookings.contains(where: { $0.id == booking.id && $0.revision == booking.revision && $0.status == booking.status }) else {
            showToast(bookingText("stale"))
            return
        }
        bookingFailure = nil
        updatingRequest = booking.id
        PPServiceManager.shared().transitionBooking(booking.id, owner: booking.owner, operation: operation,
            revision: booking.revision, reason: reason) { [weak self] error in
            guard let self, self.owns(booking.owner) else { return }
            self.updatingRequest = nil
            if let error {
                self.bookingFailure = (booking.id, error.localizedDescription)
                self.showToast(error.localizedDescription)
            } else {
                self.showToast(bookingText("updated"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    public func updateFromBookings(_ rawBookings: [PPServiceBookingItem]) {
        guard !sessionUnavailable else { return }
        var counts: [String: Int] = [:]
        let mapped = rawBookings.filter { owns($0.serviceOwnerID) }.map { b in
            var row = PPServiceBookingDisplayModel(
                id: b.requestID, serviceTitle: b.serviceTitle, petName: b.petName, petBreed: b.petBreed,
                customerName: b.customerName, customerPhone: b.customerPhone, bookingDateText: b.bookingDateText,
                locationText: b.locationText, price: b.price, currency: b.currency,
                status: b.status, petPhotoURL: b.petPhotoURL
            )
            row.owner = b.serviceOwnerID
            row.serviceID = b.serviceID
            row.revision = b.revision
            row.instructions = b.petNotes
            row.resolution = b.inclusionsText
            if !row.serviceID.isEmpty { counts[row.serviceID, default: 0] += 1 }
            return row
        }
        bookingCounts = counts
        bookings = mapped
        bookingsFailed = false
        bookingsReadDenied = false
        bookingsLoaded = true
    }

    public func toggleMasterDuty() {
        isMasterDutyOn.toggle()
        showToast(serviceText("local_hint"))
    }

    public func showToast(_ text: String) {
        let id = UUID()
        toastID = id
        toastMessage = text
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.toastID == id else { return }
            self.toastMessage = nil
        }
    }
}

// MARK: - Shared presentation

private struct ServicePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.68 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private extension View {
    func serviceSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(UIColor.ppSurface), in: shape)
            .overlay(shape.strokeBorder(Color(UIColor.ppSurfaceBorder).opacity(0.65), lineWidth: 1).allowsHitTesting(false))
    }

    func serviceAction(primary: Bool = false, quiet: Bool = false) -> some View {
        font(PPFont.bold(17))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(primary ? Color.white : Color(UIColor.ppAccentText))
            .background(primary ? Color(UIColor.ppPrimary) : (quiet ? Color.clear : Color(UIColor.ppSurfaceOverlay)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }

    func serviceIcon(primary: Bool = false) -> some View {
        font(.system(size: 18, weight: .semibold))
            .frame(width: 44, height: 44)
            .foregroundStyle(primary ? Color.white : Color(UIColor.ppTextPrimary))
            .background(primary ? Color(UIColor.ppPrimary) : Color(UIColor.ppSurface),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct ServiceActionPair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var content: () -> Content

    var body: some View {
        let layout = size >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout { content() }
    }
}

private struct ServiceMessage: View {
    let title: String
    let symbol: String
    var action: String? = nil
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color(UIColor.ppAccentText))
                .accessibilityHidden(true)
            Text(title).font(PPFont.medium(18)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let action, let onTap {
                Button(action: onTap) { Text(action).serviceAction() }.buttonStyle(ServicePress())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .serviceSurface()
    }
}

// MARK: - Services workspace

public struct PPProviderServicesReinventionView: View {
    @ObservedObject public var store: PPServiceCockpitStore
    public var onDismiss: (() -> Void)? = nil
    public var onAddService: (() -> Void)? = nil
    public var onEditService: ((PPServiceItemDisplayModel) -> Void)? = nil
    public var onServiceDetail: ((PPServiceItemDisplayModel) -> Void)? = nil
    public var onOpenSchedule: (() -> Void)? = nil
    public var onOpenTemplatePicker: (() -> Void)? = nil
    public var onOpenPipeline: (() -> Void)? = nil

    private var isRTL: Bool { Language.isRTL() }

    public init(
        store: PPServiceCockpitStore,
        onDismiss: (() -> Void)? = nil,
        onAddService: (() -> Void)? = nil,
        onEditService: ((PPServiceItemDisplayModel) -> Void)? = nil,
        onServiceDetail: ((PPServiceItemDisplayModel) -> Void)? = nil,
        onOpenSchedule: (() -> Void)? = nil,
        onOpenTemplatePicker: (() -> Void)? = nil,
        onOpenPipeline: (() -> Void)? = nil
    ) {
        self.store = store
        self.onDismiss = onDismiss
        self.onAddService = onAddService
        self.onEditService = onEditService
        self.onServiceDetail = onServiceDetail
        self.onOpenSchedule = onOpenSchedule
        self.onOpenTemplatePicker = onOpenTemplatePicker
        self.onOpenPipeline = onOpenPipeline
    }

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var heightClass
    @FocusState private var searching: Bool
    @AccessibilityFocusState private var returnFocus: String?
    @State private var detailDestination: DetailDestination?
    @State private var lastOfferID: String?

    private enum DetailDestination {
        case pricing(PPServiceItemDisplayModel)
        case edit(PPServiceItemDisplayModel)
        case full(PPServiceItemDisplayModel)
    }

    private var inlineTools: Bool { textSize >= .xxLarge || heightClass == .compact }

    public var body: some View {
        VStack(spacing: 0) {
            if !inlineTools { header }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if inlineTools { header }
                    if store.sessionUnavailable {
                        ServiceMessage(title: bookingText("signin"), symbol: "person.crop.circle.badge.exclamationmark")
                    } else {
                        if store.selectedHorizon == 0 {
                            offers
                        } else {
                            requests
                        }
                        if inlineTools { tools }
                    }
                }
                .padding(.top, inlineTools ? 0 : 14)
                .padding(.bottom, 18)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(store.selectedHorizon)
            if !inlineTools && !store.sessionUnavailable && !searching {
                tools.frame(maxWidth: 720).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .background(Color(UIColor.ppBackground).ignoresSafeArea())
        .font(PPFont.regular(17))
        .foregroundStyle(Color(UIColor.ppTextPrimary))
        .tint(Color(UIColor.ppAccentText))
        .multilineTextAlignment(.leading)
        .overlay(alignment: .bottom) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(PPFont.medium(16))
                    .foregroundStyle(Color(UIColor.ppSurface))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color(UIColor.ppTextPrimary), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 20)
                    .padding(.bottom, inlineTools || searching ? 14 : 86)
                    .allowsHitTesting(false)
            }
        }
        .sheet(item: $store.activePricingSheetService, onDismiss: restoreOfferFocus) { item in
            PPServiceQuickPricingSheetView(service: item, store: store, onSave: { price, available in
                store.quickUpdatePrice(serviceID: item.id, newPrice: price, newAvailable: available)
            }, onDismiss: { store.activePricingSheetService = nil })
        }
        .sheet(item: $store.activeDetailService, onDismiss: finishDetails) { item in
            PPServiceDetailDossierSheetView(service: item, onEdit: {
                detailDestination = .edit(item)
                store.activeDetailService = nil
            }, onQuickPrice: {
                detailDestination = .pricing(item)
                store.activeDetailService = nil
            }, onDismiss: { store.activeDetailService = nil }, onFullDetails: onServiceDetail == nil ? nil : {
                detailDestination = .full(item)
                store.activeDetailService = nil
            })
        }
        .sheet(isPresented: $store.showScheduleSheet) {
            PPServiceScheduleSheetView(isMasterDutyOn: $store.isMasterDutyOn, closingTime: store.closingTimeText,
                                       onDismiss: { store.showScheduleSheet = false })
        }
        .sheet(isPresented: $store.showTemplatePickerSheet) {
            PPServiceTemplatePickerSheetView(onSelectTemplate: { _ in
                store.showTemplatePickerSheet = false
                onAddService?()
            }, onDismiss: { store.showTemplatePickerSheet = false })
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, ServiceFormat.locale)
    }

    private func restoreOfferFocus() {
        returnFocus = lastOfferID
        lastOfferID = nil
    }

    private func finishDetails() {
        defer { detailDestination = nil }
        guard !store.sessionUnavailable else { return }
        switch detailDestination {
        case .edit(let item): onEditService?(item)
        case .full(let item): onServiceDetail?(item)
        case .pricing(let item): store.openPricing(item)
        case nil: restoreOfferFocus()
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            if textSize.isAccessibilitySize {
                Text(serviceText("title")).font(PPFont.bold(26, relativeTo: .title2))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 9) {
                Button { onDismiss?() } label: {
                    Image(systemName: "arrow.backward").serviceIcon()
                }.accessibilityLabel(serviceText("back"))
                if textSize.isAccessibilitySize {
                    Spacer()
                } else {
                    Text(serviceText("title"))
                        .font(PPFont.bold(26, relativeTo: .title2))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !store.sessionUnavailable {
                    Menu {
                        Section(serviceText("local_hint")) {
                            Toggle(serviceText("local"), isOn: Binding(get: { store.isMasterDutyOn },
                                                                      set: { _ in store.toggleMasterDuty() }))
                        }
                    } label: {
                        Image(systemName: "ellipsis").serviceIcon()
                    }
                    .accessibilityLabel(serviceText("preferences"))
                    Button { onAddService?() } label: {
                        Image(systemName: "plus").serviceIcon(primary: true)
                    }
                    .disabled(store.offersReadDenied)
                    .opacity(store.offersReadDenied ? 0.5 : 1)
                    .accessibilityLabel(serviceText("new"))
                    .accessibilityIdentifier("pro.services.create")
                }
            }
            if !store.sessionUnavailable {
                ServiceActionPair {
                    tab(0, serviceText("offers"), count: store.offersLoaded ? store.services.count : nil,
                        failed: store.offersFailed)
                    tab(1, serviceText("bookings"), count: store.bookingsLoaded ? store.bookings.count : nil,
                        failed: store.bookingsFailed)
                }
                .padding(4)
                .background(Color(UIColor.ppSeparator).opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .buttonStyle(ServicePress())
        .frame(maxWidth: 720)
        .padding(.horizontal, inlineTools ? 0 : 16)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private func tab(_ index: Int, _ title: String, count: Int?, failed: Bool) -> some View {
        let selected = store.selectedHorizon == index
        let value = count.map(ServiceFormat.count)
        return Button {
            searching = false
            store.selectedHorizon = index
        } label: {
            HStack(spacing: 6) {
                Text(title).font(PPFont.bold(17)).fixedSize(horizontal: false, vertical: true)
                if failed {
                    Image(systemName: "exclamationmark.circle").font(.body)
                } else if let value {
                    Text(value).font(PPFont.bold(15)).monospacedDigit()
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? Color(UIColor.ppAccentText) : Color(UIColor.ppTextSecondary))
            .background(selected ? Color(UIColor.ppSurface) : Color.clear, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(failed ? serviceText("unavailable") : (value ?? serviceText("loading")))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(index == 0 ? "pro.services.offers" : "pro.services.bookings")
    }

    private var tools: some View {
        ServiceActionPair {
            Button {
                if let onOpenTemplatePicker { onOpenTemplatePicker() }
                else { store.showTemplatePickerSheet = true }
            } label: {
                Label(serviceText("templates"), systemImage: "square.grid.2x2").serviceAction(quiet: true)
            }
            .disabled(store.offersReadDenied)
            .opacity(store.offersReadDenied ? 0.5 : 1)
            Button {
                if let onOpenSchedule { onOpenSchedule() }
                else { store.showScheduleSheet = true }
            } label: {
                Label(serviceText("hours"), systemImage: "clock").serviceAction(quiet: true)
            }
        }
        .buttonStyle(ServicePress())
        .padding(6)
        .background(Color(UIColor.ppSurface), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Offers

    @ViewBuilder private var offers: some View {
        if store.offersFailed {
            ServiceMessage(title: serviceText(store.offersReadDenied ? "no_offers_access" : "offer_error"),
                           symbol: store.offersReadDenied ? "lock" : "wifi.exclamationmark",
                           action: bookingText("retry"), onTap: store.retryBookings)
        } else if !store.offersLoaded {
            loading
        } else if store.services.isEmpty {
            ServiceMessage(title: serviceText("empty"), symbol: "square.stack.3d.up",
                           action: serviceText("new"), onTap: onAddService)
        } else {
            searchAndFilters
            overview
            let items = store.filteredServices
            if items.isEmpty {
                ServiceMessage(title: serviceText("no_match"), symbol: "magnifyingglass",
                               action: serviceText("reset"), onTap: resetSearch)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(items) { item in
                        offerCard(item)
                    }
                }
            }
        }
    }

    private func offerCard(_ item: PPServiceItemDisplayModel) -> some View {
        PPServiceAtelierCardView(
            service: item,
            onToggleAvailability: {
                guard store.services.first(where: { $0.id == item.id })?.isAvailable == item.isAvailable else { return }
                store.toggleServiceAvailability(id: item.id)
            },
            onTapQuickPrice: {
                searching = false
                lastOfferID = item.id
                store.openPricing(item)
            },
            onTapCard: {
                searching = false
                lastOfferID = item.id
                store.activeDetailService = item
            },
            onEdit: { onEditService?(item) },
            pending: store.pendingOffers.contains(item.id),
            priceError: store.failedPrices[item.id],
            canRetry: store.failedChanges[item.id].map { $0 != item.isAvailable } ?? false,
            bookings: store.bookingCounts[item.id] ?? 0,
            onBookings: {
                searching = false
                store.openBookings(for: item)
            },
            focus: $returnFocus
        )
    }

    private func resetSearch() {
        store.selectedCategory = .all
        store.searchQuery = ""
        searching = false
    }

    private var searchAndFilters: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(UIColor.ppTextSecondary)).accessibilityHidden(true)
                TextField(serviceText("search"), text: $store.searchQuery,
                          prompt: Text(serviceText("search")).foregroundColor(Color(UIColor.ppTextSecondary)))
                    .font(PPFont.regular(17))
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .submitLabel(.search)
                    .onSubmit { searching = false }
                if !store.searchQuery.isEmpty {
                    Button { store.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel(serviceText("clear"))
                }
            }
            .padding(.leading, 14).padding(.trailing, store.searchQuery.isEmpty ? 14 : 2)
            .frame(minHeight: 48)
            .background(Color(UIColor.ppSurface), in: RoundedRectangle(cornerRadius: 15))
            Menu {
                Picker(serviceText("filter"), selection: $store.selectedCategory) {
                    ForEach(PPServiceCategoryKind.allCases) { category in
                        Text(category.title(isRTL: isRTL)).tag(category)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .serviceIcon(primary: store.selectedCategory != .all)
            }
            .accessibilityLabel(serviceText("filter"))
            .accessibilityValue(store.selectedCategory.title(isRTL: isRTL))
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    availabilityCount.fixedSize()
                    Spacer(minLength: 0)
                    averagePrice.fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    availabilityCount
                    averagePrice
                }
            }
            if store.selectedCategory != .all || !store.searchQuery.isEmpty {
                Button(action: resetSearch) {
                    Label(serviceText("filtered", store.selectedCategory.title(isRTL: isRTL),
                                      ServiceFormat.count(store.filteredServices.count)), systemImage: "xmark.circle")
                        .font(PPFont.medium(16)).frame(minHeight: 44)
                }
                .accessibilityHint(serviceText("reset"))
            }
        }
    }

    private var availabilityCount: some View {
        Button {
            store.selectedCategory = store.selectedCategory == .available ? .all : .available
        } label: {
            HStack(spacing: 7) {
                Image(systemName: store.selectedCategory == .available ? "checkmark.circle.fill" : "circle.dotted")
                    .foregroundStyle(Color(UIColor.ppAccentText)).accessibilityHidden(true)
                Text(serviceText("active_count", ServiceFormat.count(store.activeServicesCount),
                                 ServiceFormat.count(store.services.count)))
                    .font(PPFont.bold(16))
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(ServicePress())
        .accessibilityHint(serviceText("available_hint"))
        .accessibilityAddTraits(store.selectedCategory == .available ? .isSelected : [])
    }

    private var averagePrice: some View {
        Text(serviceText("average", store.averagePriceFormatted))
            .font(PPFont.medium(16)).foregroundStyle(Color(UIColor.ppTextSecondary))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Bookings

    @ViewBuilder private var requests: some View {
        if onOpenPipeline != nil && !store.bookingsReadDenied {
            Button { onOpenPipeline?() } label: {
                HStack {
                    Label(serviceText("history"), systemImage: "clock.arrow.circlepath")
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.forward").accessibilityHidden(true)
                }
                .serviceAction(quiet: true)
            }
            .buttonStyle(ServicePress())
        }
        if let scope = store.bookingScope {
            Button { store.openBookings() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "xmark.circle.fill")
                    Text(serviceText("scope", scope.title)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .serviceAction()
            }
            .accessibilityHint(serviceText("clear_scope"))
        }
        if store.bookingsFailed {
            ServiceMessage(title: store.bookingsReadDenied ? serviceText("no_bookings_access") : bookingText("unavailable"),
                           symbol: store.bookingsReadDenied ? "lock" : "wifi.exclamationmark",
                           action: bookingText("retry"), onTap: store.retryBookings)
        } else if !store.bookingsLoaded {
            loading
        } else {
            bookingFilters
            let rows = store.filteredBookings
            if let focus = store.focusedBooking, !store.bookings.contains(where: { $0.id == focus }) {
                Label(serviceText("missing_request"), systemImage: "info.circle")
                    .font(PPFont.medium(16)).fixedSize(horizontal: false, vertical: true)
            }
            if rows.isEmpty {
                ServiceMessage(title: bookingText("empty"), symbol: "calendar",
                               action: store.selectedBookingLane != "all" || store.bookingScope != nil ? bookingText("all") : nil,
                               onTap: { store.openBookings() })
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(rows) { booking in
                        PPServiceBookingCardView(booking: booking, store: store)
                    }
                }
            }
        }
    }

    private var bookingFilters: some View {
        let counts = Dictionary(grouping: store.scopedBookings, by: \.status).mapValues(\.count)
        let lanes = [("all", bookingText("all")), ("new", bookingText("requested")),
                     ("scheduled", bookingText("accepted")), ("in_progress", bookingText("in_progress")),
                     ("completed", bookingText("completed"))]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(lanes, id: \.0) { key, text in
                    let selected = store.selectedBookingLane == key
                    let count = key == "all" ? counts.values.reduce(0, +) : counts[key, default: 0]
                    Button {
                        store.focusedBooking = nil
                        store.selectedBookingLane = key
                    } label: {
                        Text(serviceText("lane", text, ServiceFormat.count(count)))
                            .font(PPFont.bold(16))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .foregroundStyle(selected ? Color.white : Color(UIColor.ppTextPrimary))
                            .background(selected ? Color(UIColor.ppPrimary) : Color(UIColor.ppSurface), in: Capsule())
                    }
                    .buttonStyle(ServicePress())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var loading: some View {
        ProgressView(serviceText("loading"))
            .font(PPFont.medium(17))
            .frame(maxWidth: .infinity, minHeight: 120)
    }
}

// MARK: - Offer card

private struct ServiceThumbnail: View {
    let service: PPServiceItemDisplayModel

    var body: some View {
        ZStack {
            Color(UIColor.ppSoftRose)
            if let url = URL(string: service.imageURL), url.scheme?.lowercased() == "https" {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        PPPeekabooMedia(kind: .photo)
                    default:
                        symbol
                    }
                }
            } else {
                symbol
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityHidden(true)
    }

    private var symbol: some View {
        Image(systemName: service.type == 1 ? "scissors" : "figure.walk")
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(Color(UIColor.ppAccentText))
    }
}

private struct ServiceQuote: View {
    let service: PPServiceItemDisplayModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                price.fixedSize()
                Spacer(minLength: 0)
                audience.fixedSize()
                duration.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                price
                audience
                duration
            }
        }
        .font(PPFont.medium(16))
        .foregroundStyle(Color(UIColor.ppTextSecondary))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var price: some View {
        Text(ServiceFormat.money(service.price, service.currency))
            .font(PPFont.bold(22, relativeTo: .title3))
            .foregroundStyle(Color(UIColor.ppTextPrimary))
    }

    @ViewBuilder private var audience: some View {
        if !service.audienceText.isEmpty {
            Label(service.audienceText, systemImage: "pawprint.fill")
        }
    }

    @ViewBuilder private var duration: some View {
        if !service.durationText.isEmpty {
            Label(service.durationText, systemImage: "clock")
        }
    }
}

public struct PPServiceAtelierCardView: View {
    public let service: PPServiceItemDisplayModel
    public var onToggleAvailability: () -> Void
    public var onTapQuickPrice: () -> Void
    public var onTapCard: () -> Void
    public var onEdit: () -> Void
    let pending: Bool
    let priceError: String?
    let canRetry: Bool
    let bookings: Int
    let onBookings: () -> Void
    let focus: AccessibilityFocusState<String?>.Binding
    @Environment(\.dynamicTypeSize) private var size

    private var status: String {
        if service.restricted { return serviceText("restricted") }
        return serviceText(service.isLive ? "live" : "paused")
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity
            if canRetry && !pending && !service.restricted {
                VStack(alignment: .leading, spacing: 4) {
                    Label(serviceText("switch_error"), systemImage: "exclamationmark.circle")
                        .font(PPFont.medium(16))
                    Button(action: onToggleAvailability) { Text(bookingText("retry")).serviceAction() }
                }
            }
            Divider()
            ServiceQuote(service: service)
            if let priceError {
                Label(priceError, systemImage: "exclamationmark.circle")
                    .font(PPFont.medium(16))
                    .foregroundStyle(Color(UIColor.ppAccentText))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !service.descriptionText.isEmpty {
                Text(service.descriptionText)
                    .font(PPFont.regular(17))
                    .foregroundStyle(Color(UIColor.ppTextSecondary))
                    .lineLimit(size.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ServiceActionPair {
                Button(action: onEdit) {
                    Label(serviceText("edit"), systemImage: "pencil").serviceAction()
                }
                .accessibilityLabel(serviceText("edit_offer", service.title))
                Button(action: onTapQuickPrice) {
                    Label(serviceText("price"), systemImage: "tag").serviceAction()
                }
                .accessibilityLabel(serviceText("change_price", service.title))
            }
            .disabled(pending)
            .opacity(pending ? 0.6 : 1)
            if bookings > 0 {
                Button(action: onBookings) {
                    HStack(spacing: 8) {
                        Label(serviceText("requests_count", ServiceFormat.count(bookings)), systemImage: "calendar")
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.forward").accessibilityHidden(true)
                    }
                    .font(PPFont.bold(17))
                    .foregroundStyle(Color(UIColor.ppAccentText))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(serviceText("scope", service.title))
            }
        }
        .buttonStyle(ServicePress())
        .serviceSurface()
    }

    @ViewBuilder private var identity: some View {
        if size >= .xxLarge {
            identityRow(stacked: true)
        } else {
            ViewThatFits(in: .horizontal) {
                identityRow(stacked: false).frame(minWidth: 284)
                identityRow(stacked: true)
            }
        }
    }

    private func identityRow(stacked: Bool) -> some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button(action: onTapCard) {
                HStack(spacing: 10) {
                    if !size.isAccessibilitySize { ServiceThumbnail(service: service) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(service.title)
                            .font(PPFont.bold(20, relativeTo: .headline))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 5) {
                            Image(systemName: service.isLive ? "checkmark.circle.fill" : "pause.circle")
                                .foregroundStyle(Color(service.isLive ? UIColor.ppSuccess : UIColor.ppTextSecondary))
                                .accessibilityHidden(true)
                            Text(status).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(PPFont.medium(16))
                        .foregroundStyle(Color(UIColor.ppTextSecondary))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(UIColor.ppTextSecondary)).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint(serviceText("details"))
            .accessibilityFocused(focus, equals: service.id)
            .disabled(pending)
            if pending {
                ProgressView().frame(minWidth: 52, minHeight: 44)
                    .accessibilityLabel(bookingText("pending"))
            } else if !service.restricted {
                Toggle(isOn: Binding(get: { service.isAvailable }, set: { requested in
                    if requested != service.isAvailable { onToggleAvailability() }
                })) {
                    if stacked {
                        Text(serviceText("available")).font(PPFont.medium(17))
                    }
                }
                .toggleStyle(.switch)
                .tint(Color(UIColor.ppSuccess))
                .frame(maxWidth: stacked ? .infinity : 52, minHeight: 44)
                .accessibilityLabel(serviceText("availability", service.title))
            }
        }
    }
}

// MARK: - Booking card

public struct PPServiceBookingCardView: View {
    public let booking: PPServiceBookingDisplayModel
    @ObservedObject var store: PPServiceCockpitStore
    @State private var operation = ""
    @State private var confirm = false
    @State private var reason = ""
    @State private var selected: PPServiceBookingDisplayModel?

    private var actions: [String] {
        switch booking.status {
        case "new": return ["accept","decline"]
        case "scheduled": return ["start","cancel_by_provider","dispute"]
        case "in_progress": return ["complete","cancel_by_provider","dispute"]
        case "completed": return ["dispute"]
        default: return []
        }
    }

    private var focused: Bool { store.focusedBooking == booking.id }

    private var status: String {
        switch booking.displayStatus {
        case "requested", "accepted", "in_progress", "completed", "declined", "disputed",
             "cancelled_by_provider", "cancelled_by_customer", "cancelled_by_admin":
            return bookingText(booking.displayStatus)
        default: return serviceText("status_unknown")
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if focused {
                Label(serviceText("focused"), systemImage: "bell.badge")
                    .font(PPFont.medium(16)).foregroundStyle(Color(UIColor.ppAccentText))
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    requestState.fixedSize()
                    Spacer(minLength: 8)
                    identifier.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    requestState
                    identifier
                }
            }
            Text(booking.serviceTitle).font(PPFont.bold(21, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            if booking.price > 0 {
                Text(ServiceFormat.money(booking.price, booking.currency))
                    .font(PPFont.bold(20))
                    .accessibilityLabel(bookingText("price"))
                    .accessibilityValue(ServiceFormat.money(booking.price, booking.currency))
            }
            Divider()
            participants
            if !booking.instructions.isEmpty {
                Label(booking.instructions, systemImage: "text.alignleading")
                    .accessibilityLabel(bookingText("notes") + " " + booking.instructions)
            }
            if !booking.resolution.isEmpty {
                Label(booking.resolution, systemImage: "checkmark.seal")
            }
            if let failure = store.bookingFailure, failure.id == booking.id {
                Label(failure.message, systemImage: "exclamationmark.circle")
                    .font(PPFont.medium(17))
                    .foregroundStyle(Color(UIColor.ppAccentText))
            }
            if store.updatingRequest == booking.id {
                ProgressView(bookingText("pending")).frame(maxWidth: .infinity, minHeight: 44)
            } else {
                if let first = actions.first { transitionButton(first) }
                if actions.count > 1 {
                    ServiceActionPair {
                        ForEach(actions.dropFirst(), id: \.self) { operation in
                            transitionButton(operation)
                        }
                    }
                }
            }
        }
        .font(PPFont.regular(17))
        .fixedSize(horizontal: false, vertical: true)
        .buttonStyle(ServicePress())
        .serviceSurface()
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(Color(UIColor.ppAccentText), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .alert(bookingText(operation.isEmpty ? "detail" : operation), isPresented: $confirm) {
            if operation == "dispute" { TextField(bookingText("reason"), text: $reason) }
            Button(bookingText("back"), role: .cancel) {}
            Button(bookingText("confirm"), role: ["decline","cancel_by_provider"].contains(operation) ? .destructive : nil) {
                if let selected { store.submit(selected, operation: operation, reason: reason) }
            }
            .disabled(operation == "dispute" && (reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reason.utf16.count > 600))
        } message: {
            Text(confirmationMessage)
        }
    }

    private var confirmationMessage: String {
        guard let selected else { return "" }
        let time = selected.bookingDateText.isEmpty ? bookingText("no_time") : selected.bookingDateText
        var lines = [selected.serviceTitle, selected.petName, time, "#" + String(selected.id.suffix(8))]
        if operation == "dispute" { lines.append(serviceText("reason_limit")) }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private var requestState: some View {
        Text(status).font(PPFont.bold(17)).foregroundStyle(Color(UIColor.ppAccentText))
    }

    private var identifier: some View {
        Text(verbatim: "#" + String(booking.id.suffix(8)))
            .font(PPFont.medium(16)).monospacedDigit()
            .foregroundStyle(Color(UIColor.ppTextSecondary))
            .environment(\.layoutDirection, .leftToRight)
    }

    private var participants: some View {
        VStack(alignment: .leading, spacing: 9) {
            let pet = booking.petName.isEmpty ? bookingText("pet") : booking.petName
            Label([pet, booking.petBreed].filter { !$0.isEmpty }.joined(separator: " · "), systemImage: "pawprint")
            HStack {
                Label(booking.customerName.isEmpty ? bookingText("customer") : booking.customerName, systemImage: "person")
                if !booking.customerPhone.isEmpty {
                    Spacer()
                    Button {
                        if let url = URL(string: "tel:" + booking.customerPhone.replacingOccurrences(of: " ", with: "")) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Image(systemName: "phone").serviceIcon()
                    }
                    .accessibilityLabel(serviceText("call"))
                }
            }
            Label(booking.bookingDateText.isEmpty ? bookingText("no_time") :
                    bookingText("time") + " · " + booking.bookingDateText, systemImage: "calendar")
            if !booking.locationText.isEmpty {
                Label(booking.locationText, systemImage: "mappin")
            }
        }
        .font(PPFont.medium(17))
        .foregroundStyle(Color(UIColor.ppTextSecondary))
    }

    private func transitionButton(_ op: String) -> some View {
        let primary = ["accept", "start", "complete"].contains(op)
        return Button {
            selected = booking
            operation = op
            reason = ""
            confirm = true
        } label: {
            Text(bookingText(op)).serviceAction(primary: primary, quiet: !primary)
        }
        .disabled(store.updatingRequest != nil)
        .accessibilityLabel(serviceText("request_action", bookingText(op), String(booking.id.suffix(8))))
        .opacity(store.updatingRequest == nil ? 1 : 0.55)
    }
}

// MARK: - Price and details

private struct ServiceSheet<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text(title).font(PPFont.bold(25, relativeTo: .title2))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button(action: close) {
                        Image(systemName: "xmark").serviceIcon()
                    }
                    .accessibilityLabel(serviceText("close"))
                }
                content()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .font(PPFont.regular(17))
        .buttonStyle(ServicePress())
        .foregroundStyle(Color(UIColor.ppTextPrimary))
        .background(Color(UIColor.ppBackground).ignoresSafeArea())
        .tint(Color(UIColor.ppAccentText))
        .presentationDragIndicator(.visible)
    }
}

public struct PPServiceQuickPricingSheetView: View {
    public let service: PPServiceItemDisplayModel
    @ObservedObject var store: PPServiceCockpitStore
    public var onSave: (Double, Bool) -> Void
    public var onDismiss: () -> Void
    @State private var currentPrice: Double
    @State private var isAvailable: Bool
    @State private var discard = false
    @Environment(\.dynamicTypeSize) private var size

    public init(service: PPServiceItemDisplayModel, store: PPServiceCockpitStore,
                onSave: @escaping (Double, Bool) -> Void, onDismiss: @escaping () -> Void) {
        self.service = service
        self.store = store
        self.onSave = onSave
        self.onDismiss = onDismiss
        _currentPrice = State(initialValue: service.price)
        _isAvailable = State(initialValue: service.isAvailable)
    }

    private var saving: Bool { store.pendingOffers.contains(service.id) }
    private var dirty: Bool { currentPrice != service.price || isAvailable != service.isAvailable }
    private var canSave: Bool { dirty && currentPrice.isFinite && currentPrice > 0 && !saving }

    public var body: some View {
        ServiceSheet(title: serviceText("price"), close: close) {
            Text(service.title).font(PPFont.bold(20, relativeTo: .headline))
            VStack(alignment: .leading, spacing: 12) {
                Text(serviceText("original", ServiceFormat.money(service.price, service.currency)))
                    .font(PPFont.medium(16)).foregroundStyle(Color(UIColor.ppTextSecondary))
                Text(ServiceFormat.money(currentPrice, service.currency))
                    .font(PPFont.bold(32, relativeTo: .title)).monospacedDigit()
                    .accessibilityLabel(serviceText("new_price"))
                    .accessibilityValue(ServiceFormat.money(currentPrice, service.currency))
                    .accessibilityAdjustableAction { direction in
                        guard !saving else { return }
                        switch direction {
                        case .increment: adjustPrice(10)
                        case .decrement: adjustPrice(-10)
                        @unknown default: break
                        }
                    }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 110 : 56), spacing: 6)], spacing: 8) {
                    ForEach(priceSteps, id: \.self) { delta in
                        Button { adjustPrice(delta) } label: {
                            Text(verbatim: (delta < 0 ? "−" : "+") + abs(delta).formatted(.number.locale(ServiceFormat.locale)))
                                .environment(\.layoutDirection, .leftToRight)
                                .font(PPFont.bold(18))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .foregroundStyle(Color(UIColor.ppAccentText))
                                .background(Color(UIColor.ppSurfaceOverlay), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .accessibilityLabel(serviceText(delta < 0 ? "decrease" : "increase",
                                                        ServiceFormat.money(abs(delta), service.currency)))
                        .disabled(saving)
                    }
                }
                Text(serviceText("example", ServiceFormat.money(currentPrice * 5, service.currency)))
                    .font(PPFont.medium(16))
                    .foregroundStyle(Color(UIColor.ppTextSecondary))
                Divider()
                if service.restricted {
                    Label(serviceText("restricted"), systemImage: "lock")
                } else {
                    Toggle(isOn: $isAvailable) { Text(serviceText("live")).font(PPFont.medium(18)) }
                        .frame(minHeight: 44)
                        .tint(Color(UIColor.ppSuccess))
                        .disabled(saving)
                }
            }
            .serviceSurface()
            if let error = store.pricingFailure {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(PPFont.medium(17)).foregroundStyle(Color(UIColor.ppAccentText))
            }
            if saving {
                ProgressView(serviceText("saving")).frame(maxWidth: .infinity, minHeight: 50)
            } else {
                Button { onSave(currentPrice, isAvailable) } label: {
                    Text(serviceText("save")).serviceAction(primary: true)
                }
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.55)
            }
        }
        .interactiveDismissDisabled(dirty && !saving)
        .alert(serviceText("discard_title"), isPresented: $discard) {
            Button(serviceText("keep"), role: .cancel) {}
            Button(serviceText("discard"), role: .destructive, action: onDismiss)
        }
    }

    private func close() {
        if dirty && !saving { discard = true } else { onDismiss() }
    }

    private var priceSteps: [Double] {
        let room = max(0, currentPrice - 10)
        var steps: [Double] = []
        if room > 10 { steps.append(-min(25, room)) }
        if room > 0 { steps.append(-min(10, room)) }
        return steps + [10, 25, 50]
    }

    private func adjustPrice(_ delta: Double) {
        guard !saving, delta > 0 || currentPrice > 10 else { return }
        currentPrice = max(10, currentPrice + delta)
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

public struct PPServiceDetailDossierSheetView: View {
    public let service: PPServiceItemDisplayModel
    public var onEdit: () -> Void
    public var onQuickPrice: () -> Void
    public var onDismiss: () -> Void
    var onFullDetails: (() -> Void)? = nil

    public var body: some View {
        ServiceSheet(title: serviceText("details"), close: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ServiceThumbnail(service: service)
                    Text(service.title).font(PPFont.bold(21, relativeTo: .headline))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ServiceQuote(service: service)
                if !service.locationText.isEmpty {
                    Label(service.locationText, systemImage: "mappin")
                }
                if !service.category.isEmpty {
                    Label(service.category, systemImage: "square.grid.2x2")
                }
                if !service.descriptionText.isEmpty {
                    Divider()
                    Text(service.descriptionText).font(PPFont.regular(18))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let onFullDetails {
                    Button(action: onFullDetails) {
                        HStack {
                            Text(serviceText("full_details"))
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.forward").accessibilityHidden(true)
                        }
                        .serviceAction(quiet: true)
                    }
                }
            }
            .serviceSurface()
            ServiceActionPair {
                Button(action: onEdit) { Label(serviceText("edit"), systemImage: "pencil").serviceAction(primary: true) }
                Button(action: onQuickPrice) { Label(serviceText("price"), systemImage: "tag").serviceAction() }
            }
            Text(serviceText("metrics"))
                .font(PPFont.regular(16)).foregroundStyle(Color(UIColor.ppTextSecondary))
        }
    }
}

// MARK: - Salon Operating Schedule Studio View

public struct PPServiceScheduleSheetView: View {
    @Binding public var isMasterDutyOn: Bool
    public var closingTime: String
    public var onDismiss: () -> Void

    @State private var workingDays: [Bool] = [true, true, true, true, true, true, false] // Sun - Sat

    private var isRTL: Bool { Language.isRTL() }
    private let dayNames = Language.isRTL()
        ? ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
        : ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    public var body: some View {
        VStack(spacing: 18) {
            Capsule()
                .fill(Color(UIColor.separator))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRTL ? "جدول وساعات عمل الصالة" : "Salon Operating Schedule")
                        .font(PPFont.bold(18))
                        .foregroundColor(Color(UIColor.label))
                    Text(isRTL ? "أوقات فتح الصالة واستقبال الحجوزات اليومية" : "Daily open hours and client booking window")
                        .font(PPFont.regular(12))
                        .foregroundColor(Color(UIColor.secondaryLabel))
                }

                Spacer()

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    // Master Vacation / Temporary Closure
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isRTL ? "وضع الراحة / الإغلاق المؤقت" : "Temporary Closure Mode")
                                .font(PPFont.bold(14))
                                .foregroundColor(Color(UIColor.label))
                            Text(isRTL ? "إيقاف ظهور خدماتك للطلب الفوري في قطر" : "Pause all service offers across Qatar")
                                .font(PPFont.regular(12))
                                .foregroundColor(Color(UIColor.secondaryLabel))
                        }

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { !isMasterDutyOn },
                            set: { isMasterDutyOn = !$0 }
                        ))
                        .labelsHidden()
                        .toggleStyle(SwitchToggleStyle(tint: Color(red: 0.94, green: 0.25, blue: 0.45)))
                    }
                    .padding(14)
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Daily Operating Matrix
                    VStack(spacing: 8) {
                        ForEach(0..<dayNames.count, id: \.self) { i in
                            HStack {
                                Text(dayNames[i])
                                    .font(PPFont.bold(14))
                                    .foregroundColor(Color(UIColor.label))

                                Spacer()

                                if workingDays[i] {
                                    HStack(spacing: 4) {
                                        Text("8:00 ص - 8:00 م")
                                            .font(PPFont.medium(12))
                                            .foregroundColor(Color(red: 0.13, green: 0.77, blue: 0.36))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color(red: 0.13, green: 0.77, blue: 0.36).opacity(0.1), in: Capsule())
                                } else {
                                    Text(isRTL ? "مغلق (عطلة)" : "Closed (Off)")
                                        .font(PPFont.regular(12))
                                        .foregroundColor(Color(UIColor.secondaryLabel))
                                }

                                Toggle("", isOn: $workingDays[i])
                                    .labelsHidden()
                                    .toggleStyle(SwitchToggleStyle(tint: Color(red: 0.13, green: 0.77, blue: 0.36)))
                            }
                            .padding(.vertical, 8)

                            if i < dayNames.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Save Button
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onDismiss()
                    } label: {
                        Text(isRTL ? "اعتماد وحفظ جدول العمل" : "Save Operating Schedule")
                            .font(PPFont.bold(16))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Color(red: 0.94, green: 0.25, blue: 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.top, 10)
                }
                .padding(.horizontal, 20)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Curated Starter Template Launcher View

public struct PPServiceTemplatePickerSheetView: View {
    public var onSelectTemplate: (PPServiceModel) -> Void
    public var onDismiss: () -> Void

    private var isRTL: Bool { Language.isRTL() }

    private struct TemplateItem: Identifiable {
        let id = UUID()
        let title: String
        let desc: String
        let price: Double
        let duration: String
        let category: String
        let icon: String
    }

    private let templates: [TemplateItem] = [
        TemplateItem(
            title: Language.isRTL() ? "باقة الحلاقة والعناية الملكية" : "Royal Grooming Package",
            desc: Language.isRTL() ? "قص فندقي، تقليم أظافر، تنظيف أذنين واستحمام عطري فاخر." : "Professional styling, nail clipping, ear cleaning and premium bath.",
            price: 180.0,
            duration: "60 دقيقة",
            category: "عناية وحلاقة",
            icon: "scissors"
        ),
        TemplateItem(
            title: Language.isRTL() ? "استحمام طبي وعناية بالجلد" : "Medicated Bath & Coat Care",
            desc: Language.isRTL() ? "معالجة القشرة، إزالة الروائح، وترطيب الفرو بشامبو عضوي معتمد." : "Anti-dandruff, odor elimination and organic coat moisturizing.",
            price: 120.0,
            duration: "45 دقيقة",
            category: "عناية وحلاقة",
            icon: "drop.fill"
        ),
        TemplateItem(
            title: Language.isRTL() ? "جلسة تدريب وتعديل سلوك" : "Behavioral Training Session",
            desc: Language.isRTL() ? "تدريب طاعة أساسي، معالجة فرط الحركة والنباح تحت إشراف مدرب معتمد." : "Basic obedience, excess barking correction with certified trainer.",
            price: 250.0,
            duration: "60 دقيقة",
            category: "تدريب وتأهيل",
            icon: "figure.walk"
        ),
        TemplateItem(
            title: Language.isRTL() ? "استضافة فندقية يومية شاملة" : "Daycare & Full Boarding",
            desc: Language.isRTL() ? "إقامة مكيفة، وجبات مخصصة، ساعات لعب ومراقبة بالكاميرات." : "Air-conditioned suites, custom meals, play hours and CCTV watch.",
            price: 150.0,
            duration: "يومي",
            category: "استضافة ورعاية",
            icon: "house.fill"
        ),
        TemplateItem(
            title: Language.isRTL() ? "قص أظافر وعناية بالأقدام" : "Nail Trimming & Paw Care",
            desc: Language.isRTL() ? "تقليم آمن وسريع للأظافر مع دهان مرطب لحماية وسائد الأقدام." : "Safe clipping with moisturizing paw balm application.",
            price: 60.0,
            duration: "20 دقيقة",
            category: "عناية وحلاقة",
            icon: "pawprint.fill"
        )
    ]

    public var body: some View {
        VStack(spacing: 18) {
            Capsule()
                .fill(Color(UIColor.separator))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRTL ? "نماذج الخدمات الجاهزة" : "Starter Service Templates")
                        .font(PPFont.bold(18))
                        .foregroundColor(Color(UIColor.label))
                    Text(isRTL ? "أطلق عروضك الاحترافية بلمسة واحدة" : "Launch professional offers in seconds")
                        .font(PPFont.regular(12))
                        .foregroundColor(Color(UIColor.secondaryLabel))
                }

                Spacer()

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    ForEach(templates) { tmpl in
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            let model = PPServiceModel()
                            model.title = tmpl.title
                            model.descriptionText = tmpl.desc
                            model.price = tmpl.price
                            model.currency = "QAR"
                            model.category = tmpl.category
                            model.isAvailable = true
                            onSelectTemplate(model)
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    Circle()
                                        .fill(Color(red: 0.94, green: 0.25, blue: 0.45).opacity(0.12))
                                    Image(systemName: tmpl.icon)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(Color(red: 0.94, green: 0.25, blue: 0.45))
                                }
                                .frame(width: 48, height: 48)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(tmpl.title)
                                            .font(PPFont.bold(15))
                                            .foregroundColor(Color(UIColor.label))
                                        Spacer()
                                        Text(String(format: "%.0f QAR", tmpl.price))
                                            .font(PPFont.bold(14))
                                            .foregroundColor(Color(red: 0.13, green: 0.77, blue: 0.36))
                                    }

                                    Text(tmpl.desc)
                                        .font(PPFont.regular(12))
                                        .foregroundColor(Color(UIColor.secondaryLabel))
                                        .lineLimit(2)

                                    HStack(spacing: 6) {
                                        Text(tmpl.category)
                                            .font(PPFont.medium(11))
                                            .foregroundColor(Color(red: 0.94, green: 0.25, blue: 0.45))
                                        Text("· ⏱️ \(tmpl.duration)")
                                            .font(PPFont.regular(11))
                                            .foregroundColor(Color(UIColor.secondaryLabel))
                                    }
                                    .padding(.top, 2)
                                }
                            }
                            .padding(14)
                            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: Color.black.opacity(0.03), radius: 6, x: 0, y: 2)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }
}

// MARK: - UIKit Objective-C Hosting Bridge

@objc(PPProviderServicesHostingController)
public final class PPProviderServicesHostingController: UIViewController {
    private var store = PPServiceCockpitStore()
    private var hostingController: UIHostingController<PPProviderServicesReinventionView>?

    @objc public var onDismissRequested: (() -> Void)? = nil
    @objc public var onAddServiceRequested: (() -> Void)? = nil
    @objc public var onEditServiceRequested: ((PPServiceModel) -> Void)? = nil
    @objc public var onServiceDetailRequested: ((PPServiceModel) -> Void)? = nil
    @objc public var onOpenScheduleRequested: (() -> Void)? = nil
    @objc public var onOpenTemplatePickerRequested: (() -> Void)? = nil
    @objc public var onOpenPipelineRequested: (() -> Void)? = nil

    @objc public func updateWithServices(_ services: [PPServiceModel]) {
        self.store.updateFromServices(services)
    }

    @objc public var onRetryBookings: (() -> Void)? {
        didSet { store.retryBookings = onRetryBookings }
    }
    @objc public func offersUnavailable() { store.offersUnavailable() }
    @objc public func bookingsUnavailable() { store.bookingsUnavailable() }
    @objc public func offersReadDenied() { store.offersUnavailable(denied: true) }
    @objc public func bookingsReadDenied() { store.bookingsUnavailable(denied: true) }
    @objc public func retryStarted() { store.retryStarted() }
    @objc public func endServiceSession() { store.sessionEnded() }

    @objc(focusRequestID:) public func focusRequest(_ id: String) {
        store.openBookings(focus: id)
    }

    @objc public func updateWithBookings(_ bookings: [PPServiceBookingItem]) {
        self.store.updateFromBookings(bookings)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.systemGroupedBackground

        let rootView = PPProviderServicesReinventionView(
            store: self.store,
            onDismiss: { [weak self] in
                if let onDismiss = self?.onDismissRequested {
                    onDismiss()
                } else if let nav = self?.navigationController {
                    nav.popViewController(animated: true)
                } else {
                    self?.dismiss(animated: true, completion: nil)
                }
            },
            onAddService: { [weak self] in
                self?.onAddServiceRequested?()
            },
            onEditService: { [weak self] item in
                guard let self, let model = self.store.editingModel(for: item) else { return }
                self.onEditServiceRequested?(model)
            },
            onServiceDetail: { [weak self] item in
                guard let self, let model = self.store.editingModel(for: item) else { return }
                self.onServiceDetailRequested?(model)
            },
            onOpenSchedule: { [weak self] in
                self?.onOpenScheduleRequested?()
            },
            onOpenTemplatePicker: { [weak self] in
                self?.onOpenTemplatePickerRequested?()
            },
            onOpenPipeline: { [weak self] in
                self?.onOpenPipelineRequested?()
            }
        )

        let host = UIHostingController(rootView: rootView)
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
