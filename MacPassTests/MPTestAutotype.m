//
//  MPTestAutotype.m
//  MacPass
//
//  Created by Michael Starke on 07/08/15.
//  Copyright (c) 2015 HicknHack Software GmbH. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <XCTest/XCTest.h>
#import <KeePassKit/KeePassKit.h>

#import "MPAutotypeCandidateSelectionViewController.h"
#import "MPAutotypeBuilderViewController.h"
#import "MPAutotypeCommand.h"
#import "MPAutotypeContext.h"
#import "MPAutotypeDaemon.h"
#import "MPAutotypeEnvironment.h"
#import "MPAutotypePaste.h"
#import "MPAutotypeAction.h"
#import "MPAutotypeParser.h"
#import "MPAutotypeSequence.h"
#import "MPAutotypeDelay.h"
#import "MPAutotypeKeyPress.h"
#import "MPConstants.h"
#import "MPDocument.h"
#import "MPEntryInspectorViewController.h"
#import "MPGeneralPreferencesController.h"

#import "MPSettingsHelper.h"

#import "MPKeyMapper.h"

@interface MPAutotypeDaemon (MPTestAutotype)
- (void)_runAutotypeForUnlockedDocuments:(NSArray<MPDocument *> *)documents withEnvironment:(MPAutotypeEnvironment *)environment;
@end

@interface MPGeneralPreferencesController (MPTestAutotype)
@property (readonly) NSArray<NSButton *> *autotypeSearchFieldButtons;
@end

@interface MPSettingsHelper (MPTestAutotype)
+ (NSDictionary *)_standardDefaults;
@end

@interface MPAutotypeCandidateSelectionViewController (MPTestAutotype) <NSSearchFieldDelegate>
@property (readonly) NSSearchField *searchField;
@property (readonly) NSTableView *contextTableView;
@property (readonly) NSButton *selectAutotypeContextButton;
@property (readonly) NSArray<MPAutotypeContext *> *visibleCandidates;
@end

@interface MPTestAutotypeEnvironment : MPAutotypeEnvironment
@end

@implementation MPTestAutotypeEnvironment
- (NSString *)windowTitle {
  return @"Unmatched Login Window";
}
@end

@interface MPTestAutotypeOTPEntry : KPKEntry
@property (assign) NSUInteger counterUpdates;
@end

@implementation MPTestAutotypeOTPEntry
- (NSString *)generateHmacOTPUpdateCounter:(BOOL)update {
  if(update) self.counterUpdates++;
  return @"123456";
}
@end

@interface MPAutotypeSequence (MPTestAutotype)
@property (strong) NSPasteboard *pasteboard;
@end

@interface MPAutotypeBuilderViewController (MPTestAutotype) <NSTextViewDelegate>
@property (readonly) NSTextView *sequenceTextView;
@property (readonly) NSTextView *placeholderTextView;
@property (readonly) NSSearchField *placeholderSearchField;
- (void)controlTextDidChange:(NSNotification *)notification;
- (NSString *)_descriptionForPlaceholder:(NSString *)token;
- (NSPasteboard *)_placeholderPasteboard;
- (void)insertPlaceholder:(NSString *)placeholder;
- (void)applySequence:(id)sender;
- (void)cancel:(id)sender;
@end

@interface MPTestAutotypeBuilder : MPAutotypeBuilderViewController
@property (assign) BOOL dismissed;
@property (strong) NSPasteboard *testPasteboard;
@end

@implementation MPTestAutotypeBuilder
- (NSPasteboard *)_placeholderPasteboard {
  return self.testPasteboard;
}

- (void)dismissController:(id)sender {
  self.dismissed = YES;
}
@end

@interface MPTestAutotypeInspector : MPEntryInspectorViewController
@property (strong) MPAutotypeBuilderViewController *builder;
@end

@implementation MPTestAutotypeInspector
- (void)_showPopopver:(NSViewController *)viewController atView:(NSView *)view onEdge:(NSRectEdge)edge {
  self.builder = (MPAutotypeBuilderViewController *)viewController;
}
@end

@interface MPTestAutotypeAssociationTable : NSTableView
@end

@implementation MPTestAutotypeAssociationTable
- (NSInteger)selectedRow { return 0; }
@end


@interface MPTestAutotype : XCTestCase
@property (strong) KPKEntry *entry;
@property (strong) id originalSearchFields;
@end

@implementation MPTestAutotype

- (void)setUp {
  [super setUp];
  self.originalSearchFields = [NSUserDefaults.standardUserDefaults objectForKey:kMPSettingsKeyAutotypeSearchFields];
  [NSUserDefaults.standardUserDefaults setInteger:MPAutotypeSearchDefault forKey:kMPSettingsKeyAutotypeSearchFields];
  self.entry = [[KPKEntry alloc] init];
  self.entry.title = @"Title";
  self.entry.url = @"www.myurl.com";
  self.entry.username = @"User Name";
  self.entry.password = @"Pass👩🏿‍🔧word";
}

- (void)tearDown {
  if(self.originalSearchFields) [NSUserDefaults.standardUserDefaults setObject:self.originalSearchFields forKey:kMPSettingsKeyAutotypeSearchFields];
  else [NSUserDefaults.standardUserDefaults removeObjectForKey:kMPSettingsKeyAutotypeSearchFields];
  self.entry = nil;
  [super tearDown];
}

- (void)testGlobalAutotypeSearchesEligibleEntriesWhenWindowHasNoMatch {
  MPDocument *document = [[MPDocument alloc] initWithType:MPKdbxDocumentUTI error:NULL];
  KPKEntry *account = [document.tree createEntry:document.root];
  account.title = @"Example account";
  account.username = @"Café User";
  account.url = @"https://login.example.com";
  account.tags = @[@"personal"];
  account.password = @"NotIndexedForSearch";
  account.autotype.defaultKeystrokeSequence = @"{USERNAME}{TAB}{PASSWORD}";
  [account addToGroup:document.root];

  KPKEntry *disabled = [document.tree createEntry:document.root];
  disabled.title = @"Disabled account";
  disabled.autotype.enabled = NO;
  [disabled addToGroup:document.root];

  MPAutotypeDaemon *daemon = MPAutotypeDaemon.defaultDaemon;
  MPAutotypeEnvironment *environment = [MPTestAutotypeEnvironment environmentWithTargetApplication:nil entry:nil overrideSequence:nil];
  [daemon _runAutotypeForUnlockedDocuments:@[document] withEnvironment:environment];
  MPAutotypeCandidateSelectionViewController *controller = (id)daemon.matchSelectionWindow.contentViewController;
  [self addTeardownBlock:^{
    if(daemon.matchSelectionWindow.contentViewController == controller) {
      [controller cancelSelection:controller];
    }
  }];
  XCTAssertTrue(controller.isSearchable);
  XCTAssertNotNil(controller.searchField);
  NSTextView *fieldEditor = (id)controller.searchField.currentEditor;
  XCTAssertNotNil(fieldEditor);
  XCTAssertEqual(daemon.matchSelectionWindow.firstResponder, fieldEditor);
  XCTAssertFalse(controller.selectAutotypeContextButton.enabled);
  XCTAssertEqual(controller.contextTableView.selectedRow, -1);

  for(NSString *query in @[@"Example account", @" CAFE ", @"login.example.com", @"personal"]) {
    controller.searchField.stringValue = query;
    [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
    XCTAssertEqual(controller.visibleCandidates.count, 1, @"%@", query);
    XCTAssertEqual(controller.visibleCandidates.firstObject.entry, account);
    XCTAssertEqualObjects(controller.visibleCandidates.firstObject.command, @"{USERNAME}{TAB}{PASSWORD}");
    XCTAssertTrue(controller.selectAutotypeContextButton.enabled);
  }

  for(NSString *query in @[@"Disabled account", @"NotIndexedForSearch"]) {
    controller.searchField.stringValue = query;
    [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
    XCTAssertEqual(controller.visibleCandidates.count, 0);
    XCTAssertFalse(controller.selectAutotypeContextButton.enabled);
  }
  XCTAssertTrue([controller control:controller.searchField textView:fieldEditor doCommandBySelector:@selector(insertNewline:)]);
  XCTAssertNotNil(daemon.matchSelectionWindow);
  XCTAssertTrue([controller control:controller.searchField textView:fieldEditor doCommandBySelector:@selector(cancelOperation:)]);
  XCTAssertNil(daemon.matchSelectionWindow);
}

- (void)testSearchFieldsDefaultsPreserveOriginalScope {
  XCTAssertEqualObjects([MPSettingsHelper _standardDefaults][kMPSettingsKeyAutotypeSearchFields], @(MPAutotypeSearchDefault));
  XCTAssertEqual(MPAutotypeSearchDefault & (MPAutotypeSearchPassword | MPAutotypeSearchCustomFields | MPAutotypeSearchNotes | MPAutotypeSearchGroup), 0);
}

- (void)testSearchFieldsCanBeEnabledIndependentlyAndRefreshLive {
  KPKGroup *group = [[KPKGroup alloc] init];
  group.title = @"unique-group";
  [self.entry addToGroup:group];
  self.entry.title = @"unique-title";
  self.entry.username = @"unique-user";
  self.entry.url = @"https://unique-url.test";
  self.entry.tags = @[@"unique-tag"];
  self.entry.notes = @"unique-note";
  self.entry.password = @"unique-password";
  [self.entry addCustomAttribute:[[KPKAttribute alloc] initWithKey:@"unique-custom-name" value:@"unique-custom-value" isProtected:YES]];
  MPAutotypeCandidateSelectionViewController *controller = [[MPAutotypeCandidateSelectionViewController alloc] init];
  controller.searchable = YES;
  controller.candidates = @[[[MPAutotypeContext alloc] initWithDefaultSequenceForEntry:self.entry]];
  [controller view];
  NSArray<NSArray *> *queries = @[
    @[@(MPAutotypeSearchTitle), @"  UNIQUE-TITLE \n"],
    @[@(MPAutotypeSearchUsername), @"unique-user"],
    @[@(MPAutotypeSearchURL), @"unique-url"],
    @[@(MPAutotypeSearchTags), @"unique-tag"],
    @[@(MPAutotypeSearchNotes), @"unique-note"],
    @[@(MPAutotypeSearchGroup), @"unique-group"],
    @[@(MPAutotypeSearchCustomFields), @"unique-custom-name"],
    @[@(MPAutotypeSearchCustomFields), @"unique-custom-value"],
    @[@(MPAutotypeSearchPassword), @"unique-password"]
  ];
  for(NSArray *query in queries) {
    controller.searchField.stringValue = query[1];
    for(NSArray *field in queries) {
      [NSUserDefaults.standardUserDefaults setInteger:[field[0] integerValue] forKey:kMPSettingsKeyAutotypeSearchFields];
      [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
      [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
      XCTAssertEqual(controller.visibleCandidates.count, [field[0] isEqual:query[0]] ? 1 : 0, @"%@ / %@", query, field);
    }
  }
  controller.searchField.stringValue = @"unique-password";
  [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
  XCTAssertEqual(controller.visibleCandidates.count, 1);
  [NSUserDefaults.standardUserDefaults setInteger:MPAutotypeSearchTitle forKey:kMPSettingsKeyAutotypeSearchFields];
  [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
  XCTAssertEqual(controller.visibleCandidates.count, 0);
  XCTAssertFalse(controller.selectAutotypeContextButton.enabled);
  [NSUserDefaults.standardUserDefaults setInteger:0 forKey:kMPSettingsKeyAutotypeSearchFields];
  controller.searchField.stringValue = @"   ";
  [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
  XCTAssertEqual(controller.visibleCandidates.count, 1);
  XCTAssertFalse(controller.selectAutotypeContextButton.enabled);
  controller.searchField.stringValue = @"unique-title";
  [controller controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:controller.searchField]];
  XCTAssertEqual(controller.visibleCandidates.count, 0);
}

- (void)testSearchFieldPreferencesSaveAndReload {
  [NSUserDefaults.standardUserDefaults setInteger:0 forKey:kMPSettingsKeyAutotypeSearchFields];
  MPGeneralPreferencesController *preferences = [[MPGeneralPreferencesController alloc] init];
  [preferences view];
  XCTAssertEqual(preferences.autotypeSearchFieldButtons.count, 8);
  NSUInteger enabledFields = 0;
  for(NSButton *button in preferences.autotypeSearchFieldButtons) {
    XCTAssertEqual(button.state, NSControlStateValueOff);
    [button performClick:nil];
    enabledFields |= button.tag;
    XCTAssertEqual([NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields], enabledFields);
  }
  MPGeneralPreferencesController *reloaded = [[MPGeneralPreferencesController alloc] init];
  [reloaded view];
  for(NSButton *button in reloaded.autotypeSearchFieldButtons) {
    XCTAssertEqual(button.state, NSControlStateValueOn);
    [button performClick:nil];
    enabledFields &= ~button.tag;
    XCTAssertEqual([NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields], enabledFields);
  }
}

- (void)testBuilderLoadsSequenceAndInsertsAtSelection {
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.sequence = @"{UserName}{Password}";
  [builder view];
  XCTAssertEqualObjects(builder.sequenceTextView.string, builder.sequence);
  XCTAssertGreaterThanOrEqual(builder.preferredContentSize.width, 720);
  XCTAssertGreaterThanOrEqual(builder.preferredContentSize.height, 600);
  builder.sequenceTextView.selectedRange = NSMakeRange(10, 0);
  XCTAssertTrue([builder textView:builder.placeholderTextView clickedOnLink:@"{TAB}" atIndex:0]);
  XCTAssertEqualObjects(builder.sequence, @"{UserName}{TAB}{Password}");
  XCTAssertEqual(builder.sequenceTextView.selectedRange.location, 15);
  builder.sequenceTextView.selectedRange = NSMakeRange(15, 10);
  [builder insertPlaceholder:@"{Notes}"];
  XCTAssertEqualObjects(builder.sequence, @"{UserName}{TAB}{Notes}");
  [builder insertPlaceholder:@"+"];
  XCTAssertEqualObjects(builder.sequence, @"{UserName}{TAB}{Notes}+");
}

- (void)testBuilderPlaceholderTableUsesLinksAndCustomFieldNames {
  KPKAttribute *custom = [[KPKAttribute alloc] initWithKey:@"Account email" value:@"Private field value"];
  [self.entry addCustomAttribute:custom];
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.representedObject = self.entry;
  [builder view];
  NSTextStorage *table = builder.placeholderTextView.textStorage;
  XCTAssertEqual([table.string rangeOfString:@"\n\n"].location, NSNotFound);
  XCTAssertEqual([table.string rangeOfString:custom.value].location, NSNotFound);
  for(NSString *token in @[@"{Title}", @"{S:Account email}", @"{F16}", @"{NUMPAD9}", @"{PASSWORD_ENC}", @"{CMD:/C/O/}", @"{DT_UTC_SECOND}", @"{PASSWORDBOX}", @"{TOTP}"]) {
    NSRange range = [table.string rangeOfString:token];
    XCTAssertNotEqual(range.location, NSNotFound, @"%@", token);
    if(range.location != NSNotFound) XCTAssertEqualObjects([table attribute:NSLinkAttributeName atIndex:range.location effectiveRange:NULL], token);
  }
  for(NSString *modifier in @[@"+", @"^", @"%"]) {
    NSRange range = [table.string rangeOfString:[@": " stringByAppendingString:modifier]];
    XCTAssertNotEqual(range.location, NSNotFound);
    if(range.location != NSNotFound) XCTAssertEqualObjects([table attribute:NSLinkAttributeName atIndex:range.location + 2 effectiveRange:NULL], modifier);
  }
}

- (void)testBuilderAppliesOnlyWhenConfirmed {
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.sequence = @"Original";
  __block NSString *saved = @"Original";
  builder.sequenceHandler = ^(NSString *sequence) { saved = sequence; };
  [builder view];
  builder.sequenceTextView.selectedRange = NSMakeRange(0, 8);
  [builder insertPlaceholder:@"{Title}"];
  XCTAssertEqualObjects(saved, @"Original");
  [builder cancel:nil];
  XCTAssertTrue(builder.dismissed);
  XCTAssertEqualObjects(saved, @"Original");
  builder.dismissed = NO;
  [builder applySequence:nil];
  XCTAssertTrue(builder.dismissed);
  XCTAssertEqualObjects(saved, @"{Title}");
}

- (void)testBuilderSearchFiltersNamesDescriptionsAndCategories {
  KPKAttribute *custom = [[KPKAttribute alloc] initWithKey:@"Account email" value:@"Private field value"];
  [self.entry addCustomAttribute:custom];
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.representedObject = self.entry;
  builder.sequence = @"{UserName}{Password}";
  [builder view];
  builder.sequenceTextView.selectedRange = NSMakeRange(10, 0);
  NSString *completeTable = builder.placeholderTextView.string;
  NSNotification *changed = [NSNotification notificationWithName:NSControlTextDidChangeNotification object:builder.placeholderSearchField];
  builder.placeholderSearchField.stringValue = @"  uRl:HoSt \n";
  [builder controlTextDidChange:changed];
  XCTAssertTrue([builder.placeholderTextView.string containsString:@"{URL:HOST}"]);
  XCTAssertFalse([builder.placeholderTextView.string containsString:@"{Title}"]);
  XCTAssertFalse([builder.placeholderTextView.string containsString:NSLocalizedString(@"AUTOTYPE_BUILDER_DEFAULT_FIELDS", @"")]);
  XCTAssertEqualObjects(builder.sequence, @"{UserName}{Password}");
  XCTAssertTrue(NSEqualRanges(builder.sequenceTextView.selectedRange, NSMakeRange(10, 0)));
  builder.placeholderSearchField.stringValue = [builder _descriptionForPlaceholder:@"{TAB}"];
  [builder controlTextDidChange:changed];
  XCTAssertTrue([builder.placeholderTextView.string containsString:@"{TAB}"]);
  builder.placeholderSearchField.stringValue = NSLocalizedString(@"AUTOTYPE_BUILDER_SPECIAL_KEYS", @"");
  [builder controlTextDidChange:changed];
  XCTAssertTrue([builder.placeholderTextView.string containsString:@"{F16}"]);
  XCTAssertFalse([builder.placeholderTextView.string containsString:@"{Title}"]);
  builder.placeholderSearchField.stringValue = @"email account";
  [builder controlTextDidChange:changed];
  XCTAssertTrue([builder.placeholderTextView.string containsString:@"{S:Account email}"]);
  XCTAssertFalse([builder.placeholderTextView.string containsString:custom.value]);
  builder.placeholderSearchField.stringValue = custom.value;
  [builder controlTextDidChange:changed];
  XCTAssertEqualObjects(builder.placeholderTextView.string, NSLocalizedString(@"AUTOTYPE_BUILDER_NO_RESULTS", @""));
  builder.placeholderSearchField.stringValue = @"\t \n";
  [builder controlTextDidChange:changed];
  XCTAssertEqualObjects(builder.placeholderTextView.string, completeTable);
  builder.placeholderSearchField.stringValue = @"Shift";
  [builder controlTextDidChange:changed];
  NSRange modifier = [builder.placeholderTextView.string rangeOfString:@"Shift: +"];
  XCTAssertNotEqual(modifier.location, NSNotFound);
  if(modifier.location != NSNotFound) {
    NSString *token = [builder.placeholderTextView.textStorage attribute:NSLinkAttributeName atIndex:modifier.location effectiveRange:NULL];
    XCTAssertTrue([builder textView:builder.placeholderTextView clickedOnLink:token atIndex:modifier.location]);
    XCTAssertEqualObjects(builder.sequence, @"{UserName}+{Password}");
  }
}

- (void)testBuilderRightClickShowsHelpWithoutInsertingOrEvaluating {
  KPKAttribute *custom = [[KPKAttribute alloc] initWithKey:@"Account email" value:@"Private field value"];
  [self.entry addCustomAttribute:custom];
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.representedObject = self.entry;
  builder.sequence = @"Original";
  [builder view];
  NSString *password = self.entry.password;
  NSTextView *table = builder.placeholderTextView;
  for(NSString *token in @[@"{TAB}", @"{S:Account email}", @"{NEWPASSWORD}", @"{HMACOTP}", @"{CMD:/C/O/}", @"{PASSWORD_ENC}", @"{PASSWORDBOX}", @"{TOTP}", @"+", @"{VKEY 13 E}"]) {
    NSRange range = [table.string rangeOfString:token];
    XCTAssertNotEqual(range.location, NSNotFound);
    if(range.location == NSNotFound) continue;
    NSMenu *menu = [builder textView:table menu:nil forEvent:nil atIndex:range.location];
    XCTAssertEqualObjects(menu.title, token);
    XCTAssertFalse(menu.allowsContextMenuPlugIns);
    XCTAssertEqual(menu.numberOfItems, 6);
    NSMenuItem *explanation = [menu itemAtIndex:2];
    XCTAssertEqualObjects(explanation.title, [builder _descriptionForPlaceholder:token]);
    XCTAssertNil(explanation.target);
    XCTAssertEqual(explanation.action, NULL);
    XCTAssertNotNil(explanation.view);
    NSTextField *label = (NSTextField *)explanation.view.subviews.firstObject;
    XCTAssertEqualObjects(label.stringValue, explanation.title);
    XCTAssertFalse([label.stringValue containsString:custom.value]);
    NSMenuItem *copy = [menu itemAtIndex:4];
    NSMenuItem *insert = [menu itemAtIndex:5];
    XCTAssertEqualObjects(copy.title, NSLocalizedString(@"AUTOTYPE_BUILDER_COPY", @""));
    XCTAssertEqualObjects(insert.title, NSLocalizedString(@"AUTOTYPE_BUILDER_INSERT", @""));
    for(NSMenuItem *item in @[copy, insert]) {
      XCTAssertEqual(item.target, builder);
      XCTAssertEqualObjects(item.representedObject, token);
      XCTAssertTrue(item.enabled);
    }
  }
  NSRange whitespace = [table.string rangeOfString:@"  "];
  XCTAssertNil([builder textView:table menu:nil forEvent:nil atIndex:whitespace.location]);
  XCTAssertNil([builder textView:table menu:nil forEvent:nil atIndex:table.string.length]);
  XCTAssertNil([builder textView:table menu:nil forEvent:nil atIndex:0]);
  NSMenu *editorMenu = [[NSMenu alloc] initWithTitle:@"Editor"];
  XCTAssertEqual([builder textView:builder.sequenceTextView menu:editorMenu forEvent:nil atIndex:0], editorMenu);
  XCTAssertEqualObjects(builder.sequence, @"Original");
  XCTAssertEqualObjects(self.entry.password, password);
}

- (void)testBuilderContextMenuCopiesLiteralPlaceholderWithoutEditingSequence {
  KPKAttribute *custom = [[KPKAttribute alloc] initWithKey:@"Account email" value:@"Private field value"];
  [self.entry addCustomAttribute:custom];
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.representedObject = self.entry;
  builder.sequence = @"{UserName}{Password}";
  builder.testPasteboard = [NSPasteboard pasteboardWithUniqueName];
  [builder view];
  builder.sequenceTextView.selectedRange = NSMakeRange(10, 10);
  NSString *password = self.entry.password;
  for(NSString *token in @[@"{S:Account email}", @"{NEWPASSWORD}", @"{CMD:/C/O/}", @"{HMACOTP}", @"+"]) {
    NSRange range = [builder.placeholderTextView.string rangeOfString:token];
    NSMenu *menu = [builder textView:builder.placeholderTextView menu:nil forEvent:nil atIndex:range.location];
    NSMenuItem *copy = [menu itemAtIndex:4];
    XCTAssertTrue([NSApp sendAction:copy.action to:copy.target from:copy]);
    XCTAssertEqualObjects([builder.testPasteboard stringForType:NSPasteboardTypeString], token);
    XCTAssertEqualObjects(builder.sequence, @"{UserName}{Password}");
    XCTAssertTrue(NSEqualRanges(builder.sequenceTextView.selectedRange, NSMakeRange(10, 10)));
    XCTAssertEqualObjects(self.entry.password, password);
  }
  [builder.testPasteboard releaseGlobally];
}

- (void)testBuilderContextMenuInsertsFilteredPlaceholderAtSelection {
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.sequence = @"{UserName}{Password}";
  [builder view];
  builder.sequenceTextView.selectedRange = NSMakeRange(10, 10);
  builder.placeholderSearchField.stringValue = @"url:host";
  [builder controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:builder.placeholderSearchField]];
  NSRange range = [builder.placeholderTextView.string rangeOfString:@"{URL:HOST}"];
  NSMenu *menu = [builder textView:builder.placeholderTextView menu:nil forEvent:nil atIndex:range.location];
  NSMenuItem *insert = [menu itemAtIndex:5];
  XCTAssertTrue([NSApp sendAction:insert.action to:insert.target from:insert]);
  XCTAssertEqualObjects(builder.sequence, @"{UserName}{URL:HOST}");
  XCTAssertTrue(NSEqualRanges(builder.sequenceTextView.selectedRange, NSMakeRange(20, 0)));
  XCTAssertFalse(builder.dismissed);
}

- (void)testBuilderEveryPlaceholderHasLocalizedHelp {
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  [builder view];
  NSTextStorage *table = builder.placeholderTextView.textStorage;
  [table enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, table.length) options:0 usingBlock:^(NSString *token, NSRange range, BOOL *stop) {
    if(!token) return;
    NSString *description = [builder _descriptionForPlaceholder:token];
    XCTAssertGreaterThan(description.length, 0, @"%@", token);
    XCTAssertFalse([description containsString:@"AUTOTYPE_HELP_"], @"%@", token);
    XCTAssertEqualObjects([table attribute:NSToolTipAttributeName atIndex:range.location effectiveRange:NULL], description);
  }];
  NSBundle *bundle = NSBundle.mainBundle;
  NSURL *englishURL = [bundle URLForResource:@"Localizable" withExtension:@"strings" subdirectory:nil localization:@"en"];
  NSData *englishData = [NSData dataWithContentsOfURL:englishURL];
  XCTAssertNotNil(englishData);
  if(!englishData) return;
  NSDictionary *english = [NSPropertyListSerialization propertyListWithData:englishData options:NSPropertyListImmutable format:NULL error:NULL];
  XCTAssertNotNil(english);
  for(NSString *language in @[@"zh-Hans", @"zh-Hant"]) {
    NSURL *url = [bundle URLForResource:@"Localizable" withExtension:@"strings" subdirectory:nil localization:language];
    NSData *data = [NSData dataWithContentsOfURL:url];
    XCTAssertNotNil(data);
    if(!data) continue;
    NSDictionary *localized = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    XCTAssertNotNil(localized);
    for(NSString *key in english) {
      if([key hasPrefix:@"AUTOTYPE_HELP_"]) XCTAssertGreaterThan([localized[key] length], 0, @"%@ %@", language, key);
    }
  }
}

- (void)testBuilderLayout {
  MPTestAutotypeBuilder *builder = [[MPTestAutotypeBuilder alloc] init];
  builder.representedObject = self.entry;
  builder.sequence = @"{UserName}{TAB}{Password}{ENTER}";
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 760, 640) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  window.contentViewController = builder;
  [builder.view layoutSubtreeIfNeeded];
  XCTAssertEqual(builder.view.frame.size.width, 760);
  XCTAssertGreaterThan(builder.placeholderTextView.enclosingScrollView.frame.size.height, 300);
  NSTextView *placeholders = builder.placeholderTextView;
  NSRange tab = [placeholders.string rangeOfString:@"{TAB}"];
  NSRange glyphs = [placeholders.layoutManager glyphRangeForCharacterRange:tab actualCharacterRange:NULL];
  NSRect glyphRect = [placeholders.layoutManager boundingRectForGlyphRange:glyphs inTextContainer:placeholders.textContainer];
  NSPoint textOrigin = placeholders.textContainerOrigin;
  NSPoint location = [placeholders convertPoint:NSMakePoint(NSMidX(glyphRect) + textOrigin.x, NSMidY(glyphRect) + textOrigin.y) toView:nil];
  NSEvent *rightClick = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:location modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
  NSMenu *help = [placeholders menuForEvent:rightClick];
  XCTAssertEqualObjects(help.title, @"{TAB}");
  XCTAssertFalse(help.allowsContextMenuPlugIns);
  XCTAssertEqual(help.numberOfItems, 6);
  NSBitmapImageRep *image = [builder.view bitmapImageRepForCachingDisplayInRect:builder.view.bounds];
  [builder.view cacheDisplayInRect:builder.view.bounds toBitmapImageRep:image];
  NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  XCTAssertTrue([png writeToFile:@"/tmp/macpass-autotype-builder.png" atomically:YES]);
  [placeholders scrollRangeToVisible:NSMakeRange(placeholders.string.length - 1, 0)];
  XCTAssertGreaterThan(placeholders.enclosingScrollView.contentView.bounds.origin.y, 0);
  [builder.view cacheDisplayInRect:builder.view.bounds toBitmapImageRep:image];
  png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  XCTAssertTrue([png writeToFile:@"/tmp/macpass-autotype-builder-bottom.png" atomically:YES]);
  builder.placeholderSearchField.stringValue = @"url";
  [builder controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:builder.placeholderSearchField]];
  [builder.view layoutSubtreeIfNeeded];
  [builder.view cacheDisplayInRect:builder.view.bounds toBitmapImageRep:image];
  png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  XCTAssertTrue([png writeToFile:@"/tmp/macpass-autotype-builder-search.png" atomically:YES]);
  [window orderOut:nil];
}

- (void)testBuilderSavesToTheSelectedEntryOrAssociation {
  MPTestAutotypeInspector *inspector = [[MPTestAutotypeInspector alloc] init];
  inspector.representedObject = self.entry;
  NSButton *entryButton = [[NSButton alloc] init];
  NSButton *associationButton = [[NSButton alloc] init];
  inspector.showCustomEntrySequenceAutotypeBuilderButton = entryButton;
  inspector.showCustomAssociationSequenceAutotypeBuilderButton = associationButton;
  self.entry.autotype.defaultKeystrokeSequence = @"{UserName}";
  [inspector showAutotypeBuilder:entryButton];
  XCTAssertEqualObjects(inspector.builder.sequence, @"{UserName}");
  inspector.builder.sequenceHandler(@"{UserName}{TAB}{Password}");
  XCTAssertEqualObjects(self.entry.autotype.defaultKeystrokeSequence, @"{UserName}{TAB}{Password}");

  KPKWindowAssociation *association = [[KPKWindowAssociation alloc] initWithWindowTitle:@"Login" keystrokeSequence:@"{Password}"];
  [self.entry.autotype addAssociation:association];
  MPTestAutotypeAssociationTable *table = [[MPTestAutotypeAssociationTable alloc] init];
  inspector.windowAssociationsTableView = table;
  [inspector showAutotypeBuilder:associationButton];
  XCTAssertEqualObjects(inspector.builder.sequence, @"{Password}");
  inspector.builder.sequenceHandler(@"{Password}{ENTER}");
  XCTAssertEqualObjects(association.keystrokeSequence, @"{Password}{ENTER}");
  XCTAssertEqualObjects(self.entry.autotype.defaultKeystrokeSequence, @"{UserName}{TAB}{Password}");
}

- (void)testCaseInsenstivieKeyPress {
  /* Command 1 */
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{TAB}{ENTER}~{tAb}{ShIfT}{enter}"];
  NSArray *commands = [MPAutotypeCommand commandsForContext:context];
  
  XCTAssertTrue(commands.count == 5);
  /* {TAB} */
  MPAutotypeKeyPress *keyPress = commands[0];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Tab);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {ENTER} */
  keyPress = commands[1];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Return);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* ~ -> Enter */
  keyPress = commands[2];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Return);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {tAb} */
  keyPress = commands[3];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Tab);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {ShIfT}{enter}*/
  keyPress = commands[4];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Return);
  XCTAssertEqual(keyPress.key.modifier, kCGEventFlagMaskShift);
}

- (void)testKeePassSpecialKeyCoverage {
  NSDictionary *keys = @{@"INSERT": @(kVK_Help), @"INS": @(kVK_Help), @"APPS": @(kVK_ContextualMenu),
                         @"NUMLOCK": @(kVK_ANSI_KeypadClear), @"PRTSC": @(kVK_F13), @"SCROLLLOCK": @(kVK_F14),
                         @"BREAK": @(kVK_F15), @"RWIN": @(kVK_RightCommand), @"ADD": @(kVK_ANSI_KeypadPlus),
                         @"SUBTRACT": @(kVK_ANSI_KeypadMinus), @"MULTIPLY": @(kVK_ANSI_KeypadMultiply), @"DIVIDE": @(kVK_ANSI_KeypadDivide)};
  for(NSString *key in keys) {
    NSString *sequence = [NSString stringWithFormat:@"{%@}", key.lowercaseString];
    MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:sequence];
    NSArray *commands = [MPAutotypeCommand commandsForContext:context];
    XCTAssertEqual(commands.count, 1, @"%@", key);
    XCTAssertEqual([(MPAutotypeKeyPress *)commands.firstObject key].keyCode, [keys[key] unsignedShortValue], @"%@", key);
  }
}

- (void)testRepetitionAndLiteralEscapes {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{TAB 3}{+}{%}{^}{~}{(}{)}{[}{]}{{}{}}{AT}{x 2}"];
  NSArray<MPAutotypeKeyPress *> *commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 16);
  NSMutableString *text = [[NSMutableString alloc] init];
  for(NSUInteger index = 3; index < commands.count; index++) [text appendString:commands[index].character ?: @""];
  XCTAssertEqualObjects(text, @"+%^~()[]{}@xx");
  XCTAssertNil([MPAutotypeSequence normalize:@"{TAB 10001}"]);
  XCTAssertNil([MPAutotypeSequence normalize:@"{TAB"]);
}

- (void)testFieldValuesCannotInjectCommands {
  self.entry.password = @"{TAB}+^%~{}";
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{PASSWORD}{ENTER}"];
  NSArray<MPAutotypeKeyPress *> *commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, self.entry.password.length + 1);
  NSMutableString *text = [[NSMutableString alloc] init];
  for(NSUInteger index = 0; index + 1 < commands.count; index++) {
    XCTAssertNotNil(commands[index].character);
    [text appendString:commands[index].character ?: @""];
  }
  XCTAssertEqualObjects(text, self.entry.password);
  XCTAssertEqual(commands.lastObject.key.keyCode, kVK_Return);
}

- (void)testVirtualKeyFlagsAndHold {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{VKEY 13}{VKEY 13 E}{VKEY 91 D}e{VKEY 91 U}"];
  NSArray<MPAutotypeKeyPress *> *commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 5);
  XCTAssertEqual(commands[0].key.keyCode, kVK_Return);
  XCTAssertEqual(commands[1].key.keyCode, kVK_ANSI_KeypadEnter);
  XCTAssertTrue(commands[2].keyDownOnly);
  XCTAssertEqual(commands[3].key.modifier, kCGEventFlagMaskCommand);
  XCTAssertTrue(commands[4].keyUpOnly);
  XCTAssertEqual(commands[4].key.modifier, 0);
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{VKEY 91 D}{VKEY 92 D}{VKEY 91 U}e{VKEY 92 U}"];
  commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 5);
  XCTAssertEqual(commands[3].key.modifier, kCGEventFlagMaskCommand);
  for(NSString *invalid in @[@"{VKEY 13 EN}", @"{VKEY 13 DU}", @"{VKEY 256}", @"{VKEY 13 Z}"]) {
    context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:invalid];
    MPAutotypeParser *parser = [[MPAutotypeParser alloc] initWithContext:context];
    XCTAssertEqual(parser.commands.count, 0);
    XCTAssertNotNil(parser.error);
  }
}

- (void)testActionParametersAreNotRepeated {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{APPACTIVATE Login Window 123}{BEEP 800 200}{DELAY=50}{DELAY=0}"];
  NSArray *commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 4);
  XCTAssertEqualObjects([(MPAutotypeAction *)commands[0] windowTitle], @"Login Window 123");
  XCTAssertEqual([(MPAutotypeAction *)commands[1] frequency], 800);
  XCTAssertEqual([(MPAutotypeAction *)commands[1] duration], 200);
  XCTAssertTrue([(MPAutotypeDelay *)commands[2] isGlobal]);
  XCTAssertEqual([(MPAutotypeDelay *)commands[3] delay], 0);
  self.entry.title = @"Login {test} 123";
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{APPACTIVATE {TITLE}}"];
  commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 1);
  XCTAssertEqualObjects([(MPAutotypeAction *)commands[0] windowTitle], self.entry.title);
}

- (void)testNestedTextTransformations {
  self.entry.username = @"Bob@example.com";
  NSDictionary *cases = @{@"{T-CONV:/{USERNAME}/Upper/}": @"BOB@EXAMPLE.COM",
                          @"{T-CONV:!{T-CONV:/{USERNAME}/U/}!Lower!}": @"bob@example.com",
                          @"{T-REPLACE-RX:!{USERNAME}!.*@(.*)!https://$1!}": @"https://example.com",
                          @"{T-CONV:/你好/Base64/}": [[@"你好" dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0],
                          @"{T-CONV:/é/Hex/}": @"C3A9",
                          @"{T-CONV:/a b@/Uri/}": @"a%20b%40",
                          @"{T-CONV:/a%20b/Uri-Dec/}": @"a b",
                          @"before{C:{PASSWORD}}after": @"beforeafter"};
  for(NSString *sequence in cases) {
    MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:sequence];
    XCTAssertTrue(context.valid, @"%@", sequence);
    XCTAssertEqualObjects(context.evaluatedCommand, cases[sequence], @"%@", sequence);
  }
  self.entry.username = @"+";
  MPAutotypeContext *raw = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{T-CONV:/{USERNAME}/Raw/}a"];
  NSArray<MPAutotypeKeyPress *> *commands = [MPAutotypeCommand commandsForContext:raw];
  XCTAssertEqual(commands.count, 1);
  XCTAssertEqual(commands.firstObject.key.modifier, kCGEventFlagMaskShift);
}

- (void)testURLComponentsAndUUID {
  self.entry.url = @"https://user:pw@example.com:80/path?q=e&s=t";
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{URL:SCM}|{URL:RMVSCM}|{URL:HOST}|{URL:PORT}|{URL:PATH}|{URL:QUERY}|{URL:USERINFO}|{BASE:HOST}"];
  XCTAssertEqualObjects(context.evaluatedCommand, @"https|user:pw@example.com:80/path?q=e&s=t|example.com|80|/path|?q=e&s=t|user:pw|example.com");
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{UUID}"];
  XCTAssertEqual(context.evaluatedCommand.length, 32);
  self.entry.url = @"";
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{URL:HOST}{URL:QUERY}"];
  XCTAssertEqualObjects(context.evaluatedCommand, @"");
}

- (void)testDateAndEnvironmentPlaceholders {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{DT_SIMPLE}|{DT_UTC_SIMPLE}|{DT_YEAR}|{DT_MONTH}|{DT_DAY}|{DT_HOUR}|{DT_MINUTE}|{DT_SECOND}"];
  NSArray *parts = [context.evaluatedCommand componentsSeparatedByString:@"|"];
  XCTAssertEqual(parts.count, 8);
  XCTAssertEqual([parts[0] length], 14);
  XCTAssertEqual([parts[1] length], 14);
  XCTAssertEqual([parts[2] length], 4);
  for(NSUInteger index = 3; index < parts.count; index++) XCTAssertEqual([parts[index] length], 2);
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"%HOME%|{ENV_DIRSEP}|{APPDIR}"];
  XCTAssertTrue([context.evaluatedCommand hasPrefix:[NSProcessInfo.processInfo.environment[@"HOME"] stringByAppendingString:@"|/|"]]);
}

- (void)testPasswordGenerationIsCachedAndPreviewIsReadOnly {
  NSString *oldPassword = self.entry.password;
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{PASSWORD}|{NEWPASSWORD}|{NEWPASSWORD}"];
  XCTAssertEqualObjects(context.maskedEvaluatedCommand, @"•••|•••|•••");
  XCTAssertEqualObjects(self.entry.password, oldPassword);
  NSString *evaluated = context.evaluatedCommand;
  NSString *expected = [NSString stringWithFormat:@"%@|%@|%@", oldPassword, self.entry.password, self.entry.password];
  XCTAssertEqualObjects(evaluated, expected);
  XCTAssertNotEqualObjects(self.entry.password, oldPassword);
  NSString *generated = self.entry.password;
  [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqualObjects(self.entry.password, generated);
}

- (void)testUnsupportedWindowsPlaceholdersStopSequence {
  for(NSString *sequence in @[@"{PASSWORD_ENC}", @"{CMD:/Notepad.exe/V=RunAs/}"]) {
    MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:sequence];
    XCTAssertEqual([MPAutotypeCommand commandsForContext:context].count, 0);
    XCTAssertNotNil(context.evaluationError);
  }
}

- (void)testPatternPasswords {
  for(NSString *sequence in @[@"{NEWPASSWORD:/#/H\\2\\-HH\\-HH\\-HH\\-HH\\-HH/}",
                              @"{NEWPASSWORD:/#/uldA{17}/R=1/}", @"{NEWPASSWORD:/#/[d\\m\\@^\\3]{5}/}"]) {
    MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:sequence];
    NSString *password = context.evaluatedCommand;
    XCTAssertNil(context.evaluationError);
    if([sequence containsString:@"H\\2"]) {
      XCTAssertEqual(password.length, 17);
      XCTAssertEqualObjects([password substringWithRange:NSMakeRange(1, 2)], @"2-");
    }
    else if([sequence containsString:@"uld"]) {
      XCTAssertEqual(password.length, 20);
      XCTAssertNotEqual([password rangeOfCharacterFromSet:NSCharacterSet.uppercaseLetterCharacterSet].location, NSNotFound);
      XCTAssertNotEqual([password rangeOfCharacterFromSet:NSCharacterSet.lowercaseLetterCharacterSet].location, NSNotFound);
      XCTAssertNotEqual([password rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location, NSNotFound);
    }
    else {
      XCTAssertEqual(password.length, 5);
      XCTAssertEqual([password rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"012456789m@"].invertedSet].location, NSNotFound);
    }
  }
}

- (void)testOTPIsConsumedOnlyOnceAndOnlyWhenUsed {
  MPTestAutotypeOTPEntry *entry = [[MPTestAutotypeOTPEntry alloc] init];
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:entry andSequence:@"{TITLE}{TAB}"];
  [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(entry.counterUpdates, 0);
  context = [[MPAutotypeContext alloc] initWithEntry:entry andSequence:@"{HMACOTP}|{hmacotp}"];
  XCTAssertEqualObjects(context.maskedEvaluatedCommand, @"•••|•••");
  XCTAssertEqual(entry.counterUpdates, 0);
  XCTAssertEqualObjects(context.evaluatedCommand, @"123456|123456");
  [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(entry.counterUpdates, 1);
}

- (void)testInvalidCommandsAreRejectedBeforeChangingEntry {
  NSString *password = self.entry.password;
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{NEWPASSWORD}{VKEY 13 DU}"];
  MPAutotypeParser *parser = [[MPAutotypeParser alloc] initWithContext:context];
  XCTAssertEqual(parser.commands.count, 0);
  XCTAssertNotNil(parser.error);
  XCTAssertEqualObjects(self.entry.password, password);
}

- (void)testClipboardPlaceholdersAndPreview {
  NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
  [self addTeardownBlock:^{ [pasteboard releaseGlobally]; }];
  [pasteboard setString:@"Original" forType:NSPasteboardTypeString];
  MPAutotypeSequence *preview = [[MPAutotypeSequence alloc] initWithEntry:self.entry preview:YES];
  preview.pasteboard = pasteboard;
  NSInteger changeCount = pasteboard.changeCount;
  [preview evaluate:@"{CLIPBOARD-SET:/{PASSWORD}/}{CLIPBOARD}" encode:NO];
  XCTAssertEqual(pasteboard.changeCount, changeCount);
  MPAutotypeSequence *evaluator = [[MPAutotypeSequence alloc] initWithEntry:self.entry preview:NO];
  evaluator.pasteboard = pasteboard;
  XCTAssertEqualObjects([evaluator evaluate:@"{CLIPBOARD-SET:/{USERNAME}/}{CLIPBOARD}" encode:NO], self.entry.username);
  XCTAssertEqualObjects([pasteboard stringForType:NSPasteboardTypeString], self.entry.username);
  evaluator = [[MPAutotypeSequence alloc] initWithEntry:self.entry preview:NO];
  evaluator.pasteboard = pasteboard;
  [evaluator evaluate:@"{CLIPBOARD-SET:prefix{USERNAME}suffix}" encode:NO];
  XCTAssertEqualObjects([pasteboard stringForType:NSPasteboardTypeString], @"prefixUser Namesuffix");
}

- (void)testCommandOutputAndReadOnlyPreview {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{CMD:!printf 'command-output\\n'!M=C!}"];
  XCTAssertEqualObjects(context.maskedEvaluatedCommand, @"");
  XCTAssertEqualObjects(context.evaluatedCommand, @"command-output");
  XCTAssertNil(context.evaluationError);
}

- (void)testDatabaseFilePlaceholders {
  MPDocument *document = [[MPDocument alloc] initWithType:MPKdbxDocumentUTI error:NULL];
  document.fileURL = [NSURL fileURLWithPath:@"/tmp/example.vault.kdbx"];
  KPKEntry *entry = [document.tree createEntry:document.root];
  [entry addToGroup:document.root];
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:entry andSequence:@"{DB_PATH}|{DB_DIR}|{DB_NAME}|{DB_BASENAME}|{DB_EXT}"];
  XCTAssertEqualObjects(context.evaluatedCommand, @"/tmp/example.vault.kdbx|/tmp|example.vault.kdbx|example.vault|kdbx");
}

- (void)testCaseSensitiveCustomAttributeLookup {
  KPKAttribute *lowerCaseAttribute = [[KPKAttribute alloc] initWithKey:@"custom" value:@"value"];
  KPKAttribute *upperCaseAttribute = [[KPKAttribute alloc] initWithKey:@"CUSTOM" value:@"VALUE"];
  KPKAttribute *mixedCaseAttribute = [[KPKAttribute alloc] initWithKey:@"CuStOm" value:@"VaLuE"];
  KPKAttribute *randomCase = [[KPKAttribute alloc] initWithKey:@"custoM" value:@"valuE"];
  [self.entry addCustomAttribute:lowerCaseAttribute];
  [self.entry addCustomAttribute:upperCaseAttribute];
  [self.entry addCustomAttribute:mixedCaseAttribute];
  [self.entry addCustomAttribute:randomCase];
  
  self.entry.autotype.defaultKeystrokeSequence = [[NSString alloc] initWithFormat:@"{USERNAME}{s:%@}{S:%@}{s:%@}", lowerCaseAttribute.key, mixedCaseAttribute.key, upperCaseAttribute.key];
  
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithDefaultSequenceForEntry:self.entry];
  NSString *result = [[NSString alloc] initWithFormat:@"%@%@%@%@", self.entry.username, lowerCaseAttribute.value, mixedCaseAttribute.value, upperCaseAttribute.value];
  XCTAssertEqualObjects(context.evaluatedCommand, result);
}

- (void)testCustomAttributeRepetition {
  KPKAttribute *numberAttribute = [[KPKAttribute alloc] initWithKey:@"NoRepeat 3" value:@"NoRepeatValue"];
  [self.entry addCustomAttribute:numberAttribute];
  
  NSString *autotypeSequence = [[NSString alloc] initWithFormat:@"{S:%@}{USERNAME 3}", numberAttribute.key];
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:autotypeSequence];
  
  NSArray *commands = [MPAutotypeCommand commandsForContext:context];
  
  /* NoRepeatValueUsernameUsernameUsername */
  XCTAssertEqual(commands.count, 40);
  MPAutotypeKeyPress *keyPress = commands.firstObject;
  XCTAssertEqualObjects(keyPress.character, @"N");
  keyPress = commands[1];
  XCTAssertEqualObjects(keyPress.character, @"o");
  keyPress = commands[2];
  XCTAssertEqualObjects(keyPress.character, @"R");
  keyPress = commands[3];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[4];
  XCTAssertEqualObjects(keyPress.character, @"p");
  keyPress = commands[5];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[6];
  XCTAssertEqualObjects(keyPress.character, @"a");
  keyPress = commands[7];
  XCTAssertEqualObjects(keyPress.character, @"t");
  keyPress = commands[8];
  XCTAssertEqualObjects(keyPress.character, @"V");
  keyPress = commands[9];
  XCTAssertEqualObjects(keyPress.character, @"a");
  keyPress = commands[10];
  XCTAssertEqualObjects(keyPress.character, @"l");
  keyPress = commands[11];
  XCTAssertEqualObjects(keyPress.character, @"u");
  keyPress = commands[12];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[13];
  XCTAssertEqualObjects(keyPress.character, @"U");
  keyPress = commands[14];
  XCTAssertEqualObjects(keyPress.character, @"s");
  keyPress = commands[15];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[16];
  XCTAssertEqualObjects(keyPress.character, @"r");
  keyPress = commands[17];
  XCTAssertEqualObjects(keyPress.character, @" ");
  keyPress = commands[18];
  XCTAssertEqualObjects(keyPress.character, @"N");
  keyPress = commands[19];
  XCTAssertEqualObjects(keyPress.character, @"a");
  keyPress = commands[20];
  XCTAssertEqualObjects(keyPress.character, @"m");
  keyPress = commands[21];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[22];
  XCTAssertEqualObjects(keyPress.character, @"U");
  keyPress = commands[23];
  XCTAssertEqualObjects(keyPress.character, @"s");
  keyPress = commands[24];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[25];
  XCTAssertEqualObjects(keyPress.character, @"r");
  keyPress = commands[26];
  XCTAssertEqualObjects(keyPress.character, @" ");
  keyPress = commands[27];
  XCTAssertEqualObjects(keyPress.character, @"N");
  keyPress = commands[28];
  XCTAssertEqualObjects(keyPress.character, @"a");
  keyPress = commands[29];
  XCTAssertEqualObjects(keyPress.character, @"m");
  keyPress = commands[30];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[31];
  XCTAssertEqualObjects(keyPress.character, @"U");
  keyPress = commands[32];
  XCTAssertEqualObjects(keyPress.character, @"s");
  keyPress = commands[33];
  XCTAssertEqualObjects(keyPress.character, @"e");
  keyPress = commands[34];
  XCTAssertEqualObjects(keyPress.character, @"r");
  keyPress = commands[35];
  XCTAssertEqualObjects(keyPress.character, @" ");
  keyPress = commands[36];
  XCTAssertEqualObjects(keyPress.character, @"N");
  keyPress = commands[37];
  XCTAssertEqualObjects(keyPress.character, @"a");
  keyPress = commands[38];
  XCTAssertEqualObjects(keyPress.character, @"m");
  keyPress = commands[39];
  XCTAssertEqualObjects(keyPress.character, @"e");
}

- (void)testFunctionKeyCommand {
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{F0}{F1}{F2}{F3}{F4}{F5}^%{F6}{F7}{F19}{F20}"];
  NSArray *commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 17);
  /* {F0} -> invalid, type */
  MPAutotypeKeyPress *key = commands[0];
  XCTAssertEqualObjects(key.character, @"{");
  key = commands[1];
  XCTAssertEqualObjects(key.character, @"F");
  key = commands[2];
  XCTAssertEqualObjects(key.character, @"0");
  key = commands[3];
  XCTAssertEqualObjects(key.character, @"}");
  
  /* {F1} */
  key = commands[4];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F1);
  
  /* {F2} */
  key = commands[5];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F2);
  
  /* {F3} */
  key = commands[6];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F3);
  
  /* {F4} */
  key = commands[7];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F4);
  
  /* {F5} */
  key = commands[8];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F5);
  
  /* ^%{F6} */
  key = commands[9];
  XCTAssertEqual(key.key.modifier, (kCGEventFlagMaskCommand | kCGEventFlagMaskAlternate));
  XCTAssertEqual(key.key.keyCode, kVK_F6);
  
  /* {F7} */
  key = commands[10];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F7);
  
  /* {F19} */
  key = commands[11];
  XCTAssertEqual(key.key.modifier, 0);
  XCTAssertEqual(key.key.keyCode, kVK_F19);
  
  /* {F20} -> invalid, type */
  key = commands[12];
  XCTAssertEqualObjects(key.character, @"{");

  key = commands[13];
  XCTAssertEqualObjects(key.character, @"F");

  key = commands[14];
  XCTAssertEqualObjects(key.character, @"2");

  key = commands[15];
  XCTAssertEqualObjects(key.character, @"0");

  key = commands[16];
  XCTAssertEqualObjects(key.character, @"}");

}

- (void)testCommandCreation {
  /* Command 1 */
  MPAutotypeContext *context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"{USERNAME}{TAB}{PASSWORD}{ENTER}"];
  NSArray *commands = [MPAutotypeCommand commandsForContext:context];
  
  XCTAssertEqual(commands.count, 20);
  
  /* {USERNAME} -> type U s e r   N a m e*/
  MPAutotypeKeyPress *keyPress = commands[0];
  XCTAssertEqualObjects(keyPress.character, @"U");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[1];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[2];
  XCTAssertEqualObjects(keyPress.character, @"e");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[3];
  XCTAssertEqualObjects(keyPress.character, @"r");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[4];
  XCTAssertEqualObjects(keyPress.character, @" ");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[5];
  XCTAssertEqualObjects(keyPress.character, @"N");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[6];
  XCTAssertEqualObjects(keyPress.character, @"a");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[7];
  XCTAssertEqualObjects(keyPress.character, @"m");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[8];
  XCTAssertEqualObjects(keyPress.character, @"e");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {TAB} */
  keyPress = commands[9];
  XCTAssertNil(keyPress.character);
  XCTAssertEqual(keyPress.key.keyCode, kVK_Tab); // Tab is a fixed key, no mapping needed
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {PASSWORD} -> type P a s s 👩🏿‍🔧 w o r d */
  keyPress = commands[10];
  XCTAssertEqualObjects(keyPress.character, @"P");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[11];
  XCTAssertEqualObjects(keyPress.character, @"a");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[12];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[13];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[14];
  XCTAssertEqualObjects(keyPress.character, @"👩🏿‍🔧");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[15];
  XCTAssertEqualObjects(keyPress.character, @"w");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[16];
  XCTAssertEqualObjects(keyPress.character, @"o");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[17];
  XCTAssertEqualObjects(keyPress.character, @"r");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[18];
  XCTAssertEqualObjects(keyPress.character, @"d");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  
  /* {ENTER} */
  keyPress = commands[19];
  XCTAssertNil(keyPress.character);
  XCTAssertEqual(keyPress.key.keyCode, kVK_Return);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* Command 2 */
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"^T{USERNAME}%+^{TAB}Whoo{PASSWORD}{ENTER}"];
  commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 25);
  
  /* ^T */
  keyPress = commands[0];
  /* lowercase T since we supplied modifiers so the ones needed for Uppercase T will be ignored, instead the "t" key is used */
  XCTAssertEqualObjects(@"t", [MPKeyMapper stringForModifiedKey:keyPress.key]);
  BOOL useCommandInsteadOfControl = [[NSUserDefaults standardUserDefaults] boolForKey:kMPSettingsKeySendCommandForControlKey];
  if(useCommandInsteadOfControl) {
    XCTAssertEqual(keyPress.key.modifier, kCGEventFlagMaskCommand);
  }
  else {
      XCTAssertEqual(keyPress.key.modifier, kCGEventFlagMaskControl);
  }
  
  /* {USERNAME} -> type U s e r   N a m e */
  keyPress = commands[1];
  XCTAssertEqualObjects(keyPress.character, @"U");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[2];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[3];
  XCTAssertEqualObjects(keyPress.character, @"e");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[4];
  XCTAssertEqualObjects(keyPress.character, @"r");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[5];
  XCTAssertEqualObjects(keyPress.character, @" ");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[6];
  XCTAssertEqualObjects(keyPress.character, @"N");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[7];
  XCTAssertEqualObjects(keyPress.character, @"a");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[8];
  XCTAssertEqualObjects(keyPress.character, @"m");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[9];
  XCTAssertEqualObjects(keyPress.character, @"e");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* %+^{TAB} */
  keyPress = commands[10];
  XCTAssertEqual(keyPress.key.keyCode, kVK_Tab); // Tab is a fixed key, no mapping needed
  if(useCommandInsteadOfControl) {
    XCTAssertEqual(keyPress.key.modifier, (kCGEventFlagMaskCommand | kCGEventFlagMaskShift | kCGEventFlagMaskAlternate));
  }
  else {
    XCTAssertEqual(keyPress.key.modifier, (kCGEventFlagMaskControl | kCGEventFlagMaskShift | kCGEventFlagMaskAlternate));
  }
  
  /* Whoo{PASSWORD} -> type W h o o P a s s w o r d */
  keyPress = commands[11];
  XCTAssertEqualObjects(keyPress.character, @"W");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[12];
  XCTAssertEqualObjects(keyPress.character, @"h");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[13];
  XCTAssertEqualObjects(keyPress.character, @"o");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);

  keyPress = commands[14];
  XCTAssertEqualObjects(keyPress.character, @"o");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[15];
  XCTAssertEqualObjects(keyPress.character, @"P");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[16];
  XCTAssertEqualObjects(keyPress.character, @"a");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[17];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[18];
  XCTAssertEqualObjects(keyPress.character, @"s");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[19];
  XCTAssertEqualObjects(keyPress.character, @"👩🏿‍🔧");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[20];
  XCTAssertEqualObjects(keyPress.character, @"w");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[21];
  XCTAssertEqualObjects(keyPress.character, @"o");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[22];
  XCTAssertEqualObjects(keyPress.character, @"r");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  keyPress = commands[23];
  XCTAssertEqualObjects(keyPress.character, @"d");
  XCTAssertEqual(keyPress.key.keyCode, 0);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  /* {ENTER} */
  keyPress = commands[24];
  XCTAssertNil(keyPress.character);
  XCTAssertEqual(keyPress.key.keyCode, kVK_Return);
  XCTAssertEqual(keyPress.key.modifier, 0);
  
  
  /* Command 3 */
  context = [[MPAutotypeContext alloc] initWithEntry:self.entry andSequence:@"^T"];
  commands = [MPAutotypeCommand commandsForContext:context];
  XCTAssertEqual(commands.count, 1);
  XCTAssertTrue([commands.firstObject isKindOfClass:[MPAutotypeKeyPress class]]);
  
  /*^T*/
  keyPress = commands.firstObject;
  XCTAssertEqualObjects(@"t", [MPKeyMapper stringForModifiedKey:keyPress.key]);
  
  if(useCommandInsteadOfControl) {
    XCTAssertEqual(keyPress.key.modifier, kCGEventFlagMaskCommand);
  }
  else {
    XCTAssertEqual(keyPress.key.modifier, kCGEventFlagMaskControl);
  }
  
}


@end
