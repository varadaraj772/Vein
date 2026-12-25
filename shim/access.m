// Why this is Objective-C: WebKit asks whether a page may use the camera, the microphone or the location
// through delegates and blocks, and the answer comes from a sheet. Blood decides; this only asks.
#import "events.h"

enum { Camera = 1, Microphone = 2, Location = 4 };

@interface VeinDelegate (Access)
@end

static void ask_blood(WKWebView *view, NSString *origin, int64_t what, void (^decide)(WKPermissionDecision))
{
    uint64_t token = vein_ask(^(int64_t answer) {
        decide(answer == 1 ? WKPermissionDecisionGrant : WKPermissionDecisionDeny);
    });
    vein_push(VeinAccessAsked, (__bridge void *)view, what, token, origin, nil);
}

static NSString *address_of(WKSecurityOrigin *origin)
{
    NSString *address = [NSString stringWithFormat:@"%@://%@", origin.protocol, origin.host];
    return origin.port ? [address stringByAppendingFormat:@":%ld", (long)origin.port] : address;
}

@implementation VeinDelegate (Access)

- (void)webView:(WKWebView *)view requestMediaCapturePermissionForOrigin:(WKSecurityOrigin *)origin
    initiatedByFrame:(WKFrameInfo *)frame type:(WKMediaCaptureType)type
    decisionHandler:(void (^)(WKPermissionDecision))decide
{
    int64_t what = type == WKMediaCaptureTypeCamera ? Camera
                 : type == WKMediaCaptureTypeMicrophone ? Microphone : Camera | Microphone;
    ask_blood(view, address_of(origin), what, decide);
}

- (void)webView:(WKWebView *)view requestGeolocationPermissionForOrigin:(WKSecurityOrigin *)origin
    initiatedByFrame:(WKFrameInfo *)frame decisionHandler:(void (^)(WKPermissionDecision))decide
{
    ask_blood(view, address_of(origin), Location, decide);
}

// The name WebKit had for it before macOS 27, from WKUIDelegatePrivate.h.
- (void)_webView:(WKWebView *)view requestGeolocationPermissionForOrigin:(WKSecurityOrigin *)origin
    initiatedByFrame:(WKFrameInfo *)frame decisionHandler:(void (^)(WKPermissionDecision))decide
{
    ask_blood(view, address_of(origin), Location, decide);
}

@end

// What hidden test runs answer the next sheet with.
static int64_t test_answer;

void vein_test_access(int64_t answer) { test_answer = answer; }

// Asks the user. VeinAccessChosen has the answer: 1 if allowed, plus 2 to remember it.
void vein_show_access(void *handle, uint64_t token, const char *words, bool may_remember)
{
    NSWindow *window = ((__bridge WKWebView *)handle).window;
    if (!window.isVisible) {
        vein_push(VeinAccessChosen, handle, test_answer, token, nil, nil);
        test_answer = 0;
        return;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = @(words);
    alert.informativeText = @"You are asked because the page wants to use this now.";
    // First, so that Return, perhaps meant for the page, refuses.
    [alert addButtonWithTitle:@"Don’t Allow"];
    [alert addButtonWithTitle:@"Allow"];
    alert.showsSuppressionButton = may_remember;
    alert.suppressionButton.title = @"Remember for this site";
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        int64_t allowed = response == NSAlertSecondButtonReturn;
        int64_t remember = may_remember && alert.suppressionButton.state == NSControlStateValueOn;
        vein_push(VeinAccessChosen, handle, allowed | remember << 1, token, nil, nil);
    }];
}

// For hidden test runs: asks as WebKit does, without WebKit, which would first have macOS ask about the
// camera on the screen. The result is that of a `js` step.
void vein_test_ask(void *view, const char *origin, int64_t what)
{
    ask_blood((__bridge WKWebView *)view, @(origin), what, ^(WKPermissionDecision decision) {
        vein_push(VeinScriptResult, view, 1, 0, decision == WKPermissionDecisionGrant ? @"granted" : @"refused", nil);
    });
}
