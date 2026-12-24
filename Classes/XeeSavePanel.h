#import <Cocoa/Cocoa.h>
#import "XeeSimpleLayout.h"

@class XeeImage, XeeController, XeeSLPages, XeeSimpleLayout;
@class XeeImageSaver;

@interface XeeSavePanel : NSSavePanel <XeeSimpleLayoutDelegate> {
	XeeImage *image;
	XeeController *controller;
	NSArray<XeeImageSaver *> *savers;
	XeeSLPages *formats;
	XeeSimpleLayout *view;

	BOOL wasanimating;
}

+ (void)runSavePanelForImage:(XeeImage *)image
				  controller:(XeeController *)controller;

- (instancetype)initWithImage:(XeeImage *)img controller:(XeeController *)cont;

- (void)savePanelDidEnd:(NSSavePanel *)sheet
			 returnCode:(NSInteger)res
			contextInfo:(void *)info;
- (void)xeeSLUpdated:(XeeSimpleLayout *)alsoview;

// Gives the name the extension of the chosen format, in place of another picture format's.
- (void)setNameForChosenFormat:(NSString *)filename;

@end
