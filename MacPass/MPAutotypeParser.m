//
//  MPAutotypeParser.m
//  MacPass
//
//  Created by Michael Starke on 02.11.18.
//  Copyright © 2018 HicknHack Software GmbH. All rights reserved.
//

#import "MPAutotypeParser.h"
#import "MPAutotypeClear.h"
#import "MPAutotypeContext.h"
#import "MPAutotypeDelay.h"
#import "MPAutotypeKeyPress.h"
#import "MPAutotypePaste.h"
#import "MPAutotypeAction.h"
#import "MPKeyMapper.h"
#import "MPFlagsHelper.h"
#import "MPSettingsHelper.h"

#import "NSString+MPComposedCharacterAdditions.h"

#import <KeePassKit/KeePassKit.h>

#import <Carbon/Carbon.h>
#import <CommonCrypto/CommonCrypto.h>

static CGKeyCode kMPFunctionKeyCodes[] = {
  kVK_F1,
  kVK_F2,
  kVK_F3,
  kVK_F4,
  kVK_F5,
  kVK_F6,
  kVK_F7,
  kVK_F8,
  kVK_F9,
  kVK_F10,
  kVK_F11,
  kVK_F12,
  kVK_F13,
  kVK_F14,
  kVK_F15,
  kVK_F16,
  kVK_F17,
  kVK_F18,
  kVK_F19
};

static CGKeyCode kMPNumpadKeyCodes[] = {
  kVK_ANSI_Keypad0,
  kVK_ANSI_Keypad1,
  kVK_ANSI_Keypad2,
  kVK_ANSI_Keypad3,
  kVK_ANSI_Keypad4,
  kVK_ANSI_Keypad5,
  kVK_ANSI_Keypad6,
  kVK_ANSI_Keypad7,
  kVK_ANSI_Keypad8,
  kVK_ANSI_Keypad9
};

@interface NSNumber (AutotypeCommand)

@property (nonatomic, readonly, assign) CGEventFlags eventFlagsValue;
@property (nonatomic, readonly, assign) CGKeyCode keyCodeValue;

@end

@implementation NSNumber (AutotypeCommand)

- (CGEventFlags)eventFlagsValue {
  return (CGEventFlags)self.integerValue;
}
- (CGKeyCode)keyCodeValue {
  return (CGKeyCode)self.integerValue;
}

@end


@interface MPAutotypeParser ()

@property (strong) NSMutableArray<MPAutotypeCommand *> *mutableCommands;
@property (strong) NSMutableDictionary<NSNumber *, NSNumber *> *heldModifiers;
@property (nonatomic, copy, readwrite) NSString *error;
@property (assign) BOOL previewOnly;
@property (strong, nonatomic, readonly) NSDictionary *keyPressCommands;
@property (strong, nonatomic, readonly) NSDictionary *characterCommands;
@property (strong, nonatomic, readonly) NSDictionary *modifierCommands;

@end

@implementation MPAutotypeParser

@dynamic commands;
@dynamic keyPressCommands;
@dynamic characterCommands;
@dynamic modifierCommands;

- (NSDictionary *)keypressCommands {
  static NSDictionary *keypressCommands;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    keypressCommands = @{ kKPKAutotypeBackspace : @(kVK_Delete),
                          kKPKAutotypeBreak : @(kVK_F15),
                          kKPKAutotypeCapsLock : @(kVK_CapsLock),
                          kKPKAutotypeDelete : @(kVK_ForwardDelete),
                          kKPKAutotypeDown : @(kVK_DownArrow),
                          kKPKAutotypeEnd : @(kVK_End),
                          kKPKAutotypeEnter : @(kVK_Return),
                          kKPKAutotypeEscape : @(kVK_Escape),
                          kKPKAutotypeHelp : @(kVK_Help),
                          kKPKAutotypeHome : @(kVK_Home),
                          kKPKAutotypeInsert : @(kVK_Help),
                          kKPKAutotypeLeft : @(kVK_LeftArrow),
                          kKPKAutotypeLeftWindows : @(kVK_Command),
                          kKPKAutotypeNumlock : @(kVK_ANSI_KeypadClear),
                          kKPKAutotypePageDown : @(kVK_PageDown),
                          kKPKAutotypePageUp : @(kVK_PageUp),
                          kKPKAutotypePrintScreen : @(kVK_F13),
                          kKPKAutotypeRight : @(kVK_RightArrow),
                          kKPKAutotypeRightWindows : @(kVK_RightCommand),
                          kKPKAutotypeScrollLock : @(kVK_F14),
                          @"{APPS}" : @(kVK_ContextualMenu),
                          @"{ADD}" : @(kVK_ANSI_KeypadPlus),
                          @"{SUBTRACT}" : @(kVK_ANSI_KeypadMinus),
                          @"{MULTIPLY}" : @(kVK_ANSI_KeypadMultiply),
                          @"{DIVIDE}" : @(kVK_ANSI_KeypadDivide),
                          kKPKAutotypeSpace : @(kVK_Space),
                          kKPKAutotypeTab : @(kVK_Tab),
                          kKPKAutotypeUp : @(kVK_UpArrow),
                          kKPKAutotypeWindows : @(kVK_Command)
                          };
  });
  return keypressCommands;
}
/* Commands that are actually just one symbol to be pasted */
- (NSDictionary *)characterCommands {
  static NSDictionary *characterCommands;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    characterCommands = @{
                          kKPKAutotypePlus: @"+",
                          kKPKAutotypeCaret: @"^",
                          kKPKAutotypePercent: @"%",
                          kKPKAutotypeTilde : @"~",
                          kKPKAutotypeRoundBracketLeft : @"(",
                          kKPKAutotypeRoundBracketRight : @")",
                          kKPKAutotypeSquareBracketLeft : @"[",
                          kKPKAutotypeSquareBracketRight : @"]",
                          kKPKAutotypeCurlyBracketLeft: @"{",
                          kKPKAutotypeCurlyBracketRight: @"}",
                          @"{AT}" : @"@", @"{[}" : @"[", @"{]}" : @"]"
                          };
  });
  return characterCommands;
}

/**
 *  Mapping for modifier to CGEventFlags.
 *
 *  @return dictionary with commands as keys and CGEventFlags as wrapped values
 */
- (NSDictionary *)modifierCommands {
  static NSDictionary *modifierCommands;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    modifierCommands = @{
                         kKPKAutotypeAlt : @(kCGEventFlagMaskAlternate),
                         kKPKAutotypeControl : @(kCGEventFlagMaskControl),
                         kKPKAutotypeShift : @(kCGEventFlagMaskShift)
                         };
  });
  return modifierCommands;
}


- (instancetype)initWithContext:(MPAutotypeContext *)context {
  self = [super init];
  if(self) {
    _context = context;
  }
  return self;
}

- (NSArray<MPAutotypeCommand *> *)commands {
  if(!self.mutableCommands) {
    [self _parseCommands];
  }
  return [self.mutableCommands copy];
}

- (void)_parseCommands {
  if(!self.context.valid) {
    self.error = @"Invalid or unbalanced Auto-Type sequence.";
    return;
  }
  NSUInteger reserverd = MAX(1,self.context.normalizedCommand.length / 4);
  self.mutableCommands = [[NSMutableArray alloc] initWithCapacity:reserverd];
  self.heldModifiers = [[NSMutableDictionary alloc] init];
  if(!self.previewOnly) {
    MPAutotypeParser *preview = [[MPAutotypeParser alloc] initWithContext:self.context];
    preview.previewOnly = YES;
    [preview commands];
    if(preview.error) {
      self.error = preview.error;
      return;
    }
  }
  NSString *evaluated = self.previewOnly ? self.context.encodedPreviewCommand : self.context.encodedEvaluatedCommand;
  self.error = self.context.evaluationError;
  if(self.error) return;
  NSMutableArray __block *commandRanges = [[NSMutableArray alloc] initWithCapacity:reserverd];
  NSRegularExpression *commandRegExp = [[NSRegularExpression alloc] initWithPattern:@"\\{[^\\{\\}]+\\}" options:NSRegularExpressionCaseInsensitive error:0];
  NSAssert(commandRegExp, @"RegExp is constant. Has to work all the time");
  [commandRegExp enumerateMatchesInString:evaluated options:0 range:NSMakeRange(0, evaluated.length) usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
    @autoreleasepool {
      [commandRanges addObject:[NSValue valueWithRange:result.range]];
    }
  }];
  
  /* add range at the end as terminator */
  [commandRanges addObject:[NSValue valueWithRange:NSMakeRange(evaluated.length, 0)]];
  
  NSUInteger location = 0;
  CGEventFlags modifiers = 0;
  
  for(NSValue *rangeValue in commandRanges) {
    NSRange commandRange = rangeValue.rangeValue;
    /* All non-commands will get translated into key presses if possible, otherwiese into paste commands */
    if(location < commandRange.location) {
      /* If there were modifiers we need to use the next single stroke and update the modifier command */
      if(modifiers) {
        NSRange characterRange = [evaluated rangeOfComposedCharacterSequenceAtIndex:location];
        NSString *modifiedKey = [evaluated substringWithRange:characterRange];
        MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifierMask:modifiers | [self _heldModifierMask] character:modifiedKey];
        if(press) {
          [self.mutableCommands addObject:press];
        }
        modifiers = 0;
        location = NSMaxRange(characterRange);
      }
      NSRange textRange = NSMakeRange(location, commandRange.location - location);
      if(textRange.length > 0) {
        NSString *textValue = [evaluated substringWithRange:textRange];
        [self _appendTextCommandWithContent:textValue];
      }
    }
    /* Test for modifer Key */
    NSString *commandString = [evaluated substringWithRange:commandRange];
    /* append commands for non-modifer keys */
    if(![self _updateModifierMask:&modifiers forCommand:commandString]) {
      [self _appendCommandForString:commandString activeModifer:modifiers];
      modifiers = 0; // Reset the modifers;
    }
    location = commandRange.location + commandRange.length;
  }
  if(self.error) [self.mutableCommands removeAllObjects];
}

- (CGEventFlags)_heldModifierMask {
  CGEventFlags mask = 0;
  for(NSNumber *modifier in self.heldModifiers.allValues) mask |= modifier.unsignedLongLongValue;
  return mask;
}

- (NSNumber *)_keyCodeForVirtualKey:(NSInteger)value extended:(BOOL)extended {
  if(value >= 0x70 && value <= 0x82) return @(kMPFunctionKeyCodes[value - 0x70]);
  if(value == 0x83) return @(kVK_F20);
  if(value >= 0x60 && value <= 0x69) return @(kMPNumpadKeyCodes[value - 0x60]);
  if((value >= 'A' && value <= 'Z') || (value >= '0' && value <= '9')) {
    NSString *character = [NSString stringWithFormat:@"%c", (int)value].lowercaseString;
    MPModifiedKey key = [MPKeyMapper modifiedKeyForCharacter:character];
    return key.keyCode == kMPUnknownKeyCode ? nil : @(key.keyCode);
  }
  NSDictionary *keys = @{@8: @(kVK_Delete), @9: @(kVK_Tab), @12: @(kVK_ANSI_KeypadClear),
                         @13: @(extended ? kVK_ANSI_KeypadEnter : kVK_Return),
                         @16: @(kVK_Shift), @17: @(kVK_Control), @18: @(kVK_Option),
                         @19: @(kVK_F15), @20: @(kVK_CapsLock), @27: @(kVK_Escape),
                         @32: @(kVK_Space), @33: @(kVK_PageUp), @34: @(kVK_PageDown),
                         @35: @(kVK_End), @36: @(kVK_Home), @37: @(kVK_LeftArrow),
                         @38: @(kVK_UpArrow), @39: @(kVK_RightArrow), @40: @(kVK_DownArrow),
                         @44: @(kVK_F13), @45: @(kVK_Help), @46: @(kVK_ForwardDelete),
                         @47: @(kVK_Help), @91: @(kVK_Command), @92: @(kVK_RightCommand),
                         @93: @(kVK_ContextualMenu), @106: @(kVK_ANSI_KeypadMultiply),
                         @107: @(kVK_ANSI_KeypadPlus), @108: @(kVK_ANSI_KeypadEquals),
                         @109: @(kVK_ANSI_KeypadMinus), @110: @(kVK_ANSI_KeypadDecimal),
                         @111: @(kVK_ANSI_KeypadDivide), @144: @(kVK_ANSI_KeypadClear), @145: @(kVK_F14),
                         @160: @(kVK_Shift), @161: @(kVK_RightShift), @162: @(kVK_Control),
                         @163: @(kVK_RightControl), @164: @(kVK_Option), @165: @(kVK_RightOption),
                         @173: @(kVK_Mute), @174: @(kVK_VolumeDown), @175: @(kVK_VolumeUp),
                         @186: @(kVK_ANSI_Semicolon), @187: @(kVK_ANSI_Equal), @188: @(kVK_ANSI_Comma),
                         @189: @(kVK_ANSI_Minus), @190: @(kVK_ANSI_Period), @191: @(kVK_ANSI_Slash),
                         @192: @(kVK_ANSI_Grave), @219: @(kVK_ANSI_LeftBracket), @220: @(kVK_ANSI_Backslash),
                         @221: @(kVK_ANSI_RightBracket), @222: @(kVK_ANSI_Quote), @226: @(kVK_ISO_Section)};
  return keys[@(value)];
}

- (BOOL)_updateModifierMask:(CGEventFlags *)mask forCommand:(NSString *)commandString {
  NSAssert(mask != NULL, @"Input pointer missing!");
  if(mask == NULL) {
    return NO;
  }
  
  NSNumber *flagNumber = self.modifierCommands[commandString.uppercaseString];
  if(!flagNumber) {
    return NO; // No modifier key, just leave
  }
  CGEventFlags flags = flagNumber.eventFlagsValue;
  BOOL useCommandForControl = [NSUserDefaults.standardUserDefaults boolForKey:kMPSettingsKeySendCommandForControlKey];
  if(useCommandForControl && flags == kCGEventFlagMaskControl) {
    flags = kCGEventFlagMaskCommand;
  }
  *mask |= flags;
  return YES;
}

- (void)_appendCommandForString:(NSString *)commandString activeModifer:(CGEventFlags)flags {
  if(!commandString || !commandString.length) {
    return;
  }
  /* Simple Special Press */
  NSString *uppercaseCommand = commandString.uppercaseString;
  flags |= [self _heldModifierMask];
  NSRegularExpression *virtualKey = [NSRegularExpression regularExpressionWithPattern:@"^\\{VKEY(?:-(EX|NX))? ([0-9]+)(?: ([ENDU]+))?\\}$" options:NSRegularExpressionCaseInsensitive error:NULL];
  NSTextCheckingResult *virtualMatch = [virtualKey firstMatchInString:commandString options:0 range:NSMakeRange(0, commandString.length)];
  if(virtualMatch) {
    NSInteger value = [[commandString substringWithRange:[virtualMatch rangeAtIndex:2]] integerValue];
    NSString *options = [virtualMatch rangeAtIndex:3].location == NSNotFound ? @"" : [[commandString substringWithRange:[virtualMatch rangeAtIndex:3]] uppercaseString];
    NSString *extension = [virtualMatch rangeAtIndex:1].location == NSNotFound ? @"" : [[commandString substringWithRange:[virtualMatch rangeAtIndex:1]] uppercaseString];
    BOOL extended = [options containsString:@"E"] || [extension isEqualToString:@"EX"];
    BOOL down = [options containsString:@"D"];
    BOOL up = [options containsString:@"U"];
    NSNumber *code = [self _keyCodeForVirtualKey:value extended:extended];
    if(!code || (down && up) || (extended && ([options containsString:@"N"] || [extension isEqualToString:@"NX"]))) {
      self.error = @"Unsupported virtual key or conflicting VKEY flags.";
      return;
    }
    NSDictionary *modifierFlags = @{@16: @(kCGEventFlagMaskShift), @160: @(kCGEventFlagMaskShift), @161: @(kCGEventFlagMaskShift),
                                    @17: @(kCGEventFlagMaskControl), @162: @(kCGEventFlagMaskControl), @163: @(kCGEventFlagMaskControl),
                                    @18: @(kCGEventFlagMaskAlternate), @164: @(kCGEventFlagMaskAlternate), @165: @(kCGEventFlagMaskAlternate),
                                    @91: @(kCGEventFlagMaskCommand), @92: @(kCGEventFlagMaskCommand)};
    NSNumber *modifier = modifierFlags[@(value)];
    if(modifier && down) self.heldModifiers[@(value)] = modifier;
    if(modifier && up) [self.heldModifiers removeObjectForKey:@(value)];
    MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey((flags & ~modifier.unsignedLongLongValue) | [self _heldModifierMask], code.keyCodeValue)];
    press.keyDownOnly = down;
    press.keyUpOnly = up;
    [self.mutableCommands addObject:press];
    return;
  }
  NSRegularExpression *beep = [NSRegularExpression regularExpressionWithPattern:@"^\\{BEEP ([0-9]+) ([0-9]+)\\}$" options:NSRegularExpressionCaseInsensitive error:NULL];
  NSTextCheckingResult *beepMatch = [beep firstMatchInString:commandString options:0 range:NSMakeRange(0, commandString.length)];
  if(beepMatch) {
    NSUInteger frequency = [[commandString substringWithRange:[beepMatch rangeAtIndex:1]] integerValue];
    NSUInteger duration = [[commandString substringWithRange:[beepMatch rangeAtIndex:2]] integerValue];
    MPAutotypeAction *action = [[MPAutotypeAction alloc] initWithFrequency:frequency duration:duration];
    if(action.isValid) [self.mutableCommands addObject:action];
    else self.error = @"BEEP requires a frequency of 37–32767 Hz and a duration of 0–60000 ms.";
    return;
  }
  if([uppercaseCommand hasPrefix:@"{APPACTIVATE-B64 "]) {
    NSString *base64 = [commandString substringWithRange:NSMakeRange(17, commandString.length - 18)];
    NSString *title = [[NSString alloc] initWithData:[[NSData alloc] initWithBase64EncodedString:base64 options:0] encoding:NSUTF8StringEncoding];
    if(title.length) [self.mutableCommands addObject:[[MPAutotypeAction alloc] initWithWindowTitle:title]];
    else self.error = @"APPACTIVATE requires a window title.";
    return;
  }
  if([uppercaseCommand hasPrefix:@"{VKEY"] || [uppercaseCommand hasPrefix:@"{BEEP"] || [uppercaseCommand hasPrefix:@"{APPACTIVATE"]) {
    self.error = @"Invalid Auto-Type command parameters.";
    return;
  }
  NSNumber *keyCodeNumber = self.keypressCommands[uppercaseCommand];
  if(nil != keyCodeNumber) {
    MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(flags, keyCodeNumber.keyCodeValue)];
    if(press) {
      [self.mutableCommands addObject:press];
    }
    return; // Done
  }
  /* {PLUS}, {TILDE}, {PERCENT}, {+}, etc */
  NSString *character = self.characterCommands[uppercaseCommand];
  if(character) {
    MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifierMask:flags character:character];
    if(press) {
      [self.mutableCommands addObject:press];
    }
    return; // Done
  }
  NSString *literal = [commandString substringWithRange:NSMakeRange(1, commandString.length - 2)];
  if(literal.composedCharacterLength == 1) {
    MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifierMask:flags character:literal];
    if(press) [self.mutableCommands addObject:press];
    return;
  }
  
  /* F1-16 */
  static NSRegularExpression *functionKeyRegExp;
  static NSRegularExpression *numpadKeyRegExp;
  static NSRegularExpression *delayRegExp;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *delayPattern = @"^\\{(DELAY)([ =])([0-9]+)\\}$";
    functionKeyRegExp = [[NSRegularExpression alloc] initWithPattern:kKPKAutotypeFunctionMaskRegularExpression options:NSRegularExpressionCaseInsensitive error:0];
    numpadKeyRegExp = [[NSRegularExpression alloc] initWithPattern:kKPKAutotypeKeypaddNumberMaskRegularExpression options:NSRegularExpressionCaseInsensitive error:0];
    delayRegExp = [[NSRegularExpression alloc] initWithPattern:delayPattern options:NSRegularExpressionCaseInsensitive error:0];
  });
  NSTextCheckingResult *functionResult = [functionKeyRegExp firstMatchInString:commandString options:0 range:NSMakeRange(0, commandString.length)];
  if(functionResult && functionResult.numberOfRanges == 2) {
    NSString *numberString = [commandString substringWithRange:[functionResult rangeAtIndex:1]];
    NSScanner *numberScanner = [[NSScanner alloc] initWithString:numberString];
    NSInteger functionNumber = 0;
    if([numberScanner scanInteger:&functionNumber] && functionNumber >= 1 && functionNumber <= 19) {
      MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(flags, kMPFunctionKeyCodes[functionNumber-1])];
      if(press) {
        [self.mutableCommands addObject:press];
      }
      return; // Done
    }
  }
  
  /* Numpad0-9 */
  NSTextCheckingResult *numpadResult = [numpadKeyRegExp firstMatchInString:commandString options:0 range:NSMakeRange(0, commandString.length)];
  if(numpadResult && numpadResult.numberOfRanges == 2) {
    NSString *numberString = [commandString substringWithRange:[numpadResult rangeAtIndex:1]];
    NSScanner *numberScanner = [[NSScanner alloc] initWithString:numberString];
    NSInteger numpadNumber = 0;
    if([numberScanner scanInteger:&numpadNumber] && numpadNumber >= 0 && numpadNumber <= 9) {
      MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(flags, kMPNumpadKeyCodes[numpadNumber])];
      if(press) {
        [self.mutableCommands addObject:press];
      }
      return; // Done
    }
  }
  
  /* Clearfield */
  if([kKPKAutotypeClearField isEqualToString:uppercaseCommand]) {
    [self.mutableCommands addObject:[[MPAutotypeClear alloc] init]];
    return; // Done
  }
  /* Delay */
  NSTextCheckingResult *result = [delayRegExp firstMatchInString:commandString options:0 range:NSMakeRange(0, commandString.length)];
  if(result && (result.numberOfRanges == 4)) {
    NSString *uppercaseCommand = [[commandString substringWithRange:[result rangeAtIndex:1]] uppercaseString];
    NSString *assignOrNot = [commandString substringWithRange:[result rangeAtIndex:2]];
    NSString *valueString = [commandString substringWithRange:[result rangeAtIndex:3]];
    NSScanner *numberScanner = [[NSScanner alloc] initWithString:valueString];
    NSInteger value;
    if([numberScanner scanInteger:&value]) {
      if([kKPKAutotypeDelay isEqualToString:uppercaseCommand]) {
        if([assignOrNot isEqualToString:@"="]) {
          [self.mutableCommands addObject:[[MPAutotypeDelay alloc] initWithGlobalDelay:value]];
        }
        else {
          [self.mutableCommands addObject:[[MPAutotypeDelay alloc] initWithDelay:value]];
        }
        return; // Done
      }
    }
    else {
      NSLog(@"Unable to parse value part in command:%@", commandString);
    }
  }
  else {
    if([uppercaseCommand hasPrefix:@"{DELAY"]) {
      self.error = @"Invalid DELAY command parameters.";
      return;
    }
    /* Fallback */
    [self _appendTextCommandWithContent:commandString];
  }
}

- (void)_appendTextCommandWithContent:(NSString *)content {
  if(content.length == 0) {
    return;
  }
  BOOL obfuscate = self.context.entry.autotype.obfuscateDataTransfer;
  CGEventFlags heldFlags = [self _heldModifierMask];
  if(heldFlags) {
    for(NSString *character in content.composedCharacters) {
      MPAutotypeKeyPress *press = [[MPAutotypeKeyPress alloc] initWithModifierMask:heldFlags character:character];
      if(press) [self.mutableCommands addObject:press];
    }
    return;
  }
  if(obfuscate) {
    @autoreleasepool {
      /*
       * obfuscate entered data using Two-Channel Auto-Type Obfuscation
       * refer to KeePass documentation for more information
       * http://keepass.info/help/v2/autotype_obfuscation.html
       */
      
      NSMutableString *paste = [[NSMutableString alloc] initWithString:@""];
      //NSMutableArray<NSValue *> *typeKeys = [[NSMutableArray alloc] init];
      NSMutableArray<MPAutotypeCommand *> *typeCommands = [[NSMutableArray alloc] init];
      
      /*
       * seed the random number generator using the first 4 bytes of the string's SHA1
       * this ensures that you get the same string split every time for a given string
       */
      NSData *data = [content dataUsingEncoding:NSUTF8StringEncoding];
      uint8_t digest[CC_SHA1_DIGEST_LENGTH];
      CC_SHA1(data.bytes, (unsigned int)data.length, digest);
      srandom(*((unsigned int*)digest));
      
      for(NSString *key in content.composedCharacters) {
        NSUInteger part = random() % 2;
        if (part == 0) {
          [paste appendString:key];
          [typeCommands addObject:[[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(0, kVK_RightArrow)]];
        }
        else {
          [typeCommands addObject:[[MPAutotypeKeyPress alloc] initWithModifierMask:0 character:key]];
        }
      }
      
      /* move to the end of the content */
      for (NSUInteger i = typeCommands.count; i < content.composedCharacterLength; i++) {
        [typeCommands addObject:[[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(0, kVK_RightArrow)]];
      }
      
      /* add paste command */
      MPAutotypePaste *pasteCommand = [[MPAutotypePaste alloc] initWithString:paste];
      [self.mutableCommands addObject:pasteCommand];
      
      /* add keypress commands */
      if(typeCommands.count > 0) {
        for(NSUInteger i = 0; i < paste.composedCharacterLength; i++) {
          MPAutotypeKeyPress *pressLeftArrowCommand = [[MPAutotypeKeyPress alloc] initWithModifiedKey:MPMakeModifiedKey(0, kVK_LeftArrow)];
          if(pressLeftArrowCommand) {
            [self.mutableCommands addObject:pressLeftArrowCommand];
          }
        }
        [self.mutableCommands addObjectsFromArray:typeCommands];
      }
    }
  }
  else {
    for(NSString *character in content.composedCharacters) {
      MPAutotypeKeyPress *keyPress = [[MPAutotypeKeyPress alloc] initWithModifierMask:0 character:character];
      if(keyPress) {
        [self.mutableCommands addObject:keyPress];
      }
    }
  }
}

@end

