#import <Cocoa/Cocoa.h>

#import "KFTypeSelectTableView.h"

@class XeeController;

@interface XeeDestinationView
	: KFTypeSelectTableView <NSTableViewDataSource, NSTableViewDelegate> {
	NSMutableArray *destinations;
	NSInteger droprow, dropnum;
	BOOL movemode, surpressshortcut;

	IBOutlet XeeController *controller;
}

- (void)awakeFromNib;

- (void)drawRow:(NSInteger)row clipRect:(NSRect)clipRect;

- (void)keyDown:(NSEvent *)event;
- (NSMenu *)menuForEvent:(NSEvent *)event;
- (void)mouseDown:(NSEvent *)event;

- (NSInteger)rowForDropPoint:(NSPoint)point;
- (void)setDropRow:(NSInteger)row num:(NSInteger)num;
- (void)setDropRow:(NSInteger)row;

- (void)updateData:(id)notification;

- (IBAction)switchMode:(id)sender;
- (IBAction)openInXee:(id)sender;
- (IBAction)openInFinder:(id)sender;
- (IBAction)removeFromList:(id)sender;

- (NSInteger)indexForRow:(NSInteger)row;
- (NSString *)pathForRow:(NSInteger)row;
- (NSString *)shortcutForRow:(NSInteger)row;

+ (void)updateTables;
+ (void)suggestInsertion:(NSString *)directory;
+ (void)addDestinations:(NSArray<NSString *> *)directories
				  index:(NSInteger)index;
+ (void)addDestinations:(NSArray<NSString *> *)directories
			  bookmarks:(NSDictionary<NSString *, NSData *> *)bookmarks
				  index:(NSInteger)index;
+ (NSDictionary *)destinationWithPath:(NSString *)directory bookmark:(NSData *)bookmark;
+ (NSInteger)findDestination:(NSString *)directory;
// Destinations follow their folders when these are renamed or moved.
+ (void)refreshDestinations;
+ (BOOL)refreshDestinationAtIndex:(NSInteger)index;
+ (NSString *)pathOfBookmark:(NSData *)bookmark;
+ (void)loadArray;
+ (void)saveArray;
+ (NSMutableArray<NSDictionary *> *)defaultArray;

@end
