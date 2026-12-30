//
//  mavericks_dock.m
//  Mavericks Dock by Ben Weaver, without code in SpringBoard.
//
//  The original draws in SpringBoard and hooks the Dock's layout. Neither is
//  possible here, so Cyanide draws the glass once and sends the pictures, and
//  mavericks_dock_program.h says what to do with them, now and whenever the Dock
//  changes. The reflections are a flipped portal of the icons, which the render
//  server keeps current, and the names are SpringBoard's own labels.
//

#import "mavericks_dock.h"
#import "mavericks_dock_glass.h"
#import "mavericks_dock_program.h"
#import "home_screens.h"
#import "remote_program.h"
#import "remote_objc.h"
#import "../LogTextView.h"
#import "../TaskRop/RemoteCall.h"
#import <UIKit/UIKit.h>

static const char *const kMDKey = "dev.benjweaver.mavericksdock";
enum { kMDMaxImageBytes = 1 << 20, kMDWriteChunk = 0x4000 };

#pragma mark - Pictures

// The pictures are the same on every device, and the program stretches them.
static UIImage *md_draw(CGFloat width, CGFloat height, void (^draw)(CGContextRef context, CGRect all))
{
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = 3;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    CGRect all = CGRectMake(0, 0, width, height);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:all.size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { draw(context.CGContext, all); }];
}

static UIImage *md_shelf(MDStyle style, bool onlyTint)
{
    // The glare of the iOS 6 shelf crosses all of it, so that one is stretched whole.
    if (style == MDStyleClassic) {
        return md_draw(400, 50, ^(CGContextRef context, CGRect all) { MDGlass(context, all, style); });
    }
    // Both ends of a wide shelf, which slant more than those of a narrow one.
    return md_draw(72, 56, ^(CGContextRef context, CGRect all) {
        for (int end = 0; end < 2; end++) {
            CGContextSaveGState(context);
            CGContextClipToRect(context, CGRectMake(end * 36, 0, 36, 56));
            CGRect shelf = CGRectMake(end * (72 - 400), 0, 400, 56);
            if (onlyTint) MDGlassTint(context, shelf, 0, 0, 0);
            else MDGlass(context, shelf, style);
            CGContextRestoreGState(context);
        }
        (void)all;
    });
}

static UIImage *md_panel(MDStyle style, bool onlyTint)
{
    return md_draw(72, 48, ^(CGContextRef context, CGRect all) {
        if (onlyTint) MDPanelTint(context, all, 0, 0, 0);
        else MDPanel(context, all, style);
    });
}

static UIImage *md_fade(CGFloat strength)
{
    return md_draw(1, 20, ^(CGContextRef context, CGRect all) {
        const CGFloat colors[] = { 0, 0, 0, strength, 0, 0, 0, 0 };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef fade = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
        CGContextDrawLinearGradient(context, fade, CGPointZero, CGPointMake(0, all.size.height), 0);
        CGGradientRelease(fade);
        CGColorSpaceRelease(space);
    });
}

// They travel as PNG: a few kilobytes instead of a full bitmap. Owned by the caller.
static uint64_t md_new_image(UIImage *image)
{
    NSData *png = UIImagePNGRepresentation(image);
    if (!png.length || png.length > kMDMaxImageBytes) return 0;
    uint64_t length = png.length;
    uint64_t buffer = r_dlsym_call(R_TIMEOUT, "malloc", length, 0, 0, 0, 0, 0, 0, 0);
    if (!buffer) return 0;
    bool ok = true;
    for (uint64_t at = 0; ok && at < length; at += kMDWriteChunk) {
        ok = remote_write(buffer + at, (const uint8_t *)png.bytes + at, MIN(kMDWriteChunk, length - at));
    }
    uint64_t data = ok ? r_msg2(r_class("NSData"), "alloc", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(data)) data = r_msg2(data, "initWithBytes:length:", buffer, length, 0, 0);
    r_free(buffer);
    if (!r_is_objc_ptr(data)) return 0;

    double scale = image.scale;
    uint64_t picture = r_msg2_main(r_class("UIImage"), "alloc", 0, 0, 0, 0);
    if (r_is_objc_ptr(picture)) {
        picture = r_msg2_main_raw(picture, "initWithData:scale:", &data, sizeof(data),
                                  &scale, sizeof(scale), NULL, 0, NULL, 0);
    }
    r_release(data);
    return r_is_objc_ptr(picture) ? picture : 0;
}

static void md_add_image(RemoteProgram *compiler, UIImage *image, NSString *name)
{
    uint64_t picture = md_new_image(image);
    [compiler addObject:picture named:name];
    if (picture) r_release(picture);    // the pool has it now
}

#pragma mark - SpringBoard

static bool md_has_all(const char *class, const char *const *selectors, size_t count)
{
    for (size_t i = 0; i < count; i++) if (!home_screens_has(class, selectors[i])) return false;
    return true;
}
#define MD_HAS(class, ...) md_has_all(class, (const char *const[]){ __VA_ARGS__ }, \
                                      sizeof((const char *const[]){ __VA_ARGS__ }) / sizeof(const char *))

// This Home Screen's Dock and its list of icons. False if it has none.
static bool md_find_dock(HomeScreen screen, uint64_t *icons)
{
    uint64_t dock = screen.dock ?: r_msg2_main(screen.root, "dockView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(dock)) return false;
    if (screen.dock && !r_is_objc_ptr(r_msg2_main(dock, "mainPlatterView", 0, 0, 0, 0))) return false;
    if (!screen.dock && !r_is_objc_ptr(r_msg2_main(dock, "backgroundView", 0, 0, 0, 0))) return false;
    *icons = r_msg2_main(dock, screen.dock ? "userIconListView" : "dockListView", 0, 0, 0, 0);
    return r_is_objc_ptr(*icons) && r_last_main_ok();
}

// How this Home Screen lays out the icons in one of its places, or 0.
static uint64_t md_layout(uint64_t manager, const char *place)
{
    if (!MD_HAS("SBHIconManager", "listLayoutProvider")) return 0;
    uint64_t provider = r_msg2_main(manager, "listLayoutProvider", 0, 0, 0, 0);
    uint64_t name = r_nsstr_retained(place);
    uint64_t layout = r_is_objc_ptr(provider) && name && r_responds_main(provider, "layoutForIconLocation:")
        ? r_msg2_main(provider, "layoutForIconLocation:", name, 0, 0, 0) : 0;
    r_release(name);
    return r_is_objc_ptr(layout) ? layout : 0;
}

// valueForKey: would end SpringBoard if a layout had no such dictionary.
static bool md_keeps_fonts(uint64_t manager)
{
    uint64_t layout = md_layout(manager, "SBIconLocationDock");
    uint64_t fonts = layout && r_responds_main(layout, "labelFontForContentSizeCategory:options:")
        ? r_ivar_value(layout, "_labelFonts") : 0;
    return r_is_objc_ptr(fonts) && r_responds_main(fonts, "removeAllObjects");
}

// The program keeps this object, and a list can't keep nil.
static bool md_has_labels(uint64_t manager, const char *place)
{
    uint64_t layout = md_layout(manager, place);
    uint64_t labels = layout && r_responds_main(layout, "layoutConfiguration")
        ? r_msg2_main(layout, "layoutConfiguration", 0, 0, 0, 0) : 0;
    return r_is_objc_ptr(labels) && r_responds_main(labels, "setShowsLabels:") && r_responds_main(labels, "showsLabels");
}

// This one as well.
static bool md_has_banners(void)
{
    if (!MD_HAS("SpringBoard", "notificationDispatcher") || !MD_HAS("SBNCNotificationDispatcher", "bannerDestination") ||
        !MD_HAS("SBNotificationBannerDestination", "_presentedNotificationRequest") ||
        !MD_HAS("NCNotificationRequest", "sectionIdentifier", "notificationIdentifier") ||
        !MD_HAS("AXSettings", "reduceMotionEnabled")) return false;
    uint64_t app = r_msg2_main(r_class("UIApplication"), "sharedApplication", 0, 0, 0, 0);
    uint64_t dispatcher = r_is_objc_ptr(app) ? r_msg2_main(app, "notificationDispatcher", 0, 0, 0, 0) : 0;
    uint64_t banners = r_is_objc_ptr(dispatcher) ? r_msg2_main(dispatcher, "bannerDestination", 0, 0, 0, 0) : 0;
    // In a new SpringBoard, the first call gives nil on a device. The program makes
    // its own when a banner arrives, where nil does no harm.
    r_msg2_main(r_class("AXSettings"), "sharedInstance", 0, 0, 0, 0);
    return r_is_objc_ptr(banners);
}

static NSString *md_switch(bool on)
{
    return on ? @"YES" : @"NO";
}

// Which glass shows when: each one where those before it don't. "home" is the
// icon manager, and "pane" a view, which knows the system's mode.
static void md_add_conditions(NSMutableDictionary *settings, MavericksDockOptions options, bool looks)
{
    NSString *const never = @"FALSEPREDICATE", *const always = @"TRUEPREDICATE";
    NSString *glassy = options.classic || !options.glassy ? never
        : options.glassOnly ? (looks ? @"home.iconImageAppearance.hasGlass==1" : never) : always;
    NSString *dark = options.classic || !options.dark ? never
        : options.followsIcons && looks ? @"home.iconImageAppearance.dark==1"
        : options.followsIcons || options.followsMode ? @"pane.traitCollection.userInterfaceStyle==2" : always;
    if (glassy == always) dark = never;
    bool pale = !options.classic && glassy != always && dark != always;
    settings[@"classic"] = md_switch(options.classic);
    settings[@"glassy"] = md_switch(glassy != never);
    settings[@"tinted"] = md_switch(glassy != never && looks);
    settings[@"dark"] = md_switch(dark != never);
    settings[@"pale"] = md_switch(pale);
    settings[@"glassyIf"] = glassy;
    settings[@"darkIf"] = [NSString stringWithFormat:@"!(%@)&&%@", glassy, dark];
    settings[@"paleIf"] = [NSString stringWithFormat:@"!(%@)&&!(%@)", glassy, dark];
}

bool mavericks_dock_remove_in_session(void)
{
    return home_screens_run_off(kMDKey);
}

bool mavericks_dock_is_installed_in_session(void)
{
    return home_screens_has_stored(kMDKey);
}

bool mavericks_dock_update_in_session(void)
{
    return home_screens_run_off("dev.benjweaver.mavericksdock.update");
}

bool mavericks_dock_install_in_session(MavericksDockOptions options)
{
    if (!mavericks_dock_remove_in_session()) {
        log_user("[MAVERICKS] The earlier shelf could not be taken out. Respring and try again.\n");
        return false;
    }
    if (!MD_HAS("SBIconView", "_iconImageView", "icon") || !MD_HAS("SBIcon", "isApplicationIcon") ||
        !MD_HAS("UIView", "registerForTraitChanges:withTarget:action:")) {
        log_user("[MAVERICKS] This iOS version has a Dock that Cyanide doesn't know. Nothing was changed.\n");
        return false;
    }
    HomeScreen screens[2] = { 0 };
    int count = home_screens_find(screens);
    uint64_t icons[2] = { 0 };
    if (count > 1 && !md_find_dock(screens[1], &icons[1])) count = 1;
    if (!count || !md_find_dock(screens[0], &icons[0])) {
        log_user("[MAVERICKS] This Home Screen has no Dock that can hold the shelf. Nothing was changed.\n");
        return false;
    }

    const bool floats = screens[0].dock != 0, classic = options.classic;
    const char *dock = floats ? "SBFloatingDockView" : "SBDockView";
    bool edges = home_screens_has(dock, "dockEdge");
    // With Liquid Glass, the icon lists are in a view that groups their glass.
    bool group = floats && r_msg2_main(icons[0], "superview", 0, 0, 0, 0) !=
                               r_msg2_main(screens[0].dock, "mainPlatterView", 0, 0, 0, 0);
    bool looks = MD_HAS("SBHIconManager", "iconImageAppearance") && r_class("SBSUITraitHomeScreenIconStyle");
    if (looks) {
        uint64_t look = r_msg2_main(screens[0].manager, "iconImageAppearance", 0, 0, 0, 0);
        static const char *const needed[] = { "isDark", "hasGlass", "hasTintColor", "tintColor" };
        looks = r_is_objc_ptr(look);
        for (int i = 0; looks && i < 4; i++) looks = r_responds_main(look, needed[i]);
    }
    bool portals = MD_HAS("_UIPortalView", "initWithSourceView:");
    bool mirror = options.reflections && portals;
    const char *place = floats ? "SBIconLocationFloatingDock" : "SBIconLocationDock";
    bool names = options.labels &&
        MD_HAS("SBIconListView", "setIconViewConfigurationOptions:", "iconViewConfigurationOptions");
    bool font = options.font;
    for (int i = 0; i < count; i++) {
        names = names && md_has_labels(screens[i].manager, place);
        font = font && md_keeps_fonts(screens[i].manager);
    }
    bool lamps = options.lights && MD_HAS("SBApplicationIcon", "application") && MD_HAS("SBApplication", "processState") &&
        MD_HAS("SBApplicationProcessState", "isRunning");
    bool bounce = options.bounce && md_has_banners() && MD_HAS("SBApplicationIcon", "applicationBundleID") &&
        MD_HAS("SBIconView", "isEditing", "isDragging", "isShowingContextMenu");

    uint64_t pool = r_msg2(r_class("NSMutableArray"), "new", 0, 0, 0, 0);
    uint64_t data = r_msg2(r_class("NSMutableData"), "dataWithLength:", kRPMemorySize, 0, 0, 0);
    uint64_t memory = r_is_objc_ptr(data) ? r_msg2(data, "mutableBytes", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(pool) || !memory) return false;

    NSMutableDictionary<NSString *, NSString *> *settings = [@{
        @"float": md_switch(floats),
        @"second": md_switch(count > 1),
        @"group": md_switch(group),
        @"edges": md_switch(edges),
        @"plate": md_switch(floats && MD_HAS("UIView", "_background", "_setBackground:")),
        @"matte": md_switch(floats && home_screens_has("SBFloatingDockPlatterView", "backgroundView")),
        @"shade": md_switch(floats && home_screens_has("SBFloatingDockPlatterView", "shadowView")),
        @"spare": md_switch(floats && MD_HAS("SBFloatingDockView", "accessoryIconView", "isAccessoryIconViewVisible")),
        @"styles": md_switch(looks),
        @"mirror": md_switch(mirror),
        @"names": md_switch(names),
        @"font": md_switch(font),
        @"lamps": md_switch(lamps),
        @"bounce": md_switch(bounce),
        // The proportions of the original.
        @"above": classic ? @"0.41" : @"0.49",
        @"height": classic ? @"0.76" : @"0.83",
        @"rim": classic ? @"2" : @"3",
        @"art": classic ? @"50" : @"56",
        @"side": edges ? @"edge==2||edge==8" : @"dock.bounds.#size.height>dock.bounds.#size.width",
        @"toTheLeft": edges ? @"edge==2" : @"FALSEPREDICATE",
        // A floating Dock is as wide as its shelf. The other one is as wide as the screen.
        @"bottom": floats ? @"shelf.bounds.#size.height" : @"(dock.bounds.#size.height-shelf.frame.origin.y)",
        @"left": floats ? @"0" : @"0-shelf.frame.origin.x",
        @"width": floats ? @"shelf.bounds.#size.width" : @"dock.bounds.#size.width",
        @"inset": floats || classic ? @"0" :
            @"max({0,min({8,(dock.bounds.#size.width-(icons.@max.layer.position.x-icons.@min.layer.position.x+row.bounds.#size.width))/2-12})})",
        @"place": @(place),
    } mutableCopy];
    md_add_conditions(settings, options, looks);
    // White names can't be read on the pale shelf, so a dark copy covers them.
    bool ink = names && portals && [settings[@"pale"] isEqualToString:@"YES"];
    settings[@"ink"] = md_switch(ink);
    settings[@"strips"] = md_switch(ink || mirror);

    RemoteProgram *compiler = [[RemoteProgram alloc] initWithPool:pool memory:memory];
    [compiler addObject:pool named:@"pool"];
    [compiler addObject:data named:@"memory"];
    for (int i = 0; i < count; i++) {
        [compiler addObject:screens[i].root named:[NSString stringWithFormat:@"root%d", i + 1]];
        [compiler addObject:screens[i].manager named:[NSString stringWithFormat:@"manager%d", i + 1]];
        if (floats) [compiler addObject:screens[i].dock named:[NSString stringWithFormat:@"float%d", i + 1]];
    }
    static const struct { const char *name; MDStyle style; } glasses[] = {
        { "classic", MDStyleClassic }, { "pale", MDStyleMavericks }, { "dark", MDStyleDarkMavericks }, { "glassy", MDStyleGlassy },
    };
    for (size_t i = 0; i < sizeof(glasses) / sizeof(glasses[0]); i++) {
        if (![settings[@(glasses[i].name)] isEqualToString:@"YES"]) continue;
        md_add_image(compiler, md_shelf(glasses[i].style, false), [NSString stringWithFormat:@"%sArt", glasses[i].name]);
        md_add_image(compiler, md_panel(glasses[i].style, false), [NSString stringWithFormat:@"%sSideArt", glasses[i].name]);
    }
    if ([settings[@"tinted"] isEqualToString:@"YES"]) {
        md_add_image(compiler, md_shelf(MDStyleGlassy, true), @"tintArt");
        md_add_image(compiler, md_panel(MDStyleGlassy, true), @"tintSideArt");
    }
    if (mirror) md_add_image(compiler, md_fade(classic ? .24 : .32), @"fadeArt");

    NSMutableString *program = [kMavericksDockShared mutableCopy];
    for (int i = 0; i < count; i++) {
        [program appendString:[kMavericksDockPart stringByReplacingOccurrencesOfString:@"~" withString:@(i + 1).stringValue]];
    }
    [program appendString:kMavericksDockEnd];
    bool ok = [compiler install:program settings:settings];
    // The pool is in itself, so it stays until its program empties it. After a
    // failure, it is emptied here, once SpringBoard has let go of the program.
    if (!ok && mavericks_dock_remove_in_session()) r_msg2_main(pool, "removeAllObjects", 0, 0, 0, 0);
    r_release(pool);
    if (!ok) {
        log_user("[MAVERICKS] The shelf could not be stored: %s.\n", compiler.problem.UTF8String);
        return false;
    }
    if (options.reflections && !mirror) log_user("[MAVERICKS] This iOS version can't show the shelf's reflections.\n");
    if (options.labels && !names) log_user("[MAVERICKS] This iOS version can't show the Dock's app labels.\n");
    if (options.font && !font) log_user("[MAVERICKS] This iOS version can't change the font of the app labels.\n");
    if (options.bounce && !bounce) log_user("[MAVERICKS] This iOS version can't tell which app shows a banner.\n");
    if (options.lights && !lamps) log_user("[MAVERICKS] This iOS version can't tell which apps are running.\n");
    log_user("[MAVERICKS] The shelf is on. Cyanide can be closed.\n");
    return true;
}
