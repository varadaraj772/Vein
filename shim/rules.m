// Why this is Objective-C: WebKit compiles content rules only through a completion-handler block.
// Blood 0.0.22 accepts blocks only with pkg/objc's types, and that package fails `blood check`
// from an outside project. This waits for the block here, so no callback enters Blood.
#import <WebKit/WebKit.h>

// Compiles `json` and returns a retained WKContentRuleList, or NULL with a message in `error`.
// Must run on the main thread.
void *vein_compile_rules(const char *identifier, const char *json, double timeout_seconds,
                         char *error, size_t error_len)
{
    @autoreleasepool {
        __block WKContentRuleList *result = nil;
        __block NSString *failure = nil;
        __block BOOL done = NO;

        WKContentRuleListStore *store = WKContentRuleListStore.defaultStore;
        [store compileContentRuleListForIdentifier:@(identifier)
                            encodedContentRuleList:@(json)
                                 completionHandler:^(WKContentRuleList *list, NSError *err) {
            result = list;
            failure = err.userInfo[NSHelpAnchorErrorKey] ?: err.localizedDescription;
            done = YES;
        }];

        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout_seconds];
        while (store && !done && deadline.timeIntervalSinceNow > 0) {
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                   beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }

        if (result) {
            return (__bridge_retained void *)result;
        }
        if (!store) {
            failure = @"WebKit has no content rule store";
        } else if (!done) {
            failure = @"timed out";
        }
        snprintf(error, error_len, "%s", failure.UTF8String ?: "unknown error");
        return NULL;
    }
}
