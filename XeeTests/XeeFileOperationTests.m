//
//  XeeFileOperationTests.m
//  XeeTests
//
//  Copying, moving, renaming and saving must never lose a file: not when the destination is
//  the file itself under another path, and not when writing fails.
//

#import <XCTest/XCTest.h>
#import <signal.h>
#import <sys/resource.h>
#import <sys/stat.h>
#import <XADMaster/CSFileHandle.h>
#import "XeeDirectorySource.h"
#import "XeeFSRef.h"
#import "XeeJPEGLoader.h"
#import "XeeJPEGLosslessSaving.h"
#import "XeeSafeFileOperations.h"

@interface XeeFileOperationTests : XCTestCase {
	NSString *directory;
	NSFileManager *manager;
}
@end

@implementation XeeFileOperationTests

- (void)setUp
{
	manager = [NSFileManager defaultManager];
	directory = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[manager createDirectoryAtPath:[self path:@"source"] withIntermediateDirectories:YES attributes:nil error:NULL];
	[manager createDirectoryAtPath:[self path:@"destination"] withIntermediateDirectories:YES attributes:nil error:NULL];
	[manager createSymbolicLinkAtPath:[self path:@"link"] withDestinationPath:[self path:@"source"] error:NULL];
	NSString *picture = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"];
	XCTAssertTrue([manager copyItemAtPath:picture toPath:[self path:@"source/a.jpg"] error:NULL]);
}

- (void)tearDown
{
	[manager removeItemAtPath:directory error:NULL];
	[directory release];
}

- (NSString *)path:(NSString *)name
{
	return [directory stringByAppendingPathComponent:name];
}

- (NSData *)contents:(NSString *)name
{
	return [NSData dataWithContentsOfFile:[self path:name]];
}

- (void)write:(NSString *)text to:(NSString *)name
{
	XCTAssertTrue([[text dataUsingEncoding:NSUTF8StringEncoding] writeToFile:[self path:name] atomically:NO]);
}

- (XeeDirectorySource *)source
{
	XeeDirectorySource *source = [[[XeeDirectorySource alloc] initWithRef:[XeeFSRef refForPath:[self path:@"source/a.jpg"]]] autorelease];
	[source start];
	return source;
}

- (NSArray *)namesIn:(XeeDirectorySource *)source
{
	NSMutableArray *names = [NSMutableArray array];
	for (NSInteger index = 0; index < [source numberOfImages]; index++)
		[names addObject:[[source entryAtIndex:index] descriptiveName]];
	return names;
}

- (void)testSortOrders
{
	// The names, sizes and dates all give another order; .jpg and .jpeg are one kind.
	NSArray *files = @[ @"b.jpeg", @"c.png", @"d.jpg", @"e.gif" ];
	NSArray *sizes = @[ @30, @10, @40, @20 ], *ages = @[ @300, @100, @200, @400 ];
	for (NSUInteger i = 0; i < [files count]; i++) {
		NSString *path = [[self path:@"destination"] stringByAppendingPathComponent:files[i]];
		XCTAssertTrue([[NSMutableData dataWithLength:[sizes[i] integerValue]] writeToFile:path atomically:NO]);
		NSDate *date = [NSDate dateWithTimeIntervalSinceNow:-[ages[i] doubleValue]];
		[manager setAttributes:@{NSFileModificationDate : date} ofItemAtPath:path error:NULL];
	}
	XeeDirectorySource *source = [[[XeeDirectorySource alloc] initWithDirectory:[XeeFSRef refForPath:[self path:@"destination"]]] autorelease];
	[source setSortReversed:NO]; // whatever the user running the tests has set
	[source start];

	NSDictionary *orders = @{
		@(XeeNameSortOrder) : @[ @"b.jpeg", @"c.png", @"d.jpg", @"e.gif" ],
		@(XeeDateSortOrder) : @[ @"c.png", @"d.jpg", @"b.jpeg", @"e.gif" ],
		@(XeeSizeSortOrder) : @[ @"d.jpg", @"b.jpeg", @"e.gif", @"c.png" ],
	};
	for (NSNumber *order in orders) {
		[source setSortOrder:[order integerValue]];
		XCTAssertEqualObjects([self namesIn:source], orders[order]);
		[source setSortReversed:YES];
		XCTAssertEqualObjects([self namesIn:source], [[orders[order] reverseObjectEnumerator] allObjects]);
		XCTAssertEqual([source sortOrder], [order integerValue]);
		[source setSortReversed:NO];
	}

	// The names of the kinds, and so their order, depend on the language.
	[source setSortOrder:XeeKindSortOrder];
	NSArray *names = [self namesIn:source];
	XCTAssertEqual([names count], 4);
	XCTAssertEqual([names indexOfObject:@"d.jpg"], [names indexOfObject:@"b.jpeg"] + 1, @"%@", names);
	[source setSortReversed:YES];
	XCTAssertEqualObjects([self namesIn:source], [[names reverseObjectEnumerator] allObjects]);
	[source stop];
}

- (void)testCopyAndMoveReplaceTheDestination
{
	NSData *picture = [self contents:@"source/a.jpg"];
	[self write:@"old" to:@"destination/a.jpg"];
	XCTAssertTrue([[self source] copyCurrentImageTo:[self path:@"destination/a.jpg"] error:NULL]);
	XCTAssertEqualObjects([self contents:@"destination/a.jpg"], picture);
	XCTAssertEqualObjects([self contents:@"source/a.jpg"], picture);

	[self write:@"old" to:@"destination/a.jpg"];
	XCTAssertTrue([[self source] moveCurrentImageTo:[self path:@"destination/a.jpg"] error:NULL]);
	XCTAssertEqualObjects([self contents:@"destination/a.jpg"], picture);
	XCTAssertNil([self contents:@"source/a.jpg"]);
	XCTAssertEqualObjects([manager contentsOfDirectoryAtPath:[self path:@"destination"] error:NULL], @[ @"a.jpg" ]);
}

- (void)testCopyAndMoveOntoItself
{
	NSData *picture = [self contents:@"source/a.jpg"];
	NSMutableArray *samefile = [NSMutableArray arrayWithObject:[self path:@"link/a.jpg"]];
	if ([manager fileExistsAtPath:[self path:@"SOURCE/A.JPG"]]) // not on case-sensitive volumes
		[samefile addObject:[self path:@"SOURCE/A.JPG"]];

	for (NSString *destination in samefile) {
		XeeDirectorySource *source = [self source];
		XCTAssertTrue([source isCurrentImageAtPath:destination], @"%@", destination);
		XCTAssertFalse([source copyCurrentImageTo:destination error:NULL], @"%@", destination);
		XCTAssertFalse([source moveCurrentImageTo:destination error:NULL], @"%@", destination);
		XCTAssertEqualObjects([self contents:@"source/a.jpg"], picture, @"%@", destination);
	}
	XCTAssertFalse([[self source] isCurrentImageAtPath:[self path:@"destination/a.jpg"]]);
}

- (void)testFailedCopyKeepsTheDestination
{
	[self write:@"old" to:@"destination/a.jpg"];
	NSError *error = nil;
	XCTAssertFalse(XeeCopyFileReplacing([self path:@"source/missing.jpg"], [self path:@"destination/a.jpg"], &error));
	XCTAssertNotNil(error);
	XCTAssertFalse(XeeMoveFileReplacing([self path:@"source/missing.jpg"], [self path:@"destination/a.jpg"], &error));
	XCTAssertEqualObjects([self contents:@"destination/a.jpg"], [@"old" dataUsingEncoding:NSUTF8StringEncoding]);
	XCTAssertEqual([[manager contentsOfDirectoryAtPath:[self path:@"destination"] error:NULL] count], 1);
}

- (void)testRenameChangingOnlyCase
{
	XCTAssertTrue([[self source] renameCurrentImageTo:@"A.jpg" error:NULL]);
	XCTAssertEqualObjects([manager contentsOfDirectoryAtPath:[self path:@"source"] error:NULL], @[ @"A.jpg" ]);

	XCTAssertTrue([manager copyItemAtPath:[self path:@"source/A.jpg"] toPath:[self path:@"source/b.jpg"] error:NULL]);
	XeeDirectorySource *other = [[[XeeDirectorySource alloc] initWithRef:[XeeFSRef refForPath:[self path:@"source/b.jpg"]]] autorelease];
	[other start];
	XCTAssertEqualObjects([other filenameOfCurrentImage], @"b.jpg");
	XCTAssertFalse([other renameCurrentImageTo:@"A.jpg" error:NULL]);
	XCTAssertEqual([[manager contentsOfDirectoryAtPath:[self path:@"source"] error:NULL] count], 2);
}

- (XeeJPEGImage *)loadPicture
{
	XeeJPEGImage *image = [[[XeeJPEGImage alloc] initWithHandle:[CSFileHandle fileHandleForReadingAtPath:[self path:@"source/a.jpg"]]] autorelease];
	while (image && [image needsLoading])
		[image runLoader];
	return image;
}

- (void)testLosslessSaveOverTheOriginal
{
	NSString *path = [self path:@"source/a.jpg"];
	NSData *before = [self contents:@"source/a.jpg"];
	struct stat infobefore, infoafter;
	stat([path fileSystemRepresentation], &infobefore);

	XeeJPEGImage *image = [self loadPicture];
	[image setOrientation:XeeRotateCWTransformation];
	XCTAssertTrue([image losslessSaveTo:path flags:0]);

	stat([path fileSystemRepresentation], &infoafter);
	XCTAssertEqual(infobefore.st_ino, infoafter.st_ino, @"the file keeps its identity");
	XCTAssertNotEqualObjects([self contents:@"source/a.jpg"], before);
	XCTAssertTrue([[self loadPicture] loaded]);
	XCTAssertEqual([[manager contentsOfDirectoryAtPath:[self path:@"source"] error:NULL] count], 1, @"no backup left");
}

// A limit on the size of files stands in for a full disk.
- (void)testFailedLosslessSaveKeepsTheOriginal
{
	NSString *path = [self path:@"source/a.jpg"];
	NSData *before = [self contents:@"source/a.jpg"];
	XeeJPEGImage *image = [self loadPicture];
	[image setOrientation:XeeRotateCWTransformation];

	struct rlimit limit, lowlimit;
	getrlimit(RLIMIT_FSIZE, &limit);
	lowlimit = limit;
	lowlimit.rlim_cur = 1000;
	void (*handler)(int) = signal(SIGXFSZ, SIG_IGN);
	setrlimit(RLIMIT_FSIZE, &lowlimit);
	BOOL saved = [image losslessSaveTo:path flags:0];
	setrlimit(RLIMIT_FSIZE, &limit);
	signal(SIGXFSZ, handler);

	XCTAssertFalse(saved);
	XCTAssertEqualObjects([self contents:@"source/a.jpg"], before);
	XCTAssertEqual([[manager contentsOfDirectoryAtPath:[self path:@"source"] error:NULL] count], 1);
}

@end
