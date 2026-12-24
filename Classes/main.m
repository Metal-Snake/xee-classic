#import <Cocoa/Cocoa.h>
#import "XeePrefKeys.h"
#import "XeeGraphicsStuff.h"

int main(int argc, char *argv[])
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[[NSUserDefaults standardUserDefaults]
		registerDefaults:[NSDictionary dictionaryWithObjectsAndKeys:
										   @1, XeeWindowOpeningKey,
										   @1, XeeWindowResizingKey,
										   @YES, XeeJpegYUVKey,
										   @1, XeeShrinkToFitKey,
										   @0, XeeEnlargeToFitKey,
										   @0, XeeUseMipMappingKey,
										   @NO, XeeILBMUseTransparentColorKey,
										   @NO, XeeILBMUseMaskKey,
										   @YES, XeePNGStrip16BitKey,
										   @NO, XeeForce2DKey,
										   @2, XeeAntialiasQualityKey,
										   @YES, XeeUseOrientationKey,
										   @NO, XeeRememberZoomKey,
										   @NO, XeeRememberFocusKey,
										   @1, XeeSavedZoomKey,
										   @NO, XeeActualSizeInPointsKey,
										   @1, XeeScrollWheelFunctionKey,
										   @NO, XeeWrapImageBrowsingKey,
										   @NO, XeeAutoFullscreenKey,
										   @NO, XeeShowThumbnailsKey,
										   @NO, XeeShowThumbnailsFullScreenKey,
										   @NO, XeeRandomizeSlideshowKey,
										   @5, XeeSlideshowDelayKey,
										   @0, XeeSlideshowCustomDelayKey,
										   @0, XeeDefaultSortingOrderKey,
										   @NO, XeeDefaultSortReversedKey,
										   @YES, XeeOpenFilePanelOnLaunchKey,
										   @NO, XeeUpsampleImageKey,
										   @NO, XeeQuitOnCloseKey,
										   XeeArchivedColor([NSColor whiteColor]), XeeDefaultImageBackgroundKey,
										   XeeArchivedColor([NSColor grayColor]), XeeWindowBackgroundKey,
										   XeeArchivedColor([NSColor grayColor]), XeeFullScreenBackgroundKey,
										   nil]];

	XeeSetUpColorDefaults(@[ XeeDefaultImageBackgroundKey, XeeWindowBackgroundKey, XeeFullScreenBackgroundKey ]);

	// Include the system sound prefs on Leopard
	if (floor(NSAppKitVersionNumber) > 824)
		[[NSUserDefaults standardUserDefaults] addSuiteNamed:@"com.apple.systemsound"];

	[pool release];

	return NSApplicationMain(argc, (const char **)argv);
}
