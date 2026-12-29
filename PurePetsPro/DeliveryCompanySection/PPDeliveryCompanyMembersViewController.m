#import "PPDeliveryCompanyMembersViewController.h"
#import "PPDeliveryCompanyService.h"
#import "PPDeliveryService.h"
#import "PPFirebaseCompat.h"
@import FirebaseFunctions;
#import "PPUserMessagesViewController.h"
#import "ChatThreadModel.h"
#import <SDWebImage/UIImageView+WebCache.h>

typedef NS_ENUM(NSInteger, PPDeliveryCompanyInviteFieldType) {
    PPDeliveryCompanyInviteFieldTypeNone = 0,
    PPDeliveryCompanyInviteFieldTypeUID,
    PPDeliveryCompanyInviteFieldTypeEmail,
    PPDeliveryCompanyInviteFieldTypeMobile,
};

typedef NS_ENUM(NSInteger, PPDeliveryCompanyInviteVerificationState) {
    PPDeliveryCompanyInviteVerificationStateIdle = 0,
    PPDeliveryCompanyInviteVerificationStateNeedsAttention,
    PPDeliveryCompanyInviteVerificationStateReady,
    PPDeliveryCompanyInviteVerificationStateSubmitting,
    PPDeliveryCompanyInviteVerificationStateSuccess,
    PPDeliveryCompanyInviteVerificationStateFailure,
};

typedef void (^PPDeliveryCompanyInviteSubmitCompletion)(NSError * _Nullable error);
typedef void (^PPDeliveryCompanyInviteSubmitHandler)(NSString *identifier, NSString *role, PPDeliveryCompanyInviteSubmitCompletion completion);

static NSString *PPDCInviteTrimmedString(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        : @"";
}

static NSString *PPDCInviteDigitsOnly(NSString *value) {
    NSString *trimmed = PPDCInviteTrimmedString(value);
    if (trimmed.length == 0) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"+0123456789"];
    return [[trimmed componentsSeparatedByCharactersInSet:allowed.invertedSet] componentsJoinedByString:@""];
}

static BOOL PPDCInviteLooksLikeEmail(NSString *value) {
    NSString *trimmed = PPDCInviteTrimmedString(value).lowercaseString;
    if (trimmed.length < 5 || [trimmed containsString:@" "]) return NO;
    NSRange atRange = [trimmed rangeOfString:@"@"];
    NSRange dotRange = [trimmed rangeOfString:@"." options:NSBackwardsSearch];
    return atRange.location != NSNotFound &&
           dotRange.location != NSNotFound &&
           atRange.location > 0 &&
           dotRange.location > atRange.location + 1 &&
           dotRange.location < trimmed.length - 1;
}

static BOOL PPDCInviteLooksLikeMobile(NSString *value) {
    NSString *digits = PPDCInviteDigitsOnly(value);
    NSUInteger digitCount = [[digits stringByReplacingOccurrencesOfString:@"+" withString:@""] length];
    return digitCount >= 8 && digitCount <= 15;
}

static BOOL PPDCInviteLooksLikeUID(NSString *value) {
    NSString *trimmed = PPDCInviteTrimmedString(value);
    if (trimmed.length < 6 || trimmed.length > 128) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."];
    return [trimmed rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

// This palette is local to the delivery team. Use system contrast and the existing Pro typefaces.
static UIColor *PPTeamColor(NSUInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                           green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1.0];
}

static UIColor *PPTeamAdaptive(NSUInteger light, NSUInteger dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return PPTeamColor(traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light);
    }];
}

static UIColor *PPTeamAccent(void) { return PPTeamAdaptive(0xAE1741, 0xFF8FAA); }
static UIColor *PPTeamFill(void)   { return PPTeamAdaptive(0xB41C48, 0xBE1C49); }
static UIColor *PPTeamCanvas(void) { return PPTeamAdaptive(0xF4F3F6, 0x0E0E11); }
static UIColor *PPTeamSecondary(void) { return PPTeamAdaptive(0x474751, 0xCECDD4); }
static UIColor *PPTeamSheet(void) { return PPTeamAdaptive(0xF6F5F7, 0x161619); }
static UIColor *PPTeamPanel(void)  { return PPTeamAdaptive(0xFFFFFF, 0x242429); }

static NSString *PPTeamInitials(NSString *name) {
    NSString *first = nil;
    NSString *last = nil;
    for (NSString *word in [name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (!word.length) continue;
        NSString *letter = [word substringWithRange:[word rangeOfComposedCharacterSequenceAtIndex:0]];
        if (!first) first = letter;
        else last = letter;
    }
    if (!first) return @"";
    return (last ? [NSString stringWithFormat:@"%@ %@", first, last] : first).localizedUppercaseString;
}

static UIColor *PPTeamAvatarColor(NSString *name, BOOL foreground) {
    switch (name.hash % 4) {
        case 0: return foreground ? PPTeamAdaptive(0x265D4F, 0xA5E5D7) : PPTeamAdaptive(0xE2F1EB, 0x253533);
        case 1: return foreground ? PPTeamAdaptive(0x3B4072, 0xCCCAFF) : PPTeamAdaptive(0xE7E8FA, 0x2B2D40);
        case 2: return foreground ? PPTeamAdaptive(0x6D4D2E, 0xF2D3AB) : PPTeamAdaptive(0xF5EBD9, 0x392F25);
        default: return foreground ? PPTeamAdaptive(0x882541, 0xFFD7E2) : PPTeamAdaptive(0xF9E6EE, 0x332731);
    }
}

// Both header and cells measure the same table width, including on iPad and in split view.
static const CGFloat PPTeamInset = 17.0;
static CGFloat PPTeamActionWidth(void) { return Language.isRTL ? 62.0 : 70.0; }
static CGFloat PPTeamWorkloadWidth(void) { return Language.isRTL ? 76.0 : 90.0; }
static BOOL PPTeamCompact(CGFloat width, UIContentSizeCategory category) {
    return width < 370.0 ||
        UIContentSizeCategoryCompareToCategory(category, UIContentSizeCategoryExtraLarge) != NSOrderedAscending;
}

static UIStackView *PPTeamStack(NSArray<UIView *> *views, UILayoutConstraintAxis axis, CGFloat gap) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = axis;
    stack.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.spacing = gap;
    return stack;
}

static UIView *PPTeamRule(void) {
    UIView *line = [[UIView alloc] init];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = UIColor.separatorColor;
    [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return line;
}

@interface PPDeliveryCompanyMemberCell : UITableViewCell
@property (nonatomic, strong) UIStackView *surface;
@property (nonatomic, strong) UIStackView *identity;
@property (nonatomic, strong) UIStackView *workload;
@property (nonatomic, strong) UIStackView *details;
@property (nonatomic, strong) UIView *avatarView;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UILabel *monogram;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *roleLabel;
@property (nonatomic, strong) UILabel *contactLabel;
@property (nonatomic, strong) UILabel *availabilityLabel;
@property (nonatomic, strong) UILabel *activeCountLabel;
@property (nonatomic, strong) UIView *actionSlot;
@property (nonatomic, strong) UIButton *disableButton;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, strong) NSLayoutConstraint *workloadWidth;
@property (nonatomic, strong) NSLayoutConstraint *actionWidth;
@property (nonatomic, strong) NSLayoutConstraint *buttonWidth;
@property (nonatomic, copy) dispatch_block_t disableHandler;
@property (nonatomic) NSUInteger avatarGeneration;
- (void)configure:(PPDeliveryCompanyMember *)member showDisable:(BOOL)showDisable compact:(BOOL)compact;
@end

@implementation PPDeliveryCompanyMemberCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
        self.contentView.semanticContentAttribute = self.semanticContentAttribute;

        self.avatarView = [[UIView alloc] init];
        self.avatarView.translatesAutoresizingMaskIntoConstraints = NO;
        self.avatarView.layer.cornerRadius = 19.0;
        self.avatarView.clipsToBounds = YES;
        self.avatarView.accessibilityElementsHidden = YES;
        self.monogram = [self label:PPFontBold(17) color:PrimaryTextClr lines:1];
        self.monogram.textAlignment = NSTextAlignmentCenter;
        self.monogram.adjustsFontSizeToFitWidth = YES;
        self.monogram.minimumScaleFactor = 0.65;
        self.avatarImageView = [[UIImageView alloc] init];
        self.avatarImageView.translatesAutoresizingMaskIntoConstraints = NO;
        self.avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        [self.avatarView addSubview:self.monogram];
        [self.avatarView addSubview:self.avatarImageView];

        UIColor *secondary = PPTeamSecondary();
        self.nameLabel = [self label:PPFontBold(19) color:PrimaryTextClr lines:0];
        self.roleLabel = [self label:PPFontRegular(16) color:secondary lines:0];
        self.contactLabel = [self label:PPFontRegular(15) color:secondary lines:1];
        self.contactLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        self.activeCountLabel = [self label:[UIFont monospacedDigitSystemFontOfSize:21 weight:UIFontWeightSemibold]
                                     color:PrimaryTextClr lines:0];
        self.availabilityLabel = [self label:PPFontBold(14) color:secondary lines:0];
        for (UILabel *label in @[self.nameLabel, self.roleLabel, self.contactLabel]) {
            [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        }
        UIStackView *words = PPTeamStack(@[self.nameLabel, self.roleLabel, self.contactLabel],
                                         UILayoutConstraintAxisVertical, 3.0);
        self.identity = PPTeamStack(@[self.avatarView, words], UILayoutConstraintAxisHorizontal, 10.0);
        self.identity.alignment = UIStackViewAlignmentCenter;
        self.workload = PPTeamStack(@[self.activeCountLabel, self.availabilityLabel], UILayoutConstraintAxisVertical, 5.0);
        self.workloadWidth = [self.workload.widthAnchor constraintEqualToConstant:PPTeamWorkloadWidth()];
        self.details = PPTeamStack(@[self.identity, self.workload], UILayoutConstraintAxisHorizontal, 5.0);
        self.actionSlot = [[UIView alloc] init];
        self.actionSlot.translatesAutoresizingMaskIntoConstraints = NO;
        self.actionSlot.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
        self.actionWidth = [self.actionSlot.widthAnchor constraintEqualToConstant:PPTeamActionWidth()];

        self.disableButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.disableButton.translatesAutoresizingMaskIntoConstraints = NO;
        self.disableButton.titleLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(16)];
        self.disableButton.titleLabel.adjustsFontForContentSizeCategory = YES;
        self.disableButton.titleLabel.numberOfLines = 0;
        self.disableButton.titleLabel.textAlignment = NSTextAlignmentCenter;
        [self.disableButton setTitle:kLang(@"DeliveryCompany_Members_Disable") forState:UIControlStateNormal];
        [self.disableButton setTitleColor:PPTeamAdaptive(0xB32620, 0xFF8C84) forState:UIControlStateNormal];
        [self.disableButton addTarget:self action:@selector(disableTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.actionSlot addSubview:self.disableButton];
        self.buttonWidth = [self.disableButton.widthAnchor constraintEqualToAnchor:self.actionSlot.widthAnchor];
        self.chevronView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(Language.isRTL ? @"chevron.left" : @"chevron.right")]];
        self.chevronView.translatesAutoresizingMaskIntoConstraints = NO;
        self.chevronView.contentMode = UIViewContentModeScaleAspectFit;
        self.chevronView.tintColor = UIColor.secondaryLabelColor;
        [self.actionSlot addSubview:self.chevronView];

        self.surface = PPTeamStack(@[self.details, self.actionSlot], UILayoutConstraintAxisHorizontal, 0.0);
        [self.contentView addSubview:self.surface];
        UIView *rule = PPTeamRule();
        [self.contentView addSubview:rule];
        NSLayoutConstraint *avatarWidth = [self.avatarView.widthAnchor constraintEqualToConstant:38.0];
        avatarWidth.priority = 999;
        NSLayoutConstraint *actionHeight = [self.actionSlot.heightAnchor constraintEqualToAnchor:self.disableButton.heightAnchor];
        actionHeight.priority = UILayoutPriorityDefaultLow;
        [NSLayoutConstraint activateConstraints:@[
            avatarWidth,
            [self.avatarView.heightAnchor constraintEqualToAnchor:self.avatarView.widthAnchor],
            [self.monogram.centerXAnchor constraintEqualToAnchor:self.avatarView.centerXAnchor],
            [self.monogram.centerYAnchor constraintEqualToAnchor:self.avatarView.centerYAnchor],
            [self.monogram.widthAnchor constraintLessThanOrEqualToAnchor:self.avatarView.widthAnchor],
            [self.avatarImageView.topAnchor constraintEqualToAnchor:self.avatarView.topAnchor],
            [self.avatarImageView.leadingAnchor constraintEqualToAnchor:self.avatarView.leadingAnchor],
            [self.avatarImageView.trailingAnchor constraintEqualToAnchor:self.avatarView.trailingAnchor],
            [self.avatarImageView.bottomAnchor constraintEqualToAnchor:self.avatarView.bottomAnchor],
            [self.disableButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],
            [self.disableButton.widthAnchor constraintGreaterThanOrEqualToConstant:44.0],
            [self.disableButton.widthAnchor constraintLessThanOrEqualToAnchor:self.actionSlot.widthAnchor],
            [self.disableButton.trailingAnchor constraintEqualToAnchor:self.actionSlot.trailingAnchor],
            [self.disableButton.centerYAnchor constraintEqualToAnchor:self.actionSlot.centerYAnchor],
            [self.actionSlot.heightAnchor constraintGreaterThanOrEqualToAnchor:self.disableButton.heightAnchor],
            actionHeight,
            [self.chevronView.centerYAnchor constraintEqualToAnchor:self.actionSlot.centerYAnchor],
            [self.chevronView.trailingAnchor constraintEqualToAnchor:self.actionSlot.trailingAnchor constant:-10.0],
            [self.chevronView.widthAnchor constraintEqualToConstant:13.0],
            [self.chevronView.heightAnchor constraintEqualToConstant:17.0],
            [self.surface.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14.0],
            [self.surface.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:PPTeamInset],
            [self.surface.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-PPTeamInset],
            [self.surface.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14.0],
            [rule.leadingAnchor constraintEqualToAnchor:self.surface.leadingAnchor],
            [rule.trailingAnchor constraintEqualToAnchor:self.surface.trailingAnchor],
            [rule.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor]
        ]];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:font];
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = lines;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

- (void)configure:(PPDeliveryCompanyMember *)member showDisable:(BOOL)showDisable compact:(BOOL)compact {
    BOOL largeText = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    self.workloadWidth.active = !compact;
    self.actionWidth.active = !largeText;
    self.buttonWidth.active = !largeText;
    self.surface.axis = largeText ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.surface.alignment = UIStackViewAlignmentFill;
    self.details.axis = compact ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.details.alignment = compact ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.avatarView.hidden = largeText;
    self.activeCountLabel.textAlignment = self.availabilityLabel.textAlignment =
        compact ? Language.alignmentForCurrentLanguage : NSTextAlignmentCenter;
    self.contactLabel.numberOfLines = compact ? 0 : 1;
    self.contactLabel.lineBreakMode = compact ? NSLineBreakByCharWrapping : NSLineBreakByTruncatingMiddle;

    self.nameLabel.text = member.displayName.length ? member.displayName : member.uid;
    self.roleLabel.text = PPDeliveryCompanyRoleDisplayName(member.role);
    NSString *contact = member.phone.length ? member.phone : member.email;
    self.contactLabel.text = contact.length ? [NSString stringWithFormat:@"\u2066%@\u2069", contact] :
        kLang(@"DeliveryCompany_NotAvailable");
    self.monogram.text = PPTeamInitials(self.nameLabel.text);
    self.monogram.textColor = PPTeamAvatarColor(self.nameLabel.text, YES);
    self.avatarView.backgroundColor = PPTeamAvatarColor(self.nameLabel.text, NO);
    BOOL active = [member.status isEqualToString:@"active"];
    BOOL available = active && member.available;
    NSString *availability = !active ? kLang(@"DeliveryCompany_Members_Disabled") :
        (available ? kLang(@"DeliveryCompany_Members_Available") : kLang(@"DeliveryCompany_Members_Unavailable"));
    self.availabilityLabel.text = [NSString stringWithFormat:@"%@ %@", available ? @"●" : @"○", availability];
    self.availabilityLabel.textColor = available ? PPTeamAdaptive(0x00744C, 0x65DBAC) : PPTeamAdaptive(0x56535B, 0xB6B5BF);
    NSString *count = [NSString stringWithFormat:kLang(@"DeliveryCompany_Members_ActiveCount_Format"), (long)member.activeDeliveryCount];
    self.activeCountLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:
        (compact ? PPFontMedium(16) : [UIFont monospacedDigitSystemFontOfSize:21 weight:UIFontWeightSemibold])];
    self.activeCountLabel.text = compact ? count : [NSString stringWithFormat:@"%ld", (long)member.activeDeliveryCount];
    self.disableButton.hidden = !showDisable;
    self.chevronView.hidden = showDisable;
    [self pp_applyAvatarURL:member.photoURL];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@, %@, %@", self.nameLabel.text,
                               self.roleLabel.text, self.contactLabel.text, count, availability];
    self.accessibilityCustomActions = showDisable ?
        @[[[UIAccessibilityCustomAction alloc] initWithName:kLang(@"DeliveryCompany_Members_Disable")
                                                    target:self selector:@selector(pp_confirmDisable:)]] : nil;
}

- (BOOL)pp_confirmDisable:(UIAccessibilityCustomAction *)action {
    if (self.disableButton.hidden || !self.disableHandler) return NO;
    [self disableTapped];
    return YES;
}

- (void)pp_applyAvatarURL:(NSString *)photoURL {
    self.avatarGeneration += 1;
    NSUInteger generation = self.avatarGeneration;
    [self.avatarImageView sd_cancelCurrentImageLoad];
    [self.avatarImageView.layer removeAllAnimations];
    self.avatarImageView.image = nil;
    self.avatarImageView.alpha = 0;
    self.avatarImageView.hidden = YES;
    self.monogram.hidden = NO;
    NSString *safeURL = [photoURL isKindOfClass:NSString.class]
        ? [photoURL stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    NSURL *url = safeURL.length ? [NSURL URLWithString:safeURL] : nil;
    if (!url || self.avatarView.hidden) return;
    __weak typeof(self) weakSelf = self;
    [self.avatarImageView sd_setImageWithURL:url placeholderImage:nil
                                    options:SDWebImageRetryFailed | SDWebImageScaleDownLargeImages
                                  completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.avatarGeneration || !image || error) return;
        self.monogram.hidden = YES;
        self.avatarImageView.hidden = NO;
        NSTimeInterval duration = (UIAccessibilityIsReduceMotionEnabled() || cacheType != SDImageCacheTypeNone) ? 0.0 : 0.18;
        [UIView animateWithDuration:duration animations:^{ self.avatarImageView.alpha = 1.0; }];
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.disableHandler = nil;
    self.accessibilityCustomActions = nil;
    self.avatarGeneration += 1;
    [self.avatarImageView sd_cancelCurrentImageLoad];
    [self.avatarImageView.layer removeAllAnimations];
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    self.monogram.hidden = NO;
    self.surface.alpha = 1.0;
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    self.surface.alpha = highlighted ? 0.7 : 1.0;
}

- (void)disableTapped {
    [PPFunc pp_playTapEffect];
    if (self.disableHandler) self.disableHandler();
}

@end

@interface PPDeliveryCompanyInviteInputFieldView : UIControl
@property (nonatomic, strong) UIStackView *inputRow;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, strong) UILabel *helperLabel;
@property (nonatomic, strong) NSLayoutConstraint *inlineTitleWidth;
- (instancetype)initWithTitle:(NSString *)title placeholder:(NSString *)placeholder;
- (void)setStackedLayout:(BOOL)stacked;
- (void)applyValidationStateWithMessage:(NSString *)message valid:(BOOL)valid highlighted:(BOOL)highlighted;
@end

@implementation PPDeliveryCompanyInviteInputFieldView

- (instancetype)initWithTitle:(NSString *)title placeholder:(NSString *)placeholder {
    if (self = [super initWithFrame:CGRectZero]) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
        self.isAccessibilityElement = NO;

        UILabel *label = [[UILabel alloc] init];
        label.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontBold(16)];
        label.textColor = PrimaryTextClr;
        label.text = title;
        label.numberOfLines = 0;
        label.adjustsFontForContentSizeCategory = YES;
        label.textAlignment = Language.alignmentForCurrentLanguage;
        label.isAccessibilityElement = NO;
        [label setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

        // UID, email and international phone values retain their reading order in Arabic.
        self.textField = [[UITextField alloc] init];
        self.textField.borderStyle = UITextBorderStyleNone;
        self.textField.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontMedium(17)];
        self.textField.textColor = PrimaryTextClr;
        self.textField.tintColor = PPTeamAccent();
        self.textField.placeholder = placeholder;
        self.textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        self.textField.adjustsFontForContentSizeCategory = YES;
        self.textField.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        self.textField.textAlignment = NSTextAlignmentLeft;
        self.textField.accessibilityLabel = title;
        [self.textField setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.textField setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.textField.heightAnchor constraintGreaterThanOrEqualToConstant:44.0].active = YES;

        self.inputRow = PPTeamStack(@[label, self.textField], UILayoutConstraintAxisHorizontal, 10.0);
        self.inputRow.alignment = UIStackViewAlignmentCenter;
        self.inlineTitleWidth = [label.widthAnchor constraintLessThanOrEqualToAnchor:self.inputRow.widthAnchor multiplier:0.43];

        self.helperLabel = [[UILabel alloc] init];
        self.helperLabel.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontRegular(14)];
        self.helperLabel.textColor = [UIColor ppError];
        self.helperLabel.adjustsFontForContentSizeCategory = YES;
        self.helperLabel.numberOfLines = 0;
        self.helperLabel.textAlignment = Language.alignmentForCurrentLanguage;
        self.helperLabel.hidden = YES;
        self.helperLabel.isAccessibilityElement = NO;

        UIStackView *body = PPTeamStack(@[self.inputRow, self.helperLabel], UILayoutConstraintAxisVertical, 3.0);
        [self addSubview:body];
        [NSLayoutConstraint activateConstraints:@[
            [body.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [body.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [body.topAnchor constraintEqualToAnchor:self.topAnchor constant:5.0],
            [body.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5.0],
            self.inlineTitleWidth
        ]];
    }
    return self;
}

- (void)setStackedLayout:(BOOL)stacked {
    if (stacked == (self.inputRow.axis == UILayoutConstraintAxisVertical)) return;
    self.inlineTitleWidth.active = NO;
    self.inputRow.axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.inputRow.alignment = stacked ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.inputRow.spacing = stacked ? 2.0 : 10.0;
    self.inlineTitleWidth.active = !stacked;
}

- (void)applyValidationStateWithMessage:(NSString *)message valid:(BOOL)valid highlighted:(BOOL)highlighted {
    self.helperLabel.text = message;
    self.helperLabel.hidden = valid || !highlighted;
    self.textField.accessibilityHint = message;
    self.textField.textColor = highlighted ? [UIColor ppError] : PrimaryTextClr;
}

@end

@interface PPDeliveryCompanyInviteRoleButton : UIControl
@property (nonatomic, copy) NSString *role;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIImageView *selectionView;
- (instancetype)initWithRole:(NSString *)role subtitle:(NSString *)subtitle;
- (void)applySelected:(BOOL)selected enabled:(BOOL)enabled;
@end

@implementation PPDeliveryCompanyInviteRoleButton

- (instancetype)initWithRole:(NSString *)role subtitle:(NSString *)subtitle {
    if (self = [super initWithFrame:CGRectZero]) {
        self.role = role;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
        self.exclusiveTouch = YES;
        self.backgroundColor = PPTeamPanel();
        self.layer.cornerRadius = 15.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        self.titleLabel = [[UILabel alloc] init];
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.titleLabel.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontBold(17)];
        self.titleLabel.text = PPDeliveryCompanyRoleDisplayName(role);
        self.titleLabel.numberOfLines = 0;
        self.titleLabel.adjustsFontForContentSizeCategory = YES;
        self.titleLabel.textAlignment = Language.alignmentForCurrentLanguage;
        [self addSubview:self.titleLabel];

        UILabel *detail = [[UILabel alloc] init];
        detail.translatesAutoresizingMaskIntoConstraints = NO;
        detail.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontRegular(14)];
        detail.textColor = PPTeamSecondary();
        detail.numberOfLines = 0;
        detail.adjustsFontForContentSizeCategory = YES;
        detail.textAlignment = Language.alignmentForCurrentLanguage;
        detail.text = subtitle;
        [self addSubview:detail];

        self.selectionView = [[UIImageView alloc] init];
        self.selectionView.translatesAutoresizingMaskIntoConstraints = NO;
        self.selectionView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:self.selectionView];
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = self.titleLabel.text;
        self.accessibilityValue = subtitle;

        // Both columns share a row height. Extra space sits below the shorter description.
        NSLayoutConstraint *bottom = [detail.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12.0];
        bottom.priority = UILayoutPriorityDefaultLow - 1.0;
        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintGreaterThanOrEqualToConstant:72.0],
            [self.titleLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:12.0],
            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:13.0],
            [self.titleLabel.trailingAnchor constraintEqualToAnchor:self.selectionView.leadingAnchor constant:-6.0],
            [self.selectionView.centerYAnchor constraintEqualToAnchor:self.titleLabel.centerYAnchor],
            [self.selectionView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10.0],
            [self.selectionView.widthAnchor constraintEqualToConstant:21.0],
            [self.selectionView.heightAnchor constraintEqualToConstant:21.0],
            [detail.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:7.0],
            [detail.leadingAnchor constraintEqualToAnchor:self.titleLabel.leadingAnchor],
            [detail.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-13.0],
            [detail.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-12.0],
            bottom
        ]];
        [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withTarget:self action:@selector(refreshBorderColor)];
        [self applySelected:NO enabled:NO];
    }
    return self;
}

- (void)applySelected:(BOOL)selected enabled:(BOOL)enabled {
    self.enabled = enabled;
    self.userInteractionEnabled = enabled;
    self.selected = selected;
    self.alpha = enabled ? 1.0 : 0.72;
    self.titleLabel.textColor = selected ? PPTeamAccent() : PrimaryTextClr;
    self.layer.borderWidth = selected ? 1.5 : 0.0;
    [self refreshBorderColor];
    self.selectionView.image = [UIImage systemImageNamed:selected ? @"checkmark.circle.fill" : @"circle"];
    self.selectionView.tintColor = selected ? PPTeamAccent() : SeconderyTextClr;
    self.accessibilityTraits = UIAccessibilityTraitButton |
        (selected ? UIAccessibilityTraitSelected : 0) | (enabled ? 0 : UIAccessibilityTraitNotEnabled);
}

- (void)refreshBorderColor {
    self.layer.borderColor = [PPTeamAccent() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

@end

@interface PPDeliveryCompanyInviteMemberSheetViewController : UIViewController <UITextFieldDelegate>
@property (nonatomic, copy) PPDeliveryCompanyInviteSubmitHandler submitHandler;
@property (nonatomic, copy) dispatch_block_t successHandler;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentView;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIStackView *pageStack;
@property (nonatomic, strong) UIStackView *footerStack;
@property (nonatomic, assign) CGFloat previousScrollHeight;
@property (nonatomic, strong) UILabel *statusTitleLabel;
@property (nonatomic, strong) UILabel *statusSubtitleLabel;
@property (nonatomic, strong) PPDeliveryCompanyInviteInputFieldView *uidFieldView;
@property (nonatomic, strong) PPDeliveryCompanyInviteInputFieldView *emailFieldView;
@property (nonatomic, strong) PPDeliveryCompanyInviteInputFieldView *mobileFieldView;
@property (nonatomic, strong) UILabel *roleLockLabel;
@property (nonatomic, strong) UIStackView *roleStackView;
@property (nonatomic, copy) NSArray<PPDeliveryCompanyInviteRoleButton *> *roleButtons;
@property (nonatomic, strong) UIButton *submitButton;
@property (nonatomic, strong) UILabel *footnoteLabel;
@property (nonatomic, copy) NSString *selectedRole;
@property (nonatomic, copy) NSString *resolvedIdentifier;
@property (nonatomic, assign) PPDeliveryCompanyInviteFieldType resolvedFieldType;
@property (nonatomic, assign) PPDeliveryCompanyInviteVerificationState verificationState;
@property (nonatomic, assign) BOOL didRunEntrance;
@end

@implementation PPDeliveryCompanyInviteMemberSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PPTeamSheet();
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self buildUI];
    [self prepareEntranceState];
    [self updateValidationState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self prepareEntranceState];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self runEntranceIfNeeded];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGRect safeFrame = self.view.safeAreaLayoutGuide.layoutFrame;
    UIContentSizeCategory size = self.traitCollection.preferredContentSizeCategory;
    BOOL stacked = CGRectGetWidth(safeFrame) < 350.0 ||
        UIContentSizeCategoryCompareToCategory(size, UIContentSizeCategoryExtraLarge) == NSOrderedDescending;
    [self.uidFieldView setStackedLayout:stacked];
    [self.emailFieldView setStackedLayout:stacked];
    [self.mobileFieldView setStackedLayout:stacked];
    for (UIStackView *row in self.roleStackView.arrangedSubviews) {
        if (stacked == (row.axis == UILayoutConstraintAxisVertical)) continue;
        row.distribution = UIStackViewDistributionFill;
        row.axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        if (!stacked) row.distribution = UIStackViewDistributionFillEqually;
    }

    // Keep the form scrollable when the keyboard or large type leaves too little room for a pinned action.
    CGFloat keyboardTop = CGRectGetMinY(self.view.keyboardLayoutGuide.layoutFrame);
    CGFloat availableHeight = MIN(keyboardTop, CGRectGetMaxY(safeFrame)) - CGRectGetMinY(safeFrame);
    BOOL inlineAction = availableHeight < 275.0 || UIContentSizeCategoryIsAccessibilityCategory(size);
    UIStackView *host = inlineAction ? self.contentView : self.pageStack;
    if (self.footerStack.superview != host) {
        [self.footerStack removeFromSuperview];
        [host addArrangedSubview:self.footerStack];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat height = CGRectGetHeight(self.scrollView.bounds);
    if (self.previousScrollHeight == height) return;
    self.previousScrollHeight = height;
    for (PPDeliveryCompanyInviteInputFieldView *field in @[self.uidFieldView, self.emailFieldView, self.mobileFieldView]) {
        if (field.textField.isFirstResponder) {
            [self revealField:field.textField];
            break;
        }
    }
}

- (void)revealField:(UITextField *)field {
    CGRect rect = [field convertRect:field.bounds toView:self.scrollView];
    [self.scrollView scrollRectToVisible:CGRectInset(rect, 0.0, -8.0) animated:NO];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self revealField:textField];
}

- (void)buildUI {
    UILabel *titleLabel = [self label:PPFontBold(20) color:PrimaryTextClr lines:0];
    titleLabel.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontBold(20) maximumPointSize:25.0];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.text = kLang(@"DeliveryCompany_Members_InviteTitle");
    titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.view addSubview:titleLabel];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.closeButton.titleLabel.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontBold(17) maximumPointSize:21.0];
    self.closeButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    [self.closeButton setTitle:kLang(@"Close") forState:UIControlStateNormal];
    self.closeButton.tintColor = PPTeamAccent();
    [self.closeButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.closeButton addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.closeButton];

    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.delaysContentTouches = NO;
    self.scrollView.canCancelContentTouches = YES;

    self.pageStack = PPTeamStack(@[self.scrollView], UILayoutConstraintAxisVertical, 0.0);
    [self.view addSubview:self.pageStack];
    self.contentView = PPTeamStack(@[], UILayoutConstraintAxisVertical, 14.0);
    [self.scrollView addSubview:self.contentView];

    UILabel *intro = [self label:PPFontRegular(16) color:PPTeamSecondary() lines:0];
    intro.text = kLang(@"DeliveryCompany_Members_InviteSheet_IdentifierOrder");
    [self.contentView addArrangedSubview:intro];

    UIStackView *fieldsStack = PPTeamStack(@[], UILayoutConstraintAxisVertical, 0.0);
    fieldsStack.backgroundColor = PPTeamPanel();
    fieldsStack.layer.cornerRadius = 17.0;
    fieldsStack.layer.cornerCurve = kCACornerCurveContinuous;
    fieldsStack.layoutMarginsRelativeArrangement = YES;
    fieldsStack.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0.0, 14.0, 0.0, 14.0);
    [self.contentView addArrangedSubview:fieldsStack];
    [self.contentView setCustomSpacing:18.0 afterView:fieldsStack];

    self.uidFieldView = [[PPDeliveryCompanyInviteInputFieldView alloc] initWithTitle:kLang(@"DeliveryCompany_Members_InviteSheet_UIDTitle")
                                                                          placeholder:kLang(@"DeliveryCompany_Members_InviteSheet_UIDPlaceholder")];
    self.uidFieldView.textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.uidFieldView.textField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.uidFieldView.textField.keyboardType = UIKeyboardTypeASCIICapable;
    self.uidFieldView.textField.returnKeyType = UIReturnKeyNext;
    self.uidFieldView.textField.delegate = self;
    [self.uidFieldView.textField addTarget:self action:@selector(textFieldValueChanged:) forControlEvents:UIControlEventEditingChanged];
    [fieldsStack addArrangedSubview:self.uidFieldView];
    [fieldsStack addArrangedSubview:PPTeamRule()];

    self.emailFieldView = [[PPDeliveryCompanyInviteInputFieldView alloc] initWithTitle:kLang(@"DeliveryCompany_Members_InviteSheet_EmailTitle")
                                                                            placeholder:kLang(@"DeliveryCompany_Members_InviteSheet_EmailPlaceholder")];
    self.emailFieldView.textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.emailFieldView.textField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.emailFieldView.textField.keyboardType = UIKeyboardTypeEmailAddress;
    self.emailFieldView.textField.returnKeyType = UIReturnKeyNext;
    self.emailFieldView.textField.delegate = self;
    [self.emailFieldView.textField addTarget:self action:@selector(textFieldValueChanged:) forControlEvents:UIControlEventEditingChanged];
    [fieldsStack addArrangedSubview:self.emailFieldView];
    [fieldsStack addArrangedSubview:PPTeamRule()];

    self.mobileFieldView = [[PPDeliveryCompanyInviteInputFieldView alloc] initWithTitle:kLang(@"DeliveryCompany_Members_InviteSheet_MobileTitle")
                                                                             placeholder:kLang(@"DeliveryCompany_Members_InviteSheet_MobilePlaceholder")];
    self.mobileFieldView.textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.mobileFieldView.textField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.mobileFieldView.textField.keyboardType = UIKeyboardTypePhonePad;
    self.mobileFieldView.textField.returnKeyType = UIReturnKeyDone;
    self.mobileFieldView.textField.delegate = self;
    [self.mobileFieldView.textField addTarget:self action:@selector(textFieldValueChanged:) forControlEvents:UIControlEventEditingChanged];
    [fieldsStack addArrangedSubview:self.mobileFieldView];

    UILabel *rolesTitle = [self label:PPFontBold(20) color:PrimaryTextClr lines:0];
    rolesTitle.text = kLang(@"DeliveryCompany_Members_InviteSheet_RoleTitle");
    rolesTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.contentView addArrangedSubview:rolesTitle];
    [self.contentView setCustomSpacing:5.0 afterView:rolesTitle];
    self.roleLockLabel = [self label:PPFontRegular(14) color:PPTeamSecondary() lines:0];
    [self.contentView addArrangedSubview:self.roleLockLabel];
    [self.contentView setCustomSpacing:10.0 afterView:self.roleLockLabel];

    self.roleStackView = PPTeamStack(@[], UILayoutConstraintAxisVertical, 9.0);
    [self.contentView addArrangedSubview:self.roleStackView];

    NSArray<NSDictionary *> *roleConfigs = @[
        @{@"role": PPDeliveryCompanyRoleDriver, @"subtitle": kLang(@"DeliveryCompany_Members_InviteSheet_RoleSubtitle_Driver")},
        @{@"role": PPDeliveryCompanyRoleDispatcher, @"subtitle": kLang(@"DeliveryCompany_Members_InviteSheet_RoleSubtitle_Dispatcher")},
        @{@"role": PPDeliveryCompanyRoleViewer, @"subtitle": kLang(@"DeliveryCompany_Members_InviteSheet_RoleSubtitle_Viewer")},
        @{@"role": PPDeliveryCompanyRoleOwner, @"subtitle": kLang(@"DeliveryCompany_Members_InviteSheet_RoleSubtitle_Owner")}
    ];
    NSMutableArray *roleButtons = [NSMutableArray array];
    UIStackView *row = nil;
    for (NSDictionary *config in roleConfigs) {
        if (roleButtons.count % 2 == 0) {
            row = PPTeamStack(@[], UILayoutConstraintAxisHorizontal, 9.0);
            row.distribution = UIStackViewDistributionFillEqually;
            [self.roleStackView addArrangedSubview:row];
        }
        PPDeliveryCompanyInviteRoleButton *button =
            [[PPDeliveryCompanyInviteRoleButton alloc] initWithRole:config[@"role"] subtitle:config[@"subtitle"]];
        [button addTarget:self action:@selector(roleButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [row addArrangedSubview:button];
        [roleButtons addObject:button];
    }
    self.roleButtons = roleButtons.copy;

    self.footnoteLabel = [self label:PPFontRegular(14) color:PPTeamSecondary() lines:0];
    self.footnoteLabel.text = kLang(@"DeliveryCompany_Members_InviteSheet_Footnote");
    [self.contentView addArrangedSubview:self.footnoteLabel];

    // Verbose server errors belong to the scrollable area, never on top of a role or field.
    self.statusSubtitleLabel = [self label:PPFontRegular(15) color:[UIColor ppError] lines:0];
    self.statusSubtitleLabel.hidden = YES;
    [self.contentView addArrangedSubview:self.statusSubtitleLabel];

    self.statusTitleLabel = [self label:PPFontMedium(16) color:PrimaryTextClr lines:0];
    self.statusTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.submitButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.submitButton.backgroundColor = PPTeamFill();
    self.submitButton.layer.cornerRadius = 15.0;
    self.submitButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.submitButton.titleLabel.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:PPFontBold(19) maximumPointSize:26.0];
    self.submitButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.submitButton.titleLabel.numberOfLines = 0;
    self.submitButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.submitButton setTitle:kLang(@"DeliveryCompany_Members_InviteSheet_Submit") forState:UIControlStateNormal];
    [self.submitButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [self.submitButton addTarget:self action:@selector(submitTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.submitButton.heightAnchor constraintGreaterThanOrEqualToConstant:50.0].active = YES;

    self.footerStack = PPTeamStack(@[PPTeamRule(), self.statusTitleLabel, self.submitButton], UILayoutConstraintAxisVertical, 9.0);
    [self.pageStack addArrangedSubview:self.footerStack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.closeButton.topAnchor constraintEqualToAnchor:safe.topAnchor constant:13.0],
        [self.closeButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
        [self.closeButton.widthAnchor constraintGreaterThanOrEqualToConstant:44.0],
        [self.closeButton.heightAnchor constraintGreaterThanOrEqualToConstant:48.0],
        [titleLabel.centerYAnchor constraintEqualToAnchor:self.closeButton.centerYAnchor],
        [titleLabel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.closeButton.leadingAnchor constant:-8.0],
        [titleLabel.topAnchor constraintGreaterThanOrEqualToAnchor:self.closeButton.topAnchor constant:4.0],
        [self.pageStack.topAnchor constraintEqualToAnchor:self.closeButton.bottomAnchor constant:6.0],
        [self.pageStack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:19.0],
        [self.pageStack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-19.0],
        [self.pageStack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8.0],
        [self.contentView.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:8.0],
        [self.contentView.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
        [self.contentView.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-16.0],
        [self.contentView.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor]
    ]];
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [[UIFontMetrics defaultMetrics] scaledFontForFont:font];
    label.textColor = color;
    label.numberOfLines = lines;
    label.adjustsFontForContentSizeCategory = YES;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    return label;
}

- (void)prepareEntranceState {
    if (self.didRunEntrance || UIAccessibilityIsReduceMotionEnabled()) return;
    self.contentView.alpha = 0.0;
    self.contentView.transform = CGAffineTransformMakeTranslation(0.0, 6.0);
}

- (void)runEntranceIfNeeded {
    if (self.didRunEntrance) return;
    self.didRunEntrance = YES;
    void (^finish)(void) = ^{
        self.contentView.alpha = 1.0;
        self.contentView.transform = CGAffineTransformIdentity;
    };
    if (UIAccessibilityIsReduceMotionEnabled()) {
        finish();
    } else {
        [UIView animateWithDuration:0.22 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:finish completion:nil];
    }
}


- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)textFieldValueChanged:(UITextField *)textField {
    [self updateValidationState];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.uidFieldView.textField) {
        [self.emailFieldView.textField becomeFirstResponder];
    } else if (textField == self.emailFieldView.textField) {
        [self.mobileFieldView.textField becomeFirstResponder];
    } else {
        [textField resignFirstResponder];
    }
    return YES;
}

- (void)roleButtonTapped:(PPDeliveryCompanyInviteRoleButton *)sender {
    if (self.verificationState != PPDeliveryCompanyInviteVerificationStateReady &&
        self.verificationState != PPDeliveryCompanyInviteVerificationStateSuccess &&
        self.verificationState != PPDeliveryCompanyInviteVerificationStateFailure) {
        return;
    }
    [PPFunc pp_playTapEffect];
    self.selectedRole = sender.role;
    [self updateRoleSelection];
    [self updateSubmitButtonState];
}

- (void)updateValidationState {
    NSString *uid = PPDCInviteTrimmedString(self.uidFieldView.textField.text);
    NSString *email = PPDCInviteTrimmedString(self.emailFieldView.textField.text).lowercaseString;
    NSString *mobile = PPDCInviteTrimmedString(self.mobileFieldView.textField.text);

    BOOL hasUID = uid.length > 0;
    BOOL hasEmail = email.length > 0;
    BOOL hasMobile = mobile.length > 0;

    BOOL uidValid = hasUID && PPDCInviteLooksLikeUID(uid);
    BOOL emailValid = hasEmail && PPDCInviteLooksLikeEmail(email);
    BOOL mobileValid = hasMobile && PPDCInviteLooksLikeMobile(mobile);

    [self.uidFieldView applyValidationStateWithMessage:(uidValid ? kLang(@"DeliveryCompany_Members_InviteSheet_UIDValid") : (hasUID ? kLang(@"DeliveryCompany_Members_InviteSheet_UIDInvalid") : kLang(@"DeliveryCompany_Members_InviteSheet_UIDHint")))
                                                 valid:uidValid
                                           highlighted:(hasUID && !uidValid)];
    [self.emailFieldView applyValidationStateWithMessage:(emailValid ? kLang(@"DeliveryCompany_Members_InviteSheet_EmailValid") : (hasEmail ? kLang(@"DeliveryCompany_Members_InviteSheet_EmailInvalid") : kLang(@"DeliveryCompany_Members_InviteSheet_EmailHint")))
                                                   valid:emailValid
                                             highlighted:(hasEmail && !emailValid)];
    [self.mobileFieldView applyValidationStateWithMessage:(mobileValid ? kLang(@"DeliveryCompany_Members_InviteSheet_MobileValid") : (hasMobile ? kLang(@"DeliveryCompany_Members_InviteSheet_MobileInvalid") : kLang(@"DeliveryCompany_Members_InviteSheet_MobileHint")))
                                                    valid:mobileValid
                                              highlighted:(hasMobile && !mobileValid)];

    self.resolvedIdentifier = @"";
    self.resolvedFieldType = PPDeliveryCompanyInviteFieldTypeNone;
    if (uidValid) {
        self.resolvedIdentifier = uid;
        self.resolvedFieldType = PPDeliveryCompanyInviteFieldTypeUID;
    } else if (emailValid) {
        self.resolvedIdentifier = email;
        self.resolvedFieldType = PPDeliveryCompanyInviteFieldTypeEmail;
    } else if (mobileValid) {
        self.resolvedIdentifier = mobile;
        self.resolvedFieldType = PPDeliveryCompanyInviteFieldTypeMobile;
    }

    BOOL hasAnyInput = hasUID || hasEmail || hasMobile;
    BOOL hasAnyInvalidInput = (hasUID && !uidValid) || (hasEmail && !emailValid) || (hasMobile && !mobileValid);
    BOOL ready = self.resolvedIdentifier.length > 0 && !hasAnyInvalidInput;

    if (!hasAnyInput) {
        [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateIdle error:nil];
    } else if (ready) {
        [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateReady error:nil];
    } else {
        [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateNeedsAttention error:nil];
    }

    if (!ready) {
        self.selectedRole = nil;
    }
    [self updateRoleSelection];
    [self updateSubmitButtonState];
}

- (void)updateVerificationStatus:(PPDeliveryCompanyInviteVerificationState)state error:(NSError *)error {
    self.verificationState = state;
    UIColor *accent = PrimaryTextClr;
    NSString *title = @"";
    NSString *subtitle = @"";

    switch (state) {
        case PPDeliveryCompanyInviteVerificationStateIdle:
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusIdleTitle");
            subtitle = kLang(@"DeliveryCompany_Members_InviteSheet_StatusIdleSubtitle");
            break;
        case PPDeliveryCompanyInviteVerificationStateNeedsAttention:
            accent = [UIColor ppWarning];
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusNeedsAttentionTitle");
            subtitle = kLang(@"DeliveryCompany_Members_InviteSheet_StatusNeedsAttentionSubtitle");
            break;
        case PPDeliveryCompanyInviteVerificationStateReady: {
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusReadyTitle");
            NSString *methodKey = @"DeliveryCompany_Members_InviteSheet_MethodUID";
            if (self.resolvedFieldType == PPDeliveryCompanyInviteFieldTypeEmail) {
                methodKey = @"DeliveryCompany_Members_InviteSheet_MethodEmail";
            } else if (self.resolvedFieldType == PPDeliveryCompanyInviteFieldTypeMobile) {
                methodKey = @"DeliveryCompany_Members_InviteSheet_MethodMobile";
            }
            title = [NSString stringWithFormat:@"%@ · %@", title, kLang(methodKey)];
            subtitle = [NSString stringWithFormat:kLang(@"DeliveryCompany_Members_InviteSheet_StatusReadySubtitle_Format"),
                        self.resolvedIdentifier ?: @"",
                        kLang(methodKey)];
            break;
        }
        case PPDeliveryCompanyInviteVerificationStateSubmitting:
            accent = PrimaryTextClr;
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusSubmittingTitle");
            subtitle = kLang(@"DeliveryCompany_Members_InviteSheet_StatusSubmittingSubtitle");
            break;
        case PPDeliveryCompanyInviteVerificationStateSuccess:
            accent = [UIColor ppSuccess];
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusSuccessTitle");
            subtitle = kLang(@"DeliveryCompany_Members_InviteSheet_StatusSuccessSubtitle");
            break;
        case PPDeliveryCompanyInviteVerificationStateFailure:
            accent = [UIColor ppError];
            title = kLang(@"DeliveryCompany_Members_InviteSheet_StatusFailureTitle");
            subtitle = error.localizedDescription.length ? error.localizedDescription : kLang(@"DeliveryCompany_Members_InviteSheet_StatusFailureSubtitle");
            break;
    }

    self.statusTitleLabel.text = title;
    self.statusSubtitleLabel.text = subtitle;
    self.statusTitleLabel.textColor = accent;
    BOOL failed = state == PPDeliveryCompanyInviteVerificationStateFailure;
    self.statusTitleLabel.accessibilityHint = failed ? nil : subtitle;
    self.statusSubtitleLabel.hidden = !failed;
    if (failed) {
        [self.view layoutIfNeeded];
        CGRect errorRect = [self.statusSubtitleLabel convertRect:self.statusSubtitleLabel.bounds toView:self.scrollView];
        [self.scrollView scrollRectToVisible:errorRect animated:!UIAccessibilityIsReduceMotionEnabled()];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, subtitle);
    }
}

- (void)updateRoleSelection {
    BOOL rolesEnabled = self.verificationState == PPDeliveryCompanyInviteVerificationStateReady ||
                        self.verificationState == PPDeliveryCompanyInviteVerificationStateSuccess ||
                        self.verificationState == PPDeliveryCompanyInviteVerificationStateFailure;
    self.roleLockLabel.text = rolesEnabled
        ? kLang(@"DeliveryCompany_Members_InviteSheet_RoleUnlocked")
        : kLang(@"DeliveryCompany_Members_InviteSheet_RoleLocked");
    self.roleLockLabel.textColor = rolesEnabled ? SeconderyTextClr : [UIColor ppWarning];

    for (PPDeliveryCompanyInviteRoleButton *button in self.roleButtons) {
        [button applySelected:[button.role isEqualToString:self.selectedRole] enabled:rolesEnabled];
    }
}

- (void)updateSubmitButtonState {
    BOOL ready = self.resolvedIdentifier.length > 0 &&
                 self.selectedRole.length > 0 &&
                 self.verificationState != PPDeliveryCompanyInviteVerificationStateSubmitting;
    self.submitButton.enabled = ready;
    self.submitButton.alpha = ready ? 1.0 : 0.48;
    NSString *title = (self.verificationState == PPDeliveryCompanyInviteVerificationStateSubmitting)
        ? kLang(@"DeliveryCompany_Members_InviteSheet_Submitting")
        : kLang(@"DeliveryCompany_Members_InviteSheet_Submit");
    [self.submitButton setTitle:title forState:UIControlStateNormal];
}

- (void)submitTapped {
    if (self.resolvedIdentifier.length == 0 || self.selectedRole.length == 0 || !self.submitHandler) return;
    [self.view endEditing:YES];
    [PPFunc pp_playTapEffect];
    [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateSubmitting error:nil];
    [self updateSubmitButtonState];

    __weak typeof(self) weakSelf = self;
    self.submitHandler(self.resolvedIdentifier, self.selectedRole, ^(NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (error) {
                [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateFailure error:error];
                [self updateSubmitButtonState];
                return;
            }

            [self updateVerificationStatus:PPDeliveryCompanyInviteVerificationStateSuccess error:nil];
            self.submitButton.enabled = NO;
            self.submitButton.alpha = 1.0;
            [self.submitButton setTitle:kLang(@"DeliveryCompany_Members_InviteSheet_SuccessButton") forState:UIControlStateNormal];
            [PPFunc pp_playSuccessEffect];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (self.successHandler) self.successHandler();
                [self dismissViewControllerAnimated:YES completion:nil];
            });
        });
    });
}

@end

@interface PPDeliveryCompanyMemberSheetViewController : UIViewController
@property (nonatomic, strong) PPDeliveryCompanyMember *member;
@property (nonatomic, copy) NSString *companyID;
@property (nonatomic, copy) dispatch_block_t policyChangedHandler;
@property (nonatomic, strong) UILabel *acceptanceModeLabel;
@property (nonatomic, strong) UILabel *acceptanceDetailLabel;
@property (nonatomic, strong) UILabel *acceptanceFeedbackLabel;
@property (nonatomic, strong) UIButton *acceptanceButton;
@property (nonatomic, copy) NSString *acceptanceCommandID;
@property (nonatomic, copy) NSString *acceptanceActorUID;
@property (nonatomic, assign) NSInteger acceptanceExpectedRevision;
@property (nonatomic, assign) BOOL acceptancePendingValue;
@property (nonatomic, assign) BOOL updatingAcceptance;

@property (nonatomic, strong) UIStackView *workloadRow;
@property (nonatomic, strong) NSArray<UIView *> *metricDividers;
@property (nonatomic, strong) UIStackView *communicationRow;
@property (nonatomic, strong) NSLayoutConstraint *chatWidth;
@property (nonatomic, strong) NSArray<UIStackView *> *contactRows;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, assign) BOOL stackedLayout;
@property (nonatomic, assign) BOOL hasMemberLayout;

@property (nonatomic, copy) dispatch_block_t contactHandler;
@property (nonatomic, copy) dispatch_block_t chatHandler;
- (instancetype)initWithMember:(PPDeliveryCompanyMember *)member;
@end

@implementation PPDeliveryCompanyMemberSheetViewController

- (instancetype)initWithMember:(PPDeliveryCompanyMember *)member {
    if (self = [super init]) {
        _member = member;
        _acceptanceActorUID = [PPProSessionCoordinator.shared activeUID].copy ?: @"";
        self.modalPresentationStyle = UIModalPresentationPageSheet;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PPTeamSheet();
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self buildUI];
}

- (void)buildUI {
    UILayoutGuide *safeArea = self.view.safeAreaLayoutGuide;
    BOOL driver = [self.member.role isEqualToString:PPDeliveryCompanyRoleDriver];
    UILabel *heading = [self label:PPFontBold(20) color:PrimaryTextClr lines:0];
    heading.text = driver ? kLang(@"DeliveryCompany_Members_Sheet_DriverEyebrow")
                          : kLang(@"DeliveryCompany_Members_Sheet_MemberEyebrow");
    heading.textAlignment = NSTextAlignmentCenter;
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    heading.font = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(20) maximumPointSize:28];
    [self.view addSubview:heading];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.closeButton.tintColor = PPTeamAccent();
    self.closeButton.titleLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(17)];
    self.closeButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.closeButton.accessibilityLabel = kLang(@"Close");
    [self.closeButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.closeButton addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.closeButton];

    UIScrollView *scrollView = [[UIScrollView alloc] init];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.showsVerticalScrollIndicator = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scrollView];

    UIStackView *body = [[UIStackView alloc] init];
    body.translatesAutoresizingMaskIntoConstraints = NO;
    body.axis = UILayoutConstraintAxisVertical;
    body.layoutMarginsRelativeArrangement = YES;
    body.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 18, 18, 18);
    body.spacing = 0;
    [scrollView addSubview:body];

    [NSLayoutConstraint activateConstraints:@[
        [self.closeButton.topAnchor constraintEqualToAnchor:safeArea.topAnchor constant:13],
        [self.closeButton.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor constant:-16],
        [self.closeButton.widthAnchor constraintGreaterThanOrEqualToConstant:44],
        [self.closeButton.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        [heading.centerXAnchor constraintEqualToAnchor:safeArea.centerXAnchor],
        [heading.centerYAnchor constraintEqualToAnchor:self.closeButton.centerYAnchor],
        [heading.trailingAnchor constraintLessThanOrEqualToAnchor:self.closeButton.leadingAnchor constant:-8],
        [heading.topAnchor constraintGreaterThanOrEqualToAnchor:self.closeButton.topAnchor constant:4],
        [scrollView.topAnchor constraintEqualToAnchor:self.closeButton.bottomAnchor constant:6],
        [scrollView.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor],
        [body.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
        [body.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor],
        [body.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
        [body.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor]
    ]];

    [body addArrangedSubview:PPTeamRule()];
    [body addArrangedSubview:[self workloadStrip]];
    [body addArrangedSubview:PPTeamRule()];
    [body setCustomSpacing:12 afterView:body.arrangedSubviews.lastObject];
    [body addArrangedSubview:[self memberIdentity]];
    [body setCustomSpacing:20 afterView:body.arrangedSubviews.lastObject];

    UIButton *callButton = [self actionButtonWithTitle:kLang(@"DeliveryCompany_Members_Sheet_Call")
                                                 icon:@"phone" action:@selector(callTapped)];
    callButton.enabled = self.member.phone.length > 0;
    callButton.alpha = callButton.enabled ? 1.0 : 0.48;
    UIButton *chatButton = [self actionButtonWithTitle:kLang(@"DeliveryCompany_Members_Sheet_Chat")
                                                 icon:@"message" action:@selector(chatTapped)];
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    BOOL canChat = self.member.uid.length > 0 && ![self.member.uid isEqualToString:currentUID];
    chatButton.enabled = canChat;
    chatButton.alpha = canChat ? 1.0 : 0.48;
    self.communicationRow = [[UIStackView alloc] initWithArrangedSubviews:@[callButton, chatButton]];
    self.communicationRow.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.communicationRow.spacing = 10;
    self.chatWidth = [chatButton.widthAnchor constraintEqualToAnchor:callButton.widthAnchor multiplier:1.6];
    [body addArrangedSubview:self.communicationRow];

    if (driver) {
        [self addSectionTitle:kLang(@"Delivery_Driver_Acceptance_Title") toStack:body];
        [body addArrangedSubview:[self policyPanel]];
        [self updateAcceptancePolicyUI];
    }
    [self addSectionTitle:kLang(@"DeliveryCompany_Members_Sheet_ContactSection") toStack:body];
    [body addArrangedSubview:[self contactPanel]];
    [body setCustomSpacing:12 afterView:body.arrangedSubviews.lastObject];
    UILabel *footnote = [self label:PPFontRegular(14) color:PPTeamSecondary() lines:0];
    footnote.text = kLang(@"DeliveryCompany_Members_Sheet_Footnote");
    [body addArrangedSubview:footnote];
    [self updateMemberLayout];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    [self updateMemberLayout];
}

- (void)updateMemberLayout {
    CGFloat width = CGRectGetWidth(self.view.safeAreaLayoutGuide.layoutFrame);
    UIContentSizeCategory size = self.traitCollection.preferredContentSizeCategory;
    BOOL stacked = (width > 0 && width < 355) ||
        UIContentSizeCategoryCompareToCategory(size, UIContentSizeCategoryExtraExtraLarge) != NSOrderedAscending;
    if (self.hasMemberLayout && self.stackedLayout == stacked) return;
    self.hasMemberLayout = YES;
    self.stackedLayout = stacked;
    [self.closeButton setTitle:stacked ? nil : kLang(@"Close") forState:UIControlStateNormal];
    [self.closeButton setImage:stacked ? [UIImage systemImageNamed:@"xmark"] : nil forState:UIControlStateNormal];
    UILayoutConstraintAxis axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.workloadRow.axis = axis;
    self.workloadRow.alignment = stacked ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.workloadRow.distribution = stacked ? UIStackViewDistributionFill : UIStackViewDistributionFillEqually;
    self.workloadRow.spacing = stacked ? 12 : 16;
    for (UIView *divider in self.metricDividers) divider.hidden = stacked;
    if (stacked) self.chatWidth.active = NO;
    self.communicationRow.axis = axis;
    if (!stacked) self.chatWidth.active = YES;
    BOOL rtl = Language.alignmentForCurrentLanguage == NSTextAlignmentRight;
    for (UIStackView *row in self.contactRows) {
        row.axis = axis;
        row.spacing = stacked ? 4 : 12;
        row.alignment = stacked ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
        UILabel *value = (UILabel *)row.arrangedSubviews.lastObject;
        value.textAlignment = stacked ? Language.alignmentForCurrentLanguage :
            (rtl ? NSTextAlignmentLeft : NSTextAlignmentRight);
    }
}

- (void)addSectionTitle:(NSString *)text toStack:(UIStackView *)body {
    [body setCustomSpacing:18 afterView:body.arrangedSubviews.lastObject];
    UILabel *heading = [self label:PPFontBold(19) color:PrimaryTextClr lines:0];
    heading.text = text;
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    [body addArrangedSubview:heading];
    [body setCustomSpacing:8 afterView:heading];
}

- (UIStackView *)workloadStrip {
    UIStackView *availability = [self metricWithTitle:kLang(@"DeliveryCompany_Members_Sheet_Availability")
                                                value:[self availabilityText] color:[self availabilityColor]];
    UILabel *availabilityValue = (UILabel *)availability.arrangedSubviews.firstObject;
    availabilityValue.text = [NSString stringWithFormat:@"\u2022\u00A0%@", [self availabilityText]];
    UIStackView *count = [self metricWithTitle:kLang(@"DeliveryCompany_Members_Sheet_ActiveDeliveries")
                                         value:[NSString stringWithFormat:@"%ld", (long)self.member.activeDeliveryCount]
                                         color:PrimaryTextClr];
    UIStackView *eligibility = [self metricWithTitle:kLang(@"DeliveryCompany_Members_Sheet_AssignmentState")
                                               value:(self.member.canReceiveAssignments ? kLang(@"DeliveryCompany_Members_Sheet_AssignmentsOn") : kLang(@"DeliveryCompany_Members_Sheet_AssignmentsOff"))
                                               color:PrimaryTextClr];
    self.workloadRow = [[UIStackView alloc] initWithArrangedSubviews:@[availability, count, eligibility]];
    self.workloadRow.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.workloadRow.layoutMarginsRelativeArrangement = YES;
    self.workloadRow.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(13, 0, 13, 0);
    self.metricDividers = @[[[UIView alloc] init], [[UIView alloc] init]];
    for (NSUInteger index = 0; index < self.metricDividers.count; index++) {
        UIView *line = self.metricDividers[index];
        line.translatesAutoresizingMaskIntoConstraints = NO;
        line.backgroundColor = UIColor.separatorColor;
        [self.workloadRow addSubview:line];
        [NSLayoutConstraint activateConstraints:@[
            [line.widthAnchor constraintEqualToConstant:1.0 / MAX(1, self.traitCollection.displayScale)],
            [line.topAnchor constraintEqualToAnchor:self.workloadRow.layoutMarginsGuide.topAnchor],
            [line.bottomAnchor constraintEqualToAnchor:self.workloadRow.layoutMarginsGuide.bottomAnchor],
            index == 0 ? [line.leadingAnchor constraintEqualToAnchor:count.leadingAnchor constant:-8]
                       : [line.trailingAnchor constraintEqualToAnchor:count.trailingAnchor constant:8]
        ]];
    }
    return self.workloadRow;
}

- (UIStackView *)metricWithTitle:(NSString *)title value:(NSString *)value color:(UIColor *)color {
    UILabel *number = [self label:PPFontBold(18) color:color lines:0];
    number.text = value;
    UILabel *caption = [self label:PPFontRegular(15) color:PPTeamSecondary() lines:0];
    caption.text = title;
    number.textAlignment = caption.textAlignment = NSTextAlignmentCenter;
    UIStackView *metric = [[UIStackView alloc] initWithArrangedSubviews:@[number, caption]];
    metric.axis = UILayoutConstraintAxisVertical;
    metric.spacing = 3;
    metric.isAccessibilityElement = YES;
    metric.accessibilityLabel = title;
    metric.accessibilityValue = value;
    return metric;
}

- (UIStackView *)memberIdentity {
    NSString *name = self.member.displayName.length ? self.member.displayName : self.member.uid;
    UIView *avatar = [[UIView alloc] init];
    avatar.backgroundColor = PPTeamAvatarColor(name, NO);
    avatar.layer.cornerRadius = 32;
    avatar.clipsToBounds = YES;
    avatar.accessibilityElementsHidden = YES;

    UIImageView *avatarImageView = [[UIImageView alloc] init];
    avatarImageView.translatesAutoresizingMaskIntoConstraints = NO;
    avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    avatarImageView.hidden = YES;
    [avatar addSubview:avatarImageView];
    UILabel *initials = [self label:PPFontBold(23) color:PPTeamAvatarColor(name, YES) lines:1];
    initials.text = PPTeamInitials(name);
    initials.textAlignment = NSTextAlignmentCenter;
    initials.adjustsFontSizeToFitWidth = YES;
    initials.minimumScaleFactor = 0.35;
    [avatar addSubview:initials];
    [NSLayoutConstraint activateConstraints:@[
        [avatar.widthAnchor constraintEqualToConstant:64],
        [avatar.heightAnchor constraintEqualToConstant:64],
        [avatarImageView.topAnchor constraintEqualToAnchor:avatar.topAnchor],
        [avatarImageView.leadingAnchor constraintEqualToAnchor:avatar.leadingAnchor],
        [avatarImageView.trailingAnchor constraintEqualToAnchor:avatar.trailingAnchor],
        [avatarImageView.bottomAnchor constraintEqualToAnchor:avatar.bottomAnchor],
        [initials.centerXAnchor constraintEqualToAnchor:avatar.centerXAnchor],
        [initials.centerYAnchor constraintEqualToAnchor:avatar.centerYAnchor],
        [initials.widthAnchor constraintEqualToAnchor:avatar.widthAnchor constant:-10],
        [initials.heightAnchor constraintEqualToAnchor:avatar.heightAnchor constant:-8]
    ]];
    [self pp_loadAvatarIntoImageView:avatarImageView fallbackView:initials];
    UILabel *title = [self label:PPFontBold(25) color:PrimaryTextClr lines:0];
    title.text = name;
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    UILabel *role = [self label:PPFontRegular(16) color:PPTeamSecondary() lines:0];
    role.text = PPDeliveryCompanyRoleDisplayName(self.member.role);
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[title, role]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 4;
    UIStackView *profile = [[UIStackView alloc] initWithArrangedSubviews:@[avatar, text]];
    profile.alignment = UIStackViewAlignmentCenter;
    profile.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    profile.spacing = 15;
    return profile;
}

- (void)pp_loadAvatarIntoImageView:(UIImageView *)imageView fallbackView:(UIView *)fallbackView {
    NSString *safeURL = [self.member.photoURL isKindOfClass:NSString.class]
        ? [self.member.photoURL stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        : @"";
    NSURL *url = safeURL.length > 0 ? [NSURL URLWithString:safeURL] : nil;
    if (!url) {
        return;
    }

    imageView.hidden = NO;
    imageView.alpha = 0.0;
    __weak typeof(imageView) weakImageView = imageView;
    __weak typeof(fallbackView) weakFallbackView = fallbackView;
    [imageView sd_setImageWithURL:url
                  placeholderImage:nil
                           options:SDWebImageRetryFailed | SDWebImageScaleDownLargeImages
                         completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable imageURL) {
        UIImageView *strongImageView = weakImageView;
        UIView *strongFallbackView = weakFallbackView;
        if (!strongImageView || !strongFallbackView) return;
        if (!image || error) {
            strongImageView.hidden = YES;
            strongFallbackView.hidden = NO;
            return;
        }
        strongFallbackView.hidden = YES;
        [UIView animateWithDuration:(cacheType == SDImageCacheTypeNone && !UIAccessibilityIsReduceMotionEnabled() ? 0.24 : 0.0)
                              delay:0.0
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            strongImageView.alpha = 1.0;
        } completion:nil];
    }];
}

- (UIStackView *)panelWithInsets:(NSDirectionalEdgeInsets)insets {
    UIStackView *panel = [[UIStackView alloc] init];
    panel.axis = UILayoutConstraintAxisVertical;
    panel.layoutMarginsRelativeArrangement = YES;
    panel.directionalLayoutMargins = insets;
    panel.backgroundColor = PPTeamPanel();
    panel.layer.cornerRadius = 17;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    return panel;
}

- (UIStackView *)policyPanel {
    UIStackView *panel = [self panelWithInsets:NSDirectionalEdgeInsetsMake(13, 15, 11, 15)];
    panel.spacing = 5;
    self.acceptanceModeLabel = [self label:PPFontBold(17) color:PrimaryTextClr lines:0];
    [panel addArrangedSubview:self.acceptanceModeLabel];
    self.acceptanceDetailLabel = [self label:PPFontRegular(15) color:PPTeamSecondary() lines:0];
    [panel addArrangedSubview:self.acceptanceDetailLabel];
    [panel setCustomSpacing:9 afterView:self.acceptanceDetailLabel];

    self.acceptanceButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.acceptanceButton.titleLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(17)];
    self.acceptanceButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.acceptanceButton.titleLabel.numberOfLines = 0;
    self.acceptanceButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.acceptanceButton.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self.acceptanceButton setTitleColor:PPTeamAccent() forState:UIControlStateNormal];
    [self.acceptanceButton addTarget:self action:@selector(confirmAcceptancePolicy) forControlEvents:UIControlEventTouchUpInside];
    [panel addArrangedSubview:self.acceptanceButton];
    UIView *divider = PPTeamRule();
    [self.acceptanceButton addSubview:divider];
    NSLayoutConstraint *minimumHeight = [self.acceptanceButton.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    minimumHeight.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        minimumHeight,
        [divider.topAnchor constraintEqualToAnchor:self.acceptanceButton.topAnchor],
        [divider.leadingAnchor constraintEqualToAnchor:self.acceptanceButton.leadingAnchor],
        [divider.trailingAnchor constraintEqualToAnchor:self.acceptanceButton.trailingAnchor]
    ]];
    self.acceptanceFeedbackLabel = [self label:PPFontRegular(14) color:PPTeamSecondary() lines:0];
    self.acceptanceFeedbackLabel.hidden = YES;
    [panel addArrangedSubview:self.acceptanceFeedbackLabel];
    return panel;
}

- (UIStackView *)contactPanel {
    UIStackView *panel = [self panelWithInsets:NSDirectionalEdgeInsetsMake(0, 14, 0, 14)];
    NSString *lastSeen = self.member.online
        ? kLang(@"DeliveryCompany_Members_Sheet_OnlineNow")
        : (self.member.lastSeenAt ? PPDeliveryCompanyFormattedDate(self.member.lastSeenAt) : kLang(@"DeliveryCompany_NotAvailable"));
    self.contactRows = @[
        [self infoRowWithTitle:kLang(@"DeliveryCompany_Members_Sheet_Phone") value:self.member.phone identifier:YES],
        [self infoRowWithTitle:kLang(@"DeliveryCompany_Members_Sheet_Email") value:self.member.email identifier:YES],
        [self infoRowWithTitle:kLang(@"DeliveryCompany_Members_Sheet_UID") value:self.member.uid identifier:YES],
        [self infoRowWithTitle:kLang(@"DeliveryCompany_Members_Sheet_LastSeen") value:lastSeen identifier:NO]
    ];
    for (UIStackView *row in self.contactRows) {
        if (panel.arrangedSubviews.count > 0) [panel addArrangedSubview:PPTeamRule()];
        [panel addArrangedSubview:row];
    }
    return panel;
}

- (UIStackView *)infoRowWithTitle:(NSString *)title value:(NSString *)value identifier:(BOOL)identifier {
    UILabel *titleLabel = [self label:PPFontMedium(15) color:PPTeamSecondary() lines:0];
    titleLabel.text = title;
    [titleLabel setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *valueLabel = [self label:PPFontMedium(16) color:PrimaryTextClr lines:0];
    [valueLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    NSString *display = value.length ? value : kLang(@"DeliveryCompany_NotAvailable");
    valueLabel.text = identifier && value.length ? [NSString stringWithFormat:@"\u2066%@\u2069", display] : display;
    if (identifier) valueLabel.lineBreakMode = NSLineBreakByCharWrapping;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, valueLabel]];
    row.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(9, 0, 9, 0);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = title;
    row.accessibilityValue = display;
    return row;
}

- (void)updateAcceptancePolicyUI {
    BOOL allowed = self.member.canSelfAcceptOrders;
    self.acceptanceModeLabel.text = kLang(allowed ? @"Delivery_Driver_Acceptance_Self" : @"Delivery_Driver_Acceptance_Assigned");
    self.acceptanceDetailLabel.text = kLang(allowed ? @"Delivery_Driver_Acceptance_Self_Detail" : @"Delivery_Driver_Acceptance_Assigned_Detail");
    NSString *key = self.updatingAcceptance ? @"Delivery_Driver_Acceptance_Saving" :
        (allowed ? @"Delivery_Driver_Acceptance_Revoke" : @"Delivery_Driver_Acceptance_Grant");
    [self.acceptanceButton setTitle:kLang(key) forState:UIControlStateNormal];
    self.acceptanceButton.hidden = !self.member.canManageSelfAcceptance;
    self.acceptanceButton.enabled = !self.updatingAcceptance &&
        [self.acceptanceActorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]] &&
        (allowed || [self.member.status isEqualToString:@"active"]);
    self.acceptanceButton.alpha = self.acceptanceButton.enabled ? 1 : 0.45;
}

- (void)confirmAcceptancePolicy {
    if (!self.member.canManageSelfAcceptance || self.updatingAcceptance ||
        ![self.acceptanceActorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
    BOOL allowed = !self.member.canSelfAcceptOrders;
    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self title:kLang(@"Delivery_Driver_Acceptance_Confirm_Title")
                             subtitle:kLang(allowed ? @"Delivery_Driver_Acceptance_Grant_Confirm" : @"Delivery_Driver_Acceptance_Revoke_Confirm")
                        confirmButton:kLang(@"Confirm") cancelButton:kLang(@"Cancel")
                                 icon:[UIImage systemImageNamed:@"lock.shield"]
                         confirmBlock:^(__unused NSString *text, BOOL didConfirm) {
        if (didConfirm) [weakSelf applyAcceptancePolicy:allowed];
    } cancelBlock:nil];
}

- (void)applyAcceptancePolicy:(BOOL)allowed {
    if (!self.member.canManageSelfAcceptance || self.updatingAcceptance || self.companyID.length == 0 ||
        ![self.acceptanceActorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
    if (!self.acceptanceCommandID || self.acceptancePendingValue != allowed) {
        self.acceptanceCommandID = NSUUID.UUID.UUIDString;
        self.acceptanceExpectedRevision = self.member.revision;
        self.acceptancePendingValue = allowed;
    }
    self.updatingAcceptance = YES;
    self.acceptanceFeedbackLabel.hidden = YES;
    [self updateAcceptancePolicyUI];
    __weak typeof(self) weakSelf = self;
    [PPDeliveryService.shared setDriverSelfAcceptance:allowed driverUID:self.member.uid companyID:self.companyID
                                    expectedRevision:self.acceptanceExpectedRevision commandID:self.acceptanceCommandID
                                          completion:^(PPDeliveryCompanyMemberRecord *confirmed, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.acceptanceActorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
        self.updatingAcceptance = NO;
        self.acceptanceFeedbackLabel.hidden = NO;
        if (confirmed && !error) {
            self.member.canSelfAcceptOrders = confirmed.canSelfAcceptOrders;
            self.member.canManageSelfAcceptance = confirmed.canManageSelfAcceptance;
            self.member.revision = confirmed.revision;
            self.acceptanceCommandID = nil;
            self.acceptanceFeedbackLabel.text = kLang(@"Delivery_Driver_Acceptance_Saved");
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.acceptanceFeedbackLabel.text);
        } else {
            self.acceptanceFeedbackLabel.text = kLang(@"Delivery_Driver_Acceptance_Sync_Error");
            // Refresh permission/revision after a definite conflict or access change.
            [PPDeliveryCompanyService.shared listMembersForCompanyID:self.companyID completion:^(NSArray<PPDeliveryCompanyMember *> *members, NSError *readError) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || readError ||
                    ![self.acceptanceActorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
                for (PPDeliveryCompanyMember *fresh in members) {
                    if (![fresh.uid isEqualToString:self.member.uid]) continue;
                    if (fresh.revision != self.member.revision) self.acceptanceCommandID = nil;
                    self.member = fresh;
                    [self updateAcceptancePolicyUI];
                    break;
                }
            }];
        }
        [self updateAcceptancePolicyUI];
        if (self.policyChangedHandler) self.policyChangedHandler();
    }];
}

- (UIButton *)actionButtonWithTitle:(NSString *)title icon:(NSString *)icon action:(SEL)action {
    UIButtonConfiguration *configuration = [UIButtonConfiguration plainButtonConfiguration];
    configuration.title = title;
    configuration.titleLineBreakMode = NSLineBreakByWordWrapping;
    configuration.baseForegroundColor = PPTeamAccent();
    configuration.image = [UIImage systemImageNamed:icon];
    configuration.imagePlacement = NSDirectionalRectEdgeLeading;
    configuration.imagePadding = 8;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(10, 8, 10, 8);
    configuration.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(17)];
        return styled;
    };
    UIButton *button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    button.backgroundColor = PPTeamPanel();
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:49].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:font];
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = lines;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

- (NSString *)availabilityText {
    if (![self.member.status isEqualToString:@"active"]) return kLang(@"DeliveryCompany_Members_Disabled");
    return self.member.available ? kLang(@"DeliveryCompany_Members_Available") : kLang(@"DeliveryCompany_Members_Unavailable");
}

- (UIColor *)availabilityColor {
    BOOL available = [self.member.status isEqualToString:@"active"] && self.member.available;
    return available ? PPTeamAdaptive(0x00744C, 0x65DBAC) : PPTeamAdaptive(0x56535B, 0xB6B5BF);
}

- (void)callTapped {
    [PPFunc pp_playTapEffect];
    if (self.contactHandler) self.contactHandler();
}

- (void)chatTapped {
    [PPFunc pp_playTapEffect];
    if (self.chatHandler) self.chatHandler();
}

@end

@interface PPDeliveryCompanyMembersViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) PPDeliveryCompanyProfile *profile;
@property (nonatomic, copy) NSArray<PPDeliveryCompanyMember *> *members;
@property (nonatomic, strong) UIButton *inviteButton;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UIScrollView *stateView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *stateTitle;
@property (nonatomic, strong) UILabel *stateSubtitle;
@property (nonatomic, strong) UIButton *retryButton;
@property (nonatomic, copy) UIContentSizeCategory headerCategory;
@property (nonatomic) CGFloat headerWidth;
@end

@implementation PPDeliveryCompanyMembersViewController

- (instancetype)initWithProfile:(PPDeliveryCompanyProfile *)profile {
    if (self = [super init]) {
        _profile = profile;
        _members = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PPTeamCanvas();
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self buildUI];
    [self loadMembers];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.inviteButton.hidden = !self.profile.canManageMembers;
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:self.inviteButton title:@"" showBack:YES];
}

- (void)buildUI {
    self.inviteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.inviteButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.inviteButton.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    UIButtonConfiguration *invite = [UIButtonConfiguration plainButtonConfiguration];
    invite.image = [UIImage systemImageNamed:@"person.badge.plus"];
    invite.imagePadding = 6.0;
    invite.contentInsets = NSDirectionalEdgeInsetsZero;
    invite.baseForegroundColor = PPTeamAccent();
    invite.attributedTitle = [[NSAttributedString alloc] initWithString:kLang(@"DeliveryCompany_Members_InviteHero")
                                                            attributes:@{NSFontAttributeName:PPFontBold(17)}];
    self.inviteButton.configuration = invite;
    self.inviteButton.showsLargeContentViewer = YES;
    self.inviteButton.largeContentTitle = kLang(@"DeliveryCompany_Members_InviteHero");
    [self.inviteButton addInteraction:[[UILargeContentViewerInteraction alloc] initWithDelegate:nil]];
    [self.inviteButton.heightAnchor constraintEqualToConstant:44.0].active = YES;
    [self.inviteButton addTarget:self action:@selector(inviteTapped) forControlEvents:UIControlEventTouchUpInside];

    UILabel *title = [self label:PPFontBold(31) color:PrimaryTextClr lines:0];
    title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleLargeTitle]
                  scaledFontForFont:PPFontBold(31) maximumPointSize:42.0];
    title.text = kLang(@"DeliveryCompany_Members_NavTitle");
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.view addSubview:title];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.estimatedRowHeight = 100.0;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.tableView registerClass:PPDeliveryCompanyMemberCell.class forCellReuseIdentifier:@"PPDeliveryCompanyMemberCell"];
    [self.view addSubview:self.tableView];

    self.refreshControl = [[UIRefreshControl alloc] init];
    self.refreshControl.tintColor = PPTeamAccent();
    [self.refreshControl addTarget:self action:@selector(loadMembers) forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = self.refreshControl;
    [self buildStateView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *fill = [self.tableView.widthAnchor constraintEqualToAnchor:safe.widthAnchor];
    fill.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10.0],
        [title.leadingAnchor constraintEqualToAnchor:self.tableView.leadingAnchor constant:PPTeamInset],
        [title.trailingAnchor constraintEqualToAnchor:self.tableView.trailingAnchor constant:-PPTeamInset],
        [self.tableView.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:14.0],
        [self.tableView.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [self.tableView.widthAnchor constraintLessThanOrEqualToConstant:760.0],
        fill,
        [self.tableView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];
}

- (void)buildStateView {
    self.stateView = [[UIScrollView alloc] init];
    self.stateView.translatesAutoresizingMaskIntoConstraints = NO;
    self.stateView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.stateView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color = PPTeamAccent();
    self.spinner.hidesWhenStopped = YES;
    self.stateTitle = [self label:PPFontBold(20) color:PrimaryTextClr lines:0];
    self.stateTitle.textAlignment = NSTextAlignmentCenter;
    self.stateTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.stateSubtitle = [self label:PPFontRegular(16) color:SeconderyTextClr lines:0];
    self.stateSubtitle.textAlignment = NSTextAlignmentCenter;
    self.retryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.retryButton.backgroundColor = PPTeamFill();
    self.retryButton.layer.cornerRadius = 15.0;
    self.retryButton.titleLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:PPFontBold(16)];
    self.retryButton.titleLabel.adjustsFontForContentSizeCategory = YES;
    [self.retryButton setTitle:kLang(@"Retry") forState:UIControlStateNormal];
    [self.retryButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [self.retryButton addTarget:self action:@selector(loadMembers) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *content = PPTeamStack(@[self.spinner, self.stateTitle, self.stateSubtitle, self.retryButton],
                                       UILayoutConstraintAxisVertical, 12.0);
    content.alignment = UIStackViewAlignmentCenter;
    UIView *container = [[UIView alloc] init];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stateView addSubview:container];
    [container addSubview:content];
    NSLayoutConstraint *retryHeight = [self.retryButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0];
    retryHeight.priority = 999;
    NSLayoutConstraint *fit = [container.heightAnchor constraintEqualToAnchor:self.stateView.frameLayoutGuide.heightAnchor];
    fit.priority = UILayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        [self.stateView.topAnchor constraintEqualToAnchor:self.tableView.topAnchor],
        [self.stateView.bottomAnchor constraintEqualToAnchor:self.tableView.bottomAnchor],
        [self.stateView.leadingAnchor constraintEqualToAnchor:self.tableView.leadingAnchor],
        [self.stateView.trailingAnchor constraintEqualToAnchor:self.tableView.trailingAnchor],
        [container.topAnchor constraintEqualToAnchor:self.stateView.contentLayoutGuide.topAnchor],
        [container.bottomAnchor constraintEqualToAnchor:self.stateView.contentLayoutGuide.bottomAnchor],
        [container.leadingAnchor constraintEqualToAnchor:self.stateView.contentLayoutGuide.leadingAnchor],
        [container.trailingAnchor constraintEqualToAnchor:self.stateView.contentLayoutGuide.trailingAnchor],
        [container.widthAnchor constraintEqualToAnchor:self.stateView.frameLayoutGuide.widthAnchor],
        [container.heightAnchor constraintGreaterThanOrEqualToAnchor:self.stateView.frameLayoutGuide.heightAnchor],
        fit,
        [content.centerYAnchor constraintEqualToAnchor:container.centerYAnchor],
        [content.topAnchor constraintGreaterThanOrEqualToAnchor:container.topAnchor constant:20.0],
        [content.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:26.0],
        [content.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-26.0],
        [self.retryButton.widthAnchor constraintGreaterThanOrEqualToConstant:120.0],
        retryHeight
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    UIContentSizeCategory category = self.traitCollection.preferredContentSizeCategory;
    if (width <= 0 || (fabs(width - self.headerWidth) < 0.5 && [self.headerCategory isEqualToString:category])) return;
    BOOL needsReflow = self.headerWidth > 0 &&
        (![self.headerCategory isEqualToString:category] ||
         PPTeamCompact(self.headerWidth, self.headerCategory) != PPTeamCompact(width, category));
    [self updateWorkloadHeader];
    if (needsReflow) [self.tableView reloadData];
}

- (UIStackView *)teamMetric:(NSInteger)value title:(NSString *)title stacked:(BOOL)stacked {
    UILabel *number = [self label:[UIFont monospacedDigitSystemFontOfSize:26 weight:UIFontWeightSemibold]
                            color:PrimaryTextClr lines:0];
    number.text = [NSString stringWithFormat:@"%ld", (long)value];
    UILabel *caption = [self label:PPFontRegular(16) color:PPTeamSecondary() lines:0];
    caption.text = title;
    UIStackView *metric = PPTeamStack(@[number, caption], stacked ? UILayoutConstraintAxisHorizontal :
                                      UILayoutConstraintAxisVertical, stacked ? 12.0 : 3.0);
    if (stacked) {
        metric.alignment = UIStackViewAlignmentCenter;
        [number setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [caption setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    }
    metric.isAccessibilityElement = YES;
    metric.accessibilityLabel = title;
    metric.accessibilityValue = number.text;
    return metric;
}

// Make the summary part of the scrollable table so larger text never pins it over the rows.
- (void)updateWorkloadHeader {
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (width <= 0) return;
    self.headerWidth = width;
    self.headerCategory = self.traitCollection.preferredContentSizeCategory;
    BOOL compact = PPTeamCompact(width, self.headerCategory);
    NSInteger activeDrivers = 0;
    NSInteger availableMembers = 0;
    for (PPDeliveryCompanyMember *member in self.members) {
        if (member.isActiveDriver) activeDrivers += 1;
        if ([member.status isEqualToString:@"active"] && member.available) availableMembers += 1;
    }

    UIStackView *total = [self teamMetric:self.members.count title:kLang(@"DeliveryCompany_Members_TotalMembers") stacked:compact];
    UIStackView *drivers = [self teamMetric:activeDrivers title:kLang(@"DeliveryCompany_Members_ActiveDrivers") stacked:compact];
    UIStackView *available = [self teamMetric:availableMembers title:kLang(@"DeliveryCompany_Members_AvailableNow") stacked:compact];
    UIStackView *metrics = PPTeamStack(@[total, drivers, available],
                                        compact ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal,
                                        compact ? 8.0 : 20.0);
    metrics.layoutMarginsRelativeArrangement = YES;
    metrics.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12.0, 0.0, 12.0, 0.0);
    if (!compact) {
        metrics.distribution = UIStackViewDistributionFillEqually;
        metrics.alignment = UIStackViewAlignmentTop;
        for (UIStackView *column in @[drivers, available]) {
            UIView *divider = [[UIView alloc] init];
            divider.translatesAutoresizingMaskIntoConstraints = NO;
            divider.backgroundColor = UIColor.separatorColor;
            [metrics addSubview:divider];
            [NSLayoutConstraint activateConstraints:@[
                [divider.widthAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale],
                [divider.leadingAnchor constraintEqualToAnchor:column.leadingAnchor constant:-10.0],
                [divider.topAnchor constraintEqualToAnchor:metrics.layoutMarginsGuide.topAnchor],
                [divider.bottomAnchor constraintEqualToAnchor:metrics.layoutMarginsGuide.bottomAnchor]
            ]];
        }
    }
    UIStackView *summary = PPTeamStack(@[PPTeamRule(), metrics, PPTeamRule()], UILayoutConstraintAxisVertical, 0.0);
    if (!compact) {
        UILabel *person = [self label:PPFontRegular(16) color:UIColor.secondaryLabelColor lines:0];
        person.text = kLang(@"DeliveryCompany_Members_ColumnMember");
        UILabel *active = [self label:PPFontRegular(16) color:UIColor.secondaryLabelColor lines:0];
        active.text = kLang(@"DeliveryCompany_Members_Sheet_ActiveDeliveries");
        active.textAlignment = NSTextAlignmentCenter;
        UIView *slot = [[UIView alloc] init];
        UIStackView *columns = PPTeamStack(@[person, active, slot], UILayoutConstraintAxisHorizontal, 0.0);
        columns.alignment = UIStackViewAlignmentCenter;
        columns.layoutMarginsRelativeArrangement = YES;
        columns.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18.0, 0.0, 6.0, 0.0);
        [active.widthAnchor constraintEqualToConstant:PPTeamWorkloadWidth()].active = YES;
        [slot.widthAnchor constraintEqualToConstant:PPTeamActionWidth()].active = YES;
        [slot.heightAnchor constraintEqualToConstant:1.0].active = YES;
        [summary addArrangedSubview:columns];
    }
    summary.layoutMarginsRelativeArrangement = YES;
    summary.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0.0, PPTeamInset, 0.0, PPTeamInset);
    CGSize target = CGSizeMake(width, UILayoutFittingCompressedSize.height);
    CGSize fitted = [summary systemLayoutSizeFittingSize:target
                         withHorizontalFittingPriority:UILayoutPriorityRequired
                               verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    summary.translatesAutoresizingMaskIntoConstraints = YES;
    summary.frame = CGRectMake(0, 0, width, ceil(fitted.height));
    self.tableView.tableHeaderView = summary;
}

- (void)loadMembers {
    self.tableView.hidden = YES;
    self.stateView.hidden = NO;
    self.stateTitle.hidden = self.stateSubtitle.hidden = self.retryButton.hidden = YES;
    [self.spinner startAnimating];

    __weak typeof(self) weakSelf = self;
    if (!self.profile || self.profile.companyID.length == 0) {
        [PPDeliveryCompanyService.shared refreshConfiguredProfileWithCompletion:^(PPDeliveryCompanyProfile * _Nullable profile, NSError * _Nullable error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (profile.companyID.length > 0 && profile.canViewMembers) {
                self.profile = profile;
                BOOL canManage = self.profile.canManageMembers;
                self.inviteButton.hidden = !canManage;
                [self loadMembers];
                return;
            }
            [self.refreshControl endRefreshing];
            [self.spinner stopAnimating];
            self.stateTitle.hidden = self.stateSubtitle.hidden = self.retryButton.hidden = NO;
            self.stateTitle.text = kLang(@"DeliveryCompany_Error_Title");
            self.stateSubtitle.text = error.localizedDescription ?: kLang(@"DeliveryCompany_Error_Generic");
        }];
        return;
    }

    if (!self.profile.canViewMembers) {
        [self.refreshControl endRefreshing];
        [self.spinner stopAnimating];
        self.stateTitle.hidden = self.stateSubtitle.hidden = NO;
        self.retryButton.hidden = YES;
        self.stateTitle.text = kLang(@"DeliveryCompany_Error_Title");
        self.stateSubtitle.text = kLang(@"DeliveryCompany_Error_Generic");
        return;
    }

    [PPDeliveryCompanyService.shared listMembersForCompanyID:self.profile.companyID completion:^(NSArray<PPDeliveryCompanyMember *> * _Nullable members, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.refreshControl endRefreshing];
        [self.spinner stopAnimating];
        if (error) {
            self.stateTitle.hidden = self.stateSubtitle.hidden = self.retryButton.hidden = NO;
            self.stateTitle.text = kLang(@"DeliveryCompany_Error_Title");
            self.stateSubtitle.text = error.localizedDescription;
            return;
        }
        self.members = members ?: @[];
        self.inviteButton.hidden = !self.profile.canManageMembers;
        [self updateWorkloadHeader];
        [self.tableView reloadData];
        if (!self.members.count) {
            self.stateTitle.hidden = self.stateSubtitle.hidden = NO;
            self.retryButton.hidden = YES;
            self.stateTitle.text = kLang(@"DeliveryCompany_Members_EmptyTitle");
            self.stateSubtitle.text = kLang(@"DeliveryCompany_Members_EmptySubtitle");
            return;
        }
        self.stateView.hidden = YES;
        self.tableView.hidden = NO;
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.members.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PPDeliveryCompanyMember *member = self.members[indexPath.row];
    PPDeliveryCompanyMemberCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PPDeliveryCompanyMemberCell" forIndexPath:indexPath];
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    BOOL canDisable = self.profile.canManageMembers &&
                      [member.status isEqualToString:@"active"] &&
                      ![member.uid isEqualToString:currentUID] &&
                      ![member.role isEqualToString:PPDeliveryCompanyRoleOwner];
    [cell configure:member showDisable:canDisable
             compact:PPTeamCompact(CGRectGetWidth(tableView.bounds), self.traitCollection.preferredContentSizeCategory)];
    __weak typeof(self) weakSelf = self;
    cell.disableHandler = ^{
        [weakSelf confirmDisableMember:member];
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [PPFunc pp_playTapEffect];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self presentMemberSheetForMember:self.members[indexPath.row]];
}

- (void)presentMemberSheetForMember:(PPDeliveryCompanyMember *)member {
    PPDeliveryCompanyMemberSheetViewController *controller = [[PPDeliveryCompanyMemberSheetViewController alloc] initWithMember:member];
    __weak typeof(self) weakSelf = self;
    controller.companyID = self.profile.companyID;
    controller.policyChangedHandler = ^{ [weakSelf loadMembers]; };
    controller.contactHandler = ^{
        [weakSelf callMember:member];
    };
    controller.chatHandler = ^{
        [weakSelf openChatWithMember:member fromController:controller];
    };
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = controller.sheetPresentationController;
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 38.0;
        sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
        if (@available(iOS 16.0, *)) {
            UISheetPresentationControllerDetentIdentifier const detentIdentifier = @"deliveryCompanyMemberDetail89";
            UISheetPresentationControllerDetent *detent =
                [UISheetPresentationControllerDetent customDetentWithIdentifier:detentIdentifier
                                                                       resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                return context.maximumDetentValue * 0.89;
            }];
            sheet.detents = @[detent];
            sheet.selectedDetentIdentifier = detentIdentifier;
        } else {
            sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        }
    }
    [self presentViewController:controller animated:YES completion:nil];
}

- (void)confirmDisableMember:(PPDeliveryCompanyMember *)member {
    NSString *name = member.displayName.length ? member.displayName : member.uid;
    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"DeliveryCompany_Members_DisableTitle")
                             subtitle:[NSString stringWithFormat:kLang(@"DeliveryCompany_Members_DisableMessage_Format"), name]
                          placeholder:nil
                        confirmButton:kLang(@"DeliveryCompany_Members_Disable")
                         cancelButton:kLang(@"Cancel")
                         confirmBlock:^{ [self disableMember:member]; }
                          cancelBlock:nil];
}

- (void)disableMember:(PPDeliveryCompanyMember *)member {
    __weak typeof(self) weakSelf = self;
    [PPDeliveryCompanyService.shared disableMemberUID:member.uid companyID:self.profile.companyID completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (error) {
            [PPAlertHelper showErrorIn:self title:kLang(@"DeliveryCompany_Error_Title") subtitle:error.localizedDescription];
            return;
        }
        [PPFunc pp_playSuccessEffect];
        [PPToast toast:kLang(@"DeliveryCompany_Members_DisabledSuccess") style:PPToastStyleSuccess haptic:NO duration:1.8];
        [self loadMembers];
    }];
}

- (void)inviteTapped {
    if (!self.profile.canManageMembers) return;
    [PPFunc pp_playTapEffect];
    PPDeliveryCompanyInviteMemberSheetViewController *controller = [[PPDeliveryCompanyInviteMemberSheetViewController alloc] init];
    controller.modalPresentationStyle = UIModalPresentationPageSheet;
    controller.modalInPresentation = YES;
    __weak typeof(self) weakSelf = self;
    controller.submitHandler = ^(NSString *identifier, NSString *role, PPDeliveryCompanyInviteSubmitCompletion completion) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            if (completion) completion([NSError errorWithDomain:@"PPDeliveryCompanyMembers" code:-1 userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Title")}]);
            return;
        }
        [PPDeliveryCompanyService.shared inviteMemberIdentifier:identifier role:role companyID:self.profile.companyID completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
            if (completion) completion(error);
        }];
    };
    controller.successHandler = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [PPToast toast:kLang(@"DeliveryCompany_Members_InviteSuccess") style:PPToastStyleSuccess haptic:NO duration:1.8];
        [self loadMembers];
    };
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = controller.sheetPresentationController;
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 42.0;
        sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
        sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
        if (@available(iOS 16.0, *)) {
            UISheetPresentationControllerDetentIdentifier const tallDetentIdentifier = @"deliveryCompanyInviteTall";
            UISheetPresentationControllerDetent *tallDetent =
                [UISheetPresentationControllerDetent customDetentWithIdentifier:tallDetentIdentifier
                                                                       resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                return context.maximumDetentValue * 0.98;
            }];
            sheet.detents = @[tallDetent];
            sheet.selectedDetentIdentifier = tallDetentIdentifier;
        } else {
            sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
        }
    }
    [self presentViewController:controller animated:YES completion:nil];
}

- (void)callMember:(PPDeliveryCompanyMember *)member {
    NSString *phone = member.phone ?: @"";
    if (phone.length == 0) {
        [PPToast toast:kLang(@"DeliveryCompany_Members_Sheet_CallUnavailable")];
        return;
    }
    NSString *cleaned = [[phone componentsSeparatedByCharactersInSet:[[NSCharacterSet characterSetWithCharactersInString:@"+0123456789"] invertedSet]] componentsJoinedByString:@""];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"tel:%@", cleaned]];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    } else {
        [PPToast toast:kLang(@"DeliveryCompany_Members_Sheet_CallUnavailable")];
    }
}

- (void)openChatWithMember:(PPDeliveryCompanyMember *)member fromController:(UIViewController *)presentedController {
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (member.uid.length == 0 || [member.uid isEqualToString:currentUID]) {
        [PPToast toast:kLang(@"DeliveryCompany_Members_Sheet_ChatUnavailable")];
        return;
    }

    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        [PPToast toast:kLang(@"DeliveryCompany_Members_Sheet_ChatUnavailable")];
        return;
    }
    NSString *canonicalThreadID = ([currentUID compare:member.uid] == NSOrderedAscending)
        ? [NSString stringWithFormat:@"%@_%@", currentUID, member.uid]
        : [NSString stringWithFormat:@"%@_%@", member.uid, currentUID];

    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"chatMessageCommand"];
    callable.timeoutInterval = 30.0;
    NSDictionary *payload = @{
        @"action": @"create_or_get",
        @"receiverID": member.uid,
        @"threadId": canonicalThreadID,
        @"sourceApp": @"pro_ios",
        @"sourcePlatform": @"ios"
    };

    __weak typeof(self) weakSelf = self;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (error) {
                [PPToast toast:kLang(@"DeliveryCompany_Members_Sheet_ChatUnavailable")];
                return;
            }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? (NSDictionary *)result.data : @{};
            NSString *resolvedThreadID = [data[@"threadID"] isKindOfClass:NSString.class] && ((NSString *)data[@"threadID"]).length > 0
                ? (NSString *)data[@"threadID"]
                : canonicalThreadID;
            [presentedController dismissViewControllerAnimated:YES completion:^{
                [self openMemberChatThreadWithID:resolvedThreadID member:member];
            }];
        });
    }];
}

- (void)openMemberChatThreadWithID:(NSString *)threadID member:(PPDeliveryCompanyMember *)member {
    ChatThreadModel *thread = [[ChatThreadModel alloc] init];
    thread.ID = threadID;
    thread.conversationType = @"provider_chat";
    thread.supportUserID = member.uid ?: @"";
    thread.customerId = [PPProSessionCoordinator.shared activeUID] ?: @"";
    thread.supportDisplayName = member.displayName.length ? member.displayName : member.uid;
    thread.memberIDs = @[thread.customerId ?: @"", member.uid ?: @""];

    UserModel *memberUser = [UserModel new];
    memberUser.ID = member.uid;
    memberUser.UserName = member.displayName.length ? member.displayName : member.uid;
    thread.otherUser = memberUser;

    PPUserMessagesViewController *messagesVC = [[PPUserMessagesViewController alloc] initWithChatThread:thread];
    [self.navigationController pushViewController:messagesVC animated:YES];
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:font];
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = lines;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

@end
