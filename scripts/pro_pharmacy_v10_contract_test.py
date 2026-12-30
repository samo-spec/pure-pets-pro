import unittest
from pathlib import Path
r=Path(__file__).resolve().parents[1]/"PurePetsPro"
s=(r/"PharmacySection/PPPharmacyMedicineStudioView.swift").read_text()
m=(r/"VeterinarianSection/PPVetManager.m").read_text()
v=(r/"PharmacySection/PPPharmacyMedicinesViewController.m").read_text()
class Pharmacy(unittest.TestCase):
 def test_taxonomy(self):
  self.assertIn("MainKindsArrayManager.shared.MainKindsArray",m)
  self.assertIn("kind.SubKindsArray",m)
  self.assertNotIn("PPMedicineSpeciesCatalog.items",s)
  self.assertIn("taxonomySnapshot()",s)
 def test_taxonomy_retry_uses_the_public_loader(self):
  self.assertIn('Button(action: fetchTaxonomy)',s)
  self.assertIn('PPVetMedicineModel.refreshTaxonomy',s)
  self.assertIn('AppManager.shared fetchMainKindsWithCompletion:',m)
  self.assertIn('!kind.isVisibleInUserApp',m)
 def test_no_unsupported_approval(self):
  self.assertNotIn("Verified Veterinary Drug",s)
  self.assertNotIn("initialAnimals.insert",s)
  self.assertNotIn("All Animals",v)
 def test_owner_query(self):
  part=m.split("- (void)fetchMedicinesForUserID:",1)[1].split("- (void)addMedicine:",1)[0]
  self.assertIn('fetchRawInventoryForOwnerID:uid',part)
  self.assertIn('kindFilter:@"pharmacy"',part)
  self.assertIn('isEqualToString:uid',part)
  self.assertNotIn('|| [userId isEqualToString:safeUserID]',part)
 def test_date_and_matrix(self):
  self.assertIn("model.expiryDate = hasExpiryDate ? expiryDate : nil",s)
  self.assertNotIn("NEXTGEN V9",s)
  self.assertNotIn('ForEach(["25mg", "50mg", "100mg"]',s)


class PharmacyOptions(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        variants = r / "MarketSection/Variants"
        cls.section = (variants / "PPAccessoryVariantSection.swift").read_text()
        cls.editor = (variants / "PPAccessoryOptionEditorView.swift").read_text()
        cls.matrix = (variants / "PPAccessoryVariantMatrixView.swift").read_text()
        cls.host = cls.section.split("class PPAccessoryVariantStudioHostController:", 1)[1].split("enum VariantStudioMode", 1)[0]

    def test_read_only_session_cannot_begin_conversion(self):
        gate = self.section.split("public var canManageVariants: Bool {", 1)[1].split("}", 1)[0]
        self.assertEqual(gate.strip(), "currentInventoryScope")
        scope = self.section.split("private var currentInventoryScope:", 1)[1].split("public func updateVariant", 1)[0]
        for check in ("!session.isTransitionInProgress", "!session.isSuspendedOrLocked",
                      "session.sessionGeneration == inventoryGeneration", "PPAccessoryVariantService.shared.canManageVariants"):
            self.assertIn(check, scope)
        self.assertIn("rootAccessory?.ownerID == owner && rootAccessory?.branchID == branch", self.section)
        legacy = self.section.split("else if model.isLegacyUngrouped {", 1)[1].split("else if let draft", 1)[0]
        self.assertIn("if model.canManageVariants", legacy)
        self.assertIn('Language.get("Options_ReadOnlyBody"', self.section)
        menu = self.matrix.split("private func pharmacyList", 1)[1].split("LazyVStack", 1)[0]
        self.assertLess(menu.index("if model.canManageVariants"), menu.index('Button(Language.get("Rx_ManageOptions"'))

    def test_empty_preset_collects_a_value_before_mutating(self):
        invitation = self.section.split("private var conversionInvitation:", 1)[1].split("private func studioHeaderDeck", 1)[0]
        empty = invitation.split("if preset.values.isEmpty", 1)[1].split("} else", 1)[0]
        self.assertIn("firstValuePreset = preset", empty)
        self.assertNotIn("convertWithPresetOption", empty)
        sheet = self.section.split(".sheet(item: $firstValuePreset)", 1)[1].split(".confirmationDialog", 1)[0]
        self.assertIn("PPAccessoryCustomValueSheet(option: preset)", sheet)
        self.assertIn("values: [value]", sheet)
        convert = self.section.split("func convertWithPresetOption", 1)[1].split("public func setDefault", 1)[0]
        for requirement in ("canManageVariants", "!isEditingLocked", "draft.isLegacySingleVariant",
                            "!option.values.isEmpty", "option.values.first?.id", "revalidate()"):
            self.assertIn(requirement, convert)
        self.assertLess(convert.index("!option.values.isEmpty"), convert.index("draft.isLegacySingleVariant = false"))
        self.assertNotIn("!pharmacyPresentation ||", convert)
        self.assertIn("draft.schemaVersion = PPAccessoryVariantContract.variantSchemaVersionGeneric", convert)

    def test_existing_empty_option_remains_repairable(self):
        self.assertIn("pharmacy && option.values.isEmpty", self.editor)
        self.assertIn('Language.get("Options_Studio_AddValueTo"', self.editor)
        self.assertIn("activeSheet = .addCustomValue(option: option)", self.editor)
        self.assertIn("model.addOptionValue(newValue, toOptionWithId: option.id)", self.editor)
        self.assertIn("!model.validationMessages.isEmpty", self.section)

    def test_retry_uses_original_command_even_after_local_readback(self):
        submit = self.section.split("func submitOptions(", 1)[1].split("public func save()", 1)[0]
        for guard in ("!isWriting", "canManageVariants", "retry == hasPendingFamilySave",
                      "pendingCommandId != nil", "validationMessages.isEmpty", "await save()"):
            self.assertIn(guard, submit)
        self.assertIn("pendingSaveDraft ?? draft", self.section)
        self.assertIn("pendingCommandId ??", self.section)
        self.assertIn("model.hasPendingFamilySave && !model.isWriting", self.section)
        self.assertIn("await model.submitOptions(retry: true)", self.section)
        self.assertNotIn("await model.save()", self.section)

    def test_read_only_matrix_keeps_inventory_separate(self):
        bar = self.matrix.split("private func matrixActionsToolbar", 1)[1]
        edit = bar.split("if onConfigurePharmacyOptions == nil || model.canManageVariants {", 1)[1]
        before, after = edit.split("// Lots & Inventory Studio Button", 1)
        self.assertIn("activeSheet = .editVariant", before)
        self.assertIn("activeSheet = .manageLots", after)

    def test_initial_load_retry_only_fetches(self):
        banner = self.section.split("private func failureBanner", 1)[1].split("private func confirmationBanner", 1)[0]
        self.assertIn("model.draft == nil && failure.recovery == .retrySameCommand", banner)
        self.assertIn("!model.hasPendingFamilySave", banner)
        self.assertIn("await model.reload()", banner)
        self.assertNotIn("submitOptions", banner)
        self.assertNotIn("model.save()", banner)

    def test_navigation_and_discard_do_not_depend_on_validity(self):
        back = self.section.split("private var pharmacyOptions:", 1)[1].split("PPAccessoryOptionEditorView", 1)[0]
        self.assertIn("configuringPharmacyOptions = false", back)
        self.assertNotIn("isEditingLocked", back)
        dock = self.section.split("private var saveDock:", 1)[1].split("private var revertToNormalButton", 1)[0]
        self.assertIn("model.discardChanges()", dock)
        self.assertNotIn("validationMessages", dock.split("model.submitOptions", 1)[0])
        self.assertIn("!model.canManageVariants", dock)
        self.assertIn("!model.validationMessages.isEmpty", dock)

    def test_swipe_and_close_protect_edits_and_uncertain_saves(self):
        for token in ("presentationControllerShouldDismiss", "presentationControllerDidAttemptToDismiss",
                      "model.isDirty", "model.hasPendingStudioSave", "model.stagedImages",
                      "model.isWriting", "Options_UnconfirmedClose", "Rx_DiscardBody"):
            self.assertIn(token, self.host)
        self.assertNotIn("guard !model.isEditingLocked", self.host)
        self.assertNotIn("revertToNormalProduct()", self.host)

    def test_create_and_edit_share_deferred_media(self):
        editor = (r / "MarketSection/PPItemEditorHeroView.swift").read_text()
        product = (r / "MarketSection/PPProviderMarketItemsViewController.m").read_text()
        for entry in ("initForCreate", "initWithItem:item"):
            self.assertIn("PPProviderMarketItemEditorViewController alloc] " + entry, product)
        self.assertNotIn("catalogVideoSlot", editor)
        for child in ("CatalogPhotos", "CatalogVideoSection", "CatalogVideoPicker"):
            self.assertIn("struct " + child + ": View", editor)
            self.assertIn(child + "(", editor)
        for path in ("EditorSection { stageContent }", "EditorSection(content: content)",
                     ".task(id: selectedVideoItem)", ".sheet(item: $videoPreview)",
                     "if accessKindType != 3", "9 - totalImageCount"):
            self.assertIn(path, editor)

    def test_after_save_variants_require_confirmed_identity(self):
        editor = (r / "MarketSection/PPItemEditorHeroView.swift").read_text()
        inventory = (r / "MarketSection/PPProviderMarketInventoryReinventionView.swift").read_text()
        rx_host = (r / "PharmacySection/PPPharmacyMedicineEditorViewController.m").read_text()
        for form in (editor, s):
            self.assertIn("PPIdentityVariantSection(model: variantModel", form)
            self.assertIn("variantModel.blocksIdentityChanges", form)
            self.assertIn("variantModel.identityUpdates", form)
            self.assertIn("PPInventoryVariantEntry(", form)
            self.assertIn("afterSave: $variantsAfterSave", form)
        self.assertIn("inline: true", self.section)
        self.assertIn("await model.load(for: product())", self.section)
        self.assertIn("PPAccessoryOptionEditorView(model: model, showHeader: false)", self.section)
        self.assertIn("root.revision >= current.revision", editor)
        self.assertIn("pp_acceptVariant:", rx_host)
        saved = editor.split("private func finishSave(productID:", 1)[1].split("private func uploadImages", 1)[0]
        self.assertLess(saved.index("mediaScope.confirms"), saved.index("loadProduct(productId: productID)"))
        self.assertGreaterEqual(saved.count("try mediaScope.check()"), 2)
        for token in ("saved.accessoryID == productID", "saved.ownerID == inventoryOwner",
                      "saved.branchID == inventoryBranchID", "presentVariants(saved, true)"):
            self.assertIn(token, saved)
        self.assertNotIn("createMarketItem(", saved)
        self.assertIn("afterSave:NO", rx_host)
        self.assertLess(rx_host.index("if (error)"), rx_host.index("self.editorState.variantsAfterSave && draft.medicineID.length"))
        self.assertLess(rx_host.index("self.medicine = draft;"), rx_host.index("pp_openVariantStudioForMedicine:draft afterSave:YES"))
        self.assertIn("saved.branchID isEqualToString:med.inventoryBranch", rx_host)
        self.assertIn("result.branchID", v)
        self.assertIn("manageVariantsForMedicine:medicine", v)
        self.assertIn("viewModel.manageVariants?(current.id)", inventory)
        self.assertIn("choose(.row(.variants), from: menu)", inventory)
        self.assertIn("handle(rowAction, for: item, scope: menu.scope)", inventory)
        self.assertIn("closingStudio = isBeingDismissed", self.host)
        self.assertIn("onStudioClosed = nil", self.host)

    def test_lots_use_confirmed_item_and_original_branch(self):
        editor = (r / "PharmacySection/PPPharmacyMedicineEditorViewController.m").read_text()
        self.assertIn("editing && !hasUnsavedChanges && !variantsAfterSave && !lotsAfterSave", s)
        self.assertIn("state.lotsAfterSave = lotsAfterSave && !variantsAfterSave", s)
        self.assertIn("state.openLots?()", s)
        self.assertEqual(v.count("PPRxConnectEditorLots(editor,"), 2)
        self.assertIn("PPRxPresentLots(presenter, medicine, branch", v)
        self.assertIn("initWithProductID:item.medicineID branchID:item.inventoryBranch", v)
        self.assertLess(editor.index("if (error)"), editor.index("self.editorState.lotsAfterSave && draft.medicineID.length"))
        self.assertIn("draft.pharmacyScopeIsCurrent) present(target, draft)", editor)
        self.assertIn("if (!context.isCancelled) showLots()", editor)
        for language in ("ar", "en"):
            strings = (r / (language + ".lproj/Localizable.strings")).read_text()
            for key in ("Rx_LotsAfterSave", "Rx_StockToolHint", "Rx_LotsViewOnly", "Rx_OptionsNext"):
                self.assertEqual(strings.count('"' + key + '" = '), 1)

    def test_both_inventory_rows_reach_the_saved_sku_tools(self):
        product = (r / "MarketSection/PPProviderMarketInventoryReinventionView.swift").read_text()
        editor = (r / "MarketSection/PPItemEditorHeroView.swift").read_text()
        card = (r / "MarketSection/PPProviderInventoryCard.swift").read_text()
        for anchor in ("PPProviderInventoryCard(", "PPProviderInventoryFamily("):
            self.assertIn(anchor, product)
            self.assertIn(anchor, card)
        for anchor in ("viewModel.manageVariants?(current.id)", "openLots(item.id)",
                       "current.revision == item.revision", "current.stock == item.stock",
                       "quantityScope == viewModel.scope"):
            self.assertIn(anchor, product)
        for anchor in ("cell.contentConfiguration = nil", "PPPharmacyInventoryEntry configureCell:cell",
                       "[self.medicineGroups containsObject:group]", "[self canActOn:medicine stock:NO]",
                       "entry.revision != medicine.revision", "entry.quantity != medicine.stockQuantity"):
            self.assertIn(anchor, v)
        for action, handler in (("Quantity", "openBalanceForEntry:entry"),
                                ("Lots", "openLotsForMedicine:medicine"),
                                ("Variants", "manageVariantsForMedicine:medicine"),
                                ("Increase", "quickAdjustStockForMedicine:medicine delta:1"),
                                ("Decrease", "quickAdjustStockForMedicine:medicine delta:-1")):
            self.assertIn("case PPProInventoryAction" + action + ": [self " + handler + "];", v)
        self.assertIn("!item.isLivePet && !tracksLots && !tracksUnits", card)
        self.assertIn("if let entry = byID[product.accessoryID]", card)
        self.assertNotIn("item.costPrice", card)
        for surface in (card, product):
            self.assertIn("PPProviderInventoryQuantityPad(", surface)
        quantity = v.split("- (void)openBalanceForEntry:", 1)[1].split("- (void)openLotsForMedicine:", 1)[0]
        for guard in ("generation != self.inventoryRequestGeneration", "medicine.revision != entry.revision",
                      "medicine.stockQuantity != entry.quantity", "PPPharmacySetBalance(medicine, quantity, done)"):
            self.assertIn(guard, quantity)
        for anchor in ("isEditing && !variantsAfterSave && !lotsAfterSave",
                       "presentLots(saved, true)", "presentLots(product, false)",
                       "controller.onClose", "studio.onInventoryReloadRequired",
                       "branchID == PPProviderMarketplaceManager.shared().activeInventoryBranchID"):
            self.assertIn(anchor, editor)
        for key in ("ProInventory_LotsSavedFallback", "ProInventory_LotsAfterSaveHint"):
            for language in ("ar", "en"):
                strings = (r / (language + ".lproj/Localizable.strings")).read_text()
                self.assertEqual(strings.count('"' + key + '" = '), 1)

    def test_variant_create_uses_json_and_recovers_confirmed_identity(self):
        service = (r / "MarketSection/Variants/PPAccessoryVariantService.swift").read_text()
        create = service.split("func createStandaloneVariantProduct(", 1)[1].split("// MARK: - Write", 1)[0]
        self.assertLess(create.index("JSONSerialization.isValidJSONObject(payload)"), create.index("createMarketItem(payload)"))
        self.assertLess(create.index("onCreated?(confirmedId)"), create.index("loadProduct(productId: confirmedId)"))
        self.assertNotIn("var payload = created.toFirestoreDictionary()", create)
        for field in ("expiryDate", "batchNumber", "productFamilyId", "updatedAt", "createdAt"):
            self.assertNotIn('"' + field + '"', create)
        create_flow = self.section.split("func createAndAttachVariant(", 1)[1].split("func createAndAttachCombinationVariant(", 1)[0]
        for anchor in ("pendingVariantCreationIntent.matches(creationIntent)", "pendingCreatedVariantProductID",
                       "service.loadProduct(productId: confirmedID)", "member.selectedOptions == requestedOptions",
                       "pendingVariantAttachDraft", "try requireCurrentCreation"):
            self.assertIn(anchor, create_flow)
        self.assertEqual(create_flow.count(".createStandaloneVariantProduct("), 1)

    def test_saved_variant_edits_separate_catalog_from_branch_quantity(self):
        edit = self.section.split("func updateVariant(", 1)[1].split("private func clearPendingVariantCreation", 1)[0]
        for key in ("sku", "barcode", "price", "wholesalePrice", "expectedRevision", "imageMeta"):
            self.assertIn('updateFields["' + key + '"]', edit)
        self.assertNotIn('updateFields["quantity"]', edit)
        self.assertNotIn("if pharmacy", edit)
        self.assertIn("variantMedia(variant: existing", edit)
        self.assertIn("guard let onOpenVariantProduct else { return nil }", self.matrix)

    def test_lot_capability_and_replay_are_scoped(self):
        service = (r / "MarketSection/Variants/PPAccessoryVariantService.swift").read_text()
        lots = service.split("// MARK: - Branch lots", 1)[1]
        for anchor in ('item["lotManagementVersion"]', 'item["lotVersion"]',
                       'entry["branchId"] as? String == scope.branchID', "initial >= count",
                       'entry["canDelete"] as? Bool == true', 'entry["canEditExpiry"] as? Bool == true',
                       'Self.lotCount(item["unassignedQuantity"]) == remaining', 'editable: false',
                       'try checkLotScope(scope, official: false)', 'command.revision + 1',
                       'Self.lotCount(data["previousQuantity"]) + delta == quantity'):
            self.assertIn(anchor, lots)
        for field in ("previousExpiryMillis", "validFromMillis", "supplier", "notes"):
            self.assertIn('fields["' + field + '"]', lots)
        screen = self.matrix.split("private struct PPInventoryLotsScreen: View", 1)[1]
        for anchor in ("snapshot.editable && allowChanges", "if lot.canDelete", "existing?.canEditExpiry",
                       "count < existing.usedUnits", "snapshot.supportsLotManagement",
                       "PPInventoryLotSort.fefo", "PPInventoryLotFilter.nearExpiry", "3, 6, 12, 24",
                       "case .update: return count -", "guard let command = pending"):
            self.assertIn(anchor, screen)
        self.assertLess(screen.index("if pending == nil {"), screen.index("commandID: UUID().uuidString"))

    def test_recovery_copy_is_localized(self):
        for language in ("ar", "en"):
            strings = (r / (language + ".lproj/Localizable.strings")).read_text()
            for key in ("Options_ReadOnlyBody", "Options_UnconfirmedClose", "Options_SaveUnconfirmed", "Options_WaitForSave"):
                self.assertEqual(strings.count('"' + key + '" = '), 1)

if __name__=="__main__":unittest.main()
