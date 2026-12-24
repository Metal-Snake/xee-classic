#import <Cocoa/Cocoa.h>

#import "XeeFSRef.h"
#import "XeeFileOperations.h"
#import "XeeImageSource.h"

typedef NS_ENUM(int, XeeDrawerMode) {
	XeeNoMode = 0,
	XeeMoveMode = 1,
	XeeCopyMode = 2
};

extern NSString *const XeeFrontImageDidChangeNotification;

@class XeeImage, XeeImageSource, XeeView, XeeDisplayWindow, XeeFullScreenWindow;
@class XeeCollisionPanel, XeeRenamePanel, XeeBatchRenamePanel, XeePasswordPanel, XeeStatusBar,
	XeeDestinationView, XeeThumbnailStrip;
@class XeeMoveTool, XeeCropTool;

@interface XeeController
	: NSObject <XeeImageSourceDelegate, NSToolbarDelegate, NSWindowDelegate, XeeFileOperationsDelegate> {
	XeeImageSource *source;
	XeeImage *currimage;

	CGFloat zoom;
	CGFloat touchrotation, touchrotateleftpoint, touchrotaterightpoint;
	NSInteger window_focus_x, window_focus_y;
	BOOL blocked, awake, autofullscreen, delaysheet;
	XeeDrawerMode drawer_mode;

	XeeMoveTool *movetool;
	XeeCropTool *croptool;

	NSDictionary *toolbaritems;
	NSArray *toolbaridentifiers;
	// Has both what was done to the image, with the controller as target, and what was done to
	// files, with fileoperations as target. Only the latter outlasts a change of the image.
	NSUndoManager *undo;
	XeeFileOperations *fileoperations;
	NSInteger imageedits; // changes of the shown image that have not been undone or saved

	XeeFullScreenWindow *fullscreenwindow;
	NSView *savedsuperview;
	NSRect savedframe;
	BOOL fitafterscreenchange; // just left full screen, the menu bar is about to come back

	NSTimer *slideshowtimer;
	int slideshowcount;

	CGImageRef copiedcgimage;

	NSMutableArray *tasks;

	IBOutlet NSWindow *window;
	IBOutlet XeeView *imageview;
	IBOutlet XeeStatusBar *statusbar;
	XeeThumbnailStrip *thumbnailstrip;           // in the window, nil while it is hidden
	XeeThumbnailStrip *fullscreenthumbnailstrip; // in the full screen window, likewise
	IBOutlet NSView *destinationpane; // the destination list, shown in the inspector pane
	NSSplitViewController *splitcontroller;
	NSSplitViewItem *destinationitem;
	IBOutlet NSSegmentedControl *drawerseg;
	IBOutlet XeeDestinationView *destinationtable;
	IBOutlet NSButton *closebutton;
	IBOutlet XeeCollisionPanel *collisionpanel;
	IBOutlet XeeRenamePanel *renamepanel;
	XeeBatchRenamePanel *batchrenamepanel; // while it is open
	IBOutlet XeePasswordPanel *passwordpanel;
	IBOutlet NSTextField *delayfield;
	IBOutlet NSPanel *delaypanel;
}

- (id)init;

- (void)windowWillClose:(NSNotification *)notification;
- (void)windowDidBecomeMain:(NSNotification *)notification;
- (void)windowDidResignMain:(NSNotification *)notification;
- (void)windowDidMove:(NSNotification *)notification;
- (void)windowDidResize:(NSNotification *)notification;
- (NSUndoManager *)windowWillReturnUndoManager:(NSNotification *)notification;
- (void)setStatusBarHiddenNotification:(NSNotification *)notification;
- (void)refreshImageNotification:(NSNotification *)notification;

- (void)scrollWheel:(NSEvent *)event;
- (void)beginGestureWithEvent:(NSEvent *)event;
- (void)endGestureWithEvent:(NSEvent *)event;
- (void)magnifyWithEvent:(NSEvent *)event;
- (void)rotateWithEvent:(NSEvent *)event;
- (void)swipeWithEvent:(NSEvent *)event;

- (void)xeeImageSource:(XeeImageSource *)msgsource
		imageDidChange:(XeeImage *)image;
- (void)xeeImageSource:(XeeImageSource *)source imageListDidChange:(int)num;
- (void)xeeView:(XeeView *)view imageDidChange:(XeeImage *)image;
- (void)xeeView:(XeeView *)view imageSizeDidChange:(XeeImage *)image;
- (void)xeeView:(XeeView *)view imagePropertiesDidChange:(XeeImage *)image;

- (NSWindow *)window;
- (XeeFullScreenWindow *)fullScreenWindow;
- (XeeImageSource *)imageSource;
- (XeeImage *)image;
- (XeeFSRef *)currentRef;
- (NSString *)currentFilename;
- (NSArray *)currentProperties;
- (BOOL)isFullscreen;
- (CGFloat)zoom;

- (void)setImageSource:(XeeImageSource *)newsource;
- (void)setImage:(XeeImage *)image;
- (void)forgetImageEdits;
- (void)setZoom:(CGFloat)newzoom;
- (void)setFrame:(NSInteger)frame;

@property (nonatomic) CGFloat zoom;
@property (readonly, getter=isFullscreen) BOOL fullscreen;
@property (nonatomic, retain) XeeImage *image;

- (void)updateWindowPosition;
- (void)setImageSize:(NSSize)size;
- (void)setImageSize:(NSSize)size resetFocus:(BOOL)reset;
- (void)setStandardImageSize;
- (void)setResizeBlock:(BOOL)block;
- (void)setResizeBlockFromSender:(id)sender;
- (BOOL)isResizeBlocked;
@property (nonatomic, getter=isResizeBlocked, setter=setResizeBlock:)
	BOOL resizeBlocked;
- (NSSize)maxViewSize;
- (NSSize)minViewSize;
- (CGFloat)backingScale;
- (CGFloat)actualSizeScale;
- (NSSize)viewPixelSizeForZoom:(CGFloat)newzoom;
- (CGFloat)zoomToFitViewSize:(NSSize)size;
- (NSRect)availableScreenSpace;

- (void)displayErrorMessage:(NSString *)title text:(NSString *)text;
- (void)displayPossibleError:(NSError *)error;
- (void)displayAlert:(NSAlert *)alert;

- (void)detachBackgroundTaskWithMessage:(NSString *)message
							   selector:(SEL)selector
								 target:(id)target
								 object:(id)object;
- (void)detachBackgroundTask:(NSDictionary *)task;

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
		itemForItemIdentifier:(NSString *)identifier
	willBeInsertedIntoToolbar:(BOOL)flag;
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar;
- (void)setupToolbarItems;
- (NSArray *)makeToolbarItems;

- (BOOL)validateMenuItem:(NSMenuItem *)item;
- (BOOL)validateAction:(SEL)action;

- (void)updateStatusBar;
- (void)setStatusBarHidden:(BOOL)hidden;
- (BOOL)isStatusBarHidden;
@property (getter=isStatusBarHidden) BOOL statusBarHidden;
- (IBAction)toggleStatusBar:(id)sender;

- (void)setThumbnailStripShown:(BOOL)shown;
- (void)setFullScreenThumbnailStripShown:(BOOL)shown;
- (BOOL)isThumbnailStripShown; // in full screen, whether it is shown there
- (IBAction)toggleThumbnails:(id)sender;

- (void)setDrawerEnableState;

- (IBAction)fullScreen:(id)sender;
- (void)autoFullScreen;

- (IBAction)confirm:(id)sender;
- (IBAction)cancel:(id)sender;

@end

@interface XeeFullScreenWindow : NSWindow

- (BOOL)canBecomeKeyWindow;

@end
