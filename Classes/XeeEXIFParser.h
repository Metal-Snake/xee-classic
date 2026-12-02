#import <Cocoa/Cocoa.h>
#import "XeeParser.h"

#import "XeeTypes.h"

NS_ASSUME_NONNULL_BEGIN

@class XeePropertyItem;

// Tags and tag sets

typedef NS_ENUM(uint16_t, XeeEXIFTag) {
	XeeOrientationTag = 0x0112,
	XeeThumbnailOffsetTag = 0x0201,
	XeeThumbnailLengthTag = 0x0202,
	XeeFocalPlaneXResolution = 0xa20e,
	XeeFocalPlaneYResolution = 0xa20f
};

typedef NS_ENUM(NSInteger, XeeEXIFTagSet) {
	XeeStandardTagSet
};

// Rationals

typedef struct {
	int num, denom;
} XeeRational;

static inline XeeRational XeeMakeRational(int num, int denom)
{
	XeeRational res = {num, denom};
	return res;
}

static inline int XeeRationalNumerator(XeeRational r)
{
	return r.num;
}

static inline int XeeRationalDenominator(XeeRational r)
{
	return r.denom;
}

#define XeeZeroRational XeeMakeRational(0, 1);

// Reads EXIF data: the TIFF structure that follows "Exif\0\0" in a JPEG APP1 segment.
//
// Single tags are read straight from the IFDs (image file directories), and can be
// changed in place in a buffer the parser was given as mutable; the lossless JPEG
// saving uses that to reset the orientation. Every read is checked against the buffer
// length, since the data comes from files of any origin.
//
// propertyArray, for the properties panel, lets ImageIO read all of the metadata
// (including GPS and maker notes) and formats the values; see XeeEXIFProperties.m.
@interface XeeEXIFParser : NSObject <XeeParser> {
	NSData *dataobj; // keeps the bytes alive when the parser made its own copy
	uint8_t *bytes;
	size_t length;
	BOOL bigendian;
	BOOL writable;
}

- (instancetype)init UNAVAILABLE_ATTRIBUTE;
- (nullable instancetype)initWithBuffer:(const uint8_t *)exifdata length:(int)len;
- (nullable instancetype)initWithBuffer:(uint8_t *)exifdata
								 length:(int)len
								mutable:(BOOL)isMutable NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithData:(NSData *)data;

// The first value of a tag, searched in IFD0, the EXIF, GPS and interoperability IFDs
// and IFD1 (the thumbnail), in this order; 0 or nil when the tag is missing.
- (nullable NSString *)stringForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set;
- (int)integerForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set;
- (XeeRational)rationalForTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set;

// Overwrite the first value of an existing tag, in the tag's own type (BYTE, SHORT or
// LONG for the integer setters). Return NO when the parser is not mutable, the tag is
// missing or has an unsuitable type.
- (BOOL)setShort:(int16_t)val forTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set;
- (BOOL)setLong:(int32_t)val forTag:(XeeEXIFTag)tag set:(XeeEXIFTagSet)set;
- (BOOL)setRational:(XeeRational)val
			 forTag:(XeeEXIFTag)tag
				set:(XeeEXIFTagSet)set;

- (NSArray<XeePropertyItem *> *)propertyArray;

@end

// Properties panel items for EXIF data, read with ImageIO (XeeEXIFProperties.m).
NSArray<XeePropertyItem *> *XeeEXIFPropertyItems(const uint8_t *exifdata, size_t length);

NS_ASSUME_NONNULL_END
