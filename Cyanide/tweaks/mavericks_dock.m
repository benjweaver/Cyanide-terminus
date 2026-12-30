//
//  mavericks_dock.m
//  The static shelf of Mavericks Dock by Ben Weaver, drawn over RemoteCall.
//
//  The original draws in SpringBoard and hooks the dock's layout. Neither is
//  possible here, so Cyanide draws the glass itself and sends SpringBoard the
//  finished picture. The reflections are one flipped portal of the icon list:
//  the render server keeps it current when icons move, so nothing has to run
//  in SpringBoard afterwards. Running lights, labels and bounces need hooks
//  and are left out.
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
static uint64_t md_new_image_view(UIImage *image, CGRect frame)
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
    if (!r_is_objc_ptr(picture)) return 0;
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
    uint64_t fade = clip ? md_new_image_view(md_fade_image(size.height, strength),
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

bool mavericks_dock_remove_shelf(uint64_t dock)
{
    const uint64_t tags[] = { kMDReflectionTag, kMDShelfTag };
    for (int i = 0; i < 2; i++) {
        uint64_t view = r_msg2_main(dock, "viewWithTag:", tags[i], 0, 0, 0);
        if (!r_last_main_ok()) return false;
        if (!r_is_objc_ptr(view)) continue;
        r_msg2_main(view, "removeFromSuperview", 0, 0, 0, 0);
        if (!r_last_main_ok()) return false;
    }
    return true;
}

bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, bool classic)
{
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
    uint64_t glass = md_new_image_view(md_draw(inside.size, ^(CGContextRef context) {
        MDGlass(context, inside, classic);
    }), inside);
    bool ok = glass != 0;
    if (ok) {
        r_msg2_main(shelf, "addSubview:", glass, 0, 0, 0);
        md_release(glass);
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
    md_release(shelf);
    printf("[MAVERICKS] shelf classic=%d frame=%s row=%s ok=%d\n", classic,
           NSStringFromCGRect(frame).UTF8String, NSStringFromCGRect(row).UTF8String, ok);
    return ok;
}
