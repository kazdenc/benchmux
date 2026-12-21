#import "SimulatorFramebuffer.h"
#import <objc/message.h>

@implementation SimulatorFramebuffer

+ (nullable id)deviceForUDID:(NSString *)udid developerDir:(NSString *)developerDir {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSBundle bundleWithPath:@"/Library/Developer/PrivateFrameworks/CoreSimulator.framework"] load];
    });

    Class contextClass = NSClassFromString(@"SimServiceContext");
    SEL contextSel = NSSelectorFromString(@"sharedServiceContextForDeveloperDir:error:");
    if (![contextClass respondsToSelector:contextSel]) return nil;
    NSError *error = nil;
    id context = ((id (*)(id, SEL, id, NSError **))objc_msgSend)(contextClass, contextSel, developerDir, &error);

    SEL setSel = NSSelectorFromString(@"defaultDeviceSetWithError:");
    if (![context respondsToSelector:setSel]) return nil;
    id deviceSet = ((id (*)(id, SEL, NSError **))objc_msgSend)(context, setSel, &error);

    SEL devicesSel = NSSelectorFromString(@"devices");
    if (![deviceSet respondsToSelector:devicesSel]) return nil;
    NSArray *devices = ((id (*)(id, SEL))objc_msgSend)(deviceSet, devicesSel);

    SEL udidSel = NSSelectorFromString(@"UDID");
    for (id device in devices) {
        if (![device respondsToSelector:udidSel]) continue;
        NSUUID *deviceUDID = ((id (*)(id, SEL))objc_msgSend)(device, udidSel);
        if ([deviceUDID.UUIDString isEqualToString:udid]) return device;
    }
    return nil;
}

+ (nullable IOSurface *)surfaceForUDID:(NSString *)udid developerDir:(NSString *)developerDir {
    @try {
        id device = [self deviceForUDID:udid developerDir:developerDir];

        SEL ioSel = NSSelectorFromString(@"io");
        if (![device respondsToSelector:ioSel]) return nil;
        id io = ((id (*)(id, SEL))objc_msgSend)(device, ioSel);

        SEL portsSel = NSSelectorFromString(@"ioPorts");
        if (![io respondsToSelector:portsSel]) return nil;
        NSArray *ports = ((id (*)(id, SEL))objc_msgSend)(io, portsSel);

        // A device has several screen ports (main, external, CarPlay). Only screens that
        // are on hand back a surface; the largest is the main screen.
        SEL descriptorSel = NSSelectorFromString(@"descriptor");
        SEL surfaceSel = NSSelectorFromString(@"framebufferSurface");
        IOSurface *best = nil;
        for (id port in ports) {
            if (![port respondsToSelector:descriptorSel]) continue;
            id descriptor = ((id (*)(id, SEL))objc_msgSend)(port, descriptorSel);
            if (![descriptor respondsToSelector:surfaceSel]) continue;
            id surface = ((id (*)(id, SEL))objc_msgSend)(descriptor, surfaceSel);
            if (![surface isKindOfClass:[IOSurface class]]) continue;
            IOSurface *candidate = surface;
            if (best == nil || candidate.width * candidate.height > best.width * best.height) {
                best = candidate;
            }
        }
        return best;
    } @catch (NSException *exception) {
        return nil;
    }
}

@end
