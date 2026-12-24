#import <Foundation/Foundation.h>

@class XeeFileOperations;

// The same for names (or paths) that are the same on most Mac volumes, where upper and lower
// case and the way of writing accents make no difference.
extern NSString *XeeNameKey(NSString *name);

@protocol XeeFileOperationsDelegate <NSObject>
// Undo or redo brought a file back to this path.
- (void)fileOperations:(XeeFileOperations *)operations didRestoreFile:(NSString *)path;
// Undo or redo failed; nothing was overwritten.
- (void)fileOperations:(XeeFileOperations *)operations didFailWithError:(NSError *)error;
@end

// Trashes, moves, renames and copies files so that it can be undone and redone. Undo never
// overwrites a file; it fails when its place has been taken in the meantime.
//
// Based on the file operations by Kahlil (https://github.com/kahlil88mph/xee).
@interface XeeFileOperations : NSObject

// Neither is retained; both may be nil.
@property (nonatomic, assign) NSUndoManager *undoManager;
@property (nonatomic, assign) id<XeeFileOperationsDelegate> delegate;

- (BOOL)trashFile:(NSString *)path error:(NSError **)error;

// Fails when there is another file with the new name.
- (BOOL)renameFile:(NSString *)path to:(NSString *)newpath error:(NSError **)error;

// Renames many files as one step for undo. They may take each other's names. Fails when there
// is any other file with one of the new names; the files then get their old names back.
- (BOOL)renameFiles:(NSArray<NSString *> *)paths to:(NSArray<NSString *> *)newpaths error:(NSError **)error;

// A file at the destination goes to the Trash and comes back with undo. On volumes without
// a Trash it is replaced for good.
- (BOOL)moveFile:(NSString *)path to:(NSString *)destination error:(NSError **)error;
- (BOOL)copyFile:(NSString *)path to:(NSString *)destination error:(NSError **)error;

// Returns where the file is in the Trash. Replaced by the tests.
- (NSURL *)moveToTrash:(NSString *)path error:(NSError **)error;

@end
