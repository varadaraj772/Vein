// Why this is Objective-C: WebKit reports downloads to a delegate (see events.m). Blood chooses
// where each file goes; nothing is ever opened.
#import "events.h"

@interface VeinDelegate (Downloads) <WKDownloadDelegate>
@end

static NSMutableDictionary<NSValue *, NSURL *> *destinations(void)
{
    static NSMutableDictionary *paths;
    if (!paths) {
        paths = [NSMutableDictionary new];
    }
    return paths;
}

// Downloads in progress; a handle Blood holds is only valid while its download is in here.
static NSMutableSet<WKDownload *> *active(void)
{
    static NSMutableSet *downloads;
    if (!downloads) {
        downloads = [NSMutableSet new];
    }
    return downloads;
}

static WKDownload *find(const void *handle)
{
    for (WKDownload *download in active()) {
        if ((__bridge void *)download == handle) {
            return download;
        }
    }
    return nil;
}

// How much of a download has arrived, from 0 to 1, or -1 if that is unknown.
double vein_download_fraction(void *handle)
{
    NSProgress *progress = find(handle).progress;
    return progress && !progress.isIndeterminate ? progress.fractionCompleted : -1;
}

void vein_cancel_download(void *handle)
{
    WKDownload *download = find(handle);
    [download cancel:^(NSData *resume) {}];
}

void vein_track_download(WKDownload *download)
{
    [active() addObject:download];
    download.delegate = vein_delegate();
}

@implementation VeinDelegate (Downloads)

- (void)webView:(WKWebView *)view decidePolicyForNavigationResponse:(WKNavigationResponse *)response
                                                    decisionHandler:(void (^)(WKNavigationResponsePolicy))decide
{
    BOOL attachment = NO;
    if ([response.response isKindOfClass:NSHTTPURLResponse.class]) {
        NSString *disposition = [(NSHTTPURLResponse *)response.response valueForHTTPHeaderField:@"Content-Disposition"];
        attachment = [disposition.lowercaseString hasPrefix:@"attachment"];
    }
    BOOL shown = !attachment && response.canShowMIMEType;
    if (shown && response.isForMainFrame) {
        vein_push(VeinPageType, (__bridge void *)view, 0, 0, response.response.MIMEType.lowercaseString, nil);
    }
    decide(shown ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyDownload);
}

- (void)webView:(WKWebView *)view navigationAction:(WKNavigationAction *)action didBecomeDownload:(WKDownload *)download
{
    vein_track_download(download);
}

- (void)webView:(WKWebView *)view navigationResponse:(WKNavigationResponse *)response didBecomeDownload:(WKDownload *)download
{
    vein_track_download(download);
}

- (void)download:(WKDownload *)download decideDestinationUsingResponse:(NSURLResponse *)response
    suggestedFilename:(NSString *)name completionHandler:(void (^)(NSURL *))decide
{
    uint64_t token = vein_ask_text(^(NSString *path) {
        NSURL *file = path.length ? [NSURL fileURLWithPath:path] : nil;
        destinations()[[NSValue valueWithPointer:(__bridge void *)download]] = file;
        decide(file);
    });
    vein_push(VeinDownloadStarted, (__bridge void *)download, 0, token, name, response.URL.absoluteString);
}

- (void)finish:(WKDownload *)download failure:(NSString *)failure
{
    NSValue *key = [NSValue valueWithPointer:(__bridge void *)download];
    NSURL *file = destinations()[key];
    if (file && !failure) {
        // So macOS checks the file before it is first opened, as for any browser's downloads.
        [file setResourceValue:@{ (NSString *)kLSQuarantineTypeKey: (NSString *)kLSQuarantineTypeWebDownload,
                                  (NSString *)kLSQuarantineAgentNameKey: @"Vein" }
                        forKey:NSURLQuarantinePropertiesKey error:nil];
    }
    [destinations() removeObjectForKey:key];
    vein_push(VeinDownloadEnded, (__bridge void *)download, failure ? 0 : 1, 0, failure, nil);
    [active() removeObject:download];
}

- (void)downloadDidFinish:(WKDownload *)download { [self finish:download failure:nil]; }

- (void)download:(WKDownload *)download didFailWithError:(NSError *)error resumeData:(NSData *)resume
{
    [self finish:download failure:error.localizedDescription ?: @"failed"];
}

@end
