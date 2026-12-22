// Adds a Retina display that exists only in software, makes it the main one, and keeps it until it is killed:
// VirtualDisplay <width> <height>, in points. The CI Mac has none, and a pane's memory follows its pixels (#371).
// Prints "ready" once it is in use. The classes are CoreGraphics' own but not public, so they are declared here.
#import <Cocoa/Cocoa.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)rate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes;
@property unsigned hiDPI;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(readonly) unsigned displayID;
@end

static const unsigned pixelsPerPoint = 2;
static const double refreshRate = 60;
static const double millimetersPerPoint = 0.2;
// Any numbers do, as long as no real display has them.
static const unsigned vendor = 0x3456, product = 0x1234;
// How long the window server takes to know the display, and then to rearrange the screens.
static const NSTimeInterval settle = 2;

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc != 3) return 2;
    unsigned width = atoi(argv[1]), height = atoi(argv[2]);
    CGDirectDisplayID old = CGMainDisplayID();

    CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    descriptor.queue = dispatch_get_main_queue();
    descriptor.name = @"measure";
    descriptor.maxPixelsWide = width * pixelsPerPoint;
    descriptor.maxPixelsHigh = height * pixelsPerPoint;
    descriptor.sizeInMillimeters = CGSizeMake(width * millimetersPerPoint, height * millimetersPerPoint);
    descriptor.vendorID = vendor;
    descriptor.productID = product;
    CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
    CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    settings.hiDPI = 1;
    settings.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:width height:height refreshRate:refreshRate]];
    if (!display || ![display applySettings:settings]) return 1;
    [NSThread sleepForTimeInterval:settle];

    CGDisplayConfigRef arrangement;
    CGBeginDisplayConfiguration(&arrangement);
    CGConfigureDisplayOrigin(arrangement, display.displayID, 0, 0);
    CGConfigureDisplayOrigin(arrangement, old, width, 0);
    if (CGCompleteDisplayConfiguration(arrangement, kCGConfigureForSession) != kCGErrorSuccess) return 1;
    [NSThread sleepForTimeInterval:settle];

    [NSApplication sharedApplication];
    if (NSScreen.screens.firstObject.backingScaleFactor != pixelsPerPoint) return 1;
    puts("ready");
    fflush(stdout);
    [[NSRunLoop mainRunLoop] run];
  }
}
