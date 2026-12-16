#import <Foundation/Foundation.h>
typedef NS_ENUM(NSInteger, AccessConditions) {
    AccessConditionsNew = 1,
    AccessConditionsUsed = 2,
    AccessConditionsNone = -1
};
@interface AccessConditionsProbe : NSObject
@property(nonatomic, assign) AccessConditions condition;
@end
