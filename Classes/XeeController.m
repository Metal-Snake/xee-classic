#include <tgmath.h>
#import "XeeController.h"
#import "XeeGraphicsStuff.h"
#import "XeeControllerImageActions.h"
#import "XeeControllerNavigationActions.h"
#import "XeeDelegate.h"
#import "XeeView.h"
#import "XeeImage.h"
#import "XeeImageSource.h"
#import "XeeStatusBar.h"
#import "XeeThumbnailStrip.h"
#import "XeeSegmentedItem.h"
#import "XeeClipboardSource.h"
#import "XeePropertiesController.h"
#import "XeeMoveTool.h"
#import "XeeCropTool.h"
#import "XeePasswordPanel.h"
#import "XeeStringAdditions.h"
#import "XeePrefKeys.h"
#import "XeeControllerFileActions.h"

#include <Carbon/Carbon.h>

extern CGFloat XeeZoomLevels[];
extern NSInteger XeeNumberOfZoomLevels;

NSString *const XeeFrontImageDidChangeNotification = @"XeeFrontImageDidChangeNotification";
NSString *const XeeSetStatusBarHiddenNotification = @"XeeSetStatusBarHiddenNotification";

static NSMutableArray *controllers = nil;

// XeeController

@implementation XeeController
@synthesize zoom;
@synthesize image = currimage;

- (id)init
{
	if (self = [super init]) {
		source = nil;
		currimage = nil;

		zoom = 1;
		touchrotation = 0;
		touchrotateleftpoint = touchrotaterightpoint = 0;
		blocked = awake = autofullscreen = NO;
		drawer_mode = XeeNoMode;

		movetool = nil;
		croptool = nil;

		toolbaritems = nil;
		toolbaridentifiers = nil;
		undo = [[NSUndoManager alloc] init];
		fileoperations = [[XeeFileOperations alloc] init];
		[fileoperations setUndoManager:undo];
		[fileoperations setDelegate:self];

		fullscreenwindow = nil;

		slideshowtimer = nil;

		copiedcgimage = NULL;

		tasks = [[NSMutableArray alloc] init];

		renamepanel = nil;
		collisionpanel = nil;
		passwordpanel = nil;
		delaypanel = nil;

		[controllers addObject:self];
	}
	return self;
}

- (void)dealloc
{
	[source release];
	[currimage release];

	[movetool release];

	[toolbaritems release];
	[toolbaridentifiers release];
	[fileoperations setUndoManager:nil];
	[fileoperations setDelegate:nil];
	[undo release];
	[fileoperations release];

	[window release];
	[fullscreenwindow release];
	if (fullscreenwindow) {
		SetSystemUIMode(kUIModeNormal, 0);
	}

	CGImageRelease(copiedcgimage);

	[tasks release];

	[splitcontroller release];
	[destinationitem release];
	[renamepanel release];
	[(id)batchrenamepanel release];
	[collisionpanel release];
	[passwordpanel release];
	[delaypanel release];

	[[NSNotificationCenter defaultCenter] removeObserver:self];
	if (awake) {
		[[NSUserDefaults standardUserDefaults] removeObserver:self forKeyPath:XeeActualSizeInPointsKey];
		[[NSUserDefaults standardUserDefaults] removeObserver:self forKeyPath:XeeShowThumbnailsKey];
		[[NSUserDefaults standardUserDefaults] removeObserver:self forKeyPath:XeeShowThumbnailsFullScreenKey];
	}

	[super dealloc];
}

- (void)awakeFromNib
{
	if (awake)
		return;
	awake = YES;

	movetool = (XeeMoveTool *)[[XeeMoveTool toolForView:imageview] retain];
	[imageview setTool:movetool];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(setStatusBarHiddenNotification:)
												 name:XeeSetStatusBarHiddenNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(screenParametersDidChange:)
												 name:NSApplicationDidChangeScreenParametersNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(refreshImageNotification:)
												 name:XeeRefreshImageNotification
											   object:nil];

	// Set from the View menu or the General settings.
	[[NSUserDefaults standardUserDefaults] addObserver:self
											forKeyPath:XeeActualSizeInPointsKey
											   options:0
											   context:NULL];
	[[NSUserDefaults standardUserDefaults] addObserver:self
											forKeyPath:XeeShowThumbnailsKey
											   options:0
											   context:NULL];
	[[NSUserDefaults standardUserDefaults] addObserver:self
											forKeyPath:XeeShowThumbnailsFullScreenKey
											   options:0
											   context:NULL];

	NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"BrowserToolbar"];
	toolbar.delegate = self;
	toolbar.displayMode = NSToolbarDisplayModeIconOnly;
	toolbar.allowsUserCustomization = YES;
	toolbar.autosavesConfiguration = YES;
	[self setupToolbarItems];
	window.toolbar = toolbar;
	[toolbar release];

	[self setStatusBarHidden:[[NSUserDefaults standardUserDefaults] boolForKey:XeeHideStatusBarKey]];

	[self setupDestinationPane];

	[self setThumbnailStripShown:[[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsKey]];

	[self updateWindowPosition];
}

// The window's own content (image view and status bar) becomes the main pane of a split
// view, and the destination list for copying and moving its inspector pane on the right,
// collapsed until it is needed. Showing it widens the window instead of narrowing the
// image; AppKit only takes the room from the image when the window cannot grow (at the
// screen edge, in full screen).
- (void)setupDestinationPane
{
	NSRect windowframe = [window frame];
	NSView *content = [window contentView];

	NSViewController *contentcontroller = [[[NSViewController alloc] init] autorelease];
	NSViewController *destinationcontroller = [[[NSViewController alloc] init] autorelease];

	splitcontroller = [[NSSplitViewController alloc] init];
	[splitcontroller.view setFrame:[content frame]];

	[window setContentView:[[[NSView alloc] initWithFrame:[content frame]] autorelease]];
	[contentcontroller setView:content];
	// The pane opens as wide as its view is; the xib's view is wider than the list needs.
	// After the first resize by the user, the split view remembers the width (autosave).
	[destinationpane setFrameSize:NSMakeSize(220, [destinationpane frame].size.height)];
	[destinationcontroller setView:destinationpane];
	// In an inspector pane, the automatic table style insets the columns, but the list
	// places its cells from the row's edge (XeeDestinationView frameOfCellAtColumn:row:),
	// which cut off the start of the names.
	[destinationtable setStyle:NSTableViewStylePlain];

	NSSplitViewItem *contentitem = [NSSplitViewItem splitViewItemWithViewController:contentcontroller];
	contentitem.minimumThickness = 256;

	destinationitem = [[NSSplitViewItem inspectorWithViewController:destinationcontroller] retain];
	destinationitem.collapseBehavior = NSSplitViewItemCollapseBehaviorPreferResizingSplitViewWithFixedSiblings;
	destinationitem.canCollapse = YES;
	destinationitem.minimumThickness = 200;
	destinationitem.maximumThickness = 400;
	destinationitem.collapsed = YES;

	[splitcontroller addSplitViewItem:contentitem];
	[splitcontroller addSplitViewItem:destinationitem];
	splitcontroller.splitView.autosaveName = @"XeeDestinationPane";

	// Setting the content view controller sizes the window to the controller's view;
	// keep the frame the window had.
	[window setContentViewController:splitcontroller];

	// The autosave name restores the pane's width, but also whether it was open; like the
	// drawer before, every window starts with the list closed.
	destinationitem.collapsed = YES;
	[window setFrame:windowframe display:NO];
}

- (void)dismantle
{
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:nil];

	[maindelegate controllerWillExit:self];

	// The source can outlive this controller, which it does not retain.
	[source setDelegate:nil];
	[source stop];

	// kill slideshow timer
	[slideshowtimer invalidate];
	[slideshowtimer release];
	slideshowtimer = nil;

	[self removeThumbnailStrip:&thumbnailstrip];
	[self removeThumbnailStrip:&fullscreenthumbnailstrip];
	[undo removeAllActions];
	statusbar = nil; // inhibit useless updates
	[self setImage:nil];
	[self release];
}

- (void)windowWillClose:(NSNotification *)notification
{
	if ([notification object] != window)
		return; // ignore messages from the fullscreen window
	[self performSelector:@selector(dismantle) withObject:nil afterDelay:0];
}

- (void)windowDidBecomeMain:(NSNotification *)notification
{
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];
	[statusbar setNeedsDisplay:YES];
}

- (void)windowDidResignMain:(NSNotification *)notification
{
	if (fullscreenwindow)
		return; // ignore messages when switching to and from the fullscreen window
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:nil];
	[statusbar setNeedsDisplay:YES];
}

- (void)windowDidMove:(NSNotification *)notification
{
	if ([notification object] != window)
		return;
	[self updateWindowPosition];
}

- (void)windowDidResize:(NSNotification *)notification
{
	if ([notification object] != window)
		return;
	[self updateWindowPosition];
}

- (NSUndoManager *)windowWillReturnUndoManager:(NSNotification *)notification
{
	return undo;
}

- (void)setStatusBarHiddenNotification:(NSNotification *)notification
{
	[self setStatusBarHidden:[[notification object] boolValue]];
	[self setZoom:zoom]; // well, better than not doing it, I guess
}

- (void)refreshImageNotification:(NSNotification *)notification
{
	[imageview invalidate];
}

// The unit of 100% changed: show the picture again at the same zoom.
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
	if (object == [NSUserDefaults standardUserDefaults] && [keyPath isEqualToString:XeeActualSizeInPointsKey])
		[self setZoom:zoom];
	else if (object == [NSUserDefaults standardUserDefaults] && [keyPath isEqualToString:XeeShowThumbnailsKey])
		[self setThumbnailStripShown:[[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsKey]];
	else if (object == [NSUserDefaults standardUserDefaults] && [keyPath isEqualToString:XeeShowThumbnailsFullScreenKey])
		[self setFullScreenThumbnailStripShown:[[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsFullScreenKey]];
	else
		[super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

// Moved to a screen with another resolution: keep the zoom, so the picture
// keeps its size in image pixels per screen pixel (or per point).
- (void)windowDidChangeBackingProperties:(NSNotification *)notification
{
	CGFloat oldscale = [[[notification userInfo] objectForKey:NSBackingPropertyOldScaleFactorKey] doubleValue];
	if (oldscale == [[notification object] backingScaleFactor])
		return;
	[self setZoom:zoom];
}

- (void)scrollWheel:(NSEvent *)event
{
	if ([[NSUserDefaults standardUserDefaults] integerForKey:XeeScrollWheelFunctionKey] == 0) {
		if ([self isCropping])
			return;

		CGFloat deltay = [event deltaY];
		if (deltay == 0)
			return;

		if (IsSmoothScrollEvent(event)) {
			static const NSTimeInterval delay = 0.25;
			static NSTimeInterval prevtime = 0;
			NSTimeInterval currtime = [event timestamp];

			static CGFloat lastdistance = 0;
			static CGFloat distance = 0;

			if (currtime - prevtime > delay) {
				lastdistance = 0;
				distance = -deltay;

				if (deltay < 0) {
					[source skip:1];
					distance += 1;
				} else
					[source skip:-1];
			} else {
				int oldpos = floor(distance / 4);
				distance -= deltay;
				int pos = floor(distance / 4);

				if (oldpos != pos)
					[source skip:pos - oldpos];
			}

			prevtime = currtime;
		} else {
			if (deltay < 0)
				[source skip:1];
			else
				[source skip:-1];
		}
	}
}

- (void)beginGestureWithEvent:(NSEvent *)event
{
	touchrotation = 0;
	touchrotateleftpoint = 45;
	touchrotaterightpoint = -45;
}

- (void)endGestureWithEvent:(NSEvent *)event
{
}

- (void)magnifyWithEvent:(NSEvent *)event
{
	CGFloat delta = [event magnification];
	CGFloat newzoom = fmin(fmax(zoom * (delta + 1.0), XeeZoomLevels[0]), XeeZoomLevels[XeeNumberOfZoomLevels - 1]);
	[self setZoom:newzoom];
}

- (void)rotateWithEvent:(NSEvent *)event
{
	touchrotation += [event deltaZ];

	if (touchrotation > touchrotateleftpoint) {
		touchrotateleftpoint += 80;
		touchrotaterightpoint += 80;
		[self rotateCCW:nil];
	} else if (touchrotation < touchrotaterightpoint) {
		touchrotateleftpoint -= 80;
		touchrotaterightpoint -= 80;
		[self rotateCW:nil];
	}
}

- (void)swipeWithEvent:(NSEvent *)event
{
	CGFloat x = [event deltaX];
	if (x > 0) {
		[self skipPrev:nil];
	} else if (x < 0) {
		[self skipNext:nil];
	}
}

- (void)xeeImageSource:(XeeImageSource *)msgsource imageDidChange:(XeeImage *)image
{
	NSString *title = [source windowTitle];
	if (title) {
		[window setTitle:title];
	} else {
		[window setTitle:@"Xee"];
	}

	NSString *filename = [source windowRepresentedFilename];
	if (filename)
		[window setRepresentedFilename:filename];

	[self setImage:image];
	[self updateStatusBar];
	[fullscreenwindow ? fullscreenthumbnailstrip : thumbnailstrip showCurrentImage];
}

- (void)xeeImageSource:(XeeImageSource *)source imageListDidChange:(int)num
{
	[self updateStatusBar];
	[thumbnailstrip reloadImages];
	[fullscreenthumbnailstrip reloadImages];
}

- (NSString *)xeeImageSourceDemandsPassword:(XeeImageSource *)source
{
	if (!passwordpanel) {
		NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"PasswordPanel" bundle:nil] autorelease];
		[nib xeeInstantiateWithOwner:self];
	}

	//[source setActionsBlocked:YES];

	return [passwordpanel runModalForPasswordWindow:fullscreenwindow ? nil : window];
}

- (void)xeeView:(XeeView *)view imageDidChange:(XeeImage *)image
{
	[self updateStatusBar]; // should this be handled by PropertiesDidChange?
}

- (void)xeeView:(XeeView *)view imageSizeDidChange:(XeeImage *)image
{
	[self setImageSize:[self viewPixelSizeForZoom:zoom]];

	[imageview setTool:movetool];
	[imageview setFocus:NSMakePoint(0, 0)];
	[imageview setNeedsDisplay:YES];
	//[self updateStatusBar]; // should do a PropertiesDidChange too!
}

- (void)xeeView:(XeeView *)view imagePropertiesDidChange:(XeeImage *)image
{
	if ([[NSApplication sharedApplication] mainWindow] == window)
		[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];

	NSString *title = [source windowTitle];
	if (title) {
		[window setTitle:title];
	} else {
		[window setTitle:@"Xee"];
	}

	NSString *filename = [source windowRepresentedFilename];
	if (filename)
		[window setRepresentedFilename:filename];

	[self updateStatusBar];
}

- (XeeImageSource *)imageSource
{
	return source;
}

- (NSWindow *)window
{
	return window;
}

- (XeeFullScreenWindow *)fullScreenWindow
{
	return fullscreenwindow;
}


- (XeeFSRef *)currentRef
{
	return [currimage ref];
}

- (NSString *)currentFilename // should probably be removed
{
	return [currimage filename];
}

- (NSArray *)currentProperties
{
	if (!currimage)
		return nil;

	NSMutableArray *proparray = [NSMutableArray array];

	[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
											  NSLocalizedString(@"Image properties", @"Image properties section title")
													   identifier:@"common.image"
												  labelsAndValues:
													  NSLocalizedString(@"Image width", @"Image width property label"),
													  @([currimage width]),
													  NSLocalizedString(@"Image height", @"Image height property label"),
													  @([currimage height]),
													  NSLocalizedString(@"File format", @"File format property label"),
													  [currimage format],
													  NSLocalizedString(@"Colour format", @"Colour format property label"),
													  [currimage depth],
													  nil]];

	NSRect crop = [currimage croppingRect];
	if ([self isCropping]) {
		NSRect currcrop = [croptool croppingRect];

		[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
												  NSLocalizedString(@"Cropping properties", @"Cropping properties section title")
														   identifier:@"common.cropping"
													  labelsAndValues:
														  NSLocalizedString(@"Full image width", @"Full image width property label"),
														  @([currimage fullWidth]),
														  NSLocalizedString(@"Full image height", @"Full image height property label"),
														  @([currimage fullHeight]),
														  NSLocalizedString(@"Current crop width", @"Current crop width property label"),
														  [NSNumber numberWithInt:currcrop.size.width],
														  NSLocalizedString(@"Current crop height", @"Current crop height property label"),
														  [NSNumber numberWithInt:currcrop.size.height],
														  NSLocalizedString(@"Cropping left", @"Cropping left property label"),
														  [NSNumber numberWithInt:crop.origin.x + currcrop.origin.x],
														  NSLocalizedString(@"Cropping right", @"Cropping right property label"),
														  [NSNumber numberWithInt:[currimage fullWidth] - currcrop.size.width - crop.origin.x - currcrop.origin.x],
														  NSLocalizedString(@"Cropping top", @"Cropping top property label"),
														  [NSNumber numberWithInt:crop.origin.y + currcrop.origin.y],
														  NSLocalizedString(@"Cropping bottom", @"Cropping bottom property label"),
														  [NSNumber numberWithInt:[currimage fullHeight] - currcrop.size.height - crop.origin.y - currcrop.origin.y],
														  nil]];
	} else if (crop.size.width != [currimage fullWidth] || crop.size.height != [currimage fullHeight]) {
		[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
												  NSLocalizedString(@"Cropping properties", @"Cropping properties section title")
														   identifier:@"common.cropping"
													  labelsAndValues:
														  NSLocalizedString(@"Full image width", @"Full image width property label"),
														  @([currimage fullWidth]),
														  NSLocalizedString(@"Full image height", @"Full image height property label"),
														  @([currimage fullHeight]),
														  NSLocalizedString(@"Cropping left", @"Cropping left property label"),
														  [NSNumber numberWithInt:crop.origin.x],
														  NSLocalizedString(@"Cropping right", @"Cropping right property label"),
														  [NSNumber numberWithInt:[currimage fullWidth] - crop.size.width - crop.origin.x],
														  NSLocalizedString(@"Cropping top", @"Cropping top property label"),
														  [NSNumber numberWithInt:crop.origin.y],
														  NSLocalizedString(@"Cropping bottom", @"Cropping bottom property label"),
														  [NSNumber numberWithInt:[currimage fullHeight] - crop.size.height - crop.origin.y],
														  nil]];
	}

	XeeFSRef *ref = [currimage ref];
	NSDictionary *attrs = [currimage attributes];
	if (ref && attrs) {
		NSString *filename = [currimage filename];
		XeePropertyItem *item;

		[proparray addObject:item = [XeePropertyItem subSectionItemWithLabel:
														 NSLocalizedString(@"File properties", @"File properties section title")
																  identifier:@"common.file"
															 labelsAndValues:
																 NSLocalizedString(@"File name", @"File name property label"),
																 [filename lastPathComponent],
																 NSLocalizedString(@"Full path", @"Full path property label"),
																 filename,
																 NSLocalizedString(@"File size", @"File size property label"), //	55.92 kB (57264 bytes)
																 [NSString stringWithFormat:
																			   NSLocalizedString(@"%@ (%qu bytes)", @"File size property value (%@ is shortened filesize, %qu is exact)"),
																			   XeeDescribeSize([currimage fileSize]), [currimage fileSize]],
																 NSLocalizedString(@"Modification date", @"Modification date property label"),
																 [attrs fileModificationDate],
																 NSLocalizedString(@"Creation date", @"Creation date property label"),
																 [attrs fileCreationDate],
																 nil]];

		NSMutableArray *fileprops = [item value];

		// Check for futaba timestamp name
		NSString *namepart = [[filename lastPathComponent] stringByDeletingPathExtension];
		NSInteger len = [namepart length];

		if (len == 10 || len == 13 || len == 17) {
			BOOL matches = YES;
			for (int i = 0; i < len; i++) {
				unichar c = [namepart characterAtIndex:i];
				if (i < 13 && !(c >= '0' && c <= '9')) {
					matches = NO;
				}
				if (i >= 13 && !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
					matches = NO;
				}
			}

			if (matches) {
				int seconds = [[namepart substringToIndex:10] intValue];
				if (seconds > 1000000000) {
					[fileprops addObject:[XeePropertyItem itemWithLabel:
															  NSLocalizedString(@"Futaba timestamp", @"Futaba timestamp property label")
																  value:[NSDate dateWithTimeIntervalSince1970:seconds]]];
				}
			}
		}
	}

	[proparray addObjectsFromArray:[currimage properties]];

	return proparray;
}

- (BOOL)isFullscreen
{
	return fullscreenwindow != nil;
}

- (void)setImageSource:(XeeImageSource *)newsource
{
	if (source == newsource)
		return;

	[source setDelegate:nil];
	[source stop];
	[source release];

	source = [newsource retain];
	[source setDelegate:self];
	[source setFileOperations:fileoperations];
	[thumbnailstrip setImageSource:source];
	[fullscreenthumbnailstrip setImageSource:source];
	[source start];
	//[source pickCurrentImage];

	[self setDrawerEnableState];
}

- (void)setImage:(XeeImage *)image
{
	if (image != currimage) {
		[currimage release];
		currimage = [image retain];
	}

	if (currimage) {
		[currimage setFrame:0];
		[currimage resetTransformations];
		[imageview setTool:movetool];
		[imageview setImage:currimage];
		[self setStandardImageSize];
	} else {
		[imageview setImage:nil];
	}

	NSWindow *keywin = [[NSApplication sharedApplication] mainWindow];
	if (keywin == window || keywin == fullscreenwindow) {
		[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];
	}

	[self updateStatusBar];

	[self forgetImageEdits];
}

- (void)forgetImageEdits
{
	[undo removeAllActionsWithTarget:self];
	imageedits = 0;
}

- (void)fileOperations:(XeeFileOperations *)operations didRestoreFile:(NSString *)path
{
	// Showing another image clears its edits from the list, which must not happen during undo.
	[self performSelector:@selector(showRestoredFile:) withObject:path afterDelay:0];
}

- (void)showRestoredFile:(NSString *)path
{
	if (statusbar) // otherwise the window has been closed
		[source showRestoredFile:path];
}

- (void)fileOperations:(XeeFileOperations *)operations didFailWithError:(NSError *)error
{
	[self displayPossibleError:error];
}

- (void)setZoom:(CGFloat)newzoom
{
	if (!currimage)
		return;

	[self setImageSize:[self viewPixelSizeForZoom:newzoom]];

	zoom = newzoom;
	[[NSUserDefaults standardUserDefaults] setFloat:zoom forKey:@"savedZoom"];

	[self updateStatusBar];
}

- (void)setFrame:(NSInteger)frame
{
	if (!currimage)
		return;
	if ([currimage frames] == 0)
		return;

	if (frame >= [currimage frames])
		frame = [currimage frames] - 1;
	if (frame < 0)
		frame = 0;
	if (frame == [currimage frame])
		return;

	[imageview setTool:movetool];
	[currimage setFrame:frame];
}

- (void)updateWindowPosition
{
	NSRect windowframe = [window frame];
	window_focus_x = windowframe.origin.x + windowframe.size.width / 2;
	window_focus_y = windowframe.origin.y + windowframe.size.height / 2;
}

- (void)setImageSize:(NSSize)size
{
	[self setImageSize:size resetFocus:NO];
}

- (void)setImageSize:(NSSize)size resetFocus:(BOOL)reset
{
	[imageview setImageSize:size];
	if (reset) {
		[imageview setFocus:NSMakePoint(0, 0)];
	}

	if ([self isResizeBlocked]) {
		return;
	}

	if (fullscreenwindow) {
		return;
	}

	fitafterscreenchange = NO; // the user went on browsing or zooming

	NSRect screenframe = [self availableScreenSpace];
	NSRect windowframe = [window frame];
	NSSize viewsize = [imageview bounds].size;
	NSSize minsize = [self minViewSize];

	// The image size is in screen pixels, the window in points.
	CGFloat backingscale = [self backingScale];
	size.width /= backingscale;
	size.height /= backingscale;

	if (size.width < minsize.width) {
		size.width = minsize.width;
	}
	if (size.height < minsize.height) {
		size.height = minsize.height;
	}

	NSInteger borderwidth = windowframe.size.width - viewsize.width;
	NSInteger borderheight = windowframe.size.height - viewsize.height;
	NSInteger win_width = size.width + borderwidth;
	NSInteger win_height = size.height + borderheight;

	if (win_width > screenframe.size.width)
		win_width = screenframe.size.width;
	if (win_height > screenframe.size.height)
		win_height = screenframe.size.height;

	NSInteger focus_x = window_focus_x;
	NSInteger focus_y = window_focus_y;
	NSInteger win_x = window_focus_x - win_width / 2;
	NSInteger win_y = window_focus_y - win_height / 2;

	if (win_x < screenframe.origin.x)
		win_x = screenframe.origin.x;
	if (win_y < screenframe.origin.y)
		win_y = screenframe.origin.y;
	if (win_x + win_width > screenframe.origin.x + screenframe.size.width)
		win_x = screenframe.origin.x + screenframe.size.width - win_width;
	if (win_y + win_height > screenframe.origin.y + screenframe.size.height)
		win_y = screenframe.origin.y + screenframe.size.height - win_height;

	//	int width=win_width-borderwidth;
	//	int height=win_height-borderheight;
	//	[imageview setFocus:focus];

	[window setFrame:NSMakeRect(win_x, win_y, win_width, win_height) display:YES];
	//[window invalidateCursorRectsForView:imageview]; // just to make sure

	if (reset)
		[imageview setFocus:NSMakePoint(0, 0)];

	window_focus_x = focus_x; // make sure we remember the old position
	window_focus_y = focus_y;
}

// The zoom a newly shown image gets, following the settings.
- (CGFloat)standardZoom
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSSize maxsize = [self maxViewSize];

	BOOL shrink = [defaults boolForKey:XeeShrinkToFitKey];
	BOOL enlarge = [defaults boolForKey:XeeEnlargeToFitKey];
	BOOL remember = [defaults boolForKey:XeeRememberZoomKey];
	CGFloat savedzoom = [defaults floatForKey:XeeSavedZoomKey];

	CGFloat min_zoom = [self zoomToFitViewSize:maxsize];
	CGFloat standardzoom = remember ? savedzoom : 1;

	if (shrink && min_zoom < standardzoom) {
		standardzoom = min_zoom;
	}
	if (enlarge && min_zoom > standardzoom) {
		standardzoom = min_zoom;
	}
	return standardzoom;
}

- (void)setStandardImageSize
{
	BOOL rememberfocus = [[NSUserDefaults standardUserDefaults] boolForKey:XeeRememberFocusKey];
	zoom = [self standardZoom];
	[self setImageSize:[self viewPixelSizeForZoom:zoom] resetFocus:!rememberfocus];
}

// Screen pixels per point of the window: 2 on a Retina screen, 1 otherwise.
- (CGFloat)backingScale
{
	NSWindow *viewwindow = [imageview window];
	CGFloat scale = viewwindow ? [viewwindow backingScaleFactor] : [[NSScreen mainScreen] backingScaleFactor];
	return scale > 0 ? scale : 1;
}

// How many screen pixels one image pixel covers at 100% zoom: one, or one
// point (two pixels on a Retina screen) when the user chose so in the View menu.
- (CGFloat)actualSizeScale
{
	if ([[NSUserDefaults standardUserDefaults] boolForKey:XeeActualSizeInPointsKey])
		return [self backingScale];
	return 1;
}

// The size of the current image in screen pixels at the given zoom; the
// image view works in screen pixels.
- (NSSize)viewPixelSizeForZoom:(CGFloat)newzoom
{
	CGFloat scale = newzoom * [self actualSizeScale];
	// At least one pixel: long thin pictures would vanish when zoomed out.
	return NSMakeSize(fmax(1, floor(scale * (CGFloat)[currimage width] + 0.5)), fmax(1, floor(scale * (CGFloat)[currimage height] + 0.5)));
}

// The zoom at which the current image just fits into a view of the given
// size in points.
- (CGFloat)zoomToFitViewSize:(NSSize)size
{
	CGFloat pixelsperimagepixel = [self actualSizeScale];
	CGFloat backingscale = [self backingScale];
	CGFloat horizontal = size.width * backingscale / ((CGFloat)[currimage width] * pixelsperimagepixel);
	CGFloat vertical = size.height * backingscale / ((CGFloat)[currimage height] * pixelsperimagepixel);
	return fmin(horizontal, vertical);
}

@synthesize resizeBlocked = blocked;

- (void)setResizeBlockFromSender:(id)sender
{
	if (sender && [sender isKindOfClass:[NSToolbarItem class]])
		[self setResizeBlock:YES];
	else
		[self setResizeBlock:NO];
}

- (BOOL)isResizeBlocked
{
	switch ([[NSUserDefaults standardUserDefaults] integerForKey:@"windowResizing"]) {
		case 1:
			return blocked;
		case 2:
			return YES;
		default:
			return NO;
	}
}

- (NSSize)maxViewSize
{
	if (fullscreenwindow) {
		return [imageview bounds].size; // the screen without the thumbnail strip
	} else if ([self isResizeBlocked]) {
		return [imageview bounds].size;
	} else {
		NSSize screensize = [self availableScreenSpace].size;
		NSSize windowsize = [window frame].size;
		NSSize viewsize = [imageview bounds].size;

		return NSMakeSize(screensize.width - windowsize.width + viewsize.width, screensize.height - windowsize.height + viewsize.height);
	}
}

- (NSSize)minViewSize
{
	NSSize size = NSMakeSize(256, 128);

	// Keep the destination list usable: its rows plus the header with the buttons.
	if ([self isDestinationListOpen]) {
		NSInteger listheight = [destinationtable numberOfRows] * 19 + 40;
		if (size.height < listheight) {
			size.height = listheight;
		}
	}
	return size;
}

- (NSRect)availableScreenSpace
{
	// The destination pane is part of the window, so it counts as window border when the
	// window is sized to the image (see setImageSize:resetFocus:).
	return [[window screen] visibleFrame];
}

- (void)displayErrorMessage:(NSString *)title text:(NSString *)text
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];

	[alert setMessageText:title];
	[alert setInformativeText:text];
	[alert setAlertStyle:NSAlertStyleCritical];
	[alert addButtonWithTitle:NSLocalizedString(@"OK", "OK button")];

	[self performSelector:@selector(displayAlert:) withObject:alert afterDelay:0];
}

- (void)displayPossibleError:(NSError *)error
{
	if (error) {
		NSAlert *alert = [NSAlert alertWithError:error];
		[alert setAlertStyle:NSAlertStyleCritical];

		[self performSelector:@selector(displayAlert:) withObject:alert afterDelay:0];
	}
}

- (void)displayAlert:(NSAlert *)alert
{
	if (fullscreenwindow) {
		[alert runModal];
	} else {
		[alert beginSheetModalForWindow:window
					  completionHandler:^(NSModalResponse returnCode){
						  // do nothing
					  }];
	}
}

- (void)detachBackgroundTaskWithMessage:(NSString *)message selector:(SEL)selector target:(id)target object:(id)object
{
	NSDictionary *task = [NSDictionary dictionaryWithObjectsAndKeys:
										   message, @"message",
										   [NSValue valueWithPointer:selector], @"selector",
										   target, @"target",
										   object, @"object",
										   nil];
	[tasks addObject:task];

	[self retain];

	[NSThread detachNewThreadSelector:@selector(detachBackgroundTask:) toTarget:self withObject:task];

	[self updateStatusBar];
}

- (void)detachBackgroundTask:(NSDictionary *)task
{
	@autoreleasepool {

		@try {
			[[task objectForKey:@"target"]
				performSelector:[[task objectForKey:@"selector"] pointerValue]
					 withObject:[task objectForKey:@"object"]];
		} @catch (NSException *e) {
			NSLog(@"Error performing task \"%@\": %@", [task objectForKey:@"message"], e);
		}

		[tasks performSelectorOnMainThread:@selector(removeObject:) withObject:task waitUntilDone:YES];
		// The last release takes down the window, so it must happen on the main thread, too.
		[self performSelectorOnMainThread:@selector(finishBackgroundTask) withObject:nil waitUntilDone:NO];
	}
}

- (void)finishBackgroundTask
{
	[self updateStatusBar];
	[self release]; // retained in detachBackgroundTaskWithMessage:
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
	return [toolbaritems objectForKey:identifier];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
	return toolbaridentifiers;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
	return [NSArray arrayWithObjects:
						@"skip", @"end", @"zoom", @"anim", NSToolbarFlexibleSpaceItemIdentifier, @"auto", @"rotate",
						nil];
}

- (void)setupToolbarItems
{
	NSArray *items = [self makeToolbarItems];
	if (!items)
		return;

	NSEnumerator *enumerator;
	NSToolbarItem *item;

	[toolbaritems release];
	[toolbaridentifiers release];

	NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithCapacity:[items count]];
	enumerator = [items objectEnumerator];
	while (item = [enumerator nextObject])
		[dict setObject:item forKey:[item itemIdentifier]];
	toolbaritems = [[NSDictionary dictionaryWithDictionary:dict] retain];

	NSMutableArray *array = [NSMutableArray arrayWithCapacity:[items count] + 3];
	enumerator = [items objectEnumerator];
	while (item = [enumerator nextObject])
		[array addObject:[item itemIdentifier]];
	[array addObject:NSToolbarSpaceItemIdentifier];
	[array addObject:NSToolbarFlexibleSpaceItemIdentifier];
	toolbaridentifiers = [[NSArray arrayWithArray:array] retain];
}

- (NSArray *)makeToolbarItems
{
	NSMutableArray *array = [NSMutableArray array];

	XeeSegmentedItem *navitool = [XeeSegmentedItem itemWithIdentifier:@"navi"
																label:NSLocalizedString(@"Navigation", @"Navigation toolbar segment title")
														 paletteLabel:NSLocalizedString(@"Navigation", @"Navigation toolbar segment title")
															 segments:4];
	[navitool setSegment:0 imageName:@"tool/first" longLabel:NSLocalizedString(@"First Image", @"First Image toolbar button label") action:@selector(skipFirst:)];
	[navitool setSegment:1 imageName:@"tool/prev" longLabel:NSLocalizedString(@"Previous Image", @"Previous Image toolbar button label") action:@selector(skipPrev:)];
	[navitool setSegment:2 imageName:@"tool/next" longLabel:NSLocalizedString(@"Next Image", @"Next Image toolbar button label") action:@selector(skipNext:)];
	[navitool setSegment:3 imageName:@"tool/last" longLabel:NSLocalizedString(@"Last Image", @"Last Image toolbar button label") action:@selector(skipLast:)];
	[navitool setupView];
	[array addObject:navitool];

	XeeSegmentedItem *skiptool = [XeeSegmentedItem itemWithIdentifier:@"skip"
																label:NSLocalizedString(@"Prev Next", @"Prev/Next toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Prev/Next", @"Prev/Next toolbar segment title")
															 segments:2];
	[skiptool setSegment:0 imageName:@"tool/prev" longLabel:NSLocalizedString(@"Previous Image", @"Previous Image toolbar button label") action:@selector(skipPrev:)];
	[skiptool setSegment:1 imageName:@"tool/next" longLabel:NSLocalizedString(@"Next Image", @"Next Image toolbar button label") action:@selector(skipNext:)];
	[skiptool setupView];
	[array addObject:skiptool];

	XeeSegmentedItem *endtool = [XeeSegmentedItem itemWithIdentifier:@"end"
															   label:NSLocalizedString(@"First Last", @"First/Last toolbar segment label")
														paletteLabel:NSLocalizedString(@"First/Last", @"First/Last toolbar segment title")
															segments:2];
	[endtool setSegment:0 imageName:@"tool/first" longLabel:NSLocalizedString(@"First Image", @"First Image toolbar button label") action:@selector(skipFirst:)];
	[endtool setSegment:1 imageName:@"tool/last" longLabel:NSLocalizedString(@"Last Image", @"Last Image toolbar button label") action:@selector(skipLast:)];
	[endtool setupView];
	[array addObject:endtool];

	XeeSegmentedItem *zoomtool = [XeeSegmentedItem itemWithIdentifier:@"zoom"
																label:NSLocalizedString(@"Zoom", @"Zoom toolbar segment title")
														 paletteLabel:NSLocalizedString(@"Zoom", @"Zoom toolbar segment title")
															 segments:4];
	[zoomtool setSegment:0 imageName:@"tool/zoomin" longLabel:NSLocalizedString(@"Zoom In", @"Zoom In toolbar button label") action:@selector(zoomIn:)];
	[zoomtool setSegment:1 imageName:@"tool/zoomout" longLabel:NSLocalizedString(@"Zoom Out", @"Zoom Out toolbar button label") action:@selector(zoomOut:)];
	[zoomtool setSegment:2 imageName:@"tool/zoomactual" longLabel:NSLocalizedString(@"Actual Size", @"Actual Size toolbar button label") action:@selector(zoomActual:)];
	[zoomtool setSegment:3 imageName:@"tool/zoomfit" longLabel:NSLocalizedString(@"Fit On Screen", @"Fit On Screen toolbar button label") action:@selector(zoomFit:)];
	[zoomtool setupView];
	[array addObject:zoomtool];

	XeeSegmentedItem *animtool = [XeeSegmentedItem itemWithIdentifier:@"anim"
																label:NSLocalizedString(@"Animation", @"Animation toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Animation And Frames", @"Animation toolbar segment title")
															 segments:3];
	[animtool setSegment:0 imageName:@"tool/anim" longLabel:NSLocalizedString(@"Toggle Animation", @"Toggle Animation toolbar button label") action:@selector(toggleAnimation:)];
	[animtool setSegment:1 imageName:@"tool/prevframe" longLabel:NSLocalizedString(@"Previous Frame", @"Previous toolbar button label") action:@selector(frameSkipPrev:)];
	[animtool setSegment:2 imageName:@"tool/nextframe" longLabel:NSLocalizedString(@"Next Frame", @"Next Frame toolbar button label") action:@selector(frameSkipNext:)];
	[animtool setupView];
	[array addObject:animtool];

	XeeSegmentedItem *autotool = [XeeSegmentedItem itemWithIdentifier:@"auto"
																label:NSLocalizedString(@"Auto Orientation", @"Auto orientation toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Automatic Orientation", @"Auto orientation toolbar segment title")
															 segments:1];
	[autotool setSegment:0 imageName:@"tool/autorot" longLabel:NSLocalizedString(@"Automatic Orientation", @"Automatic Orientation toolbar button label") action:@selector(autoRotate:)];
	[autotool setupView];
	[array addObject:autotool];

	XeeSegmentedItem *rotatetool = [XeeSegmentedItem itemWithIdentifier:@"rotate"
																  label:NSLocalizedString(@"Rotation", @"Rotation segment label")
														   paletteLabel:NSLocalizedString(@"Rotation", @"Rotation toolbar segment title")
															   segments:3];
	[rotatetool setSegment:0 imageName:@"tool/cw" longLabel:NSLocalizedString(@"Rotate Clockwise", @"Rotate Clockwise toolbar button label") action:@selector(rotateCW:)];
	[rotatetool setSegment:1 imageName:@"tool/ccw" longLabel:NSLocalizedString(@"Rotate Counter-clockwise", @"Rotate Counter-clockwise toolbar button label") action:@selector(rotateCCW:)];
	[rotatetool setSegment:2 imageName:@"tool/flip" longLabel:NSLocalizedString(@"Rotate 180", @"Rotate 180 toolbar button label") action:@selector(rotate180:)];
	[rotatetool setupView];
	[array addObject:rotatetool];

	XeeSegmentedItem *croppingtool = [XeeToolItem itemWithIdentifier:@"crop"
															   label:NSLocalizedString(@"Crop", @"Cropping segment label")
														paletteLabel:NSLocalizedString(@"Crop Tool", @"Cropping toolbar segment title")
														   imageName:@"tool/crop"
														   longLabel:NSLocalizedString(@"Crop Tool", @"Crop Tool toolbar button label")
															  action:@selector(crop:)
													  activeSelector:@selector(isCropping)
															  target:self];
	[array addObject:croppingtool];

	XeeSegmentedItem *deletetool = [XeeSegmentedItem itemWithIdentifier:@"delete"
																  label:@""
														   paletteLabel:NSLocalizedString(@"Delete file", @"Delete file toolbar segment title")
															   segments:1];
	[deletetool setSegment:0
					 label:NSLocalizedString(@"Delete", @"Delete file toolbar button")
				 longLabel:NSLocalizedString(@"Delete file", @"Delete file toolbar button label")
					action:@selector(askAndDelete:)];
	[deletetool setupView];
	[array addObject:deletetool];

	XeeSegmentedItem *renametool = [XeeSegmentedItem itemWithIdentifier:@"rename"
																  label:@""
														   paletteLabel:NSLocalizedString(@"Rename file", @"Rename file toolbar segment title")
															   segments:1];
	[renametool setSegment:0
					 label:NSLocalizedString(@"Rename", @"Rename file toolbar button")
				 longLabel:NSLocalizedString(@"Rename file", @"Rename file toolbar button label")
					action:@selector(renameFileFromMenu:)];
	[renametool setupView];
	[array addObject:renametool];

	XeeSegmentedItem *copytool = [XeeSegmentedItem itemWithIdentifier:@"copy"
																label:@""
														 paletteLabel:NSLocalizedString(@"File Handling", @"Copy/move toolbar segment title")
															 segments:2];
	[copytool setSegment:0
				   label:NSLocalizedString(@"Copy file", @"Copy file toolbar button label")
			   longLabel:NSLocalizedString(@"Copy", @"Copy file toolbar button")
				  action:@selector(copyFile:)];
	[copytool setSegment:1
				   label:NSLocalizedString(@"Move file", @"Move file toolbar button label")
			   longLabel:NSLocalizedString(@"Move", @"Move file toolbar button")
				  action:@selector(moveFile:)];
	[copytool setupView];
	[array addObject:copytool];

	return array;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	return [self validateAction:[item action]];
}

- (BOOL)validateAction:(SEL)action
{
	NSInteger count = [source numberOfImages];
	NSInteger curr = [source indexOfCurrentImage];
	BOOL wrap = [[NSUserDefaults standardUserDefaults] boolForKey:XeeWrapImageBrowsingKey];

	if (action == @selector(toggleStatusBar:))
		return fullscreenwindow ? NO : YES;

	else if (action == @selector(save:))
		return imageedits > 0 && currimage && ![currimage needsLoading] &&
			   ([currimage losslessSaveFlags] & (XeeCanOverwriteLosslesslyFlag | XeeNotActuallyLosslessFlag)) ==
				   XeeCanOverwriteLosslesslyFlag &&
			   [source canSaveCurrentImage];
	else if (action == @selector(saveAs:))
		return currimage && ![currimage needsLoading];
	else if (action == @selector(toggleAnimation:))
		return currimage && [currimage animated];
	else if (action == @selector(frameSkipNext:) ||
			 action == @selector(frameSkipPrev:))
		return currimage && [currimage frames] > 1;
	else if (action == @selector(zoomIn:))
		return currimage && zoom < XeeZoomLevels[XeeNumberOfZoomLevels - 1];
	else if (action == @selector(zoomOut:))
		return currimage && zoom > XeeZoomLevels[0];
	else if (action == @selector(zoomActual:))
		return currimage && zoom != 1;
	else if (action == @selector(zoomFit:))
		return currimage ? YES : NO; //eek, no proper validation
	else if (action == @selector(rotateCW:) ||
			 action == @selector(rotateCCW:) ||
			 action == @selector(rotate180:) ||
			 action == @selector(rotateActual:) ||
			 action == @selector(mirrorHorizontal:) ||
			 action == @selector(mirrorVertical:) ||
			 action == @selector(crop:))
		return currimage ? YES : NO;
	else if (action == @selector(autoRotate:))
		return currimage && [currimage correctOrientation] != XeeUnknownTransformation;

	else if (action == @selector(skipNext:) ||
			 action == @selector(skip10Forward:) ||
			 action == @selector(skip100Forward:) ||
			 action == @selector(skipLast:))
		return count > 1 && (curr != count - 1 || wrap);
	else if (action == @selector(skipPrev:) ||
			 action == @selector(skip10Back:) ||
			 action == @selector(skip100Back:) ||
			 action == @selector(skipFirst:))
		return count > 1 && (curr != 0 || wrap);
	else if (action == @selector(skipRandom:) ||
			 action == @selector(skipRandomPrev:))
		return count > 1;
	else if (action == @selector(setSortOrder:) || action == @selector(toggleSortReversed:))
		return [source canSort];

	else if (action == @selector(revealInFinder:))
		return [window representedFilename] ? YES : NO;
	else if (action == @selector(renameFileFromMenu:))
		return [source canRenameCurrentImage];
	else if (action == @selector(renameAllFiles:))
		return [source canRenameCurrentImage] && count > 0 && !fullscreenwindow;
	else if (action == @selector(deleteFileFromMenu:) ||
			 action == @selector(askAndDelete:))
		return [source canDeleteCurrentImage];
	else if (action == @selector(printFileFromMenu:))
		return currimage ? YES : NO;
	else if (action == @selector(moveFile:))
		return [source canMoveCurrentImage] && !fullscreenwindow;
	else if (action == @selector(copyFile:))
		return [source canCopyCurrentImage] && !fullscreenwindow;
	else if (action == @selector(launchAppFromMenu:))
		return currimage && [currimage filename];
	else if (action == @selector(launchDefaultEditor:))
		return currimage && [currimage filename] && [maindelegate defaultEditor];
	else if (action == @selector(getInfo:))
		return currimage ? YES : NO;
	else
		return YES;
}

- (void)updateStatusBar
{
	[statusbar setNeedsDisplay:YES];

	[statusbar removeAllCells];

	if ([source indexOfCurrentImage] == NSNotFound) {
		[statusbar addEntry:NSLocalizedString(@"No images available", @"Status bar message when no images are available")
				 imageNamed:@"message"];
		return;
	}

	if ([source canBrowse]) {
		[statusbar addEntry:
					   [NSString stringWithFormat:@"%ld/%ld", (long)[source indexOfCurrentImage] + 1, (long)[source numberOfImages]]
					  image:[source icon]];
	}

	if (currimage) {
		[statusbar addEntry:
					   [NSString stringWithFormat:@"%d%%", (int)(zoom * 100)]
				 imageNamed:@"zoom"];

		if ([currimage frames] > 1) {
			[statusbar addEntry:
						   [NSString stringWithFormat:@"%ld/%ld", (long)[currimage frame] + 1, (long)[currimage frames]]
					 imageNamed:@"frames"];
		}

		[statusbar addEntry:
					   [NSString stringWithFormat:@"%ldx%ld", (long)[currimage width], (long)[currimage height]]
				 imageNamed:@"size"];

		[statusbar addEntry:currimage.depth image:currimage.depthIcon];
	}

	[statusbar addEntry:XeeDescribeSize([source sizeOfCurrentImage]) imageNamed:@"filesize"];

	NSDate *date = [source dateOfCurrentImage];
	if (date) {
		[statusbar addEntry:XeeDescribeDate(date)];
	}

	if (currimage && [currimage filename]) {
		[statusbar addEntry:currimage.format image:currimage.icon];
	}

	if (!currimage) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Couldn't display file \"%@\".", @"Statusbar message when image loading fails to even identify a file"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"error"];
	} else if ([tasks count]) {
		[statusbar addEntry:[[tasks objectAtIndex:0] objectForKey:@"message"] imageNamed:@"message"];
	} else if ([currimage failed]) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Error loading image \"%@\".", @"Statusbar message when image loading fails"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"error"];
	} else if ([currimage needsLoading]) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Loading \"%@\"...", @"Statusbar message while loading"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"message"];
	} else if ([self isCropping]) {
		NSRect crop = [currimage croppingRect];
		NSRect currcrop = [croptool croppingRect];
		int left = crop.origin.x + currcrop.origin.x;
		int width = currcrop.size.width;
		int right = [currimage fullWidth] - currcrop.size.width - crop.origin.x - currcrop.origin.x;
		int top = crop.origin.y + currcrop.origin.y;
		int height = currcrop.size.height;
		int bottom = [currimage fullHeight] - currcrop.size.height - crop.origin.y - currcrop.origin.y;
		[statusbar addEntry:[NSString stringWithFormat:@"\u2194%d \u2195%d \u21f1%d,%d \u21f2%d,%d",
													   width, height, left, top, right, bottom]];
	} else {
		[statusbar addEntry:[source descriptiveNameOfCurrentImage]];
	}
}

- (void)setStatusBarHidden:(BOOL)hidden
{
	[statusbar setHidden:hidden];
	[self layoutContentView];
}

// Places the parts of the window's content from the bottom up: the status bar, the
// thumbnail strip, and the image in the rest.
- (void)layoutContentView
{
	NSRect bounds = [[statusbar superview] bounds];
	CGFloat bottom = [statusbar isHidden] ? 0 : [statusbar frame].size.height + 1;

	if (thumbnailstrip) {
		CGFloat stripheight = [XeeThumbnailStrip stripHeight];
		[thumbnailstrip setFrame:NSMakeRect(0, bottom, bounds.size.width, stripheight)];
		bottom += stripheight;
	}

	NSRect imageframe = NSMakeRect(0, bottom, bounds.size.width, MAX(bounds.size.height - bottom, 0));
	if (fullscreenwindow)
		savedframe = imageframe; // the image view is in the other window
	else
		[imageview setFrame:imageframe];
	[imageview setDrawResizeCorner:bottom == 0];
}

- (BOOL)isStatusBarHidden
{
	return [statusbar isHidden];
}

- (IBAction)toggleStatusBar:(id)sender
{
	BOOL newstate = ![statusbar isHidden];

	[[NSUserDefaults standardUserDefaults] setBool:newstate forKey:XeeHideStatusBarKey];

	[[NSNotificationCenter defaultCenter]
		postNotificationName:XeeSetStatusBarHiddenNotification
					  object:[NSNumber numberWithBool:newstate]];
}

- (BOOL)isThumbnailStripShown
{
	return (fullscreenwindow ? fullscreenthumbnailstrip : thumbnailstrip) != nil;
}

- (void)setThumbnailStripShown:(BOOL)shown
{
	if (shown == (thumbnailstrip != nil) || !statusbar) // without one, the window is closing
		return;

	BOOL usesstandardzoom = currimage && zoom == [self standardZoom];

	// Make the window higher or lower by the strip, so that the image keeps its size.
	CGFloat stripheight = [XeeThumbnailStrip stripHeight];
	if (![self isResizeBlocked] && ![window isZoomed]) {
		NSRect screenframe = [self availableScreenSpace];
		NSRect windowframe = [window frame];
		CGFloat top = NSMaxY(windowframe);
		windowframe.size.height += shown ? stripheight : -stripheight;
		windowframe.size.height = MIN(windowframe.size.height, screenframe.size.height);
		windowframe.origin.y = MAX(top - windowframe.size.height, NSMinY(screenframe));
		[window setFrame:windowframe display:NO];
	}

	if (shown) {
		thumbnailstrip = [self newThumbnailStripInView:[statusbar superview]];
	} else {
		[self removeThumbnailStrip:&thumbnailstrip];
	}
	[self layoutContentView];

	// At the edge of the screen the image got less room, or gets it back.
	if (usesstandardzoom && zoom != [self standardZoom])
		[self setStandardImageSize];

	[thumbnailstrip setImageSource:source]; // last, as it scrolls to the current image
}

// The strip in full screen has a setting of its own. It takes its room from the image.
- (void)setFullScreenThumbnailStripShown:(BOOL)shown
{
	if (!fullscreenwindow || !statusbar || shown == (fullscreenthumbnailstrip != nil))
		return;

	BOOL usesstandardzoom = currimage && zoom == [self standardZoom];

	NSView *contentview = [fullscreenwindow contentView];
	NSRect imageframe = [contentview bounds];
	if (shown) {
		fullscreenthumbnailstrip = [self newThumbnailStripInView:contentview];
		imageframe.origin.y += [XeeThumbnailStrip stripHeight];
		imageframe.size.height -= [XeeThumbnailStrip stripHeight];
	} else {
		[self removeThumbnailStrip:&fullscreenthumbnailstrip];
	}
	[imageview setFrame:imageframe];

	if (usesstandardzoom)
		[self setStandardImageSize];

	[fullscreenthumbnailstrip setImageSource:source]; // last, as it scrolls to the current image
}

// Adds a strip to the bottom of a view. It still needs an image source.
- (XeeThumbnailStrip *)newThumbnailStripInView:(NSView *)view
{
	NSRect frame = NSMakeRect(0, 0, [view bounds].size.width, [XeeThumbnailStrip stripHeight]);
	XeeThumbnailStrip *strip = [[XeeThumbnailStrip alloc] initWithFrame:frame];
	[strip setTarget:self];
	[strip setAction:@selector(thumbnailClicked:)];
	[view addSubview:strip];
	return strip;
}

- (void)removeThumbnailStrip:(XeeThumbnailStrip **)strip
{
	[*strip setTarget:nil];
	[*strip setImageSource:nil];
	[*strip removeFromSuperview];
	[*strip release];
	*strip = nil;
}

- (IBAction)toggleThumbnails:(id)sender
{
	// All windows observe these settings.
	[[NSUserDefaults standardUserDefaults] setBool:![self isThumbnailStripShown]
											forKey:fullscreenwindow ? XeeShowThumbnailsFullScreenKey : XeeShowThumbnailsKey];
}

- (void)thumbnailClicked:(XeeThumbnailStrip *)strip
{
	NSInteger index = [strip clickedIndex];
	if (index == [source indexOfCurrentImage])
		return;
	[self setResizeBlock:YES]; // keep the strip in place under the mouse, if the settings allow it
	[source pickImageAtIndex:index];
	[self setResizeBlock:NO];
}

- (void)setDrawerEnableState
{
	BOOL cancopy = [source canCopyCurrentImage];
	BOOL canmove = [source canMoveCurrentImage];

	if (cancopy && canmove) {
		[drawerseg setEnabled:YES forSegment:0];
		[drawerseg setEnabled:YES forSegment:1];
	} else if (cancopy) {
		[drawerseg setSelectedSegment:0];
		[drawerseg setEnabled:YES forSegment:0];
		[drawerseg setEnabled:NO forSegment:1];
	} else if (canmove) {
		[drawerseg setSelectedSegment:1];
		[drawerseg setEnabled:NO forSegment:0];
		[drawerseg setEnabled:YES forSegment:1];
	} else {
		[drawerseg setEnabled:NO forSegment:0];
		[drawerseg setEnabled:NO forSegment:1];
		[self setDestinationListOpen:NO];
	}
}

- (IBAction)fullScreen:(id)sender
{
	if (!fullscreenwindow) {
		fullscreenwindow = [[XeeFullScreenWindow alloc] initWithContentRect:[[window screen] frame]
																  styleMask:NSWindowStyleMaskBorderless
																	backing:NSBackingStoreBuffered
																	  defer:YES];
		[fullscreenwindow setDelegate:self];
		[fullscreenwindow setAcceptsMouseMovedEvents:YES];

		[window orderOut:nil];

		savedsuperview = [imageview superview];
		savedframe = [imageview frame];
		[imageview removeFromSuperview];
		[[fullscreenwindow contentView] addSubview:imageview];
		[fullscreenwindow makeFirstResponder:imageview];

		imageview.frame = [[fullscreenwindow contentView] bounds];
		[fullscreenwindow setFrame:[[window screen] frame] display:NO];
		[self setFullScreenThumbnailStripShown:[[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsFullScreenKey]];

		NSMenu *menu = [[NSApplication sharedApplication] mainMenu];
		[[menu itemAtIndex:0] setTitle:@"Xee"]; // eek, hack!
		[imageview setMenu:menu];

		[[maindelegate propertiesController] setFullscreenMode:YES];
		SetSystemUIMode(kUIModeAllHidden, kUIOptionAutoShowMenuBar);

		[self setStandardImageSize];
		[imageview updateDrawableSize];
		[fullscreenwindow makeKeyAndOrderFront:nil];

		[imageview setCursorShouldHide:YES];
	} else {
		[fullscreenwindow orderOut:nil];
		[self removeThumbnailStrip:&fullscreenthumbnailstrip];

		[imageview removeFromSuperview];
		[savedsuperview addSubview:imageview];
		[window makeFirstResponder:imageview];

		[imageview setFrame:savedframe];

		[imageview setMenu:nil];

		[[maindelegate propertiesController] setFullscreenMode:NO];
		SetSystemUIMode(kUIModeNormal, 0);

		[fullscreenwindow release];
		fullscreenwindow = nil;

		[self setStandardImageSize];
		[thumbnailstrip showCurrentImage]; // it did not follow the browsing in full screen
		[window makeKeyAndOrderFront:nil];

		// When the menu bar and the Dock are back a moment later, AppKit returns the window to
		// the frame it had before full screen, which may not fit the image shown now.
		fitafterscreenchange = YES;
		[self performSelector:@selector(stopWaitingForScreenChange) withObject:nil afterDelay:2];

		[imageview setCursorShouldHide:NO];
	}
	autofullscreen = NO;
}

- (void)screenParametersDidChange:(NSNotification *)notification
{
	if (fitafterscreenchange && !fullscreenwindow)
		[self setStandardImageSize];
}

- (void)stopWaitingForScreenChange
{
	fitafterscreenchange = NO;
}

- (void)autoFullScreen
{
	if ([[NSUserDefaults standardUserDefaults] boolForKey:XeeAutoFullscreenKey]) {
		[self fullScreen:nil];
		autofullscreen = YES;
	}
}

- (IBAction)confirm:(id)sender
{
	if ([self isCropping]) {
		[self crop:nil];
	} else if (destinationtable && [window firstResponder] == destinationtable) {
		// Return is a shortcut for this action, so it never gets to the list itself.
		[self destinationListClick:destinationtable];
	}
}

- (IBAction)cancel:(id)sender
{
	if ([self isCropping]) {
		[imageview setTool:movetool];
	} else if (fullscreenwindow) {
		if (autofullscreen) {
			[self dismantle];
		} else {
			[self fullScreen:nil];
		}
	} else if ([[maindelegate propertiesController] closeIfOpen]) {
		return;
	} else if ([self isDestinationListOpen]) {
		[self setDestinationListOpen:NO];
	} else {
		[[[NSApplication sharedApplication] keyWindow] performClose:nil];
	}
}

@end

@implementation XeeFullScreenWindow

- (BOOL)canBecomeKeyWindow
{
	return YES;
}

- (BOOL)canBecomeMainWindow
{
	return YES;
}

@end
