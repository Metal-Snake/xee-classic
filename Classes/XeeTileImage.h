#import "XeeImage.h"
#import "XeeBitmapTile.h"
#import "XeeSampleSet.h"

typedef void (*XeeReadPixelFunction)(uint8_t *row, NSInteger x,
									 NSInteger pixelsize, uint8_t *dest);

// An image whose pixels live in a memory buffer. For display, the pixels
// are converted to premultiplied BGRA in Display P3 (XeeRendererColorSpace)
// and uploaded into GPU textures, one per tile, as soon as rows finish loading.
@interface XeeTileImage : XeeImage {
  @public
	uint8_t *data;
	NSInteger bytesperpixel, bytesperrow;
  @protected
	BOOL freedata, premultiplied;

	XeeSpan completed, uploaded, drawn;

	NSMutableArray<XeeBitmapTile *> *tiles;
	BOOL needsupdate;

	CGColorSpaceRef filecolorspace;
}

- (instancetype)init;

- (void)setData:(uint8_t *)pixeldata
	   freeData:(BOOL)willfree
		  width:(NSInteger)pixelwidth
		 height:(NSInteger)pixelheight
  bytesPerPixel:(NSInteger)bppixel
	bytesPerRow:(NSInteger)bprow
  premultiplied:(BOOL)premult;

// The colour space the file says its pixels are in (from an ICC profile, or PNG's sRGB
// or gamma chunks). Without one, the pixels are taken as sRGB.
@property (nonatomic) CGColorSpaceRef fileColorSpace;

- (void)setCompleted;
- (void)setCompletedRowCount:(NSInteger)count;
- (void)setFirstCompletedRow:(NSInteger)first count:(NSInteger)count;
- (void)invalidate;

- (NSRect)updatedAreaInRect:(NSRect)rect;

- (void)drawInRect:(NSRect)rect
			bounds:(NSRect)bounds
		lowQuality:(BOOL)lowquality
		  renderer:(XeeRenderer *)renderer;

@property (readonly) NSInteger bytesPerRow;
@property (readonly) uint8_t *data NS_RETURNS_INNER_POINTER;

- (CGImageRef)createCGImage CF_RETURNS_RETAINED;

// Converts the given rows to premultiplied BGRA in XeeRendererColorSpace, as they are
// uploaded for display.
- (BOOL)convertRows:(XeeSpan)rows toBGRA:(uint8_t *)dest bytesPerRow:(NSInteger)destbytesperrow;
@property (readonly) NSInteger bitsPerComponentForCGImage;
@property (readonly) NSInteger bytesPerPixelForCGImage;
- (CGColorSpaceRef)createColorSpaceForCGImage CF_RETURNS_RETAINED;
@property (readonly) CGBitmapInfo bitmapInfoForCGImage;
- (XeeReadPixelFunction)readPixelFunctionForCGImage;
// YES if the pixel data can be handed to CoreGraphics as it is, described by
// the ...ForCGImage properties. Otherwise every pixel is converted with the
// read pixel function first.
@property (readonly) BOOL hasCGCompatibleData;

@end

static inline uint8_t *XeeImageDataRow(XeeTileImage *image, int row)
{
	return image->data + row * image->bytesperrow;
}
