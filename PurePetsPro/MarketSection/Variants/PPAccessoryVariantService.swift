//
//  PPAccessoryVariantService.swift
//  PurePetsPro
//
//  Command facade for accessory variant families in Pure Pets Pro.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

@objc public final class PPAccessoryVariantSaveResult: NSObject, @unchecked Sendable {
    @objc public let familyId: String
    @objc public let revision: Int
    @objc public let idempotent: Bool
    @objc public let resultKind: String
    @objc public let defaultVariantProductId: String
    @objc public let variantProductIds: [String]

    init(
        familyId: String,
        revision: Int,
        idempotent: Bool,
        resultKind: String,
        defaultVariantProductId: String,
        variantProductIds: [String]
    ) {
        self.familyId = familyId
        self.revision = revision
        self.idempotent = idempotent
        self.resultKind = resultKind
        self.defaultVariantProductId = defaultVariantProductId
        self.variantProductIds = variantProductIds
        super.init()
    }
}

@objc public final class PPAccessoryVariantService: NSObject, @unchecked Sendable {
    @objc public static let shared = PPAccessoryVariantService()

    private func activeFunctions() throws -> Functions {
        guard let functions = PPProSessionCoordinator.shared().activeFunctions() else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
        return functions
    }

    private func activeDB() throws -> Firestore {
        guard let db = PPProSessionCoordinator.shared().activeFirestore() else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
        return db
    }

    private override init() { super.init() }

    // MARK: - Authorization surface

    @objc public var canManageVariants: Bool {
        let activeUID = PPProSessionCoordinator.shared().activeUID ?? ""
        if activeUID.isEmpty || activeUID == "PUIDPOFFICILAL20262214" {
            return false
        }
        guard let user = UserManager.shared().currentUser else { return false }
        if user.isBlocked { return false }
        let partnerStatus = user.partnerApplicationStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if partnerStatus == "blocked" || partnerStatus == "deleted" || partnerStatus == "suspended" || partnerStatus == "disabled" || partnerStatus == "rejected" {
            return false
        }
        return user.canAccessProviderMarketplaceFeature || user.canPharmacyFeature
    }

    private func requireActiveUID() throws -> String {
        guard let uid = PPProSessionCoordinator.shared().activeUID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !uid.isEmpty,
              !PPProSessionCoordinator.shared().isTransitionInProgress,
              !PPProSessionCoordinator.shared().isSuspendedOrLocked else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
        return uid
    }

    private func validateOwnerMatches(_ rawOwnerID: Any?, activeUID: String) -> Bool {
        let owner = (rawOwnerID as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !owner.isEmpty && owner == activeUID
    }

    // MARK: - Read

    public func loadFamily(familyId: String, minimumRevision: Int = 0) async throws -> PPAccessoryVariantFamily {
        let trimmed = familyId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PPAccessoryVariantServiceError.invalidFamilyIdentifier }
        let activeUID = try requireActiveUID()

        let db = try activeDB()
        let snapshot = try await db.collection("ProductFamilies").document(trimmed).getDocument(source: .server)
        guard snapshot.exists, let data = snapshot.data() else {
            throw PPAccessoryVariantServiceError.familyNotFound
        }
        guard validateOwnerMatches(data["ownerID"], activeUID: activeUID) else {
            throw PPAccessoryVariantServiceError.familyNotFound
        }

        let productIds = (data["variantProductIds"] as? [Any])?
            .compactMap { $0 as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []

        let products = try await loadProducts(ids: productIds)
        let missing = productIds.filter {
            guard let item = products[$0] else { return true }
            return item.isDeleted || item.ownerID != activeUID
        }
        guard missing.isEmpty else {
            throw Self.unavailableProducts(missing)
        }
        guard ((data["revision"] as? NSNumber)?.intValue ?? 0) >= minimumRevision else {
            throw PPAccessoryVariantServiceError.invalidResponse
        }

        guard let family = PPAccessoryVariantFamily.family(
            fromDocument: data,
            documentID: trimmed,
            products: products
        ) else {
            throw PPAccessoryVariantServiceError.familyNotFound
        }
        return family
    }

    public func resolveFamily(for accessory: PetAccessory) async throws -> PPAccessoryVariantFamily {
        let familyId = (accessory.productFamilyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !familyId.isEmpty else {
            return PPAccessoryVariantFamily.legacySingleVariant(from: accessory)
        }
        do {
            return try await loadFamily(familyId: familyId)
        } catch PPAccessoryVariantServiceError.familyNotFound,
                PPAccessoryVariantServiceError.invalidFamilyIdentifier {
            print("[PPAccessoryVariantService] Family \(familyId) missing for accessory \(accessory.accessoryID). Self-healing to legacy single-variant.")
            accessory.productFamilyId = nil
            return PPAccessoryVariantFamily.legacySingleVariant(from: accessory)
        }
    }

    public func resolveFamily(for item: PPProviderMarketItem) async throws -> PPAccessoryVariantFamily {
        return try await resolveFamily(for: item.asPetAccessory())
    }

    private func loadProducts(ids: [String]) async throws -> [String: PetAccessory] {
        guard !ids.isEmpty else { return [:] }
        let activeUID = try requireActiveUID()
        let generation = PPProSessionCoordinator.shared().sessionGeneration
        guard let branchID = PPProviderMarketplaceManager.shared().activeInventoryBranchID, !branchID.isEmpty else {
            throw Self.unavailableProducts(ids)
        }
        let callable = try activeFunctions().httpsCallable("providerListInventoryV1")
        var result: [String: PetAccessory] = [:]
        for start in stride(from: 0, to: ids.count, by: 30) {
            let chunk = Array(ids[start..<min(start + 30, ids.count)])
            let request = PPVariantSendableDictionary(dict: ["branchId": branchID, "itemIDs": chunk])
            let response = try await callable.call(request.dict)
            guard try requireActiveUID() == activeUID, generation == PPProSessionCoordinator.shared().sessionGeneration,
                  PPProviderMarketplaceManager.shared().activeInventoryBranchID == branchID,
                  let payload = response.data as? [String: Any], payload["ok"] as? Bool == true,
                  payload["schemaVersion"] as? Int == 1, payload["branchStockVersion"] as? Int == 1,
                  payload["branchId"] as? String == branchID, let records = payload["items"] as? [[String: Any]] else {
                throw PPAccessoryVariantServiceError.invalidResponse
            }
            for var data in records {
                guard let id = data["itemID"] as? String, chunk.contains(id),
                      data["ownerID"] as? String == activeUID, data["branchId"] as? String == branchID,
                      data["branchStockConfirmed"] as? Bool == true, let units = data["quantity"] as? Int, units >= 0 else {
                    throw PPAccessoryVariantServiceError.invalidResponse
                }
                for key in ["createdAt", "updatedAt", "expiryDate"] {
                    if let millis = data[key + "Millis"] as? NSNumber {
                        data[key] = Date(timeIntervalSince1970: millis.doubleValue / 1000)
                    }
                }
                let product = PetAccessory(dictionary: data, documentID: id)
                product.branchID = branchID
                result[id] = product
            }
        }
        return result
    }

    public func loadProduct(productId: String) async throws -> PetAccessory {
        let trimmed = productId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PPAccessoryVariantServiceError.invalidFamilyIdentifier }
        guard let product = try await loadProducts(ids: [trimmed])[trimmed], !product.isDeleted else {
            throw Self.unavailableProducts([trimmed])
        }
        return product
    }

    private static func unavailableProducts(_ ids: [String]) -> PPAccessoryVariantServiceError {
        .server(PPAccessoryVariantError(
            domainCode: PPAccessoryVariantError.Code.productNotFound,
            message: Language.get("Variant_Error_ProductMissingServer", alter: "أحد الألوان لم يعد موجودًا. أعد تحميل البيانات."),
            recovery: .reloadAndCompare,
            affectedProductIds: ids
        ))
    }

    func validateStudioFamily(_ family: PPAccessoryVariantFamily) async throws {
        guard !family.familyId.isEmpty, !family.isLegacySingleVariant else { return }
        let current = try await loadFamily(familyId: family.familyId)
        guard current.revision == family.revision else {
            throw Self.staleRevision(expected: family.revision, current: current.revision)
        }
        for variant in family.variants {
            guard let member = current.variant(forProductId: variant.productId) else {
                throw Self.unavailableProducts([variant.productId])
            }
            guard member.revision == variant.revision else {
                throw Self.staleRevision(expected: variant.revision, current: member.revision)
            }
        }
    }

    static func staleRevision(expected: Int, current: Int) -> PPAccessoryVariantServiceError {
        .server(PPAccessoryVariantError(
            domainCode: PPAccessoryVariantError.Code.staleVariantRevision,
            message: Language.get("Variant_Error_StaleRevisionServer", alter: "عدّل موظف آخر هذا المنتج أثناء تعديلك. أعد التحميل وقارن قبل الحفظ."),
            recovery: .reloadAndCompare,
            expectedRevision: NSNumber(value: expected),
            currentRevision: NSNumber(value: current)
        ))
    }

    public func createStandaloneVariantProduct(
        template: PetAccessory,
        sku: String,
        barcode: String,
        retailPrice: Double,
        wholesalePrice: Double?,
        costPrice: Double? = nil,
        quantity: Int = 0,
        commandId: String
    ) async throws -> PetAccessory {
        guard retailPrice.isFinite, retailPrice > 0, retailPrice <= 999_999_999.99,
              wholesalePrice == nil || (wholesalePrice!.isFinite && wholesalePrice! > 0 && wholesalePrice! <= 999_999_999.99),
              costPrice == nil || (costPrice!.isFinite && costPrice! >= 0 && costPrice! <= 999_999_999.99), quantity >= 0 else {
            throw PPAccessoryVariantServiceError.validationFailed([Language.get("Variant_Add_InvalidPrice", alter: "أدخل سعر بيع صالحاً للون الجديد.")])
        }

        let created = PetAccessory.deepCopy(from: template)
        created.accessoryID = ""
        created.productFamilyId = nil
        created.variantSchemaVersion = 0
        created.isVariant = true
        created.isDefaultVariant = false
        created.variantSortOrder = 0
        created.variantColorDictionary = nil
        created.revision = 0
        created.createdAt = Date()
        created.quantity = max(0, quantity)
        created.noStock = (quantity <= 0)
        created.showInAppMarket = false
        created.sku = sku.trimmingCharacters(in: .whitespacesAndNewlines)
        created.barcode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        created.price = NSNumber(value: retailPrice)
        created.wholesalePrice = wholesalePrice.map { NSNumber(value: $0) }
        created.costPrice = costPrice.map { NSNumber(value: $0) }
        created.discountPercent = nil
        created.discountAmount = nil
        created.hasOffer = false
        created.imageURLsArray = []
        created.imageMeta = []
        created.normalizeInventoryState()

        guard let branchID = template.branchID, !branchID.isEmpty,
              branchID == PPProviderMarketplaceManager.shared().activeInventoryBranchID,
              template.ownerID == (try requireActiveUID()) else { throw PPAccessoryVariantServiceError.notAuthenticated }
        var payload = created.toFirestoreDictionary()
        payload["branchId"] = branchID
        payload["commandId"] = commandId

        let confirmedId: String = try await withCheckedThrowingContinuation { continuation in
            PPProviderMarketplaceManager.shared().createMarketItem(payload) { success, itemID, message, error in
                if success, let itemID = itemID, !itemID.isEmpty {
                    continuation.resume(returning: itemID)
                } else if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    let msg = message ?? "Failed to create variant product"
                    continuation.resume(throwing: NSError(domain: "PPVariantService", code: -1, userInfo: [NSLocalizedDescriptionKey: msg]))
                }
            }
        }

        created.accessoryID = confirmedId
        return try await loadProduct(productId: confirmedId)
    }

    // MARK: - Write

    public func saveFamily(
        _ family: PPAccessoryVariantFamily,
        commandId: String
    ) async throws -> PPAccessoryVariantSaveResult {
        family.autoBindMissingOptionSelections()
        let messages = family.validationMessages()
        if !messages.isEmpty {
            throw PPAccessoryVariantServiceError.validationFailed(messages)
        }

        return try await invokeFamilyCommand(family.commandEnvelope(commandId: commandId))
    }

    @objc public func dissolveFamily(
        familyId: String,
        retainedProductId: String,
        deleteOtherVariants: Bool = true
    ) async throws {
        let trimmedFamilyId = familyId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFamilyId.isEmpty else {
            throw PPAccessoryVariantServiceError.invalidFamilyIdentifier
        }
        let commandId = "dissolve-\(trimmedFamilyId)-\(UUID().uuidString)"
        let envelope: [String: Any] = [
            "contractVersion": PPAccessoryVariantContract.contractVersionGeneric,
            "action": "dissolve",
            "familyId": trimmedFamilyId,
            "retainedProductId": retainedProductId.trimmingCharacters(in: .whitespacesAndNewlines),
            "deleteOtherVariants": deleteOtherVariants,
            "commandId": commandId
        ]
        _ = try await invokeFamilyCommand(envelope)
    }

    private func invokeFamilyCommand(_ envelope: [String: Any]) async throws -> PPAccessoryVariantSaveResult {
        guard let currentUser = PPProSessionCoordinator.shared().currentUser() else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
        _ = try? await currentUser.getIDToken(forcingRefresh: false)

        let functions = try activeFunctions()
        let boxed = PPVariantSendableDictionary(dict: envelope)
        let callable = functions.httpsCallable(PPAccessoryVariantContract.callableName)
        callable.timeoutInterval = PPAccessoryVariantService.callableTimeout

        do {
            return try parseResult(from: try await callable.call(boxed.dict))
        } catch let error as PPAccessoryVariantServiceError {
            throw error
        } catch {
            let nsError = error as NSError
            let isUnauthenticated = nsError.code == FunctionsErrorCode.unauthenticated.rawValue
            if isUnauthenticated, let currentUser = PPProSessionCoordinator.shared().currentUser() {
                _ = try? await currentUser.getIDToken(forcingRefresh: true)
                do {
                    return try parseResult(from: try await callable.call(boxed.dict))
                } catch let retryError as PPAccessoryVariantServiceError {
                    throw retryError
                } catch {
                    throw PPAccessoryVariantServiceError.server(
                        PPAccessoryVariantError.error(from: error as NSError)
                    )
                }
            }
            throw PPAccessoryVariantServiceError.server(PPAccessoryVariantError.error(from: nsError))
        }
    }

    private func parseResult(from response: HTTPSCallableResult) throws -> PPAccessoryVariantSaveResult {
        guard let payload = response.data as? [String: Any],
              payload["ok"] as? Bool == true,
              let familyId = payload["familyId"] as? String, !familyId.isEmpty else {
            throw PPAccessoryVariantServiceError.invalidResponse
        }
        return PPAccessoryVariantSaveResult(
            familyId: familyId,
            revision: (payload["revision"] as? NSNumber)?.intValue ?? 0,
            idempotent: payload["idempotent"] as? Bool ?? false,
            resultKind: (payload["resultKind"] as? String) ?? "confirmed",
            defaultVariantProductId: (payload["defaultVariantProductId"] as? String) ?? "",
            variantProductIds: (payload["variantProductIds"] as? [String]) ?? []
        )
    }

    private static let callableTimeout: TimeInterval = 30
}

private struct PPVariantSendableDictionary: @unchecked Sendable {
    let dict: [String: Any]
}

// MARK: - Branch lots

struct PPInventoryLot: Identifiable, Sendable {
    let number: String
    let expiry: Date?
    let quantity: Int
    var status: String = "active"
    var officialID: String? = nil
    var id: String { officialID ?? number }
    var expiryMillis: Int64 { expiry.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0 }
    var isExpired: Bool { status == "expired" || (expiry.map { $0 <= Date() } ?? false) }
}

struct PPInventoryLotSnapshot: Sendable {
    let quantity: Int
    let unassigned: Int
    let revision: Int
    let lots: [PPInventoryLot]
    let editable: Bool
    let legacyBatch: String
    let legacyExpiry: Date?
    var official: Bool = false
    var hasLotData: Bool = true
}

struct PPInventoryLotScope: Sendable {
    let productID: String
    let branchID: String
    let ownerID: String
    let generation: UInt
}

struct PPInventoryLotCommand: Sendable {
    let action: String
    let number: String
    let expiryMillis: Int64
    let quantity: Int
    let revision: Int
    let commandID: String
}

extension PPAccessoryVariantService {
    private static let largestLotInteger = 9_007_199_254_740_991

    private static func lotCount(_ raw: Any?) throws -> Int {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              let number = Int(exactly: value.doubleValue), (0...largestLotInteger).contains(number)
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        return number
    }

    private static func validLotNumber(_ value: String) -> Bool {
        !value.isEmpty && value.utf16.count <= 100 &&
        value == value.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }

    private func checkLotScope(_ scope: PPInventoryLotScope, official: Bool) throws {
        let session = PPProSessionCoordinator.shared()
        let market = PPProviderMarketplaceManager.shared()
        guard !scope.productID.isEmpty, !scope.productID.contains("/"),
              !scope.branchID.isEmpty, !scope.branchID.contains("/"),
              try requireActiveUID() == scope.ownerID, session.currentUser()?.uid == scope.ownerID,
              session.sessionGeneration == scope.generation,
              market.activeInventoryBranchID == scope.branchID,
              market.isOfficialSuperAdminSession() == official,
              !official || market.activeOfficialBranchID == scope.branchID else {
            throw PPAccessoryVariantServiceError.notAuthenticated
        }
    }

    // Do not use a general catalog fallback or replay uncertain writes automatically.
    private func lotCall(_ name: String, scope: PPInventoryLotScope, official: Bool,
                         fields: [String: Any]) async throws -> [String: Any] {
        try Task.checkCancellation()
        try checkLotScope(scope, official: official)
        let fn = try activeFunctions().httpsCallable(name)
        fn.timeoutInterval = Self.callableTimeout
        let request = PPVariantSendableDictionary(dict: fields)
        let result: HTTPSCallableResult
        do {
            result = try await fn.call(request.dict)
        } catch {
            try checkLotScope(scope, official: official)
            throw error
        }
        try checkLotScope(scope, official: official)
        guard let data = result.data as? [String: Any], data["ok"] as? Bool == true
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        return data
    }

    func inventoryLots(_ scope: PPInventoryLotScope) async throws -> PPInventoryLotSnapshot {
        let official = PPProviderMarketplaceManager.shared().isOfficialSuperAdminSession()
        let data = try await lotCall("providerListInventoryV1", scope: scope, official: official,
                                     fields: ["branchId": scope.branchID, "itemIDs": [scope.productID]])
        try checkLotScope(scope, official: official)
        // The official envelope carries its scope on the record only.
        guard data["schemaVersion"] as? Int == 1,
              official || (data["branchStockVersion"] as? Int == 1 && data["branchId"] as? String == scope.branchID),
              let rows = data["items"] as? [[String: Any]], rows.count == 1, let item = rows.first,
              item["ownerID"] as? String == scope.ownerID, item["itemID"] as? String == scope.productID,
              item["branchId"] as? String == scope.branchID, item["branchStockConfirmed"] as? Bool == true,
              let kind = item["accessKindType"] as? Int, [1, 2, 4].contains(kind)
        else { throw PPAccessoryVariantServiceError.invalidResponse }

        let quantity = try Self.lotCount(item["quantity"])
        let revision = try Self.lotCount(item["revision"] ?? 0)
        let batch = item["batchNumber"] as? String ?? ""
        let legacy = (item["expiryDateMillis"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        if official {
            let inventory = try await lotCall("listBranchInventoryLots", scope: scope, official: true, fields: [
                "branchId": scope.branchID, "productId": scope.productID,
                "includeExpired": true, "includeDepleted": true
            ])
            try checkLotScope(scope, official: true)
            let lots = try Self.officialLots(inventory, scope: scope)
            return PPInventoryLotSnapshot(quantity: quantity, unassigned: 0, revision: revision, lots: lots,
                                          editable: false, legacyBatch: batch, legacyExpiry: legacy, official: true)
        }

        guard item["lotVersion"] != nil else {
            // A catalog batch label says nothing about the branch's allocated balance.
            return PPInventoryLotSnapshot(quantity: quantity, unassigned: 0, revision: revision, lots: [],
                                          editable: false, legacyBatch: batch, legacyExpiry: legacy, hasLotData: false)
        }
        guard try Self.lotCount(item["lotVersion"]) == 1,
              let entries = item["branchLots"] as? [[String: Any]], entries.count <= 500
        else { throw PPAccessoryVariantServiceError.invalidResponse }

        var seen = Set<String>()
        var remaining = quantity
        let lots = try entries.map { entry -> PPInventoryLot in
            let count = try Self.lotCount(entry["quantity"])
            let millis = try Self.lotCount(entry["expiryMillis"])
            guard entry["branchId"] as? String == scope.branchID,
                  let number = entry["lotNumber"] as? String, Self.validLotNumber(number),
                  seen.insert(number).inserted, count <= remaining, (1...253_402_300_799_999).contains(millis)
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            remaining -= count
            return PPInventoryLot(number: number, expiry: Date(timeIntervalSince1970: Double(millis) / 1000),
                                  quantity: count, status: count == 0 ? "depleted" : "active")
        }
        guard try Self.lotCount(item["unassignedQuantity"]) == remaining
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        let policy = (item["inventoryTrackingPolicy"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let editable = canManageVariants && item["revision"] != nil && item["isArchived"] as? Bool != true &&
            item["inventoryMode"] as? String != "INDIVIDUAL_TRACKED" && policy != "unit" && policy != "lot"
        return PPInventoryLotSnapshot(quantity: quantity, unassigned: remaining, revision: revision, lots: lots,
                                      editable: editable, legacyBatch: batch, legacyExpiry: legacy)
    }

    private static func officialLots(_ data: [String: Any], scope: PPInventoryLotScope) throws -> [PPInventoryLot] {
        guard let entries = data["lots"] as? [[String: Any]]
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var seen = Set<String>()
        return try entries.map { row in
            guard row["branchId"] as? String == scope.branchID, row["productId"] as? String == scope.productID,
                  let id = row["id"] as? String, !id.isEmpty, seen.insert(id).inserted,
                  let number = row["lotNumber"] as? String, let status = row["status"] as? String,
                  let expired = row["isExpired"] as? Bool
            else { throw PPAccessoryVariantServiceError.invalidResponse }
            var expiry: Date?
            if let value = row["expiryDate"], !(value is NSNull) {
                guard let text = value as? String, let date = iso.date(from: text) ?? plain.date(from: text)
                else { throw PPAccessoryVariantServiceError.invalidResponse }
                expiry = date
            }
            return PPInventoryLot(number: number.isEmpty ? id : number, expiry: expiry,
                                  quantity: try lotCount(row["availableQuantity"]),
                                  status: expired ? "expired" : status, officialID: id)
        }
    }

    func changeLot(_ command: PPInventoryLotCommand, scope: PPInventoryLotScope) async throws {
        try checkLotScope(scope, official: false)
        guard canManageVariants else { throw PPAccessoryVariantServiceError.notAuthenticated }
        guard ["receive", "assign", "remove"].contains(command.action), Self.validLotNumber(command.number),
              (1...253_402_300_799_999).contains(command.expiryMillis),
              (1...Self.largestLotInteger).contains(command.quantity),
              (0..<Self.largestLotInteger).contains(command.revision),
              !command.commandID.isEmpty, command.commandID.utf16.count <= 128, !command.commandID.contains("/"),
              command.commandID.trimmingCharacters(in: .whitespacesAndNewlines) == command.commandID
        else { throw PPAccessoryVariantServiceError.invalidResponse }

        // Preserve the original revision and command ID on retry. The server checks its durable
        // receipt before the current revision, so a second read must not suppress a true replay.
        let data = try await lotCall("providerUpdateMarketStock", scope: scope, official: false, fields: [
            "itemID": scope.productID, "branchId": scope.branchID, "lotAction": command.action,
            "lotNumber": command.number, "expiryMillis": command.expiryMillis, "lotQuantity": command.quantity,
            "expectedRevision": command.revision, "commandId": command.commandID
        ])
        try checkLotScope(scope, official: false)
        guard data["status"] as? String == "lot_updated", data["itemID"] as? String == scope.productID,
              data["branchId"] as? String == scope.branchID,
              try Self.lotCount(data["revision"]) == command.revision + 1
        else { throw PPAccessoryVariantServiceError.invalidResponse }
        let quantity = try Self.lotCount(data["quantity"])
        if let previous = data["previousQuantity"] {
            let delta = command.action == "assign" ? 0 : (command.action == "remove" ? -command.quantity : command.quantity)
            guard try Self.lotCount(previous) + delta == quantity
            else { throw PPAccessoryVariantServiceError.invalidResponse }
        }
    }
}

// MARK: - Errors

public enum PPAccessoryVariantServiceError: LocalizedError {
    case invalidFamilyIdentifier
    case familyNotFound
    case invalidResponse
    case notAuthenticated
    case validationFailed([String])
    case server(PPAccessoryVariantError)

    public var errorDescription: String? {
        switch self {
        case .invalidFamilyIdentifier:
            return Language.get("Variant_Error_InvalidFamilyId", alter: "معرف مجموعة الخيارات غير صالح.")
        case .familyNotFound:
            return Language.get("Variant_Error_FamilyMissingServer", alter: "مجموعة الخيارات غير موجودة. أعد تحميل البيانات.")
        case .invalidResponse:
            return Language.get("Variant_Error_InvalidResponse", alter: "تعذر تأكيد استجابة الخادم. أعد التحميل للتحقق.")
        case .notAuthenticated:
            return Language.get("Variant_Error_Unauthenticated", alter: "انتهت الجلسة. أعد تسجيل الدخول.")
        case .validationFailed(let messages):
            return messages.first
        case .server(let error):
            return error.message
        }
    }

    public var recovery: PPAccessoryVariantRecovery {
        switch self {
        case .validationFailed:
            return .correctInput
        case .invalidFamilyIdentifier, .notAuthenticated:
            return .fatal
        case .familyNotFound, .invalidResponse:
            return .reloadAndCompare
        case .server(let error):
            return error.recovery
        }
    }

    public var validationMessages: [String] {
        if case .validationFailed(let messages) = self { return messages }
        return []
    }
}
