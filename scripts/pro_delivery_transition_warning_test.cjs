const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const read = p => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');
const store = read('PurePetsPro/DeliverySection/PPDriverCockpitModels.swift');
const coord = read('PurePetsPro/AdminCore/Security/PPProSessionCoordinator.m');
const header = read('PurePetsPro/AdminCore/Security/PPProSessionCoordinator.h');
assert.match(store, /registerActiveWorkWarning\(/, 'Ongoing deliveries must register advisory work, not a hard blocker');
assert.match(store, /ppStatusText\(task.status\)/, 'Warning must use current delivery stage');
assert.doesNotMatch(store, /let busy = [^\n]*!self.activeTasks.isEmpty/, 'Ongoing deliveries must not block transitions');
assert.match(store, /unregisterActiveWorkWarning\(forKey:/);
assert.match(coord, /\[PPAlertHelper showConfirmationIn:/);
assert.match(coord, /PPProSessionCoordinatorErrorUserCancelled/);
assert.match(header, /PPProSessionTransitionWasCancelled/);
for (const file of ['PurePetsPro/SceneDelegate.m','PurePetsPro/AdminCore/Models/UserManager.m','PurePetsPro/AdminCore/Auth/AdminLoginViewController.m','PurePetsPro/Main Controllers/PPProProfileSettingsViewController.m','PurePetsPro/ProviderOnboarding/PPProviderApplicationStatusViewController.m']) {
  assert.match(read(file), /PPProSessionTransitionWasCancelled/, file + ' must suppress cancellation error alerts');
}
for (const lang of ['en','ar']) {
  const strings = read('PurePetsPro/' + lang + '.lproj/Localizable.strings');
  for (const key of ['DriverCockpit_ActiveWork_WarningTitle','DriverCockpit_ActiveWork_WarningBody','DriverCockpit_ActiveWork_StatusLine','DriverCockpit_ActiveWork_YesLogout','DriverCockpit_ActiveWork_YesSwitch','DriverCockpit_ActiveWork_NoStay']) assert.ok(strings.includes('"' + key + '"'), lang + ': ' + key);
}
console.log('PASS delivery transition advisory, current status, cancellation and localization contracts');
