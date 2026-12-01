const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname,'../PurePetsPro/MarketSection/PPItemEditorHeroView.swift'),'utf8');
for (const name of ['priceString','wholesalePriceString','discountPercentString','discountAmountString']) {
  assert.match(source,new RegExp('PPMarketNumericField\\([^\\n]*text: \\$'+name+'\\b'),name+' must use the immediate native editing path');
  assert.doesNotMatch(source,new RegExp('Double\\('+name+'\\)'),name+' must use locale-aware numeric parsing');
}
assert.match(source,/for: \.editingChanged/);
assert.match(source,/sender\.text \?\? ""/);
assert.match(source,/text\.wrappedValue = value/);
assert.match(source,/semanticContentAttribute = \.forceLeftToRight/);
assert.match(source,/uiView\.text != text/);
assert.match(source,/textColor = UIColor\.ppTextPrimary/);
console.log('PASS marketplace numeric input source contracts');
