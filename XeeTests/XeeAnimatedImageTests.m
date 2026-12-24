//
//  XeeAnimatedImageTests.m
//  XeeTests
//
//  Tests XeeAnimatedImage with the files in animated/, made by make-animated.py:
//  - frames.png uses every way in which a frame can build on the one before; each frame is
//    compared with frames.rgba, calculated by the rules of the PNG specification;
//  - hidden-picture.png and late.png have the same frames, see the script;
//  - gif.webp is made from a GIF of gif/suite, whose frames are known.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import <XADMaster/CSFileHandle.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeAnimatedImage.h"
#import "XeeImageIOLoader.h"
#import "XeeOrientationSaving.h"
#import "XeePNGLoader.h"
#import "XeeTestHelpers.h"

@interface NSObject (XeeAnimationDecoder)
- (NSTimeInterval)durationOfFrame:(NSInteger)frame;
@end

@interface XeeAnimatedImageTests : XCTestCase
@end

@implementation XeeAnimatedImageTests

- (NSString *)testFile:(NSString *)name
{
	return [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
}

// As Xee opens a file, with the loader it chooses.
- (XeeImage *)load:(NSString *)path
{
	XeeImage *image = [XeeImage imageForFilename:path];
	while ([image needsLoading])
		[image runLoader];
	return image;
}

- (NSArray<NSNumber *> *)durationsOf:(XeeImage *)image
{
	id decoder = object_getIvar(image, class_getInstanceVariable([XeeAnimatedImage class], "decoder"));
	NSMutableArray *durations = [NSMutableArray array];
	for (NSInteger i = 0; i < [image frames]; i++)
		[durations addObject:@(round([decoder durationOfFrame:i] * 1000))];
	return durations;
}

- (NSData *)pixelsOf:(XeeImage *)image
{
	CGImageRef cgimage = [image createCGImage];
	NSData *pixels = XeeRGBAPixels(cgimage);
	CGImageRelease(cgimage);
	return pixels;
}

- (void)testFramesOfPNG
{
	NSData *all = [NSData dataWithContentsOfFile:[self testFile:@"animated/frames.rgba"]];
	const NSUInteger framesize = 32 * 32 * 4;
	NSMutableArray *expected = [NSMutableArray array];
	for (NSUInteger offset = 0; offset < [all length]; offset += framesize) {
		NSMutableData *frame = [[[all subdataWithRange:NSMakeRange(offset, framesize)] mutableCopy] autorelease];
		uint8_t *bytes = [frame mutableBytes];
		for (NSUInteger i = 0; i < framesize; i += 4)
			for (int c = 0; c < 3; c++)
				bytes[i + c] = (bytes[i + c] * bytes[i + 3] + 127) / 255; // premultiplied, as the helper returns them
		[expected addObject:frame];
	}
	XCTAssertEqual([expected count], 6);

	for (NSString *name in @[ @"frames.png", @"hidden-picture.png", @"late.png" ]) {
		XeeImage *image = [self load:[self testFile:[@"animated" stringByAppendingPathComponent:name]]];
		XCTAssertTrue([image isKindOfClass:[XeeAnimatedImage class]], @"%@", name);
		XCTAssertTrue([image loaded] && [image animated], @"%@", name);
		XCTAssertEqual([image frames], 6, @"%@", name);
		XCTAssertEqualObjects([image format], @"PNG");
		// 0 becomes 100 ms, short times stay.
		XCTAssertEqualObjects([self durationsOf:image], (@[ @100, @100, @50, @500, @20, @30 ]), @"%@", name);

		for (NSNumber *frame in @[ @0, @1, @2, @3, @4, @5, @3, @1, @0, @5 ]) {
			[image setFrame:[frame integerValue]];
			XCTAssertEqual([image frame], [frame integerValue]);
			XCTAssertEqual(XeeDifferentPixels([self pixelsOf:image], expected[[frame integerValue]]), 0, @"%@ frame %@", name, frame);
		}
	}
}

- (void)testFramesOfWebP
{
	XeeImage *image = [self load:[self testFile:@"animated/gif.webp"]];
	XCTAssertTrue([image isKindOfClass:[XeeAnimatedImage class]]);
	XCTAssertEqualObjects([image format], @"WebP");
	XCTAssertEqual([image frames], 4);
	XeeImage *gif = [self load:[self testFile:@"gif/suite/animated_loop_variable_delay.gif"]];
	for (NSInteger i = 0; i < 4; i++) {
		[image setFrame:i];
		[gif setFrame:i];
		XCTAssertEqual(XeeDifferentPixels([self pixelsOf:image], [self pixelsOf:gif]), 0, @"frame %ld", (long)i);
	}
}

- (void)testSequenceOfAVIF
{
	XeeImage *image = [self load:[self testFile:@"animated/sequence.avif"]];
	if (!image || [image frames] < 2)
		XCTSkip(@"This macOS does not read AVIF sequences");
	XCTAssertTrue([image isKindOfClass:[XeeAnimatedImage class]]);
	XCTAssertEqualObjects([self durationsOf:image], (@[ @100, @100, @100, @100, @100 ]));
}

// Pictures without animation stay with their own loaders.
- (void)testPicturesWithoutAnimation
{
	XCTAssertTrue([[self load:[self testFile:@"animated/one-frame.png"]] isKindOfClass:[XeePNGImage class]]);
	XCTAssertTrue([[self load:[self testFile:@"pngsuite/basn2c08.png"]] isKindOfClass:[XeePNGImage class]]);
}

- (void)testPlaying
{
	XeeImage *image = [self load:[self testFile:@"animated/frames.png"]];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
	XCTAssertEqual([image frame], 0, @"plays only when told to");

	// The frames start after 0, 100, 200, 250, 750 and 770 ms; the fourth stays longest.
	[image setAnimating:YES];
	NSDate *start = [NSDate date];
	while ([image frame] != 3 && [start timeIntervalSinceNow] > -5)
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
	NSTimeInterval duration = -[start timeIntervalSinceNow];
	XCTAssertGreaterThan(duration, 0.24);
	XCTAssertLessThan(duration, 1);

	// It starts again after the last frame.
	while ([image frame] != 0 && [start timeIntervalSinceNow] > -5)
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
	XCTAssertEqual([image frame], 0);

	[image setAnimating:NO];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
	XCTAssertEqual([image frame], 0);
}

// Saving a turned picture without loss keeps the animation.
- (void)testSavingOrientationKeepsAnimation
{
	NSError *error = nil;
	for (NSString *name in @[ @"frames.png", @"hidden-picture.png" ]) {
		NSData *file = [NSData dataWithContentsOfFile:[self testFile:[@"animated" stringByAppendingPathComponent:name]]];
		NSData *turned = XeeFileWithOrientation(file, XeeRotateCWTransformation, &error);
		XCTAssertNotNil(turned, @"%@: %@", name, error);
		XeeAnimatedImage *image = [[[XeeAnimatedImage alloc] initWithHandle:[CSMemoryHandle memoryHandleForReadingData:turned]] autorelease];
		while ([image needsLoading])
			[image runLoader];
		XCTAssertEqual([image frames], 6, @"%@", name);
		XCTAssertEqual([image correctOrientation], XeeRotateCWTransformation, @"%@", name);
	}
}

// Files cut short or damaged may show less, but must not crash or hang.
- (void)testBrokenFiles
{
	srandom(1);
	for (NSString *name in @[ @"frames.png", @"hidden-picture.png", @"gif.webp", @"sequence.avif" ]) {
		NSData *good = [NSData dataWithContentsOfFile:[self testFile:[@"animated" stringByAppendingPathComponent:name]]];
		for (int round = 0; round < 45; round++) {
			@autoreleasepool {
				NSMutableData *broken = [[good mutableCopy] autorelease];
				if (round % 3 == 0)
					[broken setLength:[good length] * round / 45];
				else
					for (int i = 0; i < 3; i++)
						((uint8_t *)[broken mutableBytes])[12 + random() % ([good length] - 12)] = random();
				XeeImage *image = [XeeImage imageForHandle:[CSMemoryHandle memoryHandleForReadingData:broken]];
				while ([image needsLoading])
					[image runLoader];
				for (NSInteger i = 0; i < MIN([image frames], 8); i++)
					[image setFrame:i];
				CGImageRelease([image createCGImage]);
			}
		}
	}
}

@end
