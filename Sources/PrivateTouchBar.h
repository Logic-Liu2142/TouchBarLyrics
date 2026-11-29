#import <AppKit/AppKit.h>

// These functions use undocumented macOS interfaces only after explicit opt-in.
BOOL TBLPrivateAvailable(void);
BOOL TBLPrivatePresent(NSTouchBar *bar);
void TBLPrivateDismiss(void);
