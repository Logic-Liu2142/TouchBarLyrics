#import "PrivateTouchBar.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>

static void *framework;
typedef void (*CloseBoxFunction)(BOOL);
static CloseBoxFunction closeBox;
static NSTouchBar *presentedBar;

static SEL presentSelector(void) {
    SEL modern = NSSelectorFromString(@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:");
    if ([NSTouchBar respondsToSelector:modern]) return modern;
    SEL legacy = NSSelectorFromString(@"presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:");
    return [NSTouchBar respondsToSelector:legacy] ? legacy : NULL;
}

static SEL dismissSelector(void) {
    SEL modern = NSSelectorFromString(@"dismissSystemModalTouchBar:");
    if ([NSTouchBar respondsToSelector:modern]) return modern;
    SEL legacy = NSSelectorFromString(@"dismissSystemModalFunctionBar:");
    return [NSTouchBar respondsToSelector:legacy] ? legacy : NULL;
}

BOOL TBLPrivateAvailable(void) {
    if (!framework) framework = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
    if (!framework) return NO;
    closeBox = (CloseBoxFunction)dlsym(framework, "DFRSystemModalShowsCloseBoxWhenFrontMost");
    return closeBox && presentSelector() && dismissSelector();
}

BOOL TBLPrivatePresent(NSTouchBar *bar) {
    if (!TBLPrivateAvailable()) return NO;
    // Keep the system close affordance, so the user can dismiss the modal bar.
    closeBox(YES);
    ((void (*)(id, SEL, id, long long, id))objc_msgSend)(NSTouchBar.class,
        presentSelector(), bar, 0, nil);
    presentedBar = bar;
    return YES;
}

void TBLPrivateDismiss(void) {
    if (!TBLPrivateAvailable()) return;
    ((void (*)(id, SEL, id))objc_msgSend)(NSTouchBar.class, dismissSelector(), presentedBar);
    presentedBar = nil;
}
