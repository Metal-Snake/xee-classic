#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>

#import "XeeTypes.h"
#import "XeeSampleSet.h"

NS_ASSUME_NONNULL_BEGIN

// A colour with straight (not premultiplied) alpha, components in 0...1.
typedef struct XeeRenderColor {
	float red, green, blue, alpha;
} XeeRenderColor;

static inline XeeRenderColor XeeMakeRenderColor(float red, float green, float blue, float alpha)
{
	XeeRenderColor colour = {red, green, blue, alpha};
	return colour;
}

// The colour space of everything the renderer draws: Display P3, so that pictures in wide
// colour spaces keep their saturation on wide-gamut screens. It has the transfer curve and
// white point of sRGB, so greys have the same values in both. Not to be released.
CGColorSpaceRef XeeRendererColorSpace(void) CF_RETURNS_NOT_RETAINED;

// Converts an NSColor to components in XeeRendererColorSpace. Pass a negative alpha to
// keep the colour's own alpha.
XeeRenderColor XeeRenderColorFromNSColor(NSColor *colour, CGFloat alpha);

// Pixel format of every texture the renderer draws: premultiplied BGRA, in
// XeeRendererColorSpace.
#define XeeRendererTexturePixelFormat MTLPixelFormatBGRA8Unorm

// Draws Xee's image views with Metal. A renderer wraps the render command
// encoder of one frame; XeeView creates one per frame and hands it to the
// image and the active tool. Coordinates are in drawable pixels with the
// origin in the top left corner, like the old OpenGL setup.
@interface XeeRenderer : NSObject {
	id<MTLRenderCommandEncoder> encoder;
	NSSize viewportSize;
	XeeMatrix transform;
}

// The Metal device shared by all views and textures.
@property (class, readonly) id<MTLDevice> sharedDevice;
// Returns a new (autoreleased) texture that can hold image data and be
// drawn by the renderer.
+ (nullable id<MTLTexture>)textureWithWidth:(NSUInteger)width height:(NSUInteger)height;

- (instancetype)initWithEncoder:(id<MTLRenderCommandEncoder>)encoder viewportSize:(NSSize)size;

@property (readonly) NSSize viewportSize;
// Transformation applied to all geometry that is drawn; the identity by default.
@property XeeMatrix transform;

- (void)fillRect:(NSRect)rect color:(XeeRenderColor)colour;

// Draws the whole texture into rect. With linear filtering off, magnified
// pixels are shown as sharp squares.
- (void)drawTexture:(id<MTLTexture>)texture inRect:(NSRect)rect linearMagnification:(BOOL)linear;

// Draws the texture into rect as the weighted average of several shifted
// samples, which gives a smooth result when the image is scaled down.
// The sample offsets are in output pixels; scale is output pixels per texel.
- (void)drawTexture:(id<MTLTexture>)texture
			 inRect:(NSRect)rect
			samples:(const XeeSamplePoint *)samples
			  count:(NSInteger)count
			  scale:(NSSize)scale;

// Fills rect with the diagonal checkerboard shown behind transparent images.
// The pattern is anchored at origin, in view pixels.
- (void)drawCheckerboardInRect:(NSRect)rect
						origin:(NSPoint)origin
					background:(XeeRenderColor)background;

@end

NS_ASSUME_NONNULL_END
