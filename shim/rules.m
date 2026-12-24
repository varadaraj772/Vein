// Why this is Objective-C:
//  - WebKit's rule store answers only through completion-handler blocks. Blood 0.0.22 accepts
//    blocks only with pkg/objc's types, and that package fails `blood check` from an outside
//    project. Each function here waits for its block, so no callback enters Blood.
//  - Blood cannot embed a file, so the bundled rules are embedded here.
// All functions must run on the main thread.
#import <WebKit/WebKit.h>

// The converted filter lists (CC BY-SA 3.0, see filterlists/README.md).
static const unsigned char bundled_rules[] = {
#embed "../filterlists/rules.json.gz"
};

// Copies the bundled rules into `out` if they fit, and returns their size.
size_t vein_bundled_rules(unsigned char *out, size_t capacity)
{
    if (capacity >= sizeof bundled_rules) {
        memcpy(out, bundled_rules, sizeof bundled_rules);
    }
    return sizeof bundled_rules;
}

static WKContentRuleListStore *store_at(const char *directory)
{
    NSURL *url = [NSURL fileURLWithPath:@(directory) isDirectory:YES];
    return [WKContentRuleListStore storeWithURL:url];
}

static void wait_for(const BOOL *done, double timeout_seconds)
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout_seconds];
    while (!*done && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
}

// Returns the retained, already compiled list called `identifier`, or NULL.
void *vein_lookup_rules(const char *directory, const char *identifier)
{
    @autoreleasepool {
        __block WKContentRuleList *result = nil;
        __block BOOL done = NO;
        WKContentRuleListStore *store = store_at(directory);
        [store lookUpContentRuleListForIdentifier:@(identifier)
                                completionHandler:^(WKContentRuleList *list, NSError *err) {
            result = list;
            done = YES;
        }];
        if (store) {
            wait_for(&done, 30);
        }
        return result ? (__bridge_retained void *)result : NULL;
    }
}

// Compiles and stores `json`. Returns a retained list, or NULL with a message in `error`.
void *vein_compile_rules(const char *directory, const char *identifier,
                         const unsigned char *json, size_t json_len,
                         char *error, size_t error_len)
{
    @autoreleasepool {
        __block WKContentRuleList *result = nil;
        __block NSString *failure = nil;
        __block BOOL done = NO;

        WKContentRuleListStore *store = store_at(directory);
        NSString *source = [[NSString alloc] initWithBytes:json length:json_len
                                                  encoding:NSUTF8StringEncoding];
        [store compileContentRuleListForIdentifier:@(identifier)
                            encodedContentRuleList:source
                                 completionHandler:^(WKContentRuleList *list, NSError *err) {
            result = list;
            failure = err.userInfo[NSHelpAnchorErrorKey] ?: err.localizedDescription;
            done = YES;
        }];
        if (store && source) {
            wait_for(&done, 180);
        }

        if (result) {
            return (__bridge_retained void *)result;
        }
        if (!store) {
            failure = @"WebKit has no content rule store";
        } else if (!source) {
            failure = @"the rules are not UTF-8";
        } else if (!done) {
            failure = @"timed out";
        }
        snprintf(error, error_len, "%s", failure.UTF8String ?: "unknown error");
        return NULL;
    }
}

// Removes stored lists whose names start with `prefix`, except the two named.
void vein_prune_rules(const char *directory, const char *prefix, const char *keep, const char *also_keep)
{
    @autoreleasepool {
        __block NSArray<NSString *> *names = nil;
        __block BOOL done = NO;
        WKContentRuleListStore *store = store_at(directory);
        if (!store) {
            return;
        }
        [store getAvailableContentRuleListIdentifiers:^(NSArray<NSString *> *identifiers) {
            names = identifiers;
            done = YES;
        }];
        wait_for(&done, 10);

        for (NSString *name in names) {
            if (![name hasPrefix:@(prefix)] || [name isEqualToString:@(keep)] || [name isEqualToString:@(also_keep)]) {
                continue;
            }
            __block BOOL removed = NO;
            [store removeContentRuleListForIdentifier:name completionHandler:^(NSError *err) {
                removed = YES;
            }];
            wait_for(&removed, 10);
        }
    }
}
