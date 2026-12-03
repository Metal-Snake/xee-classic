//
//  XeePNGLoaderTests.m
//  XeeTests
//
//  Decodes every image of PngSuite (Willem van Schaik's PNG test suite, shipped with
//  libpng in contrib/pngsuite) with XeePNGImage and compares the pixels with
//  pngsuite-reference.txt. The reference holds one line per file: name, width,
//  height and a SHA-256 of the decoded pixels, as made by the libpng 1.2.56 build
//  that Xee used before libpng 1.6. A changed hash means the loader now decodes that
//  file differently; check the image by eye before updating the reference.
//
//  Set XEE_PNG_REFERENCE_OUT to a path to write the current hashes there instead.
//
//  The hashes cover the decoded pixels, not the colour space they are in. Colour
//  management is tested against ImageIO instead: PngSuite's gamma (gAMA) and
//  chromaticity (cHRM) images, and the files in colour/ (made by
//  make_colour_files.swift) with Display P3 and Adobe RGB profiles (iCCP).
//

#import <XCTest/XCTest.h>
#import <CommonCrypto/CommonDigest.h>
#import <XADMaster/CSFileHandle.h>
#import "XeePNGLoader.h"
#import "XeePrefKeys.h"
#import "XeeRenderer.h"
#import "XeeTestHelpers.h"

@interface XeePNGLoaderTests : XCTestCase
@end

@implementation XeePNGLoaderTests

+ (NSString *)suiteDirectory
{
	// The images live next to this source file, so no copy into the test bundle is needed.
	NSString *sourceDirectory = [@__FILE__ stringByDeletingLastPathComponent];
	return [sourceDirectory stringByAppendingPathComponent:@"pngsuite"];
}

+ (NSArray<NSString *> *)suiteFilesWithPrefix:(BOOL)corrupt
{
	NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[self suiteDirectory] error:NULL];
	NSMutableArray *result = [NSMutableArray array];
	for (NSString *name in [names sortedArrayUsingSelector:@selector(compare:)]) {
		if (![[name pathExtension] isEqualToString:@"png"])
			continue;
		// PngSuite names its deliberately broken files with a leading "x".
		if ([name hasPrefix:@"x"] == corrupt)
			[result addObject:name];
	}
	return result;
}

+ (NSString *)colourDirectory
{
	return [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"colour"];
}

// Loads the file completely; returns nil when the loader gave up.
- (XeePNGImage *)loadImageNamed:(NSString *)name
{
	return [self loadImageAtPath:[[[self class] suiteDirectory] stringByAppendingPathComponent:name]];
}

- (XeePNGImage *)loadImageAtPath:(NSString *)path
{
	CSFileHandle *handle = [CSFileHandle fileHandleForReadingAtPath:path];
	XeePNGImage *image = [[[XeePNGImage alloc] initWithHandle:handle] autorelease];
	if (!image)
		return nil;
	while ([image needsLoading])
		[image runLoader];
	return [image failed] ? nil : image;
}

// SHA-256 over the pixel layout and the visible bytes of every row (row padding left out).
- (NSString *)pixelHashOfImage:(XeePNGImage *)image
{
	CGImageRef cgimage = [image createCGImage];
	if (!cgimage)
		return nil;

	CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(cgimage));
	size_t width = CGImageGetWidth(cgimage);
	size_t height = CGImageGetHeight(cgimage);
	size_t bytesPerRow = CGImageGetBytesPerRow(cgimage);
	size_t visibleBytesPerRow = (width * CGImageGetBitsPerPixel(cgimage) + 7) / 8;

	CC_SHA256_CTX context;
	CC_SHA256_Init(&context);
	uint32_t layout[] = { (uint32_t)CGImageGetBitsPerComponent(cgimage),
		(uint32_t)CGImageGetBitsPerPixel(cgimage), (uint32_t)CGImageGetBitmapInfo(cgimage) };
	CC_SHA256_Update(&context, layout, sizeof(layout));
	const uint8_t *bytes = CFDataGetBytePtr(pixels);
	for (size_t row = 0; row < height; row++)
		CC_SHA256_Update(&context, bytes + row * bytesPerRow, (CC_LONG)visibleBytesPerRow);

	unsigned char digest[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256_Final(digest, &context);
	CFRelease(pixels);
	CGImageRelease(cgimage);

	NSMutableString *hex = [NSMutableString string];
	for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++)
		[hex appendFormat:@"%02x", digest[i]];
	return hex;
}

- (void)testPngSuiteMatchesReference
{
	NSArray *files = [[self class] suiteFilesWithPrefix:NO];
	XCTAssertGreaterThan([files count], 100, @"PngSuite images missing in %@", [[self class] suiteDirectory]);

	NSMutableString *current = [NSMutableString string];
	for (NSString *name in files) {
		XeePNGImage *image = [self loadImageNamed:name];
		XCTAssertNotNil(image, @"%@ did not load", name);
		if (!image)
			continue;
		[current appendFormat:@"%@ %d %d %@\n", name, [image width], [image height], [self pixelHashOfImage:image]];
	}

	NSString *output = [[NSProcessInfo processInfo] environment][@"XEE_PNG_REFERENCE_OUT"];
	if (output) {
		[current writeToFile:output atomically:YES encoding:NSUTF8StringEncoding error:NULL];
		return;
	}

	NSString *referencePath = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"pngsuite-reference.txt"];
	NSString *reference = [NSString stringWithContentsOfFile:referencePath encoding:NSUTF8StringEncoding error:NULL];
	XCTAssertNotNil(reference);
	NSArray *expectedLines = [reference componentsSeparatedByString:@"\n"];
	NSArray *currentLines = [current componentsSeparatedByString:@"\n"];
	XCTAssertEqual([currentLines count], [expectedLines count]);
	for (NSUInteger i = 0; i < MIN([currentLines count], [expectedLines count]); i++)
		XCTAssertEqualObjects(currentLines[i], expectedLines[i]);
}

// The bKGD chunk sets the colour behind transparent pixels (white or yellow here) in
// greyscale, RGB and palette images.
- (void)testBackgroundColourFromFile
{
	NSDictionary<NSString *, NSArray<NSNumber *> *> *expected = @{
		@"bgwn6a08.png" : @[ @1, @1, @1 ],
		@"bgyn6a16.png" : @[ @1, @1, @0 ],
		@"tbwn0g16.png" : @[ @1, @1, @1 ],
		@"tbwn3p08.png" : @[ @1, @1, @1 ],
		@"tbyn3p08.png" : @[ @1, @1, @0 ],
	};
	for (NSString *name in expected) {
		XeePNGImage *image = [self loadImageNamed:name];
		NSColor *colour = [[image backgroundColor] colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
		XCTAssertNotNil(colour, @"%@", name);
		XCTAssertEqualWithAccuracy([colour redComponent], [expected[name][0] doubleValue], 0.01, @"%@", name);
		XCTAssertEqualWithAccuracy([colour greenComponent], [expected[name][1] doubleValue], 0.01, @"%@", name);
		XCTAssertEqualWithAccuracy([colour blueComponent], [expected[name][2] doubleValue], 0.01, @"%@", name);
	}
}

// Xee's picture and ImageIO's, both converted to sRGB. Xee keeps 16 bits per channel here
// (by default it strips them to 8, which loses the darkest levels of linear 16-bit images;
// ImageIO keeps them).
- (void)comparePixelsWithImageIOAtPath:(NSString *)path xee:(NSData **)xeePixels imageIO:(NSData **)imageIOPixels
{
	// Only for this file; the argument domain is not saved. It is put back as it was, since
	// removing it leaves the value cached for the following tests.
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSDictionary *arguments = [[[defaults volatileDomainForName:NSArgumentDomain] copy] autorelease];
	NSMutableDictionary *preferences = [NSMutableDictionary dictionaryWithDictionary:arguments ?: @{}];
	preferences[XeePNGStrip16BitKey] = @NO;
	[defaults setVolatileDomain:preferences forName:NSArgumentDomain];
	XeePNGImage *image = [self loadImageAtPath:path];
	[defaults setVolatileDomain:arguments ?: @{} forName:NSArgumentDomain];
	XCTAssertNotNil(image, @"%@", path);

	CGImageRef actual = [image createCGImage];
	CGImageRef expected = XeeCreateImageIOImage(path, NO);
	*xeePixels = *imageIOPixels = nil;
	if (actual && expected && CGImageGetWidth(actual) == CGImageGetWidth(expected) && CGImageGetHeight(actual) == CGImageGetHeight(expected)) {
		*xeePixels = XeeRGBAPixels(actual);
		*imageIOPixels = XeeRGBAPixels(expected);
	}
	XCTAssertNotNil(*xeePixels, @"%@: no picture or a different size", path);
	CGImageRelease(actual);
	CGImageRelease(expected);
}

// Xee uses the ICC profile of a file: its colours, converted to sRGB, are those ImageIO
// shows, in 8 and 16 bits per channel.
- (void)testICCProfileColoursMatchImageIO
{
	for (NSString *name in @[ @"p3.png", @"p3_16bit.png", @"adobergb.png" ]) {
		NSData *xee, *imageIO;
		[self comparePixelsWithImageIOAtPath:[[[self class] colourDirectory] stringByAppendingPathComponent:name] xee:&xee imageIO:&imageIO];
		XCTAssertEqual(XeeDifferentPixels(xee, imageIO), 0, @"%@", name);
	}
}

// Every PngSuite image, converted to sRGB, looks as ImageIO shows it; this covers the
// gamma (g03 to g25) and chromaticity (ccwn) images.
//
// Except for the darkest levels with gamma 2.5 (g25*, a decoding exponent of 0.4, whose
// curve is vertical at black): CoreGraphics flattens the curve of a calibrated colour space
// there, ImageIO builds an ICC profile with the pure curve. Input levels 1 and 2 of 255 come
// out as 71 and 99 instead of 93 and 106; files with such a gamma are very rare.
- (void)testPngSuiteColoursMatchImageIO
{
	for (NSString *name in [[self class] suiteFilesWithPrefix:NO]) {
		NSData *xee, *imageIO;
		[self comparePixelsWithImageIOAtPath:[[[self class] suiteDirectory] stringByAppendingPathComponent:name] xee:&xee imageIO:&imageIO];
		if ([name hasPrefix:@"g25"]) {
			XeePixelDistance distance = XeeDistanceOfPixels(xee, imageIO, 24);
			XCTAssertLessThan(distance.meanDifference, 1.0, @"%@", name);
			XCTAssertEqual(distance.shareAboveThreshold, 0, @"%@", name);
		} else
			XCTAssertEqual(XeeDifferentPixels(xee, imageIO), 0, @"%@", name);
	}
}

// The display tiles hold Display P3: a picture's colours arrive there as ImageIO's picture
// drawn into Display P3, and P3's pure red stays pure red instead of being clipped to
// sRGB's (which is 234, 51, 35 in P3).
- (void)testDisplayTilesKeepWideColours
{
	NSArray *paths = @[
		[[[self class] colourDirectory] stringByAppendingPathComponent:@"p3.png"],
		[[[self class] colourDirectory] stringByAppendingPathComponent:@"adobergb.png"],
		[[[self class] suiteDirectory] stringByAppendingPathComponent:@"basn6a08.png"],
		[[[self class] suiteDirectory] stringByAppendingPathComponent:@"tbrn2c08.png"],
	];
	for (NSString *path in paths) {
		XeePNGImage *image = [self loadImageAtPath:path];
		XCTAssertNotNil(image, @"%@", path);
		int width = [image width], height = [image height];
		NSMutableData *tiles = [NSMutableData dataWithLength:width * height * 4];
		XCTAssertTrue([image convertRows:XeeMakeSpan(0, height) toBGRA:[tiles mutableBytes] bytesPerRow:width * 4], @"%@", path);

		NSMutableData *expected = [NSMutableData dataWithLength:width * height * 4];
		CGImageRef reference = XeeCreateImageIOImage(path, NO);
		CGContextRef context = CGBitmapContextCreate([expected mutableBytes], width, height, 8, width * 4, XeeRendererColorSpace(),
													 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
		CGContextDrawImage(context, CGRectMake(0, 0, width, height), reference);
		CGContextRelease(context);
		CGImageRelease(reference);
		XCTAssertEqual(XeeDifferentPixels(tiles, expected), 0, @"%@", path);
	}

	// The red bar of p3.png, top left, in BGRA.
	XeePNGImage *image = [self loadImageAtPath:paths[0]];
	uint8_t row[192 * 4];
	XCTAssertTrue([image convertRows:XeeMakeSpan(10, 1) toBGRA:row bytesPerRow:sizeof(row)]);
	XCTAssertGreaterThanOrEqual(row[16 * 4 + 2], 253);
	XCTAssertLessThanOrEqual(row[16 * 4 + 1], 2);
	XCTAssertLessThanOrEqual(row[16 * 4 + 0], 2);
}

- (void)testCorruptFilesFailWithoutCrashing
{
	NSArray *files = [[self class] suiteFilesWithPrefix:YES];
	XCTAssertGreaterThan([files count], 10);
	for (NSString *name in files)
		XCTAssertNil([self loadImageNamed:name], @"%@ is broken but loaded", name);
}

@end
