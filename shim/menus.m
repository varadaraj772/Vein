// Why this is Objective-C: a menu that pops up takes over until it closes. Blood makes the menu; this
// shows it, unless the window is hidden, and keeps it so a hidden test run can choose from it.
#import "events.h"

static NSMenu *last_menu;

// Shows `menu` below `view`, or at the pointer if there is none.
static void pop_up(NSMenu *menu, NSView *view, NSWindow *window)
{
    last_menu = menu;
    if (!window.isVisible) {
        return;
    }
    NSPoint at = view ? NSMakePoint(0, view.isFlipped ? NSHeight(view.bounds) + 4 : -4) : NSEvent.mouseLocation;
    [menu popUpMenuPositioningItem:nil atLocation:at inView:view];
}

@implementation VeinDelegate (Menus)
- (void)menu:(NSButton *)sender { pop_up(sender.menu, sender, sender.window); }
- (void)tabCommand:(NSMenuItem *)item { vein_push(VeinTabCommand, NULL, item.tag, 0, nil, nil); }
@end

void vein_keep_menu(NSMenu *menu) { last_menu = menu; }

// Shows a menu at the pointer.
void vein_pop_up(void *menu, void *window) { pop_up((__bridge NSMenu *)menu, nil, (__bridge NSWindow *)window); }

// For hidden test runs: chooses the item called `title` from the menu shown last.
bool vein_choose(const char *title)
{
    NSMenuItem *item = [last_menu itemWithTitle:@(title)];
    return item.enabled && [NSApp sendAction:item.action to:item.target from:item];
}

// The titles in that menu, with those that cannot be chosen in brackets.
const char *vein_menu_titles(void)
{
    NSMutableArray<NSString *> *titles = [NSMutableArray new];
    for (NSMenuItem *item in last_menu.itemArray) {
        [titles addObject:item.isSeparatorItem ? @"-" : item.enabled ? item.title : [NSString stringWithFormat:@"(%@)", item.title]];
    }
    static NSString *kept;
    kept = [titles componentsJoinedByString:@", "];
    return kept.UTF8String;
}
