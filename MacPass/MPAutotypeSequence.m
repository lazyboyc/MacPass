#import "MPAutotypeSequence.h"
#import "NSString+MPPasswordCreation.h"
#import "NSString+MPComposedCharacterAdditions.h"
#import <Cocoa/Cocoa.h>
#import <KeePassKit/KeePassKit.h>

static NSRange MPAutotypeTokenRange(NSString *sequence, NSUInteger start) {
  NSUInteger depth = 0;
  for(NSUInteger index = start; index < sequence.length; index++) {
    unichar character = [sequence characterAtIndex:index];
    if(character == '{') {
      if(index + 2 < sequence.length) {
        NSString *escape = [sequence substringWithRange:NSMakeRange(index, 3)];
        if([escape isEqualToString:@"{{}"] || [escape isEqualToString:@"{}}"] ) {
          if(index == start) {
            return NSMakeRange(start, 3);
          }
          index += 2;
          continue;
        }
      }
      depth++;
    }
    else if(character == '}' && --depth == 0) {
      return NSMakeRange(start, index - start + 1);
    }
  }
  return NSMakeRange(NSNotFound, 0);
}

static NSString *MPAutotypeEncode(NSString *text) {
  NSMutableString *encoded = [[NSMutableString alloc] init];
  NSDictionary *escapes = @{@"{": @"{LEFTBRACE}", @"}": @"{RIGHTBRACE}",
                            @"+": @"{PLUS}", @"^": @"{CARET}", @"%": @"{PERCENT}",
                            @"~": @"{TILDE}", @"(": @"{LEFTPAREN}", @")": @"{RIGHTPAREN}"};
  for(NSUInteger index = 0; index < text.length; index++) {
    NSString *character = [text substringWithRange:NSMakeRange(index, 1)];
    [encoded appendString:escapes[character] ?: character];
  }
  return encoded;
}

static NSDictionary<NSString *, NSString *> *MPAutotypePasswordSets(void) {
  static NSDictionary *sets;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *lower = @"abcdefghijklmnopqrstuvwxyz";
    NSString *upper = lower.uppercaseString;
    NSString *digits = @"0123456789";
    NSString *letters = [upper stringByAppendingString:lower];
    NSString *special = @"!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~";
    NSMutableString *latin = [[NSMutableString alloc] init];
    for(unichar character = 0xA1; character <= 0xFF; character++) {
      if(character != 0xAD) [latin appendFormat:@"%C", character];
    }
    sets = @{@"a": [lower stringByAppendingString:digits], @"A": [letters stringByAppendingString:digits],
             @"U": [upper stringByAppendingString:digits], @"d": digits,
             @"h": [digits stringByAppendingString:@"abcdef"], @"H": [digits stringByAppendingString:@"ABCDEF"],
             @"l": lower, @"L": letters, @"u": upper,
             @"v": @"aeiou", @"V": [@"AEIOU" stringByAppendingString:@"aeiou"], @"Z": @"AEIOU",
             @"c": @"bcdfghjklmnpqrstvwxyz", @"C": @"BCDFGHJKLMNPQRSTVWXYZbcdfghjklmnpqrstvwxyz", @"z": @"BCDFGHJKLMNPQRSTVWXYZ",
             @"p": @",.;:", @"b": @"()[]{}<>", @"s": special,
             @"S": [[letters stringByAppendingString:digits] stringByAppendingString:special], @"x": latin};
  });
  return sets;
}

@interface MPAutotypeSequence ()
@property (strong) KPKEntry *entry;
@property (assign) BOOL preview;
@property (copy) NSString *originalPassword;
@property (copy) NSString *generatedPassword;
@property (strong) NSDate *date;
@property (strong) NSMutableDictionary<NSString *, NSString *> *values;
@property (strong) NSPasteboard *pasteboard;
@property (nonatomic, readwrite, copy) NSString *error;
@end

@implementation MPAutotypeSequence

+ (NSString *)normalize:(NSString *)sequence {
  if(sequence.length == 0) {
    return nil;
  }
  NSDictionary *modifiers = @{@"+": @"{SHIFT}", @"^": @"{CONTROL}", @"%": @"{ALT}", @"~": @"{ENTER}"};
  NSDictionary *aliases = @{@"{BS}": @"{BACKSPACE}", @"{BKSP}": @"{BACKSPACE}",
                           @"{DEL}": @"{DELETE}", @"{INS}": @"{INSERT}",
                           @"{{}": @"{LEFTBRACE}", @"{}}": @"{RIGHTBRACE}",
                           @"{+}": @"{PLUS}", @"{^}": @"{CARET}", @"{%}": @"{PERCENT}",
                           @"{~}": @"{TILDE}", @"{(}": @"{LEFTPAREN}", @"{)}": @"{RIGHTPAREN}"};
  NSRegularExpression *repeat = [NSRegularExpression regularExpressionWithPattern:@"^\\{([^{} :]+) ([0-9]+)\\}$" options:0 error:NULL];
  NSSet *arguments = [NSSet setWithArray:@[@"DELAY", @"VKEY", @"VKEY-EX", @"VKEY-NX", @"APPACTIVATE", @"BEEP"]];
  NSMutableString *result = [[NSMutableString alloc] init];
  for(NSUInteger index = 0; index < sequence.length;) {
    NSString *character = [sequence substringWithRange:NSMakeRange(index, 1)];
    if([character isEqualToString:@"{"]) {
      NSRange range = MPAutotypeTokenRange(sequence, index);
      if(range.location == NSNotFound) {
        return nil;
      }
      NSString *token = [sequence substringWithRange:range];
      NSTextCheckingResult *match = [repeat firstMatchInString:token options:0 range:NSMakeRange(0, token.length)];
      NSString *name = match ? [token substringWithRange:[match rangeAtIndex:1]] : nil;
      if(match && ![arguments containsObject:name.uppercaseString]) {
        NSUInteger count = [[token substringWithRange:[match rangeAtIndex:2]] integerValue];
        if(count > 10000 || result.length + count * (name.length + 2) > 1000000) {
          return nil;
        }
        NSString *single = [NSString stringWithFormat:@"{%@}", name];
        for(NSUInteger repetition = 0; repetition < count; repetition++) {
          [result appendString:aliases[single.uppercaseString] ?: single];
        }
      }
      else {
        [result appendString:aliases[token.uppercaseString] ?: token];
      }
      index = NSMaxRange(range);
    }
    else if([character isEqualToString:@"}"]) {
      return nil;
    }
    else if([character isEqualToString:@"%"] && index + 1 < sequence.length) {
      NSRegularExpression *environment = [NSRegularExpression regularExpressionWithPattern:@"^%([A-Za-z_][A-Za-z0-9_]*)%" options:0 error:NULL];
      NSString *remaining = [sequence substringFromIndex:index];
      NSTextCheckingResult *match = [environment firstMatchInString:remaining options:0 range:NSMakeRange(0, remaining.length)];
      if(match) {
        [result appendFormat:@"{ENV:%@}", [remaining substringWithRange:[match rangeAtIndex:1]]];
        index += match.range.length;
      }
      else {
        [result appendString:modifiers[character]];
        index++;
      }
    }
    else {
      [result appendString:modifiers[character] ?: character];
      index++;
    }
  }
  return result;
}

- (instancetype)initWithEntry:(KPKEntry *)entry preview:(BOOL)preview {
  self = [super init];
  if(self) {
    _entry = entry;
    _preview = preview;
    _originalPassword = [entry.password copy];
    _date = NSDate.date;
    _values = [[NSMutableDictionary alloc] init];
    _pasteboard = NSPasteboard.generalPasteboard;
  }
  return self;
}

- (NSString *)evaluate:(NSString *)sequence encode:(BOOL)encode {
  return [self _evaluate:sequence encode:encode depth:0];
}

- (NSString *)_evaluate:(NSString *)sequence encode:(BOOL)encode depth:(NSUInteger)depth {
  if(depth > 10 || sequence.length > 1000000) {
    self.error = @"Auto-Type placeholder expansion limit exceeded.";
    return @"";
  }
  NSMutableString *result = [[NSMutableString alloc] init];
  for(NSUInteger index = 0; index < sequence.length;) {
    if([sequence characterAtIndex:index] != '{') {
      if([sequence characterAtIndex:index] == '%') {
        NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:@"^%([A-Za-z_][A-Za-z0-9_]*)%" options:0 error:NULL];
        NSString *remaining = [sequence substringFromIndex:index];
        NSTextCheckingResult *match = [expression firstMatchInString:remaining options:0 range:NSMakeRange(0, remaining.length)];
        NSString *name = match ? [remaining substringWithRange:[match rangeAtIndex:1]] : nil;
        NSString *value = name ? NSProcessInfo.processInfo.environment[name] : nil;
        if(value) {
          [result appendString:encode ? MPAutotypeEncode(value) : value];
          index += match.range.length;
          continue;
        }
      }
      [result appendString:[sequence substringWithRange:NSMakeRange(index++, 1)]];
      continue;
    }
    NSRange range = MPAutotypeTokenRange(sequence, index);
    if(range.location == NSNotFound) {
      [result appendString:[sequence substringFromIndex:index]];
      break;
    }
    NSString *token = [sequence substringWithRange:range];
    NSString *body = [token substringWithRange:NSMakeRange(1, token.length - 2)];
    NSString *upper = body.uppercaseString;
    if([upper hasPrefix:@"APPACTIVATE "]) {
      NSString *title = [self _evaluate:[body substringFromIndex:12] encode:NO depth:depth + 1];
      NSString *base64 = [[title dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
      [result appendFormat:encode ? @"{APPACTIVATE-B64 %@}" : @"{APPACTIVATE %@}", encode ? base64 : title];
    }
    else if([upper hasPrefix:@"T-CONV:"] || [upper hasPrefix:@"T-REPLACE-RX:"]) {
      NSArray *parameters = [self _parameters:body];
      NSUInteger expected = [upper hasPrefix:@"T-CONV:"] ? 2 : 3;
      if(parameters.count != expected) {
        self.error = @"Invalid Auto-Type text transformation parameters.";
        return @"";
      }
      NSMutableArray *compiled = [[NSMutableArray alloc] init];
      for(NSString *parameter in parameters) {
        [compiled addObject:[self _evaluate:parameter encode:NO depth:depth + 1]];
      }
      NSString *text = compiled[0];
      NSString *type = [compiled[1] uppercaseString];
      if(expected == 3) {
        NSError *error;
        NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:compiled[1] options:0 error:&error];
        if(!expression) {
          self.error = @"Invalid Auto-Type regular expression.";
          return @"";
        }
        text = [expression stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:compiled[2]];
      }
      else if([@[@"U", @"UPPER"] containsObject:type]) text = text.uppercaseString;
      else if([@[@"L", @"LOWER"] containsObject:type]) text = text.lowercaseString;
      else if([type isEqualToString:@"BASE64"]) text = [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
      else if([type isEqualToString:@"HEX"]) {
        NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
        NSMutableString *hex = [[NSMutableString alloc] init];
        const unsigned char *bytes = data.bytes;
        for(NSUInteger offset = 0; offset < data.length; offset++) [hex appendFormat:@"%02X", bytes[offset]];
        text = hex;
      }
      else if([type isEqualToString:@"URI"]) text = [text stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"]];
      else if([type isEqualToString:@"URI-DEC"]) text = text.stringByRemovingPercentEncoding ?: text;
      else if(![type isEqualToString:@"RAW"]) {
        self.error = @"Unknown Auto-Type text conversion type.";
        return @"";
      }
      if(expected == 2 && [type isEqualToString:@"RAW"] && encode) {
        [result appendString:[MPAutotypeSequence normalize:text] ?: @""];
      }
      else [result appendString:encode ? MPAutotypeEncode(text) : text];
    }
    else if([upper hasPrefix:@"CLIPBOARD-SET:"]) {
      NSArray *parameters = [self _parameters:body];
      NSString *payload = parameters.count == 1 ? parameters[0] : [body substringFromIndex:14];
      NSString *text = [self _evaluate:payload encode:NO depth:depth + 1];
      if(self.error) return @"";
      if(!self.preview && !self.values[token]) {
        [self.pasteboard clearContents];
        [self.pasteboard setString:text forType:NSPasteboardTypeString];
        self.values[token] = @"";
      }
    }
    else if([upper hasPrefix:@"C:"]) {
    }
    else {
      NSString *value = [self _valueForToken:token body:body depth:depth];
      BOOL downArrows = [upper hasPrefix:@"PICKCHARS:"] && [upper rangeOfString:@"CONV\\s*=\\s*D(?:\\s*,|\\s*$)" options:NSRegularExpressionSearch].location != NSNotFound;
      if(value) [result appendString:encode && !downArrows ? MPAutotypeEncode(value) : value];
      else [result appendString:token];
    }
    index = NSMaxRange(range);
  }
  return result;
}

- (NSArray<NSString *> *)_parameters:(NSString *)body {
  NSRange colon = [body rangeOfString:@":"];
  if(colon.location == NSNotFound || NSMaxRange(colon) >= body.length) return nil;
  NSString *payload = [body substringFromIndex:NSMaxRange(colon)];
  NSString *separator = [payload substringToIndex:1];
  NSArray *parts = [payload componentsSeparatedByString:separator];
  if(parts.count < 3 || [parts.firstObject length] || [parts.lastObject length]) return nil;
  return [parts subarrayWithRange:NSMakeRange(1, parts.count - 2)];
}

- (NSString *)_passwordPattern:(NSString *)pattern validateOnly:(BOOL)validateOnly {
  NSMutableString *password = [[NSMutableString alloc] init];
  NSUInteger total = 0;
  for(NSUInteger index = 0; index < pattern.length;) {
    NSString *character = [pattern substringWithRange:NSMakeRange(index++, 1)];
    NSString *alphabet;
    if([character isEqualToString:@"\\"]) {
      if(index == pattern.length) {
        self.error = @"Incomplete NEWPASSWORD pattern escape.";
        return nil;
      }
      alphabet = [pattern substringWithRange:NSMakeRange(index++, 1)];
    }
    else if([character isEqualToString:@"["]) {
      NSMutableOrderedSet *custom = [[NSMutableOrderedSet alloc] init];
      BOOL removing = NO;
      BOOL closed = NO;
      while(index < pattern.length) {
        NSString *part = [pattern substringWithRange:NSMakeRange(index++, 1)];
        if([part isEqualToString:@"]"]) { closed = YES; break; }
        if([part isEqualToString:@"^"]) { removing = YES; continue; }
        NSString *characters;
        if([part isEqualToString:@"\\"] && index < pattern.length) characters = [pattern substringWithRange:NSMakeRange(index++, 1)];
        else characters = MPAutotypePasswordSets()[part];
        if(!characters) break;
        for(NSUInteger offset = 0; offset < characters.length; offset++) {
          NSString *item = [characters substringWithRange:NSMakeRange(offset, 1)];
          if(removing) [custom removeObject:item];
          else [custom addObject:item];
        }
      }
      if(closed) alphabet = [custom.array componentsJoinedByString:@""];
    }
    else alphabet = MPAutotypePasswordSets()[character];
    if(!alphabet.length) {
      self.error = @"Invalid or empty NEWPASSWORD pattern character set.";
      return nil;
    }
    NSUInteger count = 1;
    if(index < pattern.length && [pattern characterAtIndex:index] == '{') {
      NSRange closing = [pattern rangeOfString:@"}" options:0 range:NSMakeRange(index, pattern.length - index)];
      if(closing.location == NSNotFound) {
        self.error = @"Unclosed NEWPASSWORD pattern repetition.";
        return nil;
      }
      NSString *number = [pattern substringWithRange:NSMakeRange(index + 1, closing.location - index - 1)];
      NSScanner *scanner = [NSScanner scannerWithString:number];
      unsigned long long value;
      if(![scanner scanUnsignedLongLong:&value] || !scanner.isAtEnd || value > 10000) {
        self.error = @"Invalid NEWPASSWORD pattern repetition.";
        return nil;
      }
      count = (NSUInteger)value;
      index = NSMaxRange(closing);
    }
    total += count;
    if(total > 10000) {
      self.error = @"NEWPASSWORD patterns are limited to 10000 characters.";
      return nil;
    }
    if(!validateOnly) [password appendString:[NSString passwordFromString:alphabet length:count]];
  }
  if(total == 0) self.error = @"NEWPASSWORD pattern must generate at least one character.";
  return self.error ? nil : password;
}

- (NSString *)_valueForToken:(NSString *)token body:(NSString *)body depth:(NSUInteger)depth {
  NSString *upper = body.uppercaseString;
  if(self.values[token]) return self.values[token];
  if([upper isEqualToString:@"PASSWORD_ENC"]) {
    self.error = @"PASSWORD_ENC requires Windows DPAPI and is unavailable on macOS.";
    return @"";
  }
  if([upper hasPrefix:@"CMD:"]) {
    NSArray *parameters = [self _parameters:body];
    if(parameters.count < 1 || parameters.count > 2) {
      self.error = @"Invalid CMD parameters.";
      return @"";
    }
    NSMutableDictionary *options = [@{@"M": @"S", @"O": @"1", @"W": @"1", @"WS": @"N", @"V": @"OPEN"} mutableCopy];
    if(parameters.count == 2) {
      for(NSString *option in [parameters[1] componentsSeparatedByString:@","]) {
        if(!option.length) continue;
        NSArray *pair = [option componentsSeparatedByString:@"="];
        if(pair.count != 2 || !options[[pair[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString]) {
          self.error = @"Unknown CMD option.";
          return @"";
        }
        options[[pair[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString] = [pair[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString;
      }
    }
    if(![@[@"S", @"C"] containsObject:options[@"M"]] || ![@[@"0", @"1"] containsObject:options[@"O"]] ||
       ![@[@"0", @"1"] containsObject:options[@"W"]] || ![@[@"N", @"H", @"MIN", @"MAX"] containsObject:options[@"WS"]] ||
       ![@[@"OPEN", @"PRINT"] containsObject:options[@"V"]]) {
      self.error = @"Unsupported CMD option value. Windows verbs such as RunAs are unavailable on macOS.";
      return @"";
    }
    NSString *line = [self _evaluate:parameters[0] encode:NO depth:depth + 1];
    if(self.preview || self.error) return @"";
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/bin/sh"];
    task.arguments = @[@"-c", line];
    BOOL shell = [options[@"M"] isEqualToString:@"S"];
    NSString *path = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(path.length > 1 && [path hasPrefix:@"\""] && [path hasSuffix:@"\""]) path = [path substringWithRange:NSMakeRange(1, path.length - 2)];
    BOOL directory = NO;
    if(shell && [NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] && (directory || ![NSFileManager.defaultManager isExecutableFileAtPath:path])) {
      task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
      NSMutableArray *arguments = [[NSMutableArray alloc] init];
      if([options[@"WS"] isEqualToString:@"H"]) [arguments addObjectsFromArray:@[@"-g", @"-j"]];
      if([options[@"V"] isEqualToString:@"PRINT"]) [arguments addObject:@"-p"];
      if([options[@"W"] isEqualToString:@"1"]) [arguments addObject:@"-W"];
      [arguments addObject:path];
      task.arguments = arguments;
    }
    BOOL capture = !shell && [options[@"O"] isEqualToString:@"1"] && [options[@"W"] isEqualToString:@"1"];
    NSPipe *output = capture ? [NSPipe pipe] : nil;
    task.standardOutput = output ?: NSFileHandle.fileHandleWithNullDevice;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    NSError *error;
    if(![task launchAndReturnError:&error]) {
      self.error = @"CMD could not launch the requested process.";
      return @"";
    }
    NSString *text = @"";
    if(capture) text = [[NSString alloc] initWithData:[output.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding] ?: @"";
    if([options[@"W"] isEqualToString:@"1"]) [task waitUntilExit];
    while([text hasSuffix:@"\n"] || [text hasSuffix:@"\r"]) text = [text substringToIndex:text.length - 1];
    self.values[token] = text;
    return text;
  }
  if([upper isEqualToString:@"UUID"]) return [self.entry.uuid.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
  if([upper isEqualToString:@"APPDIR"]) return NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
  if([upper hasPrefix:@"ENV:"]) return NSProcessInfo.processInfo.environment[[body substringFromIndex:4]] ?: [NSString stringWithFormat:@"%%%@%%", [body substringFromIndex:4]];
  if([upper isEqualToString:@"CLIPBOARD"]) return self.preview ? @"•••" : ([self.pasteboard stringForType:NSPasteboardTypeString] ?: @"");
  if([upper hasPrefix:@"DT_"]) {
    BOOL utc = [upper hasPrefix:@"DT_UTC_"];
    NSString *component = [upper substringFromIndex:utc ? 7 : 3];
    NSString *format = @{@"SIMPLE": [@[@"yyyy", @"MM", @"dd", @"HH", @"mm", @"ss"] componentsJoinedByString:@""], @"YEAR": @"yyyy", @"MONTH": @"MM", @"DAY": @"dd", @"HOUR": @"HH", @"MINUTE": @"mm", @"SECOND": @"ss"}[component];
    if(!format) return nil;
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = utc ? [NSTimeZone timeZoneForSecondsFromGMT:0] : NSTimeZone.localTimeZone;
    formatter.dateFormat = format;
    return [formatter stringFromDate:self.date];
  }
  NSDictionary *browsers = @{@"EDGE": @[@"com.microsoft.edgemac"], @"FIREFOX": @[@"org.mozilla.firefox"],
                             @"GOOGLECHROME": @[@"com.google.Chrome", @"org.chromium.Chromium"],
                             @"OPERA": @[@"com.operasoftware.Opera"], @"SAFARI": @[@"com.apple.Safari"], @"INTERNETEXPLORER": @[]};
  if(browsers[upper]) {
    for(NSString *identifier in browsers[upper]) {
      NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:identifier];
      if(url) return [NSBundle bundleWithURL:url].executablePath ?: url.path;
    }
    return @"";
  }
  if([upper isEqualToString:@"NEWPASSWORD"] || [upper hasPrefix:@"NEWPASSWORD:"]) {
    NSArray *parameters = [self _parameters:body];
    if([upper hasPrefix:@"NEWPASSWORD:"] && !parameters.count) {
      self.error = @"Invalid NEWPASSWORD profile parameters.";
      return @"";
    }
    BOOL patternProfile = [parameters.firstObject isEqualToString:@"#"];
    if(patternProfile && parameters.count < 2) {
      self.error = @"NEWPASSWORD pattern profile requires a pattern.";
      return @"";
    }
    if(patternProfile && ![self _passwordPattern:parameters[1] validateOnly:YES]) return @"";
    if(self.entry.tree && !self.entry.tree.isEditable) {
      self.error = @"Cannot generate a new entry password in a read-only database.";
      return @"";
    }
    if(self.preview) return @"•••";
    if(!self.generatedPassword) {
      if(patternProfile) {
        self.generatedPassword = [self _passwordPattern:parameters[1] validateOnly:NO];
        if(parameters.count > 2 && [[parameters[2] uppercaseString] isEqualToString:@"R=1"]) self.generatedPassword = self.generatedPassword.shuffledString;
      }
      else if([parameters.firstObject isEqualToString:@"~"] && self.originalPassword.length) {
        MPPasswordCharacterFlags flags = 0;
        NSMutableString *custom = [[NSMutableString alloc] init];
        for(NSUInteger index = 0; index < self.originalPassword.length; index++) {
          unichar character = [self.originalPassword characterAtIndex:index];
          if(character >= 'a' && character <= 'z') flags |= MPPasswordCharactersLowerCase;
          else if(character >= 'A' && character <= 'Z') flags |= MPPasswordCharactersUpperCase;
          else if(character >= '0' && character <= '9') flags |= MPPasswordCharactersNumbers;
          else [custom appendFormat:@"%C", character];
        }
        self.generatedPassword = [NSString passwordWithCharactersets:flags withCustomCharacters:custom ensureOccurence:NO length:self.originalPassword.composedCharacterLength];
      }
      else self.generatedPassword = [NSString passwordWithDefaultSettings];
      [self.entry pushHistory];
      self.entry.password = self.generatedPassword;
    }
    return self.generatedPassword;
  }
  if([upper isEqualToString:@"HMACOTP"] || [upper isEqualToString:@"TIMEOTP"] || [upper isEqualToString:@"TOTP"]) {
    NSString *key = [upper isEqualToString:@"TOTP"] ? @"TIMEOTP" : upper;
    if([key isEqualToString:@"HMACOTP"] && self.entry.tree && !self.entry.tree.isEditable) {
      self.error = @"Cannot consume a counter-based OTP in a read-only database.";
      return @"";
    }
    if(!self.values[key]) self.values[key] = self.preview ? @"•••" : ([key isEqualToString:@"HMACOTP"] ? [self.entry generateHmacOTPUpdateCounter:YES] : self.entry.timeOTP) ?: @"";
    return self.values[key];
  }
  if([upper isEqualToString:@"PASSWORD"]) return self.preview ? @"•••" : [self _evaluate:self.originalPassword encode:NO depth:depth + 1];
  if([upper isEqualToString:@"DB_NAME"]) {
    id<KPKTreeDelegate> delegate = self.entry.tree.delegate;
    return [delegate respondsToSelector:@selector(tree:resolvePlaceholder:forEntry:)] ? [delegate tree:self.entry.tree resolvePlaceholder:@"{DB_NAME}" forEntry:self.entry] ?: @"" : @"";
  }
  if([upper hasPrefix:@"URL:"] || [upper hasPrefix:@"BASE:"] || [upper isEqualToString:@"BASE"]) {
    NSString *source = [self _evaluate:self.entry.url encode:NO depth:depth + 1];
    if([upper isEqualToString:@"BASE"]) return source;
    NSString *component = [[upper componentsSeparatedByString:@":"] lastObject];
    NSURLComponents *url = [NSURLComponents componentsWithString:source];
    if([component isEqualToString:@"RMVSCM"]) {
      NSRange separator = [source rangeOfString:@":"];
      NSString *value = url.scheme && separator.location != NSNotFound ? [source substringFromIndex:NSMaxRange(separator)] : source;
      return [value hasPrefix:@"//"] ? [value substringFromIndex:2] : value;
    }
    NSDictionary *parts = @{@"SCM": url.scheme ?: @"", @"HOST": url.host ?: @"", @"PORT": url.port.stringValue ?: @"",
                            @"PATH": url.percentEncodedPath ?: @"", @"QUERY": url.percentEncodedQuery ? [@"?" stringByAppendingString:url.percentEncodedQuery] : @"",
                            @"USERNAME": url.percentEncodedUser ?: @"", @"PASSWORD": url.percentEncodedPassword ?: @"",
                            @"USERINFO": url.user ? [NSString stringWithFormat:@"%@%@", url.percentEncodedUser, url.password ? [@":" stringByAppendingString:url.percentEncodedPassword] : @""] : @""};
    return parts[component];
  }
  if(self.preview && ([upper hasPrefix:@"REF:"] || [upper hasPrefix:@"PICK"])) return @"•••";
  for(KPKAttribute *attribute in self.entry.attributes) {
    BOOL custom = [body hasPrefix:@"S:"] || [body hasPrefix:@"s:"];
    BOOL matches = custom ? [[body substringFromIndex:2] isEqualToString:attribute.key] : ([self.entry.defaultAttributes containsObject:attribute] && [upper isEqualToString:attribute.key.uppercaseString]);
    if(matches) {
      if(self.preview && attribute.protect) return @"•••";
      return [self _evaluate:attribute.value encode:NO depth:depth + 1];
    }
  }
  static NSSet *libraryPlaceholders;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    libraryPlaceholders = [NSSet setWithArray:@[@"GROUP", @"GROUP_PATH", @"GROUP_NOTES", @"GROUP_SEL", @"GROUP_SEL_PATH", @"GROUP_SEL_NOTES",
                                               @"DB_PATH", @"DB_DIR", @"DB_BASENAME", @"DB_EXT", @"ENV_DIRSEP", @"ENV_PROGRAMFILES_X86"]];
  });
  id<KPKTreeDelegate> delegate = self.entry.tree.delegate;
  if(![libraryPlaceholders containsObject:upper] && ![upper hasPrefix:@"REF:"] && ![upper hasPrefix:@"PICKCHARS"] && ![upper isEqualToString:@"PICKFIELD"] &&
     ![delegate respondsToSelector:@selector(tree:resolveUnknownPlaceholdersInString:forEntry:)]) return nil;
  KPKCommandEvaluationOptions options = KPKCommandEvaluationOptionReadOnly | (self.preview ? KPKCommandEvaluationOptionSkipUserInteraction : 0);
  NSString *value = [token kpk_finalValueForEntry:self.entry options:options];
  if(![value isEqualToString:token]) {
    self.values[token] = value;
    return value;
  }
  return nil;
}

@end
