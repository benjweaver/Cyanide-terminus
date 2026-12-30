//
//  remote_program.h
//  Turns a text of Objective-C calls into NSInvocations stored in SpringBoard.
//
//  Cyanide can't put code into SpringBoard, but it can make NSInvocations there,
//  and SpringBoard's own timers, gestures, and notifications can run them. So a
//  whole tweak can be such a program. Once it is stored, it doesn't need Cyanide.
//
//  A line is one call:      result:type = target selector argument...
//  Types are @ (an object, the default), p (an object that is not ours to keep),
//  q (integer), d (double), B (BOOL), P (point), R (rectangle), and V (three
//  doubles). A name keeps its type and its last value. A call to nil does
//  nothing, but its result is not nil: it is what the same call returned before.
//    $name            a setting
//    +name, -name     at the start of a line: only if that setting is on, or off
//    [name once]      runs once, and the objects it sets are kept
//    name&            as an argument: a pointer to that value
//    name!            an NSInvocation that runs the section "name"
//    list = pick a b  the sections a and b as elements 0 and 1 of an array
//    do a             runs the section a
//    do list[number]  runs one element of list
//    each a           runs the section a often enough for every icon
//

#import <Foundation/Foundation.h>

enum { kRPMemorySize = 1 << 16 };

@interface RemoteProgram : NSObject
@property (nonatomic, readonly) NSString *problem;
// pool: an NSMutableArray that keeps everything. memory: kRPMemorySize bytes.
- (instancetype)initWithPool:(uint64_t)pool memory:(uint64_t)memory;
- (void)addObject:(uint64_t)object named:(NSString *)name;
- (bool)install:(NSString *)program settings:(NSDictionary<NSString *, NSString *> *)settings;
@end
