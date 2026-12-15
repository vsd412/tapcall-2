#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import "USB.h"

// No HTTP server or networked content. The sole page is a signed bundle resource.
@interface Controller : NSObject <NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate>
@property (strong) NSWindow *window;
@property (strong) WKWebView *web;
@property (strong) NSURL *page;
@property (strong) id displayActivity;
@property (strong) USB *usb;
@end

@implementation Controller
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSMenu *bar = [NSMenu new];
    NSMenuItem *entry = [bar addItemWithTitle:@"" action:nil keyEquivalent:@""];
    NSMenu *menu = [NSMenu new];
    NSString *language = NSLocale.preferredLanguages.firstObject;
    BOOL chinese = [language hasPrefix:@"zh"] || [language hasPrefix:@"yue"];
    BOOL traditional = [language containsString:@"Hant"] || [language containsString:@"HK"] ||
                       [language containsString:@"TW"] || [language containsString:@"MO"] ||
                       [language hasPrefix:@"yue"];
    [menu addItemWithTitle:chinese ? (traditional ? @"全螢幕" : @"全屏") : @"Full Screen"
                    action:@selector(toggleFullScreen:) keyEquivalent:@"f"].keyEquivalentModifierMask =
                    NSEventModifierFlagControl | NSEventModifierFlagCommand;
    [menu addItemWithTitle:chinese ? (traditional ? @"結束 Motion Replay" : @"退出 Motion Replay") :
                           @"Quit Motion Replay" action:@selector(terminate:) keyEquivalent:@"q"];
    entry.submenu = menu;
    NSApp.mainMenu = bar;

    NSRect available = NSScreen.mainScreen.visibleFrame;
    NSRect frame = NSMakeRect(0, 0, MIN(1340, available.size.width - 32),
                              MIN(840, available.size.height - 56));
    self.window = [[NSWindow alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.window.title = @"Motion Replay";
    self.window.contentMinSize = NSMakeSize(890, 560);
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    [config.userContentController addScriptMessageHandler:self name:@"presentation"];
    self.web = [[WKWebView alloc] initWithFrame:frame configuration:config];
    self.usb = [USB new];
    __weak WKWebView *pageView = self.web;
    self.usb.receive = ^(NSArray *packets) {
        [pageView callAsyncJavaScript:@"window.receiveMotion(batch)" arguments:@{@"batch":packets}
                             inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
    };
    self.web.navigationDelegate = self;
    self.window.contentView = self.web;
    self.page = [NSBundle.mainBundle URLForResource:@"index" withExtension:@"html"];
    [self.web loadFileURL:self.page allowingReadAccessToURL:self.page];
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self.web];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:NO];
    }
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
        decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    decisionHandler([action.request.URL isEqual:self.page] ?
                    WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!message.frameInfo.isMainFrame || ![message.frameInfo.request.URL isEqual:self.page] ||
        ![message.body isKindOfClass:NSString.class]) return;
    if ([message.body isEqual:@"usb"]) [self.usb start];
    if ([message.body isEqual:@"leave"]) [self.usb stop];
    if ([message.body length] == 1) [self.usb command:message.body];
    if ([message.body isEqual:@"full"]) [self.window toggleFullScreen:nil];
    if ([message.body isEqual:@"play"] && !self.displayActivity) {
        self.displayActivity = [NSProcessInfo.processInfo
            beginActivityWithOptions:NSActivityIdleDisplaySleepDisabled
            reason:@"Motion Replay"];
    }
    if ([message.body isEqual:@"pause"] && self.displayActivity) {
        [NSProcessInfo.processInfo endActivity:self.displayActivity];
        self.displayActivity = nil;
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }
- (void)applicationWillTerminate:(NSNotification *)note { [self.usb finish]; }
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view {
    [self.usb stop];
    [view reload];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        Controller *controller = [Controller new];
        app.delegate = controller;
        [app run];
    }
    return 0;
}
