// This file is compiled with ARC, unlike most others (see the project's compiler flags).

#import "XeeOrientationSaving.h"
#import "XeePrefKeys.h"
#import "XeeSafeFileOperations.h"
#import <ImageIO/ImageIO.h>
#include <zlib.h>

static NSData *XeeFail(NSError **error, NSInteger code)
{
	if (error)
		*error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
	return nil;
}

#pragma mark TIFF

enum {
	XeeTIFFShortType = 3,
	XeeTIFFOrientationTag = 0x0112,
	XeeTIFFXMPTag = 700,
	XeeTIFFEntrySize = 12
};

static uint32_t XeeTIFFUInt(const uint8_t *bytes, int size, BOOL bigendian)
{
	uint32_t value = 0;
	for (int i = 0; i < size; i++)
		value |= (uint32_t)bytes[i] << 8 * (bigendian ? size - 1 - i : i);
	return value;
}

static void XeeSetTIFFUInt(uint8_t *bytes, uint32_t value, int size, BOOL bigendian)
{
	for (int i = 0; i < size; i++)
		bytes[i] = value >> 8 * (bigendian ? size - 1 - i : i);
}

// The first directory of a TIFF structure
typedef struct {
	BOOL bigendian;
	size_t offset;
	size_t count; // of entries, which start two bytes after the offset
} XeeTIFFDirectory;

// NO if the directory is not completely inside the data. BigTIFF (43 instead of 42) is not
// supported.
static BOOL XeeReadTIFFDirectory(NSData *tiff, XeeTIFFDirectory *directory)
{
	const uint8_t *bytes = [tiff bytes];
	size_t length = [tiff length];
	if (length < 8)
		return NO;
	if (memcmp(bytes, "II", 2) != 0 && memcmp(bytes, "MM", 2) != 0)
		return NO;

	directory->bigendian = bytes[0] == 'M';
	if (XeeTIFFUInt(bytes + 2, 2, directory->bigendian) != 42)
		return NO;
	directory->offset = XeeTIFFUInt(bytes + 4, 4, directory->bigendian);
	if (directory->offset < 8 || directory->offset + 2 > length)
		return NO;
	directory->count = XeeTIFFUInt(bytes + directory->offset, 2, directory->bigendian);
	return directory->offset + 2 + directory->count * XeeTIFFEntrySize + 4 <= length;
}

// The offset of the entry for a tag, or 0
static size_t XeeTIFFEntry(NSData *tiff, XeeTIFFDirectory directory, uint16_t tag)
{
	const uint8_t *bytes = [tiff bytes];
	for (size_t i = 0; i < directory.count; i++) {
		size_t entry = directory.offset + 2 + i * XeeTIFFEntrySize;
		if (XeeTIFFUInt(bytes + entry, 2, directory.bigendian) == tag)
			return entry;
	}
	return 0;
}

BOOL XeeIsBigTIFF(NSData *firstbytes)
{
	const uint8_t *bytes = [firstbytes bytes];
	return [firstbytes length] >= 4 && (memcmp(bytes, "II\x2b\0", 4) == 0 || memcmp(bytes, "MM\0\x2b", 4) == 0);
}

XeeTransformation XeeOrientationInTIFF(NSData *tiff)
{
	XeeTIFFDirectory directory;
	if (!XeeReadTIFFDirectory(tiff, &directory))
		return XeeUnknownTransformation;
	size_t entry = XeeTIFFEntry(tiff, directory, XeeTIFFOrientationTag);
	const uint8_t *bytes = [tiff bytes];
	if (!entry || XeeTIFFUInt(bytes + entry + 2, 2, directory.bigendian) != XeeTIFFShortType)
		return XeeUnknownTransformation;
	uint32_t value = XeeTIFFUInt(bytes + entry + 8, 2, directory.bigendian);
	return value >= 1 && value <= 8 ? (XeeTransformation)value : XeeUnknownTransformation;
}

#pragma mark XMP

// The place of the orientation in XMP metadata. It is always a single digit.
static NSRange XeeRangeOfOrientationInXMP(NSData *xmp)
{
	// Latin 1 has one character for each byte, so that the range is right for the bytes too.
	NSString *text = [[NSString alloc] initWithData:xmp encoding:NSISOLatin1StringEncoding];
	NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:@"tiff:Orientation\\s*(?:=\\s*[\"']|>\\s*)([1-8])(?=\\s*[\"'<])"
																				options:0
																				  error:NULL];
	NSTextCheckingResult *match = [expression firstMatchInString:text options:0 range:NSMakeRange(0, [text length])];
	return match ? [match rangeAtIndex:1] : NSMakeRange(NSNotFound, 0);
}

XeeTransformation XeeOrientationInXMP(NSData *xmp)
{
	NSRange range = XeeRangeOfOrientationInXMP(xmp);
	return range.location == NSNotFound ? XeeUnknownTransformation : (XeeTransformation)(((const uint8_t *)[xmp bytes])[range.location] - '0');
}

static void XeeSetOrientationInXMP(NSMutableData *data, NSRange xmprange, XeeTransformation orientation)
{
	NSRange range = XeeRangeOfOrientationInXMP([data subdataWithRange:xmprange]);
	if (range.location != NSNotFound)
		((uint8_t *)[data mutableBytes])[xmprange.location + range.location] = '0' + orientation;
}

#pragma mark Changing the files

// Everything stays where it is. If there is no orientation yet, the directory needs one more
// entry and has no room for it; a longer copy at the end of the file then takes its place.
static NSData *XeeTIFFWithOrientation(NSData *file, XeeTransformation orientation)
{
	XeeTIFFDirectory directory;
	if (!XeeReadTIFFDirectory(file, &directory))
		return nil;
	NSMutableData *result = [file mutableCopy];
	BOOL bigendian = directory.bigendian;

	size_t xmp = XeeTIFFEntry(file, directory, XeeTIFFXMPTag);
	if (xmp) {
		const uint8_t *bytes = [file bytes];
		size_t size = XeeTIFFUInt(bytes + xmp + 4, 4, bigendian), offset = XeeTIFFUInt(bytes + xmp + 8, 4, bigendian);
		if (size > 4 && offset + size <= [file length])
			XeeSetOrientationInXMP(result, NSMakeRange(offset, size), orientation);
	}

	uint8_t newentry[XeeTIFFEntrySize] = {0};
	XeeSetTIFFUInt(newentry, XeeTIFFOrientationTag, 2, bigendian);
	XeeSetTIFFUInt(newentry + 2, XeeTIFFShortType, 2, bigendian);
	XeeSetTIFFUInt(newentry + 4, 1, 4, bigendian);
	XeeSetTIFFUInt(newentry + 8, orientation, 2, bigendian);

	size_t entry = XeeTIFFEntry(file, directory, XeeTIFFOrientationTag);
	if (entry) {
		[result replaceBytesInRange:NSMakeRange(entry, XeeTIFFEntrySize) withBytes:newentry];
		return result;
	}

	if (directory.count >= UINT16_MAX)
		return nil;
	if ([result length] % 2)
		[result increaseLengthBy:1]; // directories start at even offsets
	size_t newoffset = [result length];
	if (newoffset + 2 + (directory.count + 1) * XeeTIFFEntrySize + 4 > UINT32_MAX)
		return nil;

	// The entries are sorted by their tags.
	const uint8_t *entries = (const uint8_t *)[file bytes] + directory.offset + 2;
	size_t before = 0;
	while (before < directory.count && XeeTIFFUInt(entries + before * XeeTIFFEntrySize, 2, bigendian) < XeeTIFFOrientationTag)
		before++;

	uint8_t count[2];
	XeeSetTIFFUInt(count, (uint32_t)directory.count + 1, 2, bigendian);
	[result appendBytes:count length:2];
	[result appendBytes:entries length:before * XeeTIFFEntrySize];
	[result appendBytes:newentry length:XeeTIFFEntrySize];
	// with the offset of the next directory after the last entry
	[result appendBytes:entries + before * XeeTIFFEntrySize length:(directory.count - before) * XeeTIFFEntrySize + 4];
	XeeSetTIFFUInt((uint8_t *)[result mutableBytes] + 4, (uint32_t)newoffset, 4, bigendian);
	return result;
}

static const uint8_t XeePNGSignature[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};

static void XeeAppendPNGChunk(NSMutableData *png, const char *type, NSData *contents)
{
	uint8_t number[4];
	XeeSetTIFFUInt(number, (uint32_t)[contents length], 4, YES);
	[png appendBytes:number length:4];
	[png appendBytes:type length:4];
	[png appendData:contents];

	uLong checksum = crc32(crc32(0, NULL, 0), (const Bytef *)type, 4);
	checksum = crc32(checksum, [contents bytes], (uInt)[contents length]);
	XeeSetTIFFUInt(number, (uint32_t)checksum, 4, YES);
	[png appendBytes:number length:4];
}

// All chunks are copied as they are except for the metadata with the orientation. ImageIO
// would store it as XMP only, which many programs do not read, and remove it from the EXIF
// data.
static NSData *XeePNGWithOrientation(NSData *file, XeeTransformation orientation)
{
	static const char xmpstart[22] = "XML:com.adobe.xmp\0\0\0\0"; // not compressed, no language
	const uint8_t *bytes = [file bytes];
	size_t length = [file length];

	NSData *exif = nil;
	NSMutableData *otherchunks = [NSMutableData dataWithCapacity:length];
	size_t position = sizeof(XeePNGSignature), headerlength = 0;
	BOOL complete = NO;
	while (!complete) {
		if (length - position < 12)
			return nil;
		size_t size = XeeTIFFUInt(bytes + position, 4, YES);
		if (size > length - position - 12)
			return nil;
		const char *type = (const char *)bytes + position + 4;
		NSRange contents = NSMakeRange(position + 8, size);
		complete = memcmp(type, "IEND", 4) == 0;

		if (memcmp(type, "eXIf", 4) == 0) {
			if (!exif)
				exif = [file subdataWithRange:contents];
		} else if (memcmp(type, "iTXt", 4) == 0 && size > sizeof(xmpstart) && memcmp(bytes + position + 8, xmpstart, sizeof(xmpstart) - 1) == 0) {
			NSMutableData *xmp = [[file subdataWithRange:contents] mutableCopy];
			XeeSetOrientationInXMP(xmp, NSMakeRange(0, size), orientation);
			XeeAppendPNGChunk(otherchunks, "iTXt", xmp);
		} else {
			[otherchunks appendBytes:bytes + position length:size + 12];
		}
		position += size + 12;
		if (memcmp(type, "IHDR", 4) == 0)
			headerlength = [otherchunks length]; // nothing may come before the header
	}
	[otherchunks appendBytes:bytes + position length:length - position];

	if (!headerlength)
		return nil;

	if (!exif) {
		static const uint8_t emptytiff[14] = {'M', 'M', 0, 42, 0, 0, 0, 8}; // a directory without entries
		exif = [NSData dataWithBytes:emptytiff length:sizeof(emptytiff)];
	}
	exif = XeeTIFFWithOrientation(exif, orientation);
	if (!exif)
		return nil;

	// Readers may stop looking for the orientation when the pixels begin.
	NSMutableData *result = [NSMutableData dataWithCapacity:length + 64];
	[result appendBytes:XeePNGSignature length:sizeof(XeePNGSignature)];
	[result appendBytes:[otherchunks bytes] length:headerlength];
	XeeAppendPNGChunk(result, "eXIf", exif);
	[result appendBytes:(const uint8_t *)[otherchunks bytes] + headerlength length:[otherchunks length] - headerlength];
	return result;
}

// For HEIC, ImageIO changes only the few bytes with the orientation.
static NSData *XeeHEICWithOrientation(NSData *file, XeeTransformation orientation, NSError **error)
{
	CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)file, NULL);
	if (!source)
		return nil;

	NSMutableData *result = [NSMutableData data];
	CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)result, CGImageSourceGetType(source), 1, NULL);
	BOOL success = NO;
	if (destination) {
		CFErrorRef cferror = NULL;
		NSDictionary *options = @{(id)kCGImageDestinationOrientation : @(orientation)};
		success = CGImageDestinationCopyImageSource(destination, source, (__bridge CFDictionaryRef)options, &cferror);
		if (cferror && error)
			*error = CFBridgingRelease(cferror);
		else if (cferror)
			CFRelease(cferror);
		CFRelease(destination);
	}
	CFRelease(source);
	return success ? result : nil;
}

static NSDictionary *XeeImageIOProperties(NSData *file, size_t *count)
{
	CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)file, NULL);
	if (!source)
		return nil;
	*count = CGImageSourceGetCount(source);
	NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
	CFRelease(source);
	return properties;
}

NSData *XeeFileWithOrientation(NSData *file, XeeTransformation orientation, NSError **error)
{
	if (orientation < XeeNoTransformation || orientation > XeeRotateCCWTransformation)
		orientation = XeeNoTransformation;

	const uint8_t *bytes = [file bytes];
	size_t length = [file length];
	if (length < 12)
		return XeeFail(error, NSFileReadCorruptFileError);

	NSError *failure = nil;
	NSData *result;
	if (memcmp(bytes, XeePNGSignature, sizeof(XeePNGSignature)) == 0)
		result = XeePNGWithOrientation(file, orientation);
	else if (memcmp(bytes, "II", 2) == 0 || memcmp(bytes, "MM", 2) == 0)
		result = XeeTIFFWithOrientation(file, orientation);
	else if (memcmp(bytes + 4, "ftyp", 4) == 0)
		result = XeeHEICWithOrientation(file, orientation, &failure);
	else
		return XeeFail(error, NSFileWriteUnknownError);

	if (!result) {
		if (failure && error)
			*error = failure;
		return failure ? nil : XeeFail(error, NSFileReadCorruptFileError);
	}

	size_t oldcount = 0, newcount = 0;
	NSDictionary *oldproperties = XeeImageIOProperties(file, &oldcount), *newproperties = XeeImageIOProperties(result, &newcount);
	BOOL same = oldproperties && newproperties && oldcount == newcount;
	for (NSString *key in @[ (id)kCGImagePropertyPixelWidth, (id)kCGImagePropertyPixelHeight, (id)kCGImagePropertyDepth ])
		same = same && (oldproperties[key] == newproperties[key] || [oldproperties[key] isEqual:newproperties[key]]);
	if (!same || [newproperties[(id)kCGImagePropertyOrientation] intValue] != orientation)
		return XeeFail(error, NSFileWriteUnknownError);
	return result;
}

#pragma mark Images

@implementation XeeImage (OrientationSaving)

- (XeeSaveFormatFlags)orientationSaveFlags
{
	if (![[NSUserDefaults standardUserDefaults] boolForKey:XeeUseOrientationKey] || [self isCropped])
		return 0;
	XeeSaveFormatFlags flags = XeeCanSaveLosslesslyFlag;
	if (ref && !savingorientation)
		flags |= XeeCanOverwriteLosslesslyFlag;
	return flags;
}

- (BOOL)saveOrientationTo:(NSString *)path
{
	savingorientation = YES;

	NSError *error = nil;
	NSData *result = nil;
	@try {
		[[self handle] seekToFileOffset:0];
		result = XeeFileWithOrientation([[self handle] remainingFileContents], [self orientation], &error);
	}
	@catch (id exception) {
		NSLog(@"Couldn't read %@: %@", [self filename], exception);
	}
	BOOL success = result && XeeWriteDataSafely(result, path, &error);
	if (!success)
		NSLog(@"Couldn't save the orientation to %@: %@", path, error);

	savingorientation = NO;
	return success;
}

@end
