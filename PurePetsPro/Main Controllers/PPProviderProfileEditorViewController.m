//
//  PPProviderProfileEditorViewController.m
//  PurePetsPro
//
//  Provider-scoped editor. Media remains a draft until the company save succeeds.

#import "PPProviderProfileEditorViewController.h"

#import <PhotosUI/PhotosUI.h>
#import "PPProProfileSettingsViewController.h"
#import "FUManager.h"
#import "PPAlertHelper.h"
#import "PPFirebaseCompat.h"
#import "PPFunc.h"
#import "PPHUD.h"
#import "PPProviderApplicationManager.h"
#import "PPToast.h"
#import "Styling.h"
#import "TOCropViewController.h"
#import "CitiesManager.h"
#import "PPDesignTokens.h"
#import "Language.h"
#import "PurePetsPro-Swift.h"

typedef NS_ENUM(NSInteger, PPProviderProfileEditorPickerMode) {
    PPProviderProfileEditorPickerModeNone = 0,
    PPProviderProfileEditorPickerModeAvatar = 1,
    PPProviderProfileEditorPickerModeCovers = 2,
};

static NSDictionary *PPProviderProfileEditorCityOption(NSString *value, NSString *titleKey) {
    return @{
        @"value": value ?: @"",
        @"titleKey": titleKey ?: @"",
    };
}

static NSArray<NSDictionary *> *PPProviderProfileEditorCityOptions(void) {
    NSArray<CityModel *> *cities = [CitiesManager.shared citiesForCurrentCountry];
    NSMutableArray<NSDictionary *> *options = [NSMutableArray array];
    for (CityModel *city in cities) {
        NSString *cityID = [NSString stringWithFormat:@"%ld", (long)city.cityID];
        NSString *title = Language.isRTL ? city.arName : city.enName;
        [options addObject:PPProviderProfileEditorCityOption(cityID, title)];
    }
    return options.copy;
}

static NSDictionary *PPProviderProfileEditorCityOptionForID(NSString *cityID) {
    NSString *safeID = PPSafeString(cityID);
    for (NSDictionary *option in PPProviderProfileEditorCityOptions()) {
        if ([PPSafeString(option[@"value"]) isEqualToString:safeID]) {
            return option;
        }
    }
    return nil;
}

static BOOL PPProviderProfileEditorStorageErrorLooksFinalized(NSError *error) {
    if (!error) return NO;
    NSString *desc = PPSafeString(error.localizedDescription);
    return [desc containsString:@"already completed"] || [desc containsString:@"finalized"];
}

#pragma mark - Qatar City Selection Sheet Modal

@interface PPProviderProfileEditorCitySheetViewController : UIViewController <UITableViewDelegate, UITableViewDataSource>
- (instancetype)initWithSelectedCity:(NSString *)selectedCity
                          completion:(void(^)(NSString *cityID))completion;
@end

@implementation PPProviderProfileEditorCitySheetViewController {
    NSString *_selectedCity;
    NSArray<NSDictionary *> *_options;
    void (^_completion)(NSString *cityID);
    UITableView *_tableView;
}

- (instancetype)initWithSelectedCity:(NSString *)selectedCity
                          completion:(void(^)(NSString *cityID))completion {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _selectedCity = [PPSafeString(selectedCity) copy];
        _options = PPProviderProfileEditorCityOptions();
        _completion = [completion copy];
        self.modalPresentationStyle = UIModalPresentationPageSheet;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(citiesDidUpdate:)
                                                     name:CitiesManagerDidUpdateNotification
                                                   object:nil];
    }
    return self;
}

- (void)citiesDidUpdate:(NSNotification *)note {
    _options = PPProviderProfileEditorCityOptions();
    if (_tableView) {
        [_tableView reloadData];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = self.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent],
                          [UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 28.0;
    }

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[Styling fontBold:20.0]];
    titleLabel.adjustsFontForContentSizeCategory = YES;
    titleLabel.numberOfLines = 0;
    titleLabel.textColor = PrimaryTextClr;
    titleLabel.textAlignment = [Language alignmentForCurrentLanguage];
    titleLabel.text = kLang(@"ProviderProfileEditor_CitySheetTitle");
    [self.view addSubview:titleLabel];

    UILabel *subtitleLabel = [[UILabel alloc] init];
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    subtitleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[Styling fontRegular:15.0]];
    subtitleLabel.adjustsFontForContentSizeCategory = YES;
    subtitleLabel.textColor = SeconderyTextClr;
    subtitleLabel.textAlignment = [Language alignmentForCurrentLanguage];
    subtitleLabel.numberOfLines = 0;
    subtitleLabel.text = kLang(@"ProviderProfileEditor_CitySheetSubtitle");
    [self.view addSubview:subtitleLabel];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 56.0;
    [self.view addSubview:_tableView];

    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:18.0],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20.0],
        [titleLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20.0],

        [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:6.0],
        [subtitleLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [subtitleLabel.trailingAnchor constraintEqualToAnchor:titleLabel.trailingAnchor],

        [_tableView.topAnchor constraintEqualToAnchor:subtitleLabel.bottomAnchor constant:14.0],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _options.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cityCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"cityCell"];
        cell.backgroundColor = [UIColor ppSurface];
        cell.textLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[Styling fontMedium:17.0]];
        cell.textLabel.adjustsFontForContentSizeCategory = YES;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.textColor = PrimaryTextClr;
    }
    NSDictionary *option = _options[indexPath.row];
    cell.textLabel.text = option[@"titleKey"];
    BOOL selected = [PPSafeString(option[@"value"]) isEqualToString:_selectedCity];
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : UIAccessibilityTraitNone);
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.tintColor = AppPrimaryClr;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *option = _options[indexPath.row];
    if (_completion) {
        _completion(option[@"value"]);
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - Main Provider Profile Editor Controller

static NSArray<NSString *> *PPProviderProfileEditorCleanStringArray(id raw) {
    if (![raw isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (id item in (NSArray *)raw) {
        if ([item isKindOfClass:NSString.class]) {
            NSString *trimmed = [((NSString *)item) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (trimmed.length > 0) {
                [result addObject:trimmed];
            }
        }
    }
    return result.copy;
}

@interface PPProviderProfileEditorViewController () <PHPickerViewControllerDelegate, TOCropViewControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) PPProviderProfileEditorHostController *hostingController;
@property (nonatomic, strong) NSMutableArray<NSString *> *coverImageURLs;
@property (nonatomic, copy) NSString *currentDisplayName;
@property (nonatomic, copy) NSString *currentPhone;
@property (nonatomic, copy) NSString *selectedCityID;
@property (nonatomic, copy) NSString *currentAvatarURLString;
@property (nonatomic, strong) NSMutableArray<NSString *> *persistedCoverImageURLs;
@property (nonatomic, copy) NSString *persistedDisplayName;
@property (nonatomic, copy) NSString *persistedPhone;
@property (nonatomic, copy) NSString *persistedCityID;
@property (nonatomic, copy) NSString *persistedAvatarURLString;
@property (nonatomic, assign) PPProviderType providerType;
@property (nonatomic, copy) NSString *providerProfileID;
@property (nonatomic, copy) NSString *logoPickerProfileID;

@property (nonatomic, assign) BOOL isSaving;
@property (nonatomic, assign) BOOL isUploadingAvatar;
@property (nonatomic, assign) BOOL isUploadingCovers;
@property (nonatomic, copy) NSString *editorUID;
@property (nonatomic, assign) NSUInteger editorGeneration;
@property (nonatomic, assign) NSUInteger observationGeneration;
@property (nonatomic, assign) BOOL profileAvailable;
@property (nonatomic, assign) BOOL loadingProfile;
@property (nonatomic, copy) NSArray<PPProviderProfile *> *companies;
@property (nonatomic, assign) BOOL didHydrateProviderProfile;
@property (nonatomic, assign) BOOL didUserModifyAvatar;
@property (nonatomic, assign) BOOL didUserModifyCovers;
@property (nonatomic, assign) PPProviderProfileEditorPickerMode pickerMode;

@property (nonatomic, strong) id<FIRListenerRegistration> providerStateListener;
@property (nonatomic, strong, nullable) FIRStorageUploadTask *activeAvatarUploadTask;
@property (nonatomic, strong) NSHashTable<FIRStorageUploadTask *> *activeCoverUploadTasks;
@end

@implementation PPProviderProfileEditorViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    self.coverImageURLs = [NSMutableArray array];
    self.persistedCoverImageURLs = [NSMutableArray array];
    self.currentDisplayName = @"";
    self.currentPhone = @"";
    self.selectedCityID = @"";
    self.currentAvatarURLString = @"";
    self.persistedDisplayName = @"";
    self.persistedPhone = @"";
    self.persistedCityID = @"";
    self.persistedAvatarURLString = @"";
    self.providerType = PPProviderTypeUnspecified;
    self.providerProfileID = @"";
    self.activeCoverUploadTasks = [NSHashTable weakObjectsHashTable];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleSessionDidSuspend:)
                                                 name:PPProSessionDidSuspendNotification
                                               object:nil];

    self.editorUID = [self pp_currentAuthUID];
    self.editorGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    self.loadingProfile = YES;

    __weak typeof(self) weakSelf = self;
    PPProviderProfileEditorSnapshot *snapshot = [self pp_currentSnapshot];
    self.hostingController = [PPProviderProfileEditorHostingBridge makeViewControllerWithSnapshot:snapshot
                                                                                           onSave:^(NSString *displayName, NSString *phone, NSString *cityID, NSString *avatarURL, NSArray<NSString *> *coverURLs) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_saveWithDisplayName:displayName phone:phone cityID:cityID avatarURL:avatarURL coverURLs:coverURLs];
    }
                                                                                    onChangeAvatar:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_changeAvatarTapped];
    }
                                                                                       onAddCover:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_addCoverTapped];
    }
                                                                                    onRemoveCover:^(NSInteger index) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_removeCoverAtIndex:index];
    }
                                                                                     onChangeCity:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_changeCityTapped];
    }
                                                                                onOpenUserProfile:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_openUserProfileSettings];
    }
                                                                                        onDismiss:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.navigationController && strongSelf.navigationController.viewControllers.count > 1) {
            [strongSelf.navigationController popViewControllerAnimated:YES];
        } else {
            [strongSelf dismissViewControllerAnimated:YES completion:nil];
        }
    }];

    self.hostingController.onRetry = ^{ [weakSelf pp_startListening]; };
    self.hostingController.onSelectCompany = ^(NSString *profileID) {
        [weakSelf pp_selectCompanyWithID:profileID];
    };
    [self addChildViewController:self.hostingController];
    [self.view addSubview:self.hostingController.view];
    self.hostingController.view.translatesAutoresizingMaskIntoConstraints = NO;
    self.hostingController.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    [NSLayoutConstraint activateConstraints:@[
        [self.hostingController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.hostingController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.hostingController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.hostingController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self.hostingController didMoveToParentViewController:self];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_resumeSession:)
                                                 name:PPProSessionDidCommitNotification object:nil];
    [self pp_startListening];
}

- (void)pp_resumeSession:(NSNotification *)note {
    if (![[self pp_currentAuthUID] isEqualToString:self.editorUID]) return;
    self.editorGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    [self pp_startListening];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController) {
        [self.navigationController setNavigationBarHidden:YES animated:animated];
    }
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
}

- (void)pp_handleSessionDidSuspend:(NSNotification *)note {
    [self.activeAvatarUploadTask cancel];
    self.activeAvatarUploadTask = nil;
    for (FIRStorageUploadTask *task in self.activeCoverUploadTasks.allObjects) {
        [task cancel];
    }
    [self.activeCoverUploadTasks removeAllObjects];
    self.isUploadingAvatar = NO;
    self.isUploadingCovers = NO;
    [self.providerStateListener remove];
    self.providerStateListener = nil;
    self.isSaving = NO;
    self.profileAvailable = NO;
    self.observationGeneration++;
    self.companies = @[];
    self.logoPickerProfileID = nil;
    self.loadingProfile = NO;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    [self.hostingController didFinishSaving];
    [PPHUD dismiss];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.activeAvatarUploadTask cancel];
    self.activeAvatarUploadTask = nil;
    for (FIRStorageUploadTask *task in self.activeCoverUploadTasks.allObjects) {
        [task cancel];
    }
    [self.providerStateListener remove];
    self.providerStateListener = nil;
}

#pragma mark - Navigation to User Profile

- (void)pp_openUserProfileSettings {
    [PPFunc pp_playTapEffect];
    [self pp_restoreDraft];
    for (UIViewController *existing in self.navigationController.viewControllers.reverseObjectEnumerator) {
        if ([existing isKindOfClass:PPProProfileSettingsViewController.class]) {
            [self.navigationController popToViewController:existing animated:YES];
            return;
        }
    }
    PPProProfileSettingsViewController *controller = [[PPProProfileSettingsViewController alloc] init];
    [self.navigationController pushViewController:controller animated:YES];
}

#pragma mark - Data & Snapshot

- (NSString *)pp_currentAuthUID {
    return [PPProSessionCoordinator.shared activeUID] ?: @"";
}

- (BOOL)pp_ownsSession {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    return self.editorUID.length && self.editorGeneration == session.sessionGeneration &&
        [session.activeUID isEqualToString:self.editorUID] && [session.currentUser.uid isEqualToString:self.editorUID] &&
        !session.isSuspendedOrLocked;
}

- (PPProviderProfileEditorSnapshot *)pp_currentSnapshot {
    NSString *displayName = self.currentDisplayName;
    NSString *phone = self.currentPhone;
    NSString *cityID = self.selectedCityID ?: @"";
    NSString *cityTitle = [self pp_localizedCityTitleForID:cityID];
    NSString *providerTypeTitle = [PPProviderApplicationManager localizedTitleForProviderType:self.providerType];
    BOOL hasActiveProfile = self.profileAvailable && [self pp_ownsSession];

    PPProviderProfileEditorSnapshot *snapshot = [[PPProviderProfileEditorSnapshot alloc] initWithDisplayName:displayName ?: @""
                                                                  phone:phone ?: @""
                                                                 cityID:cityID ?: @""
                                                              cityTitle:cityTitle ?: @""
                                                      providerTypeTitle:providerTypeTitle ?: @""
                                                              avatarURL:self.currentAvatarURLString.length ? self.currentAvatarURLString : nil
                                                              coverURLs:self.coverImageURLs.copy ?: @[]
                                                       hasActiveProfile:hasActiveProfile
                                                            statusTitle:hasActiveProfile ? kLang(@"ProviderStatusActive") : @""
                                                   persistedDisplayName:self.persistedDisplayName ?: @""
                                                         persistedPhone:self.persistedPhone ?: @""
                                                        persistedCityID:self.persistedCityID ?: @""
                                                     persistedAvatarURL:self.persistedAvatarURLString.length ? self.persistedAvatarURLString : nil
                                                     persistedCoverURLs:self.persistedCoverImageURLs.copy ?: @[]
                                                      isUploadingAvatar:self.isUploadingAvatar
                                                      isUploadingCovers:self.isUploadingCovers];
    snapshot.loadingProfile = self.loadingProfile;
    snapshot.companyID = self.providerProfileID ?: @"";
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    NSMutableArray<NSString *> *subtitles = [NSMutableArray array];
    NSMutableArray<NSString *> *symbols = [NSMutableArray array];
    for (PPProviderProfile *company in self.companies) {
        NSString *type = [PPProviderApplicationManager localizedTitleForProviderType:company.providerType] ?: @"";
        NSString *name = company.companyName.length ? company.companyName : type;
        NSString *subtitle = company.companyName.length ? type : @"";
        NSString *symbol = [PPProviderApplicationManager symbolNameForProviderType:company.providerType] ?: @"building.2.fill";
        [titles addObject:name ?: @""];
        [subtitles addObject:subtitle ?: @""];
        [symbols addObject:symbol];
    }
    snapshot.companyTitles = titles;
    snapshot.companySubtitles = subtitles;
    snapshot.companySymbols = symbols;
    snapshot.companyIDs = [self.companies valueForKey:@"profileID"] ?: @[];
    return snapshot;
}

- (NSString *)pp_localizedCityTitleForID:(NSString *)cityID {
    if (cityID.length == 0) return @"";
    for (NSDictionary *option in PPProviderProfileEditorCityOptions()) {
        if ([PPSafeString(option[@"value"]) isEqualToString:cityID]) {
            return PPSafeString(option[@"titleKey"]);
        }
    }
    // Legacy profiles can contain a city name instead of a directory identifier.
    return [cityID rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound ? cityID : @"";
}

- (void)pp_removeCoverAtIndex:(NSInteger)index {
    if (!self.profileAvailable || self.isUploadingCovers || self.isSaving) return;
    if (index >= 0 && index < self.coverImageURLs.count) {
        self.didUserModifyCovers = YES;
        [self.coverImageURLs removeObjectAtIndex:index];
        [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    }
}

- (void)pp_startListening {
    [self.providerStateListener remove];
    NSUInteger token = ++self.observationGeneration;
    self.loadingProfile = YES;
    self.profileAvailable = NO;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    __weak typeof(self) weakSelf = self;
    self.providerStateListener = [[PPProviderApplicationManager shared] observeProviderStateForCurrentUser:^(PPProviderOnboardingState *state, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || token != self.observationGeneration) return;
        self.loadingProfile = NO;
        BOOL trusted = !error && [self pp_ownsSession] && [state.uid isEqualToString:self.editorUID] && state.initialDataAuthoritative;
        self.companies = trusted ? state.editableCompanyProfiles : @[];
        PPProviderProfile *match = nil;
        for (PPProviderProfile *candidate in self.companies) {
            if (!self.selectedProfileID.length || [candidate.profileID isEqualToString:self.selectedProfileID]) {
                match = candidate;
                break;
            }
        }
        if (!match) {
            self.profileAvailable = NO;
            [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
            return;
        }
        [self pp_applyCompany:match];
    }];
}

- (void)pp_selectCompanyWithID:(NSString *)profileID {
    if (self.isSaving || self.isUploadingCovers || self.isUploadingAvatar || ![self pp_ownsSession]) return;
    for (PPProviderProfile *profile in self.companies) {
        if ([profile.profileID isEqualToString:profileID]) {
            self.didHydrateProviderProfile = NO;
            [self pp_applyCompany:profile];
            return;
        }
    }
}

- (void)pp_restoreDraft {
    self.currentDisplayName = self.persistedDisplayName;
    self.currentPhone = self.persistedPhone;
    self.selectedCityID = self.persistedCityID;
    self.currentAvatarURLString = self.persistedAvatarURLString;
    self.coverImageURLs = self.persistedCoverImageURLs.mutableCopy;
    self.didUserModifyCovers = NO;
    self.didUserModifyAvatar = NO;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    [self.hostingController resetDraft];
}

- (void)pp_applyCompany:(PPProviderProfile *)profile {
    self.profileAvailable = YES;
    self.selectedProfileID = profile.profileID;
    self.providerType = profile.providerType;
    self.providerProfileID = profile.profileID;
    if (self.isSaving) return; // Only the callable receipt can confirm this draft.
    NSDictionary *business = profile.publicProfile ?: @{};
    NSDictionary *form = profile.form ?: @{};
    BOOL keepCity = self.didHydrateProviderProfile && ![self.selectedCityID isEqualToString:self.persistedCityID];
    self.persistedDisplayName = profile.companyName;
    self.persistedPhone = PPSafeString(business[@"contactPhone"]);
    if (!self.persistedPhone.length) self.persistedPhone = PPSafeString(form[@"phone"]);
    self.persistedCityID = PPSafeString(form[@"city"]);
    self.persistedAvatarURLString = profile.companyLogoURL;
    id covers = [business[@"coverImageUrls"] isKindOfClass:NSArray.class] ? business[@"coverImageUrls"] : form[@"imageRefs"];
    self.persistedCoverImageURLs = [PPProviderProfileEditorCleanStringArray(covers) mutableCopy];
    if (!self.didHydrateProviderProfile) {
        self.didHydrateProviderProfile = YES;
        [self pp_restoreDraft];
        return;
    }
    // SwiftUI retains dirty text while accepting clean-field updates.
    self.currentDisplayName = self.persistedDisplayName;
    self.currentPhone = self.persistedPhone;
    if (!keepCity) self.selectedCityID = self.persistedCityID;
    if (!self.didUserModifyAvatar) self.currentAvatarURLString = self.persistedAvatarURLString;
    if (!self.didUserModifyCovers) self.coverImageURLs = self.persistedCoverImageURLs.mutableCopy;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
}

- (void)pp_changeCityTapped {
    [PPFunc pp_playTapEffect];
    __weak typeof(self) weakSelf = self;
    PPProviderProfileEditorCitySheetViewController *sheet =
    [[PPProviderProfileEditorCitySheetViewController alloc] initWithSelectedCity:self.selectedCityID completion:^(NSString *cityID) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.selectedCityID = PPSafeString(cityID);
        [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
    }];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Photo Picking & Uploads

- (void)pp_changeAvatarTapped {
    [PPFunc pp_playTapEffect];
    self.logoPickerProfileID = self.providerProfileID;
    self.pickerMode = PPProviderProfileEditorPickerModeAvatar;
    [self pp_presentPhotoPickerWithSelectionLimit:1];
}

- (void)pp_addCoverTapped {
    [PPFunc pp_playTapEffect];
    if (self.coverImageURLs.count >= 5) return;
    NSInteger remaining = 5 - self.coverImageURLs.count;
    self.pickerMode = PPProviderProfileEditorPickerModeCovers;
    [self pp_presentPhotoPickerWithSelectionLimit:remaining];
}

- (void)pp_presentPhotoPickerWithSelectionLimit:(NSInteger)selectionLimit {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter imagesFilter];
        configuration.selectionLimit = selectionLimit;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0 || ![self pp_ownsSession] || !self.profileAvailable) return;

    if (self.pickerMode == PPProviderProfileEditorPickerModeAvatar) {
        NSItemProvider *provider = results.firstObject.itemProvider;
        __weak typeof(self) weakSelf = self;
        [self pp_loadImageFromProvider:provider completion:^(UIImage * _Nullable image) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!image) {
                [PPToast toast:kLang(@"ProviderProfileEditor_ImageLoadFailed") style:PPToastStyleError haptic:YES duration:1.4];
                return;
            }
            if ([strongSelf pp_ownsSession] && [strongSelf.logoPickerProfileID isEqualToString:strongSelf.providerProfileID]) {
                [PPFunc pp_presentCircularCropperWithImage:image fromController:strongSelf];
            }
        }];
        return;
    }

    NSUInteger uploadGeneration = self.editorGeneration;
    self.isUploadingCovers = YES;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    [PPHUD showIndeterminateIn:self.view title:kLang(@"ProviderProfileEditor_UploadingCovers") subtitle:nil];

    NSMutableArray *orderedSlots = [NSMutableArray arrayWithCapacity:results.count];
    for (NSInteger i = 0; i < results.count; i++) {
        [orderedSlots addObject:[NSNull null]];
    }
    dispatch_group_t group = dispatch_group_create();
    __block NSError *firstError = nil;

    for (NSInteger index = 0; index < results.count; index++) {
        dispatch_group_enter(group);
        NSItemProvider *provider = results[index].itemProvider;
        [self pp_loadImageFromProvider:provider completion:^(UIImage * _Nullable image) {
            if (!image || self.editorGeneration != uploadGeneration || ![self pp_ownsSession]) {
                if (!firstError) firstError = [NSError errorWithDomain:@"PPProviderProfileEditor" code:-1 userInfo:nil];
                dispatch_group_leave(group);
                return;
            }
            [self pp_uploadCoverImage:image indexOffset:index completion:^(NSString * _Nullable urlString, NSError * _Nullable error) {
                if (urlString.length > 0) {
                    @synchronized (orderedSlots) {
                        orderedSlots[index] = urlString;
                    }
                } else if (error && !firstError) {
                    firstError = error;
                }
                dispatch_group_leave(group);
            }];
        }];
    }

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.editorGeneration != uploadGeneration) return;
        strongSelf.isUploadingCovers = NO;
        [PPHUD dismiss];
        [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
        if (![strongSelf pp_ownsSession] || !strongSelf.profileAvailable) return;

        NSMutableArray<NSString *> *uploadedURLs = [NSMutableArray array];
        for (id item in orderedSlots) {
            if ([item isKindOfClass:NSString.class] && ((NSString *)item).length > 0) {
                [uploadedURLs addObject:item];
            }
        }

        if (uploadedURLs.count > 0) {
            strongSelf.didUserModifyCovers = YES;
            [strongSelf.coverImageURLs addObjectsFromArray:uploadedURLs];
            if (strongSelf.coverImageURLs.count > 5) {
                strongSelf.coverImageURLs = [[strongSelf.coverImageURLs subarrayWithRange:NSMakeRange(0, 5)] mutableCopy];
            }
            [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
        }
        if (firstError) {
            [PPToast toast:kLang(@"ProviderProfileEditor_CoverUploadFailed") style:PPToastStyleError haptic:YES duration:1.5];
        }
    });
}

- (void)pp_loadImageFromProvider:(NSItemProvider *)provider completion:(void(^)(UIImage * _Nullable image))completion {
    [provider loadDataRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSData * _Nullable data, NSError * _Nullable error) {
        UIImage *image = data.length > 0 ? [UIImage imageWithData:data] : nil;
        if (image) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(image);
            });
            return;
        }
        if ([provider canLoadObjectOfClass:[UIImage class]]) {
            [provider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading> _Nullable object, NSError * _Nullable loadErr) {
                UIImage *fallbackImage = [object isKindOfClass:[UIImage class]] ? (UIImage *)object : nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(fallbackImage);
                });
            }];
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil);
        });
    }];
}

- (void)cropViewController:(TOCropViewController *)cropViewController didFinishCancelled:(BOOL)cancelled {
    (void)cancelled;
    [cropViewController dismissViewControllerAnimated:YES completion:nil];
}

- (void)cropViewController:(TOCropViewController *)cropViewController didCropToCircularImage:(UIImage *)image withRect:(CGRect)cropRect angle:(NSInteger)angle {
    (void)cropRect;
    (void)angle;
    __weak typeof(self) weakSelf = self;
    [cropViewController dismissViewControllerAnimated:YES completion:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_uploadAvatarImage:image];
    }];
}

- (void)pp_uploadAvatarImage:(UIImage *)image {
    NSString *uid = [self pp_currentAuthUID];
    if (![self.logoPickerProfileID isEqualToString:self.providerProfileID] ||
        uid.length == 0 || ![self pp_ownsSession] || !self.profileAvailable || !image) {
        [PPToast toast:kLang(@"ProProfile_LogoFailed") style:PPToastStyleError haptic:YES duration:1.5];
        return;
    }

    NSUInteger uploadGeneration = self.editorGeneration;
    self.isUploadingAvatar = YES;
    [self.hostingController updateSnapshot:[self pp_currentSnapshot]];
    [PPHUD showIndeterminateIn:self.view title:kLang(@"ProProfile_UploadLogo") subtitle:nil];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        CGFloat maxDimension = 900.0;
        UIImage *scaledImage = image;
        if (image.size.width > maxDimension || image.size.height > maxDimension) {
            CGFloat ratio = maxDimension / MAX(image.size.width, image.size.height);
            CGSize target = CGSizeMake(image.size.width * ratio, image.size.height * ratio);
            UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
            [image drawInRect:CGRectMake(0.0, 0.0, target.width, target.height)];
            scaledImage = UIGraphicsGetImageFromCurrentImageContext() ?: image;
            UIGraphicsEndImageContext();
        }

        NSData *jpegData = UIImageJPEGRepresentation(scaledImage, 0.82);
        if (jpegData.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.isUploadingAvatar = NO;
                [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
                [PPHUD dismiss];
                [PPToast toast:kLang(@"ProProfile_LogoFailed") style:PPToastStyleError haptic:YES duration:1.5];
            });
            return;
        }

        FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
        if (!storage) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.isUploadingAvatar = NO;
                [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
                [PPHUD dismiss];
                [PPToast toast:kLang(@"ProProfile_LogoFailed") style:PPToastStyleError haptic:YES duration:1.5];
            });
            return;
        }
        NSString *path = [NSString stringWithFormat:@"uploads/users/%@/profile/company_logo_%@.jpg",
                          uid, NSUUID.UUID.UUIDString];
        FIRStorageReference *ref = [[storage reference] child:path];
        FIRStorageMetadata *metadata = [[FIRStorageMetadata alloc] init];
        metadata.contentType = @"image/jpeg";
        metadata.customMetadata = @{@"uploaded_by": uid};
        FIRStorageUploadTask *task = [ref putData:jpegData metadata:metadata];
        __block BOOL didFinish = NO;

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.activeAvatarUploadTask = task;
        });

        void (^finishOnMain)(NSString * _Nullable, NSError * _Nullable) = ^(NSString * _Nullable urlString, NSError * _Nullable error) {
            @synchronized (ref) {
                if (didFinish) return;
                didFinish = YES;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (strongSelf.editorGeneration != uploadGeneration) return;
                if (strongSelf.activeAvatarUploadTask == task) {
                    strongSelf.activeAvatarUploadTask = nil;
                }
                strongSelf.isUploadingAvatar = NO;
                [PPHUD dismiss];
                if (![strongSelf pp_ownsSession] || ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid] ||
                    [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
                    return;
                }
                if (urlString.length == 0 || error) {
                    [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
                    [PPToast toast:kLang(@"ProProfile_LogoFailed") style:PPToastStyleError haptic:YES duration:1.5];
                    return;
                }
                strongSelf.didUserModifyAvatar = YES;
                strongSelf.currentAvatarURLString = urlString;
                [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
            });
        };

        void (^resolveDownloadURL)(NSError * _Nullable) = ^(NSError * _Nullable fallbackError) {
            [ref downloadURLWithCompletion:^(NSURL * _Nullable URL, NSError * _Nullable error2) {
                NSString *resolved = PPSafeString(URL.absoluteString);
                if (resolved.length > 0) {
                    finishOnMain(resolved, nil);
                    return;
                }
                finishOnMain(nil, error2 ?: fallbackError ?: [NSError errorWithDomain:@"PPProviderProfileEditor" code:-44 userInfo:nil]);
            }];
        };

        [task observeStatus:FIRStorageTaskStatusSuccess handler:^(__unused FIRStorageTaskSnapshot *snapshot) {
            resolveDownloadURL(nil);
        }];
        [task observeStatus:FIRStorageTaskStatusFailure handler:^(FIRStorageTaskSnapshot *snapshot) {
            NSError *taskError = snapshot.error;
            if (PPProviderProfileEditorStorageErrorLooksFinalized(taskError)) {
                resolveDownloadURL(taskError);
                return;
            }
            finishOnMain(nil, taskError ?: [NSError errorWithDomain:@"PPProviderProfileEditor" code:-45 userInfo:nil]);
        }];
    });
}

- (void)pp_uploadCoverImage:(UIImage *)image
                indexOffset:(NSInteger)indexOffset
                 completion:(void(^)(NSString * _Nullable urlString, NSError * _Nullable error))completion {
    NSString *uid = [self pp_currentAuthUID];
    if (uid.length == 0 || ![self pp_ownsSession] || !self.profileAvailable || !image) {
        if (completion) completion(nil, [NSError errorWithDomain:@"PPProviderProfileEditor" code:-2 userInfo:nil]);
        return;
    }

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        CGFloat maxDimension = 1600.0;
        UIImage *scaledImage = image;
        if (image.size.width > maxDimension || image.size.height > maxDimension) {
            CGFloat ratio = maxDimension / MAX(image.size.width, image.size.height);
            CGSize target = CGSizeMake(image.size.width * ratio, image.size.height * ratio);
            UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
            [image drawInRect:CGRectMake(0.0, 0.0, target.width, target.height)];
            scaledImage = UIGraphicsGetImageFromCurrentImageContext() ?: image;
            UIGraphicsEndImageContext();
        }

        NSData *jpegData = UIImageJPEGRepresentation(scaledImage, 0.82);
        if (jpegData.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, [NSError errorWithDomain:@"PPProviderProfileEditor" code:-3 userInfo:nil]);
            });
            return;
        }

        FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
        if (!storage) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, [NSError errorWithDomain:@"PPProviderProfileEditor" code:-4 userInfo:nil]);
            });
            return;
        }
        NSString *path = [NSString stringWithFormat:@"uploads/users/%@/profile/company_cover_%@_%ld.jpg",
                          uid, NSUUID.UUID.UUIDString, (long)indexOffset];
        FIRStorageReference *ref = [[storage reference] child:path];
        FIRStorageMetadata *metadata = [[FIRStorageMetadata alloc] init];
        metadata.contentType = @"image/jpeg";
        metadata.customMetadata = @{@"uploaded_by": uid};
        FIRStorageUploadTask *task = [ref putData:jpegData metadata:metadata];
        __block BOOL didFinish = NO;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf.activeCoverUploadTasks addObject:task];
        });

        void (^finishOnMain)(NSString * _Nullable, NSError * _Nullable) = ^(NSString * _Nullable urlString, NSError * _Nullable error) {
            @synchronized (ref) {
                if (didFinish) return;
                didFinish = YES;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf) {
                    [strongSelf.activeCoverUploadTasks removeObject:task];
                }
                if (![strongSelf pp_ownsSession] || ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid] ||
                    [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
                    if (completion) completion(nil, [NSError errorWithDomain:@"PPProviderProfileEditor" code:-5 userInfo:nil]);
                    return;
                }
                if (completion) completion(urlString, error);
            });
        };

        void (^resolveDownloadURL)(NSError * _Nullable) = ^(NSError * _Nullable fallbackError) {
            [ref downloadURLWithCompletion:^(NSURL * _Nullable URL, NSError * _Nullable error) {
                NSString *resolved = PPSafeString(URL.absoluteString);
                if (resolved.length > 0) {
                    finishOnMain(resolved, nil);
                } else {
                    finishOnMain(nil, error ?: fallbackError);
                }
            }];
        };

        [task observeStatus:FIRStorageTaskStatusSuccess handler:^(__unused FIRStorageTaskSnapshot *snapshot) {
            resolveDownloadURL(nil);
        }];
        [task observeStatus:FIRStorageTaskStatusFailure handler:^(FIRStorageTaskSnapshot *snapshot) {
            NSError *taskError = snapshot.error;
            if (PPProviderProfileEditorStorageErrorLooksFinalized(taskError)) {
                resolveDownloadURL(taskError);
                return;
            }
            finishOnMain(nil, taskError);
        }];
    });
}

#pragma mark - Save Operation

- (void)pp_saveWithDisplayName:(NSString *)displayName
                         phone:(NSString *)phone
                        cityID:(NSString *)cityID
                     avatarURL:(NSString *)avatarURL
                     coverURLs:(NSArray<NSString *> *)coverURLs {
    // Keep the last confirmed snapshot intact until this exact request is acknowledged.
    NSString *submittedDisplayName = [PPSafeString(displayName) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *submittedPhone = [PPSafeString(phone) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *submittedCity = PPSafeString(cityID);
    NSString *submittedAvatar = PPSafeString(avatarURL);
    NSArray<NSString *> *submittedCovers = coverURLs.copy ?: @[];

    if (!self.profileAvailable || ![self pp_ownsSession] || self.isUploadingCovers || self.isUploadingAvatar ||
        self.providerType == PPProviderTypeUnspecified || ![self.selectedProfileID isEqualToString:self.providerProfileID]) {
        [self.hostingController didFinishSaving];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProProfile_Unavailable")];
        return;
    }
    if (submittedDisplayName.length == 0) {
        [self.hostingController didFinishSaving];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProProfile_TradeRequired")];
        return;
    }
    if (submittedPhone.length == 0) {
        [self.hostingController didFinishSaving];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProviderProfileEditor_PhoneRequired")];
        return;
    }
    if (submittedCity.length == 0) {
        [self.hostingController didFinishSaving];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProviderProfileEditor_CityRequired")];
        return;
    }

    if (self.isSaving) return;
    NSString *saveUID = [self pp_currentAuthUID];
    NSUInteger saveGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    NSString *submittedProviderType = PPProviderTypeIdentifier(self.providerType);
    self.isSaving = YES;
    [self.view endEditing:YES];

    NSDictionary *payload = @{
        @"providerType": submittedProviderType,
        @"tradeName": submittedDisplayName,
        @"profileId": self.providerProfileID,
        @"phone": submittedPhone,
        @"city": submittedCity,
        @"avatarURL": submittedAvatar,
        @"coverImageUrls": submittedCovers,
    };

    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions || !saveUID.length || ![[PPProSessionCoordinator.shared currentUser].uid isEqualToString:saveUID]) {
        self.isSaving = NO;
        [self.hostingController didFinishSaving];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProviderProfileEditor_SessionExpired")];
        return;
    }

    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"updateMyProviderProfile"];
    callable.timeoutInterval = 30.0;

    __weak typeof(self) weakSelf = self;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || saveGeneration != PPProSessionCoordinator.shared.sessionGeneration ||
                ![[strongSelf pp_currentAuthUID] isEqualToString:saveUID] ||
                ![PPProviderTypeIdentifier(strongSelf.providerType) isEqualToString:submittedProviderType]) return;
            strongSelf.isSaving = NO;
            [strongSelf.hostingController didFinishSaving];

            NSDictionary *response = PPSafeDict(result.data);
            NSString *confirmedLogo = PPSafeString(response[@"avatarURL"]);
            BOOL validReceipt = [response[@"ok"] isKindOfClass:NSNumber.class] && [response[@"ok"] boolValue] &&
                [response[@"providerType"] isEqual:submittedProviderType] &&
                [response[@"profileId"] isEqual:[NSString stringWithFormat:@"%@_%@", saveUID, submittedProviderType]] &&
                [response[@"displayName"] isEqual:submittedDisplayName] &&
                [response[@"phone"] isEqual:submittedPhone] && [response[@"city"] isEqual:submittedCity] &&
                [response[@"avatarURL"] isKindOfClass:NSString.class] &&
                (!submittedAvatar.length || [confirmedLogo isEqualToString:submittedAvatar]) &&
                [response[@"coverImageUrls"] isEqual:submittedCovers];
            if (!error && !validReceipt) {
                [PPAlertHelper showErrorIn:strongSelf title:kLang(@"Error") subtitle:kLang(@"ProSettings_SaveUnconfirmed")];
                return;
            }
            if (error) {
                BOOL unavailable = error.code == 5 || error.code == 7 || error.code == 16;
                if (unavailable) {
                    strongSelf.profileAvailable = NO;
                    [strongSelf.hostingController updateSnapshot:[strongSelf pp_currentSnapshot]];
                }
                [PPAlertHelper showErrorIn:strongSelf title:kLang(@"Error")
                                  subtitle:kLang(unavailable ? @"ProProfile_Unavailable" : @"ProProfile_SaveFailed")];
                return;
            }

            strongSelf.persistedDisplayName = submittedDisplayName;
            strongSelf.persistedPhone = submittedPhone;
            strongSelf.persistedCityID = submittedCity;
            strongSelf.persistedAvatarURLString = confirmedLogo;
            strongSelf.persistedCoverImageURLs = submittedCovers.mutableCopy;
            [strongSelf pp_restoreDraft];
            [PPToast toast:kLang(@"ProviderProfileEditor_Saved") style:PPToastStyleSuccess haptic:YES duration:1.7];
        });
    }];
}

@end
