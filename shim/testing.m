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

// Draws the window, which need not be on screen, and the given page into a PNG file.
void vein_snapshot(void *window_handle, void *view_handle, const char *path)
{
    @autoreleasepool {
        NSView *root = ((__bridge NSWindow *)window_handle).contentView;
        WKWebView *page = (__bridge WKWebView *)view_handle;
        [root layoutSubtreeIfNeeded];
        NSBitmapImageRep *bitmap = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
        [root cacheDisplayInRect:root.bounds toBitmapImageRep:bitmap];

        __block BOOL done = NO;
        [page takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *error) {
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
            NSRect frame = [page convertRect:page.bounds toView:root];
            if (!page.isHiddenOrHasHiddenAncestor) {
                [image drawInRect:frame];
            }
            [NSGraphicsContext restoreGraphicsState];
            done = YES;
        }];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
        while (!done && deadline.timeIntervalSinceNow > 0) {
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                   beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:@(path) atomically:YES];
    }
}
