// Why this is Objective-C: the menu of a page can only be changed by a subclass of WKWebView, and what
// was clicked is only known to a script in the page, which answers through a delegate.
//
// WebKit's menu stays, without the items Vein does differently. Blood makes the items added here.
#import "events.h"
#import <objc/runtime.h>

@interface VeinWebView : WKWebView
@property (copy) NSDictionary<NSString *, NSString *> *clicked;
@end

// The items for each kind of thing, made by Blood: "link", "image", "text" and "page".
static NSMutableDictionary<NSString *, NSMenu *> *templates;

void vein_set_page_menu(const char *kind, void *menu)
{
    if (!templates) {
        templates = [NSMutableDictionary new];
    }
    templates[@(kind)] = (__bridge NSMenu *)menu;
}

@implementation VeinWebView

- (void)rightMouseDown:(NSEvent *)event
{
    self.clicked = nil;
    [super rightMouseDown:event];
}

- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)event
{
    [super willOpenMenu:menu withEvent:event];
    NSSet *replaced = [NSSet setWithArray:@[ @"WKMenuItemIdentifierOpenLinkInNewWindow", @"WKMenuItemIdentifierDownloadLinkedFile",
        @"WKMenuItemIdentifierOpenImageInNewWindow", @"WKMenuItemIdentifierDownloadImage", @"WKMenuItemIdentifierSearchWeb" ]];
    for (NSMenuItem *item in [menu.itemArray copy]) {
        if ([replaced containsObject:item.identifier]) {
            [menu removeItem:item];
        }
    }
    NSInteger place = 0;
    for (NSString *kind in @[ @"link", @"image", @"text" ]) {
        NSString *what = self.clicked[kind];
        // A right click also selects the words under it, which are not what was meant on a link or image.
        if (!what.length || (place && [kind isEqualToString:@"text"])) {
            continue;
        }
        for (NSMenuItem *item in templates[kind].itemArray) {
            NSMenuItem *added = [item copy];
            added.representedObject = what;
            added.target = self;
            [menu insertItem:added atIndex:place++];
        }
        [menu insertItem:NSMenuItem.separatorItem atIndex:place++];
    }
    if (!place) {
        if (menu.numberOfItems && !menu.itemArray.lastObject.isSeparatorItem) {
            [menu addItem:NSMenuItem.separatorItem];
        }
        for (NSMenuItem *item in templates[@"page"].itemArray) {
            [menu addItem:[item copy]];
        }
    }
}

- (void)pageCommand:(NSMenuItem *)item
{
    vein_push(VeinPageCommand, (__bridge void *)self, item.tag, 0, item.representedObject, nil);
}

@end

@interface VeinDelegate (PageMenu) <WKScriptMessageHandler>
@end
@implementation VeinDelegate (PageMenu)

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
{
    if (![message.webView isKindOfClass:VeinWebView.class] || ![message.body isKindOfClass:NSDictionary.class]) {
        return;
    }
    NSMutableDictionary *clicked = [NSMutableDictionary new];
    for (NSString *kind in @[ @"link", @"image", @"text" ]) {
        NSString *what = message.body[kind];
        if ([what isKindOfClass:NSString.class] && what.length <= 65536) {
            clicked[kind] = what;
        }
    }
    ((VeinWebView *)message.webView).clicked = clicked;
}

@end

// Has every page made from `config` say what was right-clicked. The script is Vein's own and runs apart
// from the page's, which can neither see it nor send its message.
void vein_watch_clicks(void *config)
{
    static NSString *const script =
        @"document.addEventListener('contextmenu', event => {"
        @"  if (!event.isTrusted) return;"
        @"  const path = event.composedPath().filter(node => node instanceof Element);"
        @"  const link = path.find(node => node.matches('a[href], area[href]'));"
        @"  const image = path.find(node => node instanceof HTMLImageElement);"
        @"  webkit.messageHandlers.clicked.postMessage({"
        @"    link: link ? String(link.href) : '', image: image ? image.currentSrc || image.src : '',"
        @"    text: String(getSelection()).trim().slice(0, 500) });"
        @"}, true);";
    WKUserContentController *controller = ((__bridge WKWebViewConfiguration *)config).userContentController;
    [controller addUserScript:[[WKUserScript alloc] initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                  forMainFrameOnly:NO inContentWorld:WKContentWorld.defaultClientWorld]];
    [controller addScriptMessageHandler:vein_delegate() contentWorld:WKContentWorld.defaultClientWorld name:@"clicked"];
}

// Saves what is at `url`, as if the page had offered it as a download.
void vein_save_url(void *handle, const char *url)
{
    NSURL *address = [NSURL URLWithString:@(url)];
    if (address) {
        [(__bridge WKWebView *)handle startDownloadUsingRequest:[NSURLRequest requestWithURL:address]
                                              completionHandler:^(WKDownload *download) { vein_track_download(download); }];
    }
}

void vein_copy_text(const char *text)
{
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:@(text) forType:NSPasteboardTypeString];
}

// For hidden test runs: right-clicks a point of the page, counted from its top left corner. The menu is
// kept to choose from. It never opens, because even an empty one would appear on the screen.
void vein_right_click(void *handle, double x, double y)
{
    SEL open = NSSelectorFromString(@"_popUpContextMenu:withEvent:forView:withFont:");
    Method method = class_getInstanceMethod(NSMenu.class, open);
    if (!method) {
        return;
    }
    method_setImplementation(method, imp_implementationWithBlock(^(NSMenu *menu, NSMenu *shown, NSEvent *event, NSView *view, NSFont *font) {
        [view willOpenMenu:shown withEvent:event];
        vein_keep_menu(shown);
    }));
    WKWebView *view = (__bridge WKWebView *)handle;
    NSPoint at = [view convertPoint:NSMakePoint(x, view.isFlipped ? y : NSHeight(view.bounds) - y) toView:nil];
    [view rightMouseDown:[NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:at modifierFlags:0 timestamp:0
                                        windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
}
