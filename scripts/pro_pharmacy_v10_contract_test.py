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
            self.assertIn("PPInventoryVariantEntry(", form)
            self.assertIn("afterSave: $variantsAfterSave", form)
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
        self.assertIn("viewModel.manageVariants?(primary.id)", inventory)
        self.assertIn("viewModel.manageVariants?(id)", inventory)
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

    def test_recovery_copy_is_localized(self):
        for language in ("ar", "en"):
            strings = (r / (language + ".lproj/Localizable.strings")).read_text()
            for key in ("Options_ReadOnlyBody", "Options_UnconfirmedClose", "Options_SaveUnconfirmed", "Options_WaitForSave"):
                self.assertEqual(strings.count('"' + key + '" = '), 1)

if __name__=="__main__":unittest.main()
