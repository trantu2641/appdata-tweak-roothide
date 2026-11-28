#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

static NSString * const kADPIDPIPlistPath = @"/var/mobile/Library/Preferences/com.trantu2641.appdata-dpi.plist";
static NSString * const kADPIDPIKey = @"dpi";

#pragma mark - Persistent per-app setting

static NSDictionary *ADPIDPILoad(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kADPIDPIPlistPath];
    return [d isKindOfClass:[NSDictionary class]] ? d : @{};
}

static NSInteger ADPIDPIValueForBundle(NSString *bundleID) {
    if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) return 100;

    NSDictionary *apps = ADPIDPILoad()[@"apps"];
    NSNumber *n = [apps isKindOfClass:[NSDictionary class]] ? apps[bundleID] : nil;
    NSInteger value = [n respondsToSelector:@selector(integerValue)] ? n.integerValue : 100;

    return (value >= 50 && value <= 200) ? value : 100;
}

static void ADPIDPISetValueForBundle(NSString *bundleID, NSInteger value) {
    if (![bundleID isKindOfClass:[NSString class]] || bundleID.length == 0) return;

    NSDictionary *root = ADPIDPILoad();
    NSDictionary *oldApps = root[@"apps"];
    NSMutableDictionary *apps = [oldApps isKindOfClass:[NSDictionary class]]
        ? [oldApps mutableCopy]
        : [NSMutableDictionary dictionary];

    value = MAX(50, MIN(200, value));

    /* 100% is the native setting, so do not leave an override behind. */
    if (value == 100) {
        [apps removeObjectForKey:bundleID];
    } else {
        apps[bundleID] = @(value);
    }

    [@{ @"apps": apps } writeToFile:kADPIDPIPlistPath atomically:YES];
}

#pragma mark - AppData: obtain the selected application's Bundle ID

static NSString *ADPIDPIBundleIDFromDataSource(id dataSource) {
    @try {
        id controller = [dataSource performSelector:@selector(dataViewController)];
        id appData = [controller performSelector:@selector(appData)];
        id bundleID = [appData performSelector:@selector(bundleIdentifier)];

        if ([bundleID isKindOfClass:[NSString class]] && [bundleID length]) {
            return bundleID;
        }
    } @catch (__unused NSException *e) {
    }

    return nil;
}

static NSString *ADPIDPIDetailForDataSource(id dataSource) {
    NSString *bundleID = ADPIDPIBundleIDFromDataSource(dataSource);
    NSInteger value = ADPIDPIValueForBundle(bundleID);

    return value == 100
        ? @"Mặc định"
        : [NSString stringWithFormat:@"%ld%%", (long)value];
}

#pragma mark - AppData: DPI chooser

static void ADPIDPIPresentChooser(id dataSource,
                                  UITableView *tableView,
                                  NSIndexPath *indexPath) {
    id controller = nil;
    NSString *bundleID = ADPIDPIBundleIDFromDataSource(dataSource);

    @try {
        controller = [dataSource performSelector:@selector(dataViewController)];
    } @catch (__unused NSException *e) {
    }

    if (!controller || bundleID.length == 0) return;

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"DPI"
                                             message:@"Chọn DPI cho ứng dụng này"
                                      preferredStyle:UIAlertControllerStyleActionSheet];

    NSArray *values = @[@100, @80, @90, @110, @120, @130, @150];
    NSArray *titles = @[@"Mặc định", @"80%", @"90%", @"110%", @"120%", @"130%", @"150%"]; 

    for (NSUInteger i = 0; i < values.count; i++) {
        NSInteger value = [values[i] integerValue];
        NSString *title = titles[i];

        [alert addAction:[UIAlertAction actionWithTitle:title
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *action) {
            ADPIDPISetValueForBundle(bundleID, value);

            [tableView reloadRowsAtIndexPaths:@[indexPath]
                             withRowAnimation:UITableViewRowAnimationNone];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:@"Tùy chỉnh"
                                               style:UIAlertActionStyleDefault
                                             handler:^(__unused UIAlertAction *action) {
        UIAlertController *custom =
            [UIAlertController alertControllerWithTitle:@"Tùy chỉnh DPI"
                                                 message:@"Nhập giá trị từ 50 đến 200"
                                          preferredStyle:UIAlertControllerStyleAlert];

        [custom addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.keyboardType = UIKeyboardTypeNumberPad;
            field.placeholder = @"50–200";

            NSInteger current = ADPIDPIValueForBundle(bundleID);
            field.text = [NSString stringWithFormat:@"%ld", (long)current];
        }];

        [custom addAction:[UIAlertAction actionWithTitle:@"Hủy"
                                                    style:UIAlertActionStyleCancel
                                                  handler:nil]];

        [custom addAction:[UIAlertAction actionWithTitle:@"Lưu"
                                                    style:UIAlertActionStyleDefault
                                                  handler:^(__unused UIAlertAction *action) {
            NSInteger value = custom.textFields.firstObject.text.integerValue;

            if (value < 50 || value > 200) {
                UIAlertController *error =
                    [UIAlertController alertControllerWithTitle:@"DPI không hợp lệ"
                                                         message:@"Giá trị phải từ 50 đến 200."
                                                  preferredStyle:UIAlertControllerStyleAlert];

                [error addAction:[UIAlertAction actionWithTitle:@"OK"
                                                           style:UIAlertActionStyleDefault
                                                         handler:nil]];

                [controller presentViewController:error animated:YES completion:nil];
                return;
            }

            ADPIDPISetValueForBundle(bundleID, value);

            [tableView reloadRowsAtIndexPaths:@[indexPath]
                             withRowAnimation:UITableViewRowAnimationNone];
        }]];

        [controller presentViewController:custom animated:YES completion:nil];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy"
                                               style:UIAlertActionStyleCancel
                                             handler:nil]];

    [controller presentViewController:alert animated:YES completion:nil];
}

#pragma mark - AppData feature row injection

/*
 * IMPORTANT:
 * AppData's original tableView:numberOfRowsInSection: already derives the
 * dynamic-feature row count from dynamicFeatureKeys. Therefore we ONLY append
 * the "dpi" key and do NOT hook numberOfRowsInSection:. Hooking both caused
 * the table to report one row too many; when the extra row was rendered,
 * AppData could call its original cellForRowAtIndexPath: with an invalid row
 * and enter Safe Mode while scrolling.
 */

static IMP gADPIDPIOrigDynamicFeatureKeys = NULL;
static IMP gADPIDPIOrigCellForRow        = NULL;
static IMP gADPIDPIOrigDidSelect         = NULL;
static BOOL gADPIDPIFeatureHooksInstalled = NO;

static NSArray *ADPIDPI_DynamicFeatureKeys(id self, SEL _cmd) {
    NSArray *original =
        ((NSArray *(*)(id, SEL))gADPIDPIOrigDynamicFeatureKeys)(self, _cmd);

    if (![original isKindOfClass:[NSArray class]]) {
        return @[kADPIDPIKey];
    }

    if ([original containsObject:kADPIDPIKey]) {
        return original;
    }

    NSMutableArray *keys = [original mutableCopy];
    [keys addObject:kADPIDPIKey];
    return keys;
}

static UITableViewCell *ADPIDPI_CellForRow(id self,
                                           SEL _cmd,
                                           UITableView *tableView,
                                           NSIndexPath *indexPath) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self,
                                                @selector(dynamicFeatureKeys));

    if (indexPath.section == 0 &&
        indexPath.row >= 0 &&
        indexPath.row < (NSInteger)keys.count &&
        [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {

        static NSString *identifier = @"AppDataDPICell";

        UITableViewCell *cell =
            [tableView dequeueReusableCellWithIdentifier:identifier];

        if (!cell) {
            cell = [[UITableViewCell alloc]
                    initWithStyle:UITableViewCellStyleValue1
                    reuseIdentifier:identifier];

            cell.backgroundColor = UIColor.clearColor;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }

        cell.textLabel.text = @"DPI";
        cell.detailTextLabel.text = ADPIDPIDetailForDataSource(self);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

        return cell;
    }

    return ((UITableViewCell *(*)(id, SEL, UITableView *, NSIndexPath *))
            gADPIDPIOrigCellForRow)(self, _cmd, tableView, indexPath);
}

static void ADPIDPI_DidSelectRow(id self,
                                 SEL _cmd,
                                 UITableView *tableView,
                                 NSIndexPath *indexPath) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self,
                                                @selector(dynamicFeatureKeys));

    if (indexPath.section == 0 &&
        indexPath.row >= 0 &&
        indexPath.row < (NSInteger)keys.count &&
        [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {

        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        ADPIDPIPresentChooser(self, tableView, indexPath);
        return;
    }

    ((void (*)(id, SEL, UITableView *, NSIndexPath *))gADPIDPIOrigDidSelect)(
        self, _cmd, tableView, indexPath);
}

static BOOL ADPIDPIInstallFeatureHooks(void) {
    if (gADPIDPIFeatureHooksInstalled) return YES;

    Class cls = objc_getClass("ADFeaturesDataSource");
    if (!cls) return NO;

    Method mKeys = class_getInstanceMethod(cls, @selector(dynamicFeatureKeys));
    Method mCell = class_getInstanceMethod(cls, @selector(tableView:cellForRowAtIndexPath:));
    Method mSelect = class_getInstanceMethod(cls, @selector(tableView:didSelectRowAtIndexPath:));

    if (!mKeys || !mCell || !mSelect) return NO;

    gADPIDPIOrigDynamicFeatureKeys = method_getImplementation(mKeys);
    gADPIDPIOrigCellForRow = method_getImplementation(mCell);
    gADPIDPIOrigDidSelect = method_getImplementation(mSelect);

    class_addMethod(cls,
                    @selector(ad_dpi_dynamicFeatureKeys),
                    (IMP)ADPIDPI_DynamicFeatureKeys,
                    method_getTypeEncoding(mKeys));


    class_addMethod(cls,
                    @selector(ad_dpi_cellForRowAtIndexPath:),
                    (IMP)ADPIDPI_CellForRow,
                    method_getTypeEncoding(mCell));

    class_addMethod(cls,
                    @selector(ad_dpi_didSelectRowAtIndexPath:),
                    (IMP)ADPIDPI_DidSelectRow,
                    method_getTypeEncoding(mSelect));

    Method a = class_getInstanceMethod(cls, @selector(ad_dpi_dynamicFeatureKeys));
    Method b = class_getInstanceMethod(cls, @selector(dynamicFeatureKeys));
    method_exchangeImplementations(a, b);


    a = class_getInstanceMethod(cls, @selector(ad_dpi_cellForRowAtIndexPath:));
    b = class_getInstanceMethod(cls, @selector(tableView:cellForRowAtIndexPath:));
    method_exchangeImplementations(a, b);

    a = class_getInstanceMethod(cls, @selector(ad_dpi_didSelectRowAtIndexPath:));
    b = class_getInstanceMethod(cls, @selector(tableView:didSelectRowAtIndexPath:));
    method_exchangeImplementations(a, b);

    gADPIDPIFeatureHooksInstalled = YES;
    return YES;
}

static void ADPIDPIPollInstall(int attempt) {
    if (ADPIDPIInstallFeatureHooks() || attempt >= 120) return;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                  (int64_t)(NSEC_PER_SEC / 2)),
                   dispatch_get_main_queue(), ^{
        ADPIDPIPollInstall(attempt + 1);
    });
}

#pragma mark - Per-app real layout density

/*
 * IMPORTANT:
 *
 * This is deliberately NOT the old root-view transform and it does not rely
 * on UIScreen -setScale:.  The app must see a coherent point-space:
 *
 *     effectiveScale = realScale * factor
 *     effectiveBounds = realBounds / factor
 *
 * UIKit's UIScreen documentation defines bounds in points and scale as the
 * point-to-pixel conversion.  Keeping those two values coherent is what makes
 * Auto Layout/layout code calculate a larger point canvas at lower density.
 *
 * AppTools contains scale-related symbols, but those strings alone are not
 * proof of its exact implementation.  Therefore this implementation uses
 * the documented UIScreen geometry relationship and additionally applies the
 * same virtual point-space to UIWindow, which is the object that actually
 * owns the app's root view hierarchy.
 */

static BOOL ADPIDPIExcludedProcess(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    if (bundleID.length == 0) return YES;

    if ([bundleID isEqualToString:@"com.apple.springboard"] ||
        [bundleID isEqualToString:@"com.apple.Preferences"] ||
        [bundleID isEqualToString:@"com.apple.Spotlight"] ||
        [bundleID isEqualToString:@"com.fouadraheb.appdata"] ||
        [bundleID isEqualToString:@"com.trantu2641.appdata-dpi"]) {
        return YES;
    }
    return NO;
}

static CGFloat ADPIDPIDensityFactor(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;

    if (bundleID.length == 0 || ADPIDPIExcludedProcess()) {
        return 1.0;
    }

    NSInteger value = ADPIDPIValueForBundle(bundleID);
    if (value < 50 || value > 200) value = 100;

    return ((CGFloat)value / 100.0);
}

static CGRect ADPIDPIScaleRect(CGRect rect, CGFloat factor) {
    if (factor <= 0.0 || fabs(factor - 1.0) < 0.0001) return rect;

    return CGRectMake(rect.origin.x,
                      rect.origin.y,
                      rect.size.width / factor,
                      rect.size.height / factor);
}

static UIEdgeInsets ADPIDPIScaleInsets(UIEdgeInsets insets, CGFloat factor) {
    if (factor <= 0.0 || fabs(factor - 1.0) < 0.0001) return insets;

    return UIEdgeInsetsMake(insets.top / factor,
                            insets.left / factor,
                            insets.bottom / factor,
                            insets.right / factor);
}

#pragma mark UIScreen

%hook UIScreen

- (CGFloat)scale {
    CGFloat real = %orig;
    return real * ADPIDPIDensityFactor();
}

- (CGFloat)nativeScale {
    CGFloat real = %orig;
    return real * ADPIDPIDensityFactor();
}

- (CGRect)bounds {
    CGRect real = %orig;
    return ADPIDPIScaleRect(real, ADPIDPIDensityFactor());
}

- (CGRect)applicationFrame {
    CGRect real = %orig;
    return ADPIDPIScaleRect(real, ADPIDPIDensityFactor());
}

- (CGRect)applicationAvailableBounds {
    CGRect real = %orig;
    return ADPIDPIScaleRect(real, ADPIDPIDensityFactor());
}

%end

#pragma mark UIWindow

/*
 * UIScreen is only one side of the geometry contract.  A normal iOS app
 * creates a UIWindow whose root view ultimately lays out against the window's
 * bounds.  Expanding that bounds rectangle at 80/90% gives the app more
 * logical points while leaving the physical window frame untouched.
 */

%hook UIWindow

- (CGRect)bounds {
    CGRect real = %orig;
    return ADPIDPIScaleRect(real, ADPIDPIDensityFactor());
}

- (UIEdgeInsets)safeAreaInsets {
    UIEdgeInsets real = %orig;
    return ADPIDPIScaleInsets(real, ADPIDPIDensityFactor());
}

%end

#pragma mark - Live re-layout

static void ADPIDPIForceRelayout(void) {
    if (ADPIDPIExcludedProcess()) return;

    UIApplication *app = UIApplication.sharedApplication;
    if (!app) return;

    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;

        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            UIView *root = window.rootViewController.view;
            if (!root) continue;

            [root setNeedsLayout];
            [root layoutIfNeeded];
        }
    }
}

%hook UIApplication

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)options {
    BOOL result = %orig(application, options);

    if (!ADPIDPIExcludedProcess()) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ADPIDPIForceRelayout();
        });
    }

    return result;
}

%end

#pragma mark - Constructor

%ctor {
    /* AppData's feature class is loaded lazily, so install by polling. */
    ADPIDPIPollInstall(0);
}
