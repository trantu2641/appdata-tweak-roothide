#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString * const kADPIDPIPlistPath = @"/var/mobile/Library/Preferences/com.trantu2641.appdata-dpi.plist";
static NSString * const kADPIDPIKey = @"dpi";

#pragma mark - Storage

static NSDictionary *ADPIDPILoad(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kADPIDPIPlistPath];
    return [d isKindOfClass:[NSDictionary class]] ? d : @{};
}

static NSInteger ADPIDPIValueForBundle(NSString *bundleID) {
    if (![bundleID isKindOfClass:[NSString class]] || !bundleID.length) return 100;
    NSDictionary *apps = ADPIDPILoad()[@"apps"];
    NSNumber *n = [apps isKindOfClass:[NSDictionary class]] ? apps[bundleID] : nil;
    NSInteger v = [n respondsToSelector:@selector(integerValue)] ? n.integerValue : 100;
    return (v >= 50 && v <= 200) ? v : 100;
}

static void ADPIDPISetValueForBundle(NSString *bundleID, NSInteger value) {
    if (![bundleID isKindOfClass:[NSString class]] || !bundleID.length) return;
    NSDictionary *root = ADPIDPILoad();
    NSDictionary *oldApps = root[@"apps"];
    NSMutableDictionary *apps = [oldApps isKindOfClass:[NSDictionary class]] ? [oldApps mutableCopy] : [NSMutableDictionary dictionary];

    if (value == 100) [apps removeObjectForKey:bundleID];
    else {
        value = MAX(50, MIN(200, value));
        apps[bundleID] = @(value);
    }
    [@{ @"apps": apps } writeToFile:kADPIDPIPlistPath atomically:YES];
}

#pragma mark - AppData UI

static NSString *ADPIDPIBundleIDFromDataSource(id ds) {
    @try {
        id controller = [ds performSelector:@selector(dataViewController)];
        id appData = [controller performSelector:@selector(appData)];
        id bundleID = [appData performSelector:@selector(bundleIdentifier)];
        if ([bundleID isKindOfClass:[NSString class]]) return bundleID;
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *ADPIDPIDetailForDataSource(id ds) {
    NSInteger v = ADPIDPIValueForBundle(ADPIDPIBundleIDFromDataSource(ds));
    return v == 100 ? @"Mặc định" : [NSString stringWithFormat:@"%ld%%", (long)v];
}

static void ADPIDPIPresentChooser(id ds, UITableView *tableView, NSIndexPath *indexPath) {
    id controller = nil;
    NSString *bundleID = ADPIDPIBundleIDFromDataSource(ds);
    @try { controller = [ds performSelector:@selector(dataViewController)]; } @catch (__unused NSException *e) {}
    if (!controller || !bundleID.length) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"DPI"
                                                                     message:@"Chọn DPI cho ứng dụng này"
                                                              preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *values = @[@100,@80,@90,@110,@120,@130,@150];
    NSArray *titles = @[@"Mặc định",@"80%",@"90%",@"110%",@"120%",@"130%",@"150%"]; 

    for (NSUInteger i = 0; i < values.count; i++) {
        NSInteger v = values[i].integerValue;
        [alert addAction:[UIAlertAction actionWithTitle:titles[i] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            ADPIDPISetValueForBundle(bundleID, v);
            [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:@"Tùy chỉnh" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        UIAlertController *custom = [UIAlertController alertControllerWithTitle:@"Tùy chỉnh DPI"
                                                                          message:@"Nhập giá trị từ 50 đến 200"
                                                                   preferredStyle:UIAlertControllerStyleAlert];
        [custom addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.keyboardType = UIKeyboardTypeNumberPad;
            field.placeholder = @"50–200";
            field.text = [NSString stringWithFormat:@"%ld", (long)ADPIDPIValueForBundle(bundleID)];
        }];
        [custom addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
        [custom addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            NSInteger v = custom.textFields.firstObject.text.integerValue;
            if (v < 50 || v > 200) {
                UIAlertController *err = [UIAlertController alertControllerWithTitle:@"DPI không hợp lệ"
                                                                              message:@"Giá trị phải từ 50 đến 200."
                                                                       preferredStyle:UIAlertControllerStyleAlert];
                [err addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [controller presentViewController:err animated:YES completion:nil];
                return;
            }
            ADPIDPISetValueForBundle(bundleID, v);
            [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        }]];
        [controller presentViewController:custom animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [controller presentViewController:alert animated:YES completion:nil];
}

static IMP gKeys = NULL, gRows = NULL, gCell = NULL, gSelect = NULL;
static BOOL gFeatureHooksInstalled = NO;

static NSArray *ADPIDPI_DynamicFeatureKeys(id self, SEL _cmd) {
    NSArray *orig = ((NSArray *(*)(id,SEL))gKeys)(self,_cmd);
    if (![orig isKindOfClass:[NSArray class]]) return @[kADPIDPIKey];
    if ([orig containsObject:kADPIDPIKey]) return orig;
    NSMutableArray *a = [orig mutableCopy];
    [a addObject:kADPIDPIKey];
    return a;
}

static NSInteger ADPIDPI_NumberOfRows(id self, SEL _cmd, UITableView *tv, NSInteger section) {
    return ((NSInteger (*)(id,SEL,UITableView *,NSInteger))gRows)(self,_cmd,tv,section);
}

static UITableViewCell *ADPIDPI_CellForRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *ip) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self,@selector(dynamicFeatureKeys));
    if (ip.section == 0 && ip.row >= 0 && ip.row < (NSInteger)keys.count && [keys[ip.row] isEqualToString:kADPIDPIKey]) {
        static NSString *identifier = @"AppDataDPICell";
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:identifier];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:identifier];
            cell.backgroundColor = UIColor.clearColor;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
        cell.textLabel.text = @"DPI";
        cell.detailTextLabel.text = ADPIDPIDetailForDataSource(self);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    return ((UITableViewCell *(*)(id,SEL,UITableView *,NSIndexPath *))gCell)(self,_cmd,tv,ip);
}

static void ADPIDPI_DidSelectRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *ip) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self,@selector(dynamicFeatureKeys));
    if (ip.section == 0 && ip.row >= 0 && ip.row < (NSInteger)keys.count && [keys[ip.row] isEqualToString:kADPIDPIKey]) {
        [tv deselectRowAtIndexPath:ip animated:YES];
        ADPIDPIPresentChooser(self,tv,ip);
        return;
    }
    ((void (*)(id,SEL,UITableView *,NSIndexPath *))gSelect)(self,_cmd,tv,ip);
}

static BOOL ADPIDPIInstallFeatureHooks(void) {
    if (gFeatureHooksInstalled) return YES;
    Class cls = objc_getClass("ADFeaturesDataSource");
    if (!cls) return NO;

    Method m1 = class_getInstanceMethod(cls,@selector(dynamicFeatureKeys));
    Method m2 = class_getInstanceMethod(cls,@selector(tableView:numberOfRowsInSection:));
    Method m3 = class_getInstanceMethod(cls,@selector(tableView:cellForRowAtIndexPath:));
    Method m4 = class_getInstanceMethod(cls,@selector(tableView:didSelectRowAtIndexPath:));
    if (!m1 || !m2 || !m3 || !m4) return NO;

    gKeys = method_getImplementation(m1);
    gRows = method_getImplementation(m2);
    gCell = method_getImplementation(m3);
    gSelect = method_getImplementation(m4);

    class_addMethod(cls,@selector(ad_dpi_dynamicFeatureKeys),(IMP)ADPIDPI_DynamicFeatureKeys,method_getTypeEncoding(m1));
    class_addMethod(cls,@selector(ad_dpi_numberOfRowsInSection:),(IMP)ADPIDPI_NumberOfRows,method_getTypeEncoding(m2));
    class_addMethod(cls,@selector(ad_dpi_cellForRowAtIndexPath:),(IMP)ADPIDPI_CellForRow,method_getTypeEncoding(m3));
    class_addMethod(cls,@selector(ad_dpi_didSelectRowAtIndexPath:),(IMP)ADPIDPI_DidSelectRow,method_getTypeEncoding(m4));

    Method a = class_getInstanceMethod(cls,@selector(ad_dpi_dynamicFeatureKeys));
    Method b = class_getInstanceMethod(cls,@selector(dynamicFeatureKeys));
    method_exchangeImplementations(a,b);
    a = class_getInstanceMethod(cls,@selector(ad_dpi_numberOfRowsInSection:));
    b = class_getInstanceMethod(cls,@selector(tableView:numberOfRowsInSection:));
    method_exchangeImplementations(a,b);
    a = class_getInstanceMethod(cls,@selector(ad_dpi_cellForRowAtIndexPath:));
    b = class_getInstanceMethod(cls,@selector(tableView:cellForRowAtIndexPath:));
    method_exchangeImplementations(a,b);
    a = class_getInstanceMethod(cls,@selector(ad_dpi_didSelectRowAtIndexPath:));
    b = class_getInstanceMethod(cls,@selector(tableView:didSelectRowAtIndexPath:));
    method_exchangeImplementations(a,b);

    gFeatureHooksInstalled = YES;
    return YES;
}

static void ADPIDPIPollInstall(int attempt) {
    if (ADPIDPIInstallFeatureHooks() || attempt >= 120) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(NSEC_PER_SEC/2)),dispatch_get_main_queue(),^{
        ADPIDPIPollInstall(attempt+1);
    });
}

#pragma mark - Runtime DPI

/*
 * AppTools 2.9.0 is injected at the SpringBoard/UIKit side. Its scale path is
 * transform based (CGAffineTransform/CATransform3D) rather than changing the
 * physical UIScreen scale. For an application process, apply the same kind of
 * visual scale to the root content view.
 *
 * IMPORTANT: this code only has an effect in the target application process.
 * The tweak must therefore also be injected into UIKit applications; the
 * SpringBoard-only injection is sufficient for the AppData menu but cannot
 * change another process's views.
 */

static BOOL ADPIDPIExcludedProcess(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    if (!bid.length) return YES;
    return [bid isEqualToString:@"com.apple.springboard"] ||
           [bid isEqualToString:@"com.apple.Preferences"] ||
           [bid isEqualToString:@"com.apple.Spotlight"] ||
           [bid isEqualToString:@"com.fouadraheb.appdata"];
}

static CGFloat ADPIDPIProcessFactor(void) {
    if (ADPIDPIExcludedProcess()) return 1.0;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    NSInteger v = ADPIDPIValueForBundle(bid);
    return (v >= 50 && v <= 200) ? ((CGFloat)v / 100.0) : 1.0;
}

static char kADPIDPIOriginalTransformKey;
static char kADPIDPIApplyingKey;

static void ADPIDPIApplyToWindow(UIWindow *window) {
    if (!window || ADPIDPIExcludedProcess()) return;
    CGFloat factor = ADPIDPIProcessFactor();
    UIView *root = window.rootViewController.view;
    if (!root) return;

    if (factor == 1.0) {
        NSValue *original = objc_getAssociatedObject(root,&kADPIDPIOriginalTransformKey);
        if (original) root.transform = original.CGAffineTransformValue;
        return;
    }

    if (objc_getAssociatedObject(root,&kADPIDPIApplyingKey)) return;
    objc_setAssociatedObject(root,&kADPIDPIApplyingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    NSValue *original = objc_getAssociatedObject(root,&kADPIDPIOriginalTransformKey);
    if (!original) {
        original = [NSValue valueWithCGAffineTransform:root.transform];
        objc_setAssociatedObject(root,&kADPIDPIOriginalTransformKey,original,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGAffineTransform base = original.CGAffineTransformValue;
    CGPoint center = CGPointMake(CGRectGetMidX(window.bounds),CGRectGetMidY(window.bounds));
    CGAffineTransform t = CGAffineTransformTranslate(base,center.x,center.y);
    t = CGAffineTransformScale(t,factor,factor);
    t = CGAffineTransformTranslate(t,-center.x,-center.y);
    root.transform = t;

    objc_setAssociatedObject(root,&kADPIDPIApplyingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void ADPIDPIApplyAllWindows(void) {
    if (ADPIDPIExcludedProcess()) return;
    NSArray *windows = nil;
    if (@available(iOS 13.0,*)) {
        NSMutableArray *all = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            [all addObjectsFromArray:((UIWindowScene *)scene).windows ?: @[]];
        }
        windows = all;
    } else {
        windows = UIApplication.sharedApplication.windows;
    }
    for (UIWindow *w in windows) ADPIDPIApplyToWindow(w);
}

%hook UIApplication

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    BOOL r = %orig;
    dispatch_async(dispatch_get_main_queue(),^{ ADPIDPIApplyAllWindows(); });
    return r;
}

- (void)sendEvent:(UIEvent *)event {
    %orig(event);
    if (ADPIDPIProcessFactor() != 1.0 && event.type == UIEventTypeTouch) {
        /* Keep the runtime refresh lightweight; layout changes are handled by
         * the window hook below. */
    }
}

%end

%hook UIWindow

- (void)setRootViewController:(UIViewController *)vc {
    %orig(vc);
    if (!ADPIDPIExcludedProcess()) {
        dispatch_async(dispatch_get_main_queue(),^{ ADPIDPIApplyToWindow(self); });
    }
}

- (void)layoutSubviews {
    %orig;
    if (!ADPIDPIExcludedProcess()) ADPIDPIApplyToWindow(self);
}

%end

%hook CALayer

- (void)setContentsScale:(CGFloat)scale {
    if (!ADPIDPIExcludedProcess() && ADPIDPIProcessFactor() != 1.0) {
        scale *= ADPIDPIProcessFactor();
    }
    %orig(scale);
}

%end

%ctor {
    /* Feature menu exists in SpringBoard. Runtime hooks are harmless in other
     * processes and become active only when that process has a saved DPI. */
    ADPIDPIPollInstall(0);
}
