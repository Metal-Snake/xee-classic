#import "XeePNGLoader.h"
#import "XeeOrientationSaving.h"

int is_png_gray_palette(png_structp png, png_infop info);

@implementation XeePNGImage

// The colour space the PNG's pixels are in, by the chunks that describe it, in the order of
// precedence the PNG specification gives: an ICC profile (iCCP), then sRGB, then gamma (gAMA)
// with optional chromaticities (cHRM). Returns NULL when the file says nothing, or for a
// profile that doesn't fit the pixels (colour or grey).
static CGColorSpaceRef XeeCreatePNGColorSpace(png_structp png, png_infop info, BOOL hascolor)
{
	CGColorSpaceModel model = hascolor ? kCGColorSpaceModelRGB : kCGColorSpaceModelMonochrome;

	png_charp name;
	int compression;
	png_bytep profile;
	png_uint_32 profilelength;
	if (png_get_iCCP(png, info, &name, &compression, &profile, &profilelength)) {
		CFDataRef data = CFDataCreate(NULL, profile, profilelength);
		CGColorSpaceRef colorspace = CGColorSpaceCreateWithICCData(data);
		CFRelease(data);
		if (colorspace && CGColorSpaceGetModel(colorspace) == model)
			return colorspace;
		CGColorSpaceRelease(colorspace);
		// A broken or unfitting profile: fall through to the other chunks.
	}

	if (png_get_valid(png, info, PNG_INFO_sRGB)) {
		if (hascolor)
			return CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
		else
			return CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
	}

	// gAMA holds the encoding exponent (0.45455 for the usual 2.2); CoreGraphics wants the
	// decoding one.
	double filegamma;
	if (!png_get_gAMA(png, info, &filegamma) || filegamma <= 0)
		return NULL;
	CGFloat gamma = 1 / filegamma;
	BOOL haschromaticities = hascolor && png_get_valid(png, info, PNG_INFO_cHRM);

	// Linear light, as ImageIO does it. CoreGraphics' calibrated spaces (below) flatten the
	// curve near black, which loses the darkest levels of linear 16-bit images.
	if (fabs(gamma - 1) < 0.01 && !haschromaticities)
		return CGColorSpaceCreateWithName(hascolor ? kCGColorSpaceLinearSRGB : kCGColorSpaceLinearGray);

	// The XYZ values of the three primaries; their sum is the white point. Without a cHRM
	// chunk, the primaries and the D65 white of sRGB.
	double red[3] = { 0.4124, 0.2126, 0.0193 };
	double green[3] = { 0.3576, 0.7152, 0.1192 };
	double blue[3] = { 0.1805, 0.0722, 0.9505 };
	if (haschromaticities)
		png_get_cHRM_XYZ(png, info, &red[0], &red[1], &red[2], &green[0], &green[1], &green[2],
						 &blue[0], &blue[1], &blue[2]);
	CGFloat whitepoint[3] = { red[0] + green[0] + blue[0], red[1] + green[1] + blue[1], red[2] + green[2] + blue[2] };
	CGFloat blackpoint[3] = { 0, 0, 0 };
	if (whitepoint[1] <= 0)
		return NULL;

	if (!hascolor)
		return CGColorSpaceCreateCalibratedGray(whitepoint, blackpoint, gamma);

	CGFloat gammas[3] = { gamma, gamma, gamma };
	// Column by column: X = r * matrix[0] + g * matrix[3] + b * matrix[6], and so on.
	CGFloat matrix[9] = { red[0], red[1], red[2], green[0], green[1], green[2], blue[0], blue[1], blue[2] };
	return CGColorSpaceCreateCalibratedRGB(whitepoint, blackpoint, gammas, matrix);
}

// The orientation from the EXIF data or else the XMP metadata, as ImageIO does it: only from
// chunks before the pixels.
static XeeTransformation XeePNGOrientation(png_structp png, png_infop info)
{
	png_uint_32 exiflength;
	png_bytep exif;
	if (png_get_eXIf_1(png, info, &exiflength, &exif)) {
		XeeTransformation orientation = XeeOrientationInTIFF([NSData dataWithBytes:exif length:exiflength]);
		if (orientation != XeeUnknownTransformation)
			return orientation;
	}

	png_textp texts;
	int count = png_get_text(png, info, &texts, NULL);
	for (int i = 0; i < count; i++) {
		if (strcmp(texts[i].key, "XML:com.adobe.xmp") == 0 && texts[i].text)
			return XeeOrientationInXMP([NSData dataWithBytes:texts[i].text length:strlen(texts[i].text)]);
	}
	return XeeUnknownTransformation;
}

static void XeePNGReadData(png_structp png, png_bytep buf, png_size_t len)
{
	[(CSHandle *)png_get_io_ptr(png) readBytes:len toBuffer:buf];
}

+ (NSArray *)fileTypes
{
	return @[ @"png", NSFileTypeForHFSTypeCode('PNG '), NSFileTypeForHFSTypeCode('PNGf'), UTTypePNG.identifier ];
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes;
{
	if ([block length] > 8 && png_sig_cmp((png_const_bytep)[block bytes], 0, 8) == 0)
		return YES;
	return NO;
}

- (XeeSaveFormatFlags)losslessSaveFlags
{
	return [self orientationSaveFlags];
}

- (NSString *)losslessFormat
{
	return @"PNG";
}

- (NSString *)losslessExtension
{
	return @"png";
}

- (BOOL)losslessSaveTo:(NSString *)path flags:(XeeSaveFormatFlags)flags
{
	return [self saveOrientationTo:path];
}

- (SEL)initLoader
{
	png = NULL;
	info = NULL;

	png = png_create_read_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
	if (!png)
		return NULL;

	info = png_create_info_struct(png);
	if (!info)
		return NULL;

	if (setjmp(png_jmpbuf(png)))
		return NULL;

	png_set_read_fn(png, [self handle], XeePNGReadData);
	png_read_info(png, info); // read all PNG info up to image data

	width = png_get_image_width(png, info);
	height = png_get_image_height(png, info);
	bit_depth = png_get_bit_depth(png, info);
	color_type = png_get_color_type(png, info);

	switch (color_type) {
		case PNG_COLOR_TYPE_GRAY:
			[self setDepthGrey:bit_depth];
			break;
		case PNG_COLOR_TYPE_GRAY_ALPHA:
			[self setDepthGrey:bit_depth alpha:YES floating:NO];
			break;
		case PNG_COLOR_TYPE_PALETTE:
			[self setDepthIndexed:(1 << bit_depth)];
			break;
		case PNG_COLOR_TYPE_RGB:
			[self setDepthRGB:bit_depth];
			break;
		case PNG_COLOR_TYPE_RGB_ALPHA:
			[self setDepthRGBA:bit_depth];
			break;
	}

	if (color_type == PNG_COLOR_TYPE_RGB_ALPHA || color_type == PNG_COLOR_TYPE_GRAY_ALPHA ||
		png_get_valid(png, info, PNG_INFO_tRNS)) {
		if (png_get_valid(png, info, PNG_INFO_bKGD)) {
			png_color_16p background;
			// libpng gives the bKGD colour in the sample depth of the image; for palette
			// images it copies the palette entry, which is always 8 bits per channel.
			float scaling = color_type == PNG_COLOR_TYPE_PALETTE ? 255 : (1 << bit_depth) - 1;

			png_get_bKGD(png, info, &background);

			[self setBackgroundColor:[NSColor colorWithCalibratedRed:(float)background->red / scaling
															   green:(float)background->green / scaling
																blue:(float)background->blue / scaling
															   alpha:1]];
		}
	}

	[self setFormat:@"PNG"];

	XeeTransformation fileorientation = XeePNGOrientation(png, info);
	if (fileorientation != XeeUnknownTransformation)
		[self setCorrectOrientation:fileorientation];

	current_line = 0;
	current_pass = 0;

	return @selector(startLoading);
}

- (void)deallocLoader
{
	if (info)
		png_destroy_read_struct(&png, &info, NULL);
	if (png)
		png_destroy_read_struct(&png, NULL, NULL);
}

- (SEL)startLoading
{
	if (setjmp(png_jmpbuf(png)))
		return NULL;

	BOOL hasalpha = NO, hascolor = NO;
	BOOL use16bit = ![[NSUserDefaults standardUserDefaults] boolForKey:@"pngStrip16Bit"];

	switch (color_type) {
		case PNG_COLOR_TYPE_GRAY:
			if (bit_depth < 8)
				png_set_expand(png); // expand low-bit-depth grayscale images to 8 bits
			break;

		case PNG_COLOR_TYPE_GRAY_ALPHA:
			hasalpha = YES;
			break;

		case PNG_COLOR_TYPE_PALETTE:
			if (is_png_gray_palette(png, info)) {
				// Expand the palette to RGB, then reduce it to one grey channel. The palette
				// is grey already, so the weights don't matter; 1 means "no warning".
				png_set_palette_to_rgb(png);
				png_set_rgb_to_gray_fixed(png, 1, -1, -1);
			} else {
				png_set_expand(png); // expand palette images to RGB
				hascolor = YES;
			}
			break;

		case PNG_COLOR_TYPE_RGB:
			hascolor = YES;
			break;

		case PNG_COLOR_TYPE_RGB_ALPHA:
			hascolor = YES;
			hasalpha = YES;
			break;
	}

	if (png_get_valid(png, info, PNG_INFO_tRNS)) {
		png_set_expand(png); // expand transparency to RGBA/LA
		hasalpha = YES;
	}

	int type;

	if (bit_depth == 16 && use16bit) {
#ifndef __BIG_ENDIAN__
		if (bit_depth == 16)
			png_set_swap(png);
#endif

		if (hascolor) {
			if (hasalpha)
				type = XeeBitmapTypeRGBA16;
			else
				type = XeeBitmapTypeRGB16;
		} else {
			if (hasalpha)
				type = XeeBitmapTypeLumaAlpha16;
			else
				type = XeeBitmapTypeLuma16;
		}
	} else {
		if (bit_depth == 16)
			png_set_strip_16(png);

		if (hascolor) {
			if (hasalpha) {
				png_set_swap_alpha(png); // make ARGB values instead of RGBA
				type = XeeBitmapTypeARGB8;
			} else
				type = XeeBitmapTypeRGB8;
		} else {
			if (hasalpha)
				type = XeeBitmapTypeLumaAlpha8;
			else
				type = XeeBitmapTypeLuma8;
		}
	}

	interlace_passes = png_set_interlace_handling(png);
	png_read_update_info(png, info);

	if (![self allocWithType:type width:width height:height])
		return NULL;

	if (bytesperrow < png_get_rowbytes(png, info))
		return NULL; // shouldn't happen

	CGColorSpaceRef colorspace = XeeCreatePNGColorSpace(png, info, hascolor);
	[self setFileColorSpace:colorspace];
	CGColorSpaceRelease(colorspace);

	//	if(comments) [properties addObject:[XeePropertyItem itemWithLabel:
	//	NSLocalizedString(@"File comments",@"File comments section title")
	//	value:comments]];

	return @selector(loadImage);
}

- (SEL)loadImage
{
	if (setjmp(png_jmpbuf(png)))
		return NULL;

	while (!stop) {
		unsigned char *row = data;
		row += current_line * bytesperrow;

		png_read_row(png, row, NULL);

		current_line++;
		if (current_pass == interlace_passes - 1)
			[self setCompletedRowCount:current_line];

		if (current_line >= height) {
			current_line = 0;
			current_pass++;
			if (current_pass >= interlace_passes)
				return @selector(finishLoading);
		}
	}

	return @selector(loadImage);
}

- (SEL)finishLoading
{
	loaded = YES;
	if (setjmp(png_jmpbuf(png)))
		return NULL;

	png_read_end(png, info);

	png_textp comments;
	int num_comments = png_get_text(png, info, &comments, NULL);
	if (!num_comments)
		return NULL;

	NSMutableArray *commentarray = [NSMutableArray array];
	[properties addObject:[XeePropertyItem itemWithLabel:
											   NSLocalizedString(@"File comments", @"File comments section title")
												   value:commentarray
											  identifier:@"common.comments"]];

	for (int i = 0; i < num_comments; i++) {
		NSString *key;
		NSMutableString *text;

		key = [NSString stringWithCString:comments[i].key encoding:NSISOLatin1StringEncoding];

		if (comments[i].lang_key) {
			NSString *langkey = [NSString stringWithCString:comments[i].lang_key encoding:NSUTF8StringEncoding];
			if (langkey && [langkey length])
				key = [NSString stringWithFormat:@"%@ (%@)", key, langkey];
			text = [NSMutableString stringWithCString:comments[i].text encoding:NSUTF8StringEncoding];
		} else
			text = [NSMutableString stringWithCString:comments[i].text encoding:NSISOLatin1StringEncoding];

		[commentarray addObjectsFromArray:[XeePropertyItem itemsWithLabel:key textValue:text]];
	}

	[self triggerPropertyChangeAction];

	return NULL;
}

@end

int is_png_gray_palette(png_structp png, png_infop info)
{
	if (png_get_valid(png, info, PNG_INFO_tRNS))
		return 0;
	if (png_get_color_type(png, info) != PNG_COLOR_TYPE_PALETTE)
		return 0;

	png_colorp pal;
	int num;

	png_get_PLTE(png, info, &pal, &num);
	for (int i = 0; i < num; i++)
		if (pal[i].red != pal[i].green || pal[i].red != pal[i].blue)
			return 0;

	return 1;
}
