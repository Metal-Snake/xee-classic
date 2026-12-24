#import "XeeDestinationList.h"
#import "XeeController.h"
#import "XeeDelegate.h"
#import "XeeGraphicsStuff.h"
#import "CSKeyboardShortcuts.h"
#import "XeeControllerFileActions.h"
#import "XeePrefKeys.h"

// Pasteboard type for reordering destinations by drag and drop. Dragging
// sessions need a real UTI here.
static NSPasteboardType const XeeDestinationPathPasteboardType = @"cx.c3.xee.destination-path";

#include <Carbon/Carbon.h>

NSString *const XeeDestinationUpdateNotification = @"XeeDestinationUpdate";

void XeePlayPoof(NSWindow *somewindow);

// The destination being dragged within the list. It is not in the list meanwhile, and the
// pasteboard has only its path.
static NSDictionary *draggeddestination = nil;

@implementation XeeDestinationView

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[super dealloc];
}

- (void)awakeFromNib
{
	destinations = [XeeDestinationView defaultArray];
	droprow = dropnum = 0;
	movemode = NO;
	surpressshortcut = NO;

	[self setDataSource:self];
	[self setDelegate:self];
	[self registerForDraggedTypes:[NSArray arrayWithObjects:XeeDestinationPathPasteboardType, NSPasteboardTypeFileURL, nil]];

	[self setDoubleAction:@selector(destinationListClick:)];

	[self setMatchAlgorithm:KFSubstringMatchAlgorithm];
	[self setSearchColumnIdentifiers:[NSSet setWithObject:@"filename"]];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateData:) name:XeeDestinationUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationDidBecomeActive:) name:NSApplicationDidBecomeActiveNotification object:nil];
}

// Folders are usually renamed in the Finder, so look again when coming back from there. A
// closed list is left alone: looking can take long on a slow network volume.
- (void)applicationDidBecomeActive:(NSNotification *)notification
{
	if ([self window] && ![self isHiddenOrHasHiddenAncestor])
		[XeeDestinationView refreshDestinations];
}

// Dims destinations whose folder is gone, or on a volume that is not there.
- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	NSInteger index = [self indexForRow:row];
	BOOL missing = index >= 0 && [[[destinations objectAtIndex:index] objectForKey:@"missing"] boolValue];
	[cell setEnabled:!missing];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	NSString *ident = [column identifier];

	if (row == 0) {
		if ([ident isEqual:@"filename"]) {
			return NSLocalizedString(@"Choose a folder...", @"Destination list entry for picking a new folder");
		} else {
			return nil;
		}
	} else {
		if ([ident isEqual:@"shortcut"]) {
			return [self shortcutForRow:row];
		} else {
			NSInteger index = [self indexForRow:row];
			if (index < 0) {
				return nil;
			}
			NSMutableDictionary *dict = [destinations objectAtIndex:index];
			return [dict objectForKey:ident];
		}
	}
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	return [destinations count] + 1 + dropnum;
}

- (void)drawRow:(NSInteger)row clipRect:(NSRect)clipRect
{
	NSInteger index = [self indexForRow:row];

	if (index >= 0 && ![self isRowSelected:row]) {
		NSColor *col = [[destinations objectAtIndex:index] objectForKey:@"color"];

		if (col) {
			[col set];
			XeeDrawRoundedBar([self rectOfRow:row]);
		}
	}

	if (row >= droprow && row < droprow + dropnum) {
		//[[[NSColor blueColor] colorWithAlphaComponent:0.2] set];
		[[NSColor colorWithDeviceWhite:0 alpha:0.2] set];
		XeeDrawRoundedBar([self rectOfRow:row]);
	}

	[super drawRow:row clipRect:clipRect];
}

- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row
{
	NSRect rect = [self rectOfRow:row];
	rect.size.height -= 1;

	if (column == 0) {
		rect.origin.x += 2;
		rect.origin.y += 1;
		rect.size.width = rect.size.height = 16;
		return rect;
	} else if (column == 1) {
		rect.size.width -= 20;
		rect.origin.x += 20;

		NSString *shortcut = [self shortcutForRow:row];
		if (shortcut && !surpressshortcut) {
			NSFont *font = [[[self tableColumnWithIdentifier:@"shortcut"] dataCell] font];
			NSDictionary *attrs = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
			NSSize size = [shortcut sizeWithAttributes:attrs];
			rect.size.width -= size.width + 2;
		}

		if (rect.size.width < 0) {
			return NSZeroRect;
		} else {
			return rect;
		}
	} else if (column == 2) {
		NSString *shortcut = [self shortcutForRow:row];
		if (shortcut && !surpressshortcut) {
			NSFont *font = [[[self tableColumnWithIdentifier:@"shortcut"] dataCell] font];
			NSDictionary *attrs = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
			NSSize size = [shortcut sizeWithAttributes:attrs];

			rect.origin.x += rect.size.width - size.width - 4;
			rect.origin.y += 2;
			rect.size.width = size.width + 4;
			rect.size.height -= 2;
			return rect;
		} else {
			return NSZeroRect;
		}
	}
	return NSZeroRect;
}

- (void)keyDown:(NSEvent *)event
{
	NSString *characters = [event characters]; // empty for dead keys
	unichar c = [characters length] ? [characters characterAtIndex:0] : 0;

	if (c == 13 || c == 3) {
		[[NSApplication sharedApplication] sendAction:@selector(destinationListClick:) to:nil from:self];
	} else {
		[super keyDown:event];
	}
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
	NSPoint clickpoint = [self convertPoint:[event locationInWindow] fromView:nil];
	NSInteger row = [self rowAtPoint:clickpoint];
	if (row < 0)
		return nil; // below the last row
	[self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];

	return [super menuForEvent:event];
}

- (void)mouseDown:(NSEvent *)event
{
	NSPoint clickpoint = [self convertPoint:[event locationInWindow] fromView:nil];
	NSInteger row = [self rowAtPoint:clickpoint];
	NSInteger index = [self indexForRow:row];

	//	if(row>=0) [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];

	if (index >= 0) {
        NSEvent *newevent = [[self window] nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)
													   untilDate:[NSDate distantFuture]
														  inMode:NSEventTrackingRunLoopMode
														 dequeue:NO];

        if (newevent && [newevent type] == NSEventTypeLeftMouseDragged) {
			NSMutableDictionary *dict = [[destinations objectAtIndex:index] retain];
			NSPasteboardItem *pbitem = [[[NSPasteboardItem alloc] init] autorelease];
			[pbitem setString:[dict objectForKey:@"path"] forType:XeeDestinationPathPasteboardType];

			NSRect rowrect = [self rectOfRow:row];

			if ([self selectedRow] == row)
				[self deselectAll:self];

			NSImage *dragimage = [[[NSImage alloc] initWithSize:rowrect.size] autorelease];

			[dragimage lockFocus];
			[[dict objectForKey:@"icon"] setFlipped:YES];
			NSAffineTransform *trans = [NSAffineTransform transform];
			[trans translateXBy:-rowrect.origin.x yBy:-rowrect.origin.y];
			[trans set];
			surpressshortcut = YES;
			[self drawRow:row clipRect:rowrect];
			surpressshortcut = NO;
			[dragimage unlockFocus];

			[draggeddestination release];
			draggeddestination = [dict retain];
			[destinations removeObjectAtIndex:index];
			droprow = row;
			dropnum = 1;

			[[NSCursor arrowCursor] push]; // popped in draggingSession:endedAtPoint:operation:

			NSDraggingItem *dragitem = [[[NSDraggingItem alloc] initWithPasteboardWriter:pbitem] autorelease];
			[dragitem setDraggingFrame:rowrect contents:dragimage];
			NSDraggingSession *session = [self beginDraggingSessionWithItems:@[ dragitem ] event:event source:self];
			[session setAnimatesToStartingPositionsOnCancelOrFail:NO];

			[dict release];

			return;
		}
	}
	[super mouseDown:event];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context
{
	return NSDragOperationMove | NSDragOperationDelete;
}

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation
{
	[NSCursor pop];

	[draggeddestination release];
	draggeddestination = nil;

	if (operation != NSDragOperationMove)
		XeePlayPoof([self window]);

	[XeeDestinationView saveArray];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
	NSPasteboard *pboard = [sender draggingPasteboard];
	NSInteger row = [self rowForDropPoint:[self convertPoint:[sender draggingLocation] fromView:nil]];

	if ([[pboard types] containsObject:NSPasteboardTypeFileURL]) {
		NSArray *files = XeeFilePathsFromPasteboard(pboard);

#ifdef __LP64__
		for (NSString *file in files) {
			NSURL *fileURL = [NSURL fileURLWithPath:file];
			NSURL *resolvedURL = [NSURL URLByResolvingAliasFileAtURL:fileURL options:NSURLBookmarkResolutionWithoutUI error:NULL];
			if (resolvedURL) {
				fileURL = resolvedURL;
			}

			NSNumber *isFolder = nil;

			if ([fileURL getResourceValue:&isFolder forKey:NSURLIsDirectoryKey error:NULL]) {
				if (!isFolder.boolValue) {
					return NSDragOperationNone;
				}
			}
		}
#else
		for (NSString *file in files) {
			FSRef ref;
			if (CFURLGetFSRef((CFURLRef)[NSURL fileURLWithPath:file], &ref)) {
				Boolean folder, aliased;
				if (!FSResolveAliasFileWithMountFlags(&ref, TRUE, &folder, &aliased, kResolveAliasFileNoUI)) {
					if (!folder)
						return NSDragOperationNone;
				}
			}
		}
#endif
		[self setDropRow:row
					 num:[files count]];
	} else {
		[self setDropRow:row num:1];
	}

	if ([[pboard types] containsObject:XeeDestinationPathPasteboardType])
		[[NSCursor arrowCursor] set];

	return NSDragOperationMove;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender
{
	if (!dropnum) {
		return NSDragOperationNone;
	}

	[self setDropRow:[self rowForDropPoint:[self convertPoint:[sender draggingLocation] fromView:nil]]];
	[self reloadData];
	return NSDragOperationMove;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender
{
	NSPasteboard *pboard = [sender draggingPasteboard];

	[self setDropRow:0 num:0];

	if ([[pboard types] containsObject:XeeDestinationPathPasteboardType])
		[[NSCursor disappearingItemCursor] set];

	[self reloadData];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
	if (!dropnum) {
		return NO;
	}

	NSInteger row = droprow;
	droprow = 0;
	dropnum = 0;

	NSPasteboard *pboard = [sender draggingPasteboard];
	NSInteger insindex = row - 1;

	NSArray *files;
	NSDictionary *bookmarks = nil;
	if ([[pboard types] containsObject:NSPasteboardTypeFileURL]) {
		files = XeeFilePathsFromPasteboard(pboard);
	} else {
		files = [NSArray arrayWithObject:[pboard stringForType:XeeDestinationPathPasteboardType]];
		// A missing folder is only known by its bookmark, so moving it in the list must keep that.
		NSData *bookmark = [draggeddestination objectForKey:@"bookmark"];
		if (bookmark)
			bookmarks = @{[draggeddestination objectForKey:@"path"] : bookmark};
	}

	for (NSString *file in files) {
		NSInteger remindex = [XeeDestinationView findDestination:file];
		if (remindex != NSNotFound) {
			[destinations removeObjectAtIndex:remindex];
			if (remindex < insindex) {
				insindex--;
			}
		}
	}

	[XeeDestinationView addDestinations:files bookmarks:bookmarks index:insindex];
	[XeeDestinationView saveArray];
	[XeeDestinationView updateTables];

	return YES;
}

- (NSInteger)rowForDropPoint:(NSPoint)point
{
	NSInteger row = [self rowAtPoint:point];

	if (row == 0) {
		return 1;
	} else if (row < 0 || row > [destinations count]) {
		return [destinations count] + 1;
	} else {
		return row;
	}
}

- (void)setDropRow:(NSInteger)row num:(NSInteger)num
{
	NSInteger sel = [self selectedRow];

	if (sel >= 0) {
		if (sel >= droprow + dropnum) {
			sel -= dropnum;
		}
		if (sel >= row) {
			sel += num;
		}
	}

	droprow = row;
	dropnum = num;

	if (sel >= 0) {
		[self selectRowIndexes:[NSIndexSet indexSetWithIndex:sel] byExtendingSelection:NO];
	}
}

- (void)setDropRow:(NSInteger)row
{
	[self setDropRow:row num:dropnum];
}

- (void)updateData:(id)notification
{
	[self reloadData];
}

- (IBAction)switchMode:(id)sender
{
	if ([sender selectedSegment] == 1) {
		movemode = YES;
	} else {
		movemode = NO;
	}
	[self reloadData];
}

- (IBAction)openInXee:(id)sender
{
	NSString *filename = [self pathForRow:[self selectedRow]];
	if (!filename) {
		return;
	}

	[[NSApp delegate] application:NSApp openFile:filename];
}

- (IBAction)openInFinder:(id)sender
{
	NSString *filename = [self pathForRow:[self selectedRow]];
	if (!filename) {
		return;
	}

	[[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:filename]];
}

- (IBAction)removeFromList:(id)sender
{
	NSInteger index = [self indexForRow:[self selectedRow]];
	if (index < 0) {
		return;
	}

	[destinations removeObjectAtIndex:index];
	[XeeDestinationView updateTables];
	[XeeDestinationView saveArray];
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
	BOOL enabled = [self selectedRow] != 0;
	NSInteger count = [menu numberOfItems];

	for (NSInteger i = 0; i < count; i++) {
		[menu itemAtIndex:i].enabled = enabled;
	}
}

- (NSInteger)indexForRow:(NSInteger)row
{
	if (row < 1) {
		return -1;
	}

	NSInteger index;
	if (row >= droprow + dropnum) {
		index = row - dropnum - 1;
	} else if (row >= droprow) {
		return -1;
	} else {
		index = row - 1;
	}

	if (index >= [destinations count]) {
		return -1;
	}
	return index;
}

- (NSString *)pathForRow:(NSInteger)row
{
	NSInteger index = [self indexForRow:row];
	if (index < 0) {
		return nil;
	}
	// The folder may have been renamed since the list was last refreshed.
	if ([XeeDestinationView refreshDestinationAtIndex:index]) {
		[XeeDestinationView saveArray];
		[XeeDestinationView updateTables];
	}
	return [[destinations objectAtIndex:index] objectForKey:@"path"];
}

- (NSString *)shortcutForRow:(NSInteger)row
{
	if (row == 0 || row > 10) {
		return nil;
	}
	if (row >= droprow && row < droprow + dropnum) {
		return nil;
	}
	if (row > [destinations count]) {
		return nil;
	}

	CSAction **actions = [maindelegate copyAndMoveActions];
	NSInteger index = movemode ? row + 9 : row - 1;
	NSArray *shortcuts = [actions[index] shortcuts];
	if ([shortcuts count]) {
		return [[shortcuts objectAtIndex:0] description];
	} else {
		return nil;
	}
}

+ (void)updateTables
{
	[[NSNotificationCenter defaultCenter] postNotification:[NSNotification notificationWithName:XeeDestinationUpdateNotification object:nil]];
}

+ (void)suggestInsertion:(NSString *)directory
{
	if ([self findDestination:directory] == NSNotFound) {
		[self addDestinations:@[ directory ] index:[[self defaultArray] count]];
	}

	[self updateTables];
	[self saveArray];
}

+ (void)addDestinations:(NSArray<NSString *> *)directories index:(NSInteger)index
{
	[self addDestinations:directories bookmarks:nil index:index];
}

+ (void)addDestinations:(NSArray<NSString *> *)directories
			  bookmarks:(NSDictionary<NSString *, NSData *> *)bookmarks
				  index:(NSInteger)index
{
	NSMutableArray *destinations = [self defaultArray];
	for (NSString *directory in directories) {
		NSDictionary *destination = [self destinationWithPath:directory bookmark:[bookmarks objectForKey:directory]];

		if (index < [destinations count]) {
			[destinations insertObject:destination atIndex:index];
		} else {
			[destinations addObject:destination];
		}
		index++; // keeps the order of the folders
	}
}

// The bookmark is only used if the folder is missing; otherwise it gets a new one.
+ (NSDictionary *)destinationWithPath:(NSString *)directory bookmark:(NSData *)bookmark
{
	NSURL *url = [NSURL fileURLWithPath:directory];
	BOOL missing = ![[NSFileManager defaultManager] fileExistsAtPath:directory];
	NSImage *icon;
	if (missing) {
		icon = [[NSWorkspace sharedWorkspace] iconForContentType:UTTypeFolder];
	} else {
		icon = [[NSWorkspace sharedWorkspace] iconForFile:directory];
		bookmark = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
	}

	NSColor *color = nil;
	[url getResourceValue:&color forKey:NSURLLabelColorKey error:NULL];

	NSMutableDictionary *destination = [NSMutableDictionary dictionaryWithObjectsAndKeys:
																directory, @"path", [directory lastPathComponent], @"filename",
																icon, @"icon", @(missing), @"missing", nil];
	if (color)
		[destination setObject:[color colorWithAlphaComponent:0.2] forKey:@"color"];
	if (bookmark)
		[destination setObject:bookmark forKey:@"bookmark"];
	return destination;
}

+ (NSInteger)findDestination:(NSString *)directory
{
	NSMutableArray *destinations = [self defaultArray];

	NSInteger count = [destinations count];
	for (NSInteger i = 0; i < count; i++) {
		if ([[[destinations objectAtIndex:i] objectForKey:@"path"] isEqual:directory]) {
			return i;
		}
	}

	return NSNotFound;
}

+ (void)loadArray
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSArray *destarray = [defaults stringArrayForKey:@"destinations"];
	if (![destarray count])
		return;

	NSMutableDictionary *bookmarks = [NSMutableDictionary dictionary];
	[[defaults dictionaryForKey:XeeDestinationBookmarksKey] enumerateKeysAndObjectsUsingBlock:^(NSString *path, id bookmark, BOOL *stop) {
		if ([bookmark isKindOfClass:[NSData class]])
			[bookmarks setObject:bookmark forKey:path];
	}];

	[self addDestinations:destarray bookmarks:bookmarks index:0];
	for (NSInteger i = 0; i < [destarray count]; i++)
		[self refreshDestinationAtIndex:i];
	[self saveArray]; // a list from an older version has no bookmarks yet
}

// Where the folder of a bookmark is now; nil if it is gone or in the Trash.
+ (NSString *)pathOfBookmark:(NSData *)bookmark
{
	if (!bookmark)
		return nil;

	NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark
										   options:NSURLBookmarkResolutionWithoutUI | NSURLBookmarkResolutionWithoutMounting
									 relativeToURL:nil
							   bookmarkDataIsStale:NULL
											 error:NULL];
	NSFileManager *manager = [NSFileManager defaultManager];
	BOOL isdirectory = NO;
	if (!url || ![manager fileExistsAtPath:[url path] isDirectory:&isdirectory] || !isdirectory)
		return nil;

	NSURLRelationship relationship;
	if ([manager getRelationship:&relationship ofDirectory:NSTrashDirectory inDomain:0 toItemAtURL:url error:NULL] && relationship != NSURLRelationshipOther)
		return nil;

	return [url path];
}

// Looks where the folder is now. Returns whether the entry changed. As long as there is a
// folder at the old path, that one counts, even if it is another one.
+ (BOOL)refreshDestinationAtIndex:(NSInteger)index
{
	NSMutableArray *destinations = [self defaultArray];
	NSDictionary *destination = [destinations objectAtIndex:index];
	NSString *path = [destination objectForKey:@"path"];
	NSData *bookmark = [destination objectForKey:@"bookmark"];
	BOOL missing = ![[NSFileManager defaultManager] fileExistsAtPath:path];

	if (missing) {
		NSString *newpath = [self pathOfBookmark:bookmark];
		if (newpath && [self findDestination:newpath] == NSNotFound) {
			path = newpath;
			missing = NO;
		}
	}

	if (missing == [[destination objectForKey:@"missing"] boolValue] && [path isEqual:[destination objectForKey:@"path"]])
		return NO;

	[destinations replaceObjectAtIndex:index withObject:[self destinationWithPath:path bookmark:bookmark]];
	return YES;
}

+ (void)refreshDestinations
{
	BOOL changed = NO;
	NSInteger count = [[self defaultArray] count];
	for (NSInteger i = 0; i < count; i++) {
		if ([self refreshDestinationAtIndex:i])
			changed = YES;
	}
	if (changed) {
		[self saveArray];
		[self updateTables];
	}
}

+ (void)saveArray
{
	NSMutableArray *destinations = [self defaultArray];
	NSMutableArray *array = [NSMutableArray arrayWithCapacity:[destinations count]];
	NSMutableDictionary *bookmarks = [NSMutableDictionary dictionary];

	for (NSDictionary *destination in destinations) {
		NSString *path = [destination objectForKey:@"path"];
		[array addObject:path];
		NSData *bookmark = [destination objectForKey:@"bookmark"];
		if (bookmark)
			[bookmarks setObject:bookmark forKey:path];
	}

	[[NSUserDefaults standardUserDefaults] setObject:array forKey:@"destinations"]; // also read by older versions
	[[NSUserDefaults standardUserDefaults] setObject:bookmarks forKey:XeeDestinationBookmarksKey];
}

+ (NSMutableArray *)defaultArray
{
	static NSMutableArray *def = nil;
	if (!def) {
		def = [[NSMutableArray alloc] init];
		[self loadArray];
	}

	return def;
}

@end

void XeePlayPoof(NSWindow *somewindow)
{
	/*	[[[[NSSound alloc] initWithContentsOfFile:@"/System/Library/Components/CoreAudio.component/Contents/Resources/SystemSounds/dock/poof item off dock.aif"
	byReference:NO] autorelease] play];*/

	NSPoint localCoords = [somewindow mouseLocationOutsideOfEventStream];
	NSRect screenRect = [somewindow convertRectToScreen:NSMakeRect(localCoords.x, localCoords.y, 1, 1)];
	NSShowAnimationEffect(NSAnimationEffectDisappearingItemDefault,
						  screenRect.origin,
						  NSZeroSize, nil, nil, nil);
}
