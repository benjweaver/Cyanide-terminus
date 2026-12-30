#!/usr/bin/env python3
"""Mavericks Dock is in every tweak list, its program only uses names that exist and gives everything back, and it shares the hidden Dock background with Hide Dock Background."""
import pathlib, re, subprocess, sys, tempfile
TESTS = pathlib.Path(__file__).resolve().parents[1]
CY = TESTS.parent / "Cyanide"
sys.path.insert(0, str(TESTS / "remote-program"))
import program
program.check_calls(CY / "tweaks")
S, SH, M, H, P, D, DH = ((CY / f).read_text() for f in ("SettingsViewController.m", "SettingsViewController.h", "tweaks/darksword_tweaks.m", "tweaks/darksword_tweaks.h", "installer/PackageCatalog.m", "tweaks/mavericks_dock.m", "tweaks/mavericks_dock_program.h"))
KEY = r"\bkSettingsDSMavericksDock\b"
# The lists of a tweak that works, the two places where an option stands for its switch, the layout step that leaves
# its labels alone, and what changes the Dock's icons (a count, a layout, Hide Dock Background, or another Dock).
assert len(re.findall(KEY, S)) == S.count("kSettingsDSHideDockBackground") + 10
assert "result.mavericksDock &&" in S and "settings_key_is_mavericks_dock_option(key)) switchKey = kSettingsDSMavericksDock;" in S
assert S.count("settings_key_is_mavericks_dock_option(key)") == 3
for option, value in (("Classic", "NO"), ("Dark", "NO"), ("DarkModeOnly", "NO"), ("DarkIconsOnly", "NO"), ("Glassy", "NO"), ("GlassIconsOnly", "NO"), ("Labels", "NO"), ("ClassicLabels", "YES"), ("Font", "NO"), ("Reflections", "YES"), ("Bounce", "YES")):
    option = r"\bkSettingsDSMavericksDock" + option + r"\b"
    assert re.search(option + ": @" + value, S) and len(re.findall(option, SH)) == 1 and re.search(r'@"key": ' + option, S)
    assert re.search(r"isEqualToString:" + option, S[S.index("settings_key_is_mavericks_dock_option(NSString"):][:1200])
# Cyanide's own Dock labels, when off, must not take the shelf's away.
assert S.index("BOOL shelfHasLabels") < S.index("&& shelfHasLabels) {") < S.index("sbcustomizer_set_dock_labels_in_session(showDock")
assert P.count("enabledKey:kSettingsDSMavericksDock\n") == 1 and "settingsSection = kSecMavericksDock" in P
ids = [x.strip() for x in re.search(r"typedef enum \{([^}]*)DSTweakCount", H).group(1).split(",")]
names = re.findall(r'@"(\w+)"', re.search(r"kDSTweakNames\[DSTweakCount\] = \{(.*?)\};", M, re.S).group(1))
assert ids.index("DSTweakMavericksDock") == names.index("mavericks")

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
install = D[D.index("bool mavericks_dock_install_in_session"):]
assert install.index("mavericks_dock_remove_in_session()") < install.index("if (!MD_HAS(") < install.index("[compiler install:")
assert "if (!ok && mavericks_dock_remove_in_session()) r_msg2_main(pool, \"removeAllObjects\"" in install

# --- With Hide Dock Background ---
def fn(sig):
    i = M.index("\n" + sig); return M[i:M.index("\n}\n", i) + 3]
undo = fn("bool darksword_tweak_undo_in_session(DSTweak tweak)")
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
void darksword_journal_begin(int t) { current = t; }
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
static bool dock(void) { return darksword_tweak_mavericks_dock_in_session((MavericksDockOptions){ 0 }); }
static bool background(void) { return darksword_tweak_hide_dock_background_in_session(); }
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
code = fn("bool darksword_tweak_hide_dock_background_in_session(void)") + fn("bool darksword_tweak_mavericks_dock_in_session(MavericksDockOptions options)")
with tempfile.TemporaryDirectory() as tmp:
    pathlib.Path(tmp, "t.m").write_text(STUB + code + MAIN)
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", f"{tmp}/t.m", "-o", f"{tmp}/t"], check=True)
    raise SystemExit(subprocess.run([f"{tmp}/t"]).returncode)
