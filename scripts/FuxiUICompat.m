// SPDX-License-Identifier: BSD-2-Clause-Patent
// SpringBoard-only UI compatibility layer for Xiaomi 13 (fuxi, 1080x2400 @3x)
// on iOS 27.0.1 (24A446 / V57AP).
//
// Bypasses SBApplication classic-mode letterboxing so third-party apps use the
// native 360x800 point scene instead of a 320x568 compatibility scene.
// Ported from UniXNU/UniXNU-nuwa scripts/NuwaUICompat.m Module 1.
//
// Boot-arg escape hatch: fuxi-ui-compat=0 disables injection in XNU kern_exec.c / mac_base.c.

#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <fcntl.h>
#import <stdarg.h>
#import <stdlib.h>
#import <stdio.h>
#import <string.h>
#import <unistd.h>

static const char kFuxiLogPath[] = "/tmp/fuxi-ui-compat.log";

static void fuxiLog(const char *fmt, ...) __printflike(1, 2);
static void fuxiLog(const char *fmt, ...) {
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n <= 0) {
        return;
    }
    size_t len = (size_t)n < sizeof(buf) ? (size_t)n : sizeof(buf) - 1;
    int fd = open(kFuxiLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        (void)write(fd, buf, len);
        (void)write(fd, "\n", 1);
        close(fd);
    }
}

static BOOL fuxiSwizzleInstance(const char *className, const char *selName, IMP newImp, IMP *origOut, BOOL *guard) {
    if (*guard) {
        return YES;
    }
    Class cls = objc_getClass(className);
    if (cls == Nil) {
        return NO;
    }
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (m == NULL) {
        return NO;
    }
    *origOut = method_setImplementation(m, newImp);
    *guard = YES;
    fuxiLog("hooked -[%s %s] (orig=%p)", className, selName, (void *)*origOut);
    return YES;
}

// ---------------------------------------------------------------------------
// Third-party apps native fullscreen (bypass SBApplication classic mode)
// ---------------------------------------------------------------------------
static BOOL gHookSBAppBypass = NO;
static IMP gOrigSBAppBypass = NULL;

static BOOL gHookSBAppClassicMode = NO;
static IMP gOrigSBAppClassicMode = NULL;

static BOOL gHookSBAppScaledFullScreen = NO;
static IMP gOrigSBAppScaledFullScreen = NULL;

static BOOL hook_SBApp_bypassesClassicMode(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return YES;
}

static NSInteger hook_SBApp_classicMode(id self, SEL _cmd) {
    NSInteger orig = gOrigSBAppClassicMode ? ((NSInteger (*)(id, SEL))gOrigSBAppClassicMode)(self, _cmd) : 0;
    return orig > 0 ? 0 : orig;
}

static BOOL hook_SBApp_isClassicAppScaledFullScreen(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return YES;
}

static void fuxiInstallAllHooks(const char *phase) {
    @try {
        BOOL a = fuxiSwizzleInstance("SBApplication", "_bypassesClassicMode",
                                     (IMP)hook_SBApp_bypassesClassicMode, &gOrigSBAppBypass, &gHookSBAppBypass);
        BOOL b = fuxiSwizzleInstance("SBApplication", "_classicMode",
                                     (IMP)hook_SBApp_classicMode, &gOrigSBAppClassicMode, &gHookSBAppClassicMode);
        BOOL c = fuxiSwizzleInstance("SBApplication", "isClassicAppScaledWithAspectRatioCloseEnoughToBeTreatedAsFullScreen",
                                     (IMP)hook_SBApp_isClassicAppScaledFullScreen, &gOrigSBAppScaledFullScreen, &gHookSBAppScaledFullScreen);

        os_log(OS_LOG_DEFAULT, "[fuxi-ui-compat] install(%{public}s): SBApp=%d/%d/%d",
               phase, (int)a, (int)b, (int)c);
        fuxiLog("install(%s): SBApp=%d/%d/%d", phase, (int)a, (int)b, (int)c);
    } @catch (id exc) {
        fuxiLog("exception in install(%s): %p", phase, (__bridge void *)exc);
    }
}

__attribute__((constructor))
static void fuxiUICompatInit(void) {
    const char *prog = getprogname();
    if (prog == NULL || strcmp(prog, "SpringBoard") != 0) {
        return;
    }
    fuxiLog("loaded into %s (pid=%d)", prog, (int)getpid());
    dispatch_async(dispatch_get_main_queue(), ^{
        fuxiInstallAllHooks("main");
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        fuxiInstallAllHooks("delayed-2s");
    });
}
