
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString * const kADPIDPIPlistPath =
    @"/var/mobile/Library/Preferences/com.trantu2641.appdata-dpi.plist";

static NSString * const kADPIDPIKey = @"dpi";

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
    NSMutableDictionary *apps = [oldApps isKindOfClass:[NSDictionary class]]
        ? [oldApps mutableCopy] : [NSMutableDictionary dictionary];

    if (value == 100) {
        [apps removeObjectForKey:bundleID];
    } else {
        value = MAX(50, MIN(200, value));
        apps[bundleID] = @(value);
    }

    NSDictionary *newRoot = @{@"apps": apps};
    [newRoot writeToFile:kADPIDPIPlistPath atomically:YES];
}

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
    NSString *bid = ADPIDPIBundleIDFromDataSource(ds);
    NSInteger v = ADPIDPIValueForBundle(bid);
    return v == 100 ? @"Mặc định" : [NSString stringWithFormat:@"%ld%%", (long)v];
}

static void ADPIDPIPresentChooser(id ds, UITableView *tableView, NSIndexPath *indexPath) {
    id controller = nil;
    NSString *bundleID = ADPIDPIBundleIDFromDataSource(ds);

    @try {
        controller = [ds performSelector:@selector(dataViewController)];
    } @catch (__unused NSException *e) {}

    if (!controller || !bundleID.length) return;

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"DPI"
                                             message:@"Chọn DPI cho ứng dụng này"
                                      preferredStyle:UIAlertControllerStyleActionSheet];

    NSArray *values = @[@100, @80, @90, @110, @120, @130, @150];
    NSArray *titles = @[@"Mặc định", @"80%", @"90%", @"110%", @"120%", @"130%", @"150%"];

    for (NSUInteger i = 0; i < values.count; i++) {
        NSInteger v = [values[i] integerValue];
        [alert addAction:[UIAlertAction actionWithTitle:titles[i]
                                                   style:UIAlertActionStyleDefault
                                                 handler:^(__unused UIAlertAction *a) {
            ADPIDPISetValueForBundle(bundleID, v);
            [tableView reloadRowsAtIndexPaths:@[indexPath]
                             withRowAnimation:UITableViewRowAnimationNone];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:@"Tùy chỉnh"
                                               style:UIAlertActionStyleDefault
                                             handler:^(__unused UIAlertAction *a) {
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
                                                  handler:^(__unused UIAlertAction *a) {
            NSInteger v = custom.textFields.firstObject.text.integerValue;
            if (v < 50 || v > 200) {
                UIAlertController *err =
                    [UIAlertController alertControllerWithTitle:@"DPI không hợp lệ"
                                                         message:@"Giá trị phải từ 50 đến 200."
                                                  preferredStyle:UIAlertControllerStyleAlert];
                [err addAction:[UIAlertAction actionWithTitle:@"OK"
                                                         style:UIAlertActionStyleDefault
                                                       handler:nil]];
                [controller presentViewController:err animated:YES completion:nil];
                return;
            }

            ADPIDPISetValueForBundle(bundleID, v);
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

/*
 * Runtime swizzle instead of %hook ADFeaturesDataSource.
 *
 * AppData loads ADFeaturesDataSource from its own private binary. On some
 * launches the class is not registered yet when a tweak constructor runs.
 * We therefore install the hooks after the class exists.
 */
static IMP gADPIDPIOrigDynamicFeatureKeys = NULL;
static IMP gADPIDPIOrigNumberOfRows = NULL;
static IMP gADPIDPIOrigCellForRow = NULL;
static IMP gADPIDPIOrigDidSelect = NULL;

static NSArray *ADPIDPI_DynamicFeatureKeys(id self, SEL _cmd) {
    NSArray *orig = ((NSArray *(*)(id, SEL))gADPIDPIOrigDynamicFeatureKeys)(self, _cmd);
    if (![orig isKindOfClass:[NSArray class]]) {
        return @[kADPIDPIKey];
    }
    if ([orig containsObject:kADPIDPIKey]) return orig;

    NSMutableArray *keys = [orig mutableCopy];
    [keys addObject:kADPIDPIKey];
    return keys;
}

static NSInteger ADPIDPI_NumberOfRows(id self, SEL _cmd, UITableView *tableView, NSInteger section) {
    /*
     * ADFeaturesDataSource's original implementation already derives the row
     * count from dynamicFeatureKeys. Since our dynamicFeatureKeys hook adds
     * "dpi", adding +1 here would make the datasource out of sync.
     */
    return ((NSInteger (*)(id, SEL, UITableView *, NSInteger))
            gADPIDPIOrigNumberOfRows)(self, _cmd, tableView, section);
}

static UITableViewCell *ADPIDPI_CellForRow(id self, SEL _cmd,
                                           UITableView *tableView,
                                           NSIndexPath *indexPath) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self, @selector(dynamicFeatureKeys));

    if (indexPath.section == 0 &&
        indexPath.row >= 0 &&
        indexPath.row < (NSInteger)keys.count &&
        [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {

        static NSString *identifier = @"AppDataDPICell";
        UITableViewCell *cell =
            [tableView dequeueReusableCellWithIdentifier:identifier];

        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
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

static void ADPIDPI_DidSelectRow(id self, SEL _cmd,
                                 UITableView *tableView,
                                 NSIndexPath *indexPath) {
    NSArray *keys = ADPIDPI_DynamicFeatureKeys(self, @selector(dynamicFeatureKeys));

    if (indexPath.section == 0 &&
        indexPath.row >= 0 &&
        indexPath.row < (NSInteger)keys.count &&
        [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {

        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        ADPIDPIPresentChooser(self, tableView, indexPath);
        return;
    }

    ((void (*)(id, SEL, UITableView *, NSIndexPath *))
     gADPIDPIOrigDidSelect)(self, _cmd, tableView, indexPath);
}

static BOOL ADPIDPIInstallFeatureHooks(void) {
    Class cls = objc_getClass("ADFeaturesDataSource");
    if (!cls) return NO;

    Method mKeys = class_getInstanceMethod(cls, @selector(dynamicFeatureKeys));
    Method mRows = class_getInstanceMethod(cls, @selector(tableView:numberOfRowsInSection:));
    Method mCell = class_getInstanceMethod(cls, @selector(tableView:cellForRowAtIndexPath:));
    Method mSelect = class_getInstanceMethod(cls, @selector(tableView:didSelectRowAtIndexPath:));

    if (!mKeys || !mRows || !mCell || !mSelect) return NO;

    if (!gADPIDPIOrigDynamicFeatureKeys) {
        gADPIDPIOrigDynamicFeatureKeys = method_getImplementation(mKeys);
        gADPIDPIOrigNumberOfRows = method_getImplementation(mRows);
        gADPIDPIOrigCellForRow = method_getImplementation(mCell);
        gADPIDPIOrigDidSelect = method_getImplementation(mSelect);

        class_addMethod(cls, @selector(ad_dpi_dynamicFeatureKeys),
                        (IMP)ADPIDPI_DynamicFeatureKeys,
                        method_getTypeEncoding(mKeys));
        class_addMethod(cls, @selector(ad_dpi_numberOfRowsInSection:),
                        (IMP)ADPIDPI_NumberOfRows,
                        method_getTypeEncoding(mRows));
        class_addMethod(cls, @selector(ad_dpi_cellForRowAtIndexPath:),
                        (IMP)ADPIDPI_CellForRow,
                        method_getTypeEncoding(mCell));
        class_addMethod(cls, @selector(ad_dpi_didSelectRowAtIndexPath:),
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

        return YES;
    }

    return YES;
}

static void ADPIDPIPollInstall(int attempt) {
    if (ADPIDPIInstallFeatureHooks()) return;

    /*
     * AppData may load its private classes after SpringBoard finishes launching.
     * Keep checking for a short period without touching any UI until the class
     * and its four methods actually exist.
     */
    if (attempt >= 120) return;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                  (int64_t)(NSEC_PER_SEC / 2)),
                   dispatch_get_main_queue(), ^{
        ADPIDPIPollInstall(attempt + 1);
    });
}

%ctor {
    ADPIDPIPollInstall(0);
}

/*
 * Per-app DPI runtime
 *
 * Menu/storage stay unchanged. Runtime uses a window-hierarchy scale approach
 * instead of changing UIScreen.scale globally.
 */

static BOOL ADPIDPIIsExcludedBundle(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    if (!bid.length) return YES;
    return [bid hasPrefix:@"com.apple.springboard"] ||
           [bid hasPrefix:@"com.apple.Preferences"] ||
           [bid hasPrefix:@"com.apple.Spotlight"] ||
           [bid isEqualToString:@"com.fouadraheb.appdata"];
}

static BOOL ADPIDPIShouldApplyScale(void) {
    if (ADPIDPIIsExcludedBundle()) return NO;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    return bid.length && ADPIDPIValueForBundle(bid) != 100;
}

static CGFloat ADPIDPIFactor(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    if (!bid.length) return 1.0;
    NSInteger value = ADPIDPIValueForBundle(bid);
    if (value < 50 || value > 200) value = 100;
    return (CGFloat)value / 100.0;
}

/* Do not alter UIScreen.scale/nativeScale: they describe the physical display. */

%hook UIWindow

- (void)layoutSubviews {
    %orig;
    if (!ADPIDPIShouldApplyScale()) return;

    CGFloat factor = ADPIDPIFactor();
    for (UIView *view in self.subviews) {
        CGAffineTransform t = view.transform;
        CGFloat sx = sqrt(t.a * t.a + t.c * t.c);
        CGFloat sy = sqrt(t.b * t.b + t.d * t.d);
        if (sx < 0.0001) sx = 1.0;
        if (sy < 0.0001) sy = 1.0;

        CGAffineTransform base = CGAffineTransformMake(
            t.a / sx, t.b / sy, t.c / sx, t.d / sy, t.tx, t.ty);
        CGAffineTransform scaled = CGAffineTransformConcat(
            base, CGAffineTransformMakeScale(factor, factor));

        if (!CGAffineTransformEqualToTransform(t, scaled)) {
            view.transform = scaled;
        }
    }
}

%end

%hook CALayer

- (void)setContentsScale:(CGFloat)scale {
    if (ADPIDPIShouldApplyScale()) scale *= ADPIDPIFactor();
    %orig(scale);
}

%end
