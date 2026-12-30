//
//  home_screens.h
//  The Home Screens of SpringBoard, and the checks for what this iOS version has.
//

#ifndef home_screens_h
#define home_screens_h

#import <stdbool.h>
#import <stdint.h>

typedef struct {
    uint64_t manager, root, dock;       // the Dock only if it floats above the Home Screen
    double top;                         // the height of the status bar
} HomeScreen;

// A foldable iPhone has one on each display, the outer one first. Returns 0 to 2.
int home_screens_find(HomeScreen screens[2]);

// A missing method would end SpringBoard, so everything private is checked first.
bool home_screens_has(const char *class, const char *selector);

// A stored program leaves its last section, which takes the program out, under a
// key in the main thread's dictionary.
bool home_screens_has_stored(const char *key);

// Runs what is under this key. True when nothing is left.
bool home_screens_run_off(const char *key);

#endif
