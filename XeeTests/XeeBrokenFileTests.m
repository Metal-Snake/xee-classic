//
//  XeeBrokenFileTests.m
//  XeeTests
//
//  Loads broken files with Xee's own loaders: sizes, offsets and lengths that lead outside of
//  a buffer, backwards or round in circles. broken/ is written by make_broken_files.py there.
//
//  A plain run notices crashes, endless loops (as a test that never ends) and wrong results.
//  To see every access out of bounds, run the tests with AddressSanitizer:
//  xcodebuild test -scheme Xee -destination 'platform=macOS' -enableAddressSanitizer YES
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <XADMaster/CSFileHandle.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeBitmapImage.h"
#import "XeeDirectorySource.h"
#import "XeeFSRef.h"
#import "XeeILBMLoader.h"
#import "XeeIPTCParser.h"
#import "XeeJPEGLoader.h"
#import "XeePrefKeys.h"
#import "XeeProperties.h"

NSDictionary *CSParseDSStore(NSString *filename);

@interface XeeILBMImage (Testing)
- (void)animate:(NSTimer *)timer;
@end

// XeePDFSource and XeeSWFSource, whose headers need the parsers' own headers.
@interface XeeListSource (Testing)
- (id)initWithFile:(NSString *)filename;
@end

@interface XeeBrokenFileTests : XCTestCase
@end

@implementation XeeBrokenFileTests

+ (NSString *)pathOf:(NSString *)name
{
	return [[[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"broken"] stringByAppendingPathComponent:name];
}

// Loads a file with the given loader, without trying the others. Returns nil when the loader
// could not open it at all.
- (XeeImage *)load:(NSString *)name with:(NSString *)className
{
	NSString *path = [[self class] pathOf:name];
	CSHandle *handle = [CSFileHandle fileHandleForReadingAtPath:path];
	XCTAssertNotNil(handle, @"%@", name);

	Class imageClass = NSClassFromString(className);
	NSData *block = [handle readDataOfLengthAtMost:4096];
	[handle seekToFileOffset:0];
	if (![imageClass canOpenFile:path firstBlock:block attributes:nil])
		return nil;

	XeeImage *image = [[[imageClass alloc] initWithHandle:handle ref:[XeeFSRef refForPath:path] attributes:@{}] autorelease];
	while (image && [image needsLoading])
		[image runLoader];
	return image;
}

- (void)testGoodFilesLoad
{
	NSDictionary *files = @{
		@"ilbm_good.iff" : @"XeeILBMImage",
		@"maya_good.iff" : @"XeeMayaImage",
		@"pnm_good.pgm" : @"XeePNMImage",
		@"pcx_good.pcx" : @"XeePCXImage",
		@"pict_good.pict" : @"XeePhotoshopPICTImage",
		@"psd_good.psd" : @"XeePhotoshopImage",
	};
	for (NSString *name in files)
		XCTAssertTrue([[self load:name with:files[name]] loaded], @"%@", name);
}

- (void)testUnusableFilesFail
{
	NSDictionary *files = @{
		@"maya_tile_outside.iff" : @"XeeMayaImage",
		@"maya_tile_outside_rle.iff" : @"XeeMayaImage",
		@"pnm_huge_width.pgm" : @"XeePNMImage",
		@"pnm_overflowing_number.pgm" : @"XeePNMImage",
		@"pnm_no_number.pgm" : @"XeePNMImage",
		@"pnm_maximum_0.pgm" : @"XeePNMImage",
		@"pcx_many_planes.pcx" : @"XeePCXImage",
		@"pcx_0_bits.pcx" : @"XeePCXImage",
		@"xpm_0_characters.xpm" : @"XeeXPMImage",
		@"xbm_huge.xbm" : @"XeeXBMImage",
		@"dreamcast_large_palette.pvr" : @"XeeDreamcastImage",
	};
	for (NSString *name in files)
		XCTAssertFalse([[self load:name with:files[name]] loaded], @"%@", name);
}

// Broken in a detail only: the picture itself still shows.
- (void)testFilesWithBrokenDetailsLoad
{
	NSDictionary *files = @{
		@"ilbm_transparent_index.iff" : @"XeeILBMImage",
		@"ilbm_no_aspect.iff" : @"XeeILBMImage",
		@"ilbm_drng_gap.iff" : @"XeeILBMImage",
		@"psd_resource_backwards.psd" : @"XeePhotoshopImage",
		@"psd_empty_annotation.psd" : @"XeePhotoshopImage",
		@"dreamcast_small_palette.pvr" : @"XeeDreamcastImage",
	};
	for (NSString *name in files) {
		XeeImage *image = [self load:name with:files[name]];
		XCTAssertTrue([image loaded], @"%@", name);
		XCTAssertGreaterThan([image height], 0, @"%@", name);
	}

	// These go to ImageIO, whose verdict depends on the version of macOS.
	for (NSString *name in @[ @"pict_rectangle_outside.pict", @"pict_negative_rectangle.pict" ])
		[self load:name with:@"XeePhotoshopPICTImage"];
	[self load:@"psd_indexed_1_bit.psd" with:@"XeePhotoshopImage"];
}

- (void)assertColourOf:(XeeImage *)image isRed:(int)red green:(int)green blue:(int)blue name:(NSString *)name
{
	XCTAssertTrue([image loaded], @"%@", name);
	XeeBitmapImage *bitmap = (XeeBitmapImage *)([image respondsToSelector:@selector(currentSubImage)] ? [(XeeMultiImage *)image currentSubImage] : image);
	int depth = (int)[bitmap bitsPerComponentForCGImage] / 8;
	XCTAssertGreaterThan(depth, 0);
	const int expected[3] = {red, green, blue};
	const uint8_t *data = [bitmap data];
	for (NSInteger y = 0; y < [bitmap height]; y++)
		for (NSInteger x = 0; x < [bitmap width]; x++)
			for (int byte = 0; byte < 3 * depth; byte++)
				if (data[y * [bitmap bytesPerRow] + x * 3 * depth + byte] != expected[byte / depth]) {
					XCTFail(@"%@: wrong colour at %ld, %ld", name, (long)x, (long)y);
					return;
				}
}

// Valid Photoshop files in the usual layouts, which Xee must read itself.
- (void)testPhotoshop
{
	for (NSString *name in @[ @"psd_rgb_plain.psd", @"psd_rgb_packed.psd", @"psd_rgb16.psd", @"psd_wide.psd", @"psd_layers.psd" ])
		[self assertColourOf:[self load:name with:@"XeePhotoshopImage"] isRed:0xc0 green:0x60 blue:0x20 name:name];
	XCTAssertTrue([[self load:@"psd_grey_packed.psd" with:@"XeePhotoshopImage"] loaded]);

	// The merged picture and the one layer that can be shown.
	XeeImage *layers = [self load:@"psd_layers.psd" with:@"XeePhotoshopImage"];
	XCTAssertEqual([layers frames], 2);
	[layers setFrame:1];
	XCTAssertEqual([layers width], 6);
	[self assertColourOf:layers isRed:0x10 green:0x20 blue:0x30 name:@"layer"];
}

// Valid files that were shown with wrong colours, or not at all.
- (void)testPixels
{
	XeeBitmapImage *(^bitmap)(XeeImage *) = ^(XeeImage *image) {
		XCTAssertTrue([image loaded]);
		return (XeeBitmapImage *)([image respondsToSelector:@selector(currentSubImage)] ? [(XeeMultiImage *)image currentSubImage] : image);
	};

	const uint8_t *data = [bitmap([self load:@"pnm_bitmap.pbm" with:@"XeePNMImage"]) data];
	XCTAssertEqual(data[0], 0);
	XCTAssertEqual(data[1], 255);

	// 16-bit samples are kept in the byte order of the Mac.
	const uint16_t *data16 = (const uint16_t *)[bitmap([self load:@"pnm_grey16.pgm" with:@"XeePNMImage"]) data];
	XCTAssertEqual(data16[0], 0x1234);
	XCTAssertEqual(data16[1], 0xfedc);
	data16 = (const uint16_t *)[bitmap([self load:@"pnm_rgb16.ppm" with:@"XeePNMImage"]) data];
	XCTAssertEqual(data16[0], 0x1234);
	XCTAssertEqual(data16[1], 0x5678);
	XCTAssertEqual(data16[2], 0xfedc);

	XeeListSource *pdf = [self startedSource:@"XeePDFSource" file:@"pdf_grey16.pdf"];
	NSArray *entries = object_getIvar(pdf, class_getInstanceVariable([XeeListSource class], "entries"));
	XeeImage *picture = [(XeeListEntry *)[entries firstObject] image];
	while (picture && [picture needsLoading])
		[picture runLoader];
	data16 = (const uint16_t *)[bitmap(picture) data];
	XCTAssertEqual(data16[0], 0x1234);
	XCTAssertEqual(data16[1], 0xfedc);

	XeeBitmapImage *pcx = bitmap([self load:@"pcx_version_3.pcx" with:@"XeePCXImage"]);
	const uint8_t blue[3] = {0, 0, 170}, white[3] = {255, 255, 255}, black[3] = {0, 0, 0};
	XCTAssertEqual(memcmp([pcx data], blue, 3), 0);
	XCTAssertEqual(memcmp([pcx data] + [pcx bytesPerRow], white, 3), 0);
	pcx = bitmap([self load:@"pcx_version_3_mono.pcx" with:@"XeePCXImage"]);
	XCTAssertEqual(memcmp([pcx data], black, 3), 0);
	XCTAssertEqual(memcmp([pcx data] + [pcx bytesPerRow], white, 3), 0);

	const uint32_t *pixels = (const uint32_t *)[bitmap([self load:@"xpm_comments.xpm" with:@"XeeXPMImage"]) data];
	XCTAssertEqual(pixels[0], XeeMakeNRGB8(0xff, 0, 0));
	XCTAssertEqual(pixels[1], XeeMakeNRGB8(0, 0, 0xff));

	XeeImage *pict = [self load:@"pict_no_header.pict" with:@"XeePhotoshopPICTImage"];
	XCTAssertTrue([pict loaded]);
	XCTAssertEqual([pict width], 8);
	XCTAssertEqual([pict height], 8);
}

- (void)testIPTC
{
	// Two bylines and two keywords, taking turns, with "é" as Latin-1 and as UTF-8.
	const char iptc[] = "\x1c\2\x50\0\2A\xe9" "\x1c\2\x19\0\1k" "\x1c\2\x50\0\3B\xc3\xa9" "\x1c\2\x19\0\1l";
	CSHandle *handle = [CSMemoryHandle memoryHandleForReadingData:[NSData dataWithBytes:iptc length:sizeof(iptc) - 1]];
	NSArray *sections = [[[[XeeIPTCParser alloc] initWithHandle:handle] autorelease] propertyArray];
	NSArray<XeePropertyItem *> *items = [(XeePropertyItem *)sections[0] value];
	XCTAssertEqualObjects([items valueForKey:@"value"], (@[ @"A\u00e9", @"B\u00e9", @"k", @"l" ]));
	XCTAssertEqualObjects([items valueForKey:@"label"], (@[ @"Byline:", @"", @"Keywords:", @"" ]));
	XCTAssertEqual([items[1] heading], items[0]);
	XCTAssertEqual([items[3] heading], items[2]);
}

- (void)testColourCycling
{
	for (NSString *name in @[ @"ilbm_second_header.iff", @"ilbm_zero_interval.iff" ]) {
		XeeILBMImage *image = (XeeILBMImage *)[self load:name with:@"XeeILBMImage"];
		XCTAssertTrue([image loaded], @"%@", name);
		XCTAssertEqual([image width], 16, @"%@", name);
		XCTAssertTrue([image animated], @"%@", name);
		for (int tick = 0; tick < 100; tick++)
			[image animate:nil];
	}
}

- (void)testBitmapSizes
{
	XeeBitmapImage *(^bitmap)(NSInteger, NSInteger) = ^(NSInteger width, NSInteger height) {
		return [[[XeeBitmapImage alloc] initWithType:XeeBitmapTypeRGB16 width:width height:height] autorelease];
	};
	XCTAssertNotNil(bitmap(10, 10));
	XCTAssertNil(bitmap(-1, 10));
	XCTAssertNil(bitmap(10, -1));
	XCTAssertNil(bitmap(-10, -10));
	XCTAssertNil(bitmap(0x7fffffff, 1));
	XCTAssertNil(bitmap(NSIntegerMax, 2));
}

- (XeeListSource *)startedSource:(NSString *)className file:(NSString *)name
{
	XeeListSource *source = [[[NSClassFromString(className) alloc] initWithFile:[[self class] pathOf:name]] autorelease];
	XCTAssertNotNil(source, @"%@", name);
	[source start];
	return source;
}

- (void)testPDFAndSWF
{
	XCTAssertEqual([[self startedSource:@"XeePDFSource" file:@"pdf_good.pdf"] numberOfImages], 1);
	XCTAssertEqual([[self startedSource:@"XeePDFSource" file:@"pdf_page_cycle.pdf"] numberOfImages], 1);
	[self startedSource:@"XeePDFSource" file:@"pdf_short_decode.pdf"];
	XCTAssertEqual([[self startedSource:@"XeeSWFSource" file:@"swf_negative_tag.swf"] numberOfImages], 0);
}

- (void)testDSStore
{
	NSDictionary *good = CSParseDSStore([[self class] pathOf:@"dsstore/good.bin"]);
	XCTAssertEqualObjects(good[@"folder"][@"cmmt"], @"Hi");

	NSFileManager *manager = [NSFileManager defaultManager];
	NSString *parent = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	NSString *folder = [parent stringByAppendingPathComponent:@"folder"];
	[manager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	NSString *store = [parent stringByAppendingPathComponent:@".DS_Store"];

	for (NSString *name in @[ @"good", @"offset", @"name_length", @"blob_length", @"wrong_type" ]) {
		NSString *path = [[self class] pathOf:[NSString stringWithFormat:@"dsstore/%@.bin", name]];
		CSParseDSStore(path);

		// The same through opening the folder, which looks for the sort order in it.
		[manager removeItemAtPath:store error:NULL];
		XCTAssertTrue([manager copyItemAtPath:path toPath:store error:NULL]);
		XeeDirectorySource *source = [[[XeeDirectorySource alloc] initWithDirectory:[XeeFSRef refForPath:folder]] autorelease];
		[source start];
		XCTAssertEqual([source numberOfImages], 0, @"%@", name);
	}
	[manager removeItemAtPath:parent error:NULL];
}

#pragma mark JPEG

- (NSData *)JPEGOfWidth:(size_t)width height:(size_t)height
{
	CGColorSpaceRef colourSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, colourSpace, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault);
	CGContextSetRGBFillColor(context, 0.2, 0.5, 0.8, 1);
	CGContextFillRect(context, CGRectMake(0, 0, width, height));
	CGImageRef image = CGBitmapContextCreateImage(context);
	NSMutableData *data = [NSMutableData data];
	CGImageDestinationRef destination = CGImageDestinationCreateWithData((CFMutableDataRef)data, CFSTR("public.jpeg"), 1, NULL);
	CGImageDestinationAddImage(destination, image, NULL);
	XCTAssertTrue(CGImageDestinationFinalize(destination));
	CFRelease(destination);
	CGImageRelease(image);
	CGContextRelease(context);
	CGColorSpaceRelease(colourSpace);
	return data;
}

- (XeeJPEGImage *)loadJPEG:(NSData *)data
{
	XeeJPEGImage *image = [[[XeeJPEGImage alloc] initWithHandle:[CSMemoryHandle memoryHandleForReadingData:data]] autorelease];
	while (image && [image needsLoading])
		[image runLoader];
	return image;
}

// The rows of a picture this wide do not fit on the stack of the loader.
- (void)testWideJPEG
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	id before = [defaults objectForKey:XeeJpegYUVKey];
	NSData *data = [self JPEGOfWidth:60000 height:24];
	for (NSNumber *yuv in @[ @YES, @NO ]) {
		[defaults setObject:yuv forKey:XeeJpegYUVKey];
		XeeJPEGImage *image = [self loadJPEG:data];
		XCTAssertTrue([image loaded], @"YUV: %@", yuv);
		XCTAssertEqual([image width], 60000);
	}
	[defaults setObject:before forKey:XeeJpegYUVKey];
}

// Puts a marker in front of all others.
- (NSData *)JPEGWithMarker:(uint8_t)marker data:(NSData *)content
{
	NSMutableData *data = [NSMutableData dataWithData:[self JPEGOfWidth:16 height:16]];
	NSUInteger length = [content length] + 2;
	uint8_t header[4] = {0xff, marker, length >> 8, length & 0xff};
	NSMutableData *segment = [NSMutableData dataWithBytes:header length:4];
	[segment appendData:content];
	[data replaceBytesInRange:NSMakeRange(2, 0) withBytes:[segment bytes] length:[segment length]];
	return data;
}

- (void)testBrokenJPEGMetadata
{
	// A resource whose length leads back to itself.
	const char backwards[] = "Photoshop 3.0\0" "8BIM\0\1\0\0\xff\xff\xff\xf4\0\0\0\0\0\0\0\0";
	XCTAssertTrue([[self loadJPEG:[self JPEGWithMarker:0xed data:[NSData dataWithBytes:backwards length:sizeof(backwards) - 1]]] loaded]);

	// A resource with a name of 128 characters and more has a length above 127.
	const char longname[] = "Photoshop 3.0\0" "8BIM\0\1\x81\0\0\0\0\0\0\0\0\0";
	XCTAssertTrue([[self loadJPEG:[self JPEGWithMarker:0xed data:[NSData dataWithBytes:longname length:sizeof(longname) - 1]]] loaded]);

	// Ducky: a text shorter than its own header, and a length that leads back.
	const char shorttext[] = "Ducky\0\2\0\2\0\0\0\0\0\0\0\0\0\0\0\0";
	XCTAssertTrue([[self loadJPEG:[self JPEGWithMarker:0xec data:[NSData dataWithBytes:shorttext length:sizeof(shorttext) - 1]]] loaded]);
	const char ducky[] = "Ducky\0\x9\xff\xfc\0\0\0\0\0\0\0\0\0\0\0\0";
	XCTAssertTrue([[self loadJPEG:[self JPEGWithMarker:0xec data:[NSData dataWithBytes:ducky length:sizeof(ducky) - 1]]] loaded]);
}

// EXIF data whose thumbnail lies outside of it: the picture loads, without the thumbnail, and
// can still be saved losslessly.
- (void)testThumbnailOutsideOfEXIF
{
	for (NSNumber *offset in @[ @20000, @70000, @(-5) ]) {
		uint32_t thumbnail = (uint32_t)[offset intValue];
		NSMutableData *exif = [NSMutableData dataWithBytes:"Exif\0\0II*\0\x08\0\0\0" length:14];
		[exif appendBytes:"\0\0\x0e\0\0\0" length:6];                  // no tags, next directory at 14
		[exif appendBytes:"\2\0\1\2\4\0\1\0\0\0" length:10];          // two tags; thumbnail offset
		[exif appendBytes:&thumbnail length:4];
		[exif appendBytes:"\2\2\4\0\1\0\0\0\x64\0\0\0\0\0\0\0" length:16]; // thumbnail length 100
		NSData *data = [self JPEGWithMarker:0xe1 data:exif];

		XeeJPEGImage *image = [self loadJPEG:data];
		XCTAssertTrue([image loaded], @"%@", offset);
		XCTAssertEqual([image frames], 1, @"%@", offset);

		NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
		XCTAssertTrue([image losslessSaveTo:path flags:0], @"%@", offset);
		XCTAssertTrue([[self loadJPEG:[NSData dataWithContentsOfFile:path]] loaded], @"%@", offset);
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	}
}

@end
