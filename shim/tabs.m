// Why this is Objective-C: drawing, hovering, dragging and laying out tabs need NSView subclasses, which
// Blood 0.0.22 cannot define here (see rules.m). Blood says which tabs there are; this reports clicks.
#import "events.h"

static const CGFloat row_height = 32, gap = 2, side_inset = 8;
// The same when the tabs are on top.
static const CGFloat tab_height = 28, widest_tab = 220, narrowest_tab = 90, pinned_width = 40;
static const CGFloat icon_size = 16;

@class VeinTabs;

@interface VeinTab : NSView
@property (weak) VeinTabs *list;
@property (copy) NSString *source;
@property (copy) NSString *flags;
@property (strong) NSTextField *label;
@property (strong) NSButton *close;
@property (strong) NSImageView *icon;
@property BOOL has_icon;
@property (strong) NSImageView *pin;
@property (strong) NSImageView *muted;
@property (nonatomic) BOOL selected;
@property (nonatomic) BOOL hovered;
@end

@interface VeinTabs : NSView
@property (copy) NSString *source;
@property (strong) NSMutableArray<VeinTab *> *tabs;
@property (strong) NSScrollView *scroll;
@property (strong) NSButton *add;
@property (nonatomic) BOOL across; // on top, from left to right
@property (weak) VeinTab *dragged;
@property NSPoint grabbed; // where the mouse went down in the dragged tab
@end

@interface VeinFlipped : NSView
@end
@implementation VeinFlipped
- (BOOL)isFlipped { return YES; }
@end

static NSImageView *mark(NSString *symbol, NSString *meaning)
{
    NSImageView *view = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:meaning]];
    view.contentTintColor = NSColor.secondaryLabelColor;
    view.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightRegular];
    view.toolTip = meaning;
    return view;
}

@implementation VeinTab

- (instancetype)init
{
    self = [super initWithFrame:NSZeroRect];
    self.label = [NSTextField labelWithString:@""];
    self.label.font = [NSFont systemFontOfSize:13];
    self.label.lineBreakMode = NSLineBreakByTruncatingTail;
    self.close = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close Tab"]
                                    target:self action:@selector(closed:)];
    self.close.bordered = NO;
    self.close.imageScaling = NSImageScaleProportionallyDown;
    self.close.contentTintColor = NSColor.secondaryLabelColor;
    self.close.toolTip = @"Close Tab";
    self.icon = [NSImageView new];
    self.icon.imageScaling = NSImageScaleProportionallyDown;
    self.icon.contentTintColor = NSColor.secondaryLabelColor;
    [self addSubview:self.icon];
    [self show_icon:nil];
    self.pin = mark(@"pin.fill", @"Pinned");
    self.muted = mark(@"speaker.slash.fill", @"Muted");
    [self addSubview:self.pin];
    [self addSubview:self.muted];
    [self addSubview:self.label];
    [self addSubview:self.close];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
          owner:self userInfo:nil]];
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityRadioButtonRole;
    self.accessibilitySubrole = NSAccessibilityTabButtonSubrole;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)show_icon:(NSImage *)icon
{
    if (self.has_icon != (icon != nil)) {
        self.has_icon = icon != nil;
        self.needsDisplay = YES;
    }
    self.icon.image = icon ?: [NSImage imageWithSystemSymbolName:@"globe" accessibilityDescription:@""];
}

- (void)setSelected:(BOOL)on { _selected = on; self.accessibilityValue = @(on); [self restyle]; }
- (void)setHovered:(BOOL)on { _hovered = on; [self restyle]; }
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; }

- (void)restyle
{
    self.muted.hidden = ![self.flags containsString:@"m"];
    self.close.hidden = [self.flags containsString:@"p"] || (!self.selected && !self.hovered);
    self.label.textColor = [self.flags containsString:@"d"] ? NSColor.tertiaryLabelColor : NSColor.labelColor;
    self.icon.alphaValue = [self.flags containsString:@"d"] ? 0.4 : 1;
    self.needsLayout = self.needsDisplay = YES;
}

- (void)layout
{
    [super layout];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    BOOL small = width <= pinned_width; // a pinned tab on top is only its icon
    self.icon.frame = NSMakeRect(small ? (width - icon_size) / 2 : 10, (height - icon_size) / 2, icon_size, icon_size);
    self.label.hidden = small;
    self.pin.hidden = small || ![self.flags containsString:@"p"];
    CGFloat left = 32, right = width - 8;
    self.close.frame = NSMakeRect(right - icon_size, (height - icon_size) / 2, icon_size, icon_size);
    self.pin.frame = self.close.frame;
    if (!self.close.hidden || !self.pin.hidden) {
        right -= icon_size + 4;
    }
    // On a small tab the mark sits over the corner of the icon.
    self.muted.frame = small ? NSMakeRect(width - 15, 2, 12, 12) : NSMakeRect(right - icon_size, (height - icon_size) / 2, icon_size, icon_size);
    if (!self.muted.hidden) {
        right -= icon_size + 4;
    }
    self.label.frame = NSMakeRect(left, (height - 17) / 2, MAX(right - left, 0), 17);
}

- (void)drawRect:(NSRect)rect
{
    if (self.selected || self.hovered) {
        [vein_theme(self.selected ? VeinSelected : VeinHover) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8] fill];
    }
    // Many icons are black, so in dark mode they get something light to stand on.
    if (self.has_icon) {
        [vein_theme(VeinIconPlate) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.icon.frame, -1.5, -1.5) xRadius:4 yRadius:4] fill];
    }
}

- (void)closed:(id)sender { vein_push(VeinRowClosed, (__bridge void *)self.list, [self.list.tabs indexOfObject:self], 0, nil, nil); }

- (void)otherMouseUp:(NSEvent *)event
{
    if (event.buttonNumber == 2) {
        [self closed:nil];
    }
}

- (BOOL)accessibilityPerformPress
{
    vein_push(VeinRowClicked, (__bridge void *)self.list, [self.list.tabs indexOfObject:self], 0, nil, nil);
    return YES;
}

// MARK: Choosing a tab, and dragging it to another place

- (void)rightMouseDown:(NSEvent *)event
{
    vein_push(VeinTabMenu, (__bridge void *)self.list, [self.list.tabs indexOfObject:self], 0, nil, nil);
}

- (void)mouseDown:(NSEvent *)event
{
    if (event.modifierFlags & NSEventModifierFlagControl) {
        return [self rightMouseDown:event];
    }
    self.list.grabbed = [self convertPoint:event.locationInWindow fromView:nil];
    [self accessibilityPerformPress];
}

- (void)mouseDragged:(NSEvent *)event
{
    VeinTabs *list = self.list;
    NSPoint at = [self.superview convertPoint:event.locationInWindow fromView:nil];
    NSPoint origin = self.frame.origin;
    NSSize room = self.superview.bounds.size, size = self.frame.size;
    if (list.across) {
        origin.x = MIN(MAX(at.x - list.grabbed.x, 0), room.width - size.width);
    } else {
        origin.y = MIN(MAX(at.y - list.grabbed.y, 0), room.height - size.height);
    }
    if (list.dragged != self && hypot(origin.x - self.frame.origin.x, origin.y - self.frame.origin.y) < 4) {
        return;
    }
    if (list.dragged != self) {
        list.dragged = self;
        [self.superview addSubview:self]; // above the others
    }
    [self setFrameOrigin:origin];
    [self autoscroll:event];
}

- (void)mouseUp:(NSEvent *)event
{
    VeinTabs *list = self.list;
    if (list.dragged != self) {
        return;
    }
    list.dragged = nil;
    NSInteger from = [list.tabs indexOfObject:self];
    // It changes places with each tab it has come within half a tab of.
    NSInteger to = 0;
    for (NSInteger i = 0; i < (NSInteger)list.tabs.count; i++) {
        NSRect other = list.tabs[i].frame;
        CGFloat ahead = list.across ? NSMidX(self.frame) - NSMidX(other) : NSMidY(self.frame) - NSMidY(other);
        CGFloat half = (list.across ? NSWidth(other) : NSHeight(other)) / 2;
        to += i != from && ahead > (i < from ? half : -half);
    }
    if (to != from) {
        vein_push(VeinRowMoved, (__bridge void *)list, from, to, nil, nil);
    }
    list.needsLayout = YES;
}

@end

@implementation VeinTabs

- (instancetype)initWithButton:(NSButton *)add
{
    self = [super initWithFrame:NSZeroRect];
    self.tabs = [NSMutableArray new];
    self.scroll = [NSScrollView new];
    self.scroll.drawsBackground = NO;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.autohidesScrollers = YES;
    self.scroll.scrollerStyle = NSScrollerStyleOverlay;
    self.scroll.documentView = [VeinFlipped new];
    self.add = add;
    add.imagePosition = NSImageLeading;
    add.alignment = NSTextAlignmentLeft;
    [self addSubview:self.scroll];
    [self addSubview:add];
    self.accessibilityRole = NSAccessibilityTabGroupRole;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setAcross:(BOOL)across
{
    _across = across;
    self.scroll.hasVerticalScroller = !across;
    self.needsLayout = YES;
}

// The button follows the last tab, and stops at the end of the room when there are too many to show.
- (void)layout
{
    [super layout];
    NSSize room = self.bounds.size;
    CGFloat button = self.across ? ceil(self.add.fittingSize.width) + 16 : row_height;
    CGFloat space = (self.across ? room.width : room.height) - button - side_inset;
    NSUInteger pinned = 0;
    for (VeinTab *tab in self.tabs) {
        pinned += [tab.flags containsString:@"p"];
    }
    // Pinned tabs on top are narrower than this.
    NSSize size = self.across
        ? NSMakeSize(MIN(MAX((space - side_inset - pinned * (pinned_width + gap)) / MAX(self.tabs.count - pinned, 1) - gap, narrowest_tab), widest_tab), tab_height)
        : NSMakeSize(room.width - 2 * side_inset, row_height);

    CGFloat length = self.across ? side_inset : 0; // of all tabs together
    for (VeinTab *tab in self.tabs) {
        CGFloat width = self.across && [tab.flags containsString:@"p"] ? pinned_width : size.width;
        if (tab != self.dragged) {
            tab.frame = self.across ? NSMakeRect(length, 0, width, size.height)
                                    : NSMakeRect(side_inset, length, size.width, size.height);
        }
        length += (self.across ? width : size.height) + gap;
    }
    CGFloat shown = MAX(MIN(length, space), 0);
    CGFloat top = (room.height - tab_height) / 2;
    self.scroll.frame = self.across ? NSMakeRect(0, top, shown, tab_height) : NSMakeRect(0, 0, room.width, shown);
    self.scroll.documentView.frame = self.across ? NSMakeRect(0, 0, length, tab_height) : NSMakeRect(0, 0, room.width, length);
    self.add.frame = self.across ? NSMakeRect(shown + 8, top, button, tab_height)
                                 : NSMakeRect(side_inset + 6, shown, size.width - 6, row_height);
}

@end

// `add` is the New Tab button.
void *vein_new_tabs(void *add)
{
    return (__bridge_retained void *)[[VeinTabs alloc] initWithButton:(__bridge NSButton *)add];
}

void vein_set_tabs_across(void *handle, bool across) { ((__bridge VeinTabs *)handle).across = across; }

// One tab per line: name, flags, title, separated by tabs. The name is the tab's own for as long as it
// lives, so its view can be kept. Flags: "d" is dimmed, "p"
// pinned and "m" muted.
void vein_set_tabs(void *handle, const char *text, int64_t selected)
{
    VeinTabs *list = (__bridge VeinTabs *)handle;
    NSString *source = @(text);
    if (![source isEqualToString:list.source]) {
        NSMutableDictionary<NSString *, VeinTab *> *old = [NSMutableDictionary new];
        for (VeinTab *tab in list.tabs) {
            old[tab.identifier] = tab;
        }
        [list.tabs removeAllObjects];
        for (NSString *line in [source componentsSeparatedByString:@"\n"]) {
            NSArray<NSString *> *cells = [line componentsSeparatedByString:@"\t"];
            if (cells.count != 3) {
                continue;
            }
            VeinTab *tab = old[cells[0]];
            old[cells[0]] = nil;
            if (!tab) {
                tab = [VeinTab new];
                tab.identifier = cells[0];
                tab.list = list;
                [list.scroll.documentView addSubview:tab];
            }
            if (![line isEqualToString:tab.source]) {
                tab.source = line;
                tab.flags = cells[1];
                tab.label.stringValue = tab.toolTip = tab.accessibilityLabel = cells[2];
                [tab restyle];
            }
            [list.tabs addObject:tab];
        }
        for (VeinTab *gone in old.allValues) {
            [gone removeFromSuperview];
        }
        list.source = source;
        list.needsLayout = YES;
    }
    [list.tabs enumerateObjectsUsingBlock:^(VeinTab *tab, NSUInteger i, BOOL *stop) {
        BOOL front = (int64_t)i == selected;
        if (tab.selected != front) {
            tab.selected = front;
            if (front) {
                [list layoutSubtreeIfNeeded];
                [tab scrollRectToVisible:tab.bounds];
            }
        }
    }];
}

// For hidden test runs: drags a tab to where another is, as the mouse would.
bool vein_drag_tab(void *handle, uint64_t from, uint64_t to)
{
    VeinTabs *list = (__bridge VeinTabs *)handle;
    [list layoutSubtreeIfNeeded];
    if (from >= list.tabs.count || to >= list.tabs.count) {
        return false;
    }
    VeinTab *tab = list.tabs[from];
    NSPoint start = [tab convertPoint:NSMakePoint(20, 14) toView:nil];
    NSPoint end = [list.tabs[to] convertPoint:NSMakePoint(20, 14) toView:nil];
    NSEvent *(^event)(NSEventType, NSPoint) = ^(NSEventType type, NSPoint at) {
        return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0
                              windowNumber:list.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [tab mouseDown:event(NSEventTypeLeftMouseDown, start)];
    [tab mouseDragged:event(NSEventTypeLeftMouseDragged, end)];
    [tab mouseUp:event(NSEventTypeLeftMouseUp, end)];
    return true;
}

// For hidden test runs: right-clicks a tab.
bool vein_open_tab_menu(void *handle, uint64_t row)
{
    VeinTabs *list = (__bridge VeinTabs *)handle;
    if (row >= list.tabs.count) {
        return false;
    }
    [list.tabs[row] rightMouseDown:[NSEvent new]];
    return true;
}

// The icon of a tab, or its usual one if there is none.
void vein_set_tab_icon(void *handle, uint64_t row, void *icon)
{
    VeinTabs *list = (__bridge VeinTabs *)handle;
    if (row < list.tabs.count) {
        [list.tabs[row] show_icon:(__bridge NSImage *)icon];
    }
}

// An icon from its colors in base64, 32 pixels square; NULL if they are not that. The caller releases it.
void *vein_new_icon(const char *colors)
{
    NSData *data = [[NSData alloc] initWithBase64EncodedString:@(colors) options:0];
    if (data.length != 32 * 32 * 4) {
        return NULL;
    }
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:32 pixelsHigh:32
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:32 * 4 bitsPerPixel:32];
    memcpy(bitmap.bitmapData, data.bytes, data.length);
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(icon_size, icon_size)];
    [image addRepresentation:bitmap];
    return (__bridge_retained void *)image;
}

// For hidden test runs: the color in the middle of each tab's icon, or "-" for the usual one.
const char *vein_icon_colors(void *handle)
{
    NSMutableArray<NSString *> *colors = [NSMutableArray new];
    for (VeinTab *tab in ((__bridge VeinTabs *)handle).tabs) {
        NSBitmapImageRep *bitmap = (NSBitmapImageRep *)tab.icon.image.representations.firstObject;
        NSColor *middle = [bitmap isKindOfClass:NSBitmapImageRep.class] ? [bitmap colorAtX:16 y:16] : nil;
        [colors addObject:!middle ? @"-" : [NSString stringWithFormat:@"%02x%02x%02x", (int)lround(middle.redComponent * 255),
            (int)lround(middle.greenComponent * 255), (int)lround(middle.blueComponent * 255)]];
    }
    static NSString *kept;
    kept = [colors componentsJoinedByString:@", "];
    return kept.UTF8String;
}
