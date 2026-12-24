#import "XeeDirectorySource.h"
#import "XeeImage.h"
#import "XeeKQueue.h"
#import "CSDesktopServices.h"
#import "XeeStringAdditions.h"

#include <sys/stat.h>

@implementation XeeDirectorySource

- (id)initWithDirectory:(XeeFSRef *)directory
{
	if (self = [super init]) {
		imgref = dirref = nil;
		scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;

		first = nil;
		dirref = [directory retain];

		if (dirref)
			return self;
	}
	[self release];
	return nil;
}

- (id)initWithRef:(XeeFSRef *)ref
{
	return [self initWithRef:ref image:nil];
}

- (id)initWithImage:(XeeImage *)image
{
	return [self initWithRef:[image ref] image:image];
}

- (id)initWithRef:(XeeFSRef *)ref image:(XeeImage *)image
{
	if (self = [super init]) {
		imgref = dirref = nil;
		scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;

		first = [[XeeDirectoryEntry alloc] initWithRef:ref image:image];
		dirref = [[ref parent] retain];

		if (dirref)
			return self;
	}

	[self release];
	return nil;
}

- (void)dealloc
{
	[[XeeKQueue defaultKQueue] removeObserver:self ref:dirref];
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
	[dirref release];
	[imgref release];
	[first release];

	[super dealloc];
}

- (void)start
{
	[self startListUpdates];
	[self scanDirectory];
	if (first)
		[self addEntryUnlessExists:first];
	[self endListUpdates];

	if (first)
		[self pickImageAtIndex:[entries indexOfObject:first]];
	else
		[self pickImageAtIndex:0];

	[first release];
	first = nil;
}

- (void)stop
{
	[super stop];

	// A pending update or the loader can keep the source alive for a while.
	[[XeeKQueue defaultKQueue] removeObserver:self ref:dirref];
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
}

- (NSString *)windowTitle
{
	return [currentry descriptiveName];
}

- (NSString *)windowRepresentedFilename
{
	return [(XeeFileEntry *)currentry path];
}

- (BOOL)canBrowse
{
	return currentry != nil;
}

- (BOOL)canSort
{
	return currentry != nil;
}

- (BOOL)canRenameCurrentImage
{
	return currentry != nil;
}

- (BOOL)canDeleteCurrentImage
{
	return currentry != nil;
}

- (BOOL)canCopyCurrentImage
{
	return currentry != nil;
}

- (BOOL)canMoveCurrentImage
{
	return currentry != nil;
}

- (BOOL)canOpenCurrentImage
{
	return currentry != nil;
}

- (BOOL)canSaveCurrentImage
{
	// TODO: check if directory is writable
	//[dirref isWriteable]&&[imgref isWritable];
	return YES;
}

- (BOOL)renameCurrentImageTo:(NSString *)newname error:(NSError **)error
{
	BOOL success = [super renameCurrentImageTo:newname error:error];
	if (success) {
		[self scheduleImageRename];
	}
	return success;
}

- (BOOL)deleteCurrentImageWithError:(NSError **)error
{
	BOOL success = [super deleteCurrentImageWithError:error];
	if (success) {
		[self removeCurrentEntryAndUpdate];
	}
	return success;
}

- (BOOL)moveCurrentImageTo:(NSString *)destination error:(NSError **)error
{
	BOOL success = [super moveCurrentImageTo:destination error:error];
	if (success) {
		[self removeCurrentEntryAndUpdate];
	}
	return success;
}

- (NSArray<NSString *> *)pathsOfRenamableImages
{
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:[entries count]];
	for (XeeDirectoryEntry *entry in entries) {
		NSString *path = [entry path];
		if (path) // it may have been deleted just now
			[paths addObject:path];
	}
	return paths;
}

- (NSError *)renameCurrentImageTo:(NSString *)newname
{
	NSError *outErr = nil;
	if (![self renameCurrentImageTo:newname error:&outErr]) {
		return outErr;
	}
	return nil;
}

- (NSError *)deleteCurrentImage
{
	NSError *outErr = nil;
	if (![self deleteCurrentImageWithError:&outErr]) {
		return outErr;
	}
	return nil;
}

- (NSError *)moveCurrentImageTo:(NSString *)destination
{
	NSError *outErr = nil;
	if (![self moveCurrentImageTo:destination error:&outErr]) {
		return outErr;
	}
	return nil;
}

- (void)beginSavingImage:(XeeImage *)image
{
}

- (void)endSavingImage:(XeeImage *)image
{
	if ([[image ref] isEqual:[(XeeDirectoryEntry *)currentry ref]])
		[self scheduleImageRefresh];
}

- (void)setCurrentEntry:(XeeFileEntry *)entry
{
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
	[imgref release];
	imgref = nil;

	// Cancel pending image updates if the image changed.
	if (entry != currentry)
		scheduledimagerename = scheduledimagerefresh = NO;

	[super setCurrentEntry:entry];

	if (entry) {
		imgref = [[entry ref] retain];
		[[XeeKQueue defaultKQueue] addObserver:self
									  selector:@selector(fileChanged:)
										   ref:imgref
										 flags:NOTE_WRITE | NOTE_DELETE | NOTE_RENAME | NOTE_ATTRIB];
	}
}

- (void)fileChanged:(XeeKEvent *)event
{
	int flags = [event flags];
	XeeFSRef *ref = [event ref];

	if (ref != imgref)
		return; // Ignore spurious events after switching images

	if (flags & NOTE_WRITE)
		[self scheduleImageRefresh];

	if (flags & NOTE_ATTRIB) {
		if (sortorder == XeeDateSortOrder)
			[self sortFiles];
	}

	if (flags & NOTE_RENAME) {
		if ([ref isValid] && [[ref parent] isEqual:dirref])
			[self scheduleImageRename];
		else
			[self removeCurrentEntryAndUpdate];
	}

	if (flags & NOTE_DELETE)
		[self removeCurrentEntryAndUpdate];
}

- (void)directoryChanged:(XeeKEvent *)event
{
	int flags = [event flags];
	XeeFSRef *ref = [event ref];

	if (flags & NOTE_WRITE)
		[self scheduleDirectoryRefresh];

	if (flags & NOTE_RENAME) {
		if (![ref isValid])
			[self removeAllEntriesAndUpdate];
		else
			[[currentry image] triggerPropertyChangeAction];
	}

	if (flags & NOTE_DELETE)
		[self removeAllEntriesAndUpdate];
}

- (void)scheduleImageRename
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0];
	scheduledimagerename = YES;
}

- (void)scheduleImageRefresh
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0.2];
	scheduledimagerefresh = YES;
}

- (void)scheduleDirectoryRefresh
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0.2];
	scheduleddirrefresh = YES;
}

- (void)performScheduledTasks
{
	if (exiting)
		return; // for example when an image has been saved after its window was closed

	if (scheduledimagerename) {
		[[currentry image] triggerPropertyChangeAction];
		if ([self sortOrder] == XeeNameSortOrder || sortorder == XeeKindSortOrder)
			[self sortFiles];
	}

	if (scheduledimagerefresh) {
		// pretty stupid
		NSInteger index = [self indexOfCurrentImage];
		[self setCurrentEntry:nil];
		[self pickImageAtIndex:index next:nextentry ? [entries indexOfObject:nextentry] : -1];
		if (sortorder == XeeSizeSortOrder)
			[self sortFiles];
	}

	if (scheduleddirrefresh) {
		[self startListUpdates];
		[self readDirectory];
		[self endListUpdates];
	}

	scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;
}

- (void)showRestoredFile:(NSString *)path
{
	XeeFSRef *ref = [XeeFSRef refForPath:path];
	if (exiting || !ref || ![[ref parent] isEqual:dirref])
		return;
	if ([currentry matchesObject:ref]) // renamed back; keep the image with what was done to it
		return;

	// The folder has changed, but the notification about it may not have arrived yet.
	[self startListUpdates];
	[self readDirectory];
	[self endListUpdates];

	for (NSInteger index = 0; index < [entries count]; index++) {
		if ([[entries objectAtIndex:index] matchesObject:ref]) {
			[self pickImageAtIndex:index];
			return;
		}
	}
}

- (void)removeCurrentEntryAndUpdate
{
	[self startListUpdates];
	[self removeEntry:currentry];
	[self endListUpdates];
}

- (void)removeAllEntriesAndUpdate
{
	[self startListUpdates];
	[self removeAllEntries];
	[self endListUpdates];
}

- (void)scanDirectory
{
	if (sortorder == XeeDefaultSortOrder) {
		NSDictionary *dsdict = CSParseDSStore([[[dirref parent] path] stringByAppendingPathComponent:@".DS_Store"]);

		if (floor(NSAppKitVersionNumber) > 949) {
			NSData *lsvp = [[dsdict objectForKey:[dirref name]] objectForKey:@"lsvp"];
			if ([lsvp isKindOfClass:[NSData class]]) {
				NSDictionary *properties = (NSDictionary *)[NSPropertyListSerialization
					propertyListWithData:lsvp
								 options:NSPropertyListMutableContainersAndLeaves
								  format:nil
								   error:nil];

				NSString *sortcolumn = nil;
				if ([properties isKindOfClass:[NSDictionary class]])
					sortcolumn = [properties objectForKey:@"sortColumn"];

				if ([sortcolumn isEqual:@"dateModified"])
					sortorder = XeeDateSortOrder;
				else if ([sortcolumn isEqual:@"size"])
					sortorder = XeeSizeSortOrder;
				else if ([sortcolumn isEqual:@"kind"])
					sortorder = XeeKindSortOrder;
			}
		} else {
			NSData *lsvo = [[dsdict objectForKey:[dirref name]] objectForKey:@"lsvo"];
			if ([lsvo isKindOfClass:[NSData class]] && [lsvo length] >= 11) {
				switch (XeeBEUInt32((uint8_t *)[lsvo bytes] + 7)) {
					case 'phys':
						sortorder = XeeSizeSortOrder;
						break;
					case 'modd':
						sortorder = XeeDateSortOrder;
						break; // !5JrU4QOlH6
				}
			}
		}
	}

	[self readDirectory];

	[self setIcon:[[NSWorkspace sharedWorkspace] iconForFile:[dirref path]]];
	[icon setSize:NSMakeSize(16, 16)];

	[[XeeKQueue defaultKQueue] addObserver:self
								  selector:@selector(directoryChanged:)
									   ref:dirref
									 flags:NOTE_WRITE | NOTE_DELETE | NOTE_RENAME];
}

- (void)readDirectory
{
	//double starttime=XeeGetTime();

	NSDictionary *filetypes = [XeeImage fileTypeDictionary];
	NSMutableDictionary *oldentries = [NSMutableDictionary dictionary];

	NSEnumerator *enumerator = [entries objectEnumerator];
	XeeFileEntry *entry;
	while (entry = [enumerator nextObject])
		[oldentries setObject:entry forKey:[entry ref]];

	if (![dirref startReadingDirectoryWithRecursion:NO])
		return;

	[self removeAllEntries];

	XeeFSRef *subref;
	while ((subref = [dirref nextDirectoryEntry])) {
		NSString *name = [subref name];
		if ([name hasPrefix:@"._"])
			continue;

		NSString *ext = [[name pathExtension] lowercaseString];

		// The type of old Mac files takes time to find out, so only for those without a known extension.
		if ([filetypes objectForKey:ext] || [filetypes objectForKey:[subref HFSTypeCode]]) {
			XeeDirectoryEntry *entry = [oldentries objectForKey:subref];
			if (!entry)
				entry = [XeeDirectoryEntry entryWithRef:subref];
			[self addEntry:entry];
		}
	}

	//double sorttime=XeeGetTime();

	[self runSorter];

	//double endtime=XeeGetTime();
	//NSLog(@"readDirectory: %g s read, %g s sort, %g s total",sorttime-starttime,endtime-sorttime,endtime-starttime);
}

@end

@implementation XeeDirectoryEntry
@synthesize ref;
@synthesize size;
@synthesize time;

+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref
{
	return [self entryWithRef:ref image:nil];
}

+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref image:(XeeImage *)image
{
	return [[[XeeDirectoryEntry alloc] initWithRef:ref image:image] autorelease];
}

- (id)initWithRef:(XeeFSRef *)fsref
{
	return [self initWithRef:fsref image:nil];
}

- (id)initWithRef:(XeeFSRef *)fsref image:(XeeImage *)image
{
	if (self = [super init]) {
		ref = [fsref retain];
		savedimage = [image retain];
		//[self readAttributes];
	}
	return self;
}

- (id)initAsCopyOf:(XeeDirectoryEntry *)other
{
	if (self = [super initAsCopyOf:other]) {
		ref = [other->ref retain];
		size = other->size;
		time = other->time;
	}
	return self;
}

- (void)dealloc
{
	[ref release];
	[super dealloc];
}

- (void)prepareForSortingBy:(XeeSortOrder)sortorder
{
	switch (sortorder) {
		case XeeSizeSortOrder:
			size = [ref dataSize];
			break;

		case XeeDateSortOrder:
			time = [ref modificationTime];
			break;

		case XeeKindSortOrder:
			[self prepareKindForSorting];
			// and the name:
		default: {
			NSString *name = [ref name] ?: @"";
			pathlen = [name length];
			pathbuf = malloc(MAX(pathlen, 1) * sizeof(UniChar));
			[name getCharacters:pathbuf range:NSMakeRange(0, pathlen)];
		} break;
	}
}

- (NSString *)descriptiveName
{
	return [[ref name] stringByMappingColonToSlash];
}

- (NSString *)path
{
	return [ref path];
}

- (NSString *)thumbnailIdentifier
{
	return [NSString stringWithFormat:@"%@|%f|%llu", [ref path], [ref modificationTime], (unsigned long long)[ref dataSize]];
}

- (NSString *)filename
{
	return [ref name];
}

- (BOOL)matchesObject:(id)obj
{
	return [obj isKindOfClass:[XeeFSRef class]] && [ref isEqual:obj];
}

- (BOOL)isEqual:(id)other
{
	if (![other isKindOfClass:[XeeDirectoryEntry class]]) {
		return NO;
	}
	return [ref isEqual:((XeeDirectoryEntry *)other)->ref];
}

- (NSUInteger)hash
{
	return [ref hash];
}

@end
