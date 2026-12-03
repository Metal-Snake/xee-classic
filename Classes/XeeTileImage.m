#import "XeeTileImage.h"
#import "XeePrefKeys.h"
#import "XeeRenderer.h"

size_t XeeTileImageGetBytes(void *infoptr, void *buffer, size_t count);
off_t XeeTileImageSkipBytes(void *infoptr, off_t count);
void XeeTileImageRewind(void *infoptr);
void XeeTileImageReleaseInfo(void *infoptr);

struct XeeTileImageProviderInfo {
	XeeReadPixelFunction readpixel;
	size_t pos;
	size_t size; // bytes in the whole image, as the CGImage sees them

	uint8_t *data;
	int bytesperrow;
	int pixelsize, width;

	int a00, a01, a02;
	int a10, a11, a12;

	XeeTileImage *image;
};

@implementation XeeTileImage
@synthesize bytesPerRow = bytesperrow;

- (id)init
{
	if (self = [super init]) {
		data = NULL;
		bytesperpixel = bytesperrow = 0;
		freedata = NO;
		premultiplied = NO;
		completed = uploaded = drawn = XeeEmptySpan;

		tiles = nil;
		needsupdate = NO;
	}

	return self;
}

- (void)dealloc
{
	if (freedata)
		free(data);

	[tiles release];
	CGColorSpaceRelease(filecolorspace);

	[super dealloc];
}

- (CGColorSpaceRef)fileColorSpace
{
	return filecolorspace;
}

- (void)setFileColorSpace:(CGColorSpaceRef)colorspace
{
	CGColorSpaceRetain(colorspace);
	CGColorSpaceRelease(filecolorspace);
	filecolorspace = colorspace;
}

- (void)setData:(uint8_t *)pixeldata freeData:(BOOL)willfree width:(NSInteger)pixelwidth height:(NSInteger)pixelheight
	   bytesPerPixel:(NSInteger)bppixel
		 bytesPerRow:(NSInteger)bprow
	   premultiplied:(BOOL)premult
{
	// Free old data
	if (freedata)
		free(data);

	// Set parameters
	data = pixeldata;
	freedata = willfree;
	premultiplied = premult;
	width = pixelwidth;
	height = pixelheight;
	bytesperpixel = bppixel;
	bytesperrow = bprow;

	// Reset everything
	completed = uploaded = drawn = XeeEmptySpan;
	[tiles release];
	tiles = nil;
}

- (void)setCompleted
{
	[self setFirstCompletedRow:0 count:height];
}

- (void)setCompletedRowCount:(NSInteger)count
{
	[self setFirstCompletedRow:XeeSpanStart(completed) count:count];
}

- (void)setFirstCompletedRow:(NSInteger)first count:(NSInteger)count
{
	completed = XeeSpanIntersection(XeeMakeSpan((int)first, (int)count), XeeMakeSpan(0, (int)height));

	if (XeeSpanLength(completed) == height) {
		[self triggerChangeAction];
	} else {
		//		static double prevtime=0;
		//		double time=XeeGetTime();
		NSInteger delta = height / 32;
		if (delta < 8)
			delta = 8;

		if (XeeSpanLength(completed) - XeeSpanLength(uploaded) >= delta)
			[self triggerLoadingAction];
		//		if(time-prevtime>=0.1) [self triggerLoadingAction];
		//prevtime=time;
	}
}

- (void)invalidate
{
	needsupdate = YES; // re-upload all pixels on the next draw
	[self triggerChangeAction];
}

- (NSRect)updatedAreaInRect:(NSRect)rect
{
	if (needsupdate) {
		drawn = XeeMakeSpan(0, (int)height);
		return rect;
	} else if (XeeSpanLength(drawn) == height) {
		return NSMakeRect(0, 0, 0, 0);
	} else {
		XeeSpan willbedrawn = completed;
		XeeSpan updated = XeeSpanDifference(drawn, willbedrawn);
		drawn = willbedrawn;

		XeeMatrix m = [self transformationMatrixInRect:rect];
		NSRect rect = XeeTransformRect(m, NSMakeRect(0, XeeSpanStart(updated), width, XeeSpanLength(updated)));

		return NSIntegralRect(rect);
	}
}

// Maximum edge length of a tile texture. Larger tiles mean fewer draw calls;
// every Mac that runs Metal supports at least this size.
#define XeeMaximumTileSize 4096

// Rows converted per step while uploading, to bound the temporary buffer.
#define XeeUploadChunkRows 256

- (void)drawInRect:(NSRect)rect bounds:(NSRect)bounds lowQuality:(BOOL)lowquality renderer:(XeeRenderer *)renderer
{
	if (!data)
		return;

	if (!tiles) {
		[self allocTiles];
		needsupdate = YES;
	}

	if (needsupdate) {
		needsupdate = NO;
		uploaded = XeeEmptySpan;
	}

	// The loader runs on another thread and keeps extending completed, so
	// take a snapshot and upload exactly the rows it covers.
	XeeSpan completedsnapshot = completed;
	XeeSpan newrows = XeeSpanDifference(uploaded, completedsnapshot);
	if (!XeeSpanEmpty(newrows))
		[self uploadRows:newrows];
	uploaded = completedsnapshot;

	if (transparent) {
		// The checkerboard goes underneath; the image is blended over it.
		NSRect backrect = NSIntersectionRect(rect, NSMakeRect(0, 0, renderer.viewportSize.width, renderer.viewportSize.height));
		NSPoint origin = NSMakePoint(MAX(rect.origin.x, 0), MAX(rect.origin.y, 0));
		[renderer drawCheckerboardInRect:backrect
								  origin:origin
							  background:XeeRenderColorFromNSColor([self backgroundColor], 1)];
	}

	XeeMatrix m = [self transformationMatrixInRect:rect];
	NSRect transbounds = XeeTransformRect(XeeInverseMatrix(m), bounds);
	XeeMatrix oldtransform = renderer.transform;
	renderer.transform = XeeMultiplyMatrices(oldtransform, m);

	float x_scale = rect.size.width / (float)[self width];
	float y_scale = rect.size.height / (float)[self height];

	XeeSampleSet *set = nil;
	if ((x_scale < 1 || y_scale < 1) && XeeSpanLength(uploaded) == height && !lowquality)
		set = [self antialiasingSampleSet];

	BOOL linear = [[NSUserDefaults standardUserDefaults] boolForKey:XeeUpsampleImageKey];
	for (XeeBitmapTile *tile in tiles) {
		if (set) {
			[tile drawWithRenderer:renderer
							bounds:transbounds
						   samples:[set samples]
							 count:[set count]
							 scale:NSMakeSize(x_scale, y_scale)];
		} else {
			[tile drawWithRenderer:renderer bounds:transbounds linearMagnification:linear];
		}
	}

	renderer.transform = oldtransform;
}

// The sample pattern used to scale the image down smoothly, as chosen in
// the antialiasing preference, or nil for plain linear filtering.
- (XeeSampleSet *)antialiasingSampleSet
{
	switch ([[NSUserDefaults standardUserDefaults] integerForKey:XeeAntialiasQualityKey]) {
		case 1:
			return [XeeSampleSet sampleSetWithCount:4 distribution:@"bestCandidate" filter:@"box"];
		case 2:
			return [XeeSampleSet sampleSetWithCount:12 distribution:@"bestCandidate" filter:@"box"];
		case 3:
			return [XeeSampleSet sampleSetWithCount:32 distribution:@"bestCandidate" filter:@"box"];
		case 4:
			return [XeeSampleSet sampleSetWithCount:4 distribution:@"bestCandidate" filter:@"sinc"];
		case 5:
			return [XeeSampleSet sampleSetWithCount:12 distribution:@"bestCandidate" filter:@"sinc"];
		case 6:
			return [XeeSampleSet sampleSetWithCount:32 distribution:@"bestCandidate" filter:@"sinc"];
		default:
			return nil;
	}
}

- (void)allocTiles
{
	NSInteger cols = (width + XeeMaximumTileSize - 1) / XeeMaximumTileSize;
	NSInteger rows = (height + XeeMaximumTileSize - 1) / XeeMaximumTileSize;

	tiles = [[NSMutableArray alloc] initWithCapacity:rows * cols];

	for (NSInteger row = 0; row < rows; row++) {
		NSInteger tile_h = (row == rows - 1) ? (height - (rows - 1) * XeeMaximumTileSize) : XeeMaximumTileSize;

		for (NSInteger col = 0; col < cols; col++) {
			NSInteger tile_w = (col == cols - 1) ? (width - (cols - 1) * XeeMaximumTileSize) : XeeMaximumTileSize;

			XeeBitmapTile *tile = [[[XeeBitmapTile alloc] initWithX:col * XeeMaximumTileSize
																   y:row * XeeMaximumTileSize
															   width:tile_w
															  height:tile_h] autorelease];
			if (tile)
				[tiles addObject:tile];
		}
	}
}

// Converts the given rows to premultiplied BGRA and copies them into the tiles.
- (void)uploadRows:(XeeSpan)rows
{
	rows = XeeSpanIntersection(rows, XeeMakeSpan(0, (int)height));
	if (XeeSpanEmpty(rows) || !width)
		return;

	NSInteger destbytesperrow = width * 4;
	NSInteger chunkrows = MIN(XeeUploadChunkRows, XeeSpanLength(rows));
	uint8_t *pixels = malloc(destbytesperrow * chunkrows);
	if (!pixels)
		return;

	for (int row = XeeSpanStart(rows); row < XeeSpanPastEnd(rows); row += chunkrows) {
		XeeSpan chunk = XeeSpanIntersection(XeeMakeSpan(row, (int)chunkrows), rows);
		if (![self convertRows:chunk toBGRA:pixels bytesPerRow:destbytesperrow])
			break;
		for (XeeBitmapTile *tile in tiles)
			[tile uploadRows:chunk pixels:pixels bytesPerRow:destbytesperrow];
	}

	free(pixels);
}

// CoreGraphics treats device colour spaces as unmanaged; images without a
// profile are shown as sRGB (or gamma 2.2 grey) instead, like other viewers.
static CGColorSpaceRef XeeCreateDisplayableColorSpace(CGColorSpaceRef colorspace)
{
	CGColorSpaceRef devicergb = CGColorSpaceCreateDeviceRGB();
	CGColorSpaceRef devicegray = CGColorSpaceCreateDeviceGray();
	CGColorSpaceRef result;
	if (CFEqual(colorspace, devicergb))
		result = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	else if (CFEqual(colorspace, devicegray))
		result = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
	else
		result = CGColorSpaceRetain(colorspace);
	CGColorSpaceRelease(devicergb);
	CGColorSpaceRelease(devicegray);
	return result;
}

- (BOOL)convertRows:(XeeSpan)rows toBGRA:(uint8_t *)dest bytesPerRow:(NSInteger)destbytesperrow
{
	NSInteger numrows = XeeSpanLength(rows);
	NSInteger bitspercomponent = [self bitsPerComponentForCGImage];
	NSInteger pixelsize = [self bytesPerPixelForCGImage];
	CGBitmapInfo bitmapinfo = [self bitmapInfoForCGImage];

	// Wide components are stored in host byte order (they used to be
	// uploaded to OpenGL as GL_UNSIGNED_SHORT or GL_FLOAT).
	if ((bitmapinfo & kCGBitmapByteOrderMask) == 0) {
		if (bitspercomponent == 16)
			bitmapinfo |= kCGBitmapByteOrder16Host;
		else if (bitspercomponent == 32)
			bitmapinfo |= kCGBitmapByteOrder32Host;
	}

	// Source pixels: either the image data itself or a converted copy
	uint8_t *source;
	NSInteger sourcebytesperrow;
	uint8_t *convertedsource = NULL;
	if ([self hasCGCompatibleData]) {
		source = data + XeeSpanStart(rows) * bytesperrow;
		sourcebytesperrow = bytesperrow;
	} else {
		XeeReadPixelFunction readpixel = [self readPixelFunctionForCGImage];
		if (!readpixel || !pixelsize)
			return NO;
		sourcebytesperrow = width * pixelsize;
		convertedsource = malloc(sourcebytesperrow * numrows);
		if (!convertedsource)
			return NO;
		for (NSInteger row = 0; row < numrows; row++) {
			uint8_t *sourcerow = data + (XeeSpanStart(rows) + row) * bytesperrow;
			uint8_t *destrow = convertedsource + row * sourcebytesperrow;
			for (NSInteger x = 0; x < width; x++)
				readpixel(sourcerow, x, pixelsize, destrow + x * pixelsize);
		}
		source = convertedsource;
	}

	BOOL success = NO;
	CGColorSpaceRef imagecolorspace = [self createColorSpaceForCGImage];
	CGColorSpaceRef sourcecolorspace = imagecolorspace ? XeeCreateDisplayableColorSpace(imagecolorspace) : NULL;
	CGColorSpaceRef destcolorspace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, source, sourcebytesperrow * numrows, NULL);

	CGImageRef cgimage = NULL;
	if (sourcecolorspace && provider) {
		cgimage = CGImageCreate(width, numrows, bitspercomponent, pixelsize * 8, sourcebytesperrow,
								sourcecolorspace, bitmapinfo, provider, NULL, false, kCGRenderingIntentDefault);
	}

	if (cgimage) {
		CGContextRef context = CGBitmapContextCreate(dest, width, numrows, 8, destbytesperrow, destcolorspace,
													 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
		if (context) {
			CGContextSetBlendMode(context, kCGBlendModeCopy);
			CGContextSetInterpolationQuality(context, kCGInterpolationNone);
			CGContextDrawImage(context, CGRectMake(0, 0, width, numrows), cgimage);
			CGContextRelease(context);
			success = YES;
		}
		CGImageRelease(cgimage);
	} else {
		NSLog(@"Unsupported pixel format for display: %ld bits per component, %ld bytes per pixel, bitmap info %x",
			  (long)bitspercomponent, (long)pixelsize, (unsigned)bitmapinfo);
	}

	CGDataProviderRelease(provider);
	CGColorSpaceRelease(destcolorspace);
	CGColorSpaceRelease(sourcecolorspace);
	CGColorSpaceRelease(imagecolorspace);
	free(convertedsource);

	return success;
}

@synthesize data;

- (CGImageRef)createCGImage
{
	CGImageRef cgimage = NULL;

	XeeReadPixelFunction readpixel = [self readPixelFunctionForCGImage];
	if (!readpixel)
		return NULL;

	struct XeeTileImageProviderInfo *info = malloc(sizeof(struct XeeTileImageProviderInfo));
	if (info) {
		NSInteger pixelsize = [self bytesPerPixelForCGImage];
		XeeMatrix m = XeeInverseMatrix([self transformationMatrix]);

		info->readpixel = readpixel;
		info->pos = 0;
		info->data = data;
		info->bytesperrow = bytesperrow;
		info->pixelsize = pixelsize;
		info->width = [self width];
		info->size = (size_t)pixelsize * [self width] * [self height];
		info->a00 = (int)m.a00;
		info->a01 = (int)m.a01;
		info->a02 = (int)(m.a02 + (m.a00 + m.a01) / 4.0);
		info->a10 = (int)m.a10;
		info->a11 = (int)m.a11;
		info->a12 = (int)(m.a12 + (m.a10 + m.a11) / 4.0);
		info->image = self;

		CGDataProviderSequentialCallbacks callbacks =
			{0, XeeTileImageGetBytes, XeeTileImageSkipBytes, XeeTileImageRewind, XeeTileImageReleaseInfo};

		CGDataProviderRef provider = CGDataProviderCreateSequential(info, &callbacks);

		if (provider) {
			[self retain];

			CGColorSpaceRef colorspace = [self createColorSpaceForCGImage];
			if (colorspace) {
				cgimage = CGImageCreate([self width], [self height], [self bitsPerComponentForCGImage],
										pixelsize * 8, pixelsize * [self width], colorspace, [self bitmapInfoForCGImage],
										provider, NULL, NO, kCGRenderingIntentDefault);

				CGColorSpaceRelease(colorspace);
			}
			CGDataProviderRelease(provider);
		} else {
			free(info);
		}
	}

	return cgimage;
}

- (NSInteger)bitsPerComponentForCGImage
{
	return 0;
}
- (NSInteger)bytesPerPixelForCGImage
{
	return 0;
}
- (CGColorSpaceRef)createColorSpaceForCGImage
{
	return NULL;
}
- (CGBitmapInfo)bitmapInfoForCGImage
{
	return 0;
}
- (XeeReadPixelFunction)readPixelFunctionForCGImage
{
	return NULL;
}
- (BOOL)hasCGCompatibleData
{
	return NO;
}

@end

size_t XeeTileImageGetBytes(void *infoptr, void *buffer, size_t count)
{
	struct XeeTileImageProviderInfo *info = (struct XeeTileImageProviderInfo *)infoptr;
	uint8_t pixel[info->pixelsize];
	uint8_t *dest = buffer;
	// Stop at the end of the image. CGDataProviderCopyData reads until this returns 0,
	// and reading on would run past the pixel buffer.
	if (info->pos >= info->size)
		return 0;
	if (count > info->size - info->pos)
		count = info->size - info->pos;
	size_t end = info->pos + count;

	NSInteger pixelnum = info->pos / info->pixelsize;
	NSInteger offs = info->pos % info->pixelsize;

	while (info->pos < end) {
		NSInteger dx = pixelnum % info->width;
		NSInteger dy = pixelnum / info->width;
		NSInteger sx = info->a00 * dx + info->a01 * dy + info->a02;
		NSInteger sy = info->a10 * dx + info->a11 * dy + info->a12;
		uint8_t *row = info->data + sy * info->bytesperrow;
		NSInteger left = end - info->pos;

		if (offs == 0 && left >= info->pixelsize) // read full pixel directly
		{
			info->readpixel(row, sx, info->pixelsize, dest);
			info->pos += info->pixelsize;
			dest += info->pixelsize;
		} else // read partial pixel
		{
			info->readpixel(row, sx, info->pixelsize, pixel);

			NSInteger bytes = info->pixelsize - offs;
			if (bytes > left)
				bytes = left;

			memcpy(dest, pixel + offs, bytes);
			info->pos += bytes;
			dest += bytes;

			offs = 0;
		}

		pixelnum++;
	}

	return count;
}

off_t XeeTileImageSkipBytes(void *infoptr, off_t count)
{
	struct XeeTileImageProviderInfo *info = (struct XeeTileImageProviderInfo *)infoptr;
	info->pos += count;
	return info->pos;
}

void XeeTileImageRewind(void *infoptr)
{
	struct XeeTileImageProviderInfo *info = (struct XeeTileImageProviderInfo *)infoptr;
	info->pos = 0;
}

void XeeTileImageReleaseInfo(void *infoptr)
{
	struct XeeTileImageProviderInfo *info = (struct XeeTileImageProviderInfo *)infoptr;
	[info->image release];
	free(info);
}
