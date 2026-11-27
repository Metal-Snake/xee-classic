#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// Options Xee adds to the print panel: print the whole image or only the
// part that is visible in the window. The choice is remembered.
@interface XeePrintOptionsController : NSViewController <NSPrintPanelAccessorizing>

@property (nonatomic) BOOL printsVisibleAreaOnly;

@end

// The view handed to NSPrintOperation. It draws the whole image or, if the
// print options ask for it, the visible part, scaled to fit the page.
@interface XeePrintView : NSView {
	CGImageRef image;
	CGRect visiblerect; // in image pixels, origin top left
	XeePrintOptionsController *options;
}

// visible is the part of image shown in the window, in image pixels with the
// origin in the top left corner.
- (instancetype)initWithFrame:(NSRect)frame
						image:(CGImageRef)cgimage
				  visibleRect:(CGRect)visible
					  options:(XeePrintOptionsController *)printoptions;

@end

NS_ASSUME_NONNULL_END
