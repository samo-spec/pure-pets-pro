#import "PPFulfillmentDetailViewController.h"
#import "PPDeliveryCompanyService.h"
#import "PPMarketplaceBranchesViewController.h"
#import "PPFulfillmentModel.h"
#import "PPFulfillmentManager.h"
#import "PPFulfillmentPickupStoreViewController.h"
#import "PPFirebaseCompat.h"
#import "PPProSessionCoordinator.h"
@import FirebaseFunctions;
#import "ChatThreadModel.h"
#import "PPUserMessagesViewController.h"
#import "UserModel.h"
#import "UIImageView+WebCache.h"
#import "PPToast.h"
#import "PurePetsPro-Swift.h"
#import <math.h>
#import <CoreFoundation/CoreFoundation.h>

// Presentation only: the controller supplies a canonical phase index and owns disclosure.
static UILabel *PPFulfillmentGrowingLabel(UIFont *font, UIColor *color) {
    UILabel *label = [[UILabel alloc] init];
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:font];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    return label;
}

@interface PPFulfillmentJourneyView : UIView
@property (nonatomic, copy) void (^disclosureRequested)(void);
@property (nonatomic, strong) UIStackView *route;
@property (nonatomic, copy) NSArray<UIView *> *phaseRows;
@property (nonatomic, strong) UIView *currentRow;
@property (nonatomic, strong) UIView *currentNode;
@property (nonatomic, strong) CAShapeLayer *currentRing;
@property (nonatomic, strong) UIButton *disclosureButton;
@property (nonatomic, strong) UILabel *historyHint;
@property (nonatomic, strong) UIViewPropertyAnimator *disclosureAnimator;
@property (nonatomic, strong) UIViewPropertyAnimator *arrivalAnimator;
@property (nonatomic, weak) UIView *layoutHost;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, assign) BOOL disclosureTargetExpanded;
- (instancetype)initWithTitles:(NSArray<NSString *> *)titles currentIndex:(NSInteger)index nextStep:(NSString *)nextStep expanded:(BOOL)expanded;
- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated;
- (void)animateCurrentStage;
- (void)stopAnimations;
@end

@implementation PPFulfillmentJourneyView

- (instancetype)initWithTitles:(NSArray<NSString *> *)titles currentIndex:(NSInteger)index nextStep:(NSString *)nextStep expanded:(BOOL)expanded {
    if ((self = [super initWithFrame:CGRectZero])) {
        _currentIndex = index;
        self.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
        self.translatesAutoresizingMaskIntoConstraints = NO;
        UIStackView *body = [[UIStackView alloc] init];
        body.axis = UILayoutConstraintAxisVertical;
        body.spacing = 12;
        body.semanticContentAttribute = self.semanticContentAttribute;
        body.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:body];
        UILabel *counter = PPFulfillmentGrowingLabel([Styling fontMedium:13], [UIColor ppTextSecondary]);
        counter.text = [NSString localizedStringWithFormat:kLang(@"ProFulfillment_JourneyPhaseIndex"), (long)(index + 1), (long)titles.count];
        [body addArrangedSubview:counter];
        _route = [[UIStackView alloc] init];
        _route.axis = UILayoutConstraintAxisVertical;
        _route.spacing = 0;
        _route.semanticContentAttribute = self.semanticContentAttribute;
        [body addArrangedSubview:_route];
        NSArray<NSString *> *symbols = @[@"bell", @"shippingbox", @"cube.box", @"bicycle", @"creditcard", @"flag.checkered"];
        NSMutableArray<UIView *> *rows = [NSMutableArray array];
        for (NSUInteger i = 0; i < titles.count; i++) {
            BOOL current = (NSInteger)i == index;
            UIView *row = [[UIView alloc] init];
            row.layer.cornerRadius = 18;
            row.layer.cornerCurve = kCACornerCurveContinuous;
            row.backgroundColor = current ? [[UIColor ppPrimary] colorWithAlphaComponent:0.07] : UIColor.clearColor;
            row.isAccessibilityElement = YES;
            row.accessibilityTraits = UIAccessibilityTraitStaticText;
            row.accessibilityLabel = current ? [NSString stringWithFormat:kLang(@"ProFulfillment_JourneyCurrentLabel"), titles[i], nextStep ?: @""] : titles[i];
            row.accessibilityIdentifier = [NSString stringWithFormat:@"fulfillment.phase.%lu", (unsigned long)i];
            UIStackView *line = [[UIStackView alloc] init];
            line.axis = UILayoutConstraintAxisHorizontal;
            line.spacing = 12;
            line.alignment = UIStackViewAlignmentFill;
            line.semanticContentAttribute = self.semanticContentAttribute;
            line.translatesAutoresizingMaskIntoConstraints = NO;
            [row addSubview:line];
            UIView *markerColumn = [[UIView alloc] init];
            [markerColumn.widthAnchor constraintEqualToConstant:44].active = YES;
            [markerColumn.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
            UIView *connector = [[UIView alloc] init];
            connector.backgroundColor = [UIColor ppSurfaceBorder];
            connector.translatesAutoresizingMaskIntoConstraints = NO;
            [markerColumn addSubview:connector];
            UIView *node = [[UIView alloc] init];
            node.translatesAutoresizingMaskIntoConstraints = NO;
            node.isAccessibilityElement = NO;
            [markerColumn addSubview:node];
            UIView *disc = [[UIView alloc] init];
            disc.backgroundColor = current ? [UIColor ppPrimary] : [UIColor ppSecondarySurface];
            disc.layer.cornerRadius = 16;
            disc.translatesAutoresizingMaskIntoConstraints = NO;
            [node addSubview:disc];
            UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbols[MIN(i, symbols.count - 1)]]];
            icon.tintColor = current ? UIColor.whiteColor : [UIColor ppTextSecondary];
            icon.contentMode = UIViewContentModeScaleAspectFit;
            icon.translatesAutoresizingMaskIntoConstraints = NO;
            icon.isAccessibilityElement = NO;
            [disc addSubview:icon];
            [NSLayoutConstraint activateConstraints:@[
                [node.widthAnchor constraintEqualToConstant:44], [node.heightAnchor constraintEqualToConstant:44],
                [node.centerXAnchor constraintEqualToAnchor:markerColumn.centerXAnchor], [node.centerYAnchor constraintEqualToAnchor:markerColumn.centerYAnchor],
                [disc.widthAnchor constraintEqualToConstant:32], [disc.heightAnchor constraintEqualToConstant:32],
                [disc.centerXAnchor constraintEqualToAnchor:node.centerXAnchor], [disc.centerYAnchor constraintEqualToAnchor:node.centerYAnchor],
                [icon.widthAnchor constraintEqualToConstant:16], [icon.heightAnchor constraintEqualToConstant:16],
                [icon.centerXAnchor constraintEqualToAnchor:disc.centerXAnchor], [icon.centerYAnchor constraintEqualToAnchor:disc.centerYAnchor],
                [connector.widthAnchor constraintEqualToConstant:1.5], [connector.centerXAnchor constraintEqualToAnchor:markerColumn.centerXAnchor],
                [connector.topAnchor constraintEqualToAnchor:(i == 0 ? markerColumn.centerYAnchor : markerColumn.topAnchor)],
                [connector.bottomAnchor constraintEqualToAnchor:(i == titles.count - 1 ? markerColumn.centerYAnchor : markerColumn.bottomAnchor)],
            ]];
            [line addArrangedSubview:markerColumn];
            UIStackView *words = [[UIStackView alloc] init];
            words.axis = UILayoutConstraintAxisVertical;
            words.spacing = 5;
            words.layoutMargins = UIEdgeInsetsMake(12, 0, 12, 0);
            words.layoutMarginsRelativeArrangement = YES;
            UILabel *title = PPFulfillmentGrowingLabel(current ? [Styling fontBold:20] : [Styling fontMedium:16], current ? [UIColor ppTextPrimary] : [UIColor ppTextSecondary]);
            title.text = titles[i];
            [words addArrangedSubview:title];
            if (current) {
                UILabel *detail = PPFulfillmentGrowingLabel([Styling fontRegular:14], [UIColor ppTextSecondary]);
                detail.text = nextStep;
                [words addArrangedSubview:detail];
                self.currentRow = row;
                self.currentNode = node;
                self.currentRing = [CAShapeLayer layer];
                self.currentRing.fillColor = UIColor.clearColor.CGColor;
                self.currentRing.strokeColor = [UIColor ppPrimary].CGColor;
                self.currentRing.lineWidth = 1.5;
                self.currentRing.strokeEnd = 1;
                [node.layer addSublayer:self.currentRing];
            }
            [line addArrangedSubview:words];
            [NSLayoutConstraint activateConstraints:@[
                [line.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:8],
                [line.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
                [line.topAnchor constraintEqualToAnchor:row.topAnchor], [line.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            ]];
            [self.route addArrangedSubview:row];
            [rows addObject:row];
        }
        self.phaseRows = rows.copy;
        self.disclosureButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.disclosureButton.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[Styling fontBold:15]];
        self.disclosureButton.titleLabel.adjustsFontForContentSizeCategory = YES;
        self.disclosureButton.titleLabel.numberOfLines = 0;
        self.disclosureButton.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.disclosureButton.semanticContentAttribute = self.semanticContentAttribute;
        self.disclosureButton.contentEdgeInsets = UIEdgeInsetsMake(12, 14, 12, 14);
        self.disclosureButton.layer.cornerRadius = 14;
        self.disclosureButton.backgroundColor = [UIColor ppSecondarySurface];
        [self.disclosureButton setTitleColor:[UIColor ppTextPrimary] forState:UIControlStateNormal];
        [self.disclosureButton.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        self.disclosureButton.accessibilityIdentifier = @"fulfillment.phaseDisclosure";
        [self.disclosureButton addTarget:self action:@selector(disclosureTapped:) forControlEvents:UIControlEventTouchUpInside];
        [body addArrangedSubview:self.disclosureButton];
        self.historyHint = PPFulfillmentGrowingLabel([Styling fontRegular:13], [UIColor ppTextSecondary]);
        self.historyHint.text = kLang(@"ProFulfillment_JourneyHistoryHint");
        [body addArrangedSubview:self.historyHint];
        [NSLayoutConstraint activateConstraints:@[
            [body.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [body.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [body.topAnchor constraintEqualToAnchor:self.topAnchor], [body.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];
        [self setExpanded:expanded animated:NO];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.currentRing.frame = self.currentNode.bounds;
    self.currentRing.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(self.currentNode.bounds, 1.5, 1.5)].CGPath;
}

- (void)disclosureTapped:(UIButton *)sender { if (self.disclosureRequested) self.disclosureRequested(); }

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    BOOL canAnimate = animated && self.window && !UIAccessibilityIsReduceMotionEnabled();
    if (canAnimate && self.disclosureAnimator.state == UIViewAnimatingStateActive) {
        self.expanded = expanded;
        [self updateDisclosureTitle];
        self.disclosureAnimator.reversed = expanded != self.disclosureTargetExpanded;
        return;
    }
    [self stopAnimations];
    self.expanded = expanded;
    [self updateDisclosureTitle];
    __weak UIView *layoutHost = self.layoutHost ?: self.superview;
    [layoutHost layoutIfNeeded];
    __weak typeof(self) weakSelf = self;
    void (^updates)(void) = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self applyDisclosureVisibility];
        [layoutHost layoutIfNeeded];
    };
    if (!canAnimate) { updates(); return; }
    self.disclosureTargetExpanded = expanded;
    self.disclosureAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.18 curve:UIViewAnimationCurveEaseInOut animations:updates];
    [self.disclosureAnimator addCompletion:^(UIViewAnimatingPosition position) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.disclosureAnimator = nil;
        [self settleDisclosureLayout];
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.disclosureButton);
    }];
    [self.disclosureAnimator startAnimation];
}

- (void)updateDisclosureTitle {
    [self.disclosureButton setTitle:kLang(self.expanded ? @"ProFulfillment_JourneyCollapse" : @"ProFulfillment_JourneyExpand") forState:UIControlStateNormal];
    self.disclosureButton.accessibilityValue = kLang(self.expanded ? @"ProFulfillment_Expanded" : @"ProFulfillment_Collapsed");
}

- (void)applyDisclosureVisibility {
    NSInteger first = MAX(0, MIN(self.currentIndex - 1, (NSInteger)self.phaseRows.count - 3));
    for (NSUInteger i = 0; i < self.phaseRows.count; i++) self.phaseRows[i].hidden = !self.expanded && ((NSInteger)i < first || (NSInteger)i >= first + 3);
    self.historyHint.hidden = !self.expanded;
}

- (void)settleDisclosureLayout {
    [UIView performWithoutAnimation:^{
        [self applyDisclosureVisibility];
        [self updateDisclosureTitle];
        [(self.layoutHost ?: self.superview) layoutIfNeeded];
    }];
}

- (void)animateCurrentStage {
    [self stopAnimations];
    if (!self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    [self layoutIfNeeded];
    self.currentRow.alpha = 0.45;
    self.currentRow.transform = CGAffineTransformMakeTranslation(0, 5);
    __weak typeof(self) weakSelf = self;
    self.arrivalAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.20 curve:UIViewAnimationCurveEaseOut animations:^{
        weakSelf.currentRow.alpha = 1;
        weakSelf.currentRow.transform = CGAffineTransformIdentity;
    }];
    [self.arrivalAnimator startAnimation];
    CABasicAnimation *trace = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    trace.fromValue = @0; trace.toValue = @1; trace.duration = 0.20;
    trace.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [self.currentRing addAnimation:trace forKey:@"pp.fulfillment.currentTrace"];
}

- (void)stopAnimations {
    [self.disclosureAnimator stopAnimation:YES]; self.disclosureAnimator = nil;
    [self.arrivalAnimator stopAnimation:YES]; self.arrivalAnimator = nil;
    [self.currentRing removeAnimationForKey:@"pp.fulfillment.currentTrace"];
    [self.currentRow.layer removeAllAnimations];
    self.currentRow.alpha = 1;
    self.currentRow.transform = CGAffineTransformIdentity;
    [self settleDisclosureLayout];
}

- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window) [self stopAnimations]; }
@end



@interface PPFulfillmentDetailViewController ()

@property (nonatomic, strong) PPFulfillmentModel *model;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIView *eventsContainer;
@property (nonatomic, strong) UIView *actionBar;

@property (nonatomic, strong) id<FIRListenerRegistration> eventsListener;
@property (nonatomic, strong) id<FIRListenerRegistration> fulfillmentListener;
@property (nonatomic, assign) NSUInteger fulfillmentListenerGeneration;
@property (nonatomic, assign) NSUInteger eventsListenerGeneration;
@property (nonatomic, copy) NSString *listenerUID;
@property (nonatomic, assign) BOOL hasLiveFulfillmentState;
@property (nonatomic, strong) NSLayoutConstraint *scrollBottomConstraint;
@property (nonatomic, strong) PPFulfillmentJourneyView *journeyView;
@property (nonatomic, copy) NSString *lastPresentedJourneyStatus;
@property (nonatomic, assign) BOOL phasesExpanded;
@property (nonatomic, assign) BOOL itemsExpanded;
@property (nonatomic, assign) BOOL technicalIDsExpanded;
@property (nonatomic, assign) BOOL mayDisplayDossier;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *catalogItemMetaCache;
@property (nonatomic, strong) NSMutableSet<NSString *> *catalogItemFetchingIDs;
@property (nonatomic, strong) PPProSlideActionDockView *slideActionDock;
@property (nonatomic, strong) CAGradientLayer *actionBarFadeLayer;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentEvents;
@property (nonatomic, assign) BOOL eventsLoaded;
@property (nonatomic, assign) BOOL eventsFromCache;
@property (nonatomic, strong) NSError *eventsError;
@property (nonatomic, copy) NSString *liveMessage;
@property (nonatomic, copy) NSString *operationMessage;
@property (nonatomic) BOOL deliveryRequestRejected;
@property (nonatomic, copy) NSString *pendingAction;
@property (nonatomic, copy) NSString *pendingFromStatus;
@property (nonatomic, copy) NSString *pendingTargetStatus;
@property (nonatomic, copy) NSString *pendingNote;
@property (nonatomic, copy) NSString *pendingUID;
@property (nonatomic, copy) NSString *pendingPickupBranchID;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *pendingDeliveryChoice;
@property (nonatomic, weak) UINavigationController *partnerDeliverySheet;
@property (nonatomic, copy) NSString *pendingDriverUID;
@property (nonatomic, assign) BOOL submitting;
@property (nonatomic, assign) BOOL commandAccepted;
@property (nonatomic, assign) NSUInteger operationGeneration;
@property (nonatomic, assign) BOOL reviewRequiresNote;
@property (nonatomic, strong) FIRAuthStateDidChangeListenerHandle authListener;
@property (nonatomic, strong) FIRAuth *authListenerOwner;
@property (nonatomic, weak) PPProRootTabBarController *pp_rootTabBarController;
- (void)observeFulfillment;
- (void)refreshActionBarFromLiveFulfillment;
- (BOOL)observedPendingTarget:(PPFulfillmentModel *)model;
- (void)removeActionBar;
- (BOOL)confirmAction:(NSString *)action;
- (BOOL)confirmAction:(NSString *)action
       pickupBranchID:(NSString *)pickupBranchID
pickupSelectionResolved:(BOOL)pickupSelectionResolved;
- (BOOL)submitFulfillmentAction:(NSString *)action
                     fromStatus:(NSString *)source
                   targetStatus:(NSString *)target
                  fulfillmentID:(NSString *)fulfillmentID
                            uid:(NSString *)uid
                       official:(BOOL)official
                 pickupBranchID:(NSString *)pickupBranchID
                           note:(NSString *)rawNote;
- (void)performCanonicalFulfillmentAction:(NSString *)action
                                     note:(NSString *)note
                               completion:(void (^)(BOOL success, NSString *message, NSError *error))completion;
- (BOOL)isFulfillmentV1ParentOrderData:(NSDictionary *)orderData;
- (void)finishSuccessfulFulfillmentAction;
- (void)finishObservedFulfillmentAction;
@end

@implementation PPFulfillmentDetailViewController

- (instancetype)initWithModel:(PPFulfillmentModel *)model {
    if (self = [super init]) {
        _model = model;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.currentEvents = @[];
    self.catalogItemMetaCache = [NSMutableDictionary dictionary];
    self.catalogItemFetchingIDs = [NSMutableSet set];
    self.mayDisplayDossier = [self isOwnedModel:self.model uid:[PPProSessionCoordinator.shared activeUID] ?: @""];
    self.liveMessage = kLang(@"ProFulfillment_CheckingOrder");
    [self buildScrollView];
    [self renderDossier];
    [self observeFulfillment];
    [self observeEvents];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(journeyMotionPreferenceChanged:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stopJourneyMotion:) name:UIApplicationWillResignActiveNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stopJourneyMotion:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(resumeJourneyMotion:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fulfillmentSessionSuspended:)
                                               name:PPProSessionDidSuspendNotification object:nil];
    FIRAuth *activeAuth = [PPProSessionCoordinator.shared activeAuth];
    NSString *entryUID = activeAuth.currentUser.uid ?: @"";
    __weak typeof(self) weakSelf = self;
    self.authListenerOwner = activeAuth;
    if (activeAuth) {
        self.authListener = [activeAuth addAuthStateDidChangeListener:^(FIRAuth *auth, FIRUser *user) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || [entryUID isEqualToString:user.uid ?: @""]) return;
            [self clearFulfillmentForSessionChange];
        }];
    }
}

- (void)fulfillmentSessionSuspended:(NSNotification *)notification {
    [self clearFulfillmentForSessionChange];
}

- (void)dismissStaleDeliverySheet {
    UINavigationController *sheet = self.partnerDeliverySheet;
    if (!sheet || sheet.isBeingDismissed) return;
    self.partnerDeliverySheet = nil;
    if (sheet.presentingViewController) [sheet dismissViewControllerAnimated:NO completion:nil];
}

- (void)clearFulfillmentForSessionChange {
    self.operationGeneration++;
    self.submitting = NO;
    self.hasLiveFulfillmentState = NO;
    self.mayDisplayDossier = NO;
    self.operationMessage = nil;
    self.deliveryRequestRejected = NO;
    [self.catalogItemMetaCache removeAllObjects];
    [self.catalogItemFetchingIDs removeAllObjects];
    [self clearPendingIntent];
    [self.fulfillmentListener remove];
    [self.eventsListener remove];
    self.fulfillmentListenerGeneration++;
    self.eventsListenerGeneration++;
    [self.stack.arrangedSubviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    self.currentEvents = @[];
    self.eventsContainer = nil;
    [self.journeyView stopAnimations];
    self.journeyView = nil;
    self.lastPresentedJourneyStatus = nil;
    self.liveMessage = kLang(@"ProFulfillment_OrderUnavailable");
    [self dismissStaleDeliverySheet];
    [self refreshActionBarFromLiveFulfillment];
}

- (PPProRootTabBarController *)pp_resolveRootTabBarController {
    if ([self.tabBarController isKindOfClass:[PPProRootTabBarController class]]) {
        return (PPProRootTabBarController *)self.tabBarController;
    }
    if ([self.navigationController.tabBarController isKindOfClass:[PPProRootTabBarController class]]) {
        return (PPProRootTabBarController *)self.navigationController.tabBarController;
    }
    UIViewController *root = self.view.window.rootViewController;
    if ([root isKindOfClass:[PPProRootTabBarController class]]) {
        return (PPProRootTabBarController *)root;
    }
    return self.pp_rootTabBarController;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:nil title:kLang(@"Fulfillment_DetailTitle") showBack:YES];
    if (self.isMovingToParentViewController) {
        PPProRootTabBarController *rootTabBar = [self pp_resolveRootTabBarController];
        self.pp_rootTabBarController = rootTabBar;
        [rootTabBar animateCustomDockHiddenForPushOfController:self
                                                      animated:animated
                                alongsideTransitionCoordinator:self.transitionCoordinator];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self animateJourneyIfNeeded];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController) {
        PPProRootTabBarController *rootTabBar = [self pp_resolveRootTabBarController];
        [rootTabBar animateCustomDockVisibleForPopOfController:self
                                                      animated:animated
                                alongsideTransitionCoordinator:self.transitionCoordinator];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.journeyView stopAnimations];
    if (!self.navigationController) {
        [self.pp_rootTabBarController finishCustomDockTransitionForController:self];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.actionBarFadeLayer && self.actionBar) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.actionBarFadeLayer.frame = self.actionBar.bounds;
        [CATransaction commit];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!self.isViewLoaded) return;
    [self renderDossier];
}

- (void)renderDossier {
    CGPoint offset = self.scrollView.contentOffset;
    [self.journeyView stopAnimations];
    self.journeyView = nil;
    for (UIView *view in self.stack.arrangedSubviews.copy) {
        [self.stack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    if (!self.mayDisplayDossier) { [self refreshActionBarFromLiveFulfillment]; return; }
    [self buildHeroSection];
    [self buildUnifiedFinancialAndContextSection];
    [self buildEventsSection];
    [self renderEvents:self.currentEvents ?: @[]];
    [self refreshActionBarFromLiveFulfillment];
    [self.view layoutIfNeeded];
    CGFloat maximum = MAX(-self.scrollView.adjustedContentInset.top, self.scrollView.contentSize.height - self.scrollView.bounds.size.height + self.scrollView.adjustedContentInset.bottom);
    self.scrollView.contentOffset = CGPointMake(offset.x, MIN(MAX(offset.y, -self.scrollView.adjustedContentInset.top), maximum));
    [self animateJourneyIfNeeded];
}

#pragma mark - View Building

- (void)buildScrollView {
    _scrollView = [[UIScrollView alloc] init];
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scrollView];

    _stack = [[UIStackView alloc] init];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 16;
    _stack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scrollView addSubview:_stack];

    self.scrollBottomConstraint = [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        self.scrollBottomConstraint,

        [_stack.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [_stack.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [_stack.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:14],
        [_stack.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-28],
        [_stack.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)buildHeroSection {
    UIView *surface = [self sectionSurface];
    UIStackView *content = [self verticalStackWithSpacing:16];
    [surface addSubview:content];

    BOOL accessibleSize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);

    // 1. Top Order Identity & Live Status Header
    UIStackView *headerRow = [[UIStackView alloc] init];
    headerRow.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    headerRow.spacing = 10;
    headerRow.alignment = accessibleSize ? UIStackViewAlignmentLeading : UIStackViewAlignmentTop;
    headerRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIStackView *titleStack = [self verticalStackWithSpacing:3];
    [titleStack setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *reference = [self labelWithFont:[Styling fontBold:19] color:[UIColor ppTextPrimary] lines:0];
    reference.text = [self primaryOrderTitle];
    reference.lineBreakMode = NSLineBreakByWordWrapping;
    reference.accessibilityTraits = UIAccessibilityTraitHeader;
    [reference setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [reference setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [titleStack addArrangedSubview:reference];

    NSString *manifestSummary = [self manifestSummarySubtitle];
    if (manifestSummary.length > 0) {
        UILabel *summaryLabel = [self labelWithFont:[Styling fontMedium:13] color:[UIColor ppTextSecondary] lines:0];
        summaryLabel.text = manifestSummary;
        [titleStack addArrangedSubview:summaryLabel];
    }
    [headerRow addArrangedSubview:titleStack];

    UIStackView *statusCapsule = [[UIStackView alloc] init];
    statusCapsule.axis = UILayoutConstraintAxisHorizontal;
    statusCapsule.alignment = UIStackViewAlignmentCenter;
    statusCapsule.spacing = 6;
    statusCapsule.layoutMargins = UIEdgeInsetsMake(6, 11, 6, 11);
    statusCapsule.layoutMarginsRelativeArrangement = YES;
    statusCapsule.backgroundColor = [self.model.statusColor colorWithAlphaComponent:0.12];
    statusCapsule.layer.cornerRadius = 12;
    statusCapsule.layer.cornerCurve = kCACornerCurveContinuous;
    statusCapsule.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [statusCapsule setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statusCapsule setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIView *statusDot = [[UIView alloc] init];
    statusDot.backgroundColor = self.model.statusColor;
    statusDot.layer.cornerRadius = 4;
    statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    [statusDot.widthAnchor constraintEqualToConstant:8].active = YES;
    [statusDot.heightAnchor constraintEqualToConstant:8].active = YES;
    statusDot.isAccessibilityElement = NO;
    [statusCapsule addArrangedSubview:statusDot];

    UILabel *status = [self labelWithFont:[Styling fontBold:13.5] color:[UIColor ppTextPrimary] lines:1];
    status.numberOfLines = accessibleSize ? 0 : 1;
    status.text = self.model.statusDisplayName;
    status.accessibilityIdentifier = @"fulfillment.exactStatus";
    [status setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [status setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statusCapsule addArrangedSubview:status];
    [headerRow addArrangedSubview:statusCapsule];
    [content addArrangedSubview:headerRow];

    // 2. Merged & Redesigned Order Items Manifest inside First Section
    [content addArrangedSubview:[self hairlineDivider]];
    [content addArrangedSubview:[self buildEmbeddedItemsManifest]];

    // 3. Fulfillment Journey Rail inside First Section
    [content addArrangedSubview:[self hairlineDivider]];
    NSInteger current = self.model.lifecycleStageIndex;
    if (current == NSNotFound) {
        UILabel *exception = [self labelWithFont:[Styling fontMedium:15] color:[UIColor ppTextSecondary] lines:0];
        exception.text = kLang(self.model.isTerminal ? @"ProFulfillment_JourneyExceptionHint" : @"ProFulfillment_UnknownState");
        [content addArrangedSubview:exception];
    } else {
        NSArray *keys = @[@"ProFulfillment_PhaseNew", @"ProFulfillment_PhasePreparation", @"ProFulfillment_PhaseReady", @"ProFulfillment_PhaseTransit", @"ProFulfillment_PhaseDelivered", @"ProFulfillment_PhaseCompleted"];
        NSMutableArray<NSString *> *titles = [NSMutableArray array];
        for (NSString *key in keys) [titles addObject:kLang(key)];
        NSString *nextStep = self.model.requiresProviderAction
            ? [NSString stringWithFormat:kLang(@"ProFulfillment_NextAction"), self.model.nextActionForStatus]
            : self.model.waitingDescription;
        self.journeyView = [[PPFulfillmentJourneyView alloc] initWithTitles:titles currentIndex:current nextStep:nextStep expanded:self.phasesExpanded];
        self.journeyView.layoutHost = self.scrollView;
        __weak typeof(self) weakSelf = self;
        self.journeyView.disclosureRequested = ^{ [weakSelf togglePhases:nil]; };
        [content addArrangedSubview:self.journeyView];
        if ([self.model.ownerType isEqualToString:@"partner"] && self.model.deliveryRoute.length &&
            self.model.pickupSummary.length && !self.model.isTerminal) {
            [content addArrangedSubview:[self hairlineDivider]];
            UILabel *pickup = PPFulfillmentGrowingLabel([Styling fontMedium:16], [UIColor ppTextPrimary]);
            pickup.text = [NSString stringWithFormat:kLang(@"ProPickup_Chosen"), self.model.pickupSummary];
            pickup.accessibilityIdentifier = @"fulfillment.delivery.pickup";
            [content addArrangedSubview:pickup];
            if ([self.model.status isEqualToString:@"delivery_requested"] &&
                [self.model.deliveryOfferStatus isEqualToString:@"unconfirmed"]) {
                UILabel *notice = PPFulfillmentGrowingLabel([Styling fontMedium:15], [UIColor ppTextSecondary]);
                notice.text = kLang(@"ProDispatch_AlertUnconfirmed");
                notice.accessibilityIdentifier = @"fulfillment.delivery.alertUnconfirmed";
                [content addArrangedSubview:notice];
            }
        }
    }
    [self pinContent:content toSurface:surface];
    [self.stack addArrangedSubview:surface];
}

- (UIView *)buildEmbeddedItemsManifest {
    UIStackView *manifest = [self verticalStackWithSpacing:14];
    UIStackView *heading = [[UIStackView alloc] init];
    heading.axis = UILayoutConstraintAxisHorizontal;
    heading.alignment = UIStackViewAlignmentCenter;
    heading.spacing = 10;
    heading.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UILabel *title = [self sectionTitle:kLang(@"ProFulfillment_ManifestTitle")];
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [title setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [heading addArrangedSubview:title];

    UIView *headingSpacer = [[UIView alloc] init];
    [headingSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
    [headingSpacer setContentCompressionResistancePriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
    [heading addArrangedSubview:headingSpacer];

    UIStackView *countPill = [[UIStackView alloc] init];
    countPill.layoutMargins = UIEdgeInsetsMake(4, 10, 4, 10);
    countPill.layoutMarginsRelativeArrangement = YES;
    countPill.backgroundColor = [UIColor ppSecondarySurface];
    countPill.layer.cornerRadius = 10;
    countPill.layer.cornerCurve = kCACornerCurveContinuous;
    [countPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [countPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *count = [self labelWithFont:[Styling fontBold:13] color:[UIColor ppTextSecondary] lines:1];
    count.numberOfLines = 1;
    count.text = [[self manifestNumberFormatter] stringFromNumber:@(self.model.items.count)];
    count.accessibilityLabel = [NSString localizedStringWithFormat:kLang(@"ProFulfillment_ManifestCount"), (long)self.model.items.count];
    [count setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [count setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [countPill addArrangedSubview:count];
    [heading addArrangedSubview:countPill];
    [manifest addArrangedSubview:heading];

    if (self.model.items.count == 0) {
        UIView *emptyBox = [[UIView alloc] init];
        emptyBox.backgroundColor = [UIColor ppSecondarySurface];
        emptyBox.layer.cornerRadius = 14;
        emptyBox.layer.cornerCurve = kCACornerCurveContinuous;
        UIStackView *emptyRow = [[UIStackView alloc] init];
        emptyRow.axis = UILayoutConstraintAxisHorizontal;
        emptyRow.alignment = UIStackViewAlignmentCenter;
        emptyRow.spacing = 10;
        emptyRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
        emptyRow.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageView *emptyIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bag.badge.minus"]];
        emptyIcon.tintColor = [UIColor ppTextSecondary];
        emptyIcon.contentMode = UIViewContentModeScaleAspectFit;
        [emptyIcon.widthAnchor constraintEqualToConstant:20].active = YES;
        [emptyIcon.heightAnchor constraintEqualToConstant:20].active = YES;
        emptyIcon.isAccessibilityElement = NO;
        UILabel *empty = [self labelWithFont:[Styling fontRegular:14] color:[UIColor ppTextSecondary] lines:0];
        empty.text = kLang(@"Fulfillment_NoItems");
        [emptyRow addArrangedSubview:emptyIcon];
        [emptyRow addArrangedSubview:empty];
        [emptyBox addSubview:emptyRow];
        [NSLayoutConstraint activateConstraints:@[
            [emptyRow.leadingAnchor constraintEqualToAnchor:emptyBox.leadingAnchor constant:12],
            [emptyRow.trailingAnchor constraintEqualToAnchor:emptyBox.trailingAnchor constant:-12],
            [emptyRow.topAnchor constraintEqualToAnchor:emptyBox.topAnchor constant:12],
            [emptyRow.bottomAnchor constraintEqualToAnchor:emptyBox.bottomAnchor constant:-12],
        ]];
        [manifest addArrangedSubview:emptyBox];
    } else {
        NSInteger maxCollapsed = 3;
        NSInteger visibleCount = (self.itemsExpanded || (NSInteger)self.model.items.count <= maxCollapsed)
            ? (NSInteger)self.model.items.count
            : maxCollapsed;
        for (NSInteger i = 0; i < visibleCount; i++) {
            if (i > 0) {
                [manifest addArrangedSubview:[self hairlineDivider]];
            }
            [manifest addArrangedSubview:[self itemRow:PPSafeDict(self.model.items[i]) index:i]];
        }
        if ((NSInteger)self.model.items.count > maxCollapsed) {
            NSString *toggleTitle = self.itemsExpanded
                ? kLang(@"ProFulfillment_ItemsShowLess")
                : [NSString localizedStringWithFormat:kLang(@"ProFulfillment_ItemsShowAll"), (long)self.model.items.count];
            UIButton *toggleButton = [self recoveryButton:toggleTitle selector:@selector(toggleItemsExpanded:)];
            toggleButton.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontBold:14]];
            [toggleButton setTitleColor:[UIColor ppPrimary] forState:UIControlStateNormal];
            toggleButton.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.08];
            toggleButton.accessibilityIdentifier = @"fulfillment.itemsDisclosure";
            [manifest addArrangedSubview:toggleButton];
        }
    }
    return manifest;
}

- (void)toggleItemsExpanded:(UIButton *)sender {
    self.itemsExpanded = !self.itemsExpanded;
    [self renderDossier];
}

- (NSString *)manifestSummarySubtitle {
    NSInteger lineCount = (NSInteger)self.model.items.count;
    if (lineCount <= 0) return @"";
    double totalUnits = 0;
    BOOL hasAllQuantities = YES;
    for (id raw in self.model.items) {
        NSDictionary *item = PPSafeDict(raw);
        NSNumber *q = [self manifestNumber:item[@"quantity"]];
        if (q.doubleValue <= 0) q = [self manifestNumber:item[@"qty"]];
        if (q.doubleValue > 0) totalUnits += q.doubleValue;
        else hasAllQuantities = NO;
    }
    NSString *linesText = (lineCount == 1)
        ? kLang(@"ProFulfillment_ItemCountSingle")
        : [NSString localizedStringWithFormat:kLang(@"ProFulfillment_ItemCount"), (long)lineCount];
    if (hasAllQuantities && totalUnits > 0 && fabs(totalUnits - (double)lineCount) > 0.001) {
        NSString *unitsText = [NSString localizedStringWithFormat:kLang(@"ProFulfillment_TotalUnitsCount"), [[self manifestNumberFormatter] stringFromNumber:@(totalUnits)]];
        return [NSString stringWithFormat:@"%@ · %@", linesText, unitsText];
    }
    return linesText;
}

- (void)togglePhases:(UIButton *)sender {
    self.phasesExpanded = !self.phasesExpanded;
    [self.journeyView setExpanded:self.phasesExpanded animated:YES];
}

- (void)animateJourneyIfNeeded {
    if (!self.journeyView || !self.hasLiveFulfillmentState || !self.mayDisplayDossier || !self.view.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    BOOL changed = ![self.lastPresentedJourneyStatus isEqualToString:self.model.status];
    self.lastPresentedJourneyStatus = self.model.status;
    if (changed && !UIAccessibilityIsReduceMotionEnabled()) [self.journeyView animateCurrentStage];
}

- (void)journeyMotionPreferenceChanged:(NSNotification *)notification {
    [self.journeyView stopAnimations];
    // Current marker, labels and disclosure state carry the complete meaning without motion.
}

- (void)stopJourneyMotion:(NSNotification *)notification { [self.journeyView stopAnimations]; }
- (void)resumeJourneyMotion:(NSNotification *)notification { [self animateJourneyIfNeeded]; }

- (void)buildUnifiedFinancialAndContextSection {
    UIView *surface = [self sectionSurface];
    UIStackView *content = [self verticalStackWithSpacing:14];
    [surface addSubview:content];

    BOOL accessibleSize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);

    // Header Row: Unified Amounts & Context Title + Currency Pill
    UIStackView *heading = [[UIStackView alloc] init];
    heading.axis = UILayoutConstraintAxisHorizontal;
    heading.alignment = UIStackViewAlignmentCenter;
    heading.spacing = 10;
    heading.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    UILabel *sectionHeading = [self sectionTitle:kLang(@"ProFulfillment_SummaryAndContext")];
    sectionHeading.accessibilityTraits = UIAccessibilityTraitHeader;
    [sectionHeading setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [heading addArrangedSubview:sectionHeading];
    if (self.model.currency.length > 0) {
        UIView *currencySpacer = [[UIView alloc] init];
        [currencySpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
        [currencySpacer setContentCompressionResistancePriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
        [heading addArrangedSubview:currencySpacer];

        UIStackView *currencyPill = [[UIStackView alloc] init];
        currencyPill.layoutMargins = UIEdgeInsetsMake(4, 10, 4, 10);
        currencyPill.layoutMarginsRelativeArrangement = YES;
        currencyPill.backgroundColor = [UIColor ppSecondarySurface];
        currencyPill.layer.cornerRadius = 10;
        currencyPill.layer.cornerCurve = kCACornerCurveContinuous;
        [currencyPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [currencyPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        UILabel *curLabel = [self labelWithFont:[Styling fontBold:12] color:[UIColor ppTextSecondary] lines:1];
        curLabel.numberOfLines = 1;
        curLabel.text = self.model.currency;
        curLabel.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        [curLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [curLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [currencyPill addArrangedSubview:curLabel];
        [heading addArrangedSubview:currencyPill];
    }
    [content addArrangedSubview:heading];

    // Part A: Financial Breakdown
    if (self.model.hasMoneyProjection) {
        // Provider Net Spotlight Tile
        UIView *netTile = [[UIView alloc] init];
        netTile.backgroundColor = [UIColor ppSecondarySurface];
        netTile.layer.cornerRadius = 16;
        netTile.layer.cornerCurve = kCACornerCurveContinuous;
        netTile.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        netTile.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;

        UIStackView *netRow = [[UIStackView alloc] init];
        netRow.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        netRow.alignment = accessibleSize ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
        netRow.spacing = 8;
        netRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
        netRow.translatesAutoresizingMaskIntoConstraints = NO;

        UILabel *netTitle = [self labelWithFont:[Styling fontBold:14] color:[UIColor ppTextSecondary] lines:0];
        netTitle.text = kLang(@"Fulfillment_ProviderNet");
        [netRow addArrangedSubview:netTitle];

        UILabel *netValue = [self labelWithFont:[Styling fontBold:22] color:[UIColor ppPrimary] lines:0];
        netValue.text = [self moneyString:self.model.providerNet];
        netValue.textAlignment = accessibleSize ? Language.alignmentForCurrentLanguage : (Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight);
        [netValue setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [netValue setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [netRow addArrangedSubview:netValue];

        [netTile addSubview:netRow];
        [NSLayoutConstraint activateConstraints:@[
            [netRow.leadingAnchor constraintEqualToAnchor:netTile.leadingAnchor constant:14],
            [netRow.trailingAnchor constraintEqualToAnchor:netTile.trailingAnchor constant:-14],
            [netRow.topAnchor constraintEqualToAnchor:netTile.topAnchor constant:12],
            [netRow.bottomAnchor constraintEqualToAnchor:netTile.bottomAnchor constant:-12],
        ]];
        [content addArrangedSubview:netTile];

        UIStackView *ledger = [self verticalStackWithSpacing:10];
        [ledger addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"Fulfillment_Subtotal") value:[self moneyString:self.model.subtotal] muted:NO]];
        [ledger addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"Fulfillment_PlatformCommission") value:[self moneyString:self.model.platformCommission] muted:NO]];
        // The order-level charge is independent of the provider payout projection.
        // Show it even when provider money is unavailable; never add it to net.
        NSString *deliveryFeeText = self.model.recordedOrderDeliveryFee
            ? [self moneyString:self.model.recordedOrderDeliveryFee.doubleValue]
            : kLang(@"ProFulfillment_RecordedFeeUnavailable");
        [ledger addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_OrderDeliveryFee") value:deliveryFeeText muted:YES]];
        [content addArrangedSubview:ledger];
    } else {
        NSString *deliveryFeeText = self.model.recordedOrderDeliveryFee
            ? [self moneyString:self.model.recordedOrderDeliveryFee.doubleValue]
            : kLang(@"ProFulfillment_RecordedFeeUnavailable");
        [content addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_OrderDeliveryFee") value:deliveryFeeText muted:YES]];
    }

    UILabel *caption = [self labelWithFont:[Styling fontRegular:12.5] color:[UIColor ppTextSecondary] lines:0];
    caption.text = kLang(self.model.hasMoneyProjection ? @"ProFulfillment_OrderMoneyCaption" : @"ProFulfillment_MoneyUnavailable");
    [content addArrangedSubview:caption];

    // Divider into Order Context Zone inside the SAME unified card
    [content addArrangedSubview:[self hairlineDivider]];

    // Part B: Order Context
    UILabel *contextSubhead = [self labelWithFont:[Styling fontBold:14] color:[UIColor ppTextSecondary] lines:0];
    contextSubhead.text = kLang(@"Fulfillment_OrderContext");
    contextSubhead.accessibilityTraits = UIAccessibilityTraitHeader;
    [content addArrangedSubview:contextSubhead];

    // Interactive Order Reference Copy Row (human-readable order number preferred)
    [content addArrangedSubview:[self copyableOrderIDRow]];

    UIView *createdCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_CreatedAt") value:[self mediumDateString:self.model.createdAt] forceLTR:NO];
    UIView *updatedCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_UpdatedAt") value:[self mediumDateString:self.model.updatedAt] forceLTR:NO];
    [content addArrangedSubview:[self adaptiveMetaPairRowLeading:createdCell trailing:updatedCell]];

    if (self.model.parentUserId.length > 0) {
        UIButton *chatCustomerBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        chatCustomerBtn.translatesAutoresizingMaskIntoConstraints = NO;
        NSString *chatTitle = Language.isRTL ? @"محادثة العميل" : @"Chat with Customer";
        [chatCustomerBtn setTitle:chatTitle forState:UIControlStateNormal];
        UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold];
        [chatCustomerBtn setImage:[UIImage systemImageNamed:@"bubble.left.and.bubble.right.fill" withConfiguration:iconCfg] forState:UIControlStateNormal];
        chatCustomerBtn.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontBold:15.0]];
        chatCustomerBtn.titleLabel.adjustsFontForContentSizeCategory = YES;
        chatCustomerBtn.tintColor = AppPrimaryClr;
        chatCustomerBtn.backgroundColor = AppPrimaryClrWithAlpha(0.10);
        chatCustomerBtn.layer.cornerRadius = 14.0;
        chatCustomerBtn.layer.cornerCurve = kCACornerCurveContinuous;
        chatCustomerBtn.contentEdgeInsets = UIEdgeInsetsMake(12.0, 14.0, 12.0, 14.0);
        chatCustomerBtn.imageEdgeInsets = Language.isRTL ? UIEdgeInsetsMake(0, 8.0, 0, 0) : UIEdgeInsetsMake(0, 0, 0, 8.0);
        chatCustomerBtn.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
        [chatCustomerBtn.heightAnchor constraintGreaterThanOrEqualToConstant:48.0].active = YES;
        [chatCustomerBtn addTarget:self action:@selector(pp_chatWithCustomerTapped:) forControlEvents:UIControlEventTouchUpInside];
        [content addArrangedSubview:chatCustomerBtn];
    }

    // Keep raw internal system identifiers tucked behind an optional disclosure
    // so merchant screens stay clean while support references remain accessible.
    NSString *disclosureTitle = self.technicalIDsExpanded
        ? (Language.isRTL ? @"إخفاء المعرفات الفنية" : @"Hide technical references")
        : (Language.isRTL ? @"المعرفات الفنية للدعم" : @"Technical support references");
    UIButton *techToggle = [UIButton buttonWithType:UIButtonTypeSystem];
    [techToggle setTitle:disclosureTitle forState:UIControlStateNormal];
    techToggle.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote] scaledFontForFont:[Styling fontMedium:13]];
    techToggle.titleLabel.adjustsFontForContentSizeCategory = YES;
    [techToggle setTitleColor:[UIColor ppTextSecondary] forState:UIControlStateNormal];
    techToggle.contentHorizontalAlignment = Language.isRTL ? UIControlContentHorizontalAlignmentRight : UIControlContentHorizontalAlignmentLeft;
    techToggle.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [techToggle.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;
    [techToggle addTarget:self action:@selector(toggleTechnicalIDs:) forControlEvents:UIControlEventTouchUpInside];
    [content addArrangedSubview:techToggle];

    if (self.technicalIDsExpanded) {
        UIView *customerCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_CustomerID") value:[self shortID:self.model.parentUserId length:12] forceLTR:YES];
        if (self.model.ownerID.length > 0) {
            UIView *ownerCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_OwnerID") value:[self shortID:self.model.ownerID length:12] forceLTR:YES];
            [content addArrangedSubview:[self adaptiveMetaPairRowLeading:customerCell trailing:ownerCell]];
        } else {
            [content addArrangedSubview:customerCell];
        }
        if (self.model.parentOrderId.length > 0 && self.model.parentOrderNumber.length > 0 &&
            ![self.model.parentOrderId isEqualToString:self.model.parentOrderNumber]) {
            [content addArrangedSubview:[self compactMetaCellWithTitle:kLang(@"Fulfillment_OrderID") value:self.model.parentOrderId forceLTR:YES]];
        }
    }

    if (self.model.adminOverrideReason.length > 0) {
        UIView *overrideBox = [[UIView alloc] init];
        overrideBox.backgroundColor = [[UIColor ppWarning] colorWithAlphaComponent:0.10];
        overrideBox.layer.cornerRadius = 12;
        overrideBox.layer.cornerCurve = kCACornerCurveContinuous;
        overrideBox.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        overrideBox.layer.borderColor = [[UIColor ppWarning] colorWithAlphaComponent:0.35].CGColor;
        UIStackView *overrideStack = [self verticalStackWithSpacing:4];
        UILabel *oTitle = [self labelWithFont:[Styling fontBold:13] color:[UIColor ppWarning] lines:0];
        oTitle.text = kLang(@"Fulfillment_AdminOverride");
        UILabel *oValue = [self labelWithFont:[Styling fontMedium:14] color:[UIColor ppTextPrimary] lines:0];
        oValue.text = self.model.adminOverrideReason;
        [overrideStack addArrangedSubview:oTitle];
        [overrideStack addArrangedSubview:oValue];
        [overrideBox addSubview:overrideStack];
        [NSLayoutConstraint activateConstraints:@[
            [overrideStack.leadingAnchor constraintEqualToAnchor:overrideBox.leadingAnchor constant:12],
            [overrideStack.trailingAnchor constraintEqualToAnchor:overrideBox.trailingAnchor constant:-12],
            [overrideStack.topAnchor constraintEqualToAnchor:overrideBox.topAnchor constant:10],
            [overrideStack.bottomAnchor constraintEqualToAnchor:overrideBox.bottomAnchor constant:-10],
        ]];
        [content addArrangedSubview:overrideBox];
    }

    [self pinContent:content toSurface:surface];
    [self.stack addArrangedSubview:surface];
}

- (void)pp_chatWithCustomerTapped:(UIButton *)sender {
    NSString *customerUID = [self.model.parentUserId stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (customerUID.length == 0 || currentUID.length == 0 || [customerUID isEqualToString:currentUID] || !functions) {
        [PPToast toast:kLang(@"Deliv_CannotChatProvider")];
        return;
    }
    sender.enabled = NO;
    NSString *canonicalThreadID = ([currentUID compare:customerUID] == NSOrderedAscending)
        ? [NSString stringWithFormat:@"%@_%@", currentUID, customerUID]
        : [NSString stringWithFormat:@"%@_%@", customerUID, currentUID];
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"chatMessageCommand"];
    callable.timeoutInterval = 30.0;
    NSDictionary *payload = @{
        @"action": @"create_or_get",
        @"receiverID": customerUID,
        @"threadId": canonicalThreadID,
        @"sourceApp": @"pro_ios",
        @"sourcePlatform": @"ios"
    };
    __weak typeof(self) weakSelf = self;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            sender.enabled = YES;
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [PPToast toast:kLang(@"Deliv_CannotChatProvider")];
                return;
            }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? (NSDictionary *)result.data : @{};
            NSString *resolvedThreadID = [data[@"threadID"] isKindOfClass:NSString.class] && ((NSString *)data[@"threadID"]).length > 0
                ? (NSString *)data[@"threadID"]
                : canonicalThreadID;
            ChatThreadModel *thread = [[ChatThreadModel alloc] init];
            thread.ID = resolvedThreadID;
            thread.conversationType = @"provider_chat";
            thread.supportUserID = currentUID;
            thread.customerId = customerUID;
            thread.memberIDs = @[currentUID, customerUID];
            UserModel *customerUser = [UserModel new];
            customerUser.ID = customerUID;
            customerUser.UserName = kLang(@"ch_provider_customer_fallback");
            thread.otherUser = customerUser;
            PPUserMessagesViewController *messagesVC = [[PPUserMessagesViewController alloc] initWithChatThread:thread];
            messagesVC.hidesBottomBarWhenPushed = YES;
            [strongSelf.navigationController pushViewController:messagesVC animated:YES];
        });
    }];
}

- (UIView *)financialLedgerRowWithTitle:(NSString *)title value:(NSString *)value muted:(BOOL)muted {
    BOOL accessibleSize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    row.alignment = accessibleSize ? UIStackViewAlignmentLeading : UIStackViewAlignmentFirstBaseline;
    row.spacing = accessibleSize ? 2 : 12;
    row.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UILabel *titleLabel = [self labelWithFont:[Styling fontMedium:14] color:[UIColor ppTextSecondary] lines:0];
    titleLabel.text = title;
    [row addArrangedSubview:titleLabel];

    UILabel *valueLabel = [self labelWithFont:(muted ? [Styling fontMedium:15] : [Styling fontBold:16])
                                        color:(muted ? [UIColor ppTextSecondary] : [UIColor ppTextPrimary])
                                        lines:0];
    valueLabel.text = value.length ? value : @"—";
    valueLabel.textAlignment = accessibleSize ? Language.alignmentForCurrentLanguage : (Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight);
    [valueLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [valueLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:valueLabel];
    return row;
}

- (void)toggleTechnicalIDs:(id)sender {
    self.technicalIDsExpanded = !self.technicalIDsExpanded;
    [self renderDossier];
}

- (NSString *)displayOrderReference {
    if (self.model.parentOrderNumber.length > 0) return self.model.parentOrderNumber;
    if (self.model.parentOrderId.length > 0) return self.model.parentOrderId;
    return @"";
}

- (UIView *)copyableOrderIDRow {
    NSString *orderRef = [self displayOrderReference];
    UIControl *container = [[UIControl alloc] init];
    container.backgroundColor = [UIColor ppBackground];
    container.layer.cornerRadius = 12;
    container.layer.cornerCurve = kCACornerCurveContinuous;
    container.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    container.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    container.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [container addTarget:self action:@selector(copyParentOrderID:) forControlEvents:UIControlEventTouchUpInside];
    container.isAccessibilityElement = YES;
    container.accessibilityTraits = UIAccessibilityTraitButton;
    container.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", kLang(@"Fulfillment_OrderID"), orderRef.length ? orderRef : @"—"];
    container.accessibilityHint = kLang(@"ProFulfillment_CopyOrderIDHint");

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10;
    row.userInteractionEnabled = NO;
    row.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *textStack = [self verticalStackWithSpacing:2];
    UILabel *titleLabel = [self labelWithFont:[Styling fontMedium:12] color:[UIColor ppTextSecondary] lines:0];
    titleLabel.text = kLang(@"Fulfillment_OrderID");
    UILabel *valueLabel = [self labelWithFont:[Styling fontBold:14.5] color:[UIColor ppTextPrimary] lines:0];
    valueLabel.text = orderRef.length ? orderRef : @"—";
    valueLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [textStack addArrangedSubview:titleLabel];
    [textStack addArrangedSubview:valueLabel];
    [row addArrangedSubview:textStack];

    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    UIImageView *copyIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:symCfg]];
    copyIcon.tintColor = [UIColor ppPrimary];
    copyIcon.contentMode = UIViewContentModeScaleAspectFit;
    [copyIcon.widthAnchor constraintEqualToConstant:18].active = YES;
    [copyIcon.heightAnchor constraintEqualToConstant:18].active = YES;
    [copyIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:copyIcon];

    [container addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [container.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [row.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:12],
        [row.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-12],
        [row.topAnchor constraintEqualToAnchor:container.topAnchor constant:9],
        [row.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-9],
    ]];
    return container;
}

- (void)copyParentOrderID:(id)sender {
    NSString *orderRef = [self displayOrderReference];
    if (!orderRef.length) return;
    UIPasteboard.generalPasteboard.string = orderRef;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [PPToast toast:kLang(@"ProFulfillment_CopiedOrderID")];
}

- (UIView *)compactMetaCellWithTitle:(NSString *)title value:(NSString *)value forceLTR:(BOOL)forceLTR {
    UIView *tile = [[UIView alloc] init];
    tile.backgroundColor = [UIColor ppBackground];
    tile.layer.cornerRadius = 12;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    UIStackView *stack = [self verticalStackWithSpacing:3];
    UILabel *titleLabel = [self labelWithFont:[Styling fontMedium:12] color:[UIColor ppTextSecondary] lines:0];
    titleLabel.text = title;
    UILabel *valueLabel = [self labelWithFont:[Styling fontBold:14] color:[UIColor ppTextPrimary] lines:0];
    valueLabel.text = value.length ? value : @"—";
    if (forceLTR) {
        valueLabel.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    }
    [stack addArrangedSubview:titleLabel];
    [stack addArrangedSubview:valueLabel];
    [tile addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor constant:11],
        [stack.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:-11],
        [stack.topAnchor constraintEqualToAnchor:tile.topAnchor constant:9],
        [stack.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor constant:-9],
    ]];
    return tile;
}

- (UIView *)adaptiveMetaPairRowLeading:(UIView *)leading trailing:(UIView *)trailing {
    BOOL accessibleSize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *pair = [[UIStackView alloc] initWithArrangedSubviews:@[leading, trailing]];
    pair.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    pair.distribution = accessibleSize ? UIStackViewDistributionFill : UIStackViewDistributionFillEqually;
    pair.spacing = 10;
    pair.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    return pair;
}

- (UIView *)hairlineDivider {
    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = [UIColor ppSurfaceBorder];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [divider.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return divider;
}

- (void)buildEventsSection {
    UIView *section = [self sectionSurface];
    UIStackView *content = [self verticalStackWithSpacing:12];
    [section addSubview:content];

    [content addArrangedSubview:[self sectionTitle:kLang(@"Fulfillment_Events")]];

    _eventsContainer = [[UIView alloc] init];
    _eventsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [content addArrangedSubview:_eventsContainer];

    UILabel *placeholder = [self labelWithFont:[Styling fontRegular:13] color:SeconderyTextClr lines:1];
    placeholder.text = kLang(@"Fulfillment_Loading");
    [_eventsContainer addSubview:placeholder];

    [NSLayoutConstraint activateConstraints:@[
        [_eventsContainer.heightAnchor constraintGreaterThanOrEqualToConstant:22],
        [placeholder.leadingAnchor constraintEqualToAnchor:_eventsContainer.leadingAnchor],
        [placeholder.trailingAnchor constraintEqualToAnchor:_eventsContainer.trailingAnchor],
        [placeholder.topAnchor constraintEqualToAnchor:_eventsContainer.topAnchor],
        [placeholder.bottomAnchor constraintEqualToAnchor:_eventsContainer.bottomAnchor],
    ]];

    [self pinContent:content toSurface:section];
    [self.stack addArrangedSubview:section];
}

- (BOOL)isPositiveForwardAction:(NSString *)action {
    return action.length > 0 && ![action isEqualToString:@"cancel_request"] && ![action isEqualToString:@"reject"];
}

- (NSString *)slidePromptForAction:(NSString *)action {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"accept":           @"ProFulfillment_SlideAccept",
            @"start_preparing":  @"ProFulfillment_SlideStartPreparing",
            @"mark_ready":       @"ProFulfillment_SlideMarkReady",
            @"request_delivery": @"ProFulfillment_SlideRequestDelivery",
            @"confirm_handover": @"ProFulfillment_SlideConfirmHandover",
        };
    });
    NSString *key = map[action];
    if (key.length > 0) {
        NSString *localized = kLang(key);
        if (localized.length > 0 && ![localized isEqualToString:key]) {
            return localized;
        }
    }
    NSString *actionName = [self displayNameForAction:action];
    return [NSString stringWithFormat:kLang(@"ProFulfillment_SlideActionFormat"), actionName];
}

- (void)buildActionBar {
    NSArray<NSString *> *actions = self.hasLiveFulfillmentState ? self.model.availableActions : @[];
    NSString *firstAction = actions.firstObject;
    BOOL liveHasPositive = [self isPositiveForwardAction:firstAction];
    BOOL liveHasSecondary = actions.count > (liveHasPositive ? 1 : 0);
    BOOL pendingPositiveSubmitting = self.pendingAction.length > 0 && self.submitting && [self isPositiveForwardAction:self.pendingAction];
    BOOL partnerPickup = [self.model.ownerType isEqualToString:@"partner"] &&
        [(self.pendingAction.length ? self.pendingAction : firstAction) isEqualToString:@"request_delivery"];
    BOOL useFloatingSlideDock = !partnerPickup &&
        ((!self.pendingAction.length && self.hasLiveFulfillmentState && liveHasPositive) || pendingPositiveSubmitting);

    self.slideActionDock = nil;
    self.actionBarFadeLayer = nil;

    if (useFloatingSlideDock) {
        self.actionBar = [[UIView alloc] init];
        self.actionBar.backgroundColor = UIColor.clearColor;
        self.actionBar.clipsToBounds = NO;
        self.actionBar.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:self.actionBar];

        CAGradientLayer *fade = [CAGradientLayer layer];
        UIColor *bg = [[UIColor ppBackground] resolvedColorWithTraitCollection:self.traitCollection];
        fade.colors = @[
            (id)[bg colorWithAlphaComponent:0.0].CGColor,
            (id)[bg colorWithAlphaComponent:0.94].CGColor,
            (id)bg.CGColor
        ];
        fade.locations = @[@0.0, @0.32, @1.0];
        fade.startPoint = CGPointMake(0.5, 0.0);
        fade.endPoint = CGPointMake(0.5, 1.0);
        [self.actionBar.layer insertSublayer:fade atIndex:0];
        self.actionBarFadeLayer = fade;

        UIStackView *content = [self verticalStackWithSpacing:8];
        [self.actionBar addSubview:content];

        NSString *displayedDriverUID = [firstAction isEqualToString:@"confirm_handover"] ? self.model.deliveryUserId : nil;
        NSString *stateText = self.submitting
            ? kLang(@"ProFulfillment_VerifyingAction")
            : (self.operationMessage.length ? self.operationMessage : self.liveMessage);
        if (displayedDriverUID.length && !self.submitting) {
            NSString *driver = self.model.deliveryUserName.length
                ? [NSString stringWithFormat:kLang(@"ProFulfillment_AssignedDriver"), [NSString stringWithFormat:@"\u2068%@\u2069", self.model.deliveryUserName]]
                : kLang(@"DeliveryWorkspace_AssignedDriver");
            stateText = self.operationMessage.length ? [NSString stringWithFormat:@"%@\n%@", self.operationMessage, driver] : driver;
        }
        if (stateText.length > 0) {
            UIStackView *statusLine = [[UIStackView alloc] init];
            statusLine.axis = UILayoutConstraintAxisHorizontal;
            statusLine.alignment = UIStackViewAlignmentCenter;
            statusLine.spacing = 6;
            statusLine.layoutMargins = UIEdgeInsetsMake(0, 6, 0, 6);
            statusLine.layoutMarginsRelativeArrangement = YES;
            statusLine.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

            if (self.submitting) {
                UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                spinner.color = [UIColor ppPrimary];
                spinner.transform = CGAffineTransformMakeScale(0.72, 0.72);
                [spinner startAnimating];
                spinner.isAccessibilityElement = NO;
                [statusLine addArrangedSubview:spinner];
            } else if (self.hasLiveFulfillmentState && !self.operationMessage.length) {
                UIImageSymbolConfiguration *dotCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
                UIImageView *checkIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.seal.fill" withConfiguration:dotCfg]];
                checkIcon.tintColor = [UIColor ppSuccess];
                checkIcon.contentMode = UIViewContentModeScaleAspectFit;
                [checkIcon.widthAnchor constraintEqualToConstant:14].active = YES;
                [checkIcon.heightAnchor constraintEqualToConstant:14].active = YES;
                checkIcon.isAccessibilityElement = NO;
                [statusLine addArrangedSubview:checkIcon];
            }

            if (self.deliveryRequestRejected) {
                UIImageView *warning = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"exclamationmark.circle.fill"]];
                warning.tintColor = [UIColor ppWarning];
                warning.isAccessibilityElement = NO;
                [warning setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
                [statusLine addArrangedSubview:warning];
            }
            UILabel *state = [self labelWithFont:[Styling fontMedium:self.deliveryRequestRejected ? 15 : 12.5]
                                          color:self.deliveryRequestRejected ? [UIColor ppTextPrimary] : [UIColor ppTextSecondary]
                                          lines:0];
            state.text = stateText;
            state.accessibilityIdentifier = @"fulfillment.commandState";
            [statusLine addArrangedSubview:state];
            [content addArrangedSubview:statusLine];
        }

        NSString *activeAction = pendingPositiveSubmitting ? self.pendingAction : firstAction;
        PPProSlideActionDockView *dock = [[PPProSlideActionDockView alloc] init];
        __weak typeof(self) weakSelf = self;
        [dock configureWithActionID:activeAction
                              title:[self slidePromptForAction:activeAction]
                       releaseTitle:kLang(@"ProFulfillment_SlideRelease")
                      progressTitle:kLang(@"ProFulfillment_SlideConfirming")
                          tintColor:[UIColor ppPrimary]
                             isBusy:self.submitting
                          isEnabled:self.hasLiveFulfillmentState && !self.submitting
                   showsMoreOptions:(!pendingPositiveSubmitting && liveHasSecondary)
                   moreOptionsTitle:kLang(@"ProFulfillment_OtherActions")
                    onSlideComplete:^BOOL{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return NO;
            // A listener update during a slide must never confirm a replacement driver.
            if (displayedDriverUID && ![displayedDriverUID isEqualToString:strongSelf.model.deliveryUserId]) {
                strongSelf.operationMessage = kLang(@"ProFulfillment_StateChanged");
                [strongSelf observeFulfillment];
                return NO;
            }
            return [strongSelf confirmAction:activeAction];
        }
                      onMoreOptions:^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf showOtherActions:nil];
        }];
        self.slideActionDock = dock;
        [content addArrangedSubview:dock];

        [self.scrollBottomConstraint setActive:NO];
        self.scrollBottomConstraint = [self.scrollView.bottomAnchor constraintEqualToAnchor:self.actionBar.topAnchor];
        [NSLayoutConstraint activateConstraints:@[
            [self.actionBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [self.actionBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [self.actionBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
            [self.actionBar.heightAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.heightAnchor multiplier:0.45],
            [content.leadingAnchor constraintEqualToAnchor:self.actionBar.leadingAnchor constant:16],
            [content.trailingAnchor constraintEqualToAnchor:self.actionBar.trailingAnchor constant:-16],
            [content.topAnchor constraintEqualToAnchor:self.actionBar.topAnchor constant:10],
            [content.bottomAnchor constraintEqualToAnchor:self.actionBar.bottomAnchor constant:-10],
            self.scrollBottomConstraint,
        ]];
        [self.view setNeedsLayout];
        return;
    }

    // Recovery, secondary-only (e.g. cancel_request without positive next step), terminal, or offline states
    self.actionBar = [self sectionSurface];
    self.actionBar.layer.cornerRadius = 0;
    [self.view addSubview:self.actionBar];
    UIScrollView *dockScroll = [[UIScrollView alloc] init];
    dockScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.actionBar addSubview:dockScroll];
    UIStackView *content = [self verticalStackWithSpacing:10];
    [dockScroll addSubview:content];
    UILabel *state = [self labelWithFont:[Styling fontMedium:14] color:[UIColor ppTextSecondary] lines:0];
    state.text = self.submitting ? kLang(@"ProFulfillment_VerifyingAction") : (self.operationMessage.length ? self.operationMessage : self.liveMessage);
    if (self.pendingAction.length && !self.commandAccepted && !self.submitting && !self.hasLiveFulfillmentState) {
        state.text = [NSString stringWithFormat:@"%@\n%@", state.text ?: @"", kLang(@"ProFulfillment_RetryNeedsLive")];
    }
    BOOL needsAssignment = self.hasLiveFulfillmentState && !self.pendingAction.length &&
        [self.model.status isEqualToString:@"delivery_assigned"] && !self.model.deliveryUserId.length;
    if (needsAssignment) state.text = kLang(@"ProFulfillment_DriverRequired");
    state.accessibilityIdentifier = @"fulfillment.commandState";
    if (partnerPickup && self.submitting) {
        UIActivityIndicatorView *progress = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        progress.isAccessibilityElement = NO;
        [progress startAnimating];
        [content addArrangedSubview:progress];
    }
    if (state.text.length && !(partnerPickup && !self.submitting && !self.operationMessage.length && self.hasLiveFulfillmentState))
        [content addArrangedSubview:state];
    if (self.pendingAction.length) {
        if (!self.submitting) {
            [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_RecheckResult") selector:@selector(recheckPending:)]];
            if (!self.commandAccepted) {
                UIButton *retry = [self recoveryButton:kLang(@"ProFulfillment_RetrySameAction") selector:@selector(retryPending:)];
                retry.enabled = self.hasLiveFulfillmentState;
                retry.alpha = retry.enabled ? 1.0 : 0.5;
                if (!retry.enabled) retry.accessibilityHint = kLang(@"ProFulfillment_RetryNeedsLive");
                [content addArrangedSubview:retry];
            }
        }
    } else if (self.hasLiveFulfillmentState) {
        if (partnerPickup) {
            UIButton *choose = [UIButton buttonWithType:UIButtonTypeSystem];
            UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
            config.baseBackgroundColor = [UIColor ppPrimary];
            config.baseForegroundColor = UIColor.whiteColor;
            config.image = [UIImage systemImageNamed:@"shippingbox"];
            config.imagePadding = 10;
            config.contentInsets = NSDirectionalEdgeInsetsMake(15, 20, 15, 20);
            config.cornerStyle = UIButtonConfigurationCornerStyleLarge;
            config.titleLineBreakMode = NSLineBreakByWordWrapping;
            config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
            config.attributedTitle = [[NSAttributedString alloc] initWithString:kLang(@"ProDispatch_Choose") attributes:@{
                NSFontAttributeName:[[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[Styling fontBold:18]]
            }];
            choose.configuration = config;
            choose.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
            choose.titleLabel.adjustsFontForContentSizeCategory = YES;
            choose.titleLabel.numberOfLines = 0;
            choose.accessibilityIdentifier = @"request_delivery";
            choose.accessibilityHint = kLang(@"ProDispatch_ChooseHint");
            [choose addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
            [choose.heightAnchor constraintGreaterThanOrEqualToConstant:54].active = YES;
            [content addArrangedSubview:choose];
        }
        if (needsAssignment) [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_Refresh") selector:@selector(refreshOrder:)]];
        if (liveHasSecondary) {
            [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_OtherActions") selector:@selector(showOtherActions:)]];
        }
    } else {
        [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_Refresh") selector:@selector(refreshOrder:)]];
    }
    [self.scrollBottomConstraint setActive:NO];
    self.scrollBottomConstraint = [self.scrollView.bottomAnchor constraintEqualToAnchor:self.actionBar.topAnchor];
    NSLayoutConstraint *fittedHeight = [dockScroll.heightAnchor constraintEqualToAnchor:content.heightAnchor constant:24];
    fittedHeight.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [self.actionBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.actionBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.actionBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.actionBar.heightAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.heightAnchor multiplier:0.45],
        [dockScroll.leadingAnchor constraintEqualToAnchor:self.actionBar.leadingAnchor],
        [dockScroll.trailingAnchor constraintEqualToAnchor:self.actionBar.trailingAnchor],
        [dockScroll.topAnchor constraintEqualToAnchor:self.actionBar.topAnchor],
        [dockScroll.bottomAnchor constraintEqualToAnchor:self.actionBar.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:dockScroll.contentLayoutGuide.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:dockScroll.contentLayoutGuide.trailingAnchor constant:-16],
        [content.topAnchor constraintEqualToAnchor:dockScroll.contentLayoutGuide.topAnchor constant:12],
        [content.bottomAnchor constraintEqualToAnchor:dockScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [content.widthAnchor constraintEqualToAnchor:dockScroll.frameLayoutGuide.widthAnchor constant:-32],
        fittedHeight, self.scrollBottomConstraint,
    ]];
}

- (UIButton *)recoveryButton:(NSString *)title selector:(SEL)selector {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[Styling fontBold:16]];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    button.contentEdgeInsets = UIEdgeInsetsMake(12, 14, 12, 14);
    button.layer.cornerRadius = 14;
    button.backgroundColor = [UIColor ppSecondarySurface];
    [button setTitleColor:[UIColor ppTextPrimary] forState:UIControlStateNormal];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)showOtherActions:(UIButton *)sender {
    if (self.submitting || self.pendingAction.length || !self.hasLiveFulfillmentState) return;
    NSMutableArray<NSString *> *secondaryActions = [NSMutableArray array];
    NSMutableArray<NSString *> *actionTitles = [NSMutableArray array];
    NSMutableArray<NSNumber *> *actionStyles = [NSMutableArray array];

    for (NSString *action in self.model.availableActions) {
        if (![action isEqualToString:@"reject"] && ![action isEqualToString:@"cancel_request"]) continue;
        [secondaryActions addObject:action];
        [actionTitles addObject:[self displayNameForAction:action]];
        [actionStyles addObject:@(PPAlertActionStyleDestructive)];
    }
    if (secondaryActions.count == 0) return;

    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showActionSheetIn:self
                               title:kLang(@"ProFulfillment_OtherActions")
                            subtitle:self.model.statusDisplayName
                             actions:actionTitles
                        actionStyles:actionStyles
                         cancelTitle:kLang(@"ProFulfillment_KeepOrder")
                          completion:^(NSInteger index) {
        if (index >= 0 && index < (NSInteger)secondaryActions.count) {
            [weakSelf confirmAction:secondaryActions[index]];
        }
    }];
}

- (void)refreshOrder:(UIButton *)sender { [self observeFulfillment]; }
- (void)recheckPending:(UIButton *)sender { [self verifyPendingIntent]; }
- (void)retryPending:(UIButton *)sender { [self executeAction:self.pendingAction note:self.pendingNote]; }

- (void)refreshActionBarFromLiveFulfillment {
    [self removeActionBar];
    [self buildActionBar];
}

- (void)removeActionBar {
    [self.scrollBottomConstraint setActive:NO];
    [self.actionBar removeFromSuperview];
    self.actionBar = nil;
    self.slideActionDock = nil;
    self.actionBarFadeLayer = nil;
}

#pragma mark - Component Helpers

- (UIView *)sectionSurface {
    UIView *view = [[UIView alloc] init];
    view.backgroundColor = [UIColor ppSurface];
    view.layer.cornerRadius = PPCornerCard;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    view.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    return view;
}

- (UIStackView *)verticalStackWithSpacing:(CGFloat)spacing {
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    stack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    return stack;
}

- (void)pinContent:(UIView *)content toSurface:(UIView *)surface {
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-16],
        [content.topAnchor constraintEqualToAnchor:surface.topAnchor constant:16],
        [content.bottomAnchor constraintEqualToAnchor:surface.bottomAnchor constant:-16],
    ]];
}

- (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [[UILabel alloc] init];
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:font];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    return label;
}

- (UILabel *)sectionTitle:(NSString *)text {
    UILabel *label = [self labelWithFont:[Styling fontBold:15] color:PrimaryTextClr lines:1];
    label.text = text;
    return label;
}

- (UIView *)detailRowWithTitle:(NSString *)title value:(NSString *)value {
    UIStackView *row = [self verticalStackWithSpacing:3];
    UILabel *titleLabel = [self labelWithFont:[Styling fontMedium:13] color:[UIColor ppTextSecondary] lines:0];
    titleLabel.text = title;
    UILabel *valueLabel = [self labelWithFont:[Styling fontBold:17] color:[UIColor ppTextPrimary] lines:0];
    valueLabel.text = value.length ? value : @"—";
    [row addArrangedSubview:titleLabel];
    [row addArrangedSubview:valueLabel];
    return row;
}

- (NSNumberFormatter *)manifestNumberFormatter {
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar_QA" : @"en_QA"];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.maximumFractionDigits = 6;
    return formatter;
}

- (NSNumber *)manifestNumber:(id)value {
    if ([value isKindOfClass:NSNumber.class]) {
        if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return nil;
        return isfinite([value doubleValue]) ? value : nil;
    }
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double number = 0;
    return [scanner scanDouble:&number] && scanner.isAtEnd && isfinite(number) ? @(number) : nil;
}

- (NSString *)manifestItemIdentifier:(NSDictionary *)item {
    for (NSString *key in @[@"productId", @"itemID", @"itemId", @"id", @"accessoryId", @"accessoryID"]) {
        NSString *val = PPSafeString(item[key]);
        if (val.length > 0 && [val rangeOfString:@"/"].location == NSNotFound) {
            return val;
        }
    }
    return @"";
}

- (NSString *)manifestDisplayNameForItem:(NSDictionary *)item index:(NSInteger)index {
    if (!Language.isRTL) {
        NSString *nameEn = PPSafeString(item[@"nameEn"]);
        if (nameEn.length > 0) return nameEn;
    }
    NSString *name = PPSafeString(item[@"name"]);
    if (name.length > 0) return name;
    NSString *nameEn = PPSafeString(item[@"nameEn"]);
    if (nameEn.length > 0) return nameEn;
    NSString *ordinal = [[self manifestNumberFormatter] stringFromNumber:@(index + 1)] ?: @"";
    return [NSString stringWithFormat:@"%@ %@", kLang(@"Fulfillment_Item"), ordinal];
}

- (nullable NSString *)normalizedHTTPURLStringFromCandidate:(id)candidate {
    NSString *raw = nil;
    if ([candidate isKindOfClass:NSString.class]) {
        raw = (NSString *)candidate;
    } else if ([candidate isKindOfClass:NSURL.class]) {
        raw = ((NSURL *)candidate).absoluteString;
    }
    if (!raw.length) return nil;
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url) {
        NSString *encoded = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLFragmentAllowedCharacterSet];
        url = encoded ? [NSURL URLWithString:encoded] : nil;
    }
    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) {
        return url.absoluteString;
    }
    return nil;
}

- (nullable NSString *)extractImageURLFromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class] || dict.count == 0) return nil;
    NSArray<NSString *> *directKeys = @[
        @"imageURL", @"imageUrl", @"image_url",
        @"primaryImageURL", @"primaryImageUrl",
        @"productImageURL", @"productImageUrl",
        @"thumbnailURL", @"thumbnailUrl",
        @"photoURL", @"photoUrl", @"coverImageURL", @"image"
    ];
    for (NSString *key in directKeys) {
        NSString *url = [self normalizedHTTPURLStringFromCandidate:dict[key]];
        if (url.length > 0) return url;
    }
    NSArray<NSString *> *arrayKeys = @[@"imageURLsArray", @"imageURLs", @"imagesURLs", @"imageItems", @"images"];
    NSArray<NSString *> *nestedKeys = @[@"url", @"imageURL", @"imageUrl", @"src", @"downloadURL", @"image"];
    for (NSString *key in arrayKeys) {
        id candidate = dict[key];
        if ([candidate isKindOfClass:NSArray.class]) {
            for (id entry in (NSArray *)candidate) {
                NSString *direct = [self normalizedHTTPURLStringFromCandidate:entry];
                if (direct.length > 0) return direct;
                if ([entry isKindOfClass:NSDictionary.class]) {
                    for (NSString *nestedKey in nestedKeys) {
                        NSString *nested = [self normalizedHTTPURLStringFromCandidate:entry[nestedKey]];
                        if (nested.length > 0) return nested;
                    }
                }
            }
        }
    }
    return nil;
}

- (nullable NSString *)manifestImageURLForItem:(NSDictionary *)item {
    NSString *direct = [self extractImageURLFromDictionary:item];
    if (direct.length > 0) return direct;
    NSString *itemID = [self manifestItemIdentifier:item];
    if (itemID.length > 0) {
        NSDictionary *cached = self.catalogItemMetaCache[itemID];
        if (cached) {
            return [self extractImageURLFromDictionary:cached];
        }
    }
    return nil;
}

- (void)prefetchCatalogMetaIfNeededForItem:(NSDictionary *)item {
    NSString *itemID = [self manifestItemIdentifier:item];
    if (!itemID.length || self.catalogItemMetaCache[itemID] != nil || [self.catalogItemFetchingIDs containsObject:itemID]) return;

    // Only fetch catalog fallback when snapshot lacks image or picking identifiers.
    BOOL needsImage = [self extractImageURLFromDictionary:item].length == 0;
    BOOL needsSKU = PPSafeString(item[@"sku"]).length == 0;
    if (!needsImage && !needsSKU) return;

    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!db || !uid.length) return;

    [self.catalogItemFetchingIDs addObject:itemID];
    NSUInteger generation = self.fulfillmentListenerGeneration;
    __weak typeof(self) weakSelf = self;
    [[[db collectionWithPath:@"petAccessories"] documentWithPath:itemID] getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [self.catalogItemFetchingIDs removeObject:itemID];
            if (!self.mayDisplayDossier || generation != self.fulfillmentListenerGeneration || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;
            if (error || !snapshot.exists || ![snapshot.data isKindOfClass:NSDictionary.class]) {
                self.catalogItemMetaCache[itemID] = @{};
                return;
            }
            NSDictionary *data = snapshot.data;
            NSString *docOwnerID = PPSafeString(data[@"ownerID"]);
            if (!docOwnerID.length) docOwnerID = PPSafeString(data[@"ownerId"]);
            NSString *expectedOwnerID = PPSafeString(self.model.ownerID);
            if (expectedOwnerID.length > 0 && docOwnerID.length > 0 && ![docOwnerID isEqualToString:expectedOwnerID]) {
                self.catalogItemMetaCache[itemID] = @{};
                return;
            }
            NSMutableDictionary *meta = [NSMutableDictionary dictionary];
            NSString *url = [self extractImageURLFromDictionary:data];
            if (url.length) meta[@"imageURL"] = url;
            NSString *sku = PPSafeString(data[@"sku"]);
            if (sku.length) meta[@"sku"] = sku;
            NSString *barcode = PPSafeString(data[@"barcode"]);
            if (barcode.length) meta[@"barcode"] = barcode;
            NSString *category = PPSafeString(data[@"category"]);
            if (category.length) meta[@"category"] = category;
            self.catalogItemMetaCache[itemID] = meta.copy;
            if (meta.count > 0) {
                [self renderDossier];
            }
        });
    }];
}

- (nullable UIColor *)colorFromHexString:(NSString *)hexString {
    NSString *clean = [[hexString ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (clean.length != 6) return nil;
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:clean];
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

- (NSString *)manifestVariantForItem:(NSDictionary *)item {
    // 1. Canonical Infra v2 array selectedOptionsSnapshot: [{ valueName: { ar, en } | string, valueId }]
    if ([item[@"selectedOptionsSnapshot"] isKindOfClass:NSArray.class]) {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        for (id entry in (NSArray *)item[@"selectedOptionsSnapshot"]) {
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *dict = (NSDictionary *)entry;
            id valueName = dict[@"valueName"];
            NSString *resolved = @"";
            if ([valueName isKindOfClass:NSDictionary.class]) {
                NSString *primary = PPSafeString(valueName[Language.isRTL ? @"ar" : @"en"]);
                NSString *secondary = PPSafeString(valueName[Language.isRTL ? @"en" : @"ar"]);
                resolved = primary.length ? primary : secondary;
            } else if ([valueName isKindOfClass:NSString.class]) {
                resolved = PPSafeString(valueName);
            }
            if (!resolved.length) resolved = PPSafeString(dict[@"valueId"]);
            if (resolved.length) [parts addObject:resolved];
        }
        if (parts.count > 0) return [parts componentsJoinedByString:@" · "];
    }

    // 2. Direct variant label fields
    for (NSString *key in @[@"variantOptionName", @"variantDescription", @"variantTitle", @"variantOptionLabel", @"variantName"]) {
        NSString *val = PPSafeString(item[key]);
        if (val.length > 0) return val;
    }

    // 3. Legacy dictionary selectedOptionsSnapshot
    if ([item[@"selectedOptionsSnapshot"] isKindOfClass:NSDictionary.class]) {
        NSDictionary *snap = item[@"selectedOptionsSnapshot"];
        NSMutableArray *parts = [NSMutableArray array];
        for (id key in snap) {
            id val = snap[key];
            if ([val isKindOfClass:NSString.class] && [val length] > 0) {
                [parts addObject:val];
            } else if ([val isKindOfClass:NSDictionary.class]) {
                NSString *nameAr = PPSafeString(val[@"nameAr"]);
                NSString *nameEn = PPSafeString(val[@"nameEn"]);
                NSString *str = Language.isRTL ? (nameAr.length ? nameAr : nameEn) : (nameEn.length ? nameEn : nameAr);
                if (str.length > 0) [parts addObject:str];
            }
        }
        if (parts.count > 0) return [parts componentsJoinedByString:@" · "];
    }

    // 4. Color / size / weight fallbacks
    NSArray<NSString *> *colorKeys = Language.isRTL ? @[@"variantColorName", @"variantColorNameEn"] : @[@"variantColorNameEn", @"variantColorName"];
    for (NSString *key in colorKeys) {
        NSString *cName = PPSafeString(item[key]);
        if (cName.length > 0) return cName;
    }
    if ([item[@"variantColor"] isKindOfClass:NSDictionary.class]) {
        NSDictionary *vc = item[@"variantColor"];
        NSString *cName = PPSafeString(Language.isRTL ? vc[@"nameAr"] : vc[@"nameEn"]);
        if (cName.length > 0) return cName;
    }
    NSMutableArray<NSString *> *extras = [NSMutableArray array];
    NSString *size = PPSafeString(item[@"size"]);
    if (size.length) [extras addObject:size];
    NSString *weight = PPSafeString(item[@"weightText"]);
    if (weight.length) [extras addObject:weight];
    return extras.count ? [extras componentsJoinedByString:@" · "] : @"";
}

- (UIView *)metadataChipWithText:(NSString *)text
                          symbol:(nullable NSString *)symbol
                       swatchHex:(nullable NSString *)swatchHex
                        forceLTR:(BOOL)forceLTR
                          tinted:(BOOL)tinted {
    UIStackView *chip = [[UIStackView alloc] init];
    chip.axis = UILayoutConstraintAxisHorizontal;
    chip.alignment = UIStackViewAlignmentCenter;
    chip.spacing = 5;
    chip.layoutMargins = UIEdgeInsetsMake(4, 8, 4, 8);
    chip.layoutMarginsRelativeArrangement = YES;
    chip.backgroundColor = tinted ? [[UIColor ppPrimary] colorWithAlphaComponent:0.08] : [UIColor ppSecondarySurface];
    chip.layer.cornerRadius = 8;
    chip.layer.cornerCurve = kCACornerCurveContinuous;
    chip.semanticContentAttribute = forceLTR ? UISemanticContentAttributeForceLeftToRight : [Language semanticAttributeForCurrentLanguage];
    [chip setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIColor *swatch = [self colorFromHexString:swatchHex];
    if (swatch) {
        UIView *dot = [[UIView alloc] init];
        dot.backgroundColor = swatch;
        dot.layer.cornerRadius = 4;
        dot.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        dot.layer.borderColor = [[UIColor ppTextPrimary] colorWithAlphaComponent:0.18].CGColor;
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        [dot.widthAnchor constraintEqualToConstant:8].active = YES;
        [dot.heightAnchor constraintEqualToConstant:8].active = YES;
        [chip addArrangedSubview:dot];
    } else if (symbol.length > 0) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:10.5 weight:UIImageSymbolWeightSemibold];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
        iv.tintColor = tinted ? [UIColor ppPrimary] : [UIColor ppTextSecondary];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        [iv.widthAnchor constraintEqualToConstant:12].active = YES;
        [iv.heightAnchor constraintEqualToConstant:12].active = YES;
        [chip addArrangedSubview:iv];
    }

    UILabel *label = [self labelWithFont:[Styling fontMedium:12] color:(tinted ? [UIColor ppPrimary] : [UIColor ppTextSecondary]) lines:0];
    label.text = text;
    if (forceLTR) label.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    [chip addArrangedSubview:label];
    return chip;
}

- (UIView *)itemRow:(NSDictionary *)item index:(NSInteger)index {
    UIStackView *row = [self verticalStackWithSpacing:12];
    BOOL accessibleSize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    NSString *itemID = [self manifestItemIdentifier:item];
    NSDictionary *cachedMeta = itemID.length ? self.catalogItemMetaCache[itemID] : nil;

    // Trigger guarded catalog fallback only if snapshot is missing image/SKU
    [self prefetchCatalogMetaIfNeededForItem:item];

    // 1. Identity Band: Product Thumbnail + Name + Useful Operational Metadata Chips
    UIStackView *identity = [[UIStackView alloc] init];
    identity.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    identity.spacing = 12;
    identity.alignment = accessibleSize ? UIStackViewAlignmentLeading : UIStackViewAlignmentTop;
    identity.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    // Product Image Thumbnail (66×66 continuous squircle with crisp fallback icon)
    UIView *thumbContainer = [[UIView alloc] init];
    thumbContainer.backgroundColor = [UIColor ppSecondarySurface];
    thumbContainer.layer.cornerRadius = 16;
    thumbContainer.layer.cornerCurve = kCACornerCurveContinuous;
    thumbContainer.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    thumbContainer.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    thumbContainer.clipsToBounds = YES;
    thumbContainer.translatesAutoresizingMaskIntoConstraints = NO;
    thumbContainer.accessibilityElementsHidden = YES;
    [NSLayoutConstraint activateConstraints:@[
        [thumbContainer.widthAnchor constraintEqualToConstant:66],
        [thumbContainer.heightAnchor constraintEqualToConstant:66],
    ]];

    UIImageSymbolConfiguration *placeholderCfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightMedium];
    UIImageView *placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shippingbox.fill" withConfiguration:placeholderCfg]];
    placeholderIcon.tintColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.55];
    placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
    placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [thumbContainer addSubview:placeholderIcon];

    UIImageView *productImageView = [[UIImageView alloc] init];
    productImageView.contentMode = UIViewContentModeScaleAspectFill;
    productImageView.clipsToBounds = YES;
    productImageView.translatesAutoresizingMaskIntoConstraints = NO;
    [thumbContainer addSubview:productImageView];

    [NSLayoutConstraint activateConstraints:@[
        [placeholderIcon.centerXAnchor constraintEqualToAnchor:thumbContainer.centerXAnchor],
        [placeholderIcon.centerYAnchor constraintEqualToAnchor:thumbContainer.centerYAnchor],
        [placeholderIcon.widthAnchor constraintEqualToConstant:28],
        [placeholderIcon.heightAnchor constraintEqualToConstant:28],
        [productImageView.leadingAnchor constraintEqualToAnchor:thumbContainer.leadingAnchor],
        [productImageView.trailingAnchor constraintEqualToAnchor:thumbContainer.trailingAnchor],
        [productImageView.topAnchor constraintEqualToAnchor:thumbContainer.topAnchor],
        [productImageView.bottomAnchor constraintEqualToAnchor:thumbContainer.bottomAnchor],
    ]];

    NSString *imageURLString = [self manifestImageURLForItem:item];
    if (imageURLString.length > 0) {
        NSURL *imageURL = [NSURL URLWithString:imageURLString];
        if (imageURL) {
            __weak UIImageView *weakPlaceholder = placeholderIcon;
            [productImageView sd_setImageWithURL:imageURL
                                placeholderImage:nil
                                         options:SDWebImageRetryFailed | SDWebImageScaleDownLargeImages
                                       completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable url) {
                weakPlaceholder.hidden = (image != nil);
            }];
        }
    }
    [identity addArrangedSubview:thumbContainer];

    // Name + Operational Metadata Column
    UIStackView *words = [self verticalStackWithSpacing:6];
    [words setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    NSString *nameText = [self manifestDisplayNameForItem:item index:index];
    UILabel *name = [self labelWithFont:[Styling fontBold:16.5] color:[UIColor ppTextPrimary] lines:0];
    name.text = nameText;
    [words addArrangedSubview:name];

    // Collect useful operational metadata chips (only real non-empty fields!)
    NSMutableArray<UIView *> *chips = [NSMutableArray array];
    NSMutableArray<NSString *> *a11yMetaParts = [NSMutableArray array];

    NSString *variant = [self manifestVariantForItem:item];
    NSString *swatchHex = PPSafeString(item[@"variantColorHex"]);
    if (variant.length > 0) {
        [chips addObject:[self metadataChipWithText:variant symbol:@"swatchpalette" swatchHex:swatchHex forceLTR:NO tinted:YES]];
        [a11yMetaParts addObject:variant];
    }

    NSString *packName = PPSafeString(Language.isRTL ? item[@"quantityGroupNameAr"] : item[@"quantityGroupNameEn"]);
    if (!packName.length) packName = PPSafeString(item[@"quantityGroupName"]);
    NSNumber *unitsPerGroup = [self manifestNumber:item[@"unitsPerGroup"]];
    if (packName.length > 0 && ![PPSafeString(item[@"quantityGroupId"]) isEqualToString:@"single"]) {
        NSString *packLabel = (unitsPerGroup.integerValue > 1)
            ? [NSString stringWithFormat:@"%@ (×%@)", packName, [[self manifestNumberFormatter] stringFromNumber:unitsPerGroup]]
            : packName;
        [chips addObject:[self metadataChipWithText:packLabel symbol:@"shippingbox" swatchHex:nil forceLTR:NO tinted:NO]];
        [a11yMetaParts addObject:packLabel];
    }

    NSString *sku = PPSafeString(item[@"sku"]);
    if (!sku.length) sku = PPSafeString(cachedMeta[@"sku"]);
    NSString *barcode = PPSafeString(item[@"barcode"]);
    if (!barcode.length) barcode = PPSafeString(cachedMeta[@"barcode"]);
    BOOL barcodeEqualsSKU = (sku.length > 0 && barcode.length > 0 &&
                             [barcode.lowercaseString isEqualToString:sku.lowercaseString]);
    if (sku.length > 0) {
        NSString *skuText = [NSString stringWithFormat:@"SKU %@", sku];
        [chips addObject:[self metadataChipWithText:skuText symbol:(barcodeEqualsSKU ? @"barcode" : @"tag") swatchHex:nil forceLTR:YES tinted:NO]];
        [a11yMetaParts addObject:skuText];
    }

    if (barcode.length > 0 && !barcodeEqualsSKU) {
        [chips addObject:[self metadataChipWithText:barcode symbol:@"barcode" swatchHex:nil forceLTR:YES tinted:NO]];
        [a11yMetaParts addObject:barcode];
    }

    NSString *lotNumber = PPSafeString(item[@"lotNumber"]);
    if (lotNumber.length > 0) {
        NSString *lotText = [NSString stringWithFormat:kLang(@"ProFulfillment_ItemLotFormat"), lotNumber];
        [chips addObject:[self metadataChipWithText:lotText symbol:@"number" swatchHex:nil forceLTR:NO tinted:NO]];
        [a11yMetaParts addObject:lotText];
    }

    NSString *category = PPSafeString(item[@"category"]);
    if (!category.length) category = PPSafeString(cachedMeta[@"category"]);
    if (category.length > 0 && chips.count < 3) {
        [chips addObject:[self metadataChipWithText:category symbol:@"square.grid.2x2" swatchHex:nil forceLTR:NO tinted:NO]];
        [a11yMetaParts addObject:category];
    }

    NSString *invMode = PPSafeString(item[@"inventoryMode"]).lowercaseString;
    if ([invMode isEqualToString:@"individual_tracked"] && chips.count < 4) {
        NSString *modeText = kLang(@"ProFulfillment_ItemTrackedUnit");
        [chips addObject:[self metadataChipWithText:modeText symbol:@"pawprint.fill" swatchHex:nil forceLTR:NO tinted:YES]];
        [a11yMetaParts addObject:modeText];
    }

    if (chips.count > 0) {
        UIStackView *chipsContainer = [self verticalStackWithSpacing:6];
        if (accessibleSize) {
            for (UIView *chip in chips) {
                UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[chip, [[UIView alloc] init]]];
                line.axis = UILayoutConstraintAxisHorizontal;
                line.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
                [chipsContainer addArrangedSubview:line];
            }
        } else {
            for (NSUInteger idx = 0; idx < chips.count; idx += 2) {
                UIStackView *chipRow = [[UIStackView alloc] init];
                chipRow.axis = UILayoutConstraintAxisHorizontal;
                chipRow.spacing = 6;
                chipRow.alignment = UIStackViewAlignmentCenter;
                chipRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
                [chipRow addArrangedSubview:chips[idx]];
                if (idx + 1 < chips.count) {
                    [chipRow addArrangedSubview:chips[idx + 1]];
                }
                [chipRow addArrangedSubview:[[UIView alloc] init]];
                [chipsContainer addArrangedSubview:chipRow];
            }
        }
        [words addArrangedSubview:chipsContainer];
    }

    [identity addArrangedSubview:words];
    if (accessibleSize) [words.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
    [row addArrangedSubview:identity];

    // 2. Pick Quantity & Pricing Strip
    NSNumber *quantity = [self manifestNumber:item[@"quantity"]];
    if (quantity.doubleValue <= 0) quantity = [self manifestNumber:item[@"qty"]];
    if (quantity.doubleValue <= 0) quantity = nil;
    NSString *quantityNumText = quantity ? [[self manifestNumberFormatter] stringFromNumber:quantity] : kLang(@"ProFulfillment_ManifestUnavailable");

    NSNumber *unitPrice = [self manifestNumber:item[@"price"]];
    if (!unitPrice) unitPrice = [self manifestNumber:item[@"unitPrice"]];
    BOOL hasValidPrice = unitPrice != nil && unitPrice.doubleValue >= 0 && self.model.currency.length > 0;
    NSString *unitPriceText = hasValidPrice ? [self moneyString:unitPrice.doubleValue] : kLang(@"ProFulfillment_ManifestUnavailable");

    NSNumber *storedLineTotal = [self manifestNumber:item[@"lineTotal"]];
    NSNumber *effectiveLineTotal = storedLineTotal;
    if (!effectiveLineTotal && hasValidPrice && quantity) {
        effectiveLineTotal = @(unitPrice.doubleValue * quantity.doubleValue);
    }
    BOOL showSeparateLineTotal = hasValidPrice && quantity && fabs(quantity.doubleValue - 1.0) > 0.001 && effectiveLineTotal != nil;
    NSString *primaryPriceTitle = showSeparateLineTotal ? kLang(@"ProFulfillment_ManifestLineTotal") : kLang(@"ProFulfillment_ManifestUnitPrice");
    NSString *primaryPriceValue = showSeparateLineTotal ? [self moneyString:effectiveLineTotal.doubleValue] : unitPriceText;

    UIView *metricsStrip = [[UIView alloc] init];
    metricsStrip.backgroundColor = [UIColor ppBackground];
    metricsStrip.layer.cornerRadius = 12;
    metricsStrip.layer.cornerCurve = kCACornerCurveContinuous;

    UIStackView *metrics = [[UIStackView alloc] init];
    metrics.axis = accessibleSize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    metrics.spacing = 10;
    metrics.alignment = accessibleSize ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    metrics.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    metrics.translatesAutoresizingMaskIntoConstraints = NO;

    // Prominent Quantity Capsule
    UIStackView *qtyBadge = [[UIStackView alloc] init];
    qtyBadge.axis = UILayoutConstraintAxisHorizontal;
    qtyBadge.alignment = UIStackViewAlignmentCenter;
    qtyBadge.spacing = 6;
    qtyBadge.layoutMargins = UIEdgeInsetsMake(6, 10, 6, 10);
    qtyBadge.layoutMarginsRelativeArrangement = YES;
    qtyBadge.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.10];
    qtyBadge.layer.cornerRadius = 9;
    qtyBadge.layer.cornerCurve = kCACornerCurveContinuous;
    qtyBadge.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [qtyBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *qtyTitle = [self labelWithFont:[Styling fontMedium:12] color:[UIColor ppTextSecondary] lines:0];
    qtyTitle.text = kLang(@"ProFulfillment_ManifestQuantity");
    UILabel *qtyVal = [self labelWithFont:[Styling fontBold:15] color:[UIColor ppPrimary] lines:0];
    qtyVal.text = quantity ? [NSString stringWithFormat:@"×%@", quantityNumText] : quantityNumText;
    [qtyBadge addArrangedSubview:qtyTitle];
    [qtyBadge addArrangedSubview:qtyVal];
    [metrics addArrangedSubview:qtyBadge];

    if (showSeparateLineTotal) {
        UILabel *unitSub = [self labelWithFont:[Styling fontRegular:12.5] color:[UIColor ppTextSecondary] lines:0];
        unitSub.text = [NSString stringWithFormat:@"%@: %@", kLang(@"ProFulfillment_ManifestUnitPrice"), unitPriceText];
        [metrics addArrangedSubview:unitSub];
    }

    if (!accessibleSize) {
        UIView *spacer = [[UIView alloc] init];
        [spacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
        [metrics addArrangedSubview:spacer];
    }

    UIStackView *priceMetric = [self verticalStackWithSpacing:1];
    [priceMetric setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [priceMetric setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *priceTitle = [self labelWithFont:[Styling fontMedium:11.5] color:[UIColor ppTextSecondary] lines:0];
    priceTitle.text = primaryPriceTitle;
    priceTitle.textAlignment = accessibleSize ? Language.alignmentForCurrentLanguage : (Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight);
    UILabel *priceValue = [self labelWithFont:[Styling fontBold:17] color:[UIColor ppTextPrimary] lines:0];
    priceValue.text = primaryPriceValue;
    priceValue.textAlignment = priceTitle.textAlignment;
    [priceMetric addArrangedSubview:priceTitle];
    [priceMetric addArrangedSubview:priceValue];
    [metrics addArrangedSubview:priceMetric];

    [metricsStrip addSubview:metrics];
    [NSLayoutConstraint activateConstraints:@[
        [metrics.leadingAnchor constraintEqualToAnchor:metricsStrip.leadingAnchor constant:10],
        [metrics.trailingAnchor constraintEqualToAnchor:metricsStrip.trailingAnchor constant:-10],
        [metrics.topAnchor constraintEqualToAnchor:metricsStrip.topAnchor constant:8],
        [metrics.bottomAnchor constraintEqualToAnchor:metricsStrip.bottomAnchor constant:-8],
    ]];
    [row addArrangedSubview:metricsStrip];

    // Accessibility Summary
    NSMutableArray<NSString *> *a11yAll = [NSMutableArray arrayWithObject:nameText];
    [a11yAll addObjectsFromArray:a11yMetaParts];
    [a11yAll addObject:[NSString stringWithFormat:@"%@: %@", qtyTitle.text, quantityNumText]];
    if (showSeparateLineTotal) {
        [a11yAll addObject:[NSString stringWithFormat:@"%@: %@", kLang(@"ProFulfillment_ManifestUnitPrice"), unitPriceText]];
    }
    [a11yAll addObject:[NSString stringWithFormat:@"%@: %@", primaryPriceTitle, primaryPriceValue]];
    row.isAccessibilityElement = YES;
    row.accessibilityTraits = UIAccessibilityTraitStaticText;
    row.accessibilityLabel = [a11yAll componentsJoinedByString:@". "];
    row.accessibilityIdentifier = [NSString stringWithFormat:@"fulfillment.manifest.%ld", (long)index];
    return row;
}

- (UIButton *)buttonForAction:(NSString *)action {
    UIButton *button = [self recoveryButton:[self displayNameForAction:action] selector:@selector(actionTapped:)];
    button.accessibilityIdentifier = action;
    button.backgroundColor = [UIColor ppPrimary];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    return button;
}

#pragma mark - Data Formatting

- (NSString *)primaryOrderTitle {
    NSString *orderNumber = self.model.parentOrderNumber.length > 0 ? self.model.parentOrderNumber : [self shortID:self.model.fulfillmentID length:14];
    return [NSString stringWithFormat:@"%@ %@", kLang(@"Fulfillment_OrderID"), orderNumber.length > 0 ? orderNumber : @"-"];
}

- (NSString *)shortID:(NSString *)value length:(NSUInteger)length {
    if (value.length == 0) return @"-";
    return [value substringToIndex:MIN(length, value.length)];
}

- (NSString *)moneyString:(double)value {
    if (!self.model.currency.length) return kLang(@"ProFulfillment_MoneyUnavailable");
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:[Language isRTL] ? @"ar_QA" : @"en_QA"];
    formatter.numberStyle = NSNumberFormatterCurrencyStyle;
    formatter.currencyCode = self.model.currency;
    return [formatter stringFromNumber:@(value)] ?: @"—";
}

- (NSString *)mediumDateString:(NSDate *)date {
    if (!date) return @"—";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:[Language isRTL] ? @"ar_QA" : @"en_QA"];
    formatter.dateStyle = NSDateFormatterMediumStyle;
    formatter.timeStyle = NSDateFormatterShortStyle;
    return [formatter stringFromDate:date];
}

- (NSString *)eventDateString:(id)value {
    NSDate *date = [value isKindOfClass:NSDate.class] ? value : ([value respondsToSelector:@selector(dateValue)] ? [value dateValue] : nil);
    return date ? [self mediumDateString:date] : @"";
}

#pragma mark - Events

- (void)observeFulfillment {
    [self.fulfillmentListener remove];
    self.fulfillmentListener = nil;
    NSUInteger generation = ++self.fulfillmentListenerGeneration;
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *fulfillmentID = self.model.fulfillmentID ?: @"";
    self.listenerUID = uid;
    self.hasLiveFulfillmentState = NO;
    self.liveMessage = kLang(@"ProFulfillment_CheckingOrder");
    [self refreshActionBarFromLiveFulfillment];
    if (!uid.length || !fulfillmentID.length) return;
    __weak typeof(self) weakSelf = self;
    self.fulfillmentListener = [[PPFulfillmentManager sharedManager] observeFulfillmentWithID:fulfillmentID stateHandler:^(PPFulfillmentModel *model, NSError *error, BOOL fromCache) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.fulfillmentListenerGeneration || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid] || ![self.listenerUID isEqualToString:uid]) return;
        BOOL owns = [self isOwnedModel:model uid:uid];
        if (self.partnerDeliverySheet && (error || !owns || ![model.fulfillmentID isEqualToString:fulfillmentID] ||
            (!fromCache && ![model.status isEqualToString:@"ready_for_pickup"]))) {
            [self dismissStaleDeliverySheet];
        }
        self.hasLiveFulfillmentState = !error && model && !fromCache && owns;
        self.liveMessage = kLang(error || !model || !owns ? @"ProFulfillment_OrderUnavailable" : (fromCache ? @"ProFulfillment_CachedOrder" : @"ProFulfillment_ServerConfirmed"));
        if (!error && owns && [model.fulfillmentID isEqualToString:fulfillmentID]) {
            if (self.deliveryRequestRejected && self.hasLiveFulfillmentState &&
                ![model.status isEqualToString:@"ready_for_pickup"]) {
                self.deliveryRequestRejected = NO;
                self.operationMessage = nil;
            }
            if (self.hasLiveFulfillmentState && [self.model.status isEqualToString:@"delivery_requested"] &&
                ![model.status isEqualToString:self.model.status] && !self.pendingAction.length) self.operationMessage = nil;
            BOOL announceAlert = self.hasLiveFulfillmentState && [model.status isEqualToString:@"delivery_requested"] &&
                [model.deliveryOfferStatus isEqualToString:@"unconfirmed"] &&
                ![self.model.deliveryOfferStatus isEqualToString:@"unconfirmed"];
            self.model = model;
            self.mayDisplayDossier = YES;
            if (self.hasLiveFulfillmentState &&
                self.pendingAction.length > 0 &&
                self.pendingTargetStatus.length > 0 &&
                [self observedPendingTarget:model] &&
                (!self.pendingDriverUID.length || [self.pendingDriverUID isEqualToString:model.deliveryUserId])) {
                self.submitting = NO;
                self.operationGeneration += 1;
                [self finishObservedFulfillmentAction];
            }
            [self renderDossier];
            if (announceAlert && self.view.window && !self.presentedViewController)
                UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, kLang(@"ProDispatch_AlertUnconfirmed"));
        } else {
            self.mayDisplayDossier = NO;
            [self.journeyView stopAnimations];
            self.journeyView = nil;
            // Authorization loss removes the previously displayed private dossier.
            self.currentEvents = @[];
            for (UIView *view in self.stack.arrangedSubviews.copy) { [self.stack removeArrangedSubview:view]; [view removeFromSuperview]; }
            [self refreshActionBarFromLiveFulfillment];
        }
    }];
}

- (BOOL)isOwnedModel:(PPFulfillmentModel *)model uid:(NSString *)uid {
    return model && uid.length && (([model.ownerType isEqualToString:@"partner"] && [model.ownerID isEqualToString:uid]) || [PPFulfillmentManager isOfficialPlatformFulfillment:model forUID:uid]);
}

- (void)observeEvents {
    [self.eventsListener remove];
    NSUInteger generation = ++self.eventsListenerGeneration;
    NSString *uid = self.listenerUID ?: @"";
    if (!uid.length || !self.model.fulfillmentID.length) return;
    __weak typeof(self) weakSelf = self;
    self.eventsListener = [[PPFulfillmentManager sharedManager] observeEventsForFulfillmentID:self.model.fulfillmentID stateHandler:^(NSArray<NSDictionary *> *events, NSError *error, BOOL fromCache) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || generation != self.eventsListenerGeneration || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid] || ![self.listenerUID isEqualToString:uid]) return;
            self.eventsLoaded = YES;
            self.eventsError = error;
            self.eventsFromCache = fromCache;
            self.currentEvents = events ?: @[];
            if (self.mayDisplayDossier) [self renderEvents:self.currentEvents];
        });
    }];
}

- (void)renderEvents:(NSArray<NSDictionary *> *)events {
    if (!self.eventsContainer) return;
    [self.eventsContainer.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    UIStackView *content = [self verticalStackWithSpacing:16];
    [self.eventsContainer addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:self.eventsContainer.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:self.eventsContainer.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:self.eventsContainer.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:self.eventsContainer.bottomAnchor],
    ]];
    NSString *message = !self.eventsLoaded ? kLang(@"Fulfillment_Loading") : (self.eventsError ? kLang(@"ProFulfillment_HistoryError") : (self.eventsFromCache ? kLang(@"ProFulfillment_CachedHistory") : (events.count ? kLang(@"ProFulfillment_HistoryCaption") : kLang(@"Fulfillment_NoEvents"))));
    UILabel *state = [self labelWithFont:[Styling fontRegular:14] color:[UIColor ppTextSecondary] lines:0];
    state.text = message;
    [content addArrangedSubview:state];
    if (self.eventsError || self.eventsFromCache) [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_RefreshHistory") selector:@selector(refreshHistory:)]];
    for (id event in events) if ([event isKindOfClass:NSDictionary.class]) [content addArrangedSubview:[self eventRow:event]];
}

- (void)refreshHistory:(UIButton *)sender {
    self.eventsLoaded = NO;
    self.eventsError = nil;
    [self renderEvents:self.currentEvents];
    [self observeEvents];
}

- (UIView *)eventRow:(NSDictionary *)event {
    UIStackView *row = [self verticalStackWithSpacing:4];
    NSString *action = PPSafeString(event[@"action"]);
    UILabel *title = [self labelWithFont:[Styling fontBold:16] color:[UIColor ppTextPrimary] lines:0];
    title.text = action.length ? [self displayNameForAction:action] : kLang(@"ProFulfillment_StatusUpdate");
    [row addArrangedSubview:title];
    NSString *from = PPSafeString(event[@"fromStatus"]);
    NSString *to = PPSafeString(event[@"toStatus"]);
    if (to.length) {
        UILabel *change = [self labelWithFont:[Styling fontRegular:15] color:[UIColor ppTextSecondary] lines:0];
        change.text = from.length ? [NSString stringWithFormat:kLang(@"ProFulfillment_StatusChange"), [PPFulfillmentModel displayNameForStatus:from], [PPFulfillmentModel displayNameForStatus:to]] : [PPFulfillmentModel displayNameForStatus:to];
        [row addArrangedSubview:change];
    }
    NSString *note = PPSafeString(event[@"note"]);
    if (!note.length) note = PPSafeString(PPSafeDict(event[@"metadata"])[@"note"]);
    if (note.length) { UILabel *label = [self labelWithFont:[Styling fontRegular:14] color:[UIColor ppTextSecondary] lines:0]; label.text = note; [row addArrangedSubview:label]; }
    UILabel *date = [self labelWithFont:[Styling fontRegular:13] color:[UIColor ppTextSecondary] lines:0];
    date.text = [self eventDateString:event[@"createdAt"]];
    [row addArrangedSubview:date];
    return row;
}

#pragma mark - Actions

- (NSString *)displayNameForAction:(NSString *)action {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"accept":            @"Fulfillment_Accept",
            @"reject":            @"Fulfillment_Reject",
            @"start_preparing":   @"Fulfillment_StartPreparing",
            @"mark_ready":        @"Fulfillment_MarkReady",
            @"request_delivery":  @"Fulfillment_RequestDelivery",
            @"confirm_handover":  @"Fulfillment_ConfirmHandover",
            @"cancel_request":    @"Fulfillment_CancelRequest",
        };
    });
    NSString *key = map[action];
    return key.length > 0 ? kLang(key) : kLang(@"ProFulfillment_StatusUpdate");
}

- (NSString *)displayNameForStatusValue:(NSString *)status { return [PPFulfillmentModel displayNameForStatus:status]; }

- (void)actionTapped:(UIButton *)sender {
    NSString *action = sender.accessibilityIdentifier;
    if (self.submitting || self.pendingAction.length || !self.hasLiveFulfillmentState || ![self.model.availableActions containsObject:action]) return;
    [self confirmAction:action];
}

- (BOOL)confirmAction:(NSString *)action {
    return [self confirmAction:action pickupBranchID:nil pickupSelectionResolved:NO];
}

- (BOOL)confirmAction:(NSString *)action pickupBranchID:(NSString *)pickupBranchID pickupSelectionResolved:(BOOL)pickupSelectionResolved {
    if (self.submitting || self.pendingAction.length || self.presentedViewController || !self.hasLiveFulfillmentState || ![self.model.availableActions containsObject:action]) return NO;
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *source = [self.model.status copy];
    NSString *target = [PPFulfillmentModel targetStatusForAction:action];
    NSString *fulfillmentID = [self.model.fulfillmentID copy];
    if (!target.length || ![self isOwnedModel:self.model uid:uid]) return NO;
    BOOL official = [PPFulfillmentManager isOfficialPlatformFulfillment:self.model forUID:uid];
    if (official && [action isEqualToString:@"request_delivery"] && !pickupSelectionResolved) {
        __weak typeof(self) weakSelf = self;
        PPFulfillmentPickupStoreViewController *picker = [[PPFulfillmentPickupStoreViewController alloc]
            initWithFulfillment:self.model completion:^(NSString *branchID) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid] ||
                !self.hasLiveFulfillmentState || ![self.model.fulfillmentID isEqualToString:fulfillmentID] ||
                ![self.model.status isEqualToString:source] || ![self.model.availableActions containsObject:action] ||
                ![self isOwnedModel:self.model uid:uid] || ![PPFulfillmentManager isOfficialPlatformFulfillment:self.model forUID:uid]) {
                self.operationMessage = kLang(@"ProFulfillment_StateChanged");
                [self observeFulfillment];
                return;
            }
            [self confirmAction:action pickupBranchID:branchID pickupSelectionResolved:YES];
        }];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
        navigation.modalPresentationStyle = UIModalPresentationPageSheet;
        navigation.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        navigation.sheetPresentationController.prefersGrabberVisible = YES;
        [self presentViewController:navigation animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
        return NO;
    } else if (!official && [action isEqualToString:@"request_delivery"] && !pickupSelectionResolved) {
        NSUInteger sessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
        __weak typeof(self) weakSelf = self;
        PPFulfillmentPickupStoreViewController *picker = [[PPFulfillmentPickupStoreViewController alloc]
            initWithPartnerFulfillment:self.model completion:^(NSDictionary<NSString *, NSString *> *choice) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || sessionGeneration != PPProSessionCoordinator.shared.sessionGeneration) return;
            NSString *branchID = choice[@"pickupBranchId"];
            if (self.submitting || self.pendingAction.length || !branchID.length ||
                ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid] ||
                !self.hasLiveFulfillmentState || ![self.model.fulfillmentID isEqualToString:fulfillmentID] ||
                ![self.model.status isEqualToString:source] || ![self.model.availableActions containsObject:action] ||
                ![self.model.ownerType isEqualToString:@"partner"] || ![self isOwnedModel:self.model uid:uid]) {
                self.operationMessage = kLang(@"ProFulfillment_StateChanged");
                [self observeFulfillment];
                return;
            }
            self.pendingDeliveryChoice = choice;
            if (![self submitFulfillmentAction:action fromStatus:source targetStatus:target
                                fulfillmentID:fulfillmentID uid:uid official:NO pickupBranchID:branchID note:nil]) {
                self.pendingDeliveryChoice = nil;
            }
        }];
        __weak PPProRootTabBarController *root = [self pp_resolveRootTabBarController];
        BOOL (^allowed)(NSString *) = ^BOOL(NSString *route) {
            __strong typeof(weakSelf) self = weakSelf;
            return self && root && sessionGeneration == PPProSessionCoordinator.shared.sessionGeneration &&
                self.navigationController && [self pp_resolveRootTabBarController] == root &&
                [[PPProSessionCoordinator.shared activeUID] isEqualToString:uid] &&
                self.hasLiveFulfillmentState && [self.model.fulfillmentID isEqualToString:fulfillmentID] &&
                [self.model.status isEqualToString:source] && [self isOwnedModel:self.model uid:uid] &&
                [root canOpenFulfillmentSetup:route];
        };
        picker.canOpenSetup = allowed;
        picker.openSetup = ^(NSString *route) {
            if (allowed(route)) [root openFulfillmentSetup:route inNavigationController:weakSelf.navigationController];
            else [weakSelf observeFulfillment];
        };
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
        self.partnerDeliverySheet = navigation;
        navigation.modalPresentationStyle = UIModalPresentationPageSheet;
        navigation.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        navigation.sheetPresentationController.prefersGrabberVisible = YES;
        [self presentViewController:navigation animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
        return NO;
    }

    // Positive forward transitions are already confirmed by the slide action dock
    // (or pickup branch selection), so execute immediately without a redundant alert.
    BOOL destructive = [action isEqualToString:@"reject"] || [action isEqualToString:@"cancel_request"];
    if (!destructive) {
        return [self submitFulfillmentAction:action
                                  fromStatus:source
                                targetStatus:target
                               fulfillmentID:fulfillmentID
                                         uid:uid
                                    official:official
                              pickupBranchID:pickupBranchID
                                        note:nil];
    }

    self.reviewRequiresNote = NO;
    NSString *message = [NSString stringWithFormat:kLang(@"ProFulfillment_ReviewTransition"), self.model.statusDisplayName, [PPFulfillmentModel displayNameForStatus:target]];
    if (official) message = [message stringByAppendingFormat:@"\n\n%@", kLang(@"Fulfillment_StaffNoteMessage")];

    NSString *placeholder = kLang(@"Fulfillment_NoteOptional");
    NSString *confirmTitle = [self displayNameForAction:action];
    NSString *cancelTitle = kLang(@"ProFulfillment_KeepOrder");

    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showTextFieldAlertIn:self
                                  title:confirmTitle
                               subtitle:message
                            placeholder:placeholder
                            initialText:nil
                            confirmText:confirmTitle
                             cancelText:cancelTitle
                            destructive:YES
                             completion:^(NSString * _Nullable text, BOOL didConfirm) {
        if (!didConfirm) return;
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self submitFulfillmentAction:action
                           fromStatus:source
                         targetStatus:target
                        fulfillmentID:fulfillmentID
                                  uid:uid
                             official:official
                       pickupBranchID:pickupBranchID
                                 note:text];
    }];
    return NO;
}

- (BOOL)submitFulfillmentAction:(NSString *)action
                     fromStatus:(NSString *)source
                   targetStatus:(NSString *)target
                  fulfillmentID:(NSString *)fulfillmentID
                            uid:(NSString *)uid
                       official:(BOOL)official
                 pickupBranchID:(NSString *)pickupBranchID
                           note:(NSString *)rawNote {
    NSString *note = [rawNote ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid] || !self.hasLiveFulfillmentState || ![self.model.fulfillmentID isEqualToString:fulfillmentID] || ![self.model.status isEqualToString:source] || ![self.model.availableActions containsObject:action] || official != [PPFulfillmentManager isOfficialPlatformFulfillment:self.model forUID:uid]) {
        self.operationMessage = kLang(@"ProFulfillment_StateChanged");
        [self observeFulfillment];
        return NO;
    }
    if (note.length < 3) {
        note = [PPFulfillmentModel autoGeneratedNoteForAction:action targetStatus:target];
    }
    if (note.length > 512) {
        note = [note substringToIndex:512];
    }
    self.pendingAction = action;
    self.pendingFromStatus = source;
    self.pendingTargetStatus = target;
    self.pendingNote = note;
    self.pendingUID = uid;
    self.pendingPickupBranchID = pickupBranchID;
    self.pendingDriverUID = [action isEqualToString:@"confirm_handover"] ? self.model.deliveryUserId : nil;
    self.commandAccepted = NO;
    [self executeAction:action note:note];
    return YES;
}

- (void)executeAction:(NSString *)action note:(NSString *)note {
    if (self.submitting || !self.pendingAction.length || ![action isEqualToString:self.pendingAction] || ![note ?: @"" isEqualToString:self.pendingNote ?: @""]) return;
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (![uid isEqualToString:self.pendingUID] || ![self isOwnedModel:self.model uid:uid]) return;
    if (!self.hasLiveFulfillmentState) {
        self.operationMessage = kLang(@"ProFulfillment_RetryNeedsLive");
        [self refreshActionBarFromLiveFulfillment];
        return;
    }
    self.submitting = YES;
    self.deliveryRequestRejected = NO;
    self.operationMessage = nil;
    NSUInteger generation = ++self.operationGeneration;
    [self refreshActionBarFromLiveFulfillment];
    __weak typeof(self) weakSelf = self;
    [self performCanonicalFulfillmentAction:action note:note completion:^(BOOL success, NSString *message, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.operationGeneration || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:self.pendingUID]) return;
        self.submitting = NO;
        if (!success) {
            BOOL callableError = [error.domain isEqualToString:FIRFunctionsErrorDomain];
            NSString *serverMessage = [message ?: error.localizedDescription ?: @"" lowercaseString];
            BOOL staleStatus = (callableError && error.code == FIRFunctionsErrorCodeFailedPrecondition &&
                [serverMessage containsString:@"fulfillment status changed"]);
            BOOL localConflict = [error.domain isEqualToString:@"PurePetsPro.Fulfillment"] && error.code == 409;
            BOOL localRejection = [error.domain isEqualToString:@"PPFulfillmentManager"] &&
                [@[@400, @401, @403, @404, @422] containsObject:@(error.code)];
            BOOL definitiveRejection = callableError && [@[@(FIRFunctionsErrorCodeFailedPrecondition),
                @(FIRFunctionsErrorCodePermissionDenied), @(FIRFunctionsErrorCodeUnauthenticated),
                @(FIRFunctionsErrorCodeInvalidArgument), @(FIRFunctionsErrorCodeNotFound),
                @(FIRFunctionsErrorCodeAlreadyExists)] containsObject:@(error.code)];
            if (staleStatus || localConflict || localRejection || definitiveRejection) {
                BOOL rejectedPickup = [action isEqualToString:@"request_delivery"] && self.pendingPickupBranchID.length > 0;
                [self clearPendingIntent];
                self.operationMessage = staleStatus || localConflict ? kLang(@"ProFulfillment_StateChanged") : (localRejection ? kLang(@"ProFulfillment_ActionDenied") : [self blockerMessageForError:error serverMessage:serverMessage]);
                self.deliveryRequestRejected = rejectedPickup;
                if (rejectedPickup) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.operationMessage);
                [self observeFulfillment];
            } else {
                // Preserve the frozen source/action/note. Manager derives the same durable intent ID on retry.
                self.operationMessage = kLang([error.domain isEqualToString:@"PPFulfillmentManager"] && error.code == 502 ? @"ProFulfillment_InvalidReceipt" : @"ProFulfillment_ActionUncertain");
                [self refreshActionBarFromLiveFulfillment];
            }
            return;
        }
        self.commandAccepted = YES;
        [self verifyPendingIntent];
    }];
}

- (NSString *)blockerMessageForError:(NSError *)error serverMessage:(NSString *)serverMessage {
    NSDictionary *details = PPSafeDict(error.userInfo[FIRFunctionsErrorDetailsKey]);
    NSString *domainCode = PPSafeString(details[@"domainCode"]);
    // These codes belong to Infra's cancellation engine, not to a local status machine.
    NSDictionary<NSString *, NSString *> *reasons = @{
        @"FULFILLMENT_RETURN_REQUIRED": @"ProFulfillment_ReturnRequired",
        @"FULFILLMENT_RESERVATION_REVIEW_REQUIRED": @"ProFulfillment_ReservationReview",
        @"FULFILLMENT_CANCELLATION_REVIEW_REQUIRED": @"ProFulfillment_CancellationReview",
        @"FULFILLMENT_CASH_RECONCILIATION_REQUIRED": @"ProFulfillment_CashReview",
        @"FULFILLMENT_DELIVERY_EVIDENCE_REQUIRED": @"ProFulfillment_DeliveryEvidenceRequired",
        @"DRIVER_ASSIGNMENT_CHANGED": @"ProFulfillment_StateChanged",
        @"PICKUP_STORE_UNAVAILABLE": @"ProPickup_SelectionInvalid",
        @"PICKUP_STORE_OUT_OF_SCOPE": @"ProPickup_Denied",
        @"PICKUP_STORE_ADDRESS_REQUIRED": @"ProPickup_AddressRequired",
        @"PARTNER_NO_ACTIVE_DELIVERY_FLEET": @"ProFulfillment_Error_NoActiveDeliveryFleet",
        @"PARTNER_NO_AVAILABLE_DRIVER": @"ProDispatch_NoDriver",
        @"PARTNER_FLEET_PAUSED": @"ProDispatch_Paused",
        @"PURE_PETS_DELIVERY_UNAVAILABLE": @"ProDispatch_PurePetsUnavailable",
        @"DELIVERY_FLEET_LIMIT": @"ProDispatch_Capacity",
        @"PICKUP_STORE_CHANGED": @"ProPickup_SelectionInvalid",
        @"DELIVERY_ROUTE_CHANGED": @"ProDispatch_Changed"
    };
    NSString *key = reasons[domainCode];
    if (key.length) return kLang(key);
    // Released provider preconditions predate domain codes; match only their known messages.
    if (error.code == FIRFunctionsErrorCodeInvalidArgument &&
        [serverMessage containsString:@"pickupbranchid is only supported for an official staff delivery request"]) {
        return kLang(@"ProFulfillment_PartnerPickupUnavailable");
    }
    if ([serverMessage containsString:@"payment must be confirmed"]) return kLang(@"ProFulfillment_PaymentRequired");
    if ([serverMessage containsString:@"no delivery driver has been assigned"]) return kLang(@"ProFulfillment_DriverRequired");
    if ([serverMessage containsString:@"fulfillmentversion 1"] || [serverMessage containsString:@"parent order"] || [serverMessage containsString:@"parent projection"]) return kLang(@"ProFulfillment_OrderReviewRequired");
    if (error.code == FIRFunctionsErrorCodePermissionDenied || error.code == FIRFunctionsErrorCodeUnauthenticated) return kLang(@"ProFulfillment_ActionDenied");
    if (error.code == FIRFunctionsErrorCodeNotFound) return kLang(@"ProFulfillment_OrderUnavailable");
    return kLang(@"ProFulfillment_ActionBlocked");
}

- (void)clearPendingIntent {
    self.pendingAction = nil; self.pendingFromStatus = nil; self.pendingTargetStatus = nil;
    self.pendingNote = nil; self.pendingUID = nil; self.commandAccepted = NO;
    self.pendingPickupBranchID = nil;
    self.pendingDeliveryChoice = nil;
    self.pendingDriverUID = nil;
}

- (void)verifyPendingIntent {
    if (self.submitting || !self.pendingAction.length || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:self.pendingUID]) return;
    self.submitting = YES;
    NSUInteger generation = ++self.operationGeneration;
    NSString *uid = self.pendingUID;
    NSString *fulfillmentID = self.model.fulfillmentID;
    [self refreshActionBarFromLiveFulfillment];
    __weak typeof(self) weakSelf = self;
    [[PPFulfillmentManager sharedManager] fetchFulfillmentWithID:fulfillmentID completion:^(PPFulfillmentModel *model, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.operationGeneration || ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;
        self.submitting = NO;
        if (error || ![self isOwnedModel:model uid:uid] || ![model.fulfillmentID isEqualToString:fulfillmentID]) {
            self.hasLiveFulfillmentState = NO;
            BOOL denied = error.code == FIRFirestoreErrorCodePermissionDenied || error.code == FIRFirestoreErrorCodeUnauthenticated;
            self.operationMessage = kLang(denied ? @"ProFulfillment_ActionDenied" : @"ProFulfillment_ReadbackPending");
            if (denied) {
                [self clearPendingIntent];
                self.mayDisplayDossier = NO;
                [self renderDossier];
            } else [self refreshActionBarFromLiveFulfillment];
            return;
        }
        self.model = model;
        self.mayDisplayDossier = YES;
        self.hasLiveFulfillmentState = YES;
        if (self.pendingDriverUID && ![model.deliveryUserId isEqualToString:self.pendingDriverUID]) {
            [self clearPendingIntent];
            self.operationMessage = kLang(@"ProFulfillment_StateChanged");
        } else if ([self observedPendingTarget:model] &&
                   (self.commandAccepted || self.pendingPickupBranchID.length)) {
            [self finishObservedFulfillmentAction];
        } else if (![model.status isEqualToString:self.pendingFromStatus] && ![model.status isEqualToString:self.pendingTargetStatus]) {
            [self clearPendingIntent];
            self.operationMessage = kLang(@"ProFulfillment_ResultChanged");
        } else {
            self.operationMessage = kLang(self.commandAccepted ? @"ProFulfillment_ReadbackPending" : @"ProFulfillment_ActionUncertain");
        }
        [self renderDossier];
    }];
}

- (void)presentMarketplaceBranchPickerForAction:(NSString *)action note:(NSString *)note {
    __weak typeof(self) weakSelf = self;
    PPMarketplaceBranchesViewController *picker =
        [[PPMarketplaceBranchesViewController alloc] initForSelectionWithCompletion:^(PPMarketplaceBranch *branch) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [PPHUD showIndeterminateIn:self.view title:kLang(@"Fulfillment_Updating") subtitle:nil];
        [self executeMarketplaceDeliveryRequestWithAction:action note:note branch:branch];
    }];
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:picker];
    navigationController.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 16.0, *)) {
        UISheetPresentationControllerDetent *detent =
            [UISheetPresentationControllerDetent customDetentWithIdentifier:@"marketplacePickupBranch89"
                                                                   resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
            return context.maximumDetentValue * 0.89;
        }];
        navigationController.sheetPresentationController.detents = @[detent];
        navigationController.sheetPresentationController.prefersGrabberVisible = YES;
        navigationController.sheetPresentationController.preferredCornerRadius = 30.0;
    } else if (@available(iOS 15.0, *)) {
        navigationController.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        navigationController.sheetPresentationController.prefersGrabberVisible = YES;
    }
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)executeMarketplaceDeliveryRequestWithAction:(NSString *)action
                                               note:(NSString *)note
                                             branch:(PPMarketplaceBranch *)branch {
    __weak typeof(self) weakSelf = self;
    [self fetchParentOrderDataWithCompletion:^(NSDictionary * _Nullable orderData, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (error || orderData.count == 0) {
            [PPHUD dismiss];
            [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:error.localizedDescription ?: kLang(@"DeliveryCompany_Error_Generic")];
            return;
        }

        // Fulfillment V1 owns delivery through providerTransitionFulfillment.
        // The legacy company-delivery callable is fenced by Infra for V1 parents.
        if ([self isFulfillmentV1ParentOrderData:orderData]) {
            [self executeStandardFulfillmentAction:action note:note];
            return;
        }

        NSMutableDictionary *pickupAddress = [[branch pickupAddressPayload] mutableCopy];
        NSMutableDictionary *dropoffAddress = [[self firstAddressPayloadInDictionary:orderData
                                                                                keys:@[@"shippingAddressSnapshot", @"deliveryRequestAddressSnapshot", @"shippingAddress", @"deliveryAddress", @"address"]] mutableCopy];

        NSString *requestNote = note.length > 0
            ? note
            : [self firstStringInDictionary:orderData keys:@[@"deliveryNotes", @"notes", @"note"]];

        [self performCanonicalFulfillmentAction:action note:note completion:^(BOOL transitionSucceeded, NSString *message, NSError *transitionError) {
            __strong typeof(weakSelf) innerSelf = weakSelf;
            if (!innerSelf) return;
            if (!transitionSucceeded) {
                [PPHUD dismiss];
                [PPAlertHelper showErrorIn:innerSelf title:kLang(@"Error") subtitle:message ?: transitionError.localizedDescription];
                return;
            }

            [[PPDeliveryCompanyService shared] createRequestForOrderID:innerSelf.model.parentOrderId
                                                              companyID:nil
                                                  marketplaceProviderID:innerSelf.model.ownerID
                                                              branchID:branch.branchID
                                                          pickupAddress:pickupAddress.copy
                                                         dropoffAddress:dropoffAddress.copy
                                                            deliveryFee:[innerSelf firstNumberInDictionary:orderData keys:@[@"shippingFee", @"deliveryFee", @"shippingCost"]]
                                                          paymentStatus:[innerSelf firstStringInDictionary:orderData keys:@[@"paymentStatus"]]
                                                        paymentProvider:[innerSelf firstStringInDictionary:orderData keys:@[@"paymentProvider"]]
                                                           deliveryNote:requestNote
                                                             completion:^(__unused NSDictionary * _Nullable result, NSError * _Nullable requestError) {
                if (requestError && ![innerSelf shouldIgnoreExistingCompanyRequestError:requestError]) {
                    [PPHUD dismiss];
                    [PPAlertHelper showErrorIn:innerSelf title:kLang(@"Error") subtitle:requestError.localizedDescription ?: kLang(@"DeliveryCompany_Error_Generic")];
                    return;
                }
                [innerSelf finishSuccessfulFulfillmentAction];
            }];
        }];
    }];
}

- (BOOL)isFulfillmentV1ParentOrderData:(NSDictionary *)orderData {
    id rawVersion = [orderData isKindOfClass:NSDictionary.class] ? orderData[@"fulfillmentVersion"] : nil;
    return [rawVersion respondsToSelector:@selector(integerValue)] && [rawVersion integerValue] == 1;
}

- (void)fetchParentOrderDataWithCompletion:(void (^)(NSDictionary * _Nullable orderData, NSError * _Nullable error))completion {
    NSString *orderID = self.model.parentOrderId ?: @"";
    if (orderID.length == 0) {
        NSError *error = [NSError errorWithDomain:@"PurePetsPro.Fulfillment"
                                             code:1
                                         userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Generic")}];
        if (completion) completion(nil, error);
        return;
    }

    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db) {
        NSError *unauth = [NSError errorWithDomain:PPProSessionCoordinatorErrorDomain
                                              code:PPProSessionCoordinatorErrorTransitionRequired
                                          userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Generic")}];
        if (completion) completion(nil, unauth);
        return;
    }
    FIRDocumentReference *reference = [[db collectionWithPath:@"Orders"] documentWithPath:orderID];
    [reference getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                if (completion) completion(nil, error);
                return;
            }
            if (!snapshot.exists) {
                NSError *notFound = [NSError errorWithDomain:@"PurePetsPro.Fulfillment"
                                                        code:2
                                                    userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Generic")}];
                if (completion) completion(nil, notFound);
                return;
            }
            if (completion) completion(PPSafeDict(snapshot.data), nil);
        });
    }];
}

- (NSDictionary *)firstAddressPayloadInDictionary:(NSDictionary *)dictionary keys:(NSArray<NSString *> *)keys {
    for (NSString *key in keys) {
        NSDictionary *address = [self addressPayloadFromValue:dictionary[key]];
        if (address.count > 0) {
            return address;
        }
    }
    return @{};
}

- (NSDictionary *)addressPayloadFromValue:(id)value {
    if ([value isKindOfClass:NSDictionary.class]) {
        return (NSDictionary *)value;
    }
    NSString *stringValue = [value isKindOfClass:NSString.class] ? [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if (stringValue.length > 0) {
        return @{@"displayName": stringValue};
    }
    return @{};
}

- (NSString *)firstStringInDictionary:(NSDictionary *)dictionary keys:(NSArray<NSString *> *)keys {
    for (NSString *key in keys) {
        NSString *value = PPSafeString(dictionary[key]);
        if (value.length > 0) {
            return value;
        }
    }
    return @"";
}

- (double)firstNumberInDictionary:(NSDictionary *)dictionary keys:(NSArray<NSString *> *)keys {
    for (NSString *key in keys) {
        id value = dictionary[key];
        if ([value respondsToSelector:@selector(doubleValue)]) {
            return [value doubleValue];
        }
    }
    return 0.0;
}

- (BOOL)shouldIgnoreExistingCompanyRequestError:(NSError *)error {
    NSString *message = [error.localizedDescription lowercaseString];
    return [message containsString:@"already exists"] || [message containsString:@"already-exists"];
}

- (void)executeStandardFulfillmentAction:(NSString *)action note:(NSString *)note {
    __weak typeof(self) weakSelf = self;
    [self performCanonicalFulfillmentAction:action note:note completion:^(BOOL success, NSString *message, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!success) {
            [PPHUD dismiss];
            [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:message ?: error.localizedDescription];
            return;
        }
        [self finishSuccessfulFulfillmentAction];
    }];
}

- (void)performCanonicalFulfillmentAction:(NSString *)action
                                     note:(NSString *)note
                               completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    BOOL driverChanged = [action isEqualToString:@"confirm_handover"] &&
        (!self.pendingDriverUID.length || ![self.model.deliveryUserId isEqualToString:self.pendingDriverUID]);
    if (driverChanged || !self.hasLiveFulfillmentState || ![self.listenerUID isEqualToString:uid] || ![self isOwnedModel:self.model uid:uid] || ![self.pendingUID isEqualToString:uid] || ![self.pendingAction isEqualToString:action]) {
        NSError *error = [NSError errorWithDomain:@"PurePetsPro.Fulfillment" code:409 userInfo:@{NSLocalizedDescriptionKey:kLang(@"DeliveryStateChangedReload")}];
        if (completion) completion(NO, error.localizedDescription, error);
        return;
    }
    if ([PPFulfillmentManager isOfficialPlatformFulfillment:self.model forUID:uid]) {
        [[PPFulfillmentManager sharedManager] performOfficialPlatformTransitionAction:action fulfillmentID:self.model.fulfillmentID expectedStatus:self.pendingFromStatus note:self.pendingNote pickupBranchID:self.pendingPickupBranchID expectedDriverUID:self.pendingDriverUID completion:completion];
    } else {
        if ([action isEqualToString:@"request_delivery"]) {
            [[PPFulfillmentManager sharedManager] requestPartnerDeliveryForFulfillmentID:self.model.fulfillmentID
                choice:self.pendingDeliveryChoice note:self.pendingNote completion:completion];
            return;
        }
        [[PPFulfillmentManager sharedManager] performTransitionAction:action fulfillmentID:self.model.fulfillmentID expectedStatus:self.pendingFromStatus commandID:nil note:self.pendingNote pickupBranchID:self.pendingPickupBranchID expectedDriverUID:self.pendingDriverUID completion:completion];
    }
}

- (BOOL)observedPendingTarget:(PPFulfillmentModel *)model {
    if ([model.status isEqualToString:self.pendingTargetStatus]) return YES;
    // A fast driver can accept before the seller sees the requested snapshot.
    return self.pendingDeliveryChoice && model.deliveryUserId.length &&
        [@[@"delivery_assigned", @"awaiting_handover", @"handed_over", @"in_transit", @"delivered",
           @"payment_pending", @"payment_confirmed", @"completed"] containsObject:model.status ?: @""];
}

- (void)finishObservedFulfillmentAction {
    // Neither a matching status nor a matching branch alone proves this intent.
    NSDictionary *choice = self.pendingDeliveryChoice;
    if (choice) {
        NSString *expected = [PPFulfillmentManager deliveryCommandIDForUID:self.pendingUID
            fulfillmentID:self.model.fulfillmentID choice:choice note:self.pendingNote];
        if (!expected.length || ![self.model.deliveryRequestCommandID isEqualToString:expected] ||
            ![self.model.deliveryRoute isEqualToString:choice[@"deliveryRoute"]] ||
            ![self.model.deliveryRouteRevision isEqualToString:choice[@"routeRevision"]] ||
            ![self.model.pickupRevision isEqualToString:choice[@"pickupRevision"]]) {
            [self clearPendingIntent];
            self.operationMessage = kLang(@"ProDispatch_OtherRequest");
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.operationMessage);
            return;
        }
    }
    if (self.pendingPickupBranchID.length && ![self.pendingPickupBranchID isEqualToString:self.model.pickupBranchID]) {
        [self clearPendingIntent];
        self.operationMessage = kLang(@"ProFulfillment_PickupChanged");
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.operationMessage);
        return;
    }
    [self finishSuccessfulFulfillmentAction];
}

- (void)finishSuccessfulFulfillmentAction {
    [PPHUD dismiss];
    if (self.pendingDeliveryChoice && self.hasLiveFulfillmentState && self.view.window) {
        [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
    }
    [self clearPendingIntent];
    self.operationMessage = [self.model.status isEqualToString:@"delivery_requested"] && self.model.deliveryRoute.length
        ? self.model.waitingDescription : kLang(@"ProFulfillment_ActionVerified");
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.operationMessage);
}

#pragma mark - Cleanup

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.journeyView stopAnimations];
    if (self.authListener && self.authListenerOwner) {
        [self.authListenerOwner removeAuthStateDidChangeListener:self.authListener];
    }
    self.authListener = nil;
    self.authListenerOwner = nil;
    self.operationGeneration++;
    self.fulfillmentListenerGeneration += 1;
    self.eventsListenerGeneration += 1;
    [self.fulfillmentListener remove];
    [self.eventsListener remove];
}

@end
