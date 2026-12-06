//
//  MPAutotypeBuilderViewController.m
//  MacPass
//
//  Created by Michael Starke on 01/09/16.
//  Copyright © 2016 HicknHack Software GmbH. All rights reserved.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

#import "MPAutotypeBuilderViewController.h"
#import <KeePassKit/KeePassKit.h>

@interface MPAutotypeBuilderView : NSView
@end

@implementation MPAutotypeBuilderView
- (void)drawRect:(NSRect)dirtyRect {
  [NSColor.windowBackgroundColor setFill];
  NSRectFill(dirtyRect);
}
@end

@interface MPAutotypeBuilderViewController () <NSTextViewDelegate, NSSearchFieldDelegate>
@property (strong) NSTextView *sequenceTextView;
@property (strong) NSTextView *placeholderTextView;
@property (strong) NSSearchField *placeholderSearchField;
@end

@implementation MPAutotypeBuilderViewController

- (void)loadView {
  self.view = [[MPAutotypeBuilderView alloc] initWithFrame:NSMakeRect(0, 0, 760, 640)];
  self.preferredContentSize = self.view.frame.size;

  NSTextField *sequenceLabel = [NSTextField labelWithString:NSLocalizedString(@"AUTOTYPE_BUILDER_SEQUENCE", @"")];
  sequenceLabel.font = [NSFont boldSystemFontOfSize:13];
  NSScrollView *sequenceScroll = [self _scrollViewWithTextView:&_sequenceTextView editable:YES];
  self.sequenceTextView.string = self.sequence ?: @"";
  self.sequenceTextView.delegate = self;
  self.sequenceTextView.accessibilityLabel = sequenceLabel.stringValue;
  self.sequenceTextView.allowsUndo = YES;

  NSTextField *placeholdersLabel = [NSTextField labelWithString:NSLocalizedString(@"AUTOTYPE_BUILDER_PLACEHOLDERS", @"")];
  placeholdersLabel.font = [NSFont boldSystemFontOfSize:13];
  NSTextField *hint = [NSTextField labelWithString:NSLocalizedString(@"AUTOTYPE_BUILDER_INSERT_HINT", @"")];
  hint.font = [NSFont systemFontOfSize:11];
  hint.textColor = NSColor.secondaryLabelColor;
  self.placeholderSearchField = [[NSSearchField alloc] init];
  self.placeholderSearchField.placeholderString = NSLocalizedString(@"AUTOTYPE_BUILDER_SEARCH", @"");
  self.placeholderSearchField.accessibilityLabel = self.placeholderSearchField.placeholderString;
  self.placeholderSearchField.sendsSearchStringImmediately = YES;
  self.placeholderSearchField.sendsWholeSearchString = NO;
  self.placeholderSearchField.delegate = self;
  NSScrollView *placeholderScroll = [self _scrollViewWithTextView:&_placeholderTextView editable:NO];
  self.placeholderTextView.delegate = self;
  self.placeholderTextView.accessibilityLabel = placeholdersLabel.stringValue;
  self.placeholderTextView.linkTextAttributes = @{NSForegroundColorAttributeName: NSColor.linkColor,
                                                 NSUnderlineStyleAttributeName: @(NSUnderlineStyleNone)};
  [self _updatePlaceholderTable];

  NSButton *cancel = [NSButton buttonWithTitle:NSLocalizedString(@"CANCEL", @"") target:self action:@selector(cancel:)];
  cancel.bezelStyle = NSBezelStyleRounded;
  cancel.keyEquivalent = @"\e";
  NSButton *apply = [NSButton buttonWithTitle:NSLocalizedString(@"AUTOTYPE_BUILDER_APPLY", @"") target:self action:@selector(applySequence:)];
  apply.bezelStyle = NSBezelStyleRounded;
  apply.keyEquivalent = @"\r";
  apply.keyEquivalentModifierMask = NSEventModifierFlagCommand;

  for(NSView *view in @[sequenceLabel, sequenceScroll, placeholdersLabel, hint, self.placeholderSearchField, placeholderScroll, cancel, apply]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:view];
  }
  [NSLayoutConstraint activateConstraints:@[
    [sequenceLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
    [sequenceLabel.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:18],
    [sequenceScroll.leadingAnchor constraintEqualToAnchor:sequenceLabel.leadingAnchor],
    [sequenceScroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
    [sequenceScroll.topAnchor constraintEqualToAnchor:sequenceLabel.bottomAnchor constant:8],
    [sequenceScroll.heightAnchor constraintEqualToConstant:100],
    [placeholdersLabel.leadingAnchor constraintEqualToAnchor:sequenceLabel.leadingAnchor],
    [placeholdersLabel.topAnchor constraintEqualToAnchor:sequenceScroll.bottomAnchor constant:16],
    [hint.trailingAnchor constraintEqualToAnchor:sequenceScroll.trailingAnchor],
    [hint.leadingAnchor constraintGreaterThanOrEqualToAnchor:placeholdersLabel.trailingAnchor constant:12],
    [hint.firstBaselineAnchor constraintEqualToAnchor:placeholdersLabel.firstBaselineAnchor],
    [self.placeholderSearchField.leadingAnchor constraintEqualToAnchor:sequenceScroll.leadingAnchor],
    [self.placeholderSearchField.trailingAnchor constraintEqualToAnchor:sequenceScroll.trailingAnchor],
    [self.placeholderSearchField.topAnchor constraintEqualToAnchor:placeholdersLabel.bottomAnchor constant:8],
    [self.placeholderSearchField.heightAnchor constraintEqualToConstant:24],
    [placeholderScroll.leadingAnchor constraintEqualToAnchor:sequenceScroll.leadingAnchor],
    [placeholderScroll.trailingAnchor constraintEqualToAnchor:sequenceScroll.trailingAnchor],
    [placeholderScroll.topAnchor constraintEqualToAnchor:self.placeholderSearchField.bottomAnchor constant:8],
    [placeholderScroll.bottomAnchor constraintEqualToAnchor:apply.topAnchor constant:-12],
    [apply.trailingAnchor constraintEqualToAnchor:sequenceScroll.trailingAnchor],
    [apply.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-16],
    [cancel.trailingAnchor constraintEqualToAnchor:apply.leadingAnchor constant:-8],
    [cancel.centerYAnchor constraintEqualToAnchor:apply.centerYAnchor],
    [apply.widthAnchor constraintGreaterThanOrEqualToConstant:120],
    [cancel.widthAnchor constraintGreaterThanOrEqualToConstant:80]
  ]];
}

- (NSScrollView *)_scrollViewWithTextView:(NSTextView * __strong *)textView editable:(BOOL)editable {
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 720, 100)];
  scroll.hasVerticalScroller = YES;
  scroll.autohidesScrollers = YES;
  scroll.scrollerStyle = NSScrollerStyleLegacy;
  scroll.borderType = NSBezelBorder;
  NSTextView *text = [[NSTextView alloc] initWithFrame:scroll.contentView.bounds];
  text.editable = editable;
  text.selectable = YES;
  text.richText = NO;
  text.importsGraphics = NO;
  text.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
  text.textColor = NSColor.textColor;
  text.backgroundColor = NSColor.textBackgroundColor;
  text.textContainerInset = NSMakeSize(10, 8);
  text.verticallyResizable = YES;
  text.horizontallyResizable = NO;
  text.autoresizingMask = NSViewWidthSizable;
  text.minSize = NSMakeSize(0, 0);
  text.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
  text.textContainer.containerSize = NSMakeSize(scroll.contentSize.width, CGFLOAT_MAX);
  text.textContainer.widthTracksTextView = YES;
  text.automaticQuoteSubstitutionEnabled = NO;
  text.automaticDashSubstitutionEnabled = NO;
  text.automaticTextReplacementEnabled = NO;
  text.automaticSpellingCorrectionEnabled = NO;
  text.automaticLinkDetectionEnabled = NO;
  scroll.documentView = text;
  *textView = text;
  return scroll;
}

- (void)viewDidAppear {
  [super viewDidAppear];
  [self.view.window makeFirstResponder:self.sequenceTextView];
  self.sequenceTextView.selectedRange = NSMakeRange(self.sequenceTextView.string.length, 0);
}

- (void)setSequence:(NSString *)sequence {
  _sequence = [sequence copy] ?: @"";
  if(self.isViewLoaded) self.sequenceTextView.string = _sequence;
}

- (void)setRepresentedObject:(id)representedObject {
  [super setRepresentedObject:representedObject];
  if(self.isViewLoaded) [self _updatePlaceholderTable];
}

- (void)textDidChange:(NSNotification *)notification {
  if(notification.object == self.sequenceTextView) _sequence = [self.sequenceTextView.string copy];
}

- (void)controlTextDidChange:(NSNotification *)notification {
  if(notification.object == self.placeholderSearchField) {
    [self _updatePlaceholderTable];
    [self.placeholderTextView scrollRangeToVisible:NSMakeRange(0, 0)];
  }
}

- (NSArray<NSDictionary *> *)_placeholderSections {
  NSMutableArray *custom = [[NSMutableArray alloc] init];
  if([self.representedObject isKindOfClass:KPKEntry.class]) {
    for(KPKAttribute *attribute in [(KPKEntry *)self.representedObject customAttributes]) {
      [custom addObject:[NSString stringWithFormat:@"{S:%@}", attribute.key]];
    }
  }
  NSMutableArray *functions = [[NSMutableArray alloc] init];
  for(NSUInteger number = 1; number <= 16; number++) [functions addObject:[NSString stringWithFormat:@"{F%lu}", number]];
  NSMutableArray *keypad = [@[@"{ADD}", @"{SUBTRACT}", @"{MULTIPLY}", @"{DIVIDE}"] mutableCopy];
  for(NSUInteger number = 0; number <= 9; number++) [keypad addObject:[NSString stringWithFormat:@"{NUMPAD%lu}", number]];
  return @[
    @{@"title": @"AUTOTYPE_BUILDER_DEFAULT_FIELDS", @"rows": @[@[@"{Title}", @"{UserName}", @"{Password}", @"{URL}", @"{Notes}"]]},
    @{@"title": @"AUTOTYPE_BUILDER_CUSTOM_FIELDS", @"rows": @[custom]},
    @{@"title": @"AUTOTYPE_BUILDER_MODIFIERS", @"rows": @[@[@"+", @"^", @"%"]]},
    @{@"title": @"AUTOTYPE_BUILDER_SPECIAL_KEYS", @"rows": @[
      @[@"{TAB}", @"{ENTER}", @"{UP}", @"{DOWN}", @"{LEFT}", @"{RIGHT}", @"{HOME}", @"{END}", @"{PGUP}", @"{PGDN}", @"{INSERT}", @"{DELETE}", @"{SPACE}"],
      @[@"{BACKSPACE}", @"{BREAK}", @"{CAPSLOCK}", @"{ESC}", @"{WIN}", @"{LWIN}", @"{RWIN}", @"{APPS}", @"{HELP}", @"{NUMLOCK}", @"{PRTSC}", @"{SCROLLLOCK}"], functions, keypad]},
    @{@"title": @"AUTOTYPE_BUILDER_OTHER_PLACEHOLDERS", @"rows": @[
      @[@"{GROUP}", @"{GROUP_PATH}", @"{GROUP_NOTES}", @"{GROUP_SEL}", @"{GROUP_SEL_PATH}", @"{GROUP_SEL_NOTES}", @"{PASSWORD_ENC}",
        @"{URL:RMVSCM}", @"{URL:SCM}", @"{URL:HOST}", @"{URL:PORT}", @"{URL:PATH}", @"{URL:QUERY}", @"{URL:USERINFO}", @"{URL:USERNAME}", @"{URL:PASSWORD}",
        @"{UUID}", @"{T-REPLACE-RX:/T/S/R/}", @"{T-CONV:/T/C/}", @"{C:Comment}"],
      @[@"{DELAY 1000}", @"{DELAY=200}", @"{VKEY 13}", @"{VKEY 13 E}", @"{PICKCHARS}", @"{PICKCHARS:Password:C=3}", @"{PICKFIELD}", @"{NEWPASSWORD}",
        @"{NEWPASSWORD:/Profile/}", @"{HMACOTP}", @"{TIMEOTP}", @"{CLEARFIELD}", NSLocalizedString(@"AUTOTYPE_BUILDER_APPACTIVATE_EXAMPLE", @""),
        @"{BEEP 800 200}", @"{CLIPBOARD}", @"{CLIPBOARD-SET:/T/}", @"{CMD:/C/O/}"],
      @[@"{APPDIR}", @"{DB_PATH}", @"{DB_DIR}", @"{DB_NAME}", @"{DB_BASENAME}", @"{DB_EXT}", @"{ENV_DIRSEP}", @"{ENV_PROGRAMFILES_X86}"],
      @[@"{DT_SIMPLE}", @"{DT_YEAR}", @"{DT_MONTH}", @"{DT_DAY}", @"{DT_HOUR}", @"{DT_MINUTE}", @"{DT_SECOND}", @"{DT_UTC_SIMPLE}", @"{DT_UTC_YEAR}",
        @"{DT_UTC_MONTH}", @"{DT_UTC_DAY}", @"{DT_UTC_HOUR}", @"{DT_UTC_MINUTE}", @"{DT_UTC_SECOND}"]]},
    @{@"title": @"AUTOTYPE_BUILDER_PLUGIN_PLACEHOLDERS", @"rows": @[@[@"{PASSWORDBOX}", @"{TOTP}"]]}
  ];
}

- (NSString *)_descriptionForPlaceholder:(NSString *)token {
  NSString *identifier = token.uppercaseString;
  NSDictionary *modifiers = @{@"+": @"SHIFT", @"^": @"CONTROL", @"%": @"ALT"};
  if(modifiers[token]) identifier = modifiers[token];
  else if([identifier hasPrefix:@"{"] && [identifier hasSuffix:@"}"]) identifier = [identifier substringWithRange:NSMakeRange(1, identifier.length - 2)];
  if([identifier hasPrefix:@"S:"]) {
    NSString *field = [token substringWithRange:NSMakeRange(3, token.length - 4)];
    return [NSString stringWithFormat:NSLocalizedString(@"AUTOTYPE_HELP_CUSTOM_FIELD", @""), field];
  }
  if([identifier hasPrefix:@"NUMPAD"]) {
    return [NSString stringWithFormat:NSLocalizedString(@"AUTOTYPE_HELP_NUMPAD", @""), [identifier substringFromIndex:6]];
  }
  if([identifier hasPrefix:@"F"] && [identifier substringFromIndex:1].integerValue > 0) {
    return [NSString stringWithFormat:NSLocalizedString(@"AUTOTYPE_HELP_FUNCTION_KEY", @""), identifier];
  }
  if([identifier hasPrefix:@"DT_"]) {
    BOOL utc = [identifier hasPrefix:@"DT_UTC_"];
    NSString *component = [identifier substringFromIndex:utc ? 7 : 3];
    NSString *unit = NSLocalizedString([@"AUTOTYPE_HELP_DATE_" stringByAppendingString:component], @"");
    return [NSString stringWithFormat:NSLocalizedString(utc ? @"AUTOTYPE_HELP_DATE_UTC" : @"AUTOTYPE_HELP_DATE_LOCAL", @""), unit];
  }
  if([identifier hasPrefix:@"DELAY="]) identifier = @"KEY_DELAY";
  else if([identifier hasPrefix:@"DELAY "]) identifier = @"DELAY";
  else {
    for(NSString *family in @[@"T-REPLACE-RX", @"T-CONV", @"C", @"VKEY", @"PICKCHARS", @"NEWPASSWORD", @"APPACTIVATE", @"BEEP", @"CLIPBOARD-SET", @"CMD"]) {
      if([identifier hasPrefix:[family stringByAppendingString:@":"]] || [identifier hasPrefix:[family stringByAppendingString:@" "]]) {
        identifier = family;
        break;
      }
    }
  }
  identifier = [[identifier stringByReplacingOccurrencesOfString:@":" withString:@"_"] stringByReplacingOccurrencesOfString:@"-" withString:@"_"];
  return NSLocalizedString([@"AUTOTYPE_HELP_" stringByAppendingString:identifier], @"");
}

- (void)_updatePlaceholderTable {
  NSMutableAttributedString *table = [[NSMutableAttributedString alloc] init];
  NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
  paragraph.lineSpacing = 2;
  paragraph.paragraphSpacing = 2;
  NSDictionary *bodyAttributes = @{NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightRegular],
                                    NSForegroundColorAttributeName: NSColor.textColor, NSParagraphStyleAttributeName: paragraph};
  NSDictionary *modifierLabels = @{@"+": @"Shift: +", @"^": @"Ctrl: ^", @"%": @"Alt: %"};
  NSString *query = [self.placeholderSearchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  NSArray<NSString *> *terms = [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  for(NSDictionary *section in [self _placeholderSections]) {
    NSMutableArray<NSArray<NSString *> *> *rows = [[NSMutableArray alloc] init];
    NSString *title = NSLocalizedString(section[@"title"], @"");
    for(NSArray<NSString *> *row in section[@"rows"]) {
      if(query.length == 0) {
        [rows addObject:row];
        continue;
      }
      NSMutableArray<NSString *> *matches = [[NSMutableArray alloc] init];
      for(NSString *token in row) {
        NSString *searchable = [NSString stringWithFormat:@"%@ %@ %@ %@", token, modifierLabels[token] ?: @"", [self _descriptionForPlaceholder:token], title];
        BOOL matchesAll = YES;
        for(NSString *term in terms) {
          if(term.length && [searchable rangeOfString:term options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) {
            matchesAll = NO;
            break;
          }
        }
        if(matchesAll) [matches addObject:token];
      }
      if(matches.count) [rows addObject:matches];
    }
    if(rows.count == 0) continue;
    NSMutableDictionary *heading = [bodyAttributes mutableCopy];
    heading[NSFontAttributeName] = [NSFont boldSystemFontOfSize:12];
    [table appendAttributedString:[[NSAttributedString alloc] initWithString:[title stringByAppendingString:@"\n"] attributes:heading]];
    for(NSArray<NSString *> *row in rows) {
      if(row.count == 0) {
        [table appendAttributedString:[[NSAttributedString alloc] initWithString:[NSLocalizedString(@"AUTOTYPE_BUILDER_NO_CUSTOM_FIELDS", @"") stringByAppendingString:@"\n"] attributes:bodyAttributes]];
        continue;
      }
      for(NSUInteger index = 0; index < row.count; index++) {
        if(index) [table appendAttributedString:[[NSAttributedString alloc] initWithString:@"  " attributes:bodyAttributes]];
        NSString *token = row[index];
        NSMutableDictionary *attributes = [bodyAttributes mutableCopy];
        attributes[NSLinkAttributeName] = token;
        attributes[NSForegroundColorAttributeName] = NSColor.linkColor;
        attributes[NSToolTipAttributeName] = [self _descriptionForPlaceholder:token];
        [table appendAttributedString:[[NSAttributedString alloc] initWithString:modifierLabels[token] ?: token attributes:attributes]];
      }
      [table appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:bodyAttributes]];
    }
  }
  if(table.length == 0) {
    [table appendAttributedString:[[NSAttributedString alloc] initWithString:NSLocalizedString(@"AUTOTYPE_BUILDER_NO_RESULTS", @"") attributes:bodyAttributes]];
  }
  [self.placeholderTextView.textStorage setAttributedString:table];
}

- (NSMenu *)textView:(NSTextView *)view menu:(NSMenu *)menu forEvent:(NSEvent *)event atIndex:(NSUInteger)charIndex {
  if(view != self.placeholderTextView) return menu;
  if(charIndex >= view.textStorage.length) return nil;
  NSString *token = [view.textStorage attribute:NSLinkAttributeName atIndex:charIndex effectiveRange:NULL];
  if(![token isKindOfClass:NSString.class]) return nil;
  NSString *description = [self _descriptionForPlaceholder:token];
  NSMenu *help = [[NSMenu alloc] initWithTitle:token];
  help.autoenablesItems = NO;
  help.allowsContextMenuPlugIns = NO;
  NSMenuItem *title = [[NSMenuItem alloc] initWithTitle:token action:NULL keyEquivalent:@""];
  title.enabled = NO;
  [help addItem:title];
  [help addItem:NSMenuItem.separatorItem];
  NSFont *font = [NSFont systemFontOfSize:13];
  NSRect bounds = [description boundingRectWithSize:NSMakeSize(356, CGFLOAT_MAX)
                                           options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                        attributes:@{NSFontAttributeName: font}];
  NSTextField *label = [NSTextField wrappingLabelWithString:description];
  label.font = font;
  label.frame = NSMakeRect(12, 10, 356, ceil(bounds.size.height) + 4);
  NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 380, label.frame.size.height + 20)];
  [content addSubview:label];
  NSMenuItem *explanation = [[NSMenuItem alloc] initWithTitle:description action:NULL keyEquivalent:@""];
  explanation.view = content;
  explanation.enabled = NO;
  [help addItem:explanation];
  [help addItem:NSMenuItem.separatorItem];
  NSMenuItem *copy = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"AUTOTYPE_BUILDER_COPY", @"") action:@selector(copyPlaceholder:) keyEquivalent:@""];
  copy.target = self;
  copy.representedObject = token;
  [help addItem:copy];
  NSMenuItem *insert = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"AUTOTYPE_BUILDER_INSERT", @"") action:@selector(insertPlaceholderFromMenu:) keyEquivalent:@""];
  insert.target = self;
  insert.representedObject = token;
  [help addItem:insert];
  return help;
}

- (NSPasteboard *)_placeholderPasteboard {
  return NSPasteboard.generalPasteboard;
}

- (void)copyPlaceholder:(NSMenuItem *)sender {
  NSString *placeholder = sender.representedObject;
  if(![placeholder isKindOfClass:NSString.class]) return;
  NSPasteboard *pasteboard = [self _placeholderPasteboard];
  [pasteboard clearContents];
  [pasteboard setString:placeholder forType:NSPasteboardTypeString];
}

- (void)insertPlaceholderFromMenu:(NSMenuItem *)sender {
  NSString *placeholder = sender.representedObject;
  if(![placeholder isKindOfClass:NSString.class]) return;
  [self insertPlaceholder:placeholder];
}

- (BOOL)textView:(NSTextView *)textView clickedOnLink:(id)link atIndex:(NSUInteger)charIndex {
  if(textView != self.placeholderTextView || ![link isKindOfClass:NSString.class]) return NO;
  [self insertPlaceholder:link];
  return YES;
}

- (void)insertPlaceholder:(NSString *)placeholder {
  [self view];
  NSTextView *editor = self.sequenceTextView;
  NSRange selection = editor.selectedRange;
  if(selection.location == NSNotFound || NSMaxRange(selection) > editor.string.length) selection = NSMakeRange(editor.string.length, 0);
  [editor insertText:placeholder replacementRange:selection];
  _sequence = [editor.string copy];
  [self.view.window makeFirstResponder:editor];
  [editor scrollRangeToVisible:editor.selectedRange];
}

- (IBAction)applySequence:(id)sender {
  self.sequence = self.sequenceTextView.string;
  if(self.sequenceHandler) self.sequenceHandler(self.sequence);
  [self dismissController:sender];
}

- (IBAction)cancel:(id)sender {
  [self dismissController:sender];
}

@end
