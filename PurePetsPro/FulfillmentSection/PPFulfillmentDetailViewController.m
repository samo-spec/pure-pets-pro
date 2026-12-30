#import "PPFulfillmentDetailViewController.h"
#import "PPDeliveryCompanyService.h"
#import "PPMarketplaceBranchesViewController.h"
#import "PPFulfillmentModel.h"
#import "PPFulfillmentManager.h"
#import "PPProviderApplicationManager.h"
#import "PPProviderSubscriptionManagmetVC.h"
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

#pragma mark - Packing slip

typedef NS_ENUM(NSInteger, PPFulfillmentSlipSection) {
    PPFulfillmentSlipOrder,
    PPFulfillmentSlipAmounts,
    PPFulfillmentSlipStages,
    PPFulfillmentSlipHistory,
    PPFulfillmentSlipItem,
};

// Draw at the actual paper width so the two notches and the last scallop stay symmetric.
@interface PPFulfillmentSlipEdge : UIView
@property (nonatomic, readonly) BOOL bottomEdge;
- (instancetype)initWithBottomEdge:(BOOL)bottomEdge;
@end

@implementation PPFulfillmentSlipEdge

- (instancetype)initWithBottomEdge:(BOOL)bottomEdge {
    if ((self = [super initWithFrame:CGRectZero])) {
        _bottomEdge = bottomEdge;
        self.backgroundColor = bottomEdge ? UIColor.ppWarmPorcelain : UIColor.ppElevatedSurface;
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        [self.heightAnchor constraintEqualToConstant:bottomEdge ? 8 : 18].active = YES;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGFloat width = CGRectGetWidth(self.bounds);
    if (width <= 0) return;
    if (self.bottomEdge) {
        NSInteger count = MAX(1, (NSInteger)round(width / 14.0));
        CGFloat diameter = width / count;
        [UIColor.ppElevatedSurface setFill];
        for (NSInteger i = 0; i < count; i++) {
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(i * diameter, -diameter / 2, diameter, diameter)] fill];
        }
        return;
    }
    CGFloat midY = CGRectGetMidY(self.bounds);
    [UIColor.ppWarmPorcelain setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-8, midY - 8, 16, 16)] fill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(width - 8, midY - 8, 16, 16)] fill];
    UIBezierPath *rule = [UIBezierPath bezierPath];
    [rule moveToPoint:CGPointMake(9, midY)];
    [rule addLineToPoint:CGPointMake(width - 9, midY)];
    const CGFloat pattern[] = { 3, 2 };
    [rule setLineDash:pattern count:2 phase:0];
    rule.lineWidth = 1;
    [UIColor.ppSeparator setStroke];
    [rule stroke];
}
@end

// A single touch and VoiceOver target for each row, even when its labels wrap.
@interface PPFulfillmentSlipLink : UIControl
@property (nonatomic) NSUInteger itemIndex;
@end

@implementation PPFulfillmentSlipLink
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.68 : 1.0;
}

- (BOOL)accessibilityActivate {
    if (!self.enabled || !self.window) return NO;
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}
@end

// A vertical pan may begin anywhere on the slip, including on a product.
@interface PPFulfillmentSlipScrollView : UIScrollView
@end

@implementation PPFulfillmentSlipScrollView
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return [view isKindOfClass:PPFulfillmentSlipLink.class] || [super touchesShouldCancelInContentView:view];
}
@end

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
            // A hidden phase is collapsed to zero height by the stack.
            NSLayoutConstraint *rowHeight = [markerColumn.heightAnchor constraintGreaterThanOrEqualToConstant:52];
            rowHeight.priority = UILayoutPriorityRequired - 1;
            rowHeight.active = YES;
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
    if (!animated || !self.window || UIAccessibilityIsReduceMotionEnabled()) {
        [self stopAnimations];
        self.expanded = expanded;
        [self settleDisclosureLayout];
        if (animated && self.window) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.disclosureButton);
        return;
    }
    if (self.disclosureAnimator.state == UIViewAnimatingStateActive) {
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



@interface PPFulfillmentDetailViewController () <UIAdaptivePresentationControllerDelegate>

@property (nonatomic, strong) PPFulfillmentModel *model;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, weak) UIView *eventsContainer;
@property (nonatomic, strong) UIButton *customerChatButton;
@property (nonatomic, weak) UIViewController *slipSheet;
@property (nonatomic, copy) NSString *slipSourceIdentifier;
@property (nonatomic, weak) PPFulfillmentSlipLink *slipSource;
@property (nonatomic, weak) UILabel *slipSheetHeading;
@property (nonatomic, weak) UIScrollView *slipSheetScroll;
@property (nonatomic, weak) UIStackView *slipSheetContent;
@property (nonatomic) PPFulfillmentSlipSection slipSection;
@property (nonatomic) NSUInteger slipItemIndex;
@property (nonatomic, copy) NSDictionary *slipItemSnapshot;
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
    self.view.backgroundColor = UIColor.ppWarmPorcelain;
    self.customerChatButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.customerChatButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.customerChatButton setImage:[UIImage systemImageNamed:@"ellipsis.bubble"] forState:UIControlStateNormal];
    self.customerChatButton.tintColor = UIColor.ppTextPrimary;
    self.customerChatButton.backgroundColor = UIColor.ppElevatedSurface;
    self.customerChatButton.layer.cornerRadius = 22;
    self.customerChatButton.accessibilityLabel = kLang(@"Deliv_ChatWithCustomer");
    self.customerChatButton.accessibilityIdentifier = @"fulfillment.customerChat";
    [self.customerChatButton addTarget:self action:@selector(pp_chatWithCustomerTapped:) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *chatWidth = [self.customerChatButton.widthAnchor constraintEqualToConstant:44];
    chatWidth.priority = UILayoutPriorityRequired - 1; // The navigation stack collapses hidden actions.
    chatWidth.active = YES;
    [self.customerChatButton.heightAnchor constraintEqualToConstant:44].active = YES;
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
    self.customerChatButton.hidden = YES;
    [self dismissSlipSheet];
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
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:self.customerChatButton title:kLang(@"Fulfillment_DetailTitle") showBack:YES];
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

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!self.isViewLoaded || !self.scrollView) return;
    if (previousTraitCollection &&
        [self.traitCollection.preferredContentSizeCategory isEqualToString:previousTraitCollection.preferredContentSizeCategory] &&
        ![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection] &&
        previousTraitCollection.horizontalSizeClass == self.traitCollection.horizontalSizeClass &&
        previousTraitCollection.verticalSizeClass == self.traitCollection.verticalSizeClass &&
        previousTraitCollection.layoutDirection == self.traitCollection.layoutDirection) return;
    [self renderDossier];
}

- (void)renderDossier {
    CGPoint offset = self.scrollView.contentOffset;
    for (UIView *view in self.stack.arrangedSubviews.copy) {
        [self.stack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    self.customerChatButton.hidden = !self.mayDisplayDossier || !self.model.parentUserId.length;
    if (!self.mayDisplayDossier) {
        [self dismissSlipSheet];
        [self refreshActionBarFromLiveFulfillment];
        return;
    }
    [self buildHeroSection];
    // A listener can replace the original row while a sheet is visible.
    if (self.slipSourceIdentifier.length) {
        self.slipSource = [self slipSourceInView:self.stack];
    }
    [self refreshSlipSheet];
    [self refreshActionBarFromLiveFulfillment];
    [self.view layoutIfNeeded];
    CGFloat maximum = MAX(-self.scrollView.adjustedContentInset.top, self.scrollView.contentSize.height - self.scrollView.bounds.size.height + self.scrollView.adjustedContentInset.bottom);
    self.scrollView.contentOffset = CGPointMake(offset.x, MIN(MAX(offset.y, -self.scrollView.adjustedContentInset.top), maximum));
    [self animateJourneyIfNeeded];
}

#pragma mark - View Building

- (void)buildScrollView {
    _scrollView = [PPFulfillmentSlipScrollView new];
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scrollView];

    _stack = [[UIStackView alloc] init];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 12;
    _stack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scrollView addSubview:_stack];

    self.scrollBottomConstraint = [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];
    NSLayoutConstraint *fill = [_stack.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-28];
    fill.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        self.scrollBottomConstraint,
        [_scrollView.contentLayoutGuide.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor],
        [_stack.centerXAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.centerXAnchor],
        [_stack.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:8],
        [_stack.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [_stack.widthAnchor constraintLessThanOrEqualToConstant:620],
        fill,
    ]];
}

- (UIStackView *)slipLineWithSpacing:(CGFloat)spacing {
    UIStackView *line = [UIStackView new];
    line.axis = UILayoutConstraintAxisHorizontal;
    line.alignment = UIStackViewAlignmentCenter;
    line.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    line.spacing = spacing;
    return line;
}

- (UIImageView *)slipSymbol:(NSString *)name size:(CGFloat)size {
    UIImageView *symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name]];
    symbol.contentMode = UIViewContentModeScaleAspectFit;
    symbol.tintColor = UIColor.ppTextSecondary;
    symbol.isAccessibilityElement = NO;
    [symbol.widthAnchor constraintEqualToConstant:size].active = YES;
    [symbol.heightAnchor constraintEqualToConstant:size].active = YES;
    return symbol;
}

- (PPFulfillmentSlipLink *)slipLinkWithContent:(UIView *)content
                                        label:(NSString *)label
                                   identifier:(NSString *)identifier
                                      section:(PPFulfillmentSlipSection)section {
    PPFulfillmentSlipLink *link = [PPFulfillmentSlipLink new];
    link.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    link.isAccessibilityElement = YES;
    link.accessibilityLabel = label;
    link.accessibilityIdentifier = identifier;
    link.accessibilityTraits = UIAccessibilityTraitButton;
    link.tag = section;
    [link addTarget:self action:@selector(openSlipSection:) forControlEvents:UIControlEventTouchUpInside];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    content.userInteractionEnabled = NO;
    [link addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [link.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [content.leadingAnchor constraintEqualToAnchor:link.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:link.trailingAnchor],
        [content.centerYAnchor constraintEqualToAnchor:link.centerYAnchor],
        [content.topAnchor constraintGreaterThanOrEqualToAnchor:link.topAnchor],
    ]];
    // Prefer content height above 44 pt without stretching labels in a short row.
    NSLayoutConstraint *fit = [content.heightAnchor constraintEqualToAnchor:link.heightAnchor];
    fit.priority = UILayoutPriorityFittingSizeLevel;
    fit.active = YES;
    return link;
}

- (UIView *)slipRowForSection:(PPFulfillmentSlipSection)section {
    BOOL money = section == PPFulfillmentSlipAmounts;
    BOOL history = section == PPFulfillmentSlipHistory;
    NSString *title = money ? kLang(self.model.hasMoneyProjection ? @"ProFulfillment_SlipNet" : @"ProFulfillment_OrderMoney")
                            : kLang(history ? @"ProFulfillment_SlipHistory" : @"ProFulfillment_SlipOrder");
    NSString *value = money && self.model.hasMoneyProjection ? [self moneyString:self.model.providerNet] : nil;
    UIStackView *line = [self slipLineWithSpacing:10];
    [line addArrangedSubview:[self slipSymbol:money ? @"wallet.pass" : (history ? @"clock.arrow.circlepath" : @"doc.text") size:18]];
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *words = large ? [self verticalStackWithSpacing:4] : [self slipLineWithSpacing:8];
    UILabel *label = [self labelWithFont:[Styling fontMedium:17] color:UIColor.ppTextPrimary lines:0];
    label.text = title;
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [words addArrangedSubview:label];
    if (value.length) {
        UILabel *amount = [self labelWithFont:[Styling fontBold:19] color:UIColor.ppTextPrimary lines:0];
        amount.text = value;
        if (!large) amount.textAlignment = Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight;
        [amount setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [amount setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
        [words addArrangedSubview:amount];
    }
    [line addArrangedSubview:words];
    [line addArrangedSubview:[self slipSymbol:@"chevron.forward" size:13]];
    NSString *identifier = money ? @"fulfillment.amounts" : (history ? @"fulfillment.history" : @"fulfillment.orderInfo");
    PPFulfillmentSlipLink *control = [self slipLinkWithContent:line label:title identifier:identifier section:section];
    control.accessibilityValue = value;
    return control;
}

- (UIView *)slipHeader {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *header = [self slipLineWithSpacing:10];
    UIStackView *text = [self verticalStackWithSpacing:0];
    UIStackView *statusLine = [self slipLineWithSpacing:6];
    UIView *dot = [UIView new];
    dot.backgroundColor = UIColor.ppAccentText;
    dot.layer.cornerRadius = 3.5;
    [dot.widthAnchor constraintEqualToConstant:7].active = YES;
    [dot.heightAnchor constraintEqualToConstant:7].active = YES;
    [statusLine addArrangedSubview:dot];
    UILabel *status = [self labelWithFont:[Styling fontBold:16] color:UIColor.ppAccentText lines:0];
    status.text = self.model.statusDisplayName;
    status.accessibilityIdentifier = @"fulfillment.exactStatus";
    [statusLine addArrangedSubview:status];
    [text addArrangedSubview:statusLine];

    UIStackView *identity = [self slipLineWithSpacing:7];
    UILabel *reference = [self labelWithFont:[Styling fontBold:29] color:UIColor.ppTextPrimary lines:0];
    reference.text = [self primaryOrderTitle];
    [identity addArrangedSubview:reference];
    [identity addArrangedSubview:[self slipSymbol:@"info.circle" size:15]];
    [identity addArrangedSubview:[UIView new]];
    PPFulfillmentSlipLink *order = [self slipLinkWithContent:identity label:reference.text
                                               identifier:@"fulfillment.orderReference" section:PPFulfillmentSlipOrder];
    order.accessibilityTraits |= UIAccessibilityTraitHeader;
    order.accessibilityHint = kLang(@"ProFulfillment_SlipOrder");
    [text addArrangedSubview:order];
    NSString *count = [self manifestSummarySubtitle];
    if (count.length) {
        UILabel *summary = [self labelWithFont:[Styling fontMedium:15] color:UIColor.ppTextSecondary lines:0];
        summary.text = count;
        [text addArrangedSubview:summary];
    }
    [header addArrangedSubview:text];
    // Decoration has no fulfillment semantics. Give all available width to larger type.
    if (!large) {
        UIImageView *parcel = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"PPFulfillmentSlipParcel"]];
        parcel.contentMode = UIViewContentModeScaleAspectFit;
        parcel.isAccessibilityElement = NO;
        [header addArrangedSubview:parcel];
        CGFloat width = self.model.deliveryRoute.length || self.view.bounds.size.width < 360 ? 72 : 100;
        [parcel.widthAnchor constraintEqualToConstant:width].active = YES;
        [parcel.heightAnchor constraintEqualToAnchor:parcel.widthAnchor multiplier:150.0 / 160.0].active = YES;
    }
    return header;
}

- (void)appendPickupToHeader:(UIStackView *)header {
    if (self.model.isTerminal) return;
    BOOL pickup = [self.model.ownerType isEqualToString:@"partner"] && self.model.deliveryRoute.length && self.model.pickupSummary.length;
    BOOL assigned = self.hasLiveFulfillmentState && self.model.deliveryUserId.length &&
        ([self.model.status isEqualToString:@"delivery_assigned"] || [self.model.status isEqualToString:@"awaiting_handover"]);
    if (!pickup && !assigned) return;
    UIStackView *summary = [self slipLineWithSpacing:10];
    summary.layoutMarginsRelativeArrangement = YES;
    summary.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 12, 10, 12);
    summary.backgroundColor = [UIColor.ppSuccess colorWithAlphaComponent:0.10];
    summary.layer.cornerRadius = 14;
    [summary addArrangedSubview:[self slipSymbol:assigned ? @"person.crop.circle" : @"mappin.circle" size:24]];
    UIStackView *words = [self verticalStackWithSpacing:3];
    if (assigned) {
        UILabel *driver = PPFulfillmentGrowingLabel([Styling fontBold:17], UIColor.ppTextPrimary);
        driver.text = self.model.deliveryUserName.length
            ? [NSString stringWithFormat:kLang(@"ProFulfillment_AssignedDriver"), [NSString stringWithFormat:@"\u2068%@\u2069", self.model.deliveryUserName]]
            : kLang(@"DeliveryWorkspace_AssignedDriver");
        [words addArrangedSubview:driver];
    }
    if (pickup) {
        UILabel *branch = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextPrimary);
        branch.text = [NSString stringWithFormat:kLang(@"ProPickup_Chosen"), self.model.pickupSummary];
        branch.accessibilityIdentifier = @"fulfillment.delivery.pickup";
        [words addArrangedSubview:branch];
        if ([self.model.status isEqualToString:@"delivery_requested"] && [self.model.deliveryOfferStatus isEqualToString:@"unconfirmed"]) {
            UILabel *notice = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextPrimary);
            notice.text = kLang(@"ProDispatch_AlertUnconfirmed");
            notice.accessibilityIdentifier = @"fulfillment.delivery.alertUnconfirmed";
            [words addArrangedSubview:notice];
        }
    }
    [summary addArrangedSubview:words];
    [header addArrangedSubview:summary];
}

- (NSArray<NSString *> *)phaseTitles {
    return @[kLang(@"ProFulfillment_PhaseNew"), kLang(@"ProFulfillment_PhasePreparation"), kLang(@"ProFulfillment_PhaseReady"),
             kLang(@"ProFulfillment_PhaseTransit"), kLang(@"ProFulfillment_PhaseDelivered"), kLang(@"ProFulfillment_PhaseCompleted")];
}

- (UIView *)slipStageRow {
    NSInteger current = self.model.lifecycleStageIndex;
    NSArray<NSString *> *titles = [self phaseTitles];
    if (current < 0 || current >= (NSInteger)titles.count) {
        UILabel *exception = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextSecondary);
        exception.text = kLang(self.model.isTerminal ? @"ProFulfillment_JourneyExceptionHint" : @"ProFulfillment_UnknownState");
        return exception;
    }
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *line = large ? [self verticalStackWithSpacing:9] : [self slipLineWithSpacing:9];
    UIStackView *track = [self slipLineWithSpacing:5];
    track.isAccessibilityElement = NO;
    UIView *base = nil;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIView *mark = [UIView new];
        mark.backgroundColor = i <= current ? UIColor.ppAccentText : UIColor.ppSeparator;
        mark.layer.cornerRadius = i == current ? 3.5 : 2.5;
        [track addArrangedSubview:mark];
        [mark.heightAnchor constraintEqualToConstant:i == current ? 7 : 5].active = YES;
        if (i == current) continue;
        if (!base) base = mark;
        else [mark.widthAnchor constraintEqualToAnchor:base.widthAnchor].active = YES;
    }
    if (base) [track.arrangedSubviews[current].widthAnchor constraintEqualToAnchor:base.widthAnchor multiplier:1.55].active = YES;
    [line addArrangedSubview:track];
    UIStackView *caption = [self slipLineWithSpacing:6];
    UILabel *counter = PPFulfillmentGrowingLabel([Styling fontBold:16], UIColor.ppAccentText);
    counter.text = [NSString localizedStringWithFormat:kLang(@"ProFulfillment_JourneyPhaseIndex"), (long)current + 1, (long)titles.count];
    [counter setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [caption addArrangedSubview:counter];
    UIImageView *chevron = [self slipSymbol:@"chevron.forward" size:13];
    chevron.tintColor = UIColor.ppAccentText;
    [caption addArrangedSubview:chevron];
    [line addArrangedSubview:caption];
    if (!large) [track.widthAnchor constraintGreaterThanOrEqualToConstant:70].active = YES;
    PPFulfillmentSlipLink *control = [self slipLinkWithContent:line label:counter.text
                                                   identifier:@"fulfillment.stages" section:PPFulfillmentSlipStages];
    control.accessibilityValue = titles[current];
    control.accessibilityHint = kLang(@"ProFulfillment_ShowPhases");
    return control;
}

- (NSString *)recordedDeliveryFeeText {
    return self.model.recordedOrderDeliveryFee ? [self moneyString:self.model.recordedOrderDeliveryFee.doubleValue]
                                             : kLang(@"ProFulfillment_RecordedFeeUnavailable");
}

- (UIStackView *)slipBlockWithTop:(CGFloat)top bottom:(CGFloat)bottom spacing:(CGFloat)spacing {
    UIStackView *block = [self verticalStackWithSpacing:spacing];
    block.layoutMarginsRelativeArrangement = YES;
    block.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(top, 18, bottom, 18);
    return block;
}

- (void)buildHeroSection {
    UIStackView *paper = [self verticalStackWithSpacing:0];
    paper.backgroundColor = UIColor.ppElevatedSurface;
    paper.layer.cornerRadius = 20;
    paper.layer.cornerCurve = kCACornerCurveContinuous;
    paper.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    UIStackView *header = [self slipBlockWithTop:16 bottom:6 spacing:10];
    [header addArrangedSubview:[self slipHeader]];
    [self appendPickupToHeader:header];
    [paper addArrangedSubview:header];
    [paper addArrangedSubview:[[PPFulfillmentSlipEdge alloc] initWithBottomEdge:NO]];
    [paper addArrangedSubview:[self buildEmbeddedItemsManifest]];
    [paper addArrangedSubview:[[PPFulfillmentSlipEdge alloc] initWithBottomEdge:NO]];

    UIStackView *summary = [self slipBlockWithTop:0 bottom:10 spacing:4];
    [summary addArrangedSubview:[self slipRowForSection:PPFulfillmentSlipAmounts]];
    UILabel *fee = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextSecondary);
    fee.text = [NSString stringWithFormat:kLang(@"ProFulfillment_SlipSeparateDelivery"), [self recordedDeliveryFeeText]];
    [summary addArrangedSubview:fee];
    [summary addArrangedSubview:[self slipStageRow]];
    [summary addArrangedSubview:[self hairlineDivider]];
    [summary addArrangedSubview:[self slipRowForSection:PPFulfillmentSlipHistory]];
    [paper addArrangedSubview:summary];
    [paper addArrangedSubview:[[PPFulfillmentSlipEdge alloc] initWithBottomEdge:YES]];
    [self.stack addArrangedSubview:paper];

    UIStackView *context = [self slipBlockWithTop:0 bottom:0 spacing:6];
    [context addArrangedSubview:[self slipRowForSection:PPFulfillmentSlipOrder]];
    if (self.model.adminOverrideReason.length) {
        UILabel *override = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextPrimary);
        override.text = [NSString stringWithFormat:@"%@ · %@", kLang(@"Fulfillment_AdminOverride"), self.model.adminOverrideReason];
        [context addArrangedSubview:override];
    }
    [self.stack addArrangedSubview:context];
}

- (UIView *)buildEmbeddedItemsManifest {
    UIStackView *manifest = [self slipBlockWithTop:2 bottom:2 spacing:0];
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
            [toggleButton setTitleColor:UIColor.ppAccentText forState:UIControlStateNormal];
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
        NSNumber *q = [self slipQuantityForItem:item];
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
    if (!self.journeyView.window || !self.hasLiveFulfillmentState || !self.mayDisplayDossier ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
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

#pragma mark - Read-only slip details

- (PPFulfillmentSlipLink *)slipSourceInView:(UIView *)view {
    if ([view isKindOfClass:PPFulfillmentSlipLink.class] &&
        [view.accessibilityIdentifier isEqualToString:self.slipSourceIdentifier]) return (PPFulfillmentSlipLink *)view;
    for (UIView *child in view.subviews) {
        PPFulfillmentSlipLink *source = [self slipSourceInView:child];
        if (source) return source;
    }
    return nil;
}

- (void)openSlipSection:(PPFulfillmentSlipLink *)sender {
    NSString *uid = PPProSessionCoordinator.shared.activeUID ?: @"";
    if (!self.mayDisplayDossier || ![self isOwnedModel:self.model uid:uid] ||
        !sender.window || self.slipSheet.isBeingDismissed) return;
    if (self.presentedViewController && !self.slipSheet) return;
    self.slipSection = (PPFulfillmentSlipSection)sender.tag;
    if (self.slipSection == PPFulfillmentSlipItem) {
        if (sender.itemIndex >= self.model.items.count) return;
        self.slipItemIndex = sender.itemIndex;
        self.slipItemSnapshot = PPSafeDict(self.model.items[sender.itemIndex]);
    }
    if (self.slipSection == PPFulfillmentSlipStages) self.phasesExpanded = YES;
    if (self.slipSheet) {
        [self refreshSlipSheet];
        self.slipSheetScroll.contentOffset = CGPointZero;
        [self animateJourneyIfNeeded];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.slipSheetHeading);
        return;
    }

    self.slipSource = sender;
    self.slipSourceIdentifier = sender.accessibilityIdentifier;
    UIViewController *sheet = [UIViewController new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UISheetPresentationControllerDetent *full = [UISheetPresentationControllerDetent largeDetent];
    sheet.sheetPresentationController.detents = large ? @[full] : @[[UISheetPresentationControllerDetent mediumDetent], full];
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    sheet.presentationController.delegate = self;
    sheet.view.backgroundColor = UIColor.ppElevatedSurface;
    sheet.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    UIStackView *bar = [self slipLineWithSpacing:12];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *heading = PPFulfillmentGrowingLabel([Styling fontBold:22], UIColor.ppTextPrimary);
    heading.accessibilityTraits = UIAccessibilityTraitHeader;
    UIButton *close = [UIButton buttonWithType:UIButtonTypeClose];
    [close addTarget:self action:@selector(closeSlipSheet:) forControlEvents:UIControlEventTouchUpInside];
    [close.widthAnchor constraintEqualToConstant:44].active = YES;
    [close.heightAnchor constraintEqualToConstant:44].active = YES;
    [bar addArrangedSubview:heading];
    [bar addArrangedSubview:close];
    [sheet.view addSubview:bar];

    UIScrollView *scroll = [PPFulfillmentSlipScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [sheet.view addSubview:scroll];
    UIStackView *content = [self verticalStackWithSpacing:14];
    [scroll addSubview:content];
    UILayoutGuide *safe = sheet.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [scroll.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:4],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
    ]];
    self.slipSheet = sheet;
    self.slipSheetHeading = heading;
    self.slipSheetContent = content;
    self.slipSheetScroll = scroll;
    [self refreshSlipSheet];
    if (self.slipSheet == sheet) {
        [self presentViewController:sheet animated:!UIAccessibilityIsReduceMotionEnabled() completion:^{
            [self animateJourneyIfNeeded];
        }];
    }
}

- (void)clearSlipPresentation {
    [self.journeyView stopAnimations];
    self.journeyView = nil;
    self.eventsContainer = nil;
    self.slipItemSnapshot = nil;
    self.slipSourceIdentifier = nil;
    self.slipSource = nil;
    self.slipSheetHeading = nil;
    self.slipSheetContent = nil;
    self.slipSheetScroll = nil;
    self.slipSheet = nil;
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (presentationController.presentedViewController == self.slipSheet) [self finishSlipDismissal];
}

- (void)finishSlipDismissal {
    PPFulfillmentSlipLink *source = self.slipSource;
    [self clearSlipPresentation];
    if (self.mayDisplayDossier && source.window && UIAccessibilityIsVoiceOverRunning()) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, source);
    }
}

- (void)closeSlipSheet:(UIButton *)sender {
    UIViewController *sheet = self.slipSheet;
    if (!sheet || sheet.isBeingDismissed) return;
    [sheet dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{
        if (self.slipSheet == sheet) [self finishSlipDismissal];
    }];
}

- (void)dismissSlipSheet {
    UIViewController *sheet = self.slipSheet;
    if (!sheet) return;
    // Clear private content synchronously, including during an interactive dismissal.
    sheet.viewIfLoaded.hidden = YES;
    [self clearSlipPresentation];
    // An interactive swipe can be cancelled after the session is revoked.
    if ((sheet.isBeingDismissed || sheet.isBeingPresented) && sheet.transitionCoordinator) {
        BOOL queued = [sheet.transitionCoordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                if (sheet.presentingViewController) [sheet dismissViewControllerAnimated:NO completion:nil];
            }];
        if (queued) return;
    }
    if (sheet.presentingViewController) [sheet dismissViewControllerAnimated:NO completion:nil];
}

- (void)refreshSlipSheet {
    UIStackView *content = self.slipSheetContent;
    if (!content || self.slipSheet.isBeingDismissed) return;
    if (!self.mayDisplayDossier || ![self isOwnedModel:self.model uid:PPProSessionCoordinator.shared.activeUID ?: @""]) {
        [self dismissSlipSheet];
        return;
    }
    [self.journeyView stopAnimations];
    self.journeyView = nil;
    self.eventsContainer = nil;
    for (UIView *row in content.arrangedSubviews.copy) [row removeFromSuperview];

    switch (self.slipSection) {
        case PPFulfillmentSlipOrder:
            self.slipSheetHeading.text = kLang(@"ProFulfillment_SlipOrder");
            [self appendOrderContext:content];
            [content addArrangedSubview:[self slipRowForSection:PPFulfillmentSlipHistory]];
            break;
        case PPFulfillmentSlipAmounts:
            self.slipSheetHeading.text = kLang(@"ProFulfillment_OrderMoney");
            [self appendOrderAmounts:content];
            break;
        case PPFulfillmentSlipHistory: {
            self.slipSheetHeading.text = kLang(@"ProFulfillment_SlipHistory");
            UIView *events = [UIView new];
            [content addArrangedSubview:events];
            self.eventsContainer = events;
            [self renderEvents:self.currentEvents ?: @[]];
            [content addArrangedSubview:[self slipStageRow]];
            break;
        }
        case PPFulfillmentSlipStages: {
            self.slipSheetHeading.text = kLang(@"ProFulfillment_SlipStages");
            NSInteger current = self.model.lifecycleStageIndex;
            NSArray *titles = [self phaseTitles];
            if (current < 0 || current >= (NSInteger)titles.count) {
                [content addArrangedSubview:[self slipStageRow]];
            } else {
                NSString *nextStep = self.model.requiresProviderAction
                    ? [NSString stringWithFormat:kLang(@"ProFulfillment_NextAction"), self.model.nextActionForStatus]
                    : self.model.waitingDescription;
                if (!self.hasLiveFulfillmentState || self.pendingAction.length) {
                    nextStep = self.submitting ? kLang(@"ProFulfillment_VerifyingAction") : (self.operationMessage.length ? self.operationMessage : self.liveMessage);
                }
                self.journeyView = [[PPFulfillmentJourneyView alloc] initWithTitles:titles currentIndex:current
                                                                           nextStep:nextStep expanded:self.phasesExpanded];
                self.journeyView.layoutHost = self.slipSheetScroll;
                __weak typeof(self) weakSelf = self;
                self.journeyView.disclosureRequested = ^{ [weakSelf togglePhases:nil]; };
                [content addArrangedSubview:self.journeyView];
            }
            [content addArrangedSubview:[self slipRowForSection:PPFulfillmentSlipHistory]];
            break;
        }
        case PPFulfillmentSlipItem:
            // Never show a different product in an open sheet after an order refresh.
            if (self.slipItemIndex >= self.model.items.count ||
                ![self.slipItemSnapshot isEqualToDictionary:PPSafeDict(self.model.items[self.slipItemIndex])]) {
                [self dismissSlipSheet];
                return;
            }
            self.slipSheetHeading.text = kLang(@"ProFulfillment_SlipItem");
            [content addArrangedSubview:[self itemDetails:self.slipItemSnapshot index:self.slipItemIndex]];
            break;
    }
}

- (void)pp_viewPartnerAccounting {
    NSString *orderID = self.model.parentOrderId;
    NSString *profileID = self.model.providerProfileID;
    PPProviderType type = PPProviderTypeFromIdentifier(self.model.providerType);
    NSString *uid = PPProSessionCoordinator.shared.activeUID;
    NSUInteger generation = PPProSessionCoordinator.shared.sessionGeneration;
    if (!uid.length || !orderID.length || PPProSessionCoordinator.shared.isSuspendedOrLocked) return;
    __weak typeof(self) weakSelf = self;
    [PPProviderApplicationManager.shared fetchOwnedSubscriptionsWithCompletion:^(NSArray<PPProviderOwnedSubscription *> *items, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.navigationController.topViewController != self ||
            generation != PPProSessionCoordinator.shared.sessionGeneration ||
            ![uid isEqualToString:PPProSessionCoordinator.shared.activeUID] ||
            ![self.model.parentOrderId isEqualToString:orderID] ||
            PPProSessionCoordinator.shared.isSuspendedOrLocked || PPProSessionCoordinator.shared.isTransitionInProgress) return;
        NSMutableArray<NSString *> *matches = NSMutableArray.array;
        for (PPProviderOwnedSubscription *entry in items) {
            if (![entry.userID isEqualToString:uid]) continue;
            BOOL match = profileID.length ? [entry.profile.profileID isEqualToString:profileID] :
                (type != PPProviderTypeUnspecified && type == entry.profile.providerType);
            if (match && entry.profile.profileID.length) [matches addObject:entry.profile.profileID];
        }
        if (error || matches.count != 1) {
            [PPHUD showError:kLang(@"ProSubscriptions_Unavailable")];
            return;
        }
        [self dismissSlipSheet];
        PPProviderSubscriptionManagmetVC *vc = [[PPProviderSubscriptionManagmetVC alloc] init];
        vc.selectedSubscriptionProfileID = matches.firstObject;
        vc.accountingOrderID = orderID;
        vc.opensAccounting = YES;
        vc.suppressAutoDashboardTransition = YES;
        [self.navigationController pushViewController:vc animated:YES];
    }];
}

- (void)appendOrderAmounts:(UIStackView *)content {
    if (self.model.hasMoneyProjection) {
        [content addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"Fulfillment_Subtotal") value:[self moneyString:self.model.subtotal] muted:NO]];
        [content addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"Fulfillment_PlatformCommission") value:[self moneyString:self.model.platformCommission] muted:NO]];
        [content addArrangedSubview:[self hairlineDivider]];
        [content addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_SlipNet") value:[self moneyString:self.model.providerNet] muted:NO]];
    }
    // The order-level charge is independent of the provider payout projection.
    [content addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_OrderDeliveryFee") value:[self recordedDeliveryFeeText] muted:YES]];
    UILabel *caption = PPFulfillmentGrowingLabel([Styling fontRegular:15], UIColor.ppTextSecondary);
    caption.text = kLang(self.model.hasMoneyProjection ? @"ProFulfillment_OrderMoneyCaption" : @"ProFulfillment_MoneyUnavailable");
    [content addArrangedSubview:caption];
    if (self.model.hasMoneyProjection && self.model.parentOrderId.length) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:kLang(@"PartnerFinance_openOrder") forState:UIControlStateNormal];
        button.titleLabel.font = [Styling fontRegular:16];
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        button.titleLabel.numberOfLines = 0;
        button.accessibilityIdentifier = @"pro.fulfillment.accounting";
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [button addTarget:self action:@selector(pp_viewPartnerAccounting) forControlEvents:UIControlEventTouchUpInside];
        [content addArrangedSubview:button];
    }
}

- (void)appendOrderContext:(UIStackView *)content {
    [content addArrangedSubview:[self copyableOrderIDRow]];
    UILabel *status = PPFulfillmentGrowingLabel([Styling fontBold:17], UIColor.ppAccentText);
    status.text = self.model.statusDisplayName;
    [content addArrangedSubview:status];

    UIView *createdCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_CreatedAt") value:[self mediumDateString:self.model.createdAt] forceLTR:NO];
    UIView *updatedCell = [self compactMetaCellWithTitle:kLang(@"Fulfillment_UpdatedAt") value:[self mediumDateString:self.model.updatedAt] forceLTR:NO];
    [content addArrangedSubview:[self adaptiveMetaPairRowLeading:createdCell trailing:updatedCell]];

    NSString *disclosureTitle = kLang(self.technicalIDsExpanded ? @"ProFulfillment_SlipHideIDs" : @"ProFulfillment_SlipShowIDs");
    UIButton *techToggle = [self recoveryButton:disclosureTitle selector:@selector(toggleTechnicalIDs:)];
    techToggle.accessibilityValue = kLang(self.technicalIDsExpanded ? @"ProFulfillment_Expanded" : @"ProFulfillment_Collapsed");
    techToggle.accessibilityIdentifier = @"fulfillment.supportReferences";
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

}

- (void)pp_chatWithCustomerTapped:(UIButton *)sender {
    if (!self.mayDisplayDossier || self.presentedViewController || sender.hidden || !sender.enabled) return;
    NSUInteger session = PPProSessionCoordinator.shared.sessionGeneration;
    NSString *customerUID = [self.model.parentUserId stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (customerUID.length == 0 || currentUID.length == 0 || ![self isOwnedModel:self.model uid:currentUID] ||
        [customerUID isEqualToString:currentUID] || !functions) {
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
            if (!strongSelf || !strongSelf.mayDisplayDossier || !strongSelf.view.window || strongSelf.presentedViewController ||
                session != PPProSessionCoordinator.shared.sessionGeneration || ![currentUID isEqualToString:PPProSessionCoordinator.shared.activeUID] ||
                ![strongSelf isOwnedModel:strongSelf.model uid:currentUID] ||
                ![customerUID isEqualToString:[strongSelf.model.parentUserId stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]]) return;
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
    [valueLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:valueLabel];
    return row;
}

- (void)toggleTechnicalIDs:(id)sender {
    self.technicalIDsExpanded = !self.technicalIDsExpanded;
    [self refreshSlipSheet];
    for (UIView *row in self.slipSheetContent.arrangedSubviews) {
        if ([row.accessibilityIdentifier isEqualToString:@"fulfillment.supportReferences"]) {
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, row);
            break;
        }
    }
}

- (NSString *)displayOrderReference {
    if (self.model.parentOrderNumber.length > 0) return self.model.parentOrderNumber;
    if (self.model.parentOrderId.length > 0) return self.model.parentOrderId;
    return @"";
}

- (UIView *)copyableOrderIDRow {
    NSString *orderRef = [self displayOrderReference];
    UIControl *container = [PPFulfillmentSlipLink new];
    container.backgroundColor = [UIColor ppBackground];
    container.layer.cornerRadius = 12;
    container.layer.cornerCurve = kCACornerCurveContinuous;
    container.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    container.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    container.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [container addTarget:self action:@selector(copyParentOrderID:) forControlEvents:UIControlEventTouchUpInside];
    container.isAccessibilityElement = YES;
    container.enabled = orderRef.length > 0;
    container.accessibilityTraits = container.enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    container.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", kLang(@"Fulfillment_OrderID"), orderRef.length ? orderRef : @"—"];
    container.accessibilityHint = container.enabled ? kLang(@"ProFulfillment_CopyOrderIDHint") : nil;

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
    valueLabel.lineBreakMode = NSLineBreakByCharWrapping;
    [textStack addArrangedSubview:titleLabel];
    [textStack addArrangedSubview:valueLabel];
    [row addArrangedSubview:textStack];

    if (container.enabled) {
        UIImageView *copyIcon = [self slipSymbol:@"doc.on.doc" size:18];
        copyIcon.tintColor = UIColor.ppAccentText;
        [row addArrangedSubview:copyIcon];
    }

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
    if (!self.mayDisplayDossier || ![self isOwnedModel:self.model uid:PPProSessionCoordinator.shared.activeUID ?: @""]) return;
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

- (NSString *)instructionForAction:(NSString *)action {
    if ([action isEqualToString:@"accept"]) return kLang(@"ProFulfillment_SlipAfterAccept");
    if ([action isEqualToString:@"start_preparing"]) return kLang(@"ProFulfillment_SlipCheckItems");
    if ([action isEqualToString:@"mark_ready"]) {
        return kLang([self.model.ownerType isEqualToString:@"partner"] ? @"ProFulfillment_SlipAfterPacking" : @"ProFulfillment_SlipAfterOfficialPacking");
    }
    if ([action isEqualToString:@"request_delivery"]) return kLang(@"ProFulfillment_SlipChooseBranch");
    if ([action isEqualToString:@"confirm_handover"]) {
        if (!self.model.deliveryUserName.length) return kLang(@"ProFulfillment_SlipDriverPickup");
        NSString *name = [NSString stringWithFormat:@"\u2068%@\u2069", self.model.deliveryUserName];
        return [NSString stringWithFormat:kLang(@"ProFulfillment_SlipNamedPickup"), name];
    }
    return self.liveMessage;
}

// The paper stops above the command. Long guidance and accessibility buttons
// can scroll together without covering the final order row or the home indicator.
- (void)installSlipDock:(UIStackView *)content {
    UIView *panel = [UIView new];
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    panel.backgroundColor = UIColor.ppElevatedSurface;
    panel.layer.cornerRadius = 26;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    panel.clipsToBounds = YES;
    [self.view addSubview:panel];
    self.actionBar = panel;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.delaysContentTouches = NO;
    scroll.directionalLockEnabled = YES;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [panel addSubview:scroll];
    [scroll addSubview:content];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    self.scrollBottomConstraint.active = NO;
    self.scrollBottomConstraint = [self.scrollView.bottomAnchor constraintEqualToAnchor:panel.topAnchor];
    NSLayoutConstraint *fitHeight = [scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor constant:22];
    fitHeight.priority = UILayoutPriorityDefaultHigh - 1;
    NSLayoutConstraint *fitWidth = [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-28];
    fitWidth.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [panel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [panel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [panel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:panel.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor multiplier:0.45],
        [scroll.contentLayoutGuide.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [content.centerXAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.centerXAnchor],
        [content.widthAnchor constraintLessThanOrEqualToConstant:620],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-8],
        fitWidth, fitHeight, self.scrollBottomConstraint,
    ]];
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

    BOOL showOperation = self.operationMessage.length && ![self.operationMessage isEqualToString:kLang(@"ProFulfillment_ActionVerified")];
    UIStackView *content = [self verticalStackWithSpacing:8];
    if (useFloatingSlideDock) {
        NSString *activeAction = pendingPositiveSubmitting ? self.pendingAction : firstAction;
        NSString *displayedDriverUID = [firstAction isEqualToString:@"confirm_handover"] ? self.model.deliveryUserId : nil;
        NSString *stateText = self.submitting ? kLang(@"ProFulfillment_VerifyingAction")
            : (showOperation ? self.operationMessage : [self instructionForAction:activeAction]);
        if (showOperation && displayedDriverUID.length && !self.submitting) {
            stateText = [NSString stringWithFormat:@"%@\n%@", stateText, [self instructionForAction:activeAction]];
        }
        if (stateText.length) {
            UIStackView *line = [self slipLineWithSpacing:6];
            UIView *start = [UIView new];
            UIView *end = [UIView new];
            [line addArrangedSubview:start];
            if (self.submitting) {
                UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                spinner.color = UIColor.ppAccentText;
                spinner.isAccessibilityElement = NO;
                [spinner startAnimating];
                [line addArrangedSubview:spinner];
            } else {
                NSString *symbol = showOperation ? @"exclamationmark.circle" : (displayedDriverUID.length ? @"person" : @"shippingbox");
                [line addArrangedSubview:[self slipSymbol:symbol size:16]];
            }
            UILabel *state = PPFulfillmentGrowingLabel([Styling fontMedium:16], UIColor.ppTextPrimary);
            state.textAlignment = NSTextAlignmentCenter;
            state.text = stateText;
            state.accessibilityIdentifier = @"fulfillment.commandState";
            if (!self.submitting && !showOperation) state.accessibilityValue = self.liveMessage;
            [line addArrangedSubview:state];
            [line addArrangedSubview:end];
            [start.widthAnchor constraintEqualToAnchor:end.widthAnchor].active = YES;
            [content addArrangedSubview:line];
        }

        BOOL accessibilityButton = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
        PPProSlideActionDockView *dock = [[PPProSlideActionDockView alloc] init];
        __weak typeof(self) weakSelf = self;
        [dock configureWithActionID:activeAction
                              title:accessibilityButton ? [self displayNameForAction:activeAction] : [self slidePromptForAction:activeAction]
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

        [self installSlipDock:content];
        return;
    }

    // Pending intents and cached orders retain their recovery actions. Partner
    // dispatch must still select a pickup branch using the existing picker.
    UILabel *state = PPFulfillmentGrowingLabel([Styling fontMedium:16], UIColor.ppTextPrimary);
    state.textAlignment = NSTextAlignmentCenter;
    state.text = self.submitting ? kLang(@"ProFulfillment_VerifyingAction") : (showOperation ? self.operationMessage : self.liveMessage);
    if (self.hasLiveFulfillmentState && !self.pendingAction.length && !self.submitting && !showOperation) {
        state.text = partnerPickup ? [self instructionForAction:firstAction] : self.model.waitingDescription;
    }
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
    BOOL secondaryRow = !self.pendingAction.length && self.hasLiveFulfillmentState && liveHasSecondary && !self.submitting;
    UIStackView *commands = secondaryRow ? [self slipLineWithSpacing:10] : content;
    if (state.text.length) {
        if (secondaryRow && !partnerPickup && !needsAssignment) {
            [commands addArrangedSubview:state];
        } else {
            [content addArrangedSubview:state];
        }
    }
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
            config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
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
            [commands addArrangedSubview:choose];
        }
        if (needsAssignment) [commands addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_Refresh") selector:@selector(refreshOrder:)]];
        if (secondaryRow) {
            UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
            [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
            more.accessibilityLabel = kLang(@"ProFulfillment_OtherActions");
            more.accessibilityIdentifier = @"pro.slideAction.moreOptions";
            more.tintColor = UIColor.ppTextPrimary;
            more.backgroundColor = UIColor.ppWarmPorcelain;
            more.layer.cornerRadius = 27;
            [more.widthAnchor constraintEqualToConstant:54].active = YES;
            [more.heightAnchor constraintEqualToConstant:54].active = YES;
            [more addTarget:self action:@selector(showOtherActions:) forControlEvents:UIControlEventTouchUpInside];
            [commands addArrangedSubview:more];
            [content addArrangedSubview:commands];
        }
    } else {
        [content addArrangedSubview:[self recoveryButton:kLang(@"ProFulfillment_Refresh") selector:@selector(refreshOrder:)]];
    }
    [self installSlipDock:content];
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
}

#pragma mark - Component Helpers

- (UIStackView *)verticalStackWithSpacing:(CGFloat)spacing {
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    stack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    return stack;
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

    UILabel *label = [self labelWithFont:[Styling fontMedium:15] color:(tinted ? UIColor.ppAccentText : UIColor.ppTextPrimary) lines:0];
    label.text = text;
    if (forceLTR) {
        label.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        label.lineBreakMode = NSLineBreakByCharWrapping;
    }
    [chip addArrangedSubview:label];
    return chip;
}

- (NSNumber *)slipQuantityForItem:(NSDictionary *)item {
    NSNumber *quantity = [self manifestNumber:item[@"quantity"]];
    if (quantity.doubleValue <= 0) quantity = [self manifestNumber:item[@"qty"]];
    return quantity.doubleValue > 0 ? quantity : nil;
}

- (NSString *)packDescriptionForItem:(NSDictionary *)item {
    NSString *packName = PPSafeString(Language.isRTL ? item[@"quantityGroupNameAr"] : item[@"quantityGroupNameEn"]);
    if (!packName.length) packName = PPSafeString(item[@"quantityGroupName"]);
    if (!packName.length || [PPSafeString(item[@"quantityGroupId"]) isEqualToString:@"single"]) return @"";
    NSNumber *units = [self manifestNumber:item[@"unitsPerGroup"]];
    return units.integerValue > 1
        ? [NSString stringWithFormat:@"%@ (\u2066×%@\u2069)", packName, [[self manifestNumberFormatter] stringFromNumber:units]]
        : packName;
}

- (UIView *)manifestThumbnail:(NSDictionary *)item side:(CGFloat)side {
    UIView *thumbContainer = [[UIView alloc] init];
    thumbContainer.backgroundColor = [UIColor ppSecondarySurface];
    thumbContainer.layer.cornerRadius = 16;
    thumbContainer.layer.cornerCurve = kCACornerCurveContinuous;
    thumbContainer.userInteractionEnabled = NO;
    thumbContainer.clipsToBounds = YES;
    thumbContainer.translatesAutoresizingMaskIntoConstraints = NO;
    thumbContainer.accessibilityElementsHidden = YES;
    [NSLayoutConstraint activateConstraints:@[
        [thumbContainer.widthAnchor constraintEqualToConstant:side],
        [thumbContainer.heightAnchor constraintEqualToConstant:side],
    ]];

    UIImageSymbolConfiguration *placeholderCfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightMedium];
    UIImageView *placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shippingbox.fill" withConfiguration:placeholderCfg]];
    placeholderIcon.tintColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.55];
    placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
    placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [thumbContainer addSubview:placeholderIcon];

    UIImageView *productImageView = [[UIImageView alloc] init];
    productImageView.contentMode = UIViewContentModeScaleAspectFit;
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
    return thumbContainer;
}

- (UIView *)itemRow:(NSDictionary *)item index:(NSInteger)index {
    [self prefetchCatalogMetaIfNeededForItem:item];
    NSNumber *quantity = [self slipQuantityForItem:item];
    NSString *number = quantity ? [[self manifestNumberFormatter] stringFromNumber:quantity] : kLang(@"ProFulfillment_ManifestUnavailable");
    NSString *name = [self manifestDisplayNameForItem:item index:index];
    NSString *variant = [self manifestVariantForItem:item];
    NSString *pack = [self packDescriptionForItem:item];
    NSMutableArray<NSString *> *specs = [NSMutableArray array];
    if (variant.length) [specs addObject:variant];
    if (pack.length && ![pack isEqualToString:variant]) [specs addObject:pack];

    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    BOOL compact = self.model.deliveryRoute.length > 0 || self.view.bounds.size.width < 360;
    UIStackView *row = large ? [self verticalStackWithSpacing:6] : [self slipLineWithSpacing:12];
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
    UIView *image = [self manifestThumbnail:item side:compact ? 56 : 64];
    UILabel *count = PPFulfillmentGrowingLabel([Styling fontBold:quantity ? 26 : 14], UIColor.ppAccentText);
    count.text = quantity ? [NSString stringWithFormat:@"\u2066× %@\u2069", number] : number;
    count.textAlignment = Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight;
    [count setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [count setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    if (large) {
        UIStackView *top = [self slipLineWithSpacing:12];
        [top addArrangedSubview:image];
        [top addArrangedSubview:count];
        [row addArrangedSubview:top];
    } else {
        [row addArrangedSubview:image];
    }
    UIStackView *words = [self verticalStackWithSpacing:3];
    UILabel *title = PPFulfillmentGrowingLabel([Styling fontBold:18], UIColor.ppTextPrimary);
    title.text = name;
    [words addArrangedSubview:title];
    if (specs.count) {
        UILabel *detail = PPFulfillmentGrowingLabel([Styling fontMedium:15], UIColor.ppTextSecondary);
        detail.text = [specs componentsJoinedByString:@" · "];
        [words addArrangedSubview:detail];
    }
    [row addArrangedSubview:words];
    if (!large) {
        [row addArrangedSubview:count];
        [count.widthAnchor constraintLessThanOrEqualToAnchor:row.widthAnchor multiplier:0.32].active = YES;
    }
    NSMutableArray *spoken = [NSMutableArray arrayWithObject:name];
    [spoken addObjectsFromArray:specs];
    [spoken addObject:[NSString stringWithFormat:@"%@ %@", kLang(@"ProFulfillment_ManifestQuantity"), number]];
    NSString *identifier = [NSString stringWithFormat:@"fulfillment.manifest.%ld", (long)index];
    PPFulfillmentSlipLink *link = [self slipLinkWithContent:row label:[spoken componentsJoinedByString:@". "]
                                               identifier:identifier section:PPFulfillmentSlipItem];
    link.itemIndex = index;
    link.accessibilityHint = kLang(@"ProFulfillment_SlipItemHint");
    return link;
}

- (UIView *)itemDetails:(NSDictionary *)item index:(NSInteger)index {
    UIStackView *row = [self verticalStackWithSpacing:14];
    NSString *itemID = [self manifestItemIdentifier:item];
    NSDictionary *cachedMeta = itemID.length ? self.catalogItemMetaCache[itemID] : nil;
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *identity = [self slipLineWithSpacing:12];
    if (!large) [identity addArrangedSubview:[self manifestThumbnail:item side:72]];
    // Name + Operational Metadata Column
    UIStackView *words = [self verticalStackWithSpacing:6];
    [words setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    NSString *nameText = [self manifestDisplayNameForItem:item index:index];
    UILabel *name = [self labelWithFont:[Styling fontBold:16.5] color:[UIColor ppTextPrimary] lines:0];
    name.text = nameText;
    [words addArrangedSubview:name];

    [identity addArrangedSubview:words];
    [row addArrangedSubview:identity];
    NSMutableArray<UIView *> *chips = [NSMutableArray array];
    NSString *variant = [self manifestVariantForItem:item];
    NSString *swatchHex = PPSafeString(item[@"variantColorHex"]);
    if (variant.length > 0) {
        [chips addObject:[self metadataChipWithText:variant symbol:@"swatchpalette" swatchHex:swatchHex forceLTR:NO tinted:YES]];
    }
    NSString *packLabel = [self packDescriptionForItem:item];
    if (packLabel.length) {
        [chips addObject:[self metadataChipWithText:packLabel symbol:@"shippingbox" swatchHex:nil forceLTR:NO tinted:NO]];
    }

    NSString *sku = PPSafeString(item[@"sku"]);
    if (!sku.length) sku = PPSafeString(cachedMeta[@"sku"]);
    NSString *barcode = PPSafeString(item[@"barcode"]);
    if (!barcode.length) barcode = PPSafeString(cachedMeta[@"barcode"]);
    BOOL barcodeEqualsSKU = (sku.length > 0 && barcode.length > 0 &&
                             [barcode.lowercaseString isEqualToString:sku.lowercaseString]);
    if (sku.length > 0) {
        NSString *skuText = [NSString stringWithFormat:kLang(@"ProFulfillment_SlipSKU"), [NSString stringWithFormat:@"\u2066%@\u2069", sku]];
        [chips addObject:[self metadataChipWithText:skuText symbol:(barcodeEqualsSKU ? @"barcode" : @"tag") swatchHex:nil forceLTR:YES tinted:NO]];
    }

    if (barcode.length > 0 && !barcodeEqualsSKU) {
        [chips addObject:[self metadataChipWithText:barcode symbol:@"barcode" swatchHex:nil forceLTR:YES tinted:NO]];
    }

    NSString *lotNumber = PPSafeString(item[@"lotNumber"]);
    if (lotNumber.length > 0) {
        NSString *lotText = [NSString stringWithFormat:kLang(@"ProFulfillment_ItemLotFormat"), [NSString stringWithFormat:@"\u2068%@\u2069", lotNumber]];
        [chips addObject:[self metadataChipWithText:lotText symbol:@"number" swatchHex:nil forceLTR:NO tinted:NO]];
    }

    NSString *category = PPSafeString(item[@"category"]);
    if (!category.length) category = PPSafeString(cachedMeta[@"category"]);
    if (category.length > 0) {
        [chips addObject:[self metadataChipWithText:category symbol:@"square.grid.2x2" swatchHex:nil forceLTR:NO tinted:NO]];
    }

    NSString *invMode = PPSafeString(item[@"inventoryMode"]).lowercaseString;
    if ([invMode isEqualToString:@"individual_tracked"]) {
        NSString *modeText = kLang(@"ProFulfillment_ItemTrackedUnit");
        [chips addObject:[self metadataChipWithText:modeText symbol:@"pawprint.fill" swatchHex:nil forceLTR:NO tinted:YES]];
    }

    // Keep long mixed-script identifiers on independent lines.
    if (chips.count) {
        UIStackView *metadata = [self verticalStackWithSpacing:6];
        for (UIView *chip in chips) [metadata addArrangedSubview:chip];
        [row addArrangedSubview:metadata];
    }

    NSNumber *quantity = [self slipQuantityForItem:item];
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
    [row addArrangedSubview:[self hairlineDivider]];
    [row addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_ManifestQuantity") value:quantityNumText muted:NO]];
    [row addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_ManifestUnitPrice") value:unitPriceText muted:showSeparateLineTotal]];
    if (showSeparateLineTotal) {
        [row addArrangedSubview:[self financialLedgerRowWithTitle:kLang(@"ProFulfillment_ManifestLineTotal")
                                                        value:[self moneyString:effectiveLineTotal.doubleValue] muted:NO]];
    }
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
    if (!orderNumber.length) orderNumber = @"—";
    if (self.model.parentOrderNumber.length && ![orderNumber hasPrefix:@"#"]) orderNumber = [@"#" stringByAppendingString:orderNumber];
    return [NSString stringWithFormat:kLang(@"ProFulfillment_OrderReference"), [NSString stringWithFormat:@"\u2066%@\u2069", orderNumber]];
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
                [self observedPendingTarget:model]) {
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
            // Authorization loss removes every surface containing this order.
            self.customerChatButton.hidden = YES;
            [self dismissSlipSheet];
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
    // An updated order can arrive before the callable receipt. Never turn
    // another operator’s handover, or a reassignment, into our confirmation.
    if ([self.pendingAction isEqualToString:@"confirm_handover"]) {
        return self.commandAccepted && [model.status isEqualToString:self.pendingTargetStatus] &&
            self.pendingDriverUID.length > 0 && [model.deliveryUserId isEqualToString:self.pendingDriverUID];
    }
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
