const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const cp = require('node:child_process');
const source = fs.readFileSync(path.join(__dirname, '../PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift'), 'utf8');
const start = source.indexOf('private struct ProCountry:');
const end = source.indexOf('private struct PPCountryPickerView:');
assert(start >= 0 && end > start);
const model = source.slice(start, end);
const test = `import Foundation
final class CitiesManager {
    static func shared() -> CitiesManager { CitiesManager() }
    func countryDialCodeOptions() -> [[String: String]] { [] }
}
${model}
func verify() {
    let countries = ProCountry.all
    precondition(countries.count >= 26, "Country list must work with no session or Firestore data")
    precondition(Set(countries.map { $0.id }).count == countries.count, "Country ISO must be unique")
    for (iso, code) in [("QA", "+974"), ("EG", "+20"), ("SD", "+249"), ("SA", "+966"), ("AE", "+971"), ("LY", "+218"), ("SY", "+963")] {
        precondition(countries.contains { $0.id == iso && $0.phoneCode == code }, "Missing \\(iso)")
    }
    precondition(countries.allSatisfy { !$0.name.isEmpty && !$0.localizedName.isEmpty && !$0.flag.isEmpty && $0.phoneCode.first == "+" && $0.phoneCode.dropFirst().allSatisfy { $0.isASCII && $0.isNumber } })
    for rtl in [false, true] {
        let sorted = ProCountry.sorted(for: rtl)
        precondition(sorted.count == countries.count)
        precondition(zip(sorted, sorted.dropFirst()).allSatisfy { (rtl ? $0.localizedName : $0.name).localizedCaseInsensitiveCompare(rtl ? $1.localizedName : $1.name) != .orderedDescending })
    }
    print("PASS offline country catalog, unique ISO, correct dialing codes, bilingual sorting and flags")
}
verify()
`;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pro-country-test-'));
try {
 const swift = path.join(dir, 'test.swift');
 fs.writeFileSync(swift, test);
 const result = cp.spawnSync('xcrun', ['swift', swift], {encoding:'utf8'});
 if (result.stdout) process.stdout.write(result.stdout);
 if (result.stderr) process.stderr.write(result.stderr);
 assert.equal(result.status, 0, 'Swift country catalog runtime regression');
} finally { fs.rmSync(dir, {recursive:true,force:true}); }
