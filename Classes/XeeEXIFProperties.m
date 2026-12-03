#import "XeeEXIFParser.h"
#import "XeeProperties.h"

#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <math.h>

// The properties panel items for EXIF data. ImageIO reads the data (all standard EXIF,
// TIFF and GPS fields, and the maker notes of several camera makers); this file turns
// its raw values into readable text.
//
// ImageIO only reads metadata from an image file, so the EXIF data is put into a tiny
// JPEG (one white pixel) as its APP1 segment.

enum {
	XeeEXIFCameraGroup,
	XeeEXIFImageGroup,
	XeeEXIFOtherGroup,
};

#pragma mark Number formatting

// A number with `minimumDecimals` to `maximumDecimals` decimals, written the way the
// user's region writes numbers (3.99 or 3,99), without thousands separators.
static NSString *XeeNumberString(double value, int minimumDecimals, int maximumDecimals)
{
	NSNumberFormatter *formatter = [[[NSNumberFormatter alloc] init] autorelease];
	[formatter setLocale:[NSLocale currentLocale]];
	[formatter setNumberStyle:NSNumberFormatterDecimalStyle];
	[formatter setUsesGroupingSeparator:NO];
	[formatter setMinimumFractionDigits:minimumDecimals];
	[formatter setMaximumFractionDigits:maximumDecimals];
	[formatter setRoundingMode:NSNumberFormatterRoundHalfUp];
	NSString *text = [formatter stringFromNumber:@(value)];
	// Rounding a small negative number to zero gives "-0".
	return [text isEqualToString:@"-0"] ? @"0" : text;
}

// A number with at most `decimals` decimals and no trailing zeros: 34, 3.99, 1.8.
static NSString *XeeDecimalString(double value, int decimals)
{
	return XeeNumberString(value, 0, decimals);
}

static BOOL XeeIsNumber(id value)
{
	return [value isKindOfClass:[NSNumber class]];
}

static NSString *XeeShortened(NSString *text)
{
	return [text length] > 200 ? [[text substringToIndex:200] stringByAppendingString:@"…"] : text;
}

// Any value ImageIO gives, as text: numbers, strings, and lists of them.
static NSString *XeeGenericString(id value)
{
	if (XeeIsNumber(value))
		return XeeDecimalString([value doubleValue], 4);
	if ([value isKindOfClass:[NSString class]])
		return XeeShortened(value);
	if ([value isKindOfClass:[NSArray class]]) {
		NSMutableArray *parts = [NSMutableArray array];
		for (id element in value) {
			NSString *part = XeeGenericString(element);
			if (part)
				[parts addObject:part];
		}
		return [parts count] ? XeeShortened([parts componentsJoinedByString:@", "]) : nil;
	}
	return nil;
}

// Labels and values are translated in EXIF.strings, a table of their own, since many of
// them are short common words ("Normal", "Auto") that mean other things elsewhere.
static NSString *XeeLocalized(NSString *text)
{
	return [[NSBundle mainBundle] localizedStringForKey:text value:text table:@"EXIF"];
}

// The name for a numeric code, or the number itself for codes not in the table.
static NSString *XeeEnumString(id value, NSDictionary<NSNumber *, NSString *> *names)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	NSString *name = names[@([value intValue])];
	return name ? XeeLocalized(name) : XeeGenericString(value);
}

static id XeeFirstElement(id value)
{
	if ([value isKindOfClass:[NSArray class]])
		return [value count] ? [value objectAtIndex:0] : nil;
	return value;
}

#pragma mark Formatters for single fields

// Each takes the field's value and the whole dictionary it is in (for related fields
// such as the reference of a GPS coordinate), and returns the text or nil.
typedef NSString *(^XeeEXIFFormatter)(id value, NSDictionary *dictionary);

// "2003:12:04 06:46:52" as "2003-12-04 06:46:52", with a time zone offset if there is one.
static NSString *XeeDateString(id value, NSString *offset)
{
	if (![value isKindOfClass:[NSString class]])
		return XeeGenericString(value);
	NSMutableString *text = [NSMutableString stringWithString:value];
	if ([text length] >= 10 && [text characterAtIndex:4] == ':' && [text characterAtIndex:7] == ':') {
		[text replaceCharactersInRange:NSMakeRange(4, 1) withString:@"-"];
		[text replaceCharactersInRange:NSMakeRange(7, 1) withString:@"-"];
	}
	if ([offset isKindOfClass:[NSString class]] && [offset length])
		[text appendFormat:@" %@", offset];
	return text;
}

static XeeEXIFFormatter XeeDateFormatter(NSString *offsetKey)
{
	return [[^NSString *(id value, NSDictionary *dictionary) {
		return XeeDateString(value, dictionary[offsetKey]);
	} copy] autorelease];
}

static NSString *XeeExposureTime(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value) || [value doubleValue] <= 0)
		return XeeGenericString(value);
	double seconds = [value doubleValue];
	if (seconds >= 0.5)
		return [NSString stringWithFormat:@"%@ s", XeeDecimalString(seconds, 2)];
	// Short times are shown as fractions, the way cameras write them: 1/250 s.
	double denominator = 1 / seconds;
	if (fabs(denominator - round(denominator)) < 0.05 * denominator)
		return [NSString stringWithFormat:@"1/%.0f s", round(denominator)];
	return [NSString stringWithFormat:@"%@ s", XeeDecimalString(seconds, 4)];
}

static NSString *XeeAperture(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	return [NSString stringWithFormat:@"f/%@", XeeDecimalString([value doubleValue], 1)];
}

// APEX aperture value Av: f-number = 2^(Av/2).
static NSString *XeeAPEXAperture(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value) || fabs([value doubleValue]) > 32)
		return XeeGenericString(value);
	return XeeAperture(@(pow(2, [value doubleValue] / 2)), dictionary);
}

// APEX shutter speed value Tv: exposure time = 2^-Tv seconds.
static NSString *XeeAPEXShutterSpeed(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value) || fabs([value doubleValue]) > 32)
		return XeeGenericString(value);
	return XeeExposureTime(@(pow(2, -[value doubleValue])), dictionary);
}

static NSString *XeeComponentsConfiguration(id value, NSDictionary *dictionary)
{
	if (![value isKindOfClass:[NSArray class]])
		return XeeGenericString(value);
	NSArray *names = @[ @"", @"Y", @"Cb", @"Cr", @"R", @"G", @"B" ];
	NSMutableArray *parts = [NSMutableArray array];
	for (id component in value) {
		int index = XeeIsNumber(component) ? [component intValue] : 0;
		if (index > 0 && index < (int)[names count])
			[parts addObject:names[index]];
	}
	return [parts count] ? [parts componentsJoinedByString:@" "] : XeeGenericString(value);
}

static NSString *XeeMillimetres(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	return [NSString stringWithFormat:@"%@ mm", XeeDecimalString([value doubleValue], 2)];
}

static NSString *XeeExposureValue(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	double ev = [value doubleValue];
	NSString *number = XeeDecimalString(ev, 2);
	return [NSString stringWithFormat:@"%@%@ EV", ev > 0 && ![number isEqualToString:@"0"] ? @"+" : @"", number];
}

static NSString *XeeISO(id value, NSDictionary *dictionary)
{
	return XeeGenericString(XeeFirstElement(value));
}

static NSString *XeeSubjectDistance(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	double metres = [value doubleValue];
	if (isinf(metres) || metres >= 4294967295.0)
		return XeeLocalized(@"Infinity");
	return [NSString stringWithFormat:@"%@ m", XeeDecimalString(metres, 2)];
}

static NSString *XeeDigitalZoom(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	if ([value doubleValue] == 0)
		return XeeLocalized(@"None");
	return [NSString stringWithFormat:@"%@×", XeeDecimalString([value doubleValue], 2)];
}

// The Flash field is a set of bits (EXIF 2.32, 4.6.5).
static NSString *XeeFlash(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	int flash = [value intValue];
	if (flash & 0x20)
		return XeeLocalized(@"No flash function");

	NSMutableArray *parts = [NSMutableArray arrayWithObject:XeeLocalized(flash & 0x01 ? @"Fired" : @"Did not fire")];
	switch ((flash >> 3) & 3) {
		case 1:
			[parts addObject:XeeLocalized(@"forced on")];
			break;
		case 2:
			[parts addObject:XeeLocalized(@"forced off")];
			break;
		case 3:
			[parts addObject:XeeLocalized(@"auto mode")];
			break;
	}
	if (flash & 0x40)
		[parts addObject:XeeLocalized(@"red-eye reduction")];
	switch ((flash >> 1) & 3) {
		case 2:
			[parts addObject:XeeLocalized(@"no return light detected")];
			break;
		case 3:
			[parts addObject:XeeLocalized(@"return light detected")];
			break;
	}
	return [parts componentsJoinedByString:@", "];
}

// Focal lengths and apertures of a lens: "18–55 mm f/3.5–5.6"; zeros mean unknown.
static NSString *XeeLensSpecification(id value, NSDictionary *dictionary)
{
	if (![value isKindOfClass:[NSArray class]] || [value count] < 4)
		return XeeGenericString(value);
	double values[4];
	for (int i = 0; i < 4; i++)
		values[i] = XeeIsNumber(value[i]) ? [value[i] doubleValue] : 0;

	NSMutableArray *parts = [NSMutableArray array];
	if (values[0] > 0)
		[parts addObject:values[1] > values[0]
				? [NSString stringWithFormat:@"%@–%@ mm", XeeDecimalString(values[0], 2), XeeDecimalString(values[1], 2)]
				: [NSString stringWithFormat:@"%@ mm", XeeDecimalString(values[0], 2)]];
	if (values[2] > 0)
		[parts addObject:values[3] > values[2]
				? [NSString stringWithFormat:@"f/%@–%@", XeeDecimalString(values[2], 1), XeeDecimalString(values[3], 1)]
				: [NSString stringWithFormat:@"f/%@", XeeDecimalString(values[2], 1)]];
	return [parts count] ? [parts componentsJoinedByString:@" "] : nil;
}

static NSString *XeeImageSize(id value, NSDictionary *dictionary)
{
	id height = dictionary[(NSString *)kCGImagePropertyExifPixelYDimension];
	if (!XeeIsNumber(value) || !XeeIsNumber(height))
		return XeeGenericString(value);
	return [NSString stringWithFormat:@"%@ × %@", value, height];
}

static NSString *XeeResolution(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	id vertical = dictionary[(NSString *)kCGImagePropertyTIFFYResolution];
	int unit = [dictionary[(NSString *)kCGImagePropertyTIFFResolutionUnit] intValue];
	NSString *unitName = unit == 3 ? @"dots per cm" : unit == 1 ? @"" : @"dpi";
	NSString *horizontalText = XeeDecimalString([value doubleValue], 2);
	NSString *numbers = horizontalText;
	if (XeeIsNumber(vertical) && [vertical doubleValue] != [value doubleValue])
		numbers = [NSString stringWithFormat:@"%@ × %@", horizontalText, XeeDecimalString([vertical doubleValue], 2)];
	return [unitName length] ? [NSString stringWithFormat:@"%@ %@", numbers, XeeLocalized(unitName)] : numbers;
}

// ImageIO gives GPS coordinates in degrees and the hemisphere separately.
static NSString *XeeCoordinate(id value, NSString *reference)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	double degrees = fabs([value doubleValue]);
	int wholeDegrees = (int)floor(degrees);
	double minutes = (degrees - wholeDegrees) * 60;
	int wholeMinutes = (int)floor(minutes);
	double seconds = (minutes - wholeMinutes) * 60;
	NSString *text = [NSString stringWithFormat:@"%d° %d′ %@″", wholeDegrees, wholeMinutes, XeeNumberString(seconds, 2, 2)];
	if ([reference isKindOfClass:[NSString class]] && [reference length])
		text = [text stringByAppendingFormat:@" %@", reference];
	return text;
}

static NSString *XeeLatitude(id value, NSDictionary *dictionary)
{
	return XeeCoordinate(value, dictionary[(NSString *)kCGImagePropertyGPSLatitudeRef]);
}

static NSString *XeeLongitude(id value, NSDictionary *dictionary)
{
	return XeeCoordinate(value, dictionary[(NSString *)kCGImagePropertyGPSLongitudeRef]);
}

static NSString *XeeAltitude(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	BOOL belowSeaLevel = [dictionary[(NSString *)kCGImagePropertyGPSAltitudeRef] intValue] == 1;
	return [NSString stringWithFormat:@"%@%@ m", belowSeaLevel ? @"-" : @"", XeeDecimalString([value doubleValue], 1)];
}

static NSString *XeeGPSTime(id value, NSDictionary *dictionary)
{
	NSString *time = XeeGenericString(value);
	id date = dictionary[(NSString *)kCGImagePropertyGPSDateStamp];
	if ([date isKindOfClass:[NSString class]])
		time = [NSString stringWithFormat:@"%@ %@", XeeDateString(date, nil), time];
	return [time stringByAppendingString:@" UTC"];
}

static NSString *XeeDirection(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	NSString *reference = dictionary[(NSString *)kCGImagePropertyGPSImgDirectionRef];
	NSString *north = [reference isEqual:@"M"] ? XeeLocalized(@"magnetic north") : [reference isEqual:@"T"] ? XeeLocalized(@"true north") : nil;
	NSString *text = [NSString stringWithFormat:@"%@°", XeeDecimalString([value doubleValue], 2)];
	return north ? [NSString stringWithFormat:@"%@ (%@)", text, north] : text;
}

static NSString *XeeSpeed(id value, NSDictionary *dictionary)
{
	if (!XeeIsNumber(value))
		return XeeGenericString(value);
	NSString *reference = dictionary[(NSString *)kCGImagePropertyGPSSpeedRef];
	NSString *unit = [reference isEqual:@"M"] ? @"mph" : [reference isEqual:@"N"] ? @"knots" : @"km/h";
	return [NSString stringWithFormat:@"%@ %@", XeeDecimalString([value doubleValue], 2), XeeLocalized(unit)];
}

static XeeEXIFFormatter XeeEnumFormatter(NSDictionary<NSNumber *, NSString *> *names)
{
	return [[^NSString *(id value, NSDictionary *dictionary) {
		return XeeEnumString(value, names);
	} copy] autorelease];
}

#pragma mark The fields shown by name

// A field of an ImageIO dictionary that is shown with its own label and formatting.
@interface XeeEXIFField : NSObject {
@public
	NSString *dictionary, *key, *label;
	int group;
	XeeEXIFFormatter format;
}
@end

@implementation XeeEXIFField
- (void)dealloc
{
	[format release];
	[super dealloc];
}
@end

static void XeeAddField(NSMutableArray *fields, CFStringRef dictionary, CFStringRef key, NSString *label, int group, XeeEXIFFormatter format)
{
	XeeEXIFField *field = [[[XeeEXIFField alloc] init] autorelease];
	field->dictionary = (NSString *)dictionary;
	field->key = (NSString *)key;
	field->label = label;
	field->group = group;
	field->format = [format copy];
	[fields addObject:field];
}

// The fields in the order they are shown. A label that is already shown is skipped, so
// a field from the maker notes ({ExifAux}) only appears when standard EXIF lacks it.
static NSArray<XeeEXIFField *> *XeeEXIFFields(void)
{
	static NSArray *fields;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableArray *list = [NSMutableArray array];
		CFStringRef tiff = kCGImagePropertyTIFFDictionary, exif = kCGImagePropertyExifDictionary;
		CFStringRef aux = kCGImagePropertyExifAuxDictionary, gps = kCGImagePropertyGPSDictionary;
		XeeEXIFFormatter text = ^NSString *(id value, NSDictionary *dictionary) {
			return XeeGenericString(value);
		};
		int camera = XeeEXIFCameraGroup, image = XeeEXIFImageGroup;

		XeeAddField(list, tiff, kCGImagePropertyTIFFMake, @"Camera Make", camera, text);
		XeeAddField(list, tiff, kCGImagePropertyTIFFModel, @"Camera Model", camera, text);
		XeeAddField(list, exif, kCGImagePropertyExifBodySerialNumber, @"Camera Serial Number", camera, text);
		XeeAddField(list, aux, kCGImagePropertyExifAuxSerialNumber, @"Camera Serial Number", camera, text);
		XeeAddField(list, exif, kCGImagePropertyExifCameraOwnerName, @"Camera Owner", camera, text);
		XeeAddField(list, aux, kCGImagePropertyExifAuxOwnerName, @"Camera Owner", camera, text);
		XeeAddField(list, exif, kCGImagePropertyExifLensMake, @"Lens Make", camera, text);
		XeeAddField(list, exif, kCGImagePropertyExifLensModel, @"Lens Model", camera, text);
		XeeAddField(list, aux, kCGImagePropertyExifAuxLensModel, @"Lens Model", camera, text);
		XeeAddField(list, exif, kCGImagePropertyExifLensSpecification, @"Lens Specification", camera, ^NSString *(id v, NSDictionary *d) {
			return XeeLensSpecification(v, d);
		});
		XeeAddField(list, aux, kCGImagePropertyExifAuxLensInfo, @"Lens Specification", camera, ^NSString *(id v, NSDictionary *d) {
			return XeeLensSpecification(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifLensSerialNumber, @"Lens Serial Number", camera, text);
		XeeAddField(list, aux, kCGImagePropertyExifAuxLensSerialNumber, @"Lens Serial Number", camera, text);
		XeeAddField(list, tiff, kCGImagePropertyTIFFSoftware, @"Software", camera, text);
		XeeAddField(list, aux, kCGImagePropertyExifAuxFirmware, @"Firmware", camera, text);

		XeeAddField(list, exif, kCGImagePropertyExifDateTimeOriginal, @"Date Taken", image, XeeDateFormatter((NSString *)kCGImagePropertyExifOffsetTimeOriginal));
		XeeAddField(list, exif, kCGImagePropertyExifDateTimeDigitized, @"Date Digitized", image, XeeDateFormatter((NSString *)kCGImagePropertyExifOffsetTimeDigitized));
		XeeAddField(list, tiff, kCGImagePropertyTIFFDateTime, @"Date Modified", image, XeeDateFormatter((NSString *)kCGImagePropertyExifOffsetTime));
		XeeAddField(list, exif, kCGImagePropertyExifExposureTime, @"Exposure Time", image, ^NSString *(id v, NSDictionary *d) {
			return XeeExposureTime(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifFNumber, @"Aperture", image, ^NSString *(id v, NSDictionary *d) {
			return XeeAperture(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifExposureProgram, @"Exposure Program", image, XeeEnumFormatter(@{
			@0 : @"Not defined", @1 : @"Manual", @2 : @"Normal program", @3 : @"Aperture priority", @4 : @"Shutter priority",
			@5 : @"Creative program", @6 : @"Action program", @7 : @"Portrait mode", @8 : @"Landscape mode"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifISOSpeedRatings, @"ISO Speed", image, ^NSString *(id v, NSDictionary *d) {
			return XeeISO(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifExposureBiasValue, @"Exposure Bias", image, ^NSString *(id v, NSDictionary *d) {
			return XeeExposureValue(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifMeteringMode, @"Metering Mode", image, XeeEnumFormatter(@{
			@0 : @"Unknown", @1 : @"Average", @2 : @"Center-weighted average", @3 : @"Spot", @4 : @"Multi-spot",
			@5 : @"Pattern", @6 : @"Partial", @255 : @"Other"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifFlash, @"Flash", image, ^NSString *(id v, NSDictionary *d) {
			return XeeFlash(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifFocalLength, @"Focal Length", image, ^NSString *(id v, NSDictionary *d) {
			return XeeMillimetres(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifFocalLenIn35mmFilm, @"35 mm Focal Length", image, ^NSString *(id v, NSDictionary *d) {
			return XeeMillimetres(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifSubjectDistance, @"Subject Distance", image, ^NSString *(id v, NSDictionary *d) {
			return XeeSubjectDistance(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifWhiteBalance, @"White Balance", image, XeeEnumFormatter(@{@0 : @"Auto", @1 : @"Manual"}));
		XeeAddField(list, exif, kCGImagePropertyExifLightSource, @"Light Source", image, XeeEnumFormatter(@{
			@0 : @"Unknown", @1 : @"Daylight", @2 : @"Fluorescent", @3 : @"Tungsten", @4 : @"Flash", @9 : @"Fine weather",
			@10 : @"Cloudy", @11 : @"Shade", @12 : @"Daylight fluorescent", @13 : @"Day white fluorescent",
			@14 : @"Cool white fluorescent", @15 : @"White fluorescent", @17 : @"Standard light A", @18 : @"Standard light B",
			@19 : @"Standard light C", @20 : @"D55", @21 : @"D65", @22 : @"D75", @23 : @"D50", @24 : @"ISO studio tungsten",
			@255 : @"Other"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifExposureMode, @"Exposure Mode", image, XeeEnumFormatter(@{@0 : @"Auto", @1 : @"Manual", @2 : @"Auto bracket"}));
		XeeAddField(list, exif, kCGImagePropertyExifSceneCaptureType, @"Scene Capture Type", image, XeeEnumFormatter(@{
			@0 : @"Standard", @1 : @"Landscape", @2 : @"Portrait", @3 : @"Night scene"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifDigitalZoomRatio, @"Digital Zoom", image, ^NSString *(id v, NSDictionary *d) {
			return XeeDigitalZoom(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifContrast, @"Contrast", image, XeeEnumFormatter(@{@0 : @"Normal", @1 : @"Low", @2 : @"High"}));
		XeeAddField(list, exif, kCGImagePropertyExifSaturation, @"Saturation", image, XeeEnumFormatter(@{@0 : @"Normal", @1 : @"Low", @2 : @"High"}));
		XeeAddField(list, exif, kCGImagePropertyExifSharpness, @"Sharpness", image, XeeEnumFormatter(@{@0 : @"Normal", @1 : @"Soft", @2 : @"Hard"}));
		XeeAddField(list, exif, kCGImagePropertyExifBrightnessValue, @"Brightness", image, ^NSString *(id v, NSDictionary *d) {
			return XeeExposureValue(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifPixelXDimension, @"Image Size", image, ^NSString *(id v, NSDictionary *d) {
			return XeeImageSize(v, d);
		});
		XeeAddField(list, tiff, kCGImagePropertyTIFFOrientation, @"Orientation", image, XeeEnumFormatter(@{
			@1 : @"Normal", @2 : @"Mirrored horizontally", @3 : @"Turned 180°", @4 : @"Mirrored vertically",
			@5 : @"Mirrored horizontally, turned 90° counter-clockwise", @6 : @"Turned 90° clockwise",
			@7 : @"Mirrored horizontally, turned 90° clockwise", @8 : @"Turned 90° counter-clockwise"
		}));
		XeeAddField(list, tiff, kCGImagePropertyTIFFXResolution, @"Resolution", image, ^NSString *(id v, NSDictionary *d) {
			return XeeResolution(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifColorSpace, @"Colour Space", image, XeeEnumFormatter(@{@1 : @"sRGB", @65535 : @"Uncalibrated"}));
		XeeAddField(list, tiff, kCGImagePropertyTIFFImageDescription, @"Description", image, text);
		XeeAddField(list, tiff, kCGImagePropertyTIFFArtist, @"Artist", image, text);
		XeeAddField(list, tiff, kCGImagePropertyTIFFCopyright, @"Copyright", image, text);
		XeeAddField(list, exif, kCGImagePropertyExifUserComment, @"User Comment", image, text);

		XeeAddField(list, gps, kCGImagePropertyGPSLatitude, @"Latitude", image, ^NSString *(id v, NSDictionary *d) {
			return XeeLatitude(v, d);
		});
		XeeAddField(list, gps, kCGImagePropertyGPSLongitude, @"Longitude", image, ^NSString *(id v, NSDictionary *d) {
			return XeeLongitude(v, d);
		});
		XeeAddField(list, gps, kCGImagePropertyGPSAltitude, @"Altitude", image, ^NSString *(id v, NSDictionary *d) {
			return XeeAltitude(v, d);
		});
		XeeAddField(list, gps, kCGImagePropertyGPSTimeStamp, @"GPS Time", image, ^NSString *(id v, NSDictionary *d) {
			return XeeGPSTime(v, d);
		});
		XeeAddField(list, gps, kCGImagePropertyGPSImgDirection, @"Direction", image, ^NSString *(id v, NSDictionary *d) {
			return XeeDirection(v, d);
		});
		XeeAddField(list, gps, kCGImagePropertyGPSSpeed, @"Speed", image, ^NSString *(id v, NSDictionary *d) {
			return XeeSpeed(v, d);
		});

		// Fields in the "other" group that read better formatted.
		int other = XeeEXIFOtherGroup;
		XeeAddField(list, exif, kCGImagePropertyExifApertureValue, @"Aperture Value", other, ^NSString *(id v, NSDictionary *d) {
			return XeeAPEXAperture(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifMaxApertureValue, @"Max Aperture Value", other, ^NSString *(id v, NSDictionary *d) {
			return XeeAPEXAperture(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifShutterSpeedValue, @"Shutter Speed Value", other, ^NSString *(id v, NSDictionary *d) {
			return XeeAPEXShutterSpeed(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifComponentsConfiguration, @"Components Configuration", other, ^NSString *(id v, NSDictionary *d) {
			return XeeComponentsConfiguration(v, d);
		});
		XeeAddField(list, exif, kCGImagePropertyExifSensingMethod, @"Sensing Method", other, XeeEnumFormatter(@{
			@1 : @"Not defined", @2 : @"One-chip colour area sensor", @3 : @"Two-chip colour area sensor",
			@4 : @"Three-chip colour area sensor", @5 : @"Colour sequential area sensor", @7 : @"Trilinear sensor",
			@8 : @"Colour sequential linear sensor"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifFileSource, @"File Source", other, XeeEnumFormatter(@{
			@1 : @"Film scanner", @2 : @"Print scanner", @3 : @"Digital camera"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifSceneType, @"Scene Type", other, XeeEnumFormatter(@{@1 : @"Directly photographed"}));
		XeeAddField(list, exif, kCGImagePropertyExifCustomRendered, @"Custom Rendered", other, XeeEnumFormatter(@{@0 : @"Normal process", @1 : @"Custom process"}));
		XeeAddField(list, exif, kCGImagePropertyExifGainControl, @"Gain Control", other, XeeEnumFormatter(@{
			@0 : @"None", @1 : @"Low gain up", @2 : @"High gain up", @3 : @"Low gain down", @4 : @"High gain down"
		}));
		XeeAddField(list, exif, kCGImagePropertyExifFocalPlaneResolutionUnit, @"Focal Plane Resolution Unit", other, XeeEnumFormatter(@{
			@2 : @"Inches", @3 : @"Centimetres"
		}));
		fields = [list copy];
	});
	return fields;
}

// Fields that the formatters above already show as part of another field.
static NSSet<NSString *> *XeeFieldsShownElsewhere(void)
{
	static NSSet *keys;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		keys = [[NSSet alloc] initWithObjects:
								  (NSString *)kCGImagePropertyExifOffsetTimeOriginal, (NSString *)kCGImagePropertyExifOffsetTimeDigitized,
								  (NSString *)kCGImagePropertyExifOffsetTime, (NSString *)kCGImagePropertyExifPixelYDimension,
								  (NSString *)kCGImagePropertyTIFFYResolution, (NSString *)kCGImagePropertyTIFFResolutionUnit,
								  (NSString *)kCGImagePropertyGPSLatitudeRef, (NSString *)kCGImagePropertyGPSLongitudeRef,
								  (NSString *)kCGImagePropertyGPSAltitudeRef, (NSString *)kCGImagePropertyGPSDateStamp,
								  (NSString *)kCGImagePropertyGPSImgDirectionRef, (NSString *)kCGImagePropertyGPSSpeedRef, nil];
	});
	return keys;
}

#pragma mark The other fields

// "ContinuousDrive" as "Continuous Drive", "ISOSetting" as "ISO Setting".
static NSString *XeeLabelFromKey(NSString *key)
{
	NSMutableString *label = [NSMutableString string];
	NSUInteger count = [key length];
	for (NSUInteger i = 0; i < count; i++) {
		unichar character = [key characterAtIndex:i];
		BOOL upper = character >= 'A' && character <= 'Z';
		BOOL previousLower = i > 0 && [key characterAtIndex:i - 1] >= 'a' && [key characterAtIndex:i - 1] <= 'z';
		BOOL nextLower = i + 1 < count && [key characterAtIndex:i + 1] >= 'a' && [key characterAtIndex:i + 1] <= 'z';
		BOOL previousUpper = i > 0 && [key characterAtIndex:i - 1] >= 'A' && [key characterAtIndex:i - 1] <= 'Z';
		if (upper && i > 0 && (previousLower || (previousUpper && nextLower)))
			[label appendString:@" "];
		[label appendFormat:@"%C", character];
	}
	return label;
}

// The maker note dictionaries ImageIO knows, with the name shown before their fields.
static NSArray<NSArray<NSString *> *> *XeeMakerDictionaries(void)
{
	return @[
		@[ (NSString *)kCGImagePropertyMakerAppleDictionary, @"Apple" ],
		@[ (NSString *)kCGImagePropertyMakerCanonDictionary, @"Canon" ],
		@[ (NSString *)kCGImagePropertyMakerNikonDictionary, @"Nikon" ],
		@[ (NSString *)kCGImagePropertyMakerMinoltaDictionary, @"Minolta" ],
		@[ (NSString *)kCGImagePropertyMakerFujiDictionary, @"Fujifilm" ],
		@[ (NSString *)kCGImagePropertyMakerOlympusDictionary, @"Olympus" ],
		@[ (NSString *)kCGImagePropertyMakerPentaxDictionary, @"Pentax" ],
	];
}

#pragma mark Reading with ImageIO

// A JPEG of one white pixel, written once by ImageIO, to carry the EXIF data.
static NSData *XeeCarrierJPEG(void)
{
	static NSData *jpeg;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		uint8_t pixel = 255;
		CGColorSpaceRef grey = CGColorSpaceCreateDeviceGray();
		CGContextRef context = CGBitmapContextCreate(&pixel, 1, 1, 8, 1, grey, (CGBitmapInfo)kCGImageAlphaNone);
		CGImageRef image = CGBitmapContextCreateImage(context);
		NSMutableData *data = [NSMutableData data];
		CGImageDestinationRef destination = CGImageDestinationCreateWithData((CFMutableDataRef)data, (CFStringRef)UTTypeJPEG.identifier, 1, NULL);
		CGImageDestinationAddImage(destination, image, NULL);
		if (CGImageDestinationFinalize(destination))
			jpeg = [data copy];
		CFRelease(destination);
		CGImageRelease(image);
		CGContextRelease(context);
		CGColorSpaceRelease(grey);
	});
	return jpeg;
}

static NSDictionary *XeeImageIOPropertiesOfEXIF(const uint8_t *exifdata, size_t length)
{
	NSData *carrier = XeeCarrierJPEG();
	if (!carrier || [carrier length] < 2)
		return nil;

	// An APP1 segment holds at most 65533 bytes after its marker; longer EXIF data is cut,
	// which keeps everything the IFDs at its start point to within that range.
	size_t exifLength = MIN(length, (size_t)(0xffff - 2 - 6));
	NSMutableData *jpeg = [NSMutableData dataWithCapacity:[carrier length] + exifLength + 10];
	[jpeg appendBytes:[carrier bytes] length:2]; // SOI
	uint16_t segmentLength = (uint16_t)(2 + 6 + exifLength);
	uint8_t header[] = {0xff, 0xe1, segmentLength >> 8, segmentLength & 0xff, 'E', 'x', 'i', 'f', 0, 0};
	[jpeg appendBytes:header length:sizeof(header)];
	[jpeg appendBytes:exifdata length:exifLength];
	[jpeg appendBytes:(const uint8_t *)[carrier bytes] + 2 length:[carrier length] - 2];

	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)jpeg, NULL);
	if (!source)
		return nil;
	NSDictionary *properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
	CFRelease(source);
	return properties;
}

NSArray<XeePropertyItem *> *XeeEXIFPropertyItems(const uint8_t *exifdata, size_t length)
{
	NSDictionary *properties = XeeImageIOPropertiesOfEXIF(exifdata, length);
	if (!properties)
		return @[];

	NSMutableArray *groups[3] = {[NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
	NSMutableSet *shownLabels = [NSMutableSet set];
	NSMutableSet *usedFields = [NSMutableSet set]; // "{Dictionary}Key"

	for (XeeEXIFField *field in XeeEXIFFields()) {
		NSDictionary *dictionary = properties[field->dictionary];
		id value = dictionary[field->key];
		if (!value || [shownLabels containsObject:field->label])
			continue;
		[usedFields addObject:[field->dictionary stringByAppendingString:field->key]];
		NSString *text = field->format(value, dictionary);
		if (![text length])
			continue;
		[groups[field->group] addObject:[XeePropertyItem itemWithLabel:XeeLocalized(field->label) value:text]];
		[shownLabels addObject:field->label];
	}

	// Everything else, with labels made from ImageIO's keys; maker note fields are
	// marked with the maker's name.
	NSMutableArray *otherDictionaries = [NSMutableArray arrayWithObjects:
															@[ (NSString *)kCGImagePropertyTIFFDictionary, @"" ],
															@[ (NSString *)kCGImagePropertyExifDictionary, @"" ],
															@[ (NSString *)kCGImagePropertyGPSDictionary, @"GPS " ],
															@[ (NSString *)kCGImagePropertyExifAuxDictionary, @"" ], nil];
	for (NSArray *maker in XeeMakerDictionaries())
		[otherDictionaries addObject:@[ maker[0], [maker[1] stringByAppendingString:@": "] ]];

	for (NSArray *entry in otherDictionaries) {
		NSDictionary *dictionary = properties[entry[0]];
		if (![dictionary isKindOfClass:[NSDictionary class]])
			continue;
		for (NSString *key in [[dictionary allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
			if ([usedFields containsObject:[entry[0] stringByAppendingString:key]] || [XeeFieldsShownElsewhere() containsObject:key])
				continue;
			if ([[key stringByTrimmingCharactersInSet:[NSCharacterSet decimalDigitCharacterSet]] length] == 0)
				continue;
			id value = dictionary[key];
			NSString *text;
			if ([key hasSuffix:@"Version"] && [value isKindOfClass:[NSArray class]])
				text = [XeeGenericString(value) stringByReplacingOccurrencesOfString:@", " withString:@"."];
			else
				text = XeeGenericString(value);
			if (![text length])
				continue;
			NSString *prefix = [key hasPrefix:@"GPS"] ? @"" : entry[1];
			NSString *label = [prefix stringByAppendingString:XeeLabelFromKey(key)];
			[groups[XeeEXIFOtherGroup] addObject:[XeePropertyItem itemWithLabel:label value:text]];
		}
	}

	NSMutableArray *items = [NSMutableArray array];
	if ([groups[XeeEXIFCameraGroup] count])
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"EXIF camera properties", @"EXIF camera properties section title")
												  value:groups[XeeEXIFCameraGroup]
											 identifier:@"exif.camera"]];
	if ([groups[XeeEXIFImageGroup] count])
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"EXIF image properties", @"EXIF image properties section title")
												  value:groups[XeeEXIFImageGroup]
											 identifier:@"exif.image"]];
	if ([groups[XeeEXIFOtherGroup] count])
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"EXIF other properties", @"EXIF other properties section title")
												  value:groups[XeeEXIFOtherGroup]
											 identifier:@"exif.other"]];
	return items;
}
