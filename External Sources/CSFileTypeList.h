#import <Cocoa/Cocoa.h>

@class CSFileTypeListSource;

// The list of document types in the Formats settings, in groups the user can fold
// (common, modern, camera raw, ...; the XeeFormatGroup key of each document type in
// Info.plist). A ticked type is one that macOS opens with this app; ticking or unticking
// one asks macOS to change that, which it confirms with the user, once per type. A
// group's tick shows whether all, some or none of its types open with this app, and
// ticks or unticks all of them.
@interface CSFileTypeList : NSOutlineView {
	CSFileTypeListSource *listSource;
}

- (instancetype)initWithCoder:(NSCoder *)coder;
- (instancetype)initWithFrame:(NSRect)frame;

// The search field above the list: shows the formats whose name, extensions or type
// contain its text, and whole groups whose name does.
- (IBAction)filterChanged:(id)sender;

// Both act on the formats shown, all of them when nothing is searched for.
- (IBAction)selectAll:(id)sender;
- (IBAction)deselectAll:(id)sender;
// JPEG, PNG, GIF, TIFF, HEIC and WebP.
- (IBAction)selectCommonTypes:(id)sender;

@end

/*
	Columns:
	enabled (checkbox)
	description (string; the outline column)
	extensions (string)
*/

@interface CSFileTypeListSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
	NSArray *groups; // {group, description, children: [{type, description, extensions}]}
	NSOutlineView *outlineView; // not retained: the view owns this source
	NSMutableArray *pendingChanges; // {app, type} waiting for their turn
	BOOL changing; // a change is waiting for the user's answer
	NSButtonCell *groupCheckboxCell; // with the mixed state, for the group rows
	NSString *filterText; // what the search field holds, or nil
	NSDictionary *shownChildren; // group key -> the types that match filterText
}

- (instancetype)initWithOutlineView:(NSOutlineView *)view;
// The groups in the order of their first type in Info.plist, each with its types.
@property (readonly) NSArray<NSDictionary<NSString *, id> *> *groups;
@property (readonly) NSArray<NSString *> *allTypes;

// What the list shows: the groups with a type that matches the text, each with those
// types (all of them if the group's name matches). While searching, all shown groups
// are open; afterwards they are open or folded as the user left them. nil or an empty
// text shows everything.
@property (copy, nullable) NSString *filterText;
@property (readonly) NSArray<NSDictionary<NSString *, id> *> *shownGroups;
@property (readonly) NSArray<NSString *> *shownTypes;
- (NSArray<NSDictionary<NSString *, id> *> *)shownChildrenOfGroup:(NSDictionary<NSString *, id> *)group;

// Opens the groups, except those the user folded last time.
- (void)restoreExpandedGroups;

- (void)claimTypes:(NSArray<NSString *> *)types;
- (void)surrenderTypes:(NSArray<NSString *> *)types;

@end
