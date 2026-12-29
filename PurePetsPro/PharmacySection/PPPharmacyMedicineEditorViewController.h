#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class PPVetMedicineModel;

typedef void(^PPPharmacyMedicineEditorCompletion)(PPVetMedicineModel *medicine, UIImage * _Nullable image);

@interface PPPharmacyMedicineEditorViewController : UIViewController

/// Display only. The model's captured branch remains authoritative for saves.
@property (nonatomic, copy, nullable) NSString *branchDisplayName;
/// The inventory owner supplies an inline receipt only for confirmed editor saves.
@property (nonatomic, copy, nullable) void (^onConfirmedSave)(PPVetMedicineModel *saved);

/// Present the existing branch lot manager from the editor or its owner after save.
@property (nonatomic, copy, nullable) void (^onOpenLots)(UIViewController *presenter, PPVetMedicineModel *medicine);

- (instancetype)initWithMedicine:(nullable PPVetMedicineModel *)medicine
                      completion:(PPPharmacyMedicineEditorCompletion)completion;

@end

NS_ASSUME_NONNULL_END
