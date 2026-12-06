//
//  MPDatabaseCreation.m
//  MacPass
//
//  Created by Michael Starke on 10.07.13.
//  Copyright (c) 2013 HicknHack Software GmbH. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <KeePassKit/KeePassKit.h>

#import "MPDocument.h"
#import "MPAppDelegate.h"
#import "MPAutotypeDaemon.h"
#import "MPConstants.h"
#import "MPDocumentWindowController.h"
#import "MPDocumentWindowDelegate.h"
#import "MPGeneralPreferencesController.h"
#import "MPMenuBarController.h"
#import "MPSettingsHelper.h"

@interface MPTestDocument : XCTestCase

@end

@interface MPMenuBarController (MPTestDocument)
@property (readonly) NSStatusItem *statusItem;
- (NSArray<MPDocument *> *)_documents;
@end

@interface MPAppDelegate (MPTestDocument)
@property (strong) MPMenuBarController *menuBarController;
@end

@interface MPAutotypeDaemon (MPTestDocument)
- (NSArray<MPDocument *> *)_documentsForAutotype;
@end

@interface MPSettingsHelper (MPTestDocument)
+ (NSDictionary *)_standardDefaults;
@end

@interface MPTestMenuBarController : MPMenuBarController
@property (copy) NSArray<MPDocument *> *testDocuments;
@end

@implementation MPTestMenuBarController
- (NSArray<MPDocument *> *)_documents { return self.testDocuments; }
@end

@interface MPTestMenuBar : XCTestCase
@property (strong) MPDocument *document;
@property (strong) NSWindow *window;
@property (strong) MPTestMenuBarController *controller;
@property (strong) MPMenuBarController *originalController;
@property (strong) MPDocumentWindowDelegate *windowDelegate;
@property (copy) void (^closeApprovalHandler)(NSDocument *, BOOL, void *);
@end

@implementation MPTestMenuBar

- (void)setUp {
  [super setUp];
  self.document = [[MPDocument alloc] initWithType:MPKdbxDocumentUTI error:NULL];
  self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 400)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                           backing:NSBackingStoreBuffered defer:NO];
  self.window.releasedWhenClosed = NO;
  MPDocumentWindowController *windowController = [[MPDocumentWindowController alloc] initWithWindow:self.window];
  [self.document addWindowController:windowController];
  [NSDocumentController.sharedDocumentController addDocument:self.document];
  self.controller = [[MPTestMenuBarController alloc] init];
  self.controller.testDocuments = @[self.document];
  self.originalController = [(MPAppDelegate *)NSApp.delegate menuBarController];
  [(MPAppDelegate *)NSApp.delegate setMenuBarController:self.controller];
  self.windowDelegate = [[MPDocumentWindowDelegate alloc] init];
  self.window.delegate = self.windowDelegate;
}

- (void)tearDown {
  self.controller.enabled = NO;
  [(MPAppDelegate *)NSApp.delegate setMenuBarController:self.originalController];
  self.window.delegate = nil;
  [self.document updateChangeCount:NSChangeCleared];
  [self.document close];
  [self.window orderOut:nil];
  self.controller = nil;
  self.document = nil;
  self.window = nil;
  [super tearDown];
}

- (void)testMenuBarOptionIsDisabledByDefault {
  XCTAssertEqualObjects([MPSettingsHelper _standardDefaults][kMPSettingsKeyCloseWindowsToMenuBar], @NO);
  XCTAssertFalse(self.controller.enabled);
  XCTAssertNil(self.controller.statusItem);
  XCTAssertFalse([self.controller hideDatabaseWindow:self.window]);
}

- (void)testCloseButtonHidesWithoutClosingDatabaseOrLosingChanges {
  self.controller.enabled = YES;
  [self.window orderFront:nil];
  [self.document updateChangeCount:NSChangeDone];
  KPKTree *tree = self.document.tree;
  [self.window performClose:nil];
  XCTAssertFalse(self.window.visible);
  XCTAssertNil(self.window.attachedSheet);
  XCTAssertEqual(self.document.tree, tree);
  XCTAssertFalse(self.document.encrypted);
  XCTAssertTrue(self.document.documentEdited);
  XCTAssertTrue([NSDocumentController.sharedDocumentController.documents containsObject:self.document]);
  XCTAssertEqual(self.document.windowControllers.count, 1);
  XCTAssertFalse([(MPAppDelegate *)NSApp.delegate applicationShouldTerminateAfterLastWindowClosed:NSApp]);
}

- (void)testHiddenDatabaseRemainsAvailableToGlobalAutotype {
  self.controller.enabled = YES;
  [self.window performClose:nil];
  NSArray *documents = [MPAutotypeDaemon.defaultDaemon _documentsForAutotype];
  XCTAssertTrue([documents containsObject:self.document]);
  XCTAssertEqual([documents filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id document, NSDictionary *bindings) {
    return document == self.document;
  }]].count, 1);
}

- (void)testCloseButtonClosesDatabaseWhenOptionIsDisabled {
  [self.window orderFront:nil];
  [self.window performClose:nil];
  XCTAssertFalse([NSDocumentController.sharedDocumentController.documents containsObject:self.document]);
  XCTAssertNil(self.document.tree);
}

- (void)testDocumentCloseApprovalStillWorksInMenuBarMode {
  self.controller.enabled = YES;
  [self.controller hideDatabaseWindow:self.window];
  XCTestExpectation *approval = [self expectationWithDescription:@"Explicit database close is approved"];
  self.closeApprovalHandler = ^(NSDocument *document, BOOL shouldClose, void *contextInfo) {
    XCTAssertTrue(shouldClose);
    XCTAssertEqual(document, self.document);
    [approval fulfill];
  };
  [self.document canCloseDocumentWithDelegate:self shouldCloseSelector:@selector(document:shouldClose:contextInfo:) contextInfo:NULL];
  [self waitForExpectationsWithTimeout:2 handler:nil];
  self.closeApprovalHandler = nil;
}

- (void)document:(NSDocument *)document shouldClose:(BOOL)shouldClose contextInfo:(void *)contextInfo {
  self.closeApprovalHandler(document, shouldClose, contextInfo);
}

- (void)testHideNotifiesWindowCloseDelegateWithoutClosing {
  self.controller.enabled = YES;
  [self.document updateChangeCount:NSChangeDone];
  XCTestExpectation *approval = [self expectationWithDescription:@"Window close is declined after hiding"];
  self.closeApprovalHandler = ^(NSDocument *document, BOOL shouldClose, void *contextInfo) {
    XCTAssertFalse(shouldClose);
    XCTAssertEqual(document, self.document);
    XCTAssertEqual(contextInfo, (__bridge void *)approval);
    [approval fulfill];
  };
  [self.document shouldCloseWindowController:self.window.windowController delegate:self shouldCloseSelector:@selector(document:shouldClose:contextInfo:) contextInfo:(__bridge void *)approval];
  [self waitForExpectationsWithTimeout:2 handler:nil];
  self.closeApprovalHandler = nil;
}

- (void)testMenuBarRestoresDatabaseWindows {
  self.controller.enabled = YES;
  XCTAssertTrue([self.controller hideDatabaseWindow:self.window]);
  XCTAssertTrue([self.controller showDatabaseWindows:nil]);
  XCTAssertTrue(self.window.visible);
  XCTAssertTrue([self.controller hideDatabaseWindow:self.window]);
  XCTAssertFalse([(MPAppDelegate *)NSApp.delegate applicationShouldHandleReopen:NSApp hasVisibleWindows:NO]);
  XCTAssertTrue(self.window.visible);
}

- (void)testDisablingMenuBarRestoresOnlyRetainedWindows {
  self.controller.enabled = YES;
  [self.controller hideDatabaseWindow:self.window];
  self.controller.enabled = NO;
  XCTAssertTrue(self.window.visible);
  XCTAssertNil(self.controller.statusItem);
  XCTAssertFalse([self.controller hideDatabaseWindow:self.window]);
}

- (void)testMenuBarDoesNotInterceptOtherWindowsOrSheets {
  self.controller.enabled = YES;
  NSWindow *other = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  XCTAssertFalse([self.controller hideDatabaseWindow:other]);
  [self.window beginSheet:other completionHandler:nil];
  XCTAssertFalse([self.controller hideDatabaseWindow:self.window]);
  [self.window endSheet:other];
  [other orderOut:nil];
}

- (void)testDatabaseCanStillBeClosedExplicitly {
  self.controller.enabled = YES;
  [self.controller hideDatabaseWindow:self.window];
  [self.document close];
  XCTAssertFalse([NSDocumentController.sharedDocumentController.documents containsObject:self.document]);
  XCTAssertNil(self.document.tree);
  self.controller.testDocuments = @[];
  self.controller.enabled = NO;
  XCTAssertFalse(self.window.visible);
}

- (void)testMenuBarOffersRestoreLockCloseAndQuit {
  self.controller.enabled = YES;
  NSMenu *menu = self.controller.statusItem.menu;
  XCTAssertNotNil(self.controller.statusItem.button.image);
  for(NSString *selector in @[@"showDatabaseWindows:", @"openDatabase:", @"lockDatabases:", @"closeDatabases:", @"showPreferences:", @"quit:"]) {
    NSInteger index = [menu indexOfItemWithTarget:self.controller andAction:NSSelectorFromString(selector)];
    XCTAssertNotEqual(index, -1, @"%@", selector);
  }
  self.controller.testDocuments = @[];
  [self.controller menuNeedsUpdate:menu];
  XCTAssertFalse([menu itemAtIndex:2].enabled);
  XCTAssertFalse([menu itemAtIndex:3].enabled);
  XCTAssertFalse([self.controller showDatabaseWindows:nil]);
}

- (void)testMenuBarPreferenceLayoutAndBinding {
  MPGeneralPreferencesController *preferences = [[MPGeneralPreferencesController alloc] init];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 400) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  window.contentViewController = preferences;
  [window orderFront:nil];
  [preferences.view layoutSubtreeIfNeeded];
  [preferences.view displayIfNeeded];
  XCTAssertNotNil([preferences.closeWindowsToMenuBarButton infoForBinding:NSValueBinding]);
  XCTAssertEqualObjects(preferences.closeWindowsToMenuBarButton.title, NSLocalizedString(@"CLOSE_WINDOWS_TO_MENUBAR", @""));
  for(NSString *language in @[@"en", @"zh-Hans", @"zh-Hant"]) {
    NSBundle *bundle = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
    preferences.closeWindowsToMenuBarButton.title = [bundle localizedStringForKey:@"CLOSE_WINDOWS_TO_MENUBAR" value:nil table:nil];
    preferences.closeWindowsToMenuBarHint.stringValue = [bundle localizedStringForKey:@"CLOSE_WINDOWS_TO_MENUBAR_HINT" value:nil table:nil];
    [preferences.view layoutSubtreeIfNeeded];
    NSRect hint = preferences.closeWindowsToMenuBarHint.frame;
    XCTAssertTrue(NSContainsRect(preferences.view.bounds, hint), @"%@", language);
    XCTAssertGreaterThan(hint.size.height, 40);
    XCTAssertLessThanOrEqual([preferences.closeWindowsToMenuBarHint.cell cellSizeForBounds:preferences.closeWindowsToMenuBarHint.bounds].height, hint.size.height, @"%@", language);
    XCTAssertTrue(NSContainsRect(preferences.view.bounds, preferences.closeWindowsToMenuBarButton.frame), @"%@", language);
  }
  [window orderOut:nil];
}

@end

@implementation MPTestDocument

- (void)testCreateEmptyDocument {
  MPDocument *document = [[MPDocument alloc] init];
  XCTAssertNotNil(document, @"Document should be created");
  XCTAssertNil(document.tree, @"Allocated document should not have a tree");
  XCTAssertFalse(document.encrypted, @"Document cannot be encrypted without a tree");
  XCTAssertNil(document.compositeKey, @"Document shoudl have not key at all");
}

- (void)testCreateUntitledDocument {
  MPDocument *document = [[MPDocument alloc] initWithType:@"" error:nil];
  XCTAssertNotNil(document, @"Document should be created");
  KPKFileVersion kdb = { KPKDatabaseFormatKdb, kKPKKdbFileVersion };
  XCTAssertEqual(NSOrderedSame, KPKFileVersionCompare(kdb, document.tree.minimumVersion), @"Tree should be Legacy Version in default case");
  XCTAssertFalse(document.encrypted, @"Document cannot be encrypted at creation");
  XCTAssertFalse(document.compositeKey.hasKeys, @"Document has no Password/Keyfile and thus is not secured");

}

@end
