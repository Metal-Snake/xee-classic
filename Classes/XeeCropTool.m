#include <tgmath.h>
#import "XeeCropTool.h"
#import "XeeView.h"
#import "XeeImage.h"
#import "XeeGraphicsStuff.h"
#import "XeeController.h"

#import "XeeRenderer.h"

static void XeeFillRect(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, XeeRenderColor colour);
static void XeePoint(XeeRenderer *renderer, CGFloat x1, CGFloat y1, XeeRenderColor colour);
static void XeeHorizontalLine(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat x2, XeeRenderColor colour);
static void XeeVerticalLine(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat y2, XeeRenderColor colour);

@implementation XeeCropTool

- (id)initWithView:(XeeView *)ownerview
{
	if (self = [super initWithView:ownerview]) {
		o = 8;
		i = 8;

		crop_width = 0;
		crop_height = 0;

		area = XeeAreaOutside;
		mode = XeeCropModeNone;
	}
	return self;
}

- (void)dealloc
{
	[super dealloc];
}

- (void)end
{
	[[view image] triggerPropertyChangeAction];
}

- (void)mouseDownAt:(NSPoint)position
{
	[super mouseDownAt:position];

	[self findAreaForPosition:position];

	//	NSPoint p=XeeTransformPoint([view viewToImageTransformMatrix],position);
	NSPoint p = XeeTransformPoint(XeeInverseMatrix([view imageToViewTransformMatrix]), position);

	int x = p.x, y = p.y;

	NSRect crop = XeeTransformRect(
		[view imageToViewTransformMatrix],
		NSMakeRect(crop_x, crop_y, crop_width, crop_height));

	CGFloat x1 = crop.origin.x;
	CGFloat y1 = crop.origin.y;
	CGFloat x2 = x1 + crop.size.width;
	CGFloat y2 = y1 + crop.size.height;

	switch (area) {
		case XeeAreaOutside:
			crop_x = start_x = x;
			crop_y = start_y = y;
			crop_width = 1;
			crop_height = 1;
			offs_x = offs_y = 0;
			mode = XeeCropModeResize;
			[view invalidate];
			break;

		case XeeAreaBottomRight:
			start_x = crop_x;
			start_y = crop_y;
			offs_x = x2 - 1 - position.x;
			offs_y = y2 - 1 - position.y;
			mode = XeeCropModeResize;
			break;

		case XeeAreaBottomLeft:
			start_x = crop_x + crop_width - 1;
			start_y = crop_y;
			offs_x = x1 - position.x;
			offs_y = y2 - 1 - position.y;
			mode = XeeCropModeResize;
			break;

		case XeeAreaTopRight:
			start_x = crop_x;
			start_y = crop_y + crop_height - 1;
			offs_x = x2 - 1 - position.x;
			offs_y = y1 - position.y;
			mode = XeeCropModeResize;
			break;

		case XeeAreaTopLeft:
			start_x = crop_x + crop_width - 1;
			start_y = crop_y + crop_height - 1;
			offs_x = x1 - position.x;
			offs_y = y1 - position.y;
			mode = XeeCropModeResize;
			break;

		case XeeAreaBottom:
			start_y = crop_y;
			offs_y = y2 - 1 - position.y;
			mode = XeeCropModeVerticalResize;
			break;

		case XeeAreaTop:
			start_y = crop_y + crop_height - 1;
			offs_y = y1 - position.y;
			mode = XeeCropModeVerticalResize;
			break;

		case XeeAreaRight:
			start_x = crop_x;
			offs_x = x2 - 1 - position.x;
			mode = XeeCropModeHorizontalResize;
			break;

		case XeeAreaLeft:
			start_x = crop_x + crop_width - 1;
			offs_x = x1 - position.x;
			mode = XeeCropModeHorizontalResize;
			break;

		case XeeAreaInside:
			offs_x = crop_x - x;
			offs_y = crop_y - y;
			mode = XeeCropModeMove;
			break;
	}

	[[view image] triggerPropertyChangeAction];
}

- (void)mouseUpAt:(NSPoint)position
{
	[super mouseUpAt:position];

	mode = XeeCropModeNone;

	[self findAreaForPosition:position];
	[view invalidate];
	[[view image] triggerPropertyChangeAction];
}

- (void)mouseMovedTo:(NSPoint)position relative:(NSPoint)relative
{
	int oldarea = area;
	[self findAreaForPosition:position];
	if (oldarea != area)
		[view invalidate];
}

- (void)mouseDoubleClickedAt:(NSPoint)position
{
	[self retain]; // The tool gets released in confirm:, so make sure we don't die quite yet.
	[(XeeController *)[view delegate] confirm:nil];
	[[view image] triggerPropertyChangeAction];
	[self release];
}

- (void)mouseDraggedTo:(NSPoint)position relative:(NSPoint)relative
{
	NSPoint p;
	NSInteger x, y;
	NSInteger img_w = [[view image] width];
	NSInteger img_h = [[view image] height];
	switch (mode) {
		case XeeCropModeNone:
			break;
			
		case XeeCropModeResize:
			position.x += offs_x;
			position.y += offs_y;
			p = XeeTransformPoint([view viewToImageTransformMatrix], position);
			x = p.x;
			y = p.y;

			crop_x = MIN(start_x, x);
			crop_y = MIN(start_y, y);
			crop_width = labs(start_x - x) + 1;
			crop_height = labs(start_y - y) + 1;

			if (crop_x < 0) {
				crop_width += crop_x;
				crop_x = 0;
			}
			if (crop_y < 0) {
				crop_height += crop_y;
				crop_y = 0;
			}
			if (crop_x + crop_width > img_w)
				crop_width = img_w - crop_x;
			if (crop_y + crop_height > img_h)
				crop_height = img_h - crop_y;

			if (x >= start_x) {
				if (y >= start_y)
					area = XeeAreaBottomRight;
				else
					area = XeeAreaTopRight;
			} else {
				if (y >= start_y) {
					area = XeeAreaBottomLeft;
				} else {
					area = XeeAreaTopLeft;
				}
			}

			[view invalidate];
			break;

		case XeeCropModeVerticalResize:
			position.y += offs_y;
			p = XeeTransformPoint([view viewToImageTransformMatrix], position);
			y = p.y;

			crop_y = MIN(start_y, y);
			crop_height = labs(start_y - y) + 1;

			if (crop_y < 0) {
				crop_height += crop_y;
				crop_y = 0;
			}
			if (crop_y + crop_height > img_h) {
				crop_height = img_h - crop_y;
			}

			[view invalidate];
			break;

		case XeeCropModeHorizontalResize:
			position.x += offs_x;
			p = XeeTransformPoint([view viewToImageTransformMatrix], position);
			x = p.x;

			crop_x = MIN(start_x, x);
			crop_width = labs(start_x - x) + 1;

			if (crop_x < 0) {
				crop_width += crop_x;
				crop_x = 0;
			}
			if (crop_x + crop_width > img_w) {
				crop_width = img_w - crop_x;
			}

			[view invalidate];
			break;

		case XeeCropModeMove:
			p = XeeTransformPoint([view viewToImageTransformMatrix], position);
			crop_x = p.x + offs_x;
			crop_y = p.y + offs_y;

			if (crop_x < 0) {
				crop_x = 0;
			}
			if (crop_y < 0) {
				crop_y = 0;
			}
			if (crop_x + crop_width > img_w) {
				crop_x = img_w - crop_width;
			}
			if (crop_y + crop_height > img_h) {
				crop_y = img_h - crop_height;
			}

			[view invalidate];
			break;
	}

	[[view image] triggerPropertyChangeAction];
}

- (void)findAreaForPosition:(NSPoint)position
{
	[self updateHandleSize];
	if (!crop_width) {
		area = XeeAreaOutside;
		return;
	}

	NSRect crop = XeeTransformRect(
		[view imageToViewTransformMatrix],
		NSMakeRect(crop_x, crop_y, crop_width, crop_height));

	CGFloat x1 = crop.origin.x;
	CGFloat y1 = crop.origin.y;
	CGFloat x2 = x1 + crop.size.width;
	CGFloat y2 = y1 + crop.size.height;

	BOOL topedge = position.y >= y1 - o && position.y < y1 + i;
	BOOL bottomedge = position.y >= y2 - i && position.y < y2 + o;
	BOOL leftedge = position.x >= x1 - o && position.x < x1 + i;
	BOOL rightedge = position.x >= x2 - i && position.x < x2 + o;
	BOOL touching = position.x >= x1 - o && position.x < x2 + o && position.y >= y1 - o && position.y < y2 + o;
	BOOL inside = position.x >= x1 + i && position.x < x2 - i && position.y >= y1 + i && position.y < y2 - i;

	if (inside) {
		area = XeeAreaInside;
	} else if (!touching) {
		area = XeeAreaOutside;
	} else if (bottomedge && rightedge) {
		area = XeeAreaBottomRight;
	} else if (bottomedge && leftedge) {
		area = XeeAreaBottomLeft;
	} else if (topedge && rightedge) {
		area = XeeAreaTopRight;
	} else if (topedge && leftedge) {
		area = XeeAreaTopLeft;
	} else if (topedge) {
		area = XeeAreaTop;
	} else if (bottomedge) {
		area = XeeAreaBottom;
	} else if (leftedge) {
		area = XeeAreaLeft;
	} else if (rightedge) {
		area = XeeAreaRight;
	}
}

- (NSCursor *)cursor
{
	if (clicking) {
		return nil;
	}

	if (!crop_width || !crop_height) {
		return [NSCursor crosshairCursor];
	}

	switch (area) {
		case XeeAreaOutside:
			return [NSCursor crosshairCursor];
		case XeeAreaInside:
			return [NSCursor openHandCursor];
		default:
		case XeeAreaTopLeft:
		case XeeAreaTopRight:
		case XeeAreaBottomLeft:
		case XeeAreaBottomRight:
			return [NSCursor arrowCursor];
		case XeeAreaTop:
		case XeeAreaBottom:
			return [NSCursor resizeUpDownCursor];
		case XeeAreaLeft:
		case XeeAreaRight:
			return [NSCursor resizeLeftRightCursor];
	}
}

// Colours of the cropping frame
#define BACK_COL XeeMakeRenderColor(0, 0, 0, 0.5)
#define DARK_COL XeeMakeRenderColor(0.33, 0.33, 0.33, 1)
#define LIGHT_COL XeeMakeRenderColor(0.67, 0.67, 0.67, 1)
#define HIGHLIGHT_COL XeeMakeRenderColor(0.9, 0.9, 0.9, 1)

// Handles are 8 points wide, i.e. 16 pixels on a Retina screen.
- (void)updateHandleSize
{
	o = i = 8 * [view pixelsPerPoint];
}

- (void)drawWithRenderer:(XeeRenderer *)renderer
{
	if (!crop_width)
		return;
	[self updateHandleSize];

	NSRect crop = XeeTransformRect(
		[view imageToViewTransformMatrix],
		NSMakeRect(crop_x, crop_y, crop_width, crop_height));

	CGFloat x1 = crop.origin.x;
	CGFloat y1 = crop.origin.y;
	CGFloat x2 = x1 + crop.size.width;
	CGFloat y2 = y1 + crop.size.height;

	CGFloat width = renderer.viewportSize.width;
	CGFloat height = renderer.viewportSize.height;

	NSColor *selcol = [NSColor selectedContentBackgroundColor];
	NSColor *selframecol = [selcol blendedColorWithFraction:0.5 ofColor:[NSColor colorWithDeviceWhite:0.33 alpha:1]];

	// Darken area around crop
	XeeFillRect(renderer, 0, 0, x1 - o, height, BACK_COL);
	XeeFillRect(renderer, x2 + o, 0, width, height, BACK_COL);
	XeeFillRect(renderer, x1 - o, 0, x2 + o, y1 - o, BACK_COL);
	XeeFillRect(renderer, x1 - o, y2 + o, x2 + o, height, BACK_COL);

	// Darken area between handles
	if (x1 + i < x2 - i) {
		XeeFillRect(renderer, x1 + i, y1 - o, x2 - i, y1 - 2, BACK_COL);
		XeeFillRect(renderer, x1 + i, y2 + 2, x2 - i, y2 + o, BACK_COL);
	}
	if (y1 + i < y2 - i) {
		XeeFillRect(renderer, x1 - o, y1 + i, x1 - 2, y2 - i, BACK_COL);
		XeeFillRect(renderer, x2 + 2, y1 + i, x2 + o, y2 - i, BACK_COL);
	}

	// Draw inner edges
	XeeHorizontalLine(renderer, x1 - 1, y1 - 1, x2 + 1, DARK_COL);
	XeeHorizontalLine(renderer, x1 - 1, y2, x2 + 1, DARK_COL);
	XeeVerticalLine(renderer, x1 - 1, y1, y2, DARK_COL);
	XeeVerticalLine(renderer, x2, y1, y2, DARK_COL);

	// Draw outer edges
	XeeHorizontalLine(renderer, x1 - 2, y1 - 2, x2 + 2, LIGHT_COL);
	XeeHorizontalLine(renderer, x1 - 2, y2 + 1, x2 + 2, LIGHT_COL);
	XeeVerticalLine(renderer, x1 - 2, y1 - 1, y2 + 1, LIGHT_COL);
	XeeVerticalLine(renderer, x2 + 1, y1 - 1, y2 + 1, LIGHT_COL);

	// The four corner handles are the same shape, rotated in steps of 90 degrees.
	XeeMatrix oldtransform = renderer.transform;
	for (int n = 0; n < 4; n++) {
		XeeMatrix corner;
		int cornerarea = 0;
		switch (n) {
			case 0:
				corner = XeeMakeMatrix(1, 0, x1, 0, 1, y1);
				cornerarea = XeeAreaTopLeft;
				break;
			case 1:
				corner = XeeMakeMatrix(0, -1, x2, 1, 0, y1);
				cornerarea = XeeAreaTopRight;
				break;
			case 2:
				corner = XeeMakeMatrix(-1, 0, x2, 0, -1, y2);
				cornerarea = XeeAreaBottomRight;
				break;
			default:
				corner = XeeMakeMatrix(0, 1, x1, -1, 0, y2);
				cornerarea = XeeAreaBottomLeft;
				break;
		}
		renderer.transform = XeeMultiplyMatrices(oldtransform, corner);

		// Draw outer edges of handle
		XeeVerticalLine(renderer, -o, -o, i, LIGHT_COL);
		XeeHorizontalLine(renderer, -o + 1, i - 1, -2, LIGHT_COL);
		XeeHorizontalLine(renderer, -o + 1, -o, i, LIGHT_COL);
		XeeVerticalLine(renderer, i - 1, -o + 1, -2, LIGHT_COL);

		// Draw handle highlights
		XeePoint(renderer, -o, -o, HIGHLIGHT_COL);
		XeePoint(renderer, -o, i - 1, HIGHLIGHT_COL);
		XeePoint(renderer, i - 1, -o, HIGHLIGHT_COL);
		XeePoint(renderer, -2, i - 1, HIGHLIGHT_COL);
		XeePoint(renderer, -2, -2, HIGHLIGHT_COL);
		XeePoint(renderer, i - 1, -2, HIGHLIGHT_COL);

		// Draw inner edges of handle
		XeeRenderColor inner = (cornerarea == area) ? XeeRenderColorFromNSColor(selframecol, -1) : DARK_COL;
		XeeVerticalLine(renderer, -o + 1, -o + 1, i - 1, inner);
		XeeVerticalLine(renderer, -3, -3, i - 1, inner);
		XeeHorizontalLine(renderer, -o + 2, i - 2, -3, inner);

		XeeHorizontalLine(renderer, -o + 2, -o + 1, i - 1, inner);
		XeeHorizontalLine(renderer, -2, -3, i - 1, inner);
		XeeVerticalLine(renderer, i - 2, -o + 2, -3, inner);

		// Draw highlight
		if (cornerarea == area) {
			XeeRenderColor highlight = XeeRenderColorFromNSColor(selcol, 0.5);
			XeeFillRect(renderer, -o + 2, -o + 2, -3, i - 2, highlight);
			XeeFillRect(renderer, -3, -o + 2, i - 2, -3, highlight);
		}
	}
	renderer.transform = oldtransform;
}

- (NSRect)croppingRect
{
	return NSMakeRect(crop_x, crop_y, crop_width, crop_height);
}

@end

// Drawing helpers for the cropping frame. Coordinates are corners of
// one-pixel-wide shapes, as in the original OpenGL code.

static void XeeFillRect(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, XeeRenderColor colour)
{
	if (x1 >= x2 || y1 >= y2)
		return;
	[renderer fillRect:NSMakeRect(x1, y1, x2 - x1, y2 - y1) color:colour];
}

static void XeePoint(XeeRenderer *renderer, CGFloat x1, CGFloat y1, XeeRenderColor colour)
{
	XeeFillRect(renderer, x1, y1, x1 + 1, y1 + 1, colour);
}

static void XeeHorizontalLine(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat x2, XeeRenderColor colour)
{
	XeeFillRect(renderer, x1, y1, x2, y1 + 1, colour);
}

static void XeeVerticalLine(XeeRenderer *renderer, CGFloat x1, CGFloat y1, CGFloat y2, XeeRenderColor colour)
{
	XeeFillRect(renderer, x1, y1, x1 + 1, y2, colour);
}
