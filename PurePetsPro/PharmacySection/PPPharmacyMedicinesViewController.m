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
// Branch commands must round-trip as exact JSON integers.
static NSInteger const PPRxMaxUnits = 9007199254740991LL;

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

// Pharmacy labels share the editor's paper, plum and rose palette.
static UIColor *PPRxColor(NSUInteger day, NSUInteger night) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        NSUInteger rgb = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? night : day;
        return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                               blue:(rgb & 255) / 255.0 alpha:1];
    }];
}

static UIColor *PPRxDesk(void) { return PPRxColor(0xF6F1ED, 0x0E0B0C); }
static UIColor *PPRxPaper(void) { return PPRxColor(0xFFFFFF, 0x1E171B); }
static UIColor *PPRxCrown(void) { return PPRxColor(0x302028, 0x20161A); }
static UIColor *PPRxRose(void) { return PPRxColor(0xB71E4A, 0xFF8AAD); }
static UIColor *PPRxGreen(void) { return PPRxColor(0x216760, 0x82D1CA); }
static UIColor *PPRxRed(void) { return PPRxColor(0xAC2418, 0xFFAE92); }

static NSString *PPRxItemName(PPVetMedicineModel *medicine) {
    NSString *name = !Language.isRTL && medicine.titleEn.length ? medicine.titleEn : medicine.title;
    return name.length ? name : kLang(@"PharmacyAdmin_Untitled");
}

static NSString *PPRxSpeciesSummary(PPVetMedicineModel *item) {
    NSMutableArray<NSString *> *animals = [NSMutableArray array];
    for (NSString *target in item.animalTypes) {
        NSString *name = [PPVetMedicineModel localizedAnimalTarget:target];
        if (name.length) [animals addObject:name];
    }
    return item.targetsAllSpecies ? kLang(@"Rx_AllSpecies") : [animals componentsJoinedByString:Language.isRTL ? @"، " : @", "];
}

static NSString *PPRxUnitCount(NSInteger count) {
    return [NSString stringWithFormat:@"%@ %@", PPPharmacyNumber(MAX(0, count)), kLang(@"Rx_ItemsUnits")];
}

static void PPRxMargins(UIStackView *stack, CGFloat horizontal, CGFloat vertical) {
    stack.layoutMarginsRelativeArrangement = YES;
    stack.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(vertical, horizontal, vertical, horizontal);
}

static UIView *PPRxPaperGroup(NSArray<UIView *> *rows, CGFloat gap) {
    UIStackView *stack = PPPharmacyStack(rows, gap, NO);
    PPRxMargins(stack, 16, 16);
    stack.backgroundColor = PPRxPaper();
    PPApplyContinuousCorners(stack, 22);
    return stack;
}

static UIImageView *PPRxPhoto(PPVetMedicineModel *medicine, CGFloat side) {
    UIImageView *photo = [UIImageView new];
    photo.contentMode = UIViewContentModeScaleAspectFit;
    photo.backgroundColor = PPRxDesk();
    photo.tintColor = PPRxRose();
    PPApplyContinuousCorners(photo, 15);
    photo.clipsToBounds = YES;
    photo.isAccessibilityElement = NO;
    [photo.widthAnchor constraintEqualToConstant:side].active = YES;
    [photo.heightAnchor constraintEqualToConstant:side].active = YES;
    if (medicine) [photo sd_setImageWithURL:medicine.imageUrl.length ? [NSURL URLWithString:medicine.imageUrl] : nil
                           placeholderImage:[UIImage systemImageNamed:@"pills"]];
    return photo;
}

static UIView *PPRxItemHeading(PPVetMedicineModel *medicine, NSString *branch) {
    UILabel *name = PPPharmacyLabel(PPRxItemName(medicine), UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    UILabel *scope = PPPharmacyLabel(branch.length ? branch : kLang(@"PharmacyAdmin_SelectedBranch"),
                                    UIFontTextStyleSubheadline, UIColor.ppTextSecondary);
    return PPPharmacyStack(@[PPRxPhoto(medicine, 58), PPPharmacyStack(@[name, scope], 2, NO)], 12, YES);
}

// Let long values and accessibility text flow onto their own line.
static UIView *PPRxDataRow(NSString *label, NSString *value, BOOL compact) {
    UILabel *caption = PPPharmacyLabel(label, UIFontTextStyleCallout, UIColor.ppTextSecondary);
    UILabel *detail = PPPharmacyLabel(value, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    BOOL vertical = compact || value.length > 34;
    if (!vertical) detail.textAlignment = Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight;
    [caption setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    [caption setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = PPPharmacyStack(@[caption, detail], vertical ? 3 : 14, !vertical);
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = label;
    row.accessibilityValue = value;
    return row;
}

// Separate shared catalog facts from the balance of the selected branch.
@interface PPRxBranchRule : UIView
@end

@implementation PPRxBranchRule

- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
        [self.heightAnchor constraintEqualToConstant:8].active = YES;
        [self registerForTraitChanges:UITraitCollection.systemTraitsAffectingColorAppearance withAction:@selector(setNeedsDisplay)];
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    [UIColor.ppSeparator setStroke];
    UIBezierPath *line = [UIBezierPath bezierPath];
    CGFloat pattern[] = {6, 5};
    [line setLineDash:pattern count:2 phase:0];
    [line moveToPoint:CGPointMake(0, CGRectGetMidY(self.bounds))];
    [line addLineToPoint:CGPointMake(CGRectGetWidth(self.bounds), CGRectGetMidY(self.bounds))];
    [line stroke];
}

@end

static UIButton *PPPharmacyButton(NSString *title, NSString *symbol, BOOL filled) {
    UIButtonConfiguration *config = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.plainButtonConfiguration;
    config.title = title;
    config.image = symbol.length ? [UIImage systemImageNamed:symbol] : nil;
    config.imagePadding = 8;
    config.baseForegroundColor = filled ? UIColor.whiteColor : PPRxRose();
    if (filled) config.baseBackgroundColor = UIColor.ppPrimary;
    config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    config.background.cornerRadius = filled ? 17 : 13;
    config.contentInsets = NSDirectionalEdgeInsetsMake(filled ? 12 : 7, 10, filled ? 12 : 7, 10);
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
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:(filled ? 54 : 44)];
    NSLayoutConstraint *width = [button.widthAnchor constraintGreaterThanOrEqualToConstant:44];
    height.priority = width.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[height, width]];
    return button;
}

static UIButton *PPRxHeaderButton(NSString *title, NSString *symbol) {
    UIButton *button = PPPharmacyButton(nil, symbol, NO);
    UIButtonConfiguration *config = button.configuration;
    config.baseForegroundColor = UIColor.whiteColor;
    config.contentInsets = NSDirectionalEdgeInsetsZero;
    button.configuration = config;
    button.accessibilityLabel = title;
    button.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.10];
    PPApplyContinuousCorners(button, 22);
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    return button;
}

static UIColor *PPRxAddTint(void) {
    return [UIColor colorWithRed:0.78 green:0.12 blue:0.30 alpha:1];
}

// Match the inventory header in SwiftUI. Use dynamic UIColors so the border
// and background also follow appearance changes while a shelf is open.
static void PPRxStyleShelfButton(UIButton *button, BOOL primary, UIImageSymbolWeight weight) {
    UIButtonConfiguration *config = button.configuration;
    config.contentInsets = NSDirectionalEdgeInsetsZero;
    config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:weight];
    config.baseForegroundColor = primary ? UIColor.whiteColor : UIColor.ppTextPrimary;
    config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    config.background.cornerRadius = 13;
    config.background.backgroundColor = primary ? PPRxAddTint() : UIColor.clearColor;
    config.background.strokeWidth = 0;
    button.configuration = config;
    button.backgroundColor = UIColor.clearColor;
    PPApplyContinuousCorners(button, 13);
}

static UIView *PPRxHeader(UIViewController *owner, UIView *identity, UIButton *tools, UIButton *add) {
    UIButton *back = PPRxHeaderButton(kLang(@"Rx_Back"), @"chevron.backward");
    [back addTarget:owner action:@selector(onBack) forControlEvents:UIControlEventTouchUpInside];
    UIView *header = [UIView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    BOOL shelf = add != nil;
    header.backgroundColor = PPRxCrown();
    [owner.view addSubview:header];
    UIStackView *bar = PPPharmacyStack(@[back, identity, tools], shelf ? 8 : 12, YES);
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:bar];
    UILayoutGuide *safe = owner.view.safeAreaLayoutGuide;
    NSLayoutConstraint *leading = [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16];
    NSLayoutConstraint *trailing = [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16];
    if (shelf) {
        PPRxStyleShelfButton(back, NO, UIImageSymbolWeightBold);
        PPRxStyleShelfButton(tools, NO, UIImageSymbolWeightSemibold);
        PPRxStyleShelfButton(add, YES, UIImageSymbolWeightSemibold);
        [bar addArrangedSubview:add];
        void (^applyLayout)(UIView *) = ^(UIView *view) {
            UITraitCollection *traits = view.traitCollection;
            BOOL regular = traits.horizontalSizeClass == UIUserInterfaceSizeClassRegular;
            view.backgroundColor = UIColor.systemBackgroundColor;
            leading.constant = regular ? 24 : 16;
            trailing.constant = -leading.constant;
        };
        applyLayout(header);
        [header registerForTraitChanges:@[UITraitHorizontalSizeClass.class, UITraitPreferredContentSizeCategory.class]
                           withHandler:^(UIView *view, UITraitCollection *previous) { applyLayout(view); }];
    }
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:owner.view.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:owner.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:owner.view.trailingAnchor],
        leading, trailing,
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:(shelf ? 8 : 6)],
        [bar.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:(shelf ? -8 : -10)]
    ]];
    return header;
}

static UIScrollView *PPRxSheetContent(UIView *view, UIStackView *stack, UIButton *primary) {
    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.translatesAutoresizingMaskIntoConstraints = primary.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:scroll];
    [view addSubview:primary];
    PPPharmacyEmbed(scroll, stack, 18, 20);
    UILayoutGuide *safe = view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36],
        [primary.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:8],
        [primary.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [primary.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [primary.bottomAnchor constraintEqualToAnchor:view.keyboardLayoutGuide.topAnchor constant:-8]
    ]];
    return scroll;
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
        [medicine.userId isEqualToString:result.ownerID] && [medicine.inventoryBranch isEqualToString:result.branchID];
}


static void PPPharmacySetBalance(PPVetMedicineModel *item, NSInteger quantity,
                                  void (^completion)(BOOL, NSString *, NSError *)) {
    if (!item.pharmacyScopeIsCurrent || item.usesTrackedStock || quantity < 0 || quantity > PPRxMaxUnits) {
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
@property (nonatomic, strong) UILabel *changeLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIStackView *comparison;
@property (nonatomic, strong) UILabel *directionLabel;
@property (nonatomic, strong) UIStackView *destinations;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UITextField *directInputField;
@property (nonatomic, strong) UIButton *increase;
@property (nonatomic, strong) NSMutableArray<UIButton *> *stepButtons;
@property (nonatomic, strong) UIButton *decrease;
@property (nonatomic, strong) UIButton *confirmButton;
@property (nonatomic, copy) NSString *branchDisplayName;
@property (nonatomic, copy) NSArray<PPMarketplaceBranch *> *transferTargets;
@property (nonatomic, strong) PPMarketplaceBranch *destination;
@property (nonatomic, copy) void (^submitTransfer)(NSString *, NSInteger, NSString *);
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
            sheet.preferredCornerRadius = 30.0;
            if (self.submitTransfer || UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory)) {
                sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
            }
        }
    }
    
    [self setupUI];
    if (self.submitTransfer) {
        self.currentQuantity = 0;
        [self directInputChanged];
    } else {
        [self updateCounterDisplay];
    }
}

- (void)setupUI {
    self.view.backgroundColor = PPRxPaper();
    BOOL moving = self.submitTransfer != nil;
    BOOL compact = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UILabel *heading = PPPharmacyLabel(moving ? kLang(@"Rx_TransferBranch") : kLang(@"Rx_Adjust"),
                                     UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIButton *cancel = PPPharmacyButton(nil, @"xmark", NO);
    cancel.accessibilityLabel = kLang(@"Close");
    cancel.backgroundColor = PPRxDesk();
    PPApplyContinuousCorners(cancel, 22);
    [cancel.widthAnchor constraintEqualToConstant:44].active = YES;
    [cancel addTarget:self action:@selector(closeSheet) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *form = PPPharmacyStack(@[PPPharmacyStack(@[heading, cancel], 10, YES),
        PPRxItemHeading(self.medicine, self.branchDisplayName)], 16, NO);
    if (moving) {
        [form addArrangedSubview:PPPharmacyDivider()];
        [form addArrangedSubview:PPPharmacyLabel(kLang(@"Rx_TransferTo"), UIFontTextStyleHeadline, UIColor.ppTextPrimary)];
        self.destinations = PPPharmacyStack(@[], 3, NO);
        for (PPMarketplaceBranch *branch in self.transferTargets) {
            UIButton *option = PPPharmacyButton(branch.displayName.length ? branch.displayName : branch.branchID, @"circle", NO);
            option.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
            option.tag = self.destinations.arrangedSubviews.count;
            [option addTarget:self action:@selector(selectDestination:) forControlEvents:UIControlEventTouchUpInside];
            [self.destinations addArrangedSubview:option];
        }
        [form addArrangedSubview:self.destinations];
    }

    UILabel *original = PPPharmacyLabel(PPPharmacyNumber(self.medicine.stockQuantity), UIFontTextStyleLargeTitle, UIColor.ppTextPrimary);
    UILabel *left = PPPharmacyLabel(kLang(@"Rx_CurrentUnits"), UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    NSString *after = moving ? [NSString stringWithFormat:kLang(@"Rx_TransferLeft"), self.branchDisplayName ?: @""] : kLang(@"Rx_AfterConfirm");
    UILabel *right = PPPharmacyLabel(after, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    self.counterLabel = PPPharmacyLabel(nil, UIFontTextStyleLargeTitle, PPRxRose());
    self.counterLabel.accessibilityIdentifier = @"pro.pharmacy.proposed";
    self.changeLabel = PPPharmacyLabel(nil, UIFontTextStyleHeadline, PPRxGreen());
    UILabel *arrow = PPPharmacyLabel(compact ? @"↓" : (Language.isRTL ? @"←" : @"→"), UIFontTextStyleTitle2, UIColor.ppTextSecondary);
    arrow.isAccessibilityElement = NO;
    self.directionLabel = arrow;
    for (UILabel *label in @[left, right, original, self.counterLabel, self.changeLabel, arrow]) label.textAlignment = NSTextAlignmentCenter;
    UIStackView *current = PPPharmacyStack(@[left, original], 4, NO);
    UIStackView *proposed = PPPharmacyStack(@[right, self.counterLabel], 4, NO);
    self.comparison = PPPharmacyStack(@[current, arrow, proposed, self.changeLabel], 8, !compact);
    [current.widthAnchor constraintEqualToAnchor:proposed.widthAnchor].active = YES;
    self.comparison.backgroundColor = PPRxColor(0xFAF6F3, 0x261E21);
    PPApplyContinuousCorners(self.comparison, 17);
    PPRxMargins(self.comparison, 12, 12);
    [form addArrangedSubview:self.comparison];

    NSString *question = moving ? kLang(@"Rx_TransferQuantity") : kLang(@"Rx_NewQuantity");
    UILabel *caption = PPPharmacyLabel(question, UIFontTextStyleSubheadline, UIColor.ppTextSecondary);
    caption.textAlignment = NSTextAlignmentCenter;
    [form addArrangedSubview:caption];
    self.directInputField = [UITextField new];
    self.directInputField.keyboardType = UIKeyboardTypeNumberPad;
    self.directInputField.textAlignment = NSTextAlignmentCenter;
    self.directInputField.font = PPPharmacyFont(UIFontTextStyleLargeTitle);
    self.directInputField.adjustsFontForContentSizeCategory = YES;
    self.directInputField.textColor = UIColor.ppTextPrimary;
    self.directInputField.accessibilityLabel = question;
    self.directInputField.accessibilityIdentifier = @"pro.pharmacy.quantity";
    self.directInputField.delegate = self;
    [self.directInputField.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    [self.directInputField addTarget:self action:@selector(directInputChanged) forControlEvents:UIControlEventEditingChanged];
    self.increase = [self changeButton:1 compact:YES];
    self.decrease = [self changeButton:-1 compact:YES];
    [form addArrangedSubview:PPPharmacyStack(@[self.increase, self.directInputField, self.decrease], 10, YES)];

    if (!moving) {
        self.stepButtons = [NSMutableArray array];
        UIStackView *buttons = PPPharmacyStack(@[], 7, NO);
        NSInteger columns = compact || self.view.bounds.size.width < 360 ? 2 : 4;
        UIStackView *line = nil;
        for (NSNumber *step in @[@1, @5, @10, @50, @(-1), @(-5), @(-10), @0]) {
            if (!line || line.arrangedSubviews.count == columns) {
                line = PPPharmacyStack(@[], 7, YES);
                line.distribution = UIStackViewDistributionFillEqually;
                line.alignment = UIStackViewAlignmentFill;
                [buttons addArrangedSubview:line];
            }
            UIButton *button = [self changeButton:step.integerValue compact:NO];
            [self.stepButtons addObject:button];
            [line addArrangedSubview:button];
        }
        [form addArrangedSubview:buttons];
    }

    self.statusLabel = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    [form addArrangedSubview:self.statusLabel];
    self.confirmButton = PPPharmacyButton(moving ? kLang(@"Rx_TransferConfirm") : kLang(@"Rx_ConfirmUnits"), @"checkmark", YES);
    self.confirmButton.accessibilityIdentifier = @"pro.pharmacy.confirmQuantity";
    [self.confirmButton addTarget:self action:@selector(saveStockTapped) forControlEvents:UIControlEventTouchUpInside];
    self.scroll = PPRxSheetContent(self.view, form, self.confirmButton);
}

- (void)closeSheet {
    if (!self.modalInPresentation) [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIButton *)changeButton:(NSInteger)step compact:(BOOL)compact {
    NSString *label = step ? [NSString stringWithFormat:@"%+ld", (long)step] : kLang(@"Rx_ZeroUnits");
    UIButton *button = PPPharmacyButton(compact ? nil : label, compact ? (step > 0 ? @"plus" : @"minus") : nil, NO);
    button.tag = step;
    button.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    if (compact) {
        [button.widthAnchor constraintEqualToConstant:48].active = YES;
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
        button.accessibilityLabel = step > 0 ? kLang(@"Rx_PlusOne") : kLang(@"Rx_MinusOne");
    }
    UIButtonConfiguration *config = button.configuration;
    config.baseForegroundColor = (compact || step <= 0) ? UIColor.ppTextPrimary : PPRxRose();
    config.background.backgroundColor = (compact || step <= 0) ? PPRxDesk() : UIColor.ppSurfaceOverlay;
    config.background.cornerRadius = compact ? 24 : 12;
    config.contentInsets = NSDirectionalEdgeInsetsMake(6, 4, 6, 4);
    button.configuration = config;
    [button addTarget:self action:@selector(deltaTapped:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)selectDestination:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= self.transferTargets.count) return;
    self.destination = self.transferTargets[sender.tag];
    for (UIButton *button in self.destinations.arrangedSubviews) {
        BOOL picked = button == sender;
        UIButtonConfiguration *config = button.configuration;
        config.image = [UIImage systemImageNamed:picked ? @"checkmark.circle.fill" : @"circle"];
        config.baseForegroundColor = picked ? PPRxRose() : UIColor.ppTextPrimary;
        button.configuration = config;
        button.accessibilityTraits = UIAccessibilityTraitButton | (picked ? UIAccessibilityTraitSelected : 0);
    }
    [self directInputChanged];
}

- (void)deltaTapped:(UIButton *)sender {
    if (!sender.enabled || (sender.tag > 0 && self.currentQuantity > PPRxMaxUnits - sender.tag)) return;
    NSInteger next = sender.tag ? MAX(0, self.currentQuantity + sender.tag) : 0;
    if (self.submitTransfer && (next < 1 || next > self.medicine.stockQuantity)) return;
    [PPFunc pp_playTapEffect];
    self.currentQuantity = next;
    [self updateCounterDisplay];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, PPPharmacyNumber(next));
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITextField *field = self.directInputField;
    if (field.isFirstResponder && self.scroll.bounds.size.height > 0) {
        CGRect rect = [field convertRect:field.bounds toView:self.scroll];
        if (!CGRectContainsRect(self.scroll.bounds, rect)) [self.scroll scrollRectToVisible:rect animated:NO];
    }
}

- (void)directInputChanged {
    NSString *value = PPRxDigits(self.directInputField.text ?: @"");
    BOOL valid = value.length && [value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound;
    NSInteger units = 0;
    for (NSUInteger i = 0; valid && i < value.length; i++) {
        NSInteger digit = [value characterAtIndex:i] - '0';
        if (units > (PPRxMaxUnits - digit) / 10) { valid = NO; break; }
        units = units * 10 + digit;
    }
    if (self.submitTransfer) valid = valid && units > 0 && units <= self.medicine.stockQuantity;
    if (valid) self.currentQuantity = units;
    else if (!value.length) self.currentQuantity = 0;
    [self updateCounterDisplayOnly:valid];
}

- (void)updateCounterDisplay {
    self.directInputField.text = [NSString stringWithFormat:@"%ld", (long)self.currentQuantity];
    [self updateCounterDisplayOnly:self.currentQuantity <= PPRxMaxUnits];
}

- (void)updateCounterDisplayOnly:(BOOL)valid {
    BOOL moving = self.submitTransfer != nil;
    NSInteger current = MAX(0, self.medicine.stockQuantity);
    NSInteger after = moving ? current - self.currentQuantity : self.currentQuantity;
    NSInteger delta = after - current;
    self.confirmButton.enabled = valid && (!moving || self.destination.branchID.length > 0);
    BOOL empty = !self.directInputField.text.length;
    self.decrease.enabled = valid && self.currentQuantity > (moving ? 1 : 0);
    self.increase.enabled = (empty || valid) && self.currentQuantity < (moving ? current : PPRxMaxUnits);
    for (UIButton *button in self.stepButtons) {
        button.enabled = !button.tag || ((empty || valid) &&
            (button.tag < 0 ? self.currentQuantity > 0 : self.currentQuantity <= PPRxMaxUnits - button.tag));
    }
    self.counterLabel.text = valid ? PPPharmacyNumber(after) : @"—";
    self.changeLabel.text = delta > 0 ? [NSString stringWithFormat:@"\u2066+%@\u2069", PPPharmacyNumber(delta)] : PPPharmacyNumber(delta);
    self.changeLabel.hidden = !valid || !delta;
    BOOL stacked = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ||
        current > 9999 || after > 9999 || self.view.bounds.size.width < 350;
    self.comparison.axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.comparison.alignment = stacked ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.directionLabel.text = stacked ? @"↓" : (Language.isRTL ? @"←" : @"→");
    self.changeLabel.textColor = delta < 0 ? PPRxRed() : PPRxGreen();
    self.statusLabel.textColor = valid ? UIColor.ppTextSecondary : PPRxRed();
    if (empty && moving) {
        self.statusLabel.textColor = UIColor.ppTextSecondary;
        self.statusLabel.text = [NSString stringWithFormat:@"1–%@ %@", PPPharmacyNumber(current), kLang(@"Rx_ItemsUnits")];
    } else if (!valid) {
        self.statusLabel.text = moving ? [NSString stringWithFormat:@"%@ · 1–%@", kLang(@"Rx_TransferQuantity"), PPPharmacyNumber(current)] : kLang(@"Rx_QuantityInvalid");
    } else if (moving) {
        self.statusLabel.text = self.destination.branchID.length ? nil : kLang(@"PharmacyAdmin_ChooseBranch");
    } else {
        NSString *state = after == 0 ? kLang(@"PharmacyAdmin_Out") :
            (after <= PPPharmacyLowLimit ? kLang(@"PharmacyAdmin_RunningLow") : kLang(@"PharmacyAdmin_WithStock"));
        self.statusLabel.text = [NSString stringWithFormat:@"%@ · %@", state, kLang(@"Rx_BalanceScope")];
    }
    self.statusLabel.hidden = !self.statusLabel.text.length;
}

- (void)saveStockTapped {
    if (!self.confirmButton.enabled || !PPPharmacyCanOpen(self, self.medicine, YES)) return;
    if (self.submitTransfer) {
        PPMarketplaceBranch *target = self.destination;
        NSString *destination = target.branchID;
        NSInteger quantity = self.currentQuantity;
        if (![self.transferTargets containsObject:target] || !target.active || target.deletedBranch ||
            !destination.length || [destination isEqualToString:self.medicine.inventoryBranch] ||
            self.medicine.usesOfficialCatalog || quantity < 1 || quantity > self.medicine.stockQuantity) return;
        self.confirmButton.enabled = NO;
        self.modalInPresentation = YES;
        self.view.userInteractionEnabled = NO;
        void (^submit)(NSString *, NSInteger, NSString *) = self.submitTransfer;
        NSString *commandID = NSUUID.UUID.UUIDString;
        [self dismissViewControllerAnimated:YES completion:^{ submit(destination, quantity, commandID); }];
        return;
    }
    if (self.currentQuantity == self.medicine.stockQuantity) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    [PPFunc pp_playTapEffect];
    [self.view endEditing:YES];
    
    self.confirmButton.enabled = NO;
    self.modalInPresentation = YES;
    self.view.userInteractionEnabled = NO;
    UIButtonConfiguration *progress = self.confirmButton.configuration;
    progress.showsActivityIndicator = YES;
    self.confirmButton.configuration = progress;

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
            UIButtonConfiguration *result = self.confirmButton.configuration;
            result.showsActivityIndicator = NO;
            self.confirmButton.configuration = result;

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

static BOOL PPRxCanManageOptions(PPVetMedicineModel *medicine) {
    return medicine.medicineID.length && medicine.pharmacyScopeIsCurrent &&
        !medicine.usesOfficialCatalog && !medicine.isDisabled && PPAccessoryVariantService.shared.canManageVariants;
}

static BOOL PPRxRequireOptions(UIViewController *owner, PPVetMedicineModel *medicine) {
    if (PPRxCanManageOptions(medicine)) return YES;
    [PPAlertHelper showErrorIn:owner title:kLang(@"Variant_Studio_Title")
                      subtitle:medicine.pharmacyScopeIsCurrent ? kLang(@"Options_ReadOnlyBody") : kLang(@"Rx_ScopeChanged")];
    return NO;
}

static void PPRxPresentLots(UIViewController *owner, PPVetMedicineModel *item, NSString *branch, void (^onChange)(void)) {
    if (owner.presentedViewController || !item.medicineID.length || !item.pharmacyScopeIsCurrent) return;
    [owner.view endEditing:YES];
    NSString *name = PPRxItemName(item);
    NSString *variant = item.variantOptionDescription;
    if (variant.length) name = [NSString stringWithFormat:@"%@ · %@", name, variant];
    PPInventoryLotsController *lots = [[PPInventoryLotsController alloc]
        initWithProductID:item.medicineID branchID:item.inventoryBranch title:name
        branchName:branch.length ? branch : kLang(@"PharmacyAdmin_SelectedBranch")
        onChange:^{
            if (item.pharmacyScopeIsCurrent) onChange();
        }];
    lots.modalPresentationStyle = UIModalPresentationPageSheet;
    lots.sheetPresentationController.prefersGrabberVisible = YES;
    [owner presentViewController:lots animated:YES completion:nil];
}

// An attempted lot write may change both the stock and the revision. Return to
// the inventory owner to reload instead of letting an old editor overwrite it.
static void PPRxConnectEditorLots(PPPharmacyMedicineEditorViewController *editor, void (^reload)(void)) {
    NSString *branch = editor.branchDisplayName;
    editor.onOpenLots = ^(UIViewController *presenter, PPVetMedicineModel *medicine) {
        __weak UINavigationController *navigation = presenter.navigationController;
        PPRxPresentLots(presenter, medicine, branch, ^{
            UINavigationController *nav = navigation;
            if (!medicine.pharmacyScopeIsCurrent) return;
            reload();
            if (nav.topViewController != presenter) return;
            for (UIViewController *target in nav.viewControllers.reverseObjectEnumerator) {
                if ([target isKindOfClass:PPPharmacyMedicinesViewController.class]) {
                    if (target != presenter) [nav popToViewController:target animated:YES];
                    break;
                }
            }
        });
    };
}

@interface PPPharmacyMedicineDetailViewController ()
@property (nonatomic, strong) PPVetMedicineModel *medicine;
@property (nonatomic, copy, nullable) void (^onUpdated)(void);
@property (nonatomic, copy) NSString *branchDisplayName;
@property (nonatomic, strong) UIStackView *details;
@property (nonatomic, strong) UILabel *scope;
@property (nonatomic) BOOL restoreHidden;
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

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.restoreHidden = self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:self.restoreHidden animated:animated];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PPRxDesk();
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    UILabel *title = PPPharmacyLabel(kLang(@"Rx_Details"), UIFontTextStyleTitle3, UIColor.whiteColor);
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    title.numberOfLines = 1;
    self.scope = PPPharmacyLabel(self.branchDisplayName, UIFontTextStyleFootnote, [UIColor.whiteColor colorWithAlphaComponent:0.88]);
    self.scope.numberOfLines = 1;
    self.scope.hidden = !self.branchDisplayName.length;
    UIButton *tools = PPRxHeaderButton(kLang(@"PharmacyAdmin_Manage"), @"ellipsis");
    __weak typeof(self) ws = self;
    UIAction *remove = PPPharmacyAction(kLang(@"Delete"), @"trash", ^{ [ws confirmDelete]; });
    remove.attributes = UIMenuElementAttributesDestructive;
    tools.menu = [UIMenu menuWithChildren:@[
        PPPharmacyAction(kLang(@"Pharmacy_Edit_Title"), @"pencil", ^{ [ws openFullEditor]; }),
        PPPharmacyAction(kLang(@"PharmacyAdmin_LotsExpiry"), @"square.stack", ^{ [ws openLots]; }), remove]];
    tools.showsMenuAsPrimaryAction = YES;
    UIView *header = PPRxHeader(self, PPPharmacyStack(@[title, self.scope], 1, NO), tools, nil);

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    self.details = PPPharmacyStack(@[], 12, NO);
    PPPharmacyEmbed(scroll, self.details, 16, 16);
    UIButton *edit = PPPharmacyButton(kLang(@"Pharmacy_Edit_Title"), @"pencil", YES);
    [edit addTarget:self action:@selector(openFullEditor) forControlEvents:UIControlEventTouchUpInside];
    edit.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:edit];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [self.details.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
        [edit.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:8],
        [edit.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [edit.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [edit.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]
    ]];
    [self reloadMedicineData];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resizeDetail:) name:UIContentSizeCategoryDidChangeNotification object:nil];
}

- (void)resizeDetail:(NSNotification *)note { [self reloadMedicineData]; }

- (void)reloadMedicineData {
    for (UIView *row in self.details.arrangedSubviews) [row removeFromSuperview];
    PPVetMedicineModel *item = self.medicine;
    if (!item.pharmacyScopeIsCurrent) {
        [self.details addArrangedSubview:PPPharmacyLabel(kLang(@"Rx_ScopeChanged"), UIFontTextStyleHeadline, PPRxRed())];
        return;
    }
    BOOL compact = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UILabel *arabic = PPPharmacyLabel(item.title, UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    UILabel *english = PPPharmacyLabel(item.titleEn, UIFontTextStyleHeadline, UIColor.ppTextSecondary);
    english.hidden = !item.titleEn.length || [item.titleEn isEqualToString:item.title];
    if (!Language.isRTL && !english.hidden) {
        arabic.font = PPPharmacyFont(UIFontTextStyleHeadline);
        arabic.textColor = UIColor.ppTextSecondary;
        english.font = PPPharmacyFont(UIFontTextStyleTitle2);
        english.textColor = UIColor.ppTextPrimary;
    }
    UILabel *price = PPPharmacyLabel(PPPharmacyMoney(item.price, item.currency), UIFontTextStyleTitle1, UIColor.ppTextPrimary);
    UIStackView *identity = PPPharmacyStack(Language.isRTL ? @[arabic, english, price] : @[english, arabic, price], 3, NO);
    UIStackView *pair = PPPharmacyStack(@[PPRxPhoto(item, 98), identity], 14, !compact);
    if (compact) pair.alignment = UIStackViewAlignmentLeading;
    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithObject:pair];

    NSString *group = [PPPharmacyMedicinesViewController humanizedCategoryTitle:item.catalogCategoryID.length ? item.catalogCategoryID : item.category];
    NSString *species = PPRxSpeciesSummary(item);
    NSString *expiry = item.expiryDate ? [NSDateFormatter localizedStringFromDate:item.expiryDate dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : kLang(@"Rx_NoExpiry");
    for (NSArray<NSString *> *entry in @[
        @[kLang(@"Rx_GroupLabel"), group ?: @""],
        @[kLang(@"Rx_CustomForm"), item.dosageForm ?: @""],
        @[kLang(@"Pharmacy_Field_AnimalTypes"), species.length ? species : @"—"],
        @[kLang(@"Rx_Expiry"), expiry]]) {
        if (!entry.lastObject.length) continue;
        [rows addObject:PPPharmacyDivider()];
        [rows addObject:PPRxDataRow(entry.firstObject, entry.lastObject, compact)];
    }
    BOOL available = item.isAvailable && PPPharmacyInStock(item) && item.isPublished;
    NSString *state = item.stockPaused || item.isDisabled ? kLang(@"PharmacyAdmin_SalesPaused") :
        (item.stockQuantity <= 0 ? kLang(@"PharmacyAdmin_Out") :
         (PPPharmacyRunningLow(item) ? kLang(@"PharmacyAdmin_RunningLow") : kLang(@"PharmacyAdmin_WithStock")));
    NSString *sale = available ? kLang(@"Pharmacy_Status_Available") : kLang(@"Pharmacy_Status_NotAvailable");
    UILabel *location = PPPharmacyLabel(self.branchDisplayName.length ? self.branchDisplayName : kLang(@"PharmacyAdmin_SelectedBranch"),
                                        UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    UILabel *balance = PPPharmacyLabel(PPRxUnitCount(item.stockQuantity), UIFontTextStyleTitle1, UIColor.ppTextPrimary);
    UILabel *status = PPPharmacyLabel([NSString stringWithFormat:@"%@ · %@", state, sale], UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    [rows addObject:[PPRxBranchRule new]];
    [rows addObject:PPPharmacyStack(@[PPPharmacyStack(@[location, status], 2, NO), balance], 10, !compact)];
    if (item.usesTrackedStock) [rows addObject:PPPharmacyLabel(kLang(@"Rx_Tracked"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)];
    UIButton *adjust = PPPharmacyButton(kLang(@"Rx_Adjust"), @"shippingbox", NO);
    [adjust addTarget:self action:@selector(openQuickStock) forControlEvents:UIControlEventTouchUpInside];
    adjust.hidden = item.usesTrackedStock;
    UIButton *lots = PPPharmacyButton(kLang(@"PharmacyAdmin_LotsExpiry"), @"square.stack", NO);
    [lots addTarget:self action:@selector(openLots) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *button in @[adjust, lots]) {
        button.backgroundColor = UIColor.ppSurfaceOverlay;
        PPApplyContinuousCorners(button, 14);
    }
    UIStackView *actions = PPPharmacyStack(item.usesTrackedStock ? @[lots] : @[adjust, lots], 8, !compact);
    actions.distribution = UIStackViewDistributionFillEqually;
    actions.alignment = UIStackViewAlignmentFill;
    [rows addObject:actions];
    [self.details addArrangedSubview:PPRxPaperGroup(rows, 12)];
    NSMutableArray<UIView *> *tools = [NSMutableArray array];
    if (PPRxCanManageOptions(item)) {
        UIButton *options = PPPharmacyButton(kLang(@"Rx_ManageOptions"), @"square.stack.3d.up", NO);
        options.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [options addTarget:self action:@selector(openVariantStudio) forControlEvents:UIControlEventTouchUpInside];
        [tools addObject:options];
        [tools addObject:PPPharmacyDivider()];
    }
    UIButton *codes = PPPharmacyButton(kLang(@"Rx_RecordCodes"), @"barcode", NO);
    codes.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [codes addTarget:self action:@selector(openCodes) forControlEvents:UIControlEventTouchUpInside];
    [tools addObject:codes];
    [self.details addArrangedSubview:PPRxPaperGroup(tools, 8)];
}

- (void)openLots {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    __weak typeof(self) ws = self;
    PPRxPresentLots(self, self.medicine, self.branchDisplayName, ^{
        __strong typeof(ws) self = ws;
        if (!self) return;
        // Reopen details from the refreshed branch balance and revision.
        if (self.onUpdated) self.onUpdated();
        if (self.navigationController.topViewController == self) {
            [self.navigationController popViewControllerAnimated:YES];
        }
    });
}

- (void)openCodes {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    PPVetMedicineModel *item = self.medicine;
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = PPRxPaper();
    sheet.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    BOOL compact = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UILabel *heading = PPPharmacyLabel(kLang(@"Rx_RecordCodes"), UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *rows = PPPharmacyStack(@[heading, PPRxItemHeading(item, self.branchDisplayName)], 14, NO);
    for (NSString *copy in @[item.medicineDescription ?: @"", item.medicineDescriptionEn ?: @"", item.variantOptionDescription ?: @""]) {
        if (!copy.length) continue;
        UILabel *paragraph = PPPharmacyLabel(copy, UIFontTextStyleBody, UIColor.ppTextPrimary);
        paragraph.textAlignment = NSTextAlignmentNatural;
        [rows addArrangedSubview:paragraph];
    }
    for (NSArray<NSString *> *entry in @[
        @[kLang(@"Rx_SKU"), item.sku ?: @""], @[kLang(@"Rx_Barcode"), item.barcode ?: @""],
        @[kLang(@"Rx_Batch"), item.batchNumber ?: @""], @[kLang(@"Rx_Volume"), item.volume ?: @""],
        @[kLang(@"Rx_Strength"), item.strength ?: @""], @[kLang(@"Rx_Pack"), item.packSize ?: @""]]) {
        [rows addArrangedSubview:PPPharmacyDivider()];
        [rows addArrangedSubview:PPRxDataRow(entry.firstObject, entry.lastObject.length ? entry.lastObject : @"—", compact)];
    }
    UIButton *done = PPPharmacyButton(kLang(@"Done"), @"checkmark", YES);
    [done addTarget:self action:@selector(closeCodes) forControlEvents:UIControlEventTouchUpInside];
    PPRxSheetContent(sheet.view, rows, done);
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)closeCodes { [self dismissViewControllerAnimated:YES completion:nil]; }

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
    sheet.branchDisplayName = self.branchDisplayName;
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
    editor.branchDisplayName = self.branchDisplayName;
    PPRxConnectEditorLots(editor, ^{ if (ws.onUpdated) ws.onUpdated(); });
    [self.navigationController pushViewController:editor animated:YES];
}

- (void)confirmDelete {
    if (!PPPharmacyCanOpen(self, self.medicine, NO)) return;
    [PPFunc pp_playTapEffect];
    if (self.medicine.productFamilyId.length > 0) {
        if (!PPRxRequireOptions(self, self.medicine)) return;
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
    if (self.presentedViewController || !PPRxRequireOptions(self, self.medicine)) return;
    [PPFunc pp_playTapEffect];
    PetAccessory *acc = [self.medicine asPetAccessory];
    PPAccessoryVariantStudioHostController *host = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:acc];
    host.pharmacyPresentation = YES;
    host.pharmacyBranchDisplayName = self.branchDisplayName;
    __weak typeof(self) weakSelf = self;
    host.onInventoryReloadRequired = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (self.medicine.pharmacyScopeIsCurrent && self.onUpdated) self.onUpdated();
    };
    host.onSaved = ^(PetAccessory *savedAcc) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !PPPharmacyAcceptVariant(self.medicine, savedAcc) ||
            savedAcc.revision < self.medicine.revision) return;
        [self.medicine applyVariantAccessory:savedAcc];
        // The studio reads the root SKU via the confirmed branch projection.
        if (self.medicine.usesBranchStock && !self.medicine.usesTrackedStock && !self.medicine.usesOfficialCatalog &&
            savedAcc.quantity >= 0 && savedAcc.quantity <= PPRxMaxUnits) {
            self.medicine.stockQuantity = savedAcc.quantity;
            self.medicine.isAvailable = self.medicine.isPublished && PPPharmacyInStock(self.medicine);
        }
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

#pragma mark - Pharmacy inventory row

@interface PPPharmacyMedicineCardCell : UITableViewCell
@property (nonatomic, strong) UIStackView *layout;
@property (nonatomic, strong) UIStackView *identity;
@property (nonatomic, strong) UIStackView *actions;
@property (nonatomic, strong) UIStackView *listingRow;
@property (nonatomic, strong) UIImageView *visibilityIcon;
@property (nonatomic, strong) UIView *photoRule;
@property (nonatomic, strong) UILabel *otherName;
@property (nonatomic, strong) UILabel *facts;
@property (nonatomic, strong) UILabel *branchLabel;
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *variantLabel;
@property (nonatomic, strong) UILabel *priceLabel;
@property (nonatomic, strong) UILabel *listingLabel;
@property (nonatomic, strong) UIButton *lotsButton;
@property (nonatomic, strong) UIButton *variantButton;
@property (nonatomic, strong) UIButton *expiryButton;
@property (nonatomic, strong) UIStackView *inventoryTools;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIButton *openButton;
@property (nonatomic, copy) void (^openRecord)(void);
@property (nonatomic, copy) void (^openBalance)(void);
@property (nonatomic, copy) void (^openVariants)(void);
@property (nonatomic, copy) void (^openLots)(void);
@property (nonatomic, copy) void (^openActions)(void);
@end

@implementation PPPharmacyMedicineCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = NO;
    _photo = PPRxPhoto(nil, 104);
    _photo.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _photo.tintColor = UIColor.ppTextSecondary;
    _nameLabel = PPPharmacyLabel(nil, UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    _otherName = PPPharmacyLabel(nil, UIFontTextStyleSubheadline, UIColor.ppTextSecondary);
    _variantLabel = PPPharmacyLabel(nil, UIFontTextStyleSubheadline, UIColor.ppTextSecondary);
    _priceLabel = PPPharmacyLabel(nil, UIFontTextStyleTitle1, UIColor.ppTextPrimary);
    UIStackView *copy = PPPharmacyStack(@[_nameLabel, _otherName, _variantLabel, _priceLabel], 3, NO);
    [copy setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [copy setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _identity = PPPharmacyStack(@[_photo, copy], 28, YES);
    _photoRule = [UIView new];
    _photoRule.backgroundColor = UIColor.ppSeparator;
    _photoRule.translatesAutoresizingMaskIntoConstraints = NO;
    _photoRule.userInteractionEnabled = NO;
    [_identity addSubview:_photoRule];
    [NSLayoutConstraint activateConstraints:@[
        [_photoRule.leadingAnchor constraintEqualToAnchor:_photo.trailingAnchor constant:13],
        [_photoRule.topAnchor constraintEqualToAnchor:_photo.topAnchor],
        [_photoRule.bottomAnchor constraintEqualToAnchor:_photo.bottomAnchor],
        [_photoRule.widthAnchor constraintEqualToConstant:1]
    ]];

    _listingLabel = PPPharmacyLabel(nil, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    _visibilityIcon = [UIImageView new];
    _visibilityIcon.contentMode = UIViewContentModeScaleAspectFit;
    _visibilityIcon.tintColor = UIColor.ppTextPrimary;
    _visibilityIcon.isAccessibilityElement = NO;
    [_visibilityIcon.widthAnchor constraintEqualToConstant:22].active = YES;
    UIStackView *listing = PPPharmacyStack(@[_visibilityIcon, _listingLabel], 7, YES);
    _facts = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    [_facts setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [_facts setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _listingRow = PPPharmacyStack(@[listing, _facts], 12, YES);
    UIStackView *shared = PPPharmacyStack(@[_identity, _listingRow], 14, NO);
    shared.accessibilityElementsHidden = YES;
    UIView *record = [UIView new];
    PPPharmacyEmbed(record, shared, 0, 0);
    _openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_openButton addTarget:self action:@selector(showRecord) forControlEvents:UIControlEventTouchUpInside];
    _openButton.accessibilityHint = kLang(@"PharmacyAdmin_OpenHint");
    PPPharmacyEmbed(record, _openButton, 0, 0);

    _branchLabel = PPPharmacyLabel(nil, UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    _branchLabel.accessibilityTraits = UIAccessibilityTraitStaticText;
    UILabel *scope = PPPharmacyLabel(kLang(@"Rx_BranchBalance"), UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    scope.isAccessibilityElement = NO;
    UIStackView *branchCopy = PPPharmacyStack(@[_branchLabel, scope], 2, NO);
    [branchCopy setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [_branchLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _lotsButton = PPPharmacyButton(nil, @"shippingbox", NO);
    PPApplyContinuousCorners(_lotsButton, 12);
    [_lotsButton addTarget:self action:@selector(showBalance) forControlEvents:UIControlEventTouchUpInside];
    _moreButton = PPPharmacyButton(nil, @"ellipsis", NO);
    [_moreButton addTarget:self action:@selector(showActions) forControlEvents:UIControlEventTouchUpInside];
    _actions = PPPharmacyStack(@[_lotsButton, _moreButton], 6, YES);
    [_actions setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _layout = PPPharmacyStack(@[branchCopy, _actions], 8, YES);
    _variantButton = PPPharmacyButton(kLang(@"Variant_Studio_Title"), nil, NO);
    [_variantButton addTarget:self action:@selector(showVariants) forControlEvents:UIControlEventTouchUpInside];
    _expiryButton = PPPharmacyButton(kLang(@"PharmacyAdmin_LotsExpiry"), nil, NO);
    [_expiryButton addTarget:self action:@selector(showLots) forControlEvents:UIControlEventTouchUpInside];
    _inventoryTools = PPPharmacyStack(@[_variantButton, _expiryButton], 4, YES);
    _inventoryTools.alignment = UIStackViewAlignmentFill;
    _inventoryTools.distribution = UIStackViewDistributionFillEqually;
    UIStackView *body = PPPharmacyStack(@[record, PPPharmacyDivider(), _layout, _inventoryTools, PPPharmacyDivider()], 11, NO);
    [body setCustomSpacing:2 afterView:_layout];
    [body setCustomSpacing:6 afterView:_inventoryTools];
    body.layoutMarginsRelativeArrangement = YES;
    body.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(22, 20, 0, 20);
    PPPharmacyEmbed(self.contentView, body, 0, 0);
    return self;
}

- (void)showRecord { if (self.openRecord) self.openRecord(); }
- (void)showBalance { if (self.openBalance) self.openBalance(); }
- (void)showVariants { if (self.openVariants) self.openVariants(); }
- (void)showLots { if (self.openLots) self.openLots(); }
- (void)showActions { if (self.openActions) self.openActions(); }

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.photo sd_cancelCurrentImageLoad];
    self.photo.image = nil;
    self.nameLabel.text = nil;
    self.priceLabel.text = nil;
    self.listingLabel.text = nil;
    self.visibilityIcon.image = nil;
    self.variantLabel.text = nil;
    self.moreButton.accessibilityLabel = nil;
    self.lotsButton.accessibilityLabel = nil;
    self.otherName.text = nil;
    self.facts.text = nil;
    self.branchLabel.text = nil;
    self.openButton.accessibilityLabel = nil;
    self.openButton.accessibilityIdentifier = nil;
    self.lotsButton.accessibilityValue = nil;
    self.lotsButton.accessibilityIdentifier = nil;
    self.openRecord = nil;
    self.openBalance = nil;
    self.openVariants = nil;
    self.variantButton.accessibilityIdentifier = nil;
    self.expiryButton.accessibilityIdentifier = nil;
    self.openLots = nil;
    self.openActions = nil;
}

- (void)configureWithMedicine:(PPVetMedicineModel *)item width:(CGFloat)width branch:(NSString *)branch {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    BOOL vertical = large || width < 365 || item.stockQuantity > 99999 ||
        [self.traitCollection.preferredContentSizeCategory isEqualToString:UIContentSizeCategoryExtraExtraExtraLarge];
    BOOL stacked = width < 325 || UIContentSizeCategoryCompareToCategory(self.traitCollection.preferredContentSizeCategory, UIContentSizeCategoryExtraExtraLarge) != NSOrderedAscending;
    _identity.axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _identity.alignment = stacked ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    _identity.spacing = stacked ? 10 : 28;
    _photoRule.hidden = stacked;
    _listingRow.axis = stacked || vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _listingRow.alignment = stacked || vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    _listingRow.spacing = stacked || vertical ? 4 : 12;
    _facts.textAlignment = stacked || vertical ? Language.alignmentForCurrentLanguage : (Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight);
    _layout.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _layout.alignment = vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    _actions.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _actions.alignment = large ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    _actions.distribution = vertical && !large ? UIStackViewDistributionEqualSpacing : UIStackViewDistributionFill;
    _inventoryTools.axis = stacked || vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _variantButton.hidden = !PPRxCanManageOptions(item);
    _variantButton.accessibilityIdentifier = [@"pro.pharmacy.variants." stringByAppendingString:item.medicineID];
    _expiryButton.accessibilityIdentifier = [@"pro.pharmacy.lots." stringByAppendingString:item.medicineID];
    NSString *primary = Language.isRTL ? item.title : item.titleEn;
    NSString *alternate = Language.isRTL ? item.titleEn : item.title;
    _nameLabel.text = primary.length ? primary : (alternate.length ? alternate : kLang(@"PharmacyAdmin_Untitled"));
    _otherName.text = alternate;
    _otherName.hidden = !alternate.length || [alternate isEqualToString:_nameLabel.text];
    _branchLabel.text = branch.length ? branch : kLang(@"PharmacyAdmin_SelectedBranch");
    _branchLabel.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", kLang(@"Rx_BranchBalance"), _branchLabel.text];
    NSString *species = PPRxSpeciesSummary(item);
    NSString *expiry = item.expiryDate ? [NSDateFormatter localizedStringFromDate:item.expiryDate dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : kLang(@"Rx_NoExpiry");
    NSString *dateLine = item.expiryDate ? [NSString stringWithFormat:@"%@ · %@", kLang(@"Rx_Expiry"), expiry] : expiry;
    _facts.text = dateLine;
    NSString *group = [PPPharmacyMedicinesViewController humanizedCategoryTitle:item.catalogCategoryID.length ? item.catalogCategoryID : item.category];
    NSMutableOrderedSet *options = [NSMutableOrderedSet orderedSet];
    for (NSString *value in @[item.variantOptionDescription ?: @"", item.volume ?: @"", item.strength ?: @"", item.packSize ?: @""]) {
        if (value.length) [options addObject:value];
    }
    NSString *package = options.count ? [options.array componentsJoinedByString:@" · "] : group;
    _variantLabel.text = species.length && package.length ? [NSString stringWithFormat:@"%@ · %@", species, package] :
        (species.length ? species : package);
    _variantLabel.hidden = !_variantLabel.text.length;
    _priceLabel.text = PPPharmacyMoney(item.price, item.currency);
    [_photo sd_cancelCurrentImageLoad];
    [_photo sd_setImageWithURL:item.imageUrl.length ? [NSURL URLWithString:item.imageUrl] : nil
              placeholderImage:[UIImage systemImageNamed:@"pills"]];
    BOOL paused = item.isDisabled || item.stockPaused;
    BOOL low = PPPharmacyRunningLow(item);
    BOOL listed = item.isPublished && !item.isDisabled && (!item.productFamilyId.length || item.isDefaultVariant);
    NSString *status = paused ? kLang(@"PharmacyAdmin_SalesPaused") :
        (item.stockQuantity <= 0 ? kLang(@"PharmacyAdmin_Out") :
         (low ? kLang(@"PharmacyAdmin_RunningLow") : kLang(@"PharmacyAdmin_AvailableUnits")));
    NSString *visibility = listed ? kLang(@"PharmacyAdmin_Listed") : kLang(@"PharmacyAdmin_NotListed");
    _listingLabel.text = visibility;
    _visibilityIcon.image = [UIImage systemImageNamed:listed ? @"eye" : @"eye.slash"];
    NSMutableArray<NSString *> *spoken = [NSMutableArray arrayWithObject:_nameLabel.text];
    if (!_otherName.hidden) [spoken addObject:_otherName.text];
    if (!_variantLabel.hidden) [spoken addObject:_variantLabel.text];
    [spoken addObjectsFromArray:@[_priceLabel.text ?: @"", _facts.text ?: @"", visibility]];
    _openButton.accessibilityLabel = [spoken componentsJoinedByString:@", "];
    _openButton.accessibilityIdentifier = [@"pro.pharmacy.record." stringByAppendingString:item.medicineID];
    UIColor *tone = low ? PPRxRed() : UIColor.ppTextPrimary;
    UIButtonConfiguration *quantity = _lotsButton.configuration;
    quantity.title = item.stockQuantity == 1 ?
        [NSString stringWithFormat:@"%@ %@", PPPharmacyNumber(1), kLang(@"Rx_SingleUnit")] : PPRxUnitCount(item.stockQuantity);
    quantity.subtitle = paused || low || item.stockQuantity <= 0 ? status : nil;
    quantity.image = [UIImage systemImageNamed:item.usesTrackedStock ? @"square.stack" : @"chevron.forward"];
    quantity.imagePlacement = NSDirectionalRectEdgeTrailing;
    quantity.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *source) {
        NSMutableDictionary *attrs = source.mutableCopy;
        attrs[NSFontAttributeName] = PPPharmacyFont(UIFontTextStyleHeadline);
        return attrs;
    };
    quantity.baseForegroundColor = tone;
    quantity.contentInsets = NSDirectionalEdgeInsetsMake(6, 8, 6, 8);
    quantity.imagePadding = 5;
    _lotsButton.configuration = quantity;
    _lotsButton.accessibilityIdentifier = [@"pro.pharmacy.balance." stringByAppendingString:item.medicineID];
    _lotsButton.backgroundColor = UIColor.clearColor;
    NSString *balanceAction = item.usesTrackedStock ? kLang(@"PharmacyAdmin_LotsExpiry") : kLang(@"Rx_Adjust");
    _lotsButton.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@", balanceAction, _nameLabel.text, _branchLabel.text];
    _lotsButton.accessibilityValue = [NSString stringWithFormat:@"%@, %@%@", quantity.title, status,
        item.usesTrackedStock ? [@" · " stringByAppendingString:kLang(@"Rx_TrackedLabel")] : @""];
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
    self.tableView.backgroundColor = PPRxDesk();
    self.tableView.tintColor = PPRxRose();
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                         target:self action:@selector(closePicker)];
    self.rows = self.branches;
    if (self.branches.count) {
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
    content.image = [UIImage systemImageNamed:selected ? @"storefront.fill" : @"storefront"];
    content.imageProperties.tintColor = selected ? PPRxRose() : UIColor.ppTextSecondary;
    content.textProperties.font = PPPharmacyFont(UIFontTextStyleHeadline);
    content.textProperties.color = selected ? PPRxRose() : UIColor.ppTextPrimary;
    content.textProperties.numberOfLines = 0;
    if (selected) context = [NSString stringWithFormat:@"%@ · %@", kLang(@"PharmacyAdmin_SelectedBranch"), context ?: @""];
    content.secondaryText = context;
    content.secondaryTextProperties.font = PPPharmacyFont(UIFontTextStyleCallout);
    content.secondaryTextProperties.color = UIColor.ppTextSecondary;
    content.secondaryTextProperties.numberOfLines = 0;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    cell.contentConfiguration = content;
    cell.backgroundColor = PPRxPaper();
    cell.tintColor = PPRxRose();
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

// Pharmacy sheets dismiss before routing so the next controller has a free presenter.
@interface PPRxOptionSheet : UIViewController
@property (nonatomic, strong) UIStackView *options;
@end

@implementation PPRxOptionSheet

- (instancetype)initWithHeading:(NSString *)title {
    if ((self = [super init])) {
        self.title = title;
        _options = PPPharmacyStack(@[], 5, NO);
        self.modalPresentationStyle = UIModalPresentationPageSheet;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = PPRxPaper();
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    UILabel *title = PPPharmacyLabel(self.title, UIFontTextStyleTitle2, UIColor.ppTextPrimary);
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIButton *close = PPPharmacyButton(nil, @"xmark", NO);
    close.accessibilityLabel = kLang(@"Close");
    close.backgroundColor = PPRxDesk();
    PPApplyContinuousCorners(close, 22);
    [close.widthAnchor constraintEqualToConstant:44].active = YES;
    [close addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *heading = PPPharmacyStack(@[title, close], 10, YES);
    heading.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:heading];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    PPPharmacyEmbed(scroll, self.options, 20, 14);
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [heading.topAnchor constraintEqualToAnchor:safe.topAnchor constant:18],
        [heading.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [heading.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:heading.bottomAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.options.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];
    self.sheetPresentationController.prefersGrabberVisible = YES;
    self.sheetPresentationController.preferredCornerRadius = 30;
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (UIButton *)addRow:(NSString *)title symbol:(NSString *)symbol selected:(BOOL)selected perform:(void (^)(void))perform {
    UIButton *button = PPPharmacyButton(title, symbol, NO);
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    UIButtonConfiguration *config = button.configuration;
    config.baseForegroundColor = selected ? PPRxRose() : UIColor.ppTextPrimary;
    config.contentInsets = NSDirectionalEdgeInsetsMake(12, 0, 12, 0);
    config.imagePadding = 14;
    button.configuration = config;
    button.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    __weak typeof(self) ws = self;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *sender) {
        if (!ws || ws.isBeingDismissed || !ws.view.userInteractionEnabled) return;
        ws.view.userInteractionEnabled = NO;
        [ws dismissViewControllerAnimated:YES completion:perform];
    }] forControlEvents:UIControlEventTouchUpInside];
    [self.options addArrangedSubview:PPPharmacyDivider()];
    [self.options addArrangedSubview:button];
    return button;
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
@property (nonatomic, strong) UIView *crown;
@property (nonatomic, strong) UIButton *workspaceButton;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic, copy) NSArray<NSNumber *> *lensTotals;
@property (nonatomic, strong) UILabel *valuationLabel;
@property (nonatomic, strong) UIView *catalogControls;
@property (nonatomic, strong) UISearchTextField *searchField;
@property (nonatomic, strong) UILabel *searchResultBadge;
@property (nonatomic, strong) UILabel *shelfTitle;
@property (nonatomic, strong) UILabel *branchTitle;
@property (nonatomic, strong) UIImageView *branchIndicator;
@property (nonatomic, strong) UIStackView *metrics;
@property (nonatomic, strong) UIStackView *counts;
@property (nonatomic, strong) UIStackView *valueRow;
@property (nonatomic, strong) UIStackView *resultsRow;
@property (nonatomic, strong) UIButton *filterButton;
@property (nonatomic, strong) UIView *searchDock;
@property (nonatomic, strong) UIButton *saveNotice;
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
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.allMedicines = @[];
    self.expandedFamilies = [NSMutableSet set];
    [self setupTableView];
    [self setupNavigation];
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
    self.previousNavigationHidden = self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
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
    CGFloat top = MAX(area.origin.y, CGRectGetMaxY(self.searchDock.frame));
    CGFloat keyboardTop = CGRectGetMinY(self.view.keyboardLayoutGuide.layoutFrame);
    CGFloat bottom = keyboardTop > 0 ? MIN(CGRectGetMaxY(area), keyboardTop) : CGRectGetMaxY(area);
    self.sidebar.hidden = !wide;
    CGFloat branchTop = CGRectGetMaxY(self.crown.frame);
    self.sidebar.frame = CGRectMake(rtl ? CGRectGetMaxX(area) - sideWidth : area.origin.x, branchTop, sideWidth, MAX(0, bottom - branchTop));
    self.tableView.frame = CGRectMake(area.origin.x + (rtl ? 0 : sideWidth), top, MAX(0, area.size.width - sideWidth), MAX(0, bottom - top));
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

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDefault; }

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self clearSaveNotice];
    [self.navigationController setNavigationBarHidden:self.previousNavigationHidden animated:animated];
}

- (void)setupNavigation {
    if (self.crown) return;
    UIButton *tools = PPRxHeaderButton(kLang(@"PharmacyAdmin_WorkspaceActions"), @"storefront");
    self.workspaceButton = tools;
    __weak typeof(self) ws = self;
    tools.menu = [UIMenu menuWithChildren:@[
        PPPharmacyAction(kLang(@"PharmacyAdmin_SearchAction"), @"magnifyingglass", ^{ [ws focusSearchField]; }),
        PPPharmacyAction(kLang(@"Rx_Refresh"), @"arrow.clockwise", ^{ [ws pp_reloadMedicines]; }),
        PPPharmacyAction(kLang(@"PharmacyAdmin_ChangeBranch"), @"building.2", ^{ [ws presentOfficialBranchPicker]; })
    ]];
    tools.showsMenuAsPrimaryAction = YES;
    UILabel *title = PPPharmacyLabel(kLang(@"Rx_ShelfTitle"), UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    title.font = [Styling scaledFontForFont:[Styling fontBold:18] textStyle:UIFontTextStyleHeadline];
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.branchTitle = PPPharmacyLabel(nil, UIFontTextStyleCaption1, UIColor.ppTextSecondary);
    self.branchTitle.font = [Styling scaledFontForFont:[Styling fontMedium:12] textStyle:UIFontTextStyleCaption1];
    void (^applyLimits)(UILabel *) = ^(UILabel *label) {
        label.numberOfLines = UIContentSizeCategoryIsAccessibilityCategory(label.traitCollection.preferredContentSizeCategory) ? 0 : 2;
    };
    for (UILabel *label in @[title, self.branchTitle]) {
        applyLimits(label);
        [label registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class]
                           withHandler:^(UILabel *view, UITraitCollection *previous) { applyLimits(view); }];
    }
    UIImageSymbolConfiguration *indicator = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    self.branchIndicator = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down" withConfiguration:indicator]];
    self.branchIndicator.tintColor = self.branchTitle.textColor;
    [self.branchIndicator setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *scope = PPPharmacyStack(@[self.branchTitle, self.branchIndicator], 4, YES);
    self.scopeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scopeButton.accessibilityIdentifier = @"pro.pharmacy.branch";
    self.scopeButton.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *identity = PPPharmacyStack(@[title, scope], 1, NO);
    identity.userInteractionEnabled = NO;
    identity.accessibilityElementsHidden = YES;
    PPPharmacyEmbed(self.scopeButton, identity, 0, 0);
    [self.scopeButton.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [self.scopeButton addTarget:self action:@selector(presentOfficialBranchPicker) forControlEvents:UIControlEventTouchUpInside];
    self.addButton = PPPharmacyButton(nil, @"plus", NO);
    self.addButton.accessibilityLabel = kLang(@"Pharmacy_Add_Title");
    self.addButton.accessibilityIdentifier = @"pro.pharmacy.add";
    self.addButton.enabled = NO;
    [self.addButton addTarget:self action:@selector(addMedicineTapped) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *width = [self.addButton.widthAnchor constraintEqualToConstant:44];
    // The stack collapses the plus when the empty state owns the add action.
    width.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[width, [self.addButton.heightAnchor constraintEqualToConstant:44]]];
    self.crown = PPRxHeader(self, self.scopeButton, tools, self.addButton);
}

- (void)setupTableView {
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.estimatedRowHeight = 276;
    _tableView.accessibilityIdentifier = @"pro.pharmacy.shelf";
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

    self.counts = PPPharmacyStack(@[], 4, YES);
    self.counts.backgroundColor = UIColor.clearColor;
    PPApplyContinuousCorners(self.counts, 18);
    PPRxMargins(self.counts, 0, 0);
    self.valuationLabel = PPPharmacyLabel(nil, UIFontTextStyleSubheadline, UIColor.ppTextPrimary);
    self.valueRow = PPPharmacyStack(@[PPPharmacyLabel(kLang(@"Rx_Value"), UIFontTextStyleFootnote, UIColor.ppTextSecondary), self.valuationLabel], 8, YES);
    [self.valuationLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *question = PPPharmacyLabel(kLang(@"PPFirst_InventoryQuestion"), UIFontTextStyleLargeTitle, UIColor.ppTextPrimary);
    question.accessibilityTraits |= UIAccessibilityTraitHeader;
    question.accessibilityIdentifier = @"pro.pharmacy.customerHeading";
    UILabel *explanation = PPPharmacyLabel(kLang(@"PPFirst_InventoryScope"), UIFontTextStyleBody, UIColor.ppTextSecondary);
    UIStackView *heading = PPPharmacyStack(@[question, explanation], 5, NO);
    self.metrics = PPPharmacyStack(@[heading, PPPharmacyDivider(), self.counts, self.valueRow], 10, NO);
    self.overview = PPPharmacyStack(@[self.metrics], 0, NO);
    PPRxMargins(self.overview, 20, 10);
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
    self.searchDock.backgroundColor = UIColor.systemBackgroundColor;
    self.searchDock.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.searchDock];
    self.searchField.backgroundColor = UIColor.secondarySystemBackgroundColor;
    PPApplyContinuousCorners(self.searchField, 15);
    self.filterButton = PPPharmacyButton(nil, @"slider.horizontal.3", NO);
    self.filterButton.backgroundColor = UIColor.secondarySystemBackgroundColor;
    PPApplyContinuousCorners(self.filterButton, 15);
    self.filterButton.accessibilityIdentifier = @"pro.pharmacy.filter";
    self.filterButton.accessibilityLabel = kLang(@"PharmacyAdmin_MoreFilters");
    self.filterButton.accessibilityHint = kLang(@"Rx_FilterHint");
    NSLayoutConstraint *filterWidth = [self.filterButton.widthAnchor constraintEqualToConstant:48];
    filterWidth.priority = UILayoutPriorityRequired - 1;
    filterWidth.active = YES;
    [self.filterButton.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    [self.filterButton addTarget:self action:@selector(showFilters) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *tools = PPPharmacyStack(@[self.searchField, self.filterButton, self.doneSearching], 8, YES);
    self.saveNotice = PPPharmacyButton(nil, @"xmark", NO);
    self.saveNotice.hidden = YES;
    self.saveNotice.backgroundColor = PPRxColor(0xE9F5F2, 0x173330);
    PPApplyContinuousCorners(self.saveNotice, 14);
    self.saveNotice.accessibilityIdentifier = @"pro.pharmacy.saved";
    [self.saveNotice addTarget:self action:@selector(clearSaveNotice) forControlEvents:UIControlEventTouchUpInside];
    PPPharmacyEmbed(self.searchDock, PPPharmacyStack(@[self.saveNotice, tools], 8, NO), 20, 6);
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    self.searchLeading = [self.searchDock.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor];
    [NSLayoutConstraint activateConstraints:@[
        self.searchLeading,
        [self.searchDock.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.searchDock.topAnchor constraintEqualToAnchor:self.crown.bottomAnchor]
    ]];

    self.shelfTitle = PPPharmacyLabel(kLang(@"PharmacyAdmin_Medicines"), UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    self.shelfTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.searchResultBadge = PPPharmacyLabel(nil, UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    self.searchResultBadge.accessibilityIdentifier = @"pro.pharmacy.results";
    self.searchResultBadge.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self.searchResultBadge setContentCompressionResistancePriority:UILayoutPriorityDefaultLow + 1 forAxis:UILayoutConstraintAxisHorizontal];
    self.resultsRow = PPPharmacyStack(@[self.shelfTitle, self.searchResultBadge], 10, YES);
    self.catalogControls = [UIView new];
    self.catalogControls.backgroundColor = UIColor.systemBackgroundColor;
    PPPharmacyEmbed(self.catalogControls, self.resultsRow, 20, 8);
    [self updateTypeLayout];
}

- (void)clearSaveNotice {
    self.saveNotice.hidden = YES;
    self.saveNotice.accessibilityLabel = nil;
    UIButtonConfiguration *config = self.saveNotice.configuration;
    config.title = nil;
    config.subtitle = nil;
    self.saveNotice.configuration = config;
}

- (void)showSaveNotice:(PPVetMedicineModel *)item {
    if (!item.pharmacyScopeIsCurrent || ![item.inventoryBranch isEqualToString:self.selectedOfficialBranchID]) return;
    UIButtonConfiguration *config = self.saveNotice.configuration;
    config.baseForegroundColor = PPRxGreen();
    config.title = kLang(@"Rx_ConfirmedSave");
    config.subtitle = [NSString stringWithFormat:@"%@ · %@", PPRxItemName(item), PPRxUnitCount(item.stockQuantity)];
    config.imagePlacement = NSDirectionalRectEdgeTrailing;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
    self.saveNotice.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    self.saveNotice.configuration = config;
    self.saveNotice.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", config.title, config.subtitle];
    self.saveNotice.accessibilityHint = kLang(@"Rx_DismissReceipt");
    self.saveNotice.hidden = NO;
    [self.view setNeedsLayout];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.saveNotice.accessibilityLabel);
}

- (void)updateTypeLayout {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    self.counts.axis = self.valueRow.axis = self.resultsRow.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.counts.alignment = UIStackViewAlignmentFill;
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
    BOOL focused = !wide && self.searchField.isFirstResponder;
    self.metrics.hidden = focused || !self.loaded || !self.allMedicines.count;
    self.doneSearching.hidden = !self.searchField.isFirstResponder;
    self.filterButton.hidden = self.searchField.isFirstResponder && (large || self.view.bounds.size.width < 370);
    self.filterButton.enabled = self.hasCurrentInventory && self.allMedicines.count && !self.writing;
    self.addButton.hidden = !self.hasCurrentInventory || !self.allMedicines.count;
    self.shelfTitle.hidden = self.searchField.isFirstResponder;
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
    self.statePanel.backgroundColor = UIColor.systemBackgroundColor;
    PPApplyContinuousCorners(self.statePanel, 22);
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
        BOOL adding = empty && self.hasCurrentInventory && !self.needsBranchChoice;
        config.title = action;
        config.image = adding ? [UIImage systemImageNamed:@"plus"] : nil;
        config.baseBackgroundColor = adding ? PPRxAddTint() : UIColor.ppPrimary;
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
    PPMarketplaceBranch *selected = nil;
    for (PPMarketplaceBranch *branch in self.officialBranches) {
        if ([branch.branchID isEqualToString:self.selectedOfficialBranchID]) { selected = branch; break; }
    }
    NSString *currency = selected.currency.length ? selected.currency : self.allMedicines.firstObject.currency;
    self.valuationLabel.text = self.loaded ? PPPharmacyMoney(value, currency) : @"—";
    UIButtonConfiguration *workspace = self.workspaceButton.configuration;
    workspace.image = self.pharmacyCompanyLogo ?: [UIImage systemImageNamed:@"storefront"];
    self.workspaceButton.configuration = workspace;
    self.workspaceButton.accessibilityValue = self.pharmacyCompanyName;
    NSString *context = PPRxBranchContext(selected);
    self.branchTitle.text = self.loading ? kLang(@"Rx_LoadingBranch") :
        (selected.displayName.length ? selected.displayName : kLang(@"PharmacyAdmin_ChooseBranch"));
    self.scopeButton.enabled = !self.writing && !self.loading && self.pp_currentPartnerUID.length;
    self.branchIndicator.hidden = !self.scopeButton.enabled;
    self.scopeButton.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", kLang(@"Rx_ShelfTitle"), kLang(@"PharmacyAdmin_ChangeBranch")];
    self.scopeButton.accessibilityValue = context.length ? [NSString stringWithFormat:@"%@, %@", self.branchTitle.text, context] : self.branchTitle.text;
    self.scopeButton.accessibilityHint = kLang(@"Rx_BranchMessage");
    NSArray<NSString *> *labels = [self stockLabels];
    self.lensTotals = @[@(self.allMedicines.count), @(low), @(available), @(missing)];
    for (UIView *button in self.counts.arrangedSubviews) [button removeFromSuperview];
    for (NSNumber *choice in @[@(PPPharmacyFilterLensAll), @(PPPharmacyFilterLensLowStock), @(PPPharmacyFilterLensUnavailable)]) {
        PPPharmacyFilterLens lens = choice.integerValue;
        BOOL selectedLens = self.currentLens == lens;
        UIButton *button = PPPharmacyButton(PPPharmacyNumber(self.lensTotals[lens].integerValue), nil, NO);
        UIButtonConfiguration *config = button.configuration;
        config.baseForegroundColor = selectedLens ? PPRxRose() : UIColor.ppTextSecondary;
        config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
        if (!UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory)) {
            config.subtitle = labels[lens];
        } else {
            config.title = [NSString stringWithFormat:@"%@ · %@", labels[lens], config.title];
        }
        config.contentInsets = NSDirectionalEdgeInsetsMake(8, 4, 8, 4);
        config.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *source) {
            NSMutableDictionary *attrs = source.mutableCopy;
            attrs[NSFontAttributeName] = PPPharmacyFont(UIFontTextStyleTitle2);
            return attrs;
        };
        button.configuration = config;
        button.backgroundColor = selectedLens ? UIColor.ppPrimaryShiner : UIColor.clearColor;
        PPApplyContinuousCorners(button, 14);
        button.tag = lens;
        button.accessibilityTraits = UIAccessibilityTraitButton | (selectedLens ? UIAccessibilityTraitSelected : 0);
        button.accessibilityLabel = labels[lens];
        button.accessibilityValue = PPPharmacyNumber(self.lensTotals[lens].integerValue);
        button.accessibilityHint = kLang(@"PharmacyAdmin_LowThreshold");
        [button addTarget:self action:@selector(shortageTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.counts addArrangedSubview:button];
    }
    NSString *lens = self.currentLens == PPPharmacyFilterLensCategory ?
        [self.class humanizedCategoryTitle:self.selectedCategoryName] : labels[self.currentLens];
    self.shelfTitle.text = self.currentLens == PPPharmacyFilterLensAll ? kLang(@"PharmacyAdmin_Medicines") : lens;
    self.filterButton.accessibilityValue = lens;
    self.filterButton.backgroundColor = self.currentLens == PPPharmacyFilterLensAll ? UIColor.secondarySystemBackgroundColor : UIColor.ppPrimaryShiner;
    [self updateShelfVisibility];
}

- (NSArray<NSString *> *)stockLabels {
    return @[kLang(@"PharmacyAdmin_All"), kLang(@"PharmacyAdmin_RunningLow"),
             kLang(@"PharmacyAdmin_WithStock"), kLang(@"PharmacyAdmin_Unavailable")];
}

- (void)showFilters {
    if (!self.hasCurrentInventory || self.writing || self.presentedViewController) return;
    [self endSearchEditing];
    PPRxOptionSheet *sheet = [[PPRxOptionSheet alloc] initWithHeading:kLang(@"PharmacyAdmin_MoreFilters")];
    __weak typeof(self) ws = self;
    NSUInteger generation = self.inventoryRequestGeneration;
    NSArray<NSString *> *labels = [self stockLabels];
    for (NSUInteger i = 0; i < labels.count; i++) {
        BOOL picked = self.currentLens == i;
        NSString *title = [NSString stringWithFormat:@"%@  ·  %@", labels[i], PPPharmacyNumber(self.lensTotals[i].integerValue)];
        [sheet addRow:title symbol:picked ? @"checkmark.circle.fill" : @"circle" selected:picked perform:^{
            if (generation == ws.inventoryRequestGeneration && ws.hasCurrentInventory && !ws.writing) [ws selectLens:(PPPharmacyFilterLens)i category:nil];
        }];
    }
    [sheet.options addArrangedSubview:PPPharmacyLabel(kLang(@"PharmacyAdmin_LowThreshold"), UIFontTextStyleFootnote, UIColor.ppTextSecondary)];
    NSMutableSet<NSString *> *categories = [NSMutableSet set];
    for (PPVetMedicineModel *item in self.allMedicines) {
        NSString *category = item.catalogCategoryID.length ? item.catalogCategoryID : item.category;
        if (category.length) [categories addObject:category];
    }
    if (self.selectedCategoryName.length) [categories addObject:self.selectedCategoryName];
    if (categories.count) {
        UILabel *heading = PPPharmacyLabel(kLang(@"Rx_GroupLabel"), UIFontTextStyleHeadline, UIColor.ppTextSecondary);
        heading.accessibilityTraits |= UIAccessibilityTraitHeader;
        [sheet.options setCustomSpacing:20 afterView:sheet.options.arrangedSubviews.lastObject];
        [sheet.options addArrangedSubview:heading];
        for (NSString *category in [categories.allObjects sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
            BOOL picked = [category isEqualToString:self.selectedCategoryName];
            [sheet addRow:[self.class humanizedCategoryTitle:category] symbol:picked ? @"checkmark.circle.fill" : @"circle" selected:picked perform:^{
                if (generation == ws.inventoryRequestGeneration && ws.hasCurrentInventory && !ws.writing)
                    [ws selectLens:PPPharmacyFilterLensCategory category:category];
            }];
        }
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)selectLens:(PPPharmacyFilterLens)lens category:(NSString *)category {
    self.currentLens = lens;
    self.selectedCategoryName = category;
    [self updateOverview];
    [self applyFilter];
}

- (void)shortageTapped:(UIButton *)sender {
    if (!self.hasCurrentInventory || self.writing) return;
    self.searchField.text = self.searchQuery = @"";
    [self selectLens:(PPPharmacyFilterLens)sender.tag category:nil];
    [self.tableView setContentOffset:CGPointZero animated:!UIAccessibilityIsReduceMotionEnabled()];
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
        [self clearSaveNotice];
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
            [self loadPharmacyCompany];
            [self pp_reloadMedicines];
        }
    });
}

- (void)pp_reloadMedicines {
    [self clearSaveNotice];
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

- (NSString *)displayNameForBranch:(NSString *)identifier {
    if (!identifier.length) return nil;
    for (PPMarketplaceBranch *branch in self.officialBranches) {
        if (branch.active && !branch.deletedBranch && [branch.branchID isEqualToString:identifier]) return branch.displayName;
    }
    return nil;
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
    [self clearSaveNotice];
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
            if (medicine) [ws openBalanceForMedicine:medicine];
        };
        familyCell.onMemberOfferTapped = nil;
        familyCell.onStudioTapped = ^{
            if (![ws.medicineGroups containsObject:group]) return;
            PPVetMedicineModel *medicine = ws.medicineByID[group.defaultMember.itemID];
            [ws manageVariantsForMedicine:medicine];
        };
        [familyCell configureWithGroup:group];
        return familyCell;
    }
    PPPharmacyMedicineCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PharmaCardCell" forIndexPath:indexPath];
    PPVetMedicineModel *medicine = self.medicineByID[group.defaultMember.itemID];
    cell.contentView.hidden = !medicine.pharmacyScopeIsCurrent;
    if (cell.contentView.hidden) return cell;
    [cell configureWithMedicine:medicine width:tableView.bounds.size.width
                         branch:[self displayNameForBranch:medicine.inventoryBranch]];
    __weak typeof(self) ws = self;
    cell.openRecord = ^{ [ws openDetailForMedicine:medicine]; };
    cell.openBalance = ^{ [ws openBalanceForMedicine:medicine]; };
    cell.openVariants = ^{ [ws manageVariantsForMedicine:medicine]; };
    cell.openLots = ^{ [ws openLotsForMedicine:medicine]; };
    cell.openActions = ^{ [ws showActionsForMedicine:medicine]; };
    return cell;
}

- (void)manageVariantsForMedicine:(PPVetMedicineModel *)medicine {
    if (!medicine || self.presentedViewController || ![self canActOn:medicine stock:NO] ||
        !PPRxRequireOptions(self, medicine)) return;
    PPAccessoryVariantStudioHostController *studio = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:medicine.asPetAccessory];
    studio.pharmacyPresentation = YES;
    studio.pharmacyBranchDisplayName = [self displayNameForBranch:medicine.inventoryBranch];
    __weak typeof(self) ws = self;
    studio.onInventoryReloadRequired = ^{
        if (medicine.pharmacyScopeIsCurrent) [ws pp_reloadMedicines];
    };
    studio.onSaved = ^(PetAccessory *saved) {
        if (!PPPharmacyAcceptVariant(medicine, saved)) return;
        [medicine applyVariantAccessory:saved];
        [ws pp_reloadMedicines];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:studio];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)showActionsForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:NO] || self.presentedViewController) return;
    [self endSearchEditing];
    __weak typeof(self) ws = self;
    PPRxOptionSheet *sheet = [[PPRxOptionSheet alloc] initWithHeading:kLang(@"PharmacyAdmin_Manage")];
    [sheet.options addArrangedSubview:PPRxItemHeading(medicine, [self displayNameForBranch:medicine.inventoryBranch])];
    [sheet.options setCustomSpacing:14 afterView:sheet.options.arrangedSubviews.lastObject];
    [sheet addRow:kLang(@"Rx_Details") symbol:@"list.bullet" selected:NO perform:^{ [ws openDetailForMedicine:medicine]; }];
    [sheet addRow:kLang(@"Pharmacy_Edit_Title") symbol:@"pencil" selected:NO perform:^{ [ws editMedicine:medicine]; }];
    if (PPRxCanManageOptions(medicine)) {
        [sheet addRow:kLang(@"Rx_ManageOptions") symbol:@"square.stack.3d.up" selected:NO perform:^{ [ws manageVariantsForMedicine:medicine]; }];
    }
    if (!medicine.usesTrackedStock) {
        [sheet addRow:kLang(@"Rx_Adjust") symbol:@"shippingbox" selected:NO perform:^{ [ws openQuickStockForMedicine:medicine]; }];
        if (!medicine.usesOfficialCatalog && medicine.stockQuantity > 0 && self.officialBranches.count > 1) {
            [sheet addRow:kLang(@"Rx_TransferBranch") symbol:@"arrow.left.arrow.right" selected:NO perform:^{ [ws transferMedicine:medicine]; }];
        }
    }
    [sheet addRow:kLang(@"PharmacyAdmin_LotsExpiry") symbol:@"square.stack" selected:NO perform:^{ [ws openLotsForMedicine:medicine]; }];
    if (!medicine.usesTrackedStock) {
        UIButton *plus = [sheet addRow:kLang(@"Rx_PlusOne") symbol:@"plus" selected:NO perform:^{ [ws quickAdjustStockForMedicine:medicine delta:1]; }];
        plus.enabled = medicine.stockQuantity < PPRxMaxUnits;
        UIButton *minus = [sheet addRow:kLang(@"Rx_MinusOne") symbol:@"minus" selected:NO perform:^{ [ws quickAdjustStockForMedicine:medicine delta:-1]; }];
        minus.enabled = medicine.stockQuantity > 0;
    }
    if (!medicine.productFamilyId.length) {
        BOOL listed = medicine.isPublished && !medicine.isDisabled;
        [sheet addRow:listed ? kLang(@"Rx_Hide") : kLang(@"Rx_Show") symbol:listed ? @"eye.slash" : @"eye"
            selected:NO perform:^{ [ws toggleVisibilityForMedicine:medicine]; }];
    }
    [self presentViewController:sheet animated:YES completion:nil];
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
    NSMutableArray<PPMarketplaceBranch *> *targets = [NSMutableArray array];
    PPMarketplaceBranch *source = nil;
    for (PPMarketplaceBranch *branch in self.officialBranches) {
        if (!branch.active || branch.deletedBranch || !branch.branchID.length) continue;
        if ([branch.branchID isEqualToString:medicine.inventoryBranch]) source = branch;
        else [targets addObject:branch];
    }
    if (!source || !targets.count || medicine.stockQuantity <= 0) return;
    NSString *sourceName = source.displayName.length ? source.displayName : source.branchID;
    PPPharmacyQuickStockSheet *sheet = [[PPPharmacyQuickStockSheet alloc] initWithMedicine:medicine onUpdated:nil];
    sheet.branchDisplayName = sourceName;
    sheet.transferTargets = targets;
    sheet.submitTransfer = ^(NSString *destination, NSInteger quantity, NSString *commandID) {
            __strong typeof(ws) self = ws;
            if (generation != self.inventoryRequestGeneration || ![self canActOn:medicine stock:YES] ||
                medicine.revision != revision || quantity <= 0 || quantity > medicine.stockQuantity) return;
            [self performWrite:medicine command:^(void (^done)(BOOL, NSString *, NSError *)) {
                [PPProviderMarketplaceManager.sharedManager transferStock:medicine.medicineID branchID:medicine.inventoryBranch
                    destination:destination quantity:quantity expectedRevision:revision commandID:commandID
                    completion:^(BOOL ok, NSString *message, NSError *error) {
                        done(ok, message, error);
                        if (ok && !error) {
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (medicine.pharmacyScopeIsCurrent) [PPHUD showSuccess:kLang(@"Rx_TransferDone") subtitle:nil];
                            });
                        }
                    }];
            }];
        };
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)quickAdjustStockForMedicine:(PPVetMedicineModel *)medicine delta:(NSInteger)delta {
    if (![self canActOn:medicine stock:YES] || (delta > 0 && medicine.stockQuantity >= PPRxMaxUnits)) return;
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
        subtitle:[NSString stringWithFormat:@"%@\n\n%@", PPRxItemName(medicine), kLang(@"Rx_OfficialScope")] placeholder:nil confirmButton:listed ? kLang(@"Rx_Hide") : kLang(@"Rx_Show")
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
    editor.branchDisplayName = [self displayNameForBranch:medicine ? medicine.inventoryBranch : self.selectedOfficialBranchID];
    editor.onConfirmedSave = ^(PPVetMedicineModel *saved) { [ws showSaveNotice:saved]; };
    PPRxConnectEditorLots(editor, ^{ [ws pp_reloadMedicines]; });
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
    detail.branchDisplayName = [self displayNameForBranch:medicine.inventoryBranch];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)openBalanceForMedicine:(PPVetMedicineModel *)medicine {
    if (medicine.usesTrackedStock) {
        [self openLotsForMedicine:medicine];
    } else {
        [self openQuickStockForMedicine:medicine];
    }
}

- (void)openLotsForMedicine:(PPVetMedicineModel *)medicine {
    if (![self canActOn:medicine stock:NO]) return;
    __weak typeof(self) ws = self;
    PPRxPresentLots(self, medicine, [self displayNameForBranch:medicine.inventoryBranch], ^{
        [ws pp_reloadMedicines];
    });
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
    sheet.branchDisplayName = [self displayNameForBranch:medicine.inventoryBranch];
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
