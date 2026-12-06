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
#import "MPPasswordInputController.h"
#import "MPDocument+BiometricEncryptionSupport.h"

@interface MPPasswordInputController (MPTestDocument)
@property (readonly) NSTextField *passwordTextField;
@property (readonly) NSButton *touchIdButton;
@property (readonly) NSButton *unlockButton;
@property (readonly) NSTextField *messageInfoTextField;
@property (readonly) BOOL automaticTouchIDPending;
- (void)_tryAutomaticTouchID;
- (BOOL)_canPresentTouchID;
- (BOOL)_touchIDStorageEnabled;
- (void)_focusPasswordInput;
- (KPKCompositeKey *)_compositeKeyForTouchIDData:(NSData *)data error:(NSError **)error;
- (void)unlockWithTouchID:(id)sender;
- (void)_submit:(id)sender;
@end

@interface MPDocumentWindowController (MPTestDocument)
- (void)_didLockDatabase:(NSNotification *)notification;
- (void)_didRevertDocument:(NSNotification *)notification;
@end

@interface MPTestBiometricDocument : MPDocument
@property (copy) NSData *testEncryptedKey;
@end

@implementation MPTestBiometricDocument
- (NSData *)encryptedKeyData { return self.testEncryptedKey; }
@end

@interface MPTestBiometricPasswordInput : MPPasswordInputController
@property (strong) KPKCompositeKey *testCompositeKey;
@property (strong) NSError *testAuthenticationError;
@property (assign) NSUInteger authenticationAttempts;
@property (assign) NSUInteger passwordFallbacks;
@property (assign) BOOL testIsForeground;
@property (assign) BOOL testTouchIDEnabled;
@end

@implementation MPTestBiometricPasswordInput
- (BOOL)_touchIDStorageEnabled { return self.testTouchIDEnabled; }
- (BOOL)_canPresentTouchID {
  return self.testIsForeground && self.view.window.visible && !self.view.window.attachedSheet;
}
- (KPKCompositeKey *)_compositeKeyForTouchIDData:(NSData *)data error:(NSError **)error {
  self.authenticationAttempts++;
  if(error) *error = self.testAuthenticationError;
  return self.testCompositeKey;
}
- (void)_focusPasswordInput {
  self.passwordFallbacks++;
  [super _focusPasswordInput];
}
@end

@interface MPTestTouchIDUnlock : XCTestCase
@property (strong) MPTestBiometricDocument *document;
@property (strong) NSWindow *window;
@property (strong) NSWindowController *windowController;
@property (strong) MPTestBiometricPasswordInput *controller;
@end

@implementation MPTestTouchIDUnlock

- (void)setUp {
  [super setUp];
  self.document = [[MPTestBiometricDocument alloc] initWithType:MPKdbxDocumentUTI error:NULL];
  self.document.fileURL = [NSURL fileURLWithPath:@"/tmp/macpass-touch-id-regression.kdbx"];
  self.document.testEncryptedKey = [@"mock-encrypted-key" dataUsingEncoding:NSUTF8StringEncoding];
  self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 400) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
  self.window.releasedWhenClosed = NO;
  self.windowController = [[NSWindowController alloc] initWithWindow:self.window];
  [self.document addWindowController:self.windowController];
  self.controller = [[MPTestBiometricPasswordInput alloc] init];
  self.controller.testIsForeground = YES;
  self.controller.testTouchIDEnabled = YES;
  self.window.contentViewController = self.controller;
  [NSApp activateIgnoringOtherApps:YES];
  [self.window makeKeyAndOrderFront:nil];
}

- (void)tearDown {
  [self.controller viewWillDisappear];
  [self.document updateChangeCount:NSChangeCleared];
  [self.document close];
  [self.window orderOut:nil];
  self.controller = nil;
  self.windowController = nil;
  self.window = nil;
  self.document = nil;
  [super tearDown];
}

- (void)testStoredKeyAutomaticallyUsesTouchIDOnce {
  self.controller.testCompositeKey = [[KPKCompositeKey alloc] init];
  XCTestExpectation *unlocked = [self expectationWithDescription:@"Stored key unlocks database"];
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    XCTAssertEqual(key, self.controller.testCompositeKey);
    XCTAssertNil(keyURL);
    XCTAssertFalse(didCancel);
    XCTAssertTrue(NSThread.isMainThread);
    [unlocked fulfill];
    return YES;
  }];
  [self waitForExpectationsWithTimeout:2 handler:nil];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
  XCTAssertEqual(self.controller.passwordFallbacks, 0);
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
}

- (void)testCancellationFallsBackToPasswordWithoutAutomaticRetry {
  self.controller.testAuthenticationError = [NSError errorWithDomain:NSOSStatusErrorDomain code:errSecUserCanceled userInfo:nil];
  __block NSUInteger unlocks = 0;
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    unlocks++;
    XCTAssertNotNil(key);
    XCTAssertFalse(didCancel);
    return YES;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
  XCTAssertEqual(unlocks, 0);
  XCTAssertEqual(self.controller.passwordFallbacks, 1);
  XCTAssertTrue(self.controller.touchIdButton.enabled);
  XCTAssertEqual(self.window.firstResponder, self.controller.passwordTextField.currentEditor);
  [self.controller _tryAutomaticTouchID];
  [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidBecomeKeyNotification object:self.window];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
  self.document.fileURL = nil;
  self.controller.passwordTextField.stringValue = @"database-password";
  [self.controller _submit:self.controller.unlockButton];
  XCTAssertEqual(unlocks, 1);
  XCTAssertFalse(self.controller.automaticTouchIDPending);
}

- (void)testAuthenticationFailureDoesNotSubmitDatabaseKeyAndAllowsManualRetry {
  self.controller.testAuthenticationError = [NSError errorWithDomain:NSOSStatusErrorDomain code:errSecAuthFailed userInfo:nil];
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    XCTFail(@"Failed biometric authentication must not attempt database unlock");
    return NO;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.passwordFallbacks, 1);
  [self.controller unlockWithTouchID:self];
  XCTAssertEqual(self.controller.authenticationAttempts, 2);
  XCTAssertEqual(self.controller.passwordFallbacks, 2);
}

- (void)testStaleStoredKeyFallsBackToPasswordWithDatabaseError {
  self.controller.testCompositeKey = [[KPKCompositeKey alloc] init];
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    *error = [NSError errorWithDomain:@"MPTestDatabaseUnlock" code:KPKErrorPasswordAndOrKeyfileWrong userInfo:nil];
    return NO;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
  XCTAssertEqual(self.controller.passwordFallbacks, 1);
  XCTAssertFalse(self.controller.messageInfoTextField.hidden);
  XCTAssertFalse(self.controller.automaticTouchIDPending);
}

- (void)testMissingKeyAndDisabledTouchIDDoNotAuthenticate {
  self.document.testEncryptedKey = nil;
  passwordInputCompletionBlock handler = ^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    XCTFail(@"No saved key or disabled Touch ID must not attempt database unlock");
    return NO;
  };
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:handler];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  XCTAssertTrue(self.controller.touchIdButton.hidden);
  self.document.testEncryptedKey = [NSData data];
  self.controller.testTouchIDEnabled = NO;
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:handler];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  XCTAssertTrue(self.controller.touchIdButton.hidden);
}

- (void)testHiddenAndDismissedWindowsDoNotAuthenticate {
  [self.window orderOut:nil];
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    return NO;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  XCTAssertTrue(self.controller.automaticTouchIDPending);
  [self.controller viewWillDisappear];
  [self.window makeKeyAndOrderFront:nil];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
}

- (void)testBackgroundWindowWaitsForActivationBeforePrompting {
  self.controller.testIsForeground = NO;
  [self.controller requestPasswordWithMessage:nil cancelLabel:nil preferTouchID:YES completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    return NO;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  XCTAssertTrue(self.controller.automaticTouchIDPending);
  self.controller.testIsForeground = YES;
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 1);
  XCTAssertFalse(self.controller.automaticTouchIDPending);
}

- (void)testLockAndExternalChangeDoNotStartAutomaticUnlock {
  MPDocumentWindowController *windowController = [[MPDocumentWindowController alloc] initWithWindow:self.window];
  [self.document addWindowController:windowController];
  [windowController setValue:self.controller forKey:@"passwordInputController"];
  [windowController _didLockDatabase:nil];
  XCTAssertFalse(self.controller.automaticTouchIDPending);
  [self.controller _tryAutomaticTouchID];
  [windowController _didRevertDocument:nil];
  XCTAssertFalse(self.controller.automaticTouchIDPending);
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  [windowController showPasswordInput];
  XCTAssertTrue(self.controller.automaticTouchIDPending);
}

- (void)testMergePasswordRequestRemainsManual {
  [self.controller requestPasswordWithMessage:@"Merge password" cancelLabel:@"Cancel" completionHandler:^BOOL(KPKCompositeKey *key, NSURL *keyURL, BOOL didCancel, NSError **error) {
    return NO;
  }];
  [self.controller _tryAutomaticTouchID];
  XCTAssertEqual(self.controller.authenticationAttempts, 0);
  XCTAssertFalse(self.controller.automaticTouchIDPending);
}

@end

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
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 580) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  window.contentViewController = preferences;
  [window orderFront:nil];
  [preferences.view layoutSubtreeIfNeeded];
  [preferences.view displayIfNeeded];
  XCTAssertNotNil([preferences.closeWindowsToMenuBarButton infoForBinding:NSValueBinding]);
  XCTAssertEqualObjects(preferences.closeWindowsToMenuBarButton.title, NSLocalizedString(@"CLOSE_WINDOWS_TO_MENUBAR", @""));
  XCTAssertTrue(NSContainsRect(preferences.view.bounds, preferences.autotypeSearchFieldsStackView.frame));
  XCTAssertGreaterThanOrEqual(NSMinY(preferences.closeWindowsToMenuBarHint.frame), NSMaxY(preferences.autotypeSearchFieldsStackView.frame) + 15);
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
