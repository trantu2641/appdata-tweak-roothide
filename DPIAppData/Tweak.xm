#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

static NSString * const kADPIDPIPlistPath =
    @"/var/mobile/Library/Preferences/com.trantu2641.appdata-dpi.plist";

static NSString * const kADPIDPIKey = @"dpi";

static NSDictionary *ADPIDPILoad(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kADPIDPIPlistPath];
    return [d isKindOfClass:[NSDictionary class]] ? d : @{};
}

static NSMutableDictionary *ADPIDPIMutableApps(void) {
    NSDictionary *root = ADPIDPILoad();
    NSDictionary *apps = root[@"apps"];
    NSMutableDictionary *m = apps ? [apps mutableCopy] : [NSMutableDictionary dictionary];
    return [m isKindOfClass:[NSMutableDictionary class]] ? m : [NSMutableDictionary dictionary];
}

static NSInteger ADPIDPIValueForBundle(NSString *bundleID) {
    if (!bundleID.length) return 100;
    NSDictionary *apps = ADPIDPILoad()[@"apps"];
    NSNumber *n = [apps isKindOfClass:[NSDictionary class]] ? apps[bundleID] : nil;
    if (![n respondsToSelector:@selector(integerValue)]) return 100;
    NSInteger value = n.integerValue;
    return (value >= 50 && value <= 200) ? value : 100;
}

static void ADPIDPISetValueForBundle(NSString *bundleID, NSInteger value) {
    if (!bundleID.length) return;

    NSMutableDictionary *apps = ADPIDPIMutableApps();

    if (value == 100) {
        [apps removeObjectForKey:bundleID];
    } else {
        value = MAX(50, MIN(200, value));
        apps[bundleID] = @(value);
    }

    NSDictionary *root = @{
        @"apps": apps
    };
    [root writeToFile:kADPIDPIPlistPath atomically:YES];
    CFPreferencesAppSynchronize(CFSTR("com.trantu2641.appdata-dpi"));
}

static NSString *ADPIDPIBundleIDForController(id controller) {
    @try {
        id appData = [controller performSelector:@selector(appData)];
        NSString *bundleID = [appData performSelector:@selector(bundleIdentifier)];
        if ([bundleID isKindOfClass:[NSString class]]) return bundleID;
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *ADPIDPIDetail(NSString *bundleID) {
    NSInteger value = ADPIDPIValueForBundle(bundleID);
    return value == 100 ? @"Mặc định" : [NSString stringWithFormat:@"%ld%%", (long)value];
}

static void ADPIDPIPresentChooser(id controller, UITableView *tableView, NSIndexPath *indexPath) {
    NSString *bundleID = ADPIDPIBundleIDForController(controller);
    if (!bundleID.length) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"DPI"
                                                                     message:nil
                                                              preferredStyle:UIAlertControllerStyleActionSheet];

    NSArray<NSNumber *> *values = @[@100, @80, @90, @110, @120, @130, @150];
    NSArray<NSString *> *titles = @[
        @"Mặc định", @"80%", @"90%", @"110%", @"120%", @"130%", @"150%"
    ];

    for (NSUInteger i = 0; i < values.count; i++) {
        NSInteger value = values[i].integerValue;
        NSString *title = titles[i];
        [alert addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            ADPIDPISetValueForBundle(bundleID, value);
            [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:@"Tùy chỉnh" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        UIAlertController *custom = [UIAlertController alertControllerWithTitle:@"Tùy chỉnh DPI"
                                                                          message:@"Nhập giá trị từ 50 đến 200"
                                                                   preferredStyle:UIAlertControllerStyleAlert];
        [custom addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.keyboardType = UIKeyboardTypeNumberPad;
            field.placeholder = @"50–200";
            field.text = [NSString stringWithFormat:@"%ld", (long)ADPIDPIValueForBundle(bundleID)];
        }];

        [custom addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
        [custom addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *save) {
            NSInteger value = custom.textFields.firstObject.text.integerValue;
            if (value < 50 || value > 200) {
                UIAlertController *error = [UIAlertController alertControllerWithTitle:@"DPI không hợp lệ"
                                                                                 message:@"Giá trị DPI phải nằm trong khoảng 50–200."
                                                                          preferredStyle:UIAlertControllerStyleAlert];
                [error addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [controller presentViewController:error animated:YES completion:nil];
                return;
            }
            ADPIDPISetValueForBundle(bundleID, value);
            [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        }]];

        [controller presentViewController:custom animated:YES completion:nil];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [controller presentViewController:alert animated:YES completion:nil];
}

/*
 * AppData 2.7.5 keeps the feature rows in ADFeaturesDataSource.dynamicFeatureKeys.
 * The original binary reads this array to calculate the row count and to dispatch
 * selection/cell rendering. Adding one key here therefore inserts DPI directly
 * into AppData's existing "Nâng cao" feature list instead of creating a new
 * Settings/PreferenceBundle page.
 */
%hook ADFeaturesDataSource

- (NSArray *)dynamicFeatureKeys {
    NSArray *orig = %orig;
    if (![orig isKindOfClass:[NSArray class]]) return orig;
    if ([orig containsObject:kADPIDPIKey]) return orig;

    NSMutableArray *keys = [orig mutableCopy];

    // Put DPI at the end, immediately after the normal AppData feature list.
    [keys addObject:kADPIDPIKey];
    return keys;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        id dataSource = self;
        NSArray *keys = ((NSArray *(*)(id, SEL))objc_msgSend)(dataSource, @selector(dynamicFeatureKeys));
        if (indexPath.row < (NSInteger)keys.count &&
            [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {

            static NSString *identifier = @"AppDataDPICell";
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
            if (!cell) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                              reuseIdentifier:identifier];
                cell.backgroundColor = UIColor.clearColor;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            }

            cell.textLabel.text = @"DPI";
            cell.detailTextLabel.text = ADPIDPIDetail(ADPIDPIBundleIDForController(self));
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
    }

    return %orig(tableView, indexPath);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        id dataSource = self;
        NSArray *keys = ((NSArray *(*)(id, SEL))objc_msgSend)(dataSource, @selector(dynamicFeatureKeys));
        if (indexPath.row < (NSInteger)keys.count &&
            [keys[indexPath.row] isEqualToString:kADPIDPIKey]) {
            [tableView deselectRowAtIndexPath:indexPath animated:YES];
            id dataSource = self;
            id controller = ((id (*)(id, SEL))objc_msgSend)(dataSource, @selector(dataViewController));
            if (controller) {
                ADPIDPIPresentChooser(controller, tableView, indexPath);
            }
            return;
        }
    }

    %orig(tableView, indexPath);
}

%end

/*
 * Per-app runtime scaling. The preference is keyed by the actual main bundle ID,
 * so SpringBoard itself remains untouched and each selected application gets
 * its own scale. 100% / missing entry is a strict pass-through to iOS defaults.
 */
static BOOL ADPIDPIShouldApply(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    if (!bundleID.length) return NO;

    if ([bundleID hasPrefix:@"com.apple.springboard"] ||
        [bundleID hasPrefix:@"com.apple.Preferences"] ||
        [bundleID hasPrefix:@"com.apple.Spotlight"]) {
        return NO;
    }

    return ADPIDPIValueForBundle(bundleID) != 100;
}

static CGFloat ADPIDPIFactor(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    return (CGFloat)ADPIDPIValueForBundle(bundleID) / 100.0;
}

%hook UIView
- (void)setContentScaleFactor:(CGFloat)scale {
    if (ADPIDPIShouldApply()) {
        scale *= ADPIDPIFactor();
    }
    %orig(scale);
}
%end

%hook CALayer
- (void)setContentsScale:(CGFloat)scale {
    if (ADPIDPIShouldApply()) {
        scale *= ADPIDPIFactor();
    }
    %orig(scale);
}
%end

%hook UIScreen
- (CGFloat)scale {
    CGFloat value = %orig;
    return ADPIDPIShouldApply() ? value * ADPIDPIFactor() : value;
}

- (CGFloat)nativeScale {
    CGFloat value = %orig;
    return ADPIDPIShouldApply() ? value * ADPIDPIFactor() : value;
}
%end
