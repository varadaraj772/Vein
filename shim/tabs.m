// Why this is Objective-C: drawing, hovering, dragging and laying out tabs need NSView subclasses, which
// Blood 0.0.22 cannot define here (see rules.m). Blood says which tabs there are; this reports clicks.
#import "events.h"

static const CGFloat row_height = 32, row_gap = 2, side_inset = 8, button_height = 32;
static const CGFloat icon_size = 16;

@class VeinTabs;

@interface VeinTab : NSView
@property (weak) VeinTabs *list;
@property (copy) NSString *source;
@property (copy) NSString *flags;
@property (strong) NSTextField *label;
@property (strong) NSButton *close;
@property (nonatomic) BOOL selected;
@property (nonatomic) BOOL hovered;
@end

@interface VeinTabs : NSView
@property (copy) NSString *source;
@property (strong) NSMutableArray<VeinTab *> *tabs;
@property (strong) NSScrollView *scroll;
@property (strong) NSButton *add;
@property (weak) VeinTab *dragged;
@property NSPoint grabbed; // where the mouse went down in the dragged tab
@end

@interface VeinFlipped : NSView
@end
@implementation VeinFlipped
- (BOOL)isFlipped { return YES; }
@end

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

- (void)setSelected:(BOOL)on { _selected = on; self.accessibilityValue = @(on); [self restyle]; }
- (void)setHovered:(BOOL)on { _hovered = on; [self restyle]; }
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; }

- (void)restyle
{
    self.close.hidden = !self.selected && !self.hovered;
    self.label.textColor = [self.flags containsString:@"d"] ? NSColor.tertiaryLabelColor : NSColor.labelColor;
    self.needsLayout = self.needsDisplay = YES;
}

- (void)layout
{
    [super layout];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat left = 10, right = width - 8;
    self.close.frame = NSMakeRect(right - icon_size, (height - icon_size) / 2, icon_size, icon_size);
    if (!self.close.hidden) {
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

- (void)mouseDown:(NSEvent *)event
{
    self.list.grabbed = [self convertPoint:event.locationInWindow fromView:nil];
    [self accessibilityPerformPress];
}

- (void)mouseDragged:(NSEvent *)event
{
    VeinTabs *list = self.list;
    NSPoint at = [self.superview convertPoint:event.locationInWindow fromView:nil];
    CGFloat top = at.y - list.grabbed.y;
    if (list.dragged != self && fabs(top - self.frame.origin.y) < 4) {
        return;
    }
    if (list.dragged != self) {
        list.dragged = self;
        [self.superview addSubview:self]; // above the others
    }
    [self setFrameOrigin:NSMakePoint(self.frame.origin.x, MIN(MAX(top, 0), NSHeight(self.superview.bounds) - NSHeight(self.frame)))];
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
    NSInteger to = lround(self.frame.origin.y / (row_height + row_gap));
    to = MIN(MAX(to, 0), (NSInteger)list.tabs.count - 1);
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

// The button follows the last tab, and stops at the end of the list when there are too many to show.
- (void)layout
{
    [super layout];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat length = self.tabs.count * (row_height + row_gap);
    CGFloat shown = MAX(MIN(length, height - button_height - side_inset), 0);
    self.scroll.frame = NSMakeRect(0, 0, width, shown);
    self.scroll.documentView.frame = NSMakeRect(0, 0, width, length);
    self.add.frame = NSMakeRect(side_inset + 6, shown, width - 2 * side_inset - 6, button_height);
    [self.tabs enumerateObjectsUsingBlock:^(VeinTab *tab, NSUInteger i, BOOL *stop) {
        if (tab != self.dragged) {
            tab.frame = NSMakeRect(side_inset, i * (row_height + row_gap), width - 2 * side_inset, row_height);
        }
    }];
}

@end

// `add` is the New Tab button.
void *vein_new_tabs(void *add)
{
    return (__bridge_retained void *)[[VeinTabs alloc] initWithButton:(__bridge NSButton *)add];
}

// One tab per line: name, flags, title, separated by tabs. The name is the tab's own for as long as it
// lives, so its view can be kept. Flags: "d" is dimmed.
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
    NSPoint start = [tab convertPoint:NSMakePoint(20, 16) toView:nil];
    NSPoint end = [list.tabs[to] convertPoint:NSMakePoint(20, 16) toView:nil];
    NSEvent *(^event)(NSEventType, NSPoint) = ^(NSEventType type, NSPoint at) {
        return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0
                              windowNumber:list.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [tab mouseDown:event(NSEventTypeLeftMouseDown, start)];
    [tab mouseDragged:event(NSEventTypeLeftMouseDragged, end)];
    [tab mouseUp:event(NSEventTypeLeftMouseUp, end)];
    return true;
}
