//
//  mavericks_dock.m
//  The static shelf of Mavericks Dock by Ben Weaver, drawn over RemoteCall.
//
//  The original draws in SpringBoard and hooks the dock's layout. Neither is
//  possible here, so Cyanide draws the glass itself and sends SpringBoard the
//  finished picture. The reflections are one flipped portal of the icon list:
//  the render server keeps it current when icons move, so nothing has to run
//  in SpringBoard afterwards. The app names are SpringBoard's own labels,
//  switched on for the Dock. Running lights and bounces need hooks and are left
//  out.
//

#import "mavericks_dock.h"
#import "mavericks_dock_glass.h"
#import "remote_objc.h"
#import "sb_walk.h"
#import "../LogTextView.h"
#import "../TaskRop/RemoteCall.h"
#import <UIKit/UIKit.h>

static const uint64_t kMDShelfTag = 0x4D41564B;        // "MAVK"
static const uint64_t kMDReflectionTag = 0x4D41564C;
static const uint64_t kMDLabelsTag = 0x4D41564D;       // on the glass whose labels are on
static const uint64_t kMDInkTag = 0x4D41564E;
enum { kMDMaxIcons = 16, kMDMaxImageBytes = 1 << 20, kMDWriteChunk = 0x4000 };

#pragma mark - Remote helpers

static bool md_get_rect(uint64_t view, const char *selector, CGRect *out)
{
    return r_msg2_main_struct_ret(view, selector, out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0) && r_last_main_ok();
}

static bool md_frame_is(uint64_t view, CGRect frame, CGRect *now)
{
    *now = CGRectNull;
    return md_get_rect(view, "frame", now) &&
           fabs(now->origin.x - frame.origin.x) < .5 && fabs(now->origin.y - frame.origin.y) < .5 &&
           fabs(now->size.width - frame.size.width) < .5 && fabs(now->size.height - frame.size.height) < .5;
}

// iOS 27 ignores many new sizes while Cyanide holds SpringBoard's main thread,
// and reports success (see ds_size_catcher_verified). On an iPhone 14 Pro Max
// with 27.0.1 the shelf stayed 0x0, also when it was sent again at once. So the
// frame is read back, and the main run loop gets a turn before the next try.
static bool md_set_frame(uint64_t view, CGRect frame)
{
    static const struct { const char *name; unsigned before, after; bool byCenter; } ways[] = {
        { "at once", 0, 0, false },
        { "after a pause", 250, 0, false },
        { "in the run loop", 0, 250, false },
        { "by its center", 250, 0, true },
        { "after a long pause", 1500, 0, false },
    };
    CGRect now = CGRectNull;
    for (size_t i = 0; i < sizeof(ways) / sizeof(ways[0]); i++) {
        if (remote_call_duo_session_lost(NULL)) return false;
        if (ways[i].before) remote_call_run_main_loop(ways[i].before);
        if (ways[i].after) {
            r_msg2_main_raw_async(view, "setFrame:", &frame, sizeof(frame), NULL, 0, NULL, 0, NULL, 0);
            remote_call_run_main_loop(ways[i].after);
        } else if (ways[i].byCenter) {
            CGRect size = { CGPointZero, frame.size };
            CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
            r_msg2_main_raw(view, "setBounds:", &size, sizeof(size), NULL, 0, NULL, 0, NULL, 0);
            r_msg2_main_raw(view, "setCenter:", &center, sizeof(center), NULL, 0, NULL, 0, NULL, 0);
        } else {
            r_msg2_main_raw(view, "setFrame:", &frame, sizeof(frame), NULL, 0, NULL, 0, NULL, 0);
        }
        bool taken = md_frame_is(view, frame, &now);
        printf("[MAVERICKS] frame %s %s: %s\n", NSStringFromCGRect(frame).UTF8String, ways[i].name,
               taken ? "taken" : NSStringFromCGRect(now).UTF8String);
        if (taken) return true;
    }
    return false;
}

// view's bounds in the coordinates of target.
static bool md_rect_in_view(uint64_t view, uint64_t target, CGRect *out)
{
    CGRect bounds = CGRectZero;
    if (!md_get_rect(view, "bounds", &bounds)) return false;
    return r_msg2_main_struct_ret(view, "convertRect:toView:", out, sizeof(*out),
                                  &bounds, sizeof(bounds), &target, sizeof(target),
                                  NULL, 0, NULL, 0) && r_last_main_ok();
}

// Owned by the caller, like everything with "new" below.
static uint64_t md_new_view(const char *className, CGRect frame)
{
    uint64_t view = r_msg2_main(r_class(className), "new", 0, 0, 0, 0);
    if (!r_last_main_ok() || !r_is_objc_ptr(view)) return 0;
    if (md_set_frame(view, frame)) return view;
    r_msg2_main(view, "release", 0, 0, 0, 0);
    return 0;
}

static void md_release(uint64_t object)
{
    if (r_is_objc_ptr(object)) r_msg2_main(object, "release", 0, 0, 0, 0);
}

// A live copy of source. It gets its source when it is made: on an iPhone 14 Pro
// Max with 27.0.1, setSourceView: before the portal was on screen left it empty.
static uint64_t md_new_portal(uint64_t source, CGRect frame)
{
    uint64_t portal = r_msg2_main(r_class("_UIPortalView"), "alloc", 0, 0, 0, 0);
    if (!r_last_main_ok() || !r_is_objc_ptr(portal)) return 0;
    if (r_responds_main(portal, "initWithSourceView:")) {
        portal = r_msg2_main(portal, "initWithSourceView:", source, 0, 0, 0);
        if (!r_last_main_ok() || !r_is_objc_ptr(portal)) return 0;
        if (md_set_frame(portal, frame)) return portal;
    }
    md_release(portal);
    return 0;
}

// The picture travels as a PNG: a few kilobytes instead of a full bitmap.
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
    md_release(data);
    return r_is_objc_ptr(picture) ? picture : 0;
}

// Takes over picture.
static uint64_t md_new_image_view(uint64_t picture, CGRect frame)
{
    if (!picture) return 0;
    uint64_t view = md_new_view("UIImageView", frame);
    if (view) {
        r_msg2_main(view, "setImage:", picture, 0, 0, 0);
        if (!r_last_main_ok()) {
            md_release(view);
            view = 0;
        }
    }
    md_release(picture);
    return view;
}

#pragma mark - Drawing, in Cyanide

static UIImage *md_draw(CGSize size, void (^draw)(CGContextRef context))
{
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { draw(context.CGContext); }];
}

static UIImage *md_fade_image(CGFloat height, CGFloat strength)
{
    return md_draw(CGSizeMake(1, height), ^(CGContextRef context) {
        const CGFloat colors[] = { 0, 0, 0, strength, 0, 0, 0, 0 };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef fade = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
        CGContextDrawLinearGradient(context, fade, CGPointZero, CGPointMake(0, height), 0);
        CGGradientRelease(fade);
        CGColorSpaceRelease(space);
    });
}

#pragma mark - Labels

// In the options that a list of icons gives its icon views.
static const uint64_t kMDNoLabelArea = 1 << 1;

static uint64_t md_follow(uint64_t object, const char *const *path, int count)
{
    for (int i = 0; i < count; i++) {
        if (!r_is_objc_ptr(object) || !r_responds_main(object, path[i])) return 0;
        object = r_msg2_main(object, path[i], 0, 0, 0, 0);
        if (!r_last_main_ok()) return 0;
    }
    return r_is_objc_ptr(object) ? object : 0;
}

// SpringBoard's layout for a kind of place that shows icons.
static uint64_t md_layout(uint64_t provider, const char *place)
{
    uint64_t name = r_nsstr_retained(place);
    if (!name) return 0;
    uint64_t layout = r_msg2_main(provider, "layoutForIconLocation:", name, 0, 0, 0);
    r_release(name);
    return r_last_main_ok() && r_is_objc_ptr(layout) ? layout : 0;
}

static uint64_t md_layout_provider(void)
{
    const char *const path[] = { "sharedInstance", "iconManager", "listLayoutProvider" };
    uint64_t provider = md_follow(r_class("SBIconController"), path, 3);
    return provider && r_responds_main(provider, "layoutForIconLocation:") ? provider : 0;
}

// Every icon draws its label again when the text size changes, on all pages.
static void md_redraw_labels(void)
{
    const char *const path[] = { "sharedApplication" };
    uint64_t app = md_follow(r_class("UIApplication"), path, 1);
    uint64_t center = r_msg2(r_class("NSNotificationCenter"), "defaultCenter", 0, 0, 0, 0);
    uint64_t name = r_nsstr_retained("UIContentSizeCategoryDidChangeNotification");
    if (app && r_is_objc_ptr(center) && name) {
        r_msg2_main(center, "postNotificationName:object:", name, app, 0, 0);
    }
    r_release(name);
}

typedef enum { MDLabelsFailed, MDLabelsUnchanged, MDLabelsChanged } MDLabels;

// The names under the Dock's icons. They belong to the icon views, so they move
// with them. Unchanged when something else has already switched them on.
static MDLabels md_set_dock_labels(uint64_t provider, uint64_t icons, bool on)
{
    const char *const path[] = { "layoutConfiguration" };
    uint64_t setup = provider ? md_follow(md_layout(provider, "SBIconLocationDock"), path, 1) : 0;
    if (!setup || !r_responds_main(setup, "setShowsLabels:") ||
        !r_responds_main(icons, "setIconViewConfigurationOptions:")) return MDLabelsFailed;
    uint64_t options = r_msg2_main(icons, "iconViewConfigurationOptions", 0, 0, 0, 0);
    if (!r_last_main_ok()) return MDLabelsFailed;
    if (on == !(options & kMDNoLabelArea)) return MDLabelsUnchanged;
    r_msg2_main(setup, "setShowsLabels:", on, 0, 0, 0);
    if (!r_last_main_ok()) return MDLabelsFailed;
    r_msg2_main(icons, "setIconViewConfigurationOptions:",
                on ? options & ~kMDNoLabelArea : options | kMDNoLabelArea, 0, 0, 0);
    return r_last_main_ok() ? MDLabelsChanged : MDLabelsFailed;
}

// The label fonts a layout has made so far, by text size.
static uint64_t md_label_fonts(uint64_t layout)
{
    uint64_t fonts = layout ? r_ivar_value(layout, "_labelFonts") : 0;
    return r_is_objc_ptr(fonts) && r_responds_main(fonts, "addEntriesFromDictionary:") ? fonts : 0;
}

static const char *const kMDFont = "HelveticaNeue-Bold";
static const char *const kMDEmptyFont = "NotoSansKannada-Bold";

static uint64_t md_new_dictionary(int count, const char *const *keys, const uint64_t *values)
{
    uint64_t dictionary = r_msg2(r_class("NSMutableDictionary"), "new", 0, 0, 0, 0);
    for (int i = 0; r_is_objc_ptr(dictionary) && i < count; i++) {
        uint64_t key = r_nsstr_retained(keys[i]);
        if (key && r_is_objc_ptr(values[i])) r_msg2(dictionary, "setObject:forKey:", values[i], key, 0, 0);
        r_release(key);
    }
    return r_is_objc_ptr(dictionary) ? dictionary : 0;
}

static uint64_t md_font(int count, const char *const *keys, const uint64_t *values, double size)
{
    uint64_t attributes = md_new_dictionary(count, keys, values);
    uint64_t descriptor = attributes ? r_msg2(r_class("UIFontDescriptor"), "fontDescriptorWithFontAttributes:",
                                              attributes, 0, 0, 0) : 0;
    uint64_t font = r_is_objc_ptr(descriptor)
        ? r_msg2_main_raw(r_class("UIFont"), "fontWithDescriptor:size:", &descriptor, sizeof(descriptor),
                          &size, sizeof(size), NULL, 0, NULL, 0) : 0;
    r_release(attributes);
    return r_is_objc_ptr(font) ? font : 0;
}

static bool md_font_is(uint64_t font, const char *name)
{
    char now[64] = "";
    if (r_is_objc_ptr(font)) r_read_nsstring(r_msg2(font, "fontName", 0, 0, 0, 0), now, sizeof(now));
    return !strcmp(now, name);
}

// Helvetica Neue Bold. SpringBoard centers a label's shadow as if the font had
// even margins for tall scripts, and this one's put the shadow 3 points too high.
// Noto Sans Kannada has even ones. So this is that font without any characters,
// and all of them come from Helvetica Neue, its fallback.
static uint64_t md_label_font(double size)
{
    static const char *const keys[] = {
        "NSFontNameAttribute", "NSCTFontCascadeListAttribute", "NSCTFontCharacterSetAttribute",
    };
    uint64_t name = r_nsstr_retained(kMDFont), emptyName = r_nsstr_retained(kMDEmptyFont), none = r_nsstr_retained("");
    uint64_t real = md_font(1, keys, &name, size), font = 0;
    if (real) {
        uint64_t descriptor = r_msg2(real, "fontDescriptor", 0, 0, 0, 0);
        const uint64_t values[] = {
            emptyName, r_msg2(r_class("NSArray"), "arrayWithObject:", descriptor, 0, 0, 0),
            r_msg2(r_class("NSCharacterSet"), "characterSetWithCharactersInString:", none, 0, 0, 0),
        };
        font = md_font(3, keys, values, size);
    }
    r_release(name);
    r_release(emptyName);
    r_release(none);
    return md_font_is(font, kMDEmptyFont) ? font : real;
}

// That font in the size of stock, for both keys. Owned by the caller.
static uint64_t md_new_font_entries(uint64_t stock, const uint64_t keys[2])
{
    double size = 0;
    if (!r_msg2_main_struct_ret(stock, "pointSize", &size, sizeof(size), NULL, 0, NULL, 0, NULL, 0, NULL, 0) ||
        !r_last_main_ok() || !(size > 0)) return 0;
    uint64_t font = md_label_font(size);
    uint64_t entries = font ? r_msg2(r_class("NSMutableDictionary"), "new", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(entries)) return 0;
    for (int i = 0; i < 2; i++) r_msg2(entries, "setObject:forKey:", font, keys[i], 0, 0);
    return entries;
}

// The iOS 6 font for the names of all icons, or their own font back. A layout
// keeps its label font and only makes one when it has none, so a font put there
// is also used for icons and pages that SpringBoard loads later.
static MDLabels md_set_icon_font(uint64_t provider, bool on)
{
    static const char *const places[] = {
        "SBIconLocationDock", "SBIconLocationRoot", "SBIconLocationRootWithWidgets", "SBIconLocationFolder",
        "SBIconLocationFloatingDock", "SBIconLocationFloatingDockSuggestions", "SBIconLocationTodayView",
        "SBIconLocationStackConfiguration", "SBIconLocationAppLibrary", "SBIconLocationAppLibraryOverlay",
        "SBIconLocationAppLibrarySearch", "SBIconLocationAppLibraryCategoryPod",
        "SBIconLocationAppLibraryCategoryPodAdditionalItems", "SBIconLocationAppLibraryCategoryPodRecents",
        "SBIconLocationAppLibraryCategoryPodSuggestions", "SBIconLocationAppLibraryCategoryPodExpanded",
    };
    enum { kPlaces = sizeof(places) / sizeof(places[0]) };
    const char *const path[] = { "sharedApplication", "preferredContentSizeCategory" };
    uint64_t size = md_follow(r_class("UIApplication"), path, 2);
    uint64_t dock = provider ? md_layout(provider, places[0]) : 0, dockFonts = md_label_fonts(dock);
    if (!size || !dockFonts || !r_responds_main(dock, "labelFontForContentSizeCategory:options:")) return MDLabelsFailed;

    // The second one is for Bold Text in Accessibility.
    uint64_t keys[2] = { 0, 0 };
    for (int i = 0; i < 2; i++) {
        uint64_t end = r_nsstr_retained(i ? ":1" : ":0");
        uint64_t key = end ? r_msg2(size, "stringByAppendingString:", end, 0, 0, 0) : 0;
        if (r_is_objc_ptr(key)) keys[i] = r_msg2(key, "retain", 0, 0, 0, 0);
        r_release(end);
    }
    bool ok = keys[0] && keys[1];
    if (ok && !on) {
        uint64_t font = r_msg2_main(dockFonts, "objectForKey:", keys[0], 0, 0, 0);
        if (!md_font_is(font, kMDFont) && !md_font_is(font, kMDEmptyFont)) {
            r_release(keys[0]);
            r_release(keys[1]);
            return MDLabelsUnchanged;
        }
    }
    struct { uint64_t stock, entries; } made[4] = {{ 0 }};      // most places share one size
    int count = 0;
    for (int i = 0; ok && i < kPlaces; i++) {
        uint64_t layout = i ? md_layout(provider, places[i]) : dock;
        uint64_t fonts = i ? md_label_fonts(layout) : dockFonts;
        if (!fonts) continue;
        if (!on) {
            r_msg2_main(fonts, "removeAllObjects", 0, 0, 0, 0);
            ok = r_last_main_ok();
            continue;
        }
        uint64_t stock = r_msg2_main(layout, "labelFontForContentSizeCategory:options:", size, 0, 0, 0);
        int known = 0;
        while (known < count && made[known].stock != stock) known++;
        if (known == count) {
            if (count == 4 || !r_is_objc_ptr(stock)) continue;
            uint64_t entries = md_new_font_entries(stock, keys);
            if (!entries) { ok = false; break; }
            made[count].stock = stock;
            made[count++].entries = entries;
        }
        r_msg2_main(fonts, "addEntriesFromDictionary:", made[known].entries, 0, 0, 0);
        ok = r_last_main_ok();
    }
    for (int i = 0; i < count; i++) r_release(made[i].entries);
    r_release(keys[0]);
    r_release(keys[1]);
    return ok ? MDLabelsChanged : MDLabelsFailed;
}

#pragma mark - Shelf

// The row the icon pictures make in dock, without their badges.
static bool md_icon_row(uint64_t dock, uint64_t icons, CGRect *out)
{
    uint64_t list[kMDMaxIcons];
    int count = sb_collect_views_main(icons, r_class("SBIconView"), list, kMDMaxIcons);
    CGRect row = CGRectNull;
    for (int i = 0; i < count; i++) {
        uint64_t image = r_responds_main(list[i], "_iconImageView")
            ? r_msg2_main(list[i], "_iconImageView", 0, 0, 0, 0) : 0;
        CGRect rect = CGRectZero;
        if (md_rect_in_view(r_is_objc_ptr(image) ? image : list[i], dock, &rect)) row = CGRectUnion(row, rect);
    }
    *out = row;
    return !CGRectIsEmpty(row);
}

// Best effort: without it the shelf is still complete. strip and list, the
// frame of the icon list, are in the coordinates of dock; strip starts at the
// base of the icons.
static bool md_add_reflections(uint64_t dock, uint64_t icons, CGRect list, CGRect strip, CGFloat strength)
{
    CGSize size = strip.size;
    uint64_t clip = md_new_view("UIView", strip);
    uint64_t fade = clip ? md_new_image_view(md_new_image(md_fade_image(size.height, strength)),
                                             CGRectMake(0, 0, size.width, size.height)) : 0;
    // Its bounds match the source, and it is turned over at the icons' base.
    CGRect turned = CGRectMake(CGRectGetMinX(list) - CGRectGetMinX(strip),
                               CGRectGetMinY(strip) - CGRectGetMaxY(list), list.size.width, list.size.height);
    uint64_t portal = fade ? md_new_portal(icons, turned) : 0;
    bool ok = portal != 0;
    if (ok) {
        CGAffineTransform flip = CGAffineTransformMakeScale(1, -1);
        r_msg2_main(clip, "setTag:", kMDReflectionTag, 0, 0, 0);
        r_msg2_main(clip, "setUserInteractionEnabled:", 0, 0, 0, 0);
        r_msg2_main(clip, "setAccessibilityElementsHidden:", 1, 0, 0, 0);
        r_msg2_main(clip, "setClipsToBounds:", 1, 0, 0, 0);
        r_msg2_main(clip, "setMaskView:", fade, 0, 0, 0);
        r_msg2_main_raw(portal, "setTransform:", &flip, sizeof(flip), NULL, 0, NULL, 0, NULL, 0);
        r_msg2_main(clip, "addSubview:", portal, 0, 0, 0);
        // In front of the icons: a portal that comes before its source in the
        // drawing order stays empty. It starts below them, so it covers none.
        r_msg2_main(dock, "addSubview:", clip, 0, 0, 0);
        ok = r_last_main_ok();
    }
    md_release(portal);
    md_release(fade);
    md_release(clip);
    return ok;
}

// Leaves the bright parts of what it is applied to, in black.
static uint64_t md_dark_filters(void)
{
    // Rows: red, green, blue, and alpha, which becomes alpha + red - 1.
    const float matrix[20] = { [15] = 1, [18] = 1, [19] = -1 };
    uint64_t bytes = r_dlsym_call(R_TIMEOUT, "malloc", sizeof(matrix), 0, 0, 0, 0, 0, 0, 0);
    uint64_t type = r_alloc_str("{CAColorMatrix=ffffffffffffffffffff}");
    uint64_t value = 0, filters = 0;
    if (bytes && type && remote_write(bytes, matrix, sizeof(matrix))) {
        value = r_msg2(r_class("NSValue"), "valueWithBytes:objCType:", bytes, type, 0, 0);
    }
    if (bytes) r_free(bytes);
    if (type) r_free(type);
    uint64_t name = r_nsstr_retained("colorMatrix"), key = r_nsstr_retained("inputColorMatrix");
    uint64_t filter = name && key && r_is_objc_ptr(value) ? r_msg2(r_class("CAFilter"), "filterWithType:", name, 0, 0, 0) : 0;
    if (r_is_objc_ptr(filter)) {
        r_msg2(filter, "setValue:forKey:", value, key, 0, 0);
        filters = r_msg2(r_class("NSArray"), "arrayWithObject:", filter, 0, 0, 0);
    }
    r_release(name);
    r_release(key);
    return r_is_objc_ptr(filters) ? filters : 0;
}

// SpringBoard's labels are white with a dark shadow, which can't be read on the
// pale shelf. This covers the ones in strip with a dark copy that follows them.
static uint64_t md_new_dark_labels(uint64_t dock, uint64_t icons, CGRect list, CGRect strip)
{
    uint64_t filters = md_dark_filters();
    uint64_t ink = filters ? md_new_view("UIView", strip) : 0;
    uint64_t portal = ink ? md_new_portal(icons, CGRectOffset(list, -strip.origin.x, -strip.origin.y)) : 0;
    bool ok = portal != 0;
    if (ok) {
        r_msg2_main(ink, "setTag:", kMDInkTag, 0, 0, 0);
        r_msg2_main(ink, "setUserInteractionEnabled:", 0, 0, 0, 0);
        r_msg2_main(ink, "setAccessibilityElementsHidden:", 1, 0, 0, 0);
        r_msg2_main(ink, "setClipsToBounds:", 1, 0, 0, 0);
        r_msg2_main(r_msg2_main(ink, "layer", 0, 0, 0, 0), "setFilters:", filters, 0, 0, 0);
        ok = r_last_main_ok();
        r_msg2_main(ink, "addSubview:", portal, 0, 0, 0);
    }
    if (ok) {
        // In front of the icons, like the reflections.
        r_msg2_main(dock, "addSubview:", ink, 0, 0, 0);
        ok = r_last_main_ok();
    }
    md_release(portal);
    if (ok) return ink;
    md_release(ink);
    return 0;
}

#pragma mark - Following the icons and the system

enum { kMDMaxGlasses = 3 };

// Conditions for NSPredicate. "home" is the Home Screen's icon manager, and
// "glass" is one of the shelf's pictures, which knows the system's mode.
static NSString *const kMDGlassIcons = @"home.iconImageAppearance.hasGlass == 1";
static NSString *const kMDTintedIcons = @"home.iconImageAppearance.hasTintColor == 1";
static NSString *const kMDDarkIcons = @"home.iconImageAppearance.dark == 1";
static NSString *const kMDDarkMode = @"glass.traitCollection.userInterfaceStyle == 2";

// The glasses the shelf can have, and when each one shows: where those before it
// don't. The last one has no condition of its own.
static int md_glasses(MavericksDockOptions options, MDStyle styles[kMDMaxGlasses], NSString *__strong conditions[kMDMaxGlasses])
{
    NSString *const never = @"FALSEPREDICATE", *const always = @"TRUEPREDICATE";
    NSString *glassy = !options.glassy ? never : options.glassOnly ? kMDGlassIcons : always;
    NSString *dark = !options.dark ? never : options.followsIcons ? kMDDarkIcons : options.followsMode ? kMDDarkMode : always;
    if (options.classic) {
        styles[0] = MDStyleClassic;
        conditions[0] = always;
        return 1;
    }
    const MDStyle candidates[] = { MDStyleGlassy, MDStyleDarkMavericks, MDStyleMavericks };
    NSString *const wanted[] = { glassy, dark, always };
    NSString *before = always;
    int count = 0;
    for (int i = 0; i < kMDMaxGlasses; i++) {
        if (wanted[i] == never) continue;
        styles[count] = candidates[i];
        conditions[count++] = [NSString stringWithFormat:@"%@ AND %@", before, wanted[i]];
        if (wanted[i] == always) break;
        before = [NSString stringWithFormat:@"%@ AND NOT %@", before, wanted[i]];
    }
    return count;
}

// A call to run later, with its target. arg is its only argument, or the first.
static uint64_t md_new_call(uint64_t target, const char *selector, uint64_t arg)
{
    uint64_t call = r_is_objc_ptr(target) ? r_invocation_retained(target, selector, &arg, sizeof(arg)) : 0;
    if (r_is_objc_ptr(call)) r_msg2(call, "setTarget:", target, 0, 0, 0);
    return r_is_objc_ptr(call) ? call : 0;
}

// Adds call to list, which owns it and its arguments from now on.
static bool md_hand_over(uint64_t list, uint64_t call)
{
    if (!call) return false;
    r_msg2(call, "retainArguments", 0, 0, 0, 0);
    r_msg2(list, "addObject:", call, 0, 0, 0);
    bool ok = r_last_call_ok();
    r_release(call);
    return ok;
}

// Adds both to list, with the answer of ask as the argument of use. Takes over
// both. answer is the memory it goes through, with the number 2 behind it.
static bool md_add_pair(uint64_t list, uint64_t answer, uint64_t ask, uint64_t use)
{
    uint64_t read = md_new_call(ask, "getReturnValue:", answer);
    uint64_t pass = md_new_call(use, "setArgument:atIndex:", answer);
    if (pass) r_msg2(pass, "setArgument:atIndex:", answer + sizeof(uint64_t), 3, 0, 0);
    const uint64_t calls[] = { ask, read, pass, use };
    bool ok = true;
    for (int i = 0; i < 4; i++) ok = md_hand_over(list, calls[i]) && ok;
    return ok;
}

static bool md_set_known(uint64_t known, const char *name, uint64_t object)
{
    uint64_t key = r_is_objc_ptr(object) ? r_nsstr_retained(name) : 0;
    if (!key) return false;
    r_msg2(known, "setObject:forKey:", object, key, 0, 0);
    bool ok = r_last_call_ok();
    r_release(key);
    return ok;
}

// Shows each view on its condition only, from now on and with nothing of Cyanide
// left running: UIKit runs a list of prepared calls whenever the system's mode or
// the style of the icons changes. They go with the shelf. tint, if any, takes the
// color of the icons.
static bool md_follow_changes(uint64_t shelf, int count, const uint64_t views[], NSString *const conditions[], uint64_t tint)
{
    const char *const path[] = { "sharedInstance", "iconManager", "iconImageAppearance" };
    uint64_t manager = md_follow(r_class("SBIconController"), path, 2);
    uint64_t look = md_follow(r_class("SBIconController"), path, 3);
    uint64_t traitClasses[] = { r_class("UITraitUserInterfaceStyle"), r_class("SBSUITraitHomeScreenIconStyle") };
    // The conditions read these, and one that isn't there would be an exception.
    if (!look || !r_responds_main(look, "isDark") || !r_responds_main(look, "hasGlass") ||
        !r_responds_main(look, "hasTintColor") || !r_responds_main(look, "tintColor") ||
        !r_is_objc_ptr(traitClasses[0]) || !r_is_objc_ptr(traitClasses[1]) ||
        !r_responds_main(shelf, "registerForTraitChanges:withTarget:action:")) return false;

    uint64_t known = r_msg2(r_class("NSMutableDictionary"), "new", 0, 0, 0, 0);
    uint64_t list = r_msg2(r_class("NSMutableArray"), "new", 0, 0, 0, 0);
    uint64_t traits = r_msg2(r_class("NSMutableArray"), "new", 0, 0, 0, 0);
    // The answer to a condition, the place it goes in setHidden:, and zeros.
    const uint64_t words[] = { 0, 2, 0 };
    uint64_t room = r_msg2(r_class("NSMutableData"), "alloc", 0, 0, 0, 0);
    if (r_is_objc_ptr(room)) room = r_msg2(room, "initWithLength:", sizeof(words), 0, 0, 0);
    uint64_t answer = r_is_objc_ptr(room) ? r_msg2(room, "mutableBytes", 0, 0, 0, 0) : 0;
    bool ok = r_is_objc_ptr(known) && r_is_objc_ptr(list) && r_is_objc_ptr(traits) && answer &&
        remote_write(answer, words, sizeof(words)) &&
        md_set_known(known, "home", manager) && md_set_known(known, "glass", views[0]) && md_set_known(known, "room", room);
    for (int i = 0; ok && i < 2; i++) {
        r_msg2(traits, "addObject:", traitClasses[i], 0, 0, 0);
        ok = r_last_call_ok();
    }
    for (int i = 0; ok && i < count; i++) {
        uint64_t text = r_nsstr_retained([NSString stringWithFormat:@"NOT (%@)", conditions[i]].UTF8String);
        uint64_t predicate = text ? r_msg2(r_class("NSPredicate"), "predicateWithFormat:", text, 0, 0, 0) : 0;
        ok = md_add_pair(list, answer, md_new_call(predicate, "evaluateWithObject:", known), md_new_call(views[i], "setHidden:", 0));
        r_release(text);
    }
    if (ok && tint) {
        uint64_t path = r_nsstr_retained("home.iconImageAppearance.tintColor");
        ok = md_add_pair(list, answer, path ? md_new_call(known, "valueForKeyPath:", path) : 0, md_new_call(tint, "setTintColor:", 0));
        r_release(path);
    }
    uint64_t update = ok ? md_new_call(list, "makeObjectsPerformSelector:", r_sel("invoke")) : 0;
    if (update) r_msg2(update, "retainArguments", 0, 0, 0, 0);
    // A moment later, because the icons follow the system after the shelf does.
    uint64_t later = update ? md_new_call(update, "performSelector:withObject:afterDelay:", r_sel("invoke")) : 0;
    uint64_t key = later ? r_nsstr_retained("mavericksDockUpdate") : 0;
    ok = key != 0;
    if (ok) {
        for (int place = 3; place <= 4; place++) r_msg2(later, "setArgument:atIndex:", answer + 2 * sizeof(uint64_t), place, 0, 0);
        r_msg2(later, "retainArguments", 0, 0, 0, 0);
        // UIKit doesn't keep it, so the shelf does.
        r_msg2_main(r_msg2_main(shelf, "layer", 0, 0, 0, 0), "setValue:forKey:", later, key, 0, 0);
        ok = r_last_main_ok();
        if (ok) r_msg2_main(shelf, "registerForTraitChanges:withTarget:action:", traits, later, r_sel("invoke"), 0);
        ok = ok && r_last_main_ok();
        if (ok) r_msg2_main(update, "invoke", 0, 0, 0, 0);
        ok = ok && r_last_main_ok();
    }
    const uint64_t made[] = { key, later, update, traits, list, known, room };
    for (int i = 0; i < 7; i++) if (r_is_objc_ptr(made[i])) r_release(made[i]);
    return ok;
}

// Before the shelf goes: its glass knows whether the Dock's labels are on for it.
static void md_restore_labels(uint64_t dock)
{
    uint64_t provider = md_layout_provider();
    if (!provider) return;
    MDLabels font = md_set_icon_font(provider, false), labels = MDLabelsUnchanged;
    if (r_is_objc_ptr(r_msg2_main(dock, "viewWithTag:", kMDLabelsTag, 0, 0, 0))) {
        labels = md_set_dock_labels(provider, r_msg2_main(dock, "dockListView", 0, 0, 0, 0), false);
    }
    if (font == MDLabelsChanged || labels == MDLabelsChanged) md_redraw_labels();
    printf("[MAVERICKS] labels put back: dock=%d font=%d\n", labels, font);
}

bool mavericks_dock_remove_shelf(uint64_t dock)
{
    md_restore_labels(dock);
    const uint64_t tags[] = { kMDInkTag, kMDReflectionTag, kMDShelfTag };
    for (int i = 0; i < 3; i++) {
        uint64_t view = r_msg2_main(dock, "viewWithTag:", tags[i], 0, 0, 0);
        if (!r_last_main_ok()) return false;
        if (!r_is_objc_ptr(view)) continue;
        r_msg2_main(view, "removeFromSuperview", 0, 0, 0, 0);
        if (!r_last_main_ok()) return false;
    }
    return true;
}

bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, MavericksDockOptions options)
{
    const bool classic = options.classic;
    if (!mavericks_dock_remove_shelf(dock)) return false;
    CGRect bounds = CGRectZero, row = CGRectNull, list = CGRectZero;
    if (!md_get_rect(dock, "bounds", &bounds) || !md_rect_in_view(icons, dock, &list)) return false;
    if (!md_icon_row(dock, icons, &row)) {
        log_user("[MAVERICKS] The Dock has no icons to put a shelf under.\n");
        return false;
    }
    // The same proportions as the original.
    CGFloat top = CGRectGetMaxY(row) - row.size.height * (classic ? .41 : .49);
    CGFloat height = MIN(CGRectGetMaxY(bounds) - top, row.size.height * (classic ? .76 : .83));
    CGFloat base = CGRectGetMaxY(row) - top;
    if (row.size.height > bounds.size.height || bounds.size.width < bounds.size.height || height < base + 6) {
        printf("[MAVERICKS] no room: dock %s row %s\n",
               NSStringFromCGRect(bounds).UTF8String, NSStringFromCGRect(row).UTF8String);
        log_user("[MAVERICKS] The Dock has no room for a shelf below its icons.\n");
        return false;
    }
    CGFloat margin = classic ? 0 : MAX(0, MIN(8, (bounds.size.width - row.size.width) / 2 - 12));
    CGRect frame = CGRectMake(bounds.origin.x + margin, top, bounds.size.width - 2 * margin, height);

    uint64_t shelf = md_new_view("UIView", frame);
    if (!shelf) return false;
    r_msg2_main(shelf, "setTag:", kMDShelfTag, 0, 0, 0);
    r_msg2_main(shelf, "setUserInteractionEnabled:", 0, 0, 0, 0);
    r_msg2_main(shelf, "setAccessibilityElementsHidden:", 1, 0, 0, 0);

    CGRect inside = CGRectMake(0, 0, frame.size.width, frame.size.height);
    MDStyle styles[kMDMaxGlasses];
    // Two more, for the color of a glassy shelf and the dark copy of the labels.
    NSString *conditions[kMDMaxGlasses + 2];
    uint64_t views[kMDMaxGlasses + 2] = { 0 }, tint = 0;
    const int glasses = md_glasses(options, styles, conditions);
    int shown = glasses, pale = -1;
    bool ok = true;
    for (int i = 0; ok && i < glasses; i++) {
        MDStyle style = styles[i];
        if (style == MDStyleMavericks) pale = i;
        views[i] = md_new_image_view(md_new_image(md_draw(inside.size, ^(CGContextRef context) {
            MDGlass(context, inside, style);
        })), inside);
        ok = views[i] != 0;
        if (ok) r_msg2_main(shelf, "addSubview:", views[i], 0, 0, 0);
        md_release(views[i]);   // the shelf has it now
        if (!ok || style != MDStyleGlassy) continue;
        uint64_t picture = md_new_image(md_draw(inside.size, ^(CGContextRef context) { MDGlassTint(context, inside, 0, 0, 0); }));
        // As a template, it shows in the color of its view.
        uint64_t template = picture ? r_msg2_main(picture, "imageWithRenderingMode:", UIImageRenderingModeAlwaysTemplate, 0, 0, 0) : 0;
        if (r_is_objc_ptr(template)) r_msg2_main(template, "retain", 0, 0, 0, 0);
        md_release(picture);
        tint = r_is_objc_ptr(template) ? md_new_image_view(template, inside) : 0;
        ok = tint != 0;
        if (ok) r_msg2_main(shelf, "addSubview:", tint, 0, 0, 0);
        md_release(tint);
    }
    if (tint) {
        views[shown] = tint;
        conditions[shown++] = [NSString stringWithFormat:@"%@ AND %@", conditions[0], kMDTintedIcons];
    }
    if (ok) {
        // Behind the icons, whichever view holds them.
        r_msg2_main(dock, "insertSubview:atIndex:", shelf, 0, 0, 0);
        ok = r_last_main_ok() && r_msg2_main(shelf, "superview", 0, 0, 0, 0) == dock;
    }
    // Down to the front edge of the glass, which reflects nothing.
    CGRect strip = CGRectMake(frame.origin.x, CGRectGetMaxY(row), frame.size.width,
                              height - base - (classic ? 2 : 3));
    if (ok && !md_add_reflections(dock, icons, list, strip, classic ? .24 : .32)) {
        log_user("[MAVERICKS] The shelf is there, but this iOS version can't show its reflections.\n");
    }
    // Best effort too. A strip lower than this has no room for text.
    if (ok && (options.labels || options.font)) {
        uint64_t provider = md_layout_provider();
        MDLabels dockLabels = MDLabelsUnchanged, iconFont = MDLabelsUnchanged;
        if (options.font) iconFont = md_set_icon_font(provider, true);
        // First the dark copy: white names on the pale shelf would be worse than none.
        if (options.labels && strip.size.height >= 15) {
            // Over the front edge too, which some scripts' lower marks reach.
            strip.size.height += 3;
            uint64_t ink = pale < 0 ? 0 : md_new_dark_labels(dock, icons, list, strip);
            bool readable = pale < 0 || ink;
            if (ink) {
                views[shown] = ink;
                conditions[shown++] = conditions[pale];
                md_release(ink);    // the Dock has it now
            }
            dockLabels = readable ? md_set_dock_labels(provider, icons, true) : MDLabelsFailed;
        }
        if (dockLabels == MDLabelsChanged) r_msg2_main(views[0], "setTag:", kMDLabelsTag, 0, 0, 0);
        if (iconFont == MDLabelsChanged || dockLabels == MDLabelsChanged) md_redraw_labels();
        if (dockLabels == MDLabelsFailed) log_user("[MAVERICKS] This iOS version can't show the Dock's app labels.\n");
        if (iconFont == MDLabelsFailed) log_user("[MAVERICKS] This iOS version can't change the font of the app labels.\n");
        printf("[MAVERICKS] labels: dock=%d font=%d\n", dockLabels, iconFont);
    }
    if (ok && (glasses > 1 || tint) && !md_follow_changes(shelf, shown, views, conditions, tint)) {
        log_user("[MAVERICKS] This iOS version can't tell the shelf when the icons or the system turn dark or clear.\n");
        ok = false;
    }
    md_release(shelf);
    printf("[MAVERICKS] shelf classic=%d first=%d glasses=%d frame=%s row=%s ok=%d\n", classic, styles[0], glasses,
           NSStringFromCGRect(frame).UTF8String, NSStringFromCGRect(row).UTF8String, ok);
    return ok;
}
