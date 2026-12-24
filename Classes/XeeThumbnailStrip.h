#import <Cocoa/Cocoa.h>

@class XeeImageSource, XeeListEntry;

// A row of thumbnails of all images of a source, shown below the image in a browser window.
// Clicking one asks the target to show that image.
//
// Based on the thumbnail strip by Kahlil (https://github.com/kahlil88mph/xee).
@interface XeeThumbnailStrip : NSView <NSCollectionViewDataSource, NSCollectionViewDelegate>

+ (CGFloat)stripHeight;

@property (nonatomic, strong) XeeImageSource *imageSource;

// Not retained: the target owns the strip and has to clear this before it goes away.
@property (nonatomic, assign) id target;
@property (nonatomic, assign) SEL action; // sent with the strip; the chosen image is clickedIndex
@property (nonatomic, readonly) NSInteger clickedIndex;

// To be called when the list of images of the source changed.
- (void)reloadImages;
// To be called when the source moved to another image, or the image itself changed.
- (void)showCurrentImage;

@property (nonatomic, readonly) NSCollectionView *collectionView;

// Makes the thumbnail of an image, at most this many pixels wide and high and never larger
// than the image. Takes its time: not for the main thread. Returns nil if it cannot be read.
+ (NSImage *)makeThumbnailOfEntry:(XeeListEntry *)entry pixelSize:(NSInteger)pixels;

@end
