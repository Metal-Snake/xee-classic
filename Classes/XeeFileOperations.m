// This file is compiled with ARC, unlike most others (see the project's compiler flags).

#import "XeeFileOperations.h"
#import "XeeSafeFileOperations.h"

typedef NS_ENUM(int, XeeTransferKind) {
	XeeRenameTransfer,
	XeeMoveTransfer,
	XeeCopyTransfer
};

static NSString *XeeActionName(XeeTransferKind kind)
{
	switch (kind) {
		case XeeRenameTransfer:
			return NSLocalizedString(@"Rename", @"Rename file toolbar button");
		case XeeMoveTransfer:
			return NSLocalizedString(@"Move", @"Move button");
		default:
			return NSLocalizedString(@"Copy", @"Copy button and menuitem");
	}
}

NSString *XeeNameKey(NSString *name)
{
	return [[name precomposedStringWithCanonicalMapping] lowercaseString];
}

static NSString *XeeTrashActionName(void)
{
	return NSLocalizedString(@"Move to Trash", @"Name of the action that moves a file to the trash in undo list");
}

@implementation XeeFileOperations

#pragma mark Trash

- (NSURL *)moveToTrash:(NSString *)path error:(NSError **)error
{
	NSURL *trashed = nil;
	if (![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:&trashed error:error])
		return nil;
	return trashed ?: [NSURL fileURLWithPath:path]; // undo then fails, as nothing is there
}

- (BOOL)trashFile:(NSString *)path error:(NSError **)error
{
	NSURL *trashed = [self moveToTrash:path error:error];
	if (!trashed)
		return NO;

	[self registerUndoNamed:XeeTrashActionName()
					handler:^(XeeFileOperations *operations) {
						[operations takeFromTrash:trashed to:path];
					}];
	return YES;
}

- (void)takeFromTrash:(NSURL *)trashed to:(NSString *)path
{
	NSError *error = nil;
	if (![[NSFileManager defaultManager] moveItemAtURL:trashed toURL:[NSURL fileURLWithPath:path] error:&error]) {
		[self reportError:error];
		return;
	}

	[self registerUndoNamed:XeeTrashActionName()
					handler:^(XeeFileOperations *operations) {
						NSError *redoerror = nil;
						if (![operations trashFile:path error:&redoerror])
							[operations reportError:redoerror];
					}];
	[_delegate fileOperations:self didRestoreFile:path];
}

#pragma mark Renaming, moving and copying

- (BOOL)renameFile:(NSString *)path to:(NSString *)newpath error:(NSError **)error
{
	return [self transfer:XeeRenameTransfer file:path to:newpath replacing:NO error:error];
}

- (BOOL)moveFile:(NSString *)path to:(NSString *)destination error:(NSError **)error
{
	return [self transfer:XeeMoveTransfer file:path to:destination replacing:YES error:error];
}

- (BOOL)copyFile:(NSString *)path to:(NSString *)destination error:(NSError **)error
{
	return [self transfer:XeeCopyTransfer file:path to:destination replacing:YES error:error];
}

- (BOOL)transfer:(XeeTransferKind)kind file:(NSString *)path to:(NSString *)destination replacing:(BOOL)replacing error:(NSError **)error
{
	NSFileManager *manager = [NSFileManager defaultManager];
	NSURL *replaced = nil; // the file that was at the destination, now in the Trash
	BOOL success;

	if (replacing) {
		// Without following symbolic links. A folder is no file to replace; moving fails then.
		NSString *type = [[manager attributesOfItemAtPath:destination error:NULL] fileType];
		if (type && ![type isEqual:NSFileTypeDirectory] && !XeeIsSameFile(path, destination))
			replaced = [self moveToTrash:destination error:NULL];

		success = kind == XeeCopyTransfer ? XeeCopyFileReplacing(path, destination, error)
										  : XeeMoveFileReplacing(path, destination, error);
		// Does nothing when there is a file, as after moving to another volume when only
		// removing the original failed.
		if (!success && replaced)
			[manager moveItemAtURL:replaced toURL:[NSURL fileURLWithPath:destination] error:NULL];
	} else {
		success = kind == XeeCopyTransfer ? [manager copyItemAtPath:path toPath:destination error:error]
										  : [manager moveItemAtPath:path toPath:destination error:error];
	}
	if (!success)
		return NO;

	[self registerUndoNamed:XeeActionName(kind)
					handler:^(XeeFileOperations *operations) {
						[operations undoTransfer:kind file:path to:destination replaced:replaced];
					}];
	return YES;
}

- (void)undoTransfer:(XeeTransferKind)kind file:(NSString *)path to:(NSString *)destination replaced:(NSURL *)replaced
{
	NSFileManager *manager = [NSFileManager defaultManager];
	NSError *error = nil;

	// A copy goes to the Trash, as it may have been changed since.
	BOOL success = kind == XeeCopyTransfer ? [self moveToTrash:destination error:&error] != nil
										   : [manager moveItemAtPath:destination toPath:path error:&error];
	if (!success) {
		[self reportError:error];
		return;
	}
	if (replaced && ![manager moveItemAtURL:replaced toURL:[NSURL fileURLWithPath:destination] error:&error])
		[self reportError:error]; // the other half is undone, so it can still be redone

	[self registerUndoNamed:XeeActionName(kind)
					handler:^(XeeFileOperations *operations) {
						// Only replaces a file again if there was one the first time.
						NSError *redoerror = nil;
						if (![operations transfer:kind file:path to:destination replacing:replaced != nil error:&redoerror])
							[operations reportError:redoerror];
						else if (kind == XeeRenameTransfer)
							[operations.delegate fileOperations:operations didRestoreFile:destination];
					}];
	if (kind != XeeCopyTransfer)
		[_delegate fileOperations:self didRestoreFile:path];
}

#pragma mark Renaming many files

- (BOOL)renameFiles:(NSArray<NSString *> *)paths to:(NSArray<NSString *> *)newpaths error:(NSError **)error
{
	NSMutableArray<NSArray<NSString *> *> *steps = [NSMutableArray array]; // pairs of old and new path
	NSError *failure = nil;
	if (![self renameFiles:paths to:newpaths recordingSteps:steps error:&failure]) {
		BOOL restored = YES;
		for (NSArray<NSString *> *step in [steps reverseObjectEnumerator]) {
			if (![[NSFileManager defaultManager] moveItemAtPath:step[1] toPath:step[0] error:NULL])
				restored = NO;
		}
		if (error) {
			NSString *result = restored ? NSLocalizedString(@"No file was renamed.", @"Added to the reason why renaming all files failed")
										: NSLocalizedString(@"Some files could not get their old names back.", @"Added to the reason why renaming all files failed");
			NSString *description = [NSString stringWithFormat:@"%@ %@", [failure localizedDescription], result];
			*error = [NSError errorWithDomain:[failure domain]
										 code:[failure code]
									 userInfo:@{NSLocalizedDescriptionKey : description, NSUnderlyingErrorKey : failure}];
		}
		return NO;
	}

	if ([steps count]) {
		[self registerUndoNamed:XeeActionName(XeeRenameTransfer)
						handler:^(XeeFileOperations *operations) {
							NSError *undoerror = nil;
							if (![operations renameFiles:newpaths to:paths error:&undoerror])
								[operations reportError:undoerror];
						}];
	}
	return YES;
}

// A file whose new name still belongs to another one of the files has to wait for that one.
// Only when files wait for each other in a circle, one of them gets a temporary name; giving
// all of them one would lose all the old names if Xee or the Mac stopped in between.
- (BOOL)renameFiles:(NSArray<NSString *> *)paths
				 to:(NSArray<NSString *> *)newpaths
	 recordingSteps:(NSMutableArray<NSArray<NSString *> *> *)steps
			  error:(NSError **)error
{
	NSMutableArray<NSString *> *currentpaths = [paths mutableCopy];
	NSMutableIndexSet *remaining = [NSMutableIndexSet indexSet];
	NSCountedSet<NSString *> *occupied = [NSCountedSet set];			  // names of the remaining files
	NSMutableDictionary<NSString *, NSNumber *> *waiting = [NSMutableDictionary dictionary]; // file by its new name
	NSMutableArray<NSNumber *> *ready = [NSMutableArray array];

	for (NSUInteger index = 0; index < [paths count]; index++) {
		[occupied addObject:XeeNameKey(paths[index])];
		if ([paths[index] isEqual:newpaths[index]])
			continue; // its name stays occupied
		[remaining addIndex:index];
		waiting[XeeNameKey(newpaths[index])] = @(index);
	}

	BOOL (^isfree)(NSUInteger) = ^BOOL(NSUInteger index) {
		NSString *key = XeeNameKey(newpaths[index]);
		// Its own name, when only upper and lower case change, is not in the way.
		return [occupied countForObject:key] == ([key isEqual:XeeNameKey(currentpaths[index])] ? 1 : 0);
	};
	__block NSError *moveerror = nil;
	BOOL (^move)(NSUInteger, NSString *) = ^BOOL(NSUInteger index, NSString *path) {
		NSString *oldpath = currentpaths[index];
		if (![[NSFileManager defaultManager] moveItemAtPath:oldpath toPath:path error:&moveerror])
			return NO;
		[steps addObject:@[ oldpath, path ]];
		currentpaths[index] = path;

		// Another file may have waited for the old name.
		[occupied removeObject:XeeNameKey(oldpath)];
		NSNumber *next = waiting[XeeNameKey(oldpath)];
		if (next && [next unsignedIntegerValue] != index && [remaining containsIndex:[next unsignedIntegerValue]] && isfree([next unsignedIntegerValue]))
			[ready addObject:next];
		return YES;
	};

	[remaining enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
		if (isfree(index))
			[ready addObject:@(index)];
	}];

	NSUInteger circle = [remaining firstIndex];
	while ([remaining count] && !moveerror) {
		if ([ready count]) {
			NSUInteger index = [[ready lastObject] unsignedIntegerValue];
			[ready removeLastObject];
			[remaining removeIndex:index];
			move(index, newpaths[index]);
			continue;
		}

		circle = [remaining indexGreaterThanOrEqualToIndex:circle];
		if (circle == NSNotFound) { // the new name of a file is that of one that stays
			moveerror = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteFileExistsError userInfo:nil];
			break;
		}
		NSString *temporary = [NSString stringWithFormat:@".xee-rename-%@", [[NSUUID UUID] UUIDString]];
		if (!move(circle, [[currentpaths[circle] stringByDeletingLastPathComponent] stringByAppendingPathComponent:temporary]))
			break;
		if (isfree(circle)) // only possible when the name was taken twice, as by "a" and "A"
			[ready addObject:@(circle)];
		circle++;
	}
	if (error)
		*error = moveerror;
	return !moveerror;
}

#pragma mark Undo

// While undoing, this registers the redo.
- (void)registerUndoNamed:(NSString *)name handler:(void (^)(XeeFileOperations *operations))handler
{
	[_undoManager registerUndoWithTarget:self handler:handler];
	[_undoManager setActionName:name];
}

- (void)reportError:(NSError *)error
{
	NSString *title = [_undoManager isRedoing] ?
						  NSLocalizedString(@"Couldn't redo", @"Title of the redo failure dialog") :
						  NSLocalizedString(@"Couldn't undo", @"Title of the undo failure dialog");
	NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:title forKey:NSLocalizedDescriptionKey];
	info[NSLocalizedRecoverySuggestionErrorKey] = [error localizedDescription];
	info[NSUnderlyingErrorKey] = error;
	[_delegate fileOperations:self didFailWithError:[NSError errorWithDomain:[error domain] ?: NSCocoaErrorDomain
																		code:[error code]
																	userInfo:info]];
}

@end
