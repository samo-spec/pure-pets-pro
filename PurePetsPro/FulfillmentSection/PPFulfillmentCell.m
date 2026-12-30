#import "PPFulfillmentCell.h"
#import "PPFulfillmentModel.h"

@interface PPFulfillmentCell ()
@property (nonatomic, strong) UIView *surface;
@property (nonatomic, strong) UILabel *referenceLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *itemsLabel;
@property (nonatomic, strong) UIView *nextStepSeparator;
@property (nonatomic, strong) CAGradientLayer *nextStepSeparatorGradient;
@property (nonatomic, strong) UILabel *nextLabel;
@property (nonatomic, strong) UILabel *moneyLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@end

@implementation PPFulfillmentCell

+ (NSString *)reuseIdentifier { return @"PPFulfillmentCell"; }
+ (CGFloat)preferredHeight { return 192.0; } // Estimate only; rows grow with content.

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        _surface = [[UIView alloc] init];
        _surface.backgroundColor = [UIColor ppSurface];
        _surface.layer.cornerRadius = PPCornerCard;
        _surface.layer.cornerCurve = kCACornerCurveContinuous;
        _surface.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        _surface.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_surface];

        UIStackView *content = [[UIStackView alloc] init];
        content.axis = UILayoutConstraintAxisVertical;
        content.spacing = 8.0;
        content.semanticContentAttribute = self.semanticContentAttribute;
        content.translatesAutoresizingMaskIntoConstraints = NO;
        [_surface addSubview:content];
        _referenceLabel = [self labelWithFont:[Styling fontBold:21] color:[UIColor ppTextPrimary]];
        _statusLabel = [self labelWithFont:[Styling fontBold:15] color:[UIColor ppTextSecondary]];
        _itemsLabel = [self labelWithFont:[Styling fontRegular:15] color:[UIColor ppTextSecondary]];
        _nextStepSeparator = [[UIView alloc] init];
        _nextStepSeparator.backgroundColor = UIColor.clearColor;
        _nextStepSeparator.isAccessibilityElement = NO;
        _nextStepSeparator.accessibilityElementsHidden = YES;
        _nextStepSeparator.translatesAutoresizingMaskIntoConstraints = NO;
        _nextStepSeparatorGradient = [CAGradientLayer layer];
        _nextStepSeparatorGradient.startPoint = CGPointMake(0.0, 0.5);
        _nextStepSeparatorGradient.endPoint = CGPointMake(1.0, 0.5);
        _nextStepSeparatorGradient.locations = @[@0.0, @0.18, @0.82, @1.0];
        [_nextStepSeparator.layer addSublayer:_nextStepSeparatorGradient];
        _nextLabel = [self labelWithFont:[Styling fontBold:17] color:[UIColor ppPrimary]];
        _moneyLabel = [self labelWithFont:[Styling fontMedium:14] color:[UIColor ppTextPrimary]];
        _dateLabel = [self labelWithFont:[Styling fontRegular:13] color:[UIColor ppTextSecondary]];
        for (UILabel *label in @[_referenceLabel, _statusLabel, _itemsLabel]) {
            label.isAccessibilityElement = NO;
            [content addArrangedSubview:label];
        }
        [content addArrangedSubview:_nextStepSeparator];
        for (UILabel *label in @[_nextLabel, _moneyLabel, _dateLabel]) {
            label.isAccessibilityElement = NO;
            [content addArrangedSubview:label];
        }
        [content setCustomSpacing:12.0 afterView:_itemsLabel];
        [content setCustomSpacing:12.0 afterView:_nextStepSeparator];
        NSLayoutConstraint *separatorHeight = [_nextStepSeparator.heightAnchor constraintEqualToConstant:1.0];
        separatorHeight.priority = 999.0;
        [NSLayoutConstraint activateConstraints:@[
            [_surface.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_surface.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_surface.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],
            [_surface.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],
            [content.leadingAnchor constraintEqualToAnchor:_surface.leadingAnchor constant:18],
            [content.trailingAnchor constraintEqualToAnchor:_surface.trailingAnchor constant:-18],
            [content.topAnchor constraintEqualToAnchor:_surface.topAnchor constant:18],
            [content.bottomAnchor constraintEqualToAnchor:_surface.bottomAnchor constant:-18],
            separatorHeight,
        ]];
        [self updateBorder];
    }
    return self;
}

- (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] init];
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:font];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    return label;
}

- (void)configureWithModel:(PPFulfillmentModel *)model {
    NSString *reference = model.parentOrderNumber.length ? model.parentOrderNumber : model.fulfillmentID;
    self.referenceLabel.text = [NSString stringWithFormat:kLang(@"ProFulfillment_OrderReference"), reference ?: @"—"];
    self.statusLabel.text = model.statusDisplayName;
    self.statusLabel.textColor = model.statusColor;
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (id item in model.items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *name = PPSafeString(item[@"name"]);
        if (name.length) [names addObject:name];
        if (names.count == 2) break;
    }
    NSString *count = [NSString localizedStringWithFormat:kLang(@"ProFulfillment_ItemCount"), (long)model.itemCount];
    self.itemsLabel.text = names.count ? [NSString stringWithFormat:@"%@ · %@", count, [NSListFormatter localizedStringByJoiningStrings:names]] : count;
    self.nextLabel.text = model.requiresProviderAction
        ? [NSString stringWithFormat:kLang(@"ProFulfillment_NextAction"), model.nextActionForStatus]
        : model.waitingDescription;
    self.nextLabel.textColor = model.requiresProviderAction ? [UIColor ppPrimary] : [UIColor ppTextSecondary];
    BOOL hasNextStep = self.nextLabel.text.length > 0;
    self.nextLabel.hidden = !hasNextStep;
    self.nextStepSeparator.hidden = !hasNextStep;
    NSNumberFormatter *money = [[NSNumberFormatter alloc] init];
    money.locale = [NSLocale localeWithLocaleIdentifier:[Language isRTL] ? @"ar_QA" : @"en_QA"];
    money.numberStyle = NSNumberFormatterCurrencyStyle;
    money.currencyCode = model.currency;
    self.moneyLabel.text = model.hasMoneyProjection
        ? [NSString stringWithFormat:@"%@: %@", kLang(@"Fulfillment_ProviderNet"), [money stringFromNumber:@(model.providerNet)]]
        : kLang(@"ProFulfillment_MoneyUnavailable");
    NSDateFormatter *date = [[NSDateFormatter alloc] init];
    date.locale = money.locale;
    date.dateStyle = NSDateFormatterMediumStyle;
    date.timeStyle = NSDateFormatterShortStyle;
    NSDate *updated = model.updatedAt ?: model.createdAt;
    self.dateLabel.text = updated ? [NSString stringWithFormat:@"%@: %@", kLang(@"Fulfillment_UpdatedAt"), [date stringFromDate:updated]] : nil;
    self.dateLabel.hidden = !updated;
    self.accessibilityLabel = [@[self.referenceLabel.text ?: @"", self.statusLabel.text ?: @"", self.itemsLabel.text ?: @"", self.nextLabel.text ?: @"", self.moneyLabel.text ?: @"", self.dateLabel.text ?: @""] componentsJoinedByString:@". "];
    self.accessibilityHint = kLang(@"ProFulfillment_OpenDossier");
    self.accessibilityIdentifier = [@"fulfillment.order." stringByAppendingString:model.fulfillmentID ?: @""];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.accessibilityLabel = nil;
    self.accessibilityIdentifier = nil;
    self.nextLabel.hidden = NO;
    self.nextStepSeparator.hidden = NO;
    self.surface.backgroundColor = [UIColor ppSurface];
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    // Native press feedback remains immediate and static under Reduce Motion.
    self.surface.backgroundColor = highlighted ? [UIColor ppSecondarySurface] : [UIColor ppSurface];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.nextStepSeparatorGradient.frame = self.nextStepSeparator.bounds;
    [CATransaction commit];
}

- (void)updateBorder {
    self.surface.layer.borderColor = [[UIColor ppSurfaceBorder] resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    UIColor *separator = [[UIColor ppSeparator] resolvedColorWithTraitCollection:self.traitCollection];
    UIColor *clearSeparator = [separator colorWithAlphaComponent:0.0];
    self.nextStepSeparatorGradient.colors = @[
        (id)clearSeparator.CGColor,
        (id)separator.CGColor,
        (id)separator.CGColor,
        (id)clearSeparator.CGColor,
    ];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self updateBorder];
}
@end
