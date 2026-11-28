#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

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

static IMP gADPIDPIOrigDynamicFeatureKeys = NULL;
static IMP gADPIDPIOrigNumberOfRows      = NULL;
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

static NSInteger ADPIDPI_NumberOfRows(id self,
                                      SEL _cmd,
                                      UITableView *tableView,
                                      NSInteger section) {
    NSInteger original =
        ((NSInteger (*)(id, SEL, UITableView *, NSInteger))gADPIDPIOrigNumberOfRows)(
            self, _cmd, tableView, section);

    /* AppData's section 0 is the dynamic feature list. */
    if (section == 0) {
        return original + 1;
    }

    return original;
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
    Method mRows = class_getInstanceMethod(cls, @selector(tableView:numberOfRowsInSection:));
    Method mCell = class_getInstanceMethod(cls, @selector(tableView:cellForRowAtIndexPath:));
    Method mSelect = class_getInstanceMethod(cls, @selector(tableView:didSelectRowAtIndexPath:));

    if (!mKeys || !mRows || !mCell || !mSelect) return NO;

    gADPIDPIOrigDynamicFeatureKeys = method_getImplementation(mKeys);
    gADPIDPIOrigNumberOfRows = method_getImplementation(mRows);
    gADPIDPIOrigCellForRow = method_getImplementation(mCell);
    gADPIDPIOrigDidSelect = method_getImplementation(mSelect);

    class_addMethod(cls,
                    @selector(ad_dpi_dynamicFeatureKeys),
                    (IMP)ADPIDPI_DynamicFeatureKeys,
                    method_getTypeEncoding(mKeys));

    class_addMethod(cls,
                    @selector(ad_dpi_numberOfRowsInSection:),
                    (IMP)ADPIDPI_NumberOfRows,
                    method_getTypeEncoding(mRows));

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

    a = class_getInstanceMethod(cls, @selector(ad_dpi_numberOfRowsInSection:));
    b = class_getInstanceMethod(cls, @selector(tableView:numberOfRowsInSection:));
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

#pragma mark - AppTools-style per-app visual scale

/*
 * This part follows the mechanism visible in AppTools 2.9.0:
 *
 *   - do NOT modify UIScreen.scale/nativeScale globally;
 *   - do NOT change the physical device scale;
 *   - use UIKit/CoreAnimation transform scaling;
 *   - keep the setting scoped to the current application's Bundle ID.
 *
 * The exact private AppTools implementation is not public in its binary
 * interface, so this is a compatible implementation of the same mechanism,
 * not a byte-for-byte copy of AppTools.
 */

static BOOL ADPIDPIExcludedProcess(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;

    if (bundleID.length == 0) return YES;

    if ([bundleID isEqualToString:@"com.apple.springboard"] ||
        [bundleID isEqualToString:@"com.apple.Preferences"] ||
        [bundleID isEqualToString:@"com.apple.Spotlight"] ||
        [bundleID isEqualToString:@"com.fouadraheb.appdata"]) {
        return YES;
    }

    return NO;
}

static CGFloat ADPIDPIProcessFactor(void) {
    if (ADPIDPIExcludedProcess()) return 1.0;

    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSInteger value = ADPIDPIValueForBundle(bundleID);

    if (value < 50 || value > 200 || value == 100) {
        return 1.0;
    }

    return (CGFloat)value / 100.0;
}

static char kADPIDPIOriginalRootTransformKey;
static char kADPIDPIOriginalWindowTransformKey;
static char kADPIDPIApplyingKey;

static CGAffineTransform ADPIDPIOriginalRootTransform(UIView *root) {
    NSValue *saved = objc_getAssociatedObject(root,
                                              &kADPIDPIOriginalRootTransformKey);

    if (saved) return saved.CGAffineTransformValue;

    CGAffineTransform original = root.transform;

    objc_setAssociatedObject(root,
                             &kADPIDPIOriginalRootTransformKey,
                             [NSValue valueWithCGAffineTransform:original],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    return original;
}

static void ADPIDPIApplyRootTransform(UIWindow *window) {
    if (!window || ADPIDPIExcludedProcess()) return;

    UIView *root = window.rootViewController.view;
    if (!root) return;

    if (objc_getAssociatedObject(root, &kADPIDPIApplyingKey)) return;

    objc_setAssociatedObject(root,
                             &kADPIDPIApplyingKey,
                             @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    CGFloat factor = ADPIDPIProcessFactor();
    CGAffineTransform original = ADPIDPIOriginalRootTransform(root);

    if (factor == 1.0) {
        if (!CGAffineTransformEqualToTransform(root.transform, original)) {
            root.transform = original;
        }

        objc_setAssociatedObject(root,
                                 &kADPIDPIApplyingKey,
                                 nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    /*
     * AppTools-style transform scaling: scale the application's visual
     * content around the center instead of changing UIScreen's scale.
     * The original transform is always used as the base, preventing
     * 80% -> 80% -> 80% compounding on repeated layout passes.
     */
    CGRect bounds = root.bounds;
    CGPoint center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));

    CGAffineTransform transform = original;
    transform = CGAffineTransformTranslate(transform, center.x, center.y);
    transform = CGAffineTransformScale(transform, factor, factor);
    transform = CGAffineTransformTranslate(transform, -center.x, -center.y);

    if (!CGAffineTransformEqualToTransform(root.transform, transform)) {
        root.transform = transform;
    }

    objc_setAssociatedObject(root,
                             &kADPIDPIApplyingKey,
                             nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void ADPIDPIApplyWindowSublayerScale(UIWindow *window) {
    if (!window || ADPIDPIExcludedProcess()) return;

    CALayer *layer = window.layer;
    if (!layer) return;

    CGFloat factor = ADPIDPIProcessFactor();

    NSValue *saved = objc_getAssociatedObject(layer,
                                              &kADPIDPIOriginalWindowTransformKey);

    CATransform3D original;

    if (saved) {
        [saved getValue:&original];
    } else {
        original = layer.sublayerTransform;
        objc_setAssociatedObject(layer,
                                 &kADPIDPIOriginalWindowTransformKey,
                                 [NSValue valueWithBytes:&original
                                                objCType:@encode(CATransform3D)],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (factor == 1.0) {
        layer.sublayerTransform = original;
        return;
    }

    /*
     * CATransform3DMakeScale/CATransform3DConcat are the CoreAnimation side
     * of the same transform/scale family used by AppTools.
     */
    CATransform3D scale = CATransform3DMakeScale(factor, factor, 1.0);
    CATransform3D result = CATransform3DConcat(original, scale);

    layer.sublayerTransform = result;
}

static void ADPIDPIApplyToWindow(UIWindow *window) {
    if (!window || ADPIDPIExcludedProcess()) return;

    /*
     * Root-view transform is the actual hit-test/layout transform. The
     * window-layer scale is kept as a secondary CoreAnimation scale so the
     * rendering path follows the same transform family as AppTools.
     * Do not touch UIScreen.scale/nativeScale.
     */
    ADPIDPIApplyRootTransform(window);

    /* Avoid applying both transforms to the same visual tree. The root-view
     * transform is sufficient for UIKit content and is safer for touch input.
     * The CoreAnimation helper remains available for windows created by apps
     * that do not expose a normal root view yet. */
    if (!window.rootViewController.view) {
        ADPIDPIApplyWindowSublayerScale(window);
    }
}

static void ADPIDPIApplyAllWindows(void) {
    if (ADPIDPIExcludedProcess()) return;

    NSArray *windows = nil;

    if (@available(iOS 13.0, *)) {
        NSMutableArray *allWindows = [NSMutableArray array];

        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;

            UIWindowScene *windowScene = (UIWindowScene *)scene;
            [allWindows addObjectsFromArray:windowScene.windows ?: @[]];
        }

        windows = allWindows;
    } else {
        windows = UIApplication.sharedApplication.windows;
    }

    for (UIWindow *window in windows) {
        ADPIDPIApplyToWindow(window);
    }
}

#pragma mark - UIKit hooks

%hook UIApplication

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)options {

    BOOL result = %orig;

    if (ADPIDPIProcessFactor() != 1.0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ADPIDPIApplyAllWindows();
        });
    }

    return result;
}

%end

%hook UIWindow

- (void)setRootViewController:(UIViewController *)viewController {
    %orig(viewController);

    if (!ADPIDPIExcludedProcess() && ADPIDPIProcessFactor() != 1.0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ADPIDPIApplyToWindow(self);
        });
    }
}

- (void)layoutSubviews {
    %orig;

    if (!ADPIDPIExcludedProcess() && ADPIDPIProcessFactor() != 1.0) {
        ADPIDPIApplyToWindow(self);
    }
}

%end

#pragma mark - Constructor

%ctor {
    /* AppData's feature class is loaded lazily, so install by polling. */
    ADPIDPIPollInstall(0);
}
