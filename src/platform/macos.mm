#import <AVFoundation/AVFoundation.h>
#import <AppKit/AppKit.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <IOSurface/IOSurface.h>
#if __has_include(<ScreenCaptureKit/ScreenCaptureKit.h>)
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#define RUSTDESK_HAS_SCREENCAPTUREKIT 1
#endif
#include <Security/Authorization.h>
#include <Security/AuthorizationTags.h>

#include <CoreGraphics/CoreGraphics.h>
#include <atomic>
#include <memory>
#include <vector>
#include <map>
#include <set>
#include <mutex>
#include <string>

static NSString * const kRustDeskLocalOnlyOverlayTitle = @"RustDeskLocalOnlyOverlay";
static CFStringRef const kRustDeskLocalOverlayChangedNotification =
    CFSTR("com.carriez.rustdesk.localOverlayChanged");

static void PostLocalOverlayChangedNotification() {
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDistributedCenter(),
        kRustDeskLocalOverlayChangedNotification,
        NULL,
        NULL,
        true
    );
}

extern "C" bool CanUseNewApiForScreenCaptureCheck() {
    #ifdef NO_InputMonitoringAuthStatus
    return false;
    #else
    NSOperatingSystemVersion version = [[NSProcessInfo processInfo] operatingSystemVersion];
    return version.majorVersion >= 11;
    #endif
}

extern "C" uint32_t majorVersion() {
    NSOperatingSystemVersion version = [[NSProcessInfo processInfo] operatingSystemVersion];
    return version.majorVersion;
}

extern "C" bool IsCanScreenRecording(bool prompt) {
    #ifdef NO_InputMonitoringAuthStatus
    return false;
    #else
    bool res = CGPreflightScreenCaptureAccess();
    if (!res && prompt) {
        CGRequestScreenCaptureAccess();
    }
    return res;
    #endif
}


// https://github.com/codebytere/node-mac-permissions/blob/main/permissions.mm

extern "C" bool InputMonitoringAuthStatus(bool prompt) {
    #ifdef NO_InputMonitoringAuthStatus
    return true;
    #else
    if (floor(NSAppKitVersionNumber) >= NSAppKitVersionNumber10_15) {
        IOHIDAccessType theType = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent);
        NSLog(@"IOHIDCheckAccess = %d, kIOHIDAccessTypeGranted = %d", theType, kIOHIDAccessTypeGranted);
        switch (theType) {
            case kIOHIDAccessTypeGranted:
                return true;
                break;
            case kIOHIDAccessTypeDenied: {
                if (prompt) {
                    NSString *urlString = @"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent";
                    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:urlString]];
                }
                break;
            }
            case kIOHIDAccessTypeUnknown: {
                if (prompt) {
                    bool result = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
                    NSLog(@"IOHIDRequestAccess result = %d", result);
                }
                break;
            }
            default:
                break;
        }
    } else {
        return true;
    }
    return false;
    #endif
}

extern "C" bool Elevate(char* process, char** args) {
    AuthorizationRef authRef;
    OSStatus status;

    status = AuthorizationCreate(NULL, kAuthorizationEmptyEnvironment,
                                kAuthorizationFlagDefaults, &authRef);
    if (status != errAuthorizationSuccess) {
        printf("Failed to create AuthorizationRef\n");
        return false;
    }

    AuthorizationItem authItem = {kAuthorizationRightExecute, 0, NULL, 0};
    AuthorizationRights authRights = {1, &authItem};
    AuthorizationFlags flags = kAuthorizationFlagDefaults |
                                kAuthorizationFlagInteractionAllowed |
                                kAuthorizationFlagPreAuthorize |
                                kAuthorizationFlagExtendRights;
    status = AuthorizationCopyRights(authRef, &authRights, kAuthorizationEmptyEnvironment, flags, NULL);
    if (status != errAuthorizationSuccess) {
        printf("Failed to authorize\n");
        return false;
    }

    if (process != NULL) {
        FILE *pipe = NULL;
        status = AuthorizationExecuteWithPrivileges(authRef, process, kAuthorizationFlagDefaults, args, &pipe);
        if (status != errAuthorizationSuccess) {
            printf("Failed to run as root\n");
            AuthorizationFree(authRef, kAuthorizationFlagDefaults);
            return false;
        }
    }

    AuthorizationFree(authRef, kAuthorizationFlagDefaults);
    return true;
}

extern "C" bool MacCheckAdminAuthorization() {
    return Elevate(NULL, NULL);
}

// https://gist.github.com/briankc/025415e25900750f402235dbf1b74e42
extern "C" float BackingScaleFactor(uint32_t display) {
    @autoreleasepool {
        NSArray<NSScreen *> *screens = [NSScreen screens];
        for (NSScreen *screen in screens) {
            NSDictionary *deviceDescription = [screen deviceDescription];
            NSNumber *screenNumber = [deviceDescription objectForKey:@"NSScreenNumber"];
            CGDirectDisplayID screenDisplayID = [screenNumber unsignedIntValue];
            if (screenDisplayID == display) {
                return [screen backingScaleFactor];
            }
        }
        return 1;
    }
}

// https://github.com/jhford/screenresolution/blob/master/cg_utils.c
// https://github.com/jdoupe/screenres/blob/master/setgetscreen.m

size_t bitDepth(CGDisplayModeRef mode) {
    size_t depth = 0;
    // Deprecated, same display same bpp? 
    // https://stackoverflow.com/questions/8210824/how-to-avoid-cgdisplaymodecopypixelencoding-to-get-bpp
    // https://github.com/libsdl-org/SDL/pull/6628
	CFStringRef pixelEncoding = CGDisplayModeCopyPixelEncoding(mode);	
    // my numerical representation for kIO16BitFloatPixels and kIO32bitFloatPixels	
    // are made up and possibly non-sensical	
    if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(kIO32BitFloatPixels), kCFCompareCaseInsensitive)) {	
        depth = 96;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(kIO64BitDirectPixels), kCFCompareCaseInsensitive)) {	
        depth = 64;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(kIO16BitFloatPixels), kCFCompareCaseInsensitive)) {	
        depth = 48;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(IO32BitDirectPixels), kCFCompareCaseInsensitive)) {	
        depth = 32;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(kIO30BitDirectPixels), kCFCompareCaseInsensitive)) {	
        depth = 30;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(IO16BitDirectPixels), kCFCompareCaseInsensitive)) {	
        depth = 16;	
    } else if (kCFCompareEqualTo == CFStringCompare(pixelEncoding, CFSTR(IO8BitIndexedPixels), kCFCompareCaseInsensitive)) {	
        depth = 8;	
    }	
    CFRelease(pixelEncoding);	
    return depth;	
}

static bool isHiDPIMode(CGDisplayModeRef mode) {
    // Check if the mode is HiDPI by comparing pixel width to width
    // If pixel width is greater than width, it's a HiDPI mode
    return CGDisplayModeGetPixelWidth(mode) > CGDisplayModeGetWidth(mode);
}

CFArrayRef getAllModes(CGDirectDisplayID display) {
    // Create options dictionary to include HiDPI modes
    CFMutableDictionaryRef options = CFDictionaryCreateMutable(
        kCFAllocatorDefault,
        0,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    // Include HiDPI modes
    CFDictionarySetValue(options, kCGDisplayShowDuplicateLowResolutionModes, kCFBooleanTrue);
    CFArrayRef allModes = CGDisplayCopyAllDisplayModes(display, options);
    CFRelease(options);
    return allModes;
}

extern "C" bool MacGetModeNum(CGDirectDisplayID display, uint32_t *numModes) {
    CFArrayRef allModes = getAllModes(display);
    if (allModes == NULL) {
        return false;
    }
    *numModes = CFArrayGetCount(allModes);
    CFRelease(allModes);
    return true;
}

extern "C" bool MacGetModes(CGDirectDisplayID display, uint32_t *widths, uint32_t *heights, bool *hidpis, uint32_t max, uint32_t *numModes) {
    CGDisplayModeRef currentMode = CGDisplayCopyDisplayMode(display);
    if (currentMode == NULL) {
        return false;
    }
    CFArrayRef allModes = getAllModes(display);
    if (allModes == NULL) {
        CGDisplayModeRelease(currentMode);
        return false;
    }
    uint32_t allModeCount = CFArrayGetCount(allModes);
    uint32_t realNum = 0;
    for (uint32_t i = 0; i < allModeCount && realNum < max; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(allModes, i);
        if (CGDisplayModeGetRefreshRate(currentMode) == CGDisplayModeGetRefreshRate(mode) &&
            bitDepth(currentMode) == bitDepth(mode)) {
            widths[realNum] = (uint32_t)CGDisplayModeGetWidth(mode);
            heights[realNum] = (uint32_t)CGDisplayModeGetHeight(mode);
            hidpis[realNum] = isHiDPIMode(mode);
            realNum++;
        }
    }
    *numModes = realNum;
    CGDisplayModeRelease(currentMode);
    CFRelease(allModes);
    return true;
}

extern "C" bool MacGetMode(CGDirectDisplayID display, uint32_t *width, uint32_t *height) {
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    if (mode == NULL) {
        return false;
    }
    *width = (uint32_t)CGDisplayModeGetWidth(mode);
    *height = (uint32_t)CGDisplayModeGetHeight(mode);
    CGDisplayModeRelease(mode);
    return true;
}

static bool setDisplayToMode(CGDirectDisplayID display, CGDisplayModeRef mode) {
    CGError rc;
    CGDisplayConfigRef config;
    rc = CGBeginDisplayConfiguration(&config);
    if (rc != kCGErrorSuccess) {
        return false;
    }
    rc = CGConfigureDisplayWithDisplayMode(config, display, mode, NULL);
    if (rc != kCGErrorSuccess) {
        return false;
    }
    rc = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
    if (rc != kCGErrorSuccess) {
        return false;
    }
    return true;
}

// Set the display to a specific mode based on width and height.
// Returns true if the display mode was successfully changed, false otherwise.
// If no such mode is available, it will not change the display mode.
//
// If `tryHiDPI` is true, it will try to set the display to a HiDPI mode if available.
// If no HiDPI mode is available, it will fall back to a non-HiDPI mode with the same resolution.
// If `tryHiDPI` is false, it sets the display to the first mode with the same resolution, no matter if it's HiDPI or not.
extern "C" bool MacSetMode(CGDirectDisplayID display, uint32_t width, uint32_t height, bool tryHiDPI)
{
    bool ret = false;
    CGDisplayModeRef currentMode = CGDisplayCopyDisplayMode(display);
    if (currentMode == NULL) {
        return ret;
    }
    CFArrayRef allModes = getAllModes(display);

    if (allModes == NULL) {
        CGDisplayModeRelease(currentMode);
        return ret;
    }
    int numModes = CFArrayGetCount(allModes);
    CGDisplayModeRef preferredHiDPIMode = NULL;
    CGDisplayModeRef fallbackMode = NULL;
    for (int i = 0; i < numModes; i++) {
        CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(allModes, i);
        if (width == CGDisplayModeGetWidth(mode) &&
            height == CGDisplayModeGetHeight(mode) && 
            CGDisplayModeGetRefreshRate(currentMode) == CGDisplayModeGetRefreshRate(mode) &&
            bitDepth(currentMode) == bitDepth(mode)) {

            if (isHiDPIMode(mode)) {
                preferredHiDPIMode = mode;
                break;
            } else {
                fallbackMode = mode;
                if (!tryHiDPI) {
                    break;
                }
            }
        }
    }

    if (preferredHiDPIMode) {
        ret = setDisplayToMode(display, preferredHiDPIMode);
    } else if (fallbackMode) {
        ret = setDisplayToMode(display, fallbackMode);
    }

    CGDisplayModeRelease(currentMode);
    CFRelease(allModes);
    return ret;
}

static CFMachPortRef g_eventTap = NULL;
static CFRunLoopSourceRef g_runLoopSource = NULL;
static std::mutex g_privacyModeMutex;
static bool g_privacyModeActive = false;

// Flag to request asynchronous shutdown of privacy mode.
// This is set by DisplayReconfigurationCallback when an error occurs, instead of calling
// TurnOffPrivacyModeInternal() directly from within the callback. This avoids potential
// issues with unregistering a callback from within itself, which is not explicitly
// guaranteed to be safe by Apple documentation.
static bool g_privacyModeShutdownRequested = false;

// Timestamp of the last display reconfiguration event (in milliseconds).
// Used for debouncing rapid successive changes (e.g., multiple resolution changes).
static uint64_t g_lastReconfigTimestamp = 0;

// Flag indicating whether a delayed blackout reapplication is already scheduled.
// Prevents multiple concurrent delayed tasks from being created.
static bool g_blackoutReapplicationScheduled = false;

// Use CFStringRef (UUID) as key instead of CGDirectDisplayID for stability across reconnections
// CGDirectDisplayID can change when displays are reconnected, but UUID remains stable
static std::map<std::string, std::vector<CGGammaValue>> g_originalGammas;

// The event source user data value used by enigo library for injected events.
// This allows us to distinguish remote input (which should be allowed) from local physical input.
// See: libs/enigo/src/macos/macos_impl.rs - ENIGO_INPUT_EXTRA_VALUE
static const int64_t ENIGO_INPUT_EXTRA_VALUE = 100;

// Duration in milliseconds to monitor and enforce blackout after display reconfiguration.
// macOS may restore default gamma (via ColorSync) at unpredictable times after display changes,
// so we need to actively monitor and reapply blackout during this period.
static const int64_t DISPLAY_RECONFIG_MONITOR_DURATION_MS = 5000;

// Interval in milliseconds between gamma checks during the monitoring period.
static const int64_t GAMMA_CHECK_INTERVAL_MS = 200;

// Helper function to get UUID string from DisplayID
static std::string GetDisplayUUID(CGDirectDisplayID displayId) {
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(displayId);
    if (uuid == NULL) {
        return "";
    }
    CFStringRef uuidStr = CFUUIDCreateString(kCFAllocatorDefault, uuid);
    CFRelease(uuid);
    if (uuidStr == NULL) {
        return "";
    }
    char buffer[128];
    if (CFStringGetCString(uuidStr, buffer, sizeof(buffer), kCFStringEncodingUTF8)) {
        CFRelease(uuidStr);
        return std::string(buffer);
    }
    CFRelease(uuidStr);
    return "";
}

// Helper function to find DisplayID by UUID from current online displays
static CGDirectDisplayID FindDisplayIdByUUID(const std::string& targetUuid) {
    uint32_t count = 0;
    CGGetOnlineDisplayList(0, NULL, &count);
    if (count == 0) return kCGNullDirectDisplay;
    
    std::vector<CGDirectDisplayID> displays(count);
    CGGetOnlineDisplayList(count, displays.data(), &count);
    
    for (uint32_t i = 0; i < count; i++) {
        std::string uuid = GetDisplayUUID(displays[i]);
        if (uuid == targetUuid) {
            return displays[i];
        }
    }
    return kCGNullDirectDisplay;
}

// Helper function to restore gamma values for all displays in g_originalGammas.
// Returns true if all displays were restored successfully, false if any failed.
// Note: This function does NOT clear g_originalGammas - caller should do that if needed.
static bool RestoreAllGammas() {
    bool allSuccess = true;
    for (auto const& [uuid, gamma] : g_originalGammas) {
        CGDirectDisplayID d = FindDisplayIdByUUID(uuid);
        if (d == kCGNullDirectDisplay) {
            NSLog(@"Display with UUID %s no longer online, skipping gamma restore", uuid.c_str());
            continue;
        }
        
        uint32_t sampleCount = gamma.size() / 3;
        if (sampleCount > 0) {
            const CGGammaValue* red = gamma.data();
            const CGGammaValue* green = red + sampleCount;
            const CGGammaValue* blue = green + sampleCount;
            CGError error = CGSetDisplayTransferByTable(d, sampleCount, red, green, blue);
            if (error != kCGErrorSuccess) {
                NSLog(@"Failed to restore gamma for display (ID: %u, UUID: %s, error: %d)", (unsigned)d, uuid.c_str(), error);
                allSuccess = false;
            }
        }
    }
    return allSuccess;
}

// Helper function to apply blackout to a single display
static bool ApplyBlackoutToDisplay(CGDirectDisplayID display) {
    uint32_t capacity = CGDisplayGammaTableCapacity(display);
    if (capacity > 0) {
        std::vector<CGGammaValue> zeros(capacity, 0.0f);
        CGError error = CGSetDisplayTransferByTable(display, capacity, zeros.data(), zeros.data(), zeros.data());
        if (error != kCGErrorSuccess) {
            NSLog(@"ApplyBlackoutToDisplay: Failed to set gamma for display %u (error %d)", (unsigned)display, error);
            return false;
        }
        return true;
    }
    NSLog(@"ApplyBlackoutToDisplay: Display %u has zero gamma table capacity, blackout not supported", (unsigned)display);
    return false;
}

struct SavedAudioMute {
    AudioDeviceID deviceId;
    AudioObjectPropertyElement element;
    UInt32 wasMuted;
};

static std::mutex g_privacyAudioMutex;
static std::vector<SavedAudioMute> g_privacySavedMutes;

extern "C" bool MacPrivacyMuteOutput() {
    std::lock_guard<std::mutex> lock(g_privacyAudioMutex);
    if (!g_privacySavedMutes.empty()) {
        return true;
    }
    AudioObjectPropertyAddress devicesAddr = {
        kAudioHardwarePropertyDevices,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    UInt32 dataSize = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devicesAddr, 0, NULL, &dataSize) != noErr ||
        dataSize == 0) {
        return false;
    }
    UInt32 deviceCount = dataSize / sizeof(AudioDeviceID);
    std::vector<AudioDeviceID> devices(deviceCount);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &devicesAddr, 0, NULL, &dataSize, devices.data()) != noErr) {
        return false;
    }
    for (AudioDeviceID dev : devices) {
        AudioObjectPropertyAddress streamsAddr = {
            kAudioDevicePropertyStreams,
            kAudioDevicePropertyScopeOutput,
            kAudioObjectPropertyElementMain
        };
        UInt32 streamSize = 0;
        if (AudioObjectGetPropertyDataSize(dev, &streamsAddr, 0, NULL, &streamSize) != noErr || streamSize == 0) {
            continue;
        }
        const AudioObjectPropertyElement candidates[3] = {
            kAudioObjectPropertyElementMain, 1, 2
        };
        bool mutedMaster = false;
        for (int idx = 0; idx < 3; idx++) {
            if (idx > 0 && mutedMaster) {
                break;
            }
            AudioObjectPropertyAddress muteAddr = {
                kAudioDevicePropertyMute,
                kAudioDevicePropertyScopeOutput,
                candidates[idx]
            };
            if (!AudioObjectHasProperty(dev, &muteAddr)) {
                continue;
            }
            Boolean settable = false;
            if (AudioObjectIsPropertySettable(dev, &muteAddr, &settable) != noErr || !settable) {
                continue;
            }
            UInt32 wasMuted = 0;
            UInt32 sz = sizeof(wasMuted);
            if (AudioObjectGetPropertyData(dev, &muteAddr, 0, NULL, &sz, &wasMuted) != noErr) {
                continue;
            }
            g_privacySavedMutes.push_back({dev, candidates[idx], wasMuted});
            if (wasMuted == 0) {
                UInt32 muteVal = 1;
                AudioObjectSetPropertyData(dev, &muteAddr, 0, NULL, sizeof(muteVal), &muteVal);
            }
            if (idx == 0) {
                mutedMaster = true;
            }
        }
    }
    return true;
}

extern "C" void MacPrivacyRestoreOutput() {
    std::lock_guard<std::mutex> lock(g_privacyAudioMutex);
    for (const auto &entry : g_privacySavedMutes) {
        if (entry.wasMuted == 0) {
            AudioObjectPropertyAddress muteAddr = {
                kAudioDevicePropertyMute,
                kAudioDevicePropertyScopeOutput,
                entry.element
            };
            UInt32 unmuteVal = 0;
            AudioObjectSetPropertyData(entry.deviceId, &muteAddr, 0, NULL, sizeof(unmuteVal), &unmuteVal);
        }
    }
    g_privacySavedMutes.clear();
}

// Forward declaration - defined later in the file
// Must be called while holding g_privacyModeMutex
static bool TurnOffPrivacyModeInternal();

static bool g_privacyUsingImageOverlay = false;
static bool g_privacyCustomFitCover = true;
static NSImage *g_privacyCustomImage = nil;
static NSMutableArray<NSWindow *> *g_privacyImageWindows = nil;

@interface RustDeskPrivacyImageView : NSView
@property (nonatomic, retain) NSImage *overlayImage;
@property (nonatomic, assign) BOOL fitCover;
@end

@implementation RustDeskPrivacyImageView
- (void)dealloc {
    [_overlayImage release];
    [super dealloc];
}

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor blackColor] setFill];
    NSRectFill(self.bounds);
    if (!self.overlayImage) {
        return;
    }
    NSSize imgSize = self.overlayImage.size;
    NSSize viewSize = self.bounds.size;
    if (imgSize.width <= 0 || imgSize.height <= 0 || viewSize.width <= 0 || viewSize.height <= 0) {
        return;
    }
    CGFloat scaleX = viewSize.width / imgSize.width;
    CGFloat scaleY = viewSize.height / imgSize.height;
    CGFloat scale = self.fitCover ? fmax(scaleX, scaleY) : fmin(scaleX, scaleY);
    CGFloat drawW = imgSize.width * scale;
    CGFloat drawH = imgSize.height * scale;
    NSRect dstRect = NSMakeRect(
        (viewSize.width - drawW) * 0.5,
        (viewSize.height - drawH) * 0.5,
        drawW,
        drawH
    );
    [self.overlayImage drawInRect:dstRect
                         fromRect:NSZeroRect
                        operation:NSCompositingOperationSourceOver
                         fraction:1.0];
}
@end

static void ClosePrivacyImageWindowsOnMainThread() {
    void (^block)(void) = ^{
        if (g_privacyImageWindows) {
            for (NSWindow *win in g_privacyImageWindows) {
                [win orderOut:nil];
                [win close];
            }
            [g_privacyImageWindows removeAllObjects];
        }
        PostLocalOverlayChangedNotification();
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

static bool ShowPrivacyImageWindowsOnMainThread(NSImage *image, bool fitCover) {
    __block bool ok = false;
    void (^block)(void) = ^{
        if (!g_privacyImageWindows) {
            g_privacyImageWindows = [[NSMutableArray alloc] init];
        }
        for (NSWindow *win in g_privacyImageWindows) {
            [win orderOut:nil];
            [win close];
        }
        [g_privacyImageWindows removeAllObjects];

        NSArray<NSScreen *> *screens = [NSScreen screens];
        if (!screens || screens.count == 0) {
            return;
        }
        for (NSScreen *screen in screens) {
            NSRect frame = screen.frame;
            NSWindow *win = [[NSWindow alloc] initWithContentRect:frame
                                                        styleMask:NSWindowStyleMaskBorderless
                                                          backing:NSBackingStoreBuffered
                                                            defer:NO];
            [win setReleasedWhenClosed:NO];
            [win setTitle:kRustDeskLocalOnlyOverlayTitle];
            [win setLevel:(NSWindowLevel)CGShieldingWindowLevel()];
            [win setOpaque:YES];
            [win setBackgroundColor:[NSColor blackColor]];
            [win setHasShadow:NO];
            [win setIgnoresMouseEvents:YES];
            [win setSharingType:NSWindowSharingNone];
            [win setCollectionBehavior:(NSWindowCollectionBehaviorCanJoinAllSpaces |
                                        NSWindowCollectionBehaviorFullScreenAuxiliary |
                                        NSWindowCollectionBehaviorStationary)];
            RustDeskPrivacyImageView *view =
                [[RustDeskPrivacyImageView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
            view.overlayImage = image;
            view.fitCover = fitCover ? YES : NO;
            [win setContentView:view];
            [view release];
            [win setFrame:frame display:YES];
            [win orderFrontRegardless];
            [g_privacyImageWindows addObject:win];
            [win release];
        }
        ok = (g_privacyImageWindows.count > 0);
        PostLocalOverlayChangedNotification();
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return ok;
}

// Helper function to schedule asynchronous shutdown of privacy mode.
// This is called from DisplayReconfigurationCallback when an error occurs,
// instead of calling TurnOffPrivacyModeInternal() directly. This avoids
// potential issues with unregistering a callback from within itself.
// Note: This function should be called while holding g_privacyModeMutex.
static void ScheduleAsyncPrivacyModeShutdown(const char* reason) {
    if (g_privacyModeShutdownRequested) {
        // Already requested, no need to schedule again
        return;
    }
    g_privacyModeShutdownRequested = true;
    NSLog(@"Privacy mode shutdown requested: %s", reason);
    
    // Schedule the actual shutdown on the main queue asynchronously
    // This ensures we're outside the callback when we unregister it
    dispatch_async(dispatch_get_main_queue(), ^{
        std::lock_guard<std::mutex> lock(g_privacyModeMutex);
        if (g_privacyModeShutdownRequested && g_privacyModeActive) {
            NSLog(@"Executing deferred privacy mode shutdown");
            TurnOffPrivacyModeInternal();
        }
        g_privacyModeShutdownRequested = false;
    });
}

// Helper function to apply blackout to all online displays.
// Must be called while holding g_privacyModeMutex.
static void ApplyBlackoutToAllDisplays() {
    uint32_t onlineCount = 0;
    CGGetOnlineDisplayList(0, NULL, &onlineCount);
    std::vector<CGDirectDisplayID> onlineDisplays(onlineCount);
    CGGetOnlineDisplayList(onlineCount, onlineDisplays.data(), &onlineCount);
    
    for (uint32_t i = 0; i < onlineCount; i++) {
        ApplyBlackoutToDisplay(onlineDisplays[i]);
    }
}

// Helper function to get current timestamp in milliseconds
static uint64_t GetCurrentTimestampMs() {
    return (uint64_t)(CFAbsoluteTimeGetCurrent() * 1000.0);
}

// Helper function to check if a display's gamma is currently blacked out (all zeros).
// Returns true if gamma appears to be blacked out, false otherwise.
static bool IsDisplayBlackedOut(CGDirectDisplayID display) {
    uint32_t capacity = CGDisplayGammaTableCapacity(display);
    if (capacity == 0) {
        return true; // Can't check, assume it's fine
    }
    
    std::vector<CGGammaValue> red(capacity), green(capacity), blue(capacity);
    uint32_t sampleCount = 0;
    if (CGGetDisplayTransferByTable(display, capacity, red.data(), green.data(), blue.data(), &sampleCount) != kCGErrorSuccess) {
        return true; // Can't read, assume it's fine
    }
    
    // Check if all values are zero (or very close to zero)
    for (uint32_t i = 0; i < sampleCount; i++) {
        if (red[i] > 0.01f || green[i] > 0.01f || blue[i] > 0.01f) {
            return false; // Not blacked out
        }
    }
    return true;
}

// Internal function that monitors and enforces blackout for a period after display reconfiguration.
// This function checks gamma values periodically and reapplies blackout if needed.
// Must NOT be called while holding g_privacyModeMutex (it acquires the lock internally).
static void RunBlackoutMonitor() {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(GAMMA_CHECK_INTERVAL_MS * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        std::lock_guard<std::mutex> lock(g_privacyModeMutex);
        
        if (!g_privacyModeActive) {
            g_blackoutReapplicationScheduled = false;
            return;
        }
        
        uint64_t now = GetCurrentTimestampMs();
        
        // Calculate effective end time based on the last reconfig event
        uint64_t effectiveEndTime = g_lastReconfigTimestamp + DISPLAY_RECONFIG_MONITOR_DURATION_MS;
        
        // Check all displays and reapply blackout if any has been restored
        uint32_t onlineCount = 0;
        CGGetOnlineDisplayList(0, NULL, &onlineCount);
        std::vector<CGDirectDisplayID> onlineDisplays(onlineCount);
        CGGetOnlineDisplayList(onlineCount, onlineDisplays.data(), &onlineCount);
        
        bool needsReapply = false;
        for (uint32_t i = 0; i < onlineCount; i++) {
            if (!IsDisplayBlackedOut(onlineDisplays[i])) {
                needsReapply = true;
                break;
            }
        }
        
        if (needsReapply) {
            NSLog(@"Gamma was restored by system, reapplying blackout");
            ApplyBlackoutToAllDisplays();
        }
        
        // Continue monitoring if we haven't reached the end time
        if (now < effectiveEndTime) {
            RunBlackoutMonitor();
        } else {
            NSLog(@"Blackout monitoring period ended");
            g_blackoutReapplicationScheduled = false;
        }
    });
}

// Helper function to start monitoring and enforcing blackout after display reconfiguration.
// This is used after display reconfiguration events because macOS may restore
// default gamma (via ColorSync) at unpredictable times after display changes.
// Note: This function should be called while holding g_privacyModeMutex.
static void ScheduleDelayedBlackoutReapplication(const char* reason) {
    // Update timestamp to current time
    g_lastReconfigTimestamp = GetCurrentTimestampMs();
    
    NSLog(@"Starting blackout monitor: %s", reason);
    
    // Only schedule if not already scheduled
    if (!g_blackoutReapplicationScheduled) {
        g_blackoutReapplicationScheduled = true;
        RunBlackoutMonitor();
    }
    // If already scheduled, the running monitor will see the updated timestamp
    // and extend its monitoring period
}

// Display reconfiguration callback to handle display connect/disconnect events
//
// IMPORTANT: When errors occur in this callback, we use ScheduleAsyncPrivacyModeShutdown()
// instead of calling TurnOffPrivacyModeInternal() directly. This is because:
// 1. TurnOffPrivacyModeInternal() calls CGDisplayRemoveReconfigurationCallback to unregister
//    this callback, and unregistering a callback from within itself is not explicitly
//    guaranteed to be safe by Apple documentation.
// 2. Using async dispatch ensures we're completely outside the callback context when
//    performing the cleanup, avoiding any potential undefined behavior.
static void DisplayReconfigurationCallback(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo) {
    (void)userInfo;
    
    // Note: We need to handle the callback carefully because:
    // 1. macOS may call this callback multiple times during display reconfiguration
    // 2. The system may restore ColorSync settings after our gamma change
    // 3. We should not hold the lock for too long in the callback
    
    // Skip begin configuration flag - wait for the actual change
    if (flags & kCGDisplayBeginConfigurationFlag) {
        return;
    }
    
    std::lock_guard<std::mutex> lock(g_privacyModeMutex);
    
    if (!g_privacyModeActive) {
        return;
    }

    if (g_privacyUsingImageOverlay) {
        dispatch_async(dispatch_get_main_queue(), ^{
            std::lock_guard<std::mutex> innerLock(g_privacyModeMutex);
            if (g_privacyModeActive && g_privacyUsingImageOverlay && g_privacyCustomImage) {
                ShowPrivacyImageWindowsOnMainThread(g_privacyCustomImage, g_privacyCustomFitCover);
            }
        });
        return;
    }
    
    if (flags & kCGDisplayAddFlag) {
        // A display was added - apply blackout to it
        NSLog(@"Display %u added during privacy mode, applying blackout", (unsigned)display);
        std::string uuid = GetDisplayUUID(display);
        if (uuid.empty()) {
            NSLog(@"Failed to get UUID for newly added display %u, exiting privacy mode", (unsigned)display);
            ScheduleAsyncPrivacyModeShutdown("Failed to get UUID for newly added display");
            return;
        }
        
        // Save original gamma if not already saved for this UUID
        if (g_originalGammas.find(uuid) == g_originalGammas.end()) {
            uint32_t capacity = CGDisplayGammaTableCapacity(display);
            if (capacity > 0) {
                std::vector<CGGammaValue> red(capacity), green(capacity), blue(capacity);
                uint32_t sampleCount = 0;
                if (CGGetDisplayTransferByTable(display, capacity, red.data(), green.data(), blue.data(), &sampleCount) == kCGErrorSuccess) {
                    std::vector<CGGammaValue> all;
                    all.insert(all.end(), red.begin(), red.begin() + sampleCount);
                    all.insert(all.end(), green.begin(), green.begin() + sampleCount);
                    all.insert(all.end(), blue.begin(), blue.begin() + sampleCount);
                    g_originalGammas[uuid] = all;
                } else {
                    NSLog(@"DisplayReconfigurationCallback: Failed to get gamma table for display %u (UUID: %s), exiting privacy mode", (unsigned)display, uuid.c_str());
                    ScheduleAsyncPrivacyModeShutdown("Failed to get gamma table for newly added display");
                    return;
                }
            } else {
                NSLog(@"DisplayReconfigurationCallback: Display %u (UUID: %s) has zero gamma table capacity, exiting privacy mode", (unsigned)display, uuid.c_str());
                ScheduleAsyncPrivacyModeShutdown("Newly added display has zero gamma table capacity");
                return;
            }
        }
        
        // Apply blackout to the new display immediately
        if (!ApplyBlackoutToDisplay(display)) {
            NSLog(@"DisplayReconfigurationCallback: Failed to blackout display %u (UUID: %s), exiting privacy mode", (unsigned)display, uuid.c_str());
            ScheduleAsyncPrivacyModeShutdown("Failed to blackout newly added display");
            return;
        }
        
        // Schedule a delayed re-application to handle ColorSync restoration
        // macOS may restore default gamma for ALL displays after a new display is added,
        // so we need to reapply blackout to all online displays, not just the new one
        ScheduleDelayedBlackoutReapplication("after new display added");
    } else if (flags & kCGDisplayRemoveFlag) {
        // A display was removed - update our mapping and reapply blackout to remaining displays
        NSLog(@"Display %u removed during privacy mode", (unsigned)display);
        std::string uuid = GetDisplayUUID(display);
        (void)uuid; // UUID retrieved for potential future use or logging
        
        // When a display is removed, macOS may reconfigure other displays and restore their gamma.
        // Schedule a delayed re-application of blackout to all remaining online displays.
        ScheduleDelayedBlackoutReapplication("after display removal");
    } else if (flags & kCGDisplaySetModeFlag) {
        // Display mode changed (resolution change, ColorSync/Night Shift interference, etc.)
        // macOS resets gamma to default when display mode changes, so we need to reapply blackout.
        // Schedule a delayed re-application because ColorSync restoration happens asynchronously.
        NSLog(@"Display %u mode changed during privacy mode, reapplying blackout", (unsigned)display);
        ScheduleDelayedBlackoutReapplication("after display mode change");
    }
}

CGEventRef MyEventTapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    (void)proxy;
    (void)refcon;
    
    // Handle EventTap being disabled by system timeout
    if (type == kCGEventTapDisabledByTimeout) {
        NSLog(@"EventTap was disabled by timeout, re-enabling");
        if (g_eventTap) {
            CGEventTapEnable(g_eventTap, true);
        }
        return event;
    }
    
    // Handle EventTap being disabled by user input
    if (type == kCGEventTapDisabledByUserInput) {
        NSLog(@"EventTap was disabled by user input, re-enabling");
        if (g_eventTap) {
            CGEventTapEnable(g_eventTap, true);
        }
        return event;
    }
    
    // Allow events explicitly injected by enigo (remote input), identified via custom user data.
    int64_t userData = CGEventGetIntegerValueField(event, kCGEventSourceUserData);
    if (userData == ENIGO_INPUT_EXTRA_VALUE) {
        return event;
    }
    // Local Ctrl + P exits privacy mode (matches Windows win_input.rs).
    if (type == kCGEventKeyDown &&
        CGEventGetIntegerValueField(event, kCGEventSourceStateID) == kCGEventSourceStateHIDSystemState) {
        CGEventFlags flags = CGEventGetFlags(event);
        int64_t keycode = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        if ((flags & kCGEventFlagMaskControl) && keycode == 35 /* kVK_ANSI_P */) {
            dispatch_async(dispatch_get_main_queue(), ^{
                std::lock_guard<std::mutex> lock(g_privacyModeMutex);
                if (g_privacyModeActive) {
                    NSLog(@"MacSetPrivacyMode: Local Ctrl+P pressed, exiting privacy mode");
                    TurnOffPrivacyModeInternal();
                }
            });
            return NULL;
        }
    }
    // Block local physical HID input.
    if (CGEventGetIntegerValueField(event, kCGEventSourceStateID) == kCGEventSourceStateHIDSystemState) {
        return NULL;
    }
    return event;
}

// Helper function to set up EventTap on the main thread
// Returns true if EventTap was successfully created and enabled
static bool SetupEventTapOnMainThread() {
    __block bool success = false;
    
    void (^setupBlock)(void) = ^{
        if (g_eventTap) {
            // Already set up
            success = true;
            return;
        }
        
        // Note: kCGEventTapDisabledByTimeout and kCGEventTapDisabledByUserInput are special
        // notification types (0xFFFFFFFE and 0xFFFFFFFF) that are delivered via the callback's
        // type parameter, not through the event mask. They should NOT be included in eventMask
        // as bit-shifting by these values causes undefined behavior.
        CGEventMask eventMask = (1 << kCGEventKeyDown) | (1 << kCGEventKeyUp) |
                                (1 << kCGEventLeftMouseDown) | (1 << kCGEventLeftMouseUp) |
                                (1 << kCGEventRightMouseDown) | (1 << kCGEventRightMouseUp) |
                                (1 << kCGEventOtherMouseDown) | (1 << kCGEventOtherMouseUp) |
                                (1 << kCGEventLeftMouseDragged) | (1 << kCGEventRightMouseDragged) |
                                (1 << kCGEventOtherMouseDragged) |
                                (1 << kCGEventMouseMoved) | (1 << kCGEventScrollWheel);
        
        g_eventTap = CGEventTapCreate(kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                                      eventMask, MyEventTapCallback, NULL);
        if (g_eventTap) {
            g_runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, g_eventTap, 0);
            CFRunLoopAddSource(CFRunLoopGetMain(), g_runLoopSource, kCFRunLoopCommonModes);
            CGEventTapEnable(g_eventTap, true);
            success = true;
        } else {
            NSLog(@"MacSetPrivacyMode: Failed to create CGEventTap; input blocking not enabled.");
            success = false;
        }
    };
    
    // Execute on main thread to ensure CFRunLoop operations are safe.
    // Use dispatch_sync if not on main thread, otherwise execute directly to avoid deadlock.
    //
    // IMPORTANT: Potential deadlock consideration:
    // Using dispatch_sync while holding g_privacyModeMutex could deadlock if the main thread
    // tries to acquire g_privacyModeMutex. Currently this is safe because:
    // 1. MacSetPrivacyMode (which holds the mutex) is only called from background threads
    // 2. The main thread never directly calls MacSetPrivacyMode
    // If this assumption changes in the future, consider releasing the mutex before dispatch_sync
    // or restructuring the locking strategy.
    if ([NSThread isMainThread]) {
        setupBlock();
    } else {
        dispatch_sync(dispatch_get_main_queue(), setupBlock);
    }
    
    return success;
}

// Helper function to tear down EventTap on the main thread
static void TeardownEventTapOnMainThread() {
    void (^teardownBlock)(void) = ^{
        if (g_eventTap) {
            CGEventTapEnable(g_eventTap, false);
            CFRunLoopRemoveSource(CFRunLoopGetMain(), g_runLoopSource, kCFRunLoopCommonModes);
            CFRelease(g_runLoopSource);
            CFRelease(g_eventTap);
            g_eventTap = NULL;
            g_runLoopSource = NULL;
        }
    };
    
    // Execute on main thread to ensure CFRunLoop operations are safe.
    //
    // NOTE: We use dispatch_sync here instead of dispatch_async because:
    // 1. TurnOffPrivacyModeInternal() expects EventTap to be fully torn down before
    //    proceeding with gamma restoration - using async would cause race conditions.
    // 2. The caller (MacSetPrivacyMode) needs deterministic cleanup order.
    //
    // IMPORTANT: Potential deadlock consideration (same as SetupEventTapOnMainThread):
    // Using dispatch_sync while holding g_privacyModeMutex could deadlock if the main thread
    // tries to acquire g_privacyModeMutex. Currently this is safe because:
    // 1. MacSetPrivacyMode (which holds the mutex) is only called from background threads
    // 2. The main thread never directly calls MacSetPrivacyMode
    // If this assumption changes in the future, consider releasing the mutex before dispatch_sync
    // or restructuring the locking strategy.
    if ([NSThread isMainThread]) {
        teardownBlock();
    } else {
        dispatch_sync(dispatch_get_main_queue(), teardownBlock);
    }
}

// Internal function to turn off privacy mode without acquiring the mutex
// Must be called while holding g_privacyModeMutex
static bool TurnOffPrivacyModeInternal() {
    if (!g_privacyModeActive) {
        return true;
    }
    
    // 1. Unregister display reconfiguration callback
    CGDisplayRemoveReconfigurationCallback(DisplayReconfigurationCallback, NULL);
    
    // 2. Input - restore (tear down EventTap on main thread)
    TeardownEventTapOnMainThread();
    MacPrivacyRestoreOutput();

    bool restoreSuccess = true;
    if (g_privacyUsingImageOverlay) {
        ClosePrivacyImageWindowsOnMainThread();
        if (g_privacyCustomImage) {
            [g_privacyCustomImage release];
            g_privacyCustomImage = nil;
        }
        g_privacyUsingImageOverlay = false;
    } else {
        // 3. Gamma - restore using UUID to find current DisplayID
        restoreSuccess = RestoreAllGammas();

        // 4. Fallback: Always call CGDisplayRestoreColorSyncSettings as a safety net
        // This ensures displays return to normal even if our restoration failed or
        // if the system (ColorSync/Night Shift) modified gamma during privacy mode
        CGDisplayRestoreColorSyncSettings();
    }
    
    // Clean up
    g_originalGammas.clear();
    g_privacyModeActive = false;
    g_privacyModeShutdownRequested = false;
    g_lastReconfigTimestamp = 0;
    g_blackoutReapplicationScheduled = false;
    
    return restoreSuccess;
}

extern "C" bool MacSetPrivacyModeWithImage(bool on, const char *image_path, const char *fit_mode) {
    if (!on && ![NSThread isMainThread]) {
        {
            std::lock_guard<std::mutex> lock(g_privacyModeMutex);
            if (!g_privacyModeActive) {
                return true;
            }
        }
        // The blackout monitor, the reconfiguration callback and the deferred shutdown lock
        // g_privacyModeMutex on the main thread, so the teardown must not wait for the main
        // queue while holding the mutex. Turn privacy mode off on the main queue instead.
        __block bool result = true;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = MacSetPrivacyModeWithImage(false, NULL, NULL);
        });
        return result;
    }
    std::lock_guard<std::mutex> lock(g_privacyModeMutex);
    if (on) {
        // Already in privacy mode
        if (g_privacyModeActive) {
            return true;
        }

        // 1. Input Blocking - set up EventTap on main thread
        if (!SetupEventTapOnMainThread()) {
            return false;
        }

        // 2. Custom image overlay path (if configured and readable)
        if (image_path != NULL && image_path[0] != '\0') {
            NSString *nsPath = [NSString stringWithUTF8String:image_path];
            NSImage *loaded = nsPath ? [[NSImage alloc] initWithContentsOfFile:nsPath] : nil;
            if (loaded && loaded.size.width > 0 && loaded.size.height > 0) {
                bool fitCover = !(fit_mode != NULL && strcmp(fit_mode, "contain") == 0);
                if (ShowPrivacyImageWindowsOnMainThread(loaded, fitCover)) {
                    if (g_privacyCustomImage) {
                        [g_privacyCustomImage release];
                    }
                    g_privacyCustomImage = loaded;
                    g_privacyCustomFitCover = fitCover;
                    g_privacyUsingImageOverlay = true;
                    CGDisplayRegisterReconfigurationCallback(DisplayReconfigurationCallback, NULL);
                    g_privacyModeActive = true;
                    return true;
                }
                [loaded release];
                NSLog(@"MacSetPrivacyModeWithImage: Failed to show image overlay, falling back to gamma blackout");
            } else {
                [loaded release];
                NSLog(@"MacSetPrivacyModeWithImage: Failed to load custom image %s, falling back to gamma blackout", image_path);
            }
        }

        // 3. Register display reconfiguration callback to handle hot-plug events
        CGDisplayRegisterReconfigurationCallback(DisplayReconfigurationCallback, NULL);

        // 4. Gamma Blackout
        uint32_t count = 0;
        CGGetOnlineDisplayList(0, NULL, &count);
        std::vector<CGDirectDisplayID> displays(count);
        CGGetOnlineDisplayList(count, displays.data(), &count);

        uint32_t blackoutSuccessCount = 0;
        uint32_t blackoutAttemptCount = 0;

        for (uint32_t i = 0; i < count; i++) {
            CGDirectDisplayID d = displays[i];
            std::string uuid = GetDisplayUUID(d);
            
            if (uuid.empty()) {
                NSLog(@"MacSetPrivacyMode: Failed to get UUID for display %u, privacy mode requires all displays", (unsigned)d);
                // Privacy mode requires ALL connected displays to be successfully blacked out 
                // to ensure user privacy. If we can't identify a display (no UUID), 
                // we can't safely manage its state or restore it later.
                // Therefore, we must abort the entire operation and clean up any resources
                // already allocated (like event taps and reconfiguration callbacks).
                CGDisplayRemoveReconfigurationCallback(DisplayReconfigurationCallback, NULL);
                TeardownEventTapOnMainThread();
                // Restore gamma for displays that were already blacked out before this failure
                if (!RestoreAllGammas()) {
                    // If any display failed to restore, use system reset as fallback
                    CGDisplayRestoreColorSyncSettings();
                }
                g_originalGammas.clear();
                return false;
            }
            
            // Save original gamma using UUID as key (stable across reconnections)
            if (g_originalGammas.find(uuid) == g_originalGammas.end()) {
                uint32_t capacity = CGDisplayGammaTableCapacity(d);
                if (capacity > 0) {
                    std::vector<CGGammaValue> red(capacity), green(capacity), blue(capacity);
                    uint32_t sampleCount = 0;
                    if (CGGetDisplayTransferByTable(d, capacity, red.data(), green.data(), blue.data(), &sampleCount) == kCGErrorSuccess) {
                        std::vector<CGGammaValue> all;
                        all.insert(all.end(), red.begin(), red.begin() + sampleCount);
                        all.insert(all.end(), green.begin(), green.begin() + sampleCount);
                        all.insert(all.end(), blue.begin(), blue.begin() + sampleCount);
                        g_originalGammas[uuid] = all;
                    } else {
                        NSLog(@"MacSetPrivacyMode: Failed to get gamma table for display %u (UUID: %s)", (unsigned)d, uuid.c_str());
                    }
                } else {
                    NSLog(@"MacSetPrivacyMode: Display %u (UUID: %s) has zero gamma table capacity, not supported", (unsigned)d, uuid.c_str());
                }
            }

            // Set to black only if we have saved original gamma for this display
            if (g_originalGammas.find(uuid) != g_originalGammas.end()) {
                uint32_t capacity = CGDisplayGammaTableCapacity(d);
                if (capacity > 0) {
                    std::vector<CGGammaValue> zeros(capacity, 0.0f);
                    blackoutAttemptCount++;
                    CGError error = CGSetDisplayTransferByTable(d, capacity, zeros.data(), zeros.data(), zeros.data());
                    if (error != kCGErrorSuccess) {
                        NSLog(@"MacSetPrivacyMode: Failed to blackout display (ID: %u, UUID: %s, error: %d)", (unsigned)d, uuid.c_str(), error);
                    } else {
                        blackoutSuccessCount++;
                    }
                } else {
                    NSLog(@"MacSetPrivacyMode: Display %u (UUID: %s) has zero gamma table capacity for blackout", (unsigned)d, uuid.c_str());
                }
            }
        }
        
        // Return false if any display failed to blackout - privacy mode requires ALL displays to be blacked out
        if (blackoutAttemptCount > 0 && blackoutSuccessCount < blackoutAttemptCount) {
            NSLog(@"MacSetPrivacyMode: Failed to blackout all displays (%u/%u succeeded)", blackoutSuccessCount, blackoutAttemptCount);
            // Clean up: unregister callback and disable event tap since we're failing
            CGDisplayRemoveReconfigurationCallback(DisplayReconfigurationCallback, NULL);
            TeardownEventTapOnMainThread();
            // Restore gamma for displays that were successfully blacked out
            if (!RestoreAllGammas()) {
                // If any display failed to restore, use system reset as fallback
                NSLog(@"Some displays failed to restore gamma during cleanup, using CGDisplayRestoreColorSyncSettings as fallback");
                CGDisplayRestoreColorSyncSettings();
            }
            g_originalGammas.clear();
            return false;
        }
        
        g_privacyModeActive = true;
        return true;

    } else {
        return TurnOffPrivacyModeInternal();
    }
}

extern "C" bool MacSetPrivacyMode(bool on) {
    return MacSetPrivacyModeWithImage(on, NULL, NULL);
}

// Controlled-side indicator overlay (red screen border + top status pill).
static NSMutableArray<NSWindow *> *g_controlledIndicatorWindows = nil;
static NSString *g_controlledIndicatorLabel = nil;
static id g_controlledIndicatorObserver = nil;

@interface RustDeskControlledIndicatorView : NSView
@property (nonatomic, copy) NSString *labelText;
@property (nonatomic, assign) CGFloat topInset;
@end

@implementation RustDeskControlledIndicatorView
- (void)dealloc {
    [_labelText release];
    [super dealloc];
}

- (BOOL)isOpaque {
    return NO;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor clearColor] setFill];
    NSRectFill(self.bounds);

    CGFloat border = 6.0;
    NSRect bounds = self.bounds;
    [[NSColor colorWithRed:0.90 green:0.22 blue:0.21 alpha:0.92] setFill];
    NSRectFill(NSMakeRect(0, bounds.size.height - border, bounds.size.width, border));
    NSRectFill(NSMakeRect(0, 0, bounds.size.width, border));
    NSRectFill(NSMakeRect(0, border, border, fmax(0.0, bounds.size.height - 2 * border)));
    NSRectFill(NSMakeRect(bounds.size.width - border, border, border, fmax(0.0, bounds.size.height - 2 * border)));

    NSString *text = self.labelText.length > 0 ? self.labelText : @"正在被远程控制";
    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:13.0],
        NSForegroundColorAttributeName: [NSColor whiteColor]
    };
    NSSize textSize = [text sizeWithAttributes:attrs];
    CGFloat pillH = 30.0;
    CGFloat pillW = fmin(bounds.size.width - 40.0, fmax(180.0, textSize.width + 44.0));
    CGFloat pillX = (bounds.size.width - pillW) * 0.5;
    CGFloat pillY = bounds.size.height - fmax(self.topInset, border) - pillH - 6.0;
    NSRect pillRect = NSMakeRect(pillX, pillY, pillW, pillH);

    NSBezierPath *pillPath = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:15.0 yRadius:15.0];
    [[NSColor colorWithRed:0.83 green:0.18 blue:0.18 alpha:0.95] setFill];
    [pillPath fill];

    // Leading white dot
    NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(pillX + 14.0, pillY + (pillH - 8.0) * 0.5, 8.0, 8.0)];
    [[NSColor whiteColor] setFill];
    [dot fill];

    NSRect textRect = NSMakeRect(pillX + 28.0, pillY + (pillH - textSize.height) * 0.5, pillW - 38.0, textSize.height);
    [text drawInRect:textRect withAttributes:attrs];
}
@end

static void RebuildControlledIndicatorOnMainThread() {
    if (g_controlledIndicatorWindows) {
        for (NSWindow *win in g_controlledIndicatorWindows) {
            [win orderOut:nil];
            [win close];
        }
        [g_controlledIndicatorWindows removeAllObjects];
    }
    if (!g_controlledIndicatorLabel || g_controlledIndicatorLabel.length == 0) {
        PostLocalOverlayChangedNotification();
        return;
    }
    if (!g_controlledIndicatorWindows) {
        g_controlledIndicatorWindows = [[NSMutableArray alloc] init];
    }
    for (NSScreen *screen in [NSScreen screens]) {
        NSRect frame = screen.frame;
        NSRect visible = screen.visibleFrame;
        CGFloat topInset = fmax(0.0, NSMaxY(frame) - NSMaxY(visible));
        NSWindow *win = [[NSWindow alloc] initWithContentRect:frame
                                                    styleMask:NSWindowStyleMaskBorderless
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [win setReleasedWhenClosed:NO];
        [win setTitle:kRustDeskLocalOnlyOverlayTitle];
        [win setLevel:(NSStatusWindowLevel + 1)];
        [win setOpaque:NO];
        [win setBackgroundColor:[NSColor clearColor]];
        [win setHasShadow:NO];
        [win setIgnoresMouseEvents:YES];
        [win setSharingType:NSWindowSharingNone];
        [win setCollectionBehavior:(NSWindowCollectionBehaviorCanJoinAllSpaces |
                                    NSWindowCollectionBehaviorFullScreenAuxiliary |
                                    NSWindowCollectionBehaviorStationary)];
        RustDeskControlledIndicatorView *view =
            [[RustDeskControlledIndicatorView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
        view.labelText = g_controlledIndicatorLabel;
        view.topInset = topInset;
        [win setContentView:view];
        [view release];
        [win setFrame:frame display:YES];
        [win orderFrontRegardless];
        [g_controlledIndicatorWindows addObject:win];
        [win release];
    }
    PostLocalOverlayChangedNotification();
}

extern "C" void MacSetControlledIndicator(bool active, const char *label) {
    NSString *copiedLabel = (active && label != NULL) ? [[NSString alloc] initWithUTF8String:label] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (g_controlledIndicatorLabel) {
            [g_controlledIndicatorLabel release];
            g_controlledIndicatorLabel = nil;
        }
        if (active && copiedLabel && copiedLabel.length > 0) {
            g_controlledIndicatorLabel = [copiedLabel retain];
            if (!g_controlledIndicatorObserver) {
                g_controlledIndicatorObserver = [[[NSNotificationCenter defaultCenter]
                    addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                (void)note;
                                RebuildControlledIndicatorOnMainThread();
                            }] retain];
            }
        } else if (g_controlledIndicatorObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:g_controlledIndicatorObserver];
            [g_controlledIndicatorObserver release];
            g_controlledIndicatorObserver = nil;
        }
        RebuildControlledIndicatorOnMainThread();
        [copiedLabel release];
    });
}

// ScreenCaptureKit video capturer excluding local-only overlay windows (red border & privacy cover).
typedef void (*MacSCFrameCallback)(void *ctx, IOSurfaceRef surface);

#if defined(RUSTDESK_HAS_SCREENCAPTUREKIT)

struct MacSCCapturerState {
    uint32_t display_id = 0;
    size_t width = 0;
    size_t height = 0;
    MacSCFrameCallback callback = NULL;
    void *ctx = NULL;
    std::mutex callback_mutex;
    std::mutex stream_mutex;
    std::atomic<bool> stopped{false};
    std::atomic<bool> refresh_in_flight{false};
    std::atomic<bool> refresh_pending{false};
    dispatch_queue_t sample_queue = NULL;
    dispatch_queue_t control_queue = NULL;
    id stream = nil; // SCStream*
    id delegate = nil; // RustDeskSCStreamOutput*

    ~MacSCCapturerState() {
        if (stream) {
            [stream release];
            stream = nil;
        }
        if (delegate) {
            [delegate release];
            delegate = nil;
        }
        if (sample_queue) {
            dispatch_release(sample_queue);
            sample_queue = NULL;
        }
        if (control_queue) {
            dispatch_release(control_queue);
            control_queue = NULL;
        }
    }
};

static std::mutex g_activeSCCapturersMutex;
static std::map<MacSCCapturerState *, std::weak_ptr<MacSCCapturerState>> g_activeSCCapturers;

API_AVAILABLE(macos(13.0))
static SCContentFilter *BuildRustDeskSCContentFilter(SCShareableContent *content, uint32_t display_id) {
    if (!content) {
        return nil;
    }
    SCDisplay *targetDisplay = nil;
    for (SCDisplay *d in content.displays) {
        if (d.displayID == display_id) {
            targetDisplay = d;
            break;
        }
    }
    if (!targetDisplay) {
        return nil;
    }

    NSString *myBundleId = [[NSBundle mainBundle] bundleIdentifier];
    NSMutableArray<SCWindow *> *excluded = [NSMutableArray array];
    for (SCWindow *w in content.windows) {
        BOOL isLocalOnlyTitle =
            (w.title != nil && [w.title isEqualToString:kRustDeskLocalOnlyOverlayTitle]);
        BOOL isRustDeskHighLevelFullOverlay = NO;
        if (!isLocalOnlyTitle && w.owningApplication != nil) {
            NSString *bid = w.owningApplication.bundleIdentifier;
            NSString *appName = w.owningApplication.applicationName;
            BOOL isOurApp =
                (bid != nil && myBundleId != nil && [bid isEqualToString:myBundleId]) ||
                (appName != nil && [appName isEqualToString:@"RustDesk"]);
            if (isOurApp && w.windowLayer >= NSStatusWindowLevel &&
                w.frame.size.width >= 200.0 && w.frame.size.height >= 200.0) {
                isRustDeskHighLevelFullOverlay = YES;
            }
        }
        if (isLocalOnlyTitle || isRustDeskHighLevelFullOverlay) {
            [excluded addObject:w];
        }
    }
    return [[[SCContentFilter alloc] initWithDisplay:targetDisplay excludingWindows:excluded] autorelease];
}

API_AVAILABLE(macos(13.0))
@interface RustDeskSCStreamOutput : NSObject <SCStreamOutput, SCStreamDelegate> {
@public
    std::weak_ptr<MacSCCapturerState> _state;
}
@end

API_AVAILABLE(macos(13.0))
@implementation RustDeskSCStreamOutput
- (void)stream:(SCStream *)stream
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
        ofType:(SCStreamOutputType)type {
    (void)stream;
    if (type != SCStreamOutputTypeScreen || !sampleBuffer || !CMSampleBufferIsValid(sampleBuffer)) {
        return;
    }
    std::shared_ptr<MacSCCapturerState> state = _state.lock();
    if (!state || state->stopped.load(std::memory_order_acquire)) {
        return;
    }

    CFArrayRef attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, false);
    if (attachmentsArray && CFArrayGetCount(attachmentsArray) > 0) {
        CFDictionaryRef attachments = (CFDictionaryRef)CFArrayGetValueAtIndex(attachmentsArray, 0);
        if (attachments) {
            CFNumberRef statusNum =
                (CFNumberRef)CFDictionaryGetValue(attachments, (CFStringRef)SCStreamFrameInfoStatus);
            if (statusNum) {
                NSInteger status = 0;
                if (CFNumberGetValue(statusNum, kCFNumberNSIntegerType, &status) &&
                    status != SCFrameStatusComplete) {
                    return;
                }
            }
        }
    }

    CVImageBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuffer) {
        return;
    }
    IOSurfaceRef surface = CVPixelBufferGetIOSurface(pixelBuffer);
    if (!surface) {
        return;
    }
    if (IOSurfaceGetHeight(surface) < state->height || IOSurfaceGetWidth(surface) < state->width) {
        return;
    }

    std::lock_guard<std::mutex> lock(state->callback_mutex);
    if (state->stopped.load(std::memory_order_acquire) || !state->callback) {
        return;
    }
    state->callback(state->ctx, surface);
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    (void)stream;
    NSLog(@"MacSCCapturer: stream stopped with error: %@", error);
}
@end

API_AVAILABLE(macos(13.0))
static void RefreshSCCapturerFilter(const std::shared_ptr<MacSCCapturerState> &state) {
    if (!state || state->stopped.load(std::memory_order_acquire)) {
        return;
    }
    if (state->refresh_in_flight.exchange(true)) {
        state->refresh_pending.store(true);
        return;
    }
    std::shared_ptr<MacSCCapturerState> capturedState = state;
    dispatch_async(capturedState->control_queue, ^{
        if (capturedState->stopped.load(std::memory_order_acquire)) {
            capturedState->refresh_in_flight.store(false);
            return;
        }
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO
                                                   onScreenWindowsOnly:NO
                                                     completionHandler:^(SCShareableContent *content, NSError *error) {
            if (error || !content || capturedState->stopped.load(std::memory_order_acquire)) {
                capturedState->refresh_in_flight.store(false);
                return;
            }
            SCContentFilter *filter = BuildRustDeskSCContentFilter(content, capturedState->display_id);
            SCStream *stream = nil;
            {
                std::lock_guard<std::mutex> streamLock(capturedState->stream_mutex);
                if (!capturedState->stopped.load(std::memory_order_acquire) && capturedState->stream) {
                    stream = [(SCStream *)capturedState->stream retain];
                }
            }
            if (!filter || !stream) {
                [stream release];
                capturedState->refresh_in_flight.store(false);
                return;
            }
            [stream updateContentFilter:filter completionHandler:^(NSError *updateErr) {
                [stream release];
                if (updateErr) {
                    NSLog(@"MacSCCapturer: updateContentFilter failed: %@", updateErr);
                }
                capturedState->refresh_in_flight.store(false);
                if (capturedState->refresh_pending.exchange(false) &&
                    !capturedState->stopped.load(std::memory_order_acquire)) {
                    RefreshSCCapturerFilter(capturedState);
                }
            }];
        }];
    });
}

static void OnLocalOverlayChangedNotification(
    CFNotificationCenterRef center,
    void *observer,
    CFNotificationName name,
    const void *object,
    CFDictionaryRef userInfo
) {
    (void)center;
    (void)name;
    (void)object;
    (void)userInfo;
    if (@available(macOS 13.0, *)) {
        std::shared_ptr<MacSCCapturerState> state;
        {
            std::lock_guard<std::mutex> lock(g_activeSCCapturersMutex);
            auto it = g_activeSCCapturers.find(static_cast<MacSCCapturerState *>(observer));
            if (it != g_activeSCCapturers.end()) {
                state = it->second.lock();
            }
        }
        if (!state || state->stopped.load(std::memory_order_acquire)) {
            return;
        }
        RefreshSCCapturerFilter(state);
        std::shared_ptr<MacSCCapturerState> delayedState = state;
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(250 * NSEC_PER_MSEC)),
            delayedState->control_queue,
            ^{
                if (!delayedState->stopped.load(std::memory_order_acquire)) {
                    RefreshSCCapturerFilter(delayedState);
                }
            }
        );
    }
}

#endif // RUSTDESK_HAS_SCREENCAPTUREKIT

extern "C" void *MacSCCapturerCreate(
    uint32_t display_id,
    size_t width,
    size_t height,
    bool show_cursor,
    int8_t queue_depth,
    MacSCFrameCallback callback,
    void *ctx
) {
#if defined(RUSTDESK_HAS_SCREENCAPTUREKIT)
    if (@available(macOS 13.0, *)) {
        if (!callback || width == 0 || height == 0) {
            return NULL;
        }
        __block SCShareableContent *capturedContent = nil;
        __block NSError *contentError = nil;
        dispatch_semaphore_t contentSem = dispatch_semaphore_create(0);
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO
                                                   onScreenWindowsOnly:NO
                                                     completionHandler:^(SCShareableContent *content, NSError *error) {
            if (content) {
                capturedContent = [content retain];
            }
            if (error) {
                contentError = [error retain];
            }
            dispatch_semaphore_signal(contentSem);
        }];
        long waitRes = dispatch_semaphore_wait(
            contentSem,
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC))
        );
        dispatch_release(contentSem);
        if (waitRes != 0 || contentError != nil || capturedContent == nil) {
            NSLog(@"MacSCCapturer: getShareableContent failed (timeout=%ld, err=%@)", waitRes, contentError);
            [capturedContent release];
            [contentError release];
            return NULL;
        }

        SCContentFilter *filter = BuildRustDeskSCContentFilter(capturedContent, display_id);
        [capturedContent release];
        [contentError release];
        if (!filter) {
            NSLog(@"MacSCCapturer: display %u not found in SCShareableContent", (unsigned)display_id);
            return NULL;
        }

        SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
        config.width = width;
        config.height = height;
        config.pixelFormat = kCVPixelFormatType_32BGRA;
        config.showsCursor = show_cursor ? YES : NO;
        config.scalesToFit = YES;
        config.queueDepth = queue_depth > 0 ? queue_depth : 3;
        config.minimumFrameInterval = CMTimeMake(1, 60);

        auto state = std::make_shared<MacSCCapturerState>();
        state->display_id = display_id;
        state->width = width;
        state->height = height;
        state->callback = callback;
        state->ctx = ctx;
        state->sample_queue = dispatch_queue_create("com.carriez.rustdesk.sc.samples", DISPATCH_QUEUE_SERIAL);
        state->control_queue = dispatch_queue_create("com.carriez.rustdesk.sc.control", DISPATCH_QUEUE_SERIAL);

        RustDeskSCStreamOutput *delegate = [[RustDeskSCStreamOutput alloc] init];
        delegate->_state = state;
        SCStream *stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:delegate];
        [config release];

        NSError *addErr = nil;
        if (![stream addStreamOutput:delegate
                                type:SCStreamOutputTypeScreen
                  sampleHandlerQueue:state->sample_queue
                               error:&addErr]) {
            NSLog(@"MacSCCapturer: addStreamOutput failed: %@", addErr);
            delegate->_state.reset();
            [stream release];
            [delegate release];
            return NULL;
        }

        state->stream = stream;
        state->delegate = delegate;

        __block NSError *startErr = nil;
        dispatch_semaphore_t startSem = dispatch_semaphore_create(0);
        [stream startCaptureWithCompletionHandler:^(NSError *error) {
            if (error) {
                startErr = [error retain];
            }
            dispatch_semaphore_signal(startSem);
        }];
        long startWait = dispatch_semaphore_wait(
            startSem,
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC))
        );
        dispatch_release(startSem);
        if (startWait != 0 || startErr != nil) {
            NSLog(@"MacSCCapturer: startCapture failed (timeout=%ld, err=%@)", startWait, startErr);
            [startErr release];
            state->stopped.store(true);
            delegate->_state.reset();
            return NULL;
        }

        {
            std::lock_guard<std::mutex> lock(g_activeSCCapturersMutex);
            g_activeSCCapturers[state.get()] = state;
        }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDistributedCenter(),
            state.get(),
            OnLocalOverlayChangedNotification,
            kRustDeskLocalOverlayChangedNotification,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        std::shared_ptr<MacSCCapturerState> initialState = state;
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(400 * NSEC_PER_MSEC)),
            initialState->control_queue,
            ^{
                if (!initialState->stopped.load(std::memory_order_acquire)) {
                    RefreshSCCapturerFilter(initialState);
                }
            }
        );

        return new std::shared_ptr<MacSCCapturerState>(state);
    }
#else
    (void)display_id;
    (void)width;
    (void)height;
    (void)show_cursor;
    (void)queue_depth;
    (void)callback;
    (void)ctx;
#endif
    return NULL;
}

extern "C" void MacSCCapturerDestroy(void *capturer) {
#if defined(RUSTDESK_HAS_SCREENCAPTUREKIT)
    if (!capturer) {
        return;
    }
    if (@available(macOS 13.0, *)) {
        auto *holder = static_cast<std::shared_ptr<MacSCCapturerState> *>(capturer);
        std::shared_ptr<MacSCCapturerState> state = *holder;
        delete holder;
        if (!state) {
            return;
        }
        {
            std::lock_guard<std::mutex> lock(g_activeSCCapturersMutex);
            g_activeSCCapturers.erase(state.get());
        }
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDistributedCenter(),
            state.get(),
            kRustDeskLocalOverlayChangedNotification,
            NULL
        );
        {
            std::lock_guard<std::mutex> lock(state->callback_mutex);
            state->stopped.store(true, std::memory_order_release);
            state->callback = NULL;
            state->ctx = NULL;
        }
        SCStream *stream = nil;
        {
            std::lock_guard<std::mutex> streamLock(state->stream_mutex);
            if (state->delegate) {
                ((RustDeskSCStreamOutput *)state->delegate)->_state.reset();
            }
            if (state->stream) {
                stream = (SCStream *)state->stream;
                state->stream = nil;
            }
        }
        if (stream) {
            dispatch_semaphore_t stopSem = dispatch_semaphore_create(0);
            [stream stopCaptureWithCompletionHandler:^(NSError *error) {
                (void)error;
                dispatch_semaphore_signal(stopSem);
            }];
            dispatch_semaphore_wait(
                stopSem,
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC))
            );
            dispatch_release(stopSem);
            [stream release];
        }
    }
#else
    (void)capturer;
#endif
}
