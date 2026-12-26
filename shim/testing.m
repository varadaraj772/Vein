// Why this is Objective-C: snapshots need completion-handler blocks. Used only by hidden test runs
// (browser/script.blood).
#import "events.h"

// Presses a menu shortcut, as if typed on a US keyboard. A hidden window is never key, so real key
// events would not reach the menu.
bool vein_press(const char *key, uint64_t modifiers)
{
    // Characters by key code. The event is made from the code, so AppKit works out what Shift does.
    static const char codes[] = "asdfhgzxcv\1bqweryt123465=97-80]ou[ip\rlj'k;\\,/nm.";
    const char *found = key[0] ? strchr(codes, key[0]) : NULL;
    if (!found) {
        return false;
    }
    CGEventRef pressed = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)(found - codes), true);
    CGEventSetFlags(pressed, modifiers);
    NSEvent *event = [NSEvent eventWithCGEvent:pressed];
    CFRelease(pressed);
    return [NSApp.mainMenu performKeyEquivalent:event];
}

// The menus as text, one item per line: title, action, shortcut.
const char *vein_menu_text(void)
{
    NSMutableString *out = [NSMutableString new];
    for (NSMenuItem *menu in NSApp.mainMenu.itemArray) {
        for (NSMenuItem *item in menu.submenu.itemArray) {
            // macOS keeps hidden copies of some items, for their second shortcut.
            if (!item.isSeparatorItem && !item.hidden) {
                [out appendFormat:@"menu: %@ > %@ %@ %lx+%@\n", menu.submenu.title, item.title,
                    NSStringFromSelector(item.action), item.keyEquivalentModifierMask >> 17, item.keyEquivalent];
            }
        }
    }
    static NSString *kept;
    kept = out;
    return kept.UTF8String;
}

static NSView *view_with_hint(NSView *view, NSString *hint, Class kind)
{
    if ([view isKindOfClass:kind] && !view.isHiddenOrHasHiddenAncestor && [view.toolTip containsString:hint]) {
        return view;
    }
    for (NSView *child in view.subviews) {
        NSView *found = view_with_hint(child, hint, kind);
        if (found) {
            return found;
        }
    }
    return nil;
}

// Presses the visible, enabled button whose tool tip contains `hint`.
bool vein_click(void *window_handle, const char *hint)
{
    NSButton *button = (NSButton *)view_with_hint(((__bridge NSWindow *)window_handle).contentView, @(hint), NSButton.class);
    // Clicks at the button's middle must reach it, not something drawn over it or the title bar.
    NSView *root = button.window.contentView.superview;
    NSPoint middle = [button convertPoint:NSMakePoint(NSMidX(button.bounds), NSMidY(button.bounds)) toView:root];
    if (!button.enabled || [root hitTest:middle] != button) {
        return false;
    }
    [button performClick:nil];
    return true;
}

// Where the view whose tool tip contains `hint` is, or the window's own close button: left, top, width
// and height, from the window's top left corner. Empty if there is none.
const char *vein_frame_text(void *window_handle, const char *hint)
{
    NSWindow *window = (__bridge NSWindow *)window_handle;
    [window layoutIfNeeded];
    NSView *found = [window standardWindowButton:NSWindowCloseButton];
    if (strcmp(hint, "close")) {
        found = view_with_hint(window.contentView, @(hint), NSButton.class) ?: view_with_hint(window.contentView, @(hint), NSView.class);
    }
    NSRect frame = [found convertRect:found.bounds toView:nil];
    static NSString *kept;
    kept = found ? [NSString stringWithFormat:@"%g %g %g %g", frame.origin.x, window.frame.size.height - NSMaxY(frame),
                    frame.size.width, frame.size.height] : @"";
    return kept.UTF8String;
}

// Sets the control whose tool tip contains `hint`, as the user would: a choice by its name, a field by
// its text. Buttons are only pressed.
bool vein_set_control(void *window_handle, const char *hint, const char *value)
{
    NSTabViewController *pages = (NSTabViewController *)((__bridge NSWindow *)window_handle).contentViewController;
    for (NSUInteger page = 0; page < pages.tabViewItems.count; page++) {
        pages.selectedTabViewItemIndex = page;
        NSControl *control = (NSControl *)view_with_hint(pages.tabViewItems[page].viewController.view, @(hint), NSControl.class);
        if (!control) {
            continue;
        }
        if (!control.enabled) {
            return false;
        }
        if ([control isKindOfClass:NSPopUpButton.class]) {
            [(NSPopUpButton *)control selectItemWithTitle:@(value)];
            if (!((NSPopUpButton *)control).selectedItem) {
                return false;
            }
        } else if ([control isKindOfClass:NSButton.class]) {
            [(NSButton *)control performClick:nil];
            return true;
        } else {
            control.stringValue = @(value);
        }
        return [NSApp sendAction:control.action to:control.target from:control];
    }
    return false;
}

// Has the control or page that holds the keyboard carry out a standard menu command.
bool vein_perform(void *window_handle, const char *action)
{
    NSResponder *first = ((__bridge NSWindow *)window_handle).firstResponder;
    return [first tryToPerform:sel_registerName(action) with:nil];
}

static NSBitmapImageRep *drawing_of(NSView *view)
{
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    return bitmap;
}

// The page as WebKit draws it, which is in another process; nil if it does not answer.
static NSImage *drawing_of_page(WKWebView *page)
{
    __block NSImage *drawn;
    __block BOOL done = NO;
    [page takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *error) {
        drawn = image;
        done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return drawn;
}

// Draws the window, title bar included, into a PNG file. It need not be on screen. The given page is drawn
// in its place, and what lies over it after that.
void vein_snapshot(void *window_handle, void *view_handle, const char *path)
{
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)window_handle;
        WKWebView *page = (__bridge WKWebView *)view_handle;
        NSView *frame = window.contentView.superview;
        [frame layoutSubtreeIfNeeded];
        BOOL has_page = page.window == window && !page.isHiddenOrHasHiddenAncestor;
        NSImage *drawn = has_page ? drawing_of_page(page) : nil;

        NSBitmapImageRep *bitmap = [frame bitmapImageRepForCachingDisplayInRect:frame.bounds];
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        [window.effectiveAppearance performAsCurrentDrawingAppearance:^{
            [NSColor.windowBackgroundColor setFill];
            NSRectFill(frame.bounds);
        }];
        [drawing_of(frame) drawInRect:frame.bounds];
        if (has_page) {
            [drawn drawInRect:[page convertRect:page.bounds toView:frame]];
            NSRectClip([page convertRect:page.bounds toView:frame]);
            BOOL above = NO;
            for (NSView *view in window.contentView.subviews) {
                if (above && !view.hidden) {
                    [drawing_of(view) drawInRect:[view convertRect:view.bounds toView:frame] fromRect:NSZeroRect
                                       operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
                }
                above = above || [page isDescendantOf:view];
            }
        }
        [NSGraphicsContext restoreGraphicsState];
        [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(path) atomically:YES];
    }
}

static NSURLCredential *test_login;

void vein_test_login(const char *name, const char *password)
{
    test_login = [NSURLCredential credentialWithUser:@(name) password:@(password)
                                         persistence:NSURLCredentialPersistenceForSession];
}

NSURLCredential *vein_take_test_login(void)
{
    NSURLCredential *taken = test_login;
    test_login = nil;
    return taken;
}
