//
//  MPAutotypeCandidateSelectionViewController.m
//  MacPass
//
//  Created by Michael Starke on 26.10.17.
//  Copyright © 2017 HicknHack Software GmbH. All rights reserved.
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
#import "MPAutotypeCandidateSelectionViewController.h"
#import "MPAutotypeContext.h"
#import "MPAutotypeDaemon.h"
#import "MPAutotypeEnvironment.h"
#import "MPDocument.h"
#import "MPSettingsHelper.h"
#import "MPExtendedTableCellView.h"

#import "KPKNode+IconImage.h"

#import <KeePassKit/KeePassKit.h>

@interface MPAutotypeCandidateSelectionViewController () <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@property (strong) IBOutlet NSButton *selectAutotypeContextButton;
@property (strong) IBOutlet NSTableView *contextTableView;
@property (strong) IBOutlet NSTextField *messageTextField;
@property (strong) IBOutlet NSImageView *targetApplicationImageView;
@property (strong) IBOutlet NSStackView *headerStackView;
@property (strong) NSSearchField *searchField;
@property (strong) NSTextField *emptyResultsLabel;
@property (copy) NSArray<MPAutotypeContext *> *visibleCandidates;
@property (assign) MPAutotypeSearchFields searchFields;
@end

@implementation MPAutotypeCandidateSelectionViewController

- (NSString *)nibName {
  return @"AutotypeCandidateSelectionView";
}

- (void)viewDidLoad {
  [super viewDidLoad];

  self.selectAutotypeContextButton.enabled = NO;
  if(self.isSearchable) {
    [self _configureSearch];
    return;
  }
  self.visibleCandidates = self.candidates;

  NSRunningApplication *targetApplication = [NSRunningApplication runningApplicationWithProcessIdentifier:self.environment.pid];
  if(nil != targetApplication) {
    self.targetApplicationImageView.image = [self _composeInfoImage];
  }
  
  NSString *template = @"";
  if(self.candidates.count > 1) {
    template = NSLocalizedString(@"AUTOTYPE_CANDIDATE_SELECTION_WINDOW_MESSAGE_%@_%@", "Message text in the autotype selection window. Placeholder is %1 - applicationName, %2 windowTitle");
    self.messageTextField.stringValue = [NSString stringWithFormat:template, targetApplication.localizedName, self.environment.windowTitle];
    NSInteger rows = MIN(self.candidates.count, 5);
    [self.contextTableView.enclosingScrollView.heightAnchor constraintGreaterThanOrEqualToConstant:39 * rows].active = YES;
  }
  else {
    template = NSLocalizedString(@"AUTOTYPE_CANDIDATE_CONFIRMATION_WINDOW_MESSAGE_%@_%@", "Message text in the autotype confirmation window. Placeholder is %1 - applicationName, %2 windowTitle");
    self.messageTextField.stringValue = [NSString stringWithFormat:template, targetApplication.localizedName, self.environment.windowTitle];
    [self.contextTableView.enclosingScrollView.heightAnchor constraintEqualToConstant:39].active = YES;
  }

  NSNotification *notification = [NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:self.contextTableView];
  [self tableViewSelectionDidChange:notification];
}

- (void)viewDidAppear {
  [super viewDidAppear];
  if(self.isSearchable) {
    self.view.window.initialFirstResponder = self.searchField;
    [self.view.window makeFirstResponder:self.searchField];
  }
}

- (void)_configureSearch {
  NSRunningApplication *application = [NSRunningApplication runningApplicationWithProcessIdentifier:self.environment.pid];
  NSString *target = self.environment.windowTitle.length > 0 ? self.environment.windowTitle : application.localizedName;
  self.messageTextField.stringValue = target.length > 0
    ? [NSString stringWithFormat:NSLocalizedString(@"AUTOTYPE_SEARCH_NO_MATCH_FOR_%@", "The target window did not match an entry."), target]
    : NSLocalizedString(@"AUTOTYPE_SEARCH_NO_MATCH", "The target window did not match an entry.");
  self.targetApplicationImageView.hidden = YES;

  self.searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
  self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
  self.searchField.placeholderString = NSLocalizedString(@"AUTOTYPE_SEARCH_CONFIGURED_PLACEHOLDER", @"");
  self.searchField.accessibilityLabel = self.searchField.placeholderString;
  self.searchField.delegate = self;
  [self.headerStackView addArrangedSubview:self.searchField];

  NSScrollView *scrollView = self.contextTableView.enclosingScrollView;
  self.emptyResultsLabel = [NSTextField labelWithString:@""];
  self.emptyResultsLabel.translatesAutoresizingMaskIntoConstraints = NO;
  self.emptyResultsLabel.textColor = NSColor.secondaryLabelColor;
  [self.view addSubview:self.emptyResultsLabel positioned:NSWindowAbove relativeTo:scrollView];
  [NSLayoutConstraint activateConstraints:@[
    [self.searchField.widthAnchor constraintEqualToAnchor:self.headerStackView.widthAnchor],
    [scrollView.heightAnchor constraintGreaterThanOrEqualToConstant:192],
    [self.emptyResultsLabel.centerXAnchor constraintEqualToAnchor:scrollView.centerXAnchor],
    [self.emptyResultsLabel.centerYAnchor constraintEqualToAnchor:scrollView.centerYAnchor],
    [self.emptyResultsLabel.widthAnchor constraintLessThanOrEqualToAnchor:scrollView.widthAnchor constant:-16]
  ]];
  self.contextTableView.allowsEmptySelection = YES;
  self.contextTableView.nextKeyView = self.selectAutotypeContextButton;
  self.searchField.nextKeyView = self.contextTableView;
  [self _updateSearchResults];

  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(_databaseDidLock:) name:MPDocumentDidLockDatabaseNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(_searchSettingsDidChange:) name:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
}

- (void)_searchSettingsDidChange:(NSNotification *)notification {
  MPAutotypeSearchFields fields = [NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields];
  if(fields != self.searchFields) [self _updateSearchResults];
}

- (void)_databaseDidLock:(NSNotification *)notification {
  [self cancelSelection:self];
}

- (void)_updateSearchResults {
  self.searchFields = [NSUserDefaults.standardUserDefaults integerForKey:kMPSettingsKeyAutotypeSearchFields];
  NSString *query = [self.searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(query.length == 0) {
    self.visibleCandidates = self.candidates;
  } else {
    self.visibleCandidates = [self.candidates filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(MPAutotypeContext *context, NSDictionary *bindings) {
      KPKEntry *entry = context.entry;
      if((self.searchFields & MPAutotypeSearchTitle) && [entry.title localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchUsername) && [entry.username localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchURL) && [entry.url localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchTags) && [[entry.tags componentsJoinedByString:@" "] localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchNotes) && [entry.notes localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchGroup) && [entry.parent.title localizedStandardContainsString:query]) return YES;
      if((self.searchFields & MPAutotypeSearchPassword) && [entry.password localizedStandardContainsString:query]) return YES;
      if(self.searchFields & MPAutotypeSearchCustomFields) {
        for(KPKAttribute *attribute in entry.customAttributes) {
          if([attribute.key localizedStandardContainsString:query] || [attribute.value localizedStandardContainsString:query]) return YES;
        }
      }
      return NO;
    }]];
  }

  [self.contextTableView reloadData];
  if(query.length > 0 && self.visibleCandidates.count > 0) {
    [self.contextTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [self.contextTableView scrollRowToVisible:0];
  } else {
    [self.contextTableView deselectAll:nil];
  }
  self.selectAutotypeContextButton.enabled = self.contextTableView.selectedRow >= 0;
  self.emptyResultsLabel.hidden = self.visibleCandidates.count > 0;
  self.emptyResultsLabel.stringValue = self.candidates.count > 0
    ? NSLocalizedString(@"AUTOTYPE_SEARCH_NO_RESULTS", "The search returned no entries.")
    : NSLocalizedString(@"AUTOTYPE_SEARCH_NO_ENTRIES", "There are no eligible entries in the unlocked databases.");
}

#pragma mark NSSearchFieldDelegate

- (void)controlTextDidChange:(NSNotification *)notification {
  [self _updateSearchResults];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)selector {
  if(textView.hasMarkedText) {
    return NO;
  }
  if(selector == @selector(cancelOperation:)) {
    [self cancelSelection:control];
    return YES;
  }
  if(selector == @selector(insertNewline:)) {
    if(self.selectAutotypeContextButton.enabled) {
      [self selectAutotypeContext:control];
    }
    return YES;
  }
  if((selector == @selector(moveDown:) || selector == @selector(moveUp:)) && self.visibleCandidates.count > 0) {
    NSInteger offset = selector == @selector(moveDown:) ? 1 : -1;
    NSInteger row = MAX(0, MIN(self.contextTableView.selectedRow + offset, (NSInteger)self.visibleCandidates.count - 1));
    [self.contextTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self.contextTableView scrollRowToVisible:row];
    return YES;
  }
  return NO;
}

#pragma mark NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
  return self.visibleCandidates.count;
}

#pragma mark NSTableViewDelegate

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
  MPExtendedTableCellView *view = [tableView makeViewWithIdentifier:tableColumn.identifier owner:self];
  MPAutotypeContext *context = self.visibleCandidates[row];
  KPKEntry *entry = context.entry;
  view.textField.stringValue = entry.title ?: @"";
  if(self.isSearchable) {
    NSArray<NSString *> *details = @[entry.username ?: @"", entry.url ?: @"", entry.parent.title ?: @""];
    NSMutableArray<NSString *> *visibleDetails = [[NSMutableArray alloc] init];
    for(NSString *detail in details) {
      if(detail.length > 0) {
        [visibleDetails addObject:detail];
      }
    }
    view.addionalTextField.stringValue = [visibleDetails componentsJoinedByString:@"  ·  "];
  } else {
    view.addionalTextField.stringValue = context.maskedEvaluatedCommand ?: @"";
  }
  view.imageView.image = context.entry.iconImage;
  return view;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
  NSTableView *tableView = notification.object;
  if(tableView != self.contextTableView) {
    return;
  }
  self.selectAutotypeContextButton.enabled = (self.contextTableView.selectedRow != -1);
}

#pragma mark Actions
- (void)selectAutotypeContext:(id)sender {
  if(sender == self.contextTableView && self.contextTableView.clickedRow < 0) {
    return;
  }
  NSInteger selectedRow = self.contextTableView.selectedRow;
  if(selectedRow < 0 || selectedRow >= self.visibleCandidates.count) {
    return;
  }
  MPAutotypeContext *context = self.visibleCandidates[selectedRow];
  if(self.isSearchable) {
    KPKEntry *entry = context.entry;
    BOOL entryAvailable = NO;
    for(MPDocument *document in NSApp.orderedDocuments) {
      if(!document.encrypted && document.root == entry.rootGroup && entry.parent.isAutotypeable && entry.autotype.enabled) {
        entryAvailable = YES;
        break;
      }
    }
    if(!entryAvailable) {
      [self cancelSelection:sender];
      return;
    }
  }
  [MPAutotypeDaemon.defaultDaemon selectAutotypeContext:context forEnvironment:self.environment];
}

- (void)cancelSelection:(id)sender {
  [MPAutotypeDaemon.defaultDaemon cancelAutotypeContextSelectionForEnvironment:self.environment];
}

- (NSImage *)_composeInfoImage {
  static const uint32_t iconSize = 64;
  uint32_t imageWidth = 256;
  uint32_t imageHeight = 256;
  
  NSRunningApplication *targetApplication = [NSRunningApplication runningApplicationWithProcessIdentifier:self.environment.pid];
  CGImageRef windowGrab = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, self.environment.windowId, kCGWindowImageDefault | kCGWindowImageBestResolution);
  NSImage *windowImage = [[NSImage alloc] initWithCGImage:windowGrab size:NSZeroSize];
  CFRelease(windowGrab);
  
  if(windowImage.size.width > windowImage.size.height) {
    imageHeight = imageWidth * (windowImage.size.height / windowImage.size.width);
  }
  else {
    imageWidth = imageWidth * (windowImage.size.width / windowImage.size.height);
  }
  
  if(!targetApplication.icon) {
    return windowImage;
  }
  
  NSImage *composite = [[NSImage alloc] initWithSize:NSMakeSize(MAX(imageWidth, iconSize), MAX(imageHeight, iconSize))];
  [composite lockFocus];
  /* draw the image at the top left */
  [windowImage drawInRect:NSMakeRect(composite.size.width - imageWidth, composite.size.height - imageHeight, imageWidth, imageHeight)
                 fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver
                 fraction:1];
  /* draw the app icon at the bottom left */
  [targetApplication.icon drawInRect:NSMakeRect(0, 0, iconSize, iconSize)
                            fromRect:NSZeroRect
                           operation:NSCompositingOperationSourceOver
                            fraction:1];
  [composite unlockFocus];
  return composite;
}

@end
