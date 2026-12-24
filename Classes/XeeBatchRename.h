#import <Cocoa/Cocoa.h>

// Makes new names for many files from one pattern: # becomes a number, padded with zeros to
// the length of the run (### gives 001), and * the old name. The extension stays.
//
// All names are filenames as on the disk, with a colon for a slash shown to the user; only
// the pattern is what the user typed.
//
// Based on the batch renaming by Kahlil (https://github.com/kahlil88mph/xee).
@interface XeeBatchRename : NSObject

+ (NSString *)defaultPatternForFolder:(NSString *)folder count:(NSUInteger)count;
+ (NSArray<NSString *> *)newNamesForNames:(NSArray<NSString *> *)names pattern:(NSString *)pattern start:(NSInteger)start;

// Why the files can't get these names, or nil. The other files of the folder are given by
// their XeeNameKey().
+ (NSString *)problemWithNewNames:(NSArray<NSString *> *)newnames otherFiles:(NSSet<NSString *> *)otherkeys;

@end

// The sheet that asks for the pattern and shows what comes out of it.
@interface XeeBatchRenamePanel : NSObject <NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate>

// The files must be in the same folder.
- (instancetype)initWithPaths:(NSArray<NSString *> *)paths;

// Calls the handler with the new paths, or with nil if the user cancelled.
- (void)beginSheetForWindow:(NSWindow *)window completionHandler:(void (^)(NSArray<NSString *> *newpaths))handler;

// For the tests
@property (readonly) NSTextField *patternField, *startField;
@property (readonly) NSString *problem;
- (void)updateNames;
- (void)rename:(id)sender;
- (void)cancel:(id)sender;

@end
