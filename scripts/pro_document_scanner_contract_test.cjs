const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname,'..');
const src = fs.readFileSync(path.join(root,'PurePetsPro/ProviderOnboarding/PPBecomePartnerStudioSheet.swift'),'utf8');
assert(src.includes('import VisionKit') && src.includes('VNDocumentCameraViewControllerDelegate'), 'Native document scanner must own capture');
assert(!src.includes('PPLivePetCameraPicker') && !src.includes('PPYesWeScanWrapper'), 'No ordinary photo camera or unowned legacy scanner');
assert(src.includes('scan.pageCount == 1') && src.includes('scan.imageOfPage(at: 0)'), 'One-image backend contract cannot silently discard scanned pages');
assert(src.includes('AVCaptureDevice.authorizationStatus(for: .video)') && src.includes('VNDocumentCameraViewController.isSupported'), 'Permission and device capability must be explicit');
assert(src.includes('request.tag') && src.includes('request.generation ==') && src.includes('request.uid =='), 'Capture results must remain bound to document and account');
assert(src.includes('guard let abs = url?.absoluteString') && src.includes('self.licenseLocalImage = image'), 'Commit preview only after successful upload URL');
assert(src.includes('documentWorkInProgress') && src.includes('guard !documentWorkInProgress'), 'No submission or navigation during unfinished document work');
for (const lang of ['en','ar']) {
  const strings = fs.readFileSync(path.join(root,'PurePetsPro',lang+'.lproj/Localizable.strings'),'utf8');
  for (const key of ['ProDocumentScanSinglePage','ProDocumentScanUnavailable','ProDocumentCameraDenied','ProDocumentUploadFailed','ProDocumentScanAction']) assert(strings.includes('"'+key+'"'),lang+' missing '+key);
}
console.log('PASS native document capture, cancellation, session fencing and attachment readiness contracts');
const upload = src.slice(src.indexOf('private func uploadDocumentImage('), src.indexOf('private func finishDocumentUpload('));
const worker = upload.indexOf('DispatchQueue.global(');
const main = upload.indexOf('DispatchQueue.main.async {', worker);
assert(worker >= 0 && main > worker);
assert(!upload.slice(0, worker).includes('let activeStorage'), 'Firebase Storage must not be captured by background image encoding');
assert(upload.slice(main).includes('let activeStorage = PPProSessionCoordinator.shared().activeStorage()'), 'Resolve storage on the main actor after revalidating the request');
assert(src.includes('encodeBoundedDocumentJPEG(') && src.includes('let maxUploadBytes = 7_500_000') && src.includes('let maxStorageBytes = 8 * 1024 * 1024'), 'Document scan encoder must stay under the 8 MB Storage rule budget');
assert(src.includes('meta.customMetadata = ["uploaded_by": request.uid]'), 'Document uploads must bind uploaded_by metadata to the active request UID');
assert(src.includes('PPProviderApplicationManager.shared().refreshActiveAuthSession'), 'Document uploads must recover once from transient Auth/AppCheck token staleness on named slots');
const mgrSrc = fs.readFileSync(path.join(root,'PurePetsPro/ProviderOnboarding/PPProviderApplicationManager.m'),'utf8');
assert(mgrSrc.includes('[PPProSessionCoordinator.shared activeAuth].app') && mgrSrc.includes('[FIRAppCheck appCheckWithApp:targetApp]'), 'App Check refresh must target the active named FIRApp slot rather than defaultApp only');
console.log('PASS Swift 6 upload isolation, 8 MB size bound, metadata ownership, and named-slot AppCheck refresh contracts');
