//
//  mavericks_dock.h
//  The static shelf of Mavericks Dock by Ben Weaver, drawn over RemoteCall.
//

#ifndef mavericks_dock_h
#define mavericks_dock_h

#import <stdbool.h>
#import <stdint.h>

// Session open. Puts the shelf at the back of dock (an SBDockView whose own
// background is already gone), or replaces the one there. icons is the dock's
// icon list. classic: the dark iOS 6 shelf instead of the Mavericks one.
bool mavericks_dock_show_shelf(uint64_t dock, uint64_t icons, bool classic);
// True when no shelf is left in dock.
bool mavericks_dock_remove_shelf(uint64_t dock);

#endif
