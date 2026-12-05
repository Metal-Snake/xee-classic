#import "CSFileTypeList.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// The formats most pictures come in, for the "Select common" button.
static NSArray<NSString *> *CSCommonImageTypes(void)
{
	return @[ @"public.jpeg", @"public.png", @"com.compuserve.gif", @"public.tiff", @"public.heic",
		@"org.webmproject.webp" ];
}

// The names of the groups, in the user's language. A group missing here is shown under
// its key.
static NSString *CSFormatGroupName(NSString *group)
{
	NSDictionary *names = @{
		@"common" : NSLocalizedString(@"Common formats", @"Group in the Formats settings: JPEG, PNG, GIF, TIFF, ..."),
		@"modern" : NSLocalizedString(@"Modern formats", @"Group in the Formats settings: HEIC, HEIF, WebP, AVIF"),
		@"hdr" : NSLocalizedString(@"HDR formats", @"Group in the Formats settings: OpenEXR, Radiance"),
		@"raw" : NSLocalizedString(@"Camera raw formats", @"Group in the Formats settings: raw files of digital cameras"),
		@"apple" : NSLocalizedString(@"Apple formats", @"Group in the Formats settings: PICT, MacPaint, icons, ..."),
		@"windows" : NSLocalizedString(@"Windows formats", @"Group in the Formats settings: BMP, ICO"),
		@"other" : NSLocalizedString(@"Other formats", @"Group in the Formats settings: Targa, PCX, SGI, fax, ..."),
		@"comics" : NSLocalizedString(@"Comic book archives", @"Group in the Formats settings: CBZ, CBR"),
	};
	return names[group] ?: group;
}

// The user's folded groups are kept under this key.
static NSString *const CSCollapsedFormatGroupsKey = @"collapsedFormatGroups";

@implementation CSFileTypeList

- (id)initWithCoder:(NSCoder *)coder
{
	if (self = [super initWithCoder:coder]) {
		listSource = [[CSFileTypeListSource alloc] initWithOutlineView:self];
		[self setDataSource:listSource];
		[self setDelegate:listSource];
	}
	return self;
}

- (id)initWithFrame:(NSRect)frame
{
	if (self = [super initWithFrame:frame]) {
		listSource = [[CSFileTypeListSource alloc] initWithOutlineView:self];
		[self setDataSource:listSource];
		[self setDelegate:listSource];
	}
	return self;
}

- (void)awakeFromNib
{
	[super awakeFromNib];
	// More room between the rows, so that they are easier to hit. Spacing instead of a
	// taller row keeps the text and checkboxes vertically centred.
	[self setIntercellSpacing:NSMakeSize(3, 8)];
	// The extensions column takes the room a wider window gives, so that long lists of
	// extensions (JPEG has eight) can be read in full.
	[self setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
	[self sizeLastColumnToFit];
	[self setTarget:self];
	[self setAction:@selector(rowClicked:)];
	[self reloadData];
	[listSource restoreExpandedGroups];
}

- (IBAction)filterChanged:(id)sender
{
	[listSource setFilterText:[sender stringValue]];
}

// A click anywhere in a row does what the row is for: a group folds or unfolds, a
// format is ticked or unticked. Clicks on the checkbox or the disclosure triangle are
// already handled by them.
- (IBAction)rowClicked:(id)sender
{
	NSInteger row = [self clickedRow];
	if (row < 0)
		return;
	NSInteger checkboxColumn = [self columnWithIdentifier:@"enabled"];
	if ([self clickedColumn] == checkboxColumn)
		return;
	NSPoint click = [self convertPoint:[[NSApp currentEvent] locationInWindow] fromView:nil];
	if (NSPointInRect(click, [self frameOfOutlineCellAtRow:row]))
		return;

	id item = [self itemAtRow:row];
	if ([self isExpandable:item]) {
		if ([self isItemExpanded:item])
			[[self animator] collapseItem:item];
		else
			[[self animator] expandItem:item];
	} else {
		NSTableColumn *column = [self tableColumns][checkboxColumn];
		BOOL ticked = [[listSource outlineView:self objectValueForTableColumn:column byItem:item] boolValue];
		[listSource outlineView:self setObjectValue:@(!ticked) forTableColumn:column byItem:item];
	}
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self setDelegate:nil];
	[self setDataSource:nil];
	[listSource release];
	[super dealloc];
}

// The default apps can change in the Finder while the settings are open; show the
// current state whenever the window comes to the front.
- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	[center removeObserver:self name:NSWindowDidBecomeKeyNotification object:nil];
	if (newWindow)
		[center addObserver:self selector:@selector(windowDidBecomeKey:) name:NSWindowDidBecomeKeyNotification object:newWindow];
	[super viewWillMoveToWindow:newWindow];
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
	[self reloadData];
}

- (IBAction)selectAll:(id)sender
{
	[listSource claimTypes:[listSource shownTypes]];
}

- (IBAction)deselectAll:(id)sender
{
	[listSource surrenderTypes:[listSource shownTypes]];
}

- (IBAction)selectCommonTypes:(id)sender
{
	NSArray *listed = [listSource allTypes];
	NSMutableArray *types = [NSMutableArray array];
	for (NSString *type in CSCommonImageTypes())
		if ([listed containsObject:type])
			[types addObject:type];
	[listSource claimTypes:types];
}

@end

@implementation CSFileTypeListSource

@synthesize groups;

- (id)initWithOutlineView:(NSOutlineView *)view
{
	if (self = [super init]) {
		groups = [[self readGroups] retain];
		outlineView = view;
		pendingChanges = [[NSMutableArray alloc] init];
	}
	return self;
}

- (void)dealloc
{
	[groups release];
	[pendingChanges release];
	[groupCheckboxCell release];
	[filterText release];
	[shownChildren release];
	[super dealloc];
}

// The document types of Info.plist that are not hidden, in their groups. Names come in
// the user's language from InfoPlist.strings, as the Finder shows them.
- (NSArray *)readGroups
{
	NSBundle *bundle = [NSBundle mainBundle];
	NSArray *documentTypes = [bundle objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
	NSArray *hidden = [bundle objectForInfoDictionaryKey:@"CSHiddenDocumentTypes"];

	NSMutableArray *groupOrder = [NSMutableArray array];
	NSMutableDictionary *typesOfGroup = [NSMutableDictionary dictionary];
	for (NSDictionary<NSString *, id> *documentType in documentTypes) {
		NSString *type = [documentType[@"LSItemContentTypes"] firstObject];
		if (!type || [hidden containsObject:type])
			continue;
		NSString *name = documentType[@"CFBundleTypeName"] ?: type;
		NSDictionary *entry = @{
			@"type" : type,
			@"description" : [bundle localizedStringForKey:name value:name table:@"InfoPlist"],
			@"extensions" : [documentType[@"CFBundleTypeExtensions"] componentsJoinedByString:@", "] ?: @"",
		};
		NSString *group = documentType[@"XeeFormatGroup"] ?: @"other";
		if (!typesOfGroup[group]) {
			typesOfGroup[group] = [NSMutableArray array];
			[groupOrder addObject:group];
		}
		[typesOfGroup[group] addObject:entry];
	}

	NSMutableArray *result = [NSMutableArray array];
	for (NSString *group in groupOrder)
		[result addObject:@{
			@"group" : group,
			@"description" : CSFormatGroupName(group),
			@"children" : [NSArray arrayWithArray:typesOfGroup[group]],
		}];
	return [NSArray arrayWithArray:result];
}

- (NSArray *)allTypes
{
	NSMutableArray *types = [NSMutableArray array];
	for (NSDictionary *group in groups)
		[types addObjectsFromArray:[group[@"children"] valueForKey:@"type"]];
	return types;
}

static BOOL CSIsGroup(id item)
{
	return [item objectForKey:@"children"] != nil;
}

static BOOL CSTextContains(NSString *text, NSString *searched)
{
	return [text rangeOfString:searched options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
}

- (NSString *)filterText
{
	return filterText;
}

- (void)setFilterText:(NSString *)text
{
	text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	// ".jpg" is searched for as "jpg", the way the extensions are listed.
	if ([text hasPrefix:@"."])
		text = [text substringFromIndex:1];
	if (![text length])
		text = nil;
	if (text == filterText || [text isEqual:filterText])
		return;
	BOOL wasFiltering = filterText != nil;
	[filterText release];
	filterText = [text copy];

	[shownChildren release];
	shownChildren = nil;
	if (filterText) {
		NSMutableDictionary *matches = [NSMutableDictionary dictionary];
		for (NSDictionary *group in groups) {
			if (CSTextContains(group[@"description"], filterText)) {
				matches[group[@"group"]] = group[@"children"];
				continue;
			}
			NSMutableArray *children = [NSMutableArray array];
			for (NSDictionary *entry in group[@"children"])
				if (CSTextContains(entry[@"description"], filterText) || CSTextContains(entry[@"extensions"], filterText) ||
					CSTextContains(entry[@"type"], filterText))
					[children addObject:entry];
			if ([children count])
				matches[group[@"group"]] = children;
		}
		shownChildren = [matches copy];
	}

	[outlineView reloadData];
	// Opening and folding for the search is not the user's doing: it is not remembered.
	if (filterText) {
		for (NSDictionary *group in [self shownGroups])
			[outlineView expandItem:group];
	} else if (wasFiltering)
		[self restoreExpandedGroups];
}

- (NSArray *)shownGroups
{
	if (!shownChildren)
		return groups;
	NSMutableArray *shown = [NSMutableArray array];
	for (NSDictionary *group in groups)
		if (shownChildren[group[@"group"]])
			[shown addObject:group];
	return shown;
}

- (NSArray *)shownChildrenOfGroup:(NSDictionary *)group
{
	return shownChildren ? (shownChildren[group[@"group"]] ?: @[]) : group[@"children"];
}

- (NSArray *)shownTypes
{
	NSMutableArray *types = [NSMutableArray array];
	for (NSDictionary *group in [self shownGroups])
		[types addObjectsFromArray:[[self shownChildrenOfGroup:group] valueForKey:@"type"]];
	return types;
}

- (void)restoreExpandedGroups
{
	NSArray *collapsed = [[NSUserDefaults standardUserDefaults] stringArrayForKey:CSCollapsedFormatGroupsKey];
	for (NSDictionary *group in groups) {
		if ([collapsed containsObject:group[@"group"]])
			[outlineView collapseItem:group];
		else
			[outlineView expandItem:group];
	}
}

- (void)rememberGroup:(NSDictionary *)group collapsed:(BOOL)collapsed
{
	if (filterText)
		return; // the search opens all groups; what the user folded stays as it was
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSMutableArray *list = [NSMutableArray arrayWithArray:[defaults stringArrayForKey:CSCollapsedFormatGroupsKey] ?: @[]];
	[list removeObject:group[@"group"]];
	if (collapsed)
		[list addObject:group[@"group"]];
	[defaults setObject:list forKey:CSCollapsedFormatGroupsKey];
}

- (void)outlineViewItemDidExpand:(NSNotification *)notification
{
	[self rememberGroup:notification.userInfo[@"NSObject"] collapsed:NO];
}

- (void)outlineViewItemDidCollapse:(NSNotification *)notification
{
	[self rememberGroup:notification.userInfo[@"NSObject"] collapsed:YES];
}

// The bundle identifier of the app macOS opens files of this type with, as the Finder
// does on a double click. (The viewer role alone, which this list once showed, is not
// it: an app registered as editor, as Preview is for JPEG and PNG, wins over a viewer.)
- (NSString *)currentHandlerForType:(NSString *)type
{
	UTType *uttype = [UTType typeWithIdentifier:type];
	NSURL *app = uttype ? [[NSWorkspace sharedWorkspace] URLForApplicationToOpenContentType:uttype] : nil;
	return app ? [[NSBundle bundleWithURL:app] bundleIdentifier] : nil;
}

- (BOOL)isOwnType:(NSString *)type
{
	return [[[NSBundle mainBundle] bundleIdentifier] isEqual:[self currentHandlerForType:type]];
}

// A group's tick: on when all its types open with this app, mixed when some do. While
// searching, it is about the types shown, and ticks only those.
- (NSControlStateValue)stateOfGroup:(NSDictionary *)group
{
	NSArray *children = [self shownChildrenOfGroup:group];
	NSUInteger own = 0, count = [children count];
	for (NSDictionary *entry in children)
		if ([self isOwnType:entry[@"type"]])
			own++;
	if (own == 0)
		return NSControlStateValueOff;
	return own == count ? NSControlStateValueOn : NSControlStateValueMixed;
}

- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item
{
	return item ? [[self shownChildrenOfGroup:item] count] : [[self shownGroups] count];
}

- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(id)item
{
	return item ? [self shownChildrenOfGroup:item][index] : [self shownGroups][index];
}

- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item
{
	return CSIsGroup(item);
}

- (id)outlineView:(NSOutlineView *)view objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
	NSString *ident = [column identifier];
	if ([ident isEqual:@"enabled"]) {
		if (CSIsGroup(item))
			return @([self stateOfGroup:item]);
		return @([self isOwnType:item[@"type"]]);
	}
	return item[ident];
}

- (void)outlineView:(NSOutlineView *)view setObjectValue:(id)object forTableColumn:(NSTableColumn *)column byItem:(id)item
{
	if (![[column identifier] isEqual:@"enabled"])
		return;

	if (CSIsGroup(item)) {
		// The new value of a tri-state checkbox cycles; what counts is what the group
		// had: all ticked unticks them all, anything else ticks them all.
		NSArray *types = [[self shownChildrenOfGroup:item] valueForKey:@"type"];
		if ([self stateOfGroup:item] == NSControlStateValueOn)
			[self surrenderTypes:types];
		else
			[self claimTypes:types];
	} else if ([object boolValue])
		[self claimTypes:@[ item[@"type"] ]];
	else
		[self surrenderTypes:@[ item[@"type"] ]];
}

// A group's checkbox needs the mixed state, which the types' checkboxes must not have
// (a click would cycle into it). The cell must allow it before it gets its value, so
// groups get a checkbox cell of their own.
- (NSCell *)outlineView:(NSOutlineView *)view dataCellForTableColumn:(NSTableColumn *)column item:(id)item
{
	if (!column)
		return nil; // no cell spans the whole row
	if (![[column identifier] isEqual:@"enabled"] || !CSIsGroup(item))
		return [column dataCellForRow:[view rowForItem:item]];
	if (!groupCheckboxCell) {
		groupCheckboxCell = [[column dataCell] copy];
		[groupCheckboxCell setAllowsMixedState:YES];
	}
	return groupCheckboxCell;
}

// The cells of a column are shared by all rows: set the font for every row.
- (void)outlineView:(NSOutlineView *)view willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column item:(id)item
{
	if (![[column identifier] isEqual:@"enabled"])
		[(NSCell *)cell setFont:CSIsGroup(item) ? [NSFont boldSystemFontOfSize:[NSFont systemFontSize]] : [NSFont systemFontOfSize:[NSFont systemFontSize]]];
}

- (void)claimTypes:(NSArray *)types
{
	NSURL *ownapp = [[NSBundle mainBundle] bundleURL];
	for (NSString *type in types) {
		if ([self isOwnType:type])
			continue;
		// Remember the app this type opened with, to give it back when unticked.
		NSString *oldhandler = [self currentHandlerForType:type];
		if (oldhandler)
			[[NSUserDefaults standardUserDefaults] setObject:oldhandler forKey:[@"oldHandler." stringByAppendingString:type]];
		[self queueApplication:ownapp forType:type];
	}
	[self startNextChange];
}

- (void)surrenderTypes:(NSArray *)types
{
	for (NSString *type in types) {
		if (![self isOwnType:type])
			continue;
		NSURL *app = [self otherApplicationForType:type];
		if (app)
			[self queueApplication:app forType:type];
		else
			NSLog(@"No other app opens %@; it stays with this one.", type);
	}
	[self startNextChange];
}

// The app to hand a type back to: the one it opened with before, if it is still there,
// else the first other app that can open it.
- (NSURL *)otherApplicationForType:(NSString *)type
{
	NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
	NSString *self_id = [[NSBundle mainBundle] bundleIdentifier];

	NSString *oldhandler = [[NSUserDefaults standardUserDefaults] stringForKey:[@"oldHandler." stringByAppendingString:type]];
	if (oldhandler && ![oldhandler isEqual:self_id]) {
		NSURL *app = [workspace URLForApplicationWithBundleIdentifier:oldhandler];
		if (app)
			return app;
	}

	UTType *uttype = [UTType typeWithIdentifier:type];
	if (!uttype)
		return nil;
	for (NSURL *app in [workspace URLsForApplicationsToOpenContentType:uttype]) {
		NSString *identifier = [[NSBundle bundleWithURL:app] bundleIdentifier];
		if (identifier && ![identifier isEqual:self_id])
			return app;
	}
	return nil;
}

- (void)queueApplication:(NSURL *)app forType:(NSString *)type
{
	if ([UTType typeWithIdentifier:type])
		[pendingChanges addObject:@{ @"app" : app, @"type" : type }];
}

// macOS asks the user to confirm each change in a dialog of its own, so the changes go
// one after the other: the next starts when the previous one is answered.
- (void)startNextChange
{
	if (changing || ![pendingChanges count]) {
		[outlineView reloadData];
		return;
	}

	NSDictionary *change = [[[pendingChanges objectAtIndex:0] retain] autorelease];
	[pendingChanges removeObjectAtIndex:0];
	changing = YES;

	UTType *uttype = [UTType typeWithIdentifier:change[@"type"]];
	[[NSWorkspace sharedWorkspace] setDefaultApplicationAtURL:change[@"app"]
											toOpenContentType:uttype
											completionHandler:^(NSError *error) {
												dispatch_async(dispatch_get_main_queue(), ^{
													// Declined by the user, or refused: the list shows what macOS does now.
													if (error)
														NSLog(@"Could not change the app for %@: %@", change[@"type"], error);
													changing = NO;
													[outlineView reloadData];
													[self startNextChange];
												});
											}];
}

@end
