//
//  XeeOrientationSavingTests.m
//  XeeTests
//
//  Saving turned PNG, TIFF and HEIC files by changing only the orientation in the file.
//

#import <XCTest/XCTest.h>
#include <zlib.h>
#import "XeeImage.h"
#import "XeeImageIOLoader.h"
#import "XeeOrientationSaving.h"
#import "XeePNGLoader.h"
#import "XeePrefKeys.h"
#import "XeeTestHelpers.h"
#import <XADMaster/CSFileHandle.h>

@interface XeeOrientationSavingTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeOrientationSavingTests

- (void)setUp
{
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	[self useOrientation:YES];
}

- (void)tearDown
{
	[[NSUserDefaults standardUserDefaults] removeVolatileDomainForName:NSArgumentDomain];
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
}

// For this test process only, the argument domain is not saved.
- (void)useOrientation:(BOOL)use
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults removeVolatileDomainForName:NSArgumentDomain];
	[defaults setVolatileDomain:@{ XeeUseOrientationKey : @(use) } forName:NSArgumentDomain];
}

#pragma mark Making files

// 24 x 16 pixels without any symmetry
- (CGImageRef)createPicture CF_RETURNS_RETAINED
{
	CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, 24, 16, 8, 0, srgb, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
	CGContextSetRGBFillColor(context, 1, 1, 1, 1);
	CGContextFillRect(context, CGRectMake(0, 0, 24, 16));
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(0, 0, 12, 4));
	CGContextSetRGBFillColor(context, 0, 0, 1, 1);
	CGContextFillRect(context, CGRectMake(16, 8, 8, 8));
	CGImageRef picture = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	CGColorSpaceRelease(srgb);
	return picture;
}

- (NSData *)fileOfType:(NSString *)type pictures:(int)count properties:(NSDictionary *)properties
{
	NSMutableData *file = [NSMutableData data];
	CGImageDestinationRef destination = CGImageDestinationCreateWithData((CFMutableDataRef)file, (CFStringRef)type, count, NULL);
	CGImageRef picture = [self createPicture];
	for (int i = 0; i < count; i++)
		CGImageDestinationAddImage(destination, picture, (CFDictionaryRef)properties);
	CGImageRelease(picture);
	XCTAssertTrue(CGImageDestinationFinalize(destination), @"%@", type);
	CFRelease(destination);
	return file;
}

- (NSData *)chunk:(const char *)type contents:(NSData *)contents
{
	NSMutableData *chunk = [NSMutableData data];
	uint32_t length = CFSwapInt32HostToBig((uint32_t)[contents length]);
	[chunk appendBytes:&length length:4];
	[chunk appendBytes:type length:4];
	[chunk appendData:contents];
	uint32_t checksum = CFSwapInt32HostToBig((uint32_t)crc32(0, (const Bytef *)[chunk bytes] + 4, (uInt)[chunk length] - 4));
	[chunk appendBytes:&checksum length:4];
	return chunk;
}

- (NSData *)xmpWithOrientation:(int)orientation
{
	NSString *xmp = [NSString stringWithFormat:@"<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">"
											   @"<rdf:Description rdf:about=\"\" xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\" tiff:Orientation=\"%d\"/></rdf:RDF></x:xmpmeta>",
											   orientation];
	return [xmp dataUsingEncoding:NSUTF8StringEncoding];
}

- (NSData *)xmpChunkWithOrientation:(int)orientation
{
	NSMutableData *contents = [NSMutableData dataWithBytes:"XML:com.adobe.xmp\0\0\0\0" length:22];
	[contents setLength:22];
	[contents appendData:[self xmpWithOrientation:orientation]];
	return [self chunk:"iTXt" contents:contents];
}

// EXIF data with an orientation and, after it, a second directory for a thumbnail with
// another one, which must not be mixed up
- (NSData *)exifChunkWithOrientation:(uint8_t)orientation
{
	uint8_t exif[] = {'M', 'M', 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0, 0, 0, 0, 26,
					  0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, 5, 0, 0, 0, 0, 0, 0};
	return [self chunk:"eXIf" contents:[NSData dataWithBytes:exif length:sizeof(exif)]];
}

// A PNG with additional chunks before and after the pixels
- (NSData *)pngWithChunksBefore:(NSArray *)before after:(NSArray *)after
{
	NSData *plain = [self fileOfType:@"public.png" pictures:1 properties:nil];
	NSMutableData *png = [NSMutableData dataWithData:[plain subdataWithRange:NSMakeRange(0, 8)]];
	for (NSData *chunk in [self chunksOfPNG:plain]) {
		NSString *type = [self typeOfChunk:chunk];
		if ([type isEqual:@"IDAT"])
			for (NSData *added in before)
				[png appendData:added];
		if ([type isEqual:@"IEND"])
			for (NSData *added in after)
				[png appendData:added];
		if ([@[ @"IHDR", @"IDAT", @"IEND" ] containsObject:type])
			[png appendData:chunk];
	}
	return png;
}

- (NSArray *)chunksOfPNG:(NSData *)png
{
	NSMutableArray *chunks = [NSMutableArray array];
	NSUInteger position = 8;
	while (position + 12 <= [png length]) {
		uint32_t length;
		[png getBytes:&length range:NSMakeRange(position, 4)];
		NSUInteger size = CFSwapInt32BigToHost(length) + 12;
		NSData *chunk = [png subdataWithRange:NSMakeRange(position, size)];
		uint32_t checksum;
		[chunk getBytes:&checksum range:NSMakeRange(size - 4, 4)];
		XCTAssertEqual(CFSwapInt32BigToHost(checksum), (uint32_t)crc32(0, (const Bytef *)[chunk bytes] + 4, (uInt)size - 8));
		[chunks addObject:chunk];
		position += size;
	}
	return chunks;
}

- (NSString *)typeOfChunk:(NSData *)chunk
{
	return [[[NSString alloc] initWithBytes:(const char *)[chunk bytes] + 4 length:4 encoding:NSASCIIStringEncoding] autorelease];
}

// A TIFF without an orientation, with one entry before and one after its place, a second
// directory if asked for, and an odd length
- (NSData *)smallTIFFBigEndian:(BOOL)bigendian
{
	NSMutableData *tiff = [NSMutableData dataWithBytes:bigendian ? "MM" : "II" length:2];
	__block NSMutableData *target = tiff;
	void (^add)(uint32_t, int) = ^(uint32_t value, int size) {
		for (int i = 0; i < size; i++) {
			uint8_t byte = value >> 8 * (bigendian ? size - 1 - i : i);
			[target appendBytes:&byte length:1];
		}
	};
	void (^entry)(int, int, uint32_t) = ^(int tag, int type, uint32_t value) {
		add(tag, 2);
		add(type, 2);
		add(1, 4);
		add(value, type == 3 ? 2 : 4);
		if (type == 3)
			add(0, 2);
	};
	add(42, 2);
	add(8, 4);
	add(9, 2);
	entry(256, 3, 5); // width
	entry(257, 3, 3); // height
	entry(258, 3, 8); // bits
	entry(259, 3, 1); // not compressed
	entry(262, 3, 1); // 0 is black
	entry(273, 4, 122); // the pixels start after the directory
	entry(277, 3, 1); // samples
	entry(278, 3, 3); // rows
	entry(279, 4, 15); // bytes
	add(0, 4);
	for (int i = 0; i < 15; i++)
		add(i * 16, 1);
	return tiff;
}

#pragma mark Reading files

- (NSString *)write:(NSData *)file name:(NSString *)name
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	XCTAssertTrue([file writeToFile:path atomically:NO]);
	return path;
}

- (XeeImage *)load:(NSString *)path
{
	Class class = [[path pathExtension] isEqual:@"png"] ? [XeePNGImage class] : [XeeImageIOImage class];
	XeeImage *image = [[[class alloc] initWithHandle:[CSFileHandle fileHandleForReadingAtPath:path]] autorelease];
	while ([image needsLoading])
		[image runLoader];
	XCTAssertFalse(!image || [image failed], @"%@", path);
	return image;
}

- (int)imageIOOrientationOfFile:(NSData *)file
{
	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)file, NULL);
	NSDictionary *properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
	CFRelease(source);
	return [properties[(id)kCGImagePropertyOrientation] intValue];
}

- (NSData *)pixelsOfFile:(NSData *)file
{
	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)file, NULL);
	CGImageRef picture = CGImageSourceCreateImageAtIndex(source, 0, NULL);
	CFRelease(source);
	XCTAssertTrue(picture != NULL);
	if (!picture)
		return nil;
	NSData *pixels = XeeRGBAPixels(picture);
	CGImageRelease(picture);
	return pixels;
}

#pragma mark Tests

- (void)testAllOrientationsInAllFormats
{
	NSDictionary *files = @{
		@"plain.png" : [self fileOfType:@"public.png" pictures:1 properties:nil],
		@"turned.png" : [self pngWithChunksBefore:@[ [self exifChunkWithOrientation:6] ] after:@[]],
		@"plain.tiff" : [self smallTIFFBigEndian:YES],
		@"little.tiff" : [self smallTIFFBigEndian:NO],
		@"turned.tiff" : [self fileOfType:@"public.tiff" pictures:1 properties:@{ (id)kCGImagePropertyOrientation : @6 }],
		@"plain.heic" : [self fileOfType:@"public.heic" pictures:1 properties:nil],
		@"turned.heic" : [self fileOfType:@"public.heic" pictures:1 properties:@{ (id)kCGImagePropertyOrientation : @6 }],
	};
	for (NSString *name in files) {
		NSData *file = files[name];
		for (int orientation = 1; orientation <= 8; orientation++) {
			NSString *path = [self write:file name:name];
			XeeImage *image = [self load:path];
			XCTAssertEqual([image correctOrientation] > 1, [name hasPrefix:@"turned"], @"%@", name);
			[image setOrientation:orientation];
			XCTAssertEqual([image losslessSaveFlags] & XeeCanSaveLosslesslyFlag, XeeCanSaveLosslesslyFlag, @"%@", name);
			XCTAssertEqualObjects([image losslessExtension], [name pathExtension]);
			XCTAssertEqualObjects([image losslessFormat], [[name pathExtension] uppercaseString]);
			XCTAssertTrue([image losslessSaveTo:path flags:0], @"%@ %d", name, orientation);

			NSData *saved = [NSData dataWithContentsOfFile:path];
			XCTAssertEqual([self imageIOOrientationOfFile:saved], orientation, @"%@", name);
			XCTAssertEqualObjects([self pixelsOfFile:saved], [self pixelsOfFile:file], @"%@ %d", name, orientation);
			XCTAssertEqual((int)[[self load:path] orientation], orientation, @"%@", name);
		}
	}
}

// Everything but the orientation stays as it is.
- (void)testPNGKeepsOtherChunks
{
	NSData *private = [self chunk:"prVt" contents:[@"private" dataUsingEncoding:NSUTF8StringEncoding]];
	NSData *text = [self chunk:"tEXt" contents:[NSData dataWithBytes:"Comment\0after" length:13]];
	NSData *file = [self pngWithChunksBefore:@[ private, [self xmpChunkWithOrientation:3], [self exifChunkWithOrientation:6] ] after:@[ text ]];
	NSMutableData *withrest = [[file mutableCopy] autorelease];
	[withrest appendBytes:"rest" length:4];
	NSMutableData *expected = [NSMutableData dataWithData:[file subdataWithRange:NSMakeRange(0, 33)]];
	[expected appendData:[self exifChunkWithOrientation:8]];
	[expected appendData:private];
	[expected appendData:[self xmpChunkWithOrientation:8]];
	for (NSData *chunk in [self chunksOfPNG:file])
		if ([@[ @"IDAT", @"tEXt", @"IEND" ] containsObject:[self typeOfChunk:chunk]])
			[expected appendData:chunk];
	[expected appendBytes:"rest" length:4];
	XCTAssertEqualObjects(XeeFileWithOrientation(withrest, XeeRotateCCWTransformation, NULL), expected);
}

- (void)testPNGOrientationIsReadLikeImageIO
{
	NSData *exif = [self exifChunkWithOrientation:6], *xmp = [self xmpChunkWithOrientation:3];
	NSArray *files = @[
		[self pngWithChunksBefore:@[ exif, xmp ] after:@[]],
		[self pngWithChunksBefore:@[ xmp, exif ] after:@[]],
		[self pngWithChunksBefore:@[ xmp ] after:@[]],
		[self pngWithChunksBefore:@[] after:@[ exif ]],
		[self pngWithChunksBefore:@[] after:@[ xmp ]],
	];
	for (NSData *file in files) {
		int expected = MAX([self imageIOOrientationOfFile:file], 1);
		XeeImage *image = [self load:[self write:file name:@"read.png"]];
		XCTAssertEqual(MAX((int)[image orientation], 1), expected, @"%lu", [files indexOfObject:file]);
	}
	[self useOrientation:NO];
	XCTAssertLessThanOrEqual((int)[[self load:[self write:files[0] name:@"off.png"]] orientation], 1);
}

- (void)testMissingAndWrongOrientations
{
	XeeImage *image = [self load:[self write:[self pngWithChunksBefore:@[] after:@[]] name:@"a.png"]];
	[image resetTransformations];
	XCTAssertEqual([image orientation], XeeNoTransformation);
	[image setCorrectOrientation:9];
	XCTAssertEqual([image correctOrientation], XeeUnknownTransformation);
	XCTAssertEqual([image orientation], XeeNoTransformation);
}

- (void)testTIFFChangesOnlyTheOrientation
{
	NSData *file = [self smallTIFFBigEndian:YES];
	NSData *turned = XeeFileWithOrientation(file, XeeRotateCWTransformation, NULL);
	// a longer directory at the end, at an even offset
	XCTAssertEqual([turned length], [file length] + [file length] % 2 + 2 + 10 * 12 + 4);
	XCTAssertEqualObjects([turned subdataWithRange:NSMakeRange(8, [file length] - 8)], [file subdataWithRange:NSMakeRange(8, [file length] - 8)]);

	// in place the next time
	NSData *again = XeeFileWithOrientation(turned, XeeRotate180Transformation, NULL);
	XCTAssertEqual([again length], [turned length]);
	NSUInteger different = 0;
	for (NSUInteger i = 0; i < [again length]; i++)
		different += ((const uint8_t *)[again bytes])[i] != ((const uint8_t *)[turned bytes])[i];
	XCTAssertEqual(different, 1u);
}

- (void)testNotOfferedWhereItWouldNotWork
{
	NSString *path = [self write:[self fileOfType:@"public.png" pictures:1 properties:nil] name:@"a.png"];
	XeeImage *image = [self load:path];
	XCTAssertNotEqual([image losslessSaveFlags], 0u);
	[image setCroppingRect:NSMakeRect(2, 2, 8, 8)];
	XCTAssertEqual([image losslessSaveFlags], 0u, @"cropped");

	XeeImage *tiff = [self load:[self write:[self smallTIFFBigEndian:NO] name:@"b.tiff"]];
	XCTAssertNotEqual([tiff losslessSaveFlags], 0u);
	[tiff setCroppingRect:NSMakeRect(1, 1, 2, 2)];
	XCTAssertEqual([tiff losslessSaveFlags], 0u, @"cropped");

	XeeImage *pages = [self load:[self write:[self fileOfType:@"public.tiff" pictures:2 properties:nil] name:@"c.tiff"]];
	XCTAssertEqual([pages losslessSaveFlags], 0u, @"several pages");
	XeeImage *gif = [self load:[self write:[self fileOfType:@"com.compuserve.gif" pictures:1 properties:nil] name:@"d.gif"]];
	XCTAssertEqual([gif losslessSaveFlags], 0u, @"no orientation in the format");

	[self useOrientation:NO];
	XCTAssertEqual([[self load:path] losslessSaveFlags], 0u, @"Xee would not show it");
	XCTAssertTrue(XeeIsBigTIFF([NSData dataWithBytes:"II+\0" length:4]));
	XCTAssertFalse(XeeIsBigTIFF([self smallTIFFBigEndian:YES]));
}

// Cut off and damaged files either fail or give a file ImageIO can read.
- (void)testBrokenFiles
{
	NSArray *files = @[
		[self pngWithChunksBefore:@[ [self xmpChunkWithOrientation:3], [self exifChunkWithOrientation:6] ] after:@[]],
		[self smallTIFFBigEndian:YES],
		XeeFileWithOrientation([self smallTIFFBigEndian:NO], XeeRotateCWTransformation, NULL),
	];
	for (NSData *file in files) {
		for (NSUInteger length = 0; length < [file length]; length++) {
			@autoreleasepool {
				NSError *error = nil;
				NSData *cut = [NSData dataWithData:[file subdataWithRange:NSMakeRange(0, length)]];
				if (!XeeFileWithOrientation(cut, XeeRotateCWTransformation, &error))
					XCTAssertNotNil(error);
			}
		}
		for (NSUInteger position = 0; position < [file length]; position++) {
			@autoreleasepool {
				NSMutableData *damaged = [[file mutableCopy] autorelease];
				((uint8_t *)[damaged mutableBytes])[position] = 0xff;
				NSData *result = XeeFileWithOrientation(damaged, XeeRotateCWTransformation, NULL);
				if (result)
					XCTAssertEqual([self imageIOOrientationOfFile:result], 6);
			}
		}
	}
}

- (void)testFailedSavingKeepsTheFile
{
	NSData *file = [self pngWithChunksBefore:@[] after:@[]];
	NSString *path = [self write:file name:@"a.png"];
	XeeImage *image = [self load:path];
	[image setOrientation:XeeRotateCWTransformation];
	XCTAssertFalse([image losslessSaveTo:[folder stringByAppendingPathComponent:@"missing/a.png"] flags:0]);
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:path], file);
	XCTAssertTrue([image losslessSaveTo:path flags:0], @"it can be tried again");
}

@end
