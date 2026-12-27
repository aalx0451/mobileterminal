/*
 * Copyright (C) 2026 Polina Sireneva <aalx2176@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Modified: 2026-12-27
 */

#import "SettingsViewController.h"
#import "Settings.h"
#import "Themes.h"
#import "SkeuoChrome.h"
#import <QuartzCore/QuartzCore.h>

#define L(k) NSLocalizedString(k, nil)

static UIImage *MakeiOS6RedButtonImage(BOOL pressed) {
    CGSize sz = CGSizeMake(24.0f, 44.0f);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat r = 9.0f;
    CGRect outer = CGRectMake(0.5f, 0.5f, sz.width - 1.0f, sz.height - 2.0f);

    UIBezierPath *lip = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(outer, 0.0f, 1.0f) cornerRadius:r];
    [[UIColor colorWithWhite:1.0f alpha:0.45f] setFill];
    [lip fill];

    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:outer cornerRadius:r];
    CGContextSaveGState(ctx);
    [path addClip];

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat locs[4] = { 0.0f, 0.49f, 0.50f, 1.0f };
    CGFloat comps[16];
    if (pressed) {
        comps[0] = 0.72f; comps[1] = 0.17f; comps[2] = 0.17f; comps[3] = 1.0f;
        comps[4] = 0.60f; comps[5] = 0.09f; comps[6] = 0.09f; comps[7] = 1.0f;
        comps[8] = 0.54f; comps[9] = 0.05f; comps[10]= 0.05f; comps[11]= 1.0f;
        comps[12]= 0.45f; comps[13]= 0.03f; comps[14]= 0.03f; comps[15]= 1.0f;
    } else {
        comps[0] = 0.90f; comps[1] = 0.43f; comps[2] = 0.43f; comps[3] = 1.0f;
        comps[4] = 0.82f; comps[5] = 0.22f; comps[6] = 0.22f; comps[7] = 1.0f;
        comps[8] = 0.77f; comps[9] = 0.12f; comps[10]= 0.12f; comps[11]= 1.0f;
        comps[12]= 0.62f; comps[13]= 0.04f; comps[14]= 0.04f; comps[15]= 1.0f;
    }
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0.0f, outer.origin.y),
                                CGPointMake(0.0f, CGRectGetMaxY(outer)), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0f alpha:pressed ? 0.18f : 0.36f].CGColor);
    CGContextSetLineWidth(ctx, 1.0f);
    UIBezierPath *hl = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(outer, 0.75f, 0.75f) cornerRadius:r - 0.75f];
    [hl stroke];
    CGContextRestoreGState(ctx);

    [[UIColor colorWithRed:0.42f green:0.02f blue:0.02f alpha:0.95f] setStroke];
    path.lineWidth = 0.75f;
    [path stroke];

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img resizableImageWithCapInsets:UIEdgeInsetsMake(12.0f, 12.0f, 12.0f, 12.0f)];
}

@interface TerminalPreviewView : UIView
@end

@implementation TerminalPreviewView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.contentScaleFactor = [UIScreen mainScreen].scale;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    AppSettings *s = [AppSettings sharedSettings];
    TerminalTheme *t = [TerminalTheme themeAtIndex:s.themeIndex];

    CGRect outer = CGRectInset(self.bounds, 10.0f, 10.0f);
    UIBezierPath *bezel = [UIBezierPath bezierPathWithRoundedRect:outer cornerRadius:6.0f];
    [t.background setFill];
    [bezel fill];

    CGContextSaveGState(ctx);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:t.isDark ? 0.35f : 0.65f alpha:1.0f].CGColor);
    CGContextSetLineWidth(ctx, 1.0f / [UIScreen mainScreen].scale);
    [bezel stroke];
    CGContextRestoreGState(ctx);

    CGFloat sz = MAX(9.0f, MIN(17.0f, s.fontSize));
    UIFont *reg = [UIFont fontWithName:s.fontName size:sz] ?: [UIFont fontWithName:@"Courier-Bold" size:sz];
    CGFloat lh = sz + 3.0f + s.lineSpacing * 0.5f;
    CGFloat x0 = outer.origin.x + 10.0f;
    CGFloat y0 = outer.origin.y + 9.0f;

    NSString *line1 = [NSString stringWithFormat:@"iPad:~ %@$ ls", s.loginUser ?: @"mobile"];
    [t.foreground setFill];
    [line1 drawAtPoint:CGPointMake(x0, y0) withFont:reg];

    CGFloat y1 = y0 + lh;
    NSString *line2 = @"Applications  Library  Media";
    [[t ansiColorAtIndex:s.boldIsBright ? 12 : 4] setFill];
    [line2 drawAtPoint:CGPointMake(x0, y1) withFont:reg];

    CGFloat y2 = y1 + lh;
    NSString *prompt = [NSString stringWithFormat:@"iPad:~ %@$ ", s.loginUser ?: @"mobile"];
    [t.foreground setFill];
    [prompt drawAtPoint:CGPointMake(x0, y2) withFont:reg];

    CGFloat cw = [@"M" sizeWithFont:reg].width;
    CGFloat cx = x0 + [prompt sizeWithFont:reg].width;
    [t.cursor setFill];
    if (s.cursorStyle == 0) {
        CGContextFillRect(ctx, CGRectMake(cx, y2, cw, sz + 2.0f));
    } else if (s.cursorStyle == 1) {
        CGContextFillRect(ctx, CGRectMake(cx, y2 + sz, cw, 2.0f));
    } else {
        CGContextFillRect(ctx, CGRectMake(cx, y2, 2.0f, sz + 2.0f));
    }
}

@end

@interface FontPickerController : UITableViewController
@property (nonatomic, strong) NSArray *fonts;
@property (nonatomic, copy) void (^onPick)(NSString *fontName);
@property (nonatomic, copy) NSString *selectedFont;
@end

@implementation FontPickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"ROW_FONT");
    self.fonts = [AppSettings availableMonospaceFonts];

    TerminalTheme *t = [TerminalTheme themeAtIndex:[AppSettings sharedSettings].themeIndex];
    UILabel *preview = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 60)];
    preview.numberOfLines = 2;
    preview.textAlignment = NSTextAlignmentCenter;
    preview.backgroundColor = t.background;
    preview.textColor = t.foreground;
    preview.text = @"iPad:~ mobile$ ls -la\n0123456789 \u041f\u0440\u0438\u0432\u0435\u0442 \u2500\u2502\u250c\u2510";
    preview.font = [UIFont fontWithName:self.selectedFont size:[AppSettings sharedSettings].fontSize] ?: [UIFont fontWithName:@"Courier-Bold" size:13.5f];
    self.tableView.tableHeaderView = preview;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.fonts count];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"font"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"font"];
    NSString *name = [self.fonts objectAtIndex:(NSUInteger)ip.row];
    cell.textLabel.text = name;
    cell.textLabel.font = [UIFont fontWithName:name size:15.0f] ?: [UIFont systemFontOfSize:15.0f];
    cell.accessoryType = [name isEqualToString:self.selectedFont] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    self.selectedFont = [self.fonts objectAtIndex:(NSUInteger)ip.row];
    UILabel *preview = (UILabel *)self.tableView.tableHeaderView;
    preview.font = [UIFont fontWithName:self.selectedFont size:[AppSettings sharedSettings].fontSize] ?: preview.font;
    [tv reloadData];
    if (self.onPick) self.onPick(self.selectedFont);
}

@end

@interface ThemePickerController : UITableViewController
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onPick)(NSInteger index);
@end

@implementation ThemePickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"ROW_PROFILE");
    [TerminalTheme reloadCustomThemes];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[[TerminalTheme allThemes] count];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"theme"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"theme"];
    TerminalTheme *t = [TerminalTheme themeAtIndex:ip.row];
    cell.textLabel.text = t.name;
    cell.accessoryType = UITableViewCellAccessoryNone;

    BOOL selected = (ip.row == self.selectedIndex);
    UIView *accessory = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 96, 22)];
    accessory.backgroundColor = [UIColor clearColor];

    UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 1, 74, 20)];
    swatch.backgroundColor = t.background;
    swatch.layer.cornerRadius = 3.0f;
    swatch.layer.borderWidth = 1.0f / [UIScreen mainScreen].scale;
    swatch.layer.borderColor = [UIColor colorWithWhite:0.55f alpha:1.0f].CGColor;
    int idxs[5] = { 1, 2, 3, 4, 6 };
    for (int i = 0; i < 5; i++) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(5 + i * 13, 4, 10, 12)];
        dot.backgroundColor = [t ansiColorAtIndex:idxs[i]];
        dot.layer.cornerRadius = 1.5f;
        [swatch addSubview:dot];
    }
    [accessory addSubview:swatch];

    if (selected) {
        UILabel *chk = [[UILabel alloc] initWithFrame:CGRectMake(78, 0, 18, 22)];
        chk.backgroundColor = [UIColor clearColor];
        chk.textAlignment = NSTextAlignmentRight;
        chk.font = [UIFont boldSystemFontOfSize:16.0f];
        chk.textColor = [UIColor colorWithRed:0.20f green:0.31f blue:0.52f alpha:1.0f];
        chk.text = @"\u2713";
        [accessory addSubview:chk];
    }

    cell.accessoryView = accessory;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    self.selectedIndex = ip.row;
    [tv reloadData];
    if (self.onPick) self.onPick(ip.row);
}

@end

@interface SettingsViewController () <UIActionSheetDelegate, UIAlertViewDelegate>
{
    TerminalPreviewView *_preview;
    UILabel *_scrollbackLabel;
    UISegmentedControl *_clipboardSegment;
    ClipboardReadMode _pendingPrevClipMode;
    NSNumberFormatter *_numFmt;
    BOOL _dirty;
}
@end

static NSString *TabBarThemeTitle(TabBarThemeMode mode) {
    switch (mode) {
        case TabBarThemeDark:          return L(@"TAB_THEME_DARK");
        case TabBarThemeLight:         return L(@"TAB_THEME_LIGHT");
        case TabBarThemeAdaptiveDark:  return L(@"TAB_THEME_ADAPTIVE_DARK");
        case TabBarThemeAdaptiveLight: return L(@"TAB_THEME_ADAPTIVE_LIGHT");
        default:                       return L(@"TAB_THEME_ADAPTIVE");
    }
}

@interface TabBarThemePickerController : UITableViewController
@property (nonatomic, assign) TabBarThemeMode selectedMode;
@property (nonatomic, copy) void (^onPick)(TabBarThemeMode mode);
@end

@implementation TabBarThemePickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"ROW_TAB_BAR_THEME");
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return 5;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"tabtheme"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"tabtheme"];
    TabBarThemeMode mode = (TabBarThemeMode)ip.row;
    cell.textLabel.text = TabBarThemeTitle(mode);
    cell.accessoryType = (mode == self.selectedMode) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    self.selectedMode = (TabBarThemeMode)ip.row;
    [tv reloadData];
    if (self.onPick) self.onPick(self.selectedMode);
}

@end

@implementation SettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"SETTINGS_TITLE");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:L(@"DONE")
                style:UIBarButtonItemStyleDone
               target:self
               action:@selector(doneTapped)];

    _numFmt = [[NSNumberFormatter alloc] init];
    _numFmt.numberStyle = NSNumberFormatterDecimalStyle;

    _preview = [[TerminalPreviewView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, self.view.bounds.size.width, 84.0f)];
    _preview.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView = _preview;
}

- (void)refreshPreview {
    [_preview setNeedsDisplay];
}

- (void)markChanged {
    _dirty = YES;
    [[AppSettings sharedSettings] save];
    [self refreshPreview];
    [self.delegate settingsDidChange];
}

- (void)doneTapped {
    if (_dirty) {
        [[AppSettings sharedSettings] save];
    }
    [self.delegate settingsDidClose];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 4; }

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return L(@"SEC_APPEARANCE");
        case 1: return L(@"SEC_TERMINAL");
        case 2: return L(@"SEC_SHELL");
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    if (section == 3) return @"MobileTerminal 2.5.1";
    return nil;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 5;
        case 1: return 9;
        case 2: return 2;
        case 3: return 1;
        default: return 0;
    }
}

- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 1 && ip.row == 3) return 68.0f;
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone &&
        ((ip.section == 1 && (ip.row == 0 || ip.row == 4 || ip.row == 5)) ||
         (ip.section == 2 && ip.row == 1))) {
        return 72.0f;
    }
    return 44.0f;
}

- (UISwitch *)makeSwitch:(BOOL)on tag:(NSInteger)tag {
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
    sw.on = on;
    sw.tag = tag;
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (UISegmentedControl *)makeSegment:(NSArray *)items selected:(NSInteger)sel tag:(NSInteger)tag width:(CGFloat)w {
    UISegmentedControl *sc = [[UISegmentedControl alloc] initWithItems:items];
    sc.segmentedControlStyle = UISegmentedControlStyleBar;
    sc.apportionsSegmentWidthsByContent = YES;
    [sc sizeToFit];
    CGFloat maxW = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) ? 310.0f : 220.0f;
    CGFloat fitW = MIN(maxW, MAX(w, CGCeil(sc.bounds.size.width) + 24.0f));
    sc.frame = CGRectMake(0.0f, 0.0f, fitW, 28.0f);
    sc.selectedSegmentIndex = MAX(0, MIN((NSInteger)[items count] - 1, sel));
    sc.tag = tag;
    [sc addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    return sc;
}

- (void)switchChanged:(UISwitch *)sw {
    AppSettings *s = [AppSettings sharedSettings];
    switch (sw.tag) {
        case 10: s.cursorBlink = sw.on; break;
        case 11: s.boldIsBright = sw.on; break;
        case 12: s.showTabBar = sw.on; break;
        case 13: s.showExtraKeys = sw.on; break;
        case 14: s.pinchToZoom = sw.on; break;
    }
    [self markChanged];
}

- (void)segmentChanged:(UISegmentedControl *)sc {
    AppSettings *s = [AppSettings sharedSettings];
    NSInteger idx = sc.selectedSegmentIndex;
    if (sc.tag == 1) {
        s.cursorStyle = idx;
    } else if (sc.tag == 2) {
        s.bellMode = (BellMode)idx;
    } else if (sc.tag == 3) {
        ClipboardReadMode mode = (ClipboardReadMode)idx;
        if (mode == ClipboardReadAllow && s.clipboardReadMode != ClipboardReadAllow) {
            _pendingPrevClipMode = s.clipboardReadMode;
            _clipboardSegment = sc;
            UIAlertView *av = [[UIAlertView alloc] initWithTitle:L(@"CLIP_CONFIRM_TITLE")
                                                         message:L(@"CLIP_CONFIRM_MSG")
                                                        delegate:self
                                               cancelButtonTitle:L(@"CANCEL")
                                               otherButtonTitles:L(@"CLIP_CONFIRM_ALLOW"), nil];
            av.tag = 300;
            [av show];
            return;
        }
        s.clipboardReadMode = mode;
    } else if (sc.tag == 4) {
        s.exitAction = (ExitAction)idx;
    }
    [self markChanged];
}

- (void)stepperChanged:(UIStepper *)st {
    AppSettings *s = [AppSettings sharedSettings];
    if (st.tag == 1) s.fontSize = (CGFloat)st.value;
    else if (st.tag == 2) s.lineSpacing = (CGFloat)st.value;
    [self markChanged];
    [self.tableView reloadData];
}

- (void)scrollbackSliderChanged:(UISlider *)sl {
    NSInteger snapped = (NSInteger)(CGFloor(sl.value / 500.0f + 0.5f) * 500.0f);
    if (snapped < 500) snapped = 500;
    if (snapped > 20000) snapped = 20000;
    AppSettings *s = [AppSettings sharedSettings];
    if (s.scrollbackLines != snapped) {
        s.scrollbackLines = snapped;
        if (_scrollbackLabel) {
            _scrollbackLabel.text = [NSString stringWithFormat:L(@"ROW_SCROLLBACK_FMT"), [_numFmt stringFromNumber:@(snapped)]];
        }
        [self markChanged];
    }
}

- (UITableViewCell *)reusableValueCellForTableView:(UITableView *)tv title:(NSString *)title detail:(NSString *)detail {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"value"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"value"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleBlue;
    }
    cell.textLabel.text = title;
    cell.detailTextLabel.text = detail;
    return cell;
}

- (UITableViewCell *)reusableStepperCellForTableView:(UITableView *)tv
                                               title:(NSString *)title
                                                 min:(double)minVal
                                                 max:(double)maxVal
                                                step:(double)stepVal
                                               value:(double)val
                                                 tag:(NSInteger)tag {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"stepper"];
    UIStepper *st = nil;
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"stepper"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        st = [[UIStepper alloc] init];
        [st addTarget:self action:@selector(stepperChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = st;
    } else {
        st = (UIStepper *)cell.accessoryView;
    }
    cell.textLabel.text = title;
    st.minimumValue = minVal;
    st.maximumValue = maxVal;
    st.stepValue = stepVal;
    st.value = val;
    st.tag = tag;
    return cell;
}

- (UITableViewCell *)reusableSwitchCellForTableView:(UITableView *)tv title:(NSString *)title on:(BOOL)on tag:(NSInteger)tag {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"switch"];
    UISwitch *sw = nil;
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"switch"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        sw = [self makeSwitch:on tag:tag];
        cell.accessoryView = sw;
    } else {
        sw = (UISwitch *)cell.accessoryView;
        sw.on = on;
        sw.tag = tag;
    }
    cell.textLabel.text = title;
    return cell;
}

- (UITableViewCell *)reusableSegmentCellForTableView:(UITableView *)tv
                                          identifier:(NSString *)ident
                                               title:(NSString *)title
                                               items:(NSArray *)items
                                            selected:(NSInteger)sel
                                                 tag:(NSInteger)tag
                                               width:(CGFloat)w {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:ident];
    UISegmentedControl *sc = nil;
    BOOL isPhone = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone);
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (isPhone) {
            UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(12.0f, 8.0f, cell.contentView.bounds.size.width - 24.0f, 22.0f)];
            lbl.tag = 2001;
            lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            lbl.backgroundColor = [UIColor clearColor];
            lbl.font = [UIFont boldSystemFontOfSize:15.5f];
            lbl.adjustsFontSizeToFitWidth = YES;
            lbl.minimumScaleFactor = 0.8f;
            [cell.contentView addSubview:lbl];

            sc = [[UISegmentedControl alloc] initWithItems:items];
            sc.tag = tag;
            sc.segmentedControlStyle = UISegmentedControlStyleBar;
            sc.apportionsSegmentWidthsByContent = YES;
            sc.frame = CGRectMake(12.0f, 34.0f, cell.contentView.bounds.size.width - 24.0f, 30.0f);
            sc.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [sc addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
            [cell.contentView addSubview:sc];
        } else {
            sc = [self makeSegment:items selected:sel tag:tag width:w];
            cell.accessoryView = sc;
        }
    } else {
        sc = isPhone ? (UISegmentedControl *)[cell.contentView viewWithTag:tag] : (UISegmentedControl *)cell.accessoryView;
    }
    sc.selectedSegmentIndex = MAX(0, MIN((NSInteger)[items count] - 1, sel));
    if (isPhone) {
        UILabel *lbl = (UILabel *)[cell.contentView viewWithTag:2001];
        lbl.text = title;
    } else {
        cell.textLabel.text = title;
    }
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    AppSettings *s = [AppSettings sharedSettings];

    if (ip.section == 0) {
        if (ip.row == 0) {
            return [self reusableValueCellForTableView:tv
                                                 title:L(@"ROW_PROFILE")
                                                detail:[TerminalTheme themeAtIndex:s.themeIndex].name];
        } else if (ip.row == 1) {
            return [self reusableValueCellForTableView:tv
                                                 title:L(@"ROW_FONT")
                                                detail:s.fontName];
        } else if (ip.row == 2) {
            return [self reusableStepperCellForTableView:tv
                                                   title:[NSString stringWithFormat:@"%@: %.1f pt", L(@"ROW_FONT_SIZE"), s.fontSize]
                                                     min:7.0 max:28.0 step:0.5 value:s.fontSize tag:1];
        } else if (ip.row == 3) {
            return [self reusableStepperCellForTableView:tv
                                                   title:[NSString stringWithFormat:@"%@: %.0f px", L(@"ROW_LINE_SPACING"), s.lineSpacing]
                                                     min:0.0 max:8.0 step:1.0 value:s.lineSpacing tag:2];
        } else {
            return [self reusableValueCellForTableView:tv
                                                 title:L(@"ROW_TAB_BAR_THEME")
                                                detail:TabBarThemeTitle(s.tabBarThemeMode)];
        }
    } else if (ip.section == 1) {
        if (ip.row == 0) {
            return [self reusableSegmentCellForTableView:tv
                                              identifier:@"seg_cursor"
                                                   title:L(@"ROW_CURSOR")
                                                   items:@[ L(@"CURSOR_BLOCK"), L(@"CURSOR_LINE"), L(@"CURSOR_BAR") ]
                                                selected:s.cursorStyle tag:1 width:196.0f];
        } else if (ip.row == 1) {
            return [self reusableSwitchCellForTableView:tv title:L(@"ROW_CURSOR_BLINK") on:s.cursorBlink tag:10];
        } else if (ip.row == 2) {
            return [self reusableSwitchCellForTableView:tv title:L(@"ROW_BOLD_BRIGHT") on:s.boldIsBright tag:11];
        } else if (ip.row == 3) {
            UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"slider"];
            UILabel *lbl = nil;
            UISlider *sl = nil;
            if (!cell) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"slider"];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;

                lbl = [[UILabel alloc] initWithFrame:CGRectMake(14.0f, 8.0f, cell.contentView.bounds.size.width - 28.0f, 22.0f)];
                lbl.tag = 1001;
                lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                lbl.backgroundColor = [UIColor clearColor];
                lbl.font = [UIFont boldSystemFontOfSize:(UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone ? 15.0f : 16.0f)];
                lbl.adjustsFontSizeToFitWidth = YES;
                lbl.minimumScaleFactor = 0.78f;
                [cell.contentView addSubview:lbl];

                sl = [[UISlider alloc] initWithFrame:CGRectMake(14.0f, 34.0f, cell.contentView.bounds.size.width - 28.0f, 26.0f)];
                sl.tag = 1002;
                sl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                sl.minimumValue = 500.0f;
                sl.maximumValue = 20000.0f;
                sl.continuous = YES;
                [sl addTarget:self action:@selector(scrollbackSliderChanged:) forControlEvents:UIControlEventValueChanged];
                [cell.contentView addSubview:sl];
            } else {
                lbl = (UILabel *)[cell.contentView viewWithTag:1001];
                sl = (UISlider *)[cell.contentView viewWithTag:1002];
            }
            lbl.text = [NSString stringWithFormat:L(@"ROW_SCROLLBACK_FMT"), [_numFmt stringFromNumber:@(s.scrollbackLines)]];
            sl.value = (float)s.scrollbackLines;
            _scrollbackLabel = lbl;
            return cell;
        } else if (ip.row == 4) {
            return [self reusableSegmentCellForTableView:tv
                                              identifier:@"seg_bell"
                                                   title:L(@"ROW_BELL")
                                                   items:@[ L(@"BELL_OFF"), L(@"BELL_VISUAL"), L(@"BELL_SOUND"), L(@"BELL_BADGE") ]
                                                selected:(NSInteger)s.bellMode tag:2 width:244.0f];
        } else if (ip.row == 5) {
            UITableViewCell *cell = [self reusableSegmentCellForTableView:tv
                                                               identifier:@"seg_clip"
                                                                    title:L(@"ROW_CLIPBOARD_READ")
                                                                    items:@[ L(@"CLIP_ASK"), L(@"CLIP_ALLOW"), L(@"CLIP_DENY") ]
                                                                 selected:(NSInteger)s.clipboardReadMode tag:3 width:212.0f];
            _clipboardSegment = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone)
                ? (UISegmentedControl *)[cell.contentView viewWithTag:3]
                : (UISegmentedControl *)cell.accessoryView;
            return cell;
        } else if (ip.row == 6) {
            return [self reusableSwitchCellForTableView:tv title:L(@"ROW_TAB_BAR") on:s.showTabBar tag:12];
        } else if (ip.row == 7) {
            return [self reusableSwitchCellForTableView:tv title:L(@"ROW_EXTRA_KEYS") on:s.showExtraKeys tag:13];
        } else {
            return [self reusableSwitchCellForTableView:tv title:L(@"ROW_PINCH_ZOOM") on:s.pinchToZoom tag:14];
        }
    } else if (ip.section == 2) {
        if (ip.row == 0) {
            return [self reusableValueCellForTableView:tv title:L(@"ROW_USER") detail:s.loginUser];
        } else {
            return [self reusableSegmentCellForTableView:tv
                                              identifier:@"seg_exit"
                                                   title:L(@"ROW_EXIT_ACTION")
                                                   items:@[ L(@"EXIT_LINE"), L(@"EXIT_BANNER"), L(@"EXIT_NONE"), L(@"EXIT_CLOSE") ]
                                                selected:(NSInteger)s.exitAction tag:4 width:268.0f];
        }
    } else {
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"reset"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"reset"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.backgroundColor = [UIColor clearColor];
            cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];

            UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
            btn.frame = cell.contentView.bounds;
            btn.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [btn setBackgroundImage:MakeiOS6RedButtonImage(NO) forState:UIControlStateNormal];
            [btn setBackgroundImage:MakeiOS6RedButtonImage(YES) forState:UIControlStateHighlighted];
            [btn setTitle:L(@"ROW_RESET") forState:UIControlStateNormal];
            [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            [btn setTitleShadowColor:[UIColor colorWithWhite:0.0f alpha:0.45f] forState:UIControlStateNormal];
            btn.titleLabel.font = [UIFont boldSystemFontOfSize:17.0f];
            btn.titleLabel.shadowOffset = CGSizeMake(0.0f, -1.0f);
            [btn addTarget:self action:@selector(resetButtonTapped) forControlEvents:UIControlEventTouchUpInside];
            [cell.contentView addSubview:btn];
        }
        return cell;
    }
}

- (void)resetButtonTapped {
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:L(@"ALERT_RESET_TITLE")
                                                 message:nil
                                                delegate:self
                                       cancelButtonTitle:L(@"CANCEL")
                                       otherButtonTitles:L(@"RESET"), nil];
    av.tag = 200;
    [av show];
}

- (void)promptUsername {
    AppSettings *s = [AppSettings sharedSettings];
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:L(@"SHEET_USER_TITLE")
                                                 message:L(@"PROMPT_USER_MSG")
                                                delegate:self
                                       cancelButtonTitle:L(@"CANCEL")
                                       otherButtonTitles:L(@"OK"), nil];
    av.alertViewStyle = UIAlertViewStylePlainTextInput;
    av.tag = 100;
    UITextField *tf = [av textFieldAtIndex:0];
    tf.text = s.loginUser;
    tf.placeholder = L(@"PROMPT_USER_PLACEHOLDER");
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [av show];
}

- (void)alertView:(UIAlertView *)av clickedButtonAtIndex:(NSInteger)idx {
    AppSettings *s = [AppSettings sharedSettings];
    if (av.tag == 300) {
        if (idx == 1) {
            s.clipboardReadMode = ClipboardReadAllow;
            [self markChanged];
        } else if (_clipboardSegment) {
            _clipboardSegment.selectedSegmentIndex = (NSInteger)_pendingPrevClipMode;
        }
        return;
    }
    if (idx != 1) return;
    if (av.tag == 100) {
        NSString *val = [[av textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        s.loginUser = [val length] ? val : @"mobile";
    } else if (av.tag == 200) {
        [s resetToDefaults];
    }
    [self markChanged];
    [self.tableView reloadData];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)idx {
    AppSettings *s = [AppSettings sharedSettings];
    if (idx == 0) {
        s.loginUser = @"mobile";
    } else if (idx == 1) {
        s.loginUser = @"root";
    } else if (idx == 2) {
        [self promptUsername];
        return;
    } else {
        return;
    }
    [self markChanged];
    [self.tableView reloadData];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    AppSettings *s = [AppSettings sharedSettings];
    __weak typeof(self) weakSelf = self;

    if (ip.section == 0 && ip.row == 0) {
        ThemePickerController *tp = [[ThemePickerController alloc] initWithStyle:UITableViewStylePlain];
        tp.selectedIndex = s.themeIndex;
        tp.onPick = ^(NSInteger idx) {
            s.themeIndex = idx;
            s.themeName = [TerminalTheme themeAtIndex:idx].name;
            [weakSelf markChanged];
            [weakSelf.tableView reloadData];
        };
        [self.navigationController pushViewController:tp animated:YES];
    } else if (ip.section == 0 && ip.row == 1) {
        FontPickerController *fp = [[FontPickerController alloc] initWithStyle:UITableViewStylePlain];
        fp.selectedFont = s.fontName;
        fp.onPick = ^(NSString *name) {
            s.fontName = name;
            [weakSelf markChanged];
            [weakSelf.tableView reloadData];
        };
        [self.navigationController pushViewController:fp animated:YES];
    } else if (ip.section == 0 && ip.row == 4) {
        TabBarThemePickerController *ttp = [[TabBarThemePickerController alloc] initWithStyle:UITableViewStyleGrouped];
        ttp.selectedMode = s.tabBarThemeMode;
        ttp.onPick = ^(TabBarThemeMode mode) {
            s.tabBarThemeMode = mode;
            [weakSelf markChanged];
            [weakSelf.tableView reloadData];
        };
        [self.navigationController pushViewController:ttp animated:YES];
    } else if (ip.section == 2 && ip.row == 0) {
        UIActionSheet *as = [[UIActionSheet alloc] initWithTitle:L(@"SHEET_USER_TITLE")
                                                        delegate:self
                                               cancelButtonTitle:L(@"CANCEL")
                                          destructiveButtonTitle:nil
                                               otherButtonTitles:@"mobile", @"root", L(@"OTHER_ELLIPSIS"), nil];
        [as showInView:self.navigationController.view];
    } else if (ip.section == 3) {
        [self resetButtonTapped];
    }
}

@end
