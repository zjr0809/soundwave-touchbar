#import "MediaRemoteShim.h"
#import <CoreServices/CoreServices.h>
#import <dlfcn.h>
#import <string.h>

typedef void (^SWNowPlayingInfoBlock)(CFDictionaryRef information);
typedef void (*SWGetNowPlayingInfoFunction)(
    dispatch_queue_t queue,
    SWNowPlayingInfoBlock block
);

static void *SWMediaRemoteHandle(void) {
    static dispatch_once_t onceToken;
    static void *handle;
    dispatch_once(&onceToken, ^{
        handle = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            RTLD_NOW | RTLD_LOCAL
        );
    });
    return handle;
}

void SWGetNowPlayingInfo(void (^completion)(CFDictionaryRef information)) {
    void *handle = SWMediaRemoteHandle();
    SWGetNowPlayingInfoFunction function = handle
        ? (SWGetNowPlayingInfoFunction)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo")
        : NULL;
    if (!function) {
        completion(NULL);
        return;
    }
    function(dispatch_get_main_queue(), ^(CFDictionaryRef information) {
        completion(information);
    });
}

CFStringRef SWCopyNowPlayingKey(const char *symbolName) {
    void *handle = SWMediaRemoteHandle();
    void *symbol = handle ? dlsym(handle, symbolName) : NULL;
    if (!symbol) return NULL;
    CFStringRef *storage = (CFStringRef *)symbol;
    return *storage ? CFRetain(*storage) : NULL;
}

int SWRequestAutomationPermissionForBundleIdentifier(
    const char *bundleIdentifier
) {
    AEAddressDesc target;
    OSStatus status = AECreateDesc(
        typeApplicationBundleID,
        bundleIdentifier,
        strlen(bundleIdentifier),
        &target
    );
    if (status != noErr) return (int)status;
    status = AEDeterminePermissionToAutomateTarget(
        &target,
        typeWildCard,
        typeWildCard,
        true
    );
    AEDisposeDesc(&target);
    return (int)status;
}

void SWMediaRemoteSendCommand(int command) {
    void *handle = SWMediaRemoteHandle();
    typedef void (*SendCommandFunction)(unsigned int);
    SendCommandFunction function = handle
        ? (SendCommandFunction)dlsym(handle, "MRMediaRemoteSendCommand")
        : NULL;
    if (function) {
        function((unsigned int)command);
    }
}
