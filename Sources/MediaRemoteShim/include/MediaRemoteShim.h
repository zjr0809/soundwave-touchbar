#ifndef MEDIA_REMOTE_SHIM_H
#define MEDIA_REMOTE_SHIM_H

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

void SWGetNowPlayingInfo(
    void (^ _Nonnull completion)(CFDictionaryRef _Nullable information)
);
CFStringRef _Nullable SWCopyNowPlayingKey(const char * _Nonnull symbolName);
int SWRequestAutomationPermissionForBundleIdentifier(
    const char * _Nonnull bundleIdentifier
);
void SWMediaRemoteSendCommand(int command);

#endif
