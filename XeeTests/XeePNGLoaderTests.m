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

#import <XCTest/XCTest.h>
#import <CommonCrypto/CommonDigest.h>
#import <XADMaster/CSFileHandle.h>
#import "XeePNGLoader.h"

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

// Loads the file completely; returns nil when the loader gave up.
- (XeePNGImage *)loadImageNamed:(NSString *)name
{
	NSString *path = [[[self class] suiteDirectory] stringByAppendingPathComponent:name];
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

- (void)testCorruptFilesFailWithoutCrashing
{
	NSArray *files = [[self class] suiteFilesWithPrefix:YES];
	XCTAssertGreaterThan([files count], 10);
	for (NSString *name in files)
		XCTAssertNil([self loadImageNamed:name], @"%@ is broken but loaded", name);
}

@end
