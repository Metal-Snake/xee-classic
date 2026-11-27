#import "XeeDrawer.h"

static NSNotificationName const XeeDrawerWillOpenNotification = @"XeeDrawerWillOpenNotification";
static NSNotificationName const XeeDrawerDidCloseNotification = @"XeeDrawerDidCloseNotification";

@interface XeeDrawerPanel : NSPanel
@end

@implementation XeeDrawerPanel

// Borderless panels refuse key status by default, but the destination list
// needs keyboard input.
- (BOOL)canBecomeKeyWindow
{
	return YES;
}

- (BOOL)canBecomeMainWindow
{
	return NO;
}

@end

@implementation XeeDrawer
@synthesize parentWindow = _parentWindow;
@synthesize contentView = _contentView;
@synthesize delegate = _delegate;
@synthesize state;
@synthesize leadingOffset;
@synthesize trailingOffset;
@synthesize contentSize;

- (instancetype)init
{
	if (self = [super init]) {
		state = XeeDrawerClosedState;
		leadingOffset = 0;
		trailingOffset = 15;
		contentSize = NSMakeSize(200, 480);
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[panel release];
	[_contentView release];
	[super dealloc];
}

- (void)createPanel
{
	if (panel)
		return;

	panel = [[XeeDrawerPanel alloc] initWithContentRect:NSMakeRect(0, 0, contentSize.width, contentSize.height)
											  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
												backing:NSBackingStoreBuffered
												  defer:YES];
	[panel setReleasedWhenClosed:NO];
	[panel setHidesOnDeactivate:NO];
	[panel setOpaque:NO];
	[panel setBackgroundColor:[NSColor clearColor]];
	[panel setHasShadow:YES];

	NSVisualEffectView *background = [[[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, contentSize.width, contentSize.height)] autorelease];
	[background setMaterial:NSVisualEffectMaterialSidebar];
	[background setBlendingMode:NSVisualEffectBlendingModeBehindWindow];
	[background setState:NSVisualEffectStateFollowsWindowActiveState];
	[background setWantsLayer:YES];
	[[background layer] setCornerRadius:8];
	[[background layer] setMasksToBounds:YES];
	[panel setContentView:background];

	if (_contentView) {
		[_contentView setFrame:[background bounds]];
		[_contentView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
		[background addSubview:_contentView];
	}
}

- (void)setContentView:(NSView *)view
{
	if (view == _contentView)
		return;
	[_contentView removeFromSuperview];
	[_contentView release];
	_contentView = [view retain];

	if (panel && _contentView) {
		NSView *background = [panel contentView];
		[_contentView setFrame:[background bounds]];
		[_contentView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
		[background addSubview:_contentView];
	}
}

- (void)setContentSize:(NSSize)size
{
	contentSize = size;
	if (state == XeeDrawerOpenState)
		[self layoutPanel];
}

- (void)layoutPanel
{
	if (!_parentWindow || !panel)
		return;

	NSRect parentframe = [_parentWindow frame];
	NSRect contentrect = [_parentWindow convertRectToScreen:[_parentWindow contentLayoutRect]];

	CGFloat height = NSHeight(contentrect) - leadingOffset - trailingOffset;
	if (height < 50)
		height = 50;

	NSRect frame = NSMakeRect(NSMaxX(parentframe), NSMinY(contentrect) + trailingOffset, contentSize.width, height);
	[panel setFrame:frame display:YES];
}

- (void)parentWindowDidResize:(NSNotification *)notification
{
	[self layoutPanel];
}

- (void)parentWindowWillClose:(NSNotification *)notification
{
	[self close];
}

- (void)openOnEdge:(NSRectEdge)edge
{
	if (state == XeeDrawerOpenState || !_parentWindow)
		return;

	[self createPanel];

	if ([_delegate respondsToSelector:@selector(drawerWillOpen:)])
		[_delegate drawerWillOpen:[NSNotification notificationWithName:XeeDrawerWillOpenNotification object:self]];

	state = XeeDrawerOpenState;
	[self layoutPanel];
	[_parentWindow addChildWindow:panel ordered:NSWindowAbove];
	[panel orderFront:nil];

	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	[center addObserver:self selector:@selector(parentWindowDidResize:) name:NSWindowDidResizeNotification object:_parentWindow];
	[center addObserver:self selector:@selector(parentWindowWillClose:) name:NSWindowWillCloseNotification object:_parentWindow];
}

- (void)close
{
	if (state == XeeDrawerClosedState)
		return;

	[[NSNotificationCenter defaultCenter] removeObserver:self name:nil object:_parentWindow];

	BOOL waskey = [panel isKeyWindow];
	[_parentWindow removeChildWindow:panel];
	[panel orderOut:nil];
	state = XeeDrawerClosedState;

	if (waskey)
		[_parentWindow makeKeyWindow];

	if ([_delegate respondsToSelector:@selector(drawerDidClose:)])
		[_delegate drawerDidClose:[NSNotification notificationWithName:XeeDrawerDidCloseNotification object:self]];
}

- (IBAction)open:(id)sender
{
	[self openOnEdge:NSMaxXEdge];
}

- (IBAction)close:(id)sender
{
	[self close];
}

- (IBAction)toggle:(id)sender
{
	if (state == XeeDrawerOpenState)
		[self close];
	else
		[self openOnEdge:NSMaxXEdge];
}

@end
