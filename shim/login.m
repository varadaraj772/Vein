// Why this is Objective-C: WebKit asks for passwords through a delegate and a completion block (see
// events.m), and what the user enters must go to WebKit without passing through anything else.
//
// The password is never logged, written or put in an event. WebKit keeps it for the session: in
// memory, until Vein quits.
#import "events.h"

@interface VeinDelegate (Login)
@end

static NSTextField *field(NSTextField *field, CGFloat y, NSString *placeholder)
{
    field.frame = NSMakeRect(0, y, 260, 24);
    field.placeholderString = placeholder;
    return field;
}

// `words` are a title and a line of detail. Calls `done` with nil if the user cancels.
static void ask(NSWindow *window, NSString *words, void (^done)(NSURLCredential *))
{
    NSURLCredential *test = vein_take_test_login();
    if (test || !window.isVisible) {
        return done(test);
    }
    NSRange line = [words rangeOfString:@"\n"];
    NSTextField *name = field([NSTextField new], 32, @"Name");
    NSSecureTextField *password = (NSSecureTextField *)field([NSSecureTextField new], 0, @"Password");
    NSView *fields = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 260, 56)];
    [fields addSubview:name];
    [fields addSubview:password];
    name.nextKeyView = password;

    NSAlert *alert = [NSAlert new];
    alert.messageText = line.length ? [words substringToIndex:line.location] : words;
    alert.informativeText = line.length ? [words substringFromIndex:NSMaxRange(line)] : @"";
    alert.accessoryView = fields;
    [alert addButtonWithTitle:@"Sign In"];
    [alert addButtonWithTitle:@"Cancel"];
    alert.window.initialFirstResponder = name;
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        done(response == NSAlertFirstButtonReturn
             ? [NSURLCredential credentialWithUser:name.stringValue password:password.stringValue
                                       persistence:NSURLCredentialPersistenceForSession]
             : nil);
        password.stringValue = @"";
    }];
}

@implementation VeinDelegate (Login)

- (void)webView:(WKWebView *)view didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))decide
{
    NSURLProtectionSpace *space = challenge.protectionSpace;
    BOOL password = [@[ NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest ]
        containsObject:space.authenticationMethod];
    if (!password || space.isProxy) {
        // Certificates included: exactly what WebKit does when nobody answers.
        return decide(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    }
    BOOL literal = [space.host containsString:@":"] && ![space.host hasPrefix:@"["];
    NSString *server = [NSString stringWithFormat:literal ? @"%@://[%@]:%ld" : @"%@://%@:%ld",
                        space.protocol, space.host, (long)space.port];
    uint64_t token = vein_ask_text(^(NSString *words) {
        void (^answer)(NSURLCredential *) = ^(NSURLCredential *entered) {
            // Without a credential the server's own "not allowed" page is shown.
            decide(NSURLSessionAuthChallengeUseCredential, entered);
        };
        if (words.length) {
            ask(view.window, words, answer);
        } else {
            answer(nil);
        }
    });
    vein_push(VeinLoginAsked, (__bridge void *)view, challenge.previousFailureCount, token, server, nil);
}

@end
