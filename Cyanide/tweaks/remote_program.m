//
//  remote_program.m
//  A value that is only known later travels through a slot of memory in
//  SpringBoard: one NSInvocation writes its result there, and another copies it
//  into an argument.
//

#import "remote_program.h"
#import "remote_objc.h"
#import "../TaskRop/RemoteCall.h"

enum { kRPSlotSize = 64, kRPMostIcons = 128, kRPWriteChunk = 0x4000, kRPScratchSize = 4096 };

// Makes the calls of the big program inside SpringBoard, from a list of numbers.
// A remote call takes milliseconds, and making each NSInvocation from here takes
// about five of them, thousands in all. "pool" is the list of everything made so
// far, and objects are named by their place in it.
static NSString *const kRPLoader = @R"PROGRAM(
[find]
scanner scanUpToCharactersFromSet:intoString: spaces word:p&
object = @NSExpression expressionForFunction:selectorName:arguments: anything word none
selector:: = object selector

[nextMade]
scanner scanLongLong: number:q&
made = pool objectAtIndex: number

[nextObject]
scanner scanLongLong: number:q&
object = pool objectAtIndex: number

[signature]
scanner scanUpToCharactersFromSet:intoString: spaces word:p&
text:p = word UTF8String
object = @NSMethodSignature signatureWithObjCTypes: text:*
pool addObject: object

[call]
do nextObject
made = @NSInvocation invocationWithMethodSignature: object
pool addObject: made
do find
made setSelector: selector

[argument]
do nextMade
do nextObject
scanner scanLongLong: address:q&
scanner scanLongLong: number:q&
made setArgument:atIndex: address:^ number

[choice]
do nextMade
do find
scanner scanLongLong: number:q&
made setArgument:atIndex: selector:p& number

[array]
object = @NSMutableArray array
pool addObject: object

[member]
do nextMade
do nextObject
made addObject: object
)PROGRAM";

static const NSInteger kRPUnknown = -1;
static const NSInteger kRPNewCall = 1 << 20, kRPNewArray = 1 << 21;   // see addCall

// Something a line can name: a slot, or an object that is in the pool.
@interface RPValue : NSObject
@property (nonatomic) char type;
@property (nonatomic) uint64_t slot;
@property (nonatomic) NSInteger place;
@end
@implementation RPValue
@end

// One NSInvocation to make. An argument is bytes, a place in the pool, or the
// name of a selector.
@interface RPCall : NSObject
@property (nonatomic, copy) NSString *selector, *types;
@property (nonatomic) NSInteger place;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, id> *arguments;
@end
@implementation RPCall
@end

@implementation RemoteProgram {
    uint64_t _pool, _memory, _usedMemory, _scratch;
    NSInteger _count;       // of the objects in the pool
    NSDictionary<NSString *, NSString *> *_settings;
    NSMutableDictionary<NSString *, RPValue *> *_values;
    NSMutableDictionary<NSString *, NSNumber *> *_selectors, *_signatures;
    NSMutableArray<RPCall *> *_calls;                       // not made yet
    NSMutableArray<NSArray<NSNumber *> *> *_arrays;         // not made yet
    NSMutableArray<NSNumber *> *_section;                   // places of its calls
    bool _hasLoader;
    uint64_t _loaderObject, _loaderScanner, _loaderRun;
    NSArray<NSString *> *_loaderSteps;
    NSMutableDictionary<NSString *, NSNumber *> *_loaderRounds;
}

- (instancetype)initWithPool:(uint64_t)pool memory:(uint64_t)memory
{
    if ((self = [super init])) {
        _pool = pool;
        _memory = memory;
        _values = [NSMutableDictionary dictionary];
        _selectors = [NSMutableDictionary dictionary];
        _signatures = [NSMutableDictionary dictionary];
        _calls = [NSMutableArray array];
        _arrays = [NSMutableArray array];
    }
    return self;
}

- (void)fail:(NSString *)problem
{
    if (!_problem) _problem = problem;
}

- (void)checkCall
{
    if (!r_last_call_ok()) [self fail:@"SpringBoard stopped answering"];
}

- (void)setPlace:(NSInteger)place forName:(NSString *)name
{
    RPValue *value = [RPValue new];
    value.type = '@';
    value.place = place;
    _values[name] = value;
}

// Only between two batches of calls: a batch takes the places after it.
- (void)addObject:(uint64_t)object named:(NSString *)name
{
    if (!r_is_objc_ptr(object)) return [self fail:[@"no " stringByAppendingString:name]];
    r_msg2(_pool, "addObject:", object, 0, 0, 0);
    [self checkCall];
    [self setPlace:_count++ forName:name];
}

- (uint64_t)memoryOfSize:(uint64_t)size
{
    uint64_t at = _memory + _usedMemory;
    _usedMemory += (size + 15) & ~15ULL;
    if (_usedMemory <= kRPMemorySize) return at;
    [self fail:@"the program is too long"];
    return _memory;
}

// One remote call instead of the three of r_sel and r_class, for about 130 names.
- (uint64_t)lookUp:(NSString *)name with:(const char *)function
{
    if (!_scratch) _scratch = [self memoryOfSize:kRPScratchSize];
    const char *text = name.UTF8String;
    if (strlen(text) >= kRPScratchSize || !remote_write(_scratch, text, strlen(text) + 1)) return 0;
    return r_dlsym_call(R_TIMEOUT, function, _scratch, 0, 0, 0, 0, 0, 0, 0);
}

- (uint64_t)selectorNamed:(NSString *)name
{
    uint64_t selector = _selectors[name].unsignedLongLongValue;
    if (!selector) {
        selector = [self lookUp:name with:"sel_registerName"];
        if (!selector) [self fail:@"SpringBoard stopped answering"];
        _selectors[name] = @(selector);
    }
    return selector;
}

static NSString *rp_encoding(char type)
{
    switch (type) {
        case 'p': return @"@";
        case '^': return @"^v";
        case 'P': return @"{CGPoint=dd}";
        case 'V': return @"{?=ddd}";
        case 'R': return @"{CGRect={CGPoint=dd}{CGSize=dd}}";
        case 'T': return @"{CGAffineTransform=dddddd}";
        default: return [NSString stringWithFormat:@"%c", type];
    }
}

// Calls and arrays get their places in the pool when they are made. Until then,
// they are kRPNewCall and kRPNewArray plus their number among the new ones.
- (RPCall *)addCall:(NSString *)selector types:(NSString *)types target:(NSInteger)target
{
    RPCall *call = [RPCall new];
    call.selector = selector;
    call.types = types;
    call.place = (NSInteger)_calls.count;       // among the new calls, for now
    call.arguments = [NSMutableDictionary dictionary];
    if (target != kRPUnknown) call.arguments[@0] = @(target);
    [_calls addObject:call];
    return call;
}

- (void)addCopyOf:(uint64_t)slot toArgument:(uint64_t)index of:(RPCall *)call
{
    RPCall *copy = [self addCall:@"setArgument:atIndex:" types:@"v@:^vq" target:kRPNewCall + call.place];
    copy.arguments[@2] = [NSData dataWithBytes:&slot length:sizeof(slot)];
    copy.arguments[@3] = [NSData dataWithBytes:&index length:sizeof(index)];
    [_section addObject:@(kRPNewCall + copy.place)];
}

- (RPValue *)valueNamed:(NSString *)name
{
    RPValue *value = _values[name];
    if (!value) [self fail:[@"unknown name " stringByAppendingString:name]];
    return value;
}

// Adds "target selector arguments" to the section, and the storing of its result.
- (void)addCallOf:(NSString *)selector target:(NSString *)targetName arguments:(NSArray<NSString *> *)arguments result:(NSString *)result
{
    RPValue *target = [self valueNamed:targetName];
    RPValue *output = result ? [self valueNamed:result] : nil;
    if (_problem) return;
    NSMutableString *types = [NSMutableString stringWithFormat:@"%@@:", output ? rp_encoding(output.type) : @"v"];
    RPCall *call = [self addCall:selector types:@"" target:target.place];
    if (target.place == kRPUnknown) [self addCopyOf:target.slot toArgument:0 of:call];
    for (NSUInteger i = 0; i < arguments.count; i++) {
        NSString *argument = arguments[i];
        char type = '@';
        double numbers[6] = { 0 };
        uint64_t word = 0;
        id constant = nil;
        unichar first = [argument characterAtIndex:0];
        if (first == '(') {
            NSArray *parts = [[argument substringWithRange:NSMakeRange(1, argument.length - 2)] componentsSeparatedByString:@","];
            for (NSUInteger n = 0; n < parts.count && n < 6; n++) numbers[n] = [parts[n] doubleValue];
            type = parts.count == 2 ? 'P' : parts.count == 4 ? 'R' : 'T';
            constant = [NSData dataWithBytes:numbers length:parts.count * sizeof(double)];
        } else if (first == ':') {
            type = ':';
            constant = [argument substringFromIndex:1];
        } else if ([argument isEqualToString:@"YES"] || [argument isEqualToString:@"NO"]) {
            type = 'B';
            word = [argument isEqualToString:@"YES"];
        } else if (first == '-' || (first >= '0' && first <= '9')) {
            bool whole = ![argument containsString:@"."];
            type = whole ? 'q' : 'd';
            word = (uint64_t)argument.longLongValue;
            numbers[0] = argument.doubleValue;
            if (!whole) constant = [NSData dataWithBytes:numbers length:sizeof(double)];
        } else if ([argument hasSuffix:@"&"]) {
            // where the value is, for a method that sets it
            type = '^';
            word = [self valueNamed:[argument componentsSeparatedByString:@":"][0]].slot;
            if (_problem) return;
        } else if (![argument isEqualToString:@"nil"]) {
            // name, or name:type to read the same bytes as another type
            NSRange colon = first == '\'' ? NSMakeRange(NSNotFound, 0) : [argument rangeOfString:@":"];
            RPValue *value = [self valueNamed:colon.length ? [argument substringToIndex:colon.location] : argument];
            if (_problem) return;
            type = colon.length ? (char)[argument characterAtIndex:colon.location + 1] : value.type;
            if (value.place == kRPUnknown) {
                [types appendString:rp_encoding(type)];
                [self addCopyOf:value.slot toArgument:i + 2 of:call];
                continue;
            }
            constant = @(value.place);
        }
        [types appendString:rp_encoding(type)];
        call.arguments[@(i + 2)] = constant ?: [NSData dataWithBytes:&word length:sizeof(word)];
    }
    call.types = types;
    [_section addObject:@(kRPNewCall + call.place)];
    if (output) {
        uint64_t slot = output.slot;
        RPCall *store = [self addCall:@"getReturnValue:" types:@"v@:^v" target:kRPNewCall + call.place];
        store.arguments[@2] = [NSData dataWithBytes:&slot length:sizeof(slot)];
        [_section addObject:@(kRPNewCall + store.place)];
    }
}

- (NSInteger)addArray:(NSArray<NSNumber *> *)places
{
    [_arrays addObject:places];
    return kRPNewArray + (NSInteger)_arrays.count - 1;
}

- (void)addLine:(NSString *)line once:(BOOL)once
{
    NSMutableArray<NSString *> *words = [[line componentsSeparatedByString:@" "] mutableCopy];
    if ([words[0] isEqualToString:@"do"]) {
        NSArray<NSString *> *parts = [words[1] componentsSeparatedByString:@"["];
        if (parts.count > 1) {
            NSString *index = [[parts[1] substringToIndex:parts[1].length - 1] stringByAppendingString:@":q"];
            [self addCallOf:@"objectAtIndex:" target:parts[0] arguments:@[index] result:@"section"];
        }
        return [self addCallOf:@"makeObjectsPerformSelector:" target:parts.count > 1 ? @"section" : parts[0]
                     arguments:@[@":invoke"] result:nil];
    }
    if ([words[0] isEqualToString:@"each"]) {
        // An array that holds the section many times. Rounds after the last icon
        // find nil and do nothing.
        NSString *many = [words[1] stringByAppendingString:@"*"];
        if (!_values[many]) {
            NSMutableArray *rounds = [NSMutableArray array];
            NSNumber *section = @([self valueNamed:words[1]].place);
            while (rounds.count < kRPMostIcons) [rounds addObject:section];
            [self setPlace:[self addArray:rounds] forName:many];
        }
        return [self addCallOf:@"makeObjectsPerformSelector:withObject:" target:many
                     arguments:@[@":makeObjectsPerformSelector:", @":invoke"] result:nil];
    }

    NSString *result = nil;
    if ([words[1] isEqualToString:@"="]) {
        result = [words[0] componentsSeparatedByString:@":"][0];
        [words removeObjectsInRange:NSMakeRange(0, 2)];
        if ([words[0] isEqualToString:@"pick"]) {
            [words removeObjectAtIndex:0];
            NSMutableArray<NSNumber *> *sections = [NSMutableArray array];
            for (NSString *name in words) [sections addObject:@([self valueNamed:name].place)];
            return [self setPlace:[self addArray:sections] forName:result];
        }
    }
    [self addCallOf:words[1] target:words[0] arguments:[words subarrayWithRange:NSMakeRange(2, words.count - 2)] result:result];
    if (once && result && [self valueNamed:result].type == '@') {
        [self addCallOf:@"addObject:" target:@"pool" arguments:@[result] result:nil];
        // The pool is the only owner of what new and init return.
        if ([words[1] isEqualToString:@"new"] || [words[1] hasPrefix:@"init"]) {
            [self addCallOf:@"release" target:result arguments:@[] result:nil];
        }
    }
}

// Lines whose settings are off are gone after this.
- (NSArray<NSString *> *)linesOf:(NSString *)program
{
    for (NSString *name in [_settings.allKeys sortedArrayUsingComparator:^(NSString *a, NSString *b) { return [@(b.length) compare:@(a.length)]; }]) {
        program = [program stringByReplacingOccurrencesOfString:[@"$" stringByAppendingString:name] withString:_settings[name]];
    }
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *full in [program componentsSeparatedByString:@"\n"]) {
        NSString *line = full;
        while ([line hasPrefix:@"+"] || [line hasPrefix:@"-"]) {
            NSUInteger space = [line rangeOfString:@" "].location;
            NSString *setting = _settings[[line substringWithRange:NSMakeRange(1, space - 1)]];
            if (!setting) [self fail:[@"unknown setting in " stringByAppendingString:full]];
            line = [setting isEqualToString:@"YES"] == [line hasPrefix:@"+"] ? [line substringFromIndex:space + 1] : @"";
        }
        if (line.length && ![line hasPrefix:@"#"]) [lines addObject:line];
    }
    return lines;
}

// Slots for all results, because a section can use what a later one sets. Then
// the classes and strings, which have to be in the pool before a batch. All
// strings go over as one, which SpringBoard splits.
- (void)prepare:(NSArray<NSString *> *)lines
{
    RPValue *(^slot)(char) = ^(char type) {
        RPValue *value = [RPValue new];
        value.type = type;
        value.slot = [self memoryOfSize:kRPSlotSize];
        value.place = kRPUnknown;
        return value;
    };
    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    // Set by "do", and by makeInSpringBoard.
    for (NSString *name in @[@"section", @"scanner"]) if (!_values[name]) _values[name] = slot('p');
    for (NSString *line in lines) {
        NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
        if (words.count > 3 && [words[1] isEqualToString:@"="] && ![words[2] isEqualToString:@"pick"]) {
            NSString *name = [words[0] componentsSeparatedByString:@":"][0];
            RPValue *value = _values[name];
            if (!value) _values[name] = value = slot('@');
            if (words[0].length > name.length + 1) value.type = (char)[words[0] characterAtIndex:name.length + 1];
        }
        for (NSString *word in words) {
            if (_values[word]) continue;
            if ([word hasSuffix:@"&"]) {
                NSArray<NSString *> *parts = [word componentsSeparatedByString:@":"];
                if (!_values[parts[0]]) _values[parts[0]] = slot((char)[parts[1] characterAtIndex:0]);
                continue;
            }
            if ([word hasPrefix:@"@"]) {
                [self addObject:[self lookUp:[word substringFromIndex:1] with:"objc_getClass"] named:word];
            } else if ([word hasPrefix:@"'"]) {
                [strings addObject:[word substringWithRange:NSMakeRange(1, word.length - 2)]];
                _values[word] = [RPValue new];
                _values[word].type = '@';
            }
        }
    }
    if (!strings.count || _problem) return;
    uint64_t list = [self listOf:strings separatedBy:@"\n"];
    if (!list) return;
    r_msg2(_pool, "addObjectsFromArray:", list, 0, 0, 0);
    [self checkCall];
    for (NSString *string in strings) _values[[NSString stringWithFormat:@"'%@'", string]].place = _count++;
}

- (void)compile:(NSString *)program settings:(NSDictionary<NSString *, NSString *> *)settings
{
    _settings = settings;
    NSArray<NSString *> *lines = [self linesOf:program];
    [self prepare:lines];
    NSString *name = nil;
    BOOL once = NO;
    for (NSString *line in [lines arrayByAddingObject:@"[]"]) {
        if (_problem) return;
        if (![line hasPrefix:@"["]) {
            [self addLine:line once:once];
            continue;
        }
        if (name) {
            NSInteger section = [self addArray:_section];
            RPCall *run = [self addCall:@"makeObjectsPerformSelector:" types:@"v@::" target:section];
            run.arguments[@2] = @"invoke";
            if (_values[name]) return [self fail:[@"two things are named " stringByAppendingString:name]];
            [self setPlace:section forName:name];
            [self setPlace:kRPNewCall + run.place forName:[name stringByAppendingString:@"!"]];
            if (once) [self runOnce:name];
        }
        NSArray<NSString *> *parts = [[line substringWithRange:NSMakeRange(1, line.length - 2)] componentsSeparatedByString:@" "];
        name = parts[0];
        once = parts.count > 1;
        _section = [NSMutableArray array];
    }
    [self make];
}

- (void)runOnce:(NSString *)name
{
    // The objects it sets, in the order it adds them to the pool.
    NSMutableArray<NSString *> *results = [NSMutableArray array];
    for (NSString *key in _values) if (_values[key].slot && _values[key].type == '@') [results addObject:key];
    NSMutableDictionary<NSNumber *, NSString *> *bySlot = [NSMutableDictionary dictionary];
    for (NSString *key in results) bySlot[@(_values[key].slot)] = key;
    NSMutableArray<NSString *> *set = [NSMutableArray array];
    for (NSNumber *member in _section) {
        RPCall *call = _calls[(NSUInteger)(member.integerValue - kRPNewCall)];
        if (![call.selector isEqualToString:@"getReturnValue:"]) continue;
        NSString *key = bySlot[@(*(const uint64_t *)[call.arguments[@2] bytes])];
        if (key) [set addObject:key];
    }
    [self make];
    uint64_t run = [self objectAt:[self valueNamed:[name stringByAppendingString:@"!"]].place];
    if (_problem) return;
    r_perform_main(run, [self selectorNamed:@"invoke"], 0, true);
    [self checkCall];
    for (NSString *key in set) [self setPlace:_count++ forName:key];
}

- (uint64_t)objectAt:(NSInteger)place
{
    uint64_t object = r_msg2(_pool, "objectAtIndex:", (uint64_t)place, 0, 0, 0);
    if (!r_is_objc_ptr(object)) [self fail:@"SpringBoard stopped answering"];
    return object;
}

#pragma mark Making the calls

// Makes everything that is only planned so far.
- (void)make
{
    if (_problem || !_calls.count) return;
    NSMutableArray<NSString *> *types = [NSMutableArray array];
    for (RPCall *call in _calls) {
        if (_signatures[call.types]) continue;
        _signatures[call.types] = @(_count + (NSInteger)types.count);
        [types addObject:call.types];
    }
    NSInteger firstCall = _count + (NSInteger)types.count, firstArray = firstCall + (NSInteger)_calls.count;
    NSInteger (^final)(NSInteger) = ^(NSInteger place) {
        return place >= kRPNewArray ? place - kRPNewArray + firstArray : place >= kRPNewCall ? place - kRPNewCall + firstCall : place;
    };
    for (NSString *name in _values) _values[name].place = final(_values[name].place);
    if (_hasLoader) [self makeInSpringBoard:types final:final];
    else [self makeFromHere:types final:final];
    _count = firstArray + (NSInteger)_arrays.count;
    [_calls removeAllObjects];
    [_arrays removeAllObjects];
}

- (void)makeFromHere:(NSArray<NSString *> *)types final:(NSInteger (^)(NSInteger))final
{
    // An array of these objects, which also keeps them.
    uint64_t (^array)(NSArray<NSNumber *> *) = ^uint64_t(NSArray<NSNumber *> *objects) {
        uint64_t pointers[kRPScratchSize / sizeof(uint64_t)];
        if (objects.count > sizeof(pointers) / sizeof(pointers[0])) return 0;
        for (NSUInteger i = 0; i < objects.count; i++) {
            pointers[i] = objects[i].unsignedLongLongValue;
            if (!r_is_objc_ptr(pointers[i])) return 0;
        }
        if (!remote_write(self->_scratch, pointers, objects.count * sizeof(uint64_t))) return 0;
        return r_msg2(r_class("NSMutableArray"), "arrayWithObjects:count:", self->_scratch, objects.count, 0, 0);
    };
    NSMutableArray<NSNumber *> *made = [NSMutableArray array];      // from place _count on
    uint64_t (^object)(NSNumber *) = ^uint64_t(NSNumber *number) {
        NSInteger place = final(number.integerValue) - self->_count;
        return place >= 0 ? made[(NSUInteger)place].unsignedLongLongValue : [self objectAt:place + self->_count];
    };
    for (NSString *type in types) {
        uint64_t text = r_alloc_str(type.UTF8String);
        [made addObject:@(r_msg2(r_class("NSMethodSignature"), "signatureWithObjCTypes:", text, 0, 0, 0))];
        r_free(text);
    }
    for (RPCall *call in _calls) {
        uint64_t selector = [self selectorNamed:call.selector];
        uint64_t invocation = r_msg2(r_class("NSInvocation"), "invocationWithMethodSignature:", object(_signatures[call.types]), 0, 0, 0);
        if (!r_is_objc_ptr(invocation)) return [self fail:@"a call could not be made"];
        r_msg2(invocation, "setSelector:", selector, 0, 0, 0);
        [self checkCall];
        [made addObject:@(invocation)];
    }
    for (NSArray<NSNumber *> *members in _arrays) {
        NSMutableArray<NSNumber *> *objects = [NSMutableArray array];
        for (NSNumber *member in members) [objects addObject:@(object(member))];
        [made addObject:@(array(objects))];
    }
    for (RPCall *call in _calls) {
        for (NSNumber *index in call.arguments) {
            if (_problem) return;
            id argument = call.arguments[index];
            uint64_t pointer = [argument isKindOfClass:NSNumber.class] ? object(argument)
                             : [argument isKindOfClass:NSString.class] ? [self selectorNamed:argument] : 0;
            NSData *bytes = pointer ? [NSData dataWithBytes:&pointer length:sizeof(pointer)] : argument;
            if (!remote_write(_scratch, bytes.bytes, bytes.length)) [self fail:@"SpringBoard's memory could not be written"];
            r_msg2(object(@(kRPNewCall + call.place)), "setArgument:atIndex:", _scratch, index.unsignedLongLongValue, 0, 0);
            [self checkCall];
        }
    }
    uint64_t all = array(made);
    if (!r_is_objc_ptr(all)) return [self fail:@"the loader could not be made"];
    r_msg2(_pool, "addObjectsFromArray:", all, 0, 0, 0);
    [self checkCall];
}

// The same through kRPLoader: one string goes over, and SpringBoard does the rest.
- (void)makeInSpringBoard:(NSArray<NSString *> *)types final:(NSInteger (^)(NSInteger))final
{
    NSMutableArray<NSString *> *words = [types mutableCopy];
    void (^write)(uint64_t) = ^(uint64_t number) { [words addObject:[NSString stringWithFormat:@"%llu", number]]; };
    for (RPCall *call in _calls) {
        write(_signatures[call.types].unsignedLongLongValue);
        [words addObject:call.selector];
    }
    NSMutableData *constants = [NSMutableData data];
    uint64_t base = _memory + _usedMemory;
    NSUInteger arguments = 0, choices = 0, members = 0;
    for (RPCall *call in _calls) {
        for (NSNumber *index in call.arguments) {
            id argument = call.arguments[index];
            if ([argument isKindOfClass:NSString.class]) continue;
            bool isObject = [argument isKindOfClass:NSNumber.class];
            write((uint64_t)final(kRPNewCall + call.place));
            write(isObject ? (uint64_t)final([argument integerValue]) : 0);
            write(isObject ? _loaderObject : base + constants.length);
            write(index.unsignedLongLongValue);
            if (!isObject) [constants appendData:argument];
            arguments++;
        }
    }
    for (RPCall *call in _calls) {
        for (NSNumber *index in call.arguments) {
            id argument = call.arguments[index];
            if (![argument isKindOfClass:NSString.class]) continue;
            write((uint64_t)final(kRPNewCall + call.place));
            [words addObject:argument];
            write(index.unsignedLongLongValue);
            choices++;
        }
    }
    for (NSUInteger i = 0; i < _arrays.count; i++) {
        for (NSNumber *member in _arrays[i]) {
            write((uint64_t)final(kRPNewArray + (NSInteger)i));
            write((uint64_t)final(member.integerValue));
            members++;
        }
    }
    if (_problem) return;
    uint64_t at = [self memoryOfSize:constants.length];
    if (_problem) return;
    if (![self write:constants to:at]) return [self fail:@"SpringBoard's memory could not be written"];

    uint64_t text = [self textOf:[words componentsJoinedByString:@" "]];
    if (!text) return [self fail:@"the program could not be sent"];
    uint64_t scanner = r_msg2(r_class("NSScanner"), "alloc", 0, 0, 0, 0);
    if (scanner) scanner = r_msg2(scanner, "initWithString:", text, 0, 0, 0);
    r_release(text);
    if (!r_is_objc_ptr(scanner) || !remote_write64(_loaderScanner, scanner)) [self fail:@"the program could not be sent"];
    // Arguments refer to calls and arrays by their places, so those come first.
    NSArray<NSNumber *> *rounds = @[@(types.count), @(_calls.count), @(_arrays.count), @(arguments), @(choices), @(members)];
    for (NSUInteger i = 0; i < rounds.count && !_problem; i++) {
        uint64_t count = rounds[i].unsignedLongLongValue;
        if (count) [self runLoader:_loaderSteps[i] rounds:count];
    }
    r_release(scanner);
}

// The bytes are written in pieces, because a long write can fail.
- (bool)write:(NSData *)data to:(uint64_t)address
{
    for (NSUInteger at = 0; at < data.length; at += kRPWriteChunk) {
        if (!remote_write(address + at, (const uint8_t *)data.bytes + at, MIN(kRPWriteChunk, data.length - at))) return false;
    }
    return true;
}

- (uint64_t)textOf:(NSString *)string
{
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    uint64_t buffer = r_dlsym_call(R_TIMEOUT, "malloc", data.length, 0, 0, 0, 0, 0, 0, 0);
    if (!buffer) return 0;
    uint64_t text = 0;
    if ([self write:data to:buffer]) {
        text = r_msg2(r_class("NSString"), "alloc", 0, 0, 0, 0);
        if (text) text = r_msg2(text, "initWithBytes:length:encoding:", buffer, data.length, NSUTF8StringEncoding, 0);
    }
    r_free(buffer);
    return r_is_objc_ptr(text) ? text : 0;
}

// An autoreleased array of these strings.
- (uint64_t)listOf:(NSArray<NSString *> *)strings separatedBy:(NSString *)separator
{
    uint64_t text = [self textOf:[strings componentsJoinedByString:separator]], between = r_nsstr_retained(separator.UTF8String);
    uint64_t list = text && between ? r_msg2(text, "componentsSeparatedByString:", between, 0, 0, 0) : 0;
    r_release(text);
    r_release(between);
    if (!r_is_objc_ptr(list)) [self fail:@"the program could not be sent"];
    return r_is_objc_ptr(list) ? list : 0;
}

- (void)runLoader:(NSString *)step rounds:(uint64_t)count
{
    // The list with this step in it many times, doubled until it is long enough.
    uint64_t list = _loaderRounds[step].unsignedLongLongValue;
    uint64_t length = _loaderRounds[[step stringByAppendingString:@"#"]].unsignedLongLongValue;
    for (; length < count && !_problem; length *= 2) {
        r_msg2(list, "addObjectsFromArray:", list, 0, 0, 0);
        [self checkCall];
    }
    _loaderRounds[step] = @(list);
    _loaderRounds[[step stringByAppendingString:@"#"]] = @(length);
    if (_problem) return;
    uint64_t some = r_msg2(list, "subarrayWithRange:", 0, count, 0, 0);
    if (!r_is_objc_ptr(some) || !r_invocation_invoke_main(_loaderRun, some)) [self fail:@"SpringBoard stopped answering"];
}

- (bool)install:(NSString *)program settings:(NSDictionary<NSString *, NSString *> *)settings
{
    // Objects with their own retain and release are autoreleased by a function
    // that reads the code it returns to. After r_msg2 there is none: that read
    // looks like the end of the call, and the result is junk. An invocation is
    // a real caller.
    [self addObject:r_msg2_main(r_class("NSCharacterSet"), "whitespaceCharacterSet", 0, 0, 0, 0) named:@"spaces"];
    [self addObject:r_msg2(r_class("NSArray"), "array", 0, 0, 0, 0) named:@"none"];
    [self addObject:r_msg2(r_class("NSExpression"), "expressionForEvaluatedObject", 0, 0, 0, 0) named:@"anything"];
    [self compile:kRPLoader settings:@{}];
    if (_problem) return false;
    _loaderObject = [self valueNamed:@"object"].slot;
    _loaderScanner = [self valueNamed:@"scanner"].slot;
    _loaderSteps = @[@"signature", @"call", @"array", @"argument", @"choice", @"member"];
    _loaderRounds = [NSMutableDictionary dictionary];
    uint64_t invoke = [self selectorNamed:@"invoke"];
    _loaderRun = r_invocation_retained(_pool, "makeObjectsPerformSelector:", &invoke, sizeof(invoke));
    if (!_loaderRun) [self fail:@"SpringBoard stopped answering"];
    for (NSString *step in _loaderSteps) {
        if (_problem) break;
        uint64_t list = r_msg2(r_class("NSMutableArray"), "arrayWithObject:",
                               [self objectAt:[self valueNamed:[step stringByAppendingString:@"!"]].place], 0, 0, 0);
        NSString *name = [step stringByAppendingString:@"*"];
        [self addObject:list named:name];
        _loaderRounds[step] = @(list);
        _loaderRounds[[step stringByAppendingString:@"#"]] = @1;
    }
    _hasLoader = true;
    [self compile:program settings:settings];
    r_release(_loaderRun);
    return !_problem;
}

@end
