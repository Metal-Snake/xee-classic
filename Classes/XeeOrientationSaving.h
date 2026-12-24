#import "XeeImage.h"

// Saving a turned or flipped picture without touching its pixels: only the orientation in
// the file is changed, as cameras write it. JPEG files are turned for real instead, see
// XeeJPEGLosslessSaving.

// The orientation in the first image of a TIFF structure, which is also what a PNG has as
// its EXIF data. XeeUnknownTransformation if there is none.
extern XeeTransformation XeeOrientationInTIFF(NSData *tiff);
// The same for XMP metadata
extern XeeTransformation XeeOrientationInXMP(NSData *xmp);

// The variant of TIFF for files over 4 GB, whose orientation cannot be changed here
extern BOOL XeeIsBigTIFF(NSData *firstbytes);

// A copy of a PNG, TIFF or HEIC file with another orientation, or nil if that is not possible.
// It is read back with ImageIO to be sure that other programs see the orientation too.
extern NSData *XeeFileWithOrientation(NSData *file, XeeTransformation orientation, NSError **error);

// Appends a chunk with its length and checksum. The type has 4 characters.
extern void XeeAppendPNGChunk(NSMutableData *png, const char *type, NSData *contents);

// For the image classes of these formats, to build their lossless saving on
@interface XeeImage (OrientationSaving)

// Only while Xee itself follows the orientation in files; the picture would otherwise look
// unchanged after saving. Not for cropped pictures.
- (XeeSaveFormatFlags)orientationSaveFlags;
- (BOOL)saveOrientationTo:(NSString *)path;

@end
