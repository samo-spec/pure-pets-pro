#import "PPProviderApplicationManager.h"
#import "PPPharmacyMedicinesViewController.h"
#import "PPPharmacySearch.h"
#import "PPPharmacyMedicineEditorViewController.h"
#import "PPVetManager.h"
#import "../MarketSection/PPProviderMarketplaceManager.h"
#import "../MarketSection/PPProviderMarketFamilyCardCell.h"
#import "PPProviderMarketItem.h"
#import "PPFirebaseCompat.h"
#import "Language.h"
#import "Styling.h"
#import "PPDesignTokens.h"
#import "UIViewController+PPNavBar.h"
#import "UIImageView+WebCache.h"
#import "SDWebImageManager.h"
#import "PPHUD.h"
#import "PPAlertHelper.h"
#import "PPFunc.h"
#import "UserModel.h"
#import "UserManager.h"
#import "AppManager.h"
#import "PurePetsPro-Swift.h"
#import "PetAccessory.h"


#pragma mark - Filter Rail Enums

typedef NS_ENUM(NSInteger, PPPharmacyFilterLens) {
    PPPharmacyFilterLensAll = 0,
    PPPharmacyFilterLensLowStock,
    PPPharmacyFilterLensAvailable,
    PPPharmacyFilterLensUnavailable,
    PPPharmacyFilterLensCategory
};

static NSInteger const PPPharmacyLowLimit = 3;

static BOOL PPPharmacyInStock(PPVetMedicineModel *item) {
    return item.stockQuantity > 0 && !item.stockPaused && !item.isDisabled;
}

static BOOL PPPharmacyRunningLow(PPVetMedicineModel *item) {
    return PPPharmacyInStock(item) && item.stockQuantity <= PPPharmacyLowLimit;
}

static NSString *PPPharmacyNumber(NSInteger value) {
    NSNumberFormatter *formatter = [NSNumberFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar_QA" : @"en_QA"];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    return [formatter stringFromNumber:@(value)] ?: @"—";
}

static NSString *PPPharmacyMoney(double amount, NSString *currency) {
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar_QA" : @"en_QA"];
    formatter.numberStyle = NSNumberFormatterCurrencyStyle;
    formatter.currencyCode = currency.length ? currency : @"QAR";
    return [formatter stringFromNumber:@(amount)] ?: @"—";
}

static UIFont *PPPharmacyFont(UIFontTextStyle style) {
    UIFont *base = nil;
    if ([style isEqualToString:UIFontTextStyleLargeTitle]) {
        base = [Styling fontBold:30.0];
    } else if ([style isEqualToString:UIFontTextStyleTitle1]) {
        base = [Styling fontBold:26.0];
    } else if ([style isEqualToString:UIFontTextStyleTitle2]) {
        base = [Styling fontBold:22.0];
    } else if ([style isEqualToString:UIFontTextStyleTitle3]) {
        base = [Styling fontBold:19.0];
    } else if ([style isEqualToString:UIFontTextStyleHeadline]) {
        base = [Styling fontBold:16.5];
    } else if ([style isEqualToString:UIFontTextStyleSubheadline]) {
        base = [Styling fontMedium:15.0];
    } else if ([style isEqualToString:UIFontTextStyleCallout]) {
        base = [Styling fontRegular:15.5];
    } else if ([style isEqualToString:UIFontTextStyleFootnote]) {
        base = [Styling fontRegular:13.5];
    } else if ([style isEqualToString:UIFontTextStyleCaption1]) {
        base = [Styling fontMedium:13.0];
    } else if ([style isEqualToString:UIFontTextStyleCaption2]) {
        base = [Styling fontRegular:12.0];
    } else {
        base = [Styling fontRegular:16.0];
    }
    return [Styling scaledFontForFont:base textStyle:style] ?: base;
}

static UILabel *PPPharmacyLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = PPPharmacyFont(style);
    label.adjustsFontForContentSizeCategory = YES;
    label.textAlignment = [Language alignmentForCurrentLanguage];
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

static UIStackView *PPPharmacyStack(NSArray<UIView *> *views, CGFloat spacing, BOOL horizontal) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = horizontal ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    stack.alignment = horizontal ? UIStackViewAlignmentCenter : UIStackViewAlignmentFill;
    stack.spacing = spacing;
    return stack;
}

static void PPPharmacyEmbed(UIView *parent, UIView *child, CGFloat horizontal, CGFloat vertical) {
    [parent addSubview:child];
    child.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:horizontal],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-horizontal],
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:vertical],
        [child.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-vertical]
    ]];
}

static UIView *PPPharmacyDivider(void) {
    UIView *line = [UIView new];
    line.backgroundColor = UIColor.ppSeparator;
    [line.heightAnchor constraintEqualToConstant:1].active = YES;
    return line;
}

static UIButton *PPPharmacyButton(NSString *title, NSString *symbol, BOOL filled) {
    UIButtonConfiguration *config = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.plainButtonConfiguration;
    config.title = title;
    config.image = symbol.length ? [UIImage systemImageNamed:symbol] : nil;
    config.imagePadding = 8;
    config.baseForegroundColor = filled ? UIColor.whiteColor : UIColor.ppPrimary;
    if (filled) config.baseBackgroundColor = UIColor.ppPrimary;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    UIFontTextStyle titleStyle = filled ? UIFontTextStyleHeadline : UIFontTextStyleSubheadline;
    config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = PPPharmacyFont(titleStyle);
        return attrs;
    };
    config.subtitleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = PPPharmacyFont(UIFontTextStyleFootnote);
        return attrs;
    };
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}

static UIAction *PPPharmacyAction(NSString *title, NSString *symbol, void (^action)(void)) {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil
                            handler:^(__unused UIAction *sender) { if (action) action(); }];
}

static BOOL PPPharmacyCanOpen(UIViewController *host, PPVetMedicineModel *medicine, BOOL stock) {
    if (!medicine.pharmacyScopeIsCurrent || (stock && medicine.usesTrackedStock)) {
        [PPAlertHelper showErrorIn:host title:kLang(@"Error")
                          subtitle:medicine.pharmacyScopeIsCurrent ? kLang(@"Rx_Tracked") : kLang(@"Rx_ScopeChanged")];
        return NO;
    }
    return YES;
}

static BOOL PPPharmacyAcceptVariant(PPVetMedicineModel *medicine, PetAccessory *result) {
    return medicine.pharmacyScopeIsCurrent && [result.accessoryID isEqualToString:medicine.medicineID] &&
        [medicine.userId isEqualToString:result.ownerID];
}


static void PPPharmacySetBalance(PPVetMedicineModel *item, NSInteger quantity,
                                  void (^completion)(BOOL, NSString *, NSError *)) {
    if (!item.pharmacyScopeIsCurrent || item.usesTrackedStock || quantity < 0) {
        completion(NO, kLang(@"Rx_ScopeChanged"), nil);
        return;
    }
    PPProviderMarketplaceManager *market = PPProviderMarketplaceManager.sharedManager;
    [market updateMarketStock:item.medicineID branchID:item.inventoryBranch previousQuantity:item.stockQuantity
                     quantity:quantity expectedRevision:item.revision commandID:NSUUID.UUID.UUIDString completion:completion];
}


#pragma mark - 1. Quick Stock Adjustment Sheet (PPPharmacyQuickStockSheet)

@interface PPPharmacyQuickStockSheet () <UITextFieldDelegate>
@property (nonatomic, strong) PPVetMedicineModel *medicine;
@property (nonatomic, copy, nullable) void (^onUpdated)(void);
@property (nonatomic, assign) NSInteger currentQuantity;

@property (nonatomic, strong) UILabel *counterLabel;
@property (nonatomic, strong) UILabel *statusBadgeLabel;
@property (nonatomic, strong) UIView *statusBadgeView;
@property (nonatomic, strong) UITextField *directInputField;
@property (nonatomic, strong) UIButton *confirmButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation PPPharmacyQuickStockSheet

- (instancetype)initWithMedicine:(PPVetMedicineModel *)medicine onUpdated:(nullable void(^)(void))onUpdated {
    self = [super init];
    if (self) {
        _medicine = medicine;
        _onUpdated = [onUpdated copy];
        _currentQuantity = MAX(0, medicine.stockQuantity);
        self.modalPresentationStyle = UIModalPresentationPageSheet;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppSurfaceElevated];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = self.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[
                [UISheetPresentationControllerDetent mediumDetent],
                [UISheetPresentationControllerDetent largeDetent]
            ];
            sheet.prefersGrabberVisible = YES;
            sheet.preferredCornerRadius = 24.0;
        }
    }
    
    [self setupUI];
    [self updateCounterDisplay];
}

- (void)setupUI {
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scroll];
    
    UIView *contentView = [[UIView alloc] init];
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:contentView];
    
    [NSLayoutConstraint activateConstraints:@[
        [contentView.topAnchor constraintEqualToAnchor:scroll.topAnchor],
        [contentView.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [contentView.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [contentView.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor],
        [contentView.widthAnchor constraintEqualToAnchor:scroll.widthAnchor]
    ]];
    
    // Header Info Card
    UIView *headerCard = [[UIView alloc] init];
    headerCard.translatesAutoresizingMaskIntoConstraints = NO;
    headerCard.backgroundColor = [UIColor ppSurface];
    headerCard.layer.borderWidth = 1.0;
    headerCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(headerCard, PPCornerCard);
    [contentView addSubview:headerCard];
    
    UIImageView *thumb = [[UIImageView alloc] init];
    thumb.translatesAutoresizingMaskIntoConstraints = NO;
    thumb.contentMode = UIViewContentModeScaleAspectFill;
    thumb.clipsToBounds = YES;
    PPApplyContinuousCorners(thumb, PPCornerSmall);
    thumb.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.08];
    if (self.medicine.imageUrl.length > 0) {
        [thumb sd_setImageWithURL:[NSURL URLWithString:self.medicine.imageUrl]
                 placeholderImage:[UIImage systemImageNamed:@"pills.fill"]];
    } else {
        thumb.image = [UIImage systemImageNamed:@"pills.fill"];
        thumb.tintColor = [UIColor ppPrimary];
    }
    [headerCard addSubview:thumb];
    
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = self.medicine.title.length ? self.medicine.title : @"—";
    titleLabel.font = [Styling fontBold:17.0];
    titleLabel.textColor = [UIColor ppTextPrimary];
    titleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    titleLabel.numberOfLines = 1;
    [headerCard addSubview:titleLabel];
    
    UILabel *subtitleLabel = [[UILabel alloc] init];
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    subtitleLabel.text = kLang(@"Pharmacy_Section_Pricing_Hint");
    subtitleLabel.font = [Styling fontMedium:12.5];
    subtitleLabel.textColor = [UIColor ppPrimary];
    subtitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [headerCard addSubview:subtitleLabel];
    
    // Big Digital Counter Area
    UIView *counterBox = [[UIView alloc] init];
    counterBox.translatesAutoresizingMaskIntoConstraints = NO;
    counterBox.backgroundColor = [UIColor ppSurface];
    counterBox.layer.borderWidth = 1.0;
    counterBox.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(counterBox, PPCornerCard);
    [contentView addSubview:counterBox];
    
    self.counterLabel = [[UILabel alloc] init];
    self.counterLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.counterLabel.font = [Styling fontBold:44.0];
    self.counterLabel.textColor = [UIColor ppTextPrimary];
    self.counterLabel.textAlignment = NSTextAlignmentCenter;
    [counterBox addSubview:self.counterLabel];
    
    UILabel *unitLabel = [[UILabel alloc] init];
    unitLabel.translatesAutoresizingMaskIntoConstraints = NO;
    unitLabel.text = kLang(@"Pharmacy_Field_Quantity");
    unitLabel.font = [Styling fontMedium:13.0];
    unitLabel.textColor = [UIColor ppTextSecondary];
    unitLabel.textAlignment = NSTextAlignmentCenter;
    [counterBox addSubview:unitLabel];
    
    self.statusBadgeView = [[UIView alloc] init];
    self.statusBadgeView.translatesAutoresizingMaskIntoConstraints = NO;
    PPApplyContinuousCorners(self.statusBadgeView, PPCornerPill);
    [counterBox addSubview:self.statusBadgeView];
    
    self.statusBadgeLabel = [[UILabel alloc] init];
    self.statusBadgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusBadgeLabel.font = [Styling fontBold:11.5];
    self.statusBadgeLabel.textAlignment = NSTextAlignmentCenter;
    [self.statusBadgeView addSubview:self.statusBadgeLabel];
    
    // Stepper Container
    UIStackView *steppersStack = [[UIStackView alloc] init];
    steppersStack.translatesAutoresizingMaskIntoConstraints = NO;
    steppersStack.axis = UILayoutConstraintAxisVertical;
    steppersStack.spacing = 10;
    steppersStack.distribution = UIStackViewDistributionFillEqually;
    [contentView addSubview:steppersStack];
    
    // Row 1: Increments
    UIStackView *incRow = [[UIStackView alloc] init];
    incRow.axis = UILayoutConstraintAxisHorizontal;
    incRow.spacing = 8;
    incRow.distribution = UIStackViewDistributionFillEqually;
    [incRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"+1" delta:1 isAdd:YES]];
    [incRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"+5" delta:5 isAdd:YES]];
    [incRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"+10" delta:10 isAdd:YES]];
    [incRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"+50" delta:50 isAdd:YES]];
    [steppersStack addArrangedSubview:incRow];
    
    // Row 2: Decrements & Zero
    UIStackView *decRow = [[UIStackView alloc] init];
    decRow.axis = UILayoutConstraintAxisHorizontal;
    decRow.spacing = 8;
    decRow.distribution = UIStackViewDistributionFillEqually;
    [decRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"-1" delta:-1 isAdd:NO]];
    [decRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"-5" delta:-5 isAdd:NO]];
    [decRow addArrangedSubview:[self makeDeltaButtonWithTitle:@"-10" delta:-10 isAdd:NO]];
    [decRow addArrangedSubview:[self makeZeroButton]];
    [steppersStack addArrangedSubview:decRow];
    
    // Direct Numeric Input Box
    UIView *inputContainer = [[UIView alloc] init];
    inputContainer.translatesAutoresizingMaskIntoConstraints = NO;
    inputContainer.backgroundColor = [UIColor ppSurface];
    inputContainer.layer.borderWidth = 1.0;
    inputContainer.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(inputContainer, PPCornerMedium);
    [contentView addSubview:inputContainer];
    
    self.directInputField = [[UITextField alloc] init];
    self.directInputField.translatesAutoresizingMaskIntoConstraints = NO;
    self.directInputField.keyboardType = UIKeyboardTypeNumberPad;
    self.directInputField.textAlignment = NSTextAlignmentCenter;
    self.directInputField.font = [Styling fontBold:18.0];
    self.directInputField.textColor = [UIColor ppTextPrimary];
    self.directInputField.placeholder = kLang(@"Pharmacy_Field_Quantity");
    self.directInputField.delegate = self;
    [self.directInputField addTarget:self action:@selector(directInputChanged) forControlEvents:UIControlEventEditingChanged];
    [inputContainer addSubview:self.directInputField];
    
    // Confirm Button
    self.confirmButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.confirmButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.confirmButton.backgroundColor = [UIColor ppPrimary];
    [self.confirmButton setTitle:kLang(@"Save") forState:UIControlStateNormal];
    [self.confirmButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.confirmButton.titleLabel.font = [Styling fontBold:17.0];
    PPApplyContinuousCorners(self.confirmButton, PPCornerMedium);
    PPApplyButtonShadow(self.confirmButton);
    [self.confirmButton addTarget:self action:@selector(saveStockTapped) forControlEvents:UIControlEventTouchUpInside];
    [contentView addSubview:self.confirmButton];
    
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.color = UIColor.whiteColor;
    self.spinner.hidesWhenStopped = YES;
    [self.confirmButton addSubview:self.spinner];
    
    [NSLayoutConstraint activateConstraints:@[
        [headerCard.topAnchor constraintEqualToAnchor:contentView.topAnchor constant:20],
        [headerCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [headerCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [headerCard.heightAnchor constraintEqualToConstant:68],
        
        [thumb.leadingAnchor constraintEqualToAnchor:headerCard.leadingAnchor constant:12],
        [thumb.centerYAnchor constraintEqualToAnchor:headerCard.centerYAnchor],
        [thumb.widthAnchor constraintEqualToConstant:48],
        [thumb.heightAnchor constraintEqualToConstant:48],
        
        [titleLabel.topAnchor constraintEqualToAnchor:headerCard.topAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:thumb.trailingAnchor constant:12],
        [titleLabel.trailingAnchor constraintEqualToAnchor:headerCard.trailingAnchor constant:-12],
        
        [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:4],
        [subtitleLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [subtitleLabel.trailingAnchor constraintEqualToAnchor:titleLabel.trailingAnchor],
        
        [counterBox.topAnchor constraintEqualToAnchor:headerCard.bottomAnchor constant:16],
        [counterBox.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [counterBox.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [counterBox.heightAnchor constraintEqualToConstant:140],
        
        [self.counterLabel.topAnchor constraintEqualToAnchor:counterBox.topAnchor constant:14],
        [self.counterLabel.centerXAnchor constraintEqualToAnchor:counterBox.centerXAnchor],
        
        [unitLabel.topAnchor constraintEqualToAnchor:self.counterLabel.bottomAnchor constant:2],
        [unitLabel.centerXAnchor constraintEqualToAnchor:counterBox.centerXAnchor],
        
        [self.statusBadgeView.bottomAnchor constraintEqualToAnchor:counterBox.bottomAnchor constant:-12],
        [self.statusBadgeView.centerXAnchor constraintEqualToAnchor:counterBox.centerXAnchor],
        [self.statusBadgeView.heightAnchor constraintEqualToConstant:24],
        
        [self.statusBadgeLabel.leadingAnchor constraintEqualToAnchor:self.statusBadgeView.leadingAnchor constant:12],
        [self.statusBadgeLabel.trailingAnchor constraintEqualToAnchor:self.statusBadgeView.trailingAnchor constant:-12],
        [self.statusBadgeLabel.centerYAnchor constraintEqualToAnchor:self.statusBadgeView.centerYAnchor],
        
        [steppersStack.topAnchor constraintEqualToAnchor:counterBox.bottomAnchor constant:16],
        [steppersStack.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [steppersStack.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [steppersStack.heightAnchor constraintEqualToConstant:96],
        
        [inputContainer.topAnchor constraintEqualToAnchor:steppersStack.bottomAnchor constant:14],
        [inputContainer.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [inputContainer.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [inputContainer.heightAnchor constraintEqualToConstant:50],
        
        [self.directInputField.topAnchor constraintEqualToAnchor:inputContainer.topAnchor],
        [self.directInputField.leadingAnchor constraintEqualToAnchor:inputContainer.leadingAnchor constant:12],
        [self.directInputField.trailingAnchor constraintEqualToAnchor:inputContainer.trailingAnchor constant:-12],
        [self.directInputField.bottomAnchor constraintEqualToAnchor:inputContainer.bottomAnchor],
        
        [self.confirmButton.topAnchor constraintEqualToAnchor:inputContainer.bottomAnchor constant:20],
        [self.confirmButton.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [self.confirmButton.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [self.confirmButton.heightAnchor constraintEqualToConstant:54],
        [self.confirmButton.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-30],
        
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.confirmButton.centerYAnchor],
        [self.spinner.trailingAnchor constraintEqualToAnchor:self.confirmButton.trailingAnchor constant:-20]
    ]];
}

- (UIButton *)makeDeltaButtonWithTitle:(NSString *)title delta:(NSInteger)delta isAdd:(BOOL)isAdd {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    btn.titleLabel.font = [Styling fontBold:15.0];
    [btn setTitleColor:isAdd ? [UIColor ppPrimary] : [UIColor ppTextPrimary] forState:UIControlStateNormal];
    btn.backgroundColor = [UIColor ppSurface];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = isAdd ? [[UIColor ppPrimary] colorWithAlphaComponent:0.25].CGColor : [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(btn, PPCornerSmall);
    btn.tag = delta;
    [btn addTarget:self action:@selector(deltaTapped:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIButton *)makeZeroButton {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:@"0" forState:UIControlStateNormal];
    btn.titleLabel.font = [Styling fontBold:15.0];
    [btn setTitleColor:[UIColor ppError] forState:UIControlStateNormal];
    btn.backgroundColor = [[UIColor ppError] colorWithAlphaComponent:0.08];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [[UIColor ppError] colorWithAlphaComponent:0.25].CGColor;
    PPApplyContinuousCorners(btn, PPCornerSmall);
    [btn addTarget:self action:@selector(zeroTapped) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)deltaTapped:(UIButton *)sender {
    [PPFunc pp_playTapEffect];
    if (sender.tag > 0 && self.currentQuantity > NSIntegerMax - sender.tag) return;
    self.currentQuantity = MAX(0, self.currentQuantity + sender.tag);
    [self updateCounterDisplay];
}

- (void)zeroTapped {
    [PPFunc pp_playTapEffect];
    self.currentQuantity = 0;
    [self updateCounterDisplay];
}

- (void)directInputChanged {
    NSNumberFormatter *parser = [[NSNumberFormatter alloc] init];
    parser.numberStyle = NSNumberFormatterDecimalStyle;
    parser.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar_QA" : @"en_QA"];
    NSString *value = self.directInputField.text;
    NSNumber *parsed = [parser numberFromString:value];
    self.confirmButton.enabled = parsed && [value rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound &&
        [parsed compare:@(NSIntegerMax)] != NSOrderedDescending;
    if (!self.confirmButton.enabled) return;
    self.currentQuantity = MAX(0, parsed.integerValue);
    [self updateCounterDisplayOnly];
}

- (void)updateCounterDisplay {
    self.confirmButton.enabled = YES;
    [self updateCounterDisplayOnly];
    self.directInputField.text = [NSString stringWithFormat:@"%ld", (long)self.currentQuantity];
}

- (void)updateCounterDisplayOnly {
    self.counterLabel.text = [NSString stringWithFormat:@"%ld", (long)self.currentQuantity];
    
    if (self.currentQuantity == 0) {
        self.statusBadgeView.backgroundColor = [[UIColor ppError] colorWithAlphaComponent:0.12];
        self.statusBadgeLabel.textColor = [UIColor ppError];
        self.statusBadgeLabel.text = [Language isRTL] ? @"نفد المخزون" : @"Out of Stock";
    } else if (self.currentQuantity <= PPPharmacyLowLimit) {
        self.statusBadgeView.backgroundColor = [[UIColor ppWarning] colorWithAlphaComponent:0.15];
        self.statusBadgeLabel.textColor = [UIColor ppWarning];
        self.statusBadgeLabel.text = [Language isRTL] ? @"مخزون منخفض" : @"Low Stock";
    } else {
        self.statusBadgeView.backgroundColor = [[UIColor ppSuccess] colorWithAlphaComponent:0.12];
        self.statusBadgeLabel.textColor = [UIColor ppSuccess];
        self.statusBadgeLabel.text = [Language isRTL] ? @"متوفر ومناسب" : @"In Stock";
    }
}

- (void)saveStockTapped {
    if (!self.confirmButton.enabled || !PPPharmacyCanOpen(self, self.medicine, YES)) return;
    if (self.currentQuantity == self.medicine.stockQuantity) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    [PPFunc pp_playTapEffect];
    [self.view endEditing:YES];
    
    self.confirmButton.enabled = NO;
    self.modalInPresentation = YES;
    self.view.userInteractionEnabled = NO;
    [self.spinner startAnimating];
    
    NSInteger targetQuantity = self.currentQuantity;
    __weak typeof(self) weakSelf = self;
    PPPharmacySetBalance(self.medicine, targetQuantity, ^(BOOL success, NSString * _Nullable message, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.view.userInteractionEnabled = YES;
            self.modalInPresentation = NO;
            if (!self.medicine.pharmacyScopeIsCurrent) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
            self.confirmButton.enabled = YES;
            [self.spinner stopAnimating];
            
            if (!success || error) {
                [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:(message ?: error.localizedDescription ?: kLang(@"Market_LoadError"))];
                return;
            }
            
            self.medicine.stockQuantity = targetQuantity;
            self.medicine.stockPaused = NO;
            self.medicine.isAvailable = (targetQuantity > 0 && self.medicine.isPublished && !self.medicine.isDisabled);
            if (!self.medicine.usesOfficialCatalog) self.medicine.revision += 1;
            [PPHUD showSuccess:kLang(@"Updated") subtitle:nil];
            if (self.onUpdated) {
                self.onUpdated();
            }
            [self dismissViewControllerAnimated:YES completion:nil];
        });
    });
}

@end

#pragma mark - 2. Medicine Detail & Inspection Screen (PPPharmacyMedicineDetailViewController)

@interface PPPharmacyMedicineDetailViewController ()
@property (nonatomic, strong) PPVetMedicineModel *medicine;
@property (nonatomic, copy, nullable) void (^onUpdated)(void);
@property (nonatomic, strong) UIImageView *heroImageView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *categoryPillLabel;
@property (nonatomic, strong) UILabel *priceLabel;
@property (nonatomic, strong) UILabel *stockValueLabel;
@property (nonatomic, strong) UIProgressView *stockProgressView;
@property (nonatomic, strong) UILabel *stockStatusLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UIStackView *animalTagsStack;
@property (nonatomic, strong) UILabel *visibilityStatusLabel;
@property (nonatomic, strong) UIView *visibilityDot;
@end

@implementation PPPharmacyMedicineDetailViewController

- (instancetype)initWithMedicine:(PPVetMedicineModel *)medicine onUpdated:(nullable void(^)(void))onUpdated {
    self = [super init];
    if (self) {
        _medicine = medicine;
        _onUpdated = [onUpdated copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto
                      button:nil
                       title:[Language isRTL] ? @"تفاصيل المستحضر" : @"Medicine Details"
                    showBack:YES];
    
    [self setupContent];
    [self reloadMedicineData];
}

- (void)setupContent {
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];
    
    UIView *contentView = [[UIView alloc] init];
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:contentView];
    
    [NSLayoutConstraint activateConstraints:@[
        [contentView.topAnchor constraintEqualToAnchor:scrollView.topAnchor],
        [contentView.leadingAnchor constraintEqualToAnchor:scrollView.leadingAnchor],
        [contentView.trailingAnchor constraintEqualToAnchor:scrollView.trailingAnchor],
        [contentView.bottomAnchor constraintEqualToAnchor:scrollView.bottomAnchor],
        [contentView.widthAnchor constraintEqualToAnchor:scrollView.widthAnchor]
    ]];
    
    // Hero Image Container Card
    UIView *heroCard = [[UIView alloc] init];
    heroCard.translatesAutoresizingMaskIntoConstraints = NO;
    heroCard.backgroundColor = [UIColor ppSurfaceElevated];
    heroCard.layer.borderWidth = 0;
    heroCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(heroCard, PPCornerHero);
    heroCard.layer.shadowOpacity = 0;
    [contentView addSubview:heroCard];
    
    self.heroImageView = [[UIImageView alloc] init];
    self.heroImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.heroImageView.clipsToBounds = YES;
    PPApplyContinuousCorners(self.heroImageView, PPCornerCard);
    self.heroImageView.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.06];
    [heroCard addSubview:self.heroImageView];
    
    // Metadata Header Card
    UIView *metaCard = [[UIView alloc] init];
    metaCard.translatesAutoresizingMaskIntoConstraints = NO;
    metaCard.backgroundColor = [UIColor ppSurfaceElevated];
    metaCard.layer.borderWidth = 0;
    metaCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(metaCard, PPCornerCard);
    metaCard.layer.shadowOpacity = 0;
    [contentView addSubview:metaCard];
    
    UIView *catPill = [[UIView alloc] init];
    catPill.translatesAutoresizingMaskIntoConstraints = NO;
    catPill.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.1];
    PPApplyContinuousCorners(catPill, PPCornerPill);
    [metaCard addSubview:catPill];
    
    self.categoryPillLabel = [[UILabel alloc] init];
    self.categoryPillLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.categoryPillLabel.font = [Styling fontBold:12.0];
    self.categoryPillLabel.textColor = [UIColor ppPrimary];
    [catPill addSubview:self.categoryPillLabel];
    
    self.visibilityDot = [[UIView alloc] init];
    self.visibilityDot.translatesAutoresizingMaskIntoConstraints = NO;
    PPApplyContinuousCorners(self.visibilityDot, 4);
    [metaCard addSubview:self.visibilityDot];
    
    self.visibilityStatusLabel = [[UILabel alloc] init];
    self.visibilityStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.visibilityStatusLabel.font = [Styling fontMedium:12.5];
    self.visibilityStatusLabel.textColor = [UIColor ppTextSecondary];
    [metaCard addSubview:self.visibilityStatusLabel];
    
    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [Styling fontBold:22.0];
    self.titleLabel.textColor = [UIColor ppTextPrimary];
    self.titleLabel.numberOfLines = 0;
    self.titleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [metaCard addSubview:self.titleLabel];
    
    self.priceLabel = [[UILabel alloc] init];
    self.priceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.priceLabel.font = [Styling fontBold:26.0];
    self.priceLabel.textColor = [UIColor ppPrimary];
    self.priceLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [metaCard addSubview:self.priceLabel];
    
    // Stock & Inventory Card
    UIView *stockCard = [[UIView alloc] init];
    stockCard.translatesAutoresizingMaskIntoConstraints = NO;
    stockCard.backgroundColor = [UIColor ppSurfaceElevated];
    stockCard.layer.borderWidth = 0;
    stockCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(stockCard, PPCornerCard);
    stockCard.layer.shadowOpacity = 0;
    [contentView addSubview:stockCard];
    
    UILabel *stockHeader = [[UILabel alloc] init];
    stockHeader.translatesAutoresizingMaskIntoConstraints = NO;
    stockHeader.text = [Language isRTL] ? @"إدارة مخزون الصيدلية" : @"Pharmacy Stock Control";
    stockHeader.font = [Styling fontBold:15.0];
    stockHeader.textColor = [UIColor ppTextPrimary];
    stockHeader.textAlignment = Language.alignmentForCurrentLanguage;
    [stockCard addSubview:stockHeader];
    
    self.stockValueLabel = [[UILabel alloc] init];
    self.stockValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.stockValueLabel.font = [Styling fontBold:18.0];
    self.stockValueLabel.textColor = [UIColor ppTextPrimary];
    self.stockValueLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [stockCard addSubview:self.stockValueLabel];
    
    self.stockProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.stockProgressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.stockProgressView.layer.cornerRadius = 4;
    self.stockProgressView.clipsToBounds = YES;
    self.stockProgressView.trackTintColor = [[UIColor ppSurfaceBorder] colorWithAlphaComponent:0.6];
    [stockCard addSubview:self.stockProgressView];
    
    self.stockStatusLabel = [[UILabel alloc] init];
    self.stockStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.stockStatusLabel.font = [Styling fontMedium:12.0];
    self.stockStatusLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [stockCard addSubview:self.stockStatusLabel];
    
    UIButton *quickStockBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    quickStockBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [quickStockBtn setTitle:[Language isRTL] ? @"تعديل فوري للمخزون" : @"Quick Stock Adjust" forState:UIControlStateNormal];
    [quickStockBtn setTitleColor:[UIColor ppPrimary] forState:UIControlStateNormal];
    quickStockBtn.titleLabel.font = [Styling fontBold:14.0];
    quickStockBtn.backgroundColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.08];
    PPApplyContinuousCorners(quickStockBtn, PPCornerSmall);
    [quickStockBtn addTarget:self action:@selector(openQuickStock) forControlEvents:UIControlEventTouchUpInside];
    [stockCard addSubview:quickStockBtn];
    
    // Description Card
    UIView *descCard = [[UIView alloc] init];
    descCard.translatesAutoresizingMaskIntoConstraints = NO;
    descCard.backgroundColor = [UIColor ppSurfaceElevated];
    descCard.layer.borderWidth = 0;
    descCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(descCard, PPCornerCard);
    descCard.layer.shadowOpacity = 0;
    [contentView addSubview:descCard];
    
    UILabel *descHeader = [[UILabel alloc] init];
    descHeader.translatesAutoresizingMaskIntoConstraints = NO;
    descHeader.text = kLang(@"Pharmacy_Field_Description");
    descHeader.font = [Styling fontBold:15.0];
    descHeader.textColor = [UIColor ppTextPrimary];
    descHeader.textAlignment = Language.alignmentForCurrentLanguage;
    [descCard addSubview:descHeader];
    
    self.descLabel = [[UILabel alloc] init];
    self.descLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.descLabel.font = [Styling fontRegular:14.5];
    self.descLabel.textColor = [UIColor ppTextSecondary];
    self.descLabel.numberOfLines = 0;
    self.descLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [descCard addSubview:self.descLabel];
    
    // Animals Target Row Card
    UIView *animalsCard = [[UIView alloc] init];
    animalsCard.translatesAutoresizingMaskIntoConstraints = NO;
    animalsCard.backgroundColor = [UIColor ppSurfaceElevated];
    animalsCard.layer.borderWidth = 0;
    animalsCard.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
    PPApplyContinuousCorners(animalsCard, PPCornerCard);
    animalsCard.layer.shadowOpacity = 0;
    [contentView addSubview:animalsCard];
    
    UILabel *animalsHeader = [[UILabel alloc] init];
    animalsHeader.translatesAutoresizingMaskIntoConstraints = NO;
    animalsHeader.text = kLang(@"Pharmacy_Field_AnimalTypes");
    animalsHeader.font = [Styling fontBold:15.0];
    animalsHeader.textColor = [UIColor ppTextPrimary];
    animalsHeader.textAlignment = Language.alignmentForCurrentLanguage;
    [animalsCard addSubview:animalsHeader];
    
    self.animalTagsStack = [[UIStackView alloc] init];
    self.animalTagsStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.animalTagsStack.axis = UILayoutConstraintAxisVertical;
    self.animalTagsStack.spacing = 8;
    self.animalTagsStack.alignment = UIStackViewAlignmentCenter;
    [animalsCard addSubview:self.animalTagsStack];
    
    // Bottom Action Buttons (enabled for both partners and Official Super Admin)
    UIButton *variantStudioBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    variantStudioBtn.translatesAutoresizingMaskIntoConstraints = NO;
    variantStudioBtn.backgroundColor = [UIColor ppSurface];
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    [variantStudioBtn setImage:[UIImage systemImageNamed:@"slider.horizontal.2.square.on.square" withConfiguration:symCfg] forState:UIControlStateNormal];
    [variantStudioBtn setTitle:Language.isRTL ? @"  استوديو الخيارات والمصفوفة" : @"  Options & Matrix Studio" forState:UIControlStateNormal];
    [variantStudioBtn setTitleColor:[UIColor ppPrimary] forState:UIControlStateNormal];
    variantStudioBtn.titleLabel.font = [Styling fontBold:15.0];
    variantStudioBtn.layer.borderWidth = 1.0;
    variantStudioBtn.layer.borderColor = [[UIColor ppPrimary] colorWithAlphaComponent:0.35].CGColor;
    PPApplyContinuousCorners(variantStudioBtn, PPCornerMedium);
    [variantStudioBtn addTarget:self action:@selector(openVariantStudio) forControlEvents:UIControlEventTouchUpInside];
    [contentView addSubview:variantStudioBtn];

    UIButton *editBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    editBtn.translatesAutoresizingMaskIntoConstraints = NO;
    editBtn.backgroundColor = [UIColor ppPrimary];
    [editBtn setTitle:kLang(@"Edit") forState:UIControlStateNormal];
    [editBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    editBtn.titleLabel.font = [Styling fontBold:16.0];
    PPApplyContinuousCorners(editBtn, PPCornerMedium);
    PPApplyButtonShadow(editBtn);
    [editBtn addTarget:self action:@selector(openFullEditor) forControlEvents:UIControlEventTouchUpInside];
    [contentView addSubview:editBtn];
    
    UIButton *deleteBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    deleteBtn.translatesAutoresizingMaskIntoConstraints = NO;
    deleteBtn.backgroundColor = [[UIColor ppError] colorWithAlphaComponent:0.08];
    [deleteBtn setTitle:kLang(@"Delete") forState:UIControlStateNormal];
    [deleteBtn setTitleColor:[UIColor ppError] forState:UIControlStateNormal];
    deleteBtn.titleLabel.font = [Styling fontBold:16.0];
    deleteBtn.layer.borderWidth = 1.0;
    deleteBtn.layer.borderColor = [[UIColor ppError] colorWithAlphaComponent:0.25].CGColor;
    PPApplyContinuousCorners(deleteBtn, PPCornerMedium);
    [deleteBtn addTarget:self action:@selector(confirmDelete) forControlEvents:UIControlEventTouchUpInside];
    [contentView addSubview:deleteBtn];
    
    [NSLayoutConstraint activateConstraints:@[
        [heroCard.topAnchor constraintEqualToAnchor:contentView.topAnchor constant:16],
        [heroCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [heroCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [heroCard.heightAnchor constraintEqualToConstant:220],
        
        [self.heroImageView.topAnchor constraintEqualToAnchor:heroCard.topAnchor constant:12],
        [self.heroImageView.leadingAnchor constraintEqualToAnchor:heroCard.leadingAnchor constant:12],
        [self.heroImageView.trailingAnchor constraintEqualToAnchor:heroCard.trailingAnchor constant:-12],
        [self.heroImageView.bottomAnchor constraintEqualToAnchor:heroCard.bottomAnchor constant:-12],
        
        [metaCard.topAnchor constraintEqualToAnchor:heroCard.bottomAnchor constant:14],
        [metaCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [metaCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        
        [catPill.topAnchor constraintEqualToAnchor:metaCard.topAnchor constant:16],
        [catPill.leadingAnchor constraintEqualToAnchor:metaCard.leadingAnchor constant:16],
        [catPill.heightAnchor constraintEqualToConstant:26],
        
        [self.categoryPillLabel.leadingAnchor constraintEqualToAnchor:catPill.leadingAnchor constant:12],
        [self.categoryPillLabel.trailingAnchor constraintEqualToAnchor:catPill.trailingAnchor constant:-12],
        [self.categoryPillLabel.centerYAnchor constraintEqualToAnchor:catPill.centerYAnchor],
        
        [self.visibilityDot.centerYAnchor constraintEqualToAnchor:catPill.centerYAnchor],
        [self.visibilityDot.leadingAnchor constraintEqualToAnchor:catPill.trailingAnchor constant:14],
        [self.visibilityDot.widthAnchor constraintEqualToConstant:8],
        [self.visibilityDot.heightAnchor constraintEqualToConstant:8],
        
        [self.visibilityStatusLabel.centerYAnchor constraintEqualToAnchor:self.visibilityDot.centerYAnchor],
        [self.visibilityStatusLabel.leadingAnchor constraintEqualToAnchor:self.visibilityDot.trailingAnchor constant:6],
        [self.visibilityStatusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:metaCard.trailingAnchor constant:-16],
        
        [self.titleLabel.topAnchor constraintEqualToAnchor:catPill.bottomAnchor constant:12],
        [self.titleLabel.leadingAnchor constraintEqualToAnchor:metaCard.leadingAnchor constant:16],
        [self.titleLabel.trailingAnchor constraintEqualToAnchor:metaCard.trailingAnchor constant:-16],
        
        [self.priceLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:8],
        [self.priceLabel.leadingAnchor constraintEqualToAnchor:metaCard.leadingAnchor constant:16],
        [self.priceLabel.trailingAnchor constraintEqualToAnchor:metaCard.trailingAnchor constant:-16],
        [self.priceLabel.bottomAnchor constraintEqualToAnchor:metaCard.bottomAnchor constant:-16],
        
        [stockCard.topAnchor constraintEqualToAnchor:metaCard.bottomAnchor constant:14],
        [stockCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [stockCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        
        [stockHeader.topAnchor constraintEqualToAnchor:stockCard.topAnchor constant:16],
        [stockHeader.leadingAnchor constraintEqualToAnchor:stockCard.leadingAnchor constant:16],
        [stockHeader.trailingAnchor constraintEqualToAnchor:stockCard.trailingAnchor constant:-16],
        
        [self.stockValueLabel.topAnchor constraintEqualToAnchor:stockHeader.bottomAnchor constant:10],
        [self.stockValueLabel.leadingAnchor constraintEqualToAnchor:stockCard.leadingAnchor constant:16],
        [self.stockValueLabel.trailingAnchor constraintEqualToAnchor:stockCard.trailingAnchor constant:-16],
        
        [self.stockProgressView.topAnchor constraintEqualToAnchor:self.stockValueLabel.bottomAnchor constant:10],
        [self.stockProgressView.leadingAnchor constraintEqualToAnchor:stockCard.leadingAnchor constant:16],
        [self.stockProgressView.trailingAnchor constraintEqualToAnchor:stockCard.trailingAnchor constant:-16],
        [self.stockProgressView.heightAnchor constraintEqualToConstant:8],
        
        [self.stockStatusLabel.topAnchor constraintEqualToAnchor:self.stockProgressView.bottomAnchor constant:8],
        [self.stockStatusLabel.leadingAnchor constraintEqualToAnchor:stockCard.leadingAnchor constant:16],
        [self.stockStatusLabel.trailingAnchor constraintEqualToAnchor:stockCard.trailingAnchor constant:-16],
        
        [quickStockBtn.topAnchor constraintEqualToAnchor:self.stockStatusLabel.bottomAnchor constant:14],
        [quickStockBtn.leadingAnchor constraintEqualToAnchor:stockCard.leadingAnchor constant:16],
        [quickStockBtn.trailingAnchor constraintEqualToAnchor:stockCard.trailingAnchor constant:-16],
        [quickStockBtn.heightAnchor constraintEqualToConstant:42],
        [quickStockBtn.bottomAnchor constraintEqualToAnchor:stockCard.bottomAnchor constant:-16],
        
        [descCard.topAnchor constraintEqualToAnchor:stockCard.bottomAnchor constant:14],
        [descCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [descCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        
        [descHeader.topAnchor constraintEqualToAnchor:descCard.topAnchor constant:16],
        [descHeader.leadingAnchor constraintEqualToAnchor:descCard.leadingAnchor constant:16],
        [descHeader.trailingAnchor constraintEqualToAnchor:descCard.trailingAnchor constant:-16],
        
        [self.descLabel.topAnchor constraintEqualToAnchor:descHeader.bottomAnchor constant:8],
        [self.descLabel.leadingAnchor constraintEqualToAnchor:descCard.leadingAnchor constant:16],
        [self.descLabel.trailingAnchor constraintEqualToAnchor:descCard.trailingAnchor constant:-16],
        [self.descLabel.bottomAnchor constraintEqualToAnchor:descCard.bottomAnchor constant:-16],
        
        [animalsCard.topAnchor constraintEqualToAnchor:descCard.bottomAnchor constant:14],
        [animalsCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [animalsCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        
        [animalsHeader.topAnchor constraintEqualToAnchor:animalsCard.topAnchor constant:16],
        [animalsHeader.leadingAnchor constraintEqualToAnchor:animalsCard.leadingAnchor constant:16],
        [animalsHeader.trailingAnchor constraintEqualToAnchor:animalsCard.trailingAnchor constant:-16],
        
        [self.animalTagsStack.topAnchor constraintEqualToAnchor:animalsHeader.bottomAnchor constant:12],
        [self.animalTagsStack.leadingAnchor constraintEqualToAnchor:animalsCard.leadingAnchor constant:16],
        [self.animalTagsStack.trailingAnchor constraintLessThanOrEqualToAnchor:animalsCard.trailingAnchor constant:-16],
        [self.animalTagsStack.bottomAnchor constraintEqualToAnchor:animalsCard.bottomAnchor constant:-16],
        
        [variantStudioBtn.topAnchor constraintEqualToAnchor:animalsCard.bottomAnchor constant:20],
        [variantStudioBtn.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [variantStudioBtn.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [variantStudioBtn.heightAnchor constraintEqualToConstant:50],

        [editBtn.topAnchor constraintEqualToAnchor:variantStudioBtn.bottomAnchor constant:12],
        [editBtn.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [editBtn.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [editBtn.heightAnchor constraintEqualToConstant:54],
        
        [deleteBtn.topAnchor constraintEqualToAnchor:editBtn.bottomAnchor constant:12],
        [deleteBtn.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:20],
        [deleteBtn.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-20],
        [deleteBtn.heightAnchor constraintEqualToConstant:50],
        [deleteBtn.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-40]
    ]];
}

- (void)reloadMedicineData {
    if (self.medicine.imageUrl.length > 0) {
        [self.heroImageView sd_setImageWithURL:[NSURL URLWithString:self.medicine.imageUrl]
                              placeholderImage:[UIImage systemImageNamed:@"pills.fill"]];
    } else {
        self.heroImageView.image = [UIImage systemImageNamed:@"pills.fill"];
        self.heroImageView.tintColor = [UIColor ppPrimary];
    }
    
    self.titleLabel.text = !Language.isRTL && self.medicine.titleEn.length ? self.medicine.titleEn : self.medicine.title;
    self.categoryPillLabel.text = [PPPharmacyMedicinesViewController humanizedCategoryTitle:self.medicine.catalogCategoryID.length ? self.medicine.catalogCategoryID : self.medicine.category];
    self.priceLabel.text = PPPharmacyMoney(self.medicine.price, self.medicine.currency);

    BOOL isAvailable = self.medicine.isAvailable && PPPharmacyInStock(self.medicine) && self.medicine.isPublished && !self.medicine.isDisabled;
    self.visibilityDot.backgroundColor = isAvailable ? [UIColor ppSuccess] : [UIColor ppError];
    self.visibilityStatusLabel.text = isAvailable ? kLang(@"Pharmacy_Status_Available") : kLang(@"Pharmacy_Status_NotAvailable");
    
    self.stockValueLabel.text = [NSString stringWithFormat:@"%ld %@", (long)MAX(0, self.medicine.stockQuantity), kLang(@"Pharmacy_Field_Quantity")];

    self.stockProgressView.progress = 0;
    self.stockProgressView.hidden = YES;
    if (self.medicine.stockPaused || self.medicine.isDisabled) {
        self.stockStatusLabel.text = kLang(@"PharmacyAdmin_SalesPaused");
        self.stockStatusLabel.textColor = UIColor.ppTextSecondary;
    } else if (self.medicine.stockQuantity == 0) {
        self.stockProgressView.progressTintColor = [UIColor ppError];
        self.stockStatusLabel.textColor = [UIColor ppError];
        self.stockStatusLabel.text = [Language isRTL] ? @"تنبيه: نفد المخزون بالكامل، لن يظهر المستحضر للطلب." : @"Alert: Out of stock.";
    } else if (self.medicine.stockQuantity <= PPPharmacyLowLimit) {
        self.stockProgressView.progressTintColor = [UIColor ppWarning];
        self.stockStatusLabel.textColor = [UIColor ppWarning];
        self.stockStatusLabel.text = kLang(@"PharmacyAdmin_RunningLow");
    } else {
        self.stockProgressView.progressTintColor = [UIColor ppSuccess];
        self.stockStatusLabel.textColor = [UIColor ppSuccess];
        self.stockStatusLabel.text = kLang(@"PharmacyAdmin_WithStock");
    }

    NSString *descriptionText = !Language.isRTL && self.medicine.medicineDescriptionEn.length ?
        self.medicine.medicineDescriptionEn : self.medicine.medicineDescription;
    self.descLabel.text = descriptionText.length ? descriptionText : ([Language isRTL] ? @"لا يوجد وصف طبي مضاف لهذا المستحضر." : @"No medical description provided.");
    if (self.medicine.variantOptionDescription.length > 0) {
        self.descLabel.text = [NSString stringWithFormat:@"%@\n\n%@", self.medicine.variantOptionDescription, self.descLabel.text];
    }
    
    for (UIView *sub in self.animalTagsStack.arrangedSubviews) {
        [self.animalTagsStack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }
    NSArray *animals = self.medicine.animalTypes.count ? self.medicine.animalTypes : @[[Language isRTL] ? @"الفصائل غير محددة" : @"Species not specified"];
    for (NSString *animal in animals) {
        UIView *tag = [[UIView alloc] init];
        tag.backgroundColor = [UIColor ppSurface];
        tag.layer.borderWidth = 1.0;
        tag.layer.borderColor = [UIColor ppSurfaceBorder].CGColor;
        PPApplyContinuousCorners(tag, PPCornerPill);
        
        UILabel *lbl = [[UILabel alloc] init];
        lbl.translatesAutoresizingMaskIntoConstraints = NO;
        lbl.text = [PPVetMedicineModel localizedAnimalTarget:animal];
        lbl.numberOfLines = 0;
        lbl.font = [Styling fontMedium:12.0];
        lbl.textColor = [UIColor ppTextSecondary];
        [tag addSubview:lbl];
        
        [NSLayoutConstraint activateConstraints:@[
            [lbl.topAnchor constraintEqualToAnchor:tag.topAnchor constant:4],
            [lbl.bottomAnchor constraintEqualToAnchor:tag.bottomAnchor constant:-4],
            [lbl.leadingAnchor constraintEqualToAnchor:tag.leadingAnchor constant:10],
            [lbl.trailingAnchor constraintEqualToAnchor:tag.trailingAnchor constant:-10]
        ]];
        [self.animalTagsStack addArrangedSubview:tag];
    }
}

- (void)openQuickStock {
    if (!PPPharmacyCanOpen(self, self.medicine, YES)) return;
    [PPFunc pp_playTapEffect];
    __weak typeof(self) weakSelf = self;
    PPPharmacyQuickStockSheet *sheet = [[PPPharmacyQuickStockSheet alloc] initWithMedicine:self.medicine onUpdated:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self reloadMedicineData];
        if (self.onUpdated) self.onUpdated();
    }];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openFullEditor {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    __weak typeof(self) ws = self;
    PPPharmacyMedicineEditorViewController *editor = [[PPPharmacyMedicineEditorViewController alloc]
        initWithMedicine:self.medicine completion:^(PPVetMedicineModel *saved, UIImage *image) {
            __strong typeof(ws) self = ws;
            if (!self || !saved.pharmacyScopeIsCurrent) return;
            self.medicine = saved;
            [self reloadMedicineData];
            if (self.onUpdated) self.onUpdated();
        }];
    [self.navigationController pushViewController:editor animated:YES];
}

- (void)confirmDelete {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    [PPFunc pp_playTapEffect];
    if (self.medicine.productFamilyId.length > 0) {
        __weak typeof(self) ws = self;
        [PPAlertHelper showConfirmationIn:self title:kLang(@"Variant_Studio_Title") subtitle:kLang(@"ProInventory_FamilyLifecycleGuidance") placeholder:nil confirmButton:kLang(@"Variant_Studio_Title") cancelButton:kLang(@"Cancel") confirmBlock:^{
            [ws openVariantStudio];
        } cancelBlock:nil];
        return;
    }
    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"Pharmacy_Delete_Confirm_Title")
                             subtitle:kLang(@"Pharmacy_Delete_Confirm_Msg")
                          placeholder:nil
                        confirmButton:kLang(@"Delete")
                         cancelButton:kLang(@"Cancel")
                         confirmBlock:^{
        [PPHUD showIndeterminateIn:self.view title:kLang(@"Deleting") subtitle:nil];
        [[PPVetManager sharedManager] deleteMedicine:self.medicine completion:^(NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [PPHUD dismiss];
                if (error) {
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:error.localizedDescription];
                    return;
                }
                if (!self.medicine.pharmacyScopeIsCurrent || self.navigationController.topViewController != self) return;
                [PPHUD showSuccess:kLang(@"Deleted") subtitle:nil];
                if (self.onUpdated) self.onUpdated();
                [self.navigationController popViewControllerAnimated:YES];
            });
        }];
    } cancelBlock:nil];
}

- (void)openVariantStudio {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    [PPFunc pp_playTapEffect];
    PetAccessory *acc = [self.medicine asPetAccessory];
    PPAccessoryVariantStudioHostController *host = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:acc];
    __weak typeof(self) weakSelf = self;
    host.onSaved = ^(PetAccessory *savedAcc) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !PPPharmacyAcceptVariant(self.medicine, savedAcc)) return;
        [self.medicine applyVariantAccessory:savedAcc];
        [self reloadMedicineData];
        if (self.onUpdated) self.onUpdated();
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:host];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

@end

#pragma mark - Batch and expiry records

@interface PPPharmacyLotsController : UITableViewController
@property (nonatomic, strong) PPVetMedicineModel *item;
@property (nonatomic, copy) NSArray<NSDictionary *> *records;
@property (nonatomic, copy) NSString *status;
@property (nonatomic) NSUInteger generation;
@end

@implementation PPPharmacyLotsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = kLang(@"PharmacyAdmin_LotsExpiry");
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(closeLots)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 86;
    self.tableView.allowsSelection = NO;
    if (self.item.usesOfficialCatalog) {
        self.refreshControl = [UIRefreshControl new];
        [self.refreshControl addTarget:self action:@selector(loadLots) forControlEvents:UIControlEventValueChanged];
    }
    [self loadLots];
}

- (void)closeLots { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)loadLots {
    if (!self.item.pharmacyScopeIsCurrent) { [self closeLots]; return; }
    if (!self.item.usesOfficialCatalog) {
        self.records = (self.item.expiryDate || self.item.batchNumber.length) ?
            @[@{@"lotNumber":self.item.batchNumber ?: @"", @"expiryDate":self.item.expiryDate ?: NSNull.null}] : @[];
        self.status = kLang(@"Rx_NoBatch");
        [self.tableView reloadData];
        return;
    }
    NSUInteger generation = ++self.generation;
    self.status = kLang(@"Rx_LoadingLots");
    self.records = @[];
    [self.tableView reloadData];
    __weak typeof(self) ws = self;
    PPProviderMarketplaceManager *market = PPProviderMarketplaceManager.sharedManager;
    [market listOfficialPharmacyLots:self.item.medicineID branchID:market.activeOfficialBranchID
        completion:^(NSArray<NSDictionary *> *records, NSError *error) {
            __strong typeof(ws) self = ws;
            if (!self || generation != self.generation) return;
            [self.refreshControl endRefreshing];
            if (!self.item.pharmacyScopeIsCurrent) { [self closeLots]; return; }
            self.records = records ?: @[];
            self.status = error.localizedDescription ?: kLang(@"Rx_NoLots");
            self.navigationItem.leftBarButtonItem = error ? [[UIBarButtonItem alloc]
                initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(loadLots)] : nil;
            [self.tableView reloadData];
        }];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return !Language.isRTL && self.item.titleEn.length ? self.item.titleEn : self.item.title;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return MAX(1, self.records.count); }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Batch"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Batch"];
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.textProperties.font = PPPharmacyFont(UIFontTextStyleHeadline);
    content.secondaryTextProperties.font = PPPharmacyFont(UIFontTextStyleFootnote);
    content.textProperties.numberOfLines = content.secondaryTextProperties.numberOfLines = 0;
    if (!self.records.count) {
        content.text = self.status;
    } else {
        NSDictionary *row = self.records[indexPath.row];
        NSString *number = PPSafeString(row[@"lotNumber"]);
        content.text = number.length ? number : kLang(@"Rx_Batch");
        id raw = row[@"expiryDate"];
        NSDate *date = [raw isKindOfClass:NSDate.class] ? raw : nil;
        if ([raw isKindOfClass:NSString.class]) {
            NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
            iso.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
            date = [iso dateFromString:raw];
        }
        NSMutableArray *lines = [NSMutableArray array];
        if (date) [lines addObject:[NSString stringWithFormat:@"%@  %@",kLang(@"Rx_Expiry"),
            [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle]]];
        else [lines addObject:kLang(@"Rx_NoExpiry")];
        if ([row[@"availableQuantity"] isKindOfClass:NSNumber.class]) {
            [lines addObject:[NSString stringWithFormat:@"%@  %@", PPPharmacyNumber([row[@"availableQuantity"] integerValue]), kLang(@"PharmacyAdmin_AvailableUnits")]];
        }
        if ([row[@"isExpired"] isEqual:@YES] || (date && !self.item.usesOfficialCatalog && [date timeIntervalSinceNow] < 0))
            [lines addObject:kLang(@"Rx_Expired")];
        content.secondaryText = [lines componentsJoinedByString:@"\n"];
    }
    cell.contentConfiguration = content;
    return cell;
}

@end


#pragma mark - Pharmacy inventory row

@interface PPPharmacyMedicineCardCell : UITableViewCell
@property (nonatomic, strong) UIStackView *identity;
@property (nonatomic, strong) UIStackView *balance;
@property (nonatomic, strong) UIStackView *actions;
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *categoryLabel;
@property (nonatomic, strong) UILabel *variantLabel;
@property (nonatomic, strong) UILabel *priceLabel;
@property (nonatomic, strong) UILabel *stockLabel;
@property (nonatomic, strong) UILabel *listingLabel;
@property (nonatomic, strong) UIButton *lotsButton;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIButton *openButton;
@property (nonatomic, copy) void (^openRecord)(void);
@property (nonatomic, copy) void (^openLots)(void);
@end

@implementation PPPharmacyMedicineCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = NO;
    UIView *card = [UIView new];
    card.backgroundColor = UIColor.ppSurface;
    PPApplyContinuousCorners(card, 24);
    card.clipsToBounds = YES;
    card.layer.borderWidth = 0.75;
    card.layer.borderColor = UIColor.ppSurfaceBorder.CGColor;
    PPPharmacyEmbed(self.contentView, card, 20, 9);

    _photo = [UIImageView new];
    _photo.backgroundColor = UIColor.ppBackground;
    _photo.tintColor = UIColor.ppPrimary;
    _photo.clipsToBounds = YES;
    _photo.contentMode = UIViewContentModeScaleAspectFit;
    PPApplyContinuousCorners(_photo, 16);
    [_photo.widthAnchor constraintEqualToConstant:76].active = YES;
    [_photo.heightAnchor constraintEqualToConstant:76].active = YES;
    _nameLabel = PPPharmacyLabel(nil, UIFontTextStyleTitle3, UIColor.ppTextPrimary);
    _categoryLabel = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    _variantLabel = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    _priceLabel = PPPharmacyLabel(nil, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    UIStackView *copy = PPPharmacyStack(@[_nameLabel, _categoryLabel, _variantLabel, _priceLabel], 6, NO);
    [copy setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]];
    arrow.tintColor = UIColor.ppTextSecondary;
    [arrow setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [arrow setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _identity = PPPharmacyStack(@[_photo, copy, arrow], 16, YES);
    _identity.accessibilityElementsHidden = YES;
    UIView *record = [UIView new];
    PPPharmacyEmbed(record, _identity, 0, 18);
    _openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_openButton addTarget:self action:@selector(showRecord) forControlEvents:UIControlEventTouchUpInside];
    _openButton.accessibilityHint = kLang(@"PharmacyAdmin_OpenHint");
    PPPharmacyEmbed(record, _openButton, 0, 0);

    _stockLabel = PPPharmacyLabel(nil, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    _listingLabel = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    _balance = PPPharmacyStack(@[_stockLabel, _listingLabel], 10, YES);
    _balance.layoutMarginsRelativeArrangement = YES;
    _balance.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 0, 16, 0);
    UIStackView *top = PPPharmacyStack(@[record, PPPharmacyDivider(), _balance], 0, NO);
    top.layoutMarginsRelativeArrangement = YES;
    top.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);

    _lotsButton = PPPharmacyButton(kLang(@"PharmacyAdmin_LotsExpiry"), @"calendar", NO);
    [_lotsButton addTarget:self action:@selector(showLots) forControlEvents:UIControlEventTouchUpInside];
    _moreButton = PPPharmacyButton(kLang(@"PharmacyAdmin_Manage"), @"ellipsis.circle", NO);
    _moreButton.showsMenuAsPrimaryAction = YES;
    _actions = PPPharmacyStack(@[_lotsButton, [UIView new], _moreButton], 6, YES);
    _actions.backgroundColor = [UIColor.ppBackground colorWithAlphaComponent:0.66];
    _actions.layoutMarginsRelativeArrangement = YES;
    _actions.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 8, 8, 8);
    PPPharmacyEmbed(card, PPPharmacyStack(@[top, _actions], 0, NO), 0, 0);
    return self;
}

- (void)showRecord { if (self.openRecord) self.openRecord(); }
- (void)showLots { if (self.openLots) self.openLots(); }

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.photo sd_cancelCurrentImageLoad];
    self.moreButton.menu = nil;
    self.openRecord = nil;
    self.openLots = nil;
}

- (void)configureWithMedicine:(PPVetMedicineModel *)item width:(CGFloat)width {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    _identity.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _identity.alignment = large ? UIStackViewAlignmentLeading : UIStackViewAlignmentTop;
    _identity.arrangedSubviews.lastObject.hidden = large;
    _balance.axis = large || width < 410 ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _balance.alignment = _balance.axis == UILayoutConstraintAxisVertical ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    BOOL vertical = large || width < 370;
    _actions.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _actions.arrangedSubviews[1].hidden = vertical;
    _actions.alignment = vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    NSString *name = !Language.isRTL && item.titleEn.length ? item.titleEn : item.title;
    _nameLabel.text = name.length ? name : kLang(@"PharmacyAdmin_Untitled");
    NSString *group = item.catalogCategoryID.length ? item.catalogCategoryID : item.category;
    _categoryLabel.hidden = !group.length;
    _categoryLabel.text = group.length ? [PPPharmacyMedicinesViewController humanizedCategoryTitle:group] : @"";
    NSMutableOrderedSet *options = [NSMutableOrderedSet orderedSet];
    for (NSString *value in @[item.variantOptionDescription ?: @"", item.strength ?: @"", item.packSize ?: @""]) {
        if (value.length) [options addObject:value];
    }
    _variantLabel.text = [options.array componentsJoinedByString:@" · "];
    _variantLabel.hidden = !options.count;
    _priceLabel.text = PPPharmacyMoney(item.price, item.currency);
    [_photo sd_cancelCurrentImageLoad];
    [_photo sd_setImageWithURL:item.imageUrl.length ? [NSURL URLWithString:item.imageUrl] : nil
              placeholderImage:[UIImage systemImageNamed:@"pills"]];
    _openButton.accessibilityLabel = [@[_nameLabel.text, _categoryLabel.text, _variantLabel.text, _priceLabel.text] componentsJoinedByString:@" "];
    _openButton.accessibilityIdentifier = [@"pro.pharmacy.record." stringByAppendingString:item.medicineID];
    NSString *status = (item.isDisabled || item.stockPaused) ? kLang(@"PharmacyAdmin_SalesPaused") :
        (item.stockQuantity <= 0 ? kLang(@"PharmacyAdmin_Out") :
         (PPPharmacyRunningLow(item) ? kLang(@"PharmacyAdmin_RunningLow") : kLang(@"PharmacyAdmin_AvailableUnits")));
    _stockLabel.text = [NSString stringWithFormat:@"%@  %@", PPPharmacyNumber(MAX(0,item.stockQuantity)), status];
    if (item.usesTrackedStock) _stockLabel.text = [_stockLabel.text stringByAppendingFormat:@" · %@", kLang(@"Rx_TrackedLabel")];
    BOOL listed = item.isPublished && !item.isDisabled && (!item.productFamilyId.length || item.isDefaultVariant);
    _listingLabel.text = listed ? kLang(@"PharmacyAdmin_Listed") : kLang(@"PharmacyAdmin_NotListed");
    _lotsButton.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", kLang(@"PharmacyAdmin_LotsExpiry"), _nameLabel.text];
    _moreButton.accessibilityLabel = [NSString stringWithFormat:kLang(@"PharmacyAdmin_ActionsFor"), _nameLabel.text];
}

@end

#pragma mark - Search snapshots

// These strings are copied once when a branch snapshot arrives. Only the serial
// matching queue accesses the lazily folded fields. It never touches a view, a
// live medicine model or a Firestore reference.
@implementation PPPharmacySearchEntry {
    NSArray<NSString *> *_names;
    NSArray<NSString *> *_codes;
    NSArray<NSString *> *_details;
    NSArray<NSString *> *_words;
    NSString *_nameText;
    NSString *_detailText;
}

- (instancetype)initWithNames:(NSArray<NSString *> *)names
                      details:(NSArray<NSString *> *)details
                  identifiers:(NSArray<NSString *> *)identifiers {
    if ((self = [super init])) {
        _names = [[NSArray alloc] initWithArray:names copyItems:YES];
        _codes = [[NSArray alloc] initWithArray:identifiers copyItems:YES];
        _details = [[NSArray alloc] initWithArray:details copyItems:YES];
    }
    return self;
}

- (void)indexIfNeeded {
    if (_nameText) return;
    NSMutableArray *titles = [NSMutableArray array];
    for (NSString *name in _names) {
        NSString *text = PPRxFold(name);
        if (text.length) [titles addObject:text];
    }
    _names = titles.copy;
    _nameText = [_names componentsJoinedByString:@" "];
    _words = [_nameText componentsSeparatedByString:@" "];
    NSMutableArray *codes = [NSMutableArray array];
    for (NSString *value in _codes) {
        NSString *code = PPRxDigits(value);
        if (code.length) [codes addObject:code];
    }
    _codes = codes.copy;
}

- (PPRxMatch)matchCode:(NSString *)code phrase:(NSString *)phrase terms:(NSArray<NSString *> *)terms {
    [self indexIfNeeded];
    if (code.length && [_codes containsObject:code]) return PPRxMatchCode;
    if (!phrase.length) return PPRxMatchNone;
    if ([_names containsObject:phrase]) return PPRxMatchName;
    for (NSString *candidate in _codes) {
        if ([candidate hasPrefix:code] || (code.length >= 3 && [candidate containsString:code])) return PPRxMatchPrefix;
    }
    BOOL compactNumber = [code rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound &&
        [code rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound;
    // Treat mixed SKU-like input as one literal unit, including separators.
    if (compactNumber && [phrase containsString:@" "]) return PPRxMatchNone;
    PPRxMatch rank = PPRxMatchPrefix;
    for (NSString *term in terms) {
        if (PPRxContainsTerm(_nameText, term)) {
            if (![_nameText hasPrefix:term] && ![_nameText containsString:[@" " stringByAppendingString:term]]) {
                rank = MAX(rank, PPRxMatchContains);
            }
            continue;
        }
        if (!_detailText) {
            _detailText = PPRxFold([_details componentsJoinedByString:@" "]);
            _details = nil;
        }
        if (PPRxContainsTerm(_detailText, term)) {
            rank = MAX(rank, PPRxMatchDetail);
            continue;
        }
        // One misspelled *name* token at most. Never guess an identifier,
        // quantity, strength, or the missing characters of a short query.
        if (compactNumber || rank == PPRxMatchSimilar || term.length < 4 || term.length > 64) return PPRxMatchNone;
        BOOL similar = NO;
        for (NSString *word in _words) {
            if (PPRxMayApproximate(term, word)) { similar = YES; break; }
        }
        if (!similar) return PPRxMatchNone;
        rank = PPRxMatchSimilar;
    }
    return rank;
}
@end

#pragma mark - Branch selection

static NSString *PPRxBranchContext(PPMarketplaceBranch *branch) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in @[branch.city ?: @"", branch.code ?: @""]) {
        if (part.length && ![part isEqualToString:branch.displayName] && ![parts containsObject:part]) [parts addObject:part];
    }
    return [parts componentsJoinedByString:@" · "];
}

@interface PPPharmacyBranchPicker : UITableViewController <UISearchBarDelegate>
@property (nonatomic, copy) NSArray<PPMarketplaceBranch *> *branches;
@property (nonatomic, copy) NSArray<PPMarketplaceBranch *> *rows;
@property (nonatomic, copy) NSString *chosenID;
@property (nonatomic, copy) void (^choose)(NSString *);
@property (nonatomic) BOOL committing;
@end

@implementation PPPharmacyBranchPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = kLang(@"PharmacyAdmin_ChooseBranch");
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.tableView.backgroundColor = UIColor.ppBackground;
    self.tableView.tintColor = UIColor.ppPrimary;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                         target:self action:@selector(closePicker)];
    self.rows = self.branches;
    if (self.branches.count > 5) {
        UISearchBar *find = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 56)];
        find.searchBarStyle = UISearchBarStyleMinimal;
        find.placeholder = kLang(@"Rx_FindBranch");
        find.searchTextField.font = PPPharmacyFont(UIFontTextStyleBody);
        find.searchTextField.adjustsFontForContentSizeCategory = YES;
        find.searchTextField.textAlignment = Language.alignmentForCurrentLanguage;
        find.searchTextField.autocorrectionType = UITextAutocorrectionTypeNo;
        find.delegate = self;
        [find sizeToFit];
        self.tableView.tableHeaderView = find;
    }
}

- (void)closePicker { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *query = PPRxFold(searchText);
    self.rows = !query.length ? self.branches : [self.branches filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(PPMarketplaceBranch *branch, NSDictionary *bindings) {
            NSString *text = PPRxFold([@[branch.displayName ?: @"", branch.nameAr ?: @"", branch.nameEn ?: @"",
                                         branch.city ?: @"", branch.code ?: @"", branch.address ?: @""] componentsJoinedByString:@" "]);
            for (NSString *term in [query componentsSeparatedByString:@" "]) {
                if (![text containsString:term]) return NO;
            }
            return YES;
        }]];
    [self.tableView reloadData];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.rows.count ? kLang(@"Rx_BranchMessage") : kLang(@"Rx_NoBranchMatch");
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.rows.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"branch"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"branch"];
    PPMarketplaceBranch *branch = self.rows[path.row];
    BOOL selected = [branch.branchID isEqualToString:self.chosenID];
    NSString *context = PPRxBranchContext(branch);
    if (!context.length) context = branch.address.length ? branch.address : branch.branchID;
    if (branch.defaultBranch) context = [@[kLang(@"Rx_DefaultBranch"), context ?: @""] componentsJoinedByString:@" · "];
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.text = branch.displayName;
    content.textProperties.font = PPPharmacyFont(UIFontTextStyleHeadline);
    content.textProperties.color = UIColor.ppTextPrimary;
    content.textProperties.numberOfLines = 0;
    content.secondaryText = context;
    content.secondaryTextProperties.font = PPPharmacyFont(UIFontTextStyleCallout);
    content.secondaryTextProperties.color = UIColor.ppTextSecondary;
    content.secondaryTextProperties.numberOfLines = 0;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.ppSurface;
    cell.tintColor = UIColor.ppPrimary;
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    cell.accessibilityLabel = branch.displayName;
    cell.accessibilityValue = context;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:NO];
    if (self.committing || path.row >= self.rows.count) return;
    self.committing = YES;
    NSString *branchID = self.rows[path.row].branchID;
    void (^choose)(NSString *) = self.choose;
    [self dismissViewControllerAnimated:YES completion:^{ if (choose) choose(branchID); }];
}
@end

#pragma mark - Inventory overview and pinned catalog controls


@interface PPPharmacyMedicinesViewController () <UITableViewDelegate, UITableViewDataSource, UITextFieldDelegate>
@property (nonatomic, copy) NSString *pharmacyCompanyName;
@property (nonatomic, strong) UIImage *pharmacyCompanyLogo;
@property (nonatomic) NSUInteger companyLoadGeneration;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<PPVetMedicineModel *> *allMedicines;
@property (nonatomic, assign) NSUInteger inventoryRequestGeneration;
@property (nonatomic, strong) NSArray<PPVetMedicineModel *> *filteredMedicines;
@property (nonatomic, strong) NSArray<PPProviderMarketDisplayGroup *> *medicineGroups;
@property (nonatomic, strong) NSDictionary<NSString *, PPVetMedicineModel *> *medicineByID;
@property (nonatomic, copy) NSString *searchQuery;
@property (nonatomic, assign) PPPharmacyFilterLens currentLens;
@property (nonatomic, copy, nullable) NSString *selectedCategoryName;

@property (nonatomic, strong) UIScrollView *sidebar;
@property (nonatomic, strong) UIStackView *overview;
@property (nonatomic, strong) UIButton *scopeButton;
@property (nonatomic, strong) UIButton *addButton;
@property (nonatomic, strong) UILabel *totalCountLabel;
@property (nonatomic, strong) UILabel *valuationLabel;
@property (nonatomic, strong) UILabel *availableCountLabel;
@property (nonatomic, strong) UIStackView *attention;
@property (nonatomic, strong) UIView *catalogControls;
@property (nonatomic, strong) UISearchTextField *searchField;
@property (nonatomic, strong) UILabel *searchResultBadge;
@property (nonatomic, strong) UILabel *shelfTitle;
@property (nonatomic, strong) UILabel *branchTitle;
@property (nonatomic, strong) UILabel *branchSubtitle;
@property (nonatomic, strong) UIImageView *branchIndicator;
@property (nonatomic, strong) UIStackView *metrics;
@property (nonatomic, strong) UIStackView *counts;
@property (nonatomic, strong) UIStackView *valueRow;
@property (nonatomic, strong) UIStackView *resultsRow;
@property (nonatomic, strong) UIButton *filterButton;
@property (nonatomic, strong) UIView *searchDock;
@property (nonatomic, strong) NSLayoutConstraint *searchLeading;
@property (nonatomic, strong) UIButton *doneSearching;
@property (nonatomic, strong) NSOperationQueue *searchQueue;
@property (nonatomic, copy) NSArray<PPPharmacySearchEntry *> *searchIndex;
@property (nonatomic, copy) NSArray<PPProviderMarketItem *> *displayItems;
@property (nonatomic) NSUInteger searchRevision;
@property (nonatomic) BOOL showingSimilar;
@property (nonatomic) BOOL searchPending;
@property (nonatomic) BOOL needsBranchChoice;
@property (nonatomic) BOOL wideShelf;
@property (nonatomic, strong) UIStackView *statePanel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *stateTitle;
@property (nonatomic, strong) UILabel *stateHint;
@property (nonatomic, strong) UIButton *stateAction;
@property (nonatomic, copy) NSArray<PPMarketplaceBranch *> *officialBranches;
@property (nonatomic, copy, nullable) NSString *selectedOfficialBranchID;
@property (nonatomic, copy, nullable) NSString *loadError;
@property (nonatomic) BOOL loaded;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL writing;
@property (nonatomic) NSUInteger loadedGeneration;
@property (nonatomic, copy) NSString *loadedOwner;
@property (nonatomic, strong) NSMutableSet<NSString *> *expandedFamilies;
@end

@implementation PPPharmacyMedicinesViewController

+ (NSString *)humanizedCategoryTitle:(NSString *)rawCategory {
    NSString *clean = [rawCategory stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!clean.length) return kLang(@"Rx_Other");
    NSString *slug = clean.lowercaseString;
    if ([slug hasPrefix:@"med_"] || [slug hasPrefix:@"care_"]) {
        NSString *key = [@"Rx_Group_" stringByAppendingString:slug];
        NSString *name = [Language get:key alter:clean];
        if (name.length && ![name isEqualToString:key]) return name;
    }
    if ([@[@"care_grooming", @"care & grooming", @"grooming"] containsObject:slug]) return kLang(@"Rx_Grooming");
    if ([@[@"med_general", @"general medicine", @"medicine", @"medication"] containsObject:slug]) return kLang(@"Rx_Medicine");
    if ([@[@"supplements", @"nutrition", @"vitamins"] containsObject:slug]) return kLang(@"Pharmacy_Category_Vitamins");
    if ([@[@"flea_tick", @"flea & tick", @"parasites"] containsObject:slug]) return kLang(@"Pharmacy_Category_FleaTick");
    return [clean stringByReplacingOccurrencesOfString:@"_" withString:@" "];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.ppBackground;
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.allMedicines = @[];
    self.expandedFamilies = [NSMutableSet set];
    [self setupTableView];
    [self setupOverview];
    [self setupCatalogControls];
    [self setupStatePanel];
    for (NSString *name in @[PPProSessionTransitionWillBeginNotification, PPProSessionDidSuspendNotification, PPProSessionDidChangeActiveRuntimeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pp_inventorySessionChanged:) name:name object:nil];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(typeSizeChanged:) name:UIContentSizeCategoryDidChangeNotification object:nil];
    [self pp_reloadMedicines];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self setupNavigation];
    [self loadPharmacyCompany];
    if (self.loaded && ![self hasCurrentInventory] && self.pp_currentPartnerUID.length) [self pp_reloadMedicines];
}

- (void)typeSizeChanged:(NSNotification *)note {
    [self updateTypeLayout];
    [self updateOverview];
    [self.tableView reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect area = self.view.safeAreaLayoutGuide.layoutFrame;
    BOOL wide = area.size.width >= 900 && !UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    BOOL rtl = Language.isRTL;
    CGFloat sideWidth = wide ? 304 : 0;
    if (self.wideShelf != wide) {
        self.wideShelf = wide;
        self.searchLeading.constant = sideWidth;
        [self updateShelfVisibility];
    }
    CGFloat bottom = MIN(CGRectGetMaxY(area), CGRectGetMinY(self.searchDock.frame));
    CGFloat height = MAX(0, bottom - CGRectGetMinY(area));
    self.sidebar.hidden = !wide;
    self.sidebar.frame = CGRectMake(rtl ? CGRectGetMaxX(area)-sideWidth : area.origin.x, area.origin.y, sideWidth,
                                    MAX(0, CGRectGetMaxY(self.searchDock.frame)-area.origin.y));
    self.tableView.frame = CGRectMake(area.origin.x + (rtl ? 0 : sideWidth), area.origin.y, MAX(0, area.size.width-sideWidth), height);
    CGFloat width = wide ? sideWidth : area.size.width;
    if (width <= 0) return;
    CGSize size = [self.overview systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                            withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGRect frame = CGRectMake(0, 0, width, ceil(size.height));
    BOOL changed = !CGSizeEqualToSize(frame.size, self.overview.frame.size);
    if (wide) {
        if (self.tableView.tableHeaderView) self.tableView.tableHeaderView = nil;
        if (self.overview.superview != self.sidebar) [self.sidebar addSubview:self.overview];
        self.overview.frame = frame;
        self.sidebar.contentSize = frame.size;
    } else if (changed || self.tableView.tableHeaderView != self.overview) {
        self.overview.frame = frame;
        self.tableView.tableHeaderView = self.overview;
    }
    if (self.tableView.tableFooterView == self.statePanel) {
        CGFloat w = self.tableView.bounds.size.width;
        CGFloat h = [self.statePanel systemLayoutSizeFittingSize:CGSizeMake(w, 0) withHorizontalFittingPriority:UILayoutPriorityRequired
                                        verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
        if (!CGSizeEqualToSize(self.statePanel.frame.size, CGSizeMake(w, ceil(h)))) {
            self.statePanel.frame = CGRectMake(0, 0, w, ceil(h));
            self.tableView.tableFooterView = self.statePanel;
        }
    }
}

- (BOOL)canBecomeFirstResponder { return YES; }

- (NSArray<UIKeyCommand *> *)keyCommands {
    return @[
        [UIKeyCommand keyCommandWithInput:@"n" modifierFlags:UIKeyModifierCommand action:@selector(addMedicineTapped) discoverabilityTitle:kLang(@"Pharmacy_Add_Title")],
        [UIKeyCommand keyCommandWithInput:@"r" modifierFlags:UIKeyModifierCommand action:@selector(pp_reloadMedicines) discoverabilityTitle:kLang(@"Rx_Refresh")],
        [UIKeyCommand keyCommandWithInput:@"f" modifierFlags:UIKeyModifierCommand action:@selector(focusSearchField) discoverabilityTitle:kLang(@"PharmacyAdmin_SearchAction")],
        [UIKeyCommand keyCommandWithInput:UIKeyInputEscape modifierFlags:0 action:@selector(handleEscapeKey) discoverabilityTitle:kLang(@"Rx_Back")]
    ];
}

- (void)focusSearchField {
    if (!self.writing && !self.presentedViewController) [self.searchField becomeFirstResponder];
}

- (void)handleEscapeKey {
    if (self.searchField.isFirstResponder) [self endSearchEditing];
    else if (self.searchQuery.length) {
        self.searchField.text = @"";
        [self searchChanged];
    } else [self.navigationController popViewControllerAnimated:YES];
}

- (BOOL)pp_isOfficialCatalog {
    return PPProviderMarketplaceManager.sharedManager.isOfficialSuperAdminSession;
}

- (BOOL)hasCurrentInventory {
    return self.loaded && !self.loading && [self.loadedOwner isEqualToString:self.pp_currentPartnerUID] &&
        self.loadedGeneration == PPProSessionCoordinator.shared.sessionGeneration &&
        self.selectedOfficialBranchID.length &&
        [self.selectedOfficialBranchID isEqualToString:PPProviderMarketplaceManager.sharedManager.activeInventoryBranchID];
}

- (void)setupNavigation {
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:nil title:kLang(@"Pharmacy_Section_Title") showBack:YES];
    self.addButton = PPPharmacyButton(nil, @"plus", YES);
    self.addButton.accessibilityLabel = kLang(@"Pharmacy_Add_Title");
    self.addButton.accessibilityIdentifier = @"pro.pharmacy.add";
    self.addButton.enabled = self.hasCurrentInventory && !self.writing;
    self.addButton.hidden = self.loaded && !self.allMedicines.count;
    [self.addButton addTarget:self action:@selector(addMedicineTapped) forControlEvents:UIControlEventTouchUpInside];
    [self pp_navBarAddActionButton:self.addButton key:@"pharma_add"];
    UIButton *tools = PPPharmacyButton(nil, @"ellipsis", NO);
    tools.backgroundColor = UIColor.ppSurface;

    tools.accessibilityLabel = kLang(@"PharmacyAdmin_WorkspaceActions");
    __weak typeof(self) ws = self;
    NSMutableArray *actions = [@[
        PPPharmacyAction(kLang(@"PharmacyAdmin_SearchAction"), @"magnifyingglass", ^{ [ws focusSearchField]; }),
        PPPharmacyAction(kLang(@"Rx_Refresh"), @"arrow.clockwise", ^{ [ws pp_reloadMedicines]; })
    ] mutableCopy];
    [actions addObject:PPPharmacyAction(kLang(@"PharmacyAdmin_ChangeBranch"), @"building.2", ^{ [ws presentOfficialBranchPicker]; })];
    tools.menu = [UIMenu menuWithChildren:actions];
    tools.showsMenuAsPrimaryAction = YES;
    for (UIButton *button in @[tools,self.addButton]) {
        UIButtonConfiguration *style = button.configuration;
        style.cornerStyle = UIButtonConfigurationCornerStyleFixed;
        UIBackgroundConfiguration *background = style.background;
        background.cornerRadius = 13;
        style.background = background;
        button.configuration = style;
        PPApplyContinuousCorners(button, 13);
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [button.widthAnchor constraintEqualToConstant:44].active = YES;
        [button.heightAnchor constraintEqualToConstant:44].active = YES;
    }
    [self pp_navBarAddActionButton:tools key:@"pharma_tools"];
}

- (void)setupTableView {
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.estimatedRowHeight = 260;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.sectionHeaderTopPadding = 0;
    _tableView.sectionHeaderHeight = UITableViewAutomaticDimension;
    _tableView.estimatedSectionHeaderHeight = 52;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 12, 0);
    [_tableView registerClass:PPPharmacyMedicineCardCell.class forCellReuseIdentifier:@"PharmaCardCell"];
    [_tableView registerClass:PPProviderMarketFamilyCardCell.class forCellReuseIdentifier:@"PharmaFamilyCell"];
    [self.view addSubview:_tableView];
    UIRefreshControl *refresh = [UIRefreshControl new];
    refresh.tintColor = UIColor.ppPrimary;
    [refresh addTarget:self action:@selector(pp_reloadMedicines) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = refresh;
}

- (void)setupOverview {
    self.sidebar = [UIScrollView new];
    self.sidebar.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.sidebar];

    self.shelfTitle = PPPharmacyLabel(kLang(@"PharmacyAdmin_Medicines"), UIFontTextStyleLargeTitle, UIColor.ppTextPrimary);
    self.shelfTitle.accessibilityTraits |= UIAccessibilityTraitHeader;

    // One control conveys scope, including when the results have been filtered.
    UIButtonConfiguration *scopeStyle = UIButtonConfiguration.plainButtonConfiguration;
    scopeStyle.contentInsets = NSDirectionalEdgeInsetsZero;
    self.scopeButton = [UIButton buttonWithConfiguration:scopeStyle primaryAction:nil];
    self.scopeButton.backgroundColor = UIColor.ppSurface;
    self.scopeButton.accessibilityIdentifier = @"pro.pharmacy.branch";
    PPApplyContinuousCorners(self.scopeButton, 16);
    self.scopeButton.layer.cornerRadius = 16;
    self.branchTitle = PPPharmacyLabel(nil, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    self.branchSubtitle = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    UIImageView *building = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"building.2"]];
    building.tintColor = UIColor.ppTextSecondary;
    self.branchIndicator = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.up.chevron.down"]];
    self.branchIndicator.tintColor = UIColor.ppPrimary;
    for (UIImageView *icon in @[building, self.branchIndicator]) {
        [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    }
    UIStackView *identity = PPPharmacyStack(@[self.branchTitle, self.branchSubtitle], 1, NO);
    UIStackView *branchRow = PPPharmacyStack(@[building, identity, self.branchIndicator], 12, YES);
    branchRow.userInteractionEnabled = NO;
    branchRow.accessibilityElementsHidden = YES;
    PPPharmacyEmbed(self.scopeButton, branchRow, 16, 11);
    [self.scopeButton.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
    [self.scopeButton addTarget:self action:@selector(presentOfficialBranchPicker) forControlEvents:UIControlEventTouchUpInside];
    self.scopeButton.configurationUpdateHandler = ^(UIButton *sender) {
        sender.backgroundColor = sender.highlighted ? [UIColor.ppPrimary colorWithAlphaComponent:0.09] : UIColor.ppSurface;
    };

    self.totalCountLabel = PPPharmacyLabel(@"—", UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    self.availableCountLabel = PPPharmacyLabel(@"—", UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    self.valuationLabel = PPPharmacyLabel(@"—", UIFontTextStyleTitle3, UIColor.ppTextPrimary);
    UIStackView *total = PPPharmacyStack(@[self.totalCountLabel, PPPharmacyLabel(kLang(@"Rx_ItemCount"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)], 1, NO);
    UIStackView *inStock = PPPharmacyStack(@[self.availableCountLabel, PPPharmacyLabel(kLang(@"PharmacyAdmin_WithStock"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)], 1, NO);
    self.counts = PPPharmacyStack(@[total, inStock], 12, YES);
    self.counts.alignment = UIStackViewAlignmentTop;
    self.valueRow = PPPharmacyStack(@[PPPharmacyLabel(kLang(@"Rx_Value"), UIFontTextStyleFootnote, UIColor.ppTextSecondary), self.valuationLabel], 8, YES);
    [self.valuationLabel setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [self.valuationLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    self.metrics = PPPharmacyStack(@[self.counts, PPPharmacyDivider(), self.valueRow], 10, NO);
    self.attention = PPPharmacyStack(@[], 4, NO);
    self.overview = PPPharmacyStack(@[self.shelfTitle, self.scopeButton, self.metrics, self.attention], 16, NO);
    self.overview.layoutMarginsRelativeArrangement = YES;
    self.overview.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(14, 20, 8, 20);
}

- (void)setupCatalogControls {
    self.searchQueue = [NSOperationQueue new];
    self.searchQueue.maxConcurrentOperationCount = 1;
    self.searchQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    self.searchField = [UISearchTextField new];
    self.searchField.accessibilityIdentifier = @"pro.pharmacy.search";
    self.searchField.accessibilityLabel = kLang(@"PharmacyAdmin_SearchAction");
    self.searchField.accessibilityHint = kLang(@"Rx_SearchHint");
    self.searchField.clearButtonMode = UITextFieldViewModeAlways;
    self.searchField.delegate = self;
    self.searchField.returnKeyType = UIReturnKeySearch;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchField.smartDashesType = UITextSmartDashesTypeNo;
    self.searchField.adjustsFontForContentSizeCategory = YES;
    self.searchField.textAlignment = Language.alignmentForCurrentLanguage;
    self.searchField.tintColor = UIColor.ppPrimary;
    self.searchField.textColor = UIColor.ppTextPrimary;
    [self.searchField.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    [self.searchField setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [self.searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];

    self.doneSearching = PPPharmacyButton(kLang(@"Done"), nil, NO);
    self.doneSearching.hidden = YES;
    [self.doneSearching addTarget:self action:@selector(endSearchEditing) forControlEvents:UIControlEventTouchUpInside];
    [self.doneSearching setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    self.searchDock = [UIView new];
    self.searchDock.backgroundColor = UIColor.ppBackground;
    self.searchDock.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.searchDock];
    UIStackView *tools = PPPharmacyStack(@[self.searchField, self.doneSearching], 6, YES);
    PPPharmacyEmbed(self.searchDock, tools, 16, 8);
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    self.searchLeading = [self.searchDock.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor];
    [NSLayoutConstraint activateConstraints:@[
        self.searchLeading,
        [self.searchDock.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.searchDock.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor]
    ]];

    self.filterButton = PPPharmacyButton(nil, @"line.3.horizontal.decrease.circle", NO);
    [self.filterButton setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    self.filterButton.showsMenuAsPrimaryAction = YES;
    self.filterButton.accessibilityIdentifier = @"pro.pharmacy.filter";
    self.filterButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    self.searchResultBadge = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    self.searchResultBadge.accessibilityIdentifier = @"pro.pharmacy.results";
    self.searchResultBadge.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.searchResultBadge setContentCompressionResistancePriority:UILayoutPriorityDefaultLow + 1 forAxis:UILayoutConstraintAxisHorizontal];
    self.resultsRow = PPPharmacyStack(@[self.filterButton, self.searchResultBadge], 10, YES);
    self.catalogControls = [UIView new];
    self.catalogControls.backgroundColor = UIColor.ppBackground;
    PPPharmacyEmbed(self.catalogControls, self.resultsRow, 20, 4);
    [self updateTypeLayout];
}

- (void)updateTypeLayout {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    self.counts.axis = self.valueRow.axis = self.resultsRow.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.counts.alignment = large ? UIStackViewAlignmentFill : UIStackViewAlignmentTop;
    self.counts.distribution = large ? UIStackViewDistributionFill : UIStackViewDistributionFillEqually;
    self.valueRow.alignment = self.resultsRow.alignment = large ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.resultsRow.spacing = large ? 2 : 10;
    self.searchResultBadge.textAlignment = large ? Language.alignmentForCurrentLanguage : (Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight);
    self.searchField.font = PPPharmacyFont(UIFontTextStyleBody);
    self.searchField.placeholder = large ? kLang(@"Rx_ShortSearch") : kLang(@"PharmacyAdmin_Search");
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return self.allMedicines.count ? self.catalogControls : nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return self.allMedicines.count ? UITableViewAutomaticDimension : CGFLOAT_MIN;
}

- (void)updateShelfVisibility {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    BOOL wide = self.view.safeAreaLayoutGuide.layoutFrame.size.width >= 900 && !large;
    BOOL focused = !wide && (self.searchField.isFirstResponder || self.searchQuery.length);
    self.shelfTitle.hidden = focused;
    self.metrics.hidden = focused || !self.loaded || !self.allMedicines.count;
    self.attention.hidden = self.metrics.hidden;
    self.doneSearching.hidden = !self.searchField.isFirstResponder;
    [self.view setNeedsLayout];
}

- (void)setupStatePanel {
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    self.stateTitle = PPPharmacyLabel(nil, UIFontTextStyleTitle3, UIColor.ppTextPrimary);
    self.stateHint = PPPharmacyLabel(nil, UIFontTextStyleBody, UIColor.ppTextSecondary);
    self.stateTitle.textAlignment = self.stateHint.textAlignment = NSTextAlignmentCenter;
    self.stateAction = PPPharmacyButton(nil, nil, YES);
    [self.stateAction addTarget:self action:@selector(handleStateAction) forControlEvents:UIControlEventTouchUpInside];
    self.statePanel = PPPharmacyStack(@[self.spinner, self.stateTitle, self.stateHint, self.stateAction], 10, NO);
    self.statePanel.alignment = UIStackViewAlignmentCenter;
    self.statePanel.layoutMarginsRelativeArrangement = YES;
    self.statePanel.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(38, 24, 28, 24);
}

- (void)handleStateAction {
    if (self.writing || self.loading || self.searchPending) return;
    if (self.needsBranchChoice) { [self presentOfficialBranchPicker]; return; }
    if (self.loadError.length || !self.hasCurrentInventory) { [self pp_reloadMedicines]; return; }
    if (!self.allMedicines.count) { [self addMedicineTapped]; return; }
    self.searchField.text = @"";
    self.searchQuery = @"";
    [self selectLens:PPPharmacyFilterLensAll category:nil];
}

- (void)updateState {
    self.addButton.enabled = self.hasCurrentInventory && !self.writing;
    NSString *number = PPPharmacyNumber(self.filteredMedicines.count);
    self.searchResultBadge.text = self.showingSimilar ? [NSString stringWithFormat:kLang(@"Rx_SimilarResults"), number] :
        [NSString stringWithFormat:kLang(@"Rx_ResultCount"), number];
    self.searchResultBadge.textColor = self.showingSimilar ? UIColor.ppTextPrimary : UIColor.ppTextSecondary;
    self.searchField.enabled = self.pp_currentPartnerUID.length && !self.writing;
    self.stateAction.enabled = !self.searchPending && !self.loading && !self.writing;
    [self updateShelfVisibility];
    BOOL empty = self.allMedicines.count == 0;
    // The empty state already offers the primary add action.
    self.addButton.hidden = self.loaded && empty;
    if (self.filteredMedicines.count) {
        [self.spinner stopAnimating];
        self.tableView.tableFooterView = nil;
    } else {
        NSString *action = nil;
        if (self.loading) {
            [self.spinner startAnimating];
            self.stateTitle.text = kLang(@"PharmacyAdmin_Loading");
            self.stateHint.text = @"";
        } else if (self.needsBranchChoice) {
            self.stateTitle.text = kLang(@"Rx_BranchGone");
            self.stateHint.text = kLang(@"Rx_BranchMessage");
            action = kLang(@"PharmacyAdmin_ChooseBranch");
        } else if (!self.loaded) {
            self.stateTitle.text = kLang(@"PharmacyAdmin_LoadFailed");
            self.stateHint.text = self.loadError ?: kLang(@"Rx_ScopeChanged");
            action = kLang(@"PharmacyAdmin_Retry");
        } else if (empty) {
            self.stateTitle.text = kLang(@"Rx_EmptyShelf");
            self.stateHint.text = kLang(@"Rx_Empty");
            action = kLang(@"Pharmacy_Add_Title");
        } else {
            self.stateTitle.text = kLang(@"PharmacyAdmin_NoResults");
            self.stateHint.text = kLang(@"PharmacyAdmin_NoResultsHint");
            action = kLang(@"PharmacyAdmin_ClearFilters");
        }
        if (!self.loading) [self.spinner stopAnimating];
        self.stateHint.hidden = !self.stateHint.text.length;
        self.stateAction.hidden = !action;
        UIButtonConfiguration *config = self.stateAction.configuration;
        config.title = action;
        self.stateAction.configuration = config;
        self.tableView.tableFooterView = self.statePanel;
    }
    [self.view setNeedsLayout];
}

- (void)loadPharmacyCompany {
    NSUInteger generation = ++self.companyLoadGeneration;
    NSString *uid = self.pp_currentPartnerUID;
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!uid.length || !db || self.pp_isOfficialCatalog) return;
    FIRDocumentReference *ref = [[db collectionWithPath:@"providerProfiles"]
        documentWithPath:[uid stringByAppendingString:@"_pharmacy"]];
    __weak typeof(self) weakSelf = self;
    [ref getDocumentWithCompletion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            NSDictionary *data = snapshot.data;
            if (!self || generation != self.companyLoadGeneration ||
                ![uid isEqualToString:self.pp_currentPartnerUID] || error ||
                ![data[@"userId"] isEqual:uid] || ![data[@"providerType"] isEqual:@"pharmacy"]) return;
            PPProviderProfile *profile = [PPProviderProfile profileFromDictionary:data documentID:snapshot.documentID];
            self.pharmacyCompanyName = profile.companyName;
            self.pharmacyCompanyLogo = nil;
            [self updateOverview];
            NSURL *url = [NSURL URLWithString:profile.companyLogoURL ?: @""];
            if (![url.scheme.lowercaseString isEqual:@"https"]) return;
            [SDWebImageManager.sharedManager loadImageWithURL:url options:0 progress:nil
                completed:^(UIImage *image, NSData *bytes, NSError *issue, SDImageCacheType cache, BOOL finished, NSURL *imageURL) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    typeof(self) self = weakSelf;
                    if (!self || !finished || !image || generation != self.companyLoadGeneration ||
                        ![uid isEqualToString:self.pp_currentPartnerUID]) return;
                    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34, 34)];
                    self.pharmacyCompanyLogo = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,34,34) cornerRadius:10] addClip];
                        CGFloat scale = 34 / MIN(image.size.width, image.size.height);
                        CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
                        [image drawInRect:CGRectMake((34-size.width)/2,(34-size.height)/2,size.width,size.height)];
                    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
                    [self updateOverview];
                });
            }];
        });
    }];
}

- (void)updateOverview {
    NSInteger available = 0, low = 0;
    double value = 0;
    for (PPVetMedicineModel *item in self.allMedicines) {
        if (PPPharmacyInStock(item)) available++;
        if (PPPharmacyRunningLow(item)) low++;
        value += item.price * MAX(0, item.stockQuantity);
    }
    NSInteger missing = self.allMedicines.count - available;
    self.totalCountLabel.text = self.loaded ? PPPharmacyNumber(self.allMedicines.count) : @"—";
    self.availableCountLabel.text = self.loaded ? PPPharmacyNumber(available) : @"—";
    PPMarketplaceBranch *selected = nil;
    for (PPMarketplaceBranch *branch in self.officialBranches) {
        if ([branch.branchID isEqualToString:self.selectedOfficialBranchID]) { selected = branch; break; }
    }
    NSString *currency = selected.currency.length ? selected.currency : self.allMedicines.firstObject.currency;
    self.valuationLabel.text = self.loaded ? PPPharmacyMoney(value, currency) : @"—";
    NSString *context = PPRxBranchContext(selected);
    self.branchTitle.text = selected.displayName.length ? selected.displayName : kLang(@"PharmacyAdmin_ChooseBranch");
    self.branchSubtitle.text = self.loading ? kLang(@"Rx_LoadingBranch") :
        (context.length ? context : kLang(@"PharmacyAdmin_SelectedBranch"));
    self.scopeButton.enabled = !self.writing && !self.loading && self.pp_currentPartnerUID.length;
    self.branchIndicator.hidden = !self.scopeButton.enabled;
    self.scopeButton.accessibilityLabel = kLang(@"PharmacyAdmin_ChangeBranch");
    self.scopeButton.accessibilityValue = [@[self.branchTitle.text ?: @"", self.branchSubtitle.text ?: @""] componentsJoinedByString:@", "];
    self.scopeButton.accessibilityHint = kLang(@"Rx_BranchMessage");
    for (UIView *v in self.attention.arrangedSubviews) [v removeFromSuperview];
    self.attention.hidden = !self.loaded || !self.allMedicines.count;
    if (low || missing) {
        [self.attention addArrangedSubview:PPPharmacyLabel(kLang(@"PharmacyAdmin_Replenishment"), UIFontTextStyleHeadline, UIColor.ppTextPrimary)];
        for (NSNumber *option in @[@(PPPharmacyFilterLensLowStock), @(PPPharmacyFilterLensUnavailable)]) {
            BOOL isLow = option.integerValue == PPPharmacyFilterLensLowStock;
            if ((isLow ? low : missing) == 0) continue;
            NSString *title = [NSString stringWithFormat:@"%@  %@", PPPharmacyNumber(isLow ? low : missing),
                               isLow ? kLang(@"PharmacyAdmin_RunningLow") : kLang(@"PharmacyAdmin_Unavailable")];
            UIButton *button = PPPharmacyButton(title, isLow ? @"exclamationmark.triangle" : @"shippingbox", NO);
            button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
            button.tag = option.integerValue;
            [button addTarget:self action:@selector(shortageTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self.attention addArrangedSubview:button];
        }
        [self.attention addArrangedSubview:PPPharmacyLabel(kLang(@"PharmacyAdmin_LowThreshold"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)];
    } else {
        [self.attention addArrangedSubview:PPPharmacyLabel(kLang(@"PharmacyAdmin_NoShortages"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)];
    }
    // All lenses fit one menu in either direction, including large Arabic type.
    NSArray<NSString *> *labels = @[kLang(@"PharmacyAdmin_All"), kLang(@"PharmacyAdmin_RunningLow"),
        kLang(@"PharmacyAdmin_WithStock"), kLang(@"PharmacyAdmin_Unavailable")];
    NSArray<NSNumber *> *counts = @[@(self.allMedicines.count), @(low), @(available), @(missing)];
    __weak typeof(self) ws = self;
    NSUInteger generation = self.inventoryRequestGeneration;
    NSMutableArray<UIMenuElement *> *stock = [NSMutableArray array];
    for (NSNumber *choice in @[@(PPPharmacyFilterLensAll), @(PPPharmacyFilterLensLowStock),
                                @(PPPharmacyFilterLensUnavailable), @(PPPharmacyFilterLensAvailable)]) {
        PPPharmacyFilterLens lens = choice.integerValue;
        UIAction *action = [UIAction actionWithTitle:labels[lens] image:nil identifier:nil handler:^(__unused UIAction *sender) {
            if (ws.inventoryRequestGeneration == generation && ws.hasCurrentInventory && !ws.writing) [ws selectLens:lens category:nil];
        }];
        action.subtitle = PPPharmacyNumber(counts[lens].integerValue);
        action.state = self.currentLens == lens ? UIMenuElementStateOn : UIMenuElementStateOff;
        [stock addObject:action];
    }
    NSMutableSet<NSString *> *categories = [NSMutableSet set];
    for (PPVetMedicineModel *item in self.allMedicines) {
        NSString *category = item.catalogCategoryID.length ? item.catalogCategoryID : item.category;
        if (category.length) [categories addObject:category];
    }
    if (self.selectedCategoryName.length) [categories addObject:self.selectedCategoryName];
    if (categories.count) {
        NSMutableArray *choices = [NSMutableArray array];
        for (NSString *category in [categories.allObjects sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
            UIAction *choice = [UIAction actionWithTitle:[self.class humanizedCategoryTitle:category] image:nil identifier:nil handler:^(__unused UIAction *sender) {
                if (ws.inventoryRequestGeneration == generation && ws.hasCurrentInventory && !ws.writing)
                    [ws selectLens:PPPharmacyFilterLensCategory category:category];
            }];
            if ([category isEqualToString:self.selectedCategoryName]) choice.state = UIMenuElementStateOn;
            [choices addObject:choice];
        }
        [stock addObject:[UIMenu menuWithTitle:kLang(@"Rx_CategoryFilter") children:choices]];
    }
    UIButtonConfiguration *filter = self.filterButton.configuration;
    filter.title = self.currentLens == PPPharmacyFilterLensCategory ?
        [self.class humanizedCategoryTitle:self.selectedCategoryName] : labels[self.currentLens];
    filter.contentInsets = NSDirectionalEdgeInsetsMake(6, 0, 6, 4);
    filter.baseForegroundColor = self.currentLens == PPPharmacyFilterLensAll ? UIColor.ppTextPrimary : UIColor.ppPrimary;
    self.filterButton.configuration = filter;
    self.filterButton.accessibilityHint = kLang(@"Rx_FilterHint");
    self.filterButton.menu = [UIMenu menuWithChildren:stock];
    [self updateShelfVisibility];
}

- (void)selectLens:(PPPharmacyFilterLens)lens category:(NSString *)category {
    self.currentLens = lens;
    self.selectedCategoryName = category;
    [self updateOverview];
    [self applyFilter];
}

- (void)shortageTapped:(UIButton *)sender {
    self.searchField.text = self.searchQuery = @"";
    [self selectLens:sender.tag category:nil];
    if (self.medicineGroups.count) {
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                              atScrollPosition:UITableViewScrollPositionTop animated:!UIAccessibilityIsReduceMotionEnabled()];
    }
}

- (void)showLoadError:(NSString *)message {
    [self.tableView.refreshControl endRefreshing];
    self.loading = NO;
    self.loaded = NO;
    self.loadError = message;
    [self updateOverview];
    [self applyFilter];
}


- (NSString *)pp_currentPartnerUID {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (session.isTransitionInProgress || session.isSuspendedOrLocked) return @"";
    return session.activeUID ?: @"";
}

- (void)pp_inventorySessionChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.inventoryRequestGeneration++;
        self.companyLoadGeneration++;
        self.pharmacyCompanyName = nil;
        self.pharmacyCompanyLogo = nil;
        // Do not retain another account's editor, stock sheet, lots, or search state.
        UINavigationController *navigation = self.navigationController;
        UIViewController *top = navigation.topViewController;
        BOOL pharmacyRoute = [navigation.viewControllers containsObject:self] &&
            (top == self || [top isKindOfClass:PPPharmacyMedicineDetailViewController.class] ||
             [top isKindOfClass:PPPharmacyMedicineEditorViewController.class]);
        if (pharmacyRoute) {
            [top.view endEditing:YES];
            if (top.presentedViewController) [top dismissViewControllerAnimated:NO completion:nil];
            if (top != self) [navigation popToViewController:self animated:NO];
        }
        if (self.writing) [PPHUD dismiss];
        self.tableView.userInteractionEnabled = YES;
        self.loaded = self.loading = self.writing = NO;
        self.loadedOwner = nil;
        [self replaceShelf:@[]];
        self.needsBranchChoice = NO;
        self.officialBranches = @[];
        self.selectedOfficialBranchID = nil;
        self.selectedCategoryName = nil;
        self.currentLens = PPPharmacyFilterLensAll;
        self.searchField.text = self.searchQuery = @"";
        [self.expandedFamilies removeAllObjects];
        [self showLoadError:kLang(@"Rx_ScopeChanged")];
        if ([note.name isEqualToString:PPProSessionDidChangeActiveRuntimeNotification] && self.pp_currentPartnerUID.length) {
            if (self.navigationController.topViewController == self) [self setupNavigation];
            [self loadPharmacyCompany];
            [self pp_reloadMedicines];
        }
    });
}

- (void)pp_reloadMedicines {
    if (self.writing) { [self.tableView.refreshControl endRefreshing]; return; }
    NSString *uid = self.pp_currentPartnerUID;
    NSUInteger requestGeneration = ++self.inventoryRequestGeneration;
    NSUInteger sessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    self.loaded = NO;
    self.loading = YES;
    self.loadError = nil;
    self.needsBranchChoice = NO;
    [self replaceShelf:@[]];
    [self updateOverview];
    [self applyFilter];
    if (!uid.length) { [self showLoadError:kLang(@"Rx_ScopeChanged")]; return; }


    __weak typeof(self) weakSelf = self;
    [[PPProviderMarketplaceManager sharedManager] listMarketplaceBranchesWithCompletion:^(NSArray<PPMarketplaceBranch *> * _Nullable branches, NSError * _Nullable branchError) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.inventoryRequestGeneration != requestGeneration ||
                sessionGeneration != PPProSessionCoordinator.shared.sessionGeneration ||
                ![[self pp_currentPartnerUID] isEqualToString:uid]) return;
            if (branchError || branches.count == 0) {
                self.officialBranches = @[];
                [self showLoadError:branchError.localizedDescription ?: kLang(@"Rx_NoBranch")];
                return;
            }
            self.officialBranches = [branches filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(PPMarketplaceBranch *b, NSDictionary *bindings) {
                return b.active && !b.deletedBranch && b.branchID.length;
            }]];
            PPMarketplaceBranch *selected = nil;
            for (PPMarketplaceBranch *b in self.officialBranches) {
                if (b.active && [b.branchID isEqualToString:self.selectedOfficialBranchID]) { selected = b; break; }
            }
            // Never silently retarget a user-selected branch when it disappears.
            if (!selected && self.selectedOfficialBranchID.length) {
                self.needsBranchChoice = self.officialBranches.count > 0;
                [self showLoadError:kLang(@"Rx_NoBranch")];
                return;
            }
            if (!selected) {
                for (PPMarketplaceBranch *b in self.officialBranches) {
                    if (b.active && b.defaultBranch) { selected = b; break; }
                }
            }
            if (!selected) {
                for (PPMarketplaceBranch *b in self.officialBranches) {
                    if (b.active) { selected = b; break; }
                }
            }
            if (!selected.branchID.length) {
                [self showLoadError:kLang(@"Rx_NoBranch")];
                return;
            }
            self.selectedOfficialBranchID = selected.branchID;
            PPProviderMarketplaceManager.sharedManager.activeInventoryBranchID = selected.branchID;
            [self updateOverview];
            [self pp_fetchMedicinesForUID:uid branchID:selected.branchID requestGeneration:requestGeneration sessionGeneration:sessionGeneration];
        });
    }];
}

- (void)pp_fetchMedicinesForUID:(NSString *)uid
                       branchID:(NSString * _Nullable)branchID
              requestGeneration:(NSUInteger)requestGeneration
              sessionGeneration:(NSUInteger)sessionGeneration {
    __weak typeof(self) weakSelf = self;
    [[PPVetManager sharedManager] fetchMedicinesForUserID:uid branchID:branchID completion:^(NSArray<PPVetMedicineModel *> * _Nullable medicines, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.inventoryRequestGeneration != requestGeneration ||
                sessionGeneration != PPProSessionCoordinator.shared.sessionGeneration ||
                ![[self pp_currentPartnerUID] isEqualToString:uid]) return;
            [self.tableView.refreshControl endRefreshing];
            if (error || (branchID.length && ![branchID isEqualToString:PPProviderMarketplaceManager.sharedManager.activeInventoryBranchID])) {
                [self showLoadError:error.localizedDescription ?: kLang(@"Rx_ScopeChanged")];
                return;
            }
            self.loading = NO;
            self.loaded = YES;
            self.loadedOwner = uid;
            self.loadedGeneration = sessionGeneration;
            [self replaceShelf:[(medicines ?: @[]) sortedArrayUsingComparator:^NSComparisonResult(PPVetMedicineModel *a, PPVetMedicineModel *b) {
                return [PPSafeString(a.title) localizedCaseInsensitiveCompare:PPSafeString(b.title)];
            }]];
            [self updateOverview];
            [self applyFilter];
        });
    }];
}

- (void)presentOfficialBranchPicker {
    if (self.writing || self.loading || self.presentedViewController || !self.pp_currentPartnerUID.length) return;
    if (!self.officialBranches.count) { [self pp_reloadMedicines]; return; }
    [self endSearchEditing];
    NSUInteger generation = self.inventoryRequestGeneration;
    NSUInteger session = PPProSessionCoordinator.shared.sessionGeneration;
    NSString *uid = self.pp_currentPartnerUID;
    PPPharmacyBranchPicker *picker = [[PPPharmacyBranchPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.branches = self.officialBranches;
    picker.chosenID = self.selectedOfficialBranchID;
    __weak typeof(self) ws = self;
    picker.choose = ^(NSString *identifier) {
        __strong typeof(ws) self = ws;
        if (!self || generation != self.inventoryRequestGeneration || self.writing || self.loading ||
            session != PPProSessionCoordinator.shared.sessionGeneration || ![uid isEqualToString:self.pp_currentPartnerUID]) return;
        if ([identifier isEqualToString:self.selectedOfficialBranchID]) {
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.scopeButton);
            return;
        }
        for (PPMarketplaceBranch *branch in self.officialBranches) {
            if (!branch.active || branch.deletedBranch || !identifier.length || ![branch.branchID isEqualToString:identifier]) continue;
            self.selectedOfficialBranchID = identifier;
            [self.expandedFamilies removeAllObjects];
            self.currentLens = PPPharmacyFilterLensAll;
            self.selectedCategoryName = nil;
            // Keep the search text for branch comparisons. Revalidate the choice
            // with the current branch list before changing the shared write scope.
            [self pp_reloadMedicines];
            [self.tableView setContentOffset:CGPointZero animated:NO];
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.scopeButton);
            break;
        }
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.view.tintColor = UIColor.ppPrimary;
    nav.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    sheet.detents = large || picker.branches.count > 5 ? @[UISheetPresentationControllerDetent.largeDetent] :
        @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.prefersGrabberVisible = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)replaceShelf:(NSArray<PPVetMedicineModel *> *)medicines {
    [self.searchQueue cancelAllOperations];
    self.searchRevision++;
    self.searchPending = NO;
    self.showingSimilar = NO;
    self.allMedicines = medicines;
    NSMutableArray *index = [NSMutableArray arrayWithCapacity:medicines.count];
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:medicines.count];
    for (PPVetMedicineModel *med in medicines) {
        NSString *category = med.catalogCategoryID.length ? med.catalogCategoryID : med.category;
        PPPharmacySearchEntry *entry = [[PPPharmacySearchEntry alloc]
            initWithNames:@[med.title ?: @"", med.titleEn ?: @""]
                  details:@[med.medicineDescription ?: @"", med.medicineDescriptionEn ?: @"", med.category ?: @"",
                            med.strength ?: @"", med.dosageForm ?: @"", med.packSize ?: @"", med.variantOptionDescription ?: @"",
                            category.length ? [self.class humanizedCategoryTitle:category] : @""]
              identifiers:@[med.sku ?: @"", med.barcode ?: @"", med.batchNumber ?: @""]];
        [index addObject:entry];
        [items addObject:[PPProviderMarketItem fromDictionary:med.toDictionary itemID:med.medicineID]];
    }
    self.searchIndex = index.copy;
    self.displayItems = items.copy;
}

- (void)displayMatches:(NSArray<NSNumber *> *)indices similar:(BOOL)similar {
    NSMutableArray *medicines = [NSMutableArray arrayWithCapacity:indices.count];
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:indices.count];
    NSMutableDictionary *byID = [NSMutableDictionary dictionaryWithCapacity:indices.count];
    for (NSNumber *index in indices) {
        PPVetMedicineModel *med = self.allMedicines[index.unsignedIntegerValue];
        [medicines addObject:med];
        [items addObject:self.displayItems[index.unsignedIntegerValue]];
        byID[med.medicineID] = med;
    }
    self.searchPending = NO;
    self.showingSimilar = similar;
    self.filteredMedicines = medicines.copy;
    self.medicineByID = byID.copy;
    self.medicineGroups = [PPProviderMarketDisplayGroup groupedItems:items];
    for (PPProviderMarketDisplayGroup *group in self.medicineGroups) {
        if (group.familyId.length) group.isExpanded = [self.expandedFamilies containsObject:group.familyId];
    }
    [self updateState];
    [self.tableView reloadData];
    if (self.searchQuery.length || self.searchField.isFirstResponder) {
        [self.tableView setContentOffset:CGPointZero animated:NO];
        if (UIAccessibilityIsVoiceOverRunning()) {
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(announceSearchResults) object:nil];
            [self performSelector:@selector(announceSearchResults) withObject:nil afterDelay:0.45];
        }
    }
}

- (void)announceSearchResults {
    if (self.searchPending || !self.hasCurrentInventory || !self.view.window || !self.searchField.isFirstResponder) return;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
        self.filteredMedicines.count ? self.searchResultBadge.text : self.stateTitle.text);
}

- (void)applyFilter {
    [self.searchQueue cancelAllOperations];
    NSUInteger revision = ++self.searchRevision;
    NSMutableArray<NSNumber *> *scope = [NSMutableArray arrayWithCapacity:self.allMedicines.count];
    [self.allMedicines enumerateObjectsUsingBlock:^(PPVetMedicineModel *med, NSUInteger idx, BOOL *stop) {
        if (self.currentLens == PPPharmacyFilterLensLowStock && !PPPharmacyRunningLow(med)) return;
        if (self.currentLens == PPPharmacyFilterLensAvailable && !PPPharmacyInStock(med)) return;
        if (self.currentLens == PPPharmacyFilterLensUnavailable && PPPharmacyInStock(med)) return;
        if (self.currentLens == PPPharmacyFilterLensCategory && self.selectedCategoryName.length &&
            ![(med.catalogCategoryID.length ? med.catalogCategoryID : med.category) isEqualToString:self.selectedCategoryName]) return;
        [scope addObject:@(idx)];
    }];
    NSString *code = PPRxDigits(self.searchQuery ?: @"");
    if (!code.length || !scope.count) { [self displayMatches:scope similar:NO]; return; }

    self.searchPending = YES;
    self.stateAction.enabled = NO;
    self.searchResultBadge.text = kLang(@"Rx_Searching");
    NSUInteger request = self.inventoryRequestGeneration;
    NSArray<PPPharmacySearchEntry *> *entries = self.searchIndex;
    NSString *branchID = self.selectedOfficialBranchID;
    NSBlockOperation *operation = [NSBlockOperation new];
    __weak NSBlockOperation *weakOperation = operation;
    __weak typeof(self) ws = self;
    [operation addExecutionBlock:^{
        NSBlockOperation *work = weakOperation;
        if (!work || work.cancelled) return;
        NSString *phrase = PPRxFold(code);
        NSArray<NSString *> *terms = phrase.length ? [phrase componentsSeparatedByString:@" "] : @[];
        NSMutableArray<NSMutableArray<NSNumber *> *> *bins = [NSMutableArray array];
        for (NSInteger i = 0; i < PPRxMatchNone; ++i) [bins addObject:[NSMutableArray array]];
        for (NSNumber *index in scope) {
            if (work.cancelled) return;
            @autoreleasepool {
                PPRxMatch rank = [entries[index.unsignedIntegerValue] matchCode:code phrase:phrase terms:terms];
                if (rank != PPRxMatchNone) [bins[rank] addObject:index];
            }
        }
        // Exact identifiers win. Near names appear only on a literal miss.
        NSMutableArray *matches = bins[PPRxMatchCode];
        if (!matches.count) {
            for (NSInteger i = PPRxMatchName; i < PPRxMatchSimilar; ++i) [matches addObjectsFromArray:bins[i]];
        }
        BOOL similar = !matches.count && bins[PPRxMatchSimilar].count > 0;
        NSArray *ordered = similar ? bins[PPRxMatchSimilar].copy : matches.copy;
        if (work.cancelled) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(ws) self = ws;
            if (!self || self.searchRevision != revision || self.inventoryRequestGeneration != request ||
                !self.hasCurrentInventory || ![self.selectedOfficialBranchID isEqualToString:branchID]) return;
            [self displayMatches:ordered similar:similar];
        });
    }];
    [self.searchQueue addOperation:operation];
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    return string.length == 0 || textField.text.length - range.length + string.length <= 160;
}

- (void)searchChanged {
    if (self.searchField.markedTextRange) {
        [self.searchQueue cancelAllOperations];
        self.searchRevision++;
        self.searchPending = YES;
        return;
    }
    NSString *query = [self.searchField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if ([self.searchQuery isEqualToString:query] && !self.searchPending) return;
    self.searchQuery = query;
    [self updateShelfVisibility];
    [self applyFilter];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self updateShelfVisibility];
    [self.tableView setContentOffset:CGPointZero animated:NO];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self searchChanged];
    [self updateShelfVisibility];
}

- (void)endSearchEditing { [self.searchField resignFirstResponder]; }

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self endSearchEditing];
    return YES;
}

#pragma mark - Table View Data Source & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.medicineGroups.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PPProviderMarketDisplayGroup *group = self.medicineGroups[indexPath.row];
    if (group.isFamily) {
        PPProviderMarketFamilyCardCell *familyCell = [tableView dequeueReusableCellWithIdentifier:@"PharmaFamilyCell" forIndexPath:indexPath];
        __weak typeof(self) ws = self;
        familyCell.contentView.hidden = !self.hasCurrentInventory;
        if (familyCell.contentView.hidden) return familyCell;
        __weak PPProviderMarketFamilyCardCell *weakCell = familyCell;
        familyCell.onExpandTapped = ^{
            if (![ws.medicineGroups containsObject:group]) return;
            group.isExpanded = !group.isExpanded;
            if (group.familyId.length) {
                if (group.isExpanded) [ws.expandedFamilies addObject:group.familyId];
                else [ws.expandedFamilies removeObject:group.familyId];
            }
            [ws.tableView beginUpdates];
            [weakCell updateExpandedState];
            [ws.tableView endUpdates];
        };
        familyCell.onMemberSelected = ^(PPProviderMarketItem *item) {
            if (![ws.medicineGroups containsObject:group]) return;
            PPVetMedicineModel *medicine = ws.medicineByID[item.itemID];
            if (medicine) [ws openDetailForMedicine:medicine];
        };
        familyCell.onMemberStockTapped = ^(PPProviderMarketItem *item) {
            if (![ws.medicineGroups containsObject:group]) return;
            PPVetMedicineModel *medicine = ws.medicineByID[item.itemID];
            if (medicine) [ws openQuickStockForMedicine:medicine];
        };
        familyCell.onMemberOfferTapped = nil;
        familyCell.onStudioTapped = ^{
            if (![ws.medicineGroups containsObject:group]) return;
            PPVetMedicineModel *medicine = ws.medicineByID[group.defaultMember.itemID];
            if (!medicine || ![ws canActOn:medicine stock:NO]) return;
            PPAccessoryVariantStudioHostController *studio = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:medicine.asPetAccessory];
            studio.onSaved = ^(PetAccessory *saved) { if (!PPPharmacyAcceptVariant(medicine, saved)) return; [medicine applyVariantAccessory:saved]; [ws pp_reloadMedicines]; };
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:studio];
            nav.modalPresentationStyle = UIModalPresentationPageSheet;
            [ws presentViewController:nav animated:YES completion:nil];
        };
        [familyCell configureWithGroup:group];
        return familyCell;
    }
    PPPharmacyMedicineCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PharmaCardCell" forIndexPath:indexPath];
    PPVetMedicineModel *medicine = self.medicineByID[group.defaultMember.itemID];
    cell.contentView.hidden = !medicine.pharmacyScopeIsCurrent;
    if (cell.contentView.hidden) return cell;
    [cell configureWithMedicine:medicine width:tableView.bounds.size.width];
    __weak typeof(self) ws = self;
    cell.openRecord = ^{ [ws openDetailForMedicine:medicine]; };
    cell.openLots = ^{ [ws openLotsForMedicine:medicine]; };
    NSMutableArray *menu = [NSMutableArray arrayWithObjects:
        PPPharmacyAction(kLang(@"Rx_Details"), @"doc.text", cell.openRecord),
        PPPharmacyAction(kLang(@"Pharmacy_Edit_Title"), @"pencil", ^{ [ws editMedicine:medicine]; }), nil];
    if (!medicine.usesTrackedStock) {
        [menu addObject:PPPharmacyAction(kLang(@"Rx_Adjust"), @"shippingbox", ^{ [ws openQuickStockForMedicine:medicine]; })];
        if (!medicine.usesOfficialCatalog && medicine.stockQuantity > 0 && self.officialBranches.count > 1) {
            [menu addObject:PPPharmacyAction([Language isRTL] ? @"نقل إلى فرع آخر" : @"Transfer to another branch",
                @"arrow.left.arrow.right", ^{ [ws transferMedicine:medicine]; })];
        }
        [menu addObject:PPPharmacyAction(kLang(@"Rx_PlusOne"), @"plus", ^{ [ws quickAdjustStockForMedicine:medicine delta:1]; })];
        UIAction *minus = PPPharmacyAction(kLang(@"Rx_MinusOne"), @"minus", ^{ [ws quickAdjustStockForMedicine:medicine delta:-1]; });
        if (medicine.stockQuantity <= 0) minus.attributes = UIMenuElementAttributesDisabled;
        [menu addObject:minus];
    }
    if (!medicine.productFamilyId.length) {
        BOOL listed = medicine.isPublished && !medicine.isDisabled;
        [menu addObject:PPPharmacyAction(listed ? kLang(@"Rx_Hide") : kLang(@"Rx_Show"), listed ? @"eye.slash" : @"eye", ^{
            [ws toggleVisibilityForMedicine:medicine];
        })];
    }
    cell.moreButton.menu = [UIMenu menuWithChildren:menu];
    return cell;
}

- (BOOL)canActOn:(PPVetMedicineModel *)medicine stock:(BOOL)stock {
    return self.hasCurrentInventory && !self.writing && !self.searchPending && self.medicineByID[medicine.medicineID] == medicine
        && PPPharmacyCanOpen(self, medicine, stock);
}

- (void)performWrite:(PPVetMedicineModel *)medicine
             command:(void (^)(void (^done)(BOOL, NSString *, NSError *)))command {
    if (![self canActOn:medicine stock:NO]) return;
    self.writing = YES;
    [self endSearchEditing];
    self.searchField.enabled = NO;
    self.scopeButton.enabled = NO;
    self.addButton.enabled = NO;
    self.tableView.userInteractionEnabled = NO;
    [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:nil];
    __weak typeof(self) ws = self;
    NSUInteger generation = self.inventoryRequestGeneration;
    command(^(BOOL success, NSString *message, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(ws) self = ws;
            if (!self || generation != self.inventoryRequestGeneration) return;
            [PPHUD dismiss];
            self.writing = NO;
            self.tableView.userInteractionEnabled = YES;
            BOOL current = medicine.pharmacyScopeIsCurrent;
            [self pp_reloadMedicines];
            if (current && (!success || error)) {
                [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:message ?: error.localizedDescription ?: kLang(@"Market_LoadError")];
            }
        });
    });
}

- (void)transferMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:YES] || medicine.usesOfficialCatalog) return;
    NSUInteger generation = self.inventoryRequestGeneration;
    NSInteger revision = medicine.revision;
    __weak typeof(self) ws = self;
    [PPProviderTransferSheet presentFrom:self name:medicine.title sourceID:medicine.inventoryBranch available:medicine.stockQuantity
        branches:self.officialBranches submit:^(NSString *destination, NSInteger quantity, NSString *commandID) {
            __strong typeof(ws) self = ws;
            if (generation != self.inventoryRequestGeneration || ![self canActOn:medicine stock:YES] ||
                medicine.revision != revision || quantity <= 0 || quantity > medicine.stockQuantity) return;
            [self performWrite:medicine command:^(void (^done)(BOOL, NSString *, NSError *)) {
                [PPProviderMarketplaceManager.sharedManager transferStock:medicine.medicineID branchID:medicine.inventoryBranch
                    destination:destination quantity:quantity expectedRevision:revision commandID:commandID
                    completion:^(BOOL ok, NSString *message, NSError *error) {
                        done(ok, message, error);
                        if (ok && medicine.pharmacyScopeIsCurrent) {
                            [PPHUD showSuccess:[Language isRTL] ? @"تم نقل المخزون." : @"Stock transferred." subtitle:nil];
                        }
                    }];
            }];
        }];
}

- (void)quickAdjustStockForMedicine:(PPVetMedicineModel *)medicine delta:(NSInteger)delta {
    if (![self canActOn:medicine stock:YES] || (delta > 0 && medicine.stockQuantity == NSIntegerMax)) return;
    NSInteger quantity = MAX(0, medicine.stockQuantity + delta);
    if (quantity == medicine.stockQuantity) return;
    [self performWrite:medicine command:^(void (^done)(BOOL, NSString *, NSError *)) {
        PPPharmacySetBalance(medicine, quantity, done);
    }];
}

- (void)toggleVisibilityForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:NO] || medicine.productFamilyId.length) return;
    BOOL listed = medicine.isPublished && !medicine.isDisabled;
    __weak typeof(self) ws = self;
    [PPAlertHelper showConfirmationIn:self title:listed ? kLang(@"Rx_Hide") : kLang(@"Rx_Show")
        subtitle:medicine.title placeholder:nil confirmButton:listed ? kLang(@"Rx_Hide") : kLang(@"Rx_Show")
        cancelButton:kLang(@"Cancel") confirmBlock:^{
            [ws performWrite:medicine command:^(void (^done)(BOOL, NSString *, NSError *)) {
                PPProviderMarketplaceManager *market = PPProviderMarketplaceManager.sharedManager;
                if (medicine.usesOfficialCatalog) {
                    // Deactivating an official product would remove it from the staff catalog entirely.
                    [market updateMarketItem:medicine.medicineID
                                    fields:@{@"showInAppMarket":@(!listed), @"expectedRevision":@(medicine.revision)}
                                completion:done];
                } else if (listed) {
                    [market archiveMarketItemWithID:medicine.medicineID completion:done];
                } else {
                    [market publishMarketItemWithID:medicine.medicineID completion:done];
                }
            }];
        } cancelBlock:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searchPending || indexPath.row >= self.medicineGroups.count) return;
    PPProviderMarketDisplayGroup *group = self.medicineGroups[indexPath.row];
    PPVetMedicineModel *medicine = self.medicineByID[group.defaultMember.itemID];
    if (medicine) [self openDetailForMedicine:medicine];
}

- (void)addMedicineTapped {
    if (!self.hasCurrentInventory || self.writing) return;
    [self editMedicine:nil];
}

- (void)editMedicine:(PPVetMedicineModel *)medicine {
    if (medicine && ![self canActOn:medicine stock:NO]) return;
    [self.view endEditing:YES];
    __weak typeof(self) ws = self;
    PPPharmacyMedicineEditorViewController *editor = [[PPPharmacyMedicineEditorViewController alloc]
        initWithMedicine:medicine completion:^(PPVetMedicineModel *saved, UIImage *image) {
            [ws pp_reloadMedicines];
        }];
    [self.navigationController pushViewController:editor animated:YES];
}


- (void)openDetailForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:NO]) return;
    __weak typeof(self) weakSelf = self;
    PPPharmacyMedicineDetailViewController *detail = [[PPPharmacyMedicineDetailViewController alloc] initWithMedicine:medicine onUpdated:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self pp_reloadMedicines];
    }];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)openLotsForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:NO]) return;
    PPPharmacyLotsController *lots = [[PPPharmacyLotsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    lots.item = medicine;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:lots];
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openQuickStockForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:YES]) return;
    [PPFunc pp_playTapEffect];
    __weak typeof(self) weakSelf = self;
    PPPharmacyQuickStockSheet *sheet = [[PPPharmacyQuickStockSheet alloc] initWithMedicine:medicine onUpdated:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self pp_reloadMedicines];
    }];
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
