#import "XeeRenderer.h"

#include <simd/simd.h>

// The shaders are compiled at runtime from this source, so the build does not
// need the separately installed Metal toolchain.
static NSString *const XeeShaderSource = @R"(
#include <metal_stdlib>
using namespace metal;

struct XeeVertex {
	float2 position; // view pixels, origin top left
	float2 texcoord;
};

struct XeeRasterData {
	float4 position [[position]];
	float2 texcoord;
};

vertex XeeRasterData xeeVertex(uint vertexID [[vertex_id]],
							   constant XeeVertex *vertices [[buffer(0)]],
							   constant float2 &viewportSize [[buffer(1)]])
{
	XeeRasterData out;
	float2 pixel = vertices[vertexID].position;
	out.position = float4(pixel.x / viewportSize.x * 2.0 - 1.0,
						  1.0 - pixel.y / viewportSize.y * 2.0, 0.0, 1.0);
	out.texcoord = vertices[vertexID].texcoord;
	return out;
}

fragment float4 xeeSolidFragment(constant float4 &colour [[buffer(0)]])
{
	return colour; // premultiplied
}

fragment float4 xeeTextureFragment(XeeRasterData in [[stage_in]],
								   texture2d<float> image [[texture(0)]],
								   sampler imageSampler [[sampler(0)]])
{
	return image.sample(imageSampler, in.texcoord);
}

struct XeeSampleParameters {
	int count;
	float2 offsetScale; // converts a sample offset to a texture coordinate offset
};

// Weighted average of shifted samples; the weights may be negative for
// sinc-like filters, so the result is clamped.
fragment float4 xeeSampledTextureFragment(XeeRasterData in [[stage_in]],
										  texture2d<float> image [[texture(0)]],
										  sampler imageSampler [[sampler(0)]],
										  constant XeeSampleParameters &parameters [[buffer(0)]],
										  constant float4 *samples [[buffer(1)]])
{
	float4 sum = float4(0.0);
	float totalWeight = 0.0;
	for (int i = 0; i < parameters.count; i++) {
		float2 offset = samples[i].xy * parameters.offsetScale;
		sum += samples[i].z * image.sample(imageSampler, in.texcoord + offset);
		totalWeight += samples[i].z;
	}
	if (totalWeight == 0.0)
		return float4(0.0);
	return clamp(sum / totalWeight, 0.0, 1.0);
}

struct XeeCheckerboardParameters {
	float2 origin;
	float4 dark;
	float4 light;
};

// Diagonal checkerboard: the squares are rotated by 45 degrees and are
// 31/2 pixels wide along the diagonals.
fragment float4 xeeCheckerboardFragment(XeeRasterData in [[stage_in]],
										constant XeeCheckerboardParameters &parameters [[buffer(0)]])
{
	float2 pixel = in.position.xy - parameters.origin;
	int diagonal1 = int(floor((pixel.x + pixel.y) * 2.0 / 31.0));
	int diagonal2 = int(floor((pixel.x - pixel.y) * 2.0 / 31.0));
	return ((diagonal1 + diagonal2) & 1) ? parameters.light : parameters.dark;
}
)";

typedef struct XeeVertex {
	simd_float2 position;
	simd_float2 texcoord;
} XeeVertex;

typedef struct XeeSampleParameters {
	int count;
	simd_float2 offsetScale;
} XeeSampleParameters;

typedef struct XeeCheckerboardParameters {
	simd_float2 origin;
	simd_float4 dark;
	simd_float4 light;
} XeeCheckerboardParameters;

#define XeeMaximumSampleCount 32

// Pipelines and samplers, created once and shared by all renderers.
static id<MTLDevice> XeeDevice = nil;
static id<MTLRenderPipelineState> XeeSolidPipeline = nil;
static id<MTLRenderPipelineState> XeeTexturePipeline = nil;
static id<MTLRenderPipelineState> XeeSampledTexturePipeline = nil;
static id<MTLRenderPipelineState> XeeCheckerboardPipeline = nil;
static id<MTLSamplerState> XeeNearestSampler = nil;
static id<MTLSamplerState> XeeLinearSampler = nil;
static id<MTLSamplerState> XeeLinearMinNearestMagSampler = nil;

static simd_float4 XeePremultipliedColor(XeeRenderColor colour)
{
	return simd_make_float4(colour.red * colour.alpha, colour.green * colour.alpha,
							colour.blue * colour.alpha, colour.alpha);
}

CGColorSpaceRef XeeRendererColorSpace(void)
{
	static CGColorSpaceRef colorspace = NULL;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		colorspace = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3); // kept for the lifetime of the app
	});
	return colorspace;
}

XeeRenderColor XeeRenderColorFromNSColor(NSColor *colour, CGFloat alpha)
{
	NSColor *rgb = [colour colorUsingColorSpace:[NSColorSpace displayP3ColorSpace]];
	if (!rgb)
		return XeeMakeRenderColor(0, 0, 0, alpha < 0 ? 1 : alpha);
	return XeeMakeRenderColor([rgb redComponent], [rgb greenComponent], [rgb blueComponent],
							  alpha < 0 ? [rgb alphaComponent] : alpha);
}

static id<MTLRenderPipelineState> XeeMakePipeline(id<MTLLibrary> library, NSString *fragmentName)
{
	MTLRenderPipelineDescriptor *descriptor = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
	descriptor.vertexFunction = [[library newFunctionWithName:@"xeeVertex"] autorelease];
	descriptor.fragmentFunction = [[library newFunctionWithName:fragmentName] autorelease];

	MTLRenderPipelineColorAttachmentDescriptor *attachment = descriptor.colorAttachments[0];
	attachment.pixelFormat = XeeRendererTexturePixelFormat;
	// Everything is drawn with premultiplied alpha.
	attachment.blendingEnabled = YES;
	attachment.rgbBlendOperation = MTLBlendOperationAdd;
	attachment.alphaBlendOperation = MTLBlendOperationAdd;
	attachment.sourceRGBBlendFactor = MTLBlendFactorOne;
	attachment.sourceAlphaBlendFactor = MTLBlendFactorOne;
	attachment.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
	attachment.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

	NSError *error = nil;
	id<MTLRenderPipelineState> pipeline = [XeeDevice newRenderPipelineStateWithDescriptor:descriptor error:&error];
	if (!pipeline)
		NSLog(@"Could not create Metal pipeline %@: %@", fragmentName, error);
	return pipeline;
}

static id<MTLSamplerState> XeeMakeSampler(MTLSamplerMinMagFilter minFilter, MTLSamplerMinMagFilter magFilter)
{
	MTLSamplerDescriptor *descriptor = [[[MTLSamplerDescriptor alloc] init] autorelease];
	descriptor.minFilter = minFilter;
	descriptor.magFilter = magFilter;
	descriptor.sAddressMode = MTLSamplerAddressModeClampToEdge;
	descriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
	return [XeeDevice newSamplerStateWithDescriptor:descriptor];
}

static void XeeSetUpMetal(void)
{
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		XeeDevice = MTLCreateSystemDefaultDevice();
		if (!XeeDevice) {
			NSLog(@"No Metal device available");
			return;
		}

		NSError *error = nil;
		id<MTLLibrary> library = [XeeDevice newLibraryWithSource:XeeShaderSource options:nil error:&error];
		if (!library) {
			NSLog(@"Could not compile Metal shaders: %@", error);
			return;
		}

		XeeSolidPipeline = XeeMakePipeline(library, @"xeeSolidFragment");
		XeeTexturePipeline = XeeMakePipeline(library, @"xeeTextureFragment");
		XeeSampledTexturePipeline = XeeMakePipeline(library, @"xeeSampledTextureFragment");
		XeeCheckerboardPipeline = XeeMakePipeline(library, @"xeeCheckerboardFragment");
		[library release];

		XeeNearestSampler = XeeMakeSampler(MTLSamplerMinMagFilterNearest, MTLSamplerMinMagFilterNearest);
		XeeLinearSampler = XeeMakeSampler(MTLSamplerMinMagFilterLinear, MTLSamplerMinMagFilterLinear);
		XeeLinearMinNearestMagSampler = XeeMakeSampler(MTLSamplerMinMagFilterLinear, MTLSamplerMinMagFilterNearest);
	});
}

@implementation XeeRenderer
@synthesize viewportSize;
@synthesize transform;

+ (id<MTLDevice>)sharedDevice
{
	XeeSetUpMetal();
	return XeeDevice;
}

+ (id<MTLTexture>)textureWithWidth:(NSUInteger)width height:(NSUInteger)height
{
	id<MTLDevice> device = [self sharedDevice];
	if (!device || !width || !height)
		return nil;

	MTLTextureDescriptor *descriptor =
		[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:XeeRendererTexturePixelFormat
														   width:width
														  height:height
													   mipmapped:NO];
	descriptor.usage = MTLTextureUsageShaderRead;
	// Discrete GPUs on Intel Macs cannot share texture memory with the CPU.
	descriptor.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
	return [[device newTextureWithDescriptor:descriptor] autorelease];
}

- (instancetype)initWithEncoder:(id<MTLRenderCommandEncoder>)renderencoder viewportSize:(NSSize)size
{
	if (self = [super init]) {
		XeeSetUpMetal();
		encoder = [renderencoder retain];
		viewportSize = size;
		transform = XeeMakeMatrix(1, 0, 0, 0, 1, 0);

		simd_float2 viewport = simd_make_float2(size.width, size.height);
		[encoder setVertexBytes:&viewport length:sizeof(viewport) atIndex:1];
	}
	return self;
}

- (void)dealloc
{
	[encoder release];
	[super dealloc];
}

// Draws rect, transformed by the current transformation, as two triangles.
- (void)drawQuad:(NSRect)rect
{
	NSPoint corners[4] = {
		NSMakePoint(NSMinX(rect), NSMinY(rect)),
		NSMakePoint(NSMaxX(rect), NSMinY(rect)),
		NSMakePoint(NSMinX(rect), NSMaxY(rect)),
		NSMakePoint(NSMaxX(rect), NSMaxY(rect)),
	};
	static const simd_float2 texcoords[4] = {{0, 0}, {1, 0}, {0, 1}, {1, 1}};

	XeeVertex vertices[4];
	for (int i = 0; i < 4; i++) {
		NSPoint transformed = XeeTransformPoint(transform, corners[i]);
		vertices[i].position = simd_make_float2(transformed.x, transformed.y);
		vertices[i].texcoord = texcoords[i];
	}

	[encoder setVertexBytes:vertices length:sizeof(vertices) atIndex:0];
	[encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
}

- (void)fillRect:(NSRect)rect color:(XeeRenderColor)colour
{
	if (!XeeSolidPipeline || rect.size.width <= 0 || rect.size.height <= 0)
		return;

	simd_float4 premultiplied = XeePremultipliedColor(colour);
	[encoder setRenderPipelineState:XeeSolidPipeline];
	[encoder setFragmentBytes:&premultiplied length:sizeof(premultiplied) atIndex:0];
	[self drawQuad:rect];
}

- (void)drawTexture:(id<MTLTexture>)texture inRect:(NSRect)rect linearMagnification:(BOOL)linear
{
	if (!XeeTexturePipeline || !texture)
		return;

	[encoder setRenderPipelineState:XeeTexturePipeline];
	[encoder setFragmentTexture:texture atIndex:0];
	[encoder setFragmentSamplerState:linear ? XeeLinearSampler : XeeLinearMinNearestMagSampler atIndex:0];
	[self drawQuad:rect];
}

- (void)drawTexture:(id<MTLTexture>)texture
			 inRect:(NSRect)rect
			samples:(const XeeSamplePoint *)samples
			  count:(NSInteger)count
			  scale:(NSSize)scale
{
	if (!XeeSampledTexturePipeline || !texture || count <= 0)
		return;
	if (count > XeeMaximumSampleCount)
		count = XeeMaximumSampleCount;

	simd_float4 sampledata[XeeMaximumSampleCount];
	for (NSInteger i = 0; i < count; i++)
		sampledata[i] = simd_make_float4(samples[i].u, samples[i].v, samples[i].weight, 0);

	// A sample offset of one output pixel moves 1/scale texels.
	XeeSampleParameters parameters;
	parameters.count = (int)count;
	parameters.offsetScale = simd_make_float2(1.0 / (scale.width * texture.width),
											  1.0 / (scale.height * texture.height));

	[encoder setRenderPipelineState:XeeSampledTexturePipeline];
	[encoder setFragmentTexture:texture atIndex:0];
	[encoder setFragmentSamplerState:XeeNearestSampler atIndex:0];
	[encoder setFragmentBytes:&parameters length:sizeof(parameters) atIndex:0];
	[encoder setFragmentBytes:sampledata length:sizeof(simd_float4) * count atIndex:1];
	[self drawQuad:rect];
}

- (void)drawCheckerboardInRect:(NSRect)rect origin:(NSPoint)origin background:(XeeRenderColor)background
{
	if (!XeeCheckerboardPipeline)
		return;

	// Two shades close to the background colour, as in the original Xee.
	XeeRenderColor dark = XeeMakeRenderColor(background.red * 0.9, background.green * 0.9, background.blue * 0.9, 1);
	XeeRenderColor light = XeeMakeRenderColor(dark.red + 0.1, dark.green + 0.1, dark.blue + 0.1, 1);

	XeeCheckerboardParameters parameters;
	parameters.origin = simd_make_float2(origin.x, origin.y);
	parameters.dark = XeePremultipliedColor(dark);
	parameters.light = XeePremultipliedColor(light);

	[encoder setRenderPipelineState:XeeCheckerboardPipeline];
	[encoder setFragmentBytes:&parameters length:sizeof(parameters) atIndex:0];
	[self drawQuad:rect];
}

@end
