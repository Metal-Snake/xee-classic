#import "XeeImageIOLoader.h"
#import "XeeOrientationSaving.h"
#import "XeeCGImage.h"

@implementation XeeImageIOImage

static size_t XeeImageIOGetBytes(void *info, void *buffer, size_t count)
{
	return [(CSHandle *)info readAtMost:count toBuffer:buffer];
}

static off_t XeeImageIOSkipBytes(void *info, off_t count)
{
	[(CSHandle *)info skipBytes:count];
	return [(CSHandle *)info offsetInFile];
}

static void XeeImageIORewind(void *info)
{
	[(CSHandle *)info seekToFileOffset:0];
}

static void XeeImageIOReleaseInfo(void *info)
{
	[(CSHandle *)info release];
}

+ (NSArray *)fileTypes
{
	// The type identifiers ImageIO reads, and their filename extensions: folders and
	// archives pick their pictures by extension, so without them TIFF, BMP, HEIC, WebP
	// and the other ImageIO-only formats were skipped while browsing.
	NSMutableArray *types = [NSMutableArray array];
	for (NSString *identifier in [NSBitmapImageRep imageTypes]) {
		[types addObject:identifier];
		for (NSString *extension in [UTType typeWithIdentifier:identifier].tags[UTTagClassFilenameExtension])
			[types addObject:[extension lowercaseString]];
	}
	return types;
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes
{
	return floor(NSAppKitVersionNumber) > NSAppKitVersionNumber10_3;
}

// The formats whose orientation XeeOrientationSaving can change. In files with several images
// it would have to be told which ones to turn.
+ (NSString *)extensionForSavingOrientationOfSource:(CGImageSourceRef)source
{
	if (CGImageSourceGetCount(source) != 1)
		return nil;
	NSString *type = (NSString *)CGImageSourceGetType(source);
	return [@{ @"public.tiff" : @"tiff", @"public.heic" : @"heic", @"public.heif" : @"heif" } objectForKey:type ?: @""];
}

// Turning the thumbnail inside the file does not turn the image.
- (BOOL)savesOrientation
{
	return orientationextension && [self currentSubImage] && currindex == 0;
}

- (XeeSaveFormatFlags)losslessSaveFlags
{
	return [self savesOrientation] ? [self orientationSaveFlags] : [super losslessSaveFlags];
}

- (NSString *)losslessFormat
{
	return [self savesOrientation] ? [self format] : [super losslessFormat];
}

- (NSString *)losslessExtension
{
	return [self savesOrientation] ? orientationextension : [super losslessExtension];
}

- (BOOL)losslessSaveTo:(NSString *)path flags:(XeeSaveFormatFlags)flags
{
	return [self savesOrientation] ? [self saveOrientationTo:path] : [super losslessSaveTo:path flags:flags];
}

- (SEL)initLoader
{
	source = NULL;

	NSMutableDictionary *options = [NSMutableDictionary dictionaryWithObjectsAndKeys:
															@YES, (NSString*)kCGImageSourceShouldAllowFloat,
															nil];

	if (ref) {
		NSString *type = [UTType typeWithFilenameExtension:[[self filename] pathExtension] conformingToType:UTTypeData].identifier;
		//if([type isEqual:(NSString *)kUTTypePICT]) return NULL;
		if (type)
			[options setObject:type forKey:(NSString *)kCGImageSourceTypeIdentifierHint];
	}

	[[self handle] seekToFileOffset:0];
	BOOL bigtiff = XeeIsBigTIFF([[self handle] readDataOfLengthAtMost:4]);
	[[self handle] seekToFileOffset:0];

	CGDataProviderSequentialCallbacks callbacks =
		{0,
		 XeeImageIOGetBytes, XeeImageIOSkipBytes, XeeImageIORewind, XeeImageIOReleaseInfo};

	CGDataProviderRef provider = CGDataProviderCreateSequential([[self handle] retain], &callbacks);
	if (!provider) {
		return NULL;
	}

	source = CGImageSourceCreateWithDataProvider(provider, (CFDictionaryRef)options);
	CGDataProviderRelease(provider);
	if (!source) {
		return NULL;
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, (CFDictionaryRef)options));
	if (!cgproperties) {
		return NULL;
	}

	width = [[cgproperties objectForKey:(NSString *)kCGImagePropertyPixelWidth] integerValue];
	height = [[cgproperties objectForKey:(NSString *)kCGImagePropertyPixelHeight] integerValue];

	[XeeImageIOImage setDepthForImage:self properties:cgproperties];
	[self setFormat:[XeeImageIOImage formatForType:(NSString *)CGImageSourceGetType(source)]];

	if (!bigtiff)
		orientationextension = [XeeImageIOImage extensionForSavingOrientationOfSource:source]; // a constant

	NSNumber *orientnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyOrientation];
	if (orientnum) {
		[self setCorrectOrientation:[orientnum intValue]];
	}

	[properties addObjectsFromArray:[XeeImageIOImage convertCGProperties:cgproperties]];

	current_image = 0;

	if (thumbonly) {
		return @selector(loadThumbnail);
	}
	return @selector(loadImage);
}

- (void)deallocLoader
{
	if (source) {
		CFRelease(source);
	}
}

- (SEL)loadImage
{
	size_t count = CGImageSourceGetCount(source);
	if (current_image == count) {
		return @selector(loadThumbnail);
	}

	NSDictionary *options = @{(NSString*)kCGImageSourceShouldAllowFloat: @YES,
							  (NSString*)kCGImageSourceShouldCache: @NO};

	CGImageRef cgimage = CGImageSourceCreateImageAtIndex(source, current_image++, (CFDictionaryRef)options);
	if (!cgimage) {
		return @selector(loadImage);
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, current_image - 1, (CFDictionaryRef)options));

	CFStringRef colormodel = (CFStringRef)[cgproperties objectForKey:(NSString *)kCGImagePropertyColorModel];
	NSNumber *isindexed = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsIndexed];
	NSNumber *hasalpha = [cgproperties objectForKey:(NSString *)kCGImagePropertyHasAlpha];
	//int framedepth=[[cgproperties objectForKey:(NSString *)kCGImagePropertyDepth] intValue];

	XeeBitmapImage *image = nil;

	if (!(colormodel && CFEqual(colormodel, kCGImagePropertyColorModelCMYK)) &&
		!(colormodel && CFEqual(colormodel, kCGImagePropertyColorModelLab)) &&
		!(isindexed && [isindexed boolValue])) {
		image = [[[XeeCGImage alloc] initWithCGImage:cgimage] autorelease];

		NSNumber *photometric = [[cgproperties objectForKey:@"{TIFF}"] objectForKey:@"PhotometricInterpretation"];
		if (photometric && [photometric intValue] == 0) {
			[(XeeCGImage *)image invertImage];
		}
	}

	if (!image) {
		int type;
		if (hasalpha && [hasalpha boolValue])
			type = XeeBitmapTypePremultipliedARGB8;
		else if (colormodel == kCGImagePropertyColorModelGray)
			type = XeeBitmapTypeLuma8;
		else
			type = XeeBitmapTypeNRGB8;

		size_t pixelwidth = CGImageGetWidth(cgimage);
		size_t pixelheight = CGImageGetHeight(cgimage);

		image = [[[XeeBitmapImage alloc] initWithType:type width:pixelwidth height:pixelheight] autorelease];

		if (image) {
			CGContextRef cgcontext = [image createCGContext];
			if (cgcontext) {
				CGContextDrawImage(cgcontext, CGRectMake(0, 0, pixelwidth, pixelheight), cgimage);
				CGContextRelease(cgcontext);
			} else {
				image = nil;
			}
		}
	}

	CGImageRelease(cgimage);

	if (!image) {
		return @selector(loadImage);
	}

	[XeeImageIOImage setDepthForImage:image properties:cgproperties];

	NSNumber *orientnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyOrientation];
	if (orientnum) {
		[image setCorrectOrientation:[orientnum intValue]];
	}

	[self addSubImage:image];
	[image setCompleted];

	return @selector(loadImage);
}

- (SEL)loadThumbnail
{
	loaded = !thumbonly;

	NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:
											  @NO, kCGImageSourceShouldCache,
											  @(thumbonly), kCGImageSourceCreateThumbnailFromImageIfAbsent,
											  nil];

	CGImageRef cgimage = CGImageSourceCreateThumbnailAtIndex(source, 0, (CFDictionaryRef)options);
	if (!cgimage) {
		return NULL;
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, (CFDictionaryRef)options));
	XeeCGImage *image = [[[XeeCGImage alloc] initWithCGImage:cgimage] autorelease];

	NSNumber *photometric = [[cgproperties objectForKey:@"{TIFF}"] objectForKey:@"PhotometricInterpretation"];
	if (photometric && [photometric intValue] == 0) {
		[image invertImage];
	}

	CGImageRelease(cgimage);

	if (!image) {
		return NULL;
	}

	[XeeImageIOImage setDepthForImage:image properties:cgproperties];
	[self addSubImage:image];
	[image setCompleted];

	loaded = YES;
	return NULL;
}

+ (void)setDepthForImage:(XeeImage *)image properties:(NSDictionary *)cgproperties
{
	NSString *colormodel = [cgproperties objectForKey:(NSString *)kCGImagePropertyColorModel]; // can be missing in broken files
	NSNumber *indexednum = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsIndexed];
	NSNumber *floatnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsFloat];
	NSNumber *alphanum = [cgproperties objectForKey:(NSString *)kCGImagePropertyHasAlpha];
	int framedepth = [[cgproperties objectForKey:(NSString *)kCGImagePropertyDepth] intValue];
	BOOL isindexed = indexednum && [indexednum boolValue];
	BOOL isfloat = floatnum && [floatnum boolValue];
	BOOL hasalpha = alphanum && [alphanum boolValue];

	if (isindexed) {
		[image setDepthIndexed:1 << framedepth];
	} else if ([colormodel isEqual:(NSString *)kCGImagePropertyColorModelGray]) {
		[image setDepthGrey:framedepth alpha:hasalpha floating:isfloat];
	} else if ([colormodel isEqual:(NSString *)kCGImagePropertyColorModelRGB]) {
		[image setDepthRGB:framedepth alpha:hasalpha floating:isfloat];
	} else if ([colormodel isEqual:(NSString *)kCGImagePropertyColorModelCMYK]) {
		[image setDepthCMYK:framedepth alpha:hasalpha];
	} else if ([colormodel isEqual:(NSString *)kCGImagePropertyColorModelLab]) {
		[image setDepthLab:framedepth alpha:hasalpha];
	}
}

+ (NSString *)formatForType:(NSString *)type
{
	static NSDictionary *formatdict = nil;
	if (!formatdict)
		formatdict = [[NSDictionary alloc] initWithObjectsAndKeys:
											   @"TIFF", @"public.tiff",
											   @"HEIC", @"public.heic",
											   @"HEIF", @"public.heif",
											   @"BMP", @"com.microsoft.bmp",
											   @"GIF", @"com.compuserve.gif",
											   @"JPEG", @"public.jpeg",
											   @"PICT", @"com.apple.pict",
											   @"PNG", @"public.png",
											   @"WebP", @"org.webmproject.webp",
											   @"AVIF", @"public.avif",
											   @"AVIF", @"public.avis",
											   @"HEIC", @"public.heics",
											   @"QTIF", @"com.apple.quicktime-image",
											   @"TGA", @"com.truevision.tga-image",
											   @"SGI", @"com.sgi.sgi-image",
											   @"PSD", @"com.adobe.photoshop-image",
											   @"PNTG", @"com.apple.macpaint-image",
											   @"FPX", @"com.kodak.flashpix-image",
											   @"JPEG2000", @"public.jpeg-2000",
											   @"ICO", @"com.microsoft.ico",
											   @"XBM", @"public.xbitmap-image",
											   @"EXR", @"com.ilm.openexr-image",
											   @"Fax", @"public.fax",
											   @"Icns", @"com.apple.icns",
											   @"Radiance", @"public.radiance",
											   @"PCX", @"cx.c3.pcx",
											   @"IFF ILBM", @"com.ea.iff-ilbm",
											   @"DNG", @"com.adobe.raw-image",
											   @"Leica", @"com.leica.raw-image",
											   @"RAW", @"com.panasonic.raw-image",
											   @"DCR", @"com.kodak.raw-image",
											   @"CR2", @"com.canon.cr2-raw-image",
											   @"CRW", @"com.canon.crw-raw-image",
											   @"MRW", @"com.konicaminolta.raw-image",
											   @"RAF", @"com.fuji.raw-image",
											   @"NEF", @"com.nikon.raw-image",
											   @"ORF", @"com.olympus.raw-image",
											   @"SRF", @"com.sony.raw-image",
											   @"PEF", @"com.pentax.raw-image",
											   nil];

	NSString *shortformat = [formatdict objectForKey:type];
	if (shortformat) {
		return shortformat;
	} else {
		return type;
	}
}

+ (NSArray *)convertCGProperties:(NSDictionary *)cgproperties
{
	NSMutableArray *array = [NSMutableArray array];
	NSBundle *imageio = [NSBundle bundleWithIdentifier:@"com.apple.ImageIO.framework"];

	for (NSString *key in cgproperties) {
		id value = [cgproperties objectForKey:key];
		if (![value isKindOfClass:[NSDictionary class]]) {
			continue;
		}

		NSString *keyname = [imageio localizedStringForKey:key value:key table:@"CGImageSource"];

		[array addObject:[XeePropertyItem itemWithLabel:keyname
												  value:[self convertCGPropertyValues:value imageIOBundle:imageio]
											 identifier:[NSString stringWithFormat:@"%@.%@", @"imageio", key]]];
	}

	[array sortUsingSelector:@selector(compare:)];

	[array addObject:[XeePropertyItem itemWithLabel:
										  NSLocalizedString(@"More properties", @"More properties (from ImageIO.framework) section title")
											  value:[self convertCGPropertyValues:cgproperties imageIOBundle:imageio]]];

	return array;
}

+ (NSArray *)convertCGPropertyValues:(NSDictionary *)cgproperties imageIOBundle:(NSBundle *)imageio
{
	NSMutableArray *array = [NSMutableArray array];
	for (NSString *key in cgproperties) {
		id value = [cgproperties objectForKey:key];
		key = [imageio localizedStringForKey:key value:key table:@"CGImageSource"];

		if ([value isKindOfClass:[NSDictionary class]]) {
			continue;
		} else if ([value isKindOfClass:[NSArray class]]) {
			[array addObjectsFromArray:[XeePropertyItem itemsWithLabel:key valueArray:value]];
		} else {
			[array addObject:[XeePropertyItem itemWithLabel:key value:value]];
		}
	}
	[array sortUsingSelector:@selector(compare:)];
	return array;
}

@end
