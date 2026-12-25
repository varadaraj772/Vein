// Why this is Objective-C: WebKit's navigation and UI delegates (see events.m).
#import "events.h"

@interface VeinDelegate (Pages) <WKNavigationDelegate, WKUIDelegate>
@end

static NSArray<NSString *> *watched_keys(void)
{
    return @[ @"URL", @"title", @"loading", @"estimatedProgress", @"canGoBack", @"canGoForward", @"hasOnlySecureContent" ];
}

void vein_watch_view(void *handle)
{
    WKWebView *view = (__bridge WKWebView *)handle;
    VeinDelegate *delegate = vein_delegate();
    view.navigationDelegate = delegate;
    view.UIDelegate = delegate;
    for (NSString *key in watched_keys()) {
        [view addObserver:delegate forKeyPath:key options:0 context:NULL];
    }
}

// Stops the page and lets go of the view, which ends its web process if no other view uses it.
void vein_close_view(void *handle)
{
    WKWebView *view = (__bridge_transfer WKWebView *)handle;
    for (NSString *key in watched_keys()) {
        [view removeObserver:vein_delegate() forKeyPath:key];
    }
    view.navigationDelegate = nil;
    view.UIDelegate = nil;
    [view stopLoading];
    vein_forget(handle);
    [view removeFromSuperview];
}

// Reports VeinTabIdle unless the page plays media, uses the camera or microphone, or `check`, a script
// run in it, answers something other than "idle".
void vein_ask_idle(void *handle, const char *check)
{
    WKWebView *view = (__bridge WKWebView *)handle;
    if (view.cameraCaptureState != WKMediaCaptureStateNone || view.microphoneCaptureState != WKMediaCaptureStateNone) {
        return;
    }
    NSString *code = @(check);
    [view requestMediaPlaybackStateWithCompletionHandler:^(WKMediaPlaybackState state) {
        if (state == WKMediaPlaybackStatePlaying) {
            return;
        }
        [view evaluateJavaScript:code inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld
               completionHandler:^(id result, NSError *error) {
            if ([result isEqual:@"idle"]) {
                vein_push(VeinTabIdle, handle, 0, 0, nil, nil);
            }
        }];
    }];
}

// Muting has no public API. These are WebKit's own names for it, from WKWebViewPrivate.h; without them
// the command is not offered.
@interface WKWebView (Muting)
- (void)_setPageMuted:(NSUInteger)what; // 1: sound
- (NSUInteger)_mediaMutedState;
@end

bool vein_can_mute(void)
{
    return [WKWebView instancesRespondToSelector:@selector(_setPageMuted:)]
        && [WKWebView instancesRespondToSelector:@selector(_mediaMutedState)];
}

void vein_set_muted(void *view, bool on)
{
    if (vein_can_mute()) {
        [(__bridge WKWebView *)view _setPageMuted:on ? 1 : 0];
    }
}

bool vein_is_muted(void *view) { return vein_can_mute() && ([(__bridge WKWebView *)view _mediaMutedState] & 1); }

// Finds the next or previous match and scrolls to it. The answer comes back as an event.
void vein_find(void *handle, const char *text, bool backwards)
{
    WKFindConfiguration *how = [WKFindConfiguration new];
    how.backwards = backwards;
    [(__bridge WKWebView *)handle findString:@(text) withConfiguration:how completionHandler:^(WKFindResult *result) {
        vein_push(VeinFound, handle, result.matchFound, 0, nil, nil);
    }];
}

// Removes what sites have stored: 0 everything, 1 cookies and site data, 2 the cache.
void vein_clear_website_data(void *store, int64_t what)
{
    NSSet *caches = [NSSet setWithArray:@[ WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache ]];
    NSMutableSet *types = [WKWebsiteDataStore.allWebsiteDataTypes mutableCopy];
    if (what == 1) {
        [types minusSet:caches];
    } else if (what == 2) {
        [types intersectSet:caches];
    }
    [(__bridge WKWebsiteDataStore *)store removeDataOfTypes:types modifiedSince:NSDate.distantPast completionHandler:^{}];
}

// Marks the request behind a page Vein writes. A page's own navigations always have timeout 0, so
// none can carry the mark; going back or reloading can, but WebKit names those as such.
static const NSTimeInterval own_page_mark = 86399.5;

// Shows `html` as the page at `url`, without asking the network. Back, Forward and Reload treat it
// as that page.
void vein_write_page(void *handle, const char *url, const char *html)
{
    NSURL *address = [NSURL URLWithString:@(url)];
    if (address) {
        [(__bridge WKWebView *)handle loadSimulatedRequest:
            [NSURLRequest requestWithURL:address cachePolicy:NSURLRequestUseProtocolCachePolicy
                         timeoutInterval:own_page_mark]
                                       responseHTMLString:@(html)];
    }
}

// Runs Vein's own script, apart from the page's scripts so they cannot see or change it. The result
// comes back as an event; it is empty if the script failed.
void vein_run_script(void *handle, const char *code, int64_t label)
{
    [(__bridge WKWebView *)handle evaluateJavaScript:@(code) inFrame:nil
                                      inContentWorld:WKContentWorld.defaultClientWorld
                                   completionHandler:^(id result, NSError *error) {
        vein_push(VeinScriptResult, handle, label, 0, result ? [result description] : nil, nil);
    }];
}

// The same for the body of an async function, whose answer may take a while.
void vein_run_async(void *handle, const char *body, int64_t label)
{
    [(__bridge WKWebView *)handle callAsyncJavaScript:@(body) arguments:nil inFrame:nil
                                       inContentWorld:WKContentWorld.defaultClientWorld
                                    completionHandler:^(id result, NSError *error) {
        vein_push(VeinScriptResult, handle, label, 0, [result isKindOfClass:NSString.class] ? result : nil, nil);
    }];
}

@implementation VeinDelegate (Pages)

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)view
                        change:(NSDictionary *)change context:(void *)context
{
    vein_push_once(VeinPageChanged, (__bridge void *)view);
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
                                                   decisionHandler:(void (^)(WKNavigationActionPolicy))decide
{
    NSString *scheme = action.request.URL.scheme.lowercaseString;
    BOOL web = [@[ @"http", @"https", @"about", @"data", @"blob" ] containsObject:scheme];
    BOOL main = action.targetFrame.isMainFrame;
    BOOL link = action.navigationType == WKNavigationTypeLinkActivated;
    BOOL new_tab = link && ((action.modifierFlags & NSEventModifierFlagCommand) || action.buttonNumber == 4);

    // Frames, and links that open a view (which asks again for itself), need no decision.
    if (web && !main && !new_tab && !action.shouldPerformDownload) {
        return decide(WKNavigationActionPolicyAllow);
    }
    int64_t flags = 0;
    flags |= [action.request.HTTPMethod isEqualToString:@"GET"] ? VeinNavigateGet : 0;
    flags |= new_tab ? VeinNavigateNewTab : 0;
    flags |= action.shouldPerformDownload ? VeinNavigateDownload : 0;
    flags |= link || action.navigationType == WKNavigationTypeFormSubmitted ? VeinNavigateUser : 0;
    flags |= action.navigationType == WKNavigationTypeOther
          && action.request.timeoutInterval == own_page_mark ? VeinNavigateOwn : 0;
    uint64_t token = vein_ask(^(int64_t answer) {
        decide(answer == 1 ? WKNavigationActionPolicyAllow
             : answer == 2 ? WKNavigationActionPolicyDownload : WKNavigationActionPolicyCancel);
    });
    vein_push(VeinNavigate, (__bridge void *)view, flags, token, action.request.URL.absoluteString, nil);
}

- (void)webView:(WKWebView *)view didCommitNavigation:(WKNavigation *)navigation
{
    vein_push(VeinPageCommitted, (__bridge void *)view, 0, 0, nil, nil);
}

- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation
{
    vein_push(VeinPageFinished, (__bridge void *)view, 0, 0, nil, nil);
}

- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation
                                                     withError:(NSError *)error
{
    // Not failures: a load that was cancelled (-999, 102) or given to a plug-in or download (204).
    BOOL from_webkit = [error.domain isEqualToString:@"WebKitErrorDomain"];
    if (error.code == NSURLErrorCancelled || (from_webkit && (error.code == 102 || error.code == 204))) {
        return;
    }
    NSURL *url = error.userInfo[NSURLErrorFailingURLErrorKey];
    vein_push(VeinPageFailed, (__bridge void *)view, error.code, 0, error.localizedDescription,
              url.absoluteString);
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view
{
    vein_push(VeinPageCrashed, (__bridge void *)view, 0, 0, nil, nil);
}

// WebKit needs the new view at once, made from its own configuration, which carries the opener's
// block rules and data store.
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)config
                                                    forNavigationAction:(WKNavigationAction *)action
                                                         windowFeatures:(WKWindowFeatures *)features
{
    WKWebView *opened = [[view.class alloc] initWithFrame:view.frame configuration:config];
    vein_watch_view((__bridge void *)opened);
    vein_push(VeinViewOpened, (__bridge_retained void *)opened, (int64_t)(__bridge void *)view, 0, nil, nil);
    return opened;
}

- (void)webViewDidClose:(WKWebView *)view
{
    vein_push(VeinViewClosed, (__bridge void *)view, 0, 0, nil, nil);
}

// MARK: Dialogs a page may open. They are sheets, so only that window waits.

// A page's message, short enough for the dialog to fit on the screen.
static NSString *shortened(NSString *message)
{
    static const NSUInteger limit = 1000;
    return message.length > limit ? [[message substringToIndex:limit] stringByAppendingString:@"…"] : message ?: @"";
}

static void show_dialog(WKWebView *view, WKFrameInfo *frame, NSAlert *alert, void (^done)(NSModalResponse))
{
    if (!view.window.isVisible) {
        return done(NSModalResponseCancel);
    }
    NSString *host = frame.securityOrigin.host;
    alert.messageText = host.length ? [NSString stringWithFormat:@"%@ says", host] : @"This page says";
    [alert beginSheetModalForWindow:view.window completionHandler:done];
}

- (void)webView:(WKWebView *)view runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))done
{
    NSAlert *alert = [NSAlert new];
    alert.informativeText = shortened(message);
    show_dialog(view, frame, alert, ^(NSModalResponse response) { done(); });
}

- (void)webView:(WKWebView *)view runJavaScriptConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))done
{
    NSAlert *alert = [NSAlert new];
    alert.informativeText = shortened(message);
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:@"Cancel"];
    show_dialog(view, frame, alert, ^(NSModalResponse response) {
        done(response == NSAlertFirstButtonReturn);
    });
}

- (void)webView:(WKWebView *)view runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
    defaultText:(NSString *)initial initiatedByFrame:(WKFrameInfo *)frame
    completionHandler:(void (^)(NSString *))done
{
    NSAlert *alert = [NSAlert new];
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    input.stringValue = shortened(initial);
    alert.informativeText = shortened(prompt);
    alert.accessoryView = input;
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:@"Cancel"];
    show_dialog(view, frame, alert, ^(NSModalResponse response) {
        done(response == NSAlertFirstButtonReturn ? input.stringValue : nil);
    });
}

- (void)webView:(WKWebView *)view runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSArray<NSURL *> *))done
{
    if (!view.window.isVisible) {
        return done(nil);
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection;
    panel.canChooseDirectories = parameters.allowsDirectories;
    [panel beginSheetModalForWindow:view.window completionHandler:^(NSModalResponse response) {
        done(response == NSModalResponseOK ? panel.URLs : nil);
    }];
}

@end
