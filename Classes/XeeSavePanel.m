#import "XeeSavePanel.h"
#import "XeeImageSaver.h"
#import "XeeImage.h"
#import "XeeController.h"
#import "XeeSimpleLayout.h"

@implementation XeeSavePanel

+ (void)runSavePanelForImage:(XeeImage *)image controller:(XeeController *)controller
{
	XeeSavePanel *panel = [[[XeeSavePanel alloc] initWithImage:image controller:controller] autorelease];

	if (!panel) {
		NSAlert *alert = [[[NSAlert alloc] init] autorelease];
		[alert setMessageText:NSLocalizedString(@"Problem Saving Image", @"Error title when failing to find an image saver module that works")];
		[alert setInformativeText:NSLocalizedString(@"Xee is unable to save this image. Please run Xee on Mac OS X 10.4 or higher for full functionality.", @"Error text when failing to find an image saver module that works")];
		[alert setAlertStyle:NSAlertStyleCritical];
		[alert addButtonWithTitle:NSLocalizedString(@"OK", "OK Button")];
		[alert beginSheetModalForWindow:[controller window] completionHandler:nil];
	} else {
		NSString *path = [image filename];
		NSString *directory = [path stringByDeletingLastPathComponent];
		if ([directory length]) // pictures from the clipboard have no file
			panel.directoryURL = [NSURL fileURLWithPath:directory];
		[panel setNameForChosenFormat:[path lastPathComponent]];

		if ([controller fullScreenWindow]) {
			[panel savePanelDidEnd:panel returnCode:[panel runModal] contextInfo:NULL];
		} else {
			[panel beginSheetModalForWindow:[controller window]
						  completionHandler:^(NSInteger result) {
							  [panel savePanelDidEnd:panel returnCode:result contextInfo:NULL];
						  }];
		}
	}
}

- (id)initWithImage:(XeeImage *)img controller:(XeeController *)cont
{
	if (self = [super init]) {
		image = [img retain];
		controller = [cont retain];
		formats = nil;
		view = nil;

		wasanimating = [image animating];
		[image setAnimating:NO];

		savers = [[XeeImageSaver saversForImage:image] retain];

		if (![savers count]) {
			[self release];
			return nil;
		}

		NSMutableArray *pages = [NSMutableArray arrayWithCapacity:[savers count]];
		NSMutableArray *names = [NSMutableArray arrayWithCapacity:[savers count]];
		NSEnumerator *enumerator = [savers objectEnumerator];
		XeeImageSaver *saver;
		int def = 0;

		while (saver = [enumerator nextObject]) {
			id control = [saver control];
			if (!control)
				control = [NSNull null];
			[pages addObject:control];
			[names addObject:[saver format]];
		}

		formats = [[XeeSLPages alloc] initWithTitle:NSLocalizedString(@"Format:", @"Format popup for saving images") pages:pages names:names defaultValue:def];
		view = [[XeeSimpleLayout alloc] initWithControl:formats];
		[view setDelegate:self];

		NSView *superview = [[[NSView alloc] initWithFrame:[view frame]] autorelease];
		[superview addSubview:view];

		[self setAccessoryView:superview];
	}
	return self;
}

- (void)dealloc
{
	[image release];
	[controller release];
	[savers release];
	[formats release];
	[view setDelegate:nil];
	[view release];

	[super dealloc];
}

- (void)savePanelDidEnd:(NSSavePanel *)sheet returnCode:(NSInteger)res contextInfo:(void *)info
{
	if (res == NSModalResponseOK) {
		NSString *filename = [[self URL] path];
		NSDictionary *task = @{ @"filename" : filename, @"saver" : [savers objectAtIndex:[formats value]] };
		[controller detachBackgroundTaskWithMessage:[NSString stringWithFormat:
																  NSLocalizedString(@"Saving as \"%@\"...", @"Message when saving an image as"),
																  [filename lastPathComponent]]
										   selector:@selector(saveTask:)
											 target:self
											 object:task];
	}

	[image setAnimating:wasanimating];
}

// Runs in the background; everything that touches the interface is left to the main thread.
- (void)saveTask:(NSDictionary *)task
{
	NSString *filename = [task objectForKey:@"filename"];
	BOOL saved = [(XeeImageSaver *)[task objectForKey:@"saver"] save:filename];
	[self performSelectorOnMainThread:saved ? @selector(openSavedFile:) : @selector(showSavingFailed:)
						   withObject:filename
						waitUntilDone:NO];
}

- (void)openSavedFile:(NSString *)filename
{
	NSApplication *app = [NSApplication sharedApplication];
	[[app delegate] application:app openFile:filename];
}

- (void)showSavingFailed:(NSString *)filename
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	[alert setMessageText:NSLocalizedString(@"Image saving failed", @"Title of the file saving failure dialog")];
	[alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"Couldn't save the file \"%@\".",
																		   @"Content of the file saving failure dialog"),
														 [filename lastPathComponent]]];
	[alert addButtonWithTitle:NSLocalizedString(@"OK", @"OK button")];
	[alert runModal];
}

- (void)xeeSLUpdated:(XeeSimpleLayout *)alsoview
{
	NSSavePanel *panel = (NSSavePanel *)[view window];

	[self setNameForChosenFormat:[self nameFieldStringValue]];

	NSView *superview = [[[NSView alloc] initWithFrame:[view frame]] autorelease];
	[view retain];
	[view removeFromSuperview];
	[superview addSubview:view];
	[view release];

	[panel setAccessoryView:superview];
}

- (void)setNameForChosenFormat:(NSString *)filename
{
	NSString *extension = [[savers objectAtIndex:[formats value]] extension];
	UTType *type = [UTType typeWithFilenameExtension:extension];

	// The panel leaves out the extension when it is hidden; what looks like one can then be a
	// part of the name.
	NSString *oldextension = [filename pathExtension];
	UTType *oldtype = [oldextension length] ? [UTType typeWithFilenameExtension:oldextension] : nil;
	if (oldtype && ([oldtype conformsToType:UTTypeImage] || [oldtype isEqual:type]))
		filename = [filename stringByDeletingPathExtension];

	// The panel makes sure that the file gets the extension of this type.
	if (type)
		[self setAllowedContentTypes:@[ type ]];
	if ([filename length])
		[self setNameFieldStringValue:[filename stringByAppendingPathExtension:extension]];
}

@end
