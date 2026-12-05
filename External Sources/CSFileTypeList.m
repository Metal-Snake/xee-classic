#import "CSFileTypeList.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// The formats most pictures come in, for the "Select common" button.
static NSArray<NSString *> *CSCommonImageTypes(void)
{
	return @[ @"public.jpeg", @"public.png", @"com.compuserve.gif", @"public.tiff", @"public.heic",
		@"org.webmproject.webp" ];
}

@implementation CSFileTypeList

- (id)initWithCoder:(NSCoder *)coder
{
	if (self = [super initWithCoder:coder]) {
		listSource = [[CSFileTypeListSource alloc] initWithTableView:self];
		[self setDataSource:(id)listSource];
	}
	return self;
}

- (id)initWithFrame:(NSRect)frame
{
	if (self = [super initWithFrame:frame]) {
		listSource = [[CSFileTypeListSource alloc] initWithTableView:self];
		[self setDataSource:(id)listSource];
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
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
	[listSource claimTypes:[listSource allTypes]];
}

- (IBAction)deselectAll:(id)sender
{
	[listSource surrenderTypes:[listSource allTypes]];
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

- (id)initWithTableView:(NSTableView *)table
{
	if (self = [super init]) {
		filetypes = [[self readFileTypes] retain];
		tableView = table;
		pendingChanges = [[NSMutableArray alloc] init];
	}
	return self;
}

- (void)dealloc
{
	[filetypes release];
	[pendingChanges release];
	[super dealloc];
}

- (NSArray *)readFileTypes
{
	NSMutableArray *array = [NSMutableArray array];
	NSArray *types = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
	NSArray *hidden = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CSHiddenDocumentTypes"];

	for (NSDictionary<NSString *, id> *dict in types) {
		NSArray *types = [dict objectForKey:@"LSItemContentTypes"];
		if (types) {
			NSString *description = [dict objectForKey:@"CFBundleTypeName"];
			NSString *extensions = [[dict objectForKey:@"CFBundleTypeExtensions"] componentsJoinedByString:@", "];
			NSString *type = types.firstObject;

			if (!hidden || ![hidden containsObject:type])
				[array addObject:[NSDictionary dictionaryWithObjectsAndKeys:
												   type, @"type",
												   description, @"description",
												   extensions, @"extensions",
												   nil]];
		}
	}

	return [NSArray arrayWithArray:array];
}

- (NSArray *)allTypes
{
	return [filetypes valueForKey:@"type"];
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

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	return [filetypes count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	NSString *ident = [column identifier];
	NSString *type = [[filetypes objectAtIndex:row] objectForKey:@"type"];

	if ([ident isEqual:@"enabled"])
		return [NSNumber numberWithBool:[self isOwnType:type]];
	else
		return [[filetypes objectAtIndex:row] objectForKey:ident];
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)object forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (![[column identifier] isEqual:@"enabled"])
		return;

	NSString *type = [[filetypes objectAtIndex:row] objectForKey:@"type"];
	if ([object boolValue])
		[self claimTypes:@[ type ]];
	else
		[self surrenderTypes:@[ type ]];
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
		[tableView reloadData];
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
													[tableView reloadData];
													[self startNextChange];
												});
											}];
}

@end
