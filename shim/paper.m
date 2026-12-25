// Why this is Objective-C: printing and saving a page answer through delegates and completion blocks.
#import "events.h"

// Printing one frame, and hearing that a page wants to print, have no public API. These are WebKit's own
// names, from WKWebViewPrivate.h and WKUIDelegatePrivate.h. Without the first the whole page is printed,
// and if WebKit never asks the second, a page's own Print button does nothing.
@interface WKWebView (Printing)
- (NSPrintOperation *)_printOperationWithPrintInfo:(NSPrintInfo *)info forFrame:(id)frame;
@end

@interface VeinDelegate (Paper)
@end

// Set while a print sheet is open: what to do when it closes.
static void (^after_printing)(void);
// Where hidden test runs print to; nil otherwise.
static NSURL *test_paper;

void vein_test_print(const char *path) { test_paper = [NSURL fileURLWithPath:@(path)]; }

// Opens the print sheet for the page, or for one frame of it. Always calls `done`.
static void print_page(WKWebView *view, id frame, void (^done)(void))
{
    NSPrintInfo *info = [NSPrintInfo.sharedPrintInfo copy];
    BOOL shown = view.window.isVisible;
    if (after_printing || view.window.attachedSheet || (!shown && !test_paper)) {
        return done();
    }
    if (!shown) {
        info.jobDisposition = NSPrintSaveJob;
        info.dictionary[NSPrintJobSavingURL] = test_paper;
    }
    info.horizontalPagination = NSPrintingPaginationModeFit;
    info.verticallyCentered = NO;
    BOOL part = frame && [view respondsToSelector:@selector(_printOperationWithPrintInfo:forFrame:)];
    NSPrintOperation *printing = part ? [view _printOperationWithPrintInfo:info forFrame:frame]
                                      : [view printOperationWithPrintInfo:info];
    if (!printing) {
        return done();
    }
    // Without a size WebKit draws nothing.
    printing.view.frame = view.bounds;
    printing.showsPrintPanel = printing.showsProgressPanel = shown;
    after_printing = done;
    [printing runOperationModalForWindow:view.window delegate:vein_delegate()
                          didRunSelector:@selector(printed:worked:context:) contextInfo:NULL];
}

void vein_print(void *view)
{
    print_page((__bridge WKWebView *)view, nil, ^{});
}

// Writes the page to `path`, as a web archive or a PDF, and reports VeinPageSaved.
void vein_save_page(void *handle, const char *path, bool pdf)
{
    WKWebView *view = (__bridge WKWebView *)handle;
    NSURL *file = [NSURL fileURLWithPath:@(path)];
    void (^write)(NSData *, NSError *) = ^(NSData *data, NSError *error) {
        BOOL worked = [data writeToURL:file options:NSDataWritingAtomic error:nil];
        if (worked) {
            vein_quarantine(file);
        }
        vein_push(VeinPageSaved, handle, worked, 0, file.path, nil);
    };
    if (pdf) {
        [view createPDFWithConfiguration:nil completionHandler:write];
    } else {
        [view createWebArchiveDataWithCompletionHandler:write];
    }
}

@implementation VeinDelegate (Paper)

- (void)printed:(NSPrintOperation *)printing worked:(BOOL)worked context:(void *)context
{
    void (^done)(void) = after_printing;
    after_printing = nil;
    done();
}

// The page waits until `done`, so one that closes itself after printing does not close too soon.
- (void)_webView:(WKWebView *)view printFrame:(id)frame pdfFirstPageSize:(CGSize)size completionHandler:(void (^)(void))done
{
    uint64_t token = vein_ask(^(int64_t answer) {
        if (answer == 1) {
            print_page(view, frame, done);
        } else {
            done();
        }
    });
    vein_push(VeinPrintAsked, (__bridge void *)view, 0, token, nil, nil);
}

@end
