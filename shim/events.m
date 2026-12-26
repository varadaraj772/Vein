// Why this is Objective-C: AppKit and WebKit report through delegates, KVO and completion-handler
// blocks, which Blood 0.0.22 cannot implement here (see rules.m). This file turns each report into
// a plain event in a queue, and Blood takes them out one at a time. It decides nothing: where
// WebKit asks a question, the event carries a token and Blood answers it with vein_answer.
//
// Certificate checks are WebKit's: login.m, the only file that sees them, passes them straight back.
// All functions must run on the main thread.
#import "events.h"

@interface VeinEvent : NSObject
@property uint32_t kind;
@property const void *source;
@property int64_t number;
@property uint64_t token;
@property (copy) NSString *text;
@property (copy) NSString *detail;
@end
@implementation VeinEvent
@end

static NSMutableArray<VeinEvent *> *queue;
static VeinEvent *current;

void vein_answer(uint64_t token, int64_t answer);

VeinDelegate *vein_delegate(void)
{
    static VeinDelegate *shared;
    if (!shared) {
        shared = [VeinDelegate new];
        queue = [NSMutableArray new];
    }
    return shared;
}

void vein_push(uint32_t kind, const void *source, int64_t number, uint64_t token,
               NSString *text, NSString *detail)
{
    VeinEvent *event = [VeinEvent new];
    event.kind = kind;
    event.source = source;
    event.number = number;
    event.token = token;
    event.text = text;
    event.detail = detail;
    [queue addObject:event];
    // Wakes vein_next_event when the report did not come from an NSEvent.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
                                   modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                                         subtype:0 data1:0 data2:0]
             atStart:NO];
}

void vein_push_once(uint32_t kind, const void *source)
{
    for (VeinEvent *event in queue) {
        if (event.kind == kind && event.source == source) {
            return;
        }
    }
    vein_push(kind, source, 0, 0, nil, nil);
}

// Drops waiting events about `source`, which is going away, and answers its questions with 0.
void vein_forget(const void *source)
{
    for (VeinEvent *event in [queue copy]) {
        if (event.source == source) {
            [queue removeObject:event];
            vein_answer(event.token, 0);
        }
    }
}

// Runs the app until an event is waiting or `seconds` pass. Returns whether there is one; it is
// then the current event until the next call.
bool vein_next_event(double seconds)
{
    @autoreleasepool {
        vein_delegate();
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
        while (queue.count == 0) {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:deadline
                                                   inMode:NSDefaultRunLoopMode dequeue:YES];
            if (!event) {
                break;
            }
            [NSApp sendEvent:event];
            [NSApp updateWindows];
        }
        current = queue.firstObject;
        if (current) {
            [queue removeObjectAtIndex:0];
        }
        return current != nil;
    }
}

uint32_t vein_event_kind(void) { return current.kind; }
uint64_t vein_event_source(void) { return (uint64_t)current.source; }
int64_t vein_event_number(void) { return current.number; }
uint64_t vein_event_token(void) { return current.token; }
size_t vein_event_text_size(void) { return [current.text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]; }
size_t vein_event_detail_size(void) { return [current.detail lengthOfBytesUsingEncoding:NSUTF8StringEncoding]; }
const char *vein_event_text(void) { return current.text.UTF8String; }
const char *vein_event_detail(void) { return current.detail.UTF8String; }

// MARK: Questions

static NSMutableDictionary<NSNumber *, void (^)(int64_t, NSString *)> *questions;

static uint64_t keep_question(void (^answer)(int64_t, NSString *))
{
    static uint64_t last;
    if (!questions) {
        questions = [NSMutableDictionary new];
    }
    questions[@(++last)] = answer;
    return last;
}

static void reply(uint64_t token, int64_t number, NSString *text)
{
    void (^answer)(int64_t, NSString *) = questions[@(token)];
    [questions removeObjectForKey:@(token)];
    if (answer) {
        answer(number, text);
    }
}

uint64_t vein_ask(void (^answer)(int64_t))
{
    return keep_question(^(int64_t number, NSString *text) { answer(number); });
}

uint64_t vein_ask_text(void (^answer)(NSString *))
{
    return keep_question(^(int64_t number, NSString *text) { answer(text); });
}

void vein_answer(uint64_t token, int64_t answer) { reply(token, answer, nil); }
void vein_answer_text(uint64_t token, const char *answer) { reply(token, 0, @(answer)); }

// MARK: Controls and windows

void *vein_target(void) { return (__bridge void *)vein_delegate(); }

@interface VeinAddressField : NSTextField
@end
@implementation VeinAddressField
// The address has no border of its own: the box around it turns crimson while it has the keyboard.
- (void)show_focus:(BOOL)on
{
    if (on) {
        ((NSTextView *)self.currentEditor).insertionPointColor = vein_theme(VeinAccent);
    }
    NSBox *box = (NSBox *)self.superview.superview;
    if (!self.bezeled && [box isKindOfClass:NSBox.class]) {
        box.borderColor = on ? vein_theme(VeinAccent) : NSColor.separatorColor;
    }
}

- (BOOL)becomeFirstResponder
{
    BOOL taken = [super becomeFirstResponder];
    if (taken) {
        [self show_focus:YES];
    }
    return taken;
}

// Starts typing without going through becomeFirstResponder.
- (void)selectText:(id)sender
{
    [super selectText:sender];
    [self show_focus:self.currentEditor != nil];
}

- (void)textDidEndEditing:(NSNotification *)note
{
    [super textDidEndEditing:note];
    [self show_focus:NO];
}

// A click into the field selects the whole address, as in other browsers.
- (void)mouseDown:(NSEvent *)event
{
    BOOL editing = self.currentEditor != nil;
    [super mouseDown:event];
    if (!editing && self.currentEditor.selectedRange.length == 0) {
        [self selectText:nil];
    }
}
@end

@implementation VeinDelegate

- (void)command:(NSControl *)sender
{
    vein_push(VeinCommand, (__bridge void *)NSApp.keyWindow, sender.tag, 0, nil, nil);
}

- (void)controlTextDidChange:(NSNotification *)note
{
    NSTextField *field = note.object;
    vein_push(VeinFieldChanged, (__bridge void *)field, 0, 0, field.stringValue, nil);
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)selector
{
    int64_t key = selector == @selector(insertNewline:) ? 1
                : selector == @selector(cancelOperation:) ? 2
                : selector == @selector(moveUp:) ? 3
                : selector == @selector(moveDown:) ? 4 : 0;
    if (!key) {
        return NO;
    }
    vein_push(VeinFieldKey, (__bridge void *)control, key, 0, editor.string, nil);
    return YES;
}

// The x in a search field.
- (void)searchFieldDidEndSearching:(NSSearchField *)field
{
    vein_push(VeinFieldChanged, (__bridge void *)field, 0, 0, @"", nil);
}

- (void)windowWillClose:(NSNotification *)note
{
    vein_push(VeinWindowClosed, (__bridge void *)note.object, 0, 0, nil, nil);
}

// In full screen macOS would draw the empty toolbar as a strip over the page.
- (void)windowWillEnterFullScreen:(NSNotification *)note { ((NSWindow *)note.object).toolbar.visible = NO; }
- (void)windowWillExitFullScreen:(NSNotification *)note { ((NSWindow *)note.object).toolbar.visible = YES; }

- (void)windowDidBecomeKey:(NSNotification *)note
{
    vein_push(VeinWindowFocused, (__bridge void *)note.object, 0, 0, nil, nil);
}

@end

void *vein_new_address_field(void)
{
    return (__bridge_retained void *)[[VeinAddressField alloc] initWithFrame:NSZeroRect];
}
