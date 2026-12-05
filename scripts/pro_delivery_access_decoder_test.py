"""Run the real Swift decoder with the installed Firebase callable serializer on macOS."""
from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parent.parent
source = (root/'PurePetsPro/ProviderOnboarding/PPProviderApplicationStatusStudioView.swift').read_text()
serializer = (root/'Pods/FirebaseFunctions/FirebaseFunctions/Sources/Internal/FunctionsSerializer.swift').read_text()
begin = '// MARK: - Delivery access response contract'
end = '// MARK: - End delivery access response contract'
assert begin in source and end in source, 'Missing testable response contract'
decoder = source.split(begin, 1)[1].split(end, 1)[0]
fixture = r'''
private func runTests() throws {
let serializer = FunctionsSerializer()
let uid = "synthetic-applicant"
func row(_ status: String = "INFORMATION_REQUIRED", revision: Any = 3, cities: Any? = nil) -> [String: Any] {
    var form: [String: Any] = ["country":"QA","city":"Doha","transport":"motorcycle"]
    if let cities { form["cities"] = cities }
    return ["uid":uid,"status":status,"revision":revision,"form":form,"reason":"Please clarify","companyId":NSNull()]
}
func read(_ value: [String:Any]) throws -> PPDeliveryAccessResponse? {
    try PPDeliveryAccessResponse.decode(try serializer.decode(value), uid:uid, submission:nil)
}
func check(_ condition: Bool, _ label: String) {
    if !condition { fatalError(label) }
    print("PASS",label)
}
func rejects(_ value: [String:Any], _ label: String) {
    do { _ = try read(value); fatalError("Accepted " + label) }
    catch { print("PASS rejects",label) }
}
for state in ["SUBMITTED","UNDER_REVIEW","INFORMATION_REQUIRED","PROVISIONING","ACTIVE","REJECTED"] {
    let r = try read(["requests":[row(state)]])
    check(r?.status == state && r?.revision == 3 && r?.cities == ["Doha"] && r?.reason == "Please clarify", state)
}
let wrapped = try read(["requests":[row(revision:["@type":"type.googleapis.com/google.protobuf.UInt64Value","value":"3"])]])
check(wrapped?.revision == 3, "Firebase wrapped revision")
let legacyNull = try read(["requests":[row(cities:NSNull())]])
check(legacyNull?.cities == ["Doha"], "nullable legacy coverage")
let multi = try read(["requests":[row(cities:["Doha","Al Wakrah"])]])
check(multi?.cities == ["Doha","Al Wakrah"], "multi-city coverage")
let noRequest = try read(["requests":[]])
check(noRequest == nil, "authoritative empty response")
for bad in [true as Any, 3.5, 0, -1, "3", NSNumber(value:9007199254740992 as Int64)] {
    rejects(["requests":[row(revision:bad)]], "invalid revision")
}
rejects(["requests":[row(cities:["Al Wakrah"])]], "primary city mismatch")
rejects(["requests":[row(cities:["Doha","doha"])]], "duplicate coverage")
rejects(["requests":[row(cities:[])]], "empty coverage")
rejects(["requests":[row(),row()]], "multiple requests")
rejects(["requests":[row("UNKNOWN")]], "unknown status")
var other = row(); other["uid"] = "other"
rejects(["requests":[other]], "identity mismatch")
let submission = PPDeliveryAccessResponse.Submission(country:"QA", cities:["Doha","Al Wakrah"], transport:"motorcycle", expectedRevision:3)
let submitted = try PPDeliveryAccessResponse.decode(try serializer.decode(["request":row("SUBMITTED",revision:4,cities:["Doha","Al Wakrah"])]),uid:uid,submission:submission)
check(submitted?.revision == 4, "revision-fenced resubmission")
for bad in [row("SUBMITTED",revision:3,cities:["Doha","Al Wakrah"]),row("SUBMITTED",revision:4),row("INFORMATION_REQUIRED",revision:4,cities:["Doha","Al Wakrah"])] {
    do { _ = try PPDeliveryAccessResponse.decode(try serializer.decode(["request":bad]),uid:uid,submission:submission); fatalError("accepted mismatched submission") }
    catch { print("PASS rejects mismatched submission") }
}
}
try runTests()
'''
with tempfile.TemporaryDirectory() as directory:
    script = Path(directory)/'main.swift'
    script.write_text(serializer+'\nimport CoreFoundation\n'+decoder+'\n'+fixture)
    subprocess.run(['swift',str(script)],check=True)
