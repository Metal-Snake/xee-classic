#import "XeeFSRef.h"

#include <sys/attr.h>
#include <sys/xattr.h>
#include <unistd.h>

@implementation XeeFSRef

+ (id)refForPath:(NSString *)path
{
	return [[[self alloc] initWithPath:path] autorelease];
}

+ (instancetype)refWithFileURL:(NSURL *)path
{
	return [[[self alloc] initWithFileURL:path] autorelease];
}

- (id)initWithPath:(NSString *)path
{
	if (!path) {
		[self release];
		return nil;
	}
	return [self initWithFileURL:[NSURL fileURLWithPath:path]];
}

- (instancetype)initWithFileURL:(NSURL *)path
{
	if (self = [super init]) {
		if (![path isFileURL] || ![path checkResourceIsReachableAndReturnError:NULL]) {
			[self release];
			return nil;
		}

		// A file reference URL tracks the file itself rather than its path.
		NSURL *refurl = [path fileReferenceURL];
		url = [(refurl ? refurl : path) retain];
		enumerator = nil;

		id identifier = nil;
		[url getResourceValue:&identifier forKey:NSURLFileResourceIdentifierKey error:NULL];
		fileid = [identifier retain];
		hash = [fileid hash];
	}
	return self;
}

- (void)dealloc
{
	[enumerator release];
	[fileid release];
	[url release];
	[super dealloc];
}

// Fetches a fresh resource value; NSURL caches them otherwise.
- (id)resourceValueForKey:(NSURLResourceKey)key
{
	[url removeCachedResourceValueForKey:key];
	id value = nil;
	if (![url getResourceValue:&value forKey:key error:NULL])
		return nil;
	return value;
}

- (BOOL)isValid
{
	return [url checkResourceIsReachableAndReturnError:NULL];
}

- (BOOL)isDirectory
{
	return [[self resourceValueForKey:NSURLIsDirectoryKey] boolValue];
}

- (BOOL)isRemote
{
	NSNumber *islocal = [self resourceValueForKey:NSURLVolumeIsLocalKey];
	if (!islocal)
		return NO;
	return ![islocal boolValue];
}

- (NSString *)name
{
	return [self resourceValueForKey:NSURLNameKey];
}

- (NSString *)path
{
	return [url path];
}

- (const char *)fileSystemRepresentation
{
	return [[self URL] fileSystemRepresentation];
}

- (NSURL *)URL
{
	NSURL *pathurl = [url filePathURL];
	return pathurl ? pathurl : url;
}

- (XeeFSRef *)parent
{
	NSURL *parent = nil;
	if (![url getResourceValue:&parent forKey:NSURLParentDirectoryURLKey error:NULL] || !parent)
		return nil;
	return [[[XeeFSRef alloc] initWithFileURL:parent] autorelease];
}

- (off_t)dataSize
{
	return [[self resourceValueForKey:NSURLFileSizeKey] longLongValue];
}

- (off_t)dataPhysicalSize
{
	return [[self resourceValueForKey:NSURLFileAllocatedSizeKey] longLongValue];
}

- (off_t)resourceSize
{
	const char *fsrep = [self fileSystemRepresentation];
	if (!fsrep)
		return 0;
	ssize_t size = getxattr(fsrep, XATTR_RESOURCEFORK_NAME, NULL, 0, 0, 0);
	return size > 0 ? size : 0;
}

- (off_t)resourcePhysicalSize
{
	off_t total = [[self resourceValueForKey:NSURLTotalFileAllocatedSizeKey] longLongValue];
	off_t data = [self dataPhysicalSize];
	return total > data ? total - data : 0;
}

- (CFAbsoluteTime)timeForKey:(NSURLResourceKey)key
{
	NSDate *date = [self resourceValueForKey:key];
	return date ? [date timeIntervalSinceReferenceDate] : 0;
}

- (CFAbsoluteTime)creationTime
{
	return [self timeForKey:NSURLCreationDateKey];
}

- (CFAbsoluteTime)modificationTime
{
	return [self timeForKey:NSURLContentModificationDateKey];
}

- (CFAbsoluteTime)attributeModificationTime
{
	return [self timeForKey:NSURLAttributeModificationDateKey];
}

- (CFAbsoluteTime)accessTime
{
	return [self timeForKey:NSURLContentAccessDateKey];
}

- (CFAbsoluteTime)backupTime
{
	const char *fsrep = [self fileSystemRepresentation];
	if (!fsrep)
		return 0;

	struct attrlist attrs = {0};
	attrs.bitmapcount = ATTR_BIT_MAP_COUNT;
	attrs.commonattr = ATTR_CMN_BKUPTIME;

	struct {
		u_int32_t length;
		struct timespec backup;
	} __attribute__((aligned(4), packed)) buf;

	if (getattrlist(fsrep, &attrs, &buf, sizeof(buf), 0) != 0)
		return 0;
	if (buf.backup.tv_sec == 0 && buf.backup.tv_nsec == 0)
		return 0;
	return (CFAbsoluteTime)buf.backup.tv_sec - kCFAbsoluteTimeIntervalSince1970 + buf.backup.tv_nsec / 1e9;
}

- (NSString *)HFSCodeForAttribute:(NSFileAttributeKey)key
{
	NSString *path = [self path];
	if (!path)
		return nil;
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
	OSType code = [[attrs objectForKey:key] unsignedIntValue];
	if (!code)
		return nil;
	return NSFileTypeForHFSTypeCode(code);
}

- (NSString *)HFSTypeCode
{
	return [self HFSCodeForAttribute:NSFileHFSTypeCode];
}

- (NSString *)HFSCreatorCode
{
	return [self HFSCodeForAttribute:NSFileHFSCreatorCode];
}

- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive
{
	return [self startReadingDirectoryWithRecursion:recursive error:NULL];
}

- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive error:(NSError **)error
{
	[self stopReadingDirectory];

	if (![self isDirectory]) {
		if (error) {
			*error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadInvalidFileNameError userInfo:@{NSURLErrorKey : [self URL]}];
		}
		return NO;
	}

	NSDirectoryEnumerationOptions options = recursive ? 0 : NSDirectoryEnumerationSkipsSubdirectoryDescendants;
	__block NSError *enumerror = nil;
	enumerator = [[[NSFileManager defaultManager] enumeratorAtURL:[self URL]
									   includingPropertiesForKeys:nil
														  options:options
													 errorHandler:^BOOL(NSURL *erroredurl, NSError *err) {
														 if (!enumerror)
															 enumerror = [err retain];
														 return YES; // keep going, like FSIterator did
													 }] retain];
	[enumerror autorelease];

	if (enumerator)
		return YES;

	if (error) {
		*error = enumerror ? enumerror : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil];
	}
	return NO;
}

- (void)stopReadingDirectory
{
	[enumerator release];
	enumerator = nil;
}

- (XeeFSRef *)nextDirectoryEntry
{
	if (!enumerator)
		return nil;

	NSURL *entryurl;
	while ((entryurl = [enumerator nextObject])) {
		XeeFSRef *entry = [[[XeeFSRef alloc] initWithFileURL:entryurl] autorelease];
		if (entry)
			return entry;
		// The entry vanished in the meantime; skip it.
	}

	[self stopReadingDirectory];
	return nil;
}

- (NSArray *)directoryContents
{
	if (![self startReadingDirectoryWithRecursion:NO])
		return nil;

	NSMutableArray *array = [NSMutableArray array];
	XeeFSRef *entry;
	while ((entry = [self nextDirectoryEntry])) {
		[array addObject:entry];
	}

	return array;
}

- (BOOL)isEqual:(XeeFSRef *)other
{
	if (![other isKindOfClass:[XeeFSRef class]])
		return NO;
	if (hash != other->hash)
		return NO;
	if (fileid && other->fileid)
		return [fileid isEqual:other->fileid];
	return [[self path] isEqual:[other path]];
}

- (NSComparisonResult)compare:(XeeFSRef *)other
{
	return [[self path] compare:[other path] options:NSCaseInsensitiveSearch | NSNumericSearch];
}

- (NSComparisonResult)compare:(XeeFSRef *)other options:(NSStringCompareOptions)options
{
	return [[self path] compare:[other path] options:options];
}

- (NSUInteger)hash
{
	return hash;
}

- (NSString *)description
{
	return [self path];
}

- (id)copyWithZone:(NSZone *)zone
{
	return [[XeeFSRef allocWithZone:zone] initWithFileURL:url];
}

@end
