#import "XeeArchiveSource.h"
#import "XeeImage.h"

#import <unistd.h>

@implementation XeeArchiveSource

+ (NSArray *)fileTypes
{
	static NSArray *types;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		NSMutableArray *toAdd = [NSMutableArray arrayWithCapacity:27];
		[toAdd addObjectsFromArray:
				   @[ @"zip", @"cbz", @"rar", @"cbr", @"7z", @"cb7", @"lha", @"lzh",
					  @"000", @"001", @"iso", @"bin", @"alz", @"sit", @"sitx" ]];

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
		tmpdir = [[NSTemporaryDirectory() stringByAppendingPathComponent:
											  [NSString stringWithFormat:@"Xee-archive-%04lx%04lx%04lx", random() & 0xffff, random() & 0xffff, random() & 0xffff]]
			retain];

		[[NSFileManager defaultManager] createDirectoryAtPath:tmpdir withIntermediateDirectories:NO attributes:nil error:nil];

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
	[[NSFileManager defaultManager] removeItemAtPath:tmpdir error:NULL];

	[parser release];
	[tmpdir release];

	[super dealloc];
}

- (void)start
{
	[self startListUpdates];

	@try {
		n = 0;
		[parser setDelegate:self];
		[parser parse];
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

- (void)archiveParser:(XADArchiveParser *)dummy foundEntryWithDictionary:(NSDictionary *)dict
{
	NSNumber *isdir = [dict objectForKey:XADIsDirectoryKey];
	NSNumber *islink = [dict objectForKey:XADIsLinkKey];

	if (isdir && [isdir boolValue])
		return;
	if (islink && [islink boolValue])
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
	}
}

- (void)archiveParserNeedsPassword:(XADArchiveParser *)dummy
{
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
		else
			date = 0;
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
		if (!ref) {
			int fh = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0666);
			if (fh == -1)
				return nil;

			@try {
				CSHandle *srchandle = [parser handleForEntryWithDictionary:dict wantChecksum:NO];
				if (!srchandle)
					@throw @"Failed to get handle";

				uint8_t buf[65536];
				for (;;) {
					int actual = [srchandle readAtMost:sizeof(buf) toBuffer:buf];
					if (actual == 0)
						break;
					if (write(fh, buf, actual) != actual)
						@throw @"Failed to write to file";
				}
			}
			@catch (id e) {
				NSLog(@"Error extracting file %@ from archive %@: %@", [self descriptiveName], [parser filename], e);
				close(fh);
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
	return parser == other->parser && dict == other->dict;
}

- (NSUInteger)hash
{
	return (uintptr_t)parser ^ (uintptr_t)dict;
}

@end
