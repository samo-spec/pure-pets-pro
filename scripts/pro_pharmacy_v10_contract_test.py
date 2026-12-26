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
if __name__=="__main__":unittest.main()
