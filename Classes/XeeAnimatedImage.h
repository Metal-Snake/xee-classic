#import "XeeBitmapImage.h"

@class XeeAnimationDecoder;

// Plays animated PNG and WebP pictures and HEIC and AVIF sequences, decoded by ImageIO. Only the
// file, the frame on the screen and the one after it are kept in memory.
//
// GIFs have a loader of their own (XeeGIFImage), and so have PNGs without animation
// (XeePNGImage). This class has to be registered before those that open the same formats.
@interface XeeAnimatedImage : XeeBitmapImage {
	XeeAnimationDecoder *decoder;
	NSInteger currframe;

	BOOL animating;
	NSTimer *animationtimer;
	NSTimeInterval nextframetime; // when the next frame is due, in system uptime
}

@end

// An animated PNG whose first picture (the one for programs that cannot play it) is not part of
// the animation, rewritten so that its first frame takes that place: ImageIO shows the second
// frame instead of the first in such files (seen in macOS 27.3). Returns other files unchanged.
extern NSData *XeePNGWithoutHiddenPicture(NSData *file);
