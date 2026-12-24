#import "XeeFileSource.h"

#import <XADMaster/XADArchive.h>

@interface XeeArchiveSource : XeeFileSource {
	NSString *filename;
	XADArchiveParser *parser;
	NSString *tmpdir;
	NSDictionary *innerarchive; // the first archive found inside of the one being parsed
	int n;
}

+ (NSArray *)fileTypes;
// The most a picture in an archive may unpack to, for the tests; 4 GB by default.
+ (void)setLargestExtractedSize:(uint64_t)size;

- (instancetype)initWithArchive:(NSString *)archivename;
- (void)dealloc;

- (void)start;

- (NSString *)windowTitle;
- (NSString *)windowRepresentedFilename;

- (BOOL)canBrowse;
- (BOOL)canSort;
- (BOOL)canCopyCurrentImage;

@end

@interface XeeArchiveEntry : XeeFileEntry {
	XADArchiveParser *parser;
	NSDictionary *dict;
	XeeFSRef *ref;
	NSString *path;
	uint64_t size;
	double time;
	BOOL toolarge;
}

- (instancetype)initWithArchiveParser:(XADArchiveParser *)parent
								entry:(NSDictionary *)entry
							 realPath:(NSString *)realpath;
- (instancetype)initAsCopyOf:(XeeArchiveEntry *)other;
- (void)dealloc;

- (NSString *)descriptiveName;
@property (readonly, retain) XeeFSRef *ref;
@property (readonly, copy) NSString *path;
@property (readonly, copy) NSString *filename;
@property (readonly) uint64_t size;
@property (readonly) double time;

- (BOOL)isEqual:(XeeArchiveEntry *)other;
- (NSUInteger)hash;

@end
