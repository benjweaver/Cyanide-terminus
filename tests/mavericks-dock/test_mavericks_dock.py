#!/usr/bin/env python3
"""Mavericks Dock is in every tweak list, its program only uses names that exist and gives everything back, and it shares the hidden Dock background with Hide Dock Background."""
import pathlib, re, subprocess, sys, tempfile
TESTS = pathlib.Path(__file__).resolve().parents[1]
CY = TESTS.parent / "Cyanide"
sys.path.insert(0, str(TESTS / "remote-program"))
import program
program.check_calls(CY / "tweaks")
S, SH, M, H, P, D, DH = ((CY / f).read_text() for f in ("SettingsViewController.m", "SettingsViewController.h", "tweaks/springboard_tweaks.m", "tweaks/springboard_tweaks.h", "installer/PackageCatalog.m", "tweaks/mavericks_dock.m", "tweaks/mavericks_dock_program.h"))
KEY = r"\bkSettingsDSMavericksDock\b"
# The lists of a tweak that works, the two places where an option stands for its switch, and the three where a shelf
# that was taken out comes back only if its switch is still on.
assert len(re.findall(KEY, S)) == S.count("kSettingsDSHideNewAppDots") + 5
# "Applied" is off after a run that failed, when the shelf can still be there.
assert not re.search(r"settings_tweak_is_applied\(" + KEY, S)
assert "result.mavericksDock &&" in S and "settings_key_is_mavericks_dock_option(key)) switchKey = kSettingsDSMavericksDock;" in S
assert S.count("settings_key_is_mavericks_dock_option(key)") == 3
for option, value in (("Classic", "NO"), ("Dark", "NO"), ("DarkModeOnly", "NO"), ("DarkIconsOnly", "NO"), ("Glassy", "NO"), ("GlassIconsOnly", "NO"), ("Labels", "NO"), ("ClassicLabels", "YES"), ("Font", "NO"), ("Reflections", "YES"), ("Lights", "YES"), ("ClassicLights", "NO"), ("Bounce", "YES")):
    option = r"\bkSettingsDSMavericksDock" + option + r"\b"
    assert re.search(option + ": @" + value, S) and len(re.findall(option, SH)) == 1 and re.search(r'@"key": ' + option, S)
    assert re.search(r"isEqualToString:" + option, S[S.index("settings_key_is_mavericks_dock_option(NSString"):][:1200])
# Cyanide's own Dock labels, when off, must not take the shelf's away.
assert S.index("BOOL shelfHasLabels") < S.index("&& shelfHasLabels) {") < S.index("sbcustomizer_set_dock_labels_in_session(showDock")
assert P.count("enabledKey:kSettingsDSMavericksDock\n") == 1 and "settingsSection = kSecMavericksDock" in P
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakMavericksDock") == names.index("mavericks")
# Whatever builds or stops the iPad Dock, or builds the Home Screen anew, takes the shelf out first, and puts it back.
for start, call in (("static bool settings_apply_floatingdock(NSUserDefaults *d)", "floatingdock_apply_in_session()"),
                    ("static bool settings_stop_floatingdock(void)", "floatingdock_stop_in_session()"),
                    ("static bool settings_restore_icon_layout_locked(NSUserDefaults *d, SettingsIconLayoutMode mode)", "iconlayout_restore_in_session(")):
    assert S.count(call) == 1, call
    steps = S[S.index(start + "\n{"):]; steps = steps[:steps.index("\n}\n")]
    places = [steps.index(x) for x in ("hadShelf = settings_prepare_new_dock_locked();", call, "settings_follow_new_dock_locked(", "return ok;")]
    assert places == sorted(places), call

# --- The program ---
shared, part, end = (program.text(DH, "kMavericksDock" + name) for name in ("Shared", "Part", "End"))
settings = set(re.findall(r'^        @"(\w+)": ', D, re.M)) | set(re.findall(r'settings\[@"(\w+)"\] = ', D))
given = {"pool", "memory", "fadeArt", "tintArt", "tintSideArt"}
given |= {f"{glass}{art}" for glass in ("classic", "pale", "dark", "glassy") for art in ("Art", "SideArt")}
given |= {f"{name}{i}" for name in ("root", "manager", "float") for i in (1, 2)}
sections = program.check(shared + part.replace("~", "1") + part.replace("~", "2") + end, settings, given)
# Nothing runs the program until it is whole, and what it listens to is given back before it is freed.
assert list(sections)[-1] == "connect" and "do later" == sections["connect"][-1]
program.in_order(sections, "off", "center removeObserver: later!", "do leave1", "do leave2", "removeObjectForKey:", ":removeAllObjects")
# Both displays of a foldable iPhone get the font, and give it back.
for name, each in (("setFonts", "do setAll"), ("clearFonts", "do clearAll")):
    program.in_order(sections, name, "provider = provider1 self", each, "provider = provider2 self")
    assert sections[name].count(each) == 2
places = re.search(r"places = '([^']*)'", end).group(1).split(",")
assert sections["setAll"].count("do setFont") == sections["clearAll"].count("do clearFont") == len(places)
# A list or dictionary that gets nil ends SpringBoard. A banner without an app has to stop before the search for its icon.
assert "dictionaryWithObject" not in shared + part + end
program.in_order(sections, "ring", "setValue:forKey: name 'name'", "isNew evaluateWithObject: memo", "do ifNew[yes]")
# The first one in a new SpringBoard is nil on a device, so it is never kept.
assert "sharedInstance" not in " ".join(sections["setup"])
program.in_order(sections, "ringNew", "comfort = @AXSettings sharedInstance", "yes = comfort reduceMotionEnabled")
is_new = re.search(r"isNew = @NSPredicate predicateWithFormat: '([^']*)'", shared).group(1)
install = D[D.index("bool mavericks_dock_install_in_session"):]
for check in ("names = names && md_has_labels(screens[i].manager, place);", "font = font && md_keeps_fonts(screens[i].manager);", "options.bounce && md_has_banners()"):
    assert install.index(check) < install.index("[compiler install:")
# Without the lights, SpringBoard does no work for them.
assert "bool lamps = options.lights &&" in install
assert install.index("mavericks_dock_remove_in_session()") < install.index("if (!MD_HAS(") < install.index("[compiler install:")
assert "if (!ok && mavericks_dock_remove_in_session()) r_msg2_main(pool, \"removeAllObjects\"" in install

# --- With Hide Dock Background ---
def fn(sig):
    i = M.index("\n" + sig); return M[i:M.index("\n}\n", i) + 3]
undo = fn("bool springboard_tweak_undo_in_session(DSTweak tweak)")
body = undo[undo.index("    if (tweak == DSTweakDoubleTapLock)"):undo.index("    } else if (tweak == DSTweakPageDots")] + "    }\n"
STUB = r"""
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdbool.h>
typedef enum { DSTweakDoubleTapLock, DSTweakDockBackground, DSTweakMavericksDock } DSTweak;
static NSString *const kDSTweakNames[] = { @"doubletap", @"dockbg", @"mavericks" };
OPTIONS
static NSMutableDictionary *tweaks; static int current; static bool floats, shelf, hidden, stuck, unknown;
void ds_remove_double_tap_to_lock(void) {}
uint64_t ds_dock_view(void) { return floats ? 0 : 6; }
int ds_floating_docks(uint64_t *docks, int most) { return floats ? 1 : 0; }
NSDictionary *ds_journal_for_session(void) { return @{ @"tweaks": tweaks }; }
void springboard_journal_begin(int t) { current = t; }
void ds_journal_record(NSString *t, uint64_t a, uint64_t b, uint64_t c, int d, uint64_t e, uint64_t f) { tweaks[kDSTweakNames[current]] = @[t]; }
bool ds_set_dock_background_hidden(bool h) { assert(!h || [tweaks[kDSTweakNames[current]] count] || !shelf); hidden = h; return true; }
bool ds_set_floating_docks_background_hidden(const uint64_t *docks, int count, bool h) { return ds_set_dock_background_hidden(h); }
// The shelf hides the background for itself, and shows it when it goes. It can't be put in a floating Dock without one.
bool mavericks_dock_remove_in_session(void) { if (stuck) return false; if (shelf) hidden = false; shelf = false; return true; }
bool mavericks_dock_update_in_session(void) { if (shelf) hidden = true; return true; }
bool mavericks_dock_install_in_session(MavericksDockOptions options) { if (!mavericks_dock_remove_in_session() || unknown) return false; assert(!floats || !hidden); return shelf = hidden = true; }
""".replace("OPTIONS", re.search(r"typedef struct \{.*?\} MavericksDockOptions;", (CY / "tweaks/mavericks_dock.h").read_text(), re.S).group(0))
MAIN = r"""
static bool undo(DSTweak tweak) {
    NSDictionary *journal = @{ @"tweaks": tweaks }; NSArray *entries = tweaks[kDSTweakNames[tweak]];
""" + body + r"""
    [tweaks removeObjectForKey:kDSTweakNames[tweak]]; return true; }
static bool dock(void) { return springboard_tweak_mavericks_dock_in_session((MavericksDockOptions){ 0 }); }
static bool background(void) { return springboard_tweak_hide_dock_background_in_session(); }
int main(void) {
    for (int i = 0; i < 2; i++) {
        floats = i; tweaks = [NSMutableDictionary new]; shelf = hidden = false;
        assert(dock() && shelf && hidden && dock());
        stuck = true; assert(!undo(DSTweakMavericksDock) && shelf && [tweaks[@"mavericks"] count]); stuck = false;   // can be tried again
        assert(undo(DSTweakMavericksDock) && !shelf && !hidden && !tweaks.count);
        // Both, in either order, and each one can go first.
        assert(background() && hidden && dock() && shelf);
        assert(undo(DSTweakMavericksDock) && !shelf && hidden && undo(DSTweakDockBackground) && !hidden);
        assert(dock() && background() && hidden && dock() && shelf);
        assert(undo(DSTweakDockBackground) && shelf && hidden && undo(DSTweakMavericksDock) && !shelf && !hidden);
        unknown = true; assert(!dock() && !shelf && !hidden); unknown = false;   // no bare Dock
    }
    puts("mavericks dock ok"); }
"""

# --- What Cyanide does around it ---
def settings_fn(sig):
    i = S.index("\n" + sig + "\n"); return S[i:S.index("\n}\n", i) + 3]
AROUND = r"""
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdbool.h>
OPTIONS
typedef enum { DSTweakMavericksDock, DSTweakDockBackground } DSTweak;
#define KEY(name) static NSString *const name = @#name;
KEY(kSettingsDSMavericksDock) KEY(kSettingsSBCEnabled) KEY(kSettingsSBCDockLabels) KEY(kSettingsSBCHideLabels) KEY(kSettingsDSHideDockBackground)
static NSMutableDictionary *on; static NSMutableSet *applied; static MavericksDockOptions options;
static bool journal, stored, floating, shelfFloats, labels, fails, plain, colored;
@interface Defaults : NSObject @end
@implementation Defaults
+ (NSUserDefaults *)standardUserDefaults { return (id)[self new]; }
- (BOOL)boolForKey:(NSString *)key { return [on[key] boolValue]; }
@end
#define NSUserDefaults Defaults
BOOL settings_tweak_is_applied(NSString *key) { return [applied containsObject:key]; }
void settings_mark_tweak_applied(NSString *key, BOOL yes) { if (yes) [applied addObject:key]; else [applied removeObject:key]; }
MavericksDockOptions settings_mavericks_dock_options(id d) { return options; }
bool springboard_tweak_undo_pending(DSTweak t) { return t == DSTweakDockBackground ? plain : journal; }
NSDictionary *settings_springboard_tweak_ids(void) { return @{ kSettingsDSMavericksDock: @(DSTweakMavericksDock), kSettingsDSHideDockBackground: @(DSTweakDockBackground) }; }
const char *settings_springboard_tweak_title(NSString *key) { return key.UTF8String; }
void log_user(const char *f, ...) {}
bool settings_color_dock_locked(id d) { assert(plain && !stored); return colored = true; }
bool springboard_tweak_undo_in_session(DSTweak t) {
    if (t == DSTweakDockBackground) { assert(!stored); plain = colored = false; }     // moves the icons, so never with a shelf
    else { stored = journal = colored = false; }                                      // hides the background anew
    return true; }
bool mavericks_dock_is_installed_in_session(void) { return stored; }
bool mavericks_dock_remove_in_session(void) { if (stored) labels = false; stored = false; return true; }
bool springboard_tweak_mavericks_dock_in_session(MavericksDockOptions o) {
    mavericks_dock_remove_in_session(); journal = true; if (fails) return false; shelfFloats = floating; labels = labels || o.labels; return stored = true; }
int sbcustomizer_set_dock_labels_in_session(bool show, bool force) { labels = show; return 1; }
void floatingdock_forget_remote_state(void) {}
bool floatingdock_stop_in_session(void) { assert(!stored); floating = false; return true; }
bool floatingdock_has_state(void) { return floating; }
bool dockrecents_has_state(void) { return true; }
bool dockrecents_stop_in_session(void) { assert(!stored && floating); return true; }
static BOOL settings_prepare_new_dock_locked(void);
static void settings_follow_new_dock_locked(NSUserDefaults *d, BOOL hadShelf);
""".replace("OPTIONS", re.search(r"typedef struct \{.*?\} MavericksDockOptions;", (CY / "tweaks/mavericks_dock.h").read_text(), re.S).group(0))
AROUND += "".join(settings_fn(sig) for sig in (
    "static void settings_restore_dock_labels_locked(NSUserDefaults *d)", "static BOOL settings_shelf_is_stored_locked(void)",
    "static bool settings_apply_mavericks_dock_locked(NSUserDefaults *d)", "static BOOL settings_prepare_new_dock_locked(void)",
    "static void settings_follow_new_dock_locked(NSUserDefaults *d, BOOL hadShelf)", "static bool settings_stop_floatingdock(void)",
    "static bool settings_stop_floatingdock_registered(BOOL springboardWillDie)",
    "static BOOL settings_undo_disabled_springboard_tweaks_locked(NSUserDefaults *d, NSSet<NSString *> *onlyKeys)"))
AROUND += r"""
static void start(void) {
    on = [@{ kSettingsDSMavericksDock: @YES } mutableCopy]; applied = [NSMutableSet setWithObject:kSettingsDSMavericksDock];
    options = (MavericksDockOptions){ 0 }; journal = stored = floating = shelfFloats = true; labels = fails = false; }
int main(void) {
    // The iPad Dock goes, and the shelf moves to the usual Dock: also when an option was changed since.
    for (int changed = 0; changed < 2; changed++) {
        start(); if (changed) [applied removeAllObjects];
        assert(settings_stop_floatingdock_registered(NO) && !floating && stored && !shelfFloats && settings_tweak_is_applied(kSettingsDSMavericksDock));
    }
    start(); on[kSettingsDSMavericksDock] = @NO; assert(settings_stop_floatingdock_registered(NO) && !stored);      // switched off as well
    start(); journal = stored = false; assert(settings_stop_floatingdock_registered(NO) && !stored);                // there was none
    start(); fails = true; settings_stop_floatingdock_registered(NO); assert(!settings_tweak_is_applied(kSettingsDSMavericksDock));
    // The Dock labels of SBCustomizer come back when the shelf's own go, but never if they are off, hidden, or not applied yet.
    for (int i = 0; i < 5; i++) {
        start(); on[kSettingsSBCEnabled] = @YES; on[kSettingsSBCDockLabels] = @(i != 1); on[kSettingsSBCHideLabels] = @(i == 2);
        if (i != 3) [applied addObject:kSettingsSBCEnabled];
        labels = true; options.labels = false; fails = i == 4;
        assert(settings_apply_mavericks_dock_locked(NSUserDefaults.standardUserDefaults) == !fails && labels == (i == 0 || i == 4));
    }
    // Hide Dock Background goes: the shelf makes way for the icons, and is back after.
    start(); plain = colored = true; on[kSettingsDSHideDockBackground] = @NO;
    assert(settings_undo_disabled_springboard_tweaks_locked(NSUserDefaults.standardUserDefaults, nil) && !plain && stored);
    // The shelf goes: the background stays hidden, and has its color again.
    start(); plain = true; on[kSettingsDSHideDockBackground] = @YES; on[kSettingsDSMavericksDock] = @NO;
    assert(settings_undo_disabled_springboard_tweaks_locked(NSUserDefaults.standardUserDefaults, nil) && plain && colored && !stored);
    // Both at once.
    start(); plain = true; on[kSettingsDSMavericksDock] = @NO;
    assert(settings_undo_disabled_springboard_tweaks_locked(NSUserDefaults.standardUserDefaults, nil) && !plain && !stored);
    // A banner is new once, and only with an app.
    NSPredicate *isNew = [NSPredicate predicateWithFormat:@"ISNEW"];
    NSMutableDictionary *memo = [NSMutableDictionary new];
    assert(![isNew evaluateWithObject:memo]);
    [memo setValue:@"1" forKey:@"note"]; assert(![isNew evaluateWithObject:memo]);
    [memo setValue:@"app" forKey:@"name"]; assert([isNew evaluateWithObject:memo]);
    [memo setValue:@"1" forKey:@"past"]; assert(![isNew evaluateWithObject:memo]);
    [memo setValue:@"2" forKey:@"note"]; assert([isNew evaluateWithObject:memo]);
    [memo setValue:nil forKey:@"name"]; assert(![isNew evaluateWithObject:memo]);
    puts("around the shelf ok"); }
""".replace("ISNEW", is_new)

code = fn("bool springboard_tweak_hide_dock_background_in_session(void)") + fn("bool springboard_tweak_mavericks_dock_in_session(MavericksDockOptions options)")
with tempfile.TemporaryDirectory() as tmp:
    for name, source in (("around", AROUND), ("background", STUB + code + MAIN)):
        pathlib.Path(tmp, name + ".m").write_text(source)
        subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/{name}.m", "-o", f"{tmp}/{name}"], check=True)
        subprocess.run([f"{tmp}/{name}"], check=True)
