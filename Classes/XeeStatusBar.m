#import "XeeStatusBar.h"
#import "XeeGraphicsStuff.h"

@implementation XeeStatusBar

- (id)initWithFrame:(NSRect)frame
{
	if (self = [super initWithFrame:frame]) {
		cells = [[NSMutableArray alloc] init];
	}
	return self;
}

- (void)dealloc
{
	[cells release];

	[super dealloc];
}

- (void)drawRect:(NSRect)rect
{
	[super drawRect:rect];

	// System colours, so the bar follows light and dark mode like the rest of
	// the window. They resolve against the view's appearance while drawing.
	[[NSColor windowBackgroundColor] setFill];
	NSRectFill([self bounds]);
	[[NSColor separatorColor] setFill];
	NSRectFillUsingOperation(NSMakeRect(0, NSMaxY([self bounds]) - 1, NSWidth([self bounds]), 1), NSCompositingOperationSourceOver);

	int borderleft = 4;
	int borderright = 12;
	int bordertop = 2;
	int borderbottom = 2;
	int spacing = 6;
	int minsize = 16;

	NSSize size = [self frame].size;
	NSRect cellrect = NSMakeRect(borderleft, bordertop, 0, size.height - bordertop - borderbottom);
	int widthleft = size.width - borderleft - borderright;

	NSEnumerator *enumerator = [cells objectEnumerator];
	NSCell *cell;
	while (cell = [enumerator nextObject]) {
		NSSize cellsize = [cell cellSize];

		cellrect.size.width = fminf(cellsize.width, widthleft);

		[[NSGraphicsContext currentContext] saveGraphicsState];
		[[NSBezierPath bezierPathWithRect:cellrect] addClip];
		[cell drawWithFrame:cellrect inView:self];
		[[NSGraphicsContext currentContext] restoreGraphicsState];

		cellrect.origin.x += cellsize.width + spacing;
		widthleft -= cellsize.width + spacing;

		if (widthleft < minsize)
			break;
	}
}

- (void)addCell:(NSCell *)cell
{
	[cells addObject:cell];
}

- (void)removeAllCells
{
	[cells removeAllObjects];
}

- (void)addEntry:(NSString *)title
{
	if (title)
		[self addCell:[XeeStatusCell statusWithImageNamed:@"" title:title]];
}

- (void)addEntry:(NSString *)title imageNamed:(NSString *)imagename
{
	if (title || imagename)
		[self addCell:[XeeStatusCell statusWithImageNamed:imagename title:title]];
}

- (void)addEntry:(NSString *)title image:(NSImage *)image
{
	if (title || image) {
		XeeStatusCell *cell = [XeeStatusCell statusWithImageNamed:@"" title:title];
		[cell setImage:image];
		[self addCell:cell];
	}
}

@end

// Draws a template image (an SF Symbol) in the given colour: the image only
// serves as a mask that the colour is filled through.
static void XeeDrawTintedImage(NSImage *image, NSRect rect, NSColor *color)
{
	NSGraphicsContext *context = [NSGraphicsContext currentContext];
	CGImageRef mask = [image CGImageForProposedRect:&rect context:context hints:nil];
	if (!mask)
		return;
	CGContextRef cgcontext = [context CGContext];
	CGContextSaveGState(cgcontext);
	CGContextClipToMask(cgcontext, NSRectToCGRect(rect), mask);
	[color setFill];
	NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
	CGContextRestoreGState(cgcontext);
}

// The status bar's own icons as SF Symbols. The old bitmaps are black glyphs
// that vanish on a dark bar; symbols are drawn in the text colour instead.
static NSImage *XeeStatusIconNamed(NSString *name)
{
	static NSDictionary<NSString *, NSString *> *symbols;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		symbols = [@{
			@"zoom" : @"magnifyingglass",
			@"size" : @"viewfinder",
			@"filesize" : @"doc",
			@"frames" : @"film",
			@"message" : @"info.circle",
			@"error" : @"exclamationmark.triangle",
		} retain];
	});

	NSString *symbolname = symbols[name];
	if (symbolname) {
		NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightRegular];
		NSImage *symbol = [[NSImage imageWithSystemSymbolName:symbolname accessibilityDescription:nil]
			imageWithSymbolConfiguration:configuration];
		if (symbol)
			return symbol;
	}
	return [NSImage imageNamed:name];
}

@implementation XeeStatusCell

static NSDictionary *attributes;

- (id)initWithImage:(NSImage *)image title:(NSString *)title
{
	if (self = [super init]) {
		[self setImage:image];
		[self setTitle:title];
		//[self setBordered:NO];

		if (!attributes) {
			attributes = [[NSDictionary dictionaryWithObjectsAndKeys:
											[NSFont labelFontOfSize:0], NSFontAttributeName,
											nil] retain];
		}

		spacing = 2;
	}
	return self;
}

- (void)dealloc
{
	//[attributes release];
	[titlestring release];
	[super dealloc];
}

@synthesize title = titlestring;

- (NSSize)cellSize
{
	NSImage *image = [self image];
	NSString *title = [self title];
	NSSize imagesize = [image size];
	NSSize textsize = [title sizeWithAttributes:attributes];

	if (image) {
		return NSMakeSize(ceil(imagesize.width + spacing + textsize.width), ceil(MAX(imagesize.height, textsize.height)));
	} else {
		return textsize;
	}
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
	NSImage *image = [self image];
	NSString *title = [self title];
	NSSize imagesize = [image size];
	NSSize textsize = [title sizeWithAttributes:attributes];

	// Text in the label colour, dimmer when the window is in the background, as
	// macOS does for inactive windows.
	BOOL active = [[view window] isMainWindow];
	NSColor *textcolor = active ? [NSColor labelColor] : [NSColor secondaryLabelColor];
	NSMutableDictionary *drawattributes = [[attributes mutableCopy] autorelease];
	drawattributes[NSForegroundColorAttributeName] = textcolor;
	CGFloat imagefraction = active ? 1 : 0.6;

	if (image) {
		NSRect imagerect = NSMakeRect(frame.origin.x, frame.origin.y + (frame.size.height - imagesize.height) / 2,
									  imagesize.width, imagesize.height);
		if ([image isTemplate])
			XeeDrawTintedImage(image, NSIntegralRect(imagerect), textcolor);
		else
			[image drawInRect:imagerect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:imagefraction];
		[title drawAtPoint:NSMakePoint(frame.origin.x + imagesize.width + spacing, frame.origin.y + (frame.size.height - textsize.height) / 2) withAttributes:drawattributes];
	} else {
		[title drawAtPoint:NSMakePoint(frame.origin.x, frame.origin.y + (frame.size.height - textsize.height) / 2) withAttributes:drawattributes];
	}
}

+ (XeeStatusCell *)statusWithImageNamed:(NSString *)name title:(NSString *)title
{
	return [[[XeeStatusCell alloc] initWithImage:XeeStatusIconNamed(name) title:title] autorelease];
}

@end
