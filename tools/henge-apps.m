// A launcher that runs inside the guest and covers the desktop without changing its settings.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <limits.h>

@interface HengeAppsLauncher : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property(nonatomic, strong) NSPanel *panel;
@property(nonatomic, strong) NSArray<NSWindow *> *backdrops;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSRunningApplication *> *opened;
@property(nonatomic, strong) NSRunningApplication *previousApp;
@property(nonatomic, strong) NSButton *quitButton;
@property(nonatomic, strong) NSButton *renderButton;
@property(nonatomic, strong) NSTextField *status;
@property(nonatomic, strong) NSURL *blender;
@property(nonatomic, strong) NSTask *renderTask;
@end

@implementation HengeAppsLauncher

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.opened = [NSMutableDictionary dictionary];
    NSRunningApplication *prior = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (prior != NSRunningApplication.currentApplication && [prior hide]) self.previousApp = prior;

    NSButton *open = [NSButton buttonWithTitle:@"Open App…" target:self action:@selector(openApp:)];
    self.quitButton = [NSButton buttonWithTitle:@"Quit App…" target:self action:@selector(quitApp:)];
    NSButton *exit = [NSButton buttonWithTitle:@"Exit Apps Only" target:NSApp action:@selector(terminate:)];
    NSButton *blender = [NSButton buttonWithTitle:@"Open Blender" target:self action:@selector(openBlender:)];
    self.renderButton = [NSButton buttonWithTitle:@"CPU Render…" target:self action:@selector(renderBlender:)];
    self.status = [NSTextField labelWithString:@""];
    self.status.textColor = NSColor.secondaryLabelColor;
    self.quitButton.enabled = NO;
    NSStackView *buttons = [NSStackView stackViewWithViews:@[open, self.quitButton, blender, self.renderButton, exit]];
    buttons.spacing = 8;
    NSStackView *content = [NSStackView stackViewWithViews:@[buttons, self.status]];
    content.orientation = NSUserInterfaceLayoutOrientationVertical;
    content.alignment = NSLayoutAttributeLeading;
    content.spacing = 4;
    content.edgeInsets = NSEdgeInsetsMake(12, 14, 8, 14);

    NSSize size = content.fittingSize;
    self.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskUtilityWindow
                                            backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"Apps Only";
    self.panel.delegate = self;
    self.panel.floatingPanel = YES;
    self.panel.hidesOnDeactivate = NO;
    self.panel.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace;
    self.panel.contentView = content;
    [self applicationDidChangeScreenParameters:notification];
    NSRect frame = NSScreen.mainScreen.visibleFrame;
    [self.panel setFrameTopLeftPoint:NSMakePoint(NSMidX(frame) - NSWidth(self.panel.frame) / 2, NSMaxY(frame) - 12)];
    [NSApp activateIgnoringOtherApps:YES];
    [self.panel makeKeyAndOrderFront:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(appTerminated:)
        name:NSWorkspaceDidTerminateApplicationNotification object:nil];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    (void)notification;
    NSMutableArray<NSWindow *> *screens = [NSMutableArray array];
    for (NSScreen *screen in NSScreen.screens) {
        NSWindow *backdrop = [[NSWindow alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless
            backing:NSBackingStoreBuffered defer:NO];
        backdrop.opaque = YES;
        backdrop.backgroundColor = NSColor.blackColor;
        backdrop.hasShadow = NO;
        backdrop.ignoresMouseEvents = YES;
        backdrop.level = CGWindowLevelForKey(kCGDesktopIconWindowLevelKey) + 1;
        backdrop.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary;
        [backdrop orderFront:nil];
        [screens addObject:backdrop];
    }
    for (NSWindow *backdrop in self.backdrops) [backdrop orderOut:nil];
    self.backdrops = screens;
}

- (void)openApp:(id)sender {
    (void)sender;
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.allowedContentTypes = @[UTTypeApplicationBundle];
    picker.directoryURL = [NSURL fileURLWithPath:@"/Applications" isDirectory:YES];
    picker.prompt = @"Open App";
    [picker beginSheetModalForWindow:self.panel completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && picker.URL) [self launch:picker.URL];
    }];
}

- (void)launch:(NSURL *)url {
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:NSWorkspaceOpenConfiguration.configuration
        completionHandler:^(NSRunningApplication *app, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (app && !app.terminated) {
                    self.opened[@(app.processIdentifier)] = app;
                    self.quitButton.enabled = YES;
                } else if (error) [self showError:error];
            });
        }];
}

- (void)showError:(NSError *)error {
    [[NSAlert alertWithError:error] beginSheetModalForWindow:self.panel completionHandler:nil];
}

static NSURL *blenderExecutable(NSURL *application) {
    NSURL *executable = application ? [NSBundle bundleWithURL:application].executableURL : nil;
    if (![executable.lastPathComponent.lowercaseString isEqualToString:@"blender"]) return nil;
    return [NSFileManager.defaultManager isExecutableFileAtPath:executable.path] ? executable : nil;
}

- (void)chooseBlender:(void (^)(NSURL *application))action {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *application = self.blender ?: [workspace URLForApplicationWithBundleIdentifier:@"org.blenderfoundation.blender"];
    if (!blenderExecutable(application)) application = [NSURL fileURLWithPath:@"/Applications/Blender.app"];
    if (blenderExecutable(application)) { self.blender = application; action(application); return; }

    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.allowedContentTypes = @[UTTypeApplicationBundle];
    picker.directoryURL = [NSURL fileURLWithPath:@"/Applications" isDirectory:YES];
    picker.prompt = @"Select Blender";
    picker.message = @"Select an Apple silicon version of Blender installed in this Mac.";
    [picker beginSheetModalForWindow:self.panel completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) return;
        if (!blenderExecutable(picker.URL)) { self.status.stringValue = @"Choose a Blender.app bundle."; return; }
        self.blender = picker.URL;
        action(picker.URL);
    }];
}

- (void)openBlender:(id)sender {
    (void)sender;
    [self chooseBlender:^(NSURL *application) { [self launch:application]; }];
}

- (void)renderBlender:(id)sender {
    (void)sender;
    if (self.renderTask) {
        if (self.renderTask.running) [self.renderTask terminate];
        self.renderButton.enabled = NO;
        return;
    }
    [self chooseBlender:^(NSURL *application) { [self chooseRenderFile:application]; }];
}

- (void)chooseRenderFile:(NSURL *)application {
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"blend"]];
    picker.prompt = @"Render on CPU";
    NSTextField *frameNumber = [NSTextField textFieldWithString:@"1"];
    [frameNumber.widthAnchor constraintEqualToConstant:80].active = YES;
    NSStackView *frame = [NSStackView stackViewWithViews:@[[NSTextField labelWithString:@"Frame"], frameNumber]];
    picker.accessoryView = frame;
    [picker beginSheetModalForWindow:self.panel completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK || !picker.URL) return;
        NSInteger number = 0;
        NSScanner *scanner = [NSScanner scannerWithString:frameNumber.stringValue];
        if (![scanner scanInteger:&number] || !scanner.atEnd || number <= 0 || number > INT_MAX) {
            self.status.stringValue = @"Enter a positive frame number.";
            return;
        }
        [self startRender:picker.URL using:application frame:number];
    }];
}

- (void)startRender:(NSURL *)blend using:(NSURL *)application frame:(NSInteger)frame {
    NSURL *executable = blenderExecutable(application);
    if (!executable) { self.status.stringValue = @"Blender.app is unavailable."; return; }
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *documents = [files URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *root = [documents URLByAppendingPathComponent:@"Henge Renders" isDirectory:YES];
    NSURL *output = [root URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSError *error = nil;
    if (![files createDirectoryAtURL:output withIntermediateDirectories:YES attributes:nil error:&error]) { [self showError:error]; return; }

    NSURL *log = [output URLByAppendingPathComponent:@"render.log"];
    if (![[NSData data] writeToURL:log options:NSDataWritingWithoutOverwriting error:&error]) { [self showError:error]; return; }
    NSFileHandle *stream = [NSFileHandle fileHandleForWritingToURL:log error:&error];
    if (!stream) { [self showError:error]; return; }
    NSURL *image = [output URLByAppendingPathComponent:[NSString stringWithFormat:@"frame_%04ld.png", (long)frame]];
    NSTask *task = [NSTask new];
    task.executableURL = executable;
    task.arguments = @[@"--background", @"--disable-autoexec", blend.path, @"-E", @"CYCLES",
                       @"-o", [output URLByAppendingPathComponent:@"frame_####"].path, @"-F", @"PNG", @"-x", @"1",
                       @"-f", [@(frame) stringValue], @"--", @"--cycles-device", @"CPU"];
    task.standardOutput = stream;
    task.standardError = stream;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    __weak HengeAppsLauncher *launcher = self;
    task.terminationHandler = ^(NSTask *ended) {
        [stream closeFile];
        dispatch_async(dispatch_get_main_queue(), ^{
            [launcher renderFinished:ended image:image log:log];
        });
    };
    if (![task launchAndReturnError:&error]) { [stream closeFile]; [self showError:error]; return; }
    self.renderTask = task;
    self.renderButton.title = @"Stop Render";
    self.status.stringValue = [NSString stringWithFormat:@"Rendering frame %ld on CPU…", (long)frame];
}

- (void)renderFinished:(NSTask *)task image:(NSURL *)image log:(NSURL *)log {
    if (self.renderTask != task) return;
    self.renderTask = nil;
    self.renderButton.title = @"CPU Render…";
    self.renderButton.enabled = YES;
    BOOL succeeded = task.terminationStatus == 0 && [NSFileManager.defaultManager fileExistsAtPath:image.path];
    self.status.stringValue = succeeded ? @"Render saved in Documents ▸ Henge Renders" : @"Render stopped. See render.log.";
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[succeeded ? image : log]];
}

- (void)appTerminated:(NSNotification *)notification {
    NSRunningApplication *app = notification.userInfo[NSWorkspaceApplicationKey];
    if (!app) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.opened removeObjectForKey:@(app.processIdentifier)];
        self.quitButton.enabled = self.opened.count > 0;
    });
}

- (void)quitApp:(id)sender {
    (void)sender;
    NSArray<NSRunningApplication *> *apps = [self.opened.allValues sortedArrayUsingComparator:^NSComparisonResult(NSRunningApplication *a, NSRunningApplication *b) {
        return [a.localizedName localizedStandardCompare:b.localizedName];
    }];
    if (!apps.count) return;
    NSPopUpButton *choices = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 250, 24) pullsDown:NO];
    for (NSRunningApplication *app in apps) [choices addItemWithTitle:[NSString stringWithFormat:@"%@ (%d)", app.localizedName ?: @"App", app.processIdentifier]];
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Quit an app";
    alert.accessoryView = choices;
    [alert addButtonWithTitle:@"Quit App"];
    [alert addButtonWithTitle:@"Cancel"];
    [alert beginSheetModalForWindow:self.panel completionHandler:^(NSModalResponse result) {
        if (result != NSAlertFirstButtonReturn || choices.indexOfSelectedItem < 0) return;
        NSRunningApplication *app = apps[(NSUInteger)choices.indexOfSelectedItem];
        if (!app.terminated && ![app terminate]) {
            NSAlert *failure = [NSAlert new];
            failure.messageText = @"The app could not quit";
            [failure beginSheetModalForWindow:self.panel completionHandler:nil];
        }
    }];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    [NSApp terminate:sender];
    return NO;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)application {
    (void)application;
    if (!self.renderTask.running) return NSTerminateNow;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Stop the Blender render and exit?";
    [alert addButtonWithTitle:@"Keep Rendering"];
    [alert addButtonWithTitle:@"Stop and Exit"];
    if ([alert runModal] != NSAlertSecondButtonReturn) return NSTerminateCancel;
    if (self.renderTask.running) [self.renderTask terminate];
    return NSTerminateNow;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    if (self.previousApp.hidden) [self.previousApp unhide];
}

@end

int henge_apps_run(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) HengeAppsLauncher *launcher = [HengeAppsLauncher new];
        app.delegate = launcher;
        [app run];
        return 0;
    }
}
