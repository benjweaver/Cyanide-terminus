//
//  mavericks_dock.h
//  The static shelf of Mavericks Dock by Ben Weaver, drawn over RemoteCall.
//

#ifndef mavericks_dock_h
#define mavericks_dock_h

#import <stdbool.h>
#import <stdint.h>

typedef struct {
    bool classic;       // the dark iOS 6 shelf instead of the Mavericks one
    bool dark;          // a dark Mavericks shelf
    bool followsMode;   // dark in dark mode only
    bool followsIcons;  // dark with dark icons only, whatever the mode
    bool glassy;        // a glassy Mavericks shelf in the color of tinted icons
    bool glassOnly;     // glassy with clear and tinted icons only
    bool labels;        // the apps' names on the shelf
    bool font;          // the names of all icons in the font of iOS 6
} MavericksDockOptions;

// Session open. Puts the shelf at the back of dock (an SBDockView whose own
// background is already gone), or replaces the one there. icons is the dock's
// icon list.
bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, MavericksDockOptions options);
// Puts labels and font back as well. True when no shelf is left in dock.
bool mavericks_dock_remove_shelf(uint64_t dock);

#endif
