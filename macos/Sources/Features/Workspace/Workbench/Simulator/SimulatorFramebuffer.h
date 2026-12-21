#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceObjC.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads a booted simulator's screen straight from Xcode's simulator service, the way the
/// Simulator app does. This needs no Screen Recording permission and no Simulator window,
/// so it works for simulators booted headless.
///
/// CoreSimulator is a private framework that ships with Xcode. Every call here goes
/// through the Objective-C runtime and returns nil when a class or method is missing, so
/// a future Xcode that changes it shows a message in the panel and nothing else breaks.
@interface SimulatorFramebuffer : NSObject

/// The surface the simulator draws its main screen into, or nil when the device is not
/// booted or the service cannot be reached. The simulator keeps drawing into the surface
/// it returns; a new surface replaces it when the screen changes size. May block for a
/// moment, so call it off the main thread.
+ (nullable IOSurface *)surfaceForUDID:(NSString *)udid developerDir:(NSString *)developerDir;

@end

NS_ASSUME_NONNULL_END
