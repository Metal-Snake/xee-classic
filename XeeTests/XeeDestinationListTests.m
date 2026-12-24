//
//  XeeDestinationListTests.m
//  XeeTests
//
//  The folders for copying and moving, and how they follow folders that are renamed.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "XeeController.h"
#import "XeeControllerFileActions.h"
#import "XeeDelegate.h"
#import "XeeDestinationList.h"
#import "XeePrefKeys.h"

@interface XeeDestinationListTests : XCTestCase {
	NSFileManager *manager;
	NSString *folder;
	NSMutableArray *list;
	NSArray *savedlist;
	id savedpaths, savedbookmarks;
}
@end

@implementation XeeDestinationListTests

- (void)setUp
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	list = [XeeDestinationView defaultArray];
	savedlist = [list copy];
	savedpaths = [[defaults objectForKey:@"destinations"] retain];
	savedbookmarks = [[defaults objectForKey:XeeDestinationBookmarksKey] retain];
	[list removeAllObjects];

	manager = [NSFileManager defaultManager];
	// Bookmarks give the real path, without the link /var.
	const char *temporary = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath] fileSystemRepresentation];
	char *real = realpath(temporary, NULL);
	folder = [[@(real) stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	free(real);
	for (NSString *name in @[ @"a", @"b", @"c" ])
		[self create:name];
}

- (void)tearDown
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[list setArray:savedlist];
	[defaults setObject:savedpaths forKey:@"destinations"];
	[defaults setObject:savedbookmarks forKey:XeeDestinationBookmarksKey];
	[savedlist release];
	[savedpaths release];
	[savedbookmarks release];
	[manager removeItemAtPath:folder error:NULL];
	[folder release];
}

- (NSString *)path:(NSString *)name
{
	return [folder stringByAppendingPathComponent:name];
}

- (void)create:(NSString *)name
{
	XCTAssertTrue([manager createDirectoryAtPath:[self path:name] withIntermediateDirectories:YES attributes:nil error:NULL]);
}

- (void)move:(NSString *)name to:(NSString *)newname
{
	XCTAssertTrue([manager moveItemAtPath:[self path:name] toPath:[self path:newname] error:NULL]);
}

- (void)addFolders:(NSArray *)names
{
	NSMutableArray *paths = [NSMutableArray array];
	for (NSString *name in names)
		[paths addObject:[self path:name]];
	[XeeDestinationView addDestinations:paths index:0];
	[XeeDestinationView saveArray];
}

- (void)restart
{
	[list removeAllObjects];
	[XeeDestinationView loadArray];
}

- (NSArray *)names
{
	return [list valueForKey:@"filename"];
}

- (void)testOrderIsKept
{
	[self addFolders:@[ @"a", @"b", @"c" ]];
	XCTAssertEqualObjects([self names], (@[ @"a", @"b", @"c" ]));
	[self restart];
	XCTAssertEqualObjects([self names], (@[ @"a", @"b", @"c" ]));
}

- (void)testFollowsRenamedAndMovedFolders
{
	[self addFolders:@[ @"a", @"b", @"c" ]];
	[self create:@"other"];
	[self move:@"a" to:@"a2"];
	[self move:@"b" to:@"other/b"];
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([self names], (@[ @"a2", @"b", @"c" ]));
	XCTAssertEqualObjects([[list objectAtIndex:1] objectForKey:@"path"], [self path:@"other/b"]);
	XCTAssertEqualObjects([[NSUserDefaults standardUserDefaults] objectForKey:@"destinations"], [list valueForKey:@"path"]);

	// While Xee is not running, and more than once.
	[self move:@"a2" to:@"a3"];
	[self restart];
	XCTAssertEqualObjects([self names], (@[ @"a3", @"b", @"c" ]));
}

- (void)testListOfAnOlderVersionGetsBookmarks
{
	[self addFolders:@[ @"a", @"b" ]];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:XeeDestinationBookmarksKey];
	[self restart];
	[self move:@"a" to:@"a2"];
	[self restart];
	XCTAssertEqualObjects([self names], (@[ @"a2", @"b" ]));
}

- (void)testMissingFolderStaysAndComesBack
{
	[self addFolders:@[ @"a", @"b" ]];

	XCTAssertTrue([manager removeItemAtPath:[self path:@"a"] error:NULL]);
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([list valueForKey:@"missing"], (@[ @YES, @NO ]));
	XCTAssertNotNil([[list objectAtIndex:0] objectForKey:@"bookmark"]);

	// The bookmark must outlast starts without the folder.
	NSData *bookmark = [[list objectAtIndex:0] objectForKey:@"bookmark"];
	[self restart];
	[self restart];
	XCTAssertEqualObjects([self names], (@[ @"a", @"b" ]));
	XCTAssertEqualObjects([[list objectAtIndex:0] objectForKey:@"bookmark"], bookmark);

	[self create:@"a"];
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([list valueForKey:@"missing"], (@[ @NO, @NO ]));
}

- (void)testFolderInTheTrashIsMissing
{
	[self addFolders:@[ @"a" ]];
	NSURL *trashed = nil;
	XCTAssertTrue([manager trashItemAtURL:[NSURL fileURLWithPath:[self path:@"a"]] resultingItemURL:&trashed error:NULL]);
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([list valueForKey:@"missing"], @[ @YES ]);
	XCTAssertEqualObjects([[list objectAtIndex:0] objectForKey:@"path"], [self path:@"a"]);

	// Taken out again under another name
	XCTAssertTrue([manager moveItemAtPath:[trashed path] toPath:[self path:@"back"] error:NULL]);
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([self names], @[ @"back" ]);
}

- (void)testFolderAtTheOldPathCountsAndNoneIsListedTwice
{
	[self addFolders:@[ @"a", @"b" ]];
	[self move:@"a" to:@"a2"];
	[self create:@"a"];
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([self names], (@[ @"a", @"b" ]));

	[self move:@"b" to:@"b2"];
	[self addFolders:@[ @"b2" ]];
	[XeeDestinationView refreshDestinations];
	XCTAssertEqualObjects([self names], (@[ @"b2", @"a", @"b" ]));
	XCTAssertEqualObjects([list valueForKey:@"missing"], (@[ @NO, @NO, @YES ]));
}

- (void)testBrokenSettings
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults setObject:@[ [self path:@"gone"], [self path:@"a"] ] forKey:@"destinations"];
	[defaults setObject:@{[self path:@"gone"] : [@"no bookmark" dataUsingEncoding:NSUTF8StringEncoding], [self path:@"a"] : @7} forKey:XeeDestinationBookmarksKey];
	[self restart];
	XCTAssertEqualObjects([self names], (@[ @"gone", @"a" ]));
	XCTAssertEqualObjects([list valueForKey:@"missing"], (@[ @YES, @NO ]));
}

// Return is a shortcut for "confirm:", which has to pass it on to the list.
- (void)testReturnCopiesToTheChosenFolder
{
	NSString *picture = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"];
	XCTAssertTrue([manager copyItemAtPath:picture toPath:[self path:@"picture.jpg"] error:NULL]);
	[self addFolders:@[ @"a", @"b" ]];

	XeeDelegate *application = (XeeDelegate *)[NSApp delegate];
	[application application:NSApp openFile:[self path:@"picture.jpg"]];
	XeeController *controller = object_getIvar(application, class_getInstanceVariable([XeeDelegate class], "windowcontroller"));
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];

	[controller setDestinationListOpen:YES];
	XeeDestinationView *table = [controller valueForKey:@"destinationtable"];
	XCTAssertEqual([[controller window] firstResponder], table);
	[table selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];

	// Renamed while the list is open
	[self move:@"b" to:@"b2"];
	[controller confirm:nil];
	XCTAssertTrue([manager fileExistsAtPath:[self path:@"b2/picture.jpg"]]);
	XCTAssertEqualObjects([self names], (@[ @"a", @"b2" ]));

	// Without the keyboard the list is not used.
	[[controller window] makeFirstResponder:nil];
	[table selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
	[controller confirm:nil];
	XCTAssertFalse([manager fileExistsAtPath:[self path:@"a/picture.jpg"]]);

	[[controller window] orderOut:nil];
	[controller performSelector:NSSelectorFromString(@"dismantle")]; // what closing the window does
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

@end
