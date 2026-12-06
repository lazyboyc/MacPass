//
//  MPGeneralSettingsController.m
//  MacPass
//
//  Created by Michael Starke on 23.07.12.
//  Copyright (c) 2012 HicknHack Software GmbH. All rights reserved.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

#import "MPGeneralPreferencesController.h"
#import "MPSettingsHelper.h"
#import "MPIconHelper.h"

@interface MPGeneralPreferencesController ()
@property (copy) NSArray<NSButton *> *autotypeSearchFieldButtons;
@end

@implementation MPGeneralPreferencesController

- (NSString *)nibName {
  return @"GeneralPreferences";
}

- (NSString *)identifier {
  return @"GeneralPreferences";
}

- (NSImage *)image {
  return [NSImage imageNamed:NSImageNamePreferencesGeneral];
}

- (NSString *)label {
  return NSLocalizedString(@"GENERAL_PREFERENCES", @"General Settings Label");
}

- (void)viewDidLoad {
  NSUserDefaultsController *defaultsController = [NSUserDefaultsController sharedUserDefaultsController];

  [self.reopenLastDatabase bind:NSValueBinding toObject:defaultsController withKeyPath:[MPSettingsHelper defaultControllerPathForKey:kMPSettingsKeyReopenLastDatabaseOnLaunch] options:nil];
  [self.enableAutosaveCheckButton bind:NSValueBinding toObject:defaultsController withKeyPath:[MPSettingsHelper defaultControllerPathForKey:kMPSettingsKeyEnableAutosave] options:nil];
  self.closeWindowsToMenuBarButton.title = NSLocalizedString(@"CLOSE_WINDOWS_TO_MENUBAR", @"");
  self.closeWindowsToMenuBarHint.stringValue = NSLocalizedString(@"CLOSE_WINDOWS_TO_MENUBAR_HINT", @"");
  [self.closeWindowsToMenuBarButton bind:NSValueBinding toObject:defaultsController withKeyPath:[MPSettingsHelper defaultControllerPathForKey:kMPSettingsKeyCloseWindowsToMenuBar] options:nil];
  [self _configureAutotypeSearchFields];

  /* Favicon download method menu */
  NSDictionary *faviconDownloadMethodDict = @{ @(MPFaviconDownloadMethodDirect) : NSLocalizedString(@"FAVICON_DOWNLOAD_METHOD_DIRECT", @"Favicon download method: directly download from the host"),
                                               @(MPFaviconDownloadMethodDuckDuckGo) : NSLocalizedString(@"FAVICON_DOWNLOAD_METHOD_DUCKDUCKGO", @"Favicon download method: use DuckDuckGo's favicon fetching service"),
                                               @(MPFaviconDownloadMethodGoogle) : NSLocalizedString(@"FAVICON_DOWNLOAD_METHOD_GOOGLE", @"Favicon download method: use Google's favicon fetching service"),
                                               };
  [self.faviconDownloadMethodPopup.menu removeAllItems];
  for(NSNumber *key in faviconDownloadMethodDict) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:faviconDownloadMethodDict[key] action:NULL keyEquivalent:@""];
    item.tag = key.integerValue;
    [self.faviconDownloadMethodPopup.menu addItem:item];
  }
  [self.faviconDownloadMethodPopup bind:NSSelectedTagBinding toObject:defaultsController withKeyPath:[MPSettingsHelper defaultControllerPathForKey:kMPSettingsKeyFaviconDownloadMethod] options:nil];

  /* File Change Strategy Menu */
  NSDictionary *fileChangeStragegyDict = @{ @(MPFileChangeStrategyAsk) : NSLocalizedString(@"FILE_CHANGE_STRATEGY_ASK", @"External file change strategy option: ask what to do"),
                                            @(MPFileChangeStrategyUseOther) : NSLocalizedString(@"FILE_CHANGE_STRATEGY_USE_OTHER", @"External file change strategy option: Use the changed file and discard local changes"),
                                            @(MPFileChangeStrategyKeepMine) : NSLocalizedString(@"FILE_CHANGE_STRATEGY_KEEP_MINE", @"External file change strategy option: Keep local file an ignore external changes"),
                                            @(MPFileChangeStrategyMerge) : NSLocalizedString(@"FILE_CHANGE_STRATEGY_MERGE", @"External file change strategy option: Merge external changes into local file."),
                                            };
  [self.fileChangeStrategyPopup.menu removeAllItems];
  for(NSNumber *key in fileChangeStragegyDict) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:fileChangeStragegyDict[key] action:NULL keyEquivalent:@""];
    item.tag = key.integerValue;
    [self.fileChangeStrategyPopup.menu addItem:item];
  }
  [self.fileChangeStrategyPopup bind:NSSelectedTagBinding toObject:defaultsController withKeyPath:[MPSettingsHelper defaultControllerPathForKey:kMPSettingsKeyFileChangeStrategy] options:nil];
}
- (void)viewWillAppear {
  [super viewWillAppear];
  [self _updateAutotypeSearchFields];
}

- (void)_configureAutotypeSearchFields {
  NSTextField *title = [NSTextField labelWithString:NSLocalizedString(@"AUTOTYPE_SEARCH_FIELDS_TITLE", @"")];
  title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
  [self.autotypeSearchFieldsStackView addArrangedSubview:title];
  NSArray<NSArray *> *fields = @[
    @[@(MPAutotypeSearchTitle), @"AUTOTYPE_SEARCH_FIELD_TITLE"],
    @[@(MPAutotypeSearchUsername), @"AUTOTYPE_SEARCH_FIELD_USERNAME"],
    @[@(MPAutotypeSearchURL), @"AUTOTYPE_SEARCH_FIELD_URL"],
    @[@(MPAutotypeSearchTags), @"AUTOTYPE_SEARCH_FIELD_TAGS"],
    @[@(MPAutotypeSearchNotes), @"AUTOTYPE_SEARCH_FIELD_NOTES"],
    @[@(MPAutotypeSearchGroup), @"AUTOTYPE_SEARCH_FIELD_GROUP"],
    @[@(MPAutotypeSearchCustomFields), @"AUTOTYPE_SEARCH_FIELD_CUSTOM"],
    @[@(MPAutotypeSearchPassword), @"AUTOTYPE_SEARCH_FIELD_PASSWORD"]
  ];
  NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
  NSMutableArray<NSArray<NSView *> *> *rows = [NSMutableArray array];
  NSMutableArray<NSView *> *row;
  for(NSArray *field in fields) {
    if(buttons.count % 3 == 0) {
      row = [NSMutableArray array];
      [rows addObject:row];
    }
    NSButton *button = [NSButton checkboxWithTitle:NSLocalizedString(field[1], @"") target:self action:@selector(_toggleAutotypeSearchField:)];
    button.tag = [field[0] integerValue];
    [buttons addObject:button];
    [row addObject:button];
  }
  [row addObject:NSGridCell.emptyContentView];
  NSGridView *grid = [NSGridView gridViewWithViews:rows];
  grid.columnSpacing = 24;
  grid.rowSpacing = 6;
  [self.autotypeSearchFieldsStackView addArrangedSubview:grid];
  NSTextField *hint = [NSTextField wrappingLabelWithString:NSLocalizedString(@"AUTOTYPE_SEARCH_FIELDS_HINT", @"")];
  hint.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
  hint.textColor = NSColor.secondaryLabelColor;
  [self.autotypeSearchFieldsStackView addArrangedSubview:hint];
  [hint.widthAnchor constraintEqualToAnchor:self.autotypeSearchFieldsStackView.widthAnchor].active = YES;
  self.autotypeSearchFieldButtons = buttons;
  [self _updateAutotypeSearchFields];
}

- (void)_updateAutotypeSearchFields {
  NSUInteger fields = [NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields];
  for(NSButton *button in self.autotypeSearchFieldButtons) {
    button.state = (fields & button.tag) ? NSControlStateValueOn : NSControlStateValueOff;
  }
}

- (void)_toggleAutotypeSearchField:(NSButton *)sender {
  NSUInteger fields = [NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields];
  fields = sender.state == NSControlStateValueOn ? (fields | sender.tag) : (fields & ~sender.tag);
  [NSUserDefaults.standardUserDefaults setInteger:fields forKey:kMPSettingsKeyAutotypeSearchFields];
  [self _updateAutotypeSearchFields];
}

@end
