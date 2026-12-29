//
//  PPAddEditServiceViewController.m
//  PurePetsPro
//
//  Service details and pricing share one local draft until the provider saves.
//

#import "PPAddEditServiceViewController.h"
#import "PPServiceModel.h"
#import "PPServiceManager.h"
#import "PPFirebaseCompat.h"
#import "Language.h"
#import "Styling.h"
#import "PPDesignTokens.h"
#import "UIViewController+PPNavBar.h"
#import "UIImageView+WebCache.h"
#import "PPHUD.h"
#import "PPFunc.h"
#import "PPAlertHelper.h"
#import <math.h>

typedef NS_ENUM(NSInteger, PPServiceLocationChoice) {
    PPServiceLocationHome, PPServiceLocationCenter, PPServiceLocationBoth
};

static UIFont *PPOfferFont(CGFloat size, BOOL bold) {
    UIFont *base = bold ? [Styling fontBold:size] : [Styling fontMedium:size];
    return [UIFontMetrics.defaultMetrics scaledFontForFont:base];
}

static UIStackView *PPOfferStack(NSArray<UIView *> *views, CGFloat spacing, BOOL horizontal) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = horizontal ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    stack.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    return stack;
}

static UIStackView *PPOfferCard(NSArray<UIView *> *views) {
    UIStackView *card = PPOfferStack(views, 8, NO);
    card.layoutMarginsRelativeArrangement = YES;
    card.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(14, 16, 14, 16);
    card.backgroundColor = UIColor.ppSurface;
    PPApplyContinuousCorners(card, 22);
    return card;
}

static UILabel *PPOfferLabel(NSString *text, CGFloat size, BOOL bold) {
    UILabel *label = [UILabel new];
    label.font = PPOfferFont(size, bold);
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = bold ? UIColor.ppTextPrimary : UIColor.ppTextSecondary;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = 0;
    label.text = text;
    [label setContentCompressionResistancePriority:UILayoutPriorityRequired - 1 forAxis:UILayoutConstraintAxisVertical];
    return label;
}

static UIView *PPOfferDivider(void) {
    UIView *line = [UIView new];
    line.backgroundColor = UIColor.ppSeparator;
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    return line;
}

static NSString *PPOfferTrim(NSString *value) {
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

@interface PPAddEditServiceViewController () <UITextFieldDelegate, UITextViewDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) PPServiceModel *templateModel;
@property (nonatomic) BOOL isEditingMode;
@property (nonatomic) BOOL pricing;
@property (nonatomic) BOOL saving;
@property (nonatomic) BOOL managesBackGesture;
@property (nonatomic) BOOL wasSwipeEnabled;
@property (nonatomic, copy) NSString *owner;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, copy) NSArray *initialValues;
@property (nonatomic, strong) NSNumberFormatter *numbers;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIStackView *steps;
@property (nonatomic, strong) UIStackView *details;
@property (nonatomic, strong) UIStackView *terms;
@property (nonatomic, strong) UIStackView *floatingSaveDock;
@property (nonatomic, strong) UIStackView *availabilityRow;
@property (nonatomic, strong) UIStackView *summary;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UIButton *photoButton;
@property (nonatomic, strong) UILabel *previewTitle;
@property (nonatomic, strong) UILabel *previewDescription;
@property (nonatomic, strong) UILabel *previewPrice;
@property (nonatomic, strong) UILabel *previewMeta;
@property (nonatomic, strong) UILabel *summaryPrice;
@property (nonatomic, strong) UILabel *summaryCaption;
@property (nonatomic, strong) UILabel *locationHint;
@property (nonatomic, strong) UILabel *availabilityHint;
@property (nonatomic, strong) UILabel *descPlaceholderLabel;
@property (nonatomic, strong) UIImageView *photoImageView;
@property (nonatomic, strong) UIImage *selectedImage;
@property (nonatomic, strong) UITextField *titleField;
@property (nonatomic, strong) UITextField *priceField;
@property (nonatomic, strong) UITextView *descriptionView;
@property (nonatomic, strong) UISwitch *availabilitySwitch;
@property (nonatomic, strong) NSMutableArray<UIStackView *> *responsiveRows;
@property (nonatomic, strong) UIStackView *kinds;
@property (nonatomic, strong) UIStackView *pets;
@property (nonatomic, strong) UIStackView *durations;
@property (nonatomic, strong) UIStackView *places;
@property (nonatomic, strong) UIStackView *presets;
@property (nonatomic, strong) NSMutableArray<UIButton *> *inclusionButtons;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedInclusions;
@property (nonatomic, strong) NSArray<NSArray<NSString *> *> *inclusionNames;
@property (nonatomic) PPServiceOfferKind selectedKind;
@property (nonatomic) NSInteger selectedPetKindID;
@property (nonatomic) NSInteger minutes;
@property (nonatomic) PPServiceLocationChoice location;
@end

@implementation PPAddEditServiceViewController

- (instancetype)initWithService:(PPServiceModel * _Nullable)service {
    self = [super init];
    if (self) {
        _serviceToEdit = service;
        _isEditingMode = (service != nil);
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (instancetype)initWithTemplate:(PPServiceModel * _Nullable)templateModel {
    self = [super init];
    if (self) {
        _templateModel = templateModel;
        _isEditingMode = NO;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.ppBackground;
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.owner = PPProSessionCoordinator.shared.activeUID ?: @"";
    self.generation = PPProSessionCoordinator.shared.sessionGeneration;
    self.isEditingMode = self.serviceToEdit != nil;
    PPServiceModel *source = self.serviceToEdit ?: self.templateModel;
    self.selectedKind = source ? source.offerKind : PPServiceOfferKindGrooming;
    self.selectedPetKindID = source ? source.petMainKindID : 1;
    self.minutes = source.durationMinutes > 0 ? source.durationMinutes : 45;
    self.location = source.isHomeVisit ? PPServiceLocationHome : PPServiceLocationCenter;
    self.responsiveRows = [NSMutableArray array];
    self.inclusionButtons = [NSMutableArray array];
    self.selectedInclusions = [NSMutableSet setWithArray:source.inclusions ?: @[]];
    self.numbers = [NSNumberFormatter new];
    self.numbers.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar_QA" : @"en_QA"];
    self.numbers.numberStyle = NSNumberFormatterDecimalStyle;
    self.numbers.usesGroupingSeparator = NO;
    self.numbers.maximumFractionDigits = 2;

    UIButton *eye = [UIButton buttonWithType:UIButtonTypeSystem];
    [eye setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
    eye.tintColor = UIColor.ppAccentText;
    [eye.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [eye.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    eye.accessibilityLabel = kLang(@"pro_services_preview");
    [eye addTarget:self action:@selector(previewTapped) forControlEvents:UIControlEventTouchUpInside];
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:eye
                     title:self.isEditingMode ? kLang(@"pro_services_edit_title") : kLang(@"pro_services_new_title")
                  showBack:YES];

    [self buildDetails:source];
    [self buildPricing];
    [self buildDock:source];
    [self layoutEditor];
    [self showPricing:NO animated:NO];
    self.initialValues = [self snapshot];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardShown:)
        name:UIKeyboardDidShowNotification object:nil];
    [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitUserInterfaceStyle.class]
        withHandler:^(__kindof id<UITraitEnvironment> environment, UITraitCollection *previous) {
            PPAddEditServiceViewController *editor = (PPAddEditServiceViewController *)environment;
            [editor refresh];
            [editor.view setNeedsLayout];
        }];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.wasSwipeEnabled = self.navigationController.interactivePopGestureRecognizer.enabled;
    self.managesBackGesture = YES;
    [self updateBackGesture];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.managesBackGesture) {
        self.navigationController.interactivePopGestureRecognizer.enabled = self.wasSwipeEnabled;
        self.managesBackGesture = NO;
    }
}

- (void)updateBackGesture {
    if (!self.managesBackGesture || self.navigationController.topViewController != self) return;
    BOOL needsBackButton = self.pricing || self.saving || [self pp_hasUnsavedChanges];
    self.navigationController.interactivePopGestureRecognizer.enabled = self.wasSwipeEnabled && !needsBackButton;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIKeyboardDidShowNotification object:nil];
}

#pragma mark - Layout

- (void)layoutEditor {
    NSMutableArray *tabs = [NSMutableArray array];
    for (NSString *title in @[kLang(@"pro_services_step_details"), kLang(@"pro_services_step_price")]) {
        UIButton *tab = [self button:title icon:nil action:@selector(stepTapped:)];
        tab.tag = tabs.count;
        UIView *line = [UIView new];
        [line.heightAnchor constraintEqualToConstant:3].active = YES;
        PPApplyContinuousCorners(line, 1.5);
        [tabs addObject:PPOfferStack(@[tab, line], 0, NO)];
    }
    _steps = PPOfferStack(tabs, 8, YES);
    _steps.distribution = UIStackViewDistributionFillEqually;
    [self.view addSubview:_steps];

    _scrollView = [UIScrollView new];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:_scrollView];
    _contentStack = PPOfferStack(@[], 12, NO);
    [_scrollView addSubview:_contentStack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *content = _scrollView.contentLayoutGuide;
    NSLayoutConstraint *fullWidth = [_steps.widthAnchor constraintEqualToAnchor:safe.widthAnchor constant:-36];
    fullWidth.priority = UILayoutPriorityDefaultHigh;
    NSLayoutConstraint *bottom = [_scrollView.bottomAnchor constraintEqualToAnchor:_floatingSaveDock.topAnchor];
    bottom.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [_steps.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_steps.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_steps.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-36],
        [_steps.widthAnchor constraintLessThanOrEqualToConstant:680], fullWidth,
        [_scrollView.topAnchor constraintEqualToAnchor:_steps.bottomAnchor],
        [_scrollView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_scrollView.bottomAnchor constraintLessThanOrEqualToAnchor:_floatingSaveDock.topAnchor], bottom,
        [_scrollView.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [content.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor],
        [_contentStack.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [_contentStack.widthAnchor constraintEqualToAnchor:_steps.widthAnchor],
        [_contentStack.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
        [_contentStack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [_floatingSaveDock.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_floatingSaveDock.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_floatingSaveDock.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor]
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self adaptRows];
}

- (void)adaptRows {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    BOOL narrow = self.view.safeAreaLayoutGuide.layoutFrame.size.width < 370 ||
        [UIFontMetrics.defaultMetrics scaledValueForValue:16] > 19;
    BOOL shortScreen = self.view.safeAreaLayoutGuide.layoutFrame.size.height < 510;
    for (UIStackView *row in self.responsiveRows) {
        BOOL stack = large || (narrow && row.arrangedSubviews.count > 2);
        UILayoutConstraintAxis axis = stack ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        if (row.axis != axis) row.axis = axis;
    }
    BOOL moveSwitch = large || shortScreen;
    UIStackView *target = self.pricing ? (moveSwitch ? self.terms : self.floatingSaveDock) : nil;
    if (self.availabilityRow.superview != target) {
        [self.availabilityRow removeFromSuperview];
        if (moveSwitch) [target addArrangedSubview:self.availabilityRow];
        else [target insertArrangedSubview:self.availabilityRow atIndex:1];
    }
    self.summary.hidden = large || shortScreen;
}

- (void)stepTapped:(UIButton *)sender {
    if (sender.tag == 1 && !self.pricing && ![self validateTitle]) return;
    [self showPricing:sender.tag == 1 animated:YES];
}

- (void)showPricing:(BOOL)pricing animated:(BOOL)animated {
    [self.view endEditing:YES];
    self.pricing = pricing;
    UIStackView *page = pricing ? self.terms : self.details;
    if (self.contentStack.arrangedSubviews.firstObject != page) {
        [self.contentStack.arrangedSubviews.firstObject removeFromSuperview];
        [self.contentStack addArrangedSubview:page];
    }
    for (UIStackView *entry in self.steps.arrangedSubviews) {
        UIButton *tab = (UIButton *)entry.arrangedSubviews.firstObject;
        BOOL active = tab.tag == (pricing ? 1 : 0);
        tab.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
        tab.tintColor = active ? UIColor.ppAccentText : UIColor.ppTextSecondary;
        entry.arrangedSubviews.lastObject.backgroundColor = active ? UIColor.ppPrimary : UIColor.ppSeparator;
    }
    [self adaptRows];
    [self refresh];
    [self.view layoutIfNeeded];
    [self.scrollView setContentOffset:CGPointZero animated:NO];
    if (animated) {
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            self.contentStack.alpha = 0;
            [UIView animateWithDuration:0.18 animations:^{ self.contentStack.alpha = 1; }];
        }
        UIStackView *activeTab = (UIStackView *)self.steps.arrangedSubviews[pricing ? 1 : 0];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, activeTab.arrangedSubviews.firstObject);
    }
}

#pragma mark - Controls

- (UIButton *)button:(NSString *)title icon:(NSString *)symbol action:(SEL)action {
    UIButtonConfiguration *style = UIButtonConfiguration.plainButtonConfiguration;
    style.title = title;
    style.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    style.titleLineBreakMode = NSLineBreakByWordWrapping;
    style.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attributes) {
        NSMutableDictionary *result = [attributes mutableCopy];
        result[NSFontAttributeName] = PPOfferFont(15, YES);
        return result;
    };
    style.contentInsets = NSDirectionalEdgeInsetsMake(6, 4, 6, 4);
    style.imagePadding = 5;
    if (symbol) style.image = [UIImage systemImageNamed:symbol];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.configuration = style;
    button.tintColor = UIColor.ppTextPrimary;
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    PPApplyContinuousCorners(button, 12);
    return button;
}

- (UIStackView *)choices:(NSArray<NSString *> *)names values:(NSArray<NSNumber *> *)values icons:(NSArray<NSString *> *)symbols {
    UIStackView *row = PPOfferStack(@[], 6, YES);
    row.distribution = UIStackViewDistributionFillEqually;
    [names enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, BOOL *stop) {
        UIButton *choice = [self button:title icon:symbols[i] action:@selector(choiceTapped:)];
        choice.tag = values[i].integerValue;
        if (symbols) {
            UIButtonConfiguration *style = choice.configuration;
            style.imagePlacement = NSDirectionalRectEdgeTop;
            style.contentInsets = NSDirectionalEdgeInsetsMake(10, 3, 9, 3);
            choice.configuration = style;
        }
        [row addArrangedSubview:choice];
    }];
    [self.responsiveRows addObject:row];
    return row;
}

- (void)choiceTapped:(UIButton *)button {
    if (button.superview == self.kinds) self.selectedKind = (PPServiceOfferKind)button.tag;
    if (button.superview == self.pets) self.selectedPetKindID = button.tag;
    if (button.superview == self.durations) self.minutes = button.tag;
    if (button.superview == self.places) self.location = (PPServiceLocationChoice)button.tag;
    if (button.superview == self.presets) self.priceField.text = [self.numbers stringFromNumber:@(button.tag)];
    [self.view endEditing:YES];
    [PPFunc pp_playTapEffect];
    [self refresh];
}

- (NSString *)selectValue:(NSInteger)value inRow:(UIStackView *)row {
    NSString *text = nil;
    for (UIButton *button in row.arrangedSubviews) {
        BOOL selected = button.tag == value;
        button.backgroundColor = selected ? UIColor.ppSoftRose : UIColor.ppBackground;
        button.tintColor = selected ? UIColor.ppAccentText : UIColor.ppTextPrimary;
        button.layer.borderWidth = selected ? 1.5 : 0;
        button.layer.borderColor = UIColor.ppPrimary.CGColor;
        button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
        if (selected) text = button.configuration.title;
    }
    return text;
}

- (UITextField *)field:(NSString *)label placeholder:(NSString *)placeholder {
    UITextField *field = [UITextField new];
    field.font = PPOfferFont(17, NO);
    field.adjustsFontForContentSizeCategory = YES;
    field.textColor = UIColor.ppTextPrimary;
    field.tintColor = UIColor.ppPrimary;
    field.textAlignment = Language.alignmentForCurrentLanguage;
    field.placeholder = placeholder;
    field.accessibilityLabel = label;
    field.delegate = self;
    field.returnKeyType = UIReturnKeyNext;
    field.inputAccessoryView = [self doneBar];
    [field.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [field addTarget:self action:@selector(refresh) forControlEvents:UIControlEventEditingChanged];
    return field;
}

- (UIToolbar *)doneBar {
    UIToolbar *bar = [UIToolbar new];
    bar.items = @[[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],
                  [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finishTyping)]];
    [bar sizeToFit];
    return bar;
}

- (void)finishTyping { [self.view endEditing:YES]; }
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field == self.titleField) [self.descriptionView becomeFirstResponder];
    else [self finishTyping];
    return NO;
}
- (void)textViewDidChange:(UITextView *)textView { [self refresh]; }

- (void)keyboardShown:(NSNotification *)note {
    if (!self.isViewLoaded || !self.view.window) return;
    for (UIView *input in @[self.titleField, self.descriptionView, self.priceField]) {
        if (input.isFirstResponder) [self revealInput:input];
    }
}

- (void)textViewDidChangeSelection:(UITextView *)textView {
    if (textView.isFirstResponder) [self revealInput:textView];
}

- (void)revealInput:(UIView *)input {
    if (![input isDescendantOfView:self.scrollView]) return;
    CGRect bounds = input.bounds;
    if (input == self.descriptionView && self.descriptionView.selectedTextRange) {
        bounds = [self.descriptionView caretRectForPosition:self.descriptionView.selectedTextRange.end];
    }
    CGRect rect = [input convertRect:bounds toView:self.scrollView];
    [self.scrollView scrollRectToVisible:CGRectInset(rect, 0, -12) animated:!UIAccessibilityIsReduceMotionEnabled()];
}

- (void)textFieldDidBeginEditing:(UITextField *)field { [self revealInput:field]; }
- (void)textViewDidBeginEditing:(UITextView *)textView { [self revealInput:textView]; }

#pragma mark - Service details

- (void)buildDetails:(PPServiceModel *)source {
    _photoImageView = [UIImageView new];
    _photoImageView.contentMode = UIViewContentModeScaleAspectFill;
    [_photoImageView setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    [_photoImageView setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _photoImageView.clipsToBounds = YES;
    PPApplyContinuousCorners(_photoImageView, 18);
    _photoButton = [self button:kLang(@"pro_services_add_photo") icon:@"camera" action:@selector(changePhotoTapped)];
    UIButtonConfiguration *style = _photoButton.configuration;
    style.imagePlacement = NSDirectionalRectEdgeTop;
    _photoButton.configuration = style;
    _photoButton.tintColor = UIColor.ppAccentText;
    _photoButton.backgroundColor = UIColor.ppSurface;
    _photoButton.accessibilityLabel = kLang(@"pro_services_add_photo");
    PPApplyContinuousCorners(_photoButton, 18);
    UIView *photo = [UIView new];
    [photo addSubview:_photoImageView];
    [photo addSubview:_photoButton];
    _photoButton.translatesAutoresizingMaskIntoConstraints = _photoImageView.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *tileWidth = [photo.widthAnchor constraintEqualToConstant:86];
    tileWidth.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        tileWidth, [photo.heightAnchor constraintEqualToAnchor:photo.widthAnchor],
        [photo.heightAnchor constraintGreaterThanOrEqualToConstant:86],
        [_photoButton.leadingAnchor constraintEqualToAnchor:photo.leadingAnchor],
        [_photoButton.trailingAnchor constraintEqualToAnchor:photo.trailingAnchor],
        [_photoButton.topAnchor constraintEqualToAnchor:photo.topAnchor],
        [_photoButton.bottomAnchor constraintEqualToAnchor:photo.bottomAnchor],
        [_photoImageView.leadingAnchor constraintEqualToAnchor:photo.leadingAnchor],
        [_photoImageView.trailingAnchor constraintEqualToAnchor:photo.trailingAnchor],
        [_photoImageView.topAnchor constraintEqualToAnchor:photo.topAnchor],
        [_photoImageView.bottomAnchor constraintEqualToAnchor:photo.bottomAnchor]
    ]];

    _previewTitle = PPOfferLabel(nil, 18, YES);
    _previewDescription = PPOfferLabel(nil, 15, NO);
    _previewMeta = PPOfferLabel(nil, 14, YES);
    _previewPrice = PPOfferLabel(nil, 16, YES);
    _previewTitle.numberOfLines = _previewDescription.numberOfLines = 2;
    UIStackView *copy = PPOfferStack(@[_previewTitle, _previewDescription, _previewMeta], 4, NO);
    UIStackView *media = PPOfferStack(@[photo, copy], 12, YES);
    media.alignment = UIStackViewAlignmentCenter;
    UIImageView *eye = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"eye"]];
    eye.tintColor = UIColor.ppTextPrimary;
    UILabel *preview = PPOfferLabel(kLang(@"pro_services_preview"), 15, YES);
    UIStackView *caption = PPOfferStack(@[eye, preview, [UIView new], _previewPrice], 6, YES);
    caption.alignment = UIStackViewAlignmentCenter;
    [self.responsiveRows addObjectsFromArray:@[caption, media]];
    UIStackView *sample = PPOfferCard(@[caption, media]);
    sample.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        UIColor *tint = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.ppWarmPorcelain :
            [UIColor.ppQuickActionAdoption colorWithAlphaComponent:0.14];
        return [tint resolvedColorWithTraitCollection:traits];
    }];

    NSString *name = kLang(@"pro_services_name");
    _titleField = [self field:name placeholder:kLang(@"pro_services_name_hint")];
    _titleField.text = source.title;
    _descriptionView = [UITextView new];
    _descriptionView.delegate = self;
    _descriptionView.backgroundColor = UIColor.clearColor;
    _descriptionView.textContainerInset = UIEdgeInsetsMake(4, 0, 4, 0);
    _descriptionView.textContainer.lineFragmentPadding = 0;
    _descriptionView.font = PPOfferFont(17, NO);
    _descriptionView.adjustsFontForContentSizeCategory = YES;
    _descriptionView.textAlignment = Language.alignmentForCurrentLanguage;
    _descriptionView.textColor = UIColor.ppTextPrimary;
    _descriptionView.tintColor = UIColor.ppPrimary;
    _descriptionView.text = source.descriptionText;
    _descriptionView.inputAccessoryView = [self doneBar];
    _descriptionView.scrollEnabled = NO;
    _descriptionView.accessibilityLabel = kLang(@"pro_services_description");
    [_descriptionView.heightAnchor constraintGreaterThanOrEqualToConstant:54].active = YES;
    _descPlaceholderLabel = PPOfferLabel(kLang(@"pro_services_description_hint"), 17, NO);
    _descPlaceholderLabel.isAccessibilityElement = NO;
    _descPlaceholderLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_descriptionView addSubview:_descPlaceholderLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_descPlaceholderLabel.leadingAnchor constraintEqualToAnchor:_descriptionView.frameLayoutGuide.leadingAnchor],
        [_descPlaceholderLabel.trailingAnchor constraintEqualToAnchor:_descriptionView.frameLayoutGuide.trailingAnchor],
        [_descPlaceholderLabel.topAnchor constraintEqualToAnchor:_descriptionView.frameLayoutGuide.topAnchor constant:4],
        [_descPlaceholderLabel.bottomAnchor constraintLessThanOrEqualToAnchor:_descriptionView.frameLayoutGuide.bottomAnchor constant:-4]
    ]];
    UIStackView *text = PPOfferCard(@[PPOfferLabel(name, 16, YES), _titleField, PPOfferDivider(),
        PPOfferLabel(kLang(@"pro_services_description"), 16, YES), _descriptionView]);
    text.spacing = 4;

    _kinds = [self choices:@[kLang(@"pro_services_cut"), kLang(@"pro_services_train"),
                             kLang(@"pro_services_care"), kLang(@"pro_services_hotel")]
                    values:@[@(PPServiceOfferKindGrooming), @(PPServiceOfferKindTraining),
                             @(PPServiceOfferKindCare), @(PPServiceOfferKindBoarding)]
                     icons:@[@"scissors", @"scope", @"heart", @"house"]];
    _pets = [self choices:@[kLang(@"pro_services_dogs"), kLang(@"pro_services_cats"),
                            kLang(@"pro_services_birds"), kLang(@"pro_services_every_pet")]
                   values:@[@1, @2, @3, @0] icons:nil];
    UIStackView *options = PPOfferCard(@[PPOfferLabel(kLang(@"pro_services_service_type"), 16, YES), _kinds,
        PPOfferLabel(kLang(@"pro_services_pet_type"), 16, YES), _pets]);
    _details = PPOfferStack(@[sample, text, options], 12, NO);
    NSURL *url = source.imageURL.length ? [NSURL URLWithString:source.imageURL] : nil;
    if ([url.scheme.lowercaseString isEqualToString:@"https"]) {
        __weak typeof(self) weakSelf = self;
        [_photoImageView sd_setImageWithURL:url completed:^(UIImage *image, NSError *error, SDImageCacheType cache, NSURL *url) {
            if (image && !weakSelf.selectedImage) [weakSelf showPhoto:image];
        }];
    }
}

#pragma mark - Price and publishing

- (NSString *)currency {
    NSString *code = (self.serviceToEdit ?: self.templateModel).currency;
    return code.length ? code : @"QAR";
}

- (NSString *)durationText:(NSInteger)value {
    if (value == 1440) return kLang(@"pro_services_day_24");
    if (value == 480) return kLang(@"pro_services_day");
    return [NSString stringWithFormat:kLang(@"pro_services_minutes"), [self.numbers stringFromNumber:@(value)]];
}

- (void)buildPricing {
    PPServiceModel *source = self.serviceToEdit ?: self.templateModel;
    NSString *priceLabel = kLang(@"pro_services_offer_price");
    _priceField = [self field:priceLabel placeholder:[self.numbers stringFromNumber:@0]];
    _priceField.keyboardType = UIKeyboardTypeDecimalPad;
    _priceField.font = PPOfferFont(24, YES);
    _priceField.text = [self.numbers stringFromNumber:source ? @(source.price) : @150];
    _priceField.textAlignment = Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight;
    _priceField.clearButtonMode = UITextFieldViewModeWhileEditing;
    NSString *unit = [self.currency isEqualToString:@"QAR"] ? kLang(@"pro_services_riyal") : self.currency;
    UILabel *currency = PPOfferLabel(unit, 15, NO);
    [currency setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *amount = PPOfferStack(@[_priceField, currency], 8, YES);
    amount.alignment = UIStackViewAlignmentCenter;
    amount.backgroundColor = UIColor.ppBackground;
    amount.layoutMarginsRelativeArrangement = YES;
    amount.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(2, 12, 2, 12);
    PPApplyContinuousCorners(amount, 12);
    NSArray *prices = @[@80, @120, @150, @200, @250];
    NSMutableArray *labels = [NSMutableArray array];
    for (NSNumber *number in prices) [labels addObject:[self.numbers stringFromNumber:number]];
    _presets = [self choices:labels values:prices icons:nil];
    UIImageView *tag = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"tag"]];
    tag.tintColor = UIColor.ppAccentText;
    UIStackView *heading = PPOfferStack(@[PPOfferLabel(priceLabel, 16, YES), [UIView new], tag], 6, YES);
    heading.alignment = UIStackViewAlignmentCenter;
    UIStackView *price = PPOfferCard(@[heading, amount, _presets]);

    NSMutableArray *times = [@[@30, @45, @60, @480] mutableCopy];
    if (![times containsObject:@(self.minutes)]) [times addObject:@(self.minutes)];
    NSMutableArray *titles = [NSMutableArray array];
    for (NSNumber *number in times) [titles addObject:[self durationText:number.integerValue]];
    _durations = [self choices:titles values:times icons:nil];
    _places = [self choices:@[kLang(@"pro_services_home"), kLang(@"pro_services_center"), kLang(@"pro_services_both")]
                     values:@[@(PPServiceLocationHome), @(PPServiceLocationCenter), @(PPServiceLocationBoth)] icons:nil];
    _locationHint = PPOfferLabel(kLang(@"pro_services_both_hint"), 15, NO);
    UIStackView *schedule = PPOfferCard(@[PPOfferLabel(kLang(@"pro_services_duration"), 16, YES), _durations,
        PPOfferLabel(kLang(@"pro_services_place"), 16, YES), _places, _locationHint]);
    _terms = PPOfferStack(@[price, schedule, [self inclusionCard]], 12, NO);
}

- (UIStackView *)inclusionCard {
    // Existing offers store the display strings. Match either language, keeping
    // the original values untouched until the provider changes a selection.
    NSArray *keys = @[@"pro_services_shampoo", @"pro_services_nails", @"pro_services_ears",
                      @"pro_services_dry", @"pro_services_fragrance", @"pro_services_health"];
    NSString *otherPath = [NSBundle.mainBundle pathForResource:Language.isRTL ? @"en" : @"ar" ofType:@"lproj"];
    NSBundle *alternate = otherPath ? [NSBundle bundleWithPath:otherPath] : nil;
    NSMutableArray *names = [NSMutableArray array];
    NSMutableSet *unknown = self.selectedInclusions.mutableCopy;
    for (NSString *key in keys) {
        NSString *name = kLang(key);
        NSString *other = [alternate localizedStringForKey:key value:name table:nil] ?: name;
        [names addObject:@[name, other]];
        [unknown removeObject:name];
        [unknown removeObject:other];
    }
    for (id value in unknown) {
        if ([value isKindOfClass:NSString.class] && [value length]) [names addObject:@[value]];
    }
    self.inclusionNames = names;
    UIStackView *card = PPOfferCard(@[PPOfferLabel(kLang(@"pro_services_includes"), 16, YES)]);
    card.spacing = 0;
    for (NSUInteger i = 0; i < names.count; i += 2) {
        UIStackView *row = PPOfferStack(@[], 8, YES);
        row.distribution = UIStackViewDistributionFillEqually;
        for (NSUInteger j = i; j < MIN(i + 2, names.count); j++) {
            UIButton *button = [self button:self.inclusionNames[j].firstObject icon:@"circle" action:@selector(toggleInclusion:)];
            button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
            button.tag = j;
            [self.inclusionButtons addObject:button];
            [row addArrangedSubview:button];
        }
        [self.responsiveRows addObject:row];
        [card addArrangedSubview:row];
    }
    return card;
}

- (BOOL)includes:(NSArray<NSString *> *)names {
    for (NSString *name in names) if ([self.selectedInclusions containsObject:name]) return YES;
    return NO;
}

- (void)toggleInclusion:(UIButton *)button {
    NSArray *names = self.inclusionNames[button.tag];
    if ([self includes:names]) [self.selectedInclusions minusSet:[NSSet setWithArray:names]];
    else [self.selectedInclusions addObject:names.firstObject];
    [self updateInclusions];
    [self updateBackGesture];
}

- (void)updateInclusions {
    for (UIButton *button in self.inclusionButtons) {
        BOOL included = [self includes:self.inclusionNames[button.tag]];
        UIButtonConfiguration *style = button.configuration;
        style.image = [UIImage systemImageNamed:included ? @"checkmark.circle.fill" : @"circle"];
        button.configuration = style;
        button.tintColor = included ? UIColor.ppAccentText : UIColor.ppTextPrimary;
        button.accessibilityTraits = UIAccessibilityTraitButton | (included ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)buildDock:(PPServiceModel *)source {
    _availabilitySwitch = [UISwitch new];
    _availabilitySwitch.on = source ? source.isAvailable : YES;
    _availabilitySwitch.enabled = !(source.isBlocked || source.isDisabled);
    _availabilitySwitch.accessibilityLabel = kLang(@"pro_services_open_after");
    [_availabilitySwitch addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    _availabilityHint = PPOfferLabel(nil, 14, NO);
    UIStackView *message = PPOfferStack(@[PPOfferLabel(_availabilitySwitch.accessibilityLabel, 16, YES), _availabilityHint], 1, NO);
    _availabilityRow = PPOfferStack(@[message, _availabilitySwitch], 12, YES);
    _availabilityRow.alignment = UIStackViewAlignmentCenter;
    _availabilityRow.layoutMarginsRelativeArrangement = YES;
    _availabilityRow.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(2, 18, 2, 18);
    _summaryPrice = PPOfferLabel(nil, 18, YES);
    _summaryCaption = PPOfferLabel(nil, 14, NO);
    _summary = PPOfferStack(@[_summaryCaption, _summaryPrice], 2, NO);
    _saveButton = [self button:nil icon:nil action:@selector(saveServiceTapped)];
    _saveButton.backgroundColor = UIColor.ppPrimary;
    _saveButton.tintColor = UIColor.whiteColor;
    [_saveButton.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
    [_saveButton setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [_saveButton setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh - 1 forAxis:UILayoutConstraintAxisHorizontal];
    PPApplyContinuousCorners(_saveButton, 17);
    UIStackView *actions = PPOfferStack(@[_summary, _saveButton], 18, YES);
    actions.layoutMarginsRelativeArrangement = YES;
    actions.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 18, 8, 18);
    [_summary.widthAnchor constraintLessThanOrEqualToAnchor:actions.widthAnchor multiplier:0.36].active = YES;
    _floatingSaveDock = PPOfferStack(@[PPOfferDivider(), actions], 9, NO);
    _floatingSaveDock.backgroundColor = UIColor.ppSurface;
    [self.view addSubview:_floatingSaveDock];
    UIView *base = [UIView new];
    base.backgroundColor = UIColor.ppSurface;
    base.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:base];
    [NSLayoutConstraint activateConstraints:@[
        [base.topAnchor constraintEqualToAnchor:_floatingSaveDock.bottomAnchor],
        [base.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [base.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [base.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
}

#pragma mark - One draft drives both steps and the customer preview

- (double)priceValue {
    return [PPServiceModel validatedOfferPrice:self.priceField.text].doubleValue;
}

- (void)refresh {
    NSString *kind = [self selectValue:self.selectedKind inRow:self.kinds];
    NSString *pet = [self selectValue:self.selectedPetKindID inRow:self.pets];
    NSString *duration = [self selectValue:self.minutes inRow:self.durations];
    [self selectValue:self.location inRow:self.places];
    self.locationHint.hidden = self.location != PPServiceLocationBoth;
    [self updateInclusions];
    NSString *title = PPOfferTrim(self.titleField.text);
    NSString *description = PPOfferTrim(self.descriptionView.text);
    self.descPlaceholderLabel.hidden = self.descriptionView.text.length > 0;
    self.previewTitle.text = title.length ? title : kLang(@"pro_services_name");
    self.previewDescription.text = description.length ? description : kLang(@"pro_services_preview_hint");
    self.previewMeta.text = [@[pet ?: kind, duration ?: [self durationText:self.minutes]] componentsJoinedByString:@" · "];

    double price = [self priceValue];
    [self selectValue:price > 0 && price <= 250 && floor(price) == price ? (NSInteger)price : -1 inRow:self.presets];
    NSString *unit = [self.currency isEqualToString:@"QAR"] ? kLang(@"pro_services_qar") : self.currency;
    self.summaryPrice.text = self.previewPrice.text = price > 0 ?
        [NSString stringWithFormat:@"%@\u00a0%@", [self.numbers stringFromNumber:@(price)], unit] : @"—";
    self.summaryCaption.text = self.pricing ? [self durationText:self.minutes] : kLang(@"pro_services_offer_price");

    BOOL open = self.availabilitySwitch.isOn;
    NSString *hint = open ? kLang(@"pro_services_open_hint") : kLang(@"pro_services_paused_hint");
    self.availabilityHint.text = self.availabilitySwitch.enabled ? hint : kLang(@"pro_services_restricted");
    self.availabilitySwitch.accessibilityHint = self.availabilityHint.text;
    UIButtonConfiguration *style = self.saveButton.configuration;
    style.imagePlacement = NSDirectionalRectEdgeTrailing;
    style.image = self.pricing ? nil : [UIImage systemImageNamed:Language.isRTL ? @"chevron.left" : @"chevron.right"];
    if (!self.pricing) style.title = kLang(@"pro_services_continue");
    else if (!self.availabilitySwitch.enabled) style.title = kLang(@"pro_services_save");
    else if (!open) style.title = kLang(@"pro_services_save_paused");
    else style.title = self.isEditingMode ? kLang(@"pro_services_save") : kLang(@"pro_services_publish");
    self.saveButton.configuration = style;
    [self updateBackGesture];
}

- (NSArray *)snapshot {
    return @[PPOfferTrim(self.titleField.text), PPOfferTrim(self.descriptionView.text),
             PPOfferTrim(self.priceField.text), @(self.selectedKind), @(self.selectedPetKindID),
             @(self.minutes), @(self.location), self.selectedInclusions.copy, @(self.availabilitySwitch.isOn)];
}

- (void)previewTapped {
    if (self.saving) return;
    [self finishTyping];
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = UIColor.ppSurface;
    sheet.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    UILabel *header = PPOfferLabel(kLang(@"pro_services_preview"), 20, YES);
    header.accessibilityTraits = UIAccessibilityTraitHeader;
    UIButton *done = [self button:kLang(@"svc_done") icon:nil action:@selector(closePreview)];
    done.tintColor = UIColor.ppAccentText;
    [done.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    UIStackView *top = PPOfferStack(@[header, [UIView new], done], 10, YES);
    top.alignment = UIStackViewAlignmentCenter;
    [sheet.view addSubview:top];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.view addSubview:scroll];
    UIStackView *stack = PPOfferStack(@[], 12, NO);
    [scroll addSubview:stack];
    if (self.photoImageView.image) {
        UIImageView *photo = [[UIImageView alloc] initWithImage:self.photoImageView.image];
        photo.contentMode = UIViewContentModeScaleAspectFit;
        photo.backgroundColor = UIColor.ppBackground;
        photo.clipsToBounds = YES;
        PPApplyContinuousCorners(photo, 18);
        [photo.heightAnchor constraintEqualToConstant:190].active = YES;
        [stack addArrangedSubview:photo];
    }
    [stack addArrangedSubview:PPOfferLabel(self.previewTitle.text, 24, YES)];
    [stack addArrangedSubview:PPOfferLabel(self.previewPrice.text, 21, YES)];
    [stack addArrangedSubview:PPOfferLabel(self.previewMeta.text, 17, NO)];
    [stack addArrangedSubview:PPOfferLabel(self.previewDescription.text, 18, NO)];
    [stack addArrangedSubview:PPOfferLabel(self.location == PPServiceLocationCenter ?
        kLang(@"pro_services_center") : kLang(@"pro_services_visits_available"), 16, YES)];
    for (NSArray *names in self.inclusionNames) {
        if ([self includes:names]) [stack addArrangedSubview:PPOfferLabel([@"✓  " stringByAppendingString:names.firstObject], 16, NO)];
    }
    UILayoutGuide *safe = sheet.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [top.topAnchor constraintEqualToAnchor:safe.topAnchor constant:18],
        [top.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [top.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:12],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:top.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:top.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20]
    ]];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,
                                                   UISheetPresentationControllerDetent.largeDetent];
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)closePreview { [self.presentedViewController dismissViewControllerAnimated:YES completion:nil]; }

#pragma mark - Photos

- (void)showPhoto:(UIImage *)image {
    self.photoImageView.image = image;
    self.photoButton.backgroundColor = UIColor.clearColor;
    UIButtonConfiguration *style = self.photoButton.configuration;
    style.image = [UIImage systemImageNamed:@"camera.circle.fill"];
    style.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:28];
    style.title = nil;
    self.photoButton.configuration = style;
    self.photoButton.tintColor = UIColor.whiteColor;
    self.photoButton.contentVerticalAlignment = UIControlContentVerticalAlignmentBottom;
    self.photoButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    self.photoButton.accessibilityLabel = kLang(@"pro_services_replace_photo");
}

- (void)changePhotoTapped {
    [self finishTyping];
    [PPFunc pp_playTapEffect];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:kLang(@"pro_services_photo")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"pro_services_camera")
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            [self openImagePickerWithSource:UIImagePickerControllerSourceTypeCamera];
        }]];
    }

    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"pro_services_library")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
            [self openImagePickerWithSource:UIImagePickerControllerSourceTypePhotoLibrary];
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.photoImageView;
    sheet.popoverPresentationController.sourceRect = self.photoImageView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openImagePickerWithSource:(UIImagePickerControllerSourceType)source {
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = source;
    picker.delegate = self;
    picker.allowsEditing = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    UIImage *img = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    if (img) {
        self.selectedImage = img;
        [self.photoImageView sd_cancelCurrentImageLoad];
        [self showPhoto:img];
        [self updateBackGesture];
    }
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Validation and submission

- (BOOL)validateTitle {
    if (PPOfferTrim(self.titleField.text).length) return YES;
    if (self.pricing) [self showPricing:NO animated:NO];
    [self showValidation:kLang(@"pro_services_enter_name") field:self.titleField];
    return NO;
}

- (void)showValidation:(NSString *)message field:(UITextField *)field {
    [self.view endEditing:YES];
    [self.view layoutIfNeeded];
    [self revealInput:field];
    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:message];
}

- (BOOL)sessionIsCurrent {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    return self.generation == session.sessionGeneration && self.owner.length &&
        [session.activeUID isEqualToString:self.owner] && !session.isTransitionInProgress && !session.isSuspendedOrLocked;
}

- (void)saveServiceTapped {
    if (self.saving || ![self validateTitle]) return;
    if (!self.pricing) {
        [self showPricing:YES animated:YES];
        return;
    }
    [self finishTyping];
    double price = [self priceValue];
    if (price <= 0) {
        [self showValidation:kLang(@"pro_services_enter_price") field:self.priceField];
        return;
    }
    if (![self sessionIsCurrent] || (self.isEditingMode && ![self.serviceToEdit.serviceOwnerID isEqualToString:self.owner])) {
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"svc_signin")];
        return;
    }

    PPServiceModel *source = self.serviceToEdit ?: self.templateModel;
    PPServiceModel *model = [source copy] ?: [PPServiceModel new];
    model.title = PPOfferTrim(self.titleField.text);
    model.descriptionText = PPOfferTrim(self.descriptionView.text);
    model.price = price;
    model.currency = self.currency;
    model.petMainKindID = self.selectedPetKindID;
    model.isAvailable = self.availabilitySwitch.isOn;
    model.durationMinutes = self.minutes;
    model.isHomeVisit = self.location != PPServiceLocationCenter;
    if (![self.selectedInclusions isEqualToSet:[NSSet setWithArray:source.inclusions ?: @[]]]) {
        model.inclusions = [self.selectedInclusions allObjects];
    }
    if (!source || self.selectedKind != source.offerKind) {
        // Care and boarding use the same family as their starter templates.
        model.type = self.selectedKind == PPServiceOfferKindTraining ? PPServiceTypeTraining : PPServiceTypeGrooming;
        if (!source) model.categoryID = @"";
        switch (self.selectedKind) {
            case PPServiceOfferKindGrooming: model.category = kLang(@"pro_services_grooming"); break;
            case PPServiceOfferKindTraining: model.category = kLang(@"pro_services_training"); break;
            case PPServiceOfferKindCare: model.category = kLang(@"pro_services_care"); break;
            case PPServiceOfferKindBoarding: model.category = kLang(@"pro_services_hotel"); break;
        }
    }
    self.saving = YES;
    self.saveButton.enabled = NO;
    self.contentStack.userInteractionEnabled = self.steps.userInteractionEnabled = NO;
    self.availabilityRow.userInteractionEnabled = NO;
    [PPHUD showIndeterminateIn:self.view title:kLang(@"pro_services_saving_offer") subtitle:nil];
    __weak typeof(self) weakSelf = self;
    PPServiceVoidBlock completion = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) editor = weakSelf;
            [PPHUD dismiss];
            if (!editor) return;
            editor.saving = NO;
            editor.saveButton.enabled = YES;
            editor.contentStack.userInteractionEnabled = editor.steps.userInteractionEnabled = YES;
            editor.availabilityRow.userInteractionEnabled = YES;
            if (![editor sessionIsCurrent] || !editor.view.window) return;
            if (error) {
                BOOL denied = [error.domain isEqualToString:FIRFirestoreErrorDomain] &&
                    (error.code == FIRFirestoreErrorCodePermissionDenied || error.code == FIRFirestoreErrorCodeUnauthenticated);
                NSString *message = denied ? kLang(@"pro_services_no_offers_access") : kLang(@"pro_services_save_failed");
                if ([error.domain isEqualToString:@"pp.service.manager"] && error.code == 422) message = error.localizedDescription;
                [PPAlertHelper showErrorIn:editor title:kLang(@"Error") subtitle:message];
                return;
            }
            if (editor.onSaved) editor.onSaved(model);
            [PPHUD showSuccess:kLang(@"pro_services_saved")];
            [editor pp_performBackNavigation];
        });
    };
    if (self.isEditingMode) {
        [[PPServiceManager sharedManager] updateService:model image:self.selectedImage completion:completion];
    } else {
        [[PPServiceManager sharedManager] addService:model image:self.selectedImage completion:completion];
    }
}

- (BOOL)pp_hasUnsavedChanges {
    return self.selectedImage != nil || ![self.initialValues isEqualToArray:[self snapshot]];
}

- (void)pp_performBackNavigation {
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled()];
    } else if (self.presentingViewController || self.navigationController.presentingViewController) {
        [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
    }
}

- (void)onBack {
    if (self.saving) return;
    if (self.pricing) {
        [self showPricing:NO animated:YES];
        return;
    }
    if (![self pp_hasUnsavedChanges]) {
        [self pp_performBackNavigation];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self title:kLang(@"pro_services_discard_title")
                            subtitle:kLang(@"pro_services_unsaved") placeholder:nil
                       confirmButton:kLang(@"pro_services_discard") cancelButton:kLang(@"pro_services_keep")
                                icon:[UIImage systemImageNamed:@"exclamationmark.triangle.fill"]
                        confirmBlock:^{ [weakSelf pp_performBackNavigation]; } cancelBlock:nil];
}

@end
