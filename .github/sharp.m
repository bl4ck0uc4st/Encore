// Adds a pretend Retina screen while the pictures are taken. Build machines only have ordinary ones.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

@protocol ScreenDescription
@property (retain) dispatch_queue_t queue;
@property (retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@protocol ScreenMode
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end
@protocol ScreenSettings
@property unsigned int hiDPI;
@property (retain) NSArray *modes;
@end
@protocol PretendScreen
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property (readonly) unsigned int displayID;
@end

int main(void) {
  @autoreleasepool {
    id<ScreenDescription> description = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    if (!description) { printf("SHARP no such class\n"); return 1; }
    description.queue = dispatch_get_main_queue();
    description.name = @"Encore pictures";
    description.maxPixelsWide = 2880;
    description.maxPixelsHigh = 1920;
    description.sizeInMillimeters = CGSizeMake(330, 220);
    description.productID = 0x1234;
    description.vendorID = 0x3456;
    description.serialNum = 1;
    id<PretendScreen> screen = [(id<PretendScreen>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:description];
    id<ScreenSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    settings.hiDPI = 1;
    id mode = [(id<ScreenMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1440 height:960 refreshRate:60];
    settings.modes = @[mode];
    BOOL works = [screen applySettings:settings];
    printf("SHARP screen %u %s\n", screen.displayID, works ? "ready" : "refused");
    fflush(stdout);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:900]];
    (void)screen;
  }
  return 0;
}
