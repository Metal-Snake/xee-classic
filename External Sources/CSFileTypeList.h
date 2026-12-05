#import <Cocoa/Cocoa.h>

@class CSFileTypeListSource;

// The list of document types in the Formats settings. A ticked type is one that macOS
// opens with this app; ticking or unticking one asks macOS to change that, which it
// confirms with the user, once per type.
@interface CSFileTypeList : NSTableView {
	CSFileTypeListSource *listSource;
}

- (instancetype)initWithCoder:(NSCoder *)coder;
- (instancetype)initWithFrame:(NSRect)frame;

- (IBAction)selectAll:(id)sender;
- (IBAction)deselectAll:(id)sender;
// JPEG, PNG, GIF, TIFF, HEIC and WebP.
- (IBAction)selectCommonTypes:(id)sender;

@end

/*
	Columns:
	enabled (checkbox)
	description (string)
	extensions (string)
	[type] (string)
*/

@interface CSFileTypeListSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
	NSArray *filetypes;
	NSTableView *tableView; // not retained: the table owns this source
	NSMutableArray *pendingChanges; // {app, type} waiting for their turn
	BOOL changing; // a change is waiting for the user's answer
}

- (instancetype)initWithTableView:(NSTableView *)table;
@property (readonly, copy) NSArray<NSDictionary<NSString *, id> *> *readFileTypes;
@property (readonly) NSArray<NSString *> *allTypes;

- (void)claimTypes:(NSArray<NSString *> *)types;
- (void)surrenderTypes:(NSArray<NSString *> *)types;

@end
