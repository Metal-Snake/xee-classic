#import "XeeEXIFParser.h"
#import "XeeProperties.h"

// TIFF field types (TIFF 6.0, section 2), as used in EXIF.
enum {
	XeeTIFFByte = 1,
	XeeTIFFASCII = 2,
	XeeTIFFShort = 3,
	XeeTIFFLong = 4,
	XeeTIFFRational = 5,
	XeeTIFFSignedByte = 6,
	XeeTIFFUndefined = 7,
	XeeTIFFSignedShort = 8,
	XeeTIFFSignedLong = 9,
	XeeTIFFSignedRational = 10,
	XeeTIFFFloat = 11,
	XeeTIFFDouble = 12,
	XeeTIFFIFD = 13,
};

// Tags that point to further IFDs.
enum {
	XeeEXIFIFDPointerTag = 0x8769,
	XeeGPSIFDPointerTag = 0x8825,
	XeeInteroperabilityIFDPointerTag = 0xa005,
};

static size_t XeeTIFFTypeSize(uint16_t type)
{
	switch (type) {
		case XeeTIFFByte:
		case XeeTIFFASCII:
		case XeeTIFFSignedByte:
		case XeeTIFFUndefined:
			return 1;
		case XeeTIFFShort:
		case XeeTIFFSignedShort:
			return 2;
		case XeeTIFFLong:
		case XeeTIFFSignedLong:
		case XeeTIFFFloat:
		case XeeTIFFIFD:
			return 4;
		case XeeTIFFRational:
		case XeeTIFFSignedRational:
		case XeeTIFFDouble:
			return 8;
		default:
			return 0;
	}
}

@implementation XeeEXIFParser

- (id)initWithBuffer:(const uint8_t *)exifdata length:(int)len
{
	return [self initWithBuffer:(uint8_t *)exifdata length:len mutable:NO];
}

- (id)initWithBuffer:(uint8_t *)exifdata length:(int)len mutable:(BOOL)isMutable
{
	if (self = [super init]) {
		if (!exifdata || len < 8) {
			[self release];
			return nil;
		}

		if (isMutable) {
			// Changes go straight into the caller's buffer, which must outlive the parser.
			bytes = exifdata;
		} else {
			dataobj = [[NSData alloc] initWithBytes:exifdata length:len];
			bytes = (uint8_t *)[dataobj bytes];
		}
		length = len;
		writable = isMutable;

		// The TIFF header: byte order, the number 42, and the offset of IFD0.
		if (bytes[0] == 'I' && bytes[1] == 'I')
			bigendian = NO;
		else if (bytes[0] == 'M' && bytes[1] == 'M')
			bigendian = YES;
		else {
			[self release];
			return nil;
		}
		if ([self uint16At:2] != 42 || [self uint32At:4] < 8 || [self uint32At:4] >= length) {
			[self release];
			return nil;
		}
	}
	return self;
}

- (id)initWithData:(NSData *)dataobject
{
	return [self initWithBuffer:[dataobject bytes] length:(int)MIN([dataobject length], (NSUInteger)INT_MAX)];
}

- (void)dealloc
{
	[dataobj release];
	[super dealloc];
}

#pragma mark Reading the TIFF structure

// These read at an offset the caller has checked against the length.

- (uint16_t)uint16At:(size_t)offset
{
	return bigendian ? XeeBEUInt16(bytes + offset) : XeeLEUInt16(bytes + offset);
}

- (uint32_t)uint32At:(size_t)offset
{
	return bigendian ? XeeBEUInt32(bytes + offset) : XeeLEUInt32(bytes + offset);
}

// The number of 12-byte entries of the IFD at an offset that lie inside the buffer.
- (size_t)entryCountOfIFDAt:(size_t)ifd
{
	if (ifd < 8 || ifd + 2 > length)
		return 0;
	size_t count = [self uint16At:ifd];
	size_t available = (length - ifd - 2) / 12;
	return MIN(count, available);
}

// The offset of the entry for a tag in the IFD at an offset, or 0.
- (size_t)entryForTag:(uint16_t)tag inIFDAt:(size_t)ifd
{
	size_t count = [self entryCountOfIFDAt:ifd];
	for (size_t i = 0; i < count; i++) {
		size_t entry = ifd + 2 + i * 12;
		if ([self uint16At:entry] == tag)
			return entry;
	}
	return 0;
}

// The offset of the IFD a pointer tag in an IFD refers to, or 0.
- (size_t)IFDPointedToByTag:(uint16_t)tag inIFDAt:(size_t)ifd
{
	size_t entry = [self entryForTag:tag inIFDAt:ifd];
	if (!entry)
		return 0;
	uint16_t type = [self uint16At:entry + 2];
	if (type != XeeTIFFLong && type != XeeTIFFIFD)
		return 0;
	size_t pointed = [self uint32At:entry + 8];
	return pointed < length ? pointed : 0;
}

// The IFD that follows another one in the chain: IFD1 (the thumbnail) after IFD0.
- (size_t)IFDAfterIFDAt:(size_t)ifd
{
	if (ifd < 8 || ifd + 2 > length)
		return 0;
	size_t link = ifd + 2 + (size_t)[self uint16At:ifd] * 12;
	if (link + 4 > length)
		return 0;
	size_t next = [self uint32At:link];
	return next < length ? next : 0;
}

// The entry for a tag, searched in IFD0, the EXIF, GPS and interoperability IFDs, and
// IFD1, or 0. Broken pointers that loop are harmless: every IFD is searched once.
- (size_t)entryForTag:(uint16_t)tag
{
	size_t ifd0 = [self uint32At:4];
	size_t exif = [self IFDPointedToByTag:XeeEXIFIFDPointerTag inIFDAt:ifd0];
	size_t gps = [self IFDPointedToByTag:XeeGPSIFDPointerTag inIFDAt:ifd0];
	size_t interoperability = exif ? [self IFDPointedToByTag:XeeInteroperabilityIFDPointerTag inIFDAt:exif] : 0;
	size_t ifd1 = [self IFDAfterIFDAt:ifd0];

	size_t ifds[] = {ifd0, exif, gps, interoperability, ifd1};
	for (int i = 0; i < 5; i++) {
		if (!ifds[i])
			continue;
		size_t entry = [self entryForTag:tag inIFDAt:ifds[i]];
		if (entry)
			return entry;
	}
	return 0;
}

// The offset of the first value of an entry, or 0 when it lies outside the buffer.
// Values of up to four bytes in all are stored in the entry itself.
- (size_t)firstValueOfEntry:(size_t)entry type:(uint16_t *)type
{
	*type = [self uint16At:entry + 2];
	uint64_t count = [self uint32At:entry + 4];
	uint64_t size = XeeTIFFTypeSize(*type);
	if (!size || !count)
		return 0;
	size_t offset = size * count <= 4 ? entry + 8 : [self uint32At:entry + 8];
	if (offset < 8 || (uint64_t)offset + size > length)
		return 0;
	return offset;
}

#pragma mark Tag values

- (NSString *)stringForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	size_t entry = [self entryForTag:tag];
	if (!entry)
		return nil;
	uint16_t type;
	size_t offset = [self firstValueOfEntry:entry type:&type];
	if (!offset)
		return nil;

	if (type == XeeTIFFASCII) {
		size_t count = MIN((size_t)[self uint32At:entry + 4], length - offset);
		size_t end = offset;
		while (end < offset + count && bytes[end])
			end++;
		NSString *string = [[[NSString alloc] initWithBytes:bytes + offset length:end - offset encoding:NSUTF8StringEncoding] autorelease];
		if (!string)
			string = [[[NSString alloc] initWithBytes:bytes + offset length:end - offset encoding:NSISOLatin1StringEncoding] autorelease];
		return string;
	}
	return [NSString stringWithFormat:@"%d", [self integerForTag:tag set:set]];
}

- (int)integerForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	size_t entry = [self entryForTag:tag];
	if (!entry)
		return 0;
	uint16_t type;
	size_t offset = [self firstValueOfEntry:entry type:&type];
	if (!offset)
		return 0;

	switch (type) {
		case XeeTIFFByte:
		case XeeTIFFUndefined:
			return bytes[offset];
		case XeeTIFFSignedByte:
			return (int8_t)bytes[offset];
		case XeeTIFFShort:
			return [self uint16At:offset];
		case XeeTIFFSignedShort:
			return (int16_t)[self uint16At:offset];
		case XeeTIFFLong:
		case XeeTIFFSignedLong:
		case XeeTIFFIFD:
			return (int)[self uint32At:offset];
		default:
			return 0;
	}
}

- (XeeRational)rationalForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	size_t entry = [self entryForTag:tag];
	if (!entry)
		return XeeZeroRational;
	uint16_t type;
	size_t offset = [self firstValueOfEntry:entry type:&type];
	if (!offset || (type != XeeTIFFRational && type != XeeTIFFSignedRational))
		return XeeZeroRational;
	return XeeMakeRational((int)[self uint32At:offset], (int)[self uint32At:offset + 4]);
}

#pragma mark Changing values in place

- (void)setUInt16:(uint16_t)value at:(size_t)offset
{
	if (bigendian)
		XeeSetBEUInt16(bytes + offset, value);
	else
		XeeSetLEInt16(bytes + offset, (int16_t)value);
}

- (void)setUInt32:(uint32_t)value at:(size_t)offset
{
	if (bigendian)
		XeeSetBEUInt32(bytes + offset, value);
	else
		XeeSetLEInt32(bytes + offset, (int32_t)value);
}

// Writes an integer in the type the tag already has, so a SHORT stays a SHORT.
- (BOOL)setInteger:(int32_t)value forTag:(XeeEXIFTag)tag
{
	if (!writable)
		return NO;
	size_t entry = [self entryForTag:tag];
	if (!entry)
		return NO;
	uint16_t type;
	size_t offset = [self firstValueOfEntry:entry type:&type];
	if (!offset)
		return NO;

	switch (type) {
		case XeeTIFFByte:
		case XeeTIFFSignedByte:
			bytes[offset] = (uint8_t)value;
			return YES;
		case XeeTIFFShort:
		case XeeTIFFSignedShort:
			[self setUInt16:(uint16_t)value at:offset];
			return YES;
		case XeeTIFFLong:
		case XeeTIFFSignedLong:
			[self setUInt32:(uint32_t)value at:offset];
			return YES;
		default:
			return NO;
	}
}

- (BOOL)setShort:(int16_t)val forTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	return [self setInteger:val forTag:tag];
}

- (BOOL)setLong:(int32_t)val forTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	return [self setInteger:val forTag:tag];
}

- (BOOL)setRational:(XeeRational)val forTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set
{
	if (!writable)
		return NO;
	size_t entry = [self entryForTag:tag];
	if (!entry)
		return NO;
	uint16_t type;
	size_t offset = [self firstValueOfEntry:entry type:&type];
	if (!offset || (type != XeeTIFFRational && type != XeeTIFFSignedRational))
		return NO;
	[self setUInt32:(uint32_t)XeeRationalNumerator(val) at:offset];
	[self setUInt32:(uint32_t)XeeRationalDenominator(val) at:offset + 4];
	return YES;
}

#pragma mark Properties panel

- (NSArray<XeePropertyItem *> *)propertyArray
{
	return XeeEXIFPropertyItems(bytes, length);
}

@end
