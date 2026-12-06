#import "MPMenuBarController.h"
#import "MPAppDelegate.h"
#import "MPDocument.h"
#import "MPDocumentWindowController.h"

@interface MPMenuBarController ()
@property (strong) NSStatusItem *statusItem;
@property (strong) NSHashTable<NSWindow *> *hiddenWindows;
@end

@implementation MPMenuBarController

- (instancetype)init {
  self = [super init];
  if(self) {
    _hiddenWindows = NSHashTable.weakObjectsHashTable;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(_windowDidExitFullScreen:) name:NSWindowDidExitFullScreenNotification object:nil];
  }
  return self;
}

- (void)dealloc {
  [NSNotificationCenter.defaultCenter removeObserver:self];
  if(self.statusItem) [NSStatusBar.systemStatusBar removeStatusItem:self.statusItem];
}

- (NSArray<MPDocument *> *)_documents {
  return NSDocumentController.sharedDocumentController.documents;
}

- (void)setEnabled:(BOOL)enabled {
  if(_enabled == enabled) return;
  _enabled = enabled;
  if(!enabled) {
    for(NSWindow *window in self.hiddenWindows.allObjects) {
      if([[self _documents] containsObject:window.windowController.document]) [window makeKeyAndOrderFront:nil];
    }
    [self.hiddenWindows removeAllObjects];
    if(self.statusItem) [NSStatusBar.systemStatusBar removeStatusItem:self.statusItem];
    self.statusItem = nil;
    return;
  }
  self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
  NSImage *image = [[NSImage imageNamed:@"13_KeysTemplate"] copy];
  image.size = NSMakeSize(18, 18);
  image.template = YES;
  self.statusItem.button.image = image;
  if(!image) self.statusItem.button.title = @"MP";
  self.statusItem.button.toolTip = @"MacPass";
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@"MacPass"];
  menu.delegate = self;
  menu.autoenablesItems = NO;
  NSArray *items = @[
    @[@"MENUBAR_SHOW_DATABASES", NSStringFromSelector(@selector(showDatabaseWindows:))],
    @[@"MENUBAR_OPEN_DATABASE", NSStringFromSelector(@selector(openDatabase:))],
    @[@"MENUBAR_LOCK_DATABASES", NSStringFromSelector(@selector(lockDatabases:))],
    @[@"MENUBAR_CLOSE_DATABASES", NSStringFromSelector(@selector(closeDatabases:))],
    @[],
    @[@"MENUBAR_PREFERENCES", NSStringFromSelector(@selector(showPreferences:))],
    @[@"MENUBAR_QUIT", NSStringFromSelector(@selector(quit:))]
  ];
  for(NSArray<NSString *> *item in items) {
    if(item.count == 0) {
      [menu addItem:NSMenuItem.separatorItem];
      continue;
    }
    NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(item[0], @"") action:NSSelectorFromString(item[1]) keyEquivalent:@""];
    menuItem.target = self;
    [menu addItem:menuItem];
  }
  self.statusItem.menu = menu;
}

- (BOOL)hideDatabaseWindow:(NSWindow *)window {
  if(!self.enabled || !self.statusItem || window.attachedSheet ||
     ![window.windowController isKindOfClass:MPDocumentWindowController.class] ||
     ![window.windowController.document isKindOfClass:MPDocument.class]) return NO;
  [self.hiddenWindows addObject:window];
  if(window.styleMask & NSWindowStyleMaskFullScreen) [window toggleFullScreen:nil];
  else [window orderOut:nil];
  return YES;
}

- (void)_windowDidExitFullScreen:(NSNotification *)notification {
  NSWindow *window = notification.object;
  if(self.enabled && [self.hiddenWindows containsObject:window]) [window orderOut:nil];
}

- (BOOL)showDatabaseWindows:(id)sender {
  NSArray<MPDocument *> *documents = [self _documents];
  if(documents.count == 0) return NO;
  [self.hiddenWindows removeAllObjects];
  [NSApp activateIgnoringOtherApps:YES];
  for(MPDocument *document in documents) {
    for(NSWindowController *controller in document.windowControllers) {
      if(controller.window.miniaturized) [controller.window deminiaturize:sender];
      [controller showWindow:sender];
    }
  }
  return YES;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
  BOOL hasDocuments = [self _documents].count > 0;
  for(NSMenuItem *item in menu.itemArray) {
    if(item.action == @selector(lockDatabases:) || item.action == @selector(closeDatabases:)) item.enabled = hasDocuments;
  }
}

- (void)openDatabase:(id)sender {
  [NSApp activateIgnoringOtherApps:YES];
  [(MPAppDelegate *)NSApp.delegate openDatabase:sender];
}

- (void)showPreferences:(id)sender {
  [NSApp activateIgnoringOtherApps:YES];
  [(MPAppDelegate *)NSApp.delegate showPreferences:sender];
}

- (void)lockDatabases:(id)sender {
  [(MPAppDelegate *)NSApp.delegate lockAllDocuments];
}

- (void)closeDatabases:(id)sender {
  [self showDatabaseWindows:sender];
  [NSDocumentController.sharedDocumentController closeAllDocumentsWithDelegate:nil didCloseAllSelector:NULL contextInfo:NULL];
}

- (void)quit:(id)sender {
  [self showDatabaseWindows:sender];
  [NSApp terminate:sender];
}

@end
