//
//  XeeArchiveTests.m
//  XeeTests
//
//  Tests reading archives through XADMaster (archive/, see archive/README.md):
//  - every entry of ZIP, 7z (also split into volumes), RAR 4, RAR 5, LHA, ISO 9660 and
//    StuffIt archives comes out with a correct checksum;
//  - XeeArchiveSource finds exactly the pictures in an archive and extracts them
//    unchanged;
//  - malformed and cut-short archives must not crash Xee.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import <XADMaster/XADArchiveParser.h>
#import "XeeArchiveSource.h"

// Collects the entries an archive parser reports, and answers a password request.
@interface XeeTestArchiveDelegate : NSObject {
@public
	NSMutableArray<NSDictionary *> *entries;
	NSString *password;
}
@end

@implementation XeeTestArchiveDelegate
- (instancetype)init
{
	if (self = [super init])
		entries = [[NSMutableArray alloc] init];
	return self;
}

- (void)dealloc
{
	[entries release];
	[password release];
	[super dealloc];
}

- (void)archiveParser:(XADArchiveParser *)parser foundEntryWithDictionary:(NSDictionary *)dict
{
	[entries addObject:dict];
}

- (void)archiveParserNeedsPassword:(XADArchiveParser *)parser
{
	if (password)
		[parser setPassword:password];
}
@end

@interface XeeArchiveTests : XCTestCase
@end

@implementation XeeArchiveTests

+ (NSString *)archiveDirectory:(NSString *)name
{
	return [[[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"archive"] stringByAppendingPathComponent:name];
}

+ (NSArray<NSString *> *)filesIn:(NSString *)directory
{
	NSMutableArray *paths = [NSMutableArray array];
	for (NSString *name in [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:NULL] sortedArrayUsingSelector:@selector(compare:)])
		if (![name hasPrefix:@"."] && ![name hasSuffix:@".md"] && ![name hasSuffix:@".002"])
			[paths addObject:[directory stringByAppendingPathComponent:name]];
	return paths;
}

// Parses an archive and reads every file in it, checking checksums where the format
// has them. Returns the number of files, or -1 when the archive could not be read.
// Exceptions are XADMaster's way of reporting errors and count as failures.
- (NSInteger)readAllFilesOf:(NSString *)path password:(NSString *)password checksumsOK:(BOOL *)checksumsOK
{
	*checksumsOK = YES;
	XeeTestArchiveDelegate *delegate = [[[XeeTestArchiveDelegate alloc] init] autorelease];
	delegate->password = [password copy];
	NSInteger files = 0;
	@try {
		XADArchiveParser *parser = [XADArchiveParser archiveParserForPath:path];
		if (!parser)
			return -1;
		[parser setDelegate:delegate];
		if (password)
			[parser setPassword:password];
		[parser parse];

		for (NSDictionary *entry in delegate->entries) {
			if ([entry[XADIsDirectoryKey] boolValue] || [entry[XADIsLinkKey] boolValue])
				continue;
			@autoreleasepool {
				CSHandle *handle = [parser handleForEntryWithDictionary:entry wantChecksum:YES];
				uint8_t buffer[65536];
				while ([handle readAtMost:sizeof(buffer) toBuffer:buffer] > 0)
					;
				if ([handle hasChecksum] && ![handle isChecksumCorrect])
					*checksumsOK = NO;
			}
			files++;
		}
	}
	@catch (id exception) {
		return -1;
	}
	return files;
}

- (void)testArchivesExtractWithCorrectChecksums
{
	for (NSString *path in [[self class] filesIn:[[self class] archiveDirectory:@"good"]]) {
		NSString *name = [path lastPathComponent];
		NSString *password = [name hasPrefix:@"password-"] ? @"1234567" : nil;
		BOOL checksumsOK;
		NSInteger files = [self readAllFilesOf:path password:password checksumsOK:&checksumsOK];
		XCTAssertGreaterThan(files, 0, @"%@ could not be read", name);
		XCTAssertTrue(checksumsOK, @"%@: wrong checksum", name);
	}
}

// What the user sees: XeeArchiveSource lists the three pictures, skips the text file and
// folders, and extracts each picture byte for byte.
- (void)testPicturesInArchives
{
	NSString *testDirectory = [@__FILE__ stringByDeletingLastPathComponent];
	NSDictionary *originals = @{
		@"page1.png" : [testDirectory stringByAppendingPathComponent:@"pngsuite/basn2c08.png"],
		@"page2.jpg" : [testDirectory stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"],
		@"page3.gif" : [testDirectory stringByAppendingPathComponent:@"gif/suite/static_transparent.gif"],
	};
	for (NSString *name in @[ @"images.zip", @"images.cbz", @"images.7z", @"split.7z.001", @"images.iso",
							 @"xee_zstd.zip", @"xee_xz.zip", @"xee_images.tar.gz", @"xee_images.tbz2",
							 @"xee_images.tar.xz", @"xee_images.tar.zst", @"xee_images.tzst", @"xee_mac.zip" ]) {
		NSString *path = [[[self class] archiveDirectory:@"good"] stringByAppendingPathComponent:name];
		XeeArchiveSource *source = [[[XeeArchiveSource alloc] initWithArchive:path] autorelease];
		XCTAssertNotNil(source, @"%@", name);
		[source start];
		XCTAssertEqual([source numberOfImages], 3, @"%@", name);

		// XeeListSource keeps its entries in an instance variable without accessor.
		NSArray *entries = object_getIvar(source, class_getInstanceVariable([XeeListSource class], "entries"));
		NSMutableSet *found = [NSMutableSet set];
		for (XeeArchiveEntry *entry in entries) {
			NSString *filename = [entry filename];
			[found addObject:filename];
			XeeFSRef *ref = [entry ref];
			XCTAssertNotNil(ref, @"%@: %@ not extracted", name, filename);
			NSData *extracted = [NSData dataWithContentsOfFile:[ref path]];
			NSData *original = [NSData dataWithContentsOfFile:originals[filename]];
			XCTAssertEqualObjects(extracted, original, @"%@: %@ differs", name, filename);
		}
		XCTAssertEqualObjects(found, [NSSet setWithArray:[originals allKeys]], @"%@", name);
	}
}

// Details XADMaster got wrong before December 2026, see archive/make-good.py.
- (void)testRareArchives
{
	NSDictionary<NSString *, NSArray *> *expected = @{
		@"xee_shrink.zip" : @[ @"a.txt" ],
		@"xee_trim.arc" : @[ @"A.TXT" ],
		@"xee_dos_attributes.zip" : @[ @"a.txt" ],
		@"xee_rar5_inside.tar" : @[ @"a.rar", @"b.txt" ],
		@"xee_rar5_inside.cpio" : @[ @"a.rar", @"b.txt" ],
		@"xee_rar4_inside.iso" : @[ @"A.RAR", @"B.TXT" ],
		@"xee_zstd.7z" : @[ @"a.txt" ],
		@"xee_frames.tar.zst" : @[ @"xee_frames.tar" ],
	};
	// The Open dialog offers them.
	for (NSString *extension in @[ @"zip", @"arc", @"tar", @"iso", @"tgz", @"tbz2", @"xz", @"txz", @"zst", @"tzst" ])
		XCTAssertTrue([[XeeArchiveSource fileTypes] containsObject:extension], @"%@", extension);
	for (NSString *name in expected) {
		NSString *path = [[[self class] archiveDirectory:@"good"] stringByAppendingPathComponent:name];
		XeeTestArchiveDelegate *delegate = [[[XeeTestArchiveDelegate alloc] init] autorelease];
		XADArchiveParser *parser = [XADArchiveParser archiveParserForPath:path];
		[parser setDelegate:delegate];
		[parser parse];
		NSMutableArray *found = [NSMutableArray array];
		for (NSDictionary *entry in delegate->entries) {
			[found addObject:[entry[XADFileNameKey] string]];
			XCTAssertFalse([entry[XADIsLinkKey] boolValue], @"%@", name);
		}
		XCTAssertEqualObjects(found, expected[name], @"%@", name);
	}
}

// An archive inside of a compressed file is unpacked within the same limit as a picture, and
// nothing stays behind.
- (void)testInnerArchives
{
	// The unpacked TAR is deleted at once, but its pictures can still be read, see
	// testPicturesInArchives.
	XeeArchiveSource *whole = [[[XeeArchiveSource alloc] initWithArchive:[[[self class] archiveDirectory:@"good"] stringByAppendingPathComponent:@"xee_images.tar.gz"]] autorelease];
	[whole start];
	NSString *wholefolder = object_getIvar(whole, class_getInstanceVariable([XeeArchiveSource class], "tmpdir"));
	for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:wholefolder error:NULL])
		XCTAssertFalse([name hasPrefix:@"archive"], @"%@", name);

	NSString *path = [[[self class] archiveDirectory:@"good"] stringByAppendingPathComponent:@"xee_images.tar.zst"];
	NSString *tmpdir;
	@autoreleasepool {
		XeeArchiveSource *source = [[[XeeArchiveSource alloc] initWithArchive:path] autorelease];
		[XeeArchiveSource setLargestExtractedSize:5000];
		[source start];
		[XeeArchiveSource setLargestExtractedSize:4ULL << 30];
		XCTAssertEqual([source numberOfImages], 0);
		tmpdir = [object_getIvar(source, class_getInstanceVariable([XeeArchiveSource class], "tmpdir")) copy];
		XCTAssertEqualObjects([[NSFileManager defaultManager] contentsOfDirectoryAtPath:tmpdir error:NULL], @[]);
	}
	// The thread that loads pictures may hold the source a moment longer.
	NSDate *latest = [NSDate dateWithTimeIntervalSinceNow:10];
	while ([[NSFileManager defaultManager] fileExistsAtPath:tmpdir] && [latest timeIntervalSinceNow] > 0)
		[NSThread sleepForTimeInterval:0.01];
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:tmpdir]);
	[tmpdir release];
}

// The unpacked pictures are deleted when Xee quits, although the archive is still open.
- (void)testQuittingRemovesUnpackedPictures
{
	NSString *path = [[[self class] archiveDirectory:@"good"] stringByAppendingPathComponent:@"images.zip"];
	XeeArchiveSource *source = [[[XeeArchiveSource alloc] initWithArchive:path] autorelease];
	[source start];
	NSArray *entries = object_getIvar(source, class_getInstanceVariable([XeeListSource class], "entries"));
	NSString *picture = [[(XeeArchiveEntry *)entries[0] ref] path];
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:picture]);

	// Only for this source: the notification itself would reach all of Xee.
	[source performSelector:@selector(removeTemporaryFolder:) withObject:nil];
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:[picture stringByDeletingLastPathComponent]]);
}

// Malformed archives, and good ones cut short, may fail but must not crash or hang.
- (void)testBrokenArchivesDoNotCrash
{
	BOOL checksumsOK;
	for (NSString *path in [[self class] filesIn:[[self class] archiveDirectory:@"broken"]])
		[self readAllFilesOf:path password:nil checksumsOK:&checksumsOK];

	NSString *temporary = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:temporary withIntermediateDirectories:YES attributes:nil error:NULL];
	for (NSString *path in [[self class] filesIn:[[self class] archiveDirectory:@"good"]]) {
		NSData *data = [NSData dataWithContentsOfFile:path];
		for (NSNumber *length in @[ @([data length] / 3), @([data length] / 2), @([data length] - 1) ]) {
			NSString *cut = [temporary stringByAppendingPathComponent:[path lastPathComponent]];
			[[data subdataWithRange:NSMakeRange(0, [length unsignedIntegerValue])] writeToFile:cut atomically:NO];
			[self readAllFilesOf:cut password:@"1234567" checksumsOK:&checksumsOK];
		}
	}
	[[NSFileManager defaultManager] removeItemAtPath:temporary error:NULL];
}

@end
