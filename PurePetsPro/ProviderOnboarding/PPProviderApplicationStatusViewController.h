#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PPProviderApplicationStatusViewController : UIViewController

@property (nonatomic, assign) BOOL prefersAutoPresentBecomeProvider;
@property (nonatomic, assign) BOOL suppressAutoDashboardTransition;
@property (nonatomic, copy, nullable) NSString *focusedApplicationID;

@end

NS_ASSUME_NONNULL_END

