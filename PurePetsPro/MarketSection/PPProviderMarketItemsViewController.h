#import <UIKit/UIKit.h>

@interface PPProviderMarketItemsViewController : UIViewController
/// Recheck the active partner before including medicines in combined inventory.
@property (nonatomic, copy, nullable) BOOL (^allowsPharmacyInventory)(void);
@end

