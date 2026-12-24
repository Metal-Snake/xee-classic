#import "XeeDelegate.h"
#import "XeeGraphicsStuff.h"
#import "XeeController.h"
#import "XeeControllerImageActions.h"
#import "XeeControllerNavigationActions.h"
#import "XeeImage.h"
#import "XeeNSImage.h"
#import "XeePropertiesController.h"

#import "CSKeyboardShortcuts.h"

#import "XeeDirectorySource.h"
#import "XeeArchiveSource.h"
#import "XeePDFSource.h"
#import "XeeSWFSource.h"
#import "XeeClipboardSource.h"

#import "XeeImageIOLoader.h"
#import "XeeJPEGLoader.h"
#import "XeeAnimatedImage.h"
#import "XeePNGLoader.h"
#import "XeeGIFLoader.h"
#import "XeePhotoshopLoader.h"
#import "XeePhotoshopPICTLoader.h"
#import "XeeILBMLoader.h"
#import "XeePCXLoader.h"
#import "XeeMayaLoader.h"
#import "XeeDreamcastLoader.h"
#import "XeePNMLoader.h"
#import "XeeXBMLoader.h"
#import "XeeXPMLoader.h"

#import "XeeImageIOSaver.h"
#import "XeeLosslessSaver.h"
#import "XeeExperimentalImage1Saver.h"
#import "XeePrefKeys.h"
#import "XeeControllerFileActions.h"

XeeDelegate *maindelegate = nil;
NSString *XeeRefreshImageNotification = @"XeeRefreshImageNotification";

// The actions that have no menu item, under headings of their own in the shortcuts
// list, after the menus: scrolling, copying and moving to the destination list, and
// the rest.
static NSArray<CSAction *> *XeeExtraActionsInSections(NSArray<CSAction *> *actions)
{
	NSString *scrolling = NSLocalizedString(@"Scrolling", @"Section of the keyboard shortcuts list: the scroll keys");
	NSString *copyAndMove = NSLocalizedString(@"Copy and Move", @"Section of the keyboard shortcuts list: copying and moving to the destinations");
	NSString *other = NSLocalizedString(@"Other", @"Section of the keyboard shortcuts list: cancel, confirm, delete");

	NSMutableArray *scrollActions = [NSMutableArray array], *copyActions = [NSMutableArray array], *otherActions = [NSMutableArray array];
	for (CSAction *action in actions) {
		NSString *identifier = [action identifier];
		if ([identifier hasPrefix:@"scroll"]) {
			[action setSection:scrolling];
			[scrollActions addObject:action];
		} else if ([identifier hasPrefix:@"copyToDestination"] || [identifier hasPrefix:@"moveToDestination"]) {
			[action setSection:copyAndMove];
			[copyActions addObject:action];
		} else {
			[action setSection:other];
			[otherActions addObject:action];
		}
	}
	return [[scrollActions arrayByAddingObjectsFromArray:copyActions] arrayByAddingObjectsFromArray:otherActions];
}

@implementation XeeDelegate

- (id)init
{
	if (self = [super init]) {
		filesopened = NO;
		prefswindow = nil;

		controllers = [[NSMutableDictionary alloc] init];
	}
	return self;
}

- (void)awakeFromNib
{
	if (maindelegate)
		return; // fuck you too, Cocoa.
	maindelegate = self;

	// what the hell? NSTableViews don't get scrollbars unless I do this.
	NSRect frame = [prefswindow frame];
	frame.size.height += 1;
	[prefswindow setFrame:frame display:YES];

	// remove format prefs on older systems
	if (floor(NSAppKitVersionNumber) <= NSAppKitVersionNumber10_3)
		[prefstabs removeTabViewItem:formattab];

	[XeeImage registerImageClass:[XeeJPEGImage class]];
	[XeeImage registerImageClass:[XeeAnimatedImage class]]; // before those for the same formats
	[XeeImage registerImageClass:[XeePNGImage class]];
	[XeeImage registerImageClass:[XeeGIFImage class]];
	[XeeImage registerImageClass:[XeePhotoshopImage class]];
	[XeeImage registerImageClass:[XeePhotoshopPICTImage class]];
	[XeeImage registerImageClass:[XeeILBMImage class]];
	[XeeImage registerImageClass:[XeePCXImage class]];
	[XeeImage registerImageClass:[XeeMayaImage class]];
	[XeeImage registerImageClass:[XeeDreamcastImage class]];
	[XeeImage registerImageClass:[XeeDreamcastMultiImage class]];
	[XeeImage registerImageClass:[XeePNMImage class]];
	[XeeImage registerImageClass:[XeeXBMImage class]];
	[XeeImage registerImageClass:[XeeXPMImage class]];
	[XeeImage registerImageClass:[XeeImageIOImage class]];

	[XeeImageSaver registerSaverClass:[XeeLosslessSaver class]];
	[XeeImageSaver registerSaverClass:[XeePNGSaver class]];
	[XeeImageSaver registerSaverClass:[XeeJPEGSaver class]];
	[XeeImageSaver registerSaverClass:[XeeJP2Saver class]];
	[XeeImageSaver registerSaverClass:[XeeTIFFSaver class]];
	[XeeImageSaver registerSaverClass:[XeePhotoshopSaver class]];
	[XeeImageSaver registerSaverClass:[XeeOpenEXRSaver class]];
	[XeeImageSaver registerSaverClass:[XeeGIFSaver class]];
	[XeeImageSaver registerSaverClass:[XeePICTSaver class]];
	[XeeImageSaver registerSaverClass:[XeeBMPSaver class]];
	[XeeImageSaver registerSaverClass:[XeeTGASaver class]];
	[XeeImageSaver registerSaverClass:[XeeSGISaver class]];
	[XeeImageSaver registerSaverClass:[XeeExperimentalImage1Saver class]];

	[[antialiasmenu itemWithTag:[[NSUserDefaults standardUserDefaults] integerForKey:XeeAntialiasQualityKey]] setState:NSControlStateValueOn];

	CSKeyboardShortcuts *shortcuts = [CSKeyboardShortcuts defaultShortcuts];

	[shortcuts addActionsFromMenu:[[NSApplication sharedApplication] mainMenu]];
	[shortcuts addActions:XeeExtraActionsInSections([NSArray arrayWithObjects:
									   [CSAction actionWithTitle:NSLocalizedString(@"Cancel Action or Close Window or Destination List", @"Action name for the keyboard shortcut for cancelling the current action, closing the current window, or closing the list of destinations for copying and moving files")
														selector:@selector(cancel:)],
									   [CSAction actionWithTitle:NSLocalizedString(@"Confirm Action", @"Action name for the keyboard shortcut for confirming the current action")
														selector:@selector(confirm:)],
									   [CSAction actionWithTitle:NSLocalizedString(@"Delete After Confirmation", @"Action name for the keyboard shortcut for deleting the current image (after a confirmation dialog)")
														selector:@selector(askAndDelete:)],
									   actions[0] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #1", @"Action name for the keyboard shortcut for copying to entry 1 in the destination list")
																	 selector:@selector(copyToDestination1:)],
									   actions[1] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #2", @"Action name for the keyboard shortcut for copying to entry 2 in the destination list")
																	 selector:@selector(copyToDestination2:)],
									   actions[2] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #3", @"Action name for the keyboard shortcut for copying to entry 3 in the destination list")
																	 selector:@selector(copyToDestination3:)],
									   actions[3] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #4", @"Action name for the keyboard shortcut for copying to entry 4 in the destination list")
																	 selector:@selector(copyToDestination4:)],
									   actions[4] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #5", @"Action name for the keyboard shortcut for copying to entry 5 in the destination list")
																	 selector:@selector(copyToDestination5:)],
									   actions[5] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #6", @"Action name for the keyboard shortcut for copying to entry 6 in the destination list")
																	 selector:@selector(copyToDestination6:)],
									   actions[6] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #7", @"Action name for the keyboard shortcut for copying to entry 7 in the destination list")
																	 selector:@selector(copyToDestination7:)],
									   actions[7] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #8", @"Action name for the keyboard shortcut for copying to entry 8 in the destination list")
																	 selector:@selector(copyToDestination8:)],
									   actions[8] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #9", @"Action name for the keyboard shortcut for copying to entry 9 in the destination list")
																	 selector:@selector(copyToDestination9:)],
									   actions[9] = [CSAction actionWithTitle:NSLocalizedString(@"Copy to Destination #10", @"Action name for the keyboard shortcut for copying to entry 10 in the destination list")
																	 selector:@selector(copyToDestination10:)],
									   actions[10] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #1", @"Action name for the keyboard shortcut for moving to entry 1 in the destination list")
																	  selector:@selector(moveToDestination1:)],
									   actions[11] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #2", @"Action name for the keyboard shortcut for moving to entry 2 in the destination list")
																	  selector:@selector(moveToDestination2:)],
									   actions[12] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #3", @"Action name for the keyboard shortcut for moving to entry 3 in the destination list")
																	  selector:@selector(moveToDestination3:)],
									   actions[13] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #4", @"Action name for the keyboard shortcut for moving to entry 4 in the destination list")
																	  selector:@selector(moveToDestination4:)],
									   actions[14] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #5", @"Action name for the keyboard shortcut for moving to entry 5 in the destination list")
																	  selector:@selector(moveToDestination5:)],
									   actions[15] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #6", @"Action name for the keyboard shortcut for moving to entry 6 in the destination list")
																	  selector:@selector(moveToDestination6:)],
									   actions[16] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #7", @"Action name for the keyboard shortcut for moving to entry 7 in the destination list")
																	  selector:@selector(moveToDestination7:)],
									   actions[17] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #8", @"Action name for the keyboard shortcut for moving to entry 8 in the destination list")
																	  selector:@selector(moveToDestination8:)],
									   actions[18] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #9", @"Action name for the keyboard shortcut for moving to entry 9 in the destination list")
																	  selector:@selector(moveToDestination9:)],
									   actions[19] = [CSAction actionWithTitle:NSLocalizedString(@"Move to Destination #10", @"Action name for the keyboard shortcut for moving to entry 10 in the destination list")
																	  selector:@selector(moveToDestination10:)],
									   [CSAction actionWithTitle:NSLocalizedString(@"Scroll Up", @"Action name for the scroll up key")
													  identifier:@"scrollUp"],
									   [CSAction actionWithTitle:NSLocalizedString(@"Scroll Down", @"Action name for the scroll down key")
													  identifier:@"scrollDown"],
									   [CSAction actionWithTitle:NSLocalizedString(@"Scroll Left", @"Action name for the scroll left key")
													  identifier:@"scrollLeft"],
									   [CSAction actionWithTitle:NSLocalizedString(@"Scroll Right", @"Action name for the scroll right key")
													  identifier:@"scrollRight"],
									   nil])];

	[shortcuts addShortcuts:[NSDictionary dictionaryWithObjectsAndKeys:
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharCode:27 modifiers:0], nil],
											  @"cancel:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSEnterCharacter
																			 modifiers:0],
														   [CSKeyStroke keyForCharCode:NSCarriageReturnCharacter
																			 modifiers:0],
														   nil],
											  @"confirm:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSDeleteCharacter
																			 modifiers:0],
														   [CSKeyStroke keyForCharCode:NSBackspaceCharacter
																			 modifiers:0],
														   nil],
											  @"askAndDelete:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharCode:NSUpArrowFunctionKey modifiers:0], nil],
											  @"scrollUp",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharCode:NSDownArrowFunctionKey modifiers:0], nil],
											  @"scrollDown",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharCode:NSLeftArrowFunctionKey modifiers:0], nil],
											  @"scrollLeft",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharCode:NSRightArrowFunctionKey modifiers:0], nil], @"scrollRight",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"1" modifiers:CSCmd], nil],
											  @"copyToDestination1:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"2" modifiers:CSCmd], nil],
											  @"copyToDestination2:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"3" modifiers:CSCmd], nil],
											  @"copyToDestination3:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"4" modifiers:CSCmd], nil],
											  @"copyToDestination4:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"5" modifiers:CSCmd], nil],
											  @"copyToDestination5:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"6" modifiers:CSCmd], nil],
											  @"copyToDestination6:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"7" modifiers:CSCmd], nil],
											  @"copyToDestination7:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"8" modifiers:CSCmd], nil],
											  @"copyToDestination8:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"9" modifiers:CSCmd], nil],
											  @"copyToDestination9:",
											  //[NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"0" modifiers:CSCmd],nil],
											  //@"copyToDestination10:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"1" modifiers:CSCtrl], nil],
											  @"moveToDestination1:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"2" modifiers:CSCtrl], nil],
											  @"moveToDestination2:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"3" modifiers:CSCtrl], nil],
											  @"moveToDestination3:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"4" modifiers:CSCtrl], nil],
											  @"moveToDestination4:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"5" modifiers:CSCtrl], nil],
											  @"moveToDestination5:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"6" modifiers:CSCtrl], nil],
											  @"moveToDestination6:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"7" modifiers:CSCtrl], nil],
											  @"moveToDestination7:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"8" modifiers:CSCtrl], nil],
											  @"moveToDestination8:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"9" modifiers:CSCtrl], nil],
											  @"moveToDestination9:",
											  [NSArray arrayWithObjects:[CSKeyStroke keyForCharacter:@"0" modifiers:CSCtrl], nil],
											  @"moveToDestination10:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageDownFunctionKey
																			 modifiers:0],
														   [CSKeyStroke keyForCharacter:@" "
																			  modifiers:0],
														   [CSKeyStroke keyForCharacter:@"."
																			  modifiers:0],
														   [CSKeyStroke keyForCharacter:@":"
																			  modifiers:0],
														   nil],
											  @"skipNext:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageUpFunctionKey
																			 modifiers:0],
														   [CSKeyStroke keyForCharacter:@" "
																			  modifiers:CSShift],
														   [CSKeyStroke keyForCharacter:@","
																			  modifiers:0],
														   [CSKeyStroke keyForCharacter:@";"
																			  modifiers:0],
														   nil],
											  @"skipPrev:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSHomeFunctionKey
																			 modifiers:0],
														   nil],
											  @"skipFirst:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSEndFunctionKey
																			 modifiers:0],
														   nil],
											  @"skipLast:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageDownFunctionKey
																			 modifiers:CSShift],
														   nil],
											  @"skip10Forward:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageDownFunctionKey
																			 modifiers:CSAlt],
														   nil],
											  @"skip100Forward:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageUpFunctionKey
																			 modifiers:CSShift],
														   nil],
											  @"skip10Back:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharCode:NSPageUpFunctionKey
																			 modifiers:CSAlt],
														   nil],
											  @"skip100Back:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"r"
																			  modifiers:0],
														   nil],
											  @"skipRandom:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"R"
																			  modifiers:0],
														   nil],
											  @"skipRandomPrev:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"2"
																			  modifiers:0],
														   nil],
											  @"frameSkipNext:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"1"
																			  modifiers:0],
														   nil],
											  @"frameSkipPrev:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"a"
																			  modifiers:0],
														   [CSKeyStroke keyForCharacter:@"3"
																			  modifiers:0],
														   nil],
											  @"toggleAnimation:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"+"
																			  modifiers:0],
														   [CSKeyStroke keyForCharacter:@"="
																			  modifiers:CSCmd],
														   [CSKeyStroke keyForCharacter:@"="
																			  modifiers:0],
														   nil],
											  @"zoomIn:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"-"
																			  modifiers:0],
														   nil],
											  @"zoomOut:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"*"
																			  modifiers:0],
														   nil],
											  @"zoomFit:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"/"
																			  modifiers:0],
														   nil],
											  @"zoomActual:",
											  [NSArray arrayWithObjects:
														   [CSKeyStroke keyForCharacter:@"f"
																			  modifiers:0],
														   [CSKeyStroke keyForCharCode:NSCarriageReturnCharacter
																			 modifiers:CSAlt],
														   nil],
											  @"fullScreen:",
											  nil]];

}

// Started without a picture (from the Dock, Launchpad or the Finder), Xee has no window
// to show; offer the Open dialog instead, unless the user turned that off. Files opened
// at launch arrive before this, so filesopened tells the two cases apart.
- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
	if (!filesopened && [self shouldOfferOpenPanel])
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!filesopened)
				[self openDocument:self];
		});
}

// A click on the Dock icon while no window is open does the same.
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible
{
	if (!visible && [self shouldOfferOpenPanel]) {
		[self openDocument:self];
		return NO;
	}
	return YES;
}

- (BOOL)shouldOfferOpenPanel
{
	// Not while the app only hosts the unit tests: a modal dialog would stop them.
	if ([[NSProcessInfo processInfo] environment][@"XCTestConfigurationFilePath"])
		return NO;
	return [[NSUserDefaults standardUserDefaults] boolForKey:XeeOpenFilePanelOnLaunchKey];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)theApplication
{
	return [[NSUserDefaults standardUserDefaults] boolForKey:XeeQuitOnCloseKey];
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)filename
{
	filesopened = YES;

	XeeFSRef *ref = [XeeFSRef refForPath:filename], *dirref = nil;

	XeeImageSource *source = nil;
	if ([ref isDirectory]) {
		source = [[[XeeDirectorySource alloc] initWithDirectory:ref] autorelease];
		dirref = ref;
	} else {
		if (!source) {
			source = [[[XeePDFSource alloc] initWithFile:filename] autorelease];
			dirref = nil;
		}

		if (!source) {
			source = [[[XeeSWFSource alloc] initWithFile:filename] autorelease];
			dirref = nil;
		}

		if (!source) {
			XeeImage *image = [XeeImage imageForRef:ref];
			if (image) {
				source = [[[XeeDirectorySource alloc] initWithImage:image] autorelease];
				dirref = [ref parent];
			}
		}

		if (!source) {
			source = [[[XeeArchiveSource alloc] initWithArchive:filename] autorelease];
			dirref = nil;
		}

		if (!source) {
			source = [[[XeeDirectorySource alloc] initWithRef:ref] autorelease];
			dirref = [ref parent];
		}
	}

	XeeController *controller = [self controllerForDirectory:dirref];
	[controller setImageSource:source];
	[controller autoFullScreen];

	return YES;
}

- (IBAction)openDocument:(id)sender
{
	NSMutableArray *types = [NSMutableArray array];
	[types addObjectsFromArray:[XeeImage allFileTypes]];
	[types addObjectsFromArray:[XeeArchiveSource fileTypes]];

	NSOpenPanel *panel = [NSOpenPanel openPanel];
	// The type list mixes filename extensions, HFS type codes and UTIs.
	NSMutableSet<UTType *> *contenttypes = [NSMutableSet set];
	for (NSString *type in types) {
		UTType *uttype = nil;
		if ([type hasPrefix:@"'"]) {
			continue; // HFS type codes are obsolete; the extensions cover these files
		} else if ([type rangeOfString:@"."].location != NSNotFound) {
			uttype = [UTType typeWithIdentifier:type];
		}
		if (!uttype)
			uttype = [UTType typeWithFilenameExtension:type];
		if (uttype)
			[contenttypes addObject:uttype];
	}
	panel.allowedContentTypes = [contenttypes allObjects];

	[panel setCanChooseDirectories:YES];

	NSInteger res = [panel runModal];

	if (res == NSModalResponseOK) {
		[self application:[NSApplication sharedApplication] openFile:[[[panel URLs] objectAtIndex:0] path]];
	}
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
	if (menu == openmenu)
		[self buildOpenMenu:menu];
	else if (menu == editmenu)
		[self updateEditMenu:menu];
	else if (menu == viewmenu)
		[self updateViewMenu:menu];
	else if (menu == sortmenu)
		[self updateSortMenu:menu];
	else if (menu == slideshowmenu)
		[self updateSlideshowMenu:menu];
}

- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu forEvent:(NSEvent *)event target:(id *)target action:(SEL *)action
{
	return NO;
}

- (void)buildOpenMenu:(NSMenu *)menu
{
	while ([menu numberOfItems] > 2)
		[menu removeItemAtIndex:2];

	[self updateDefaultEditorItem];

	XeeController *focus = [self focusedController];

	NSString *filename = [focus currentFilename];
	if (!filename)
		return;

	[self addApplicationsForFile:filename toMenu:menu];
}

// The paths of the programs that can open a file in a role, in the order of the system. Xee
// itself is left out.
- (NSArray *)applicationsForFile:(NSString *)filename role:(LSRolesMask)role
{
	NSArray *urls = [(NSArray *)LSCopyApplicationURLsForURL((CFURLRef)[NSURL fileURLWithPath:filename], role) autorelease];
	NSString *ownidentifier = [[NSBundle mainBundle] bundleIdentifier];
	NSMutableArray *apps = [NSMutableArray array];
	for (NSURL *url in urls)
		if (![[[NSBundle bundleWithURL:url] bundleIdentifier] isEqual:ownidentifier])
			[apps addObject:[url path]];
	return apps;
}

- (NSMenuItem *)menuItemForApplication:(NSString *)app action:(SEL)action
{
	NSString *name = [[app lastPathComponent] stringByDeletingPathExtension];
	NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:name action:action keyEquivalent:@""] autorelease];
	[item setImage:[[NSWorkspace sharedWorkspace] iconForFile:app]];
	[item setRepresentedObject:app];
	return item;
}

// First the editors, then under a heading the programs that can only show the file, and last
// the submenu for choosing the default editor, which is not repeated in the lists.
- (void)addApplicationsForFile:(NSString *)filename toMenu:(NSMenu *)menu
{
	NSString *defeditor = [self defaultEditor];
	NSArray *editors = [self applicationsForFile:filename role:kLSRolesEditor];
	NSMutableArray *viewers = [NSMutableArray arrayWithArray:[self applicationsForFile:filename role:kLSRolesViewer]];
	[viewers removeObjectsInArray:editors];
	if (defeditor)
		[viewers removeObject:defeditor];

	NSMenu *defmenu = [[[NSMenu alloc] init] autorelease];
	for (NSString *app in editors) {
		NSMenuItem *defitem = [self menuItemForApplication:app action:@selector(setDefaultEditorFromMenu:)];
		[defmenu addItem:defitem];
		if ([app isEqual:defeditor])
			[defitem setState:NSControlStateValueOn];
		else
			[menu addItem:[self menuItemForApplication:app action:@selector(launchAppFromMenu:)]];
	}

	if ([viewers count]) {
		if (![[[menu itemArray] lastObject] isSeparatorItem])
			[menu addItem:[NSMenuItem separatorItem]];

		NSString *heading = NSLocalizedString(@"View Only", @"Heading in the Open With menu above the programs that can only show the image");
		if (@available(macOS 14.0, *))
			[menu addItem:[NSMenuItem sectionHeaderWithTitle:heading]];
		else
			[menu addItem:[[[NSMenuItem alloc] initWithTitle:heading action:NULL keyEquivalent:@""] autorelease]];

		for (NSString *app in viewers)
			[menu addItem:[self menuItemForApplication:app action:@selector(launchAppFromMenu:)]];
	}

	if (![[[menu itemArray] lastObject] isSeparatorItem])
		[menu addItem:[NSMenuItem separatorItem]];
	NSMenuItem *defmenuitem = [[[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Set Default Editor", @"Title of the default editor submenu")
														  action:@selector(dummy:)
												   keyEquivalent:@""] autorelease];
	[defmenuitem setSubmenu:defmenu];
	[menu addItem:defmenuitem];
}

- (void)dummy:(id)sender
{
}

- (void)updateDefaultEditorItem
{
	NSString *defeditor = [self defaultEditor];
	NSMenuItem *item = [openmenu itemAtIndex:0];

	if (defeditor) {
		[item setTitle:[[defeditor lastPathComponent] stringByDeletingPathExtension]];
		[item setImage:[[NSWorkspace sharedWorkspace] iconForFile:defeditor]];
	} else {
		[item setTitle:NSLocalizedString(@"No Default Editor Selected", @"Default editor menu title when no default editor has been selected")];
		[item setImage:nil];
	}
}

- (NSString *)defaultEditor
{
	NSString *defeditorid = [[NSUserDefaults standardUserDefaults] stringForKey:@"defaultEditor"];
	if (defeditorid)
		return [[[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:defeditorid] path];
	return nil;
}

- (void)setDefaultEditor:(NSString *)app
{
	[[NSUserDefaults standardUserDefaults] setObject:[[NSBundle bundleWithPath:app] bundleIdentifier] forKey:@"defaultEditor"];
}

- (IBAction)setDefaultEditorFromMenu:(id)sender
{
	[self setDefaultEditor:[sender representedObject]];
}

- (void)updateEditMenu:(NSMenu *)menu
{
	if ([self xeeFocus]) {
		[copyitem setTitle:NSLocalizedString(@"Copy Image", @"Alternate Copy menuitem for images")];
		[pasteitem setTitle:NSLocalizedString(@"Show Clipboard", @"Alternate Paste menuitem for images")];
	} else {
		[copyitem setTitle:NSLocalizedString(@"Copy", @"Copy button and menuitem")];
		[pasteitem setTitle:NSLocalizedString(@"Paste", @"Paste menuitem")];
	}

	XeeController *focus = [self focusedController];
	if ([focus isCropping])
		[cropitem setState:NSControlStateValueOn];
	else
		[cropitem setState:NSControlStateValueOff];
}

- (void)updateViewMenu:(NSMenu *)menu
{
	XeeController *focus = [self focusedController];
	if (focus) {
		[statusitem setTitle:[focus isStatusBarHidden] ?
								 NSLocalizedString(@"Show Status Bar", @"Menu item text for showing the status bar") :
								 NSLocalizedString(@"Hide Status Bar", @"Menu item text for hiding the status bar")];
		[thumbnailsitem setTitle:[focus isThumbnailStripShown] ?
									 NSLocalizedString(@"Hide Thumbnails", @"Menu item text for hiding the thumbnail strip") :
									 NSLocalizedString(@"Show Thumbnails", @"Menu item text for showing the thumbnail strip")];
	}
}

- (void)updateSortMenu:(NSMenu *)menu
{
	NSInteger sortorder = 0;

	XeeController *controller = [self focusedController];
	if (controller)
		sortorder = [[controller imageSource] sortOrder];

	NSInteger num = [sortmenu numberOfItems];
	for (int i = 0; i < num; i++) {
		NSMenuItem *item = [sortmenu itemAtIndex:i];
		if ([item action] == @selector(toggleSortReversed:))
			[item setState:[[controller imageSource] sortReversed] ? NSControlStateValueOn : NSControlStateValueOff];
		else if ([item tag] == sortorder)
			[item setState:NSControlStateValueOn];
		else
			[item setState:NSControlStateValueOff];
	}
}

- (void)updateSlideshowMenu:(NSMenu *)menu
{
	NSInteger slidedelay = [[NSUserDefaults standardUserDefaults] integerForKey:XeeSlideshowDelayKey];

	BOOL found = NO;

	NSInteger num = [slideshowmenu numberOfItems];
	for (NSInteger i = 0; i < num; i++) {
		NSMenuItem *item = [slideshowmenu itemAtIndex:i];
		if ([item action] == @selector(setSlideshowDelay:)) {
			if ([item tag] == slidedelay) {
				[item setState:NSControlStateValueOn];
				found = YES;
			} else {
				[item setState:NSControlStateValueOff];
			}
		}
	}

	if (found) {
		[otherdelayitem setState:NSControlStateValueOff];
		[otherdelayitem setTitle:NSLocalizedString(@"Other...", "Menu item for other delay in slideshow menu when not selected")];
	} else {
		[otherdelayitem setState:NSControlStateValueOn];
		[otherdelayitem setTitle:[NSString stringWithFormat:
											   NSLocalizedString(@"Other (%d Seconds)...", "Menu item for other delay in slideshow menu when selected"),
											   slidedelay]];
	}

	XeeController *focus = [self focusedController];
	if (focus && [focus isSlideshowRunning])
		[runslidesitem setState:NSControlStateValueOn];
	else
		[runslidesitem setState:NSControlStateValueOff];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	if ([item action] == @selector(paste:))
		return [XeeClipboardSource canInitWithGeneralPasteboard];
	else if ([item action] == @selector(getInfo:))
		return [[maindelegate focusedController] validateMenuItem:item];
	return YES;
}

// The settings window, loaded the first time it is needed. It may grow but not shrink
// below the size its tabs are laid out for: smaller, the controls slide over each
// other. A frame saved smaller than that (before there was a minimum) is enlarged.
- (void)loadPrefsWindow
{
	if (prefswindow)
		return;
	NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"PrefsWindow" bundle:nil] autorelease];
	[nib xeeInstantiateWithOwner:self];

	NSSize minimum = NSMakeSize(495, 400); // the content size in PrefsWindow.xib
	[prefswindow setContentMinSize:minimum];
	NSRect content = [prefswindow contentRectForFrameRect:[prefswindow frame]];
	if (content.size.width < minimum.width || content.size.height < minimum.height) {
		CGFloat top = NSMaxY(content);
		content.size.width = MAX(content.size.width, minimum.width);
		content.size.height = MAX(content.size.height, minimum.height);
		content.origin.y = top - content.size.height; // keep the title bar in place
		[prefswindow setFrame:[prefswindow frameRectForContentRect:content] display:NO];
	}
}

- (IBAction)preferences:(id)sender
{
	[self loadPrefsWindow];
	[prefswindow makeKeyAndOrderFront:nil];
}

- (IBAction)paste:(id)sender
{
	XeeClipboardSource *source = [[[XeeClipboardSource alloc] initWithGeneralPasteboard] autorelease];
	if (source) {
		XeeController *controller = [self controllerForDirectory:nil];
		[controller setImageSource:source];
	}
}

- (IBAction)getInfo:(id)sender
{
	if (!properties) {
		NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"PropertyPanel" bundle:nil] autorelease];
		[nib xeeInstantiateWithOwner:self];
	}
	[properties toggleVisibility];
}

- (IBAction)keyboardShortcuts:(id)sender
{
	[self loadPrefsWindow];
	[prefstabs selectTabViewItemAtIndex:1];
	[prefswindow makeKeyAndOrderFront:self];
}

- (IBAction)openSupportThread:(id)sender
{
	[[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"http://wakaba.c3.cx/sup/kareha.pl/1132091963/"]];
}

- (IBAction)openBugReport:(id)sender
{
	[[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"http://code.google.com/p/xee/issues/entry"]];
}

- (IBAction)openHomePage:(id)sender
{
	[[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"http://wakaba.c3.cx/s/apps/xee.html"]];
}

- (IBAction)setAntialiasing:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[(NSMenuItem *)sender tag] forKey:@"antialiasQuality"];

	NSMenu *menu = [sender menu];
	NSInteger num = [menu numberOfItems];
	for (NSInteger i = 0; i < num; i++) {
		NSMenuItem *item = [menu itemAtIndex:i];
		[item setState:item == sender ? NSControlStateValueOn : NSControlStateValueOff];
	}

	[[NSNotificationCenter defaultCenter] postNotificationName:XeeRefreshImageNotification object:nil];
}

- (IBAction)setUpscaling:(id)sender
{
	//[[NSUserDefaults standardUserDefaults] setBoolean:[sender state]==NSControlStateValueOn forKey:@XeeUpsampleImageKey];
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeRefreshImageNotification object:nil];
}
- (IBAction)alwaysFullscreenStub:(id)sender
{
}

- (IBAction)loopImagesStub:(id)sender
{
}

- (IBAction)randomOrderStub:(id)sender
{
}

- (IBAction)rememberZoomStub:(id)sender
{
}

- (IBAction)rememberFocusStub:(id)sender
{
}

// The menu item needs a target to stay enabled without a window; its binding
// stores the value, and the windows watch it.
- (IBAction)actualSizeInPointsStub:(id)sender
{
}

- (XeeController *)controllerForDirectory:(XeeFSRef *)directory
{
	XeeController *focus = [self focusedController];
	if (focus && [focus isFullscreen]) {
		return focus;
	}

	XeeController *controller = nil;
	NSInteger windowmode = [[NSUserDefaults standardUserDefaults] integerForKey:@"windowOpening"];
	switch (windowmode) {
		case 0: // single window
		{
			NSArray *keys = [controllers allKeys];
			if ([keys count] > 0) {
				controller = [controllers objectForKey:[keys objectAtIndex:0]];
			}
		} break;

		case 1:
			if (!directory)
				break;
			controller = [controllers objectForKey:directory];
			break;
	}

	if (!controller) {
		if (!browsernib)
			browsernib = [[NSNib alloc] initWithNibNamed:@"BrowserWindow" bundle:nil];

		windowcontroller = nil;
		[browsernib xeeInstantiateWithOwner:self];
		controller = windowcontroller;

		if (directory)
			[controllers setObject:controller forKey:directory];

		NSMutableSet *set = [NSMutableSet set];
		for (NSWindow *window in [NSApp windows]) {
			if ([window frameAutosaveName]) {
				[set addObject:[window frameAutosaveName]];
			}
		}

		NSWindow *window = [controller window];
		NSInteger n = 1;
		while ([set containsObject:[NSString stringWithFormat:@"browserWindow%ld", (long)n]])
			n++;

		[window setFrameAutosaveName:[NSString stringWithFormat:@"browserWindow%ld", (long)n]];
	}

	[[controller window] makeKeyAndOrderFront:self];

	return controller;
}

- (void)controllerWillExit:(XeeController *)controller
{
	NSArray *keys = [controllers allKeysForObject:controller];
	if (keys) {
		[controllers removeObjectsForKeys:keys];
	}
}

- (BOOL)xeeFocus
{
	NSWindow *win = [[NSApplication sharedApplication] keyWindow];
	if (!win)
		return YES;
	if (![win delegate])
		return NO;
	if ([[win delegate] isKindOfClass:[XeeController class]])
		return YES;
	return NO;
}

- (XeeController *)focusedController
{
	id delegate = [[[NSApplication sharedApplication] mainWindow] delegate];
	if ([delegate isKindOfClass:[XeeController class]])
		return delegate;
	else
		return nil;
}

- (XeePropertiesController *)propertiesController
{
	return properties;
}

- (CSAction **)copyAndMoveActions
{
	return actions;
}

@end

BOOL IsHoveredViewOfClass(NSEvent *event, Class class);

@implementation XeeApplication

// Command-A belongs to Automatic Orientation in the menu, so text fields never got it.
- (BOOL)handleSelectAllInText:(NSEvent *)event
{
	NSEventModifierFlags modifiers = [event modifierFlags] & (CSCmd | CSShift | CSAlt | CSCtrl);
	id responder = [[self keyWindow] firstResponder];
	if (modifiers != CSCmd || ![[event charactersIgnoringModifiers] isEqual:@"a"] || ![responder isKindOfClass:[NSText class]])
		return NO;
	[responder selectAll:nil];
	return YES;
}

- (void)sendEvent:(NSEvent *)event
{
	if ([event type] == NSEventTypeKeyDown && [self handleSelectAllInText:event])
		return;

	// Keyboard shortcuts of image windows. Only the first shortcut of a menu
	// command is set as the menu item's key equivalent; this catches all the
	// others and the actions without a menu item (Cancel, Confirm, Delete After
	// Confirmation, Copy/Move to Destination). It used to be done by a window
	// class installed with poseAsClass:, which does not exist on 64-bit.
	if ([event type] == NSEventTypeKeyDown && [self handleShortcutEvent:event])
		return;

	int type = [event type];
	if (type == NSEventTypeScrollWheel || type == NSEventTypeBeginGesture || type == NSEventTypeEndGesture ||
		type == NSEventTypeMagnify || type == NSEventTypeRotate || type == NSEventTypeSwipe) {
		id keydelegate = [[NSApp keyWindow] delegate];
		if (keydelegate && [keydelegate isKindOfClass:[XeeController class]]) {
			XeeController *controller = keydelegate;

			if (type == NSEventTypeScrollWheel) {
				if (!IsHoveredViewOfClass(event, [NSTableView class]))
					[controller scrollWheel:event];
			} else if (type == NSEventTypeBeginGesture) {
				[controller beginGestureWithEvent:event];
			} else if (type == NSEventTypeEndGesture) {
				[controller endGestureWithEvent:event];
			} else if (type == NSEventTypeMagnify) {
				[controller magnifyWithEvent:event];
			} else if (type == NSEventTypeRotate) {
				[controller rotateWithEvent:event];
			} else if (type == NSEventTypeSwipe) {
				[controller swipeWithEvent:event];
			}
		}
	}

	[super sendEvent:event];
}

- (BOOL)handleShortcutEvent:(NSEvent *)event
{
	NSWindow *window = [self keyWindow];
	if (![[window delegate] isKindOfClass:[XeeController class]])
		return NO; // preferences, panels, sheets: keys go to their controls
	if ([[window firstResponder] isKindOfClass:[NSText class]])
		return NO; // someone is typing text
	return [[CSKeyboardShortcuts defaultShortcuts] handleKeyEvent:event];
}

BOOL IsHoveredViewOfClass(NSEvent *event, Class class)
{
	NSWindow *window = [event window];
	if (window) {
		NSView *content = [window contentView];
		NSPoint mouse = [content convertPoint:[window mouseLocationOutsideOfEventStream] fromView:nil];
		NSView *hit = [content hitTest:mouse];

		if (hit && [hit isKindOfClass:class])
			return YES;
	}
	return NO;
}

@end
