from pathlib import Path
root=Path(__file__).resolve().parents[1]/'PurePetsPro'/'ServiceSection'
s=(root/'PPProviderServicesReinventionView.swift').read_text()
e=(root/'PPAddEditServiceViewController.m').read_text()
for token in ['onAddService?()', 'onOpenTemplatePicker()', 'onOpenSchedule()', 'onTapQuickPrice', 'onToggleAvailability()', 'Button(action: onEdit)', 'PPServiceManager.shared().toggleAvailability', 'PPServiceManager.shared().updateService', 'bookingsLoaded = true']:
    assert token in s, token
for token in ['setupSampleDataIfNeeded', 'Text("4.9 ★")', 'Text("4,500 QAR")', 'Text("18")', 'estimatedWeeklyYieldFormatted']:
    assert token not in s, token
assert 'guard !rawBookings.isEmpty else' not in s
for token in ['self.hidesBottomBarWhenPushed = YES', '_floatingSaveDock.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor', '_scrollView.bottomAnchor constraintEqualToAnchor:_floatingSaveDock.topAnchor', 'saveServiceTapped', 'updateService:model image:self.selectedImage', 'addService:model image:self.selectedImage', 'popoverPresentationController.sourceView = self.photoImageView', 'model.inclusions = [self.selectedInclusions allObjects]']:
    assert token in e, token
print('PASS: service workspace actions, non-fabricated performance, editor safe-area docking and persistence source contracts')
