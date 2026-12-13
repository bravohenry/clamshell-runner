// virtual-display: keep one headless CGVirtualDisplay online whenever no real display is awake,
// so a lid-closed Mac with no monitor still has a screen; release it when a real display wakes.
// Usage: virtual-display [width height]   (pixels, default 1920 1080, no HiDPI)
// CGVirtualDisplay is private CoreGraphics API; declarations mirror DeskPad (MIT),
// https://github.com/Stengo/DeskPad
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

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

// A display we can actually draw on: awake, and not virtual. Skipped: anything with vendor
// 0x3456 (this tool, its stale copies, DeskPad) and WindowServer's 'unkn'/'virt' placeholder.
static BOOL is_real_awake(CGDirectDisplayID id) {
    uint32_t vendor = CGDisplayVendorNumber(id);
    if (vendor == 0x3456) return NO;
    if (vendor == 'unkn' && CGDisplayModelNumber(id) == 'virt') return NO;
    return !CGDisplayIsAsleep(id);
}

// While displays sleep, macOS keeps a released virtual display listed as online until they wake.
static BOOL stale_copy_online(void) {
    CGDirectDisplayID ids[16];
    uint32_t n = 0;
    CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++)
        if (CGDisplayVendorNumber(ids[i]) == 0x3456 && CGDisplayModelNumber(ids[i]) == 0x1235 &&
            (!display || ids[i] != display.displayID)) return YES;
    return NO;
}

// Waking the displays (like `caffeinate -u`) makes WindowServer drop stale virtual displays.
static void flush_stale(void) {
    if (!stale_copy_online()) return;
    IOPMAssertionID a;
    if (IOPMAssertionDeclareUserActivity(CFSTR("virtual-display: drop stale display"),
                                         kIOPMUserActiveLocal, &a) == kIOReturnSuccess)
        IOPMAssertionRelease(a);
    printf("virtual-display: woke displays to drop a stale copy\n");
}

static BOOL real_display_awake(void) {
    CGDirectDisplayID ids[16];
    uint32_t n = 0;
    CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++)
        if (is_real_awake(ids[i])) return YES;
    return NO;
}

// Idempotent: the virtual display exists exactly when no real display is awake.
static void reconcile(void) {
    BOOL want = !real_display_awake();
    if (want && !display) {
        display = create_display();
        if (display) printf("virtual-display: on id=%u %ux%u\n", display.displayID, w, h);
    } else if (!want && display) {
        printf("virtual-display: off (real display awake)\n");
        display = nil;
    }
    fflush(stdout);
}

static void quit(void) {
    display = nil;
    // Give WindowServer a moment to take the release, then make sure it doesn't linger.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        flush_stale();
        fflush(stdout);
        exit(0);
    });
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 2) { w = (unsigned)atoi(argv[1]); h = (unsigned)atoi(argv[2]); }
        flush_stale(); // copies left by a previous run
        signal(SIGTERM, SIG_IGN);
        signal(SIGINT, SIG_IGN);
        dispatch_source_t term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_t intr = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(term, ^{ quit(); });
        dispatch_source_set_event_handler(intr, ^{ quit(); });
        dispatch_resume(term);
        dispatch_resume(intr);
        // Poll: CGDisplayRegisterReconfigurationCallback never fires in a bare CLI process.
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(t, DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC, NSEC_PER_SEC / 2);
        dispatch_source_set_event_handler(t, ^{ reconcile(); });
        dispatch_resume(t);
        dispatch_main();
    }
}
