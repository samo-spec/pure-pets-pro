const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const root = path.resolve(__dirname, "../PurePetsPro/NotificationsSection");
const source = name => fs.readFileSync(path.join(root, name), "utf8");
for (const name of ["NotificationComposerViewController.m", "NotificationComposerViewController.h"]) {
  assert.equal(fs.existsSync(path.join(root, name)), false, "Unused legacy composer must be removed");
}
const manager = source("PPNotificationsManager.m");
assert.doesNotMatch(manager, /@"sendTo(?:User|Users|AllUsers|Admins|All|Token)"|NSURLSessionDataTask/);
assert.match(manager, /deactivateNotificationDeviceV2/);
const inbox = source("NotificationManager.m");
assert.doesNotMatch(inbox, /documentWithAutoID\] setData/);
assert.match(inbox, /NotificationInboxReadAck/);
const targets = source("NotificationManager+Targets.m");
assert.doesNotMatch(targets, /sendToAudience:|sendToRoles:|pp_sendToUserIDs:/);
console.log("Pro V2-only notification source guard passed");
