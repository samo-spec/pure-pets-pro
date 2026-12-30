//
//  PPVetDetailViewController.m
//  PurePetsPro
//
//  RUNA OMEGA Reinvention — Hosts the unified SwiftUI Clinical Dossier
//  while preserving 100% of initWithVet: and navigation contracts.
//

#import "PPVetDetailViewController.h"
#import "PPVetModel.h"
#import "PPAddEditVetViewController.h"
#import "PPProviderSubscriptionManagmetVC.h"
#import "PPProSessionCoordinator.h"
#import "PPDesignTokens.h"
#import "PurePetsPro-Swift.h"

@interface PPVetDetailViewController ()
@property (nonatomic, strong) PPVetModel *vet;
@property (nonatomic, strong) PPVetDetailHostingController *hostingController;
@end

@implementation PPVetDetailViewController

- (instancetype)initWithVet:(PPVetModel *)vet {
    self = [super init];
    if (self) {
        _vet = vet;
    }
    return self;
}

- (BOOL)pp_ownsDisplayedVet:(PPVetModel *)vet {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    return activeUID.length > 0 && [vet.userID isEqualToString:activeUID];
}

- (BOOL)pp_canEditProfile:(PPVetModel *)vet {
    UserModel *user = UsrMgr.currentUser;
    return [self pp_ownsDisplayedVet:vet] && user.canVetFeature && user.canEditVetInfoPermission;
}

- (BOOL)pp_canManageWorkspace:(PPVetModel *)vet {
    UserModel *user = UsrMgr.currentUser;
    return [self pp_ownsDisplayedVet:vet] && user.canVetFeature && user.canManageVetPermission;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    __weak typeof(self) weakSelf = self;
    self.hostingController = [[PPVetDetailHostingController alloc]
        initWithVet:self.vet
        onBack:^{
            if (weakSelf.navigationController) {
                [weakSelf.navigationController popViewControllerAnimated:YES];
            } else {
                [weakSelf dismissViewControllerAnimated:YES completion:nil];
            }
        }
        onEdit:^(PPVetModel *latestVet) {
            if (![weakSelf pp_canEditProfile:latestVet]) {
                [PPHUD showError:kLang(@"Error") subtitle:kLang(@"StatusNoAccess")];
                return;
            }
            PPAddEditVetViewController *vc = [[PPAddEditVetViewController alloc] initWithVet:latestVet];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }
        onSubscription:^(PPVetModel *latestVet) {
            if (![weakSelf pp_canManageWorkspace:latestVet]) {
                [PPHUD showError:kLang(@"Error") subtitle:kLang(@"StatusNoAccess")];
                return;
            }
            NSString *uid = PPProSessionCoordinator.shared.activeUID;
            if (!uid.length || ![uid isEqualToString:latestVet.userID] ||
                PPProSessionCoordinator.shared.isSuspendedOrLocked ||
                PPProSessionCoordinator.shared.isTransitionInProgress) return;
            PPProviderSubscriptionManagmetVC *vc = [[PPProviderSubscriptionManagmetVC alloc] init];
            vc.selectedSubscriptionProfileID = [uid stringByAppendingString:@"_vet"];
            vc.suppressAutoDashboardTransition = YES;
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }
        onDeleted:^{
            if (weakSelf.navigationController) {
                [weakSelf.navigationController popViewControllerAnimated:YES];
            } else {
                [weakSelf dismissViewControllerAnimated:YES completion:nil];
            }
        }];
    self.hostingController.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    [self addChildViewController:self.hostingController];
    self.hostingController.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.hostingController.view];

    [NSLayoutConstraint activateConstraints:@[
        [self.hostingController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.hostingController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.hostingController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.hostingController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self.hostingController didMoveToParentViewController:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

@end
