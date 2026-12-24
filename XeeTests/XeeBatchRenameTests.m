//
//  XeeBatchRenameTests.m
//  XeeTests
//
//  Renaming all files of a folder from a pattern: the names, the files and the panel.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "XeeBatchRename.h"
#import "XeeController.h"
#import "XeeControllerFileActions.h"
#import "XeeControllerImageActions.h"
#import "XeeDelegate.h"
#import "XeeFileOperations.h"
#import "XeeImage.h"
#import "XeeImageSource.h"

@interface XeeBatchRenameTests : XCTestCase <XeeFileOperationsDelegate> {
	NSFileManager *manager;
	NSString *folder;
	NSUndoManager *undo;
	XeeFileOperations *operations;
	NSMutableArray *errors;
}
@end

@implementation XeeBatchRenameTests

- (void)setUp
{
	manager = [NSFileManager defaultManager];
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[manager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	undo = [[NSUndoManager alloc] init];
	errors = [[NSMutableArray alloc] init];
	operations = [[XeeFileOperations alloc] init];
	[operations setUndoManager:undo];
	[operations setDelegate:self];
}

- (void)tearDown
{
	[operations setUndoManager:nil];
	[operations release];
	[undo release];
	[errors release];
	[manager removeItemAtPath:folder error:NULL];
	[folder release];
}

- (void)fileOperations:(XeeFileOperations *)sender didRestoreFile:(NSString *)path
{
	XCTFail(@"renaming all files must not go to one of them");
}

- (void)fileOperations:(XeeFileOperations *)sender didFailWithError:(NSError *)error
{
	[errors addObject:error];
}

- (NSArray *)paths:(NSArray *)names
{
	NSMutableArray *paths = [NSMutableArray array];
	for (NSString *name in names)
		[paths addObject:[folder stringByAppendingPathComponent:name]];
	return paths;
}

// Each file contains its first name.
- (void)create:(NSArray *)names
{
	for (NSString *name in names)
		XCTAssertTrue([name writeToFile:[folder stringByAppendingPathComponent:name] atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
}

// The first name of each file in the folder by its name now
- (NSDictionary *)contents
{
	NSMutableDictionary *contents = [NSMutableDictionary dictionary];
	for (NSString *name in [manager contentsOfDirectoryAtPath:folder error:NULL])
		[contents setObject:[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:NULL] ?: @"" forKey:name];
	return contents;
}

- (BOOL)rename:(NSArray *)names to:(NSArray *)newnames error:(NSError **)error
{
	return [operations renameFiles:[self paths:names] to:[self paths:newnames] error:error];
}

#pragma mark Names

- (void)testNames
{
	NSArray *names = @[ @"b.jpg", @"a.PNG", @"old", @"x:y.tar.gz" ];
	NSArray * (^renamed)(NSString *, NSInteger) = ^(NSString *pattern, NSInteger start) {
		return [XeeBatchRename newNamesForNames:names pattern:pattern start:start];
	};
	XCTAssertEqualObjects(renamed(@"Trip ###", 9), (@[ @"Trip 009.jpg", @"Trip 010.PNG", @"Trip 011", @"Trip 012.gz" ]));
	XCTAssertEqualObjects(renamed(@"#-*-##", 0), (@[ @"0-b-00.jpg", @"1-a-01.PNG", @"2-old-02", @"3-x:y.tar-03.gz" ]));
	XCTAssertEqualObjects(renamed(@"*", 1), names);
	XCTAssertEqualObjects(renamed(@" 😀é 50%@/#  ", 1), (@[ @"😀é 50%@:1.jpg", @"😀é 50%@:2.PNG", @"😀é 50%@:3", @"😀é 50%@:4.gz" ]));
	XCTAssertEqualObjects(renamed(@"  ", 1), (@[ @"", @"", @"", @"" ]));
	XCTAssertEqualObjects([XeeBatchRename defaultPatternForFolder:@"Trip" count:5], @"Trip ##");
	XCTAssertEqualObjects([XeeBatchRename defaultPatternForFolder:@"Trip" count:1000], @"Trip ####");
}

- (void)testProblems
{
	NSSet *others = [NSSet setWithObject:XeeNameKey(@"Taken é.jpg")];
	NSString * (^problem)(NSArray *) = ^(NSArray *names) {
		return [XeeBatchRename problemWithNewNames:names otherFiles:others];
	};
	XCTAssertNil(problem(@[ @"a.jpg", @"a.png" ]));
	XCTAssertNotNil(problem(@[ @"a.jpg", @"A.jpg" ]));
	XCTAssertNotNil(problem(@[ @"taken e\u0301.JPG" ]));
	XCTAssertNotNil(problem(@[ @"" ]));
	XCTAssertNotNil(problem(@[ @".hidden.jpg" ]));
	NSString *longest = [@"" stringByPaddingToLength:255 withString:@"x" startingAtIndex:0];
	XCTAssertNil(problem(@[ longest ]));
	XCTAssertNotNil(problem(@[ [longest stringByAppendingString:@"x"] ]));
}

#pragma mark Files

- (void)testRenameUndoRedo
{
	[self create:@[ @"1", @"2", @"3", @"other" ]];
	NSDictionary *before = [self contents];

	// 1 and 2 have to wait for the next one.
	XCTAssertTrue(([self rename:@[ @"1", @"2", @"3" ] to:@[ @"2", @"3", @"4" ] error:NULL]));
	NSDictionary *after = @{@"2" : @"1", @"3" : @"2", @"4" : @"3", @"other" : @"other"};
	XCTAssertEqualObjects([self contents], after);
	[undo undo];
	XCTAssertEqualObjects([self contents], before);
	[undo redo];
	XCTAssertEqualObjects([self contents], after);
	[undo undo];
	XCTAssertEqualObjects([self contents], before);
	XCTAssertFalse([undo canUndo], @"one step for all files");
	XCTAssertEqual([errors count], 0);
}

- (void)testFilesTakeEachOthersNames
{
	[self create:@[ @"a", @"b", @"c", @"d", @"e", @"f" ]];
	NSDictionary *before = [self contents];
	// Two circles, a file that keeps its name
	XCTAssertTrue(([self rename:@[ @"a", @"b", @"c", @"d", @"e", @"f" ] to:@[ @"b", @"a", @"d", @"e", @"c", @"f" ] error:NULL]));
	XCTAssertEqualObjects([self contents], (@{@"b" : @"a", @"a" : @"b", @"d" : @"c", @"e" : @"d", @"c" : @"e", @"f" : @"f"}));
	[undo undo];
	XCTAssertEqualObjects([self contents], before);
}

- (void)testUpperAndLowerCase
{
	[self create:@[ @"a", @"b" ]];
	XCTAssertTrue(([self rename:@[ @"a", @"b" ] to:@[ @"A", @"B" ] error:NULL]));
	XCTAssertEqualObjects([self contents], (@{@"A" : @"a", @"B" : @"b"}));
	XCTAssertTrue(([self rename:@[ @"A", @"B" ] to:@[ @"b", @"a" ] error:NULL]));
	XCTAssertEqualObjects([self contents], (@{@"b" : @"a", @"a" : @"b"}));
}

- (void)testNothingToRename
{
	[self create:@[ @"a" ]];
	XCTAssertTrue(([self rename:@[ @"a" ] to:@[ @"a" ] error:NULL]));
	XCTAssertFalse([undo canUndo]);
}

- (void)testFailureLeavesAllNames
{
	[self create:@[ @"a", @"b", @"c", @"taken" ]];
	NSDictionary *before = [self contents];
	NSError *error = nil;

	// Another file in the way, a file that is gone, one that stays; each time after others were
	// renamed and with a circle.
	XCTAssertFalse(([self rename:@[ @"a", @"b", @"c" ] to:@[ @"b", @"a", @"taken" ] error:&error]));
	XCTAssertGreaterThan([[error localizedDescription] length], 0);
	XCTAssertEqualObjects([self contents], before);
	XCTAssertFalse(([self rename:@[ @"a", @"b", @"gone" ] to:@[ @"b", @"a", @"x" ] error:&error]));
	XCTAssertEqualObjects([self contents], before);
	XCTAssertFalse(([self rename:@[ @"a", @"b", @"c" ] to:@[ @"x", @"c", @"c" ] error:&error]));
	XCTAssertEqualObjects([self contents], before);
	XCTAssertFalse([undo canUndo]);

	// Undo when an old name has been taken since
	XCTAssertTrue(([self rename:@[ @"a", @"b" ] to:@[ @"x", @"y" ] error:NULL]));
	[self create:@[ @"a" ]];
	before = [self contents];
	[undo undo];
	XCTAssertEqual([errors count], 1);
	XCTAssertEqualObjects([self contents], before);
}

- (void)testManyFiles
{
	NSMutableArray *names = [NSMutableArray array], *newnames = [NSMutableArray array];
	for (int number = 0; number < 2000; number++) {
		[names addObject:[NSString stringWithFormat:@"%d", number]];
		[newnames addObject:[NSString stringWithFormat:@"%d", number + 1]];
	}
	[self create:names];
	NSDate *start = [NSDate date];
	XCTAssertTrue(([self rename:names to:newnames error:NULL]));
	NSLog(@"Renaming 2000 files: %.2f s", -[start timeIntervalSinceNow]);
	XCTAssertEqualObjects([[self contents] objectForKey:@"2000"], @"1999");
}

#pragma mark In the window

- (void)testInTheWindow
{
	NSString *picture = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"];
	for (NSString *name in @[ @"a.jpg", @"b.jpg", @"c.jpg" ])
		XCTAssertTrue([manager copyItemAtPath:picture toPath:[folder stringByAppendingPathComponent:name] error:NULL]);
	[self create:@[ @"Taken 1.txt" ]];
	NSArray * (^list)(void) = ^{
		return [[manager contentsOfDirectoryAtPath:folder error:NULL] sortedArrayUsingSelector:@selector(compare:)];
	};
	void (^wait)(void) = ^{
		[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
	};

	XeeDelegate *application = (XeeDelegate *)[NSApp delegate];
	[application application:NSApp openFile:folder];
	XeeController *controller = object_getIvar(application, class_getInstanceVariable([XeeDelegate class], "windowcontroller"));
	wait();
	XeeImageSource *source = [controller imageSource];
	[source setSortOrder:XeeNameSortOrder];
	[source setSortReversed:YES];
	[source pickImageAtIndex:0];
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"c.jpg");
	XeeImage *image = [controller image];

	// Cancelling changes nothing.
	XCTAssertTrue([controller validateAction:@selector(renameAllFiles:)]);
	[controller renameAllFiles:nil];
	XeeBatchRenamePanel *panel = [controller valueForKey:@"batchrenamepanel"];
	XCTAssertNotNil([[controller window] attachedSheet]);
	[panel cancel:nil];
	XCTAssertNil([[controller window] attachedSheet]);
	XCTAssertEqualObjects(list(), (@[ @"Taken 1.txt", @"a.jpg", @"b.jpg", @"c.jpg" ]));

	[controller renameAllFiles:nil];
	panel = [controller valueForKey:@"batchrenamepanel"];
	XCTAssertNil([panel problem]);
	[[panel patternField] setStringValue:@"same"];
	[panel updateNames];
	XCTAssertNotNil([panel problem]);
	[[panel patternField] setStringValue:@"Taken #"];
	[[panel startField] setIntegerValue:7];
	[panel updateNames];
	XCTAssertNil([panel problem], @"%@", [panel problem]);
	[panel rename:nil];
	XCTAssertNil([controller valueForKey:@"batchrenamepanel"]);
	wait();
	// The list is sorted again after the folder reports the change, which may take longer.
	for (int tries = 0; tries < 8 && [source indexOfCurrentImage] != 2; tries++)
		wait();

	// In the order shown; the same picture is still shown.
	XCTAssertEqualObjects(list(), (@[ @"Taken 1.txt", @"Taken 7.jpg", @"Taken 8.jpg", @"Taken 9.jpg" ]));
	XCTAssertEqual([source numberOfImages], 3);
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"Taken 7.jpg");
	XCTAssertEqual([source indexOfCurrentImage], 2, @"sorted by the new names, in reverse");
	XCTAssertEqual([controller image], image);
	XCTAssertEqualObjects([[controller window] title], @"Taken 7.jpg");

	NSUndoManager *windowundo = [controller windowWillReturnUndoManager:nil];
	[windowundo undo];
	wait();
	XCTAssertEqualObjects(list(), (@[ @"Taken 1.txt", @"a.jpg", @"b.jpg", @"c.jpg" ]));
	XCTAssertEqualObjects([source filenameOfCurrentImage], @"c.jpg");
	XCTAssertEqual([source indexOfCurrentImage], 0);
	XCTAssertEqual([controller image], image);

	[[controller window] orderOut:nil];
	[controller performSelector:NSSelectorFromString(@"dismantle")]; // what closing the window does
	wait();
}

@end
