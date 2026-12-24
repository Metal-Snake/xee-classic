//
//  XeeInterfaceTests.m
//  XeeTests
//
//  The parts around the pictures: cropping, watching files, unpacking archives, saving, and
//  addresses in the properties of a picture.
//

#import <XCTest/XCTest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <sys/event.h>
#import "XeeArchiveSource.h"
#import "XeeBitmapImage.h"
#import "XeeCropTool.h"
#import "XeeFSRef.h"
#import "XeeImageSaver.h"
#import "XeeKQueue.h"
#import "XeeMultiImage.h"
#import "XeePropertiesController.h"
#import "XeeSavePanel.h"
#import "XeeView.h"

@interface XeePropertiesController (Testing)
+ (NSURL *)webAddressIn:(id)value;
@end

// Counts the events of a watched file.
@interface XeeTestObserver : NSObject {
@public
	int events;
	int flags;
}
@end

@implementation XeeTestObserver
- (void)fileChanged:(XeeKEvent *)event
{
	events++;
	flags |= [event flags];
}
@end

@interface XeeInterfaceTests : XCTestCase
@end

@implementation XeeInterfaceTests

- (XeeBitmapImage *)imageOfWidth:(int)width height:(int)height
{
	XeeBitmapImage *image = [[[XeeBitmapImage alloc] initWithType:XeeBitmapTypeRGB8 width:width height:height] autorelease];
	[image setCompletedRowCount:height];
	return image;
}

- (NSString *)temporaryFile
{
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	[[NSData data] writeToFile:path atomically:NO];
	return path;
}

- (void)runMainLoop
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

#pragma mark Cropping

- (void)testCropToolStaysInsideThePicture
{
	XeeView *view = [[[XeeView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
	[view setImage:[self imageOfWidth:100 height:50]];
	[view setImageSize:NSMakeSize(100, 50)]; // in the middle of the view, from 50, 75 to 150, 125
	NSRect picture = [view imageRect];
	NSRect full = NSMakeRect(0, 0, 100, 50);

	const NSPoint points[] = {{-60, -60}, {50, 25}, {99, 49}, {160, 100}, {-40, 25}, {50, 90}};
	const int count = sizeof(points) / sizeof(points[0]);
	for (int from = 0; from < count; from++)
		for (int to = 0; to < count; to++) {
			XeeCropTool *tool = (XeeCropTool *)[XeeCropTool toolForView:view];
			NSPoint start = NSMakePoint(NSMinX(picture) + points[from].x, NSMinY(picture) + points[from].y);
			NSPoint end = NSMakePoint(NSMinX(picture) + points[to].x, NSMinY(picture) + points[to].y);
			[tool mouseDownAt:start];
			XCTAssertTrue(NSContainsRect(full, [tool croppingRect]), @"click %d: %@", from, NSStringFromRect([tool croppingRect]));
			[tool mouseDraggedTo:end relative:NSZeroPoint];
			XCTAssertTrue(NSContainsRect(full, [tool croppingRect]), @"drag %d to %d: %@", from, to, NSStringFromRect([tool croppingRect]));
			[tool mouseUpAt:end];
		}

	XeeCropTool *tool = (XeeCropTool *)[XeeCropTool toolForView:view];
	[tool mouseDownAt:NSMakePoint(NSMinX(picture) + 10.5, NSMinY(picture) + 5.5)];
	[tool mouseDraggedTo:NSMakePoint(NSMinX(picture) + 29.5, NSMinY(picture) + 14.5) relative:NSZeroPoint];
	XCTAssertTrue(NSEqualRects([tool croppingRect], NSMakeRect(10, 5, 20, 10)), @"%@", NSStringFromRect([tool croppingRect]));
	[view setImage:nil];
}

// Nothing chosen, or an area outside of the picture, means no cropping, in every orientation.
- (void)testEmptyCropping
{
	for (int orientation = XeeNoTransformation; orientation <= XeeTransverseTransformation; orientation++) {
		XeeBitmapImage *image = [self imageOfWidth:100 height:50];
		[image setOrientation:orientation];
		XeeMatrix matrix = [image transformationMatrix];
		for (NSValue *value in @[ [NSValue valueWithRect:NSZeroRect], [NSValue valueWithRect:NSMakeRect(500, 500, 10, 10)] ]) {
			[image setCroppingRect:[value rectValue]];
			XCTAssertEqual([image width], [image fullWidth]);
			XeeMatrix after = [image transformationMatrix];
			XCTAssertEqual(memcmp(&matrix, &after, sizeof(matrix)), 0, @"orientation %d", orientation);
		}
		[image setCroppingRect:NSMakeRect(10, 5, 20, 10)];
		XCTAssertEqual([image width], 20);
		XCTAssertEqual([image height], 10);
	}
}

- (void)testEmptyMultiImage
{
	XeeMultiImage *image = [[[XeeMultiImage alloc] init] autorelease];
	XCTAssertEqual([image frame], 0);
	[image setFrame:3];
	XCTAssertEqual([image frames], 0);
}

#pragma mark Watching files

- (void)testWatchingFiles
{
	NSString *path = [self temporaryFile];
	XeeFSRef *ref = [XeeFSRef refForPath:path];
	XeeKQueue *queue = [XeeKQueue defaultKQueue];
	XeeTestObserver *observer = [[[XeeTestObserver alloc] init] autorelease];

	[queue addObserver:observer selector:@selector(fileChanged:) ref:ref];
	[queue addObserver:observer selector:@selector(fileChanged:) ref:ref]; // replaces the first one
	[[@"text" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path options:0 error:NULL];
	[self runMainLoop];
	XCTAssertGreaterThan(observer->events, 0);
	XCTAssertTrue(observer->flags & NOTE_WRITE);

	// An event on its way is not delivered any more once the observer is removed.
	observer->events = 0;
	[[@"more" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path options:0 error:NULL];
	[NSThread sleepForTimeInterval:0.1]; // the main thread does not get to deliver it
	[queue removeObserver:observer ref:ref];
	[self runMainLoop];
	XCTAssertEqual(observer->events, 0);
	[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

// Observers that come and go while another thread keeps changing the file.
- (void)testWatchingFilesUnderLoad
{
	NSString *path = [self temporaryFile];
	XeeFSRef *ref = [XeeFSRef refForPath:path];
	XeeKQueue *queue = [XeeKQueue defaultKQueue];
	__block BOOL stop = NO;
	dispatch_group_t group = dispatch_group_create();
	dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		int fd = open([path fileSystemRepresentation], O_WRONLY);
		while (!__atomic_load_n(&stop, __ATOMIC_RELAXED))
			pwrite(fd, "x", 1, 0);
		close(fd);
	});
	for (int round = 0; round < 3000; round++)
		@autoreleasepool {
			XeeTestObserver *observer = [[XeeTestObserver alloc] init];
			[queue addObserver:observer selector:@selector(fileChanged:) ref:ref];
			if (round % 100 == 0)
				[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
			[queue removeObserver:observer ref:ref];
			[observer release];
		}
	__atomic_store_n(&stop, YES, __ATOMIC_RELAXED);
	dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
	dispatch_release(group);
	[self runMainLoop];
	[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

#pragma mark Archives

- (void)testArchiveSizeLimit
{
	NSString *path = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"archive/good/images.zip"];
	[XeeArchiveSource setLargestExtractedSize:16];
	XeeArchiveSource *source = [[[XeeArchiveSource alloc] initWithArchive:path] autorelease];
	[source start];
	NSArray *entries = object_getIvar(source, class_getInstanceVariable([XeeListSource class], "entries"));
	XCTAssertEqual([entries count], 3);
	for (XeeArchiveEntry *entry in entries) {
		XCTAssertNil([entry ref]);
		XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:[entry path]]);
		XCTAssertEqualObjects([[entry copy] autorelease], entry);
	}
	XCTAssertNotEqualObjects(entries[0], entries[1]);
	[XeeArchiveSource setLargestExtractedSize:4ULL << 30];

	// The folder is private and goes away with the source.
	source = [[XeeArchiveSource alloc] initWithArchive:path];
	NSString *folder = [[object_getIvar(source, class_getInstanceVariable([XeeArchiveSource class], "tmpdir")) copy] autorelease];
	NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:folder error:NULL];
	XCTAssertEqual([attributes filePosixPermissions], 0700);
	[source release];
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:folder]);
}

#pragma mark Saving

- (void)testSavingInTheBackground
{
	XeeBitmapImage *image = [self imageOfWidth:100 height:50];
	NSArray *savers = [XeeImageSaver saversForImage:image];
	NSArray *formats = [savers valueForKey:@"format"];
	for (NSString *format in @[ @"PNG", @"JPEG", @"TIFF", @"Photoshop" ])
		XCTAssertTrue([formats containsObject:format], @"%@", format);
	for (XeeImageSaver *saver in savers) {
		NSString *path = [self temporaryFile];
		XCTestExpectation *done = [self expectationWithDescription:[saver format]];
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			XCTAssertTrue([saver save:path], @"%@", [saver format]);
			[done fulfill];
		});
		[self waitForExpectations:@[ done ] timeout:20];
		XCTAssertGreaterThan([[NSData dataWithContentsOfFile:path] length], 0, @"%@", [saver format]);
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	}
}

- (void)testSavePanelIsReleasedOnce
{
	for (int round = 0; round < 3; round++)
		@autoreleasepool {
			XeeSavePanel *panel = [[XeeSavePanel alloc] initWithImage:[self imageOfWidth:10 height:10] controller:nil];
			XCTAssertNotNil(panel);
			[panel release];
		}
	[self runMainLoop];
}

- (void)testSavePanelNames
{
	XeeSavePanel *panel = [[[XeeSavePanel alloc] initWithImage:[self imageOfWidth:10 height:10] controller:nil] autorelease];
	NSString *extension = [[[XeeImageSaver saversForImage:[self imageOfWidth:10 height:10]] firstObject] extension];
	NSDictionary *names = @{ @"a.gif" : @"a", @"a" : @"a", @"my.holiday" : @"my.holiday", @"my.holiday.tiff" : @"my.holiday" };
	for (NSString *name in names) {
		[panel setNameForChosenFormat:name];
		NSString *result = [panel nameFieldStringValue];
		// The panel may leave out an extension that is hidden.
		XCTAssertTrue([result isEqual:names[name]] || [result isEqual:[names[name] stringByAppendingPathExtension:extension]], @"%@: %@", name, result);
	}
	[panel setNameForChosenFormat:nil];
	XCTAssertEqualObjects([[panel allowedContentTypes] valueForKey:@"identifier"], (@[ [[UTType typeWithFilenameExtension:extension] identifier] ]));
}

#pragma mark Properties

- (void)testWebAddresses
{
	for (id good in @[ @"http://example.com/a", @"https://example.com", [NSURL URLWithString:@"HTTPS://example.com/"] ])
		XCTAssertNotNil([XeePropertiesController webAddressIn:good], @"%@", good);
	for (id bad in @[ @"example", @"", @"http:", @42, @"file:///Applications", [NSURL URLWithString:@"file:///Applications/Calculator.app"],
					  [NSURL URLWithString:@"ssh://example.com"], [NSURL URLWithString:@"smb://example.com/share"], [NSURL URLWithString:@"mail"] ])
		XCTAssertNil([XeePropertiesController webAddressIn:bad], @"%@", bad);
}

@end
