#import "XeeArchiveSource.h"
#import "XeeImage.h"

#include <sys/param.h>
#include <sys/mount.h>
#include <unistd.h>

// The most an archive entry may unpack to. A small archive can hold an entry that unpacks to
// any size; it must not fill the disk.
static uint64_t XeeLargestExtractedSize = 4ULL << 30;

// The number of bytes that may be written to an open file: at most half of the free space.
static uint64_t XeeExtractionLimit(int fd)
{
	struct statfs volume;
	if (fstatfs(fd, &volume) != 0)
		return XeeLargestExtractedSize;
	return MIN(XeeLargestExtractedSize, (uint64_t)volume.f_bavail * volume.f_bsize / 2);
}

// How many archives inside of each other are opened, as in pictures.tar.gz.
static const int XeeMostInnerArchives = 4;

@implementation XeeArchiveSource

+ (void)setLargestExtractedSize:(uint64_t)size
{
	XeeLargestExtractedSize = size;
}

+ (NSArray *)fileTypes
{
	static NSArray *types;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		NSMutableArray *toAdd = [NSMutableArray arrayWithCapacity:35];
		[toAdd addObjectsFromArray:
				   @[ @"zip", @"cbz", @"rar", @"cbr", @"7z", @"cb7", @"lha", @"lzh",
					  @"000", @"001", @"iso", @"bin", @"alz", @"sit", @"sitx", @"tar", @"arc",
					  @"tgz", @"tbz", @"tbz2", @"tb2", @"xz", @"txz", @"zst", @"tzst" ]];

		// File types from HFS codes:
		[toAdd addObject:NSFileTypeForHFSTypeCode('SIT!')];
		[toAdd addObject:NSFileTypeForHFSTypeCode('SITD')];
		[toAdd addObject:NSFileTypeForHFSTypeCode('SIT5')];

		[toAdd addObject:UTTypeGZIP.identifier];
		[toAdd addObject:UTTypeBZ2.identifier];
		[toAdd addObject:UTTypeZIP.identifier];
		[toAdd addObjectsFromArray:@[ @"com.pkware.zip-archive", @"public.zip-archive" ]];

		// other UTIs
		[toAdd addObject:@"org.7-zip.7-zip-archive"];
		[toAdd addObject:@"com.allume.stuffit-archive"];
		[toAdd addObject:@"com.stuffit.archive.sitx"];
		[toAdd addObject:@"public.iso-image"];
		[toAdd addObject:@"cx.c3.lha-archive"];
		[toAdd addObject:@"com.rarlab.rar-archive"];

		types = [toAdd copy];
	});

	return types;
}

- (id)initWithArchive:(NSString *)archivename
{
	if (self = [super init]) {
		filename = [archivename copy];

		parser = nil;
		// Creates a new folder that only this user can open.
		char template[PATH_MAX];
		NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Xee-archive-XXXXXXXX"];
		if (![pattern getFileSystemRepresentation:template maxLength:sizeof(template)] || !mkdtemp(template)) {
			[self release];
			return nil;
		}
		tmpdir = [[[NSFileManager defaultManager] stringWithFileSystemRepresentation:template length:strlen(template)] retain];
		// Open windows are not released when Xee quits, so dealloc is not enough.
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(removeTemporaryFolder:)
													 name:NSApplicationWillTerminateNotification
												   object:nil];

		[self setIcon:[[NSWorkspace sharedWorkspace] iconForFile:archivename]];
		[icon setSize:NSMakeSize(16, 16)];

		@try {
			parser = [[XADArchiveParser archiveParserForPath:archivename] retain];
		}
		@catch (id e) {
		}

		if (parser)
			return self;
	}

	[self release];
	return nil;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self removeTemporaryFolder:nil];

	[parser release];
	[innerarchive release];
	[tmpdir release];
	[filename release];

	[super dealloc];
}

// A picture that is being unpacked meanwhile does no harm: without the folder no new file can be
// created, and one that is open disappears when it is closed.
- (void)removeTemporaryFolder:(NSNotification *)notification
{
	if (tmpdir)
		[[NSFileManager defaultManager] removeItemAtPath:tmpdir error:NULL];
}

- (void)start
{
	[self startListUpdates];

	@try {
		n = 0;
		[parser setDelegate:self];
		[parser parse];

		// A compressed file such as pictures.tar.gz only contains another archive.
		for (int level = 0; level < XeeMostInnerArchives && n == 0 && innerarchive; level++) {
			if (![self openInnerArchive:level])
				break;
			[parser parse];
		}
	}
	@catch (id e) {
		NSLog(@"Error parsing archive file %@: %@", filename, e);
	}

	[self runSorter];

	[self endListUpdates];
	[self pickImageAtIndex:0];

	[parser release];
	parser = nil;
}

// Unpacks the archive found inside of the current one and makes it the current one. It goes to
// a file because jumping back to a picture in a packed stream means unpacking it all again.
- (BOOL)openInnerArchive:(int)level
{
	NSDictionary *dict = [innerarchive autorelease];
	innerarchive = nil;

	// Some parsers look at the extension.
	NSString *extension = [[[dict objectForKey:XADFileNameKey] string] pathExtension];
	NSString *path = [tmpdir stringByAppendingPathComponent:[NSString stringWithFormat:@"archive%d", level]];
	if ([extension length])
		path = [path stringByAppendingPathExtension:extension];

	XeeArchiveEntry *entry = [[[XeeArchiveEntry alloc] initWithArchiveParser:parser entry:dict realPath:path] autorelease];
	if (![entry ref])
		return NO;

	XADArchiveParser *innerparser = [XADArchiveParser archiveParserForPath:path];
	// The parser keeps the file open, so it can be read until then, but it does not stay behind
	// when Xee quits.
	unlink([path fileSystemRepresentation]);
	if (!innerparser)
		return NO;
	[innerparser setDelegate:self];
	[parser release];
	parser = [innerparser retain];
	return YES;
}

- (void)archiveParser:(XADArchiveParser *)dummy foundEntryWithDictionary:(NSDictionary *)dict
{
	NSNumber *isdir = [dict objectForKey:XADIsDirectoryKey];
	NSNumber *islink = [dict objectForKey:XADIsLinkKey];

	if (isdir && [isdir boolValue])
		return;
	if (islink && [islink boolValue])
		return;
	// macOS stores extra data of a file as a second entry of the same name.
	if ([[dict objectForKey:XADIsResourceForkKey] boolValue])
		return;

	NSString *name = [[dict objectForKey:XADFileNameKey] string];
	NSString *ext = [[name pathExtension] lowercaseString];
	NSNumber *typenum = [dict objectForKey:XADFileTypeKey];
	uint32_t typeval = typenum ? [typenum unsignedIntValue] : 0;
	NSString *type = NSFileTypeForHFSTypeCode(typeval);

	NSArray *filetypes = [XeeImage allFileTypes];

	if ([filetypes indexOfObject:ext] != NSNotFound || [filetypes indexOfObject:type] != NSNotFound) {
		NSString *realpath = [tmpdir stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", n++]];
		[self addEntry:[[[XeeArchiveEntry alloc]
						   initWithArchiveParser:parser
										   entry:dict
										realPath:realpath] autorelease]];
	} else if (!innerarchive && [[dict objectForKey:XADIsArchiveKey] boolValue]) {
		innerarchive = [dict retain];
	}
}

- (void)archiveParserNeedsPassword:(XADArchiveParser *)dummy
{
	// Images are also extracted in advance and for thumbnails, on other threads. Only the main
	// thread can ask; those extractions fail until it has.
	if ([NSThread isMainThread])
		[parser setPassword:[self demandPassword]];
}

- (NSString *)windowTitle
{
	return [NSString stringWithFormat:@"%@ (%@)", [filename lastPathComponent], [currentry descriptiveName]];
}

- (NSString *)windowRepresentedFilename
{
	return filename;
}

- (BOOL)canBrowse
{
	return currentry != nil;
}

- (BOOL)canSort
{
	return currentry != nil;
}

- (BOOL)canCopyCurrentImage
{
	return currentry != nil;
}

@end

@implementation XeeArchiveEntry
@synthesize path;
@synthesize size;
@synthesize time;

- (id)initWithArchiveParser:(XADArchiveParser *)parent entry:(NSDictionary *)entry realPath:(NSString *)realpath
{
	if (self = [super init]) {
		parser = [parent retain];
		// Mutable: the ZIP parser fills in facts from the local file header (the data
		// offset) on the first extraction, and refuses a dictionary it cannot change.
		dict = [entry mutableCopy];
		path = [realpath copy];
		ref = nil;

		size = [[dict objectForKey:XADFileSizeKey] unsignedLongLongValue];

		NSDate *date = [dict objectForKey:XADLastModificationDateKey];
		if (date)
			time = [date timeIntervalSinceReferenceDate];
	}
	return self;
}

- (id)initAsCopyOf:(XeeArchiveEntry *)other
{
	if (self = [super initAsCopyOf:other]) {
		parser = [other->parser retain];
		dict = [other->dict mutableCopy];
		ref = [other->ref retain];
		path = [other->path copy];
		size = other->size;
		time = other->time;
	}
	return self;
}

- (void)dealloc
{
	[parser release];
	[dict release];
	[path release];
	[ref release];
	[super dealloc];
}

- (NSString *)descriptiveName
{
	return [[dict objectForKey:XADFileNameKey] string];
}

- (XeeFSRef *)ref
{
	// All entries of an archive share its parser, and in solid archives (7z, RAR) one
	// decompressor. The loader thread extracts the next picture in advance while the main
	// thread may extract another one, or the same one, so extractions from one archive
	// take turns; a second caller for the same entry then finds it already extracted.
	@synchronized(parser) {
		if (!ref && !toolarge) {
			int fh = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0666);
			if (fh == -1)
				return nil;

			@try {
				CSHandle *srchandle = [parser handleForEntryWithDictionary:dict wantChecksum:NO];
				if (!srchandle)
					@throw @"Failed to get handle";

				uint64_t limit = XeeExtractionLimit(fh);
				toolarge = size > limit;

				uint64_t written = 0;
				uint8_t buf[65536];
				while (!toolarge) {
					int actual = [srchandle readAtMost:sizeof(buf) toBuffer:buf];
					if (actual == 0)
						break;
					written += actual;
					toolarge = written > limit; // the archive may have given a smaller size, or none
					if (toolarge)
						break;
					if (write(fh, buf, actual) != actual)
						@throw @"Failed to write to file";
				}
				if (toolarge) // not tried again, as it can take long
					@throw @"The file is too large";
			}
			@catch (id e) {
				NSLog(@"Error extracting file %@ from archive %@: %@", [self descriptiveName], [parser filename], e);
				close(fh);
				unlink([path fileSystemRepresentation]);
				return nil;
			}

			close(fh);

			ref = [[XeeFSRef alloc] initWithPath:path];
		}
	}
	return ref;
}

- (NSString *)filename
{
	//return [[NSFileManager defaultManager] displayNameAtPath:[[dict objectForKey:XADFileNameKey] string]];
	return [[[dict objectForKey:XADFileNameKey] string] lastPathComponent];
}

- (BOOL)isEqual:(XeeArchiveEntry *)other
{
	if (![other isKindOfClass:[XeeArchiveEntry class]]) {
		return NO;
	}
	return [path isEqual:other->path]; // every entry has a file of its own, shared by its copies
}

- (NSUInteger)hash
{
	return [path hash];
}

@end
