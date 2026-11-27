#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, XeeDrawerState) {
	XeeDrawerClosedState = 0,
	XeeDrawerOpenState = 1,
};

@class XeeDrawer;

@protocol XeeDrawerDelegate <NSObject>
@optional
- (void)drawerWillOpen:(NSNotification *)notification;
- (void)drawerDidClose:(NSNotification *)notification;
@end

// Replacement for the deprecated NSDrawer: shows its content view in a child
// panel attached to the right edge of the parent window. Only the parts of
// the NSDrawer API that Xee uses are provided.
@interface XeeDrawer : NSObject {
	NSPanel *panel;
	XeeDrawerState state;
	CGFloat leadingOffset, trailingOffset;
	NSSize contentSize;
}

@property (nonatomic, assign) IBOutlet NSWindow *parentWindow;
@property (nonatomic, retain) IBOutlet NSView *contentView;
@property (nonatomic, assign) IBOutlet id<XeeDrawerDelegate> delegate;

@property (nonatomic, readonly) XeeDrawerState state;
@property (nonatomic) CGFloat leadingOffset;
@property (nonatomic) CGFloat trailingOffset;
@property (nonatomic) NSSize contentSize;

- (void)openOnEdge:(NSRectEdge)edge; // only NSMaxXEdge is supported
- (void)close;
- (IBAction)open:(id)sender;
- (IBAction)close:(id)sender;
- (IBAction)toggle:(id)sender;

@end
