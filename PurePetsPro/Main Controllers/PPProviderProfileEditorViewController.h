#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PPProviderProfileEditorViewController : UIViewController

/// Pin the provider shown at the point of entry, even if eligibility changes in flight.
@property (nonatomic, copy, nullable) NSString *selectedProfileID;

@end

NS_ASSUME_NONNULL_END
