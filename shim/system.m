// Why this is Objective-C: asking macOS to change the default browser and choosing a folder answer
// through completion-handler blocks, and controls report to a target (see events.m).
#import "events.h"

@interface VeinDelegate (System) <NSApplicationDelegate>
@end

@implementation VeinDelegate (System)

// Another app, or the Finder, wants these opened.
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls
{
    for (NSURL *url in urls) {
        vein_push(VeinLinkOpened, NULL, 0, 0, url.absoluteString, nil);
    }
}

// Something in the Settings window changed. Its tag says what it is.
- (void)setting:(NSControl *)control
{
    uint64_t number = 0;
    NSString *text = nil;
    if ([control isKindOfClass:NSPopUpButton.class]) {
        number = (uint64_t)MAX(((NSPopUpButton *)control).indexOfSelectedItem, 0);
    } else if ([control isKindOfClass:NSButton.class]) {
        number = ((NSButton *)control).state == NSControlStateValueOn;
    } else {
        text = control.stringValue;
    }
    vein_push(VeinSettingChanged, (__bridge void *)control.window, control.tag, number, text, nil);
}

@end

// For hidden test runs: what macOS does with a link clicked in another app.
void vein_open_link(const char *url)
{
    [vein_delegate() application:NSApp openURLs:@[ [NSURL URLWithString:@(url)] ]];
}

// Only an app bundle can be a default browser.
bool vein_can_be_default(void) { return NSBundle.mainBundle.bundleIdentifier && [NSBundle.mainBundle.bundlePath hasSuffix:@".app"]; }

bool vein_is_default_browser(void)
{
    NSURL *now = [NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:[NSURL URLWithString:@"https://example.com"]];
    return vein_can_be_default() && [now.URLByResolvingSymlinksInPath isEqual:NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath];
}

// macOS asks the user before it changes anything.
void vein_become_default_browser(void)
{
    if (!vein_can_be_default()) {
        return;
    }
    [NSWorkspace.sharedWorkspace setDefaultApplicationAtURL:NSBundle.mainBundle.bundleURL toOpenURLsWithScheme:@"http"
                                          completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ vein_push(VeinSettingChanged, NULL, 0, 0, nil, nil); });
    }];
}

// The folder chosen comes back as the text of the setting `tag`.
void vein_choose_folder(void *window_handle, int64_t tag)
{
    NSWindow *window = (__bridge NSWindow *)window_handle;
    if (!window.isVisible) {
        return;
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = panel.canCreateDirectories = YES;
    panel.prompt = @"Choose";
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK) {
            vein_push(VeinSettingChanged, window_handle, tag, 0, panel.URL.path, nil);
        }
    }];
}

void vein_beep(void) { NSBeep(); }

// The licenses of Vein and of what is built into it. Blood cannot embed a file.
const char *vein_licenses(void)
{
    static const char text[] = {
#embed "../NOTICE"
        , '\n', '\n',
#embed "../LICENSE"
        , '\n', '\n',
#embed "../packaging/licenses/blood.txt"
        , '\n', '\n',
#embed "../filterlists/LICENSE"
        , 0
    };
    return text;
}
