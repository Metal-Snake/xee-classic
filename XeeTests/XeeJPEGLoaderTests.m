//
//  XeeJPEGLoaderTests.m
//  XeeTests
//
//  Tests XeeJPEGImage: decoding, EXIF orientation and the lossless rotate, flip and crop
//  (XeeJPEGLosslessSaving), which rewrite the user's files and so must not go wrong.
//
//  Files in jpeg/:
//  - files/: written by make_test_jpegs.swift with ImageIO: an MCU-aligned picture with
//    an EXIF thumbnail, an odd-sized one, progressive, greyscale and CMYK versions, and
//    the same picture with each of the eight EXIF orientations.
//  - libjpeg-turbo/: test images of libjpeg-turbo (IJG licence, see README.ijg and
//    LICENSE.txt): baseline (testorig, testimgint), arithmetic coding (testimgari) and
//    12 bits per sample (monkey12), which Xee cannot show.
//
//  The reference is ImageIO. JPEG decoders differ a little (IDCT rounding, chroma
//  upsampling), so pixels are compared with limits, not for equality; a wrong rotation,
//  flip or crop moves the shapes in the pictures and fails these limits by far.
//

#import <XCTest/XCTest.h>
#import <XADMaster/CSFileHandle.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeJPEGLoader.h"
#import "XeeJPEGLosslessSaving.h"
#import "XeePrefKeys.h"
#import "XeeTestHelpers.h"

// Limits for comparing Xee with ImageIO: the mean difference per channel, and the share of
// pixels with a channel more than XeeJPEGThreshold apart.
static const double XeeJPEGMeanLimit = 2.0;
static const double XeeJPEGShareLimit = 0.02;
static const int XeeJPEGThreshold = 16;

@interface XeeJPEGLoaderTests : XCTestCase {
	NSString *temporaryDirectory;
}
@end

@implementation XeeJPEGLoaderTests

+ (NSString *)jpegDirectory
{
	// The files live next to this source file, so no copy into the test bundle is needed.
	return [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"jpeg"];
}

+ (NSString *)pathOf:(NSString *)name
{
	NSString *path = [[[self jpegDirectory] stringByAppendingPathComponent:@"files"] stringByAppendingPathComponent:name];
	if ([[NSFileManager defaultManager] fileExistsAtPath:path])
		return path;
	return [[[self jpegDirectory] stringByAppendingPathComponent:@"libjpeg-turbo"] stringByAppendingPathComponent:name];
}

- (void)setUp
{
	[super setUp];
	temporaryDirectory = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:temporaryDirectory withIntermediateDirectories:YES attributes:nil error:NULL];
	[self usePreferences:@{ XeeUseOrientationKey : @NO, XeeJpegYUVKey : @NO }];
}

- (void)tearDown
{
	[[NSFileManager defaultManager] removeItemAtPath:temporaryDirectory error:NULL];
	[temporaryDirectory release];
	[[NSUserDefaults standardUserDefaults] removeVolatileDomainForName:NSArgumentDomain];
	[super tearDown];
}

// Sets preferences for this test process only (the argument domain is not saved), so the
// tests neither depend on nor change the settings of the user running them.
- (void)usePreferences:(NSDictionary *)preferences
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults removeVolatileDomainForName:NSArgumentDomain];
	[defaults setVolatileDomain:preferences forName:NSArgumentDomain];
}

- (XeeJPEGImage *)loadImageFromHandle:(CSHandle *)handle
{
	XeeJPEGImage *image = [[[XeeJPEGImage alloc] initWithHandle:handle] autorelease];
	if (!image)
		return nil;
	while ([image needsLoading])
		[image runLoader];
	return image;
}

- (XeeJPEGImage *)loadImageAtPath:(NSString *)path
{
	return [self loadImageFromHandle:[CSFileHandle fileHandleForReadingAtPath:path]];
}

- (NSData *)pixelsOfXeeImage:(XeeImage *)image width:(size_t *)width height:(size_t *)height
{
	CGImageRef cgimage = [image createCGImage];
	if (!cgimage)
		return nil;
	*width = CGImageGetWidth(cgimage);
	*height = CGImageGetHeight(cgimage);
	NSData *pixels = XeeRGBAPixels(cgimage);
	CGImageRelease(cgimage);
	return pixels;
}

// Asserts that Xee's picture is close to ImageIO's and logs how close.
- (void)assertPixels:(NSData *)actual closeTo:(NSData *)expected label:(NSString *)label
{
	XeePixelDistance distance = XeeDistanceOfPixels(actual, expected, XeeJPEGThreshold);
	NSLog(@"%@: mean difference %.3f, %.4f of pixels above %d", label, distance.meanDifference,
		  distance.shareAboveThreshold, XeeJPEGThreshold);
	XCTAssertLessThan(distance.meanDifference, XeeJPEGMeanLimit, @"%@", label);
	XCTAssertLessThan(distance.shareAboveThreshold, XeeJPEGShareLimit, @"%@", label);
}

// Compares Xee's decoding of a file with ImageIO's, without any orientation applied.
- (void)assertDecodingOf:(NSString *)name
{
	NSString *path = [[self class] pathOf:name];
	XeeJPEGImage *image = [self loadImageAtPath:path];
	XCTAssertNotNil(image, @"%@", name);
	XCTAssertFalse([image failed], @"%@", name);

	size_t width, height;
	NSData *actual = [self pixelsOfXeeImage:image width:&width height:&height];
	CGImageRef reference = XeeCreateImageIOImage(path, NO);
	XCTAssertEqual(width, CGImageGetWidth(reference), @"%@", name);
	XCTAssertEqual(height, CGImageGetHeight(reference), @"%@", name);
	if (width == CGImageGetWidth(reference) && height == CGImageGetHeight(reference))
		[self assertPixels:actual closeTo:XeeRGBAPixels(reference) label:name];
	CGImageRelease(reference);
}

- (void)testDecodingMatchesImageIO
{
	for (NSString *name in @[ @"aligned.jpg", @"odd_size.jpg", @"progressive.jpg", @"grayscale.jpg",
							  @"testorig.jpg", @"testimgint.jpg", @"testimgari.jpg" ])
		[self assertDecodingOf:name];
}

// The optional YUV path (preference "jpegYUV") hands 4:2:0 and 4:2:2 images to the
// renderer without converting them to RGB first.
- (void)testDecodingInYUVMatchesImageIO
{
	[self usePreferences:@{ XeeUseOrientationKey : @NO, XeeJpegYUVKey : @YES }];
	for (NSString *name in @[ @"aligned.jpg", @"odd_size.jpg", @"testorig.jpg" ]) {
		XeeJPEGImage *image = [self loadImageAtPath:[[self class] pathOf:name]];
		XCTAssertTrue([[image currentSubImage] isKindOfClass:NSClassFromString(@"XeeYUVImage")], @"%@ not decoded as YUV", name);
		[self assertDecodingOf:name];
	}
}

// Xee converts CMYK itself without colour management, ImageIO with it, so only the size
// and a loose resemblance are checked: a mean difference of about 17 per channel on
// macOS 27.2, against about 130 when the image comes out as a negative.
- (void)testCMYKLoads
{
	NSString *path = [[self class] pathOf:@"cmyk.jpg"];
	XeeJPEGImage *image = [self loadImageAtPath:path];
	XCTAssertNotNil(image);
	XCTAssertFalse([image failed]);
	size_t width, height;
	NSData *actual = [self pixelsOfXeeImage:image width:&width height:&height];
	XCTAssertEqual(width, 256);
	XCTAssertEqual(height, 192);
	CGImageRef reference = XeeCreateImageIOImage(path, NO);
	XeePixelDistance distance = XeeDistanceOfPixels(actual, XeeRGBAPixels(reference), 64);
	NSLog(@"cmyk.jpg: mean difference %.3f, %.4f of pixels above 64", distance.meanDifference, distance.shareAboveThreshold);
	XCTAssertLessThan(distance.meanDifference, 30);
	XCTAssertLessThan(distance.shareAboveThreshold, 0.15);
	CGImageRelease(reference);
}

// Xee reads the EXIF orientation, and turning the image that way gives the same picture
// as ImageIO (and Preview) show.
- (void)testEXIFOrientation
{
	for (int orientation = 1; orientation <= 8; orientation++) {
		NSString *name = [NSString stringWithFormat:@"orientation_%d.jpg", orientation];
		NSString *path = [[self class] pathOf:name];
		XeeJPEGImage *image = [self loadImageAtPath:path];
		XCTAssertEqual([image correctOrientation], orientation, @"%@", name);

		[image setOrientation:orientation];
		size_t width, height;
		NSData *actual = [self pixelsOfXeeImage:image width:&width height:&height];
		CGImageRef reference = XeeCreateImageIOImage(path, YES);
		XCTAssertEqual(width, CGImageGetWidth(reference), @"%@", name);
		XCTAssertEqual(height, CGImageGetHeight(reference), @"%@", name);
		if (width == CGImageGetWidth(reference) && height == CGImageGetHeight(reference))
			[self assertPixels:actual closeTo:XeeRGBAPixels(reference) label:name];
		CGImageRelease(reference);
	}
}

// Saves the image losslessly with its current orientation and crop, and returns the path.
- (NSString *)saveLosslessly:(XeeJPEGImage *)image name:(NSString *)name flags:(XeeSaveFormatFlags)flags
{
	NSString *path = [temporaryDirectory stringByAppendingPathComponent:name];
	XCTAssertTrue([image losslessSaveTo:path flags:flags], @"%@", name);
	return path;
}

- (NSDictionary *)imageIOPropertiesOf:(NSString *)path
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	NSDictionary *properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
	CFRelease(source);
	return properties;
}

// Turning an image as its EXIF orientation says and saving it losslessly gives a file
// that looks the same in ImageIO, with the orientation tag reset to 1.
- (void)testLosslessRotationAndFlip
{
	for (int orientation = 2; orientation <= 8; orientation++) {
		NSString *name = [NSString stringWithFormat:@"orientation_%d.jpg", orientation];
		NSString *path = [[self class] pathOf:name];
		XeeJPEGImage *image = [self loadImageAtPath:path];
		[image setOrientation:orientation];
		XeeSaveFormatFlags flags = [image losslessSaveFlags];
		XCTAssertTrue(flags & XeeCanSaveLosslesslyFlag, @"%@", name);
		XCTAssertFalse(flags & XeeNotActuallyLosslessFlag, @"%@", name);
		NSString *saved = [self saveLosslessly:image name:name flags:0];

		NSDictionary *properties = [self imageIOPropertiesOf:saved];
		XCTAssertEqual([properties[(NSString *)kCGImagePropertyOrientation] intValue], 1, @"%@: orientation tag", name);

		CGImageRef expected = XeeCreateImageIOImage(path, YES);
		CGImageRef actual = XeeCreateImageIOImage(saved, NO);
		XCTAssertEqual(CGImageGetWidth(actual), CGImageGetWidth(expected), @"%@", name);
		XCTAssertEqual(CGImageGetHeight(actual), CGImageGetHeight(expected), @"%@", name);
		if (CGImageGetWidth(actual) == CGImageGetWidth(expected) && CGImageGetHeight(actual) == CGImageGetHeight(expected))
			[self assertPixels:XeeRGBAPixels(actual) closeTo:XeeRGBAPixels(expected)
						 label:[@"lossless " stringByAppendingString:name]];
		CGImageRelease(expected);
		CGImageRelease(actual);
	}
}

// Cropping on block boundaries is lossless and cuts out exactly the chosen rectangle.
- (void)testLosslessCrop
{
	NSString *path = [[self class] pathOf:@"aligned.jpg"];
	XeeJPEGImage *image = [self loadImageAtPath:path];
	NSRect crop = NSMakeRect(32, 48, 128, 96); // multiples of the 16x16 MCU
	[image setCroppingRect:crop];
	XeeSaveFormatFlags flags = [image losslessSaveFlags];
	XCTAssertFalse(flags & XeeCroppingIsInexactFlag);
	NSString *saved = [self saveLosslessly:image name:@"cropped.jpg" flags:0];

	CGImageRef actual = XeeCreateImageIOImage(saved, NO);
	XCTAssertEqual(CGImageGetWidth(actual), 128);
	XCTAssertEqual(CGImageGetHeight(actual), 96);
	CGImageRef original = XeeCreateImageIOImage(path, NO);
	NSData *expected = XeeCropPixels(XeeRGBAPixels(original), 256, 32, 48, 128, 96);
	if (CGImageGetWidth(actual) == 128 && CGImageGetHeight(actual) == 96)
		[self assertPixels:XeeRGBAPixels(actual) closeTo:expected label:@"lossless crop"];
	CGImageRelease(actual);
	CGImageRelease(original);

	// The EXIF data, with its thumbnail, is carried over.
	XCTAssertNotNil([self imageIOPropertiesOf:saved][(NSString *)kCGImagePropertyExifDictionary]);
}

// Rotating an image whose size is not a multiple of the block size drops the partial
// blocks that would end up on the left or top edge; the rest matches the turned original.
- (void)testLosslessRotationOfOddSize
{
	NSString *path = [[self class] pathOf:@"odd_size.jpg"];
	for (NSNumber *orientationNumber in @[ @(XeeRotateCWTransformation), @(XeeRotate180Transformation), @(XeeRotateCCWTransformation) ]) {
		XeeTransformation orientation = (XeeTransformation)[orientationNumber intValue];
		XeeJPEGImage *image = [self loadImageAtPath:path];
		[image setOrientation:orientation];
		XeeSaveFormatFlags flags = [image losslessSaveFlags];
		XCTAssertTrue(flags & XeeHasUntransformableBlocksFlag);
		NSString *saved = [self saveLosslessly:image name:[NSString stringWithFormat:@"odd_%d.jpg", orientation] flags:0];

		// The reference: Xee's own decoding of the original, turned in memory.
		size_t turnedWidth, turnedHeight;
		NSData *turned = [self pixelsOfXeeImage:image width:&turnedWidth height:&turnedHeight];
		CGImageRef actual = XeeCreateImageIOImage(saved, NO);
		size_t width = CGImageGetWidth(actual), height = CGImageGetHeight(actual);
		XCTAssertTrue(width <= turnedWidth && turnedWidth - width < 16, @"orientation %d: width %zu", orientation, width);
		XCTAssertTrue(height <= turnedHeight && turnedHeight - height < 16, @"orientation %d: height %zu", orientation, height);

		// The dropped blocks are on some edges; take the corner that fits best.
		NSData *actualPixels = XeeRGBAPixels(actual);
		double best = INFINITY;
		size_t bestX = 0, bestY = 0;
		for (size_t x = 0; x <= turnedWidth - width; x += MAX(turnedWidth - width, 1))
			for (size_t y = 0; y <= turnedHeight - height; y += MAX(turnedHeight - height, 1)) {
				double mean = XeeDistanceOfPixels(actualPixels, XeeCropPixels(turned, turnedWidth, x, y, width, height), XeeJPEGThreshold).meanDifference;
				if (mean < best) {
					best = mean;
					bestX = x;
					bestY = y;
				}
			}
		[self assertPixels:actualPixels closeTo:XeeCropPixels(turned, turnedWidth, bestX, bestY, width, height)
					 label:[NSString stringWithFormat:@"odd size, orientation %d", orientation]];
		CGImageRelease(actual);
	}
}

// Files Xee cannot read, or only partly, must not crash it.
- (void)testBrokenFilesDoNotCrash
{
	// 12 bits per sample: libjpeg in its 8-bit build refuses it.
	XeeJPEGImage *twelveBit = [self loadImageAtPath:[[self class] pathOf:@"monkey12.jpg"]];
	XCTAssertTrue(!twelveBit || [twelveBit failed]);

	for (NSString *name in @[ @"aligned.jpg", @"progressive.jpg", @"testimgari.jpg", @"cmyk.jpg" ]) {
		NSData *data = [NSData dataWithContentsOfFile:[[self class] pathOf:name]];
		for (NSNumber *length in @[ @10, @([data length] / 3), @([data length] / 2), @([data length] - 2) ]) {
			NSData *truncated = [data subdataWithRange:NSMakeRange(0, [length unsignedIntegerValue])];
			XeeJPEGImage *image = [self loadImageFromHandle:[CSMemoryHandle memoryHandleForReadingData:truncated]];
			if (image && ![image failed])
				CGImageRelease([image createCGImage]);
		}
	}
}

@end
