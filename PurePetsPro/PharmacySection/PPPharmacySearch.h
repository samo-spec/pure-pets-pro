#import <Foundation/Foundation.h>
#include <stdint.h>

// One edit (including an adjacent swap) against a *prefix* of a name word.
// The caller supplies alphabetic words only. No matrices or heap allocation.
static inline int PPRxNearNamePrefix(const uint16_t *typed, size_t n, const uint16_t *word, size_t m) {
    if (n < 4 || n > 64 || m < 4 || m + 1 < n) return 0;
    size_t i = 0;
    while (i < n && i < m && typed[i] == word[i]) ++i;
    if (i == n) return 0; // literal prefix, handled by the exact pass
    if (i == m) return n == m + 1;
    if (i == 0 && n < 5) return 0;
    size_t j = i + 1;
    while (j < n && j < m && typed[j] == word[j]) ++j;
    if (j == n) return 1;
    if (i + 1 < n && i + 1 < m && typed[i] == word[i+1] && typed[i+1] == word[i]) {
        j = i + 2;
        while (j < n && j < m && typed[j] == word[j]) ++j;
        if (j == n) return 1;
    }
    j = i;
    while (j + 1 < n && j < m && typed[j+1] == word[j]) ++j;
    if (j + 1 == n) return 1;
    j = i;
    while (j < n && j + 1 < m && typed[j] == word[j+1]) ++j;
    return j == n;
}

NS_ASSUME_NONNULL_BEGIN

// Preserve punctuation, decimal points and leading zeros in identifiers.
static inline NSString *PPRxDigits(NSString *value) {
    NSMutableString *out = [value.lowercaseString mutableCopy];
    for (NSUInteger i = 0; i < out.length; ++i) {
        unichar c = [out characterAtIndex:i];
        if ((c >= 0x0660 && c <= 0x0669) || (c >= 0x06F0 && c <= 0x06F9)) {
            [out replaceCharactersInRange:NSMakeRange(i, 1) withString:[NSString stringWithFormat:@"%d", (int)(c & 15)]];
        } else if (c == 0x066B) {
            [out replaceCharactersInRange:NSMakeRange(i, 1) withString:@"."];
        }
    }
    return [out stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static inline NSString *PPRxFold(NSString *source) {
    // Normalize names only. Keep dosage punctuation and token boundaries.
    NSString *value = [PPRxDigits(source) stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                            locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    NSMutableString *out = [NSMutableString stringWithCapacity:value.length];
    NSCharacterSet *marks = NSCharacterSet.nonBaseCharacterSet;
    NSCharacterSet *letters = NSCharacterSet.alphanumericCharacterSet;
    NSCharacterSet *digits = NSCharacterSet.decimalDigitCharacterSet;
    BOOL space = NO;
    for (NSUInteger i = 0; i < value.length; ++i) {
        unichar c = [value characterAtIndex:i];
        if (c == 0x0640 || [marks characterIsMember:c] || (c >= 0x064B && c <= 0x065F)) continue;
        if (c == 0x0623 || c == 0x0625 || c == 0x0622 || c == 0x0671) c = 0x0627;
        if (c == 0x0649 || c == 0x06CC) c = 0x064A;
        if (c == 0x06A9) c = 0x0643;
        BOOL decimal = (c == '.' || c == ',') && i && i + 1 < value.length &&
            [digits characterIsMember:[value characterAtIndex:i-1]] && [digits characterIsMember:[value characterAtIndex:i+1]];
        if (![letters characterIsMember:c] && !decimal) { space = out.length > 0; continue; }
        if (space) [out appendString:@" "];
        space = NO;
        [out appendFormat:@"%C", decimal ? (unichar)'.' : c];
    }
    return out.copy;
}

static inline BOOL PPRxMayApproximate(NSString *token, NSString *word) {
    if (token.length < 4 || token.length > 64 || word.length < 4 ||
        [token rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet.invertedSet].location != NSNotFound ||
        [word rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet.invertedSet].location != NSNotFound) return NO;
    unichar a[64], b[65];
    NSUInteger n = token.length, m = MIN(word.length, n + 1);
    [token getCharacters:a range:NSMakeRange(0, n)];
    [word getCharacters:b range:NSMakeRange(0, m)];
    return PPRxNearNamePrefix(a, n, b, m);
}

// A numeric part must match a whole number, e.g. 5 is neither 50 nor 0.5.
static inline BOOL PPRxContainsTerm(NSString *text, NSString *term) {
    NSCharacterSet *digits = NSCharacterSet.decimalDigitCharacterSet;
    if (![term length]) return NO;
    BOOL start = [digits characterIsMember:[term characterAtIndex:0]];
    BOOL end = [digits characterIsMember:[term characterAtIndex:term.length-1]];
    if (!start && !end) return [text containsString:term];
    NSRange window = NSMakeRange(0, text.length);
    while (window.length) {
        NSRange hit = [text rangeOfString:term options:NSLiteralSearch range:window];
        if (hit.location == NSNotFound) break;
        NSUInteger tail = NSMaxRange(hit);
        unichar prev = hit.location ? [text characterAtIndex:hit.location-1] : 0;
        unichar next = tail < text.length ? [text characterAtIndex:tail] : 0;
        if ((!start || (prev != '.' && ![digits characterIsMember:prev])) &&
            (!end || (next != '.' && ![digits characterIsMember:next]))) return YES;
        window = NSMakeRange(tail, text.length-tail);
    }
    return NO;
}

typedef NS_ENUM(NSInteger, PPRxMatch) {
    PPRxMatchCode, PPRxMatchName, PPRxMatchPrefix, PPRxMatchContains, PPRxMatchDetail,
    PPRxMatchSimilar, PPRxMatchNone
};

@interface PPPharmacySearchEntry : NSObject
- (instancetype)initWithNames:(NSArray<NSString *> *)names
                      details:(NSArray<NSString *> *)details
                  identifiers:(NSArray<NSString *> *)identifiers;
- (PPRxMatch)matchCode:(NSString *)code phrase:(NSString *)phrase terms:(NSArray<NSString *> *)terms;
@end

NS_ASSUME_NONNULL_END
