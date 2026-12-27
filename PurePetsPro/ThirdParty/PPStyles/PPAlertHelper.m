//
//  PPAlertHelper.m
//  PurePetsPro
//
//  AION decision panel: compact semantic header, scroll-safe content and action dock.
//

#import "PPAlertHelper.h"
#import "Language.h"
#import "Styling.h"
#import <math.h>

#ifndef PrimaryTextClr
#define PrimaryTextClr (AppPrimaryTextClr ?: UIColor.labelColor)
#endif

#ifndef SeconderyTextClr
#define SeconderyTextClr (AppSecondaryTextClr ?: UIColor.secondaryLabelColor)
#endif

#ifndef PPFontBold
#define PPFontBold(size) ([Styling fontBold:(size)] ?: [UIFont systemFontOfSize:(size) weight:UIFontWeightBold])
#endif

#ifndef PPFontMedium
#define PPFontMedium(size) ([Styling fontMedium:(size)] ?: [UIFont systemFontOfSize:(size) weight:UIFontWeightMedium])
#endif

#ifndef PPFontRegular
#define PPFontRegular(size) ([Styling fontRegular:(size)] ?: [UIFont systemFontOfSize:(size) weight:UIFontWeightRegular])
#endif

static UIFont *PPAlertScaledFont(UIFont *font, UIFontTextStyle style) {
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:font];
}

static CGFloat PPAlertLinearChannel(CGFloat value) {
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

// Choose the higher-contrast ink for semantic fills, including bright warning/error colors.
static UIColor *PPAlertInkForFill(UIColor *fill) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        UIColor *resolved = [fill resolvedColorWithTraitCollection:traits];
        if (![resolved getRed:&r green:&g blue:&b alpha:&a]) return UIColor.whiteColor;
        CGFloat luminance = 0.2126 * PPAlertLinearChannel(r) + 0.7152 * PPAlertLinearChannel(g) + 0.0722 * PPAlertLinearChannel(b);
        return (1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.05) ? UIColor.whiteColor : UIColor.blackColor;
    }];
}

static NSString *PPAlertTrimmedText(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        : @"";
}

// MARK: - Action Item Model

@interface PPAlertActionItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) PPAlertActionStyle style;
@property (nonatomic, copy, nullable) AlertCompletionBlock completion;
@property (nonatomic, copy, nullable) PPAlertSimpleActionBlock simpleCompletion;

+ (instancetype)itemWithTitle:(NSString *)title
                        style:(PPAlertActionStyle)style
                   completion:(AlertCompletionBlock _Nullable)completion
             simpleCompletion:(PPAlertSimpleActionBlock _Nullable)simpleCompletion;
@end

@implementation PPAlertActionItem

+ (instancetype)itemWithTitle:(NSString *)title
                        style:(PPAlertActionStyle)style
                   completion:(AlertCompletionBlock _Nullable)completion
             simpleCompletion:(PPAlertSimpleActionBlock _Nullable)simpleCompletion {
    PPAlertActionItem *item = [[self alloc] init];
    item.title = title ?: @"";
    item.style = style;
    item.completion = completion;
    item.simpleCompletion = simpleCompletion;
    return item;
}

@end

// MARK: - Semantic Appearance Profile

@interface PPAlertAppearance : NSObject
@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, copy) NSString *iconSystemName;
@property (nonatomic, strong) UIColor *badgeBackgroundColor;
@property (nonatomic, strong) UIColor *badgeForegroundColor;
@property (nonatomic, copy) NSString *eyebrowText;

+ (instancetype)appearanceForType:(PPAlertType)type;
@end

@implementation PPAlertAppearance

+ (instancetype)appearanceForType:(PPAlertType)type {
    PPAlertAppearance *appearance = [[self alloc] init];
    switch (type) {
        case PPAlertTypeSuccess:
            appearance.accentColor = [UIColor ppSuccess];
            appearance.iconSystemName = @"checkmark.seal.fill";
            appearance.eyebrowText = [Language get:@"alert_eyebrow_success" alter:@"اكتمل"];
            break;
        case PPAlertTypeError:
            appearance.accentColor = [UIColor ppError];
            appearance.iconSystemName = @"xmark.seal.fill";
            appearance.eyebrowText = [Language get:@"alert_eyebrow_error" alter:@"إجراء مطلوب"];
            break;
        case PPAlertTypeWarning:
            appearance.accentColor = [UIColor ppWarning];
            appearance.iconSystemName = @"exclamationmark.triangle.fill";
            appearance.eyebrowText = [Language get:@"alert_eyebrow_warning" alter:@"تتطلب المراجعة"];
            break;
        case PPAlertTypeInfo:
            appearance.accentColor = AppPrimaryClr;
            appearance.iconSystemName = @"info.circle.fill";
            appearance.eyebrowText = [Language get:@"alert_eyebrow_info" alter:@"معلومات"];
            break;
        case PPAlertTypeConfirmation:
            appearance.accentColor = AppPrimaryClr;
            appearance.iconSystemName = @"questionmark.circle.fill";
            appearance.eyebrowText = nil;
            break;
        case PPAlertTypeTextInput:
            appearance.accentColor = AppPrimaryClr;
            appearance.iconSystemName = @"square.and.pencil.circle.fill";
            appearance.eyebrowText = nil;
            break;
    }
    appearance.badgeBackgroundColor = [appearance.accentColor colorWithAlphaComponent:0.12];
    appearance.badgeForegroundColor = appearance.accentColor;
    return appearance;
}

@end

// MARK: - PPAlert View

@interface PPAlert () <UITextFieldDelegate, UIPointerInteractionDelegate>

@property (nonatomic, assign) PPAlertType type;
@property (nonatomic, copy) NSString *alertTitle;
@property (nonatomic, copy) NSString *alertSubtitle;
@property (nonatomic, strong) UIImage *iconImage;
@property (nonatomic, copy) NSArray<PPAlertActionItem *> *actionItems;
@property (nonatomic, copy, nullable) NSString *textPlaceholder;
@property (nonatomic, copy, nullable) NSString *initialText;
@property (nonatomic, assign) BOOL secureEntry;
@property (nonatomic, assign) UIKeyboardType keyboardType;
@property (nonatomic, assign) BOOL shouldDismissOnBackgroundTap;

@property (nonatomic, strong) UIVisualEffectView *backdropView;
@property (nonatomic, strong) UIView *dimmingView;
@property (nonatomic, strong) UIView *cardContainerView;
@property (nonatomic, strong) UIView *badgeView;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong, nullable) UIView *eyebrowCapsule;
@property (nonatomic, strong, nullable) UILabel *eyebrowLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *inputContainerView;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, strong) UIStackView *buttonStackView;
@property (nonatomic, strong) UIScrollView *contentScrollView;
@property (nonatomic, strong) UIView *actionDock;
@property (nonatomic, strong) UIStackView *headerStackView;

@property (nonatomic, strong) PPAlertAppearance *appearance;
@property (nonatomic, assign) BOOL didPreparePresentation;
@property (nonatomic, assign) BOOL didRunPresentation;
@property (nonatomic, assign) BOOL didConsumeAction;

@end

@implementation PPAlert

#pragma mark - Initializers

- (instancetype)initWithType:(PPAlertType)type
                       title:(NSString *)title
                    subtitle:(NSString *)subtitle
                        icon:(UIImage *)icon
                confirmTitle:(NSString * _Nullable)confirmTitle
                 cancelTitle:(NSString * _Nullable)cancelTitle
               confirmAction:(AlertCompletionBlock _Nullable)confirmAction
                cancelAction:(void(^ _Nullable)(void))cancelAction {
    NSMutableArray<PPAlertActionItem *> *actions = [NSMutableArray array];
    NSString *safeConfirmTitle = confirmTitle.length ? confirmTitle : (kLang(@"OK") ?: @"OK");
    if (cancelTitle.length > 0) {
        [actions addObject:[PPAlertActionItem itemWithTitle:cancelTitle
                                                      style:PPAlertActionStyleCancel
                                                 completion:nil
                                           simpleCompletion:cancelAction]];
    }
    [actions addObject:[PPAlertActionItem itemWithTitle:safeConfirmTitle
                                                  style:(type == PPAlertTypeError ? PPAlertActionStyleDestructive : PPAlertActionStylePrimary)
                                             completion:confirmAction
                                       simpleCompletion:nil]];

    return [self initWithType:type
                        title:title
                     subtitle:subtitle
                         icon:icon
                      actions:actions
                  placeholder:nil
                  initialText:nil
                  secureEntry:NO
                 keyboardType:UIKeyboardTypeDefault
 shouldDismissOnBackgroundTap:(cancelTitle.length > 0)];
}

- (instancetype)initWithType:(PPAlertType)type
                       title:(NSString *)title
                    subtitle:(NSString *)subtitle
                        icon:(UIImage * _Nullable)icon
                     actions:(NSArray<PPAlertActionItem *> *)actions
                 placeholder:(NSString * _Nullable)placeholder
                 initialText:(NSString * _Nullable)initialText
                 secureEntry:(BOOL)secureEntry
                keyboardType:(UIKeyboardType)keyboardType
 shouldDismissOnBackgroundTap:(BOOL)shouldDismissOnBackgroundTap {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;

    _type = type;
    _alertTitle = title ?: @"";
    _alertSubtitle = subtitle ?: @"";
    _appearance = [PPAlertAppearance appearanceForType:type];
    _iconImage = icon ?: [UIImage systemImageNamed:_appearance.iconSystemName];
    _actionItems = actions ?: @[];
    _textPlaceholder = placeholder;
    _initialText = initialText;
    _secureEntry = secureEntry;
    _keyboardType = keyboardType;
    _shouldDismissOnBackgroundTap = shouldDismissOnBackgroundTap;
    _autoFocusTextField = NO;

    self.backgroundColor = UIColor.clearColor;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    [self buildHierarchy];
    [self applyStyling];
    [self buildActions];
    if (self.type == PPAlertTypeTextInput) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pp_keyboardSettled:) name:UIKeyboardDidChangeFrameNotification object:nil];
    }
    [self preparePresentationState];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - First-Principles Hierarchy Construction

- (void)buildHierarchy {
    self.accessibilityViewIsModal = YES;
    self.accessibilityIdentifier = @"pp.alert";
    self.backdropView = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    self.backdropView.translatesAutoresizingMaskIntoConstraints = NO;
    self.backdropView.userInteractionEnabled = NO;
    self.backdropView.accessibilityElementsHidden = YES;
    [self addSubview:self.backdropView];

    self.dimmingView = [[UIView alloc] init];
    self.dimmingView.translatesAutoresizingMaskIntoConstraints = NO;
    self.dimmingView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.40];
    self.dimmingView.userInteractionEnabled = NO;
    [self addSubview:self.dimmingView];

    UIButton *dismissButton = [UIButton buttonWithType:UIButtonTypeCustom];
    dismissButton.translatesAutoresizingMaskIntoConstraints = NO;
    dismissButton.isAccessibilityElement = NO;
    [dismissButton addTarget:self action:@selector(backgroundTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:dismissButton];

    // The available viewport follows the actual keyboard, not a guessed keyboard height.
    UILayoutGuide *viewport = [[UILayoutGuide alloc] init];
    [self addLayoutGuide:viewport];
    self.keyboardLayoutGuide.followsUndockedKeyboard = NO;

    self.cardContainerView = [[UIView alloc] init];
    self.cardContainerView.translatesAutoresizingMaskIntoConstraints = NO;
    self.cardContainerView.backgroundColor = AppForgroundColr;
    self.cardContainerView.layer.cornerRadius = 26;
    self.cardContainerView.layer.cornerCurve = kCACornerCurveContinuous;
    self.cardContainerView.layer.shadowColor = UIColor.blackColor.CGColor;
    self.cardContainerView.layer.shadowOpacity = 0.18;
    self.cardContainerView.layer.shadowRadius = 22;
    self.cardContainerView.layer.shadowOffset = CGSizeMake(0, 10);
    self.cardContainerView.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self addSubview:self.cardContainerView];

    // Entire decision surface can scroll in landscape, accessibility sizes and keyboard-constrained layouts.
    self.contentScrollView = [[UIScrollView alloc] init];
    self.contentScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentScrollView.layer.cornerRadius = 26;
    self.contentScrollView.layer.cornerCurve = kCACornerCurveContinuous;
    self.contentScrollView.clipsToBounds = YES;
    self.contentScrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.contentScrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.cardContainerView addSubview:self.contentScrollView];

    UIStackView *content = [[UIStackView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 0;
    [self.contentScrollView addSubview:content];

    UIStackView *body = [[UIStackView alloc] init];
    body.axis = UILayoutConstraintAxisVertical;
    body.spacing = 14;
    body.layoutMarginsRelativeArrangement = YES;
    body.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(22, 22, 20, 22);
    [content addArrangedSubview:body];

    // A semantic marker shares a reading axis with the title; no oversized centered badge.
    self.badgeView = [[UIView alloc] init];
    self.badgeView.layer.cornerRadius = 14;
    self.badgeView.layer.cornerCurve = kCACornerCurveContinuous;
    self.badgeView.isAccessibilityElement = NO;
    self.iconView = [[UIImageView alloc] initWithImage:self.iconImage];
    self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    self.iconView.isAccessibilityElement = NO;
    [self.badgeView addSubview:self.iconView];
    [NSLayoutConstraint activateConstraints:@[
        [self.badgeView.widthAnchor constraintEqualToConstant:44],
        [self.badgeView.heightAnchor constraintEqualToConstant:44],
        [self.iconView.centerXAnchor constraintEqualToAnchor:self.badgeView.centerXAnchor],
        [self.iconView.centerYAnchor constraintEqualToAnchor:self.badgeView.centerYAnchor],
        [self.iconView.widthAnchor constraintEqualToConstant:24],
        [self.iconView.heightAnchor constraintEqualToConstant:24]
    ]];

    self.eyebrowLabel = [[UILabel alloc] init];
    self.eyebrowLabel.font = PPAlertScaledFont(PPFontMedium(13), UIFontTextStyleSubheadline);
    self.eyebrowLabel.adjustsFontForContentSizeCategory = YES;
    self.eyebrowLabel.textColor = SeconderyTextClr;
    self.eyebrowLabel.numberOfLines = 0;
    self.eyebrowLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.eyebrowLabel.text = self.appearance.eyebrowText;
    self.eyebrowLabel.hidden = self.appearance.eyebrowText.length == 0;

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.font = PPAlertScaledFont(PPFontBold(23), UIFontTextStyleTitle2);
    self.titleLabel.textColor = PrimaryTextClr;
    self.titleLabel.adjustsFontForContentSizeCategory = YES;
    self.titleLabel.numberOfLines = 0;
    self.titleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.titleLabel.text = self.alertTitle;
    self.titleLabel.hidden = self.alertTitle.length == 0;
    self.titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.titleLabel.accessibilityIdentifier = @"pp.alert.title";
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[self.eyebrowLabel, self.titleLabel]];
    heading.axis = UILayoutConstraintAxisVertical;
    heading.spacing = 2;
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[self.badgeView, heading]];
    self.headerStackView = header;
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentTop;
    header.spacing = 12;
    [self.badgeView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.badgeView setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [body addArrangedSubview:header];

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.font = PPAlertScaledFont(PPFontRegular(16), UIFontTextStyleBody);
    self.subtitleLabel.textColor = SeconderyTextClr;
    self.subtitleLabel.adjustsFontForContentSizeCategory = YES;
    self.subtitleLabel.numberOfLines = 0;
    self.subtitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.subtitleLabel.text = self.alertSubtitle;
    self.subtitleLabel.hidden = self.alertSubtitle.length == 0;
    self.subtitleLabel.accessibilityIdentifier = @"pp.alert.message";
    [body addArrangedSubview:self.subtitleLabel];

    self.inputContainerView = [[UIView alloc] init];
    self.inputContainerView.backgroundColor = [UIColor ppSecondarySurface];
    self.inputContainerView.layer.cornerRadius = 14;
    self.inputContainerView.layer.cornerCurve = kCACornerCurveContinuous;
    self.inputContainerView.hidden = self.type != PPAlertTypeTextInput;
    [body addArrangedSubview:self.inputContainerView];
    self.textField = [[UITextField alloc] init];
    self.textField.translatesAutoresizingMaskIntoConstraints = NO;
    self.textField.font = PPAlertScaledFont(PPFontMedium(16), UIFontTextStyleBody);
    self.textField.adjustsFontForContentSizeCategory = YES;
    self.textField.textColor = PrimaryTextClr;
    self.textField.tintColor = AppPrimaryClr;
    self.textField.placeholder = self.textPlaceholder ?: @"";
    self.textField.text = self.initialText ?: @"";
    self.textField.secureTextEntry = self.secureEntry;
    self.textField.keyboardType = self.keyboardType;
    self.textField.returnKeyType = UIReturnKeyDone;
    self.textField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.textField.borderStyle = UITextBorderStyleNone;
    self.textField.textAlignment = Language.alignmentForCurrentLanguage;
    self.textField.delegate = self;
    self.textField.accessibilityIdentifier = @"pp.alert.input";
    [self.inputContainerView addSubview:self.textField];
    // Hide the field container without forcing its hidden height to satisfy a required intrinsic height.
    NSLayoutConstraint *inputMin = [self.textField.heightAnchor constraintGreaterThanOrEqualToConstant:28];
    inputMin.priority = UILayoutPriorityDefaultHigh;
    NSLayoutConstraint *inputBottom = [self.textField.bottomAnchor constraintEqualToAnchor:self.inputContainerView.bottomAnchor constant:-12];
    inputBottom.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.textField.topAnchor constraintEqualToAnchor:self.inputContainerView.topAnchor constant:12],
        [self.textField.leadingAnchor constraintEqualToAnchor:self.inputContainerView.leadingAnchor constant:14],
        [self.textField.trailingAnchor constraintEqualToAnchor:self.inputContainerView.trailingAnchor constant:-14],
        inputBottom, inputMin
    ]];

    // Neutral action dock: no pink fog, no heavy individual button shadows.
    self.actionDock = [[UIView alloc] init];
    self.actionDock.backgroundColor = [UIColor ppSecondarySurface];
    self.actionDock.hidden = self.actionItems.count == 0;
    [content addArrangedSubview:self.actionDock];
    self.buttonStackView = [[UIStackView alloc] init];
    self.buttonStackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.buttonStackView.axis = UILayoutConstraintAxisVertical;
    self.buttonStackView.spacing = 8;
    self.buttonStackView.distribution = UIStackViewDistributionFill;
    self.buttonStackView.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self.actionDock addSubview:self.buttonStackView];

    NSLayoutConstraint *width = [self.cardContainerView.widthAnchor constraintEqualToConstant:UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? 440 : 380];
    width.priority = 999;
    NSLayoutConstraint *naturalHeight = [self.contentScrollView.frameLayoutGuide.heightAnchor constraintEqualToAnchor:self.contentScrollView.contentLayoutGuide.heightAnchor];
    // Prefer intrinsic text height over matching the visible viewport.
    naturalHeight.priority = UILayoutPriorityDefaultLow - 1;
    NSLayoutConstraint *dockBottom = [self.buttonStackView.bottomAnchor constraintEqualToAnchor:self.actionDock.bottomAnchor constant:-16];
    dockBottom.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.backdropView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.backdropView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.backdropView.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.backdropView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.dimmingView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.dimmingView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.dimmingView.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.dimmingView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [dismissButton.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [dismissButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [dismissButton.topAnchor constraintEqualToAnchor:self.topAnchor],
        [dismissButton.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [viewport.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor],
        [viewport.bottomAnchor constraintEqualToAnchor:self.keyboardLayoutGuide.topAnchor],
        [viewport.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor],
        [viewport.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor],
        [self.cardContainerView.centerXAnchor constraintEqualToAnchor:viewport.centerXAnchor],
        [self.cardContainerView.centerYAnchor constraintEqualToAnchor:viewport.centerYAnchor],
        [self.cardContainerView.leadingAnchor constraintGreaterThanOrEqualToAnchor:viewport.leadingAnchor constant:16],
        [self.cardContainerView.trailingAnchor constraintLessThanOrEqualToAnchor:viewport.trailingAnchor constant:-16],
        [self.cardContainerView.topAnchor constraintGreaterThanOrEqualToAnchor:viewport.topAnchor constant:12],
        [self.cardContainerView.bottomAnchor constraintLessThanOrEqualToAnchor:viewport.bottomAnchor constant:-12],
        width,
        [self.contentScrollView.leadingAnchor constraintEqualToAnchor:self.cardContainerView.leadingAnchor],
        [self.contentScrollView.trailingAnchor constraintEqualToAnchor:self.cardContainerView.trailingAnchor],
        [self.contentScrollView.topAnchor constraintEqualToAnchor:self.cardContainerView.topAnchor],
        [self.contentScrollView.bottomAnchor constraintEqualToAnchor:self.cardContainerView.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:self.contentScrollView.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:self.contentScrollView.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:self.contentScrollView.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:self.contentScrollView.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:self.contentScrollView.frameLayoutGuide.widthAnchor],
        naturalHeight,
        [self.buttonStackView.leadingAnchor constraintEqualToAnchor:self.actionDock.leadingAnchor constant:16],
        [self.buttonStackView.trailingAnchor constraintEqualToAnchor:self.actionDock.trailingAnchor constant:-16],
        [self.buttonStackView.topAnchor constraintEqualToAnchor:self.actionDock.topAnchor constant:14],
        dockBottom
    ]];
}

- (void)applyStyling {
    self.badgeView.backgroundColor = self.appearance.badgeBackgroundColor;
    self.iconView.tintColor = self.appearance.badgeForegroundColor;
    self.inputContainerView.layer.borderWidth = 1.0 / MAX(self.traitCollection.displayScale, 1);
    UIColor *border = self.textField.isFirstResponder ? AppPrimaryClr : [UIColor ppBorder];
    self.inputContainerView.layer.borderColor = [border resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.cardContainerView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.cardContainerView.bounds cornerRadius:26].CGPath;
    BOOL accessibilitySize = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UILayoutConstraintAxis headerAxis = accessibilitySize ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    if (self.headerStackView.axis != headerAxis) self.headerStackView.axis = headerAxis;
    CGFloat available = CGRectGetWidth(self.cardContainerView.bounds) - 32;
    BOOL horizontal = self.actionItems.count == 2 && !UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) && available > 0;
    for (UIButton *button in self.buttonStackView.arrangedSubviews) {
        NSString *title = button.currentTitle ?: button.configuration.title ?: @"";
        UIFont *font = button.titleLabel.font ?: PPAlertScaledFont(PPFontMedium(16), UIFontTextStyleBody);
        if ([title sizeWithAttributes:@{NSFontAttributeName:font}].width + 32 > (available - 8) / 2) horizontal = NO;
    }
    UILayoutConstraintAxis axis = horizontal ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    if (self.buttonStackView.axis != axis) {
        self.buttonStackView.axis = axis;
        self.buttonStackView.distribution = horizontal ? UIStackViewDistributionFillEqually : UIStackViewDistributionFill;
    }
    if (available > 0) {
        CGFloat textWidth = MAX(1, (horizontal ? (available - 8) / 2 : available) - 28);
        for (UIButton *button in self.buttonStackView.arrangedSubviews) {
            NSString *title = button.currentTitle ?: button.configuration.title ?: @"";
            UIFont *font = button.titleLabel.font ?: PPAlertScaledFont(PPFontMedium(16), UIFontTextStyleBody);
            CGFloat height = ceil([title boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                attributes:@{NSFontAttributeName:font} context:nil].size.height) + 26;
            for (NSLayoutConstraint *constraint in button.constraints) {
                if ([constraint.identifier isEqualToString:@"pp.alert.action.minimumHeight"]) {
                    CGFloat target = MAX(50, height);
                    if (fabs(constraint.constant - target) > 0.5) constraint.constant = target;
                }
            }
        }
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self applyStyling];
    [self setNeedsLayout];
}

#pragma mark - Action Buttons & iPad Pointer Interactions

- (void)buildActions {
    for (NSInteger idx = 0; idx < self.actionItems.count; idx += 1) {
        UIButton *button = [self actionButtonForItem:self.actionItems[idx]];
        button.tag = idx;
        button.accessibilityIdentifier = [NSString stringWithFormat:@"pp.alert.action.%ld", (long)idx];
        [button addTarget:self action:@selector(actionButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.buttonStackView addArrangedSubview:button];
        NSLayoutConstraint *minimumHeight = [button.heightAnchor constraintGreaterThanOrEqualToConstant:50];
        minimumHeight.identifier = @"pp.alert.action.minimumHeight";
        minimumHeight.active = YES;
        if (@available(iOS 13.4, *)) {
            [button addInteraction:[[UIPointerInteraction alloc] initWithDelegate:self]];
        }
    }
}

- (UIButton *)actionButtonForItem:(PPAlertActionItem *)item {
    BOOL emphasized = item.style == PPAlertActionStylePrimary || item.style == PPAlertActionStyleDestructive;
    UIColor *fill = item.style == PPAlertActionStyleDestructive ? [UIColor ppError] : AppPrimaryClr;
    UIButtonConfiguration *configuration = emphasized ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration plainButtonConfiguration];
    configuration.title = item.title;
    configuration.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    configuration.titleLineBreakMode = NSLineBreakByWordWrapping;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(13, 14, 13, 14);
    configuration.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    configuration.background.cornerRadius = 14;
    configuration.baseBackgroundColor = emphasized ? fill : AppForgroundColr;
    configuration.baseForegroundColor = emphasized ? PPAlertInkForFill(fill) : PrimaryTextClr;
    if (!emphasized) configuration.background.backgroundColor = AppForgroundColr;
    UIFont *baseFont = emphasized ? PPFontBold(16) : PPFontMedium(16);
    configuration.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attributes = incoming.mutableCopy;
        attributes[NSFontAttributeName] = PPAlertScaledFont(baseFont, UIFontTextStyleBody);
        return attributes;
    };
    UIButton *button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    return button;
}

#pragma mark - Hardware Keyboard Support (iPad & Simulators)

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (NSArray<UIKeyCommand *> *)keyCommands {
    return @[
        [UIKeyCommand keyCommandWithInput:@"\r"
                            modifierFlags:0
                                   action:@selector(pp_keyboardConfirmAction)],
        [UIKeyCommand keyCommandWithInput:UIKeyInputEscape
                            modifierFlags:0
                                   action:@selector(pp_keyboardCancelAction)]
    ];
}

- (void)pp_keyboardConfirmAction {
    // A secondary destructive action must never override the primary action on Return.
    NSInteger destructiveIndex = NSNotFound;
    for (NSInteger i = (NSInteger)self.actionItems.count - 1; i >= 0; i--) {
        PPAlertActionItem *item = self.actionItems[i];
        if (item.style == PPAlertActionStylePrimary) {
            [self handleActionIndex:i];
            return;
        }
        if (item.style == PPAlertActionStyleDestructive && destructiveIndex == NSNotFound) {
            destructiveIndex = i;
        }
    }
    if (destructiveIndex != NSNotFound) [self handleActionIndex:destructiveIndex];
}

- (void)pp_keyboardCancelAction {
    [self backgroundTapped];
}

- (BOOL)accessibilityPerformEscape {
    if (!self.shouldDismissOnBackgroundTap) return NO;
    [self backgroundTapped];
    return YES;
}

#pragma mark - UIPointerInteractionDelegate (iPad)

- (nullable UIPointerStyle *)pointerInteraction:(UIPointerInteraction *)interaction
                               styleForRegion:(UIPointerRegion *)region API_AVAILABLE(ios(13.4)) {
    if ([interaction.view isKindOfClass:[UIButton class]]) {
        UITargetedPreview *preview = [[UITargetedPreview alloc] initWithView:interaction.view];
        return [UIPointerStyle styleWithEffect:[UIPointerHighlightEffect effectWithPreview:preview] shape:nil];
    }
    return nil;
}

#pragma mark - Keyboard Management

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    self.inputContainerView.layer.borderColor = [AppPrimaryClr resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!textField.isFirstResponder || self.didConsumeAction) return;
        [self layoutIfNeeded];
        CGRect field = [textField convertRect:textField.bounds toView:self.contentScrollView];
        [self.contentScrollView scrollRectToVisible:CGRectInset(field, -4, -12) animated:!UIAccessibilityIsReduceMotionEnabled()];
    });
}

- (void)pp_keyboardSettled:(NSNotification *)notification {
    if (!self.window || !self.textField.isFirstResponder || self.didConsumeAction) return;
    [self layoutIfNeeded];
    CGRect field = [self.textField convertRect:self.textField.bounds toView:self.contentScrollView];
    [self.contentScrollView scrollRectToVisible:CGRectInset(field, -4, -12) animated:NO];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self applyStyling];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self pp_keyboardConfirmAction];
    return YES;
}

#pragma mark - Presentation & Dismissal Lifecycle

- (void)preparePresentationState {
    if (self.didPreparePresentation) return;
    self.didPreparePresentation = YES;

    self.backdropView.alpha = 0.0;
    self.dimmingView.alpha = 0.0;
    self.cardContainerView.alpha = 0.0;

    if (!UIAccessibilityIsReduceMotionEnabled()) {
        self.cardContainerView.transform = CGAffineTransformMakeTranslation(0, 10);
    }
}

- (void)showInViewController:(UIViewController *)vc {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showInViewController:vc]; });
        return;
    }
    if (self.didRunPresentation) return;
    UIWindow *window = vc.view.window;
    if (!window) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
                if (candidate.isKeyWindow) { window = candidate; break; }
            }
            if (window) break;
        }
    }
    if (!window) return;
    self.didRunPresentation = YES;

    [window addSubview:self];
    [NSLayoutConstraint activateConstraints:@[
        [self.leadingAnchor constraintEqualToAnchor:window.leadingAnchor],
        [self.trailingAnchor constraintEqualToAnchor:window.trailingAnchor],
        [self.topAnchor constraintEqualToAnchor:window.topAnchor],
        [self.bottomAnchor constraintEqualToAnchor:window.bottomAnchor]
    ]];

    [self layoutIfNeeded];
    [self becomeFirstResponder];

    // Trigger Authentic Apple Semantic Haptic Feedback
    if (@available(iOS 10.0, *)) {
        UINotificationFeedbackGenerator *feedback = [[UINotificationFeedbackGenerator alloc] init];
        switch (self.type) {
            case PPAlertTypeSuccess:
                [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
                break;
            case PPAlertTypeError:
                [feedback notificationOccurred:UINotificationFeedbackTypeError];
                break;
            case PPAlertTypeWarning:
            case PPAlertTypeConfirmation:
                [feedback notificationOccurred:UINotificationFeedbackTypeWarning];
                break;
            default:
                break;
        }
    }

    // Spring Animation Presentation
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.18 animations:^{
            self.backdropView.alpha = 1.0;
            self.dimmingView.alpha = 1.0;
            self.cardContainerView.alpha = 1.0;
        } completion:^(BOOL finished) {
            if (!self.didConsumeAction && self.window && self.type == PPAlertTypeTextInput && self.autoFocusTextField) {
                [self.textField becomeFirstResponder];
            } else if (!self.didConsumeAction && self.window) {
                UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.titleLabel.hidden ? self.subtitleLabel : self.titleLabel);
            }
        }];
    } else {
        [UIView animateWithDuration:0.28
                              delay:0.0
             usingSpringWithDamping:0.96
              initialSpringVelocity:0.0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self.backdropView.alpha = 1.0;
            self.dimmingView.alpha = 1.0;
            self.cardContainerView.alpha = 1.0;
            self.cardContainerView.transform = CGAffineTransformIdentity;
        } completion:^(BOOL finished) {
            if (!self.didConsumeAction && self.window && self.type == PPAlertTypeTextInput && self.autoFocusTextField) {
                [self.textField becomeFirstResponder];
            } else if (!self.didConsumeAction && self.window) {
                UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.titleLabel.hidden ? self.subtitleLabel : self.titleLabel);
            }
        }];
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.textField.isFirstResponder) {
        [self.textField resignFirstResponder];
    }
}

- (void)dismissWithCompletion:(void(^ _Nullable)(void))completion {
    self.userInteractionEnabled = NO;
    [self endEditing:YES];
    [self resignFirstResponder];

    if (UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.15 animations:^{
            self.backdropView.alpha = 0.0;
            self.dimmingView.alpha = 0.0;
            self.cardContainerView.alpha = 0.0;
        } completion:^(BOOL finished) {
            [self removeFromSuperview];
            UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
            if (completion) completion();
        }];
    } else {
        [UIView animateWithDuration:0.22
                              delay:0.0
                            options:UIViewAnimationOptionCurveEaseIn
                         animations:^{
            self.backdropView.alpha = 0.0;
            self.dimmingView.alpha = 0.0;
            self.cardContainerView.alpha = 0.0;
            self.cardContainerView.transform = CGAffineTransformMakeTranslation(0, 6);
        } completion:^(BOOL finished) {
            [self removeFromSuperview];
            UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
            if (completion) completion();
        }];
    }
}

- (void)backgroundTapped {
    if (!self.shouldDismissOnBackgroundTap) return;
    if (self.didConsumeAction) return;

    for (NSInteger idx = 0; idx < self.actionItems.count; idx += 1) {
        if (self.actionItems[idx].style == PPAlertActionStyleCancel) {
            [self handleActionIndex:idx];
            return;
        }
    }
    self.didConsumeAction = YES;
    [self dismissWithCompletion:nil];
}

- (void)actionButtonTapped:(UIButton *)sender {
    if (self.didConsumeAction) return;
    if (@available(iOS 10.0, *)) {
        UIImpactFeedbackGenerator *impact = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [impact impactOccurred];
    }
    [self handleActionIndex:sender.tag];
}

- (void)handleActionIndex:(NSInteger)idx {
    if (self.didConsumeAction || idx < 0 || idx >= self.actionItems.count) return;
    self.didConsumeAction = YES;
    PPAlertActionItem *item = self.actionItems[idx];
    NSString *inputText = PPAlertTrimmedText(self.textField.text);

    [self dismissWithCompletion:^{
        if (item.completion) {
            item.completion(inputText, (item.style != PPAlertActionStyleCancel));
        } else if (item.simpleCompletion) {
            item.simpleCompletion();
        }
    }];
}

@end

// MARK: - PPAlertHelper Facade Implementation

@implementation PPAlertHelper

+ (void)showSuccessIn:(UIViewController *)vc
                title:(NSString *)title
             subtitle:(NSString *)subtitle {
    [self showSuccessIn:vc title:title subtitle:subtitle OKAction:nil];
}

+ (void)showSuccessIn:(UIViewController *)vc
                title:(NSString *)title
             subtitle:(NSString *)subtitle
             OKAction:(AlertCompletionBlock _Nullable)okAction {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeSuccess
                                             title:title
                                          subtitle:subtitle
                                              icon:nil
                                      confirmTitle:kLang(@"OK") ?: @"OK"
                                       cancelTitle:nil
                                     confirmAction:okAction
                                      cancelAction:nil];
    [alert showInViewController:vc];
}

+ (void)showSuccessIn:(UIViewController *)vc
                title:(NSString *)title
             subtitle:(NSString *)subtitle
        confirmAction:(AlertCompletionBlock _Nullable)confirmAction
         cancelAction:(void (^)(void))cancelAction {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeSuccess
                                             title:title
                                          subtitle:subtitle
                                              icon:nil
                                      confirmTitle:kLang(@"OK") ?: @"OK"
                                       cancelTitle:kLang(@"Cancel") ?: @"Cancel"
                                     confirmAction:confirmAction
                                      cancelAction:cancelAction];
    [alert showInViewController:vc];
}

+ (void)showFailIn:(UIViewController *)vc
             title:(NSString *)title
          subtitle:(NSString * _Nullable)subtitle
        completion:(void (^ _Nullable)(void))completion {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeError
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:nil
                                      confirmTitle:kLang(@"OK") ?: @"OK"
                                       cancelTitle:nil
                                     confirmAction:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
        if (completion) completion();
    } cancelAction:completion];
    [alert showInViewController:vc];
}

+ (void)showErrorIn:(UIViewController *)vc
              title:(NSString *)title
           subtitle:(NSString * _Nullable)subtitle {
    [self showFailIn:vc title:title subtitle:subtitle completion:nil];
}

+ (void)showErrorIn:(UIViewController *)vc
              title:(NSString *)title
           subtitle:(NSString * _Nullable)subtitle
         completion:(void (^ _Nullable)(void))completion {
    [self showFailIn:vc title:title subtitle:subtitle completion:completion];
}

+ (void)showWarningIn:(UIViewController *)vc
                title:(NSString *)title
             subtitle:(NSString * _Nullable)subtitle {
    [self showWarningIn:vc title:title subtitle:subtitle completion:nil];
}

+ (void)showWarningIn:(UIViewController *)vc
                title:(NSString *)title
             subtitle:(NSString * _Nullable)subtitle
           completion:(void (^ _Nullable)(void))completion {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeWarning
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:nil
                                      confirmTitle:kLang(@"OK") ?: @"OK"
                                       cancelTitle:nil
                                     confirmAction:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
        if (completion) completion();
    } cancelAction:completion];
    [alert showInViewController:vc];
}

+ (void)showInfoIn:(UIViewController *)vc
             title:(NSString *)title
          subtitle:(NSString * _Nullable)subtitle {
    [self showInfoIn:vc title:title subtitle:subtitle completion:nil];
}

+ (void)showInfoIn:(UIViewController *)vc
             title:(NSString *)title
          subtitle:(NSString *)subtitle
     primaryButton:(NSString *)primaryTitle
   secondaryButton:(NSString *)secondaryTitle
      primaryBlock:(PPAlertSimpleActionBlock)primaryBlock
    secondaryBlock:(PPAlertSimpleActionBlock)secondaryBlock {
    NSArray<PPAlertActionItem *> *actions = @[
        [PPAlertActionItem itemWithTitle:primaryTitle style:PPAlertActionStylePrimary completion:nil simpleCompletion:primaryBlock],
        [PPAlertActionItem itemWithTitle:secondaryTitle style:PPAlertActionStyleSecondary completion:nil simpleCompletion:secondaryBlock]
    ];
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeInfo title:title subtitle:subtitle icon:nil
                                       actions:actions placeholder:nil initialText:nil secureEntry:NO
                                  keyboardType:UIKeyboardTypeDefault shouldDismissOnBackgroundTap:NO];
    [alert showInViewController:vc];
}

+ (void)showInfoIn:(UIViewController *)vc
             title:(NSString *)title
          subtitle:(NSString * _Nullable)subtitle
        completion:(void (^ _Nullable)(void))completion {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeInfo
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:nil
                                      confirmTitle:kLang(@"OK") ?: @"OK"
                                       cancelTitle:nil
                                     confirmAction:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
        if (completion) completion();
    } cancelAction:completion];
    [alert showInViewController:vc];
}

+ (void)showConfirmationIn:(UIViewController *)vc
                     title:(NSString *)title
                  subtitle:(NSString *)subtitle
             confirmButton:(NSString *)confirmTitle
              cancelButton:(NSString *)cancelTitle
                      icon:(UIImage * _Nullable)icon
               confirmBlock:(AlertCompletionBlock _Nullable)confirmBlock
                cancelBlock:(void(^ _Nullable)(void))cancelBlock {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeConfirmation
                                             title:title
                                          subtitle:subtitle
                                              icon:icon
                                      confirmTitle:confirmTitle
                                       cancelTitle:cancelTitle
                                     confirmAction:confirmBlock
                                      cancelAction:cancelBlock];
    [alert showInViewController:vc];
}

+ (void)showConfirmationIn:(UIViewController *)vc
                     title:(NSString *)title
                  subtitle:(NSString *)subtitle
               placeholder:(NSString * _Nullable)placeholder
             confirmButton:(NSString *)confirmTitle
              cancelButton:(NSString * _Nullable)cancelTitle
              confirmBlock:(void(^_Nullable)(void))confirmBlock
               cancelBlock:(void(^_Nullable)(void))cancelBlock {
    [self showConfirmationIn:vc
                       title:title
                    subtitle:subtitle
                 placeholder:placeholder
               confirmButton:confirmTitle
                cancelButton:cancelTitle
                        icon:nil
                confirmBlock:confirmBlock
                 cancelBlock:cancelBlock];
}

+ (void)showConfirmationIn:(UIViewController *)vc
                     title:(NSString *)title
                  subtitle:(NSString *)subtitle
               placeholder:(NSString * _Nullable)placeholder
             confirmButton:(NSString *)confirmTitle
              cancelButton:(NSString * _Nullable)cancelTitle
                      icon:(UIImage * _Nullable)icon
              confirmBlock:(void(^_Nullable)(void))confirmBlock
               cancelBlock:(void(^_Nullable)(void))cancelBlock {
    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeConfirmation
                                             title:title
                                          subtitle:subtitle
                                              icon:icon
                                      confirmTitle:confirmTitle
                                       cancelTitle:cancelTitle
                                     confirmAction:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
        if (confirmBlock) confirmBlock();
    } cancelAction:cancelBlock];
    [alert showInViewController:vc];
}

+ (void)showThreeActionConfirmationIn:(UIViewController *)vc
                                title:(NSString *)title
                             subtitle:(NSString * _Nullable)subtitle
                        primaryButton:(NSString *)primaryTitle
                         primaryStyle:(UIAlertActionStyle)primaryStyle
                      secondaryButton:(NSString *)secondaryTitle
                       secondaryStyle:(UIAlertActionStyle)secondaryStyle
                       tertiaryButton:(NSString *)tertiaryTitle
                        tertiaryStyle:(UIAlertActionStyle)tertiaryStyle
                         primaryBlock:(PPAlertSimpleActionBlock _Nullable)primaryBlock
                       secondaryBlock:(PPAlertSimpleActionBlock _Nullable)secondaryBlock
                        tertiaryBlock:(PPAlertSimpleActionBlock _Nullable)tertiaryBlock {
    NSMutableArray<PPAlertActionItem *> *actions = [NSMutableArray array];

    PPAlertActionStyle pStyle = (primaryStyle == UIAlertActionStyleDestructive) ? PPAlertActionStyleDestructive : PPAlertActionStylePrimary;
    PPAlertActionStyle sStyle = (secondaryStyle == UIAlertActionStyleDestructive) ? PPAlertActionStyleDestructive : PPAlertActionStyleSecondary;
    PPAlertActionStyle tStyle = (tertiaryStyle == UIAlertActionStyleCancel) ? PPAlertActionStyleCancel : PPAlertActionStyleSecondary;

    if (primaryTitle.length) {
        [actions addObject:[PPAlertActionItem itemWithTitle:primaryTitle style:pStyle completion:nil simpleCompletion:primaryBlock]];
    }
    if (secondaryTitle.length) {
        [actions addObject:[PPAlertActionItem itemWithTitle:secondaryTitle style:sStyle completion:nil simpleCompletion:secondaryBlock]];
    }
    if (tertiaryTitle.length) {
        [actions addObject:[PPAlertActionItem itemWithTitle:tertiaryTitle style:tStyle completion:nil simpleCompletion:tertiaryBlock]];
    }

    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeConfirmation
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:nil
                                           actions:actions
                                       placeholder:nil
                                       initialText:nil
                                       secureEntry:NO
                                      keyboardType:UIKeyboardTypeDefault
                      shouldDismissOnBackgroundTap:(tStyle == PPAlertActionStyleCancel)];
    [alert showInViewController:vc];
}

+ (void)showTextFieldAlertIn:(UIViewController *)vc
                   title:(NSString *)title
                subtitle:(NSString * _Nullable)subtitle
             placeholder:(NSString * _Nullable)placeholder
             initialText:(NSString * _Nullable)initialText
             confirmText:(NSString * _Nullable)confirmText
              cancelText:(NSString * _Nullable)cancelText
             completion:(AlertCompletionBlock)completion {
    [self showTextFieldAlertIn:vc
                         title:title
                      subtitle:subtitle
                   placeholder:placeholder
                   initialText:initialText
                   confirmText:confirmText
                    cancelText:cancelText
                   destructive:NO
                    completion:completion];
}

+ (void)showTextFieldAlertIn:(UIViewController * _Nullable)vc
                       title:(NSString *)title
                    subtitle:(NSString * _Nullable)subtitle
                 placeholder:(NSString * _Nullable)placeholder
                 initialText:(NSString * _Nullable)initialText
                 confirmText:(NSString * _Nullable)confirmText
                  cancelText:(NSString * _Nullable)cancelText
                 destructive:(BOOL)destructive
                  completion:(AlertCompletionBlock)completion {
    NSMutableArray<PPAlertActionItem *> *actions = [NSMutableArray array];

    if (cancelText.length > 0) {
        [actions addObject:[PPAlertActionItem itemWithTitle:cancelText
                                                      style:PPAlertActionStyleCancel
                                                 completion:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
            if (completion) completion(nil, NO);
        } simpleCompletion:nil]];
    }

    NSString *safeConfirmText = confirmText.length ? confirmText : (kLang(@"OK") ?: @"OK");
    PPAlertActionStyle confirmStyle = destructive ? PPAlertActionStyleDestructive : PPAlertActionStylePrimary;
    [actions addObject:[PPAlertActionItem itemWithTitle:safeConfirmText
                                                  style:confirmStyle
                                             completion:^(NSString * _Nullable text, __unused BOOL didConfirm) {
        if (completion) completion(text, YES);
    } simpleCompletion:nil]];

    UIImage *icon = destructive ? [UIImage systemImageNamed:@"exclamationmark.triangle.fill"] : [UIImage systemImageNamed:@"square.and.pencil.circle.fill"];

    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeTextInput
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:icon
                                           actions:actions
                                       placeholder:placeholder
                                       initialText:initialText
                                       secureEntry:NO
                                      keyboardType:UIKeyboardTypeDefault
                      shouldDismissOnBackgroundTap:(cancelText.length > 0)];
    [alert showInViewController:vc];
}

+ (void)showActionSheetIn:(UIViewController * _Nullable)vc
                    title:(NSString *)title
                 subtitle:(NSString * _Nullable)subtitle
                  actions:(NSArray<NSString *> *)actionTitles
             actionStyles:(NSArray<NSNumber *> * _Nullable)actionStyles
              cancelTitle:(NSString *)cancelTitle
               completion:(void(^ _Nullable)(NSInteger index))completion {
    NSMutableArray<PPAlertActionItem *> *actions = [NSMutableArray array];

    for (NSInteger idx = 0; idx < actionTitles.count; idx++) {
        NSString *actionTitle = actionTitles[idx];
        if (!actionTitle.length) continue;
        PPAlertActionStyle style = PPAlertActionStylePrimary;
        if (actionStyles && idx < actionStyles.count) {
            style = (PPAlertActionStyle)[actionStyles[idx] integerValue];
        }
        [actions addObject:[PPAlertActionItem itemWithTitle:actionTitle
                                                      style:style
                                                 completion:nil
                                           simpleCompletion:^{
            if (completion) completion(idx);
        }]];
    }

    if (cancelTitle.length > 0) {
        [actions addObject:[PPAlertActionItem itemWithTitle:cancelTitle
                                                      style:PPAlertActionStyleCancel
                                                 completion:nil
                                           simpleCompletion:^{
            if (completion) completion(-1);
        }]];
    }

    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeConfirmation
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:[UIImage systemImageNamed:@"slider.horizontal.3"]
                                           actions:actions
                                       placeholder:nil
                                       initialText:nil
                                       secureEntry:NO
                                      keyboardType:UIKeyboardTypeDefault
                      shouldDismissOnBackgroundTap:(cancelTitle.length > 0)];
    [alert showInViewController:vc];
}

+ (void)showTextPromptIn:(UIViewController *)vc
                   title:(NSString *)title
                subtitle:(NSString * _Nullable)subtitle
             placeholder:(NSString * _Nullable)placeholder
             initialText:(NSString * _Nullable)initialText
             confirmText:(NSString * _Nullable)confirmText
              cancelText:(NSString * _Nullable)cancelText
              completion:(void(^)(NSString * _Nullable text))completion {
    [self showTextPromptIn:vc
                     title:title
                  subtitle:subtitle
               placeholder:placeholder
               initialText:initialText
               confirmText:confirmText
                cancelText:cancelText
               secureEntry:NO
              keyboardType:UIKeyboardTypeDefault
                completion:completion];
}

+ (void)showTextPromptIn:(UIViewController *)vc
                   title:(NSString *)title
                subtitle:(NSString * _Nullable)subtitle
             placeholder:(NSString * _Nullable)placeholder
             initialText:(NSString * _Nullable)initialText
             confirmText:(NSString * _Nullable)confirmText
              cancelText:(NSString * _Nullable)cancelText
             secureEntry:(BOOL)secureEntry
            keyboardType:(UIKeyboardType)keyboardType
              completion:(void(^)(NSString * _Nullable text))completion {
    NSMutableArray<PPAlertActionItem *> *actions = [NSMutableArray array];

    if (cancelText.length > 0) {
        [actions addObject:[PPAlertActionItem itemWithTitle:cancelText
                                                      style:PPAlertActionStyleCancel
                                                 completion:^(__unused NSString * _Nullable text, __unused BOOL didConfirm) {
            if (completion) completion(nil);
        } simpleCompletion:nil]];
    }

    NSString *safeConfirmText = confirmText.length ? confirmText : (kLang(@"OK") ?: @"OK");
    [actions addObject:[PPAlertActionItem itemWithTitle:safeConfirmText
                                                  style:PPAlertActionStylePrimary
                                             completion:^(NSString * _Nullable text, __unused BOOL didConfirm) {
        if (completion) completion(text);
    } simpleCompletion:nil]];

    PPAlert *alert = [[PPAlert alloc] initWithType:PPAlertTypeTextInput
                                             title:title
                                          subtitle:subtitle ?: @""
                                              icon:nil
                                           actions:actions
                                       placeholder:placeholder
                                       initialText:initialText
                                       secureEntry:secureEntry
                                      keyboardType:keyboardType
                      shouldDismissOnBackgroundTap:(cancelText.length > 0)];
    [alert showInViewController:vc];
}

@end
