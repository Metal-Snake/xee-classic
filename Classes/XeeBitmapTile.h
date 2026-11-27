#include "XeeTypes.h"

#import <Metal/Metal.h>
#import "XeeSampleSet.h"

@class XeeRenderer;

// One texture-sized piece of an XeeTileImage. Large images are split into
// tiles because GPU textures have a maximum size.
@interface XeeBitmapTile : NSObject {
	NSInteger x, y, width, height;
	id<MTLTexture> texture;
}

- (instancetype)initWithX:(NSInteger)x
						y:(NSInteger)y
					width:(NSInteger)width
				   height:(NSInteger)height;

@property (readonly) NSRect frame; // in image pixels

// Copies converted pixels into the tile. pixels holds the image rows given by
// rows, as premultiplied BGRA covering the full image width.
- (void)uploadRows:(XeeSpan)rows pixels:(const uint8_t *)pixels bytesPerRow:(NSInteger)bytesperrow;

- (void)drawWithRenderer:(XeeRenderer *)renderer bounds:(NSRect)bounds linearMagnification:(BOOL)linear;
- (void)drawWithRenderer:(XeeRenderer *)renderer
				  bounds:(NSRect)bounds
				 samples:(const XeeSamplePoint *)samples
				   count:(NSInteger)count
				   scale:(NSSize)scale;

@end
