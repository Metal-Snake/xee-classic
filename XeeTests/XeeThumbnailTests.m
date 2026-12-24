//
//  XeeThumbnailTests.m
//  XeeTests
//
//  The strip with the thumbnails of all images below the image.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "XeeArchiveSource.h"
#import "XeeController.h"
#import "XeeDelegate.h"
#import "XeeDirectorySource.h"
#import "XeeFSRef.h"
#import "XeePDFSource.h"
#import "XeePrefKeys.h"
#import "XeeStatusBar.h"
#import "XeeTestHelpers.h"
#import "XeeThumbnailStrip.h"
#import "XeeView.h"

@interface XeeThumbnailTests : XCTestCase {
	NSString *folder;
	XeeController *controller;
	id savedshown, savedfullscreen; // the settings of the user running the tests
}
@end

static id XeeInstanceVariable(id object, const char *name)
{
	return object_getIvar(object, class_getInstanceVariable([object class], name));
}

@implementation XeeThumbnailTests

- (void)setUp
{
	NSDictionary *settings = [[NSUserDefaults standardUserDefaults] persistentDomainForName:[[NSBundle mainBundle] bundleIdentifier]];
	savedshown = [settings[XeeShowThumbnailsKey] retain];
	savedfullscreen = [settings[XeeShowThumbnailsFullScreenKey] retain];
	[[NSUserDefaults standardUserDefaults] setBool:NO forKey:XeeShowThumbnailsFullScreenKey];
	[self setShown:NO];
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (void)tearDown
{
	if (controller) {
		[[controller window] orderOut:nil];
		[controller performSelector:@selector(dismantle)]; // what closing the window does
		[self runMainLoop:0.2];
	}
	[[NSUserDefaults standardUserDefaults] setObject:savedshown forKey:XeeShowThumbnailsKey]; // nil removes it
	[[NSUserDefaults standardUserDefaults] setObject:savedfullscreen forKey:XeeShowThumbnailsFullScreenKey];
	[savedshown release];
	[savedfullscreen release];
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
}

- (void)setShown:(BOOL)shown
{
	[[NSUserDefaults standardUserDefaults] setBool:shown forKey:XeeShowThumbnailsKey];
}

- (void)runMainLoop:(NSTimeInterval)seconds
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

- (NSString *)testFile:(NSString *)name
{
	return [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
}

// Writes a picture with a red left and a blue right half. An orientation of 6 means that it
// has to be turned clockwise to be upright.
- (NSString *)writePicture:(NSString *)name width:(int)width height:(int)height orientation:(int)orientation
{
	CGColorSpaceRef colourspace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, colourspace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(0, 0, width / 2, height));
	CGContextSetRGBFillColor(context, 0, 0, 1, 1);
	CGContextFillRect(context, CGRectMake(width / 2, 0, width - width / 2, height));
	CGImageRef image = CGBitmapContextCreateImage(context);

	NSString *path = [folder stringByAppendingPathComponent:name];
	CFStringRef type = [[name pathExtension] isEqual:@"jpg"] ? CFSTR("public.jpeg") : CFSTR("public.png");
	CGImageDestinationRef destination = CGImageDestinationCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], type, 1, NULL);
	CGImageDestinationAddImage(destination, image,
							   (CFDictionaryRef) @{(id)kCGImagePropertyOrientation : @(orientation)});
	XCTAssertTrue(CGImageDestinationFinalize(destination));
	CFRelease(destination);
	CGImageRelease(image);
	CGContextRelease(context);
	CGColorSpaceRelease(colourspace);
	return path;
}

- (void)openWindowWith:(NSString *)path
{
	XeeDelegate *application = (XeeDelegate *)[NSApp delegate];
	[application application:NSApp openFile:path];
	controller = XeeInstanceVariable(application, "windowcontroller"); // of the last window opened
	XCTAssertNotNil(controller);
	[self runMainLoop:0.3];
}

- (XeeThumbnailStrip *)strip
{
	return XeeInstanceVariable(controller, "thumbnailstrip");
}

- (NSImageView *)imageViewOfItem:(NSInteger)index
{
	return [[[[self strip] collectionView] itemAtIndex:index] imageView];
}

// The pictures of these tests are 3 to 2, unlike the icons shown at first.
- (BOOL)waitForThumbnailOfItem:(NSInteger)index
{
	for (int attempt = 0; attempt < 40; attempt++) {
		NSSize size = [[[self imageViewOfItem:index] image] size];
		if (size.height > 0 && fabs(size.width / size.height - 1.5) < 0.01)
			return YES;
		[self runMainLoop:0.05];
	}
	return NO;
}

- (NSImage *)thumbnailOfFile:(NSString *)path
{
	XeeDirectoryEntry *entry = [XeeDirectoryEntry entryWithRef:[XeeFSRef refForPath:path]];
	return [XeeThumbnailStrip makeThumbnailOfEntry:entry pixelSize:100];
}

#pragma mark Making thumbnails

- (void)testThumbnailsOfFormatsOnlyXeeReads
{
	for (NSString *name in @[ @"ilbm_good.iff", @"maya_good.iff", @"pcx_good.pcx", @"pict_good.pict",
			 @"pnm_good.pgm", @"psd_good.psd", @"xpm_comments.xpm", @"dreamcast_small_palette.pvr" ]) {
		XeeImage *image = [XeeImage imageForFilename:[self testFile:[@"broken" stringByAppendingPathComponent:name]]];
		while ([image needsLoading])
			[image runLoader];
		BOOL readable = image && ![image failed];
		NSImage *thumbnail = [self thumbnailOfFile:[self testFile:[@"broken" stringByAppendingPathComponent:name]]];
		XCTAssertEqual(thumbnail != nil, readable, @"%@", name);
		if (thumbnail)
			XCTAssertEqualWithAccuracy([thumbnail size].width / [thumbnail size].height,
									   (double)[image width] / [image height], 0.1, @"%@", name);
	}
	XCTAssertNotNil([self thumbnailOfFile:[self testFile:@"broken/pcx_good.pcx"]]);
	XCTAssertNotNil([self thumbnailOfFile:[self testFile:@"broken/ilbm_good.iff"]]);
}

- (void)testThumbnailsOfBrokenFiles
{
	NSString *text = [folder stringByAppendingPathComponent:@"text.png"];
	[@"no picture" writeToFile:text atomically:YES encoding:NSUTF8StringEncoding error:NULL];
	XCTAssertNil([self thumbnailOfFile:text]);
	NSString *broken = [self testFile:@"broken"];
	for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:broken error:NULL])
		[self thumbnailOfFile:[broken stringByAppendingPathComponent:name]]; // must not crash
}

- (void)testThumbnailsOfImagesInsidePDF
{
	XeePDFSource *source = [[[XeePDFSource alloc] initWithFile:[self testFile:@"broken/pdf_good.pdf"]] autorelease];
	[source start];
	XCTAssertGreaterThan([source numberOfImages], 0);
	XeeListEntry *entry = [source entryAtIndex:0];
	XCTAssertNil([entry extractedPath]);
	XCTAssertNotNil([XeeThumbnailStrip makeThumbnailOfEntry:entry pixelSize:100]);
	XCTAssertNil([source entryAtIndex:[source numberOfImages]]);
	XCTAssertNil([source entryAtIndex:-1]);
	[source stop];
}

- (void)testSizeAndOrientation
{
	NSString *wide = [self writePicture:@"wide.jpg" width:400 height:200 orientation:6];
	// For this test only; the argument domain is not saved.
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSDictionary *arguments = [[[defaults volatileDomainForName:NSArgumentDomain] copy] autorelease];
	[defaults setVolatileDomain:@{XeeUseOrientationKey : @NO} forName:NSArgumentDomain];
	XCTAssertEqualObjects(NSStringFromSize([[self thumbnailOfFile:wide] size]), @"{100, 50}");
	[defaults setVolatileDomain:@{XeeUseOrientationKey : @YES} forName:NSArgumentDomain];
	XCTAssertEqualObjects(NSStringFromSize([[self thumbnailOfFile:wide] size]), @"{50, 100}");
	[defaults setVolatileDomain:arguments ?: @{} forName:NSArgumentDomain];

	NSString *small = [self writePicture:@"small.png" width:20 height:10 orientation:1];
	XCTAssertTrue(NSEqualSizes([[self thumbnailOfFile:small] size], NSMakeSize(20, 10)), @"must not be enlarged");
}

- (void)testIdentifierChangesWithTheFile
{
	NSString *path = [self writePicture:@"a.png" width:20 height:10 orientation:1];
	NSString *before = [[XeeDirectoryEntry entryWithRef:[XeeFSRef refForPath:path]] thumbnailIdentifier];
	XCTAssertEqualObjects([[XeeDirectoryEntry entryWithRef:[XeeFSRef refForPath:path]] thumbnailIdentifier], before);
	[[NSFileManager defaultManager] setAttributes:@{NSFileModificationDate : [NSDate dateWithTimeIntervalSinceNow:-100]}
									 ofItemAtPath:path
											error:NULL];
	XCTAssertNotEqualObjects([[XeeDirectoryEntry entryWithRef:[XeeFSRef refForPath:path]] thumbnailIdentifier], before);
}

#pragma mark In the window

- (void)testStripInTheWindow
{
	for (int i = 0; i < 40; i++)
		[self writePicture:[NSString stringWithFormat:@"%02d.png", i] width:300 height:200 orientation:1];
	[self openWindowWith:folder];

	NSWindow *window = [controller window];
	XeeView *imageview = XeeInstanceVariable(controller, "imageview");
	XeeStatusBar *statusbar = XeeInstanceVariable(controller, "statusbar");
	NSRect imageframe = [imageview frame], windowframe = [window frame];
	CGFloat stripheight = [XeeThumbnailStrip stripHeight];
	XCTAssertNil([self strip]);

	// The strip gets a place of its own; the image keeps its size.
	[controller toggleThumbnails:nil];
	XCTAssertTrue([controller isThumbnailStripShown]);
	XCTAssertTrue([[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsKey]);
	XCTAssertEqual([window frame].size.height, windowframe.size.height + stripheight);
	XCTAssertEqual([window frame].size.width, windowframe.size.width);
	XCTAssertTrue(NSEqualSizes([imageview frame].size, imageframe.size));
	XCTAssertEqual(NSMinY([[self strip] frame]), [statusbar frame].size.height + 1);
	XCTAssertEqual(NSMaxY([[self strip] frame]), NSMinY([imageview frame]));

	// Without the status bar it moves down.
	[controller setStatusBarHidden:YES];
	XCTAssertEqual(NSMinY([[self strip] frame]), 0);
	XCTAssertEqual(NSMinY([imageview frame]), stripheight);
	[controller setStatusBarHidden:NO];
	XCTAssertEqual(NSMaxY([[self strip] frame]), NSMinY([imageview frame]));

	// It shows all images and follows the current one.
	NSCollectionView *thumbnails = [[self strip] collectionView];
	XeeImageSource *source = [controller imageSource];
	XCTAssertEqual([thumbnails numberOfItemsInSection:0], 40);
	XCTAssertEqualObjects([thumbnails selectionIndexPaths], [NSSet setWithObject:[NSIndexPath indexPathForItem:0 inSection:0]]);
	XCTAssertTrue([self waitForThumbnailOfItem:0]);
	XCTAssertEqual([thumbnails frame].size.height, stripheight - 1, @"a scroller takes room");
	[source pickImageAtIndex:30];
	[self runMainLoop:0.1];
	NSIndexPath *current = [NSIndexPath indexPathForItem:30 inSection:0];
	XCTAssertEqualObjects([thumbnails selectionIndexPaths], [NSSet setWithObject:current]);
	XCTAssertTrue(NSContainsRect([thumbnails visibleRect], [[thumbnails layoutAttributesForItemAtIndexPath:current] frame]));
	XCTAssertTrue([self waitForThumbnailOfItem:30]);

	// A new file changes the list, but does not scroll the strip.
	[thumbnails scrollToItemsAtIndexPaths:[NSSet setWithObject:[NSIndexPath indexPathForItem:0 inSection:0]]
						   scrollPosition:NSCollectionViewScrollPositionLeft];
	CGFloat scrolled = [thumbnails visibleRect].origin.x;
	[self writePicture:@"99.png" width:300 height:200 orientation:1];
	for (int attempt = 0; attempt < 60 && [source numberOfImages] < 41; attempt++)
		[self runMainLoop:0.05];
	[self runMainLoop:0.1];
	XCTAssertEqual([thumbnails numberOfItemsInSection:0], 41);
	XCTAssertEqual([thumbnails visibleRect].origin.x, scrolled);

	[controller toggleThumbnails:nil];
	XCTAssertNil([self strip]);
	XCTAssertTrue(NSEqualSizes([window frame].size, windowframe.size));
	XCTAssertTrue(NSEqualRects([imageview frame], imageframe));
}

- (void)testClickShowsTheImage
{
	for (int i = 0; i < 5; i++)
		[self writePicture:[NSString stringWithFormat:@"%d.png", i] width:300 height:200 orientation:1];
	[self setShown:YES];
	[self openWindowWith:folder];
	NSCollectionView *thumbnails = [[self strip] collectionView];

	// What AppKit does on a click. It ignores real ones here, as the test app is not in front.
	for (NSNumber *index in @[ @2, @4, @1 ]) {
		NSSet *clicked = [NSSet setWithObject:[NSIndexPath indexPathForItem:[index integerValue] inSection:0]];
		[thumbnails setSelectionIndexPaths:clicked];
		[[self strip] collectionView:thumbnails didSelectItemsAtIndexPaths:clicked];
		[self runMainLoop:0.1];
		XCTAssertEqual([[controller imageSource] indexOfCurrentImage], [index integerValue]);
		XCTAssertEqualObjects([thumbnails selectionIndexPaths], clicked);
	}
	XCTAssertFalse([thumbnails acceptsFirstResponder], @"takes the keyboard");
}

- (void)testStripInFullScreen
{
	for (int i = 0; i < 5; i++)
		[self writePicture:[NSString stringWithFormat:@"%d.png", i] width:300 height:200 orientation:1];
	[self setShown:YES];
	[self openWindowWith:folder];
	NSRect windowframe = [[controller window] frame];
	XeeThumbnailStrip *windowstrip = [self strip];
	XeeView *imageview = XeeInstanceVariable(controller, "imageview");
	NSRect imageframe = [imageview frame];
	CGFloat stripheight = [XeeThumbnailStrip stripHeight];

	// Full screen has a setting of its own.
	[controller fullScreen:nil];
	NSRect screen = [[(NSWindow *)[controller fullScreenWindow] contentView] bounds];
	XCTAssertFalse([controller isThumbnailStripShown]);
	XCTAssertTrue(NSEqualRects([imageview frame], screen));
	[controller toggleThumbnails:nil];
	XCTAssertTrue([controller isThumbnailStripShown]);
	XeeThumbnailStrip *strip = XeeInstanceVariable(controller, "fullscreenthumbnailstrip");
	XCTAssertEqual([strip window], (NSWindow *)[controller fullScreenWindow]);
	XCTAssertEqual(NSMinY([strip frame]), 0);
	XCTAssertEqual(NSMinY([imageview frame]), stripheight);
	XCTAssertEqual(NSMaxY([imageview frame]), NSMaxY(screen));
	XCTAssertEqual([controller maxViewSize].height, screen.size.height - stripheight);
	XCTAssertEqual([self strip], windowstrip, @"the one in the window stays");

	[[controller imageSource] pickImageAtIndex:3];
	[self runMainLoop:0.1];
	NSSet *current = [NSSet setWithObject:[NSIndexPath indexPathForItem:3 inSection:0]];
	XCTAssertEqualObjects([[strip collectionView] selectionIndexPaths], current);

	// Back in the window everything is as it was, and its strip has followed.
	[controller fullScreen:nil];
	XCTAssertTrue(XeeInstanceVariable(controller, "fullscreenthumbnailstrip") == nil);
	XCTAssertTrue(NSEqualRects([[controller window] frame], windowframe));
	XCTAssertTrue(NSEqualRects([imageview frame], imageframe));
	XCTAssertEqualObjects([[windowstrip collectionView] selectionIndexPaths], current);

	// The setting is kept, and hiding gives the image the whole screen again.
	[controller fullScreen:nil];
	XCTAssertTrue([controller isThumbnailStripShown]);
	[controller toggleThumbnails:nil];
	XCTAssertTrue(NSEqualRects([imageview frame], screen));
	[controller toggleThumbnails:nil];
	[self runMainLoop:0.1]; // tearDown closes it in full screen
}

// Also without the strip: the window has to fit the image that was chosen in full screen.
- (void)testWindowFitsTheImageAfterFullScreen
{
	[self writePicture:@"1.png" width:600 height:400 orientation:1];
	[self writePicture:@"2.png" width:700 height:900 orientation:1];
	[self openWindowWith:folder];
	[[controller imageSource] pickImageAtIndex:1];
	[self runMainLoop:0.1];
	NSSize expected = [[controller window] frame].size;
	[[controller imageSource] pickImageAtIndex:0];
	[self runMainLoop:0.1];
	XCTAssertFalse(NSEqualSizes([[controller window] frame].size, expected));

	[controller fullScreen:nil];
	[self runMainLoop:0.3];
	[[controller imageSource] pickImageAtIndex:1];
	[self runMainLoop:0.1];
	[controller fullScreen:nil];
	[self runMainLoop:0.1];
	XCTAssertEqualObjects(NSStringFromSize([[controller window] frame].size), NSStringFromSize(expected));
}

- (void)testArchivePagesNotYetViewed
{
	for (int i = 0; i < 6; i++)
		[self writePicture:[NSString stringWithFormat:@"%d.png", i] width:300 height:200 orientation:1];
	NSString *archive = [folder stringByAppendingPathComponent:@"book.cbz"];
	NSTask *task = [[[NSTask alloc] init] autorelease];
	task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/zip"];
	task.currentDirectoryURL = [NSURL fileURLWithPath:folder];
	task.arguments = @[ @"-q", @"book.cbz", @"0.png", @"1.png", @"2.png", @"3.png", @"4.png", @"5.png" ];
	XCTAssertTrue([task launchAndReturnError:NULL]);
	[task waitUntilExit];

	[self setShown:YES];
	[self openWindowWith:archive];
	XCTAssertEqual([[controller imageSource] numberOfImages], 6);
	for (int i = 0; i < 3; i++)
		XCTAssertTrue([self waitForThumbnailOfItem:i], @"page %d", i);
}

- (void)testClosingWhileThumbnailsAreMade
{
	for (int i = 0; i < 30; i++)
		[self writePicture:[NSString stringWithFormat:@"%02d.png", i] width:1500 height:1000 orientation:1];
	[self setShown:YES];
	[self openWindowWith:folder];
	[[controller window] orderOut:nil];
	@autoreleasepool {
		[controller performSelector:@selector(dismantle)];
	}
	controller = nil;
	[self setShown:NO]; // must not reach the closed window
	[self setShown:YES];
	[self runMainLoop:0.5];
}

@end
