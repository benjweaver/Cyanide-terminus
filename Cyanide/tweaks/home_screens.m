//
//  home_screens.m
//

#import "home_screens.h"
#import "remote_objc.h"
#import "../TaskRop/RemoteCall.h"
#import <Foundation/Foundation.h>

bool home_screens_has(const char *class, const char *selector)
{
    uint64_t object = r_class(class);
    return object && (r_msg2(object, "instancesRespondToSelector:", r_sel(selector), 0, 0, 0) & 0xFF);
}

// False if SpringBoard doesn't answer. Nothing is 0.
static bool stored(const char *name, uint64_t *section)
{
    // Not r_msg2: see the character set in remote_program.m.
    uint64_t store = r_msg2_main(r_msg2_main(r_class("NSThread"), "mainThread", 0, 0, 0, 0), "threadDictionary", 0, 0, 0, 0);
    uint64_t key = r_nsstr_retained(name);
    bool ok = r_is_objc_ptr(store) && key;
    uint64_t object = ok ? r_msg2_main(store, "objectForKey:", key, 0, 0, 0) : 0;
    ok = ok && r_last_main_ok();
    *section = ok && r_is_objc_ptr(object) ? object : 0;
    r_release(key);
    return ok;
}

bool home_screens_has_stored(const char *name)
{
    uint64_t section = 0;
    return stored(name, &section) && section;
}

bool home_screens_run_off(const char *name)
{
    uint64_t off = 0;
    if (!stored(name, &off)) return false;
    if (!off) return true;
    r_perform_main(off, r_sel("invoke"), 0, true);
    return r_last_call_ok();
}

// On iPad and on a foldable iPhone, the Dock is not in the Home Screen. Cyanide's
// iPad Dock hides the usual one, and stays around when that one is back.
static uint64_t floating_dock(uint64_t manager, uint64_t root)
{
    uint64_t icons = home_screens_has("SBRootFolderView", "dockListView") ? r_msg2_main(root, "dockListView", 0, 0, 0, 0) : 0;
    uint64_t holder = r_is_objc_ptr(icons) ? r_msg2_main(icons, "superview", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(holder) && !(r_msg2_main(holder, "isHidden", 0, 0, 0, 0) & 0xFF)) return 0;
    if (!home_screens_has("SBHIconManager", "floatingDockViewController") || !home_screens_has("SBFloatingDockViewController", "dockView")) return 0;
    static const char *const needed[] = { "mainPlatterView", "userIconListView", "recentIconListView",
        "utilitiesIconListView", "accessoryIconView", "isAccessoryIconViewVisible" };
    for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++) {
        if (!home_screens_has("SBFloatingDockView", needed[i])) return 0;
    }
    uint64_t floating = r_msg2_main(manager, "floatingDockViewController", 0, 0, 0, 0);
    uint64_t dock = r_is_objc_ptr(floating) ? r_msg2_main(floating, "dockView", 0, 0, 0, 0) : 0;
    return r_is_objc_ptr(dock) ? dock : 0;
}

static bool home_screen(uint64_t manager, HomeScreen *screen)
{
    uint64_t folder = r_is_objc_ptr(manager) ? r_msg2_main(manager, "rootFolderController", 0, 0, 0, 0) : 0;
    uint64_t root = r_is_objc_ptr(folder) ? r_msg2_main(folder, "rootFolderView", 0, 0, 0, 0) : 0;
    uint64_t window = r_is_objc_ptr(root) ? r_msg2_main(root, "window", 0, 0, 0, 0) : 0;
    double insets[4] = { 0 };
    if (!r_is_objc_ptr(window) ||
        !r_msg2_main_struct_ret(window, "safeAreaInsets", insets, sizeof(insets), NULL, 0, NULL, 0, NULL, 0, NULL, 0)) return false;
    *screen = (HomeScreen){ manager, root, floating_dock(manager, root), insets[0] };
    return true;
}

// A foldable iPhone has a Home Screen on each display, the outer one first.
// SBIconController only knows that one; the other belongs to its window scene.
int home_screens_find(HomeScreen screens[2])
{
    uint64_t controller = r_msg2_main(r_class("SBIconController"), "sharedInstance", 0, 0, 0, 0);
    uint64_t manager = r_is_objc_ptr(controller) ? r_msg2_main(controller, "iconManager", 0, 0, 0, 0) : 0;
    if (!home_screen(manager, &screens[0])) return 0;
    uint64_t device = r_msg2_main(r_class("UIDevice"), "currentDevice", 0, 0, 0, 0);
    bool isPhone = r_is_objc_ptr(device) && r_msg2_main(device, "userInterfaceIdiom", 0, 0, 0, 0) == 0;
    if (!isPhone || !home_screens_has("SBWindowScene", "homeScreenController") || !home_screens_has("SBHomeScreenController", "iconManager")) return 1;

    uint64_t app = r_msg2_main(r_class("UIApplication"), "sharedApplication", 0, 0, 0, 0);
    uint64_t set = r_is_objc_ptr(app) ? r_msg2_main(app, "connectedScenes", 0, 0, 0, 0) : 0;
    uint64_t scenes = r_is_objc_ptr(set) ? r_msg2_main(set, "allObjects", 0, 0, 0, 0) : 0;
    uint64_t sceneClass = r_class("SBWindowScene");
    uint64_t number = r_is_objc_ptr(scenes) ? r_msg2_main(scenes, "count", 0, 0, 0, 0) : 0;
    for (uint64_t i = 0; i < number && i < 16; i++) {
        uint64_t scene = r_msg2_main(scenes, "objectAtIndex:", i, 0, 0, 0);
        if (!r_is_objc_ptr(scene) || !(r_msg2_main(scene, "isKindOfClass:", sceneClass, 0, 0, 0) & 0xFF)) continue;
        uint64_t home = r_msg2_main(scene, "homeScreenController", 0, 0, 0, 0);
        uint64_t other = r_is_objc_ptr(home) ? r_msg2_main(home, "iconManager", 0, 0, 0, 0) : 0;
        if (other == screens[0].manager || !home_screen(other, &screens[1])) continue;
        // Both need the same calls.
        return !screens[1].dock == !screens[0].dock ? 2 : 1;
    }
    return 1;
}
