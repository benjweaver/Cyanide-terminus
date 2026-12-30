#!/usr/bin/env python3
"""Mavericks Dock is in every tweak list, draws its reflections in front of the icons they mirror, and shares the hidden Dock background with Hide Dock Background."""
import pathlib, re, subprocess, tempfile
CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, SH, M, H, P, D = ((CY / f).read_text() for f in ("SettingsViewController.m", "SettingsViewController.h", "tweaks/darksword_tweaks.m", "tweaks/darksword_tweaks.h", "installer/PackageCatalog.m", "tweaks/mavericks_dock.m"))
KEY, STYLE = r"\bkSettingsDSMavericksDock\b", r"\bkSettingsDSMavericksDockClassic\b"
# The lists of a tweak that works, plus the two places where the style stands for its switch.
assert len(re.findall(KEY, S)) == S.count("kSettingsDSHideDockBackground") + 2
assert len(re.findall(r"\bmavericksDock\b", S)) == len(re.findall(r"\bhideDockBackground\b", S))
assert "result.mavericksDock &&" in S and "[key isEqualToString:kSettingsDSMavericksDockClassic]) switchKey = kSettingsDSMavericksDock;" in S
assert re.search(STYLE + ": @NO", S) and len(re.findall(STYLE, SH)) == 1
assert P.count("enabledKey:kSettingsDSMavericksDock\n") == 1 and "settingsSection = kSecMavericksDock" in P
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakMavericksDock") == names.index("mavericks")
def fn(src, sig):
    i = src.index("\n" + sig); return src[i:src.index("\n}\n", i) + 3]
# A portal that is drawn before its source stays empty.
assert '(dock, "addSubview:", clip,' in fn(D, "static bool md_add_reflections(")
assert '(dock, "insertSubview:atIndex:", shelf, 0,' in fn(D, "bool mavericks_dock_show_shelf(")
undo = fn(M, "bool darksword_tweak_undo_in_session(DSTweak tweak)")
body = undo[undo.index("    if (tweak == DSTweakDoubleTapLock)"):undo.index("    } else if (tweak == DSTweakPageDots")] + "    }\n"
STUB = r"""
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdbool.h>
typedef enum { DSTweakDoubleTapLock, DSTweakDockBackground, DSTweakMavericksDock } DSTweak;
static NSString *const kDSTweakNames[] = { @"doubletap", @"dockbg", @"mavericks" };
static NSMutableDictionary *tweaks; static bool shelf, hidden, stuck, noDock;
void log_user(const char *f, ...) {}
void ds_remove_double_tap_to_lock(void) {}
uint64_t ds_dock_view(void) { return noDock ? 0 : 6; }
bool r_is_objc_ptr(uint64_t p) { return p != 0; }
uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { assert(!strcmp(s, "dockListView")); return 7; }
void darksword_journal_begin(int t) { assert(t == DSTweakMavericksDock); tweaks[@"mavericks"] = @[]; }
void ds_journal_record(NSString *t, uint64_t a, uint64_t b, uint64_t c, int d, uint64_t e, uint64_t f) { assert(!shelf || hidden); tweaks[@"mavericks"] = @[t]; }
bool ds_set_dock_background_hidden(bool h) { hidden = h; return true; }
bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, bool classic) { assert(hidden && [tweaks[@"mavericks"] count]); return shelf = true; }
bool mavericks_dock_remove_shelf(uint64_t dock) { if (stuck) return false; shelf = false; return true; }
"""
MAIN = r"""
static bool undo(DSTweak tweak) {
    NSDictionary *journal = @{ @"tweaks": tweaks }; NSArray *entries = tweaks[kDSTweakNames[tweak]];
""" + body + r"""
    [tweaks removeObjectForKey:kDSTweakNames[tweak]]; return true; }
static void both(void) { tweaks = [@{ @"dockbg": @[@"x"] } mutableCopy]; hidden = true; assert(darksword_tweak_mavericks_dock_in_session(false)); }
int main(void) {
    tweaks = [NSMutableDictionary new];
    noDock = true; assert(!darksword_tweak_mavericks_dock_in_session(false) && !hidden && !tweaks.count); noDock = false;
    assert(darksword_tweak_mavericks_dock_in_session(true) && shelf && hidden);
    stuck = true; assert(!undo(DSTweakMavericksDock) && hidden && [tweaks[@"mavericks"] count]); stuck = false;   // can be tried again
    assert(undo(DSTweakMavericksDock) && !shelf && !hidden);
    both(); assert(undo(DSTweakMavericksDock) && !shelf && hidden); assert(undo(DSTweakDockBackground) && !hidden);
    both(); assert(undo(DSTweakDockBackground) && shelf && hidden); assert(undo(DSTweakMavericksDock) && !shelf && !hidden);
    puts("mavericks dock ok"); }
"""
code = fn(M, "bool darksword_tweak_mavericks_dock_in_session(bool classic)") + fn(M, "static bool ds_undo_mavericks_dock(bool backgroundStaysHidden)")
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(STUB + code + MAIN)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
