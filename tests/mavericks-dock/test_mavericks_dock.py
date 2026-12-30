#!/usr/bin/env python3
"""Mavericks Dock is in every tweak list, draws its reflections in front of the icons they mirror, makes sure frames arrive, keeps the labels on its shelf, and shares the hidden Dock background with Hide Dock Background."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, SH, M, H, P, D = ((CY / f).read_text() for f in ("SettingsViewController.m", "SettingsViewController.h", "tweaks/darksword_tweaks.m", "tweaks/darksword_tweaks.h", "installer/PackageCatalog.m", "tweaks/mavericks_dock.m"))
KEY = r"\bkSettingsDSMavericksDock\b"
# The lists of a tweak that works, plus the two places where an option stands for its switch, and the layout step that leaves its labels alone.
assert len(re.findall(KEY, S)) == S.count("kSettingsDSHideDockBackground") + 3
assert len(re.findall(r"\bmavericksDock\b", S)) == len(re.findall(r"\bhideDockBackground\b", S))
assert "result.mavericksDock &&" in S and "settings_key_is_mavericks_dock_option(key)) switchKey = kSettingsDSMavericksDock;" in S
assert S.count("settings_key_is_mavericks_dock_option(key)") == 3
for option, value in (("Classic", "NO"), ("Dark", "NO"), ("DarkModeOnly", "NO"), ("DarkIconsOnly", "NO"), ("Glassy", "NO"), ("GlassIconsOnly", "NO"), ("Labels", "NO"), ("ClassicLabels", "YES"), ("Font", "NO")):
    option = r"\bkSettingsDSMavericksDock" + option + r"\b"
    assert re.search(option + ": @" + value, S) and len(re.findall(option, SH)) == 1 and re.search(r'@"key": ' + option, S)
    assert re.search(r"isEqualToString:" + option, S[S.index("settings_key_is_mavericks_dock_option(NSString"):][:1000])
# Cyanide's own Dock labels, when off, must not take the shelf's away.
assert S.index("BOOL shelfHasLabels") < S.index("&& shelfHasLabels) {") < S.index("sbcustomizer_set_dock_labels_in_session(showDock")
assert P.count("enabledKey:kSettingsDSMavericksDock\n") == 1 and "settingsSection = kSecMavericksDock" in P
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakMavericksDock") == names.index("mavericks")
def fn(src, sig):
    i = src.index("\n" + sig); return src[i:src.index("\n}\n", i) + 3]
# A portal that is drawn before its source stays empty.
# One that gets its source before it is on screen, but after init, does too.
assert '"initWithSourceView:", source,' in fn(D, "static uint64_t md_new_portal(") and '"setSourceView:"' not in D
assert '(dock, "addSubview:", clip,' in fn(D, "static bool md_add_reflections(")
assert '(dock, "insertSubview:atIndex:", shelf, 0,' in fn(D, "bool mavericks_dock_show_shelf(")
undo = fn(M, "bool darksword_tweak_undo_in_session(DSTweak tweak)")
body = undo[undo.index("    if (tweak == DSTweakDoubleTapLock)"):undo.index("    } else if (tweak == DSTweakPageDots")] + "    }\n"
STUB = r"""
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#define NSStringFromCGRect NSStringFromRect
#include <assert.h>
#include <stdbool.h>
typedef enum { DSTweakDoubleTapLock, DSTweakDockBackground, DSTweakMavericksDock } DSTweak;
static NSString *const kDSTweakNames[] = { @"doubletap", @"dockbg", @"mavericks" };
OPTIONS
static NSMutableDictionary *tweaks; static bool shelf, hidden, stuck, noDock, noShelf;
void log_user(const char *f, ...) {}
void ds_remove_double_tap_to_lock(void) {}
uint64_t ds_dock_view(void) { return noDock ? 0 : 6; }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { assert(!strcmp(s, "dockListView")); return 7; }
void darksword_journal_begin(int t) { assert(t == DSTweakMavericksDock); tweaks[@"mavericks"] = @[]; }
void ds_journal_record(NSString *t, uint64_t a, uint64_t b, uint64_t c, int d, uint64_t e, uint64_t f) { assert(!shelf || hidden); tweaks[@"mavericks"] = @[t]; }
bool ds_set_dock_background_hidden(bool h) { hidden = h; return true; }
bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, MavericksDockOptions options) { assert(hidden && options.labels == options.classic && !options.font && [tweaks[@"mavericks"] count]); return shelf = !noShelf; }
bool mavericks_dock_remove_shelf(uint64_t dock) { if (stuck) return false; shelf = false; return true; }
static bool undo(DSTweak tweak);
bool darksword_tweak_undo_in_session(DSTweak tweak) { return undo(tweak); }
// A held main thread: `needs` is what has to happen before a new frame arrives.
enum { Nothing, Pause, RunLoop, Center, LongPause, Never };
static int needs, sent; static unsigned ran; static CGRect remote, queued;
bool remote_call_duo_session_lost(bool *r) { return false; }
bool remote_call_run_main_loop(unsigned ms) { ran = ms; if (needs == RunLoop && !CGRectIsNull(queued)) remote = queued; queued = CGRectNull; return true; }
bool r_msg2_main_raw_async(uint64_t o, const char *s, const void *a, size_t n, ...) { sent++; memcpy(&queued, a, n); return true; }
uint64_t r_msg2_main_raw(uint64_t o, const char *s, const void *a, size_t n, ...) {
    bool frame = !strcmp(s, "setFrame:"), bounds = !strcmp(s, "setBounds:"); CGRect r; CGPoint c;
    if (!bounds) sent++;
    if (frame) { memcpy(&r, a, n); if (needs == Nothing || (needs == Pause && ran) || (needs == LongPause && ran >= 1500)) remote = r; }
    else if (needs == Center) { if (bounds) memcpy(&remote, a, n); else { memcpy(&c, a, n); remote.origin = CGPointMake(c.x - remote.size.width / 2, c.y - remote.size.height / 2); } }
    ran = 0; return 0; }
bool md_get_rect(uint64_t v, const char *s, CGRect *out) { assert(!strcmp(s, "frame")); *out = remote; return true; }
static bool frame(int what) { needs = what; sent = 0; ran = 0; remote = CGRectZero; queued = CGRectNull; return md_set_frame(5, CGRectMake(8, 53.68, 414, 56.44)) == (what != Never) && sent == MIN(what + 1, 5); }
""".replace("OPTIONS", re.search(r"typedef struct \{.*?\} MavericksDockOptions;", (CY / "tweaks/mavericks_dock.h").read_text(), re.S).group(0))
MAIN = r"""
static bool undo(DSTweak tweak) {
    NSDictionary *journal = @{ @"tweaks": tweaks }; NSArray *entries = tweaks[kDSTweakNames[tweak]];
""" + body + r"""
    [tweaks removeObjectForKey:kDSTweakNames[tweak]]; return true; }
static void both(void) { tweaks = [@{ @"dockbg": @[@"x"] } mutableCopy]; hidden = true; assert(darksword_tweak_mavericks_dock_in_session((MavericksDockOptions){ 0 })); }
int main(void) {
    tweaks = [NSMutableDictionary new];
    noDock = true; assert(!darksword_tweak_mavericks_dock_in_session((MavericksDockOptions){ 0 }) && !hidden && !tweaks.count); noDock = false;
    assert(darksword_tweak_mavericks_dock_in_session((MavericksDockOptions){ .classic = true, .labels = true }) && shelf && hidden);
    stuck = true; assert(!undo(DSTweakMavericksDock) && hidden && [tweaks[@"mavericks"] count]); stuck = false;   // can be tried again
    assert(undo(DSTweakMavericksDock) && !shelf && !hidden);
    both(); assert(undo(DSTweakMavericksDock) && !shelf && hidden); assert(undo(DSTweakDockBackground) && !hidden);
    both(); assert(undo(DSTweakDockBackground) && shelf && hidden); assert(undo(DSTweakMavericksDock) && !shelf && !hidden);
    noShelf = true; assert(!darksword_tweak_mavericks_dock_in_session((MavericksDockOptions){ 0 }) && !hidden && !tweaks.count);   // no bare Dock
    for (int what = Nothing; what <= Never; what++) assert(frame(what));
    puts("mavericks dock ok"); }
"""
code = fn(M, "bool darksword_tweak_mavericks_dock_in_session(MavericksDockOptions options)") + fn(M, "static bool ds_undo_mavericks_dock(bool backgroundStaysHidden)")
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(STUB.replace("static bool frame(int", fn(D, "static bool md_frame_is(") + fn(D, "static bool md_set_frame(") + "static bool frame(int") + code + MAIN)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", "-framework", "CoreGraphics", "-framework", "AppKit", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
