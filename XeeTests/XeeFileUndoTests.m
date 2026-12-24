//
//  XeeFileUndoTests.m
//  XeeTests
//
//  Undoing and redoing what is done to files, alone and together with changes of the image.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "XeeController.h"
#import "XeeControllerImageActions.h"
#import "XeeDelegate.h"
#import "XeeFileOperations.h"
#import "XeeImage.h"

// Has a folder of its own as the Trash.
@interface XeeTestFileOperations : XeeFileOperations {
@public
	NSString *trash; // nil for a volume without one
}
@end

@implementation XeeTestFileOperations

- (NSURL *)moveToTrash:(NSString *)path error:(NSError **)error
{
	if (!trash) {
		if (error)
			*error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil];
		return nil;
	}
	NSString *name = [[[NSUUID UUID] UUIDString] stringByAppendingPathExtension:[path pathExtension]];
	NSURL *trashed = [NSURL fileURLWithPath:[trash stringByAppendingPathComponent:name]];
	return [[NSFileManager defaultManager] moveItemAtURL:[NSURL fileURLWithPath:path] toURL:trashed error:error] ? trashed : nil;
}

- (void)dealloc
{
	[trash release];
	[super dealloc];
}

@end

@interface XeeFileUndoTests : XCTestCase <XeeFileOperationsDelegate> {
	NSFileManager *manager;
	NSString *folder;
	NSUndoManager *undo;
	XeeTestFileOperations *operations;
	NSMutableArray *restored, *errors;
	XeeController *controller;
}
@end

@implementation XeeFileUndoTests

- (void)setUp
{
	manager = [NSFileManager defaultManager];
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	for (NSString *name in @[ @"source", @"destination", @"trash" ])
		[manager createDirectoryAtPath:[self path:name] withIntermediateDirectories:YES attributes:nil error:NULL];

	undo = [[NSUndoManager alloc] init];
	operations = [[XeeTestFileOperations alloc] init];
	operations->trash = [[self path:@"trash"] retain];
	[operations setUndoManager:undo];
	[operations setDelegate:self];
	restored = [[NSMutableArray alloc] init];
	errors = [[NSMutableArray alloc] init];
}

- (void)tearDown
{
	if (controller) {
		[[controller window] orderOut:nil];
		[controller performSelector:NSSelectorFromString(@"dismantle")]; // what closing the window does
		[self runMainLoop:0.2];
	}
	[operations setUndoManager:nil];
	[undo release];
	[operations release];
	[restored release];
	[errors release];
	[manager removeItemAtPath:folder error:NULL];
	[folder release];
}

- (void)fileOperations:(XeeFileOperations *)sender didRestoreFile:(NSString *)path
{
	[restored addObject:[path lastPathComponent]];
}

- (void)fileOperations:(XeeFileOperations *)sender didFailWithError:(NSError *)error
{
	XCTAssertGreaterThan([[error localizedDescription] length], 0);
	[errors addObject:error];
}

- (NSString *)path:(NSString *)name
{
	return [folder stringByAppendingPathComponent:name];
}

- (void)write:(NSString *)text to:(NSString *)name
{
	XCTAssertTrue([text writeToFile:[self path:name] atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
}

- (NSString *)read:(NSString *)name
{
	return [NSString stringWithContentsOfFile:[self path:name] encoding:NSUTF8StringEncoding error:NULL];
}

- (NSUInteger)numberOfFilesInTrash
{
	return [[manager contentsOfDirectoryAtPath:[self path:@"trash"] error:NULL] count];
}

// The undo manager puts everything of one event into one step.
- (void)runMainLoop:(NSTimeInterval)seconds
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

- (void)undo
{
	[self runMainLoop:0.01];
	XCTAssertTrue([undo canUndo]);
	[undo undo];
	[self runMainLoop:0.01];
}

- (void)redo
{
	XCTAssertTrue([undo canRedo]);
	[undo redo];
	[self runMainLoop:0.01];
}

#pragma mark Files

- (void)testTrash
{
	[self write:@"a" to:@"source/a.txt"];
	XCTAssertTrue([operations trashFile:[self path:@"source/a.txt"] error:NULL]);
	for (int round = 0; round < 3; round++) {
		XCTAssertNil([self read:@"source/a.txt"]);
		XCTAssertGreaterThan([[undo undoActionName] length], 0);
		[self undo];
		XCTAssertEqualObjects([self read:@"source/a.txt"], @"a");
		XCTAssertEqual([self numberOfFilesInTrash], 0);
		XCTAssertGreaterThan([[undo redoActionName] length], 0);
		[self redo];
	}
	XCTAssertEqualObjects(restored, (@[ @"a.txt", @"a.txt", @"a.txt" ]));
	XCTAssertEqual([errors count], 0);
}

- (void)testMoveAndCopyBringBackTheReplacedFile
{
	for (NSNumber *copying in @[ @NO, @YES ]) {
		[self write:@"new" to:@"source/a.txt"];
		[self write:@"old" to:@"destination/a.txt"];
		NSString *source = [self path:@"source/a.txt"], *destination = [self path:@"destination/a.txt"];
		if ([copying boolValue])
			XCTAssertTrue([operations copyFile:source to:destination error:NULL]);
		else
			XCTAssertTrue([operations moveFile:source to:destination error:NULL]);

		for (int round = 0; round < 3; round++) {
			XCTAssertEqualObjects([self read:@"destination/a.txt"], @"new");
			XCTAssertEqualObjects([self read:@"source/a.txt"], [copying boolValue] ? @"new" : nil);
			[self undo];
			XCTAssertEqualObjects([self read:@"destination/a.txt"], @"old");
			XCTAssertEqualObjects([self read:@"source/a.txt"], @"new");
			[self redo];
		}
	}
	XCTAssertEqual([errors count], 0);
}

- (void)testRename
{
	[self write:@"a" to:@"source/a.txt"];
	[self write:@"b" to:@"source/b.txt"];
	NSError *error = nil;
	XCTAssertFalse([operations renameFile:[self path:@"source/a.txt"] to:[self path:@"source/b.txt"] error:&error]);
	XCTAssertNotNil(error);
	XCTAssertFalse([undo canUndo]);

	for (NSString *newname in @[ @"c.txt", @"A.txt" ]) { // also only upper and lower case
		NSString *newpath = [[self path:@"source"] stringByAppendingPathComponent:newname];
		XCTAssertTrue([operations renameFile:[self path:@"source/a.txt"] to:newpath error:NULL]);
		NSArray *renamed = [@[ newname, @"b.txt" ] sortedArrayUsingSelector:@selector(compare:)];
		[self undo];
		XCTAssertEqualObjects([self namesIn:@"source"], (@[ @"a.txt", @"b.txt" ]));
		[self redo];
		XCTAssertEqualObjects([self namesIn:@"source"], renamed);
		[self undo];
	}
	XCTAssertEqualObjects(restored, (@[ @"a.txt", @"c.txt", @"a.txt", @"a.txt", @"A.txt", @"a.txt" ]));
	XCTAssertEqual([errors count], 0);
}

- (NSArray *)namesIn:(NSString *)name
{
	return [[manager contentsOfDirectoryAtPath:[self path:name] error:NULL] sortedArrayUsingSelector:@selector(compare:)];
}

- (void)testUndoAndRedoNeverOverwrite
{
	// The old place is taken again.
	[self write:@"mine" to:@"source/a.txt"];
	XCTAssertTrue([operations moveFile:[self path:@"source/a.txt"] to:[self path:@"destination/a.txt"] error:NULL]);
	[self write:@"other" to:@"source/a.txt"];
	[self undo];
	XCTAssertEqual([errors count], 1);
	XCTAssertEqualObjects([self read:@"source/a.txt"], @"other");
	XCTAssertEqualObjects([self read:@"destination/a.txt"], @"mine");
	XCTAssertFalse([undo canRedo]);

	XCTAssertTrue([operations trashFile:[self path:@"destination/a.txt"] error:NULL]);
	[self write:@"other" to:@"destination/a.txt"];
	[self undo];
	XCTAssertEqual([errors count], 2);
	XCTAssertEqualObjects([self read:@"destination/a.txt"], @"other");
	XCTAssertEqual([self numberOfFilesInTrash], 1);

	// Something new is at the destination when the action is repeated.
	XCTAssertTrue([operations copyFile:[self path:@"source/a.txt"] to:[self path:@"destination/b.txt"] error:NULL]);
	[self undo];
	[self write:@"new" to:@"destination/b.txt"];
	[self redo];
	XCTAssertEqual([errors count], 3);
	XCTAssertEqualObjects([self read:@"destination/b.txt"], @"new");

	// Nothing there any more.
	XCTAssertTrue([operations trashFile:[self path:@"source/a.txt"] error:NULL]);
	[manager removeItemAtPath:[self path:@"trash"] error:NULL];
	[self undo];
	XCTAssertEqual([errors count], 4);
}

- (void)testFailuresKeepTheDestination
{
	[self write:@"old" to:@"destination/a.txt"];
	NSError *error = nil;
	XCTAssertFalse([operations copyFile:[self path:@"source/missing"] to:[self path:@"destination/a.txt"] error:&error]);
	XCTAssertNotNil(error);
	XCTAssertFalse([operations moveFile:[self path:@"source/missing"] to:[self path:@"destination/a.txt"] error:NULL]);
	XCTAssertEqualObjects([self read:@"destination/a.txt"], @"old");

	// Never throws away a folder that has the name of the file.
	[manager createDirectoryAtPath:[self path:@"destination/b"] withIntermediateDirectories:YES attributes:nil error:NULL];
	XCTAssertFalse([operations moveFile:[self path:@"destination/a.txt"] to:[self path:@"destination/b"] error:NULL]);
	XCTAssertFalse([operations copyFile:[self path:@"destination/a.txt"] to:[self path:@"destination/b"] error:NULL]);
	XCTAssertEqualObjects([self namesIn:@"destination"], (@[ @"a.txt", @"b" ]));

	XCTAssertFalse([operations moveFile:[self path:@"destination/a.txt"] to:[self path:@"destination/a.txt"] error:NULL]);
	XCTAssertEqualObjects([self read:@"destination/a.txt"], @"old");
	XCTAssertEqual([self numberOfFilesInTrash], 0);
	XCTAssertFalse([undo canUndo]);
}

- (void)testVolumeWithoutTrash
{
	[operations->trash release];
	operations->trash = nil;
	[self write:@"new" to:@"source/a.txt"];
	[self write:@"old" to:@"destination/a.txt"];
	XCTAssertTrue([operations moveFile:[self path:@"source/a.txt"] to:[self path:@"destination/a.txt"] error:NULL]);
	XCTAssertEqualObjects([self read:@"destination/a.txt"], @"new");
	[self undo];
	XCTAssertEqualObjects([self read:@"source/a.txt"], @"new");
	XCTAssertFalse([operations trashFile:[self path:@"source/a.txt"] error:NULL]);
}

- (void)testRealTrash
{
	XeeFileOperations *real = [[[XeeFileOperations alloc] init] autorelease];
	[real setUndoManager:undo];
	[real setDelegate:self];
	[self write:@"a" to:@"source/a.txt"];
	XCTAssertTrue([real trashFile:[self path:@"source/a.txt"] error:NULL]);
	XCTAssertNil([self read:@"source/a.txt"]);
	[self undo]; // so nothing of the test stays in the user's Trash
	XCTAssertEqualObjects([self read:@"source/a.txt"], @"a");
	[undo removeAllActions];
}

#pragma mark In the window

- (void)testInTheWindow
{
	NSString *picture = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"];
	for (NSString *name in @[ @"a.jpg", @"b.jpg", @"c.jpg" ])
		XCTAssertTrue([manager copyItemAtPath:picture toPath:[[self path:@"source"] stringByAppendingPathComponent:name] error:NULL]);

	XeeDelegate *application = (XeeDelegate *)[NSApp delegate];
	[application application:NSApp openFile:[self path:@"source"]];
	controller = object_getIvar(application, class_getInstanceVariable([XeeDelegate class], "windowcontroller"));
	[self runMainLoop:0.3];
	XeeImageSource *source = [controller imageSource];
	XCTAssertEqual([source numberOfImages], 3);

	// The window's own operations, but with the test's Trash.
	NSUndoManager *windowundo = [controller windowWillReturnUndoManager:nil];
	[operations setUndoManager:windowundo];
	[operations setDelegate:(id)controller];
	[source setFileOperations:operations];
	void (^wait)(void) = ^{
		[self runMainLoop:0.3];
	};
	// The app makes one step of everything in an event, which does not happen in a test.
	[windowundo setGroupsByEvent:NO];
	void (^perform)(void (^)(void)) = ^(void (^action)(void)) {
		[windowundo beginUndoGrouping];
		action();
		[windowundo endUndoGrouping];
		wait();
	};
	void (^step)(SEL) = ^(SEL action) {
		[windowundo performSelector:action];
		wait();
	};

	// A trashed picture comes back and is shown.
	[source pickImageAtIndex:1];
	wait();
	perform(^{
		XCTAssertNil([source deleteCurrentImage]);
	});
	XCTAssertEqual([source numberOfImages], 2);
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"c.jpg");

	// Changes of the image come first and do not outlast it.
	XCTAssertFalse([controller validateAction:@selector(save:)]);
	perform(^{
		[controller rotateCW:nil];
	});
	XCTAssertTrue([controller validateAction:@selector(save:)]);
	step(@selector(undo));
	XCTAssertEqual([[controller image] orientation], XeeNoTransformation);
	XCTAssertFalse([controller validateAction:@selector(save:)]);
	XCTAssertTrue([windowundo canRedo]);
	step(@selector(redo));
	XCTAssertTrue([controller validateAction:@selector(save:)]);
	step(@selector(undo));
	step(@selector(undo));
	XCTAssertEqual([source numberOfImages], 3);
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"b.jpg");
	XCTAssertFalse([windowundo canUndo]);

	perform(^{
		[controller rotateCW:nil];
	});
	[source pickImageAtIndex:0];
	XCTAssertFalse([windowundo canUndo], @"the turned picture is gone");

	// Moving, with browsing in between.
	perform(^{
		XCTAssertNil([source moveCurrentImageTo:[self path:@"destination/a.jpg"]]);
	});
	XCTAssertEqual([source numberOfImages], 2);
	[source pickImageAtIndex:1];
	wait();
	step(@selector(undo));
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"a.jpg");
	step(@selector(redo));
	XCTAssertEqual([source numberOfImages], 2);
	step(@selector(undo));
	XCTAssertEqual([source numberOfImages], 3);

	// Renaming keeps showing the picture, with what has been done to it since.
	perform(^{
		XCTAssertNil([source renameCurrentImageTo:@"z.jpg"]);
	});
	XCTAssertEqual([source indexOfCurrentImage], 2);
	step(@selector(undo));
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"a.jpg");
	XCTAssertEqual([source indexOfCurrentImage], 0);
	XCTAssertEqual([source numberOfImages], 3);

	perform(^{
		XCTAssertNil([source copyCurrentImageTo:[self path:@"destination/copy.jpg"]]);
	});
	step(@selector(undo));
	XCTAssertEqualObjects([self namesIn:@"destination"], @[]);
}

@end
