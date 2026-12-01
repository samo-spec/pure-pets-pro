#import "PPDeliveryStatusTimelineView.h"
#import "PPDeliveryOrderModel.h"

static BOOL PPTimelineStatusInSet(NSString *status, NSArray<NSString *> *values) {
    for (NSString *candidate in values) if ([status isEqualToString:candidate.lowercaseString]) return YES;
    return NO;
}

@interface PPTimelineStep : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, strong) UIColor *activeColor;
@property (nonatomic, assign) BOOL completed;
@property (nonatomic, assign) BOOL current;
@end
@implementation PPTimelineStep
@end

@interface PPDeliveryStatusTimelineView ()
@property (nonatomic, strong) NSArray<PPTimelineStep *> *steps;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIStackView *stepsStack;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *ratioLabel;
@property (nonatomic, strong) UIButton *disclosure;
@property (nonatomic, strong) UIStackView *stageStrip;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, assign) BOOL terminal;
@end

@implementation PPDeliveryStatusTimelineView

- (UILabel *)journeyLabel:(NSString *)text size:(CGFloat)size bold:(BOOL)bold color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [[UIFontMetrics metricsForTextStyle:bold ? UIFontTextStyleHeadline : UIFontTextStyleBody] scaledFontForFont:bold ? PPFontBold(size) : PPFontRegular(size)];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = 0;
    return label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.contentStack = [[UIStackView alloc] init];
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.spacing = 10;
    [self addSubview:self.contentStack];
    self.statusLabel = [self journeyLabel:@"" size:20 bold:YES color:PrimaryTextClr];
    self.statusLabel.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.contentStack addArrangedSubview:self.statusLabel];
    self.ratioLabel = [self journeyLabel:@"" size:12 bold:NO color:SeconderyTextClr];
    [self.contentStack addArrangedSubview:self.ratioLabel];
    self.stageStrip = [[UIStackView alloc] init];
    self.stageStrip.axis = UILayoutConstraintAxisHorizontal;
    self.stageStrip.distribution = UIStackViewDistributionFillEqually;
    self.stageStrip.spacing = 4;
    self.stageStrip.accessibilityElementsHidden = YES;
    [self.stageStrip.heightAnchor constraintEqualToConstant:5].active = YES;
    [self.contentStack addArrangedSubview:self.stageStrip];
    self.stepsStack = [[UIStackView alloc] init];
    self.stepsStack.axis = UILayoutConstraintAxisVertical;
    self.stepsStack.spacing = 6;
    [self.contentStack addArrangedSubview:self.stepsStack];
    self.disclosure = [UIButton buttonWithType:UIButtonTypeSystem];
    self.disclosure.titleLabel.font = PPFontBold(14);
    self.disclosure.titleLabel.numberOfLines = 0;
    self.disclosure.tintColor = AppPrimaryClr;
    self.disclosure.backgroundColor = [AppPrimaryClr colorWithAlphaComponent:0.06];
    self.disclosure.layer.cornerRadius = 12;
    self.disclosure.layer.cornerCurve = kCACornerCurveContinuous;
    [self.disclosure.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [self.disclosure addTarget:self action:@selector(toggleJourney) forControlEvents:UIControlEventTouchUpInside];
    [self.contentStack addArrangedSubview:self.disclosure];
    [NSLayoutConstraint activateConstraints:@[
        [self.contentStack.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];
    return self;
}

- (void)configureWithOrder:(PPDeliveryOrderModel *)order {
    NSString *delivery = [order.deliveryStatus ?: @"" lowercaseString];
    NSString *rawStatus = [order.rawStatus ?: @"" lowercaseString];
    BOOL isCash = [order isCashOrder];

    NSMutableArray<PPTimelineStep *> *steps = [NSMutableArray array];
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    dateFormatter.dateStyle = NSDateFormatterShortStyle;
    dateFormatter.timeStyle = NSDateFormatterShortStyle;

    PPTimelineStep *placed = [PPTimelineStep new];
    placed.title = kLang(@"Deliv_StatusOrderPlaced");
    placed.activeColor = [UIColor ppWarning];
    if (order.createdAt) {
        placed.subtitle = [dateFormatter stringFromDate:order.createdAt];
    }
    [steps addObject:placed];

    PPTimelineStep *preparing = [PPTimelineStep new];
    preparing.title = kLang(@"Deliv_StatusPreparing");
    preparing.activeColor = [UIColor ppWarning];
    if (order.processedAt) {
        preparing.subtitle = [dateFormatter stringFromDate:order.processedAt];
    }
    [steps addObject:preparing];

    PPTimelineStep *requested = [PPTimelineStep new];
    requested.title = kLang(@"Deliv_StatusRequested");
    requested.activeColor = [UIColor ppWarning];
    if (order.deliveryRequestedAt) {
        requested.subtitle = [dateFormatter stringFromDate:order.deliveryRequestedAt];
    }
    [steps addObject:requested];

    PPTimelineStep *handover = [PPTimelineStep new];
    handover.title = kLang(@"Deliv_StatusAwaitingHandover");
    handover.activeColor = [UIColor ppInfo];
    if (order.deliveryAcceptedAt) {
        handover.subtitle = [dateFormatter stringFromDate:order.deliveryAcceptedAt];
    }
    [steps addObject:handover];

    PPTimelineStep *transit = [PPTimelineStep new];
    transit.title = kLang(@"Deliv_StatusInTransit");
    transit.activeColor = [UIColor ppQuickActionCommunity];
    NSDate *transitDate = order.inTransitAt ?: order.pickedUpAt ?: order.shippedAt;
    if (transitDate) {
        transit.subtitle = [dateFormatter stringFromDate:transitDate];
    }
    [steps addObject:transit];

    PPTimelineStep *delivered = [PPTimelineStep new];
    delivered.title = kLang(@"Deliv_StatusDelivered");
    delivered.activeColor = [UIColor ppSuccess];
    if (order.deliveredAt) {
        delivered.subtitle = [dateFormatter stringFromDate:order.deliveredAt];
    }
    [steps addObject:delivered];

    PPTimelineStep *cashStep = nil;
    if (isCash) {
        cashStep = [PPTimelineStep new];
        cashStep.title = kLang(@"Deliv_StatusPaymentConfirmed");
        cashStep.activeColor = [UIColor ppQuickActionServices];
        NSDate *paymentDate = order.fulfillmentVersion == 1 && ![order hasValidServerCashCollectionReceipt] ? nil : (order.paymentCollectedAt ?: order.paymentConfirmedAt);
        if (paymentDate) {
            cashStep.subtitle = [dateFormatter stringFromDate:paymentDate];
        }
        [steps addObject:cashStep];
    }

    PPTimelineStep *completed = [PPTimelineStep new];
    completed.title = kLang(@"Deliv_StatusCompleted");
    completed.activeColor = [UIColor ppSuccess];
    if (order.completedAt) {
        completed.subtitle = [dateFormatter stringFromDate:order.completedAt];
    }
    [steps addObject:completed];

    NSInteger currentIndex = NSNotFound;
    if (delivery.length == 0 && [rawStatus isEqualToString:PPOrderRawStatusPending]) {
        currentIndex = 0;
    } else if ([delivery isEqualToString:PPDeliveryStatusReadyToShip]) {
        currentIndex = 1;
    } else if ([delivery isEqualToString:PPDeliveryStatusRequested]) {
        currentIndex = 2;
    } else if (PPTimelineStatusInSet(delivery, @[PPDeliveryStatusAssigned, PPDeliveryStatusAwaitingHandover])) {
        currentIndex = 3;
    } else if (PPTimelineStatusInSet(delivery, @[PPDeliveryStatusPickedUp, PPDeliveryStatusInTransit])) {
        currentIndex = 4;
    } else if (PPTimelineStatusInSet(delivery, @[PPDeliveryStatusDelivered, PPDeliveryStatusPaymentPending])) {
        currentIndex = 5;
    } else if ([delivery isEqualToString:PPDeliveryStatusPaymentConfirmed]) {
        currentIndex = isCash ? 6 : 5;
    } else if ([delivery isEqualToString:PPDeliveryStatusCompleted]) {
        currentIndex = isCash ? 7 : 6;
    }

    NSMutableArray<NSNumber *> *reachedFlags = [NSMutableArray array];
    [reachedFlags addObject:@(order.createdAt != nil || rawStatus.length > 0 || delivery.length > 0)];
    [reachedFlags addObject:@(order.processedAt != nil || PPTimelineStatusInSet(delivery, @[
        PPDeliveryStatusReadyToShip,
        PPDeliveryStatusRequested,
        PPDeliveryStatusAssigned,
        PPDeliveryStatusAwaitingHandover,
        PPDeliveryStatusPickedUp,
        PPDeliveryStatusInTransit,
        PPDeliveryStatusDelivered,
        PPDeliveryStatusPaymentPending,
        PPDeliveryStatusPaymentConfirmed,
        PPDeliveryStatusCompleted
    ]))];
    [reachedFlags addObject:@(order.deliveryRequestedAt != nil || PPTimelineStatusInSet(delivery, @[
        PPDeliveryStatusRequested,
        PPDeliveryStatusAssigned,
        PPDeliveryStatusAwaitingHandover,
        PPDeliveryStatusPickedUp,
        PPDeliveryStatusInTransit,
        PPDeliveryStatusDelivered,
        PPDeliveryStatusPaymentPending,
        PPDeliveryStatusPaymentConfirmed,
        PPDeliveryStatusCompleted
    ]))];
    [reachedFlags addObject:@(order.deliveryAcceptedAt != nil || PPTimelineStatusInSet(delivery, @[
        PPDeliveryStatusAssigned,
        PPDeliveryStatusAwaitingHandover,
        PPDeliveryStatusPickedUp,
        PPDeliveryStatusInTransit,
        PPDeliveryStatusDelivered,
        PPDeliveryStatusPaymentPending,
        PPDeliveryStatusPaymentConfirmed,
        PPDeliveryStatusCompleted
    ]))];
    [reachedFlags addObject:@(transitDate != nil || PPTimelineStatusInSet(delivery, @[
        PPDeliveryStatusPickedUp,
        PPDeliveryStatusInTransit,
        PPDeliveryStatusDelivered,
        PPDeliveryStatusPaymentPending,
        PPDeliveryStatusPaymentConfirmed,
        PPDeliveryStatusCompleted
    ]))];
    [reachedFlags addObject:@(order.deliveredAt != nil || PPTimelineStatusInSet(delivery, @[
        PPDeliveryStatusDelivered,
        PPDeliveryStatusPaymentPending,
        PPDeliveryStatusPaymentConfirmed,
        PPDeliveryStatusCompleted
    ]))];
    if (isCash) {
        [reachedFlags addObject:@((order.paymentCollectedAt != nil || order.paymentConfirmedAt != nil) || PPTimelineStatusInSet(delivery, @[
            PPDeliveryStatusPaymentConfirmed,
            PPDeliveryStatusCompleted
        ]))];
    }
    [reachedFlags addObject:@(order.completedAt != nil || [delivery isEqualToString:PPDeliveryStatusCompleted])];

    if (currentIndex != NSNotFound) {
        for (NSInteger idx = 0; idx <= currentIndex && idx < reachedFlags.count; idx++) {
            reachedFlags[idx] = @YES;
        }
    }

    for (NSInteger idx = 0; idx < steps.count; idx++) {
        PPTimelineStep *step = steps[idx];
        BOOL isCurrent = (currentIndex != NSNotFound && idx == currentIndex && ![delivery isEqualToString:PPDeliveryStatusCompleted]);
        BOOL isReached = idx < reachedFlags.count ? reachedFlags[idx].boolValue : NO;
        step.current = isCurrent;
        if (step == cashStep && order.fulfillmentVersion == 1 && ![order hasValidServerCashCollectionReceipt]) {
            isReached = NO;
            isCurrent = NO;
            step.current = NO;
        }
        step.completed = isReached && !isCurrent;
    }

    self.steps = steps.copy;
    self.terminal = [order isTerminal];
    NSInteger reachedCount = 0;
    for (PPTimelineStep *step in self.steps) if (step.completed || step.current) reachedCount++;
    self.statusLabel.text = [order displayStatus];
    self.ratioLabel.text = [NSString stringWithFormat:kLang(@"SOV11_Journey_Recorded"), (long)reachedCount, (long)self.steps.count];
    for (UIView *v in self.stageStrip.arrangedSubviews.copy) {
        [self.stageStrip removeArrangedSubview:v]; [v removeFromSuperview];
    }
    for (PPTimelineStep *step in self.steps) {
        UIView *segment = [UIView new];
        segment.backgroundColor = step.current ? AppPrimaryClr : step.completed ? [UIColor ppSuccess] : [SeconderyTextClr colorWithAlphaComponent:0.15];
        segment.layer.cornerRadius = 2.5;
        [self.stageStrip addArrangedSubview:segment];
    }
    [self rebuildStepRows];
}

- (void)toggleJourney {
    self.expanded = !self.expanded;
    [self rebuildStepRows];
}

- (void)rebuildStepRows {
    for (UIView *v in self.stepsStack.arrangedSubviews.copy) {
        [self.stepsStack removeArrangedSubview:v]; [v removeFromSuperview];
    }
    NSInteger pivot = NSNotFound;
    for (NSInteger i = 0; i < self.steps.count; i++) {
        if (self.steps[i].current) { pivot = i; break; }
        if (self.steps[i].completed) pivot = i;
    }
    for (NSInteger i = 0; i < self.steps.count; i++) {
        PPTimelineStep *step = self.steps[i];
        if (!self.expanded && (pivot == NSNotFound || i < pivot - 1 || i > pivot + (self.terminal ? 0 : 1))) continue;
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 10;
        row.layoutMargins = UIEdgeInsetsMake(7, 9, 7, 9);
        row.layoutMarginsRelativeArrangement = YES;
        row.backgroundColor = step.current ? [AppPrimaryClr colorWithAlphaComponent:0.07] : UIColor.clearColor;
        row.layer.cornerRadius = 10;
        row.layer.cornerCurve = kCACornerCurveContinuous;
        UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:step.current ? @"record.circle" : step.completed ? @"checkmark.circle.fill" : @"circle"]];
        glyph.tintColor = step.current ? AppPrimaryClr : step.completed ? [UIColor ppSuccess] : SeconderyTextClr;
        glyph.contentMode = UIViewContentModeScaleAspectFit;
        [glyph.widthAnchor constraintEqualToConstant:23].active = YES;
        [glyph.heightAnchor constraintEqualToConstant:23].active = YES;
        [row addArrangedSubview:glyph];
        UIStackView *labels = [[UIStackView alloc] init];
        labels.axis = UILayoutConstraintAxisVertical;
        labels.spacing = 2;
        [labels addArrangedSubview:[self journeyLabel:step.title size:14 bold:step.current color:PrimaryTextClr]];
        NSString *state = kLang(step.current ? @"SOV11_Journey_Current" : step.completed ? @"SOV11_Journey_Reached" : @"SOV11_Journey_Upcoming");
        NSString *caption = step.subtitle.length ? [NSString stringWithFormat:@"%@ · %@",state,step.subtitle] : state;
        [labels addArrangedSubview:[self journeyLabel:caption size:11 bold:NO color:SeconderyTextClr]];
        [row addArrangedSubview:labels];
        row.isAccessibilityElement = YES;
        row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", step.title, caption];
        [self.stepsStack addArrangedSubview:row];
    }
    [self.disclosure setTitle:kLang(self.expanded ? @"SOV11_Journey_ShowLess" : @"SOV11_Journey_ShowAll") forState:UIControlStateNormal];
    [self.disclosure setImage:[UIImage systemImageNamed:self.expanded ? @"chevron.up" : @"chevron.down"] forState:UIControlStateNormal];
    self.disclosure.accessibilityValue = kLang(self.expanded ? @"SOV11_Journey_Expanded" : @"SOV11_Journey_Collapsed");
}

@end
