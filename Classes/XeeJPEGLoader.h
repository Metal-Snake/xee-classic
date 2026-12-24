#import "XeeMultiImage.h"
#import "XeeJPEGUtilities.h"

#include "libjpeg/jpeglib.h"

@class XeeTileImage;

@interface XeeJPEGImage : XeeMultiImage {
	BOOL jpeg_created;
	struct jpeg_decompress_struct cinfo;
	struct jpeg_error_mgr jerr;
	struct XeeJPEGSource jsrc;

	int mcu_width, mcu_height;

	CSHandle *thumbhandle;

	__unsafe_unretained XeeTileImage *mainimage;

	// Owned here and freed in dealloc, not autoreleased: the loader runs as a coroutine, and
	// the autorelease pool around it is drained every time it returns.
	CGColorSpaceRef iccspace, cmykspace, srgbspace;
	uint8_t *cmykbuffer, *rgbxbuffer, *yuvbuffer;

	BOOL overwriting;
}

+ (NSArray *)fileTypes;
+ (BOOL)canOpenFile:(NSString *)name
		 firstBlock:(NSData *)block
		 attributes:(NSDictionary *)attributes;

@end
