// virtual-display: keep one headless CGVirtualDisplay online whenever no other display is,
// so a lid-closed Mac with no monitor still has a screen; release it when any other display appears.
// Usage: virtual-display [width height]   (pixels, default 1920 1080, no HiDPI)
// CGVirtualDisplay is private CoreGraphics API; declarations mirror DeskPad (MIT),
// https://github.com/Stengo/DeskPad
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)w height:(NSUInteger)h refreshRate:(CGFloat)r;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(retain, nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
@property(nonatomic) unsigned int hiDPI;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain, nonatomic) NSString *name;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) unsigned int serialNum;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int vendorID;
- (void)setDispatchQueue:(dispatch_queue_t)q;
@end

@interface CGVirtualDisplay : NSObject
@property(readonly, nonatomic) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end

static unsigned w = 1920, h = 1080;
// The display disappears when this object is released.
static CGVirtualDisplay *display;

static CGVirtualDisplay *create_display(void) {
    CGVirtualDisplayDescriptor *d = [CGVirtualDisplayDescriptor new];
    [d setDispatchQueue:dispatch_get_main_queue()];
    d.name = @"Runner Virtual Display";
    d.maxPixelsWide = w;
    d.maxPixelsHigh = h;
    d.sizeInMillimeters = CGSizeMake(w * 25.4 / 96, h * 25.4 / 96);
    d.vendorID = 0x3456;
    d.productID = 0x1235; // distinct from DeskPad's 0x1234
    d.serialNum = 0x0001;

    CGVirtualDisplay *v = [[CGVirtualDisplay alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [CGVirtualDisplaySettings new];
    s.hiDPI = 0;
    s.modes = @[ [[CGVirtualDisplayMode alloc] initWithWidth:w height:h refreshRate:60] ];
    if (!v || ![v applySettings:s]) { fprintf(stderr, "virtual-display: create failed\n"); return nil; }
    return v;
}

// Any online display other than ours (external monitor, or the built-in panel with the lid open).
// WindowServer adds a placeholder ('unkn'/'virt') when nothing else is online; it doesn't count.
static BOOL other_display_online(void) {
    CGDirectDisplayID ids[16];
    uint32_t n = 0;
    CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++) {
        if (display && ids[i] == display.displayID) continue;
        if (CGDisplayVendorNumber(ids[i]) == 'unkn' && CGDisplayModelNumber(ids[i]) == 'virt') continue;
        return YES;
    }
    return NO;
}

// Idempotent: the virtual display exists exactly when no other display is online.
static void reconcile(void) {
    BOOL want = !other_display_online();
    if (want && !display) {
        display = create_display();
        if (display) printf("virtual-display: on id=%u %ux%u\n", display.displayID, w, h);
    } else if (!want && display) {
        printf("virtual-display: off (other display online)\n");
        display = nil;
    }
    fflush(stdout);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 2) { w = (unsigned)atoi(argv[1]); h = (unsigned)atoi(argv[2]); }
        // Poll: CGDisplayRegisterReconfigurationCallback never fires in a bare CLI process.
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(t, DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC, NSEC_PER_SEC / 2);
        dispatch_source_set_event_handler(t, ^{ reconcile(); });
        dispatch_resume(t);
        dispatch_main();
    }
}
