//
//  XeeEXIFParserTests.m
//  XeeTests
//
//  Tests XeeEXIFParser with the EXIF data of real cameras (exif/, from ExifTool's test
//  images, see exif/README.md) and of the JPEG test files: reading tags, patching them
//  in place as the lossless JPEG saving does, the properties shown in the properties
//  panel, and robustness against broken data.
//

#import <XCTest/XCTest.h>
#import "XeeEXIFParser.h"
#import "XeeProperties.h"

@interface XeeEXIFParserTests : XCTestCase
@end

@implementation XeeEXIFParserTests

+ (NSString *)testDirectory
{
	return [@__FILE__ stringByDeletingLastPathComponent];
}

+ (NSArray<NSString *> *)cameraFiles
{
	NSString *directory = [[self testDirectory] stringByAppendingPathComponent:@"exif"];
	NSMutableArray *paths = [NSMutableArray array];
	for (NSString *name in [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:NULL] sortedArrayUsingSelector:@selector(compare:)])
		if ([[name pathExtension] isEqualToString:@"jpg"])
			[paths addObject:[directory stringByAppendingPathComponent:name]];
	return paths;
}

// The range of the TIFF structure inside the first EXIF APP1 segment of a JPEG file:
// after the marker, its length and the "Exif\0\0" signature.
+ (NSRange)exifRangeInJPEG:(NSData *)jpeg
{
	const uint8_t *bytes = [jpeg bytes];
	NSUInteger position = 2;
	while (position + 4 <= [jpeg length] && bytes[position] == 0xff) {
		uint8_t marker = bytes[position + 1];
		NSUInteger segmentLength = (bytes[position + 2] << 8) | bytes[position + 3];
		if (marker == 0xda || position + 2 + segmentLength > [jpeg length])
			break;
		if (marker == 0xe1 && segmentLength > 8 && memcmp(bytes + position + 4, "Exif\0\0", 6) == 0)
			return NSMakeRange(position + 10, segmentLength - 8);
		position += 2 + segmentLength;
	}
	return NSMakeRange(NSNotFound, 0);
}

+ (NSData *)exifDataOf:(NSString *)path
{
	NSData *jpeg = [NSData dataWithContentsOfFile:path];
	NSRange range = [self exifRangeInJPEG:jpeg];
	return range.location == NSNotFound ? nil : [jpeg subdataWithRange:range];
}

+ (NSDictionary *)imageIOPropertiesOfData:(NSData *)jpeg
{
	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)jpeg, NULL);
	NSDictionary *properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
	CFRelease(source);
	return properties;
}

// The app shows EXIF labels and values in the language it runs in (EXIF.strings). The
// expectations are written in English; this translates a "label: value" line the way
// XeeEXIFProperties.m does: the label, and the value or each of its comma-separated
// parts, a trailing unit ("180 dpi") or a part in parentheses ("(true north)").
+ (NSString *)localized:(NSString *)text
{
	return [[NSBundle mainBundle] localizedStringForKey:text value:text table:@"EXIF"];
}

+ (NSString *)localizedLine:(NSString *)line
{
	NSRange separator = [line rangeOfString:@": "];
	if (separator.location == NSNotFound)
		return line;
	NSString *label = [line substringToIndex:separator.location];
	NSString *value = [line substringFromIndex:NSMaxRange(separator)];
	// Maker note fields ("Canon: Continuous Drive") keep ImageIO's names.
	if ([value rangeOfString:@": "].location != NSNotFound)
		return line;

	NSMutableArray *parts = [NSMutableArray array];
	for (NSString *part in [value componentsSeparatedByString:@", "]) {
		NSString *translated = [self localized:part];
		NSRange space = [part rangeOfString:@" " options:NSBackwardsSearch];
		NSRange parenthesis = [part rangeOfString:@" ("];
		if ([translated isEqualToString:part] && parenthesis.location != NSNotFound && [part hasSuffix:@")"]) {
			NSString *inner = [part substringWithRange:NSMakeRange(NSMaxRange(parenthesis), [part length] - NSMaxRange(parenthesis) - 1)];
			translated = [NSString stringWithFormat:@"%@ (%@)", [part substringToIndex:parenthesis.location], [self localized:inner]];
		} else if ([translated isEqualToString:part] && space.location != NSNotFound) {
			translated = [NSString stringWithFormat:@"%@ %@", [part substringToIndex:space.location], [self localized:[part substringFromIndex:NSMaxRange(space)]]];
		}
		[parts addObject:translated];
	}
	NSString *shownValue = [parts componentsJoinedByString:@", "];

	// Numbers are written with the region's decimal separator; the lens model is text
	// written by the camera and stays as it is.
	if (![label isEqualToString:@"Lens Model"]) {
		NSString *separator = [[NSLocale currentLocale] decimalSeparator];
		NSRegularExpression *decimal = [NSRegularExpression regularExpressionWithPattern:@"(\\d)\\.(\\d)" options:0 error:NULL];
		shownValue = [decimal stringByReplacingMatchesInString:shownValue options:0 range:NSMakeRange(0, [shownValue length])
												  withTemplate:[NSString stringWithFormat:@"$1%@$2", separator]];
	}
	return [NSString stringWithFormat:@"%@: %@", [self localized:label], shownValue];
}

// All labels and values the parser offers for the properties panel, as "label: value".
+ (NSArray<NSString *> *)shownLinesOf:(XeeEXIFParser *)parser
{
	NSMutableArray *lines = [NSMutableArray array];
	for (XeePropertyItem *section in [parser propertyArray])
		for (XeePropertyItem *item in [section value])
		{
			// XeePropertyItem shows labels with a colon; compare without it.
			NSString *label = [item label];
			if ([label hasSuffix:@":"])
				label = [label substringToIndex:[label length] - 1];
			[lines addObject:[NSString stringWithFormat:@"%@: %@", label, [item value]]];
		}
	return lines;
}

- (void)testOrientationMatchesImageIO
{
	NSMutableArray *paths = [NSMutableArray arrayWithArray:[[self class] cameraFiles]];
	for (int orientation = 1; orientation <= 8; orientation++)
		[paths addObject:[[[self class] testDirectory] stringByAppendingPathComponent:
															[NSString stringWithFormat:@"jpeg/files/orientation_%d.jpg", orientation]]];
	for (NSString *path in paths) {
		NSData *exif = [[self class] exifDataOf:path];
		XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithData:exif] autorelease];
		XCTAssertNotNil(parser, @"%@", [path lastPathComponent]);
		NSDictionary *properties = [[self class] imageIOPropertiesOfData:[NSData dataWithContentsOfFile:path]];
		int expected = [properties[(NSString *)kCGImagePropertyOrientation] intValue];
		XCTAssertEqual([parser integerForTag:XeeOrientationTag set:XeeStandardTagSet], expected ? expected : 0,
					   @"%@", [path lastPathComponent]);
	}
}

// The EXIF thumbnail is found where its offset and length point, as a complete JPEG.
- (void)testThumbnailLocation
{
	NSString *path = [[[self class] testDirectory] stringByAppendingPathComponent:@"jpeg/files/aligned.jpg"];
	NSData *exif = [[self class] exifDataOf:path];
	XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithData:exif] autorelease];
	int offset = [parser integerForTag:XeeThumbnailOffsetTag set:XeeStandardTagSet];
	int length = [parser integerForTag:XeeThumbnailLengthTag set:XeeStandardTagSet];
	XCTAssertGreaterThan(offset, 0);
	XCTAssertGreaterThan(length, 100);
	XCTAssertLessThanOrEqual((NSUInteger)(offset + length), [exif length]);
	const uint8_t *bytes = [exif bytes];
	XCTAssertTrue(bytes[offset] == 0xff && bytes[offset + 1] == 0xd8, @"thumbnail starts with SOI");
	XCTAssertTrue(bytes[offset + length - 2] == 0xff && bytes[offset + length - 1] == 0xd9, @"thumbnail ends with EOI");
}

// Patching values in place, as XeeJPEGLosslessSaving does, is seen by ImageIO, for both
// byte orders: Canon writes little-endian ("II"), ImageIO big-endian ("MM").
- (void)testPatchingOrientationInPlace
{
	for (NSString *name in @[ @"exif/Canon.jpg", @"jpeg/files/orientation_6.jpg" ]) {
		NSString *path = [[[self class] testDirectory] stringByAppendingPathComponent:name];
		NSMutableData *jpeg = [NSMutableData dataWithContentsOfFile:path];
		NSRange range = [[self class] exifRangeInJPEG:jpeg];
		uint8_t *exif = (uint8_t *)[jpeg mutableBytes] + range.location;

		XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithBuffer:exif length:(int)range.length mutable:YES] autorelease];
		XCTAssertTrue([parser setLong:8 forTag:XeeOrientationTag set:XeeStandardTagSet], @"%@", name);
		XCTAssertEqual([[[self class] imageIOPropertiesOfData:jpeg][(NSString *)kCGImagePropertyOrientation] intValue], 8, @"%@", name);

		XCTAssertTrue([parser setShort:3 forTag:XeeOrientationTag set:XeeStandardTagSet], @"%@", name);
		XeeEXIFParser *reread = [[[XeeEXIFParser alloc] initWithBuffer:exif length:(int)range.length] autorelease];
		XCTAssertEqual([reread integerForTag:XeeOrientationTag set:XeeStandardTagSet], 3, @"%@", name);
	}
}

// Rationals are read and swapped as the lossless saving does when it turns an image by
// 90 degrees; a parser on data it does not own refuses to write.
- (void)testRationals
{
	NSMutableData *exif = [NSMutableData dataWithData:[[self class] exifDataOf:
		[[[self class] testDirectory] stringByAppendingPathComponent:@"exif/Canon.jpg"]]];
	XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithBuffer:[exif mutableBytes] length:(int)[exif length] mutable:YES] autorelease];
	XeeRational x = [parser rationalForTag:XeeFocalPlaneXResolution set:XeeStandardTagSet];
	XeeRational y = [parser rationalForTag:XeeFocalPlaneYResolution set:XeeStandardTagSet];
	XCTAssertEqualWithAccuracy((double)x.num / x.denom, 3443.946, 0.01);
	XCTAssertEqualWithAccuracy((double)y.num / y.denom, 3442.017, 0.01);

	XCTAssertTrue([parser setRational:y forTag:XeeFocalPlaneXResolution set:XeeStandardTagSet]);
	XCTAssertTrue([parser setRational:x forTag:XeeFocalPlaneYResolution set:XeeStandardTagSet]);
	XeeEXIFParser *reread = [[[XeeEXIFParser alloc] initWithData:exif] autorelease];
	XeeRational swapped = [reread rationalForTag:XeeFocalPlaneXResolution set:XeeStandardTagSet];
	XCTAssertEqualWithAccuracy((double)swapped.num / swapped.denom, 3442.017, 0.01);

	XCTAssertFalse([reread setRational:x forTag:XeeFocalPlaneXResolution set:XeeStandardTagSet], @"read-only parser must not write");
	XCTAssertFalse([parser setLong:1 forTag:(XeeEXIFTag)0x1234 set:XeeStandardTagSet], @"missing tag");
}

// The properties panel shows readable values, including fields exiftags did not know
// (lens model, EXIF 2.3) and GPS.
- (void)testShownProperties
{
	NSDictionary<NSString *, NSArray<NSString *> *> *expected = @{
		@"Apple.jpg" : @[
			@"Camera Model: iPhone 7", @"Lens Model: iPhone 7 back camera 3.99mm f/1.8", @"Lens Specification: 3.99 mm f/1.8",
			@"Date Taken: 2016-09-28 18:18:05", @"Exposure Time: 1/20 s", @"Aperture: f/1.8", @"ISO Speed: 40",
			@"Flash: Did not fire, forced off", @"35 mm Focal Length: 28 mm", @"Image Size: 4032 × 3024",
			@"Latitude: 53° 22′ 58.25″ N", @"Altitude: 72.4 m", @"Direction: 342.05° (true north)"
		],
		@"Canon.jpg" : @[
			@"Camera Make: Canon", @"Camera Owner: Phil Harvey", @"Lens Specification: 18–55 mm", @"Exposure Time: 4 s",
			@"Aperture: f/14", @"Exposure Program: Manual", @"Focal Length: 34 mm", @"Resolution: 180 dpi",
			@"Colour Space: sRGB", @"Max Aperture Value: f/4.5", @"Canon: Continuous Drive: 1"
		],
		@"GPS.jpg" : @[
			@"Artist: Ian Britton", @"Exposure Bias: -0.65 EV", @"Latitude: 54° 59′ 22.80″ N",
			@"Longitude: 1° 54′ 51.00″ W", @"GPS Time: 2002-07-13 14:58:24 UTC", @"GPS Map Datum: WGS84"
		],
	};
	for (NSString *name in expected) {
		NSString *path = [[[[self class] testDirectory] stringByAppendingPathComponent:@"exif"] stringByAppendingPathComponent:name];
		XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithData:[[self class] exifDataOf:path]] autorelease];
		NSArray *lines = [[self class] shownLinesOf:parser];
		for (NSString *line in expected[name]) {
			NSString *shown = [[self class] localizedLine:line];
			XCTAssertTrue([lines containsObject:shown], @"%@: missing \"%@\"", name, shown);
		}
	}

	// Every camera file gives the three groups, and no label twice.
	for (NSString *path in [[self class] cameraFiles]) {
		XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithData:[[self class] exifDataOf:path]] autorelease];
		NSArray *sections = [parser propertyArray];
		XCTAssertEqual([sections count], 3, @"%@", [path lastPathComponent]);
		for (XeePropertyItem *section in sections) {
			NSMutableSet *labels = [NSMutableSet set];
			for (XeePropertyItem *item in [section value]) {
				XCTAssertFalse([labels containsObject:[item label]], @"%@: \"%@\" twice", [path lastPathComponent], [item label]);
				[labels addObject:[item label]];
			}
		}
	}
}

// Not EXIF at all, or EXIF cut short or garbled at random, must never crash or read
// outside the buffer (run with the Address Sanitizer to see reads out of bounds).
- (void)testBrokenDataDoesNotCrash
{
	XCTAssertNil([[[XeeEXIFParser alloc] initWithData:[NSData data]] autorelease]);
	XCTAssertNil([[[XeeEXIFParser alloc] initWithData:[@"not exif data" dataUsingEncoding:NSASCIIStringEncoding]] autorelease]);

	uint32_t seed = 1;
	for (NSString *path in [[self class] cameraFiles]) {
		NSData *exif = [[self class] exifDataOf:path];
		for (int run = 0; run < 300; run++) {
			@autoreleasepool {
				NSMutableData *broken = [NSMutableData dataWithData:exif];
				if (run % 3 == 0) {
					seed = seed * 1664525 + 1013904223;
					[broken setLength:seed % [exif length]];
				} else {
					uint8_t *bytes = [broken mutableBytes];
					for (int change = 0; change < 1 + run % 8; change++) {
						seed = seed * 1664525 + 1013904223;
						bytes[(seed >> 8) % [broken length]] = (uint8_t)(seed >> 24);
					}
				}
				XeeEXIFParser *parser = [[[XeeEXIFParser alloc] initWithBuffer:[broken mutableBytes]
																		length:(int)[broken length]
																	   mutable:YES] autorelease];
				[parser integerForTag:XeeOrientationTag set:XeeStandardTagSet];
				[parser integerForTag:XeeThumbnailOffsetTag set:XeeStandardTagSet];
				[parser rationalForTag:XeeFocalPlaneXResolution set:XeeStandardTagSet];
				[parser setLong:1 forTag:XeeOrientationTag set:XeeStandardTagSet];
				[parser setRational:XeeMakeRational(1, 1) forTag:XeeFocalPlaneYResolution set:XeeStandardTagSet];
				[parser propertyArray];
			}
		}
	}
}

@end
