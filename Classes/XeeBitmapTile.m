#import "XeeBitmapTile.h"
#import "XeeRenderer.h"

@implementation XeeBitmapTile

- (id)initWithX:(NSInteger)x0 y:(NSInteger)y0 width:(NSInteger)w height:(NSInteger)h
{
	if (self = [super init]) {
		x = x0;
		y = y0;
		width = w;
		height = h;

		texture = [[XeeRenderer textureWithWidth:width height:height] retain];
		if (!texture) {
			[self release];
			return nil;
		}
	}
	return self;
}

- (void)dealloc
{
	[texture release];
	[super dealloc];
}

- (NSRect)frame
{
	return NSMakeRect(x, y, width, height);
}

- (void)uploadRows:(XeeSpan)rows pixels:(const uint8_t *)pixels bytesPerRow:(NSInteger)bytesperrow
{
	// The part of the given rows that lies inside this tile
	XeeSpan tilerows = XeeSpanIntersection(rows, XeeMakeSpan((int)y, (int)height));
	if (XeeSpanEmpty(tilerows))
		return;

	NSInteger firstrow = XeeSpanStart(tilerows);
	const uint8_t *source = pixels + (firstrow - XeeSpanStart(rows)) * bytesperrow + x * 4;

	MTLRegion region = MTLRegionMake2D(0, firstrow - y, width, XeeSpanLength(tilerows));
	[texture replaceRegion:region mipmapLevel:0 withBytes:source bytesPerRow:bytesperrow];
}

- (void)drawWithRenderer:(XeeRenderer *)renderer bounds:(NSRect)bounds linearMagnification:(BOOL)linear
{
	if (!NSIntersectsRect([self frame], bounds))
		return;
	[renderer drawTexture:texture inRect:[self frame] linearMagnification:linear];
}

- (void)drawWithRenderer:(XeeRenderer *)renderer
				  bounds:(NSRect)bounds
				 samples:(const XeeSamplePoint *)samples
				   count:(NSInteger)count
				   scale:(NSSize)scale
{
	if (!NSIntersectsRect([self frame], bounds))
		return;
	[renderer drawTexture:texture inRect:[self frame] samples:samples count:count scale:scale];
}

@end
