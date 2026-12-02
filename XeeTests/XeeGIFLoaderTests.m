//
//  XeeGIFLoaderTests.m
//  XeeTests
//
//  Tests XeeGIFImage with three sets of files in gif/:
//
//  - suite/: peterdn/gif-test-suite (BSD-2-Clause, see suite/LICENSE). Every GIF comes
//    with its expected frames as PNG in suite/frames/, made by ImageMagick (coalesced).
//    Every frame Xee shows is compared with them.
//  - edge_cases.gif, written by make_edge_case_gif.py: a comment, delays of 0, 2 and 1
//    hundredths of a second, and "restore to background" where the background index is
//    the transparent index.
//  - truncated copies of the suite files, made at test time: loading them must not crash.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import <XADMaster/CSFileHandle.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeGIFLoader.h"
#import "XeeProperties.h"

@interface XeeGIFLoaderTests : XCTestCase
@end

@implementation XeeGIFLoaderTests

+ (NSString *)gifDirectory
{
	// The files live next to this source file, so no copy into the test bundle is needed.
	return [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"gif"];
}

+ (NSArray<NSString *> *)suiteFiles
{
	NSString *suite = [[self gifDirectory] stringByAppendingPathComponent:@"suite"];
	NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:suite error:NULL];
	NSMutableArray *result = [NSMutableArray array];
	for (NSString *name in [names sortedArrayUsingSelector:@selector(compare:)])
		if ([[name pathExtension] isEqualToString:@"gif"])
			[result addObject:[suite stringByAppendingPathComponent:name]];
	return result;
}

// Loads the image completely; returns nil when the loader could not open it at all.
- (XeeGIFImage *)loadImageFromHandle:(CSHandle *)handle
{
	XeeGIFImage *image = [[[XeeGIFImage alloc] initWithHandle:handle] autorelease];
	if (!image)
		return nil;
	while ([image needsLoading])
		[image runLoader];
	return image;
}

- (XeeGIFImage *)loadImageAtPath:(NSString *)path
{
	return [self loadImageFromHandle:[CSFileHandle fileHandleForReadingAtPath:path]];
}

// The image drawn into premultiplied RGBA8 in sRGB, so different sources compare equal.
static NSData *XeeRGBAPixels(CGImageRef image)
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
static NSInteger XeeDifferentPixels(NSData *actual, NSData *expected)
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

- (NSArray<XeeGIFFrame *> *)framesOfImage:(XeeGIFImage *)image
{
	// -frames returns the count, so read the frame array from the instance variable.
	Ivar framesIvar = class_getInstanceVariable([XeeGIFImage class], "frames");
	return object_getIvar(image, framesIvar);
}

- (void)testSuiteFramesMatchExpected
{
	NSArray *files = [[self class] suiteFiles];
	XCTAssertEqual([files count], 13, @"gif-test-suite files missing");

	NSString *frameDirectory = [[[self class] gifDirectory] stringByAppendingPathComponent:@"suite/frames"];
	for (NSString *path in files) {
		NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
		XeeGIFImage *image = [self loadImageAtPath:path];
		XCTAssertNotNil(image, @"%@", name);
		XCTAssertFalse([image failed], @"%@", name);

		// Expected frames are <name>-<n>.png, or <name>.png for a single frame.
		NSMutableArray *expectedPaths = [NSMutableArray array];
		for (int i = 0;; i++) {
			NSString *framePath = [frameDirectory stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d.png", name, i]];
			if (![[NSFileManager defaultManager] fileExistsAtPath:framePath])
				break;
			[expectedPaths addObject:framePath];
		}
		if ([expectedPaths count] == 0)
			[expectedPaths addObject:[frameDirectory stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]]];

		NSInteger frameCount = [image animated] ? [image frames] : 1;
		XCTAssertEqual(frameCount, (NSInteger)[expectedPaths count], @"%@: number of frames", name);

		// Step forwards through all frames, then backwards: going back clears the canvas
		// and draws the frames again from the first.
		NSInteger comparable = MIN(frameCount, (NSInteger)[expectedPaths count]);
		NSMutableArray *order = [NSMutableArray array];
		for (NSInteger i = 0; i < comparable; i++)
			[order addObject:@(i)];
		for (NSInteger i = comparable - 2; i >= 0; i--)
			[order addObject:@(i)];

		for (NSNumber *step in order) {
			NSInteger index = [step integerValue];
			if ([image animated])
				[image setFrame:index];
			CGImageRef actualImage = [image createCGImage];
			NSImage *expectedImage = [[[NSImage alloc] initWithContentsOfFile:expectedPaths[index]] autorelease];
			CGImageRef expectedCGImage = [expectedImage CGImageForProposedRect:NULL context:nil hints:nil];
			XCTAssertEqual(CGImageGetWidth(actualImage), CGImageGetWidth(expectedCGImage), @"%@ frame %ld", name, (long)index);
			XCTAssertEqual(CGImageGetHeight(actualImage), CGImageGetHeight(expectedCGImage), @"%@ frame %ld", name, (long)index);
			if (CGImageGetWidth(actualImage) == CGImageGetWidth(expectedCGImage) &&
				CGImageGetHeight(actualImage) == CGImageGetHeight(expectedCGImage)) {
				NSInteger different = XeeDifferentPixels(XeeRGBAPixels(actualImage), XeeRGBAPixels(expectedCGImage));
				XCTAssertEqual(different, 0, @"%@ frame %ld: pixels differ", name, (long)index);
			}
			CGImageRelease(actualImage);
		}
	}
}

- (void)testEdgeCases
{
	NSString *path = [[[self class] gifDirectory] stringByAppendingPathComponent:@"edge_cases.gif"];
	XeeGIFImage *image = [self loadImageAtPath:path];
	XCTAssertNotNil(image);
	XCTAssertEqual([image frames], 3);

	// Delays are in hundredths of a second; 0 and 1 are played as 10 (as browsers and
	// ImageIO do), 2 stays 2.
	NSArray *frames = [self framesOfImage:image];
	XCTAssertEqual([frames[0] time], 10);
	XCTAssertEqual([frames[1] time], 2);
	XCTAssertEqual([frames[2] time], 10);

	// The comment extension shows up under "File comments".
	NSString *comment = nil;
	for (XeePropertyItem *item in [image properties])
		if ([[item identifier] isEqualToString:@"common.comments"])
			comment = [(XeePropertyItem *)[[item value] firstObject] value];
	XCTAssertEqualObjects(comment, @"Hello from Xee");

	// Frame 1 draws a blue 2x2 square at (1,1) and is disposed with "restore to
	// background"; the background index is its transparent index, so the square becomes
	// transparent. Frame 2 then draws one green pixel at (0,0).
	[image setFrame:2];
	CGImageRef cgimage = [image createCGImage];
	NSData *pixels = XeeRGBAPixels(cgimage);
	CGImageRelease(cgimage);
	const uint8_t *p = [pixels bytes];
	XCTAssertTrue(p[0] == 0 && p[1] == 255 && p[2] == 0 && p[3] == 255, @"(0,0) should be green");
	XCTAssertEqual(p[(1 * 4 + 1) * 4 + 3], 0, @"(1,1) should be transparent");
	XCTAssertEqual(p[(2 * 4 + 2) * 4 + 3], 0, @"(2,2) should be transparent");
	XCTAssertTrue(p[(3 * 4 + 3) * 4] == 255 && p[(3 * 4 + 3) * 4 + 3] == 255, @"(3,3) should stay red");
}

- (void)testTruncatedFilesDoNotCrash
{
	NSMutableArray *files = [NSMutableArray arrayWithArray:[[self class] suiteFiles]];
	[files addObject:[[[self class] gifDirectory] stringByAppendingPathComponent:@"edge_cases.gif"]];

	for (NSString *path in files) {
		NSData *data = [NSData dataWithContentsOfFile:path];
		// Cut in the header, in the middle and just before the end.
		for (NSNumber *length in @[ @10, @([data length] / 2), @([data length] - 1) ]) {
			NSData *truncated = [data subdataWithRange:NSMakeRange(0, [length unsignedIntegerValue])];
			XeeGIFImage *image = [self loadImageFromHandle:[CSMemoryHandle memoryHandleForReadingData:truncated]];
			if (image && ![image failed] && [image animated]) {
				// Stepping through whatever frames were read must work too.
				for (NSInteger i = 0; i < [image frames]; i++)
					[image setFrame:i];
			}
		}
	}
}

@end
