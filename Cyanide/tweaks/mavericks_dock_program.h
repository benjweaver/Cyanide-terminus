//
//  mavericks_dock_program.h
//  What Mavericks Dock does in SpringBoard, as a list of Objective-C calls.
//  remote_program.h describes the language.
//
//  The shared part comes first, then the part for a Home Screen with its number
//  in place of each ~ (a foldable iPhone has two), and then the end.
//
//  The script version has the same program: Cyanide/mavericks-dock.js in
//  https://github.com/benjweaver/mavericks-dock.
//

#ifndef mavericks_dock_program_h
#define mavericks_dock_program_h

#import <Foundation/Foundation.h>

static NSString *const kMavericksDockShared = @R"PROGRAM(
[setup once]
center = @NSNotificationCenter defaultCenter
main = @NSThread mainThread
store = main threadDictionary
app = @UIApplication sharedApplication
row = @UIView new
rowLayer = row layer
isIcon = @NSPredicate predicateWithFormat: 'class.description=="SBIconView"&&hidden==0&&alpha>0.01'
isApp = @NSPredicate predicateWithFormat: 'icon.isApplicationIcon==1'
isFull = @NSPredicate predicateWithFormat: '@count>0'
isSide = @NSPredicate predicateWithFormat: '$side'
isLeft = @NSPredicate predicateWithFormat: '$toTheLeft'
isFlat = @NSPredicate predicateWithFormat: 'side==1||tall<base-top+6'
notFlat = @NSPredicate predicateWithFormat: 'flat==0'
+plate hasBack = @NSPredicate predicateWithFormat: '_background!=nil'
getBase = @NSExpression expressionWithFormat: 'row.frame.origin.y+row.bounds.#size.height+mates.@max.layer.position.y-lead.position.y'
getTop = @NSExpression expressionWithFormat: 'base-row.bounds.#size.height*$above'
getTall = @NSExpression expressionWithFormat: 'min({$bottom-top,row.bounds.#size.height*$height})'
getInset = @NSExpression expressionWithFormat: '$inset'
getLeft = @NSExpression expressionWithFormat: '$left+inset'
getWide = @NSExpression expressionWithFormat: '$width-2*inset'
getDeep = @NSExpression expressionWithFormat: 'tall-base+top-$rim'
getScale = @NSExpression expressionWithFormat: 'tall/$art'
getLong = @NSExpression expressionWithFormat: 'wide*$art/tall'
getMidX = @NSExpression expressionWithFormat: 'left+wide/2'
getMidY = @NSExpression expressionWithFormat: 'top+tall/2'
getFlip = @NSExpression expressionWithFormat: 'TERNARY(onLeft==1,-1,1)'
-float getSideX = @NSExpression expressionWithFormat: 'row.frame.origin.x-lead.position.x+mates.@min.layer.position.x-12'
-float getSideY = @NSExpression expressionWithFormat: 'row.frame.origin.y-lead.position.y+mates.@min.layer.position.y-12'
-float getSideWide = @NSExpression expressionWithFormat: 'mates.@max.layer.position.x-mates.@min.layer.position.x+row.bounds.#size.width+24'
-float getSideTall = @NSExpression expressionWithFormat: 'mates.@max.layer.position.y-mates.@min.layer.position.y+row.bounds.#size.height+24'
+pale palePanel = paleArt resizableImageWithCapInsets:resizingMode: (0,34,0,34) 1
+pale paleFlat = paleSideArt resizableImageWithCapInsets:resizingMode: (19,19,19,19) 1
+pale noPale = @NSPredicate predicateWithFormat: '!($paleIf)'
+dark darkPanel = darkArt resizableImageWithCapInsets:resizingMode: (0,34,0,34) 1
+dark darkFlat = darkSideArt resizableImageWithCapInsets:resizingMode: (19,19,19,19) 1
+dark noDark = @NSPredicate predicateWithFormat: '!($darkIf)'
+glassy glassyPanel = glassyArt resizableImageWithCapInsets:resizingMode: (0,34,0,34) 1
+glassy glassyFlat = glassySideArt resizableImageWithCapInsets:resizingMode: (19,19,19,19) 1
+glassy noGlassy = @NSPredicate predicateWithFormat: '!($glassyIf)'
+tinted tintPanel = tintArt resizableImageWithCapInsets:resizingMode: (0,34,0,34) 1
+tinted tintPanel = tintPanel imageWithRenderingMode: 2
+tinted tintFlat = tintSideArt resizableImageWithCapInsets:resizingMode: (19,19,19,19) 1
+tinted tintFlat = tintFlat imageWithRenderingMode: 2
+tinted noTint = @NSPredicate predicateWithFormat: '!($glassyIf&&home.iconImageAppearance.hasTintColor==1)'
+classic classicFlat = classicSideArt resizableImageWithCapInsets:resizingMode: (19,19,19,19) 1
+mirror getTurned = @NSExpression expressionWithFormat: 'base*2-middle'
+names getNamed = @NSExpression expressionWithFormat: 'plain-2'
+names getWanted = @NSExpression expressionWithFormat: 'TERNARY(deep>=15,TERNARY(flat==0,named,plain),plain)'
+names isNamed = @NSPredicate predicateWithFormat: 'wanted==now'
+names getShown = @NSPredicate predicateWithFormat: 'wanted==named'
+ink getDeeper = @NSExpression expressionWithFormat: 'deep+3'
+ink noInk = @NSPredicate predicateWithFormat: '!(($paleIf)&&deep>=15&&flat==0)'
+ink raw:p = @NSData alloc
+ink matrix = raw initWithBase64EncodedString:options: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAPwAAAAAAAAAAAACAPwAAgL8=' 0
+ink bytes:^ = matrix bytes
+ink type:^ = '{CAColorMatrix=ffffffffffffffffffff}' UTF8String
+ink matrix = @NSValue valueWithBytes:objCType: bytes type
+ink filter = @CAFilter filterWithType: 'colorMatrix'
+ink filter setValue:forKey: matrix 'inputColorMatrix'
+ink filters = @NSArray arrayWithObject: filter
+lamps isRunning = @NSPredicate predicateWithFormat: 'icon.application.processState.isRunning==1'
+lamps white = @UIColor whiteColor
+lamps blue = @UIColor colorWithRed:green:blue:alpha: 0.65 0.87 1.0 1.0
+lamps glow:^ = blue CGColor
+lamps one = @NSNumber numberWithInteger: 1
+lamps zero = @NSValue valueWithCGSize: (0,0)
+lamps getLampX = @NSExpression expressionWithFormat: 'TERNARY(onLeft==1,TERNARY(row.frame.origin.x-panel.frame.origin.x<row.bounds.#size.width,panel.frame.origin.x+3,row.frame.origin.x-4),TERNARY(panel.frame.origin.x+panel.bounds.#size.width-row.frame.origin.x<row.bounds.#size.width*2,panel.frame.origin.x+panel.bounds.#size.width-3,row.frame.origin.x+row.bounds.#size.width+4))'
+lamps getLampY = @NSExpression expressionWithFormat: 'TERNARY(flat==0&&row.frame.origin.y+row.bounds.#size.height*1.5>base,base+deep+$rim-1.5,row.frame.origin.y+row.bounds.#size.height+4)'
+bounce it:p = app notificationDispatcher
+bounce banners = it bannerDestination
+bounce memo = @NSMutableDictionary new
+bounce isNew = @NSPredicate predicateWithFormat: 'note!=nil&&name!=nil&&(past==nil||note!=past)'
+bounce isHit = @NSPredicate predicateWithFormat: 'icon.applicationBundleID==$name&&isEditing==0&&isDragging==0&&isShowingContextMenu==0'
+bounce getRise = @NSExpression expressionWithFormat: 'min({36,icon.bounds.#size.height*0.54})*TERNARY(onLeft==1,1,-1)'
+bounce getJumps = @NSExpression expressionWithFormat: '{0,rise,0,rise*0.44,0,rise*0.15,0}'
+bounce getTimes = @NSExpression expressionWithFormat: '{0,0.23,0.46,0.62,0.78,0.89,1}'
+bounce times = getTimes expressionValueWithObject:context: memo nil
+bounce out = @CAMediaTimingFunction functionWithName: 'easeOut'
+bounce in = @CAMediaTimingFunction functionWithName: 'easeIn'
+bounce curves = @NSMutableArray new
+bounce curves addObject: out
+bounce curves addObject: in
+bounce curves addObject: out
+bounce curves addObject: in
+bounce curves addObject: out
+bounce curves addObject: in
traits = @NSMutableArray new
traits addObject: @UITraitUserInterfaceStyle
+styles traits addObject: @SBSUITraitHomeScreenIconStyle

[nothing]

[nearby]
mates = icons self

+names [redraw]
+names center postNotificationName:object: 'UIContentSizeCategoryDidChangeNotification' app
)PROGRAM";

// One Dock.
static NSString *const kMavericksDockPart = @R"PROGRAM(
# "shelf" holds what is behind the icons, "front" what is before them. Both have
# the coordinates of the view that has the icons.
[make~ once]
+float dock~ = float~ self
-float dock~ = root~ dockView
+float host~ = dock~ mainPlatterView
+float list~ = dock~ userIconListView
+float +group crowd~ = list~ superview
+float -group crowd~ = list~ self
-float glass~ = dock~ backgroundView
-float list~ = dock~ dockListView
-float crowd~ = list~ self
-float host~ = list~ superview
facts~ = @NSMutableDictionary new
stock~ = @NSMutableDictionary new
shelf~ = @UIView new
front~ = @UIView new
front~ setUserInteractionEnabled: NO
front~ setAccessibilityElementsHidden: YES
panel~ = @UIView new
panel~ setUserInteractionEnabled: NO
panel~ setFrame: (0,0,100,$art)
side~ = @UIView new
side~ setUserInteractionEnabled: NO
side~ setFrame: (0,0,100,100)
shelf~ addSubview: panel~
shelf~ addSubview: side~
it:p = row layer
facts~ setValue:forKey: it 'row'
it:p = dock~ layer
facts~ setValue:forKey: it 'dock'
it:p = shelf~ layer
facts~ setValue:forKey: it 'shelf'
it:p = side~ layer
facts~ setValue:forKey: it 'panel'
facts~ setValue:forKey: manager~ 'home'
facts~ setValue:forKey: panel~ 'pane'
+classic classic~ = @UIImageView new
+classic classic~ setImage: classicArt
+classic classic~ setFrame: (0,0,100,$art)
+classic classic~ setAutoresizingMask: 18
+classic panel~ addSubview: classic~
+classic classicSide~ = @UIImageView new
+classic classicSide~ setImage: classicFlat
+classic classicSide~ setFrame: (0,0,100,100)
+classic classicSide~ setAutoresizingMask: 18
+classic side~ addSubview: classicSide~
+pale pale~ = @UIImageView new
+pale pale~ setImage: palePanel
+pale pale~ setFrame: (0,0,100,$art)
+pale pale~ setAutoresizingMask: 18
+pale panel~ addSubview: pale~
+pale paleSide~ = @UIImageView new
+pale paleSide~ setImage: paleFlat
+pale paleSide~ setFrame: (0,0,100,100)
+pale paleSide~ setAutoresizingMask: 18
+pale side~ addSubview: paleSide~
+dark dark~ = @UIImageView new
+dark dark~ setImage: darkPanel
+dark dark~ setFrame: (0,0,100,$art)
+dark dark~ setAutoresizingMask: 18
+dark panel~ addSubview: dark~
+dark darkSide~ = @UIImageView new
+dark darkSide~ setImage: darkFlat
+dark darkSide~ setFrame: (0,0,100,100)
+dark darkSide~ setAutoresizingMask: 18
+dark side~ addSubview: darkSide~
+glassy glassy~ = @UIImageView new
+glassy glassy~ setImage: glassyPanel
+glassy glassy~ setFrame: (0,0,100,$art)
+glassy glassy~ setAutoresizingMask: 18
+glassy panel~ addSubview: glassy~
+glassy glassySide~ = @UIImageView new
+glassy glassySide~ setImage: glassyFlat
+glassy glassySide~ setFrame: (0,0,100,100)
+glassy glassySide~ setAutoresizingMask: 18
+glassy side~ addSubview: glassySide~
+tinted tint~ = @UIImageView new
+tinted tint~ setImage: tintPanel
+tinted tint~ setFrame: (0,0,100,$art)
+tinted tint~ setAutoresizingMask: 18
+tinted panel~ addSubview: tint~
+tinted tintSide~ = @UIImageView new
+tinted tintSide~ setImage: tintFlat
+tinted tintSide~ setFrame: (0,0,100,100)
+tinted tintSide~ setAutoresizingMask: 18
+tinted side~ addSubview: tintSide~
+mirror clip~ = @UIView new
+mirror clip~ setClipsToBounds: YES
+mirror fade~ = @UIImageView new
+mirror fade~ setImage: fadeArt
+mirror clip~ setMaskView: fade~
+mirror raw:p = @_UIPortalView alloc
+mirror mirror~ = raw initWithSourceView: crowd~
+mirror mirror~ setTransform: (1,0,0,-1,0,0)
+mirror clip~ addSubview: mirror~
+mirror front~ addSubview: clip~
+ink ink~ = @UIView new
+ink ink~ setClipsToBounds: YES
+ink it:p = ink~ layer
+ink it setFilters: filters
+ink raw:p = @_UIPortalView alloc
+ink words~ = raw initWithSourceView: crowd~
+ink ink~ addSubview: words~
+ink front~ addSubview: ink~
+lamps lights~ = @UIView new
+lamps front~ addSubview: lights~
+names it:p = manager~ listLayoutProvider
+names it:p = it layoutForIconLocation: '$place'
+names labels~ = it layoutConfiguration
+names named~:B = labels~ showsLabels
+names plain:q = list~ iconViewConfigurationOptions
+names amount:p = @NSNumber numberWithLongLong: plain
+names facts~ setValue:forKey: amount 'plain'
+names amount:p = getNamed expressionValueWithObject:context: facts~ nil
+names facts~ setValue:forKey: amount 'named'

+plate [save~]
+plate back = host~ _background
+plate stock~ setValue:forKey: back 'back'
+plate host~ _setBackground: nil

# SpringBoard gives the Dock its glass again now and then.
[cover~]
+float box:R = host~ bounds
+float shelf~ setFrame: box
+plate yes = hasBack evaluateWithObject: host~
+plate ifBack~ = pick nothing save~
+plate do ifBack~[yes]
+matte object = host~ backgroundView
+matte object setHidden: YES
+shade object = host~ shadowView
+shade object setHidden: YES
-float box:R = host~ bounds
-float box = dock~ convertRect:fromView: box host~
-float shelf~ setFrame: box
-float glass~ setHidden: YES
box = shelf~ bounds
front~ setFrame: box

+spare [dropSpare~]
+spare icons removeObject: object

[look~]
+edges number = dock~ valueForKey: 'dockEdge'
+edges facts~ setValue:forKey: number 'edge'
yes:B = isLeft evaluateWithObject: facts~
number = @NSNumber numberWithBool: yes
facts~ setValue:forKey: number 'onLeft'
aside~:B = isSide evaluateWithObject: facts~
number = @NSNumber numberWithBool: aside~
facts~ setValue:forKey: number 'side'
+group cells = crowd~ subviews
+group below = crowd~ valueForKeyPath: 'subviews.@unionOfArrays.subviews'
+float -group cells = host~ subviews
+float -group below = host~ valueForKeyPath: 'subviews.@unionOfArrays.subviews'
-float cells = list~ subviews
-float below = @NSArray array
cells = cells arrayByAddingObjectsFromArray: below
cells = cells filteredArrayUsingPredicate: isIcon
icons = @NSMutableArray arrayWithArray: cells
+spare object = dock~ accessoryIconView
+spare yes = dock~ isAccessoryIconViewVisible
+spare ifSpare~ = pick dropSpare~ nothing
+spare do ifSpare~[yes]
facts~ setValue:forKey: icons 'icons'
# Those of the list itself, which can have more than one row. Without any, the
# ones next to it.
mates = list~ subviews
mates = mates filteredArrayUsingPredicate: isIcon
yes = isFull evaluateWithObject: mates
ifAlone~ = pick nearby nothing
do ifAlone~[yes]
facts~ setValue:forKey: mates 'mates'
icon = mates firstObject
number = icon valueForKey: 'layer'
facts~ setValue:forKey: number 'lead'
apps = icons filteredArrayUsingPredicate: isApp

+lamps [stand~]
+lamps lamp setFrame: (0,0,10,3)
+lamps number = getLampY expressionValueWithObject:context: facts~ nil
+lamps layer setValue:forKeyPath: number 'position.y'
+lamps number = rowLayer valueForKeyPath: 'position.x'
+lamps layer setValue:forKeyPath: number 'position.x'

+lamps [lie~]
+lamps lamp setFrame: (0,0,3,10)
+lamps number = getLampX expressionValueWithObject:context: facts~ nil
+lamps layer setValue:forKeyPath: number 'position.x'
+lamps number = rowLayer valueForKeyPath: 'position.y'
+lamps layer setValue:forKeyPath: number 'position.y'

+lamps [lamp~]
+lamps picture = icon valueForKey: '_iconImageView'
+lamps box = picture bounds
+lamps box = shelf~ convertRect:fromView: box picture
+lamps row setFrame: box
+lamps lamp = @UIView new
+lamps lamp setBackgroundColor: white
+lamps layer = lamp layer
+lamps layer setShadowColor: glow
+lamps layer setValue:forKey: one 'shadowOpacity'
+lamps layer setValue:forKey: zero 'shadowOffset'
+lamps layer setShadowRadius: 4.0
+lamps lights~ addSubview: lamp
+lamps lamp release
+lamps ways~ = pick stand~ lie~
+lamps do ways~[aside~]

# After the last icon, icon is nil, and a list never contains that.
+lamps [next~]
+lamps icon = queue nextObject
+lamps yes = lit containsObject: icon
+lamps ifLit~ = pick nothing lamp~
+lamps do ifLit~[yes]

+lamps [light~]
+lamps cells = lights~ subviews
+lamps cells makeObjectsPerformSelector: :removeFromSuperview
+lamps lit = apps filteredArrayUsingPredicate: isRunning
+lamps queue = lit objectEnumerator
+lamps each next~

+names [rename~]
+names facts~ setValue:forKey: number 'now'
+names full:q = number longLongValue
+names yes = getShown evaluateWithObject: facts~
+names labels~ setShowsLabels: yes
+names list~ setIconViewConfigurationOptions: full
+names do redraw

# Labels that something else has switched on stay.
+names [name~]
+names full = list~ iconViewConfigurationOptions
+names number = @NSNumber numberWithLongLong: full
+names facts~ setValue:forKey: number 'now'
+names number = getWanted expressionValueWithObject:context: facts~ nil
+names facts~ setValue:forKey: number 'wanted'
+names yes = isNamed evaluateWithObject: facts~
+names ifRename~ = pick rename~ nothing
+names do ifRename~[yes]

[show~]
+pale yes = noPale evaluateWithObject: facts~
+pale pale~ setHidden: yes
+pale paleSide~ setHidden: yes
+dark yes = noDark evaluateWithObject: facts~
+dark dark~ setHidden: yes
+dark darkSide~ setHidden: yes
+glassy yes = noGlassy evaluateWithObject: facts~
+glassy glassy~ setHidden: yes
+glassy glassySide~ setHidden: yes
+tinted yes = noTint evaluateWithObject: facts~
+tinted tint~ setHidden: yes
+tinted tintSide~ setHidden: yes
+tinted object = manager~ valueForKeyPath: 'iconImageAppearance.tintColor'
+tinted tint~ setTintColor: object
+tinted tintSide~ setTintColor: object
+ink yes = noInk evaluateWithObject: facts~
+ink ink~ setHidden: yes

[arrange~]
icon = mates firstObject
picture = icon valueForKey: '_iconImageView'
box = picture bounds
box = shelf~ convertRect:fromView: box picture
row setFrame: box
number = getBase expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'base'
number = getTop expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'top'
number = getTall expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'tall'
number = getInset expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'inset'
number = getLeft expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'left'
number = getWide expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'wide'
number = getDeep expressionValueWithObject:context: facts~ nil
facts~ setValue:forKey: number 'deep'
flat~:B = isFlat evaluateWithObject: facts~
number = @NSNumber numberWithBool: flat~
facts~ setValue:forKey: number 'flat'
yes = notFlat evaluateWithObject: facts~
panel~ setHidden: flat~
side~ setHidden: yes
layer = panel~ layer
number = getLong expressionValueWithObject:context: facts~ nil
layer setValue:forKeyPath: number 'bounds.size.width'
number = getScale expressionValueWithObject:context: facts~ nil
layer setValue:forKeyPath: number 'transform.scale'
number = getMidX expressionValueWithObject:context: facts~ nil
layer setValue:forKeyPath: number 'position.x'
number = getMidY expressionValueWithObject:context: facts~ nil
layer setValue:forKeyPath: number 'position.y'
box = panel~ bounds
+classic classic~ setFrame: box
+pale pale~ setFrame: box
+dark dark~ setFrame: box
+glassy glassy~ setFrame: box
+tinted tint~ setFrame: box

+float box = shelf~ bounds
+float side~ setFrame: box
layer = side~ layer
-float number = getSideX expressionValueWithObject:context: facts~ nil
-float layer setValue:forKeyPath: number 'frame.origin.x'
-float number = getSideY expressionValueWithObject:context: facts~ nil
-float layer setValue:forKeyPath: number 'frame.origin.y'
-float number = getSideWide expressionValueWithObject:context: facts~ nil
-float layer setValue:forKeyPath: number 'frame.size.width'
-float number = getSideTall expressionValueWithObject:context: facts~ nil
-float layer setValue:forKeyPath: number 'frame.size.height'
number = getFlip expressionValueWithObject:context: facts~ nil
layer setValue:forKeyPath: number 'transform.scale.x'
box = side~ bounds
+classic classicSide~ setFrame: box
+pale paleSide~ setFrame: box
+dark darkSide~ setFrame: box
+glassy glassySide~ setFrame: box
+tinted tintSide~ setFrame: box

# The bounds of the two strips are their own frames, so what is in them can use
# the coordinates of the shelf. The copy of the icons is turned over at their base.
+strips box = crowd~ bounds
+strips spot:P = crowd~ center
+strips object = crowd~ superview
+strips spot = shelf~ convertPoint:fromView: spot object
+mirror mirror~ setBounds: box
+mirror mirror~ setCenter: spot
+ink words~ setBounds: box
+ink words~ setCenter: spot
+mirror layer = mirror~ layer
+mirror number = layer valueForKeyPath: 'position.y'
+mirror facts~ setValue:forKey: number 'middle'
+mirror number = getTurned expressionValueWithObject:context: facts~ nil
+mirror layer setValue:forKeyPath: number 'position.y'
+mirror clip~ setHidden: flat~
+mirror layer = clip~ layer
+mirror number = facts~ objectForKey: 'left'
+mirror layer setValue:forKeyPath: number 'frame.origin.x'
+mirror number = facts~ objectForKey: 'base'
+mirror layer setValue:forKeyPath: number 'frame.origin.y'
+mirror number = facts~ objectForKey: 'wide'
+mirror layer setValue:forKeyPath: number 'frame.size.width'
+mirror number = facts~ objectForKey: 'deep'
+mirror layer setValue:forKeyPath: number 'frame.size.height'
+mirror box = clip~ frame
+mirror clip~ setBounds: box
+mirror fade~ setFrame: box
# Over the front edge too, which some scripts' lower marks reach.
+ink number = getDeeper expressionValueWithObject:context: facts~ nil
+ink facts~ setValue:forKey: number 'deeper'
+ink layer = ink~ layer
+ink number = facts~ objectForKey: 'left'
+ink layer setValue:forKeyPath: number 'frame.origin.x'
+ink number = facts~ objectForKey: 'base'
+ink layer setValue:forKeyPath: number 'frame.origin.y'
+ink number = facts~ objectForKey: 'wide'
+ink layer setValue:forKeyPath: number 'frame.size.width'
+ink number = facts~ objectForKey: 'deeper'
+ink layer setValue:forKeyPath: number 'frame.size.height'
+ink box = ink~ frame
+ink ink~ setBounds: box
+names ifOurs~ = pick name~ nothing
+names do ifOurs~[named~]
do show~
+lamps do light~

[layout~]
do cover~
do look~
yes = isFull evaluateWithObject: mates
ifFull~ = pick nothing arrange~
do ifFull~[yes]

+bounce [across~]
+bounce jump = @CAKeyframeAnimation animationWithKeyPath: 'position.x'

+bounce [up~]
+bounce number = @NSNumber numberWithBool: NO
+bounce facts~ setValue:forKey: number 'onLeft'
+bounce jump = @CAKeyframeAnimation animationWithKeyPath: 'position.y'

+bounce [jump~]
+bounce icon = hits firstObject
+bounce layer = icon layer
+bounce facts~ setValue:forKey: layer 'icon'
+bounce yes = isSide evaluateWithObject: facts~
+bounce byWay~ = pick up~ across~
+bounce do byWay~[yes]
+bounce number = getRise expressionValueWithObject:context: facts~ nil
+bounce facts~ setValue:forKey: number 'rise'
+bounce values = getJumps expressionValueWithObject:context: facts~ nil
+bounce jump setAdditive: YES
+bounce jump setKeyTimes: times
+bounce jump setTimingFunctions: curves
+bounce jump setDuration: 0.94
+bounce jump setValues: values
+bounce layer addAnimation:forKey: jump 'dev.benjweaver.mavericksdock.bounce'

+bounce [ring~]
+bounce do look~
+bounce hits = apps filteredArrayUsingPredicate: wanted
+bounce yes = isFull evaluateWithObject: hits
+bounce ifHit~ = pick nothing jump~
+bounce do ifHit~[yes]

[leave~]
+plate object = stock~ objectForKey: 'back'
+plate host~ _setBackground: object
+matte object = host~ backgroundView
+matte object setHidden: NO
+shade object = host~ shadowView
+shade object setHidden: NO
-float host~ addSubview: list~
-float glass~ setHidden: NO
+names number = facts~ objectForKey: 'plain'
+names facts~ setValue:forKey: number 'wanted'
+names ifOurs~ = pick rename~ nothing
+names do ifOurs~[named~]
front~ removeFromSuperview
shelf~ removeFromSuperview
dock~ setNeedsLayout

[place~]
do cover~
+float host~ insertSubview:atIndex: shelf~ 0
+float host~ addSubview: front~
-float shelf~ addSubview: list~
-float shelf~ addSubview: front~
-float dock~ insertSubview:aboveSubview: shelf~ glass~
)PROGRAM";

static NSString *const kMavericksDockEnd = @R"PROGRAM(
# Helvetica Neue Bold. SpringBoard centers a label's shadow as if the font had
# even margins for tall scripts, and this one's put the shadow 3 points too high.
# Noto Sans Kannada has even ones. So this is that font without any characters,
# and all of them come from Helvetica Neue, its fallback.
+font [fontSetup once]
+font real = @UIFontDescriptor fontDescriptorWithName:size: 'HelveticaNeue-Bold' 0.0
+font others = @NSArray arrayWithObject: real
+font letters = @NSCharacterSet characterSetWithCharactersInString: ''
+font looks = @NSMutableDictionary new
+font looks setObject:forKey: 'NotoSansKannada-Bold' 'NSFontNameAttribute'
+font looks setObject:forKey: others 'NSCTFontCascadeListAttribute'
+font looks setObject:forKey: letters 'NSCTFontCharacterSetAttribute'
+font hollow = @UIFontDescriptor fontDescriptorWithFontAttributes: looks
+font fits = @NSPredicate predicateWithFormat: 'fontName=="NotoSansKannada-Bold"'
+font places = 'SBIconLocationDock,SBIconLocationRoot,SBIconLocationRootWithWidgets,SBIconLocationFolder,SBIconLocationFloatingDock,SBIconLocationFloatingDockSuggestions,SBIconLocationTodayView,SBIconLocationStackConfiguration,SBIconLocationAppLibrary,SBIconLocationAppLibraryOverlay,SBIconLocationAppLibrarySearch,SBIconLocationAppLibraryCategoryPod,SBIconLocationAppLibraryCategoryPodAdditionalItems,SBIconLocationAppLibraryCategoryPodRecents,SBIconLocationAppLibraryCategoryPodSuggestions,SBIconLocationAppLibraryCategoryPodExpanded' componentsSeparatedByString: ','
+font provider1 = manager1 listLayoutProvider
+font +second provider2 = manager2 listLayoutProvider

# A layout keeps its label font and only makes one when it has none, so a font
# put there is also used for icons and pages that SpringBoard loads later. The
# second key is for Bold Text in Accessibility.
+font [useReal]
+font font = @UIFont fontWithDescriptor:size: real points

+font [setFont]
+font object = queue nextObject
+font layout = provider layoutForIconLocation: object
+font object = layout labelFontForContentSizeCategory:options: textSize 0
+font points:d = object pointSize
+font font = @UIFont fontWithDescriptor:size: hollow points
+font yes = fits evaluateWithObject: font
+font ifFits = pick useReal nothing
+font do ifFits[yes]
+font fonts = layout valueForKey: '_labelFonts'
+font fonts setObject:forKey: font key0
+font fonts setObject:forKey: font key1

# The displays of a foldable iPhone have layouts of their own.
+font [setAll]
+font queue = places objectEnumerator
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont
+font do setFont

+font [setFonts]
+font textSize = app preferredContentSizeCategory
+font key0 = textSize stringByAppendingString: ':0'
+font key1 = textSize stringByAppendingString: ':1'
+font provider = provider1 self
+font do setAll
+font +second provider = provider2 self
+font +second do setAll

+font [clearFont]
+font object = queue nextObject
+font layout = provider layoutForIconLocation: object
+font fonts = layout valueForKey: '_labelFonts'
+font fonts removeAllObjects

+font [clearAll]
+font queue = places objectEnumerator
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont
+font do clearFont

+font [clearFonts]
+font provider = provider1 self
+font do clearAll
+font +second provider = provider2 self
+font +second do clearAll

[update]
do layout1
+second do layout2

# SpringBoard is not done yet when it says that something changes, and it often
# moves things for half a second after that. It doesn't say when the Dock gets
# other icons, except by editing, so an app that opens or quits is a reason to look.
[later]
@NSObject cancelPreviousPerformRequestsWithTarget: update!
update! performSelector:withObject:afterDelay: :invoke nil 0.0
update! performSelector:withObject:afterDelay: :invoke nil 0.6

+bounce [ringAll]
+bounce wanted = isHit predicateWithSubstitutionVariables: memo
+bounce do ring1
+bounce +second do ring2

+bounce [ringNew]
+bounce memo setValue:forKey: note 'past'
+bounce comfort = @AXSettings sharedInstance
+bounce yes = comfort reduceMotionEnabled
+bounce ifStill = pick ringAll nothing
+bounce do ifStill[yes]

# This comes several times for each banner, and once more when it goes.
+bounce [ring]
+bounce note = banners valueForKeyPath: '_presentedNotificationRequest.notificationIdentifier'
+bounce memo setValue:forKey: note 'note'
+bounce name = banners valueForKeyPath: '_presentedNotificationRequest.sectionIdentifier'
+bounce memo setValue:forKey: name 'name'
+bounce yes = isNew evaluateWithObject: memo
+bounce ifNew = pick nothing ringNew
+bounce do ifNew[yes]

+bounce [ringLater]
+bounce @NSObject cancelPreviousPerformRequestsWithTarget: ring!
+bounce ring! performSelector:withObject:afterDelay: :invoke nil 0.0

[off]
@NSObject cancelPreviousPerformRequestsWithTarget: update!
center removeObserver: later!
+bounce @NSObject cancelPreviousPerformRequestsWithTarget: ring!
+bounce center removeObserver: ringLater!
do leave1
+second do leave2
+font do clearFonts
+font center postNotificationName:object: 'UIContentSizeCategoryDidChangeNotification' app
store removeObjectForKey: 'dev.benjweaver.mavericksdock'
store removeObjectForKey: 'dev.benjweaver.mavericksdock.update'
pool performSelector:withObject:afterDelay: :removeAllObjects nil 1.0

[connect once]
+font do setFonts
+font center postNotificationName:object: 'UIContentSizeCategoryDidChangeNotification' app
do place1
+second do place2
around:p = root1 window
center addObserver:selector:name:object: later! :invoke 'UIWindowDidRotateNotification' around
shelf1 registerForTraitChanges:withTarget:action: traits later! :invoke
+second around:p = root2 window
+second center addObserver:selector:name:object: later! :invoke 'UIWindowDidRotateNotification' around
+second shelf2 registerForTraitChanges:withTarget:action: traits later! :invoke
+float center addObserver:selector:name:object: later! :invoke 'SBFloatingDockControllerFrameDidChangeNotification' nil
+second center addObserver:selector:name:object: later! :invoke 'UISceneWillEnterForegroundNotification' nil
center addObserver:selector:name:object: later! :invoke 'SBHIconManagerEditingStateChanged' nil
center addObserver:selector:name:object: later! :invoke 'SBApplicationProcessStateDidChange' nil
+bounce center addObserver:selector:name:object: ringLater! :invoke 'BNPresentableLayoutDidChange' nil
store setObject:forKey: off! 'dev.benjweaver.mavericksdock'
store setObject:forKey: later! 'dev.benjweaver.mavericksdock.update'
do later
)PROGRAM";

#endif /* mavericks_dock_program_h */
