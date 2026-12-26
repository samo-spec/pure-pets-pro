//
//  PPUserMessagesViewController.m
//  PurePetsPro
//

#import "PPUserMessagesViewController.h"
#import "ChatThreadModel.h"
#import "Language.h"
#import "Styling.h"
#import "UserModel.h"
#import "PPChatInputBar.h"
#import "PPDesignTokens.h"
#import "PPProSessionCoordinator.h"
#import "PPToast.h"

@import Firebase;
@import FirebaseAuth;
@import FirebaseFirestore;
@import FirebaseFunctions;
@import FirebaseMessaging;

#import "PPFirebaseCompat.h"
#import "UIImageView+WebCache.h"
#import <FirebaseFirestore/FirebaseFirestore.h>
#import <FirebaseAuth/FirebaseAuth.h>
 
#import <AVFoundation/AVFoundation.h>
#import <math.h>
#import <IQKeyboardManager/IQKeyboardManager.h>

// Keep this lifecycle aligned with Pure Pets iOS ChatMessageStatus.
static const NSInteger PPMessageStatusSending = 0;
static const NSInteger PPMessageStatusSent = 1;
static const NSInteger PPMessageStatusDelivered = 2;
static const NSInteger PPMessageStatusRead = 3;
static const NSInteger PPMessageInitialPageLimit = 50;
static const NSInteger PPMessagePageStep = 50;

static NSString *PPMessageTrimmedString(id value)
{
    if (![value isKindOfClass:NSString.class]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSDate *PPMessageDateFromValue(id value)
{
    if ([value isKindOfClass:NSDate.class]) return (NSDate *)value;
    if ([value isKindOfClass:FIRTimestamp.class]) return [(FIRTimestamp *)value dateValue];
    if ([value isKindOfClass:NSNumber.class]) return [NSDate dateWithTimeIntervalSince1970:[(NSNumber *)value doubleValue]];
    return nil;
}

static NSInteger PPMessageStatusValue(id status)
{
    if ([status isKindOfClass:NSNumber.class]) return [(NSNumber *)status integerValue];
    NSString *normalized = [PPMessageTrimmedString(status) lowercaseString];
    if ([normalized isEqualToString:@"sending"]) return PPMessageStatusSending;
    if ([normalized isEqualToString:@"sent"]) return PPMessageStatusSent;
    if ([normalized isEqualToString:@"delivered"]) return PPMessageStatusDelivered;
    if ([normalized isEqualToString:@"read"]) return PPMessageStatusRead;
    return PPMessageStatusSent;
}

static UIFont *PPMessageScaledFont(UIFont *font, UIFontTextStyle textStyle)
{
    return PPScaledFont(font, textStyle);
}

static NSString *PPMessageStatusText(id status)
{
    NSInteger value = PPMessageStatusValue(status);
    if (value == PPMessageStatusRead) return kLang(@"ch_provider_message_read");
    if (value == PPMessageStatusDelivered) return kLang(@"ch_provider_message_delivered");
    if (value == PPMessageStatusSending) return kLang(@"ch_provider_message_sending");
    NSString *normalized = [PPMessageTrimmedString(status) lowercaseString];
    if ([normalized isEqualToString:@"failed"]) return kLang(@"ch_provider_message_failed");
    return kLang(@"ch_provider_message_sent");
}

static NSInteger PPMessageTypeValue(id value)
{
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value integerValue];
    NSString *text = [PPMessageTrimmedString(value) lowercaseString];
    if ([text isEqualToString:@"audio"] || [text isEqualToString:@"voice"]) return 2;
    if ([text isEqualToString:@"image"]) return 1;
    if ([text isEqualToString:@"video"]) return 3;
    if ([text isEqualToString:@"file"]) return 4;
    return 0;
}

static BOOL PPMessageIsAudioMessage(NSDictionary *message)
{
    if (PPMessageTypeValue(message[@"type"]) == 2) return YES;
    NSString *mimeType = [PPMessageTrimmedString(message[@"mimeType"] ?: message[@"mime_type"]) lowercaseString];
    if ([mimeType hasPrefix:@"audio/"]) return YES;
    NSString *fileURL = PPMessageTrimmedString(message[@"fileURL"] ?: message[@"file_url"]);
    return fileURL.length > 0 && ([fileURL.lowercaseString containsString:@".m4a"] || [fileURL.lowercaseString containsString:@"audio"]);
}

static NSString *PPMessageFileURLString(NSDictionary *message)
{
    return PPMessageTrimmedString(message[@"fileURL"] ?: message[@"file_url"]);
}

static NSTimeInterval PPMessageMediaDuration(NSDictionary *message)
{
    id value = message[@"mediaDuration"] ?: message[@"media_duration"];
    if ([value respondsToSelector:@selector(doubleValue)]) return [value doubleValue];
    return 0;
}

static NSString *PPMessageDurationText(NSTimeInterval duration)
{
    NSInteger total = MAX(0, (NSInteger)llround(duration));
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

static NSArray<NSNumber *> *PPMessageWaveformSamples(NSDictionary *message)
{
    id waveform = message[@"waveform"];
    if (![waveform isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSNumber *> *clean = [NSMutableArray array];
    for (id value in (NSArray *)waveform) {
        if ([value respondsToSelector:@selector(doubleValue)]) {
            [clean addObject:@(MAX(0.06, MIN(1.0, [value doubleValue])))];
        }
    }
    return clean;
}

static NSString *PPMessageCountText(NSInteger count)
{
    if (count <= 0) return kLang(@"ch_provider_no_messages");
    if (count == 1) return kLang(@"ch_provider_thread_one_message");
    return [NSString stringWithFormat:kLang(@"ch_provider_thread_messages_count_format"), (long)count];
}

static UIColor *PPMessageBackgroundColor(void)
{
    if (@available(iOS 13.0, *)) return [UIColor ppSurface];
    return AppBackgroundClr;
}

static UIColor *PPMessageSurfaceColor(void)
{
    return AppForgroundColr;
}

static UIColor *PPMessageMatteColor(void)
{
    return [UIColor ppBackground];
}

static UIColor *PPMessagePrimaryTextColor(void)
{
    return PrimaryTextClr;
}

static UIColor *PPMessageSecondaryTextColor(void)
{
    return SeconderyTextClr;
}

static NSString *PPMessageInitialForName(NSString *name)
{
    NSString *trimmed = PPMessageTrimmedString(name);
    if (trimmed.length == 0) return @"?";
    NSRange firstCharacterRange = [trimmed rangeOfComposedCharacterSequenceAtIndex:0];
    return [[trimmed substringWithRange:firstCharacterRange] uppercaseString];
}

static NSString *PPMessageLocalizedParticipantType(NSString *participantType)
{
    if ([participantType isEqualToString:PPChatParticipantTypeConsole]) {
        return kLang(@"ch_identity_console");
    }
    if ([participantType isEqualToString:PPChatParticipantTypeProvider]) {
        return kLang(@"ch_identity_provider");
    }
    return kLang(@"ch_identity_user");
}

static UIColor *PPMessageParticipantTypeColor(NSString *participantType)
{
    if ([participantType isEqualToString:PPChatParticipantTypeConsole]) {
        return [UIColor ppQuickActionCommunity];
    }
    if ([participantType isEqualToString:PPChatParticipantTypeProvider]) {
        return AppPrimaryClr;
    }
    return PPMessageSecondaryTextColor();
}

@interface PPMessageVoiceWaveformView : UIView
@property (nonatomic, copy) NSArray<NSNumber *> *samples;
@property (nonatomic, strong) UIColor *activeColor;
@property (nonatomic, strong) UIColor *inactiveColor;
@end

@implementation PPMessageVoiceWaveformView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _samples = @[];
        _activeColor = AppPrimaryClr;
        _inactiveColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.22];
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.isAccessibilityElement = NO;
    }
    return self;
}

- (void)setSamples:(NSArray<NSNumber *> *)samples
{
    _samples = [samples copy] ?: @[];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    NSInteger barCount = 24;
    CGFloat spacing = 3.0;
    CGFloat barWidth = MAX(2.0, floor((CGRectGetWidth(rect) - (spacing * (barCount - 1))) / barCount));
    CGFloat maxHeight = MAX(8.0, CGRectGetHeight(rect) * 0.76);
    CGFloat centerY = CGRectGetMidY(rect);
    BOOL isRTL = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;

    for (NSInteger index = 0; index < barCount; index++) {
        NSInteger sampleIndex = self.samples.count - barCount + index;
        BOOL hasSample = sampleIndex >= 0 && sampleIndex < (NSInteger)self.samples.count;
        CGFloat level = hasSample ? MAX(0.08, MIN(1.0, self.samples[sampleIndex].doubleValue)) : 0.12;
        CGFloat height = MAX(4.0, maxHeight * level);
        NSInteger visualIndex = isRTL ? (barCount - 1 - index) : index;
        CGRect barRect = CGRectMake(visualIndex * (barWidth + spacing), centerY - (height / 2.0), barWidth, height);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:barRect cornerRadius:barWidth / 2.0];
        UIColor *color = hasSample ? self.activeColor : self.inactiveColor;
        CGContextSetFillColorWithColor(ctx, color.CGColor);
        CGContextAddPath(ctx, path.CGPath);
        CGContextFillPath(ctx);
    }
}

@end

static NSString *const PPSupportMessageReuseID = @"PPSupportMessage";

@interface PPUserMessageCell : UITableViewCell
@property (nonatomic, strong) UILabel *dayLabel;
@property (nonatomic, copy) NSString *inboxSender;
@property (nonatomic, copy) NSString *spokenDate;
@property (nonatomic, strong) NSLayoutConstraint *mediaMinWidth;
@property (nonatomic, strong) NSLayoutConstraint *voiceMinWidth;
@property (nonatomic, strong) UIView *bubbleView;
@property (nonatomic, strong) UILabel *roleLabel;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIView *statusDotView;
@property (nonatomic, strong) UIView *audioContainerView;
@property (nonatomic, strong) UIButton *audioPlayButton;
@property (nonatomic, strong) PPMessageVoiceWaveformView *audioWaveformView;
@property (nonatomic, strong) UILabel *audioDurationLabel;
@property (nonatomic, strong) UIImageView *mediaImageView;
@property (nonatomic, strong) NSLayoutConstraint *bubbleLeadingConstraint;
@property (nonatomic, strong) NSLayoutConstraint *bubbleTrailingConstraint;
@property (nonatomic, strong) NSLayoutConstraint *bubbleMaxWidthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *timeTopToMessageConstraint;
@property (nonatomic, strong) NSLayoutConstraint *timeTopToAudioConstraint;
@property (nonatomic, strong) NSLayoutConstraint *timeTopToMediaConstraint;
@property (nonatomic, strong) NSLayoutConstraint *mediaHeightConstraint;
@property (nonatomic, copy) NSString *audioMessageID;
@property (nonatomic, copy) NSString *audioFileURL;
@property (nonatomic, copy) void (^audioTapHandler)(NSString *messageID, NSString *fileURL);
@property (nonatomic, copy) void (^mediaTapHandler)(NSString *fileURL);
- (void)configureWithMessage:(NSDictionary *)message currentUserID:(NSString *)currentUserID senderParticipantType:(NSString *)senderParticipantType formatter:(NSDateFormatter *)formatter playingAudioMessageID:(NSString *)playingAudioMessageID loadingAudioMessageID:(NSString *)loadingAudioMessageID;
@end

@implementation PPUserMessageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        [self pp_setup];
    }
    return self;
}

- (void)pp_setup
{
    BOOL support = [self.reuseIdentifier isEqualToString:PPSupportMessageReuseID];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.contentView.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    self.bubbleView = [[UIView alloc] init];
    self.bubbleView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bubbleView.layer.cornerRadius = 24.0;
    self.bubbleView.layer.cornerCurve = kCACornerCurveContinuous;
    self.bubbleView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.bubbleView.layer.shadowColor = UIColor.blackColor.CGColor;
    self.bubbleView.layer.shadowOffset = CGSizeMake(0.0, 8.0);
    self.bubbleView.layer.shadowRadius = 18.0;
    self.bubbleView.layer.shadowOpacity = 0.0;
    [self.contentView addSubview:self.bubbleView];

    self.roleLabel = [[UILabel alloc] init];
    self.roleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.roleLabel.font = PPMessageScaledFont([Styling fontBold:10.5], UIFontTextStyleCaption2);
    self.roleLabel.adjustsFontForContentSizeCategory = YES;
    self.roleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [self.bubbleView addSubview:self.roleLabel];

    self.messageLabel = [[UILabel alloc] init];
    self.messageLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.messageLabel.font = PPMessageScaledFont([Styling fontMedium:16.0], UIFontTextStyleBody);
    self.messageLabel.adjustsFontForContentSizeCategory = YES;
    self.messageLabel.numberOfLines = 0;
    self.messageLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [self.bubbleView addSubview:self.messageLabel];

    self.mediaImageView = [[UIImageView alloc] init];
    self.mediaImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.mediaImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.mediaImageView.clipsToBounds = YES;
    self.mediaImageView.hidden = YES;
    self.mediaImageView.userInteractionEnabled = YES;
    self.mediaImageView.layer.cornerRadius = 16.0;
    self.mediaImageView.layer.cornerCurve = kCACornerCurveContinuous;
    UITapGestureRecognizer *mediaTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(pp_mediaImageTapped)];
    [self.mediaImageView addGestureRecognizer:mediaTap];
    [self.bubbleView addSubview:self.mediaImageView];

    self.audioContainerView = [[UIView alloc] init];
    self.audioContainerView.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioContainerView.hidden = YES;
    self.audioContainerView.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    [self.bubbleView addSubview:self.audioContainerView];

    self.audioPlayButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.audioPlayButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioPlayButton.layer.cornerRadius = 17.0;
    self.audioPlayButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.audioPlayButton.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.16];
    self.audioPlayButton.tintColor = UIColor.whiteColor;
    UIImageSymbolConfiguration *audioIconConfig = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightBold];
    [self.audioPlayButton setImage:[UIImage systemImageNamed:@"play.fill" withConfiguration:audioIconConfig] forState:UIControlStateNormal];
    [self.audioPlayButton addTarget:self action:@selector(pp_audioButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    self.audioPlayButton.accessibilityLabel = kLang(@"ch_provider_voice_play_accessibility");
    [self.audioContainerView addSubview:self.audioPlayButton];

    self.audioWaveformView = [[PPMessageVoiceWaveformView alloc] init];
    self.audioWaveformView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.audioContainerView addSubview:self.audioWaveformView];

    self.audioDurationLabel = [[UILabel alloc] init];
    self.audioDurationLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioDurationLabel.font = PPMessageScaledFont([Styling fontBold:12.0], UIFontTextStyleCaption1);
    self.audioDurationLabel.adjustsFontForContentSizeCategory = YES;
    self.audioDurationLabel.textAlignment = NSTextAlignmentNatural;
    [self.audioContainerView addSubview:self.audioDurationLabel];

    self.timeLabel = [[UILabel alloc] init];
    self.timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.timeLabel.font = PPMessageScaledFont([Styling fontMedium:11.0], UIFontTextStyleCaption2);
    self.timeLabel.adjustsFontForContentSizeCategory = YES;
    self.timeLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [self.bubbleView addSubview:self.timeLabel];

    self.statusDotView = [[UIView alloc] init];
    self.statusDotView.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusDotView.layer.cornerRadius = 2.0;
    self.statusDotView.layer.cornerCurve = kCACornerCurveContinuous;
    [self.bubbleView addSubview:self.statusDotView];

    NSLayoutYAxisAnchor *rowTop = self.contentView.topAnchor;
    if (support) {
        self.dayLabel = [UILabel new];
        self.dayLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.dayLabel.font = PPMessageScaledFont([Styling fontMedium:14], UIFontTextStyleFootnote);
        self.dayLabel.adjustsFontForContentSizeCategory = YES;
        self.dayLabel.textColor = PPMessageSecondaryTextColor();
        self.dayLabel.textAlignment = NSTextAlignmentCenter;
        self.dayLabel.numberOfLines = 0;
        [self.contentView addSubview:self.dayLabel];
        [NSLayoutConstraint activateConstraints:@[
            [self.dayLabel.topAnchor constraintEqualToAnchor:rowTop],
            [self.dayLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [self.dayLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [self.audioContainerView.heightAnchor constraintGreaterThanOrEqualToAnchor:self.audioDurationLabel.heightAnchor],
        ]];
        rowTop = self.dayLabel.bottomAnchor;
        self.bubbleView.layer.cornerRadius = 20;
        self.bubbleView.layer.borderWidth = 0;
        self.audioPlayButton.layer.cornerRadius = 22;
        self.messageLabel.font = PPMessageScaledFont([Styling fontMedium:17], UIFontTextStyleBody);
        self.messageLabel.textAlignment = NSTextAlignmentNatural;
        self.timeLabel.font = PPMessageScaledFont([Styling fontMedium:14], UIFontTextStyleFootnote);
        self.timeLabel.textAlignment = Language.isRTL ? NSTextAlignmentLeft : NSTextAlignmentRight;
        self.timeLabel.numberOfLines = 0;
        self.statusDotView.hidden = YES;
        self.voiceMinWidth = [self.audioContainerView.widthAnchor constraintGreaterThanOrEqualToConstant:192];
        self.voiceMinWidth.priority = UILayoutPriorityDefaultHigh;
        self.isAccessibilityElement = YES;
    }
    self.mediaMinWidth = [self.mediaImageView.widthAnchor constraintGreaterThanOrEqualToConstant:180.0];
    self.mediaMinWidth.active = !support;
    self.bubbleLeadingConstraint = [self.bubbleView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:support ? 16 : 22];
    self.bubbleTrailingConstraint = [self.bubbleView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:support ? -16 : -22];
    self.bubbleMaxWidthConstraint = [self.bubbleView.widthAnchor constraintLessThanOrEqualToAnchor:self.contentView.widthAnchor multiplier:0.80];
    self.timeTopToMessageConstraint = [self.timeLabel.topAnchor constraintEqualToAnchor:self.messageLabel.bottomAnchor constant:8.0];
    self.timeTopToAudioConstraint = [self.timeLabel.topAnchor constraintEqualToAnchor:self.audioContainerView.bottomAnchor constant:8.0];
    self.timeTopToMediaConstraint = [self.timeLabel.topAnchor constraintEqualToAnchor:self.mediaImageView.bottomAnchor constant:8.0];
    self.mediaHeightConstraint = [self.mediaImageView.heightAnchor constraintEqualToConstant:196.0];

    [NSLayoutConstraint activateConstraints:@[
        [self.bubbleView.topAnchor constraintEqualToAnchor:rowTop constant:support ? 7 : 5],
        [self.bubbleView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-5.0],
        self.bubbleMaxWidthConstraint,

        [self.roleLabel.topAnchor constraintEqualToAnchor:self.bubbleView.topAnchor constant:support ? 4 : 10],
        [self.roleLabel.leadingAnchor constraintEqualToAnchor:self.bubbleView.leadingAnchor constant:14.0],
        [self.roleLabel.trailingAnchor constraintEqualToAnchor:self.bubbleView.trailingAnchor constant:-14.0],

        [self.mediaImageView.topAnchor constraintEqualToAnchor:self.roleLabel.bottomAnchor constant:7.0],
        [self.mediaImageView.leadingAnchor constraintEqualToAnchor:self.bubbleView.leadingAnchor constant:10.0],
        [self.mediaImageView.trailingAnchor constraintEqualToAnchor:self.bubbleView.trailingAnchor constant:-10.0],
        self.mediaHeightConstraint,

        [self.messageLabel.topAnchor constraintEqualToAnchor:self.roleLabel.bottomAnchor constant:7.0],
        [self.messageLabel.leadingAnchor constraintEqualToAnchor:self.bubbleView.leadingAnchor constant:14.0],
        [self.messageLabel.trailingAnchor constraintEqualToAnchor:self.bubbleView.trailingAnchor constant:-14.0],

        [self.audioContainerView.topAnchor constraintEqualToAnchor:self.roleLabel.bottomAnchor constant:7.0],
        [self.audioContainerView.leadingAnchor constraintEqualToAnchor:self.bubbleView.leadingAnchor constant:12.0],
        [self.audioContainerView.trailingAnchor constraintEqualToAnchor:self.bubbleView.trailingAnchor constant:-12.0],
        [self.audioContainerView.heightAnchor constraintGreaterThanOrEqualToConstant:support ? 44 : 38],

        [self.audioPlayButton.leadingAnchor constraintEqualToAnchor:self.audioContainerView.leadingAnchor],
        [self.audioPlayButton.centerYAnchor constraintEqualToAnchor:self.audioContainerView.centerYAnchor],
        [self.audioPlayButton.widthAnchor constraintEqualToConstant:support ? 44 : 34],
        [self.audioPlayButton.heightAnchor constraintEqualToConstant:support ? 44 : 34],

        [self.audioDurationLabel.trailingAnchor constraintEqualToAnchor:self.audioContainerView.trailingAnchor],
        [self.audioDurationLabel.centerYAnchor constraintEqualToAnchor:self.audioContainerView.centerYAnchor],
        [self.audioDurationLabel.widthAnchor constraintGreaterThanOrEqualToConstant:34.0],

        [self.audioWaveformView.leadingAnchor constraintEqualToAnchor:self.audioPlayButton.trailingAnchor constant:10.0],
        [self.audioWaveformView.trailingAnchor constraintEqualToAnchor:self.audioDurationLabel.leadingAnchor constant:-10.0],
        [self.audioWaveformView.centerYAnchor constraintEqualToAnchor:self.audioContainerView.centerYAnchor],
        [self.audioWaveformView.heightAnchor constraintEqualToConstant:28.0],

        [self.statusDotView.leadingAnchor constraintEqualToAnchor:self.messageLabel.leadingAnchor],
        [self.statusDotView.centerYAnchor constraintEqualToAnchor:self.timeLabel.centerYAnchor],
        [self.statusDotView.widthAnchor constraintEqualToConstant:4.0],
        [self.statusDotView.heightAnchor constraintEqualToConstant:4.0],

        [self.timeLabel.leadingAnchor constraintEqualToAnchor:self.statusDotView.trailingAnchor constant:6.0],
        [self.timeLabel.trailingAnchor constraintEqualToAnchor:self.bubbleView.trailingAnchor constant:-14.0],
        [self.timeLabel.bottomAnchor constraintEqualToAnchor:self.bubbleView.bottomAnchor constant:-10.0],
    ]];
    if (support) {
        self.timeTopToMessageConstraint.constant = 3;
        self.mediaMinWidth.priority = UILayoutPriorityDefaultHigh;
    }
    self.timeTopToMessageConstraint.active = YES;
    self.timeTopToAudioConstraint.active = NO;
    self.timeTopToMediaConstraint.active = NO;
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    self.contentView.alpha = 1.0;
    self.contentView.transform = CGAffineTransformIdentity;
    self.bubbleView.transform = CGAffineTransformIdentity;
    self.messageLabel.hidden = NO;
    self.roleLabel.text = nil;
    self.dayLabel.text = nil;
    self.inboxSender = nil;
    self.spokenDate = nil;
    self.audioDurationLabel.text = nil;
    self.audioContainerView.hidden = YES;
    [self.mediaImageView sd_cancelCurrentImageLoad];
    [PPPeekabooOverlay hideFrom:self.mediaImageView];
    self.mediaImageView.image = nil;
    self.mediaImageView.hidden = YES;
    self.audioTapHandler = nil;
    self.mediaTapHandler = nil;
    self.audioMessageID = @"";
    self.audioFileURL = @"";
    self.audioPlayButton.enabled = YES;
    self.audioPlayButton.alpha = 1.0;
    self.audioPlayButton.accessibilityLabel = kLang(@"ch_provider_voice_play_accessibility");
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightBold];
    [self.audioPlayButton setImage:[UIImage systemImageNamed:@"play.fill" withConfiguration:config] forState:UIControlStateNormal];
}

- (void)configureWithMessage:(NSDictionary *)message currentUserID:(NSString *)currentUserID senderParticipantType:(NSString *)senderParticipantType formatter:(NSDateFormatter *)formatter playingAudioMessageID:(NSString *)playingAudioMessageID loadingAudioMessageID:(NSString *)loadingAudioMessageID
{
    NSString *text = PPMessageTrimmedString(message[@"text"]);
    NSString *senderID = PPMessageTrimmedString(message[@"senderID"] ?: message[@"senderId"]);
    BOOL isOutgoing = senderID.length > 0 && [senderID isEqualToString:currentUserID];
    id deletedVal = message[@"isDeleted"] ?: message[@"is_deleted"];
    BOOL isDeleted = [deletedVal respondsToSelector:@selector(boolValue)] && [deletedVal boolValue];
    NSInteger msgType = PPMessageTypeValue(message[@"type"]);
    BOOL isAudio = !isDeleted && PPMessageIsAudioMessage(message);
    NSString *messageID = PPMessageTrimmedString(message[@"ID"] ?: message[@"id"]);
    NSString *fileURL = isDeleted ? @"" : PPMessageFileURLString(message);
    BOOL isImageOrSticker = !isDeleted && !isAudio && fileURL.length > 0 && (msgType == 1 || msgType == 10 || [PPMessageTrimmedString(message[@"kind"]).lowercaseString isEqualToString:@"sticker"]);
    self.audioMessageID = messageID;
    self.audioFileURL = fileURL;
    self.roleLabel.text = self.dayLabel ? nil : PPMessageLocalizedParticipantType(senderParticipantType);
    if (!isImageOrSticker) {
        [self.mediaImageView sd_cancelCurrentImageLoad];
        [PPPeekabooOverlay hideFrom:self.mediaImageView];
        self.mediaImageView.image = nil;
    }
    // Hidden media must not impose its minimum width on a short text reply.
    if (self.dayLabel) {
        self.mediaMinWidth.active = isImageOrSticker;
        self.voiceMinWidth.active = isAudio;
    }

    self.messageLabel.hidden = isAudio || isImageOrSticker;
    self.audioContainerView.hidden = !isAudio;
    self.mediaImageView.hidden = !isImageOrSticker;
    self.timeTopToMessageConstraint.active = NO;
    self.timeTopToAudioConstraint.active = NO;
    self.timeTopToMediaConstraint.active = NO;
    self.timeTopToMessageConstraint.active = !isAudio && !isImageOrSticker;
    self.timeTopToAudioConstraint.active = isAudio;
    self.timeTopToMediaConstraint.active = isImageOrSticker;
    if (isImageOrSticker) {
        BOOL isSticker = (msgType == 10 || [PPMessageTrimmedString(message[@"kind"]).lowercaseString isEqualToString:@"sticker"]);
        self.mediaImageView.contentMode = isSticker ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
        self.mediaHeightConstraint.constant = isSticker ? 136.0 : 196.0;
        if (isSticker) {
            [PPPeekabooOverlay showStickerOn:self.mediaImageView];
        } else {
            [PPPeekabooOverlay showPhotoOn:self.mediaImageView];
        }
        __weak UIImageView *weakMediaView = self.mediaImageView;
        [self.mediaImageView sd_setImageWithURL:[NSURL URLWithString:fileURL]
                               placeholderImage:nil
                                      completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable imageURL) {
            UIImageView *strongMediaView = weakMediaView;
            if (strongMediaView) {
                [PPPeekabooOverlay hideFrom:strongMediaView];
            }
        }];
        self.messageLabel.text = @"";
    } else if (isDeleted) {
        self.messageLabel.text = kLang(@"ch_support_unsent");
    } else if (!isAudio && text.length == 0) {
        if (msgType == 3) self.messageLabel.text = kLang(@"ch_support_video");
        else if (msgType == 4) self.messageLabel.text = kLang(@"ch_support_file");
        else self.messageLabel.text = text;
    } else {
        self.messageLabel.text = isAudio ? @"" : text;
    }

    if (isAudio) {
        BOOL isPlaying = messageID.length > 0 && [messageID isEqualToString:playingAudioMessageID];
        BOOL isLoading = messageID.length > 0 && [messageID isEqualToString:loadingAudioMessageID];
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightBold];
        NSString *iconName = isLoading ? @"waveform" : (isPlaying ? @"pause.fill" : @"play.fill");
        [self.audioPlayButton setImage:[UIImage systemImageNamed:iconName withConfiguration:config] forState:UIControlStateNormal];
        self.audioPlayButton.enabled = fileURL.length > 0 && !isLoading;
        self.audioPlayButton.alpha = isLoading ? 0.72 : 1.0;
        self.audioDurationLabel.text = PPMessageDurationText(PPMessageMediaDuration(message));
        self.audioWaveformView.samples = PPMessageWaveformSamples(message);
        self.audioPlayButton.accessibilityLabel = isPlaying ? kLang(@"ch_provider_voice_pause_accessibility") : kLang(@"ch_provider_voice_play_accessibility");
    }

    NSDate *date = PPMessageDateFromValue(message[@"timestamp"]);
    NSString *timeText = date ? [formatter stringFromDate:date] : @"";
    NSString *statusText = isOutgoing ? PPMessageStatusText(message[@"status"]) : @"";
    NSString *receipt = statusText;
    if (self.dayLabel && isOutgoing && message[@"status"] != nil) {
        NSInteger state = PPMessageStatusValue(message[@"status"]);
        if (state == PPMessageStatusRead) receipt = @"✓✓";
        else if (state == PPMessageStatusSent && ![PPMessageTrimmedString(message[@"status"]).lowercaseString isEqualToString:@"failed"]) receipt = @"✓";
    }
    self.timeLabel.text = receipt.length ? [NSString stringWithFormat:@"%@  %@", receipt, timeText] : timeText;

    self.bubbleLeadingConstraint.active = NO;
    self.bubbleTrailingConstraint.active = NO;
    self.bubbleLeadingConstraint.active = !isOutgoing;
    self.bubbleTrailingConstraint.active = isOutgoing;

    UIColor *accent = AppPrimaryClr;
    if (isOutgoing) {
        self.bubbleView.backgroundColor = accent;
        self.bubbleView.layer.borderColor = [accent colorWithAlphaComponent:0.08].CGColor;
        self.bubbleView.layer.shadowOpacity = 0.08;
        self.messageLabel.textColor = UIColor.whiteColor;
        self.timeLabel.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.70];
        self.statusDotView.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.62];
        self.audioPlayButton.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.18];
        self.audioPlayButton.tintColor = UIColor.whiteColor;
        self.audioDurationLabel.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.86];
        self.audioWaveformView.activeColor = UIColor.whiteColor;
        self.audioWaveformView.inactiveColor = [UIColor.whiteColor colorWithAlphaComponent:0.24];
        self.roleLabel.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.74];
    } else {
        self.bubbleView.backgroundColor = PPMessageSurfaceColor();
        self.bubbleView.layer.borderColor = [accent colorWithAlphaComponent:0.10].CGColor;
        self.bubbleView.layer.shadowOpacity = 0.035;
        self.messageLabel.textColor = PPMessagePrimaryTextColor();
        self.timeLabel.textColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.76];
        self.statusDotView.backgroundColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.35];
        self.audioPlayButton.backgroundColor = [accent colorWithAlphaComponent:0.11];
        self.audioPlayButton.tintColor = accent;
        self.audioDurationLabel.textColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.86];
        self.audioWaveformView.activeColor = accent;
        self.audioWaveformView.inactiveColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.22];
        self.roleLabel.textColor = PPMessageParticipantTypeColor(senderParticipantType);
    }

    if (@available(iOS 11.0, *)) {
        BOOL isRTL = Language.isRTL;
        if (isOutgoing) {
            self.bubbleView.layer.maskedCorners = isRTL ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner) : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner);
        } else {
            self.bubbleView.layer.maskedCorners = isRTL ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner) : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner);
        }
    }

    if (self.dayLabel) {
        self.bubbleView.layer.shadowOpacity = 0;
        self.timeLabel.textColor = isOutgoing ? UIColor.whiteColor : PPMessageSecondaryTextColor();
        NSString *sender = isOutgoing ? kLang(@"ch_support_me") : self.inboxSender;
        if (!sender.length) sender = PPMessageLocalizedParticipantType(senderParticipantType);
        NSString *body = self.messageLabel.text;
        if (isImageOrSticker) body = kLang(@"ch_support_image");
        if (isAudio) body = [NSString stringWithFormat:@"%@ %@", self.audioPlayButton.accessibilityLabel, self.audioDurationLabel.text];
        NSMutableArray *parts = [NSMutableArray array];
        if (self.spokenDate.length) [parts addObject:self.spokenDate];
        [parts addObject:sender];
        if (body.length) [parts addObject:body];
        if (timeText.length) [parts addObject:timeText];
        if (statusText.length) [parts addObject:statusText];
        self.accessibilityLabel = [parts componentsJoinedByString:@", "];
        self.accessibilityTraits = isImageOrSticker || isAudio ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    } else if (isAudio) {
        self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@, %@", PPMessageLocalizedParticipantType(senderParticipantType), kLang(@"ch_provider_voice_message"), self.audioDurationLabel.text ?: @"", self.timeLabel.text ?: @""];
    } else {
        self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@", PPMessageLocalizedParticipantType(senderParticipantType), text ?: @"", self.timeLabel.text ?: @""];
    }
}

- (BOOL)accessibilityActivate
{
    if (self.dayLabel && !self.audioContainerView.hidden && self.audioPlayButton.enabled) {
        [self pp_audioButtonTapped];
        return YES;
    }
    if (self.dayLabel && !self.mediaImageView.hidden) {
        [self pp_mediaImageTapped];
        return YES;
    }
    return [super accessibilityActivate];
}

- (void)pp_audioButtonTapped
{
    if (self.audioTapHandler && self.audioMessageID.length > 0 && self.audioFileURL.length > 0) {
        self.audioTapHandler(self.audioMessageID, self.audioFileURL);
    }
}

- (void)pp_mediaImageTapped
{
    if (self.mediaTapHandler && self.audioFileURL.length > 0) {
        self.mediaTapHandler(self.audioFileURL);
    }
}

@end

@interface PPUserMessagesViewController () <UITableViewDataSource, UITableViewDelegate, PPChatInputBarDelegate, AVAudioPlayerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UIButton *attachPhotoButton;
@property (nonatomic, strong) NSDateFormatter *supportDayFormatter;
@property (nonatomic, strong) NSDateFormatter *spokenDayFormatter;
@property (nonatomic, strong) UIButton *latestButton;
@property (nonatomic, strong) UIButton *historyRetryButton;
@property (nonatomic, strong) UIStackView *supportActions;
@property (nonatomic, strong) FIRStorageUploadTask *supportImageTask;
@property (nonatomic, copy) NSString *supportSessionUID;
@property (nonatomic, copy) NSString *retryText;
@property (nonatomic, copy) NSString *retryMessageID;
@property (nonatomic) BOOL openedFromInbox;
@property (nonatomic) NSUInteger supportSessionGeneration;
@property (nonatomic) NSUInteger messageGeneration;
@property (nonatomic) NSUInteger threadGeneration;
@property (nonatomic) BOOL historyLoading;
@property (nonatomic) BOOL historyFailed;
@property (nonatomic) BOOL hasNewSupportMessages;
@property (nonatomic) BOOL applyingSupportSnapshot;
@property (nonatomic) BOOL followingLatest;
@property (nonatomic) BOOL supportSessionEnded;
@property (nonatomic) BOOL previousNavigationBarHidden;
@property (nonatomic) CGSize previousTranscriptSize;
- (BOOL)pp_usesInboxLayout;
- (BOOL)pp_isPartnerSupportThread;
- (BOOL)pp_supportSessionActive;
- (void)pp_configureSupportActions;
- (void)pp_updateSupportActions;
- (void)pp_applyMessages:(NSMutableArray<NSDictionary *> *)loaded;
- (BOOL)pp_messageIsUnread:(NSDictionary *)message currentUID:(NSString *)currentUID;
@property (nonatomic, strong) ChatThreadModel *chatThread;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *messages;
@property (nonatomic, strong) id<FIRListenerRegistration> messagesListener;
@property (nonatomic, strong) id<FIRListenerRegistration> threadListener;
@property (nonatomic, strong) PPChatInputBar *chatInputBar;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIView *fixedConversationHeroView;
@property (nonatomic, strong) UIButton *premiumBackButton;
@property (nonatomic, strong) UIView *ambientTopGlowView;
@property (nonatomic, strong) UIView *ambientBottomGlowView;
@property (nonatomic, strong) NSDateFormatter *dateFormatter;
@property (nonatomic, strong) NSLayoutConstraint *inputBottomConstraint;
@property (nonatomic, strong) NSLayoutConstraint *inputRestingBottomConstraint;
@property (nonatomic, assign) BOOL usesKeyboardLayoutGuide;
@property (nonatomic, strong) UIImageView *conversationAvatarImageView;
@property (nonatomic, strong) UILabel *conversationAvatarFallbackLabel;
@property (nonatomic, strong) UILabel *conversationTitleLabel;
@property (nonatomic, strong) UILabel *conversationTypeLabel;
@property (nonatomic, strong) UILabel *conversationSubtitleLabel;
@property (nonatomic, copy) NSString *participantIdentityType;
@property (nonatomic, copy) NSString *currentIdentityType;
@property (nonatomic, strong) AVAudioPlayer *audioPlayer;
@property (nonatomic, copy) NSString *playingAudioMessageID;
@property (nonatomic, copy) NSString *loadingAudioMessageID;
@property (nonatomic, strong) FIRStorageUploadTask *audioUploadTask;
@property (nonatomic, strong, nullable) NSURL *activeVoiceUploadURL;
@property (nonatomic, copy) NSString *sessionCoordinatorKey;
@property (nonatomic, assign) BOOL didAnimateMessages;
@property (nonatomic, assign) BOOL didPrepareEntranceAnimation;
@property (nonatomic, assign) BOOL didRunEntranceAnimation;
@property (nonatomic, assign) BOOL ambientMotionRunning;
@property (nonatomic, assign) BOOL previousIQEnabled;
@property (nonatomic, assign) BOOL previousToolbarEnabled;
@property (nonatomic, assign) BOOL isSendingMessage;
@property (nonatomic, assign) NSInteger messagePageLimit;
@property (nonatomic, assign) BOOL isExpandingMessagePage;
@property (nonatomic, assign) CGFloat previousContentHeightBeforeExpansion;
@property (nonatomic, assign) CGFloat previousContentOffsetYBeforeExpansion;
@property (nonatomic, strong) NSTimer *typingDebounceTimer;
@property (nonatomic, assign) BOOL didWriteTypingActive;
@property (nonatomic, assign) BOOL isMarkingMessagesRead;
@property (nonatomic, assign) BOOL pendingMarkMessagesRead;
@property (nonatomic, assign) BOOL didPerformInitialMarkRead;
- (void)pp_prepareEntranceState;
- (NSString *)pp_defaultParticipantIdentityType;
- (void)pp_handlePremiumBackButton;
- (void)pp_loadConversationIdentities;
- (void)pp_updateConversationIdentityUI;
- (NSString *)pp_identityTypeForMessage:(NSDictionary *)message;
@end

@implementation PPUserMessagesViewController

#pragma mark - Lifecycle

- (instancetype)initWithChatThread:(ChatThreadModel *)thread
{
    self = [super init];
    if (!self) return nil;
    _chatThread = thread;
    _messages = [NSMutableArray array];
    _messagePageLimit = PPMessageInitialPageLimit;
    return self;
}

- (instancetype)initForInboxWithChatThread:(ChatThreadModel *)thread
{
    self = [self initWithChatThread:thread];
    if (self) _openedFromInbox = YES;
    return self;
}

// Presentation is selected by the route. Only the actual thread type selects support commands.
- (BOOL)pp_usesInboxLayout
{
    return self.openedFromInbox || [self pp_isPartnerSupportThread];
}

- (NSString *)pp_messageCellIdentifier
{
    return [self pp_usesInboxLayout] ? PPSupportMessageReuseID : @"PPUserMessageCell";
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.dateFormatter = [[NSDateFormatter alloc] init];
    self.dateFormatter.dateStyle = NSDateFormatterNoStyle;
    self.dateFormatter.timeStyle = NSDateFormatterShortStyle;
    self.participantIdentityType = [self pp_defaultParticipantIdentityType];
    self.currentIdentityType = PPChatParticipantTypeProvider;
    BOOL support = [self pp_usesInboxLayout];
    if (support) {
        self.supportSessionUID = PPProSessionCoordinator.shared.activeUID;
        self.supportSessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
        if (self.chatThread.participantType.length) self.participantIdentityType = self.chatThread.participantType;
        self.previousNavigationBarHidden = self.navigationController.navigationBarHidden;
        self.followingLatest = YES;
        self.dateFormatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar" : @"en"];
        self.supportDayFormatter = [NSDateFormatter new];
        self.supportDayFormatter.locale = self.dateFormatter.locale;
        self.supportDayFormatter.dateStyle = NSDateFormatterMediumStyle;
        self.supportDayFormatter.doesRelativeDateFormatting = YES;
        self.spokenDayFormatter = [NSDateFormatter new];
        self.spokenDayFormatter.locale = self.dateFormatter.locale;
        self.spokenDayFormatter.dateStyle = NSDateFormatterFullStyle;
        self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;
    }
    [self pp_configureAppearance];
    if (!support) [self pp_buildAmbientBackgroundIfNeeded];
    [self pp_configureTableView];
    [self pp_configureInput];
    if (!support) {
        [self pp_prepareEntranceState];
        [self pp_loadConversationIdentities];
    } else if (![self pp_isPartnerSupportThread]) {
        // A row can be opened before its participant lookup finishes.
        NSString *name = PPMessageTrimmedString(self.chatThread.otherUser.PPBestDisplayName);
        if (!name.length || [name isEqualToString:self.chatThread.otherUser.ID]) [self pp_loadConversationIdentities];
    }
    [self pp_registerKeyboardNotifications];
    if (!support) {
        [self pp_startObservingMessages];
        [self pp_startObservingThread];
    }
    [self pp_updateEmptyState];
    [self pp_registerSessionLifecycleHandlers];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    self.previousIQEnabled = [IQKeyboardManager sharedManager].enable;
    self.previousToolbarEnabled = [IQKeyboardManager sharedManager].enableAutoToolbar;
    [IQKeyboardManager sharedManager].enable = NO;
    [IQKeyboardManager sharedManager].enableAutoToolbar = NO;
    if ([self pp_usesInboxLayout]) {
        [self.navigationController setNavigationBarHidden:YES animated:NO];
        if ([self pp_supportSessionActive]) {
            [self pp_startObservingMessages];
            [self pp_startObservingThread];
        } else {
            [self pp_cancelActiveWorkForSessionReset];
        }
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (![self pp_usesInboxLayout] || CGSizeEqualToSize(self.previousTranscriptSize, self.tableView.bounds.size)) return;
    self.previousTranscriptSize = self.tableView.bounds.size;
    if (self.followingLatest && !self.applyingSupportSnapshot && !self.tableView.dragging) {
        [self pp_scrollToBottomAnimated:NO];
    }
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    if ([self pp_usesInboxLayout] && (self.isMovingFromParentViewController || self.isBeingDismissed)) {
        [self.navigationController setNavigationBarHidden:self.previousNavigationBarHidden animated:animated];
    }
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    if (![self pp_usesInboxLayout]) {
        [self pp_startAmbientMotionIfNeeded];
        [self pp_runEntranceAnimationIfNeeded];
    }
    [self pp_markIncomingMessagesAsRead];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    [IQKeyboardManager sharedManager].enable = self.previousIQEnabled;
    [IQKeyboardManager sharedManager].enableAutoToolbar = self.previousToolbarEnabled;
    [self pp_stopAmbientMotion];
    [self.chatInputBar cancelRecording];
    [self pp_stopAudioPlaybackAndRefresh:NO];
    [self pp_setTypingActive:NO];
    [self.typingDebounceTimer invalidate];
    self.typingDebounceTimer = nil;
    self.messageGeneration++;
    self.threadGeneration++;
    [self.messagesListener remove];
    self.messagesListener = nil;
    [self.threadListener remove];
    self.threadListener = nil;
}

- (void)pp_registerSessionLifecycleHandlers
{
    self.sessionCoordinatorKey = [NSString stringWithFormat:@"PPUserMessagesViewController.%p", self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleSessionDidSuspend:)
                                                 name:PPProSessionDidSuspendNotification
                                               object:nil];
    __weak typeof(self) weakSelf = self;
    [[PPProSessionCoordinator shared] registerActiveWorkBlocker:^BOOL(NSString * _Nullable * _Nullable outReason) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return NO;
        if (strongSelf.isSendingMessage || strongSelf.audioUploadTask != nil) {
            if (outReason) *outReason = @"active_chat_send_in_progress";
            return YES;
        }
        return NO;
    } forKey:self.sessionCoordinatorKey];
    [[PPProSessionCoordinator shared] registerAsyncSessionTeardownHandler:^(__unused NSString *reason, void (^done)(void)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf pp_cancelActiveWorkForSessionReset];
            if (done) done();
        });
    } forKey:self.sessionCoordinatorKey];
}

- (void)pp_handleSessionDidSuspend:(NSNotification *)note
{
    [self pp_cancelActiveWorkForSessionReset];
}

- (void)pp_cancelActiveWorkForSessionReset
{
    [self.supportImageTask cancel];
    self.supportImageTask = nil;
    [self.audioUploadTask cancel];
    self.audioUploadTask = nil;
    if (self.activeVoiceUploadURL) {
        [NSFileManager.defaultManager removeItemAtURL:self.activeVoiceUploadURL error:nil];
        self.activeVoiceUploadURL = nil;
    }
    [self pp_setSendInFlight:NO];
    [self.chatInputBar cancelRecording];
    [self pp_stopAudioPlaybackAndRefresh:NO];
    [self pp_setTypingActive:NO];
    [self.typingDebounceTimer invalidate];
    self.isMarkingMessagesRead = NO;
    self.pendingMarkMessagesRead = NO;
    self.didPerformInitialMarkRead = NO;
    if ([self pp_usesInboxLayout]) {
        self.supportSessionEnded = YES;
        self.messageGeneration++;
        self.threadGeneration++;
        self.retryText = nil;
        self.retryMessageID = nil;
        [self.chatInputBar clearInput];
        [self.chatInputBar setInputEnabled:NO];
        [self.messages removeAllObjects];
        [self.tableView reloadData];
        self.historyLoading = NO;
        self.historyFailed = NO;
        self.hasNewSupportMessages = NO;
        self.followingLatest = NO;
        [self.conversationAvatarImageView sd_cancelCurrentImageLoad];
        self.conversationAvatarImageView.image = nil;
        self.conversationAvatarFallbackLabel.text = nil;
        self.conversationTitleLabel.text = nil;
        self.conversationTitleLabel.accessibilityLabel = nil;
        self.conversationSubtitleLabel.text = nil;
        [self pp_updateEmptyState];
    }
    [self.messagesListener remove];
    self.messagesListener = nil;
    [self.threadListener remove];
    self.threadListener = nil;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (self.sessionCoordinatorKey.length > 0) {
        [[PPProSessionCoordinator shared] unregisterActiveWorkBlockerForKey:self.sessionCoordinatorKey];
        [[PPProSessionCoordinator shared] unregisterAsyncSessionTeardownHandlerForKey:self.sessionCoordinatorKey];
    }
    [self.supportImageTask cancel];
    [self.audioUploadTask cancel];
    if (self.activeVoiceUploadURL) {
        [NSFileManager.defaultManager removeItemAtURL:self.activeVoiceUploadURL error:nil];
        self.activeVoiceUploadURL = nil;
    }
    [self.chatInputBar cancelRecording];
    [self pp_stopAudioPlaybackAndRefresh:NO];
    [self pp_setTypingActive:NO];
    [self.typingDebounceTimer invalidate];
    [self.messagesListener remove];
    [self.threadListener remove];
}

#pragma mark - Setup

- (void)pp_configureAppearance
{
    self.view.backgroundColor = [self pp_usesInboxLayout] ? PPMessageMatteColor() : PPMessageBackgroundColor();
    self.title = @"";
    self.navigationItem.title = @"";
    self.navigationItem.hidesBackButton = YES;
    [self.navigationController setNavigationBarHidden:YES animated:NO];
}

- (void)pp_buildAmbientBackgroundIfNeeded
{
    if (self.ambientTopGlowView) return;

    UIColor *accent = AppPrimaryClr;
    UIView *topGlow = [[UIView alloc] init];
    topGlow.translatesAutoresizingMaskIntoConstraints = NO;
    topGlow.userInteractionEnabled = NO;
    topGlow.backgroundColor = [accent colorWithAlphaComponent:0.08];
    topGlow.layer.cornerRadius = 140.0;
    topGlow.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view insertSubview:topGlow atIndex:0];
    self.ambientTopGlowView = topGlow;

    UIView *bottomGlow = [[UIView alloc] init];
    bottomGlow.translatesAutoresizingMaskIntoConstraints = NO;
    bottomGlow.userInteractionEnabled = NO;
    bottomGlow.backgroundColor = [PPMessagePrimaryTextColor() colorWithAlphaComponent:0.035];
    bottomGlow.layer.cornerRadius = 175.0;
    bottomGlow.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view insertSubview:bottomGlow atIndex:0];
    self.ambientBottomGlowView = bottomGlow;

    [NSLayoutConstraint activateConstraints:@[
        [topGlow.widthAnchor constraintEqualToConstant:280.0],
        [topGlow.heightAnchor constraintEqualToConstant:280.0],
        [topGlow.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:-96.0],
        [topGlow.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:70.0],

        [bottomGlow.widthAnchor constraintEqualToConstant:350.0],
        [bottomGlow.heightAnchor constraintEqualToConstant:350.0],
        [bottomGlow.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:132.0],
        [bottomGlow.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:-124.0],
    ]];
}

- (void)pp_configureTableView
{
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 74.0;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.contentInset = UIEdgeInsetsMake(10.0, 0.0, 18.0, 0.0);
    [self.view addSubview:self.tableView];

    BOOL support = [self pp_usesInboxLayout];
    [self.tableView registerClass:PPUserMessageCell.class forCellReuseIdentifier:[self pp_messageCellIdentifier]];
    if (support) {
        self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        self.tableView.contentInset = UIEdgeInsetsMake(8, 0, 8, 0);
        self.tableView.accessibilityIdentifier = @"support.history";
    }
    self.fixedConversationHeroView = support ? [self pp_supportHeader] : [self pp_makeConversationHeaderView];
    self.fixedConversationHeroView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.fixedConversationHeroView];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel.font = [Styling fontMedium:15.0];
    self.emptyLabel.textColor = PPMessageSecondaryTextColor();
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = support ? 0 : 2;
    if (support) {
        self.emptyLabel.font = PPMessageScaledFont([Styling fontMedium:17], UIFontTextStyleBody);
        self.emptyLabel.adjustsFontForContentSizeCategory = YES;
    }
    self.emptyLabel.text = kLang(@"ch_provider_no_messages");
    [self.view addSubview:self.emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.fixedConversationHeroView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.fixedConversationHeroView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.fixedConversationHeroView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        support ? [self.fixedConversationHeroView.heightAnchor constraintGreaterThanOrEqualToConstant:64.0]
                : [self.fixedConversationHeroView.heightAnchor constraintEqualToConstant:132.0],

        [self.tableView.topAnchor constraintEqualToAnchor:self.fixedConversationHeroView.bottomAnchor constant:2.0],
        [self.tableView.leadingAnchor constraintEqualToAnchor:support ? self.view.safeAreaLayoutGuide.leadingAnchor : self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:support ? self.view.safeAreaLayoutGuide.trailingAnchor : self.view.trailingAnchor],

        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        support ? [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.tableView.centerYAnchor]
                : [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-22.0],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:34.0],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-34.0],
    ]];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    if (scrollView != self.tableView) return;
    if ([self pp_usesInboxLayout]) {
        if (self.applyingSupportSnapshot || (!scrollView.dragging && !scrollView.decelerating)) return;
        CGFloat gap = scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - CGRectGetMaxY(scrollView.bounds);
        BOOL atBottom = gap <= 36;
        if (atBottom != self.followingLatest) {
            self.followingLatest = atBottom;
            if (atBottom) {
                self.hasNewSupportMessages = NO;
                [self pp_markIncomingMessagesAsRead];
            }
            [self pp_updateSupportActions];
        }
        if (self.historyLoading || self.historyFailed || self.supportSessionEnded) return;
    }
    if (scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 24.0) {
        [self pp_loadOlderMessagesIfNeeded];
    }
}

- (UIView *)pp_supportHeader
{
    UIView *header = [UIView new];
    header.backgroundColor = PPMessageSurfaceColor();
    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    back.tintColor = AppPrimaryClr;
    back.backgroundColor = PPMessageMatteColor();
    back.layer.cornerRadius = 22;
    [back setImage:[UIImage systemImageNamed:Language.isRTL ? @"chevron.right" : @"chevron.left"] forState:UIControlStateNormal];
    back.accessibilityLabel = kLang(@"ch_support_back");
    [back addTarget:self action:@selector(pp_handlePremiumBackButton) forControlEvents:UIControlEventTouchUpInside];
    self.premiumBackButton = back;

    BOOL partner = [self pp_isPartnerSupportThread];
    UIImageView *mark = [UIImageView new];
    mark.clipsToBounds = YES;
    mark.contentMode = UIViewContentModeCenter;
    mark.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
    mark.tintColor = UIColor.whiteColor;
    mark.backgroundColor = partner ? AppPrimaryClr : UIColor.ppSoftRose;
    if (partner) {
        mark.image = [UIImage systemImageNamed:@"headset"] ?: [UIImage systemImageNamed:@"headphones"];
    } else {
        mark.contentMode = UIViewContentModeScaleAspectFill;
        self.conversationAvatarImageView = mark;
        UILabel *initial = [UILabel new];
        initial.translatesAutoresizingMaskIntoConstraints = NO;
        initial.font = PPMessageScaledFont([Styling fontBold:20], UIFontTextStyleHeadline);
        initial.adjustsFontForContentSizeCategory = YES;
        initial.adjustsFontSizeToFitWidth = YES;
        initial.textAlignment = NSTextAlignmentCenter;
        initial.textColor = UIColor.ppTextPrimary;
        initial.isAccessibilityElement = NO;
        [mark addSubview:initial];
        [NSLayoutConstraint activateConstraints:@[
            [initial.leadingAnchor constraintEqualToAnchor:mark.leadingAnchor constant:3],
            [initial.trailingAnchor constraintEqualToAnchor:mark.trailingAnchor constant:-3],
            [initial.centerYAnchor constraintEqualToAnchor:mark.centerYAnchor]
        ]];
        self.conversationAvatarFallbackLabel = initial;
    }
    mark.layer.cornerRadius = 22;
    mark.isAccessibilityElement = NO;

    UILabel *title = [UILabel new];
    if (partner) title.text = kLang(@"ch_partner_support_title");
    title.textColor = PPMessagePrimaryTextColor();
    title.font = PPMessageScaledFont([Styling fontBold:19], UIFontTextStyleHeadline);
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    self.conversationTitleLabel = title;

    UILabel *status = [UILabel new];
    status.textColor = PPMessageSecondaryTextColor();
    status.font = PPMessageScaledFont([Styling fontMedium:14], UIFontTextStyleFootnote);
    status.text = partner ? nil : PPMessageLocalizedParticipantType(self.participantIdentityType);
    self.conversationSubtitleLabel = status;
    if (!partner) [self pp_updateConversationIdentityUI];
    for (UILabel *label in @[title, status]) {
        label.numberOfLines = 0;
        label.textAlignment = Language.alignmentForCurrentLanguage;
        label.adjustsFontForContentSizeCategory = YES;
    }
    UIStackView *identity = [[UIStackView alloc] initWithArrangedSubviews:@[title, status]];
    identity.axis = UILayoutConstraintAxisVertical;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[back, mark, identity]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10;
    [header addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:header.safeAreaLayoutGuide.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:header.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [row.topAnchor constraintEqualToAnchor:header.topAnchor constant:10],
        [row.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-10],
        [back.widthAnchor constraintEqualToConstant:44], [back.heightAnchor constraintEqualToConstant:44],
        [mark.widthAnchor constraintEqualToConstant:44], [mark.heightAnchor constraintEqualToConstant:44],
    ]];
    return header;
}

- (UIView *)pp_makeConversationHeaderView
{
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, UIScreen.mainScreen.bounds.size.width, 142.0)];
    container.backgroundColor = UIColor.clearColor;

    UIView *surface = [[UIView alloc] init];
    surface.translatesAutoresizingMaskIntoConstraints = NO;
    surface.backgroundColor = [PPMessageSurfaceColor() colorWithAlphaComponent:0.74];
    surface.layer.cornerRadius = 28.0;
    surface.layer.cornerCurve = kCACornerCurveContinuous;
    surface.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    surface.layer.borderColor = [(AppPrimaryClr) colorWithAlphaComponent:0.14].CGColor;
    surface.layer.shadowColor = UIColor.blackColor.CGColor;
    surface.layer.shadowOffset = CGSizeMake(0.0, 14.0);
    surface.layer.shadowRadius = 26.0;
    surface.layer.shadowOpacity = 0.06;
    [container addSubview:surface];

    if (@available(iOS 13.0, *)) {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        blur.translatesAutoresizingMaskIntoConstraints = NO;
        blur.userInteractionEnabled = NO;
        blur.clipsToBounds = YES;
        blur.layer.cornerRadius = 28.0;
        blur.layer.cornerCurve = kCACornerCurveContinuous;
        [surface addSubview:blur];
        [NSLayoutConstraint activateConstraints:@[
            [blur.topAnchor constraintEqualToAnchor:surface.topAnchor],
            [blur.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor],
            [blur.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor],
            [blur.bottomAnchor constraintEqualToAnchor:surface.bottomAnchor],
        ]];
    }

    self.premiumBackButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.premiumBackButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.premiumBackButton.backgroundColor = [PPMessageMatteColor() colorWithAlphaComponent:0.94];
    self.premiumBackButton.tintColor = PPMessagePrimaryTextColor();
    self.premiumBackButton.layer.cornerRadius = 21.0;
    self.premiumBackButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.premiumBackButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.premiumBackButton.layer.borderColor = [PPMessagePrimaryTextColor() colorWithAlphaComponent:0.08].CGColor;
    self.premiumBackButton.layer.shadowColor = UIColor.blackColor.CGColor;
    self.premiumBackButton.layer.shadowOffset = CGSizeMake(0.0, 8.0);
    self.premiumBackButton.layer.shadowRadius = 16.0;
    self.premiumBackButton.layer.shadowOpacity = 0.08;
    UIImageSymbolConfiguration *backConfig = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightBold];
    NSString *backIconName = Language.isRTL ? @"chevron.right" : @"chevron.left";
    [self.premiumBackButton setImage:[UIImage systemImageNamed:backIconName withConfiguration:backConfig] forState:UIControlStateNormal];
    [self.premiumBackButton addTarget:self action:@selector(pp_handlePremiumBackButton) forControlEvents:UIControlEventTouchUpInside];
    self.premiumBackButton.accessibilityLabel = kLang(@"ch_support_back");
    [surface addSubview:self.premiumBackButton];

    UIView *avatarSurface = [[UIView alloc] init];
    avatarSurface.translatesAutoresizingMaskIntoConstraints = NO;
    avatarSurface.backgroundColor = [PPMessageMatteColor() colorWithAlphaComponent:0.90];
    avatarSurface.layer.cornerRadius = 29.0;
    avatarSurface.layer.cornerCurve = kCACornerCurveContinuous;
    avatarSurface.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    avatarSurface.layer.borderColor = [(AppPrimaryClr) colorWithAlphaComponent:0.18].CGColor;
    avatarSurface.clipsToBounds = YES;
    [surface addSubview:avatarSurface];

    self.conversationAvatarFallbackLabel = [[UILabel alloc] init];
    self.conversationAvatarFallbackLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.conversationAvatarFallbackLabel.font = [Styling fontBold:20.0];
    self.conversationAvatarFallbackLabel.textColor = AppPrimaryClr;
    self.conversationAvatarFallbackLabel.textAlignment = NSTextAlignmentCenter;
    [avatarSurface addSubview:self.conversationAvatarFallbackLabel];

    self.conversationAvatarImageView = [[UIImageView alloc] init];
    self.conversationAvatarImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.conversationAvatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.conversationAvatarImageView.clipsToBounds = YES;
    self.conversationAvatarImageView.isAccessibilityElement = NO;
    [avatarSurface addSubview:self.conversationAvatarImageView];

    self.conversationTypeLabel = [[UILabel alloc] init];
    self.conversationTypeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.conversationTypeLabel.font = [Styling fontBold:10.5];
    self.conversationTypeLabel.textAlignment = NSTextAlignmentCenter;
    self.conversationTypeLabel.layer.cornerRadius = 9.0;
    self.conversationTypeLabel.layer.cornerCurve = kCACornerCurveContinuous;
    self.conversationTypeLabel.clipsToBounds = YES;
    [surface addSubview:self.conversationTypeLabel];

    self.conversationTitleLabel = [[UILabel alloc] init];
    self.conversationTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.conversationTitleLabel.font = [Styling fontBold:23.0];
    self.conversationTitleLabel.textColor = PPMessagePrimaryTextColor();
    self.conversationTitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.conversationTitleLabel.numberOfLines = 1;
    [surface addSubview:self.conversationTitleLabel];

    self.conversationSubtitleLabel = [[UILabel alloc] init];
    self.conversationSubtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.conversationSubtitleLabel.font = [Styling fontMedium:12.5];
    self.conversationSubtitleLabel.textColor = [PPMessageSecondaryTextColor() colorWithAlphaComponent:0.82];
    self.conversationSubtitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.conversationSubtitleLabel.numberOfLines = 1;
    self.conversationSubtitleLabel.text = kLang(@"ch_provider_reply_hint");
    [surface addSubview:self.conversationSubtitleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [surface.topAnchor constraintEqualToAnchor:container.topAnchor constant:12.0],
        [surface.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:18.0],
        [surface.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-18.0],
        [surface.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-8.0],

        [self.premiumBackButton.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor constant:14.0],
        [self.premiumBackButton.centerYAnchor constraintEqualToAnchor:surface.centerYAnchor],
        [self.premiumBackButton.widthAnchor constraintEqualToConstant:42.0],
        [self.premiumBackButton.heightAnchor constraintEqualToConstant:42.0],

        [avatarSurface.leadingAnchor constraintEqualToAnchor:self.premiumBackButton.trailingAnchor constant:12.0],
        [avatarSurface.centerYAnchor constraintEqualToAnchor:surface.centerYAnchor],
        [avatarSurface.widthAnchor constraintEqualToConstant:58.0],
        [avatarSurface.heightAnchor constraintEqualToConstant:58.0],

        [self.conversationAvatarFallbackLabel.centerXAnchor constraintEqualToAnchor:avatarSurface.centerXAnchor],
        [self.conversationAvatarFallbackLabel.centerYAnchor constraintEqualToAnchor:avatarSurface.centerYAnchor],

        [self.conversationAvatarImageView.topAnchor constraintEqualToAnchor:avatarSurface.topAnchor],
        [self.conversationAvatarImageView.leadingAnchor constraintEqualToAnchor:avatarSurface.leadingAnchor],
        [self.conversationAvatarImageView.trailingAnchor constraintEqualToAnchor:avatarSurface.trailingAnchor],
        [self.conversationAvatarImageView.bottomAnchor constraintEqualToAnchor:avatarSurface.bottomAnchor],

        [self.conversationTypeLabel.topAnchor constraintEqualToAnchor:surface.topAnchor constant:18.0],
        [self.conversationTypeLabel.leadingAnchor constraintEqualToAnchor:avatarSurface.trailingAnchor constant:14.0],
        [self.conversationTypeLabel.heightAnchor constraintEqualToConstant:18.0],
        [self.conversationTypeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:56.0],
        [self.conversationTypeLabel.trailingAnchor constraintLessThanOrEqualToAnchor:surface.trailingAnchor constant:-68.0],

        [self.conversationTitleLabel.topAnchor constraintEqualToAnchor:self.conversationTypeLabel.bottomAnchor constant:5.0],
        [self.conversationTitleLabel.leadingAnchor constraintEqualToAnchor:self.conversationTypeLabel.leadingAnchor],
        [self.conversationTitleLabel.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-68.0],

        [self.conversationSubtitleLabel.topAnchor constraintEqualToAnchor:self.conversationTitleLabel.bottomAnchor constant:4.0],
        [self.conversationSubtitleLabel.leadingAnchor constraintEqualToAnchor:self.conversationTypeLabel.leadingAnchor],
        [self.conversationSubtitleLabel.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-68.0],
    ]];

    self.attachPhotoButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.attachPhotoButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.attachPhotoButton.backgroundColor = [PPMessageMatteColor() colorWithAlphaComponent:0.94];
    self.attachPhotoButton.tintColor = AppPrimaryClr;
    self.attachPhotoButton.layer.cornerRadius = 21.0;
    self.attachPhotoButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.attachPhotoButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.attachPhotoButton.layer.borderColor = [AppPrimaryClr colorWithAlphaComponent:0.16].CGColor;
    UIImageSymbolConfiguration *photoCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold];
    [self.attachPhotoButton setImage:[UIImage systemImageNamed:@"photo.on.rectangle.angled" withConfiguration:photoCfg] forState:UIControlStateNormal];
    self.attachPhotoButton.accessibilityLabel = kLang(@"ch_support_photo");
    [self.attachPhotoButton addTarget:self action:@selector(pp_presentImageAttachmentPicker) forControlEvents:UIControlEventTouchUpInside];
    [surface addSubview:self.attachPhotoButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.attachPhotoButton.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-14.0],
        [self.attachPhotoButton.centerYAnchor constraintEqualToAnchor:surface.centerYAnchor],
        [self.attachPhotoButton.widthAnchor constraintEqualToConstant:42.0],
        [self.attachPhotoButton.heightAnchor constraintEqualToConstant:42.0],
    ]];

    [self pp_updateConversationIdentityUI];
    return container;
}

- (void)pp_handlePremiumBackButton
{
    if ([self pp_usesInboxLayout] || UIAccessibilityIsReduceMotionEnabled()) {
        if (self.navigationController.viewControllers.count > 1) {
            [self.navigationController popViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled()];
        } else {
            [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
        }
        return;
    }
    [UIView animateWithDuration:0.08 delay:0.0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.premiumBackButton.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.14 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
            self.premiumBackButton.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL innerFinished) {
            if (self.navigationController.viewControllers.count > 1) {
                [self.navigationController popViewControllerAnimated:YES];
            } else {
                [self dismissViewControllerAnimated:YES completion:nil];
            }
        }];
    }];
}

- (void)pp_configureInput
{
    BOOL support = [self pp_usesInboxLayout];
    self.chatInputBar = support ? [[PPChatInputBar alloc] initForPartnerSupport] : [[PPChatInputBar alloc] init];
    if (support) {
        self.attachPhotoButton = self.chatInputBar.supportPhotoButton;
        [self.attachPhotoButton addTarget:self action:@selector(pp_presentImageAttachmentPicker) forControlEvents:UIControlEventTouchUpInside];
    }
    self.chatInputBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.chatInputBar.delegate = self;
    self.chatInputBar.placeholder = support ? kLang(@"ch_provider_reply_hint") : kLang(@"ch_provider_reply");
    self.chatInputBar.minHeight = support ? 58.0 : 64.0;
    self.chatInputBar.maxHeight = 140.0;
    [self.view addSubview:self.chatInputBar];

    NSMutableArray<NSLayoutConstraint *> *constraints = [@[
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.chatInputBar.topAnchor constant:-8.0],
        [self.chatInputBar.leadingAnchor constraintEqualToAnchor:self.tableView.leadingAnchor constant:14.0],
        [self.chatInputBar.trailingAnchor constraintEqualToAnchor:self.tableView.trailingAnchor constant:-14.0],
    ] mutableCopy];

    if (@available(iOS 15.0, *)) {
        UIKeyboardLayoutGuide *keyboardGuide = self.view.keyboardLayoutGuide;
        keyboardGuide.followsUndockedKeyboard = YES;
        self.usesKeyboardLayoutGuide = YES;

        self.inputBottomConstraint = [self.chatInputBar.bottomAnchor constraintEqualToAnchor:keyboardGuide.topAnchor constant:-6.0];
        self.inputBottomConstraint.priority = 999;
        self.inputRestingBottomConstraint = [self.chatInputBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10.0];
        self.inputRestingBottomConstraint.priority = 750;
        [constraints addObject:self.inputBottomConstraint];
        [constraints addObject:self.inputRestingBottomConstraint];
        [constraints addObject:[self.chatInputBar.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10.0]];
    } else {
        self.inputBottomConstraint = [self.chatInputBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10.0];
        [constraints addObject:self.inputBottomConstraint];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    
    if (support) {
        [self pp_configureSupportActions];
        return;
    }
    // Set initial content inset to account for input bar
    UIEdgeInsets inset = self.tableView.contentInset;
    inset.bottom = self.chatInputBar.minHeight + 8.0;
    self.tableView.contentInset = inset;
    self.tableView.scrollIndicatorInsets = inset;
}

- (UIButton *)pp_historyActionWithTitle:(NSString *)title icon:(NSString *)symbol action:(SEL)action
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityLabel = title;
    [button setTitle:title forState:UIControlStateNormal];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.tintColor = UIColor.ppAccentText;
    [button setTitleColor:UIColor.ppAccentText forState:UIControlStateNormal];
    button.backgroundColor = UIColor.ppSurface;
    button.titleLabel.font = PPMessageScaledFont([Styling fontBold:15], UIFontTextStyleFootnote);
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.titleLabel.numberOfLines = 0;
    button.contentEdgeInsets = UIEdgeInsetsMake(8, 16, 8, 16);
    button.layer.cornerRadius = 22;
    button.layer.shadowOpacity = 0.09;
    button.layer.shadowRadius = 7;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    height.priority = 999;
    height.active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)pp_configureSupportActions
{
    self.latestButton = [self pp_historyActionWithTitle:kLang(@"ch_support_new") icon:@"arrow.down"
                                                action:@selector(pp_jumpToLatestSupportMessage)];
    self.historyRetryButton = [self pp_historyActionWithTitle:kLang(@"TryAgain") icon:@"arrow.clockwise"
                                                      action:@selector(pp_retrySupportHistory)];
    self.latestButton.accessibilityIdentifier = @"support.history.latest";
    self.historyRetryButton.accessibilityIdentifier = @"support.history.retry";
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.historyRetryButton, self.latestButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentTrailing;
    stack.spacing = 8;
    self.supportActions = stack;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.bottomAnchor constraintEqualToAnchor:self.chatInputBar.topAnchor constant:-12],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16]
    ]];
    [self pp_updateSupportActions];
}

- (void)pp_updateSupportActions
{
    BOOL showRetry = !self.supportSessionEnded && self.historyFailed;
    BOOL showLatest = !self.supportSessionEnded && !showRetry && !self.followingLatest && self.messages.count > 0;
    NSString *title = self.hasNewSupportMessages ? kLang(@"ch_support_new") : kLang(@"ch_support_latest");
    [self.latestButton setTitle:title forState:UIControlStateNormal];
    self.latestButton.accessibilityLabel = title;
    self.latestButton.hidden = !showLatest;
    self.historyRetryButton.hidden = !showRetry;
    self.supportActions.hidden = !(showLatest || showRetry);
}

- (void)pp_jumpToLatestSupportMessage
{
    self.hasNewSupportMessages = NO;
    self.followingLatest = YES;
    [self pp_updateSupportActions];
    [self pp_scrollToBottomAnimated:!UIAccessibilityIsReduceMotionEnabled()];
    [self pp_markIncomingMessagesAsRead];
}

- (void)pp_retrySupportHistory
{
    if (![self pp_supportSessionActive]) return;
    self.historyFailed = NO;
    [self pp_updateSupportActions];
    [self.messagesListener remove];
    self.messagesListener = nil;
    [self pp_startObservingMessages];
    [self pp_startObservingThread];
}

#pragma mark - Conversation Identity

- (NSString *)pp_defaultParticipantIdentityType
{
    NSString *otherUserID = PPMessageTrimmedString(self.chatThread.otherUser.ID);
    NSString *conversationType = [PPMessageTrimmedString(self.chatThread.conversationType) lowercaseString];
    if ([conversationType containsString:@"support"] &&
        otherUserID.length > 0 &&
        [otherUserID isEqualToString:PPMessageTrimmedString(self.chatThread.supportUserID)]) {
        return PPChatParticipantTypeConsole;
    }
    return PPChatParticipantTypeForProfile(nil, self.chatThread.sourcePlatform);
}

- (void)pp_fetchIdentityForUserID:(NSString *)userID
                    sourcePlatform:(NSString *)sourcePlatform
                        completion:(void (^)(UserModel * _Nullable user, NSString *participantType))completion
{
    NSString *safeUserID = PPMessageTrimmedString(userID);
    if (safeUserID.length == 0) {
        if (completion) completion(nil, PPChatParticipantTypeForProfile(nil, sourcePlatform));
        return;
    }

    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db) { if (completion) completion(nil, PPChatParticipantTypeForProfile(nil, sourcePlatform)); return; }
    FIRDocumentReference *profileRef = [[db collectionWithPath:@"UsersCol"] documentWithPath:safeUserID];
    [profileRef getDocumentWithCompletion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *profile = (!error && snapshot.exists) ? (snapshot.data ?: @{}) : @{};
            UserModel *user = (!error && snapshot.exists) ? [[UserModel alloc] initWithSnapshot:snapshot] : nil;
            NSString *participantType = PPChatParticipantTypeForProfile(profile, sourcePlatform);
            if (completion) completion(user, participantType);
        });
    }];
}

- (void)pp_loadConversationIdentities
{
    NSString *participantID = PPMessageTrimmedString(self.chatThread.otherUser.ID);
    __weak typeof(self) weakSelf = self;
    [self pp_fetchIdentityForUserID:participantID
                    sourcePlatform:self.chatThread.sourcePlatform
                        completion:^(UserModel *user, NSString *participantType) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || (strongSelf.openedFromInbox && ![strongSelf pp_supportSessionActive])) return;
        if (strongSelf.openedFromInbox && (!user || ![participantID isEqualToString:user.ID])) return;

        if (user) {
            UserModel *fallbackUser = strongSelf.chatThread.otherUser;
            if (user.PPBestDisplayName.length == 0) {
                user.UserName = fallbackUser.PPBestDisplayName;
            }
            if (!user.UserImageUrl && fallbackUser.UserImageUrl) {
                user.UserImageUrl = fallbackUser.UserImageUrl;
            }
            strongSelf.chatThread.otherUser = user;
        }
        NSString *defaultType = [strongSelf pp_defaultParticipantIdentityType];
        strongSelf.participantIdentityType = [defaultType isEqualToString:PPChatParticipantTypeConsole]
            ? defaultType
            : (participantType.length > 0 ? participantType : defaultType);
        strongSelf.chatThread.participantType = strongSelf.participantIdentityType;
        [strongSelf pp_updateConversationIdentityUI];
        if (strongSelf.openedFromInbox && ![strongSelf.conversationSubtitleLabel.text isEqualToString:kLang(@"ch_provider_typing_hint")]) {
            strongSelf.conversationSubtitleLabel.text = PPMessageLocalizedParticipantType(strongSelf.participantIdentityType);
        }
        [strongSelf.tableView reloadData];
    }];

    if (self.openedFromInbox) return;
    NSString *currentUserID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    [self pp_fetchIdentityForUserID:currentUserID
                    sourcePlatform:@"pro_ios"
                        completion:^(__unused UserModel *user, NSString *participantType) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.currentIdentityType = participantType.length > 0
            ? participantType
            : PPChatParticipantTypeProvider;
        [strongSelf.tableView reloadData];
    }];
}

- (void)pp_updateConversationIdentityUI
{
    if (!self.conversationTitleLabel) return;

    NSString *name = PPMessageTrimmedString(self.chatThread.otherUser.PPBestDisplayName);
    if (name.length == 0 || (self.openedFromInbox && [name isEqualToString:self.chatThread.otherUser.ID])) {
        name = kLang(@"ch_provider_customer_fallback");
    }
    self.conversationTitleLabel.text = name;
    self.conversationAvatarFallbackLabel.text = PPMessageInitialForName(name);
    self.conversationAvatarFallbackLabel.hidden = NO;

    NSString *participantType = self.participantIdentityType.length > 0
        ? self.participantIdentityType
        : [self pp_defaultParticipantIdentityType];
    if (self.openedFromInbox) {
        self.conversationAvatarImageView.backgroundColor = [participantType isEqualToString:PPChatParticipantTypeProvider]
            ? UIColor.ppQuietLilac : UIColor.ppMineralBeige;
    }
    UIColor *typeColor = PPMessageParticipantTypeColor(participantType);
    self.conversationTypeLabel.text = [NSString stringWithFormat:@"  %@  ", PPMessageLocalizedParticipantType(participantType)];
    self.conversationTypeLabel.textColor = typeColor;
    self.conversationTypeLabel.backgroundColor = [typeColor colorWithAlphaComponent:0.11];

    [self.conversationAvatarImageView sd_cancelCurrentImageLoad];
    [PPPeekabooOverlay hideFrom:self.conversationAvatarImageView];
    self.conversationAvatarImageView.image = nil;
    NSString *photoURL = PPMessageTrimmedString(self.chatThread.otherUser.UserImageUrl.absoluteString);
    if (photoURL.length == 0) photoURL = PPMessageTrimmedString(self.chatThread.supportPhotoURLString);
    if (photoURL.length > 0) {
        NSString *representedUserID = PPMessageTrimmedString(self.chatThread.otherUser.ID);
        self.conversationAvatarFallbackLabel.hidden = YES;
        [PPPeekabooOverlay showAvatarWithName:name on:self.conversationAvatarImageView];
        __weak typeof(self) weakSelf = self;
        [self.conversationAvatarImageView sd_setImageWithURL:[NSURL URLWithString:photoURL]
                                           placeholderImage:nil
                                                  completed:^(UIImage * _Nullable image,
                                                              NSError * _Nullable error,
                                                              SDImageCacheType cacheType,
                                                              NSURL * _Nullable imageURL) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [PPPeekabooOverlay hideFrom:strongSelf.conversationAvatarImageView];
            if (![PPMessageTrimmedString(strongSelf.chatThread.otherUser.ID) isEqualToString:representedUserID]) {
                return;
            }
            strongSelf.conversationAvatarFallbackLabel.hidden = image != nil;
        }];
    }

    self.conversationTitleLabel.accessibilityLabel = self.openedFromInbox ? name :
        [NSString stringWithFormat:@"%@, %@", name, PPMessageLocalizedParticipantType(participantType)];
}

- (NSString *)pp_identityTypeForMessage:(NSDictionary *)message
{
    NSString *senderID = PPMessageTrimmedString(message[@"senderID"] ?: message[@"senderId"]);
    NSString *employeeID = PPMessageTrimmedString(message[@"employeeID"] ?: message[@"employeeId"]);
    NSString *currentUserID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (senderID.length > 0 && [senderID isEqualToString:currentUserID]) {
        return self.currentIdentityType.length > 0 ? self.currentIdentityType : PPChatParticipantTypeProvider;
    }
    if (employeeID.length > 0) {
        return PPChatParticipantTypeConsole;
    }

    NSString *participantID = PPMessageTrimmedString(self.chatThread.otherUser.ID);
    if (senderID.length > 0 && [senderID isEqualToString:participantID]) {
        return self.participantIdentityType.length > 0 ? self.participantIdentityType : [self pp_defaultParticipantIdentityType];
    }
    if (senderID.length > 0 && ![self.chatThread.memberIDs containsObject:senderID]) {
        return PPChatParticipantTypeConsole;
    }
    return self.participantIdentityType.length > 0 ? self.participantIdentityType : [self pp_defaultParticipantIdentityType];
}


#pragma mark - Messaging

- (void)pp_startObservingMessages
{
    if (self.messagesListener) return;
    BOOL inbox = [self pp_usesInboxLayout];
    if (inbox && ![self pp_supportSessionActive]) return;
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db || !self.chatThread.ID.length) {
        self.historyLoading = NO;
        self.historyFailed = YES;
        self.isExpandingMessagePage = NO;
        [self pp_updateEmptyState];
        return;
    }
    NSUInteger generation = ++self.messageGeneration;
    self.historyLoading = YES;
    self.historyFailed = NO;
    [self pp_updateEmptyState];

    FIRCollectionReference *messagesRef =
    [[[db collectionWithPath:@"Chats"]
      documentWithPath:self.chatThread.ID]
     collectionWithPath:@"Messages"];
    FIRQuery *query = [[messagesRef queryOrderedByField:@"timestamp" descending:YES]
                       queryLimitedTo:self.messagePageLimit];
    __weak typeof(self) weakSelf = self;
    self.messagesListener = [query addSnapshotListener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || generation != strongSelf.messageGeneration ||
                (inbox && ![strongSelf pp_supportSessionActive])) return;
            strongSelf.historyLoading = NO;
            strongSelf.historyFailed = error != nil || !snapshot;
            if (strongSelf.historyFailed) {
                strongSelf.isExpandingMessagePage = NO;
                if (inbox && (error.code == FIRFirestoreErrorCodePermissionDenied ||
                              error.code == FIRFirestoreErrorCodeUnauthenticated)) {
                    [strongSelf pp_cancelActiveWorkForSessionReset];
                    return;
                }
                [strongSelf pp_updateEmptyState];
                return;
            }

            NSMutableArray<NSDictionary *> *loaded = [NSMutableArray arrayWithCapacity:snapshot.documents.count];
            for (FIRDocumentSnapshot *doc in snapshot.documents.reverseObjectEnumerator) {
                if (!doc.exists) continue;
                NSMutableDictionary *data = [(doc.data ?: @{}) mutableCopy];
                if (doc.documentID.length > 0 && PPMessageTrimmedString(data[@"ID"]).length == 0) {
                    data[@"ID"] = doc.documentID;
                }
                [loaded addObject:data];
            }
            [strongSelf pp_applyMessages:loaded];
        });
    }];
}

- (void)pp_applyMessages:(NSMutableArray<NSDictionary *> *)loaded
{
    UITableView *table = self.tableView;
    BOOL inbox = [self pp_usesInboxLayout];
    BOOL preserve = inbox && !self.followingLatest && self.messages.count > 0;
    CGFloat offset = table.contentOffset.y;
    NSInteger anchor = NSNotFound;
    CGFloat distance = 0;
    if (preserve) {
        // A larger page prepends messages. A live update can also shift the query window.
        // Keep a still-visible message at its previous distance from the top in both cases.
        for (NSIndexPath *path in table.indexPathsForVisibleRows) {
            if (path.row >= (NSInteger)self.messages.count) continue;
            NSString *identifier = PPMessageTrimmedString(self.messages[path.row][@"ID"]);
            if (!identifier.length) continue;
            anchor = [loaded indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
                return [identifier isEqualToString:PPMessageTrimmedString(item[@"ID"])];
            }];
            if (anchor != NSNotFound) {
                distance = CGRectGetMinY([table rectForRowAtIndexPath:path]) - offset;
                break;
            }
        }
        NSString *previousID = PPMessageTrimmedString(self.messages.lastObject[@"ID"]);
        NSDictionary *newest = loaded.lastObject;
        if (previousID.length && ![previousID isEqualToString:PPMessageTrimmedString(newest[@"ID"])] &&
            [self pp_messageIsUnread:newest currentUID:self.supportSessionUID]) {
            self.hasNewSupportMessages = YES;
        }
    }
    self.applyingSupportSnapshot = inbox;
    self.messages = loaded;
    [table reloadData];
    [table layoutIfNeeded];
    if (preserve && loaded.count) {
        if (anchor != NSNotFound) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:anchor inSection:0];
            [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionTop animated:NO];
            [table layoutIfNeeded];
            offset = CGRectGetMinY([table rectForRowAtIndexPath:path]) - distance;
        }
        CGFloat limit = table.contentSize.height + table.adjustedContentInset.bottom - CGRectGetHeight(table.bounds);
        offset = MAX(-table.adjustedContentInset.top, MIN(offset, limit));
        [table setContentOffset:CGPointMake(0, offset) animated:NO];
    } else if (!inbox && self.isExpandingMessagePage && self.previousContentHeightBeforeExpansion > 0) {
        CGFloat delta = MAX(0.0, table.contentSize.height - self.previousContentHeightBeforeExpansion);
        [table setContentOffset:CGPointMake(0, self.previousContentOffsetYBeforeExpansion + delta) animated:NO];
    } else {
        if (inbox) {
            self.followingLatest = YES;
            self.hasNewSupportMessages = NO;
        }
        [self pp_scrollToBottomAnimated:!inbox && self.didAnimateMessages];
    }
    self.applyingSupportSnapshot = NO;
    self.isExpandingMessagePage = NO;
    self.previousContentHeightBeforeExpansion = 0;
    self.previousContentOffsetYBeforeExpansion = 0;
    [self pp_updateEmptyState];
    if (!inbox) [self pp_animateVisibleMessagesIfNeeded];
    [self pp_markIncomingMessagesAsRead];
}

- (void)pp_loadOlderMessagesIfNeeded
{
    if (self.isExpandingMessagePage || self.messages.count < self.messagePageLimit) return;
    if ([self pp_usesInboxLayout] && ![self pp_supportSessionActive]) return;
    self.isExpandingMessagePage = YES;
    self.previousContentHeightBeforeExpansion = self.tableView.contentSize.height;
    self.previousContentOffsetYBeforeExpansion = self.tableView.contentOffset.y;
    self.messagePageLimit += PPMessagePageStep;
    [self.messagesListener remove];
    self.messagesListener = nil;
    [self pp_startObservingMessages];
}

- (BOOL)pp_messageIsUnread:(NSDictionary *)message currentUID:(NSString *)currentUID
{
    NSString *receiverID = PPMessageTrimmedString(message[@"receiverID"] ?: message[@"receiverId"]);
    if (![receiverID isEqualToString:currentUID]) return NO;

    return PPMessageStatusValue(message[@"status"]) < PPMessageStatusRead;
}

- (BOOL)pp_isPartnerSupportThread
{
    NSString *conversationType = PPMessageTrimmedString(self.chatThread.conversationType).lowercaseString;
    return [conversationType isEqualToString:@"provider_support"] ||
           [self.chatThread.ID hasPrefix:@"provider_support_"];
}

- (BOOL)pp_isNonPartnerSupportThread
{
    if ([self pp_isPartnerSupportThread]) return NO;
    NSString *conversationType = PPMessageTrimmedString(self.chatThread.conversationType).lowercaseString;
    return self.chatThread.supportThread ||
           [conversationType isEqualToString:@"support"] ||
           [conversationType isEqualToString:@"user_support"];
}

- (BOOL)pp_supportSessionActive
{
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (self.supportSessionEnded || session.isSuspendedOrLocked || session.isTransitionInProgress || !session.activeUID.length) return NO;
    return ![self pp_usesInboxLayout] ||
        (self.supportSessionGeneration == session.sessionGeneration && [self.supportSessionUID isEqualToString:session.activeUID]);
}

- (void)pp_markIncomingMessagesAsRead
{
    if (![self pp_supportSessionActive] || [self pp_isNonPartnerSupportThread]) return;
    NSString *currentUID = [self pp_usesInboxLayout] ? self.supportSessionUID : [PPProSessionCoordinator.shared activeUID];
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!currentUID.length || !functions || self.chatThread.ID.length == 0) return;

    if ([self pp_usesInboxLayout]) {
        if (!self.followingLatest || !self.viewIfLoaded.window ||
            self.presentedViewController || self.historyFailed || self.historyLoading) return;
        BOOL unread = NO;
        for (NSDictionary *message in self.messages.reverseObjectEnumerator) {
            if ([self pp_messageIsUnread:message currentUID:currentUID]) { unread = YES; break; }
        }
        if (!unread) return;
    } else {
        if (!self.viewIfLoaded.window || self.historyFailed || self.historyLoading) return;
        if (self.didPerformInitialMarkRead) {
            BOOL unread = NO;
            for (NSDictionary *message in self.messages.reverseObjectEnumerator) {
                if ([self pp_messageIsUnread:message currentUID:currentUID]) { unread = YES; break; }
            }
            if (!unread) return;
        }
    }

    if (self.isMarkingMessagesRead) {
        self.pendingMarkMessagesRead = YES;
        return;
    }
    self.isMarkingMessagesRead = YES;

    // FIRHTTPSCallable bridges to a non-optional Swift @MainActor closure;
    // passing nil crashes inside the Objective-C block thunk (address=0x10).
    NSUInteger generation = self.messageGeneration;
    __weak typeof(self) weakSelf = self;
    void (^completionHandler)(FIRHTTPSCallableResult * _Nullable, NSError * _Nullable) =
        ^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
            NSDictionary *response = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            BOOL hasMore = !error &&
                [response[@"hasMore"] respondsToSelector:@selector(boolValue)] &&
                [response[@"hasMore"] boolValue] &&
                [response[@"acknowledgedMessageCount"] respondsToSelector:@selector(integerValue)] &&
                [response[@"acknowledgedMessageCount"] integerValue] > 0;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.isMarkingMessagesRead = NO;
                BOOL shouldReplay = strongSelf.pendingMarkMessagesRead || hasMore;
                strongSelf.pendingMarkMessagesRead = NO;
                if (generation != strongSelf.messageGeneration || ![strongSelf pp_supportSessionActive]) return;
                if (!error) {
                    strongSelf.didPerformInitialMarkRead = YES;
                }
                if (shouldReplay) {
                    [strongSelf pp_markIncomingMessagesAsRead];
                }
            });
        };

    if ([self pp_isPartnerSupportThread]) {
        FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"supportChatCommand"];
        callable.timeoutInterval = 30.0;
        [callable callWithObject:@{
            @"action": @"mark_read",
            @"threadId": self.chatThread.ID,
            @"sourceApp": @"pro_ios",
            @"sourcePlatform": @"ios"
        } completion:completionHandler];
        return;
    }

    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"chatMessageCommand"];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:@{
        @"action": @"mark_read",
        @"threadId": self.chatThread.ID
    } completion:completionHandler];
}

- (void)pp_startObservingThread
{
    if (self.threadListener || self.chatThread.ID.length == 0 || ![self pp_supportSessionActive]) return;
    NSUInteger generation = ++self.threadGeneration;
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db) return;
    FIRDocumentReference *threadRef = [[db collectionWithPath:@"Chats"] documentWithPath:self.chatThread.ID];
    __weak typeof(self) weakSelf = self;
    self.threadListener = [threadRef addSnapshotListener:^(FIRDocumentSnapshot *snapshot, NSError *error) {
        if (error || !snapshot.exists) return;
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSDictionary *data = snapshot.data ?: @{};
        NSString *otherUID = PPMessageTrimmedString(strongSelf.chatThread.otherUser.ID);
        BOOL isTyping = NO;
        NSDictionary *typingStatus = [data[@"typingStatus"] isKindOfClass:NSDictionary.class] ? data[@"typingStatus"] : nil;
        NSDictionary *typing = [data[@"typing"] isKindOfClass:NSDictionary.class] ? data[@"typing"] : nil;
        if (otherUID.length > 0) {
            id tsVal = typingStatus[otherUID];
            id tVal = typing[otherUID];
            BOOL tsBool = [tsVal respondsToSelector:@selector(boolValue)] ? [tsVal boolValue] : NO;
            BOOL tBool = [tVal respondsToSelector:@selector(boolValue)] ? [tVal boolValue] : NO;
            isTyping = tsBool || tBool;
        }
        NSString *subtitleText = isTyping ? kLang(@"ch_provider_typing_hint") : kLang(@"ch_provider_reply_hint");
        if (!isTyping && [strongSelf pp_isPartnerSupportThread]) {
            NSString *status = [PPMessageTrimmedString(data[@"supportStatus"]) lowercaseString];
            if ([status isEqualToString:@"active"]) {
                subtitleText = kLang(@"ch_partner_support_status_active");
            } else if ([status isEqualToString:@"resolved"]) {
                subtitleText = kLang(@"ch_partner_support_status_resolved");
            } else if ([status isEqualToString:@"closed"]) {
                subtitleText = kLang(@"ch_partner_support_status_closed");
            } else {
                subtitleText = kLang(@"ch_partner_support_status_waiting");
            }
        }
        if (!isTyping && [strongSelf pp_usesInboxLayout] && ![strongSelf pp_isPartnerSupportThread]) {
            subtitleText = PPMessageLocalizedParticipantType(strongSelf.participantIdentityType);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != strongSelf.threadGeneration || ![strongSelf pp_supportSessionActive]) return;
            strongSelf.conversationSubtitleLabel.text = subtitleText;
        });
    }];
}

- (void)pp_setTypingActive:(BOOL)isTyping
{
    if (([self pp_usesInboxLayout] && ![self pp_supportSessionActive]) || [self pp_isNonPartnerSupportThread]) return;
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (currentUID.length == 0 || self.chatThread.ID.length == 0) return;
    if (self.didWriteTypingActive == isTyping) return;
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) return;
    self.didWriteTypingActive = isTyping;

    // Must remain non-null for Swift FIRHTTPSCallable bridging and capture-free
    // because -dealloc invokes -[self pp_setTypingActive:NO].
    void (^completionHandler)(FIRHTTPSCallableResult * _Nullable, NSError * _Nullable) =
        ^(__unused FIRHTTPSCallableResult * _Nullable result, __unused NSError * _Nullable error) {};

    if ([self pp_isPartnerSupportThread]) {
        FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"supportChatCommand"];
        callable.timeoutInterval = 30.0;
        [callable callWithObject:@{
            @"action": @"set_typing",
            @"threadId": self.chatThread.ID,
            @"isTyping": @(isTyping),
            @"sourceApp": @"pro_ios",
            @"sourcePlatform": @"ios"
        } completion:completionHandler];
        return;
    }

    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"chatMessageCommand"];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:@{
        @"action": @"set_typing",
        @"threadId": self.chatThread.ID,
        @"isTyping": @(isTyping)
    } completion:completionHandler];
}

- (void)pp_typingDebounceDidFire:(NSTimer *)timer
{
    [self pp_setTypingActive:NO];
}

- (NSString *)pp_receiverIDForCurrentSender:(NSString *)senderID
{
    NSString *receiverID = PPMessageTrimmedString(self.chatThread.otherUser.ID);
    if (receiverID.length > 0) return receiverID;

    for (NSString *memberID in self.chatThread.memberIDs) {
        NSString *candidate = PPMessageTrimmedString(memberID);
        if (candidate.length > 0 && ![candidate isEqualToString:senderID]) {
            return candidate;
        }
    }
    return @"";
}

- (void)pp_sendMessage
{
    if (self.isSendingMessage || ![self pp_supportSessionActive]) return;
    BOOL isPartnerSupport = [self pp_isPartnerSupportThread];
    NSString *conversationType = PPMessageTrimmedString(self.chatThread.conversationType);
    if (!isPartnerSupport && (self.chatThread.supportThread || [conversationType isEqualToString:@"support"] || [conversationType isEqualToString:@"user_support"])) {
        [PPToast toast:kLang(@"Deliv_CannotChatProvider")];
        return;
    }
    NSString *text = PPMessageTrimmedString(self.chatInputBar.textView.text);
    if (text.length == 0) return;

    NSString *senderID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *receiverID = [self pp_receiverIDForCurrentSender:senderID];
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (senderID.length == 0 || (!isPartnerSupport && receiverID.length == 0) || !functions || self.chatThread.ID.length == 0) {
        [PPToast toast:kLang(@"ch_support_send_error")];
        return;
    }

    [self pp_setSendInFlight:YES];

    // A timeout may follow an accepted write. Retries of the same draft reuse its idempotency key.
    NSString *messageID = [self.retryText isEqualToString:text] && self.retryMessageID.length
        ? self.retryMessageID : NSUUID.UUID.UUIDString;
    NSString *callableName = isPartnerSupport ? @"supportChatCommand" : @"chatMessageCommand";
    NSDictionary *payload = isPartnerSupport
        ? @{
            @"action": @"send_customer_message",
            @"threadId": self.chatThread.ID,
            @"messageId": messageID,
            @"sourceApp": @"pro_ios",
            @"sourcePlatform": @"ios",
            @"message": @{
                @"text": text,
                @"type": @0
            }
        }
        : @{
            @"action": @"send",
            @"threadId": self.chatThread.ID,
            @"messageId": messageID,
            @"receiverID": receiverID,
            @"text": text,
            @"message": @{
                @"text": text,
                @"type": @0,
                @"sourceApp": @"pro_ios",
                @"sourcePlatform": @"ios"
            }
        };

    __weak typeof(self) weakSelf = self;
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:callableName];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        NSDictionary *response = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf pp_supportSessionActive]) return;
            [strongSelf pp_setSendInFlight:NO];
            if (error || ![response[@"ok"] isEqual:@YES]) {
                strongSelf.retryText = text;
                strongSelf.retryMessageID = messageID;
                [PPToast toast:kLang(@"ch_support_send_error")];
                return;
            }
            strongSelf.retryText = nil;
            strongSelf.retryMessageID = nil;
            if ([PPMessageTrimmedString(strongSelf.chatInputBar.textView.text) isEqualToString:text]) {
                [strongSelf.chatInputBar clearInput];
                [strongSelf pp_setTypingActive:NO];
            }
        });
    }];
}

- (void)pp_sendVoiceRecordingAtURL:(NSURL *)fileURL duration:(NSTimeInterval)duration waveformSamples:(NSArray<NSNumber *> *)waveformSamples
{
    if (self.isSendingMessage || ![self pp_supportSessionActive]) {
        if (fileURL.isFileURL) [NSFileManager.defaultManager removeItemAtURL:fileURL error:nil];
        return;
    }
    BOOL isPartnerSupport = [self pp_isPartnerSupportThread];
    NSString *conversationType = PPMessageTrimmedString(self.chatThread.conversationType);
    if (!isPartnerSupport && (self.chatThread.supportThread || [conversationType isEqualToString:@"support"] || [conversationType isEqualToString:@"user_support"])) {
        [PPToast toast:kLang(@"Deliv_CannotChatProvider")];
        return;
    }
    if (fileURL.path.length == 0 || duration <= 0) return;

    NSString *senderID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *receiverID = [self pp_receiverIDForCurrentSender:senderID];
    FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
    if (senderID.length == 0 || (!isPartnerSupport && receiverID.length == 0) || !storage || self.chatThread.ID.length == 0) {
        [PPToast toast:kLang(@"ch_provider_voice_send_error")];
        return;
    }

    NSData *audioData = [NSData dataWithContentsOfURL:fileURL];
    if (audioData.length == 0) {
        [PPToast toast:kLang(@"ch_provider_voice_send_error")];
        return;
    }

    [self pp_setSendInFlight:YES];

    NSString *messageID = [[NSUUID UUID] UUIDString];
    NSString *storagePath = [NSString stringWithFormat:@"Chats/%@/media/audio/%@.m4a", self.chatThread.ID, messageID];
    FIRStorageReference *ref = [[storage reference] child:storagePath];
    FIRStorageMetadata *metadata = [FIRStorageMetadata new];
    metadata.contentType = @"audio/mp4";
    metadata.customMetadata = @{
        @"uploaded_by": senderID,
        @"thread_id": self.chatThread.ID ?: @"",
        @"message_id": messageID,
        @"media_type": @"audio"
    };
    FIRStorageUploadTask *task = [ref putData:audioData metadata:metadata];
    self.audioUploadTask = task;
    self.activeVoiceUploadURL = fileURL;

    __weak typeof(self) weakSelf = self;
    [task observeStatus:FIRStorageTaskStatusFailure handler:^(__unused FIRStorageTaskSnapshot *snapshot) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf pp_supportSessionActive]) return;
            strongSelf.audioUploadTask = nil;
            strongSelf.activeVoiceUploadURL = nil;
            [strongSelf pp_setSendInFlight:NO];
            [NSFileManager.defaultManager removeItemAtURL:fileURL error:nil];
            [PPToast toast:kLang(@"ch_provider_voice_send_error")];
        });
    }];

    [task observeStatus:FIRStorageTaskStatusSuccess handler:^(__unused FIRStorageTaskSnapshot *snapshot) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:senderID] ||
            ![strongSelf pp_supportSessionActive]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                strongSelf.audioUploadTask = nil;
                strongSelf.activeVoiceUploadURL = nil;
                [strongSelf pp_setSendInFlight:NO];
                [NSFileManager.defaultManager removeItemAtURL:fileURL error:nil];
            });
            return;
        }
        [ref downloadURLWithCompletion:^(NSURL *downloadURL, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) innerSelf = weakSelf;
                if (!innerSelf) return;
                if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:senderID] ||
                    ![innerSelf pp_supportSessionActive]) {
                    innerSelf.audioUploadTask = nil;
                    innerSelf.activeVoiceUploadURL = nil;
                    [innerSelf pp_setSendInFlight:NO];
                    [NSFileManager.defaultManager removeItemAtURL:fileURL error:nil];
                    return;
                }
                if (!downloadURL || error) {
                    innerSelf.audioUploadTask = nil;
                    innerSelf.activeVoiceUploadURL = nil;
                    [innerSelf pp_setSendInFlight:NO];
                    [NSFileManager.defaultManager removeItemAtURL:fileURL error:nil];
                    [PPToast toast:kLang(@"ch_provider_voice_send_error")];
                    return;
                }

                [innerSelf pp_writeVoiceMessageWithID:messageID
                                                  url:downloadURL.absoluteString
                                             senderID:senderID
                                           receiverID:receiverID
                                             duration:duration
                                             fileSize:audioData.length
                                      waveformSamples:waveformSamples ?: @[]
                                         localFileURL:fileURL];
            });
        }];
    }];
}

- (void)pp_writeVoiceMessageWithID:(NSString *)messageID
                                url:(NSString *)urlString
                           senderID:(NSString *)senderID
                         receiverID:(NSString *)receiverID
                           duration:(NSTimeInterval)duration
                           fileSize:(NSUInteger)fileSize
                    waveformSamples:(NSArray<NSNumber *> *)waveformSamples
                       localFileURL:(NSURL *)localFileURL
{
    BOOL isPartnerSupport = [self pp_isPartnerSupportThread];
    NSMutableDictionary *messagePayload = [@{
        @"text": kLang(@"ch_provider_voice_message"),
        @"type": @2,
        @"fileURL": urlString ?: @"",
        @"mimeType": @"audio/mp4",
        @"fileSize": @(fileSize),
        @"mediaDuration": @(duration),
        @"sourceApp": @"pro_ios",
        @"sourcePlatform": @"ios"
    } mutableCopy];
    messagePayload[@"mediaThreadId"] = self.chatThread.ID;
    if (waveformSamples.count > 0) messagePayload[@"waveform"] = waveformSamples;
    NSString *callableName = isPartnerSupport ? @"supportChatCommand" : @"chatMessageCommand";
    NSDictionary *payload = isPartnerSupport
        ? @{
            @"action": @"send_customer_message",
            @"threadId": self.chatThread.ID,
            @"messageId": messageID,
            @"sourceApp": @"pro_ios",
            @"sourcePlatform": @"ios",
            @"message": messagePayload
        }
        : @{
            @"action": @"send",
            @"threadId": self.chatThread.ID,
            @"messageId": messageID,
            @"receiverID": receiverID,
            @"text": kLang(@"ch_provider_voice_message"),
            @"message": messagePayload
        };

    __weak typeof(self) weakSelf = self;
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions ||
        ![[PPProSessionCoordinator.shared activeUID] isEqualToString:senderID] ||
        ![self pp_supportSessionActive]) {
        self.audioUploadTask = nil;
        self.activeVoiceUploadURL = nil;
        [self pp_setSendInFlight:NO];
        [NSFileManager.defaultManager removeItemAtURL:localFileURL error:nil];
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:callableName];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        NSDictionary *response = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf pp_supportSessionActive]) return;
            strongSelf.audioUploadTask = nil;
            strongSelf.activeVoiceUploadURL = nil;
            [strongSelf pp_setSendInFlight:NO];
            if (error || ![response[@"ok"] isEqual:@YES]) {
                [NSFileManager.defaultManager removeItemAtURL:localFileURL error:nil];
                [PPToast toast:kLang(@"ch_provider_voice_send_error")];
                return;
            }
            [NSFileManager.defaultManager removeItemAtURL:localFileURL error:nil];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"forceReloadThreads" object:nil];
        });
    }];
}

- (void)pp_scrollToBottomAnimated:(BOOL)animated
{
    if ([self pp_usesInboxLayout]) {
        if (!self.followingLatest || self.supportSessionEnded) return;
        animated = animated && !UIAccessibilityIsReduceMotionEnabled();
    }
    NSInteger rows = [self.tableView numberOfRowsInSection:0];
    if (rows <= 0 || self.messages.count == 0) return;
    NSInteger targetRow = MIN(rows, (NSInteger)self.messages.count) - 1;
    NSIndexPath *last = [NSIndexPath indexPathForRow:targetRow inSection:0];
    [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:animated];
}

#pragma mark - State

- (void)pp_updateEmptyState
{
    if ([self pp_usesInboxLayout]) {
        if (self.supportSessionEnded) self.emptyLabel.text = kLang(@"ch_inbox_session");
        else if (self.historyFailed) self.emptyLabel.text = kLang(@"ch_support_history_error");
        else if (self.historyLoading) self.emptyLabel.text = kLang(@"ch_support_loading");
        else self.emptyLabel.text = kLang(@"ch_provider_no_messages");
        [self pp_updateSupportActions];
    }
    BOOL isEmpty = self.messages.count == 0;
    self.emptyLabel.hidden = !isEmpty;
    self.tableView.hidden = NO;
}

- (void)pp_setSendInFlight:(BOOL)inFlight
{
    self.isSendingMessage = inFlight;
    [self.chatInputBar setInputEnabled:!inFlight && !self.supportSessionEnded];
    [self.chatInputBar setSending:inFlight];
}

#pragma mark - Keyboard

- (void)pp_registerKeyboardNotifications
{
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_keyboardWillChange:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_keyboardWillChange:) name:UIKeyboardWillHideNotification object:nil];
}

- (void)pp_keyboardWillChange:(NSNotification *)notification
{
    NSDictionary *userInfo = notification.userInfo;
    CGRect keyboardFrame = [userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect keyboardInView = [self.view convertRect:keyboardFrame fromView:nil];
    if (!self.usesKeyboardLayoutGuide) {
        CGFloat overlap = MAX(0.0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(keyboardInView) - self.view.safeAreaInsets.bottom);
        BOOL isHide = [notification.name isEqualToString:UIKeyboardWillHideNotification];
        self.inputBottomConstraint.constant = isHide ? -10.0 : -(overlap + 10.0);
    }

    NSTimeInterval duration = [userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    if (duration <= 0.0) duration = 0.25;
    if (UIAccessibilityIsReduceMotionEnabled()) duration = 0;
    UIViewAnimationOptions options = ([userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue] << 16);
    [UIView animateWithDuration:duration delay:0.0 options:options animations:^{
        [self.view layoutIfNeeded];
        [self pp_scrollToBottomAnimated:NO];
    } completion:nil];
}

#pragma mark - Motion

- (void)pp_prepareEntranceState
{
    if (self.didPrepareEntranceAnimation || self.didRunEntranceAnimation) return;
    self.didPrepareEntranceAnimation = YES;

    if (UIAccessibilityIsReduceMotionEnabled()) {
        self.tableView.tableHeaderView.alpha = 1.0;
        self.tableView.tableHeaderView.transform = CGAffineTransformIdentity;
        self.chatInputBar.alpha = 1.0;
        self.chatInputBar.transform = CGAffineTransformIdentity;
        return;
    }

    self.tableView.tableHeaderView.alpha = 0.0;
    self.tableView.tableHeaderView.transform = CGAffineTransformConcat(CGAffineTransformMakeTranslation(0.0, 10.0),
                                                                       CGAffineTransformMakeScale(0.99, 0.99));
    self.chatInputBar.alpha = 0.0;
    self.chatInputBar.transform = CGAffineTransformMakeTranslation(0.0, 18.0);
}

- (void)pp_startAmbientMotionIfNeeded
{
    if (self.ambientMotionRunning || UIAccessibilityIsReduceMotionEnabled()) return;
    self.ambientMotionRunning = YES;
    [self.ambientTopGlowView.layer removeAllAnimations];
    [self.ambientBottomGlowView.layer removeAllAnimations];

    [UIView animateWithDuration:6.0
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAutoreverse | UIViewAnimationOptionRepeat | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.ambientTopGlowView.transform = CGAffineTransformConcat(CGAffineTransformMakeTranslation(-12.0, 16.0), CGAffineTransformMakeScale(1.06, 1.06));
        self.ambientTopGlowView.alpha = 0.52;
    } completion:nil];

    [UIView animateWithDuration:7.2
                          delay:0.3
                        options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAutoreverse | UIViewAnimationOptionRepeat | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self.ambientBottomGlowView.transform = CGAffineTransformConcat(CGAffineTransformMakeTranslation(16.0, -12.0), CGAffineTransformMakeScale(1.05, 1.05));
        self.ambientBottomGlowView.alpha = 0.60;
    } completion:nil];
}

- (void)pp_stopAmbientMotion
{
    self.ambientMotionRunning = NO;
    [self.ambientTopGlowView.layer removeAllAnimations];
    [self.ambientBottomGlowView.layer removeAllAnimations];
    self.ambientTopGlowView.transform = CGAffineTransformIdentity;
    self.ambientBottomGlowView.transform = CGAffineTransformIdentity;
}

- (void)pp_runEntranceAnimationIfNeeded
{
    if (self.didRunEntranceAnimation) return;
    self.didRunEntranceAnimation = YES;

    if (UIAccessibilityIsReduceMotionEnabled()) {
        self.tableView.tableHeaderView.alpha = 1.0;
        self.tableView.tableHeaderView.transform = CGAffineTransformIdentity;
        self.chatInputBar.alpha = 1.0;
        self.chatInputBar.transform = CGAffineTransformIdentity;
        return;
    }

    [UIView animateWithDuration:0.42 delay:0.0 usingSpringWithDamping:0.90 initialSpringVelocity:0.22 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.tableView.tableHeaderView.alpha = 1.0;
        self.tableView.tableHeaderView.transform = CGAffineTransformIdentity;
    } completion:nil];

    [UIView animateWithDuration:0.44 delay:0.06 usingSpringWithDamping:0.86 initialSpringVelocity:0.28 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.chatInputBar.alpha = 1.0;
        self.chatInputBar.transform = CGAffineTransformIdentity;
    } completion:nil];
    [self pp_animateVisibleMessagesIfNeeded];
}

- (void)pp_animateVisibleMessagesIfNeeded
{
    if (self.didAnimateMessages || UIAccessibilityIsReduceMotionEnabled()) return;
    self.didAnimateMessages = YES;
    NSArray<UITableViewCell *> *cells = self.tableView.visibleCells;
    [cells enumerateObjectsUsingBlock:^(UITableViewCell *cell, NSUInteger idx, __unused BOOL *stop) {
        cell.contentView.alpha = 0.0;
        cell.contentView.transform = CGAffineTransformMakeTranslation(0.0, 14.0);
        [UIView animateWithDuration:0.38 delay:MIN(idx, 8) * 0.03 usingSpringWithDamping:0.88 initialSpringVelocity:0.24 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
            cell.contentView.alpha = 1.0;
            cell.contentView.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

#pragma mark - Audio Playback

- (void)pp_handleAudioTapForMessageID:(NSString *)messageID fileURL:(NSString *)fileURL
{
    if (messageID.length == 0 || fileURL.length == 0) return;

    if ([self.playingAudioMessageID isEqualToString:messageID] && self.audioPlayer.isPlaying) {
        [self pp_stopAudioPlaybackAndRefresh:YES];
        return;
    }

    if ([self.loadingAudioMessageID isEqualToString:messageID]) return;

    NSString *previousID = self.playingAudioMessageID ?: self.loadingAudioMessageID ?: @"";
    [self pp_stopAudioPlaybackAndRefresh:NO];
    self.loadingAudioMessageID = messageID;
    [self pp_reloadAudioRowsForMessageIDs:@[previousID, messageID]];

    NSURL *url = [NSURL URLWithString:fileURL];
    if (!url) {
        self.loadingAudioMessageID = nil;
        [self pp_reloadAudioRowsForMessageIDs:@[messageID]];
        [PPToast toast:kLang(@"ch_provider_voice_play_error")];
        return;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = [NSData dataWithContentsOfURL:url];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (![strongSelf.loadingAudioMessageID isEqualToString:messageID]) return;
            if (data.length == 0) {
                strongSelf.loadingAudioMessageID = nil;
                [strongSelf pp_reloadAudioRowsForMessageIDs:@[messageID]];
                [PPToast toast:kLang(@"ch_provider_voice_play_error")];
                return;
            }

            NSError *sessionError = nil;
            [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:&sessionError];
            [AVAudioSession.sharedInstance setActive:YES error:&sessionError];

            NSError *playerError = nil;
            strongSelf.audioPlayer = [[AVAudioPlayer alloc] initWithData:data error:&playerError];
            strongSelf.audioPlayer.delegate = strongSelf;
            if (!strongSelf.audioPlayer || playerError || ![strongSelf.audioPlayer play]) {
                strongSelf.audioPlayer = nil;
                strongSelf.loadingAudioMessageID = nil;
                [strongSelf pp_reloadAudioRowsForMessageIDs:@[messageID]];
                [PPToast toast:kLang(@"ch_provider_voice_play_error")];
                return;
            }

            strongSelf.playingAudioMessageID = messageID;
            strongSelf.loadingAudioMessageID = nil;
            [strongSelf pp_reloadAudioRowsForMessageIDs:@[previousID, messageID]];
        });
    });
}

- (void)pp_stopAudioPlaybackAndRefresh:(BOOL)refresh
{
    NSString *previousPlaying = self.playingAudioMessageID ?: @"";
    NSString *previousLoading = self.loadingAudioMessageID ?: @"";
    [self.audioPlayer stop];
    self.audioPlayer.delegate = nil;
    self.audioPlayer = nil;
    self.playingAudioMessageID = nil;
    self.loadingAudioMessageID = nil;
    [AVAudioSession.sharedInstance setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    if (refresh) {
        [self pp_reloadAudioRowsForMessageIDs:@[previousPlaying, previousLoading]];
    }
}

- (void)pp_reloadAudioRowsForMessageIDs:(NSArray<NSString *> *)messageIDs
{
    NSMutableSet<NSString *> *ids = [NSMutableSet set];
    for (NSString *messageID in messageIDs) {
        NSString *trimmed = PPMessageTrimmedString(messageID);
        if (trimmed.length > 0) [ids addObject:trimmed];
    }
    if (ids.count == 0) return;

    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    [self.messages enumerateObjectsUsingBlock:^(NSDictionary *message, NSUInteger index, __unused BOOL *stop) {
        NSString *messageID = PPMessageTrimmedString(message[@"ID"] ?: message[@"id"]);
        if ([ids containsObject:messageID]) {
            [indexPaths addObject:[NSIndexPath indexPathForRow:index inSection:0]];
        }
    }];
    if (indexPaths.count == 0) return;

    [UIView performWithoutAnimation:^{
        [self.tableView reloadRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
    }];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag
{
    [self pp_stopAudioPlaybackAndRefresh:YES];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error
{
    [self pp_stopAudioPlaybackAndRefresh:YES];
    [PPToast toast:kLang(@"ch_provider_voice_play_error")];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return self.messages.count;
}

- (void)pp_presentImageAttachmentPicker
{
    if (self.isSendingMessage || ![self pp_supportSessionActive] || self.presentedViewController) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"ProviderAttachPhotoLibrary") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf pp_openImagePickerWithSource:UIImagePickerControllerSourceTypePhotoLibrary];
    }]];
    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"Camera") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [weakSelf pp_openImagePickerWithSource:UIImagePickerControllerSourceTypeCamera];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:kLang(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.attachPhotoButton;
    sheet.popoverPresentationController.sourceRect = self.attachPhotoButton.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)pp_openImagePickerWithSource:(UIImagePickerControllerSourceType)source
{
    if (![self pp_supportSessionActive]) return;
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = [UIImagePickerController isSourceTypeAvailable:source] ? source : UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker
{
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info
{
    UIImage *image = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        if (image) [self pp_sendImageAttachment:image];
    }];
}

- (void)pp_sendImageAttachment:(UIImage *)image
{
    if (self.isSendingMessage || ![self pp_supportSessionActive]) return;
    BOOL isPartnerSupport = [self pp_isPartnerSupportThread];
    NSString *conversationType = PPMessageTrimmedString(self.chatThread.conversationType);
    if (!isPartnerSupport && (self.chatThread.supportThread || [conversationType isEqualToString:@"support"] || [conversationType isEqualToString:@"user_support"])) {
        [PPToast toast:kLang(@"Deliv_CannotChatProvider")];
        return;
    }
    NSString *senderID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *receiverID = [self pp_receiverIDForCurrentSender:senderID];
    FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (senderID.length == 0 || (!isPartnerSupport && receiverID.length == 0) || !storage || !functions || self.chatThread.ID.length == 0) {
        [PPToast toast:kLang(@"ch_support_photo_send_error")];
        return;
    }

    NSData *jpegData = UIImageJPEGRepresentation(image, 0.82);
    if (jpegData.length == 0) {
        [PPToast toast:kLang(@"ch_support_upload_error")];
        return;
    }

    [self pp_setSendInFlight:YES];
    NSString *messageID = [[NSUUID UUID] UUIDString];
    NSString *storagePath = [NSString stringWithFormat:@"Chats/%@/media/images/%@.jpg", self.chatThread.ID, messageID];
    FIRStorageReference *ref = [[storage reference] child:storagePath];
    FIRStorageMetadata *metadata = [FIRStorageMetadata new];
    metadata.contentType = @"image/jpeg";
    metadata.customMetadata = @{
        @"uploaded_by": senderID,
        @"thread_id": self.chatThread.ID ?: @"",
        @"message_id": messageID,
        @"media_type": @"image"
    };

    __weak typeof(self) weakSelf = self;
    self.supportImageTask = [ref putData:jpegData metadata:metadata completion:^(__unused FIRStorageMetadata *meta, NSError *uploadError) {
        if (uploadError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![weakSelf pp_supportSessionActive]) return;
                weakSelf.supportImageTask = nil;
                [weakSelf pp_setSendInFlight:NO];
                [PPToast toast:kLang(@"ch_support_upload_error")];
            });
            return;
        }
        [ref downloadURLWithCompletion:^(NSURL *downloadURL, NSError *urlError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (![strongSelf pp_supportSessionActive] || ![PPProSessionCoordinator.shared.activeUID isEqualToString:senderID]) return;
                strongSelf.supportImageTask = nil;
                if (!downloadURL || urlError) {
                    [strongSelf pp_setSendInFlight:NO];
                    [PPToast toast:kLang(@"ch_support_upload_error")];
                    return;
                }
                NSMutableDictionary *msgPayload = [@{
                    @"text": @"",
                    @"type": @1,
                    @"fileURL": downloadURL.absoluteString,
                    @"mimeType": @"image/jpeg",
                    @"fileSize": @(jpegData.length),
                    @"mediaWidth": @((NSInteger)(image.size.width * image.scale)),
                    @"mediaHeight": @((NSInteger)(image.size.height * image.scale)),
                    @"sourceApp": @"pro_ios",
                    @"sourcePlatform": @"ios"
                } mutableCopy];
                msgPayload[@"mediaThreadId"] = strongSelf.chatThread.ID;
                NSString *callableName = isPartnerSupport ? @"supportChatCommand" : @"chatMessageCommand";
                NSDictionary *payload = isPartnerSupport
                    ? @{
                        @"action": @"send_customer_message",
                        @"threadId": strongSelf.chatThread.ID,
                        @"messageId": messageID,
                        @"sourceApp": @"pro_ios",
                        @"sourcePlatform": @"ios",
                        @"message": msgPayload
                    }
                    : @{
                        @"action": @"send",
                        @"threadId": strongSelf.chatThread.ID,
                        @"messageId": messageID,
                        @"receiverID": receiverID,
                        @"text": @"",
                        @"message": msgPayload
                    };
                FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:callableName];
                callable.timeoutInterval = 30.0;
                [callable callWithObject:payload completion:^(FIRHTTPSCallableResult *res, NSError *sendError) {
                    NSDictionary *response = [res.data isKindOfClass:NSDictionary.class] ? res.data : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (![weakSelf pp_supportSessionActive]) return;
                        [weakSelf pp_setSendInFlight:NO];
                        if (sendError || ![response[@"ok"] isEqual:@YES]) {
                            [PPToast toast:kLang(@"ch_support_photo_send_error")];
                        }
                    });
                }];
            });
        }];
    }];
}

- (void)pp_presentMediaPreviewForURLString:(NSString *)urlString
{
    if (![self pp_supportSessionActive] || self.presentedViewController) return;
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    UIViewController *viewer = [[UIViewController alloc] init];
    viewer.view.backgroundColor = UIColor.blackColor;
    UIImageView *iv = [[UIImageView alloc] initWithFrame:viewer.view.bounds];
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.isAccessibilityElement = YES;
    iv.accessibilityLabel = kLang(@"ch_support_image");
    [iv sd_setImageWithURL:url];
    [viewer.view addSubview:iv];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    viewer.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(pp_dismissMediaPreview)];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)pp_dismissMediaPreview
{
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    PPUserMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:[self pp_messageCellIdentifier] forIndexPath:indexPath];
    if (indexPath.row >= (NSInteger)self.messages.count) return cell;
    NSDictionary *message = self.messages[indexPath.row];
    if (cell.dayLabel) {
        NSDate *date = PPMessageDateFromValue(message[@"timestamp"]);
        NSDate *previous = indexPath.row > 0 ? PPMessageDateFromValue(self.messages[indexPath.row - 1][@"timestamp"]) : nil;
        BOOL startsDay = date && (!previous || ![NSCalendar.currentCalendar isDate:date inSameDayAsDate:previous]);
        cell.dayLabel.text = startsDay ? [self.supportDayFormatter stringFromDate:date] : nil;
        cell.spokenDate = date ? [self.spokenDayFormatter stringFromDate:date] : nil;
        cell.inboxSender = self.conversationTitleLabel.text;
    }
    [cell configureWithMessage:message
                 currentUserID:[PPProSessionCoordinator.shared activeUID] ?: @""
         senderParticipantType:[self pp_identityTypeForMessage:message]
                     formatter:self.dateFormatter
          playingAudioMessageID:self.playingAudioMessageID ?: @""
           loadingAudioMessageID:self.loadingAudioMessageID ?: @""];
    __weak typeof(self) weakSelf = self;
    cell.audioTapHandler = ^(NSString *messageID, NSString *fileURL) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_handleAudioTapForMessageID:messageID fileURL:fileURL];
    };
    cell.mediaTapHandler = ^(NSString *fileURL) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_presentMediaPreviewForURLString:fileURL];
    };
    return cell;
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
    [self pp_sendMessage];
    return NO;
}

#pragma mark - PPChatInputBarDelegate

- (void)chatInputBar:(UIView *)inputBar didTapSendWithText:(NSString *)text
{
    [self pp_sendMessage];
}

- (void)chatInputBarDidStartRecording:(UIView *)inputBar
{
    [self pp_scrollToBottomAnimated:YES];
}

- (void)chatInputBar:(UIView *)inputBar didFinishRecordingAtURL:(NSURL *)fileURL duration:(NSTimeInterval)duration waveformSamples:(NSArray<NSNumber *> *)waveformSamples
{
    [self pp_sendVoiceRecordingAtURL:fileURL duration:duration waveformSamples:waveformSamples];
}

- (void)chatInputBarDidCancelRecording:(UIView *)inputBar
{
    [PPToast toast:kLang(@"ch_provider_record_cancelled")];
}

- (void)chatInputBarRecordingPermissionDenied:(UIView *)inputBar
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"ch_provider_record_permission_title")
                                                                   message:kLang(@"ch_provider_record_permission_message")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"OK") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chatInputBar:(UIView *)inputBar didFailRecordingWithError:(NSError *)error
{
    [PPToast toast:kLang(@"ch_provider_record_failed")];
}

- (void)chatInputBarDidTapAttachment:(UIView *)inputBar
{
    // The leading input action is voice recording. Keep this fallback for older callers.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"ch_provider_attachment_title") 
                                                                   message:kLang(@"ch_provider_attachment_message") 
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"OK") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chatInputBar:(UIView *)inputBar textDidChange:(NSString *)text
{
    if (self.retryText && ![self.retryText isEqualToString:PPMessageTrimmedString(text)]) {
        self.retryText = nil;
        self.retryMessageID = nil;
    }
    BOOL isTyping = PPMessageTrimmedString(text).length > 0;
    [self.typingDebounceTimer invalidate];
    self.typingDebounceTimer = nil;
    [self pp_setTypingActive:isTyping];
    if (isTyping) {
        self.typingDebounceTimer = [NSTimer scheduledTimerWithTimeInterval:1.5
                                                                     target:self
                                                                   selector:@selector(pp_typingDebounceDidFire:)
                                                                   userInfo:nil
                                                                    repeats:NO];
    }
}

- (void)chatInputBar:(UIView *)inputBar heightDidChange:(CGFloat)height
{
    // The inset would duplicate the space reserved by the composer’s top anchor.
    if ([self pp_usesInboxLayout]) {
        [self.view setNeedsLayout];
        return;
    }
    // Height changed callback - adjust table view inset if needed
    UIEdgeInsets inset = self.tableView.contentInset;
    inset.bottom = height + 8.0; // input bar height + spacing
    self.tableView.contentInset = inset;
    self.tableView.scrollIndicatorInsets = inset;
    [self pp_scrollToBottomAnimated:YES];
}

@end
