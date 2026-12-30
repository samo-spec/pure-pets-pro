//
//  PPAccessoryVariantSection.swift
//  PurePetsPro
//
//  Category-defining Product Options & Combinations Matrix Studio for Pure Pets Pro.
//  Bridges SwiftUI multi-axis variant management into the UIKit provider experience.
//

import SwiftUI
import Combine
import UIKit
import PhotosUI
import FirebaseFunctions

// MARK: - SwiftUI Colour Bridge

extension PPAccessoryVariantColor {
    var uiColorValue: Color { Color(uiColor: uiColor) }
}

// MARK: - Predefined Colour Library

enum PPAccessoryVariantColorLibrary {
    static let entries: [PPAccessoryVariantColor] = [
        .init(identifier: "black", nameAr: "أسود", nameEn: "Black", hex: "#111111"),
        .init(identifier: "white", nameAr: "أبيض", nameEn: "White", hex: "#FFFFFF"),
        .init(identifier: "grey", nameAr: "رمادي", nameEn: "Grey", hex: "#9E9E9E"),
        .init(identifier: "beige", nameAr: "بيج", nameEn: "Beige", hex: "#D7C4A3"),
        .init(identifier: "brown", nameAr: "بني", nameEn: "Brown", hex: "#6D4C41"),
        .init(identifier: "crimson-red", nameAr: "أحمر", nameEn: "Red", hex: "#D71920"),
        .init(identifier: "rose-pink", nameAr: "وردي", nameEn: "Pink", hex: "#EC6F9C"),
        .init(identifier: "amber-orange", nameAr: "برتقالي", nameEn: "Orange", hex: "#F08A24"),
        .init(identifier: "sun-yellow", nameAr: "أصفر", nameEn: "Yellow", hex: "#F6C445"),
        .init(identifier: "forest-green", nameAr: "أخضر", nameEn: "Green", hex: "#2E7D32"),
        .init(identifier: "teal", nameAr: "أزرق مخضر", nameEn: "Teal", hex: "#00897B"),
        .init(identifier: "ocean-blue", nameAr: "أزرق", nameEn: "Blue", hex: "#1B6CA8"),
        .init(identifier: "navy", nameAr: "كحلي", nameEn: "Navy", hex: "#1A237E"),
        .init(identifier: "violet", nameAr: "بنفسجي", nameEn: "Violet", hex: "#6A3AB2"),
    ]
}

// MARK: - Failure State

struct PPAccessoryVariantFailureState {
    public let message: String
    public let recovery: PPAccessoryVariantRecovery
    public let affectedProductIds: [String]
    public let validationMessages: [String]

    public init(error: Error) {
        if let serviceError = error as? PPAccessoryVariantServiceError {
            message = serviceError.errorDescription ?? ""
            recovery = serviceError.recovery
            validationMessages = serviceError.validationMessages
            if case .server(let typed) = serviceError {
                affectedProductIds = typed.affectedProductIds
            } else {
                affectedProductIds = []
            }
            return
        }
        let typed = PPAccessoryVariantError.error(from: error as NSError)
        message = typed.message
        recovery = typed.recovery
        affectedProductIds = typed.affectedProductIds
        validationMessages = []
    }

    public init(message: String, recovery: PPAccessoryVariantRecovery) {
        self.message = message
        self.recovery = recovery
        self.affectedProductIds = []
        self.validationMessages = []
    }

    public var allowsSameCommandRetry: Bool { recovery == .retrySameCommand }
    public var preservesDraft: Bool { recovery != .fatal }

    public var actionTitle: String? {
        switch recovery {
        case .correctInput:
            return nil
        case .reloadAndCompare:
            return Language.get("Variant_Recovery_Reload", alter: "إعادة التحميل والمقارنة")
        case .retrySameCommand:
            return Language.get("Variant_Recovery_Retry", alter: "إعادة المحاولة")
        case .transferPublicListingFirst:
            return Language.get("Variant_Recovery_TransferListing", alter: "نقل العرض ثم الحفظ")
        case .treatAsApplied:
            return Language.get("Variant_Recovery_Refresh", alter: "تحديث للتحقق")
        case .permissionDenied, .fatal:
            return nil
        }
    }

    public var iconName: String {
        switch recovery {
        case .correctInput: return "exclamationmark.triangle.fill"
        case .reloadAndCompare: return "arrow.triangle.2.circlepath"
        case .retrySameCommand: return "arrow.clockwise"
        case .transferPublicListingFirst: return "arrow.left.arrow.right"
        case .treatAsApplied: return "checkmark.seal"
        case .permissionDenied: return "lock.fill"
        case .fatal: return "xmark.octagon.fill"
        }
    }

    public var tint: Color {
        switch recovery {
        case .treatAsApplied: return AdminSurface.emerald
        case .permissionDenied, .fatal: return AdminSurface.crimson
        default: return AdminSurface.amber
        }
    }
}

// MARK: - Section Model

@MainActor
final class PPAccessoryVariantSectionModel: ObservableObject {
    @Published public private(set) var baseline: PPAccessoryVariantFamily?
    @Published public var draft: PPAccessoryVariantFamily?
    @Published public var selectedProductId: String = ""
    @Published public private(set) var rootAccessory: PetAccessory?
    @Published public private(set) var rootAccessoryRevision: Int = 0
    public var onRootAccessoryUpdated: ((PetAccessory) -> Void)?
    var onInventoryReloadRequired: (() -> Void)?

    @Published public private(set) var isLoading = false
    @Published public private(set) var isSaving = false
    @Published public private(set) var validationMessages: [String] = []
    @Published public var failure: PPAccessoryVariantFailureState? {
        didSet { if failure != nil { confirmation = nil } }
    }
    @Published public var confirmation: String? {
        didSet { if confirmation != nil { failure = nil } }
    }

    @Published var stagedImages: [String: [PPAccessoryVariantStagedImage]] = [:]
    @Published public var retainedImageURLs: [String: [String]] = [:]
    @Published public private(set) var isSavingMedia = false
    @Published public private(set) var isCreatingVariant = false
    @Published public private(set) var isDissolving = false

    private var originalImageURLs: [String: [String]] = [:]
    private var imageMetadataByURL: [String: [String: Any]] = [:]
    private var pendingMediaCommandId: [String: String] = [:]
    private var pendingCommandId: String?
    @Published private var pendingSaveDraft: PPAccessoryVariantFamily?

    private var pendingVariantCreateCommandId: String?
    private var pendingVariantAttachCommandId: String?
    private var pendingVariantAttachDraft: PPAccessoryVariantFamily?
    private struct VariantCreationIntent {
        let ownerID: String
        let branchID: String
        let rootID: String
        let familyID: String
        let options: [String: String]
        let color: PPAccessoryVariantColor
        let sku: String
        let barcode: String
        let retailPrice: Double
        let wholesalePrice: Double?
        let costPrice: Double?
        let quantity: Int
        let images: [UIImage]

        func matches(_ other: Self) -> Bool {
            ownerID == other.ownerID && branchID == other.branchID && rootID == other.rootID &&
            familyID == other.familyID && options == other.options && color.isEqual(other.color) &&
            sku == other.sku && barcode == other.barcode && retailPrice == other.retailPrice &&
            wholesalePrice == other.wholesalePrice && costPrice == other.costPrice &&
            quantity == other.quantity && images.elementsEqual(other.images, by: { $0 === $1 })
        }
    }

    private var pendingVariantCreationIntent: VariantCreationIntent?
    private var pendingVariantTemplate: PetAccessory?
    private var pendingCreatedVariantProductID: String?
    private var pendingAttachedFamilyRevision: Int?
    private var pendingVariantMediaRevision: Int?
    private var pendingVariantMediaAcknowledged = false
    var hasPendingVariantCreation: Bool { pendingVariantCreationIntent != nil }

    private let inventoryGeneration = PPProSessionCoordinator.shared().sessionGeneration
    public var canManageVariants: Bool {
        currentInventoryScope
    }
    // Provider inventory has no authorized unit-cost read or write contract.
    public var canViewCosts: Bool { false }

    // Keep an uncertain command immutable without trapping the user in the sheet.
    var isWriting: Bool { isSaving || isSavingMedia || isCreatingVariant || isDissolving }
    var blocksIdentityChanges: Bool { isWriting || hasUncommittedVariantWork }
    var hasPendingFamilySave: Bool { pendingSaveDraft != nil }
    public var isEditingLocked: Bool { isWriting || hasPendingFamilySave || hasPendingVariantCreation }

    public var hasPendingStudioSave: Bool {
        hasPendingFamilySave || hasPendingVariantCreation
    }

    public var isDirty: Bool {
        guard let draft else { return false }
        return draft.hasChanges(comparedTo: baseline)
    }

    public var selectedVariant: PPAccessoryVariant? {
        guard let draft, !selectedProductId.isEmpty else { return nil }
        return draft.variant(forProductId: selectedProductId)
    }

    public var isLegacyUngrouped: Bool { draft?.isLegacySingleVariant ?? false }

    public var usedColorIdentifiers: Set<String> {
        Set((draft?.variants ?? []).map(\.color.identifier).filter { !$0.isEmpty })
    }

    // The standalone host supplies its own callbacks. Inline editors subscribe
    // without retaining their SwiftUI parent or replaying an old commit.
    let identityUpdates = PassthroughSubject<PetAccessory, Never>()
    let inventoryInvalidations = PassthroughSubject<Void, Never>()

    public init() {
        onRootAccessoryUpdated = { [updates = self.identityUpdates] in updates.send($0) }
        onInventoryReloadRequired = { [invalidations = self.inventoryInvalidations] in invalidations.send(()) }
    }

    // MARK: - Load

    public func load(for accessory: PetAccessory) async {
        rootAccessory = accessory
        rootAccessoryRevision = max(1, accessory.revision)
        isLoading = true
        failure = nil
        defer { if rootAccessory === accessory { isLoading = false } }
        do {
            let family = try await PPAccessoryVariantService.shared.resolveFamily(for: accessory)
            guard rootAccessory === accessory, !Task.isCancelled else { return }
            guard currentInventoryScope else {
                throw PPAccessoryVariantServiceError.notAuthenticated
            }
            apply(loaded: family)
        } catch {
            guard rootAccessory === accessory, !Task.isCancelled else { return }
            let nsError = error as NSError
            print("[PPAccessoryVariantSection] resolveFamily failed product=\(accessory.accessoryID ?? "nil") family=\(accessory.productFamilyId ?? "<none>") error=\(nsError.localizedDescription)")
            failure = PPAccessoryVariantFailureState(error: error)
        }
    }

    public func load(for marketItem: PPProviderMarketItem) async {
        await load(for: marketItem.asPetAccessory())
    }

    public func reload() async {
        if let root = rootAccessory {
            await load(for: root)
        }
    }

    public func loadAccessory(forProductId productId: String) async throws -> PetAccessory {
        try await PPAccessoryVariantService.shared.loadProduct(productId: productId)
    }

    public func showsAssignments(for option: PPAccessoryOptionDefinition) -> Bool {
        guard let draft else { return false }
        let isNewDimension = baseline?.optionDefinitions.contains(where: { $0.id == option.id }) != true
        return isNewDimension || draft.variants.contains { variant in
            !option.values.contains { $0.id == variant.selectedOptions[option.id] }
        }
    }

    public func selectOptionValue(_ valueId: String, optionId: String, productId: String) {
        guard canManageVariants, !isEditingLocked, let draft,
              let definition = draft.optionDefinitions.first(where: { $0.id == optionId }),
              definition.values.contains(where: { $0.id == valueId }),
              let variant = draft.variant(forProductId: productId) else { return }
        if let baseline, !baseline.familyId.isEmpty,
           baseline.optionDefinitions.contains(where: { $0.id == optionId }),
           let previous = baseline.variant(forProductId: productId)?.selectedOptions[optionId], previous != valueId {
            failure = PPAccessoryVariantFailureState(message: Language.get("Options_Error_IdentityImmutable", alter: "لا يمكن تغيير قيمة خيار محفوظ لصنف موجود. أنشئ متغيرًا جديدًا للتوليفة الجديدة للحفاظ على المخزون والسجل."), recovery: .correctInput)
            return
        }
        variant.selectedOptions[optionId] = valueId
        variant.combinationKey = PPAccessoryVariantFamily.combinationKey(from: variant.selectedOptions)
        self.draft = draft
        revalidate()
    }

    private func apply(loaded family: PPAccessoryVariantFamily) {
        family.autoBindMissingOptionSelections()
        baseline = family
        let workingDraft = family.copyForEditing()
        workingDraft.autoBindMissingOptionSelections()
        draft = workingDraft
        if selectedProductId.isEmpty || family.variant(forProductId: selectedProductId) == nil {
            selectedProductId = family.defaultVariantProductId.isEmpty
                ? (family.variants.first?.productId ?? "")
                : family.defaultVariantProductId
        }
        if let root = rootAccessory, let matched = family.variant(forProductId: root.accessoryID) {
            if matched.revision > root.revision {
                root.revision = matched.revision
            }
            root.barcode = matched.barcode
            root.sku = matched.sku
            root.quantity = matched.quantity
            root.isDefaultVariant = matched.isDefault
            root.variantSortOrder = matched.sortOrder
            rootAccessoryRevision = max(rootAccessoryRevision, root.revision)
        } else if let root = rootAccessory {
            rootAccessoryRevision = max(rootAccessoryRevision, root.revision)
        }
        retainedImageURLs = [:]
        originalImageURLs = [:]
        stagedImages = [:]
        imageMetadataByURL = [:]
        for variant in family.variants {
            let urls = variant.media.compactMap { $0.isUploaded ? $0.remoteURL : nil }
            retainedImageURLs[variant.productId] = urls
            originalImageURLs[variant.productId] = urls
            for media in variant.media where media.isUploaded {
                imageMetadataByURL[media.remoteURL] = media.metadataPayload()
            }
        }
        validationMessages = []
    }

    /// Only committed commands notify the parent editor. Loading or closing the
    /// studio must not replace an unsaved form with a partial family projection.
    private func publishCommittedRoot() async throws {
        guard let id = rootAccessory?.accessoryID, !id.isEmpty else { return }
        let product = try await PPAccessoryVariantService.shared.loadProduct(productId: id)
        guard currentInventoryScope, product.ownerID == rootAccessory?.ownerID,
              product.branchID == rootAccessory?.branchID, product.accessoryID == id
        else { throw PPAccessoryVariantServiceError.notAuthenticated }
        rootAccessory = product
        rootAccessoryRevision = max(rootAccessoryRevision, product.revision)
        onRootAccessoryUpdated?(product)
    }

    private func refreshCommittedCatalog(productId: String) async throws {
        let product = try await PPAccessoryVariantService.shared.loadProduct(productId: productId)
        guard currentInventoryScope, product.ownerID == rootAccessory?.ownerID,
              product.branchID == rootAccessory?.branchID, product.accessoryID == productId
        else { throw PPAccessoryVariantServiceError.notAuthenticated }
        if let index = draft?.variants.firstIndex(where: { $0.productId == productId }), let variant = draft?.variants[index] {
            draft?.variants[index] = variant.refreshingCatalog(from: product)
        }
        if let index = baseline?.variants.firstIndex(where: { $0.productId == productId }), let variant = baseline?.variants[index] {
            baseline?.variants[index] = variant.refreshingCatalog(from: product)
        }
        if rootAccessory?.accessoryID == productId {
            rootAccessory = product
            rootAccessoryRevision = product.revision
            onRootAccessoryUpdated?(product)
        }
    }

    // MARK: - Media

    public func images(forProductId productId: String) -> [String] {
        retainedImageURLs[productId] ?? []
    }

    func staged(forProductId productId: String) -> [PPAccessoryVariantStagedImage] {
        stagedImages[productId] ?? []
    }

    public func totalImageCount(forProductId productId: String) -> Int {
        images(forProductId: productId).count + staged(forProductId: productId).count
    }

    public func canAddImage(forProductId productId: String) -> Bool {
        totalImageCount(forProductId: productId) < PPAccessoryVariantMediaService.maxImagesPerVariant
    }

    public func addImages(_ images: [UIImage], forProductId productId: String) {
        guard !images.isEmpty else { return }
        var current = stagedImages[productId] ?? []
        let room = PPAccessoryVariantMediaService.maxImagesPerVariant - totalImageCount(forProductId: productId)
        guard room > 0 else { return }
        current.append(contentsOf: images.prefix(room).map { PPAccessoryVariantStagedImage(image: $0) })
        stagedImages[productId] = current
    }

    public func removeUploadedImage(at index: Int, forProductId productId: String) {
        guard var urls = retainedImageURLs[productId], urls.indices.contains(index) else { return }
        urls.remove(at: index)
        retainedImageURLs[productId] = urls
    }

    public func removeStagedImage(id: UUID, forProductId productId: String) {
        guard var current = stagedImages[productId] else { return }
        current.removeAll { $0.id == id }
        stagedImages[productId] = current
    }

    public func makePrimaryImage(at index: Int, forProductId productId: String) {
        guard var urls = retainedImageURLs[productId], urls.indices.contains(index), index > 0 else { return }
        let url = urls.remove(at: index)
        urls.insert(url, at: 0)
        retainedImageURLs[productId] = urls
    }

    // This product has a confirmed catalog ID, but it is not a family member
    // yet. Retain the uploaded URLs until readback confirms the photo command.
    private func saveMedia(for product: PetAccessory, intent: VariantCreationIntent,
                           current: PPAccessoryVariantFamily) async throws -> PetAccessory {
        let productId = product.accessoryID
        guard !intent.images.isEmpty else { return product }
        guard productId == pendingCreatedVariantProductID, !productId.isEmpty,
              (product.productFamilyId ?? "").isEmpty else { throw PPAccessoryVariantServiceError.invalidResponse }
        isSavingMedia = true
        defer { isSavingMedia = false }

        var staged = stagedImages[productId] ?? intent.images.map { PPAccessoryVariantStagedImage(image: $0) }
        guard staged.map(\.image).elementsEqual(intent.images, by: { $0 === $1 }) else {
            throw PPAccessoryVariantServiceError.invalidResponse
        }
        // A lost write response or readback must not issue a second media write.
        if !product.imageURLsArray.isEmpty {
            guard staged.count == product.imageURLsArray.count,
                  staged.compactMap(\.uploadedURL) == product.imageURLsArray else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            return product
        }
        guard pendingVariantAttachCommandId == nil, !pendingVariantMediaAcknowledged,
              pendingVariantMediaRevision == nil || pendingVariantMediaRevision == product.revision,
              (product.imageMeta ?? []).isEmpty else {
            throw PPAccessoryVariantServiceError.invalidResponse
        }
        let media = PPAccessoryVariantMediaService.shared
        defer { stagedImages[productId] = staged }
        try await media.uploadStagedImages(&staged, productId: productId, colorId: intent.color.identifier)
        try requireCurrentCreation(intent, current: current)
        let commit = media.commit(productId: productId, retainedURLs: [], staged: staged,
                                  previousURLs: [], metadataByURL: [:])
        guard commit.imageURLs.count == intent.images.count else { throw PPAccessoryVariantServiceError.invalidResponse }
        let commandId = pendingMediaCommandId[productId] ?? "variant-media-\(UUID().uuidString)"
        pendingMediaCommandId[productId] = commandId
        pendingVariantMediaRevision = product.revision
        try await media.persist(commit, commandId: commandId, expectedRevision: product.revision)
        pendingVariantMediaAcknowledged = true
        try requireCurrentCreation(intent, current: current)
        let refreshed = try await PPAccessoryVariantService.shared.loadProduct(productId: productId)
        try requireCurrentCreation(intent, current: current)
        guard refreshed.accessoryID == productId, refreshed.ownerID == intent.ownerID,
              refreshed.branchID == intent.branchID, refreshed.revision > product.revision,
              refreshed.imageURLsArray == commit.imageURLs, (refreshed.productFamilyId ?? "").isEmpty
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        return refreshed
    }

    // MARK: - Mutations

    public func select(productId: String) {
        selectedProductId = productId
    }

    public func updateColor(_ color: PPAccessoryVariantColor, forProductId productId: String) {
        guard let draft, let index = draft.variants.firstIndex(where: { $0.productId == productId }) else { return }
        let existing = draft.variants[index]
        var updatedOptions = existing.selectedOptions
        if let colorDef = draft.optionDefinitions.first(where: { $0.isColorOption }) {
            updatedOptions[colorDef.id] = color.identifier
        }
        updatedOptions[PPAccessoryVariantContract.axisColor] = color.identifier
        let updatedKey = PPAccessoryVariantFamily.combinationKey(from: updatedOptions)
        draft.variants[index] = PPAccessoryVariant(
            productId: existing.productId,
            color: color,
            sortOrder: existing.sortOrder,
            isArchived: existing.isArchived,
            isDefault: existing.isDefault,
            sku: existing.sku,
            barcode: existing.barcode,
            primaryImageURL: existing.primaryImageURL,
            quantity: existing.quantity,
            retailPrice: existing.retailPrice,
            wholesalePrice: existing.wholesalePrice,
            costPrice: existing.costPrice,
            hasResolvedRetailPrice: existing.hasResolvedRetailPrice,
            showInAppMarket: existing.showInAppMarket,
            revision: existing.revision,
            media: existing.media,
            selectedOptions: updatedOptions,
            combinationKey: updatedKey
        )
        if draft.optionDefinitions.isEmpty {
            draft.optionDefinitions = [PPAccessoryOptionDefinition.synthesizeColorOption(fromVariants: draft.variants)]
        }
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        revalidate()
    }

    @discardableResult
    public func convertWithPresetOption(_ option: PPAccessoryOptionDefinition) -> Bool {
        guard !isLoading, !isEditingLocked, let draft, draft.isLegacySingleVariant,
              !option.values.isEmpty else { return false }
        guard canManageVariants else {
            failure = PPAccessoryVariantFailureState(
                message: Language.get("Options_ReadOnlyBody", alter: nil), recovery: .permissionDenied
            )
            return false
        }
        draft.isLegacySingleVariant = false
        draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric
        draft.optionDefinitions = [option]

        if let firstVariant = draft.variants.first {
            let previousColor = firstVariant.color.identifier.isEmpty
                ? PPAccessoryVariantColor.standardNeutral
                : firstVariant.color
            let initialColor = option.isColorOption
                ? (option.values.first?.toVariantColor() ?? previousColor) : previousColor
            let defaultValId = option.values.first?.id ?? ""
            let updatedVariant = PPAccessoryVariant(
                productId: firstVariant.productId,
                color: initialColor,
                sortOrder: firstVariant.sortOrder,
                isArchived: firstVariant.isArchived,
                isDefault: true,
                sku: firstVariant.sku,
                barcode: firstVariant.barcode,
                primaryImageURL: firstVariant.primaryImageURL,
                quantity: firstVariant.quantity,
                retailPrice: firstVariant.retailPrice,
                wholesalePrice: firstVariant.wholesalePrice,
                costPrice: firstVariant.costPrice,
                hasResolvedRetailPrice: firstVariant.hasResolvedRetailPrice,
                showInAppMarket: firstVariant.showInAppMarket,
                revision: firstVariant.revision,
                media: firstVariant.media,
                selectedOptions: defaultValId.isEmpty ? [:] : [option.id: defaultValId],
                combinationKey: defaultValId.isEmpty ? "" : "\(option.id)=\(defaultValId)"
            )
            draft.variants = [updatedVariant]
        }
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        revalidate()
        return true
    }

    public func setDefault(productId: String) {
        guard let draft else { return }
        guard let target = draft.variant(forProductId: productId), !target.isArchived else { return }
        draft.defaultVariantProductId = productId
        for index in draft.variants.indices {
            draft.variants[index].isDefault = draft.variants[index].productId == productId
        }
        self.draft = draft
        revalidate()
    }

    public func setArchived(_ archived: Bool, forProductId productId: String) {
        guard let draft, let index = draft.variants.firstIndex(where: { $0.productId == productId }) else { return }
        draft.variants[index].isArchived = archived
        if archived, draft.defaultVariantProductId == productId,
           let replacement = draft.variants.first(where: { !$0.isArchived }) {
            draft.defaultVariantProductId = replacement.productId
            for i in draft.variants.indices {
                draft.variants[i].isDefault = draft.variants[i].productId == replacement.productId
            }
        }
        self.draft = draft
        revalidate()
    }

    public func toggleArchive(forProductId productId: String) {
        guard let current = draft?.variant(forProductId: productId) else { return }
        setArchived(!current.isArchived, forProductId: productId)
    }

    public func move(productId: String, by offset: Int) {
        guard let draft, let index = draft.variants.firstIndex(where: { $0.productId == productId }) else { return }
        let target = index + offset
        guard draft.variants.indices.contains(target) else { return }
        draft.variants.swapAt(index, target)
        for (position, _) in draft.variants.enumerated() {
            draft.variants[position].sortOrder = position
        }
        self.draft = draft
        revalidate()
    }

    public func removeVariant(productId: String) {
        guard let draft else { return }
        guard draft.variants.count > 1 else {
            failure = PPAccessoryVariantFailureState(
                message: Language.get("Variant_Error_CannotDeleteOnlyVariant", alter: "لا يمكن حذف المتغير الوحيد في المنتج."),
                recovery: .correctInput
            )
            return
        }
        guard let targetIndex = draft.variants.firstIndex(where: { $0.productId == productId }) else { return }
        let targetVariant = draft.variants[targetIndex]
        let isDefault = targetVariant.isDefault
        draft.variants.remove(at: targetIndex)
        for (pos, _) in draft.variants.enumerated() {
            draft.variants[pos].sortOrder = pos
        }
        if isDefault, let first = draft.variants.first {
            first.isDefault = true
            draft.defaultVariantProductId = first.productId
        }
        if selectedProductId == productId {
            selectedProductId = draft.variants.first?.productId ?? ""
        }
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        confirmation = Language.get("Variant_Delete_Confirmed", alter: "تم حذف المتغير من المجموعة بنجاح.")
        revalidate()
    }

    // MARK: - Options Mutations

    public func addOption(_ option: PPAccessoryOptionDefinition) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        guard draft.optionDefinitions.count < PPAccessoryVariantContract.maxOptionsPerFamily else { return }
        guard !draft.optionDefinitions.contains(where: { $0.id == option.id || $0.key == option.key }) else { return }
        draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric
        draft.isLegacySingleVariant = false
        var updated = draft.optionDefinitions
        var newOption = option
        newOption.sortOrder = updated.count
        updated.append(newOption)
        draft.optionDefinitions = updated
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        revalidate()
    }

    public func removeOption(withId id: String) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        if let message = draft.optionRemovalMessage(id: id) {
            failure = PPAccessoryVariantFailureState(message: message, recovery: .correctInput)
            return
        }
        draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric
        var updated = draft.optionDefinitions
        updated.removeAll { $0.id == id }
        for (index, opt) in updated.enumerated() { opt.sortOrder = index }
        draft.optionDefinitions = updated
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        failure = nil
        revalidate()
    }

    public func moveOptionEarlier(id: String) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        guard let index = draft.optionDefinitions.firstIndex(where: { $0.id == id }), index > 0 else { return }
        var updated = draft.optionDefinitions
        updated.swapAt(index, index - 1)
        for (i, opt) in updated.enumerated() { opt.sortOrder = i }
        draft.optionDefinitions = updated
        self.draft = draft
        revalidate()
    }

    public func moveOptionLater(id: String) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        guard let index = draft.optionDefinitions.firstIndex(where: { $0.id == id }), index < draft.optionDefinitions.count - 1 else { return }
        var updated = draft.optionDefinitions
        updated.swapAt(index, index + 1)
        for (i, opt) in updated.enumerated() { opt.sortOrder = i }
        draft.optionDefinitions = updated
        self.draft = draft
        revalidate()
    }

    public func addOptionValue(_ value: PPAccessoryOptionValue, toOptionWithId optionId: String) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        guard let optIndex = draft.optionDefinitions.firstIndex(where: { $0.id == optionId }) else { return }
        let option = draft.optionDefinitions[optIndex]
        guard option.values.count < PPAccessoryVariantContract.maxValuesPerOption else { return }
        guard !option.values.contains(where: { $0.id == value.id || $0.canonicalValue.lowercased() == value.canonicalValue.lowercased() }) else { return }
        draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric
        var updatedValues = option.values
        var newValue = value
        newValue.sortOrder = updatedValues.count
        updatedValues.append(newValue)
        option.values = updatedValues
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        revalidate()
    }

    public func removeOptionValue(valueId: String, fromOptionWithId optionId: String) {
        guard canManageVariants, !isEditingLocked, let draft else { return }
        guard !isOptionValueInUse(valueId: valueId, optionId: optionId) else {
            failure = PPAccessoryVariantFailureState(message: Language.get("Options_Error_ValueInUse", alter: "هذه القيمة مرتبطة بصنف موجود. احتفظ بها، ويمكنك أرشفة الصنف من المصفوفة عند عدم الحاجة إليه."), recovery: .correctInput)
            return
        }
        guard let optIndex = draft.optionDefinitions.firstIndex(where: { $0.id == optionId }) else { return }
        let option = draft.optionDefinitions[optIndex]
        draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric
        var updatedValues = option.values
        updatedValues.removeAll { $0.id == valueId }
        for (index, val) in updatedValues.enumerated() { val.sortOrder = index }
        option.values = updatedValues
        draft.autoBindMissingOptionSelections()
        self.draft = draft
        revalidate()
    }

    public func moveOptionValueEarlier(valueId: String, inOptionWithId optionId: String) {
        guard let draft else { return }
        guard let optIndex = draft.optionDefinitions.firstIndex(where: { $0.id == optionId }) else { return }
        let option = draft.optionDefinitions[optIndex]
        guard let valIndex = option.values.firstIndex(where: { $0.id == valueId }), valIndex > 0 else { return }
        var updatedValues = option.values
        updatedValues.swapAt(valIndex, valIndex - 1)
        for (i, val) in updatedValues.enumerated() { val.sortOrder = i }
        option.values = updatedValues
        self.draft = draft
        revalidate()
    }

    public func moveOptionValueLater(valueId: String, inOptionWithId optionId: String) {
        guard let draft else { return }
        guard let optIndex = draft.optionDefinitions.firstIndex(where: { $0.id == optionId }) else { return }
        let option = draft.optionDefinitions[optIndex]
        guard let valIndex = option.values.firstIndex(where: { $0.id == valueId }), valIndex < option.values.count - 1 else { return }
        var updatedValues = option.values
        updatedValues.swapAt(valIndex, valIndex + 1)
        for (i, val) in updatedValues.enumerated() { val.sortOrder = i }
        option.values = updatedValues
        self.draft = draft
        revalidate()
    }

    public func isOptionValueInUse(valueId: String, optionId: String) -> Bool {
        guard let draft else { return false }
        for variant in draft.variants {
            if variant.selectedOptions[optionId] == valueId { return true }
            if optionId == PPAccessoryVariantContract.axisColor && variant.color.identifier == valueId { return true }
        }
        return false
    }

    // MARK: - Creation and Save

    private func requireCurrentCreation(_ intent: VariantCreationIntent,
                                        current: PPAccessoryVariantFamily) throws {
        guard currentInventoryScope, !isLoading, !Task.isCancelled, draft === current,
              current.familyId == intent.familyID, baseline?.familyId == intent.familyID,
              rootAccessory?.accessoryID == intent.rootID, rootAccessory?.ownerID == intent.ownerID,
              rootAccessory?.branchID == intent.branchID, !isDirty else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
    }

    // Only a definitive rejection of the initial create can release its key.
    // Timeouts, unknown replies and read failures may follow a committed write.
    private func creationRejected(_ error: Error) -> Bool {
        if let serviceError = error as? PPAccessoryVariantServiceError {
            if case .validationFailed = serviceError { return true }
            return false
        }
        let ns = error as NSError
        guard ns.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: ns.code) else { return false }
        switch code {
        case .alreadyExists:
            let details = ns.userInfo[FunctionsErrorDetailsKey] as? [String: Any]
            return details?["domainCode"] as? String == "CATALOG_IDENTIFIER_DUPLICATE"
        case .invalidArgument, .failedPrecondition, .permissionDenied, .unauthenticated, .notFound, .outOfRange:
            return true
        default:
            return false
        }
    }

    func retryPendingVariantCreation() async {
        guard let intent = pendingVariantCreationIntent else { return }
        _ = await createAndAttachVariant(color: intent.color, selectedOptions: intent.options,
            sku: intent.sku, barcode: intent.barcode, retailPrice: intent.retailPrice,
            wholesalePrice: intent.wholesalePrice, costPrice: intent.costPrice,
            quantity: intent.quantity, images: intent.images)
    }

    public func createAndAttachVariant(
        color: PPAccessoryVariantColor,
        selectedOptions: [String: String] = [:],
        sku: String,
        barcode: String,
        retailPrice: Double,
        wholesalePrice: Double?,
        costPrice: Double? = nil,
        quantity: Int = 0,
        images: [UIImage] = []
    ) async -> Bool {
        guard currentInventoryScope, !isLoading, !isWriting, !Task.isCancelled,
              let root = rootAccessory, let branchID = root.branchID, !root.accessoryID.isEmpty else { return false }
        let rootID = root.accessoryID
        let ownerID = root.ownerID
        if draft?.familyId.isEmpty == true || isDirty || pendingSaveDraft != nil {
            guard !hasPendingVariantCreation else {
                failure = PPAccessoryVariantFailureState(message: Language.get("Options_Create_Pending", alter: nil), recovery: .retrySameCommand)
                return false
            }
            await save()
            guard currentInventoryScope, !isLoading, !Task.isCancelled, rootAccessory?.accessoryID == rootID,
                  rootAccessory?.ownerID == ownerID, rootAccessory?.branchID == branchID,
                  failure == nil, !isDirty, pendingSaveDraft == nil, let saved = draft,
                  !saved.familyId.isEmpty, saved.familyId == rootAccessory?.productFamilyId else {
                if failure == nil, let message = validationMessages.first {
                    failure = PPAccessoryVariantFailureState(message: message, recovery: .correctInput)
                }
                return false
            }
        }
        guard let current = draft, !current.isLegacySingleVariant, !current.familyId.isEmpty,
              current.familyId == rootAccessory?.productFamilyId, current.familyId == baseline?.familyId,
              current.variant(forProductId: rootID) != nil, !current.isArchived else {
            failure = PPAccessoryVariantFailureState(
                message: Language.get("Variant_Add_SaveFamilyFirst", alter: "احفظ خيارات المنتج الحالي أولاً، ثم أضف متغيراً جديداً."),
                recovery: .correctInput
            )
            return false
        }
        guard color.validationMessage == nil else {
            failure = PPAccessoryVariantFailureState(message: color.validationMessage ?? "", recovery: .correctInput)
            return false
        }

        var requestedOptions: [String: String] = [:]
        if current.hasGenericOptions {
            for option in current.optionDefinitions {
                let valueId = selectedOptions[option.id] ?? selectedOptions[option.key]
                    ?? (option.isColorOption ? color.identifier : "")
                guard option.values.contains(where: { $0.id == valueId }),
                      !option.isColorOption || valueId == color.identifier else {
                    failure = PPAccessoryVariantFailureState(
                        message: Language.get("Options_Error_Incomplete", alter: "اختر قيمة لكل خيار قبل إنشاء المتغير."),
                        recovery: .correctInput
                    )
                    return false
                }
                requestedOptions[option.id] = valueId
            }
        } else {
            requestedOptions[PPAccessoryVariantContract.axisColor] = color.identifier
        }

        let sku = sku.trimmingCharacters(in: .whitespacesAndNewlines)
        let barcode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        let creationIntent = VariantCreationIntent(
            ownerID: ownerID, branchID: branchID, rootID: rootID, familyID: current.familyId,
            options: requestedOptions, color: color, sku: sku, barcode: barcode,
            retailPrice: retailPrice, wholesalePrice: wholesalePrice, costPrice: costPrice,
            quantity: quantity, images: images
        )
        if let pendingVariantCreationIntent, !pendingVariantCreationIntent.matches(creationIntent) {
            failure = PPAccessoryVariantFailureState(message: Language.get("Options_Create_Pending", alter: nil), recovery: .retrySameCommand)
            return false
        }
        guard sku.utf16.count <= 128, barcode.utf16.count <= 128 else {
            failure = PPAccessoryVariantFailureState(
                message: String(format: Language.get("OrgAdopt_shorterNote", alter: nil), 128), recovery: .correctInput)
            return false
        }
        guard images.count <= PPAccessoryVariantMediaService.maxImagesPerVariant else {
            let error = PPAccessoryVariantMediaError.tooManyImages(limit: PPAccessoryVariantMediaService.maxImagesPerVariant)
            failure = PPAccessoryVariantFailureState(message: error.localizedDescription, recovery: .correctInput)
            return false
        }
        if !hasPendingVariantCreation {
            if current.variants.contains(where: { $0.selectedOptions == requestedOptions }) {
                failure = PPAccessoryVariantFailureState(message: Language.get("Variant_Error_CombinationTaken", alter: nil), recovery: .correctInput)
                return false
            }
            for (code, key, values) in [(sku, "Variant_Error_DuplicateSkuServer", current.variants.map(\.sku)),
                                        (barcode, "Variant_Error_DuplicateBarcodeServer", current.variants.map(\.barcode))] {
                if !code.isEmpty && values.contains(where: { $0.caseInsensitiveCompare(code) == .orderedSame }) {
                    failure = PPAccessoryVariantFailureState(message: Language.get(key, alter: nil), recovery: .correctInput)
                    return false
                }
            }
        }
        guard (0...9_007_199_254_740_991).contains(quantity) else {
            failure = PPAccessoryVariantFailureState(message: Language.get("Rx_QuantityInvalid", alter: nil), recovery: .correctInput)
            return false
        }
        guard retailPrice.isFinite, retailPrice > 0, retailPrice <= 999_999_999.99,
              wholesalePrice == nil || (wholesalePrice!.isFinite && wholesalePrice! > 0 && wholesalePrice! <= 999_999_999.99),
              costPrice == nil || (costPrice!.isFinite && costPrice! >= 0 && costPrice! <= 999_999_999.99) else {
            failure = PPAccessoryVariantFailureState(
                message: Language.get("Variant_Add_InvalidPrice", alter: "أدخل سعر بيع صالحاً للمتغير الجديد."),
                recovery: .correctInput
            )
            return false
        }

        isCreatingVariant = true
        failure = nil
        confirmation = nil
        defer { isCreatingVariant = false }

        do {
            let service = PPAccessoryVariantService.shared
            let product: PetAccessory
            if let confirmedID = pendingCreatedVariantProductID {
                // We know creation committed. Only read the same record again.
                product = try await service.loadProduct(productId: confirmedID)
            } else {
                let template: PetAccessory
                if let pendingVariantTemplate {
                    template = pendingVariantTemplate
                } else {
                    let templateID = current.defaultVariantProductId.isEmpty
                        ? current.variants.first?.productId ?? "" : current.defaultVariantProductId
                    guard let member = current.variant(forProductId: templateID), !templateID.isEmpty else {
                        throw PPAccessoryVariantServiceError.invalidResponse
                    }
                    template = try await service.loadProduct(productId: templateID)
                    try requireCurrentCreation(creationIntent, current: current)
                    guard template.ownerID == ownerID, template.branchID == branchID,
                          template.accessoryID == templateID, template.productFamilyId == current.familyId,
                          !template.isArchived, template.revision == member.revision else {
                        throw PPAccessoryVariantService.staleRevision(expected: member.revision, current: template.revision)
                    }
                }
                try requireCurrentCreation(creationIntent, current: current)
                let firstAttempt = pendingVariantCreateCommandId == nil
                let createCommandId = pendingVariantCreateCommandId ?? "variant-product-create-\(UUID().uuidString)"
                pendingVariantCreationIntent = creationIntent
                pendingVariantTemplate = template
                pendingVariantCreateCommandId = createCommandId
                do {
                    product = try await service.createStandaloneVariantProduct(
                        template: template, sku: sku, barcode: barcode, retailPrice: retailPrice,
                        wholesalePrice: wholesalePrice, costPrice: costPrice, quantity: quantity,
                        commandId: createCommandId,
                        onCreated: { [weak self] confirmedID in
                            guard let self, self.pendingVariantCreateCommandId == createCommandId else { return }
                            self.pendingCreatedVariantProductID = confirmedID
                        }
                    )
                } catch {
                    if firstAttempt, pendingCreatedVariantProductID == nil, creationRejected(error) {
                        clearPendingVariantCreation()
                    }
                    throw error
                }
            }
            try requireCurrentCreation(creationIntent, current: current)
            let productID = product.accessoryID
            guard !productID.isEmpty, productID == pendingCreatedVariantProductID, productID != rootID,
                  product.ownerID == ownerID, product.branchID == branchID,
                  product.accessKindType == pendingVariantTemplate?.accessKindType,
                  !product.isDeleted, !product.isArchived else { throw PPAccessoryVariantServiceError.invalidResponse }

            let latest = try await service.loadFamily(familyId: current.familyId,
                                                      minimumRevision: pendingAttachedFamilyRevision ?? current.revision)
            try requireCurrentCreation(creationIntent, current: current)
            guard latest.familyId == current.familyId, !latest.isArchived,
                  latest.variant(forProductId: rootID) != nil else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            let confirmed: PPAccessoryVariantFamily
            if let member = latest.variant(forProductId: productID) {
                guard member.selectedOptions == requestedOptions else {
                    throw PPAccessoryVariantServiceError.validationFailed([Language.get("Options_Error_IdentityImmutable", alter: nil)])
                }
                confirmed = latest
            } else {
                // A confirmed attach followed by failed readback can only be
                // reconciled by reading again. Never recreate or reattach it.
                guard pendingAttachedFamilyRevision == nil, (product.productFamilyId ?? "").isEmpty,
                      latest.hasGenericOptions == current.hasGenericOptions else {
                    throw PPAccessoryVariantServiceError.invalidResponse
                }
                if latest.hasGenericOptions {
                    guard latest.optionDefinitions.count == requestedOptions.count,
                          latest.optionDefinitions.allSatisfy({ option in
                              option.values.contains { $0.id == requestedOptions[option.id] }
                          }) else { throw PPAccessoryVariantServiceError.invalidResponse }
                }
                guard !latest.variants.contains(where: { $0.selectedOptions == requestedOptions }) else {
                    throw PPAccessoryVariantServiceError.validationFailed([Language.get("Variant_Error_CombinationTaken", alter: nil)])
                }
                let refreshed = try await saveMedia(for: product, intent: creationIntent, current: current)
                try requireCurrentCreation(creationIntent, current: current)
                if pendingVariantAttachDraft == nil {
                    let member = PPAccessoryVariant(
                        productId: productID, color: color,
                        sortOrder: (latest.variants.map(\.sortOrder).max() ?? -1) + 1,
                        isArchived: false, isDefault: false, selectedOptions: requestedOptions,
                        combinationKey: PPAccessoryVariantFamily.combinationKey(from: requestedOptions)
                    ).refreshingCatalog(from: refreshed)
                    latest.variants.append(member)
                    latest.autoBindMissingOptionSelections()
                    guard member.selectedOptions == requestedOptions else { throw PPAccessoryVariantServiceError.invalidResponse }
                    pendingVariantAttachDraft = latest.copyForEditing()
                    pendingVariantAttachCommandId = "variant-family-attach-\(UUID().uuidString)"
                }
                guard let attachCommandId = pendingVariantAttachCommandId,
                      let attachDraft = pendingVariantAttachDraft, attachDraft.familyId == current.familyId,
                      attachDraft.variant(forProductId: productID)?.selectedOptions == requestedOptions else {
                    throw PPAccessoryVariantServiceError.invalidResponse
                }
                let attached: PPAccessoryVariantSaveResult
                do {
                    attached = try await service.saveFamily(attachDraft, commandId: attachCommandId)
                } catch let error as PPAccessoryVariantServiceError {
                    // Rebuild a rejected family draft on a subsequent retry.
                    // Keep the confirmed standalone ID and its uploaded media.
                    if case .validationFailed = error {
                        pendingVariantAttachDraft = nil
                        pendingVariantAttachCommandId = nil
                    } else if case .server(let result) = error,
                              result.recovery == .correctInput || result.recovery == .reloadAndCompare {
                        pendingVariantAttachDraft = nil
                        pendingVariantAttachCommandId = nil
                    }
                    throw error
                }
                guard attached.familyId == current.familyId, attached.revision > 0 else {
                    throw PPAccessoryVariantServiceError.invalidResponse
                }
                pendingAttachedFamilyRevision = attached.revision
                try requireCurrentCreation(creationIntent, current: current)
                confirmed = try await service.loadFamily(familyId: current.familyId, minimumRevision: attached.revision)
                try requireCurrentCreation(creationIntent, current: current)
            }
            guard confirmed.familyId == creationIntent.familyID,
                  let member = confirmed.variant(forProductId: productID), member.selectedOptions == requestedOptions,
                  let confirmedRoot = confirmed.variant(forProductId: rootID) else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            let refreshedRoot = try await service.loadProduct(productId: rootID)
            try requireCurrentCreation(creationIntent, current: current)
            guard refreshedRoot.ownerID == ownerID, refreshedRoot.branchID == branchID,
                  refreshedRoot.accessoryID == rootID, refreshedRoot.productFamilyId == current.familyId,
                  refreshedRoot.revision == confirmedRoot.revision else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            rootAccessory = refreshedRoot
            rootAccessoryRevision = refreshedRoot.revision
            apply(loaded: confirmed)
            selectedProductId = productID
            clearPendingVariantCreation()
            confirmation = Language.get("Variant_Add_Confirmed", alter: "تمت إضافة المتغير وحفظه.")
            onRootAccessoryUpdated?(refreshedRoot)
            return true
        } catch let error as PPAccessoryVariantMediaError {
            failure = PPAccessoryVariantFailureState(message: error.localizedDescription, recovery: .retrySameCommand)
            return false
        } catch {
            failure = PPAccessoryVariantFailureState(error: error)
            return false
        }
    }

    public func createAndAttachCombinationVariant(
        selectedOptions: [String: String],
        color: PPAccessoryVariantColor?,
        sku: String,
        barcode: String,
        retailPrice: Double,
        wholesalePrice: Double?,
        costPrice: Double? = nil,
        quantity: Int = 0,
        images: [UIImage] = []
    ) async -> Bool {
        let resolvedColor = color ?? PPAccessoryVariantColor(
            identifier: selectedOptions["color"] ?? "standard",
            nameAr: "افتراضي",
            nameEn: "Standard",
            hex: "#7F7F7F"
        )
        return await createAndAttachVariant(
            color: resolvedColor, selectedOptions: selectedOptions,
            sku: sku, barcode: barcode, retailPrice: retailPrice,
            wholesalePrice: wholesalePrice, costPrice: costPrice,
            quantity: quantity, images: images
        )
    }

    public func applyBulkPricing(
        retailPrice: Double,
        wholesalePrice: Double?,
        forProductIds productIds: [String]
    ) async -> Bool {
        guard !isLoading, !isEditingLocked, currentInventoryScope, !productIds.isEmpty,
              Set(productIds).count == productIds.count,
              let saved = baseline, let working = draft,
              saved.familyId == working.familyId,
              productIds.allSatisfy({ id in
                  guard let variant = saved.variant(forProductId: id) else { return false }
                  return !id.isEmpty && working.variant(forProductId: id)?.revision == variant.revision
              }) else { return false }
        guard !hasUncommittedVariantWork, !saved.familyId.isEmpty else {
            failure = PPAccessoryVariantFailureState(message: Language.get("Options_Save_Changes", alter: nil), recovery: .correctInput)
            return false
        }
        isSaving = true
        failure = nil
        confirmation = nil
        defer { isSaving = false }

        var successCount = 0
        for productId in productIds {
            guard currentInventoryScope, draft === working, baseline === saved,
                  let variant = saved.variant(forProductId: productId) else { break }
            var fields: [String: Any] = [
                "price": retailPrice, "expectedRevision": variant.revision
            ]
            if let wholesale = wholesalePrice { fields["wholesalePrice"] = wholesale }

            let ok: Bool = await withCheckedContinuation { continuation in
                PPProviderMarketplaceManager.shared().updateMarketItem(productId, fields: fields) { success, _, _ in
                    continuation.resume(returning: success)
                }
            }
            if ok { successCount += 1 }
        }

        do {
            guard currentInventoryScope, draft === working, baseline === saved else {
                throw PPAccessoryVariantServiceError.notAuthenticated
            }
            let reloaded = try await PPAccessoryVariantService.shared.loadFamily(
                familyId: saved.familyId, minimumRevision: saved.revision
            )
            guard currentInventoryScope, draft === working, baseline === saved else {
                throw PPAccessoryVariantServiceError.notAuthenticated
            }
            apply(loaded: reloaded)
            if successCount > 0 { try await publishCommittedRoot() }
        } catch {
            failure = PPAccessoryVariantFailureState(error: error)
            if successCount > 0 { onInventoryReloadRequired?() }
            return false
        }
        guard successCount == productIds.count else {
            failure = PPAccessoryVariantFailureState(message: Language.get("ProInventory_BulkPartial", alter: "لم تُحفظ جميع الأسعار. راجع المتغيرات ثم أعد المحاولة."), recovery: .correctInput)
            return false
        }
        confirmation = Language.get("Variant_BulkPricing_Success", alter: "تم تحديث أسعار المتغيرات بنجاح.")
        return true
    }

    // The family projection only has photo URLs. Load this SKU at the same
    // revision before replacing photos, so its metadata and videos survive.
    private func variantMedia(variant: PPAccessoryVariant, keep: [String]?,
                              additions: [UIImage], primary: UIImage?) async throws -> PPAccessoryVariantMediaCommit? {
        let productID = variant.productId
        let previous = originalImageURLs[productID] ?? []
        let retained = keep ?? previous
        guard retained != previous || !additions.isEmpty else { return nil }
        let product = try await PPAccessoryVariantService.shared.loadProduct(productId: productID)
        guard currentInventoryScope, product.ownerID == rootAccessory?.ownerID,
              product.branchID == rootAccessory?.branchID, product.accessoryID == productID,
              product.revision == variant.revision, product.imageURLsArray == previous,
              Set(retained).isSubset(of: Set(previous)) else {
            throw PPAccessoryVariantService.staleRevision(expected: variant.revision, current: product.revision)
        }
        let originals = product.imageMeta?.compactMap { $0 as? [String: Any] } ?? []
        let videos = originals.filter { $0["media_type"] as? String == "video" }
        let limit = PPAccessoryVariantMediaService.maxImagesPerVariant - videos.count
        guard retained.count + additions.count <= limit else {
            throw PPAccessoryVariantMediaError.tooManyImages(limit: max(0, limit))
        }
        var metadataByURL: [String: [String: Any]] = [:]
        for record in originals where record["media_type"] as? String != "video" {
            if let url = record["url"] as? String { metadataByURL[url] = record }
        }
        let prior = stagedImages[productID] ?? []
        var staged = additions.map { image in
            prior.first(where: { $0.image === image }) ?? PPAccessoryVariantStagedImage(image: image)
        }
        let media = PPAccessoryVariantMediaService.shared
        if !staged.isEmpty {
            // The upload service skips staged images with a confirmed URL on retry.
            defer { stagedImages[productID] = staged }
            try await media.uploadStagedImages(&staged, productId: productID, colorId: variant.color.identifier)
        }
        let change = media.commit(productId: productID, retainedURLs: retained, staged: staged,
                                  previousURLs: previous, metadataByURL: metadataByURL)
        var urls = change.imageURLs
        var metadata = change.imageMeta
        if let primary, let url = staged.first(where: { $0.image === primary })?.uploadedURL,
           let index = urls.firstIndex(of: url), index > 0 {
            let first = urls.remove(at: index)
            let firstMeta = metadata.remove(at: index)
            urls.insert(first, at: 0)
            metadata.insert(firstMeta, at: 0)
        }
        metadata.append(contentsOf: videos)
        for index in metadata.indices {
            metadata[index]["order"] = index
            metadata[index]["is_primary"] = index == 0
        }
        return PPAccessoryVariantMediaCommit(productId: productID, imageURLs: urls, imageMeta: metadata,
                                             orphanedURLs: change.orphanedURLs)
    }

    private var currentInventoryScope: Bool {
        let session = PPProSessionCoordinator.shared()
        guard !session.isTransitionInProgress, !session.isSuspendedOrLocked,
              session.sessionGeneration == inventoryGeneration, PPAccessoryVariantService.shared.canManageVariants,
              let owner = session.activeUID, !owner.isEmpty,
              let branch = PPProviderMarketplaceManager.shared().activeInventoryBranchID, !branch.isEmpty else { return false }
        return rootAccessory?.ownerID == owner && rootAccessory?.branchID == branch
    }

    // A newly proposed combination has no branch stock until it belongs to the saved family.
    func lotScope(for productId: String) -> PPInventoryLotScope? {
        guard currentInventoryScope, !isLoading, !isWriting, !productId.isEmpty,
              let root = rootAccessory, !root.isDeleted, let branch = root.branchID,
              let baseline, !baseline.isLegacySingleVariant, !baseline.familyId.isEmpty,
              baseline.familyId == root.productFamilyId, baseline.familyId == draft?.familyId,
              baseline.variant(forProductId: root.accessoryID) != nil,
              baseline.variant(forProductId: productId) != nil,
              draft?.variant(forProductId: productId) != nil else { return nil }
        return PPInventoryLotScope(productID: productId, branchID: branch,
                                   ownerID: root.ownerID, generation: inventoryGeneration)
    }

    private var hasUncommittedVariantWork: Bool {
        isDirty || pendingSaveDraft != nil || pendingCommandId != nil ||
        hasPendingVariantCreation || pendingCreatedVariantProductID != nil ||
        pendingVariantCreateCommandId != nil || pendingVariantAttachCommandId != nil ||
        pendingVariantAttachDraft != nil || !pendingMediaCommandId.isEmpty ||
        stagedImages.values.contains { !$0.isEmpty } || retainedImageURLs != originalImageURLs
    }

    var canChangeLots: Bool {
        guard let root = rootAccessory, lotScope(for: root.accessoryID) != nil else { return false }
        return !hasUncommittedVariantWork && baseline?.isArchived == false && !root.isArchived
    }

    func refreshAfterLots() async {
        guard canChangeLots, let root = rootAccessory, let saved = baseline, let working = draft,
              let scope = lotScope(for: root.accessoryID) else { return }
        let service = PPAccessoryVariantService.shared
        let familyID = saved.familyId
        // Apply both reads together. A reload must never discard in-flight option or photo edits.
        func stillCurrent() -> Bool {
            currentInventoryScope && rootAccessory === root && baseline === saved && draft === working &&
            root.accessoryID == scope.productID && root.branchID == scope.branchID && root.ownerID == scope.ownerID &&
            !isWriting && !hasUncommittedVariantWork && !Task.isCancelled
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let product = try await service.loadProduct(productId: scope.productID)
            guard stillCurrent() else { return }
            guard product.ownerID == scope.ownerID, product.branchID == scope.branchID,
                  product.accessoryID == scope.productID, product.productFamilyId == familyID
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            let family = try await service.loadFamily(familyId: familyID, minimumRevision: saved.revision)
            guard stillCurrent() else { return }
            guard family.familyId == familyID, let member = family.variant(forProductId: scope.productID),
                  member.revision == product.revision, member.quantity == product.quantity
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            // A rejected or interrupted attempt also triggers a read. A matching snapshot
            // must not report a save to the parent editor or cause it to close.
            let changed = family.variants.contains { variant in
                guard let previous = saved.variant(forProductId: variant.productId) else { return false }
                return previous.revision != variant.revision || previous.quantity != variant.quantity
            }
            rootAccessory = product
            rootAccessoryRevision = product.revision
            apply(loaded: family)
            failure = nil
            confirmation = nil
            if changed { onRootAccessoryUpdated?(product) }
        } catch {
            guard stillCurrent() else { return }
            failure = PPAccessoryVariantFailureState(error: error)
            onInventoryReloadRequired?()
        }
    }

    // Existing SKU edits never submit a stock change or pending family changes.
    public func updateVariant(
        productId: String,
        expectedRevision: Int,
        sku: String,
        barcode: String,
        retailPrice: Double,
        wholesalePrice: Double?,
        newImages: [UIImage] = [],
        retainedURLs: [String]? = nil,
        preferredPrimaryStagedImage: UIImage? = nil
    ) async -> Bool {
        guard !isLoading, !isEditingLocked, currentInventoryScope, !productId.isEmpty,
              let currentDraft = draft, let existing = currentDraft.variant(forProductId: productId),
              existing.revision >= 0, expectedRevision == existing.revision,
              baseline?.variant(forProductId: productId)?.revision == existing.revision
        else { return false }

        let maximumPrice = 999_999_999.99
        guard retailPrice.isFinite, retailPrice > 0, retailPrice <= maximumPrice,
              wholesalePrice == nil || (wholesalePrice!.isFinite && wholesalePrice! > 0 && wholesalePrice! <= maximumPrice) else {
            failure = PPAccessoryVariantFailureState(message: Language.get("Variant_Add_InvalidPrice", alter: "أدخل سعر بيع صالحاً للمتغير."), recovery: .correctInput)
            return false
        }

        isSaving = true
        failure = nil
        confirmation = nil
        defer { isSaving = false }

        do {
            var updateFields: [String: Any] = [:]
            let sku = sku.trimmingCharacters(in: .whitespacesAndNewlines)
            let barcode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
            if sku != existing.sku { updateFields["sku"] = sku }
            if barcode != existing.barcode { updateFields["barcode"] = barcode }
            // The projection shows the discounted price. Never turn an untouched
            // displayed price into a new base price on an unrelated edit.
            if existing.retailPrice.map({ ($0.doubleValue * 100).rounded() }) != (retailPrice * 100).rounded() {
                updateFields["price"] = retailPrice
            }
            if let wholesalePrice {
                if existing.wholesalePrice.map({ ($0.doubleValue * 100).rounded() }) != (wholesalePrice * 100).rounded() {
                    updateFields["wholesalePrice"] = wholesalePrice
                }
            } else if existing.wholesalePrice != nil {
                updateFields["wholesalePrice"] = NSNull()
            }
            let media = try await variantMedia(variant: existing, keep: retainedURLs, additions: newImages,
                                               primary: preferredPrimaryStagedImage)
            if let media {
                updateFields["imageURLsArray"] = media.imageURLs
                updateFields["imageMeta"] = media.imageMeta
            }
            guard currentInventoryScope, draft === currentDraft,
                  currentDraft.variant(forProductId: productId)?.revision == expectedRevision,
                  baseline?.variant(forProductId: productId)?.revision == expectedRevision
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            guard !updateFields.isEmpty else {
                stagedImages[productId] = []
                return true
            }
            updateFields["expectedRevision"] = expectedRevision
            let success: Bool = try await withCheckedThrowingContinuation { continuation in
                PPProviderMarketplaceManager.shared().updateMarketItem(productId, fields: updateFields) { ok, msg, err in
                    if ok {
                        continuation.resume(returning: true)
                    } else if let err {
                        continuation.resume(throwing: err)
                    } else {
                        continuation.resume(throwing: NSError(domain: "PPVariantStudio", code: -1, userInfo: [NSLocalizedDescriptionKey: msg ?? "Failed to update"]))
                    }
                }
            }
            guard success, currentInventoryScope, draft === currentDraft
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            stagedImages[productId] = []
            if let media {
                retainedImageURLs[productId] = media.imageURLs
                originalImageURLs[productId] = media.imageURLs
            }
            do {
                try await refreshCommittedCatalog(productId: productId)
                guard currentInventoryScope, draft === currentDraft,
                      let refreshed = currentDraft.variant(forProductId: productId),
                      refreshed.revision > expectedRevision else {
                    throw PPAccessoryVariantServiceError.invalidResponse
                }
                if rootAccessory?.accessoryID != productId { try await publishCommittedRoot() }
            } catch {
                onInventoryReloadRequired?()
                throw error
            }
            confirmation = Language.get("Variant_Studio_UpdateSuccess", alter: "تم حفظ وتحديث المتغير بنجاح.")
            return true
        } catch let error as PPAccessoryVariantMediaError {
            failure = PPAccessoryVariantFailureState(message: error.localizedDescription, recovery: .correctInput)
            return false
        } catch {
            failure = PPAccessoryVariantFailureState(error: error)
            return false
        }
    }

    private func clearPendingVariantCreation() {
        pendingVariantCreateCommandId = nil
        pendingVariantAttachCommandId = nil
        pendingVariantAttachDraft = nil
        if let id = pendingCreatedVariantProductID {
            pendingMediaCommandId[id] = nil
            stagedImages[id] = nil
        }
        pendingVariantCreationIntent = nil
        pendingVariantTemplate = nil
        pendingCreatedVariantProductID = nil
        pendingAttachedFamilyRevision = nil
        pendingVariantMediaRevision = nil
        pendingVariantMediaAcknowledged = false
    }

    public func revalidate() {
        draft?.autoBindMissingOptionSelections()
        var messages = draft?.validationMessages() ?? []
        if let message = draft?.identityChangeMessage(comparedTo: baseline) { messages.append(message) }
        var seen = Set<String>()
        validationMessages = messages.filter { seen.insert($0).inserted }
        if failure?.recovery == .correctInput { failure = nil }
        if isDirty { confirmation = nil }
    }

    public func discardChanges() {
        guard !isEditingLocked else { return }
        if let baseline {
            draft = baseline.copyForEditing()
            draft?.autoBindMissingOptionSelections()
        } else if let root = rootAccessory {
            let single = PPAccessoryVariantFamily.legacySingleVariant(from: root)
            apply(loaded: single)
        }
        validationMessages = []
        failure = nil
    }

    // MARK: - Save

    /// A retry can only submit the original frozen family command. Other
    /// operations own their own failures and must never create a family here.
    func submitOptions(retry: Bool) async {
        guard !isLoading, !isWriting, !hasPendingVariantCreation, retry == hasPendingFamilySave else { return }
        guard canManageVariants else {
            failure = PPAccessoryVariantFailureState(
                message: Language.get("Options_ReadOnlyBody", alter: nil), recovery: .permissionDenied
            )
            return
        }
        if retry {
            guard pendingCommandId != nil else { return }
        } else {
            guard isDirty, validationMessages.isEmpty else { return }
        }
        await save()
    }

    public func save() async {
        guard currentInventoryScope, !isWriting, !hasPendingVariantCreation,
              let workingDraft = pendingSaveDraft ?? draft else { return }
        if pendingSaveDraft == nil {
            workingDraft.autoBindMissingOptionSelections()
            revalidate()
            guard validationMessages.isEmpty else { return }
        }
        let draft = workingDraft.copyForEditing()

        isSaving = true
        failure = nil
        confirmation = nil
        defer { isSaving = false }

        let commandId = pendingCommandId ?? "variant-family-\(UUID().uuidString)"
        pendingCommandId = commandId
        pendingSaveDraft = draft

        do {
            let result = try await PPAccessoryVariantService.shared.saveFamily(draft, commandId: commandId)
            let reloaded = try await PPAccessoryVariantService.shared.loadFamily(familyId: result.familyId, minimumRevision: result.revision)
            guard currentInventoryScope, pendingCommandId == commandId, let root = rootAccessory,
                  reloaded.variant(forProductId: root.accessoryID) != nil else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            apply(loaded: reloaded)
            try await publishCommittedRoot()
            pendingCommandId = nil
            pendingSaveDraft = nil
            failure = nil
            confirmation = result.idempotent
                ? Language.get("Variant_Save_AlreadyApplied", alter: "كانت هذه التغييرات محفوظة بالفعل.")
                : Language.get("Options_Save_Confirmed", alter: "تم حفظ خيارات ومتغيرات المنتج.")
        } catch {
            confirmation = nil
            let state = PPAccessoryVariantFailureState(error: error)
            if !state.allowsSameCommandRetry {
                pendingCommandId = nil
                pendingSaveDraft = nil
            }
            failure = state
            if !state.validationMessages.isEmpty { validationMessages = state.validationMessages }
        }
    }

    // MARK: - Revert to Normal Product

    @discardableResult
    public func revertToNormalProduct() async -> Bool {
        guard canManageVariants, !isEditingLocked else { return false }
        let familyId = (baseline?.familyId ?? draft?.familyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !familyId.isEmpty {
            let retainedId = (rootAccessory?.accessoryID ?? (!selectedProductId.isEmpty ? selectedProductId : draft?.variants.first?.productId ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !retainedId.isEmpty else { return false }

            isDissolving = true
            failure = nil
            confirmation = nil
            defer { isDissolving = false }

            do {
                try await PPAccessoryVariantService.shared.dissolveFamily(
                    familyId: familyId,
                    retainedProductId: retainedId,
                    deleteOtherVariants: true
                )

                if let reloaded = try? await PPAccessoryVariantService.shared.loadProduct(productId: retainedId) {
                    rootAccessory = reloaded
                    rootAccessoryRevision = max(rootAccessoryRevision, reloaded.revision)
                    onRootAccessoryUpdated?(reloaded)
                }

                if let root = rootAccessory {
                    let standalone = PPAccessoryVariantFamily.legacySingleVariant(from: root)
                    apply(loaded: standalone)
                }

                validationMessages = []
                confirmation = Language.get("Variant_RevertToNormal_Success", alter: "تم تحويل المنتج إلى صنف عادي وإلغاء المتغيرات بنجاح.")
                return true
            } catch {
                failure = PPAccessoryVariantFailureState(error: error)
                return false
            }
        } else {
            if let root = rootAccessory {
                let standalone = PPAccessoryVariantFamily.legacySingleVariant(from: root)
                apply(loaded: standalone)
            } else {
                discardChanges()
            }
            validationMessages = []
            failure = nil
            confirmation = Language.get("Variant_RevertToNormal_Success", alter: "تم تحويل المنتج إلى صنف عادي وإلغاء المتغيرات بنجاح.")
            return true
        }
    }
}

// A presentation preference passed only by the three pharmacy entry points.
// The underlying family, saved options and update callbacks remain shared.
enum PPPharmacyOptionInk {
    static let paper = Color(uiColor: .ppWarmPorcelain)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.56, blue: 0.69, alpha: 1)
            : .ppPrimaryDarker
    })
}

private struct PPPharmacyVariantPresentationKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var pharmacyVariantPresentation: Bool {
        get { self[PPPharmacyVariantPresentationKey.self] }
        set { self[PPPharmacyVariantPresentationKey.self] = newValue }
    }
}

// MARK: - Section View (SwiftUI)

struct PPIdentityVariantSection: View {
    @ObservedObject var model: PPAccessoryVariantSectionModel
    let medicine: Bool
    let branchName: String
    let product: () -> PetAccessory
    let close: () -> Void

    var body: some View {
        PPAccessoryVariantSection(model: model, pharmacyBranchDisplayName: branchName,
                                  inline: true, onRequestClose: close)
            .environment(\.pharmacyVariantPresentation, medicine)
            .accessibilityIdentifier(medicine ? "pro.pharmacy.variants" : "pro.market.variants")
            .task {
                // Re-entering Identity can overlap the cancelled task's readback.
                // The model accepts only the most recent product instance.
                guard model.draft == nil else { return }
                await model.load(for: product())
            }
    }
}

struct PPAccessoryVariantSection: View {
    @ObservedObject var model: PPAccessoryVariantSectionModel
    var onOpenVariantProduct: ((String) -> Void)?
    var onDidRevertToNormal: (() -> Void)? = nil
    var onRootAccessoryUpdated: ((PetAccessory) -> Void)? = nil
    private let pharmacyBranchDisplayName: String?
    private let inline: Bool
    private let pinsSaveDockExternally: Bool
    private let marketPresentation: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pharmacyVariantPresentation) private var pharmacy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var studioTabNamespace

    enum VariantSectionTab: String, CaseIterable, Identifiable {
        case options
        case variants

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .options:
                return Language.get("Options_Tab_Options", alter: "الخيارات")
            case .variants:
                return Language.get("Options_Tab_Variants_Matrix", alter: "المصفوفة والمتغيرات")
            }
        }
    }

    @State private var selectedTab: VariantSectionTab = .options
    @State private var isPresentingRevertConfirmation = false
    @State private var configuringPharmacyOptions = false
    @State private var firstValuePreset: PPAccessoryOptionDefinition?
    private let onRequestClose: () -> Void

    init(model: PPAccessoryVariantSectionModel, onOpenVariantProduct: ((String) -> Void)? = nil,
         onDidRevertToNormal: (() -> Void)? = nil, onRootAccessoryUpdated: ((PetAccessory) -> Void)? = nil,
         pharmacyBranchDisplayName: String? = nil, inline: Bool = false,
         marketPresentation: Bool = false,
         pinsSaveDockExternally: Bool = false, onRequestClose: @escaping () -> Void) {
        self.marketPresentation = marketPresentation
        self.inline = inline
        self.pinsSaveDockExternally = pinsSaveDockExternally
        self.onRequestClose = onRequestClose
        self.pharmacyBranchDisplayName = pharmacyBranchDisplayName
        self.model = model
        self.onOpenVariantProduct = onOpenVariantProduct
        self.onDidRevertToNormal = onDidRevertToNormal
        self.onRootAccessoryUpdated = onRootAccessoryUpdated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if inline {
                let options = model.draft != nil && !model.isLegacyUngrouped && selectedTab == .options
                let title = pharmacy ? "MedicineOptions_Title" : (options ? "Options_Section_Title" : "Variant_Section_Title")
                Label(Language.get(title, alter: nil), systemImage: pharmacy ? "pills" : (options ? "slider.horizontal.3" : "paintpalette"))
                    .font(AdminType.title3)
                    .accessibilityAddTraits(.isHeader)
                if pharmacy {
                    Text(Language.get("MedicineOptions_Subtitle", alter: nil))
                        .font(AdminType.body).foregroundStyle(AdminCommandInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if pharmacy, let item = model.rootAccessory {
                pharmacyProduct(item)
                Divider()
            } else if marketPresentation, let item = model.rootAccessory, !model.isLoading {
                let english = item.nameEn ?? ""
                let primary = Language.isRTL() ? item.name : english
                let fallback = Language.isRTL() ? english : item.name
                PPMarketToolHeader(title: primary.isEmpty ? fallback : primary,
                                   branch: pharmacyBranchDisplayName ?? item.branchCode ?? "",
                                   url: PetAccessory.firstImageURL(for: item), option: item.resolvedOptionDisplayTitle ?? "")
                Divider()
            } else if let item = model.rootAccessory, let draft = model.draft, !model.isLoading {
                studioProductContext(item: item, draft: draft)
            }

            if !model.isLoading, model.draft != nil, !model.canManageVariants {
                HStack(spacing: 10) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdminSurface.secondaryText)
                    Text(Language.get("Options_ReadOnlyBody", alter: nil))
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if !inline && !model.hasPendingFamilySave {
                    closeOptionsButton
                }
            }

            if model.isLoading {
                loadingState
            } else if model.isLegacyUngrouped {
                if model.canManageVariants {
                    conversionInvitation
                        .disabled(model.isEditingLocked)
                }
            } else if let draft = model.draft {
                if pharmacy && !inline {
                    pharmacyOptions
                } else if marketPresentation {
                    marketTabs(draft)
                } else {
                    studioHeaderDeck(for: draft)
                }

                if (inline || !pharmacy), selectedTab == .options {
                    PPAccessoryOptionEditorView(model: model, showHeader: false)
                        .disabled(model.isEditingLocked)
                } else if inline || !pharmacy {
                    PPAccessoryVariantMatrixView(
                        model: model,
                        onOpenVariantProduct: onOpenVariantProduct,
                        branchName: pharmacyBranchDisplayName ?? model.rootAccessory?.branchCode ?? "",
                        marketPresentation: marketPresentation
                    )
                    .disabled(model.isEditingLocked)
                }
            }

            if !model.validationMessages.isEmpty {
                validationList
            }
            if let failure = model.failure {
                failureBanner(failure)
            }
            if let confirmation = model.confirmation {
                confirmationBanner(confirmation)
            }
            if !pinsSaveDockExternally {
                if model.hasPendingFamilySave && !model.isWriting {
                    pendingFamilyRecovery
                } else if model.isDirty {
                    saveDock
                }
            }
            if model.draft != nil && !model.isLegacyUngrouped && model.canManageVariants && (inline || !pharmacy || configuringPharmacyOptions) {
                revertToNormalButton
                    .padding(.top, 8)
                    .padding(.bottom, inline ? 0 : 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .sheet(item: $firstValuePreset) { preset in
            // The picker owns the tentative value. Cancel leaves the original
            // single product and its selection unchanged.
            PPAccessoryCustomValueSheet(option: preset) { value in
                let option = PPAccessoryOptionDefinition(
                    id: preset.id, key: preset.key, nameAr: preset.nameAr,
                    nameEn: preset.nameEn, values: [value], sortOrder: preset.sortOrder
                )
                beginOptions(option)
            }
            .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        }
        .confirmationDialog(
            Language.get("Variant_RevertToNormal_Action", alter: "إلغاء المتغيرات والتحويل لمنتج عادي"),
            isPresented: $isPresentingRevertConfirmation,
            titleVisibility: .visible
        ) {
            Button(Language.get("Variant_RevertToNormal_Action", alter: "إلغاء المتغيرات والتحويل لمنتج عادي"), role: .destructive) {
                Task {
                    let success = await model.revertToNormalProduct()
                    if success { onDidRevertToNormal?() }
                }
            }
            Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {}
        } message: {
            Text(Language.get(
                "Variant_RevertToNormal_Confirm_Desc",
                alter: "هل أنت متأكد من رغبتك في إلغاء مجموعة المتغيرات؟ سيتم الاحتفاظ بهذا المنتج كصنف عادي مستقل وحذف باقي المتغيرات التابعة له."
            ))
        }
    }

    // MARK: - Subviews

    private func studioProductContext(item: PetAccessory, draft: PPAccessoryVariantFamily) -> some View {
        let primaryName = Language.isRTL() ? item.name : (item.nameEn ?? "")
        let fallbackName = Language.isRTL() ? (item.nameEn ?? "") : item.name
        let resolvedName = primaryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : primaryName

        let optionCount = draft.optionDefinitions.count
        let variantCount = draft.variants.count
        let telemetry: String = {
            if draft.isLegacySingleVariant {
                return Language.isRTL() ? "منتج عادي · بدون متغيرات" : "Standard product · No variants"
            }
            if Language.isRTL() {
                let optText = optionCount == 1 ? "خيار واحد" : (optionCount == 2 ? "خياران" : "\(optionCount) خيارات")
                let varText = variantCount == 1 ? "صنف واحد" : (variantCount == 2 ? "صنفان" : "\(variantCount) أصناف")
                return "\(optText) · \(varText)"
            } else {
                let optText = optionCount == 1 ? "1 option" : "\(optionCount) options"
                let varText = variantCount == 1 ? "1 variant" : "\(variantCount) variants"
                return "\(optText) · \(varText)"
            }
        }()

        return HStack(spacing: 12) {
            AdminRemoteImage(
                url: PetAccessory.firstImageURL(for: item),
                contentMode: .fill,
                targetSize: CGSize(width: 44, height: 44)
            ) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AdminSurface.primary)
            }
            .frame(width: 44, height: 44)
            .background(AdminSurface.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AdminSurface.hairline, lineWidth: 0.75)
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(resolvedName.isEmpty ? (Language.isRTL() ? "المنتج الأساسي" : "Base product") : resolvedName)
                    .font(AdminType.subheadlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(model.isDirty ? AdminSurface.amber : AdminSurface.emerald)
                        .frame(width: 6, height: 6)
                    Text(telemetry)
                        .font(AdminType.caption1)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func pharmacyProduct(_ item: PetAccessory) -> some View {
        let name = Language.isRTL() ? item.name : (item.nameEn ?? "")
        let fallback = Language.isRTL() ? (item.nameEn ?? "") : item.name
        return HStack(spacing: 14) {
            AdminRemoteImage(url: PetAccessory.firstImageURL(for: item), contentMode: .fit,
                             targetSize: CGSize(width: 62, height: 62)) {
                Image(systemName: "pills").foregroundStyle(AdminCommandInk.secondary)
            }
            .frame(width: 62, height: 62)
            .background(PPPharmacyOptionInk.paper)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name.isEmpty ? fallback : name)
                    .font(AdminType.title3).foregroundStyle(AdminCommandInk.primary)
                if let branch = pharmacyBranchDisplayName ?? item.branchCode, !branch.isEmpty {
                    Text(branch)
                        .font(AdminType.body).foregroundStyle(AdminCommandInk.secondary)
                } else if let sku = item.sku, !sku.isEmpty {
                    Text(sku).font(AdminType.body).foregroundStyle(AdminCommandInk.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var pharmacyOptions: some View {
        if configuringPharmacyOptions {
            Button {
                configuringPharmacyOptions = false
            } label: {
                Label(Language.get("Rx_VariantSizes", alter: nil), systemImage: "chevron.backward")
                    .font(AdminType.bodyBold).frame(minHeight: 44)
            }
            .accessibilityIdentifier("pharmacy.options.back")
            PPAccessoryOptionEditorView(model: model, showHeader: false)
                .disabled(model.isEditingLocked)
        } else {
            PPAccessoryVariantMatrixView(model: model, onOpenVariantProduct: onOpenVariantProduct,
                                         onConfigurePharmacyOptions: { configuringPharmacyOptions = true },
                                         branchName: pharmacyBranchDisplayName ?? model.rootAccessory?.branchCode ?? "")
                .disabled(model.isEditingLocked)
        }
    }

    private var loadingState: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(AdminSurface.primary)
            Text(Language.get(pharmacy ? "Loading" : "Variant_Studio_Loading", alter: "جارٍ تحميل خيارات المنتج..."))
                .font(AdminType.body)
                .foregroundStyle(AdminSurface.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 36)
    }

    private func beginOptions(_ option: PPAccessoryOptionDefinition) {
        if model.convertWithPresetOption(option), pharmacy {
            configuringPharmacyOptions = true
        }
    }

    private var orderedPresets: [PPAccessoryOptionDefinition] {
        let presets = PPAccessoryOptionDefinition.standardPresets()
        let medicineKeys: Set<String> = ["dosage_form", "strength", "pack_size", "volume"]
        let medicine = presets.filter { medicineKeys.contains($0.key) }
        let product = presets.filter { !medicineKeys.contains($0.key) }
        return pharmacy ? medicine + product : product + medicine
    }

    private var conversionInvitation: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AdminSurface.primary.opacity(0.18), AdminSurface.primary.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 44, height: 44)

                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(Language.get("Variant_Invitation_Title", alter: "إضافة خيارات ومقاسات للمنتج"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)

                    Text(Language.get(pharmacy ? "Rx_VariantHint" : "Variant_Invitation_Subtitle", alter: nil))
                        .font(AdminType.caption1)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Rectangle()
                .fill(AdminSurface.hairline.opacity(0.8))
                .frame(height: 1)

            Text(Language.get("Variant_Invitation_PresetsTitle", alter: "اختر نوع الخيار لبدء التوليد:"))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.secondaryText)

            let presets = orderedPresets
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(presets) { preset in
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if preset.values.isEmpty {
                            firstValuePreset = preset
                        } else {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
                                beginOptions(preset)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: preset.systemIcon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AdminSurface.primary)
                                .frame(width: 32, height: 32)
                                .background(AdminSurface.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.localizedName)
                                    .font(AdminType.subheadlineBold)
                                    .foregroundStyle(AdminSurface.primaryText)
                                    .lineLimit(1)
                                Text(formattedPresetCount(preset.values.count))
                                    .font(AdminType.caption2)
                                    .foregroundStyle(AdminSurface.secondaryText)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(AdminSurface.control)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(PPVariantStudioPressStyle())
                }
            }
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 10, y: 3)
    }

    private func formattedPresetCount(_ count: Int) -> String {
        if Language.isRTL() {
            switch count {
            case 0: return "مخصص"
            case 1: return "قيمة واحدة"
            case 2: return "قيمتان"
            case 3...10: return "\(count) قيم"
            default: return "\(count) قيمة"
            }
        } else {
            return count == 0 ? "Custom" : (count == 1 ? "1 value" : "\(count) values")
        }
    }

    private func marketTabs(_ draft: PPAccessoryVariantFamily) -> some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ForEach(VariantSectionTab.allCases) { tab in
                let selected = selectedTab == tab
                let count = tab == .options ? draft.optionDefinitions.count : draft.variants.count
                let title = tab == .options ? tab.localizedTitle : marketText("Options_Tab_Variants")
                Button {
                    guard !selected else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { selectedTab = tab }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 7) {
                            Text(verbatim: title).font(PPFont.bold(17, relativeTo: .headline))
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: count.formatted()).monospacedDigit().font(PPFont.bold(15))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(PPMarketStyle.inset, in: Capsule())
                        }
                        .foregroundStyle(selected ? PPMarketStyle.accent : Color.secondary)
                        .frame(minHeight: 40)
                        Rectangle().fill(selected ? PPMarketStyle.accent : Color(uiColor: .separator).opacity(0.55))
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityLabel(title).accessibilityValue(count.formatted())
            }
        }
    }

    private func studioHeaderDeck(for draft: PPAccessoryVariantFamily) -> some View {
        let tabs = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return tabs {
            ForEach(VariantSectionTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                let count = (tab == .options ? draft.optionDefinitions.count : draft.variants.count)

                Button {
                    guard selectedTab != tab else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: tab == .options ? "slider.horizontal.3" : "tablecells.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? AdminSurface.primary : AdminSurface.secondaryText)

                        Text(inline && tab == .variants ? Language.get("Options_Tab_Variants", alter: nil) : tab.localizedTitle)
                            .font(isSelected ? AdminType.subheadlineBold : AdminType.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(isSelected ? AdminSurface.primaryText : AdminSurface.secondaryText)

                        Text("\(count)")
                            .font(AdminType.caption2Bold.monospacedDigit())
                            .foregroundStyle(isSelected ? AdminSurface.primary : AdminSurface.secondaryText)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(isSelected ? AdminSurface.primary.opacity(0.12) : AdminSurface.surface.opacity(0.7))
                            )
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 42)
                    .padding(.horizontal, 8)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AdminSurface.surface)
                                .shadow(color: Color.black.opacity(0.06), radius: 5, y: 2)
                                .matchedGeometryEffect(id: "studioActiveTab", in: studioTabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AdminSurface.control)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AdminSurface.hairline.opacity(0.85), lineWidth: 1)
        )
    }

    private var validationList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.validationMessages, id: \.self) { message in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdminSurface.amber)
                        .padding(.top, 1)
                    Text(message)
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AdminSurface.amber.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AdminSurface.amber.opacity(0.28), lineWidth: 1)
        )
    }

    private func failureBanner(_ failure: PPAccessoryVariantFailureState) -> some View {
        HStack(spacing: 10) {
            Image(systemName: failure.iconName)
                .foregroundStyle(failure.tint)
                .font(.system(size: 16, weight: .bold))

            VStack(alignment: .leading, spacing: 2) {
                Text(failure.message)
                    .font(AdminType.footnoteBold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            let retryLoad = model.draft == nil && failure.recovery == .retrySameCommand
            if model.hasPendingVariantCreation && model.canManageVariants {
                Button(Language.get("Variant_Recovery_Retry", alter: nil)) {
                    Task { await model.retryPendingVariantCreation() }
                }
                .font(AdminType.captionBold)
                .frame(minHeight: 44)
                .disabled(model.isLoading || model.isWriting)
                .accessibilityIdentifier("variant.create.retry")
            } else if let action = failure.actionTitle, !model.hasPendingVariantCreation, !model.hasPendingFamilySave,
               retryLoad || failure.recovery == .reloadAndCompare || failure.recovery == .treatAsApplied {
                Button(action) {
                    Task {
                        guard !model.isLoading, !model.isWriting, !model.hasPendingFamilySave else { return }
                        await model.reload()
                    }
                }
                .font(AdminType.captionBold)
                .foregroundStyle(failure.tint)
                .disabled(model.isLoading || model.isWriting)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(failure.tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(failure.tint.opacity(0.25), lineWidth: 1)
        )
    }

    private func confirmationBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AdminSurface.emerald)
                .font(.system(size: 16, weight: .bold))

            Text(message)
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AdminSurface.emerald.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AdminSurface.emerald.opacity(0.25), lineWidth: 1)
        )
    }

    private var closeOptionsButton: some View {
        Button(action: onRequestClose) {
            Text(Language.get("Common_Close", alter: nil))
                .font(AdminType.bodyBold)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("variant.options.close")
    }

    private var pendingFamilyRecovery: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Language.get("Options_SaveUnconfirmed", alter: nil))
                .font(AdminType.bodyBold)
                .fixedSize(horizontal: false, vertical: true)
            if model.canManageVariants {
                Button {
                    Task { await model.submitOptions(retry: true) }
                } label: {
                    Text(Language.get("Variant_Recovery_Retry", alter: nil))
                        .font(AdminType.bodyBold)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("variant.options.retry")
            }
            closeOptionsButton
        }
    }

    private var saveDock: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                    model.discardChanges()
                    if model.isLegacyUngrouped { configuringPharmacyOptions = false }
                }
            } label: {
                Text(Language.get("Common_Discard", alter: "تراجع"))
                    .font(AdminType.subheadlineBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 48)
                    .padding(.horizontal, 18)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AdminSurface.control)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AdminSurface.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(PPVariantStudioPressStyle())
            .disabled(model.isEditingLocked)
            .accessibilityIdentifier("variant.options.discard")

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task {
                    await model.submitOptions(retry: false)
                }
            } label: {
                HStack(spacing: 8) {
                    if model.isSaving {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(Language.get("Options_Save_Changes", alter: Language.isRTL() ? "حفظ الخيارات والمتغيرات" : "Save Options & Variants"))
                        .font(AdminType.subheadlineBold)
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 16)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            (!model.canManageVariants || model.isEditingLocked || !model.validationMessages.isEmpty)
                                ? AdminSurface.primary.opacity(0.42)
                                : AdminSurface.primary
                        )
                )
            }
            .buttonStyle(PPVariantStudioPressStyle())
            .disabled(!model.canManageVariants || model.isEditingLocked || !model.validationMessages.isEmpty)
            .accessibilityIdentifier("variant.options.save")
        }
        .padding(.top, 6)
    }

    private var revertToNormalButton: some View {
        let subtitle = Language.isRTL()
            ? "الاحتفاظ بالمنتج الأساسي فقط وإزالة باقي المتغيرات"
            : "Keep only the base item and remove other variants"

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isPresentingRevertConfirmation = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AdminSurface.crimson.opacity(0.10))
                        .frame(width: 36, height: 36)

                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdminSurface.crimson)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.get("Variant_RevertToNormal_Action", alter: "إلغاء المتغيرات والتحويل لمنتج عادي"))
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.crimson)
                        .multilineTextAlignment(.leading)

                    Text(subtitle)
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                Image(systemName: Language.isRTL() ? "chevron.backward" : "chevron.forward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdminSurface.crimson.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AdminSurface.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AdminSurface.crimson.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(PPVariantStudioPressStyle())
        .disabled(model.isEditingLocked)
    }
}

// MARK: - Standalone Studio Canvas (Pinned Bottom Save Dock)

private struct PPAccessoryVariantStudioCanvas: View {
    @ObservedObject var model: PPAccessoryVariantSectionModel
    let pharmacyPresentation: Bool
    let pharmacyBranchDisplayName: String?
    let marketPresentation: Bool
    let onDidRevertToNormal: () -> Void
    let onRootAccessoryUpdated: (PetAccessory) -> Void
    let onRequestClose: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsPinnedDock: Bool {
        !pharmacyPresentation && ((model.hasPendingFamilySave && !model.isWriting) || model.isDirty)
    }

    var body: some View {
        ScrollView {
            PPAccessoryVariantSection(
                model: model,
                onDidRevertToNormal: onDidRevertToNormal,
                onRootAccessoryUpdated: onRootAccessoryUpdated,
                pharmacyBranchDisplayName: pharmacyBranchDisplayName,
                marketPresentation: marketPresentation,
                pinsSaveDockExternally: !pharmacyPresentation,
                onRequestClose: onRequestClose
            )
            .padding(.horizontal, AdminSpacing.screenMargin)
            .padding(.vertical, 16)
        }
        .background((marketPresentation ? PPMarketStyle.paper :
                        (pharmacyPresentation ? AdminSurface.surface : AdminSurface.background)).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsPinnedDock {
                pinnedBottomDock
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.85), value: showsPinnedDock)
        .environment(\.pharmacyVariantPresentation, pharmacyPresentation)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    private var pinnedBottomDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AdminSurface.hairline)
                .frame(height: 1)

            if model.hasPendingFamilySave && !model.isWriting {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Language.get("Options_SaveUnconfirmed", alter: nil))
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button(action: onRequestClose) {
                            Text(Language.get("Common_Close", alter: "إغلاق"))
                                .font(AdminType.subheadlineBold)
                                .foregroundStyle(AdminSurface.secondaryText)
                                .frame(minHeight: 48)
                                .padding(.horizontal, 16)
                                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(PPVariantStudioPressStyle())
                        .accessibilityIdentifier("variant.options.close")

                        if model.canManageVariants {
                            Button {
                                Task { await model.submitOptions(retry: true) }
                            } label: {
                                Text(Language.get("Variant_Recovery_Retry", alter: "إعادة المحاولة"))
                                    .font(AdminType.subheadlineBold)
                                    .foregroundStyle(Color.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(AdminSurface.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PPVariantStudioPressStyle())
                            .accessibilityIdentifier("variant.options.retry")
                        }
                    }
                }
                .padding(.horizontal, AdminSpacing.screenMargin)
                .padding(.vertical, 12)
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 10))
                let saveDisabled = !model.canManageVariants || model.isEditingLocked || !model.validationMessages.isEmpty

                VStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(AdminSurface.amber)
                            .frame(width: 6, height: 6)
                        Text(Language.isRTL() ? "تغييرات غير محفوظة" : "Unsaved changes")
                            .font(AdminType.caption1Bold)
                            .foregroundStyle(AdminSurface.secondaryText)
                        Spacer(minLength: 0)
                    }

                    layout {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                                model.discardChanges()
                            }
                        } label: {
                            Text(Language.get("Common_Discard", alter: "تراجع"))
                                .font(AdminType.subheadlineBold)
                                .foregroundStyle(AdminSurface.secondaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 48)
                                .padding(.horizontal, 18)
                                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AdminSurface.hairline, lineWidth: 1)
                                )
                        }
                        .buttonStyle(PPVariantStudioPressStyle())
                        .disabled(model.isEditingLocked)
                        .accessibilityIdentifier("variant.options.discard")

                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            Task { await model.submitOptions(retry: false) }
                        } label: {
                            HStack(spacing: 8) {
                                if model.isSaving {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 15, weight: .bold))
                                }
                                Text(Language.get("Options_Save_Changes", alter: Language.isRTL() ? "حفظ الخيارات والمتغيرات" : "Save Options & Variants"))
                                    .font(AdminType.subheadlineBold)
                                    .foregroundStyle(Color.white)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .padding(.horizontal, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(saveDisabled ? AdminSurface.primary.opacity(0.42) : AdminSurface.primary)
                            )
                            .shadow(color: saveDisabled ? Color.clear : AdminSurface.primary.opacity(0.25), radius: 8, y: 3)
                        }
                        .buttonStyle(PPVariantStudioPressStyle())
                        .disabled(saveDisabled)
                        .accessibilityIdentifier("variant.options.save")
                    }
                }
                .padding(.horizontal, AdminSpacing.screenMargin)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
        }
        .background(
            AdminSurface.surface.opacity(0.95)
                .background(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - UIKit Host Controller for Presentation

@objc public final class PPAccessoryVariantStudioHostController: UIViewController, UIAdaptivePresentationControllerDelegate {
    private let model = PPAccessoryVariantSectionModel()
    private var hostingController: UIViewController?
    private var onSavedHandler: ((PetAccessory) -> Void)?
    @objc public var pharmacyPresentation = false
    @objc public var marketPresentation = false
    @objc public var pharmacyBranchDisplayName: String?

    // Only the owning editor decides whether to return to inventory. A nested
    // media picker, an alert or a cancelled interactive dismissal must not exit.
    @objc public var onStudioClosed: (() -> Void)?
    @objc public var onInventoryReloadRequired: (() -> Void)? {
        get { model.onInventoryReloadRequired }
        set { model.onInventoryReloadRequired = newValue }
    }

    private var closingStudio = false

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        closingStudio = isBeingDismissed || navigationController?.isBeingDismissed == true
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if closingStudio { finishClosingStudio() }
    }

    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finishClosingStudio()
    }

    private func finishClosingStudio() {
        guard let closed = onStudioClosed else { return }
        onStudioClosed = nil
        // Let UIKit finish dismissing the modal before a parent pops its editor.
        DispatchQueue.main.async { closed() }
    }

    @objc public init(accessory: PetAccessory) {
        super.init(nibName: nil, bundle: nil)
        Task { [weak self] in
            await self?.model.load(for: accessory)
        }
    }

    @objc public init(marketItem: PPProviderMarketItem) {
        super.init(nibName: nil, bundle: nil)
        marketPresentation = marketItem.accessKindType != 4
        Task { [weak self] in
            await self?.model.load(for: marketItem)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc public var onSaved: ((PetAccessory) -> Void)? {
        get { onSavedHandler }
        set {
            onSavedHandler = newValue
            model.onRootAccessoryUpdated = newValue
        }
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        isModalInPresentation = !pharmacyPresentation
        navigationController?.isModalInPresentation = !pharmacyPresentation
        navigationController?.sheetPresentationController?.prefersGrabberVisible = true
        view.backgroundColor = pharmacyPresentation ? .ppSurface : .ppBackground
        title = Language.get("Variant_Studio_Title", alter: "خيارات المنتج والمصفوفة")

        let closeItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(handleDone))
        closeItem.tintColor = .ppPrimary
        navigationItem.rightBarButtonItem = closeItem

        let canvas = PPAccessoryVariantStudioCanvas(
            model: model,
            pharmacyPresentation: pharmacyPresentation,
            pharmacyBranchDisplayName: pharmacyBranchDisplayName,
            marketPresentation: marketPresentation && !pharmacyPresentation,
            onDidRevertToNormal: { [weak self] in
                self?.dismiss(animated: true, completion: nil)
            },
            onRootAccessoryUpdated: { [weak self] acc in
                self?.onSavedHandler?(acc)
            },
            onRequestClose: { [weak self] in self?.handleDone() }
        )

        let host = UIHostingController(rootView: canvas)
        host.view.backgroundColor = pharmacyPresentation ? .ppSurface : .ppBackground
        hostingController = host
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        closingStudio = false
        if pharmacyPresentation {
            let presentation = navigationController?.presentationController ?? presentationController
            presentation?.delegate = self
        }
    }

    private var needsExitConfirmation: Bool {
        model.isDirty || model.hasPendingStudioSave || model.stagedImages.values.contains { !$0.isEmpty }
    }

    public func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        !model.isWriting && !needsExitConfirmation
    }

    public func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        handleDone()
    }

    @objc private func handleDone() {
        guard presentedViewController == nil, !isBeingDismissed else { return }
        if model.isWriting {
            let notice = UIAlertController(title: Language.get("Saving", alter: nil),
                                           message: Language.get("Options_WaitForSave", alter: nil),
                                           preferredStyle: .alert)
            notice.addAction(UIAlertAction(title: Language.get("OK", alter: nil), style: .default))
            present(notice, animated: true)
            return
        }
        guard needsExitConfirmation else {
            dismiss(animated: true)
            return
        }

        // A timed-out save may already be committed. Closing this sheet cannot
        // roll it back and must never trigger a new write or dissolve the family.
        let pending = model.hasPendingStudioSave
        let alert = UIAlertController(
            title: Language.get(pending ? "Options_SaveUnconfirmed" : "Rx_DiscardTitle", alter: nil),
            message: Language.get(pending ? "Options_UnconfirmedClose" : "Rx_DiscardBody", alter: nil),
            preferredStyle: .alert
        )
        let cancel = UIAlertAction(title: Language.get("Cancel", alter: nil), style: .cancel)
        alert.addAction(cancel)
        alert.addAction(UIAlertAction(
            title: Language.get(pending ? "Common_Close" : "Rx_Discard", alter: nil),
            style: pending ? .default : .destructive
        ) { [weak self] _ in
            guard let self, !self.model.isWriting else { return }
            self.dismiss(animated: true)
        })
        present(alert, animated: true)
    }
}

// MARK: - Variant Studio Sheet (Category-Defining Studio)

enum VariantStudioMode: Identifiable {
    case create
    case edit(PPAccessoryVariant)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let v): return "edit-\(v.productId)"
        }
    }

    var isEdit: Bool {
        switch self {
        case .create: return false
        case .edit: return true
        }
    }

    var navigationTitle: String {
        switch self {
        case .create:
            return Language.get("Variant_Studio_CreateTitle", alter: "إضافة لون جديد")
        case .edit(let v):
            return String(format: Language.get("Variant_Studio_EditTitle", alter: "استوديو اللون: %@"), v.color.localizedName)
        }
    }
}

struct PPAccessoryVariantStudioSheet: View {
    let mode: VariantStudioMode
    let usedColorIdentifiers: Set<String>
    let isSubmitting: Bool
    let existingStagedImages: [UIImage]
    let existingVariants: [PPAccessoryVariant]
    let onCreate: (PPAccessoryVariantColor, [String: String], String, String, Double, Double?, Double?, Int, [UIImage]) async -> Bool
    let onUpdate: (String, PPAccessoryVariantColor, [String: String], String, String, Double, Double?, Double?, Int, [UIImage], [String]?, UIImage?) async -> Bool
    var onOpenFullRecord: ((String) -> Void)? = nil
    var errorMessage: (() -> String?)? = nil
    var optionDefinitions: [PPAccessoryOptionDefinition] = []
    var canViewCosts: Bool = false
    var hasPendingSave: Bool = false
    let pharmacyCombination: PPAccessoryMatrixCombination?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.pharmacyVariantPresentation) private var pharmacy
    private enum PharmacyPhotoAction { case camera, library }
    @State private var showsPharmacyPhoto = false
    @State private var showsPharmacyQuantity = false
    @State private var pendingPhotoAction: PharmacyPhotoAction?
    private enum StudioField: Hashable { case retail, cost, wholesale, barcode, sku }
    @FocusState private var focusedField: StudioField?
    @State private var initialFingerprint: String?
    @State private var showsDiscardConfirmation = false
    @State private var pendingRecordID: String?
    @State private var preferredPrimaryStagedImage: UIImage?

    @State private var color: PPAccessoryVariantColor
    @State private var selectedOptions: [String: String]
    @State private var sku: String
    @State private var barcode: String
    @State private var retailPriceText: String
    @State private var costPriceText: String
    @State private var wholesaleEnabled: Bool
    @State private var wholesalePriceText: String
    @State private var quantity: Int
    @State private var stagedImages: [UIImage] = []
    @State private var retainedRemoteURLs: [String] = []
    @State private var previewMedia: PPLivePetPreviewMedia?

    @State private var isChoosingColorFullStudio = false
    @State private var isPresentingImagePicker = false
    @State private var showStudioPhotoSourceDialog = false
    @State private var showStudioCameraPicker = false
    @State private var showStudioCameraAccessAlert = false
    @State private var studioCameraAlertMessage = ""

    private func requestStudioCamera() {
        PPCameraPermissionHelper.requestCameraAccess(
            onAuthorized: {
                showStudioCameraPicker = true
            },
            onDenied: { msg in
                studioCameraAlertMessage = msg
                showStudioCameraAccessAlert = true
            }
        )
    }
    @State private var localFailure: String?
    @State private var localSubmitting = false
    @State private var isHexCopied = false
    @State private var showsColorTools = false
    @State private var copiedField: StudioField?

    private let presetColors: [PPAccessoryVariantColor] = PPAccessoryVariantColorLibrary.entries

    init(
        mode: VariantStudioMode,
        usedColorIdentifiers: Set<String>,
        isSubmitting: Bool,
        existingStagedImages: [UIImage] = [],
        existingRetainedURLs: [String]? = nil,
        existingVariants: [PPAccessoryVariant] = [],
        onCreate: @escaping (PPAccessoryVariantColor, [String: String], String, String, Double, Double?, Double?, Int, [UIImage]) async -> Bool,
        onUpdate: @escaping (String, PPAccessoryVariantColor, [String: String], String, String, Double, Double?, Double?, Int, [UIImage], [String]?, UIImage?) async -> Bool,
        onOpenFullRecord: ((String) -> Void)? = nil,
        errorMessage: (() -> String?)? = nil,
        optionDefinitions: [PPAccessoryOptionDefinition] = [],
        canViewCosts: Bool = false,
        hasPendingSave: Bool = false,
        pharmacyCombination: PPAccessoryMatrixCombination? = nil
    ) {
        self.pharmacyCombination = pharmacyCombination
        self.mode = mode
        self.usedColorIdentifiers = usedColorIdentifiers
        self.isSubmitting = isSubmitting
        self.existingStagedImages = existingStagedImages
        self.existingVariants = existingVariants
        self.onCreate = onCreate
        self.onUpdate = onUpdate
        self.onOpenFullRecord = onOpenFullRecord
        self.errorMessage = errorMessage
        self.optionDefinitions = optionDefinitions
        self.canViewCosts = canViewCosts
        self.hasPendingSave = hasPendingSave

        var initialOptions: [String: String] = [:]
        switch mode {
        case .create:
            let defaultColor = PPAccessoryVariantColorLibrary.entries.first
                ?? PPAccessoryVariantColor(identifier: "black", nameAr: "أسود", nameEn: "Black", hex: "#111111")
            _color = State(initialValue: defaultColor)
            _sku = State(initialValue: "")
            _barcode = State(initialValue: "")
            _retailPriceText = State(initialValue: "")
            _costPriceText = State(initialValue: "")
            _wholesaleEnabled = State(initialValue: false)
            _wholesalePriceText = State(initialValue: "")
            _quantity = State(initialValue: 0)
            _stagedImages = State(initialValue: [])
            _retainedRemoteURLs = State(initialValue: [])
            for def in optionDefinitions where !def.isColorOption && !def.values.isEmpty {
                if let first = def.values.first {
                    initialOptions[def.id] = first.id
                    initialOptions[def.key] = first.id
                }
            }
            _selectedOptions = State(initialValue: initialOptions)
        case .edit(let variant):
            _color = State(initialValue: variant.color)
            _sku = State(initialValue: variant.sku)
            _barcode = State(initialValue: variant.barcode)
            let retailVal = variant.retailPrice?.doubleValue ?? 0
            _retailPriceText = State(initialValue: retailVal > 0 ? String(format: "%.2f", retailVal).replacingOccurrences(of: ".00", with: "") : "")
            let costVal = canViewCosts ? variant.costPrice?.doubleValue : nil
            _costPriceText = State(initialValue: costVal.map { String(format: "%.2f", $0).replacingOccurrences(of: ".00", with: "") } ?? "")
            _wholesaleEnabled = State(initialValue: false)
            _wholesalePriceText = State(initialValue: "")
            _quantity = State(initialValue: max(0, variant.quantity))
            _stagedImages = State(initialValue: existingStagedImages)
            let urls = existingRetainedURLs ?? variant.media.map(\.remoteURL).filter { !$0.isEmpty }
            _retainedRemoteURLs = State(initialValue: urls)
            initialOptions = variant.selectedOptions
            for def in optionDefinitions where !def.isColorOption && !def.values.isEmpty {
                let current = initialOptions[def.id] ?? initialOptions[def.key]
                if current == nil || current!.isEmpty {
                    if let first = def.values.first {
                        initialOptions[def.id] = first.id
                        initialOptions[def.key] = first.id
                    }
                }
            }
            _selectedOptions = State(initialValue: initialOptions)
        }
    }

    private func parsedAmount(_ text: String) -> Double? {
        let normalized = text.normalizedEnglishDigits
            .replacingOccurrences(of: "٫", with: ".")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.range(of: "^(?:[0-9]+(?:\\.[0-9]{0,2})?|\\.[0-9]{1,2})$", options: .regularExpression) != nil,
              let value = Double(normalized), value.isFinite,
              value >= 0, value <= 999_999_999.99 else { return nil }
        return value
    }
    private var retailPrice: Double? { parsedAmount(retailPriceText) }
    private var costPrice: Double? { canViewCosts ? parsedAmount(costPriceText) : nil }
    private var wholesalePrice: Double? { nil }

    private var hasGenericOptions: Bool {
        !optionDefinitions.filter { !$0.isColorOption && !$0.values.isEmpty }.isEmpty
    }

    private func canonicalCombination(_ options: [String: String], colorID: String) -> String {
        var canonical: [String: String] = [:]
        for definition in optionDefinitions where !definition.values.isEmpty {
            if definition.isColorOption { canonical[definition.id] = colorID }
            else if let value = options[definition.id] ?? options[definition.key] { canonical[definition.id] = value }
        }
        return PPAccessoryVariantFamily.combinationKey(from: canonical)
    }
    private var combinationConflictMessage: String? {
        guard hasGenericOptions else { return nil }
        let key = canonicalCombination(selectedOptions, colorID: color.identifier)
        for variant in existingVariants {
            if case .edit(let current) = mode, variant.productId == current.productId { continue }
            if canonicalCombination(variant.selectedOptions, colorID: variant.color.identifier) == key {
                return Language.get("Variant_Error_CombinationTaken", alter: "هذه التوليفة مستخدمة بالفعل في هذا المنتج.")
            }
        }
        return nil
    }

    private var barcodeConflictMessage: String? {
        let clean = barcode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        for v in existingVariants {
            if case .edit(let current) = mode, v.productId == current.productId { continue }
            if v.barcode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean {
                let colorName = v.color.localizedName
                let base = Language.get("Variant_Error_DuplicateBarcodeServer", alter: "الباركود مستخدم بلون آخر. لكل لون باركود خاص.")
                return "\(base) (\(colorName))"
            }
        }
        return nil
    }

    private var skuConflictMessage: String? {
        let clean = sku.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        for v in existingVariants {
            if case .edit(let current) = mode, v.productId == current.productId { continue }
            if v.sku.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean {
                let colorName = v.color.localizedName
                let base = Language.get("Variant_Error_DuplicateSkuServer", alter: "رمز SKU مستخدم بلون آخر. لكل لون رمز خاص.")
                return "\(base) (\(colorName))"
            }
        }
        return nil
    }

    private struct SubmitIssue {
        let message: String
        let sectionID: String
        var field: StudioField? = nil
    }

    /// The same issue both disables Save and tells the operator how to unblock it.
    private var submitIssue: SubmitIssue? {
        if !mode.isEdit, hasGenericOptions, combinationConflictMessage != nil {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Variant_Error_CombinationTaken" : "Variant_Studio_CombinationGuidance", alter: "هذه التوليفة مستخدمة بالفعل. غيّر أحد الخيارات، أو أغلق هذا المحرر وافتح المتغير الموجود لتعديله."),
                sectionID: "studio.identity"
            )
        }
        if !hasGenericOptions, usedColorIdentifiers.contains(color.identifier), color.identifier != originalColorID {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Variant_Error_ColorTaken" : "Variant_Studio_ColorGuidance", alter: "هذا اللون مستخدم بالفعل. اختر لونًا آخر من تغيير اللون، أو أغلق هذا المحرر وافتح اللون الموجود لتعديله."),
                sectionID: "studio.identity"
            )
        }
        if sku.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count > 128 ||
            barcode.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count > 128 {
            return SubmitIssue(message: String(format: Language.get("OrgAdopt_shorterNote", alter: nil), 128),
                               sectionID: "studio.identifiers", field: sku.utf16.count > 128 ? .sku : .barcode)
        }
        if barcodeConflictMessage != nil {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Variant_Error_DuplicateBarcodeServer" : "Variant_Studio_BarcodeGuidance", alter: "الباركود مستخدم لمتغير آخر. أدخل باركودًا مختلفًا أو اضغط توليد باركود PP، ثم احفظ."),
                sectionID: "studio.identifiers", field: .barcode
            )
        }
        if skuConflictMessage != nil {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Variant_Error_DuplicateSkuServer" : "Variant_Studio_SKUGuidance", alter: "رمز المنتج مستخدم لمتغير آخر. أدخل رمزًا مختلفًا أو اضغط توليد SKU، ثم احفظ."),
                sectionID: "studio.identifiers", field: .sku
            )
        }
        guard let retailPrice, retailPrice.isFinite, retailPrice > 0 else {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Rx_PriceInvalid" : "Variant_Studio_RetailGuidance", alter: "أدخل سعر البيع أكبر من صفر وحتى 999,999,999.99 ر.ق، بمنزلتين عشريتين كحد أقصى، ثم احفظ."),
                sectionID: "studio.pricing", field: .retail
            )
        }
        if canViewCosts, !costPriceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, costPrice == nil {
            return SubmitIssue(
                message: Language.get(pharmacy ? "Pharmacy_Validation_PriceRequired" : "Variant_Studio_CostGuidance", alter: "أدخل تكلفة من صفر حتى 999,999,999.99 ر.ق، بمنزلتين عشريتين كحد أقصى، أو اترك حقل التكلفة الاختياري فارغًا، ثم احفظ."),
                sectionID: "studio.pricing", field: .cost
            )
        }
        if wholesaleEnabled {
            guard let wholesalePrice, wholesalePrice.isFinite, wholesalePrice > 0 else {
                return SubmitIssue(
                    message: Language.get(pharmacy ? "Rx_PriceInvalid" : "Variant_Studio_WholesaleGuidance", alter: "أدخل سعر الجملة أكبر من صفر وحتى 999,999,999.99 ر.ق، بمنزلتين عشريتين كحد أقصى، أو أوقف سعر جملة مستقل، ثم احفظ."),
                    sectionID: "studio.pricing", field: .wholesale
                )
            }
        }
        return nil
    }

    private var canSubmit: Bool { !busy && submitIssue == nil }

    private var busy: Bool { localSubmitting || isSubmitting }
    private var studioMotion: Animation? { AdminAnimation.motion(AdminAnimation.standard, reduceMotion: reduceMotion) }
    private var adaptiveRow: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
    }
    private var originalColorID: String? {
        if case .edit(let variant) = mode { return variant.color.identifier }
        return nil
    }
    private var draftFingerprint: String {
        var values = [color.identifier, color.nameAr, color.nameEn, color.hex, sku, barcode,
                      retailPriceText, costPriceText, wholesalePriceText, String(wholesaleEnabled), String(quantity)]
        values.append(contentsOf: selectedOptions.keys.sorted().map { "\($0)=\(selectedOptions[$0] ?? "")" })
        values.append(contentsOf: retainedRemoteURLs)
        values.append(contentsOf: stagedImages.map { String(describing: ObjectIdentifier($0)) })
        values.append(preferredPrimaryStagedImage.map { String(describing: ObjectIdentifier($0)) } ?? "")
        return values.joined(separator: "\u{1F}")
    }
    private var hasUnsavedChanges: Bool { initialFingerprint.map { $0 != draftFingerprint } ?? false }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let localFailure { failureBanner(localFailure).id("studio.failure") }
                        if hasPendingSave {
                            Text(Language.get(pharmacy ? "Rx_KeepDraft" : "Variant_Studio_PendingHint", alter: "لم يكتمل تأكيد الحفظ. أعد المحاولة بنفس التعديلات لإكمال العملية بأمان."))
                                .font(AdminType.footnote)
                                .foregroundStyle(AdminCommandInk.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if pharmacy {
                            pharmacyIdentity.id("studio.identity")
                            pharmacyCodes.id("studio.identifiers")
                            pharmacyPricing.id("studio.pricing")
                        } else {
                            VStack(alignment: .leading, spacing: 20) {
                                chromaticAtelierCard
                                genericOptionsCard
                            }.modifier(PPVariantStudioPanel()).id("studio.identity")
                            photosAtelierCard.modifier(PPVariantStudioPanel())
                            if mode.isEdit {
                                VStack(alignment: .leading, spacing: 8) {
                                    sectionHeading(Language.get("Rx_CurrentUnits", alter: nil), symbol: "lock")
                                    Text(quantity.englishDigits).font(AdminType.title3Bold).monospacedDigit()
                                    variantStockHint
                                }
                                .accessibilityElement(children: .combine)
                                .modifier(PPVariantStudioPanel())
                            } else {
                                stockQuantityDialCard.modifier(PPVariantStudioPanel())
                            }
                            commercePricingCard.modifier(PPVariantStudioPanel()).id("studio.pricing")
                            identifiersCard.modifier(PPVariantStudioPanel()).id("studio.identifiers")
                        }
                        if mode.isEdit, let onOpenFullRecord, case .edit(let variant) = mode {
                            deepLinkRecordButton(variant: variant, action: onOpenFullRecord)
                        }
                        safetyNoteCard
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .disabled(busy || hasPendingSave)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: localFailure) { _, failure in
                    guard let failure else { return }
                    withAnimation(studioMotion) { proxy.scrollTo("studio.failure", anchor: .top) }
                    UIAccessibility.post(notification: .announcement, argument: failure)
                }
                .background((pharmacy ? AdminSurface.surface : AdminSurface.background).ignoresSafeArea())
                .safeAreaInset(edge: .bottom, spacing: 0) { studioSaveDock(proxy: proxy) }
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(pharmacy ? Language.get(mode.isEdit ? "Rx_VariantEdit" : "Rx_VariantAdd", alter: nil)
                             : Language.get("Variant_Studio_Workspace", alter: "تحرير المتغير"))
                            .font(AdminType.headlineBold)
                            .foregroundStyle(AdminSurface.primaryText)
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button(Language.get("Cancel", alter: "إلغاء")) {
                            focusedField = nil
                            if hasUnsavedChanges { showsDiscardConfirmation = true } else { dismiss() }
                        }
                        .font(AdminType.callout)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .disabled(busy || hasPendingSave)
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(Language.get("Done", alter: "تم")) { focusedField = nil }
                    }
                }
            }
        }
        .tint(pharmacy ? PPPharmacyOptionInk.accent : AdminSurface.primary)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .interactiveDismissDisabled(busy || hasPendingSave || hasUnsavedChanges)
        .onAppear {
            PPBrandFont.registerIfNeeded()
            if initialFingerprint == nil {
                if let pharmacyCombination { seedPharmacyCombination(pharmacyCombination) }
                initialFingerprint = draftFingerprint
            }
        }
        .confirmationDialog(Language.get(pharmacy ? "Rx_DiscardTitle" : "Variant_Studio_DiscardTitle", alter: "تجاهل التعديلات؟"),
                            isPresented: $showsDiscardConfirmation, titleVisibility: .visible) {
            Button(Language.get("Discard", alter: "تجاهل"), role: .destructive) {
                dismiss()
                if let pendingRecordID { onOpenFullRecord?(pendingRecordID) }
            }
            Button(Language.get(pharmacy ? "Rx_Keep" : "Variant_Studio_KeepEditing", alter: "متابعة التعديل"), role: .cancel) { pendingRecordID = nil }
        }
        .sheet(isPresented: $showsPharmacyPhoto, onDismiss: presentPhotoPicker) {
            pharmacyPhotoSheet
        }
        .sheet(isPresented: $isChoosingColorFullStudio) {
            PPAccessoryVariantColorEditorSheet(
                initialColor: color,
                usedIdentifiers: hasGenericOptions ? [] : usedColorIdentifiers,
                excludingIdentifier: originalColorID
            ) { chosen in
                color = chosen
                isChoosingColorFullStudio = false
            }
        }
        .confirmationDialog(
            Language.get("Inventory_PhotoSource_Title", alter: "إضافة صور"),
            isPresented: $showStudioPhotoSourceDialog,
            titleVisibility: .visible
        ) {
            Button(Language.get("Inventory_PhotoSource_Camera", alter: "التقاط بالكاميرا")) {
                requestStudioCamera()
            }
            Button(Language.get("Inventory_PhotoSource_Library", alter: "اختيار من مكتبة الصور")) {
                isPresentingImagePicker = true
            }
            Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {}
        } message: {
            Text(Language.get("Inventory_PhotoSource_Message", alter: "اختر التقاط صورة جديدة بالكاميرا أو اختيار صور من المكتبة."))
        }
        .fullScreenCover(isPresented: $showStudioCameraPicker) {
            PPLivePetCameraPicker { image in
                withAnimation(studioMotion) {
                    if remainingImageSlots > 0 {
                        stagedImages.append(image)
                    }
                }
            }
        }
        .alert(
            Language.get(pharmacy ? "Camera" : "Inventory_CameraPermission_Title", alter: "السماح باستخدام الكاميرا"),
            isPresented: $showStudioCameraAccessAlert
        ) {
            Button(Language.get(pharmacy ? "Settings" : "LivePetIntake_OpenSettings", alter: "فتح الإعدادات")) {
                guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(settingsURL)
            }
            Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {}
        } message: {
            Text(studioCameraAlertMessage.isEmpty ? Language.get(pharmacy ? "camera_permission_needed" : "Inventory_CameraPermission_Message", alter: "يحتاج التطبيق إذن الوصول للكاميرا لالتقاط الصور. يمكنك تفعيل الإذن من إعدادات الجهاز.") : studioCameraAlertMessage)
        }
        .sheet(isPresented: $isPresentingImagePicker) {
            PPVariantImagePickerSheet(maxSelection: max(1, remainingImageSlots)) { picked in
                withAnimation(studioMotion) { stagedImages.append(contentsOf: picked.prefix(remainingImageSlots)) }
                isPresentingImagePicker = false
            }
        }
        .fullScreenCover(item: $previewMedia) { media in PPLivePetMediaPreview(media: media) }
    }

    // MARK: Pharmacy option label and media

    // A new option must use the exact combination chosen in the family.
    // Only a new presentation inherits pricing and codes, never a retry.
    private func seedPharmacyCombination(_ item: PPAccessoryMatrixCombination) {
        selectedOptions = item.selectedOptions
        if let option = item.colorValue {
            color = PPAccessoryVariantColor(optionValue: option)
        }
        if let first = existingVariants.first {
            matchPharmacyBasePrice(first)
            if !first.sku.isEmpty {
                sku = first.sku + "-" + item.optionValues.map(\.canonicalValue).joined(separator: "-")
            }
        }
        generatePPBarcode()
    }

    private func matchPharmacyBasePrice(_ first: PPAccessoryVariant) {
        if let retail = first.retailPrice {
            retailPriceText = String(format: "%.2f", retail.doubleValue)
        }
        if canViewCosts, let cost = first.costPrice {
            costPriceText = String(format: "%.2f", cost.doubleValue)
        }
    }

    private var pharmacyIdentity: some View {
        VStack(alignment: .leading, spacing: 12) {
            adaptiveRow {
                Button {
                    focusedField = nil
                    showsPharmacyPhoto = true
                } label: {
                    pharmacyPhoto
                        .frame(width: 86, height: 86)
                        .background(PPPharmacyOptionInk.paper)
                        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera").frame(width: 34, height: 34)
                                .background(AdminSurface.surface, in: Circle()).padding(4)
                        }
                }
                .buttonStyle(PPVariantStudioPressStyle())
                .accessibilityLabel(Language.get("Rx_VariantPhoto", alter: nil))
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.get("Rx_VariantSizes", alter: nil))
                        .font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
                    Text(pharmacyCombination?.localizedTitle ?? optionIdentity).font(AdminType.title3)
                    studioRule
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if pharmacyCombination == nil { genericOptionsCard }
            if !mode.isEdit && meaningfulColor && pharmacyCombination == nil {
                Button {
                    focusedField = nil
                    isChoosingColorFullStudio = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "paintpalette").foregroundStyle(PPPharmacyOptionInk.accent)
                            .frame(width: 40, height: 40)
                            .background(AdminSurface.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Language.get("Rx_VariantColor", alter: nil))
                                .font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
                            Text(color.localizedName).font(AdminType.title3)
                        }
                        Spacer(minLength: 0)
                        Circle().fill(color.uiColorValue).frame(width: 30, height: 30)
                            .overlay(Circle().strokeBorder(AdminSurface.hairline))
                        Image(systemName: "chevron.forward").foregroundStyle(AdminCommandInk.secondary)
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PPVariantStudioPressStyle())
            }
            if !retainedRemoteURLs.isEmpty || !stagedImages.isEmpty {
                DisclosureGroup {
                    photosAtelierCard.padding(.top, 8)
                } label: {
                    Text(Language.get("Variant_Studio_Media_Title", alter: nil))
                        .font(AdminType.body).frame(minHeight: 44)
                }
            }
            studioRule
        }
    }

    @ViewBuilder private var pharmacyPhoto: some View {
        if let image = preferredPrimaryStagedImage ?? (retainedRemoteURLs.isEmpty ? stagedImages.first : nil) {
            Image(uiImage: image).resizable().scaledToFit()
        } else if let url = retainedRemoteURLs.first {
            AdminRemoteImage(url: URL(string: url), contentMode: .fit) { Image(systemName: "photo") }
        } else {
            Image(systemName: "photo").font(.title).foregroundStyle(AdminCommandInk.secondary)
        }
    }

    private var pharmacyPhotoSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    pharmacyPhoto
                        .frame(maxWidth: .infinity, minHeight: 184, maxHeight: 208)
                        .padding(16)
                        .background(PPPharmacyOptionInk.paper, in: RoundedRectangle(cornerRadius: 20))
                    if remainingImageSlots > 0 {
                        pharmacyPhotoRow("Rx_Camera", symbol: "camera") {
                            pendingPhotoAction = .camera
                            showsPharmacyPhoto = false
                        }
                        Divider()
                        pharmacyPhotoRow("Rx_Library", symbol: "photo") {
                            pendingPhotoAction = .library
                            showsPharmacyPhoto = false
                        }
                    }
                    if !stagedImages.isEmpty || !retainedRemoteURLs.isEmpty {
                        Divider()
                        pharmacyPhotoRow("Rx_RemovePhoto", symbol: "trash", destructive: true) {
                            if let image = preferredPrimaryStagedImage {
                                if let index = stagedImages.firstIndex(where: { $0 === image }) {
                                    stagedImages.remove(at: index)
                                }
                                preferredPrimaryStagedImage = nil
                            } else if !retainedRemoteURLs.isEmpty {
                                retainedRemoteURLs.removeFirst()
                            } else if !stagedImages.isEmpty {
                                stagedImages.removeFirst()
                            }
                            showsPharmacyPhoto = false
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(Language.get("Rx_VariantPhoto", alter: nil))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { showsPharmacyPhoto = false } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Language.get("Cancel", alter: nil))
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(552), .large])
        .presentationDragIndicator(.visible)
    }

    private func pharmacyPhotoRow(_ key: String, symbol: String, destructive: Bool = false,
                                  action: @escaping () -> Void) -> some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(destructive ? AdminSurface.crimson : PPPharmacyOptionInk.accent)
                Text(Language.get(key, alter: nil))
                    .foregroundStyle(destructive ? AdminSurface.crimson : AdminCommandInk.primary)
                Spacer(minLength: 0)
                if !destructive { Image(systemName: "chevron.forward").foregroundStyle(AdminCommandInk.secondary) }
            }
            .font(AdminType.title3).frame(minHeight: 64).contentShape(Rectangle())
        }
        .buttonStyle(PPVariantStudioPressStyle())
    }

    // Wait until the source sheet has closed before presenting a system picker.
    private func presentPhotoPicker() {
        defer { pendingPhotoAction = nil }
        guard !busy, !hasPendingSave, remainingImageSlots > 0 else { return }
        switch pendingPhotoAction {
        case .camera: requestStudioCamera()
        case .library: isPresentingImagePicker = true
        case nil: break
        }
    }

    private var pharmacyCodes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Language.get("Rx_VariantCodes", alter: nil))
                .font(AdminType.title3Bold).accessibilityAddTraits(.isHeader)
            adaptiveRow {
                pharmacyCode("Rx_SKU", value: $sku, field: .sku)
                pharmacyCode("Rx_Barcode", value: $barcode, field: .barcode)
            }
            if let message = barcodeConflictMessage { failureBanner(message) }
            if let message = skuConflictMessage { failureBanner(message) }
            studioRule
        }
    }

    private func pharmacyCode(_ key: String, value: Binding<String>, field: StudioField) -> some View {
        let title = Language.get(key, alter: nil)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
            TextField(title, text: value)
                .font(AdminType.bodyBold)
                .englishAlphanumericInput(text: value)
                .focused($focusedField, equals: field)
                .environment(\.layoutDirection, .leftToRight)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
                .contextMenu {
                    if !value.wrappedValue.isEmpty {
                        Button(Language.get("Rx_VariantCopy", alter: nil)) { UIPasteboard.general.string = value.wrappedValue }
                        Button(Language.get("MarketplaceBranches_Editor_ClearField", alter: nil)) { value.wrappedValue = "" }
                    }
                }
            Divider().overlay(focusedField == field ? PPPharmacyOptionInk.accent : AdminSurface.hairline)
            HStack(spacing: 6) {
                Button {
                    if field == .barcode { generatePPBarcode() } else { generateVariantSKU() }
                } label: {
                    Text(Language.get(field == .barcode ? "Rx_VariantGenerateBarcode" : "Rx_VariantGenerateSKU", alter: nil))
                        .font(AdminType.bodyBold).multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                }
                if field == .barcode {
                    AdminBarcodeScanButton { barcode = $0 }.frame(minWidth: 44, minHeight: 44)
                }
            }
            .foregroundStyle(PPPharmacyOptionInk.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pharmacyPricing: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Language.get("Rx_VariantPricing", alter: nil))
                .font(AdminType.title3Bold).accessibilityAddTraits(.isHeader)
            if pharmacyCombination != nil, let first = existingVariants.first {
                Button(Language.get("Variant_Studio_Match_Base_Price", alter: nil)) {
                    matchPharmacyBasePrice(first)
                }
                .font(AdminType.bodyBold).frame(minHeight: 44)
            }
            adaptiveRow {
                pharmacyAmount("Rx_Price", text: $retailPriceText, field: .retail)
                if case .edit = mode {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Language.get("Rx_CurrentUnits", alter: nil)).font(AdminType.callout)
                            .foregroundStyle(AdminCommandInk.secondary)
                        Label(quantity.englishDigits, systemImage: "lock").font(AdminType.title3).frame(minHeight: 44)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Button {
                        focusedField = nil
                        withAnimation(studioMotion) { showsPharmacyQuantity.toggle() }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Language.get("Quantity", alter: nil))
                                .font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
                            HStack {
                                Text(quantity.englishDigits).font(AdminType.title3).foregroundStyle(AdminCommandInk.primary)
                                Spacer(minLength: 8)
                                Image(systemName: showsPharmacyQuantity ? "chevron.up" : "chevron.down")
                                    .foregroundStyle(PPPharmacyOptionInk.accent)
                            }.frame(minHeight: 44)
                            Divider()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PPVariantStudioPressStyle())
                    .accessibilityAddTraits(showsPharmacyQuantity ? .isSelected : [])
                }
            }
            if case .edit = mode {
                variantStockHint
            } else if showsPharmacyQuantity { stockQuantityDialCard }
            if canViewCosts {
                pharmacyAmount("Price_Cost", text: $costPriceText, field: .cost)
                if let retail = retailPrice, let cost = costPrice, retail > 0 {
                    marginNote(amount: retail - cost, percentage: ((retail - cost) / retail) * 100)
                }
            }
        }
    }

    private func pharmacyAmount(_ key: String, text: Binding<String>, field: StudioField) -> some View {
        let title = Language.get(key, alter: nil)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
            TextField(title, text: text, prompt: Text("0.00"))
                .font(AdminType.title3)
                .keyboardType(.decimalPad)
                .focused($focusedField, equals: field)
                .environment(\.layoutDirection, .leftToRight)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
            Divider().overlay(focusedField == field ? PPPharmacyOptionInk.accent : AdminSurface.hairline)
        }
    }

    private var studioRule: some View {
        Rectangle().fill(AdminSurface.hairline).frame(height: AdminStroke.hairline).accessibilityHidden(true)
    }

    private func sectionHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AdminSurface.primary)
                .frame(width: 34, height: 34)
                .background(AdminSurface.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title).font(AdminType.headlineBold).foregroundStyle(AdminSurface.primaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Identity and options

    private var meaningfulColor: Bool {
        !hasGenericOptions || optionDefinitions.contains(where: \.isColorOption)
    }
    private var optionIdentity: String {
        let names = optionDefinitions.filter { !$0.isColorOption }.compactMap { definition in
            definition.values.first(where: { $0.id == (selectedOptions[definition.id] ?? selectedOptions[definition.key]) })?.localizedName
        }
        return names.isEmpty ? color.localizedName : names.joined(separator: " · ")
    }
    @ViewBuilder private var identitySpecimen: some View {
        if !meaningfulColor, let first = retainedRemoteURLs.first, let url = URL(string: first) {
            AdminRemoteImage(url: url, contentMode: .fit) { Image(systemName: "shippingbox") }
                .frame(width: 72, height: 84)
                .background(AdminSurface.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AdminSurface.primaryText.opacity(0.10)))
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(color.uiColorValue)
                .frame(width: 62, height: 72)
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(AdminSurface.primaryText.opacity(0.18)))
                .accessibilityHidden(true)
        }
    }

    private var chromaticAtelierCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                identitySpecimen
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.isEdit
                         ? Language.get("Variant_Studio_Editing", alter: "تعديل هذا المتغير")
                         : Language.get("Variant_Studio_Creating", alter: "متغير جديد"))
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminCommandInk.secondary)
                    Text(meaningfulColor ? color.localizedName : optionIdentity)
                        .font(AdminType.title2)
                        .foregroundStyle(AdminSurface.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    let alternate = Language.isRTL() ? color.nameEn : color.nameAr
                    if meaningfulColor && !alternate.isEmpty {
                        Text(alternate).font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
                            .environment(\.layoutDirection, Language.isRTL() ? .leftToRight : .rightToLeft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !mode.isEdit && !meaningfulColor {
                Button {
                    withAnimation(studioMotion) { showsColorTools.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(color.uiColorValue).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(AdminSurface.primaryText.opacity(0.2)))
                        Text(Language.get("Variant_Action_EditColor", alter: "تغيير اللون")).font(AdminType.footnoteBold)
                        Spacer()
                        Image(systemName: showsColorTools ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                    }.foregroundStyle(AdminCommandInk.secondary).frame(minHeight: 44)
                }.buttonStyle(PPVariantStudioPressStyle())
            }
            if !mode.isEdit && (meaningfulColor || showsColorTools) {
            adaptiveRow {
                Button {
                    UIPasteboard.general.string = color.hex
                    UISelectionFeedbackGenerator().selectionChanged()
                    isHexCopied = true
                } label: {
                    Label(isHexCopied ? Language.get("Variant_Hex_Copied", alter: "تم النسخ") : color.hex,
                          systemImage: isHexCopied ? "checkmark" : "doc.on.doc")
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .frame(minHeight: 44)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .buttonStyle(PPVariantStudioPressStyle())
                .onChange(of: color.hex) { _, _ in isHexCopied = false }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button { isChoosingColorFullStudio = true } label: {
                    Label(Language.get("Variant_Action_EditColor", alter: "تغيير اللون"), systemImage: "slider.horizontal.3")
                        .font(AdminType.footnoteBold)
                        .frame(minHeight: 44)
                }
                .buttonStyle(PPVariantStudioPressStyle())
                .foregroundStyle(AdminSurface.primary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presetColors, id: \.identifier) { preset in
                        let selected = color.identifier == preset.identifier
                        let unavailable = !hasGenericOptions && usedColorIdentifiers.contains(preset.identifier)
                            && preset.identifier != originalColorID
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(studioMotion) { color = preset }
                        } label: {
                            ZStack {
                                Circle().fill(preset.uiColorValue).frame(width: 30, height: 30)
                                    .overlay(Circle().strokeBorder(AdminSurface.primaryText.opacity(0.2), lineWidth: 1))
                                if selected || unavailable {
                                    Image(systemName: selected ? "checkmark" : "lock.fill")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(preset.uiColor.isDarkTone ? Color.white : Color.black)
                                }
                            }
                            .frame(width: 46, height: 46)
                            .overlay(Circle().strokeBorder(selected ? AdminSurface.primary : .clear, lineWidth: 2))
                            .opacity(unavailable && !selected ? 0.4 : 1)
                            .contentShape(Circle())
                        }
                        .buttonStyle(PPVariantStudioPressStyle())
                        .disabled(unavailable)
                        .accessibilityLabel(preset.accessibilityName)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(.vertical, 2)
            }
            }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var genericOptionsCard: some View {
        let definitions = optionDefinitions.filter { !$0.isColorOption && !$0.values.isEmpty }
        if mode.isEdit {
            // A saved combination carries its stock and history. Add a different
            // combination in the matrix instead of changing this SKU's identity.
            ForEach(optionDefinitions, id: \.id) { definition in
                let valueID = selectedOptions[definition.id] ?? selectedOptions[definition.key]
                if let value = definition.values.first(where: { $0.id == valueID }) {
                    LabeledContent(definition.localizedName, value: value.localizedName)
                        .font(AdminType.body)
                }
            }
        } else if !definitions.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(definitions, id: \.id) { definition in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(definition.localizedName).font(AdminType.footnoteBold).foregroundStyle(AdminCommandInk.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(definition.values, id: \.id) { value in
                                    let selected = (selectedOptions[definition.id] ?? selectedOptions[definition.key]) == value.id
                                    Button {
                                        UISelectionFeedbackGenerator().selectionChanged()
                                        withAnimation(studioMotion) {
                                            selectedOptions[definition.id] = value.id
                                            selectedOptions[definition.key] = value.id
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                                            Text(value.localizedName).font(AdminType.footnoteBold)
                                        }
                                        .padding(.horizontal, 14).frame(minHeight: 44)
                                        .foregroundStyle(selected ? Color.white : AdminSurface.primaryText)
                                        .background(selected ? AdminSurface.primary : AdminSurface.primaryText.opacity(0.045), in: Capsule())
                                        .overlay(Capsule().strokeBorder(selected ? AdminSurface.primary : AdminSurface.primaryText.opacity(0.14), lineWidth: 1))
                                    }
                                    .buttonStyle(PPVariantStudioPressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                    }
                }
                if let message = combinationConflictMessage { failureBanner(message) }
            }
        }
    }

    // MARK: Photos

    private var imageLimit: Int {
        pharmacyCombination == nil ? PPAccessoryVariantMediaService.maxImagesPerVariant : 6
    }

    private var remainingImageSlots: Int {
        max(0, imageLimit - retainedRemoteURLs.count - stagedImages.count)
    }

    private var photosAtelierCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            adaptiveRow {
                sectionHeading(Language.get(pharmacy ? "Variant_Studio_Media_Title" : "Variant_Studio_Photos_Heading", alter: "صور المتغير"), symbol: "photo.on.rectangle.angled")
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("\(retainedRemoteURLs.count + stagedImages.count) / \(imageLimit)")
                    .font(AdminType.captionBold).foregroundStyle(AdminCommandInk.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Text(Language.get(pharmacy ? "Variant_Studio_Photos_MakePrimary" : "Variant_Studio_PhotoHint", alter: "الصورة الرئيسية تظهر أولاً. اضغط على النجمة لتغييرها."))
                .font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(retainedRemoteURLs.enumerated()), id: \.element) { index, url in
                        mediaTile(primary: index == 0 && preferredPrimaryStagedImage == nil,
                                  preview: {
                            if let parsed = URL(string: url) { previewMedia = PPLivePetPreviewMedia(source: .remote(parsed)) }
                        }, promote: { promoteRemoteImageToPrimary(at: index) }, remove: {
                            guard retainedRemoteURLs.indices.contains(index) else { return }
                            withAnimation(studioMotion) { retainedRemoteURLs.remove(at: index) }
                        }) {
                            AdminRemoteImage(url: URL(string: url), contentMode: .fit) {
                                Image(systemName: "photo").foregroundStyle(AdminCommandInk.tertiary)
                            }
                        }
                        .accessibilityLabel(pharmacy
                            ? Language.get("Rx_VariantPhoto", alter: nil) + " " + (index + 1).formatted()
                            : String(format: Language.get("Variant_Media_Preview_Format", alter: "معاينة الصورة رقم %ld"), index + 1))
                    }
                    ForEach(Array(stagedImages.enumerated()), id: \.offset) { index, image in
                        let primary = preferredPrimaryStagedImage.map { $0 === image }
                            ?? (retainedRemoteURLs.isEmpty && index == 0)
                        mediaTile(primary: primary,
                                  preview: { previewMedia = PPLivePetPreviewMedia(source: .local(image)) },
                                  promote: { promoteStagedImageToPrimary(at: index) }, remove: {
                            guard stagedImages.indices.contains(index) else { return }
                            if preferredPrimaryStagedImage === image { preferredPrimaryStagedImage = nil }
                            withAnimation(studioMotion) { stagedImages.remove(at: index) }
                        }) {
                            Image(uiImage: image).resizable().scaledToFit()
                        }
                    }
                    if remainingImageSlots > 0 {
                        Button {
                            if pharmacy { showsPharmacyPhoto = true } else { showStudioPhotoSourceDialog = true }
                        } label: {
                            VStack(spacing: 12) {
                                Image(systemName: "plus").font(.system(size: 25, weight: .light))
                                Text(Language.get("Variant_Studio_Photos_Add", alter: "إضافة صور"))
                                    .font(AdminType.footnoteBold).multilineTextAlignment(.center)
                            }
                            .foregroundStyle(AdminSurface.primary)
                            .frame(width: 112, height: 150)
                            .background(AdminSurface.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(AdminSurface.primary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                        }.buttonStyle(PPVariantStudioPressStyle())
                    }
                }.padding(.vertical, 2)
            }
        }
    }

    private func mediaTile<Content: View>(primary: Bool, preview: @escaping () -> Void,
                                         promote: @escaping () -> Void, remove: @escaping () -> Void,
                                         @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Button(action: preview) {
                content().frame(width: 112, height: 108).clipped()
                    .background(AdminSurface.primaryText.opacity(0.04))
            }
            .buttonStyle(PPVariantStudioPressStyle())
            .accessibilityLabel(Language.get(pharmacy ? "Rx_VariantPhoto" : "Variant_Media_Staged_Preview", alter: "معاينة الصورة المحددة"))
            HStack(spacing: 0) {
                Button(action: promote) {
                    Image(systemName: primary ? "star.fill" : "star")
                        .foregroundStyle(primary ? AdminSurface.primary : AdminCommandInk.secondary)
                        .frame(width: 56, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("Variant_Media_MakePrimary", alter: "تعيين كصورة رئيسية"))
                .accessibilityAddTraits(primary ? .isSelected : [])
                Button(action: remove) {
                    Image(systemName: "minus.circle")
                        .foregroundStyle(AdminCommandInk.secondary)
                        .frame(width: 56, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("Variant_Media_Remove", alter: "إزالة الصورة"))
            }.font(.system(size: 16, weight: .medium)).buttonStyle(PPVariantStudioPressStyle())
                .background(primary ? AdminSurface.primary.opacity(0.07) : AdminSurface.primaryText.opacity(0.035))
        }
        .background(AdminSurface.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(primary ? AdminSurface.primary : AdminSurface.hairline, lineWidth: primary ? 1.5 : 1))
    }

    private func promoteRemoteImageToPrimary(at index: Int) {
        guard retainedRemoteURLs.indices.contains(index) else { return }
        preferredPrimaryStagedImage = nil
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(studioMotion) {
            let url = retainedRemoteURLs.remove(at: index)
            retainedRemoteURLs.insert(url, at: 0)
        }
    }
    private func promoteStagedImageToPrimary(at index: Int) {
        guard stagedImages.indices.contains(index) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(studioMotion) {
            let image = stagedImages.remove(at: index)
            stagedImages.insert(image, at: 0)
            preferredPrimaryStagedImage = image
        }
    }

    // MARK: Quantity

    private var variantStockHint: some View {
        Text(Language.get("ProInventory_VariantStockHint", alter: nil))
            .font(AdminType.footnote)
            .foregroundStyle(AdminCommandInk.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var stockQuantityDialCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeading(Language.get("Variant_Studio_Stock_Title", alter: "الكمية والمخزون الحالي"), symbol: "shippingbox")
            VStack(spacing: 12) {
                if dynamicTypeSize.isAccessibilitySize { quantityReadout }
                HStack(spacing: 16) {
                    quantityButton(symbol: "minus", delta: -1)
                    if dynamicTypeSize.isAccessibilitySize { Spacer() }
                    else { quantityReadout }
                    quantityButton(symbol: "plus", delta: 1)
                }
            }
            .padding(16)
            .background(AdminSurface.primaryText.opacity(0.065), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(AdminSurface.primaryText.opacity(0.12)))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([1, 5, 10, 25, 50], id: \.self) { delta in
                        Button { changeQuantity(by: delta) } label: {
                            Text(verbatim: "+\(delta)").font(AdminType.subheadlineBold)
                                .frame(minWidth: 44, minHeight: 44)
                                .padding(.horizontal, 4)
                                .background(AdminSurface.primaryText.opacity(0.05), in: Capsule())
                                .overlay(Capsule().strokeBorder(AdminSurface.primaryText.opacity(0.12)))
                                .environment(\.layoutDirection, .leftToRight)
                        }.buttonStyle(PPVariantStudioPressStyle()).foregroundStyle(AdminSurface.primaryText)
                    }
                    Button { withAnimation(studioMotion) { quantity = 0 } } label: {
                        Text(Language.get(pharmacy ? "Rx_ZeroUnits" : "Reset", alter: "تصفير")).font(AdminType.footnoteBold)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                    }.buttonStyle(PPVariantStudioPressStyle()).foregroundStyle(AdminCommandInk.secondary).disabled(quantity == 0)
                }
            }
        }
    }
    private var quantityReadout: some View {
        VStack(spacing: 0) {
            Text(quantity.englishDigits)
                .font(AdminType.largeTitle)
                .contentTransition(.numericText())
                .foregroundStyle(AdminSurface.primaryText)
            Text(Language.get(pharmacy ? "Rx_ItemsUnits" : "Piece", alter: "حبة"))
                .font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Language.get("Variant_Studio_Stock_Title", alter: "الكمية والمخزون الحالي"))
        .accessibilityValue(quantity.englishDigits)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: changeQuantity(by: 1)
            case .decrement: changeQuantity(by: -1)
            @unknown default: break
            }
        }
    }
    private func changeQuantity(by delta: Int) {
        let (updated, overflow) = quantity.addingReportingOverflow(delta)
        guard !overflow else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(studioMotion) { quantity = max(0, updated) }
    }
    private func quantityButton(symbol: String, delta: Int) -> some View {
        Button { changeQuantity(by: delta) } label: {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .frame(width: 48, height: 48)
                .background(delta > 0 ? AdminSurface.primary : AdminSurface.surface, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(delta > 0 ? Color.white : AdminSurface.primaryText)
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(AdminSurface.primaryText.opacity(0.08)))
                .shadow(color: Color.black.opacity(0.08), radius: 5, y: 3)
                .opacity(delta < 0 && quantity == 0 ? 0.35 : 1)
        }
        .buttonStyle(PPVariantStudioPressStyle()).disabled(delta < 0 && quantity == 0)
        .accessibilityLabel(pharmacy
            ? Language.get(delta > 0 ? "Rx_PlusOne" : "Rx_MinusOne", alter: nil)
            : Language.get(delta > 0 ? "Variant_Studio_IncreaseQuantity" : "Variant_Studio_DecreaseQuantity", alter: delta > 0 ? "زيادة" : "تقليل"))
    }

    // MARK: Pricing

    private var commercePricingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading(Language.get("Variant_Studio_PricingHeading", alter: "التسعير"), symbol: "tag")
            priceInputField(title: Language.get("Variant_RetailPrice", alter: "سعر البيع"), text: $retailPriceText, field: .retail, prominent: true)
            if canViewCosts {
                priceInputField(title: Language.get("Price_Cost", alter: "سعر التكلفة (اختياري)"), text: $costPriceText, field: .cost)
                if mode.isEdit, costPriceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(Language.get("Variant_Studio_CostUnchanged", alter: "ترك الحقل فارغًا يحافظ على التكلفة المحفوظة."))
                        .font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let retail = retailPrice, let cost = costPrice, retail > 0 {
                    marginNote(amount: retail - cost, percentage: ((retail - cost) / retail) * 100)
                }
            }
        }
    }
    private func priceInputField(title: String, text: Binding<String>, field: StudioField, prominent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title).font(AdminType.footnoteBold)
                Spacer(minLength: 8)
                Image(systemName: focusedField == field ? "pencil.line" : "pencil")
                    .font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            }.foregroundStyle(focusedField == field ? AdminSurface.primary : AdminCommandInk.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                let valueFont = prominent ? AdminType.largeTitle : AdminType.title2
                TextField(
                    title,
                    text: text,
                    prompt: Text("0.00")
                        .font(valueFont)
                        .foregroundColor(AdminCommandInk.tertiary)
                )
                .keyboardType(.decimalPad)
                .focused($focusedField, equals: field)
                .font(valueFont)
                .foregroundStyle(AdminSurface.primaryText)
                .multilineTextAlignment(Language.isRTL() ? .trailing : .leading)
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityLabel(title)
                Text(Language.get("QAR", alter: "ر.ق"))
                    .font(AdminType.footnoteBold).foregroundStyle(prominent ? AdminSurface.primary : AdminCommandInk.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(prominent ? AdminSurface.primary.opacity(0.09) : AdminSurface.primaryText.opacity(0.05), in: Capsule())
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(focusedField == field ? AdminSurface.primary.opacity(0.04) : AdminSurface.primaryText.opacity(prominent ? 0.055 : 0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(focusedField == field ? AdminSurface.primary : AdminSurface.primaryText.opacity(0.15), lineWidth: 1.5))
            .animation(studioMotion, value: focusedField)
            if !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               parsedAmount(text.wrappedValue) == nil || (field != .cost && parsedAmount(text.wrappedValue) == 0) {
                Text(Language.get(field == .cost ? "Variant_Studio_InvalidCost" : "Variant_Studio_InvalidPrice",
                                  alter: field == .cost ? "أدخل تكلفة صحيحة غير سالبة، بمنزلتين عشريتين كحد أقصى." : "أدخل سعرًا أكبر من صفر، بمنزلتين عشريتين كحد أقصى."))
                    .font(AdminType.footnote).foregroundStyle(AdminSurface.crimson)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder private func marginNote(amount: Double, percentage: Double) -> some View {
        if amount.isFinite, percentage.isFinite {
            Label(String(format: Language.get("Variant_Studio_Profit_Format", alter: "الربح: %@ (هامش الربح: %@%%)"),
                         PetAccessory.formatCurrency(NSNumber(value: amount)), String(format: "%.0f", percentage)),
                  systemImage: amount >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(AdminType.footnoteBold)
                .foregroundStyle(amount >= 0 ? AdminSurface.emerald : AdminSurface.crimson)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background((amount >= 0 ? AdminSurface.emerald : AdminSurface.crimson).opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
        }
    }

    // MARK: Product identifiers

    private var identifiersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading(Language.get("Variant_Studio_IdentifiersHeading", alter: "تعريف المتغير"), symbol: "barcode")
            identifierField(title: Language.get("CatalogIntake_BarcodeLabel", alter: "الباركود"), text: $barcode, field: .barcode)
            adaptiveRow {
                Button { generatePPBarcode() } label: {
                    Label(Language.get("CatalogIntake_GeneratePPBarcode", alter: "توليد باركود PP"), systemImage: "sparkles")
                        .font(AdminType.footnoteBold).frame(minHeight: 44)
                }.buttonStyle(PPVariantStudioPressStyle())
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                AdminBarcodeScanButton { barcode = $0 }.frame(minWidth: 44, minHeight: 44)
            }.foregroundStyle(AdminSurface.primary)
            if let message = barcodeConflictMessage { failureBanner(message) }
            identifierField(title: Language.get("CatalogIntake_SKULabel", alter: "رمز المنتج (SKU)"), text: $sku, field: .sku)
            Button { generateVariantSKU() } label: {
                Label(Language.get("Generate_SKU_Auto", alter: "توليد SKU"), systemImage: "wand.and.stars")
                    .font(AdminType.footnoteBold).frame(minHeight: 44)
            }.buttonStyle(PPVariantStudioPressStyle()).foregroundStyle(AdminSurface.primary)
            if let message = skuConflictMessage { failureBanner(message) }
        }
    }
    private func identifierField(title: String, text: Binding<String>, field: StudioField) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: field == .barcode ? "barcode" : "number")
                .font(AdminType.footnoteBold)
                .foregroundStyle(focusedField == field ? AdminSurface.primary : AdminCommandInk.secondary)
            VStack(spacing: 0) {
                TextField(
                    title,
                    text: text,
                    prompt: Text(title)
                        .font(AdminType.body)
                        .foregroundColor(AdminCommandInk.tertiary)
                )
                .font(AdminType.bodyBold)
                .englishAlphanumericInput(text: text)
                .focused($focusedField, equals: field)
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 16).frame(minHeight: 52)
                .accessibilityLabel(title)
                if !text.wrappedValue.isEmpty {
                    studioRule
                    HStack {
                        Button {
                            UIPasteboard.general.string = text.wrappedValue
                            UISelectionFeedbackGenerator().selectionChanged()
                            copiedField = field
                        } label: {
                            Label(copiedField == field ? Language.get("Variant_Hex_Copied", alter: "تم النسخ") : Language.get("Copy", alter: "نسخ"), systemImage: copiedField == field ? "checkmark" : "doc.on.doc")
                                .font(AdminType.captionBold).frame(minHeight: 44)
                        }
                        Spacer()
                        Button { text.wrappedValue = "" } label: {
                            Label(Language.get("Clear", alter: "مسح"), systemImage: "xmark.circle")
                                .font(AdminType.captionBold).frame(minHeight: 44)
                        }
                    }.buttonStyle(PPVariantStudioPressStyle()).foregroundStyle(AdminCommandInk.secondary).padding(.horizontal, 16)
                        .background(AdminSurface.primaryText.opacity(0.035))
                }
            }
            .background(AdminSurface.primaryText.opacity(0.025), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(focusedField == field ? AdminSurface.primary : AdminSurface.primaryText.opacity(0.15), lineWidth: 1.5))
            .animation(studioMotion, value: focusedField)
            .onChange(of: text.wrappedValue) { _, _ in if copiedField == field { copiedField = nil } }
        }
    }
    private func generatePPBarcode() {
        UISelectionFeedbackGenerator().selectionChanged()
        let timestamp = Int(Date().timeIntervalSince1970) % 1_000_000_000
        barcode = String(format: "PP%09d%d", timestamp, Int.random(in: 0...9))
    }
    private func generateVariantSKU() {
        UISelectionFeedbackGenerator().selectionChanged()
        let tag = color.nameEn.filter { $0.isLetter }.prefix(3).uppercased()
        sku = "\(tag.isEmpty ? "CLR" : String(tag))-\(Int.random(in: 100...999))"
    }

    // MARK: Saving and recovery

    private func studioSaveDock(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            studioRule
            if busy {
                Text(Language.get(pharmacy ? "Rx_Saving" : "Variant_Studio_SavingGuidance", alter: "جارٍ حفظ هذا المتغير وتأكيد النتيجة. انتظر قبل إجراء تعديلات أخرى."))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.top, 12)
                    .frame(maxWidth: 720, alignment: .leading)
            } else if let issue = submitIssue {
                VStack(alignment: .leading, spacing: 4) {
                    Label(issue.message, systemImage: "exclamationmark.circle.fill")
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.crimson)
                        .fixedSize(horizontal: false, vertical: true)
                    if !hasPendingSave {
                        Button(Language.get(pharmacy ? "Edit" : "Variant_Studio_ReviewField", alter: "انتقل إلى الحقل المطلوب")) {
                            focusedField = issue.field
                            withAnimation(studioMotion) { proxy.scrollTo(issue.sectionID, anchor: .top) }
                        }
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.primary)
                        .frame(minHeight: 44)
                        .buttonStyle(PPVariantStudioPressStyle())
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12)
                .frame(maxWidth: 720, alignment: .leading)
                .accessibilityIdentifier("variant.studio.saveIssue")
            } else if hasPendingSave {
                Text(Language.get(pharmacy ? "Rx_KeepDraft" : "Variant_Studio_PendingHint", alter: "لم يكتمل تأكيد الحفظ. أعد المحاولة بنفس التعديلات لإكمال العملية بأمان."))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.top, 12)
                    .frame(maxWidth: 720, alignment: .leading)
            }
            Button(action: submit) {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(.white) }
                    else { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
                    Text(busy ? Language.get("Saving", alter: "جارٍ الحفظ...")
                         : hasPendingSave ? Language.get(pharmacy ? "Rx_RetryChanges" : "Variant_Studio_ResumeSave", alter: "إكمال الحفظ")
                         : pharmacy ? Language.get("Rx_VariantSave", alter: nil)
                         : Language.get(mode.isEdit ? "Variant_Studio_Save" : "Variant_Add_Create",
                                        alter: mode.isEdit ? "حفظ التعديلات" : "إنشاء اللون"))
                        .font(AdminType.bodyBold)
                }
                .foregroundStyle(canSubmit || busy ? Color.white : AdminCommandInk.secondary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
                .background(canSubmit || busy ? AdminSurface.primary : AdminSurface.control,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PPVariantStudioPressStyle()).disabled(!canSubmit)
            .accessibilityIdentifier("variant.studio.save")
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: 720)
        }.frame(maxWidth: .infinity).background(AdminSurface.surface)
    }
    private func failureBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(message, systemImage: "exclamationmark.circle.fill")
                .font(AdminType.footnoteBold).foregroundStyle(AdminSurface.crimson)
                .fixedSize(horizontal: false, vertical: true)
            Text(Language.get("Variant_Recovery_DraftKept", alter: "تم الاحتفاظ بتعديلاتك."))
                .font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(AdminSurface.crimson.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
    private var safetyNoteCard: some View {
        Text(Language.get(pharmacy ? "Rx_VariantHint" : "Variant_Studio_SaveScope", alter: "تُحفظ الصور والأسعار والمخزون لهذا المتغير فقط."))
            .font(AdminType.footnote).foregroundStyle(AdminCommandInk.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func deepLinkRecordButton(variant: PPAccessoryVariant, action: @escaping (String) -> Void) -> some View {
        Button {
            focusedField = nil
            if hasUnsavedChanges {
                pendingRecordID = variant.productId
                showsDiscardConfirmation = true
            } else { dismiss(); action(variant.productId) }
        } label: {
            HStack(spacing: 12) {
                Text(Language.get("Variant_Studio_OpenFullRecord", alter: "فتح السجل الكامل في إدارة الأصناف"))
                    .font(AdminType.footnoteBold).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.forward").flipsForRightToLeftLayoutDirection(true)
            }.foregroundStyle(AdminSurface.primary).frame(minHeight: 48)
        }.buttonStyle(PPVariantStudioPressStyle())
    }

    // MARK: - Submit

    private func submit() {
        guard canSubmit, let retailPrice else { return }
        focusedField = nil
        localSubmitting = true
        localFailure = nil
        Task { @MainActor in
            let success: Bool
            switch mode {
            case .create:
                success = await onCreate(
                    color,
                    selectedOptions,
                    sku,
                    barcode,
                    retailPrice,
                    costPrice,
                    wholesalePrice,
                    quantity,
                    stagedImages
                )
            case .edit(let variant):
                success = await onUpdate(
                    variant.productId,
                    color,
                    selectedOptions,
                    sku,
                    barcode,
                    retailPrice,
                    costPrice,
                    wholesalePrice,
                    quantity,
                    stagedImages,
                    retainedRemoteURLs,
                    preferredPrimaryStagedImage
                )
            }
            localSubmitting = false
            if success {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                // Creation already closes the matrix sheet in its completion.
                if pharmacyCombination == nil { dismiss() }
            } else {
                localFailure = errorMessage?() ?? Language.get(
                    "Variant_Studio_SaveFailed",
                    alter: "تعذر حفظ التعديلات. لم يتم فقدان أي بيانات، يرجى المحاولة مرة أخرى."
                )
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

private struct PPVariantStudioPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(AdminSurface.primaryText.opacity(0.09), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.025), radius: 12, y: 5)
    }
}

private struct PPVariantStudioPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

// MARK: - Colour editor sheet (Category-Defining Atelier)

struct PPAccessoryVariantColorEditorSheet: View {
    let initialColor: PPAccessoryVariantColor?
    let usedIdentifiers: Set<String>
    /// The colour currently assigned to the variant being edited, which must not
    /// count as a duplicate of itself.
    let excludingIdentifier: String?
    let onPick: (PPAccessoryVariantColor) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var nameAr: String = ""
    @State private var nameEn: String = ""
    @State private var hex: String = "#CCCCCC"
    @State private var identifier: String = ""
    @State private var isCustom = false
    @State private var selectedSwiftUIColor: Color = .gray
    @State private var isHexCopied = false

    @Environment(\.pharmacyVariantPresentation) private var pharmacy
    @Environment(\.dynamicTypeSize) private var typeSize

    private let neutralsIds: Set<String> = ["black", "white", "grey", "beige", "brown"]
    private let warmIds: Set<String> = ["crimson-red", "rose-pink", "amber-orange", "sun-yellow"]
    private let coolIds: Set<String> = ["forest-green", "teal", "ocean-blue", "navy", "violet"]

    var body: some View {
        if pharmacy {
            pharmacyPalette
        } else {
            standardPalette
        }
    }

    private var pharmacyPalette: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 16) {
                        Circle().fill(previewColor.uiColorValue)
                            .frame(width: 64, height: 64)
                            .overlay(Circle().strokeBorder(AdminSurface.hairline))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(previewColor.localizedName).font(AdminType.title3)
                            Button {
                                UIPasteboard.general.string = hex
                                isHexCopied = true
                            } label: {
                                Text(isHexCopied ? Language.get("Variant_Hex_Copied", alter: nil) : hex)
                                    .font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
                                    .frame(minHeight: 44)
                            }
                            .accessibilityHint(Language.get("Rx_VariantCopy", alter: nil))
                            .onChange(of: hex) { _, _ in isHexCopied = false }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(PPPharmacyOptionInk.paper, in: RoundedRectangle(cornerRadius: 20))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 138 : 82),
                                                 spacing: 10, alignment: .top)], spacing: 16) {
                        ForEach(PPAccessoryVariantColorLibrary.entries, id: \.identifier) { entry in
                            pharmacySwatch(entry)
                        }
                    }
                    pharmacyCustomColor
                    if let problem { conflictWarningBanner(problem) }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    guard problem == nil else { return }
                    onPick(previewColor)
                    dismiss()
                } label: {
                    Label(Language.get("Rx_VariantUseColor", alter: nil), systemImage: "checkmark")
                        .font(AdminType.title3).foregroundStyle(problem == nil ? Color.white : AdminCommandInk.secondary)
                        .padding(8).frame(maxWidth: .infinity, minHeight: 56)
                        .background(problem == nil ? AdminSurface.primary : AdminSurface.control,
                                    in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                }
                .buttonStyle(PPVariantStudioPressStyle())
                .disabled(problem != nil)
                .frame(maxWidth: 640)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(AdminSurface.surface)
            }
            .navigationTitle(Language.get("Rx_VariantColor", alter: nil))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Language.get("Cancel", alter: nil))
                }
            }
        }
        .tint(PPPharmacyOptionInk.accent)
        .presentationDragIndicator(.visible)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear(perform: seed)
    }

    private func pharmacySwatch(_ entry: PPAccessoryVariantColor) -> some View {
        let selected = previewColor.identifier == entry.identifier
        let taken = usedIdentifiers.contains(entry.identifier) && entry.identifier != excludingIdentifier
        return Button {
            nameAr = entry.nameAr
            nameEn = entry.nameEn
            hex = entry.hex
            identifier = entry.identifier
            isCustom = false
            selectedSwiftUIColor = entry.uiColorValue
        } label: {
            VStack(spacing: 6) {
                Circle().fill(entry.uiColorValue)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(AdminSurface.primaryText.opacity(0.22)))
                    .padding(5)
                    .overlay(Circle().strokeBorder(selected ? PPPharmacyOptionInk.accent : Color.clear, lineWidth: 2))
                    .overlay {
                        if taken || selected {
                            Image(systemName: taken ? "lock.fill" : "checkmark")
                                .font(.footnote.bold()).foregroundStyle(entry.uiColor.isDarkTone ? Color.white : .black)
                        }
                    }
                Text(entry.localizedName).font(selected ? AdminType.bodyBold : AdminType.body)
                    .foregroundStyle(selected ? PPPharmacyOptionInk.accent : AdminCommandInk.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPVariantStudioPressStyle())
        .disabled(taken)
        .accessibilityLabel(taken ? entry.accessibilityName + ", " + Language.get("Variant_AlreadyUsed", alter: nil)
                            : entry.accessibilityName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var pharmacyCustomColor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Language.get("Variant_Hex", alter: nil)).font(AdminType.callout)
                .foregroundStyle(AdminCommandInk.secondary)
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    Text("#")
                    TextField("RRGGBB", text: hexDigitsBinding)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .accessibilityLabel(Language.get("Variant_Hex", alter: nil))
                }
                .font(AdminType.title3)
                .environment(\.layoutDirection, .leftToRight)
                ColorPicker(Language.get("Variant_Spectrum_Picker", alter: nil), selection: Binding(
                    get: { selectedSwiftUIColor },
                    set: { value in
                        selectedSwiftUIColor = value
                        handleColorPickerChange(value)
                    }
                ), supportsOpacity: false)
                .labelsHidden().frame(minWidth: 44, minHeight: 44)
            }
            Divider()
            TextField(Language.get("Variant_NameAr", alter: nil), text: Binding(
                get: { nameAr }, set: { nameAr = $0; isCustom = true }
            ))
            .environment(\.layoutDirection, .rightToLeft).frame(minHeight: 44)
            Divider()
            TextField(Language.get("Variant_NameEn", alter: nil), text: Binding(
                get: { nameEn }, set: { nameEn = $0; isCustom = true }
            ))
            .environment(\.layoutDirection, .leftToRight).frame(minHeight: 44)
        }
        .font(AdminType.bodyBold)
        .padding(16)
        .background(PPPharmacyOptionInk.paper, in: RoundedRectangle(cornerRadius: 18))
    }

    private var standardPalette: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    heroStageCard
                    paletteGroupsSection
                    customStudioSection

                    if let problem {
                        conflictWarningBanner(problem)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(AdminSurface.background.ignoresSafeArea())
            .navigationTitle(Language.get("Variant_ChooseColor", alter: "اختيار اللون"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(Language.get("Variant_ChooseColor", alter: "اختيار اللون"))
                        .font(PPBrandFont.bold(size: 18, relativeTo: .headline))
                        .foregroundStyle(AdminCommandInk.primary)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(Language.get("Cancel", alter: "إلغاء")) {
                        dismiss()
                    }
                    .font(AdminType.callout)
                    .foregroundStyle(AdminCommandInk.secondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        onPick(previewColor)
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                            Text(Language.get("Done", alter: "تم"))
                                .font(AdminType.calloutBold)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(problem == nil ? AdminSurface.primary : AdminSurface.primary.opacity(0.35))
                        )
                        .foregroundStyle(.white)
                    }
                    .disabled(problem != nil)
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear(perform: seed)
    }

    private func seed() {
        if let initialColor, !initialColor.identifier.isEmpty {
            nameAr = initialColor.nameAr
            nameEn = initialColor.nameEn
            hex = initialColor.hex
            identifier = initialColor.identifier
            selectedSwiftUIColor = initialColor.uiColorValue
        } else if let firstPreset = PPAccessoryVariantColorLibrary.entries.first {
            nameAr = firstPreset.nameAr
            nameEn = firstPreset.nameEn
            hex = firstPreset.hex
            identifier = firstPreset.identifier
            selectedSwiftUIColor = firstPreset.uiColorValue
        }
    }

    // MARK: - Hero Swatch Stage Card

    private var heroStageCard: some View {
        VStack(spacing: 14) {
            // Dimensional Glowing Swatch
            ZStack {
                // Dynamic Breathing Ambient Glow
                Circle()
                    .fill(previewColor.uiColorValue)
                    .frame(width: 88, height: 88)
                    .blur(radius: 22)
                    .opacity(0.42)

                // Tactile Color Disc
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                previewColor.uiColorValue,
                                previewColor.uiColorValue.opacity(0.85)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                    .overlay(
                        Circle().strokeBorder(
                            previewColor.requiresContrastBorder
                                ? AdminSurface.primaryText.opacity(0.40)
                                : Color.white.opacity(0.25),
                            lineWidth: previewColor.requiresContrastBorder ? 1.5 : 1
                        )
                    )
                    .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 4)
                    .overlay(
                        Image(systemName: "circle.hexagongrid.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(previewColor.uiColor.isDarkTone ? Color.white.opacity(0.90) : Color.black.opacity(0.70))
                    )
            }
            .padding(.top, 4)

            // Dynamic Bilingual Title Header
            VStack(spacing: 4) {
                Text(previewColor.localizedName.isEmpty ? Language.get("Variant_Custom", alter: "لون مخصص") : previewColor.localizedName)
                    .font(AdminType.title3Bold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)

                if !previewColor.nameEn.isEmpty && Language.isRTL() {
                    Text(previewColor.nameEn)
                        .font(AdminType.caption)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .lineLimit(1)
                } else if !previewColor.nameAr.isEmpty && !Language.isRTL() {
                    Text(previewColor.nameAr)
                        .font(AdminType.caption)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .lineLimit(1)
                }
            }

            // Hex & Contrast Indicators
            HStack(spacing: 8) {
                // Hex Capsule with tap-to-copy
                Button {
                    UIPasteboard.general.string = previewColor.hex
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        isHexCopied = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        withAnimation { isHexCopied = false }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isHexCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isHexCopied ? Language.get("Variant_Hex_Copied", alter: "تم نسخ رمز اللون") : previewColor.hex)
                            .font(AdminType.caption2.monospaced())
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AdminSurface.control, in: Capsule())
                    .foregroundStyle(isHexCopied ? AdminSurface.emerald : AdminSurface.primaryText)
                }
                .buttonStyle(.plain)

                // Live Contrast Status
                HStack(spacing: 4) {
                    Image(systemName: previewColor.requiresContrastBorder ? "eye.trianglebadge.exclamationmark" : "checkmark.seal.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(previewColor.requiresContrastBorder ? AdminSurface.amber : AdminSurface.emerald)
                    Text(previewColor.requiresContrastBorder
                         ? Language.get("Variant_Contrast_Attention", alter: "قد يحتاج لإطار تباين")
                         : Language.get("Variant_Contrast_Optimal", alter: "تباين ممتاز (مقروء بوضوح)"))
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminCommandInk.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(AdminSurface.control, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AdminSurface.surface)
                .shadow(color: Color.black.opacity(0.04), radius: 10, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
    }

    // MARK: - Harmonized Palettes Section

    private var paletteGroupsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    Language.get("Variant_Preset_Palettes", alter: "المجموعات اللونية المتناسقة"),
                    systemImage: "paintpalette.fill"
                )
                .font(AdminType.subheadlineBold)
                .foregroundStyle(AdminSurface.primaryText)

                Spacer()
            }

            paletteGroupRow(
                title: Language.get("Variant_Palette_Neutrals", alter: "الأساسيات والمحايدة"),
                entries: PPAccessoryVariantColorLibrary.entries.filter { neutralsIds.contains($0.identifier) }
            )

            paletteGroupRow(
                title: Language.get("Variant_Palette_Warm", alter: "الدرجات الدافئة والحيوية"),
                entries: PPAccessoryVariantColorLibrary.entries.filter { warmIds.contains($0.identifier) }
            )

            paletteGroupRow(
                title: Language.get("Variant_Palette_Cool", alter: "الدرجات الباردة والعميقة"),
                entries: PPAccessoryVariantColorLibrary.entries.filter { coolIds.contains($0.identifier) }
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AdminSurface.surface)
                .shadow(color: Color.black.opacity(0.04), radius: 10, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
    }

    private func paletteGroupRow(title: String, entries: [PPAccessoryVariantColor]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AdminType.caption2Bold)
                .foregroundStyle(AdminCommandInk.secondary)
                .padding(.horizontal, 2)

            HStack(spacing: 12) {
                ForEach(entries, id: \.identifier) { entry in
                    atelierChip(entry)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func atelierChip(_ entry: PPAccessoryVariantColor) -> some View {
        let isSelected = (previewColor.identifier == entry.identifier) ||
            (!isCustom && hex.uppercased() == entry.hex.uppercased())
        let isTaken = usedIdentifiers.contains(entry.identifier) && entry.identifier != excludingIdentifier

        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                nameAr = entry.nameAr
                nameEn = entry.nameEn
                hex = entry.hex
                identifier = entry.identifier
                isCustom = false
                selectedSwiftUIColor = entry.uiColorValue
            }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    // Outer animated selection ring
                    Circle()
                        .strokeBorder(
                            isSelected ? AdminSurface.primary : Color.clear,
                            lineWidth: 2.5
                        )
                        .frame(width: 48, height: 48)

                    // Color Disc
                    Circle()
                        .fill(entry.uiColorValue)
                        .frame(width: 40, height: 40)
                        .overlay(
                            Circle().strokeBorder(
                                entry.requiresContrastBorder
                                    ? AdminSurface.primaryText.opacity(0.35)
                                    : Color.clear,
                                lineWidth: 1
                            )
                        )
                        .shadow(color: Color.black.opacity(isSelected ? 0.20 : 0.06), radius: isSelected ? 4 : 2, x: 0, y: 1)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(entry.uiColor.isDarkTone ? Color.white : Color.black.opacity(0.85))
                    }

                    if isTaken {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                }
                .scaleEffect(isSelected ? 1.08 : 1.0)

                Text(entry.localizedName)
                    .font(isSelected ? AdminType.caption2Bold : AdminType.caption2)
                    .foregroundStyle(isSelected ? AdminSurface.primary : AdminSurface.primaryText)
                    .lineLimit(1)
                    .frame(maxWidth: 54)
            }
            .frame(minWidth: 48)
            .opacity(isTaken ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isTaken)
        .accessibilityLabel(
            isTaken
                ? "\(entry.accessibilityName), \(Language.get("Variant_AlreadyUsed", alter: "مستخدم بالفعل"))"
                : entry.accessibilityName
        )
    }

    // MARK: - Custom Color Studio Deck

    private var customStudioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    Language.get("Variant_Custom_Section", alter: "استوديو التخصيص والمسميات"),
                    systemImage: "slider.horizontal.3"
                )
                .font(AdminType.subheadlineBold)
                .foregroundStyle(AdminSurface.primaryText)
                Spacer()
            }

            spectrumPickerRow
            hexInputRow
            Divider().padding(.vertical, 2)
            bilingualNameFields
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AdminSurface.surface)
                .shadow(color: Color.black.opacity(0.04), radius: 10, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
    }

    private var spectrumPickerRow: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.red, .orange, .yellow, .green, .blue, .purple],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 42)
                .opacity(0.85)

            HStack {
                Image(systemName: "eyedropper.halffull")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text(Language.get("Variant_Spectrum_Picker", alter: "لوحة الألوان التفاعلية"))
                    .font(AdminType.caption1Bold)
                    .foregroundStyle(.white)
                Spacer()
                ColorPicker("", selection: $selectedSwiftUIColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: selectedSwiftUIColor) { newColor in
                        handleColorPickerChange(newColor)
                    }
            }
            .padding(.horizontal, 14)
        }
    }

    private func handleColorPickerChange(_ newColor: Color) {
        let derived = UIColor(newColor).purePetsHex
        hex = derived
        isCustom = true
        for entry in PPAccessoryVariantColorLibrary.entries {
            if entry.hex.caseInsensitiveCompare(derived) == .orderedSame {
                nameAr = entry.nameAr
                nameEn = entry.nameEn
                identifier = entry.identifier
                break
            }
        }
    }

    private var hexDigitsBinding: Binding<String> {
        Binding(
            get: {
                hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
            },
            set: { newVal in
                let cleaned = newVal.filter { "0123456789ABCDEFabcdef".contains($0) }.uppercased()
                let formatted = "#" + String(cleaned.prefix(6))
                hex = formatted
                isCustom = true
                if formatted.count == 7 {
                    let temp = PPAccessoryVariantColor(identifier: "temp", nameAr: "", nameEn: "", hex: formatted)
                    selectedSwiftUIColor = temp.uiColorValue
                }
            }
        )
    }

    private var hexInputRow: some View {
        HStack {
            Text(Language.get("Variant_Hex", alter: "قيمة اللون"))
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminCommandInk.secondary)

            Spacer()

            HStack(spacing: 6) {
                Text("#")
                    .font(AdminType.footnoteBold)
                    .foregroundStyle(AdminCommandInk.tertiary)

                TextField(
                    "RRGGBB",
                    text: hexDigitsBinding,
                    prompt: Text("RRGGBB")
                        .font(AdminType.footnote)
                        .foregroundColor(AdminCommandInk.tertiary)
                )
                .font(AdminType.footnoteBold)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(width: 76)
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PPAccessoryVariantColor.isValidHex(hex) ? AdminSurface.hairline : AdminSurface.crimson, lineWidth: 1)
            )
        }
    }

    private var bilingualNameFields: some View {
        VStack(spacing: 12) {
            arabicNameField
            englishNameField
        }
    }

    private var arabicNameField: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(Language.get("Variant_NameAr", alter: "الاسم بالعربية"))
                    .font(AdminType.footnoteBold)
                    .foregroundStyle(AdminCommandInk.secondary)
                Spacer()
                Text("\(nameAr.count)/300")
                    .font(AdminType.caption1)
                    .foregroundStyle(nameAr.count > 300 ? AdminSurface.crimson : AdminCommandInk.tertiary)
            }

            HStack {
                TextField(
                    Language.get("Variant_NameAr", alter: "الاسم بالعربية"),
                    text: $nameAr,
                    prompt: Text(Language.get("Variant_NameAr", alter: "الاسم بالعربية"))
                        .font(AdminType.callout)
                        .foregroundColor(AdminCommandInk.tertiary)
                )
                .font(AdminType.calloutBold)
                .multilineTextAlignment(Language.isRTL() ? .leading : .trailing)
                .onChange(of: nameAr) { _ in isCustom = true }

                if !nameAr.isEmpty {
                    Button {
                        nameAr = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(AdminCommandInk.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var englishNameField: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(Language.get("Variant_NameEn", alter: "الاسم بالإنجليزية"))
                    .font(AdminType.footnoteBold)
                    .foregroundStyle(AdminCommandInk.secondary)
                Spacer()
                Text("\(nameEn.count)/300")
                    .font(AdminType.caption1)
                    .foregroundStyle(nameEn.count > 300 ? AdminSurface.crimson : AdminCommandInk.tertiary)
            }

            HStack {
                TextField(
                    Language.get("Variant_NameEn", alter: "الاسم بالإنجليزية"),
                    text: $nameEn,
                    prompt: Text(Language.get("Variant_NameEn", alter: "الاسم بالإنجليزية"))
                        .font(AdminType.callout)
                        .foregroundColor(AdminCommandInk.tertiary)
                )
                .font(AdminType.calloutBold)
                .multilineTextAlignment(Language.isRTL() ? .trailing : .leading)
                .environment(\.layoutDirection, .leftToRight)
                .onChange(of: nameEn) { _ in isCustom = true }

                if !nameEn.isEmpty {
                    Button {
                        nameEn = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(AdminCommandInk.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    // MARK: - Conflict Warning Banner

    private func conflictWarningBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundStyle(AdminSurface.amber)
            Text(message)
                .font(AdminType.footnoteBold)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(14)
        .background(AdminSurface.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AdminSurface.amber.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    /// The colour that would be produced by the current fields. A custom colour
    /// derives a stable identifier so the operator never has to invent one.
    private var previewColor: PPAccessoryVariantColor {
        let resolvedIdentifier: String
        if isCustom || identifier.isEmpty {
            resolvedIdentifier = PPAccessoryVariantColor.derivedIdentifier(fromName: nameEn, hex: hex)
        } else {
            resolvedIdentifier = identifier
        }
        return PPAccessoryVariantColor(
            identifier: resolvedIdentifier,
            nameAr: nameAr,
            nameEn: nameEn,
            hex: hex
        )
    }

    private var problem: String? {
        let candidate = previewColor
        if let message = candidate.validationMessage { return message }
        if usedIdentifiers.contains(candidate.identifier),
           candidate.identifier != excludingIdentifier {
            return Language.get("Variant_Error_ColorTaken", alter: "هذا اللون مستخدم بالفعل في هذا المنتج.")
        }
        return nil
    }
}

// MARK: - Atelier Color Extensions

fileprivate extension UIColor {
    var purePetsHex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            let rgb = (Int(round(r * 255)) << 16) | (Int(round(g * 255)) << 8) | Int(round(b * 255))
            return String(format: "#%06X", rgb)
        }
        var white: CGFloat = 0
        if getWhite(&white, alpha: &a) {
            let val = Int(round(white * 255))
            let rgb = (val << 16) | (val << 8) | val
            return String(format: "#%06X", rgb)
        }
        return "#CCCCCC"
    }

    var isDarkTone: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            let luminance = 0.299 * r + 0.587 * g + 0.114 * b
            return luminance < 0.55
        }
        var white: CGFloat = 0
        if getWhite(&white, alpha: &a) {
            return white < 0.55
        }
        return false
    }
}


// MARK: - Image picker
//
// PPVariantImagePickerSheet is provided by PPAdminDesignCompat.swift for module-wide accessibility.
