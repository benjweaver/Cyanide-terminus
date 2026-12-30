//
//  mavericks_dock.h
//  Mavericks Dock by Ben Weaver, without code in SpringBoard.
//

#ifndef mavericks_dock_h
#define mavericks_dock_h

#import <stdbool.h>

typedef struct {
    bool classic;       // the dark iOS 6 shelf instead of the Mavericks one
    bool dark;          // a dark Mavericks shelf
    bool followsMode;   // dark in dark mode only
    bool followsIcons;  // dark with dark icons only, whatever the mode
    bool glassy;        // a glassy Mavericks shelf in the color of tinted icons
    bool glassOnly;     // glassy with clear and tinted icons only
    bool labels;        // the apps' names on the shelf
    bool font;          // the names of all icons in the font of iOS 6
    bool reflections;   // of the icons, on the shelf
    bool lights;        // at the running apps
    bool bounce;        // an app's icon jumps when the app shows a banner
} MavericksDockOptions;

// Session open. Stores the tweak in SpringBoard, which then runs it without
// Cyanide until the next respring. Replaces an earlier one.
bool mavericks_dock_install_in_session(MavericksDockOptions options);
// Fits an installed one to the Dock again, after Cyanide has changed its icons.
bool mavericks_dock_update_in_session(void);
// False also when SpringBoard doesn't answer.
bool mavericks_dock_is_installed_in_session(void);
// True when none is left.
bool mavericks_dock_remove_in_session(void);

#endif
