#import "XeeControllerFileActions.h"
#import "XeeGraphicsStuff.h"
#import "XeePrinting.h"
#import "XeeImage.h"
#import "XeeImageSource.h"
#import "XeeDestinationList.h"
#import "XeeCollisionPanel.h"
#import "XeeRenamePanel.h"
#import "XeeBatchRename.h"
#import "XeeFileOperations.h"
#import "XeeDelegate.h"
#import "XeeStringAdditions.h"
#import "XeeView.h"

@implementation XeeController (FileActions)

- (IBAction)revealInFinder:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	NSString *filename = [window representedFilename];
	if (!filename)
		return;

	[[NSWorkspace sharedWorkspace] selectFile:filename inFileViewerRootedAtPath:@""];
}

- (IBAction)renameFileFromMenu:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	if (!renamepanel) {
		NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"RenamePanel" bundle:nil] autorelease];
		[nib xeeInstantiateWithOwner:self];
	}

	[source setActionsBlocked:YES];

	[renamepanel run:fullscreenwindow ? nil : window
			  filename:[source filenameOfCurrentImage]
			  delegate:self
		didEndSelector:@selector(renamePanelEnd:returnCode:filename:)];
}

- (void)renamePanelEnd:(XeeRenamePanel *)panel returnCode:(NSInteger)res filename:(NSString *)newname
{
	if (res) {
		[self displayPossibleError:[source renameCurrentImageTo:[newname stringByMappingSlashToColon]]];
	}

	[source setActionsBlocked:NO];
}

- (IBAction)renameAllFiles:(id)sender
{
	NSArray *paths = [self validateAction:_cmd] ? [source pathsOfRenamableImages] : nil;
	if (![paths count] || batchrenamepanel) {
		NSBeep();
		return;
	}

	[source setActionsBlocked:YES];

	batchrenamepanel = [[XeeBatchRenamePanel alloc] initWithPaths:paths];
	[batchrenamepanel beginSheetForWindow:window
						completionHandler:^(NSArray<NSString *> *newpaths) {
							[batchrenamepanel autorelease];
							batchrenamepanel = nil;
							if (newpaths)
								[self renameFiles:paths to:newpaths];
							[source setActionsBlocked:NO];
						}];
}

// The list follows by itself, as the folder is being watched.
- (void)renameFiles:(NSArray<NSString *> *)paths to:(NSArray<NSString *> *)newpaths
{
	NSError *error = nil;
	if ([[source fileOperations] renameFiles:paths to:newpaths error:&error])
		return;

	NSString *title = NSLocalizedString(@"Couldn't rename the files", @"Title of the error dialog after renaming all files");
	[self displayPossibleError:[NSError errorWithDomain:XeeErrorDomain
												   code:XeeRenameError
											   userInfo:@{NSLocalizedDescriptionKey : title,
														  NSLocalizedRecoverySuggestionErrorKey : [error localizedDescription],
														  NSUnderlyingErrorKey : error}]];
}

- (IBAction)deleteFileFromMenu:(id)sender
{
	if ([source isCurrentImageRemote]) {
		[self askAndDelete:sender];
		return;
	}

	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	[self setResizeBlockFromSender:sender];
	[self displayPossibleError:[source deleteCurrentImage]];
	[self setResizeBlock:NO];
}

- (IBAction)printFileFromMenu:(id)sender
{
	// Print from the image itself at full resolution, with the current rotation,
	// mirroring and cropping applied. The print panel offers to print only the
	// part visible in the window.
	CGImageRef cgimage = [[imageview image] createCGImage];
	if (!cgimage) {
		NSBeep();
		return;
	}

	NSPrintInfo *pi = [NSPrintInfo sharedPrintInfo];
	[pi setHorizontallyCentered:YES];
	[pi setVerticallyCentered:YES];
	[pi setTopMargin:0];
	[pi setLeftMargin:0];
	[pi setBottomMargin:0];
	[pi setRightMargin:0];

	if (CGImageGetWidth(cgimage) > CGImageGetHeight(cgimage))
		[pi setOrientation:NSPaperOrientationLandscape];
	else
		[pi setOrientation:NSPaperOrientationPortrait];

	XeePrintOptionsController *options = [[[XeePrintOptionsController alloc] init] autorelease];
	XeePrintView *view = [[[XeePrintView alloc] initWithFrame:[pi imageablePageBounds]
														image:cgimage
												  visibleRect:[self visibleImageRectForImage:cgimage]
													  options:options] autorelease];
	CGImageRelease(cgimage);

	NSPrintOperation *op = [NSPrintOperation printOperationWithView:view printInfo:pi];
	if (!op) {
		NSLog(@"Failed to create a print operation");
		return;
	}
	[[op printPanel] addAccessoryController:options];
	[[op printPanel] setOptions:[[op printPanel] options] | NSPrintPanelShowsPreview];
	[op runOperation];
}

// The part of the image shown in the window, in pixels of cgimage (the image
// as displayed, i.e. rotated and cropped) with the origin in the top left.
- (CGRect)visibleImageRectForImage:(CGImageRef)cgimage
{
	NSRect imagerect = [imageview imageRect]; // view pixels
	CGFloat scale = [imageview pixelsPerPoint];
	NSSize viewsize = [imageview bounds].size;
	NSRect visible = NSIntersectionRect(imagerect, NSMakeRect(0, 0, viewsize.width * scale, viewsize.height * scale));
	if (NSIsEmptyRect(visible) || imagerect.size.width <= 0 || imagerect.size.height <= 0)
		return CGRectNull;

	CGFloat xscale = CGImageGetWidth(cgimage) / imagerect.size.width;
	CGFloat yscale = CGImageGetHeight(cgimage) / imagerect.size.height;
	return CGRectIntegral(CGRectMake((visible.origin.x - imagerect.origin.x) * xscale,
									 (visible.origin.y - imagerect.origin.y) * yscale,
									 visible.size.width * xscale,
									 visible.size.height * yscale));
}

- (IBAction)askAndDelete:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	[self setResizeBlockFromSender:sender];

	NSAlert *alert = [[NSAlert alloc] init];

	if ([source isCurrentImageRemote]) {
		[alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"Do you want to delete the image file \"%@\"?\nThe file will be removed immediately.", @"Content of the delete confirmation dialog for remote files"),
															 [source descriptiveNameOfCurrentImage]]];
        [alert setAlertStyle:NSAlertStyleCritical];
	} else {
		[alert setInformativeText:[NSString stringWithFormat:NSLocalizedString(@"Do you want to delete the image file \"%@\"?", @"Content of the delete confirmation dialog"),
															 [source descriptiveNameOfCurrentImage]]];
		[alert setIcon:[NSImage imageNamed:NSImageNameTrashFull]];
	}

	[alert setMessageText:NSLocalizedString(@"Delete File", @"Title of the delete confirmation dialog")];
	[alert addButtonWithTitle:NSLocalizedString(@"Delete", @"Delete button")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel button")];

	[source setActionsBlocked:YES];

	if (fullscreenwindow) {
		[self deleteAlertEnd:alert returnCode:[alert runModal] contextInfo:NULL];
	} else {
		[alert beginSheetModalForWindow:window
					  completionHandler:^(NSModalResponse returnCode) {
						  [self deleteAlertEnd:alert returnCode:returnCode contextInfo:NULL];
					  }];
	}
	[alert autorelease];

	[self setResizeBlock:NO];
}

- (void)deleteAlertEnd:(NSAlert *)alert returnCode:(NSInteger)res contextInfo:(void *)info
{
	if (res == NSAlertFirstButtonReturn)
		[self displayPossibleError:[source deleteCurrentImage]];

	[source setActionsBlocked:NO];
}

- (IBAction)moveFile:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}
	[self triggerDrawer:XeeMoveMode];
}

- (IBAction)copyFile:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}
	[self triggerDrawer:XeeCopyMode];
}

- (IBAction)copyToDestination1:(id)sender
{
	[self transferToDestination:1 mode:XeeCopyMode];
}
- (IBAction)copyToDestination2:(id)sender
{
	[self transferToDestination:2 mode:XeeCopyMode];
}
- (IBAction)copyToDestination3:(id)sender
{
	[self transferToDestination:3 mode:XeeCopyMode];
}
- (IBAction)copyToDestination4:(id)sender
{
	[self transferToDestination:4 mode:XeeCopyMode];
}
- (IBAction)copyToDestination5:(id)sender
{
	[self transferToDestination:5 mode:XeeCopyMode];
}
- (IBAction)copyToDestination6:(id)sender
{
	[self transferToDestination:6 mode:XeeCopyMode];
}
- (IBAction)copyToDestination7:(id)sender
{
	[self transferToDestination:7 mode:XeeCopyMode];
}
- (IBAction)copyToDestination8:(id)sender
{
	[self transferToDestination:8 mode:XeeCopyMode];
}
- (IBAction)copyToDestination9:(id)sender
{
	[self transferToDestination:9 mode:XeeCopyMode];
}
- (IBAction)copyToDestination10:(id)sender
{
	[self transferToDestination:10 mode:XeeCopyMode];
}

- (IBAction)moveToDestination1:(id)sender
{
	[self transferToDestination:1 mode:XeeMoveMode];
}
- (IBAction)moveToDestination2:(id)sender
{
	[self transferToDestination:2 mode:XeeMoveMode];
}
- (IBAction)moveToDestination3:(id)sender
{
	[self transferToDestination:3 mode:XeeMoveMode];
}
- (IBAction)moveToDestination4:(id)sender
{
	[self transferToDestination:4 mode:XeeMoveMode];
}
- (IBAction)moveToDestination5:(id)sender
{
	[self transferToDestination:5 mode:XeeMoveMode];
}
- (IBAction)moveToDestination6:(id)sender
{
	[self transferToDestination:6 mode:XeeMoveMode];
}
- (IBAction)moveToDestination7:(id)sender
{
	[self transferToDestination:7 mode:XeeMoveMode];
}
- (IBAction)moveToDestination8:(id)sender
{
	[self transferToDestination:8 mode:XeeMoveMode];
}
- (IBAction)moveToDestination9:(id)sender
{
	[self transferToDestination:9 mode:XeeMoveMode];
}
- (IBAction)moveToDestination10:(id)sender
{
	[self transferToDestination:10 mode:XeeMoveMode];
}

- (void)triggerDrawer:(XeeDrawerMode)mode
{
	int newseg;
	if (mode == XeeCopyMode)
		newseg = 0;
	else
		newseg = 1;

	// Copy or Move again with the list open in the same mode closes it.
	if ([self isDestinationListOpen] && [drawerseg selectedSegment] == newseg) {
		[self setDestinationListOpen:NO];
		return;
	}

	[drawerseg setSelectedSegment:newseg];
	[destinationtable switchMode:drawerseg];
	[self setDestinationListOpen:YES];
}

- (BOOL)isDestinationListOpen
{
	return destinationitem && ![destinationitem isCollapsed];
}

- (void)setDestinationListOpen:(BOOL)open
{
	if (!destinationitem || open == [self isDestinationListOpen])
		return;

	if (open)
		[XeeDestinationView refreshDestinations]; // folders renamed while the list was closed
	[[destinationitem animator] setCollapsed:!open];

	// The list takes the keyboard while it is open, so the arrow keys and Return pick a
	// destination; Tab goes back to the image.
	if (open) {
		[imageview setNextKeyView:destinationtable];
		[window makeFirstResponder:destinationtable];
	} else {
		[imageview setNextKeyView:nil];
		[window makeFirstResponder:imageview];
	}
}

- (IBAction)closeDestinationList:(id)sender
{
	[self setDestinationListOpen:NO];
}

- (void)destinationListClick:(id)sender
{
	if (!currimage)
		return;
	if (fullscreenwindow)
		return; // just to be safe

	if ([drawerseg selectedSegment] == 0) {
		drawer_mode = XeeCopyMode;
	} else {
		drawer_mode = XeeMoveMode;
	}

	NSInteger index = [sender selectedRow];

	if (index == 0) {
		NSOpenPanel *panel = [NSOpenPanel openPanel];
		[panel setCanChooseDirectories:YES];
		[panel setCanChooseFiles:NO];
		[panel setCanCreateDirectories:YES];
		if (drawer_mode == XeeMoveMode)
			[panel setPrompt:NSLocalizedString(@"Move", @"Move button")];
		else if (drawer_mode == XeeCopyMode)
			[panel setPrompt:NSLocalizedString(@"Copy", @"Copy button and menuitem")];

		[source setActionsBlocked:YES];

		[panel beginSheetModalForWindow:window
                      completionHandler:^(NSInteger result) {
            if (result == NSModalResponseOK) {
                NSString *destdir = [[[panel URLs] objectAtIndex:0] path];
                NSString *destination = [destdir stringByAppendingPathComponent:[source filenameOfCurrentImage]];
                
                [XeeDestinationView suggestInsertion:destdir];
                
                [self attemptToTransferCurrentImageTo:destination mode:drawer_mode];
            } else {
                [source setActionsBlocked:NO];
            }
        }];
	} else {
		[self transferToDestination:index mode:drawer_mode];
	}
}

- (void)transferToDestination:(NSInteger)index mode:(XeeDrawerMode)mode
{
	if (mode == XeeCopyMode && ![source canCopyCurrentImage]) {
		NSBeep();
		return;
	} else if (mode == XeeMoveMode && ![source canMoveCurrentImage]) {
		NSBeep();
		return;
	}

	NSString *path = [destinationtable pathForRow:index];
	if (!path) {
		NSBeep();
		return;
	}
	NSString *destination = [path stringByAppendingPathComponent:[source filenameOfCurrentImage]];
	[self attemptToTransferCurrentImageTo:destination mode:mode];
}

- (void)attemptToTransferCurrentImageTo:(NSString *)destination mode:(XeeDrawerMode)mode
{
	if ([source isCurrentImageAtPath:destination]) {
		[self displayErrorMessage:NSLocalizedString(@"File already there", @"Title of the move/copy to same folder dialog")
							 text:NSLocalizedString(@"The source and destination locations are the same.", @"Content of the move/copy to same folder dialog")];
		[source setActionsBlocked:NO];
		return;
	}

	NSDictionary *destinfo = [[NSFileManager defaultManager] attributesOfItemAtPath:[destination stringByResolvingSymlinksInPath] error:NULL];
	if (destinfo) {
		if (!collisionpanel) {
			NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"CollisionPanel" bundle:nil] autorelease];
			[nib xeeInstantiateWithOwner:self];
		}

		[source setActionsBlocked:YES];

		[collisionpanel run:fullscreenwindow ? nil : window
				sourceImage:currimage
					   size:[source sizeOfCurrentImage]
					   date:[source dateOfCurrentImage]
			destinationPath:destination
					   mode:mode
				   delegate:self
			 didEndSelector:@selector(collisionPanelEnd:returnCode:path:mode:)];
	} else {
		//		[self performSelector:@selector() withObject: afterDelay:0];
		[self transferCurrentImageTo:destination mode:mode];
		[source setActionsBlocked:NO];
	}
}

- (void)collisionPanelEnd:(XeeCollisionPanel *)panel returnCode:(NSInteger)res path:(NSString *)destination mode:(XeeDrawerMode)mode
{
	if (res == 1) {
		[self transferCurrentImageTo:destination mode:mode];
		[source setActionsBlocked:NO];
	} else if (res == 2) {
		[self attemptToTransferCurrentImageTo:destination mode:mode];
	} else {
		[source setActionsBlocked:NO];
	}
}

- (void)transferCurrentImageTo:(NSString *)destination mode:(XeeDrawerMode)mode
{
	if (mode == XeeMoveMode)
		[self displayPossibleError:[source moveCurrentImageTo:destination]];
	else
		[self displayPossibleError:[source copyCurrentImageTo:destination]];
}

- (IBAction)launchAppFromMenu:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	NSString *app = [sender representedObject];
	[self displayPossibleError:[source openCurrentImageInApp:app]];
}

- (IBAction)launchDefaultEditor:(id)sender
{
	if (![self validateAction:_cmd]) {
		NSBeep();
		return;
	}

	NSString *app = [maindelegate defaultEditor];
	[self displayPossibleError:[source openCurrentImageInApp:app]];
}

@end
