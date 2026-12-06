#import "MPAutotypeAction.h"
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <math.h>

@interface MPAutotypeAction ()
@property (readwrite) pid_t activatedPID;
@property (readwrite) BOOL succeeded;
@end

@implementation MPAutotypeAction

- (instancetype)initWithWindowTitle:(NSString *)title {
  self = [super init];
  if(self) _windowTitle = [title copy];
  return self;
}

- (instancetype)initWithFrequency:(NSUInteger)frequency duration:(NSUInteger)duration {
  self = [super init];
  if(self) {
    _frequency = frequency;
    _duration = duration;
  }
  return self;
}

- (BOOL)isValid {
  return self.windowTitle.length > 0 || (self.frequency >= 37 && self.frequency <= 32767 && self.duration <= 60000);
}

- (void)execute {
  self.succeeded = NO;
  if(!self.isValid) return;
  if(self.windowTitle) {
    for(NSRunningApplication *application in NSWorkspace.sharedWorkspace.runningApplications) {
      AXUIElementRef app = AXUIElementCreateApplication(application.processIdentifier);
      CFTypeRef windows = NULL;
      if(AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &windows) == kAXErrorSuccess) {
        for(id object in (__bridge NSArray *)windows) {
          AXUIElementRef window = (__bridge AXUIElementRef)object;
          CFTypeRef title = NULL;
          if(AXUIElementCopyAttributeValue(window, kAXTitleAttribute, &title) == kAXErrorSuccess) {
            BOOL matches = [(__bridge NSString *)title compare:self.windowTitle options:NSCaseInsensitiveSearch] == NSOrderedSame;
            CFRelease(title);
            if(matches) {
              AXError raised = AXUIElementPerformAction(window, kAXRaiseAction);
              AXUIElementSetAttributeValue(window, kAXMainAttribute, kCFBooleanTrue);
              BOOL activated = [application activateWithOptions:NSApplicationActivateIgnoringOtherApps];
              for(NSUInteger attempt = 0; activated && attempt < 100; attempt++) {
                if(NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier == application.processIdentifier) {
                  self.activatedPID = application.processIdentifier;
                  self.succeeded = raised == kAXErrorSuccess;
                  break;
                }
                usleep(10000);
              }
              break;
            }
          }
        }
        CFRelease(windows);
      }
      CFRelease(app);
      if(self.activatedPID) return;
    }
    return;
  }
  uint32_t sampleCount = (uint32_t)(44100 * self.duration / 1000);
  uint32_t dataSize = sampleCount * 2;
  uint32_t header[] = {CFSwapInt32HostToLittle(36 + dataSize), CFSwapInt32HostToLittle(16)};
  NSMutableData *wave = [[NSMutableData alloc] init];
  [wave appendBytes:"RIFF" length:4];
  [wave appendBytes:&header[0] length:4];
  [wave appendBytes:"WAVEfmt " length:8];
  [wave appendBytes:&header[1] length:4];
  uint16_t format[] = {CFSwapInt16HostToLittle(1), CFSwapInt16HostToLittle(1)};
  [wave appendBytes:format length:4];
  uint32_t rates[] = {CFSwapInt32HostToLittle(44100), CFSwapInt32HostToLittle(88200)};
  [wave appendBytes:rates length:8];
  uint16_t alignment[] = {CFSwapInt16HostToLittle(2), CFSwapInt16HostToLittle(16)};
  [wave appendBytes:alignment length:4];
  [wave appendBytes:"data" length:4];
  uint32_t littleSize = CFSwapInt32HostToLittle(dataSize);
  [wave appendBytes:&littleSize length:4];
  for(uint32_t sample = 0; sample < sampleCount; sample++) {
    int16_t amplitude = (int16_t)(8192 * sin(2 * M_PI * self.frequency * sample / 44100.0));
    uint16_t littleSample = CFSwapInt16HostToLittle((uint16_t)amplitude);
    [wave appendBytes:&littleSample length:2];
  }
  NSSound *sound = [[NSSound alloc] initWithData:wave];
  self.succeeded = [sound play];
  usleep((useconds_t)(self.duration * 1000));
}

@end
