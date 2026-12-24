#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, XeeSortOrder) {
	XeeDefaultSortOrder = 0,
	XeeNameSortOrder = 1,
	XeeDateSortOrder = 2,
	XeeSizeSortOrder = 3,
	XeeKindSortOrder = 4
};

typedef NS_ENUM(uint32_t, XeeChange) {
	XeeAdditionChange = 0x0001,
	XeeDeletionChange = 0x0002,
	XeeSortingChange = 0x0004
};

extern NSString *XeeErrorDomain;

#define XeeFileExistsError 1
#define XeeRenameError 2
#define XeeDeleteError 3
#define XeeCopyError 4
#define XeeMoveError 5
#define XeeNotSupportedError 6

@class XeeListEntry, XeeImage, XeeFileOperations;
@protocol XeeImageSourceDelegate;

@interface XeeImageSource : NSObject {
	id<XeeImageSourceDelegate> delegate;
	NSImage *icon;

	XeeSortOrder sortorder;
	BOOL sortreversed;

	BOOL actionsblocked;
	BOOL pendingimagechange, pendinglistchange;
	XeeImage *pendingimage;

	struct rand_entry {
		NSInteger next, prev;
	} * rand_ordering;
	NSInteger rand_size;

	XeeFileOperations *fileoperations;
}

- (instancetype)init;

- (void)start;
- (void)stop;

@property (assign) id<XeeImageSourceDelegate> delegate;
@property (retain) NSImage *icon;
// Carries out what the user does to the files. The window sets its own, so that it can be undone.
@property (nonatomic, retain) XeeFileOperations *fileOperations;

- (NSInteger)numberOfImages;
- (NSInteger)indexOfCurrentImage;
// One image of the list, for making its thumbnail. Nil for a source without a list.
- (XeeListEntry *)entryAtIndex:(NSInteger)index;
- (NSString *)windowTitle;
- (NSString *)windowRepresentedFilename;
- (NSString *)descriptiveNameOfCurrentImage;
- (NSString *)filenameOfCurrentImage;
- (uint64_t)sizeOfCurrentImage;
- (NSDate *)dateOfCurrentImage;
- (BOOL)isCurrentImageRemote;
- (BOOL)isCurrentImageAtPath:(NSString *)path;

- (BOOL)canBrowse;
- (BOOL)canSort;
- (BOOL)canRenameCurrentImage;
- (BOOL)canDeleteCurrentImage;
- (BOOL)canCopyCurrentImage;
- (BOOL)canMoveCurrentImage;
- (BOOL)canOpenCurrentImage;
- (BOOL)canSaveCurrentImage;

@property (nonatomic) XeeSortOrder sortOrder;
@property (nonatomic) BOOL sortReversed; // turns whichever order is chosen around

- (void)setActionsBlocked:(BOOL)blocked;

- (void)pickImageAtIndex:(NSInteger)index next:(NSInteger)next;

- (void)pickImageAtIndex:(NSInteger)index;
- (void)skip:(NSInteger)offset;
// Shows the image of a file that has just come back, if it belongs to this source.
- (void)showRestoredFile:(NSString *)path;
- (void)pickFirstImage;
- (void)pickLastImage;
- (void)pickNextImageAtRandom;
- (void)pickPreviousImageAtRandom;
- (void)pickCurrentImage;

- (NSError *)renameCurrentImageTo:(NSString *)newname;
- (NSError *)deleteCurrentImage;
- (NSError *)copyCurrentImageTo:(NSString *)destination NS_RETURNS_NOT_RETAINED;
- (NSError *)moveCurrentImageTo:(NSString *)destination;
- (NSError *)openCurrentImageInApp:(NSString *)app;

// The files of all images in the order shown, if they can be renamed; otherwise nil.
- (NSArray<NSString *> *)pathsOfRenamableImages;

- (void)beginSavingImage:(XeeImage *)image;
- (void)endSavingImage:(XeeImage *)image;

- (void)updateRandomList;
- (void)triggerImageChangeAction:(XeeImage *)image;
- (void)triggerImageListChangeAction;
- (NSString *)demandPassword;

@end

@protocol XeeImageSourceDelegate <NSObject>

- (void)xeeImageSource:(XeeImageSource *)source
	imageListDidChange:(NSInteger)num;
- (void)xeeImageSource:(XeeImageSource *)source
		imageDidChange:(XeeImage *)newimage;
- (NSString *)xeeImageSourceDemandsPassword:(XeeImageSource *)source;

@end
