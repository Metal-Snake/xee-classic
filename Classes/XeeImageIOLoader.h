#import "XeeMultiImage.h"

#include <Carbon/Carbon.h>

@interface XeeImageIOImage : XeeMultiImage {
	CGImageSourceRef source;
	int current_image;
	NSString *orientationextension; // of a format whose orientation can be saved, otherwise nil
}

+ (NSArray *)fileTypes;
+ (BOOL)canOpenFile:(NSString *)name
		 firstBlock:(NSData *)block
		 attributes:(NSDictionary *)attributes;

- (SEL)initLoader;
- (void)deallocLoader;
- (SEL)loadImage;
- (SEL)loadThumbnail;

// Also used by XeeAnimatedImage
+ (void)setDepthForImage:(XeeImage *)image
			  properties:(NSDictionary *)properties;
+ (NSString *)formatForType:(NSString *)type;

+ (NSArray *)convertCGProperties:(NSDictionary *)cgproperties;
+ (NSArray *)convertCGPropertyValues:(NSDictionary *)cgproperties
					   imageIOBundle:(NSBundle *)imageio;

@end
