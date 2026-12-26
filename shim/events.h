// The event queue Blood reads. Kinds must match `event_kind` in browser/events.blood.
#import <WebKit/WebKit.h>

enum {
    VeinCommand = 1,       // source: the window with the keyboard; number: tag
    VeinFieldChanged,      // source: field; text
    VeinFieldKey,          // source: field; number: 1 Return, 2 Escape, 3 Up, 4 Down; text
    VeinWindowClosed,      // source: window
    VeinWindowFocused,     // source: window
    VeinPageChanged,       // source: view (address, title, progress or history changed)
    VeinNavigate,          // source: view; number: flags; text: URL; token: 0 cancel, 1 allow, 2 download
    VeinPageCommitted,     // source: view
    VeinPageFinished,      // source: view
    VeinPageFailed,        // source: view; number: code; text: message; detail: URL
    VeinPageCrashed,       // source: view
    VeinViewOpened,        // source: new view, already retained; number: its opener's address
    VeinViewClosed,        // source: view
    VeinRowClicked,        // source: list; number: row
    VeinRowClosed,         // source: list; number: row
    VeinDownloadStarted,   // source: download; text: suggested name; detail: URL; token: its path
    VeinDownloadEnded,     // source: download; number: 1 if it worked; text: why not
    VeinFound,             // source: view; number: 1 if the text was found
    VeinTabIdle,           // source: view, which is not busy
    VeinRowMoved,          // source: list; number: row; token: the row it should become
    VeinScriptResult,      // source: view; number: what vein_run_script was given; text: the result
    VeinLoginAsked,        // source: view; number: refusals so far; text: server; token: the prompt's words
    VeinPageType,          // source: view; text: the MIME type of the page about to be shown
    VeinSettingChanged,    // source: window; number: the control's tag; token: its state or place; text: what it says
    VeinLinkOpened,        // text: an address another app wants opened
    VeinTabMenu,           // source: tab list; number: row
    VeinTabCommand,        // number: tag of a command for the tab whose menu was open
    VeinPageCommand,       // source: view; number: tag; text: the address or words it is about
    VeinPrintAsked,        // source: view; token: 0 no, 1 print
    VeinPageSaved,         // source: view; number: 1 if it worked; text: the file
    VeinAccessAsked,       // source: view; number: 1 camera, 2 microphone, 4 location; text: who; token: 1 allow
    VeinAccessChosen,      // source: view; number: 1 allowed, 2 remember; token: that of the question
};

// VeinNavigate flags.
enum {
    VeinNavigateGet = 1,
    VeinNavigateNewTab = 2,    // Command-click or middle click
    VeinNavigateDownload = 4,
    VeinNavigateUser = 8,      // the user followed a link or sent a form
    VeinNavigateOwn = 16,      // Vein is writing this page itself
};

// Vein's colors; see theme.m. All but the last, which only tabs.m uses, are `Color` in browser/chrome.blood.
enum { VeinAccent, VeinSurface, VeinField, VeinSelected, VeinHover, VeinPrivateSurface, VeinIconPlate };
NSColor *vein_theme(uint32_t kind);

@interface VeinDelegate : NSObject <NSSearchFieldDelegate, NSWindowDelegate>
@end

VeinDelegate *vein_delegate(void);
void vein_push(uint32_t kind, const void *source, int64_t number, uint64_t token,
               NSString *text, NSString *detail);
// The same, unless one like it is already waiting.
void vein_push_once(uint32_t kind, const void *source);
void vein_forget(const void *source);
// Keeps `answer` until Blood calls vein_answer with the returned token.
uint64_t vein_ask(void (^answer)(int64_t));
// The same for an answer that is text, given with vein_answer_text.
uint64_t vein_ask_text(void (^answer)(NSString *));

// An icon from its colors in base64; see tabs.m.
void *vein_new_icon(const char *colors);

// Keeps a menu that a hidden run opened, to choose from.
void vein_keep_menu(NSMenu *menu);
void vein_track_download(WKDownload *download);
// Has macOS check the file before it is first opened, as for any browser's downloads.
void vein_quarantine(NSURL *file);
// What hidden test runs answer the next password prompt with; nil otherwise.
NSURLCredential *vein_take_test_login(void);
