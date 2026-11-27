#import "XeeView.h"
#import "XeeImage.h"
#import "XeeController.h"
#import "XeeTool.h"
#import "XeeGraphicsStuff.h"
#import "CSKeyboardShortcuts.h"
#import "XeePrefKeys.h"

#import "XeeRenderer.h"

#include <Carbon/Carbon.h>
#include <ApplicationServices/ApplicationServices.h>

static id<MTLTexture> XeeResizeHandleTexture(void);

@implementation XeeView
@synthesize delegate;
@synthesize image;
@synthesize tool;

- (id)initWithFrame:(NSRect)frameRect
{
	if (self = [super initWithFrame:frameRect]) {
		image = nil;
		tool = nil;

		drawresize = NO;
		lowquality = NO;
		inside = NO;
		clicking = NO;

		scrolltimer = nil;
		renderscheduled = NO;
		up = down = left = right = NO;

		delegate = nil;

		commandqueue = [[XeeRenderer sharedDevice] newCommandQueue];

		// Layer-backed view; frames are rendered by -renderFrame
		[self setWantsLayer:YES];
		[self setLayerContentsRedrawPolicy:NSViewLayerContentsRedrawDuringViewResize];
		[self updateDrawableSize];

		[self registerForDraggedTypes:[NSArray arrayWithObject:NSPasteboardTypeFileURL]];
	}
	return self;
}

- (void)dealloc
{
	[commandqueue release];

	[tool release];

	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(renderScheduledFrame) object:nil];

	[image setAnimating:NO];
	[image setDelegate:nil];
	[image release];
	[scrolltimer release];

	[super dealloc];
}

- (CALayer *)makeBackingLayer
{
	CAMetalLayer *layer = [CAMetalLayer layer];
	layer.device = [XeeRenderer sharedDevice];
	layer.pixelFormat = XeeRendererTexturePixelFormat;
	layer.framebufferOnly = YES;
	layer.opaque = YES;
	// Present in sync with Core Animation so live resizing does not flicker.
	layer.presentsWithTransaction = YES;

	CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	layer.colorspace = srgb;
	CGColorSpaceRelease(srgb);

	return layer;
}

// A CAMetalLayer never asks its view to draw, so redraws requested with
// setNeedsDisplay: are scheduled here instead. Several requests in one run
// loop pass are combined into a single frame; the common modes keep the view
// updating while the mouse is dragged or a menu is open.
- (void)setNeedsDisplay:(BOOL)flag
{
	[super setNeedsDisplay:flag];
	if (flag && !renderscheduled) {
		renderscheduled = YES;
		[self performSelector:@selector(renderScheduledFrame)
				   withObject:nil
				   afterDelay:0
					  inModes:@[ NSRunLoopCommonModes ]];
	}
}

- (void)renderScheduledFrame
{
	renderscheduled = NO;
	[self renderFrame];
}

- (void)awakeFromNib
{
	[[self window] setAcceptsMouseMovedEvents:YES];
}

- (BOOL)acceptsFirstResponder
{
	return YES;
}

- (BOOL)isOpaque
{
	return YES;
}

- (BOOL)isFlipped
{
	return YES;
}

- (void)setFrameSize:(NSSize)newsize
{
	[super setFrameSize:newsize];
	[self updateDrawableSize];
	if ([self inLiveResize])
		[self renderFrame]; // keep up with the window instead of waiting a run loop pass
}

- (void)viewDidChangeBackingProperties
{
	[super viewDidChangeBackingProperties];
	[self updateDrawableSize];
}

- (void)viewDidMoveToWindow
{
	[super viewDidMoveToWindow];
	[self updateDrawableSize];
}

// Recomputes the size in pixels after the view was resized or moved to a
// screen with a different resolution, keeping the same part of the image
// in the centre.
- (void)updateDrawableSize
{
	NSPoint focus = [self focus];

	NSRect bounds = [self convertRectToBacking:[self bounds]];
	width = bounds.size.width;
	height = bounds.size.height;

	CAMetalLayer *layer = (CAMetalLayer *)[self layer];
	if ([layer isKindOfClass:[CAMetalLayer class]]) {
		CGFloat scale = [[self window] backingScaleFactor];
		if (scale > 0)
			layer.contentsScale = scale;
		if (width > 0 && height > 0)
			layer.drawableSize = CGSizeMake(width, height);
	}

	[self setFocus:focus];
	[self setNeedsDisplay:YES];
}

- (void)renderFrame
{
	CAMetalLayer *layer = (CAMetalLayer *)[self layer];
	if (![layer isKindOfClass:[CAMetalLayer class]] || width <= 0 || height <= 0 || !commandqueue)
		return;

	id<CAMetalDrawable> drawable = [layer nextDrawable];
	if (!drawable)
		return;

	NSString *key;
	if ([[self window] isKindOfClass:[XeeFullScreenWindow class]])
		key = XeeFullScreenBackgroundKey;
	else
		key = XeeWindowBackgroundKey;
	NSColor *backgroundcolour = XeeColorFromDefaults(key);
	XeeRenderColor clear = XeeRenderColorFromNSColor(backgroundcolour ? backgroundcolour : [NSColor grayColor], 1);

	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = drawable.texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(clear.red, clear.green, clear.blue, 1);

	id<MTLCommandBuffer> commandbuffer = [commandqueue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commandbuffer renderCommandEncoderWithDescriptor:pass];
	XeeRenderer *renderer = [[XeeRenderer alloc] initWithEncoder:encoder viewportSize:NSMakeSize(width, height)];

	NSRect imgrect = [self imageRect];
	NSRect visible = NSIntersectionRect(imgrect, NSMakeRect(0, 0, width, height));

	if (image)
		[image drawInRect:imgrect bounds:visible lowQuality:lowquality renderer:renderer];

	[tool drawWithRenderer:renderer];

	if (drawresize)
		[self drawResizeHandleWithRenderer:renderer];

	[renderer release];
	[encoder endEncoding];

	[commandbuffer commit];
	[commandbuffer waitUntilScheduled];
	[drawable present];
}

- (void)drawResizeHandleWithRenderer:(XeeRenderer *)renderer
{
	[renderer drawTexture:XeeResizeHandleTexture()
				   inRect:NSMakeRect(width - 16, height - 16, 16, 16)
	  linearMagnification:NO];
}

- (void)keyDown:(NSEvent *)event
{
	CSAction *action = [[CSKeyboardShortcuts defaultShortcuts] actionForEvent:event ignoringModifiers:CSShift];
	if (action) {
		NSString *identifier = [action identifier];
		if ([identifier isEqual:@"scrollUp"])
			up = YES;
		else if ([identifier isEqual:@"scrollDown"])
			down = YES;
		else if ([identifier isEqual:@"scrollLeft"])
			left = YES;
		else if ([identifier isEqual:@"scrollRight"])
			right = YES;
		else
			[super keyDown:event];
	} else
		[super keyDown:event];

	if (up || down || left || right)
		[self startScrolling];
}

- (void)keyUp:(NSEvent *)event
{
	CSAction *action = [[CSKeyboardShortcuts defaultShortcuts] actionForEvent:event ignoringModifiers:CSShift];
	if (action) {
		NSString *identifier = [action identifier];
		if ([identifier isEqual:@"scrollUp"])
			up = NO;
		else if ([identifier isEqual:@"scrollDown"])
			down = NO;
		else if ([identifier isEqual:@"scrollLeft"])
			left = NO;
		else if ([identifier isEqual:@"scrollRight"])
			right = NO;
		else
			[super keyUp:event];
	} else
		[super keyUp:event];

	if (!up && !down && !left && !right)
		[self stopScrolling];
}

// The view works in drawable pixels, but events arrive in points; on a
// Retina screen there are two pixels per point.
- (CGFloat)pixelsPerPoint
{
	CGFloat pointwidth = [self bounds].size.width;
	return pointwidth > 0 && width > 0 ? width / pointwidth : 1;
}

- (NSPoint)pixelPositionForWindowPoint:(NSPoint)windowpoint
{
	NSPoint point = [self convertPoint:windowpoint fromView:nil];
	CGFloat scale = [self pixelsPerPoint];
	return NSMakePoint(point.x * scale, point.y * scale);
}

// Movement since the previous mouse event, from the positions themselves so
// the image follows the pointer exactly.
- (NSPoint)pixelDeltaToPosition:(NSPoint)pos
{
	NSPoint delta = NSMakePoint(pos.x - lastmouseposition.x, pos.y - lastmouseposition.y);
	lastmouseposition = pos;
	return delta;
}

- (void)mouseDown:(NSEvent *)event
{
	NSPoint pos = [self pixelPositionForWindowPoint:[event locationInWindow]];

	clicking = YES;
	lowquality = YES;
	lastmouseposition = pos;

	if ([event clickCount] == 2)
		[tool mouseDoubleClickedAt:pos];
	else
		[tool mouseDownAt:pos];
	[self updateCursorForMousePosition:pos];
}

- (void)mouseUp:(NSEvent *)event
{
	NSPoint pos = [self pixelPositionForWindowPoint:[event locationInWindow]];

	clicking = NO;
	lowquality = NO;

	[tool mouseUpAt:pos];
	[self updateCursorForMousePosition:pos];

	[self invalidate];
}

- (void)mouseMoved:(NSEvent *)event
{
	NSPoint pos = [self pixelPositionForWindowPoint:[event locationInWindow]];

	[tool mouseMovedTo:pos relative:[self pixelDeltaToPosition:pos]];
	[self updateCursorForMousePosition:pos];

	if (hidecursor) {
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideCursor) object:nil];
		[self performSelector:@selector(hideCursor) withObject:nil afterDelay:2];
	}
}

- (void)mouseDragged:(NSEvent *)event
{
	NSPoint pos = [self pixelPositionForWindowPoint:[event locationInWindow]];

	[tool mouseDraggedTo:pos relative:[self pixelDeltaToPosition:pos]];
	[self updateCursorForMousePosition:pos];
}

- (void)scrollWheel:(NSEvent *)event
{
	if ([[NSUserDefaults standardUserDefaults] integerForKey:XeeScrollWheelFunctionKey] == 1) {
		CGFloat dx, dy;
		if (IsSmoothScrollEvent(event)) {
			dx = [event scrollingDeltaX];
			dy = [event scrollingDeltaY];
		} else {
			dx = [event deltaX] * 24;
			dy = [event deltaY] * 24;
		}
		dx *= [self pixelsPerPoint];
		dy *= [self pixelsPerPoint];

		//NSLog(@"scrollwheel: scrollEvent is %i, %f dx, %f dy, %f dx, %f dy", scrollEvent, dx, dy);

		int old_x = x, old_y = y;
		x -= dx;
		y -= dy;
		[self clampCoords];
		if (x != old_x || y != old_y)
			[self invalidateImageAndTool];
	}
}

- (void)xeeImageLoadingProgress:(XeeImage *)msgimage
{
	[self setNeedsDisplay:YES];
}

- (void)xeeImageDidChange:(XeeImage *)msgimage;
{
	[self invalidate];
	[delegate xeeView:self imageDidChange:msgimage];
}

- (void)xeeImageSizeDidChange:(XeeImage *)msgimage;
{
	// cancel tool
	[delegate xeeView:self imageSizeDidChange:msgimage];
}

- (void)xeeImagePropertiesDidChange:(XeeImage *)msgimage;
{
	[delegate xeeView:self imagePropertiesDidChange:msgimage];
}

- (void)invalidate
{
	[self setNeedsDisplay:YES];
}

- (void)invalidateTool
{
	NSPoint position = [self pixelPositionForWindowPoint:[[self window] mouseLocationOutsideOfEventStream]];
	if (clicking)
		[tool mouseDraggedTo:position relative:NSMakePoint(0, 0)];
	else
		[tool mouseMovedTo:position relative:NSMakePoint(0, 0)];

	[self updateCursorForMousePosition:position];
}

- (void)invalidateImageAndTool
{
	[self invalidate];
	[self invalidateTool];
}

- (void)updateCursorForMousePosition:(NSPoint)pos
{
	BOOL wasinside = inside;

	if (clicking) {
		inside = YES;
	} else if (drawresize) {
		CGFloat handlesize = 15 * [self pixelsPerPoint];
		NSRect rect1 = NSMakeRect(0, 0, width - handlesize, height);
		NSRect rect2 = NSMakeRect(0, 0, width, height - handlesize);

		inside = NSPointInRect(pos, rect1) || NSPointInRect(pos, rect2);
	} else {
		inside = NSPointInRect(pos, NSMakeRect(0, 0, width, height));
	}

	if (inside)
		[[tool cursor] set];
	else if (wasinside)
		[[NSCursor arrowCursor] set];
}

- (void)startScrolling
{
	if (!scrolltimer) {
		prevtime = XeeGetTime();
		scrolltimer = [[NSTimer scheduledTimerWithTimeInterval:1.0 / 60.0 target:self selector:@selector(scroll:) userInfo:nil repeats:YES] retain];

		lowquality = YES;
	}
}

- (void)stopScrolling
{
	if (scrolltimer) {
		[scrolltimer invalidate];
		[scrolltimer release];
		scrolltimer = nil;
		renderscheduled = NO;

		lowquality = NO;
		[self invalidate];
	}
}

- (void)scroll:(NSTimer *)timer
{
	double time = XeeGetTime();
	double dt = time - prevtime;
	prevtime = time;

	double mult = 1.0;

	if (GetCurrentKeyModifiers() & shiftKey)
		mult = 3.0;

	int delta = 1500.0 * mult * dt;

	int old_x = x, old_y = y;

	if (left)
		x -= delta;
	if (right)
		x += delta;
	if (up)
		y -= delta;
	if (down)
		y += delta;

	[self clampCoords];
	if (x != old_x || y != old_y)
		[self invalidateImageAndTool];
}

- (NSPoint)focus
{
	NSPoint focus;

	if (imgwidth < width)
		focus.x = width / 2;
	else
		focus.x = x + width / 2;

	if (imgheight < height)
		focus.y = height / 2;
	else
		focus.y = y + height / 2;

	return focus;
}

- (void)setFocus:(NSPoint)focus
{
	int old_x = x, old_y = y;

	x = focus.x - width / 2;
	y = focus.y - height / 2;
	[self clampCoords];

	if (x != old_x || y != old_y)
		[self invalidateImageAndTool];
}

- (void)clampCoords
{
	if (x > imgwidth - width)
		x = imgwidth - width;
	if (y > imgheight - height)
		y = imgheight - height;
	if (x < 0)
		x = 0;
	if (y < 0)
		y = 0;
}

- (NSRect)imageRect
{
	NSRect returnValue = NSZeroRect;
	if (image) {
		int draw_x, draw_y;
		if (imgwidth < width)
			draw_x = (width - imgwidth) / 2;
		else
			draw_x = -x;

		if (imgheight < height)
			draw_y = (height - imgheight) / 2;
		else
			draw_y = -y;

		returnValue = NSMakeRect(draw_x, draw_y, imgwidth, imgheight);
	}
	return returnValue;
}

- (XeeMatrix)imageToViewTransformMatrix
{
	return XeeTransformRectToRectMatrix(NSMakeRect(0, 0, [image width], [image height]), [self imageRect]);
}

- (XeeMatrix)viewToImageTransformMatrix
{
	return XeeTransformRectToRectMatrix([self imageRect], NSMakeRect(0, 0, [image width], [image height]));
}

- (void)setImage:(XeeImage *)img
{
	[image setAnimating:NO];
	[image setDelegate:nil];

	// cancel tool

	if (image != img) {
		[image release];
		image = [img retain];
	}

	[image setDelegate:self];
	[image setAnimatingDefault];

	[self invalidate];
}

- (void)setTool:(XeeTool *)newtool
{
	if (newtool == tool)
		return;
	XeeTool *oldtool = tool;

	tool = [newtool retain];

	[oldtool end];
	[oldtool release];

	[newtool begin];

	[self invalidateImageAndTool];
}

- (void)setImageSize:(NSSize)size
{
	NSPoint focus = [self focus];

	int oldwidth = imgwidth;
	int oldheight = imgheight;

	imgwidth = size.width;
	imgheight = size.height;

	focus.x *= (CGFloat)imgwidth / (CGFloat)oldwidth;
	focus.y *= (CGFloat)imgheight / (CGFloat)oldheight;

	[self setFocus:focus];

	[self invalidate];
	[self performSelector:@selector(invalidateTool) withObject:nil afterDelay:0];
}

- (void)setDrawResizeCorner:(BOOL)draw
{
	drawresize = draw;
}

- (void)setCursorShouldHide:(BOOL)shouldhide
{
	[NSCursor setHiddenUntilMouseMoves:shouldhide];
	hidecursor = shouldhide;
	if (!hidecursor)
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideCursor) object:nil];
}

- (void)hideCursor
{
	[NSCursor setHiddenUntilMouseMoves:YES];
}

/*-(NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
	return NSDragOperationGeneric;
}

-(BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
	NSPasteboard *pboard=[sender draggingPasteboard];
	NSArray *files=XeeFilePathsFromPasteboard(pboard);

	[controller loadImage:[files objectAtIndex:0]];

    return YES;
}*/

@end

@implementation NSObject (XeeViewDelegate)

- (void)xeeView:(XeeView *)view imageDidChange:(XeeImage *)image
{
}
- (void)xeeView:(XeeView *)view imageSizeDidChange:(XeeImage *)image
{
}
- (void)xeeView:(XeeView *)view imagePropertiesDidChange:(XeeImage *)image
{
}

@end

#define C0 0x00000000
#define C1 0x25000000
#define C2 0x8a222222
#define C3 0x8bd5d5d5

static const uint32_t resize_data[256] =
	{
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C3, C0,
		C0, C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C3, C0, C0,
		C0, C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C3, C0, C1, C0,
		C0, C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C3, C0, C1, C2, C0,
		C0, C0, C0, C0, C1, C2, C3, C0, C1, C2, C3, C0, C1, C2, C3, C0,
		C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0, C0,
};

// The resize handle as a premultiplied BGRA texture, created on first use.
static id<MTLTexture> XeeResizeHandleTexture(void)
{
	static id<MTLTexture> texture = nil;
	if (!texture) {
		texture = [[XeeRenderer textureWithWidth:16 height:16] retain]; // kept for the lifetime of the app
		uint32_t premultiplied[256];
		for (int i = 0; i < 256; i++) {
			// resize_data holds straight ARGB words, i.e. BGRA bytes in memory
			uint32_t pixel = resize_data[i];
			uint32_t alpha = pixel >> 24;
			uint32_t red = ((pixel >> 16) & 0xff) * alpha / 255;
			uint32_t green = ((pixel >> 8) & 0xff) * alpha / 255;
			uint32_t blue = (pixel & 0xff) * alpha / 255;
			premultiplied[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;
		}
		[texture replaceRegion:MTLRegionMake2D(0, 0, 16, 16) mipmapLevel:0 withBytes:premultiplied bytesPerRow:16 * 4];
	}
	return texture;
}
