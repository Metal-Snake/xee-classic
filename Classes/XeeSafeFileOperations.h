#import <Foundation/Foundation.h>

// File operations that never lose the old contents of a file when something goes wrong.

// Whether two paths lead to the same file, also through symbolic links, hard links or
// spellings that differ only in upper and lower case. NO when one of them does not exist.
extern BOOL XeeIsSameFile(NSString *path, NSString *otherpath);

// Copies or moves a file, replacing a file that already is at the destination. That one
// stays untouched until the new file is complete. Refuses to replace a file by itself.
extern BOOL XeeCopyFileReplacing(NSString *source, NSString *destination, NSError **error);
extern BOOL XeeMoveFileReplacing(NSString *source, NSString *destination, NSError **error);

// Writes data to a file. An existing file keeps its identity, permissions, tags and
// creation date; when writing fails, its old contents are put back.
extern BOOL XeeWriteDataSafely(NSData *data, NSString *path, NSError **error);
