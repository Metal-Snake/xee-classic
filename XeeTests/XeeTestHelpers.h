//
//  XeeTestHelpers.h
//  XeeTests
//
//  Pixel helpers shared by the image loader tests.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>

// The image drawn into premultiplied RGBA8 in sRGB, so that images from different
// decoders and colour spaces can be compared byte by byte.
static inline NSData *XeeRGBAPixels(CGImageRef image)
{
	size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
	NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
	CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate([pixels mutableBytes], width, height, 8, width * 4, srgb,
												 (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
	CGContextRelease(context);
	CGColorSpaceRelease(srgb);
	return pixels;
}

// Number of pixels that differ by more than a rounding error. Fully transparent pixels
// count as equal whatever colour they carry.
static inline NSInteger XeeDifferentPixels(NSData *actual, NSData *expected)
{
	const uint8_t *a = [actual bytes], *e = [expected bytes];
	NSInteger different = 0;
	for (NSUInteger i = 0; i < [actual length]; i += 4) {
		if (a[i + 3] == 0 && e[i + 3] == 0)
			continue;
		for (int c = 0; c < 4; c++) {
			if (abs((int)a[i + c] - (int)e[i + c]) > 2) {
				different++;
				break;
			}
		}
	}
	return different;
}

// How far two RGBA8 pictures of the same size are apart: the mean absolute difference
// per colour channel, and the share of pixels where a channel differs by more than
// `threshold`. Lossy decoders differ slightly (IDCT rounding, chroma upsampling), so
// tests compare these against limits instead of asking for equal pixels.
typedef struct {
	double meanDifference;
	double shareAboveThreshold;
} XeePixelDistance;

static inline XeePixelDistance XeeDistanceOfPixels(NSData *actual, NSData *expected, int threshold)
{
	const uint8_t *a = [actual bytes], *e = [expected bytes];
	NSUInteger pixelCount = [actual length] / 4;
	double sum = 0;
	NSUInteger above = 0;
	for (NSUInteger i = 0; i < pixelCount; i++) {
		int largest = 0;
		for (int c = 0; c < 3; c++) {
			int difference = abs((int)a[i * 4 + c] - (int)e[i * 4 + c]);
			sum += difference;
			if (difference > largest)
				largest = difference;
		}
		if (largest > threshold)
			above++;
	}
	return (XeePixelDistance){ pixelCount ? sum / (pixelCount * 3) : 0, pixelCount ? (double)above / pixelCount : 0 };
}

// A rectangle cut out of an RGBA8 picture of the given width.
static inline NSData *XeeCropPixels(NSData *pixels, size_t width, size_t x, size_t y, size_t cropWidth, size_t cropHeight)
{
	NSMutableData *result = [NSMutableData dataWithLength:cropWidth * cropHeight * 4];
	for (size_t row = 0; row < cropHeight; row++)
		memcpy((uint8_t *)[result mutableBytes] + row * cropWidth * 4,
			   (const uint8_t *)[pixels bytes] + ((y + row) * width + x) * 4, cropWidth * 4);
	return result;
}

// The image as ImageIO decodes it; with `applyOrientation`, turned the way its EXIF
// orientation says, as Preview shows it.
static inline CGImageRef XeeCreateImageIOImage(NSString *path, BOOL applyOrientation) CF_RETURNS_RETAINED;
static inline CGImageRef XeeCreateImageIOImage(NSString *path, BOOL applyOrientation)
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	if (!source)
		return NULL;
	CGImageRef image;
	if (applyOrientation) {
		NSDictionary *properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
		NSInteger largestSide = MAX([properties[(NSString *)kCGImagePropertyPixelWidth] integerValue],
									[properties[(NSString *)kCGImagePropertyPixelHeight] integerValue]);
		NSDictionary *options = @{
			(NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
			(NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
			(NSString *)kCGImageSourceThumbnailMaxPixelSize : @(largestSide),
		};
		image = CGImageSourceCreateThumbnailAtIndex(source, 0, (CFDictionaryRef)options);
	} else
		image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
	CFRelease(source);
	return image;
}
