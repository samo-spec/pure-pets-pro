#import "PPFulfillmentPickupStoreViewController.h"
#import "PPFulfillmentManager.h"
#import "PPFulfillmentModel.h"
#import "PPFirebaseCompat.h"
#import "PPProSessionCoordinator.h"
#import <math.h>

static NSString *PPPickupText(id value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static NSDictionary *PPPickupDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static UILabel *PPPickupLabel(CGFloat size, BOOL bold, UIColor *color) {
    UILabel *label = UILabel.new;
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledFontForFont:bold ? [Styling fontBold:size] : [Styling fontMedium:size]];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.textColor = color;
    return label;
}

@interface PPFulfillmentPickupStoreViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, copy) void (^partnerCompletion)(NSDictionary<NSString *, NSString *> *);
@property (nonatomic, copy) NSDictionary *deliveryOptions;
@property (nonatomic, copy) NSArray<NSDictionary *> *partnerStores;
@property (nonatomic, strong) UILabel *routeLabel;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIButton *setupButton;
@property (nonatomic, copy) NSString *setupRoute;
@property (nonatomic, strong) PPFulfillmentModel *fulfillment;
@property (nonatomic, copy) NSString *sessionUID;
@property (nonatomic) NSUInteger sessionGeneration;
@property (nonatomic, strong) UILabel *orderReferenceLabel;
@property (nonatomic, strong) UILabel *promptLabel;
@property (nonatomic, copy) void (^completion)(NSString * _Nullable);
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UILabel *selectionLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *continueButton;
@property (nonatomic, strong) UIButton *pageButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) NSDictionary *currentChoice;
@property (nonatomic, strong) NSDictionary *selectedChoice;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *stores;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenCursors;
@property (nonatomic, copy) NSString *nextCursor;
@property (nonatomic, copy) NSString *failedCursor;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL loaded;
@property (nonatomic) BOOL closed;
@property (nonatomic) BOOL blocked;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) FIRAuthStateDidChangeListenerHandle authHandle;
@property (nonatomic, strong) FIRAuth *authHandleOwner;
@end

@implementation PPFulfillmentPickupStoreViewController

- (instancetype)initWithFulfillment:(PPFulfillmentModel *)fulfillment completion:(void (^)(NSString *))completion {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        // Freeze request identity rather than retaining the detail's mutable model.
        _fulfillment = PPFulfillmentModel.new;
        _fulfillment.fulfillmentID = [fulfillment.fulfillmentID copy];
        _fulfillment.status = [fulfillment.status copy];
        _fulfillment.ownerID = [fulfillment.ownerID copy];
        _fulfillment.ownerType = [fulfillment.ownerType copy];
        _fulfillment.parentOrderNumber = [fulfillment.parentOrderNumber copy];
        _sessionUID = PPPickupText(PPProSessionCoordinator.shared.activeUID);
        _sessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
        _completion = [completion copy];
        _stores = NSMutableArray.new;
        _seenCursors = NSMutableSet.new;
    }
    return self;
}

- (instancetype)initWithPartnerFulfillment:(PPFulfillmentModel *)fulfillment
                                completion:(void (^)(NSDictionary<NSString *, NSString *> *))completion {
    if ((self = [self initWithFulfillment:fulfillment completion:nil])) {
        _partnerCompletion = [completion copy];
    }
    return self;
}

- (BOOL)sessionCurrent {
    return self.sessionUID.length && PPProSessionCoordinator.shared.sessionGeneration == self.sessionGeneration &&
        [PPPickupText(PPProSessionCoordinator.shared.activeUID) isEqualToString:self.sessionUID];
}

- (void)invalidatePickupSession:(NSNotification *)notification {
    if (self.closed || [self sessionCurrent]) return;
    self.generation++;
    self.loading = NO;
    self.blocked = YES;
    self.loaded = NO;
    self.selectedChoice = nil;
    self.currentChoice = nil;
    [self.stores removeAllObjects];
    self.nextCursor = nil;
    self.partnerStores = nil;
    self.deliveryOptions = nil;
    self.searchBar.text = @"";
    self.orderReferenceLabel.text = nil;
    self.orderReferenceLabel.hidden = YES;
    [self.view endEditing:YES];
    self.loadError = kLang(@"ProPickup_SessionChanged");
    [self render];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.statusLabel);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = kLang(self.partnerCompletion ? @"ProPickup_Eyebrow" : @"ProPickup_NavigationTitle");
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:kLang(@"Cancel")
        style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationController.navigationBar.tintColor = [UIColor ppPrimary];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.semanticContentAttribute = self.view.semanticContentAttribute;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = UITableViewAutomaticDimension;
    self.table.estimatedRowHeight = 108;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.sectionHeaderHeight = UITableViewAutomaticDimension;
    self.table.estimatedSectionHeaderHeight = 36;
    self.table.accessibilityIdentifier = @"fulfillment.pickup.stores";
    [self.table registerClass:UITableViewHeaderFooterView.class forHeaderFooterViewReuseIdentifier:@"pickupHeader"];
    [self.view addSubview:self.table];

    UIView *dock = UIView.new;
    dock.translatesAutoresizingMaskIntoConstraints = NO;
    dock.backgroundColor = [UIColor ppSurface];
    [self.view addSubview:dock];
    UIStackView *actions = [[UIStackView alloc] init];
    actions.axis = UILayoutConstraintAxisVertical;
    actions.spacing = 10;
    actions.translatesAutoresizingMaskIntoConstraints = NO;
    [dock addSubview:actions];
    self.selectionLabel = PPPickupLabel(14, NO, [UIColor ppTextSecondary]);
    [actions addArrangedSubview:self.selectionLabel];
    self.continueButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *configuration = UIButtonConfiguration.filledButtonConfiguration;
    configuration.titleLineBreakMode = NSLineBreakByWordWrapping;
    configuration.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    configuration.title = kLang(@"ProPickup_Continue");
    configuration.attributedTitle = [[NSAttributedString alloc] initWithString:kLang(@"ProPickup_Continue")
        attributes:@{NSFontAttributeName:[[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
            scaledFontForFont:[Styling fontBold:18]]}];
    configuration.baseBackgroundColor = [UIColor ppPrimary];
    configuration.baseForegroundColor = UIColor.whiteColor;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(16, 20, 16, 20);
    configuration.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    self.continueButton.configuration = configuration;
    self.continueButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.continueButton.titleLabel.numberOfLines = 0;
    self.continueButton.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    self.continueButton.accessibilityIdentifier = @"fulfillment.pickup.continue";
    self.continueButton.accessibilityHint = kLang(@"ProPickup_ContinueHint");
    [self.continueButton addTarget:self action:@selector(continueWithStore) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *continueButtonHeight = [self.continueButton.heightAnchor constraintGreaterThanOrEqualToConstant:56];
    continueButtonHeight.priority = 999;
    continueButtonHeight.active = YES;
    [actions addArrangedSubview:self.continueButton];
    NSLayoutConstraint *tableBottom = [self.table.bottomAnchor constraintEqualToAnchor:dock.topAnchor];
    // Let the keyboard shorten the list without stretching the action dock
    // behind it. The dock keeps its intrinsic height at every text size.
    if (self.partnerCompletion) tableBottom.priority = UILayoutPriorityDefaultLow - 1;
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        tableBottom,
        [dock.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [dock.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [dock.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [actions.topAnchor constraintEqualToAnchor:dock.topAnchor constant:16],
        [actions.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [actions.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [actions.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12]
    ]];
    if (self.partnerCompletion) {
        [self.table.bottomAnchor constraintLessThanOrEqualToAnchor:dock.topAnchor].active = YES;
        [self.table.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor].active = YES;
    }
    [self buildHeader];
    [self buildFooter];
    __weak typeof(self) weakSelf = self;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(invalidatePickupSession:)
                                              name:PPProSessionDidSuspendNotification object:nil];
    FIRAuth *activeAuth = PPProSessionCoordinator.shared.activeAuth;
    self.authHandleOwner = activeAuth;
    if (activeAuth) {
        self.authHandle = [activeAuth addAuthStateDidChangeListener:^(FIRAuth *auth, FIRUser *user) {
            [weakSelf invalidatePickupSession:nil];
        }];
    }
    [self loadPage:nil];
}

- (void)buildHeader {
    UIView *header = UIView.new;
    UIStackView *stack = UIStackView.new;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:stack];
    UILabel *context = PPPickupLabel(14, YES, [UIColor ppPrimary]);
    NSString *reference = self.fulfillment.parentOrderNumber;
    context.text = reference.length ? [NSString stringWithFormat:kLang(@"ProPickup_OrderReference"), reference] : kLang(@"ProPickup_Eyebrow");
    self.orderReferenceLabel = context;
    [stack addArrangedSubview:context];
    UILabel *title = PPPickupLabel(28, YES, [UIColor ppTextPrimary]);
    self.promptLabel = title;
    title.text = kLang(self.partnerCompletion ? @"ProDispatch_Review" : @"ProPickup_Title");
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [stack addArrangedSubview:title];
    if (self.partnerCompletion) {
        self.routeLabel = PPPickupLabel(19, YES, [UIColor ppTextPrimary]);
        self.routeLabel.accessibilityIdentifier = @"fulfillment.delivery.carrier";
        [stack addArrangedSubview:self.routeLabel];
        [stack setCustomSpacing:4 afterView:self.routeLabel];
    }
    self.hintLabel = PPPickupLabel(17, NO, [UIColor ppTextSecondary]);
    self.hintLabel.text = kLang(@"ProPickup_Intro");
    [stack addArrangedSubview:self.hintLabel];
    if (self.partnerCompletion) {
        self.searchBar = UISearchBar.new;
        self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
        self.searchBar.tintColor = [UIColor ppPrimary];
        self.searchBar.delegate = self;
        self.searchBar.placeholder = kLang(@"ProDispatch_Search");
        self.searchBar.searchTextField.accessibilityLabel = self.searchBar.placeholder;
        self.searchBar.searchTextField.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:[Styling fontMedium:16]];
        self.searchBar.searchTextField.adjustsFontForContentSizeCategory = YES;
        self.searchBar.searchTextField.textAlignment = Language.alignmentForCurrentLanguage;
        self.searchBar.semanticContentAttribute = self.view.semanticContentAttribute;
        [stack addArrangedSubview:self.searchBar];
    }
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:header.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-24],
        [stack.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-12]
    ]];
    self.table.tableHeaderView = header;
}

- (void)buildFooter {
    UIView *footer = UIView.new;
    UIStackView *stack = UIStackView.new;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [footer addSubview:stack];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    [stack addArrangedSubview:self.spinner];
    self.statusLabel = PPPickupLabel(16, NO, [UIColor ppTextSecondary]);
    self.statusLabel.accessibilityIdentifier = @"fulfillment.pickup.status";
    [stack addArrangedSubview:self.statusLabel];
    self.pageButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.pageButton.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[Styling fontBold:17]];
    self.pageButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.pageButton.titleLabel.numberOfLines = 0;
    self.pageButton.tintColor = [UIColor ppPrimary];
    NSLayoutConstraint *pageButtonHeight = [self.pageButton.heightAnchor constraintGreaterThanOrEqualToConstant:48];
    pageButtonHeight.priority = 999;
    pageButtonHeight.active = YES;
    [self.pageButton addTarget:self action:@selector(retryOrLoadMore) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:self.pageButton];
    if (self.partnerCompletion) {
        self.setupButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.setupButton.titleLabel.font = self.pageButton.titleLabel.font;
        self.setupButton.titleLabel.adjustsFontForContentSizeCategory = YES;
        self.setupButton.titleLabel.numberOfLines = 0;
        self.setupButton.tintColor = [UIColor ppPrimary];
        self.setupButton.accessibilityIdentifier = @"fulfillment.delivery.setup";
        NSLayoutConstraint *setupButtonHeight = [self.setupButton.heightAnchor constraintGreaterThanOrEqualToConstant:48];
        setupButtonHeight.priority = 999;
        setupButtonHeight.active = YES;
        [self.setupButton addTarget:self action:@selector(openSetupScreen) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:self.setupButton];
    }
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:footer.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor constant:-24],
        [stack.bottomAnchor constraintEqualToAnchor:footer.bottomAnchor constant:-20]
    ]];
    self.table.tableFooterView = footer;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // The selected row already names the location. Give the scrollable choices
    // room when accessibility type or a compact-height window enlarges the dock.
    BOOL hideSummary = self.continueButton.hidden || UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ||
        self.view.bounds.size.height < 500;
    if (self.selectionLabel.hidden != hideSummary) self.selectionLabel.hidden = hideSummary;
    if (!self.table.tableHeaderView || !self.table.tableFooterView) return;
    for (UIView *view in @[self.table.tableHeaderView, self.table.tableFooterView]) {
        CGFloat width = self.table.bounds.size.width;
        if (width <= 0) continue;
        CGFloat height = [view systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
            withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
        if (fabs(view.frame.size.height - height) > 0.5 || fabs(view.frame.size.width - width) > 0.5) {
            view.frame = CGRectMake(0, 0, width, height);
            if (view == self.table.tableHeaderView) self.table.tableHeaderView = view;
            else self.table.tableFooterView = view;
        }
    }
}

- (NSDictionary *)choiceWithAddress:(id)rawAddress branchID:(id)rawBranch source:(NSString *)source current:(BOOL)current {
    NSDictionary *address = PPPickupDictionary(rawAddress);
    NSString *formatted = PPPickupText(address[@"formattedAddress"]);
    NSString *branch = PPPickupText(rawBranch);
    BOOL validBranch = branch.length && branch.length <= 200 && [branch rangeOfString:@"/"].location == NSNotFound;
    if (!formatted.length || (!current && !validBranch) || (rawBranch != nil && rawBranch != NSNull.null && !validBranch)) return nil;
    NSDictionary *names = PPPickupDictionary(address[@"branchName"]);
    BOOL rtl = Language.semanticAttributeForCurrentLanguage == UISemanticContentAttributeForceRightToLeft;
    NSString *name = PPPickupText(names[rtl ? @"ar" : @"en"]);
    if (!name.length) name = PPPickupText(names[rtl ? @"en" : @"ar"]);
    if (!name.length) name = kLang(@"ProPickup_Location");
    return @{@"branchId":validBranch ? branch : NSNull.null, @"name":name, @"address":formatted, @"source":source ?: @""};
}

- (void)loadPage:(NSString *)cursor {
    if (self.loading || self.closed || self.blocked || ![self sessionCurrent]) return;
    BOOL firstPage = cursor == nil;
    self.loading = YES;
    self.loadError = nil;
    self.failedCursor = cursor;
    if (firstPage) {
        self.loaded = NO;
        self.partnerStores = nil;
        self.deliveryOptions = nil;
        self.searchBar.text = @"";
        self.currentChoice = nil;
        self.selectedChoice = nil;
        self.nextCursor = nil;
        [self.stores removeAllObjects];
        [self.seenCursors removeAllObjects];
    }
    NSUInteger generation = ++self.generation;
    [self render];
    __weak typeof(self) weakSelf = self;
    [[PPFulfillmentManager sharedManager] fetchPickupOptionsForFulfillment:self.fulfillment afterBranchID:cursor
        completion:^(NSDictionary *data, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.closed || generation != self.generation || ![self sessionCurrent]) return;
        self.loading = NO;
        if (error) {
            BOOL denied = [error.domain isEqualToString:FIRFunctionsErrorDomain] &&
                (error.code == FIRFunctionsErrorCodePermissionDenied || error.code == FIRFunctionsErrorCodeUnauthenticated);
            BOOL stale = [error.domain isEqualToString:FIRFunctionsErrorDomain] &&
                (error.code == FIRFunctionsErrorCodeFailedPrecondition || error.code == FIRFunctionsErrorCodeNotFound);
            if (denied || stale) {
                self.blocked = YES;
                self.selectedChoice = nil;
                self.currentChoice = nil;
                [self.stores removeAllObjects];
                self.nextCursor = nil;
            }
            NSDictionary *details = PPPickupDictionary(error.userInfo[FIRFunctionsErrorDetailsKey]);
            BOOL capacity = self.partnerCompletion && ([PPPickupText(details[@"domainCode"]) isEqualToString:@"DELIVERY_FLEET_LIMIT"] ||
                ([error.domain isEqualToString:FIRFunctionsErrorDomain] && error.code == FIRFunctionsErrorCodeResourceExhausted));
            self.loadError = kLang(denied ? @"ProPickup_Denied" : (capacity ? @"ProDispatch_Capacity" :
                (stale ? @"ProPickup_SelectionInvalid" : @"ProPickup_LoadFailed")));
            [self render];
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.statusLabel);
            return;
        }
        self.loaded = YES;
        if (self.partnerCompletion) {
            [self loadPartnerOptions:data];
            [self render];
            if (UIAccessibilityIsVoiceOverRunning()) {
                UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,
                    self.statusLabel.hidden ? self.routeLabel : self.statusLabel);
            }
            return;
        }
        if (firstPage) {
            NSDictionary *current = PPPickupDictionary(data[@"current"]);
            self.currentChoice = [self choiceWithAddress:current[@"pickupAddress"] branchID:current[@"pickupBranchId"]
                source:PPPickupText(current[@"pickupStoreSource"]) current:YES];
            self.selectedChoice = self.currentChoice;
        }
        NSMutableSet *ids = NSMutableSet.new;
        NSString *currentID = PPPickupText(self.currentChoice[@"branchId"]);
        if (currentID.length) [ids addObject:currentID];
        for (NSDictionary *row in self.stores) [ids addObject:row[@"branchId"]];
        for (id raw in data[@"stores"]) {
            NSDictionary *row = PPPickupDictionary(raw);
            NSDictionary *choice = [self choiceWithAddress:row[@"pickupAddress"] branchID:row[@"branchId"] source:@"" current:NO];
            if (choice && ![ids containsObject:choice[@"branchId"]]) {
                [self.stores addObject:choice];
                [ids addObject:choice[@"branchId"]];
            }
        }
        if (cursor.length) [self.seenCursors addObject:cursor];
        NSString *next = PPPickupText(data[@"nextCursor"]);
        if (next.length > 200 || [next rangeOfString:@"/"].location != NSNotFound || [self.seenCursors containsObject:next]) {
            self.nextCursor = nil;
            self.loadError = kLang(@"ProPickup_LoadFailed");
        } else self.nextCursor = next.length ? next : nil;
        [self render];
    }];
}

#pragma mark - Partner delivery

- (BOOL)partnerRouteAvailable {
    return self.loaded && self.deliveryOptions && !self.loadError.length && !self.loading && !self.blocked &&
        !PPPickupText(self.deliveryOptions[@"availabilityCode"]).length && [self sessionCurrent];
}

- (NSDictionary<NSString *, NSString *> *)deliveryChoiceForStore:(NSDictionary *)store {
    NSDictionary *choice = @{
        @"pickupBranchId": PPPickupText(store[@"branchId"]),
        @"pickupRevision": PPPickupText(store[@"pickupRevision"]),
        @"deliveryRoute": PPPickupText(self.deliveryOptions[@"deliveryRoute"]),
        @"routeRevision": PPPickupText(self.deliveryOptions[@"routeRevision"])
    };
    return [PPFulfillmentManager deliveryCommandIDForUID:self.sessionUID fulfillmentID:self.fulfillment.fulfillmentID
                                                 choice:choice note:@""].length ? choice : nil;
}

- (void)loadPartnerOptions:(NSDictionary *)data {
    self.deliveryOptions = data;
    NSMutableSet<NSString *> *seen = NSMutableSet.new;
    for (id raw in data[@"stores"]) {
        NSDictionary *row = PPPickupDictionary(raw);
        NSDictionary *address = PPPickupDictionary(row[@"pickupAddress"]);
        NSMutableDictionary *choice = [[self choiceWithAddress:address branchID:row[@"branchId"] source:@"" current:NO] mutableCopy];
        NSString *branchID = PPPickupText(choice[@"branchId"]);
        choice[@"pickupRevision"] = PPPickupText(row[@"pickupRevision"]);
        if (!choice || ![self deliveryChoiceForStore:choice] || [seen containsObject:branchID]) {
            self.loadError = kLang(@"ProPickup_LoadFailed");
            self.deliveryOptions = nil;
            self.loaded = NO;
            [self.stores removeAllObjects];
            return;
        }
        [seen addObject:branchID];
        NSDictionary *names = PPPickupDictionary(address[@"branchName"]);
        NSString *code = PPPickupText(row[@"code"]);
        NSMutableArray *parts = [NSMutableArray arrayWithObject:choice[@"name"]];
        if (code.length) [parts addObject:code];
        if ([row[@"isDefault"] isEqual:@YES]) [parts addObject:kLang(@"ProDispatch_Default")];
        choice[@"label"] = [parts componentsJoinedByString:@" · "];
        choice[@"search"] = [@[choice[@"label"], choice[@"address"], PPPickupText(names[@"ar"]), PPPickupText(names[@"en"])]
                             componentsJoinedByString:@" "];
        if ([self partnerRouteAvailable]) [self.stores addObject:choice.copy];
    }
    self.partnerStores = self.stores.copy;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (self.closed || ![self partnerRouteAvailable]) return;
    NSString *query = PPPickupText(searchText);
    [self.stores removeAllObjects];
    for (NSDictionary *row in self.partnerStores) {
        if (!query.length || [row[@"search"] localizedStandardContainsString:query]) [self.stores addObject:row];
    }
    if (self.selectedChoice && ![self.stores containsObject:self.selectedChoice]) self.selectedChoice = nil;
    [self render];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!searchBar.searchTextField.isFirstResponder) return;
        [self.table scrollRectToVisible:[searchBar convertRect:searchBar.bounds toView:self.table] animated:!UIAccessibilityIsReduceMotionEnabled()];
    });
}

- (void)renderPartnerOptions {
    NSString *code = PPPickupText(self.deliveryOptions[@"availabilityCode"]);
    BOOL purePets = [self.deliveryOptions[@"deliveryRoute"] isEqualToString:@"pure_pets"];
    BOOL fleetIssue = [@[@"PARTNER_FLEET_PAUSED", @"PARTNER_NO_AVAILABLE_DRIVER"] containsObject:code];
    BOOL available = [self partnerRouteAvailable];
    BOOL noBranches = available && !self.partnerStores.count;
    self.promptLabel.text = kLang(available && !noBranches ? @"ProDispatch_Title" : @"ProDispatch_Review");
    BOOL selected = available && self.selectedChoice && [self.stores containsObject:self.selectedChoice];
    self.setupRoute = noBranches ? @"branchesManagement" : (fleetIssue ? @"deliveryCompany" : nil);
    self.setupButton.hidden = !self.setupRoute.length || !self.canOpenSetup || !self.openSetup || !self.canOpenSetup(self.setupRoute);
    [self.setupButton setTitle:kLang(noBranches ? @"MarketplaceBranches_Manage" : @"ProDispatch_ManageFleet") forState:UIControlStateNormal];
    self.routeLabel.hidden = !self.deliveryOptions;
    self.hintLabel.hidden = !available || noBranches;
    self.searchBar.hidden = !available || self.partnerStores.count < 2;
    self.routeLabel.text = nil;
    if (self.deliveryOptions) {
        NSMutableArray *names = NSMutableArray.new;
        for (id raw in self.deliveryOptions[@"fleetNames"]) {
            if (PPPickupText(raw).length) [names addObject:PPPickupText(raw)];
        }
        NSUInteger count = [self.deliveryOptions[@"fleetCount"] unsignedIntegerValue];
        if (purePets) self.routeLabel.text = kLang(@"ProDispatch_PurePets");
        else if (count && names.count == count) {
            NSListFormatter *formatter = NSListFormatter.new;
            BOOL rtl = Language.semanticAttributeForCurrentLanguage == UISemanticContentAttributeForceRightToLeft;
            formatter.locale = [NSLocale localeWithLocaleIdentifier:rtl ? @"ar" : @"en"];
            self.routeLabel.text = [NSString stringWithFormat:kLang(@"ProDispatch_FleetNames"), [formatter stringFromItems:names]];
        } else self.routeLabel.text = kLang(@"ProDispatch_Fleet");
        self.hintLabel.text = kLang(purePets ? @"ProDispatch_PurePetsHint" : @"ProDispatch_FleetHint");
    }
    self.pageButton.hidden = self.loading || self.blocked || ![self sessionCurrent] ||
        (!self.loadError.length && !code.length && !noBranches);
    [self.pageButton setTitle:kLang(@"ProPickup_Retry") forState:UIControlStateNormal];
    if (self.loading) self.statusLabel.text = kLang(@"ProDispatch_Loading");
    else if (code.length) {
        NSString *key = @{@"PARTNER_FLEET_PAUSED":@"ProDispatch_Paused", @"PARTNER_NO_AVAILABLE_DRIVER":@"ProDispatch_NoDriver",
                          @"PURE_PETS_DELIVERY_UNAVAILABLE":@"ProDispatch_PurePetsUnavailable"}[code];
        if (fleetIssue && self.setupButton.hidden) {
            key = [code isEqualToString:@"PARTNER_FLEET_PAUSED"] ? @"ProDispatch_PausedContact" : @"ProDispatch_AvailabilityContact";
        }
        self.statusLabel.text = kLang(key ?: @"ProPickup_LoadFailed");
    } else if (noBranches) self.statusLabel.text = kLang(self.setupButton.hidden ? @"ProDispatch_BranchContact" : @"ProDispatch_NoBranches");
    else if (available && !self.stores.count) self.statusLabel.text = kLang(@"ProDispatch_NoMatches");
    self.statusLabel.hidden = !self.statusLabel.text.length;
    NSString *summary = selected ? [NSString stringWithFormat:kLang(@"ProPickup_Chosen"), self.selectedChoice[@"label"]]
                                 : kLang(@"ProPickup_ChooseFirst");
    self.selectionLabel.text = summary;
    self.selectionLabel.numberOfLines = 2;
    self.selectionLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.continueButton.hidden = !available || noBranches;
    self.continueButton.enabled = selected;
    self.continueButton.accessibilityValue = selected
        ? [@[summary, self.selectedChoice[@"address"]] componentsJoinedByString:@", "] : nil;
    self.continueButton.accessibilityHint = kLang(selected ? @"ProDispatch_ConfirmHint" : @"ProPickup_ChooseFirst");
    UIButtonConfiguration *config = self.continueButton.configuration;
    NSString *title = kLang(purePets ? @"ProDispatch_RequestPurePets" : @"ProDispatch_RequestFleet");
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[Styling fontBold:18]]
    }];
    self.continueButton.configuration = config;
}

- (void)openSetupScreen {
    NSString *route = self.setupRoute;
    if (self.closed || self.loading || self.blocked || ![self sessionCurrent] || !route.length ||
        !self.canOpenSetup || !self.canOpenSetup(route) || !self.openSetup) return;
    self.closed = YES;
    self.generation++;
    void (^open)(NSString *) = self.openSetup;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ open(route); }];
}

- (void)render {
    [self.table reloadData];
    self.hintLabel.text = kLang(self.loaded && !self.currentChoice ? @"ProPickup_CurrentUnavailable" : @"ProPickup_Intro");
    self.selectionLabel.text = self.selectedChoice
        ? [NSString stringWithFormat:kLang(@"ProPickup_Chosen"), self.selectedChoice[@"name"]] : kLang(@"ProPickup_ChooseFirst");
    self.continueButton.enabled = self.selectedChoice != nil && !self.loading && !self.blocked && [self sessionCurrent];
    self.statusLabel.text = self.loading ? kLang(@"ProPickup_Loading") : self.loadError;
    if (self.loaded && !self.currentChoice && !self.stores.count && !self.loadError && !self.loading)
        self.statusLabel.text = kLang(self.nextCursor ? @"ProPickup_EmptyPage" : @"ProPickup_Empty");
    self.statusLabel.hidden = !self.statusLabel.text.length;
    self.spinner.hidden = !self.loading;
    if (self.loading) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    self.pageButton.hidden = self.loading || self.blocked || ![self sessionCurrent] || (!self.loadError.length && !self.nextCursor.length);
    [self.pageButton setTitle:kLang(self.loadError.length ? @"ProPickup_Retry" : @"ProPickup_LoadMore") forState:UIControlStateNormal];
    if (self.partnerCompletion) [self renderPartnerOptions];
    [self.view setNeedsLayout];
}

- (void)retryOrLoadMore { [self loadPage:self.loadError.length ? self.failedCursor : self.nextCursor]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (self.currentChoice ? 1 : 0) : self.stores.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) return self.stores.count ? kLang(self.partnerCompletion ? @"ProDispatch_Branches" : @"ProPickup_OtherStores") : nil;
    if (!self.currentChoice) return nil;
    NSString *source = self.currentChoice[@"source"];
    return kLang([source isEqualToString:@"consumer_stock"] ? @"ProPickup_DefaultStore" :
        ([source isEqualToString:@"saved_pickup"] ? @"ProPickup_SavedLocation" : @"ProPickup_CurrentStore"));
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self tableView:tableView titleForHeaderInSection:section];
    if (!title.length) return nil;
    UITableViewHeaderFooterView *header = [tableView dequeueReusableHeaderFooterViewWithIdentifier:@"pickupHeader"];
    if (!header) header = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:@"pickupHeader"];
    UIListContentConfiguration *content = [UIListContentConfiguration groupedHeaderConfiguration];
    content.text = title;
    content.textProperties.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontBold:15]];
    content.textProperties.color = [UIColor ppTextSecondary];
    content.textProperties.numberOfLines = 0;
    content.textProperties.adjustsFontForContentSizeCategory = YES;
    header.contentConfiguration = content;
    header.semanticContentAttribute = self.view.semanticContentAttribute;
    return header;
}
- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        if ([header.contentConfiguration isKindOfClass:[UIListContentConfiguration class]]) {
            UIListContentConfiguration *config = (UIListContentConfiguration *)header.contentConfiguration;
            config.textProperties.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontBold:15]];
            config.textProperties.color = [UIColor ppTextSecondary];
            header.contentConfiguration = config;
        } else {
            header.textLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontBold:15]];
            header.textLabel.textColor = [UIColor ppTextSecondary];
        }
    }
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"pickup"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"pickup"];
    NSDictionary *choice = indexPath.section == 0 ? self.currentChoice : self.stores[indexPath.row];
    BOOL selected = self.selectedChoice == choice;
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.text = choice[@"label"] ?: choice[@"name"];
    content.secondaryText = choice[@"address"];
    content.textProperties.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[Styling fontBold:18]];
    content.secondaryTextProperties.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[Styling fontMedium:16]];
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    content.textProperties.adjustsFontForContentSizeCategory = YES;
    content.secondaryTextProperties.adjustsFontForContentSizeCategory = YES;
    content.textProperties.color = [UIColor ppTextPrimary];
    content.secondaryTextProperties.color = [UIColor ppTextSecondary];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18, 16, 18, 16);
    cell.contentConfiguration = content;
    cell.semanticContentAttribute = self.view.semanticContentAttribute;
    cell.backgroundColor = selected ? [[UIColor ppPrimary] colorWithAlphaComponent:0.08] : [UIColor ppSurface];
    cell.tintColor = [UIColor ppPrimary];
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    cell.accessibilityLabel = [@[content.text, choice[@"address"]] componentsJoinedByString:@", "];
    cell.accessibilityIdentifier = indexPath.section == 0 ? @"fulfillment.pickup.current" : @"fulfillment.pickup.alternative";
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (self.loading || self.blocked || ![self sessionCurrent]) return;
    if (self.partnerCompletion && (![self partnerRouteAvailable] || indexPath.row >= self.stores.count)) return;
    [self.view endEditing:YES];
    self.selectedChoice = indexPath.section == 0 ? self.currentChoice : self.stores[indexPath.row];
    [self render];
    if (self.partnerCompletion) {
        [tableView scrollToRowAtIndexPath:indexPath atScrollPosition:UITableViewScrollPositionNone
                               animated:!UIAccessibilityIsReduceMotionEnabled() && !UIAccessibilityIsVoiceOverRunning()];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.selectionLabel.text);
    }
}
- (void)continueWithStore {
    if (self.closed || self.loading || self.blocked || !self.selectedChoice || ![self sessionCurrent]) return;
    NSString *branch = PPPickupText(self.selectedChoice[@"branchId"]);
    if (self.partnerCompletion) {
        if (![self partnerRouteAvailable] || ![self.stores containsObject:self.selectedChoice]) return;
        NSDictionary *choice = [self deliveryChoiceForStore:self.selectedChoice];
        if (!choice) return;
        void (^completion)(NSDictionary *) = self.partnerCompletion;
        self.closed = YES;
        self.generation++;
        [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ completion(choice); }];
        return;
    }
    void (^completion)(NSString *) = self.completion;
    self.closed = YES;
    self.generation++;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ if (completion) completion(branch.length ? branch : nil); }];
}
- (void)cancel { self.closed = YES; self.generation++; [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) { self.closed = YES; self.generation++; }
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (self.authHandle && self.authHandleOwner) {
        [self.authHandleOwner removeAuthStateDidChangeListener:self.authHandle];
    }
    self.authHandle = nil;
    self.authHandleOwner = nil;
}
@end
