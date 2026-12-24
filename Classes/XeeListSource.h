#import "XeeImageSource.h"

@class XeeListEntry;

@interface XeeListSource : XeeImageSource {
	NSMutableArray *entries;
	NSRecursiveLock *listlock, *loadlock;
	NSArray *types;

	XeeListEntry *currentry, *nextentry, *preventry;
	XeeChange changes;
	NSInteger oldindex;

	BOOL loader_running, exiting;
	XeeImage *loadingimage;
}

- (instancetype)init;

- (void)stop;

@property (readonly) NSInteger numberOfImages;
@property (readonly) NSInteger indexOfCurrentImage;
- (NSString *)descriptiveNameOfCurrentImage;

- (void)pickImageAtIndex:(NSInteger)index next:(NSInteger)next;
- (void)pickImageAtIndex:(NSInteger)index;

- (void)startListUpdates;
- (void)endListUpdates;

- (void)addEntry:(XeeListEntry *)entry;
- (void)addEntryUnlessExists:(XeeListEntry *)entry;
- (void)removeEntry:(XeeListEntry *)entry;
- (void)removeEntryMatchingObject:(id)obj;
- (void)removeAllEntries;

- (void)setCurrentEntry:(XeeListEntry *)entry;
- (void)setPreviousEntry:(XeeListEntry *)entry;
- (void)setNextEntry:(XeeListEntry *)entry;

- (void)launchLoader;
- (void)loader;

@end

@interface XeeListEntry : NSObject <NSCopying> {
	XeeImage *savedimage;
	int imageretain;
	uint64_t serialnumber; // no other entry has it
}

- (instancetype)init;
- (instancetype)initAsCopyOf:(XeeListEntry *)other;

- (NSString *)descriptiveName;
// Differs for every image and every state of its file; names its thumbnail in the cache.
- (NSString *)thumbnailIdentifier;
// The file with the image, extracted from its archive if needed, or nil if the image has no
// file of its own. Can take long.
- (NSString *)extractedPath;
- (BOOL)matchesObject:(id)obj;

- (void)retainImage;
- (void)releaseImage;
- (XeeImage *)image;
- (XeeImage *)produceImage;

- (id)copyWithZone:(NSZone *)zone;

@end
