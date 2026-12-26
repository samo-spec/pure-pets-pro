//
//  PPProviderSupportChatsViewController.m
//  PurePetsPro
//

#import "PPProviderSupportChatsViewController.h"
#import "ChatThreadModel.h"
#import "PPUserMessagesViewController.h"
#import "Language.h"
#import "Styling.h"
#import "UserModel.h"
#import "UIImageView+WebCache.h"
#import <FirebaseFirestore/FirebaseFirestore.h>
#import "PPProSessionCoordinator.h"
@import FirebaseFunctions;
#import "PPToast.h"
#import "PPDesignTokens.h"
#import "UIViewController+PPNavBar.h"

static NSString *PPChatTrimmedString(id value)
{
    if (![value isKindOfClass:NSString.class]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *PPChatInitialForName(NSString *name)
{
    NSString *trimmed = PPChatTrimmedString(name);
    if (trimmed.length == 0) return @"?";
    NSRange firstCharacterRange = [trimmed rangeOfComposedCharacterSequenceAtIndex:0];
    return [[trimmed substringWithRange:firstCharacterRange] uppercaseString];
}

static NSString *PPChatLocalizedParticipantType(NSString *participantType)
{
    if ([participantType isEqualToString:PPChatParticipantTypeConsole]) {
        return kLang(@"ch_identity_console");
    }
    if ([participantType isEqualToString:PPChatParticipantTypeProvider]) {
        return kLang(@"ch_identity_provider");
    }
    return kLang(@"ch_identity_user");
}

static NSString *PPChatThreadIDFromMessage(FIRDocumentSnapshot *doc, NSDictionary *payload)
{
    NSString *threadID = doc.reference.parent.parent.documentID ?: @"";
    if (threadID.length > 0) return threadID;
    threadID = PPChatTrimmedString(payload[@"threadID"]);
    if (threadID.length > 0) return threadID;
    threadID = PPChatTrimmedString(payload[@"threadId"]);
    if (threadID.length > 0) return threadID;
    threadID = PPChatTrimmedString(payload[@"chatID"]);
    if (threadID.length > 0) return threadID;
    return PPChatTrimmedString(payload[@"chatId"]);
}

static UILabel *PPInboxLabel(UIFont *font, UIFontTextStyle style, UIColor *color)
{
    UILabel *label = [UILabel new];
    label.font = PPScaledFont(font, style);
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    label.numberOfLines = 0;
    return label;
}

static NSString *PPInboxCount(NSInteger count) {
    static NSNumberFormatter *formatter;
    NSString *language = Language.isRTL ? @"ar" : @"en";
    if (!formatter || ![formatter.locale.localeIdentifier isEqualToString:language]) {
        formatter = [NSNumberFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:language];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
    }
    return [formatter stringFromNumber:@(count)];
}

static BOOL PPInboxIsSupport(ChatThreadModel *thread)
{
    return [thread.conversationType.lowercaseString isEqualToString:@"provider_support"] ||
           [thread.ID hasPrefix:@"provider_support_"];
}

#pragma mark - Conversation row

@interface PPProviderSupportChatCell : UITableViewCell
@property (nonatomic, strong) UIImageView *portrait;
@property (nonatomic, strong) UILabel *initial;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *role;
@property (nonatomic, strong) UILabel *preview;
@property (nonatomic, strong) UILabel *time;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UIStackView *identity;
@property (nonatomic, strong) UIStackView *bodyStack;
@property (nonatomic, strong) UIStackView *metadata;
@property (nonatomic, copy) NSString *representedID;
- (void)configure:(ChatThreadModel *)thread official:(BOOL)official subtitle:(NSString *)subtitle
             time:(NSString *)time fullDate:(NSString *)fullDate unread:(NSInteger)unread;
@end

@implementation PPProviderSupportChatCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = UIColor.ppSurface;
    self.contentView.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.separatorInset = Language.isRTL ? UIEdgeInsetsMake(0, 0, 0, 72) : UIEdgeInsetsMake(0, 72, 0, 0);

    self.portrait = [UIImageView new];
    self.portrait.layer.cornerRadius = 22;
    self.portrait.clipsToBounds = YES;
    self.initial = PPInboxLabel([Styling fontBold:20], UIFontTextStyleHeadline, UIColor.ppAccentText);
    self.initial.textAlignment = NSTextAlignmentCenter;
    self.initial.translatesAutoresizingMaskIntoConstraints = NO;
    self.initial.numberOfLines = 1;
    self.initial.adjustsFontSizeToFitWidth = YES;
    [self.portrait addSubview:self.initial];
    self.name = PPInboxLabel([Styling fontBold:19], UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    self.role = PPInboxLabel([Styling fontMedium:14], UIFontTextStyleCaption1, UIColor.ppTextSecondary);
    self.preview = PPInboxLabel([Styling fontMedium:17], UIFontTextStyleBody, UIColor.ppTextSecondary);
    self.time = PPInboxLabel([Styling fontMedium:14], UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    self.badge = PPInboxLabel([Styling fontBold:14], UIFontTextStyleCaption1, UIColor.whiteColor);
    self.badge.textAlignment = NSTextAlignmentCenter;
    self.badge.backgroundColor = UIColor.ppPrimary;
    self.badge.layer.cornerRadius = 11;
    self.badge.clipsToBounds = YES;
    self.badge.numberOfLines = 1;
    self.identity = [[UIStackView alloc] initWithArrangedSubviews:@[self.name, self.role]];
    self.identity.spacing = 6;
    UIStackView *copy = [[UIStackView alloc] initWithArrangedSubviews:@[self.identity, self.preview]];
    copy.axis = UILayoutConstraintAxisVertical;
    copy.spacing = 3;
    self.metadata = [[UIStackView alloc] initWithArrangedSubviews:@[self.time, self.badge]];
    self.metadata.spacing = 5;
    self.bodyStack = [[UIStackView alloc] initWithArrangedSubviews:@[copy, self.metadata]];
    self.bodyStack.spacing = 8;
    [self.role setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [self.role setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    [self.time setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 2 forAxis:UILayoutConstraintAxisHorizontal];
    [self.time setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [self.badge setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[self.portrait, self.bodyStack]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:row];
    NSLayoutConstraint *badgeWidth = [self.badge.widthAnchor constraintGreaterThanOrEqualToConstant:22];
    badgeWidth.priority = 999;
    NSLayoutConstraint *badgeHeight = [self.badge.heightAnchor constraintGreaterThanOrEqualToConstant:22];
    badgeHeight.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [row.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14],
        [row.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14],
        [self.portrait.widthAnchor constraintEqualToConstant:44],
        [self.portrait.heightAnchor constraintEqualToConstant:44],
        [self.initial.leadingAnchor constraintEqualToAnchor:self.portrait.leadingAnchor constant:3],
        [self.initial.trailingAnchor constraintEqualToAnchor:self.portrait.trailingAnchor constant:-3],
        [self.initial.centerYAnchor constraintEqualToAnchor:self.portrait.centerYAnchor],
        badgeWidth, badgeHeight
    ]];
    return self;
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    [self.portrait sd_cancelCurrentImageLoad];
    [PPPeekabooOverlay hideFrom:self.portrait];
    self.representedID = nil;
    self.portrait.image = nil;
    self.initial.hidden = NO;
}

- (void)configure:(ChatThreadModel *)thread official:(BOOL)official subtitle:(NSString *)subtitle
             time:(NSString *)time fullDate:(NSString *)fullDate unread:(NSInteger)unread
{
    BOOL expanded = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    self.identity.axis = expanded ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.identity.alignment = expanded ? UIStackViewAlignmentLeading : UIStackViewAlignmentFirstBaseline;
    self.identity.spacing = expanded ? 2 : 6;
    self.bodyStack.axis = expanded ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.bodyStack.alignment = expanded ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    self.metadata.axis = expanded ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    self.metadata.alignment = expanded ? UIStackViewAlignmentCenter : UIStackViewAlignmentTrailing;
    self.metadata.hidden = !time.length && unread <= 0;
    self.name.text = official ? kLang(@"ch_partner_support_title") : PPChatTrimmedString(thread.otherUser.PPBestDisplayName);
    if (!self.name.text.length || (!official && [self.name.text isEqualToString:thread.otherUser.ID])) self.name.text = kLang(@"ch_provider_customer_fallback");
    self.role.text = official ? nil : PPChatLocalizedParticipantType(thread.participantType);
    self.role.hidden = official;
    self.preview.text = subtitle;
    self.preview.numberOfLines = expanded ? 0 : 2;
    self.preview.textColor = unread > 0 ? UIColor.ppTextPrimary : UIColor.ppTextSecondary;
    self.time.text = time;
    self.time.hidden = !time.length;
    self.time.textColor = unread > 0 ? UIColor.ppAccentText : UIColor.ppTextSecondary;
    self.badge.hidden = unread <= 0;
    self.badge.text = unread > 0 ? [NSString stringWithFormat:@" %@ ", PPInboxCount(unread)] : nil;
    self.representedID = thread.ID;
    [self.portrait sd_cancelCurrentImageLoad];
    [PPPeekabooOverlay hideFrom:self.portrait];
    self.portrait.image = nil;
    self.initial.hidden = official;
    if (official) {
        self.portrait.contentMode = UIViewContentModeCenter;
        self.portrait.backgroundColor = UIColor.ppPrimary;
        self.portrait.tintColor = UIColor.whiteColor;
        self.portrait.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
        self.portrait.image = [UIImage systemImageNamed:@"headset"] ?: [UIImage systemImageNamed:@"headphones"];
    } else {
        self.portrait.contentMode = UIViewContentModeScaleAspectFill;
        self.portrait.backgroundColor = [thread.participantType isEqualToString:PPChatParticipantTypeProvider]
            ? UIColor.ppQuietLilac : UIColor.ppMineralBeige;
        self.initial.textColor = UIColor.ppTextPrimary;
        self.initial.text = PPChatInitialForName(self.name.text);
        NSURL *url = thread.otherUser.UserImageUrl;
        if (!url && thread.supportPhotoURLString.length) url = [NSURL URLWithString:thread.supportPhotoURLString];
        if (url) {
            NSString *representedID = thread.ID;
            self.initial.hidden = YES;
            [PPPeekabooOverlay showAvatarWithName:self.name.text on:self.portrait];
            __weak typeof(self) weakSelf = self;
            [self.portrait sd_setImageWithURL:url placeholderImage:nil completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                [PPPeekabooOverlay hideFrom:strongSelf.portrait];
                if ([strongSelf.representedID isEqualToString:representedID]) strongSelf.initial.hidden = image != nil;
            }];
        }
    }
    NSMutableArray *spoken = [NSMutableArray arrayWithObject:self.name.text];
    if (self.role.text.length) [spoken addObject:self.role.text];
    if (subtitle.length) [spoken addObject:subtitle];
    if (fullDate.length) [spoken addObject:fullDate];
    if (unread > 0) [spoken addObject:[NSString stringWithFormat:kLang(@"ch_inbox_unread_count"), PPInboxCount(unread)]];
    self.accessibilityLabel = [spoken componentsJoinedByString:@", "];
}

@end


#pragma mark - Inbox

@interface PPProviderSupportChatsViewController ()
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISegmentedControl *filter;
@property (nonatomic, strong) UILabel *peopleTitle;
@property (nonatomic, strong) UILabel *summary;
@property (nonatomic, strong) UIStackView *heading;
@property (nonatomic, strong) UIView *peopleHeader;
@property (nonatomic) CGFloat headerWidth;
@property (nonatomic, strong) UIStackView *emptyStateView;
@property (nonatomic, strong) UILabel *stateText;
@property (nonatomic, strong) UIButton *retry;
@property (nonatomic, strong) NSDateFormatter *timeFormatter;
@property (nonatomic, strong) NSDateFormatter *dayFormatter;
@property (nonatomic, strong) NSDateFormatter *fullFormatter;
@property (nonatomic, copy) NSArray<ChatThreadModel *> *supportThreads;
@property (nonatomic, copy) NSArray<ChatThreadModel *> *officialThreads;
@property (nonatomic, copy) NSArray<ChatThreadModel *> *people;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *unreadCountsByThreadID;
@property (nonatomic, strong) NSMutableSet<NSString *> *loadingParticipantIDs;
@property (nonatomic, strong) NSMutableSet<NSString *> *resolvedParticipantIDs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UserModel *> *participantUsersByID;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *participantTypesByID;
@property (nonatomic, strong) id<FIRListenerRegistration> threadsListener;
@property (nonatomic, strong) id<FIRListenerRegistration> messagesListener;
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, copy) NSString *teardownKey;
@property (nonatomic) NSUInteger sessionGeneration;
@property (nonatomic) NSUInteger observation;
@property (nonatomic) BOOL observing;
@property (nonatomic) BOOL isLoading;
@property (nonatomic) BOOL hasError;
@property (nonatomic) BOOL countsFailed;
@property (nonatomic) BOOL isOpeningPartnerSupport;
@property (nonatomic) BOOL sessionEnded;
@property (nonatomic) BOOL needsContactRow;
@end

@implementation PPProviderSupportChatsViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.owner = PPProSessionCoordinator.shared.activeUID ?: @"";
    self.sessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    self.supportThreads = @[];
    self.loadingParticipantIDs = [NSMutableSet set];
    self.resolvedParticipantIDs = [NSMutableSet set];
    self.participantUsersByID = [NSMutableDictionary dictionary];
    self.participantTypesByID = [NSMutableDictionary dictionary];
    self.view.backgroundColor = UIColor.ppBackground;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    self.timeFormatter = [NSDateFormatter new];
    self.dayFormatter = [NSDateFormatter new];
    self.fullFormatter = [NSDateFormatter new];
    for (NSDateFormatter *formatter in @[self.timeFormatter, self.dayFormatter, self.fullFormatter]) {
        formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar" : @"en"];
    }
    self.timeFormatter.timeStyle = NSDateFormatterShortStyle;
    self.dayFormatter.dateStyle = NSDateFormatterShortStyle;
    self.dayFormatter.doesRelativeDateFormatting = YES;
    self.fullFormatter.dateStyle = NSDateFormatterFullStyle;
    self.fullFormatter.timeStyle = NSDateFormatterShortStyle;
    [self pp_buildInbox];
    __weak typeof(self) weakSelf = self;
    self.teardownKey = [@"support.inbox." stringByAppendingString:NSUUID.UUID.UUIDString];
    [PPProSessionCoordinator.shared registerSessionTeardownHandler:^(__unused NSString *reason) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf pp_endSession]; });
    } forKey:self.teardownKey];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self pp_navBarApplyBase:PPNavBarBaseLayoutAuto button:nil title:kLang(@"ch_inbox_title") showBack:YES];
    if (!self.observing) [self pp_retryLoadingChats];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    [self pp_stopObserving];
}

- (void)dealloc
{
    [_threadsListener remove];
    [_messagesListener remove];
    if (_teardownKey.length) [PPProSessionCoordinator.shared unregisterSessionTeardownHandlerForKey:_teardownKey];
}

- (BOOL)pp_active
{
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    return !self.sessionEnded && self.owner.length && self.sessionGeneration == session.sessionGeneration &&
           [self.owner isEqualToString:session.activeUID] && !session.isSuspendedOrLocked && !session.isTransitionInProgress;
}

- (BOOL)pp_current:(NSUInteger)epoch
{
    return self.observing && self.observation == epoch && [self pp_active];
}

- (void)pp_stopObserving
{
    self.observing = NO;
    self.observation++;
    [self.threadsListener remove];
    [self.messagesListener remove];
    self.threadsListener = nil;
    self.messagesListener = nil;
    self.isOpeningPartnerSupport = NO;
    [self.loadingParticipantIDs removeAllObjects];
    [self.tableView.refreshControl endRefreshing];
}

- (void)pp_endSession
{
    [self pp_stopObserving];
    self.sessionEnded = YES;
    self.supportThreads = @[];
    self.unreadCountsByThreadID = nil;
    [self.participantUsersByID removeAllObjects];
    [self.participantTypesByID removeAllObjects];
    [self.resolvedParticipantIDs removeAllObjects];
    [self pp_reloadInbox];
}

- (void)pp_buildInbox
{
    UITableView *table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView = table;
    table.translatesAutoresizingMaskIntoConstraints = NO;
    table.backgroundColor = UIColor.clearColor;
    table.rowHeight = UITableViewAutomaticDimension;
    table.estimatedRowHeight = 84;
    table.sectionHeaderHeight = UITableViewAutomaticDimension;
    table.estimatedSectionHeaderHeight = 62;
    table.separatorColor = UIColor.ppSeparator;
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.accessibilityIdentifier = @"support.inbox";
    [table registerClass:PPProviderSupportChatCell.class forCellReuseIdentifier:@"thread"];
    table.refreshControl = [UIRefreshControl new];
    [table.refreshControl addTarget:self action:@selector(pp_retryLoadingChats) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:table];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [table.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [table.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];

    self.peopleTitle = PPInboxLabel([Styling fontBold:19], UIFontTextStyleHeadline, UIColor.ppTextPrimary);
    self.peopleTitle.text = kLang(@"ch_inbox_people");
    self.peopleTitle.accessibilityTraits = UIAccessibilityTraitHeader;
    self.summary = PPInboxLabel([Styling fontMedium:14], UIFontTextStyleFootnote, UIColor.ppTextSecondary);
    UIStackView *caption = [[UIStackView alloc] initWithArrangedSubviews:@[self.peopleTitle, self.summary]];
    caption.axis = UILayoutConstraintAxisVertical;
    caption.spacing = 2;
    self.filter = [[UISegmentedControl alloc] initWithItems:@[kLang(@"ch_inbox_all"), kLang(@"ch_inbox_unread")]];
    self.filter.selectedSegmentIndex = 0;
    self.filter.accessibilityIdentifier = @"support.inbox.filter";
    [self.filter addTarget:self action:@selector(pp_reloadInbox) forControlEvents:UIControlEventValueChanged];
    self.heading = [[UIStackView alloc] initWithArrangedSubviews:@[caption, self.filter]];
    self.heading.spacing = 10;
    self.peopleHeader = [UIView new];
    self.heading.translatesAutoresizingMaskIntoConstraints = NO;
    [self.peopleHeader addSubview:self.heading];
    [NSLayoutConstraint activateConstraints:@[
        [self.heading.topAnchor constraintEqualToAnchor:self.peopleHeader.topAnchor constant:10],
        [self.heading.bottomAnchor constraintEqualToAnchor:self.peopleHeader.bottomAnchor constant:-8],
        [self.heading.leadingAnchor constraintEqualToAnchor:self.peopleHeader.leadingAnchor constant:4],
        [self.heading.trailingAnchor constraintEqualToAnchor:self.peopleHeader.trailingAnchor constant:-4]
    ]];
    [self pp_updateFilterLayout];
    [self.filter.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [self.filter.widthAnchor constraintGreaterThanOrEqualToConstant:142].active = YES;

    self.stateText = PPInboxLabel([Styling fontMedium:17], UIFontTextStyleBody, UIColor.ppTextSecondary);
    self.stateText.textAlignment = NSTextAlignmentCenter;
    self.retry = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.retry setTitle:kLang(@"TryAgain") forState:UIControlStateNormal];
    [self.retry setTitleColor:UIColor.ppAccentText forState:UIControlStateNormal];
    self.retry.titleLabel.font = PPScaledFont([Styling fontBold:17], UIFontTextStyleBody);
    self.retry.titleLabel.adjustsFontForContentSizeCategory = YES;
    [self.retry addTarget:self action:@selector(pp_retryLoadingChats) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *target = [self.retry.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    target.priority = 999;
    target.active = YES;
    self.emptyStateView = [[UIStackView alloc] initWithArrangedSubviews:@[self.stateText, self.retry]];
    self.emptyStateView.axis = UILayoutConstraintAxisVertical;
    self.emptyStateView.spacing = 6;
    self.emptyStateView.layoutMarginsRelativeArrangement = YES;
    self.emptyStateView.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 28, 24, 28);
    table.delegate = self;
    table.dataSource = self;
}

- (void)pp_updateFilterLayout
{
    self.headerWidth = CGRectGetWidth(self.view.bounds);
    UIFont *font = PPScaledFont([Styling fontBold:16], UIFontTextStyleSubheadline);
    BOOL vertical = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ||
                    self.headerWidth < 370 || self.peopleTitle.font.pointSize > 21;
    self.heading.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.heading.alignment = vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    // Native segments are single-line. Keep their full labels visible at accessibility sizes.
    CGFloat segmentWidth = MAX(1, (self.headerWidth - 92) / 2);
    CGFloat longest = MAX([kLang(@"ch_inbox_all") sizeWithAttributes:@{NSFontAttributeName:font}].width,
                          [kLang(@"ch_inbox_unread") sizeWithAttributes:@{NSFontAttributeName:font}].width);
    if (longest > segmentWidth) font = [font fontWithSize:font.pointSize * segmentWidth / longest];
    [self.filter setTitleTextAttributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:UIColor.ppTextSecondary}
                              forState:UIControlStateNormal];
    [self.filter setTitleTextAttributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:UIColor.ppAccentText}
                              forState:UIControlStateSelected];
    [self.filter setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    if (!self.tableView || [self.traitCollection.preferredContentSizeCategory isEqualToString:previousTraitCollection.preferredContentSizeCategory]) return;
    [self pp_updateFilterLayout];
    [self pp_reloadInbox];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (self.heading && self.headerWidth != CGRectGetWidth(self.view.bounds)) {
        [self pp_updateFilterLayout];
        [self.tableView reloadData];
    }
    if (self.emptyStateView && self.tableView.tableFooterView == self.emptyStateView) [self pp_sizeFooter];
}

- (void)pp_sizeFooter
{
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (width <= 0) return;
    CGFloat height = ceil([self.emptyStateView systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                                            withHorizontalFittingPriority:UILayoutPriorityRequired
                                                  verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    if (CGSizeEqualToSize(self.emptyStateView.frame.size, CGSizeMake(width, height))) return;
    self.emptyStateView.frame = CGRectMake(0, 0, width, height);
    self.tableView.tableFooterView = self.emptyStateView;
}

- (void)pp_reloadInbox
{
    NSMutableArray<ChatThreadModel *> *official = [NSMutableArray array];
    NSMutableArray<ChatThreadModel *> *people = [NSMutableArray array];
    NSInteger total = 0, unread = 0;
    BOOL canFilter = self.unreadCountsByThreadID != nil && !self.countsFailed;
    self.filter.enabled = canFilter && !self.hasError;
    if (self.hasError || self.countsFailed) self.filter.selectedSegmentIndex = 0;
    BOOL unreadOnly = canFilter && self.filter.selectedSegmentIndex == 1;
    NSString *canonical = [@"provider_support_" stringByAppendingString:self.owner];
    for (ChatThreadModel *thread in self.supportThreads) {
        if (PPInboxIsSupport(thread)) {
            if ([thread.ID isEqualToString:canonical]) [official insertObject:thread atIndex:0];
            else [official addObject:thread];
            continue;
        }
        total++;
        BOOL hasUnread = self.unreadCountsByThreadID[thread.ID].integerValue > 0;
        if (hasUnread) unread++;
        if (!unreadOnly || hasUnread) [people addObject:thread];
    }
    ChatThreadModel *first = official.firstObject;
    self.needsContactRow = ![first.ID isEqualToString:canonical];
    self.officialThreads = official;
    self.people = people;
    self.summary.hidden = self.sessionEnded || self.hasError || (self.isLoading && !total);
    self.summary.text = canFilter ? [NSString stringWithFormat:kLang(@"ch_inbox_summary"), PPInboxCount(total), PPInboxCount(unread)]
                                  : [NSString stringWithFormat:kLang(@"ch_inbox_total"), PPInboxCount(total)];
    NSString *state = nil;
    if (self.sessionEnded) state = kLang(@"ch_inbox_session");
    else if (self.hasError) state = kLang(@"ch_provider_support_error");
    else if (self.isLoading && !people.count) state = kLang(@"ch_provider_support_loading");
    else if (self.countsFailed) state = kLang(@"ch_inbox_counts_error");
    else if (!people.count) state = unreadOnly ? kLang(@"ch_inbox_all_read") : kLang(@"ch_inbox_empty");
    self.stateText.text = state;
    self.retry.hidden = self.sessionEnded || !(self.hasError || self.countsFailed);
    if (state.length) {
        [self pp_sizeFooter];
        self.tableView.tableFooterView = self.emptyStateView;
    } else {
        self.tableView.tableFooterView = nil;
    }
    [self.tableView reloadData];
}

- (void)pp_retryLoadingChats
{
    if (self.isOpeningPartnerSupport) {
        [self.tableView.refreshControl endRefreshing];
        return;
    }
    [self pp_stopObserving];
    if (![self pp_active]) { [self pp_endSession]; return; }
    self.observing = YES;
    self.isLoading = YES;
    self.hasError = NO;
    self.countsFailed = NO;
    [self pp_reloadInbox];
    [self pp_startObservingChats];
    [self pp_startObservingUnreadMessages];
}

#pragma mark - Query Scope

- (void)pp_startObservingChats
{
    if (self.threadsListener) return;
    NSString *providerUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (providerUID.length == 0 || !db) {
        self.supportThreads = @[];
        self.isLoading = NO;
        self.hasError = YES;
        [self.tableView.refreshControl endRefreshing];
        [self pp_reloadInbox];
        return;
    }

    // Uses deployed composite index (members ARRAY_CONTAINS, timestamp DESCENDING)
    // so both sides of Partner <-> Partner, Partner <-> Customer, and Partner <-> Support
    // threads appear reliably in the Pro inbox.
    FIRQuery *query =
    [[[db collectionWithPath:@"Chats"]
      queryWhereField:@"members" arrayContains:providerUID]
     queryOrderedByField:@"timestamp" descending:YES];

    __weak typeof(self) weakSelf = self;
    NSUInteger epoch = self.observation;
    self.threadsListener = [query addSnapshotListener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (![strongSelf pp_current:epoch]) return;
            [strongSelf.tableView.refreshControl endRefreshing];
            strongSelf.isLoading = NO;
            if (error || !snapshot) {
                strongSelf.hasError = YES;
                strongSelf.supportThreads = @[];
                [strongSelf pp_reloadInbox];
                return;
            }

            strongSelf.hasError = NO;
            NSMutableArray<ChatThreadModel *> *threads = [NSMutableArray array];
            for (FIRDocumentSnapshot *doc in snapshot.documents) {
                if (!doc.exists) continue;
                NSDictionary *data = doc.data ?: @{};
                NSString *convType = [PPChatTrimmedString(data[@"conversationType"]) lowercaseString];
                if ([convType isEqualToString:@"user_support"] || [convType isEqualToString:@"support"]) {
                    continue;
                }
                ChatThreadModel *thread = [[ChatThreadModel alloc] initWithDictionary:data];
                thread.ID = doc.documentID;
                if ([thread.binnedBy containsObject:providerUID]) continue;
                if (!thread.lastMessage.length && [data[@"lastMessageType"] isKindOfClass:NSNumber.class]) {
                    switch ([data[@"lastMessageType"] integerValue]) {
                        case 1: thread.lastMessage = kLang(@"ch_support_image"); break;
                        case 2: thread.lastMessage = kLang(@"ch_provider_voice_message"); break;
                        case 3: thread.lastMessage = kLang(@"ch_support_video"); break;
                        case 4: thread.lastMessage = kLang(@"ch_support_file"); break;
                        default: break;
                    }
                }
                if (PPInboxIsSupport(thread)) [strongSelf pp_applyPartnerIdentity:thread];
                [threads addObject:thread];
            }
            strongSelf.supportThreads = threads.copy;
            [strongSelf pp_hydrateParticipantProfilesForThreads:strongSelf.supportThreads];
            [strongSelf pp_reloadInbox];
        });
    }];
}

- (void)pp_hydrateParticipantProfilesForThreads:(NSArray<ChatThreadModel *> *)threads
{
    NSUInteger epoch = self.observation;
    for (ChatThreadModel *thread in threads) {
        if (PPInboxIsSupport(thread)) continue;
        NSString *participantID = PPChatTrimmedString(thread.otherUser.ID);
        if (participantID.length == 0) {
            continue;
        }

        if ([self.resolvedParticipantIDs containsObject:participantID]) {
            UserModel *cachedUser = self.participantUsersByID[participantID];
            NSString *cachedType = self.participantTypesByID[participantID];
            if (cachedUser) thread.otherUser = cachedUser;
            if (cachedType.length > 0) thread.participantType = cachedType;
            continue;
        }
        if ([self.loadingParticipantIDs containsObject:participantID]) continue;

        FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
        if (!db) continue;
        [self.loadingParticipantIDs addObject:participantID];
        FIRDocumentReference *profileRef = [[db collectionWithPath:@"UsersCol"] documentWithPath:participantID];
        __weak typeof(self) weakSelf = self;
        [profileRef getDocumentWithCompletion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (![strongSelf pp_current:epoch]) return;

                [strongSelf.loadingParticipantIDs removeObject:participantID];
                if (error) return;
                [strongSelf.resolvedParticipantIDs addObject:participantID];
                if (!snapshot.exists) {
                    strongSelf.participantTypesByID[participantID] = PPChatParticipantTypeForProfile(nil, thread.sourcePlatform);
                    return;
                }

                NSDictionary *profile = snapshot.data ?: @{};
                UserModel *resolvedUser = [[UserModel alloc] initWithSnapshot:snapshot];
                // A display profile must never replace the member ID used for routing and sends.
                resolvedUser.ID = participantID;
                NSString *resolvedType = PPChatParticipantTypeForProfile(profile, thread.sourcePlatform);
                strongSelf.participantUsersByID[participantID] = resolvedUser;
                strongSelf.participantTypesByID[participantID] = resolvedType;
                for (ChatThreadModel *candidate in strongSelf.supportThreads) {
                    if (PPInboxIsSupport(candidate)) continue;
                    if (![PPChatTrimmedString(candidate.otherUser.ID) isEqualToString:participantID]) continue;

                    UserModel *fallbackUser = candidate.otherUser;
                    if (!resolvedUser.PPBestDisplayName.length || [resolvedUser.PPBestDisplayName isEqualToString:participantID]) {
                        resolvedUser.UserName = fallbackUser.PPBestDisplayName;
                    }
                    if (!resolvedUser.UserImageUrl && fallbackUser.UserImageUrl) {
                        resolvedUser.UserImageUrl = fallbackUser.UserImageUrl;
                    }
                    candidate.otherUser = resolvedUser;
                    candidate.participantType = resolvedType;
                }
                [strongSelf.tableView reloadData];
            });
        }];
    }
}

- (void)pp_startObservingUnreadMessages
{
    if (self.messagesListener) return;
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (currentUID.length == 0 || !db) {
        self.countsFailed = YES;
        self.unreadCountsByThreadID = nil;
        [self pp_reloadInbox];
        return;
    }

    // Use the composite collection-group index (receiverID + status)
    // that matches the consumer iOS app's ChManager global unread listener.
    // status < 3 means Sending(0), Sent(1), or Delivered(2) — all unread.
    FIRQuery *query =
    [[[db
       collectionGroupWithID:@"Messages"]
      queryWhereField:@"receiverID" isEqualTo:currentUID]
     queryWhereField:@"status" isLessThan:@(3)];

    __weak typeof(self) weakSelf = self;
    NSUInteger epoch = self.observation;
    self.messagesListener = [query addSnapshotListener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (![strongSelf pp_current:epoch]) return;
            strongSelf.countsFailed = error != nil || !snapshot;
            NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
            if (!error && snapshot) {
                for (FIRDocumentSnapshot *doc in snapshot.documents) {
                    if (!doc.exists) continue;
                    NSDictionary *data = doc.data ?: @{};

                    NSString *threadID = PPChatThreadIDFromMessage(doc, data);
                    if (threadID.length == 0) continue;
                    NSInteger current = [counts[threadID] integerValue];
                    counts[threadID] = @(current + 1);
                }
            }
            strongSelf.unreadCountsByThreadID = strongSelf.countsFailed ? nil : counts;
            [strongSelf pp_reloadInbox];
        });
    }];
}

#pragma mark - Partner support

- (void)pp_applyPartnerIdentity:(ChatThreadModel *)thread
{
    thread.conversationType = @"provider_support";
    thread.supportThread = YES;
    thread.participantType = PPChatParticipantTypeConsole;
    UserModel *official = [UserModel new];
    official.ID = thread.supportUserID.length ? thread.supportUserID : thread.otherUser.ID;
    official.UserName = kLang(@"ch_partner_support_title");
    thread.otherUser = official;
}

- (void)pp_openThread:(ChatThreadModel *)thread
{
    if (![self pp_active] || !self.observing || self.navigationController.topViewController != self ||
        !thread.ID.length || ![thread.memberIDs containsObject:self.owner]) return;
    PPUserMessagesViewController *messages = [[PPUserMessagesViewController alloc] initForInboxWithChatThread:thread];
    messages.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:messages animated:YES];
}

- (void)pp_finishOpeningPartnerSupport:(ChatThreadModel *)thread
{
    self.isOpeningPartnerSupport = NO;
    [self.tableView reloadData];
    if (self.navigationController.topViewController != self) return;
    if (!thread) {
        [PPToast toast:kLang(@"ch_partner_support_open_error")];
        return;
    }
    [self pp_applyPartnerIdentity:thread];
    [self pp_openThread:thread];
}

- (void)pp_openPartnerSupportChat
{
    if (self.isOpeningPartnerSupport || ![self pp_active]) return;
    FIRFunctions *functions = PPProSessionCoordinator.shared.activeFunctions;
    FIRFirestore *db = PPProSessionCoordinator.shared.activeFirestore;
    if (!functions || !db) {
        [self pp_finishOpeningPartnerSupport:nil];
        return;
    }

    NSUInteger epoch = self.observation;
    self.isOpeningPartnerSupport = YES;
    [self.tableView reloadData];
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"supportChatCommand"];
    callable.timeoutInterval = 30.0;
    NSDictionary *payload = @{
        @"action": @"create_or_get",
        @"conversationType": @"provider_support",
        @"sourceApp": @"pro_ios",
        @"sourcePlatform": @"ios"
    };
    __weak typeof(self) weakSelf = self;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) inbox = weakSelf;
            if (![inbox pp_current:epoch]) return;
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            NSString *threadID = PPChatTrimmedString(data[@"threadId"]);
            if (error || ![data[@"ok"] isEqual:@YES] ||
                ![threadID isEqualToString:[@"provider_support_" stringByAppendingString:inbox.owner]]) {
                [inbox pp_finishOpeningPartnerSupport:nil];
                return;
            }
            // Never invent a conversation or a recipient if the server read fails.
            FIRDocumentReference *ref = [[db collectionWithPath:@"Chats"] documentWithPath:threadID];
            [ref getDocumentWithCompletion:^(FIRDocumentSnapshot *snapshot, NSError *fetchError) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) current = weakSelf;
                    if (![current pp_current:epoch]) return;
                    ChatThreadModel *thread = nil;
                    if (!fetchError && snapshot.exists && [snapshot.documentID isEqualToString:threadID]) {
                        thread = [[ChatThreadModel alloc] initWithDictionary:snapshot.data];
                        thread.ID = snapshot.documentID;
                        if (![thread.memberIDs containsObject:current.owner] || !PPInboxIsSupport(thread) ||
                            (thread.customerId.length && ![thread.customerId isEqualToString:current.owner])) {
                            thread = nil;
                        }
                    }
                    [current pp_finishOpeningPartnerSupport:thread];
                });
            }];
        });
    }];
}

#pragma mark - Inbox sections

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return self.sessionEnded ? 0 : 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == 0) return self.officialThreads.count + (self.needsContactRow ? 1 : 0);
    return self.people.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return section == 0 ? 8 : UITableViewAutomaticDimension;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return 6;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section
{
    return section == 1 ? self.peopleHeader : nil;
}

- (ChatThreadModel *)pp_threadAtIndexPath:(NSIndexPath *)path
{
    NSArray *threads = path.section == 0 ? self.officialThreads : self.people;
    NSInteger row = path.row - (path.section == 0 && self.needsContactRow ? 1 : 0);
    return row >= 0 && row < (NSInteger)threads.count ? threads[row] : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path
{
    PPProviderSupportChatCell *cell = [tableView dequeueReusableCellWithIdentifier:@"thread" forIndexPath:path];
    ChatThreadModel *thread = [self pp_threadAtIndexPath:path];
    BOOL official = path.section == 0;
    NSDate *date = thread.lastMessageAt ?: thread.timestamp;
    NSString *time = nil;
    if (date) {
        NSDateFormatter *formatter = [NSCalendar.currentCalendar isDateInToday:date] ? self.timeFormatter : self.dayFormatter;
        time = [formatter stringFromDate:date];
    }
    NSString *preview = PPChatTrimmedString(thread.lastMessage);
    if (!preview.length) preview = official ? kLang(@"ch_partner_support_cta") : kLang(@"ch_provider_no_messages");
    BOOL opening = official && path.row == 0 && self.isOpeningPartnerSupport;
    if (opening) preview = kLang(@"ch_partner_support_opening");
    NSInteger unread = thread.ID.length ? self.unreadCountsByThreadID[thread.ID].integerValue : 0;
    [cell configure:thread official:official subtitle:preview time:time
           fullDate:date ? [self.fullFormatter stringFromDate:date] : nil unread:unread];
    cell.accessibilityIdentifier = official ? @"support.inbox.partner" : @"support.inbox.person";
    cell.accessibilityTraits = UIAccessibilityTraitButton | (opening ? UIAccessibilityTraitNotEnabled : 0);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path
{
    [tableView deselectRowAtIndexPath:path animated:!UIAccessibilityIsReduceMotionEnabled()];
    if (![self pp_current:self.observation] || self.navigationController.topViewController != self) return;
    PPProviderSupportChatCell *cell = (PPProviderSupportChatCell *)[tableView cellForRowAtIndexPath:path];
    if (!cell) return;
    ChatThreadModel *thread = [self pp_threadAtIndexPath:path];
    if (path.section == 0 && path.row == 0) {
        if (self.isOpeningPartnerSupport) return;
        if (self.needsContactRow && !cell.representedID) {
            [self pp_openPartnerSupportChat];
            return;
        }
    }
    if ([cell.representedID isEqualToString:thread.ID]) [self pp_openThread:thread];
}

@end
