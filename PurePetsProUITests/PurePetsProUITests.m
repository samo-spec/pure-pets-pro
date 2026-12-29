//
//  PurePetsProUITests.m
//  PurePetsProUITests
//
//  Created by Mohammed Ahmed on 20/08/2025.
//

#import <XCTest/XCTest.h>

@interface PurePetsProUITests : XCTestCase

@end

@implementation PurePetsProUITests

- (void)setUp {
    // Put setup code here. This method is called before the invocation of each test method in the class.

    // In UI tests it is usually best to stop immediately when a failure occurs.
    self.continueAfterFailure = NO;

    // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)testExample {
    // UI tests must launch the application that they test.
    XCUIApplication *app = [[XCUIApplication alloc] init];
    [app launch];

    // Use XCTAssert and related functions to verify your tests produce the correct results.
}

// Opt in only with a signed-in test partner whose single profile has one
// pending EGP 90.00 sale and one pending USD 47.50 sale. No writes or login bypass.
- (void)testPartnerHubDoesNotAggregateMixedCurrencies {
    XCTSkipUnless([NSProcessInfo.processInfo.environment[@"PP_PRO_FINANCE_SEED"] isEqualToString:@"EGP_USD"],
                  @"Requires the isolated two-currency partner fixture.");
    XCUIApplication *app = [XCUIApplication new];
    app.launchArguments = @[@"-AppLanguage", @"en"];
    [app launch];
    XCUIElement *manage = app.buttons[@"pro.home.subscription.manage"];
    XCTAssertTrue([manage waitForExistenceWithTimeout:20]);
    if (!manage.hittable) [app swipeUp];
    [manage tap];
    XCUIElement *open = app.buttons[@"pro.finance.open"];
    XCTAssertTrue([open waitForExistenceWithTimeout:15]);
    [open tap];
    XCUIElement *pending = app.staticTexts[@"pro.finance.pending"];
    XCTAssertTrue([pending waitForExistenceWithTimeout:15]);
    BOOL egpFirst = [pending.label containsString:@"EGP"];
    NSArray<NSString *> *codes = egpFirst ? @[@"EGP", @"USD", @"EGP"] : @[@"USD", @"EGP", @"USD"];
    for (NSUInteger i = 0; i < codes.count; i++) {
        NSString *code = codes[i];
        NSString *amount = [code isEqualToString:@"EGP"] ? @"90.00" : @"47.50";
        NSPredicate *exact = [NSPredicate predicateWithFormat:@"label CONTAINS %@ AND label CONTAINS %@", code, amount];
        XCUIElement *hero = [[app.staticTexts matchingIdentifier:@"pro.finance.pending"] matchingPredicate:exact].firstMatch;
        XCTAssertTrue([hero waitForExistenceWithTimeout:12]);
        XCTAssertFalse([hero.label containsString:@"137.50"]);
        XCTAssertFalse([hero.label containsString:([code isEqualToString:@"EGP"] ? @"USD" : @"EGP")]);
        if (i + 1 == codes.count) break;
        XCUIElement *menu = [app.buttons matchingPredicate:[NSPredicate predicateWithFormat:
            @"label CONTAINS %@ OR value == %@ OR label == %@", @"Currency", code, code]].firstMatch;
        XCTAssertTrue([menu waitForExistenceWithTimeout:4]);
        [menu tap];
        XCUIElement *other = app.buttons[codes[i + 1]];
        XCTAssertTrue([other waitForExistenceWithTimeout:4]);
        [other tap];
    }
}

- (void)testLaunchPerformance {
    // This measures how long it takes to launch your application.
    [self measureWithMetrics:@[[[XCTApplicationLaunchMetric alloc] init]] block:^{
        [[[XCUIApplication alloc] init] launch];
    }];
}

- (XCUIApplication *)pp_launchPortalWithFixtures:(BOOL)fixtures language:(NSString *)language {
    XCUIApplication *app = [XCUIApplication new];
    NSMutableArray *args = [NSMutableArray arrayWithArray:@[@"-PPProIdentityPortalUITest", @"-AppLanguage", language]];
    if (fixtures) [args addObject:@"-PPProIdentityPortalFixtureAccounts"];
    app.launchArguments = args;
    [app launch];
    return app;
}

- (void)pp_attachPortalScreenshot:(XCUIApplication *)app name:(NSString *)name {
    XCTAttachment *attachment = [XCTAttachment attachmentWithScreenshot:app.screenshot];
    attachment.name = name;
    attachment.lifetime = XCTAttachmentLifetimeKeepAlways;
    [self addAttachment:attachment];
}

- (void)testIdentityPortalFirstLoginAndCountrySelection {
    XCUIApplication *app = [self pp_launchPortalWithFixtures:NO language:@"en"];
    XCTAssertTrue([app.staticTexts[@"pro.login.screen"] waitForExistenceWithTimeout:15]);
    XCTAssertEqualObjects(app.staticTexts[@"pro.login.screen"].label, @"Your professional workspace");
    XCTAssertTrue(app.buttons[@"pro.login.apple"].exists);
    XCTAssertTrue(app.buttons[@"pro.login.google"].exists);
    XCTAssertTrue(app.buttons[@"pro.login.support"].exists);
    XCTAssertTrue(app.buttons[@"pro.login.language"].exists);
    XCTAssertEqual([app.buttons matchingIdentifier:@"pro.login.rememberedAccount"].count, 0u);
    XCUIElement *phone = app.textFields[@"pro.login.phone"];
    XCUIElement *next = app.buttons[@"pro.login.continue"];
    XCTAssertTrue(phone.exists);
    XCTAssertFalse(next.enabled);
    [phone tap];
    [phone typeText:@"12345678"];
    XCTAssertTrue(next.enabled);
    [app.buttons[@"pro.login.country"] tap];
    XCUIElement *search = app.textFields[@"pro.login.country.search"];
    XCTAssertTrue([search waitForExistenceWithTimeout:8]);
    [search tap];
    [search typeText:@"+20"];
    XCUIElement *egypt = app.buttons[@"pro.login.country.option.EG"];
    XCTAssertTrue([egypt waitForExistenceWithTimeout:8]);
    [egypt tap];
    XCTAssertTrue([app.buttons[@"pro.login.country"] waitForExistenceWithTimeout:8]);
    XCTAssertEqualObjects(app.buttons[@"pro.login.country"].value, @"+20");
    [self pp_attachPortalScreenshot:app name:@"Identity Portal English"];
}

- (void)testIdentityPortalRememberedAccountsArabic {
    XCUIApplication *app = [self pp_launchPortalWithFixtures:YES language:@"ar"];
    XCTAssertTrue([app.staticTexts[@"pro.login.screen"] waitForExistenceWithTimeout:15]);
    XCTAssertEqualObjects(app.staticTexts[@"pro.login.screen"].label, @"مساحتك المهنية");
    XCUIElementQuery *accounts = [app.buttons matchingIdentifier:@"pro.login.rememberedAccount"];
    XCTAssertEqual(accounts.count, 2u);
    XCUIElement *first = [accounts elementBoundByIndex:0];
    XCTAssertTrue(first.exists);
    XCTAssertTrue([first.label containsString:@"تسجيل الدخول"]);
    XCTAssertTrue([first.label containsString:@"Google"]);
    [first tap];
    XCTAssertTrue(first.selected);
    XCUIElement *second = [accounts elementBoundByIndex:1];
    XCTAssertTrue([second.label containsString:@"تسجيل الدخول"]);
    XCTAssertTrue([second.label containsString:@"الجوال"]);
    if (!second.hittable) [app swipeUp];
    [second tap];
    XCTAssertTrue([app.buttons[@"pro.login.country"] waitForExistenceWithTimeout:8]);
    XCTAssertTrue(second.selected);
    XCUIElement *other = app.buttons[@"pro.login.anotherAccount"];
    if (!other.hittable) [app swipeDown];
    [other tap];
    XCTAssertFalse(first.selected);
    XCTAssertFalse(second.selected);
    [self pp_attachPortalScreenshot:app name:@"Identity Portal Arabic remembered accounts"];
}

- (void)testProviderIntroductionAndCancelableApplicationIntent {
    for (NSString *language in @[@"en", @"ar"]) {
        XCUIApplication *app = [self pp_launchPortalWithFixtures:NO language:language];
        XCUIElement *entry = app.buttons[@"pro.login.providerApplication"];
        XCTAssertTrue([entry waitForExistenceWithTimeout:15]);
        if (!entry.hittable) [app swipeUp];
        [entry tap];
        XCUIElement *title = app.staticTexts[@"pro.login.providerIntroduction.title"];
        XCUIElement *proceed = app.buttons[@"pro.login.providerIntroduction.continue"];
        XCTAssertTrue([title waitForExistenceWithTimeout:8]);
        XCTAssertTrue(proceed.exists);
        [self pp_attachPortalScreenshot:app name:[@"Provider introduction " stringByAppendingString:language]];
        [app.buttons[@"pro.login.providerIntroduction.close"] tap];
        XCTAssertTrue([entry waitForExistenceWithTimeout:8]);
        XCTAssertFalse(app.buttons[@"pro.login.providerIntent.cancel"].exists);
        if (!entry.hittable) [app swipeUp];
        [entry tap];
        XCTAssertTrue([proceed waitForExistenceWithTimeout:8]);
        [proceed tap];
        XCUIElement *cancel = app.buttons[@"pro.login.providerIntent.cancel"];
        XCTAssertTrue([cancel waitForExistenceWithTimeout:8]);
        XCTAssertTrue(app.buttons[@"pro.login.google"].exists);
        XCTAssertTrue(app.buttons[@"pro.login.apple"].exists);
        [cancel tap];
        XCTAssertFalse(cancel.exists);
        [app terminate];
    }
}

@end
