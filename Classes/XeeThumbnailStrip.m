// This file is compiled with ARC, unlike most others (see the project's compiler flags).

#import "XeeThumbnailStrip.h"
#import "XeeImage.h"
#import "XeeListSource.h"
#import "XeePrefKeys.h"

#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const CGFloat XeeThumbnailItemSide = 72; // the thumbnail and the highlight around it
static const CGFloat XeeThumbnailMargin = 3;    // from the edge of the highlight to the thumbnail
static const CGFloat XeeThumbnailSpacing = 4;   // between two items
static const CGFloat XeeThumbnailStripInset = 6;
static const NSUInteger XeeThumbnailCacheSize = 2000;

static NSUserInterfaceItemIdentifier const XeeThumbnailItemIdentifier = @"XeeThumbnailItem";

#pragma mark - Views

// The background of one item, highlighted for the current image.
@interface XeeThumbnailItemView : NSView
@property (nonatomic) BOOL highlighted;
@end

@implementation XeeThumbnailItemView

- (void)setHighlighted:(BOOL)highlighted
{
	_highlighted = highlighted;
	[self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)rect
{
	if (!_highlighted)
		return;
	[[[NSColor selectedContentBackgroundColor] colorWithAlphaComponent:0.75] set];
	[[NSBezierPath bezierPathWithRoundedRect:[self bounds] xRadius:4 yRadius:4] fill];
}

@end

@interface XeeThumbnailItem : NSCollectionViewItem
@property (nonatomic, copy) NSString *thumbnailIdentifier; // of the image shown, nil without one
@end

@implementation XeeThumbnailItem

- (void)loadView
{
	NSRect frame = NSMakeRect(0, 0, XeeThumbnailItemSide, XeeThumbnailItemSide);
	XeeThumbnailItemView *view = [[XeeThumbnailItemView alloc] initWithFrame:frame];

	NSImageView *imageview = [[NSImageView alloc] initWithFrame:NSInsetRect(frame, XeeThumbnailMargin, XeeThumbnailMargin)];
	[imageview setImageScaling:NSImageScaleProportionallyDown];
	[imageview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
	[imageview unregisterDraggedTypes];
	[view addSubview:imageview];

	[self setView:view];
	[self setImageView:imageview];
}

- (void)setSelected:(BOOL)selected
{
	[super setSelected:selected];
	[(XeeThumbnailItemView *)[self view] setHighlighted:selected];
}

@end

// Leaves the keyboard to the image view, so that its keys go on working after a click.
@interface XeeThumbnailCollectionView : NSCollectionView
@end

@implementation XeeThumbnailCollectionView

- (BOOL)acceptsFirstResponder
{
	return NO;
}

@end

// Lets a mouse wheel, which only turns up and down, scroll the strip sideways.
@interface XeeThumbnailScrollView : NSScrollView
@end

@implementation XeeThumbnailScrollView

// Always the scroller that lies over the content: AppKit goes back to the style of the system
// settings by itself, and the other one takes room that the thumbnails need.
- (void)setScrollerStyle:(NSScrollerStyle)style
{
	[super setScrollerStyle:NSScrollerStyleOverlay];
}

- (void)scrollWheel:(NSEvent *)event
{
	if ([event hasPreciseScrollingDeltas] || [event scrollingDeltaX] != 0) {
		[super scrollWheel:event];
		return;
	}

	NSClipView *clipview = [self contentView];
	NSRect bounds = [clipview bounds];
	bounds.origin.x -= [event scrollingDeltaY] * (XeeThumbnailItemSide + XeeThumbnailSpacing);
	[clipview scrollToPoint:[clipview constrainBoundsRect:bounds].origin];
	[self reflectScrolledClipView:clipview];
}

@end

#pragma mark - Strip

@implementation XeeThumbnailStrip {
	NSScrollView *scrollview;
	NSCollectionView *collectionview;
	NSOperationQueue *queue;
	NSMutableDictionary<NSString *, NSOperation *> *operations; // by thumbnail identifier
	NSInteger shownindex;                                       // the image last scrolled to
}

@synthesize collectionView = collectionview;

+ (CGFloat)stripHeight
{
	return XeeThumbnailItemSide + 2 * XeeThumbnailStripInset + 1; // 1 for the line at the top
}

// Shared by all windows. Holds an NSNull for images that cannot be read.
+ (NSCache *)cache
{
	static NSCache *cache;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
		[cache setCountLimit:XeeThumbnailCacheSize];
	});
	return cache;
}

- (instancetype)initWithFrame:(NSRect)frame
{
	if (self = [super initWithFrame:frame]) {
		_clickedIndex = NSNotFound;
		shownindex = NSNotFound;
		operations = [NSMutableDictionary dictionary];

		queue = [[NSOperationQueue alloc] init];
		[queue setMaxConcurrentOperationCount:2];
		[queue setQualityOfService:NSQualityOfServiceUtility]; // the image itself comes first

		[self setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];

		NSCollectionViewFlowLayout *layout = [[NSCollectionViewFlowLayout alloc] init];
		[layout setScrollDirection:NSCollectionViewScrollDirectionHorizontal];
		[layout setItemSize:NSMakeSize(XeeThumbnailItemSide, XeeThumbnailItemSide)];
		[layout setMinimumInteritemSpacing:XeeThumbnailSpacing];
		[layout setMinimumLineSpacing:XeeThumbnailSpacing];
		[layout setSectionInset:NSEdgeInsetsMake(XeeThumbnailStripInset, XeeThumbnailStripInset,
												 XeeThumbnailStripInset, XeeThumbnailStripInset)];

		NSRect inner = NSMakeRect(0, 0, frame.size.width, frame.size.height - 1); // below the line
		scrollview = [[XeeThumbnailScrollView alloc] initWithFrame:inner];
		[scrollview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
		[scrollview setHasHorizontalScroller:YES];
		[scrollview setAutohidesScrollers:YES];
		[scrollview setScrollerStyle:NSScrollerStyleOverlay];
		[scrollview setDrawsBackground:NO];

		collectionview = [[XeeThumbnailCollectionView alloc] initWithFrame:inner];
		[collectionview setCollectionViewLayout:layout];
		[collectionview setDataSource:self];
		[collectionview setDelegate:self];
		[collectionview setSelectable:YES];
		[collectionview setAllowsEmptySelection:NO]; // a click beside the thumbnails changes nothing
		[collectionview setBackgroundColors:@[ [NSColor clearColor] ]];
		[collectionview registerClass:[XeeThumbnailItem class] forItemWithIdentifier:XeeThumbnailItemIdentifier];

		[scrollview setDocumentView:collectionview];
		[self addSubview:scrollview];
	}
	return self;
}

- (void)dealloc
{
	[queue cancelAllOperations];
	[collectionview setDataSource:nil];
	[collectionview setDelegate:nil];
}

- (void)drawRect:(NSRect)rect
{
	[[NSColor windowBackgroundColor] set];
	NSRectFill([self bounds]);
	[[NSColor separatorColor] set];
	NSRectFillUsingOperation(NSMakeRect(0, [self bounds].size.height - 1, [self bounds].size.width, 1),
							 NSCompositingOperationSourceOver);
}

- (void)setImageSource:(XeeImageSource *)source
{
	[queue cancelAllOperations];
	[operations removeAllObjects];
	_imageSource = source;
	shownindex = NSNotFound;
	[self reloadImages];
}

- (void)reloadImages
{
	[collectionview reloadData];
	[self showCurrentImage];
}

- (void)showCurrentImage
{
	[collectionview layoutSubtreeIfNeeded]; // scrolling needs the places of the items

	NSInteger index = [_imageSource indexOfCurrentImage];
	if (index < 0 || index >= [collectionview numberOfItemsInSection:0]) { // also NSNotFound
		[collectionview setSelectionIndexPaths:[NSSet set]];
		shownindex = NSNotFound;
		return;
	}

	NSIndexPath *indexpath = [NSIndexPath indexPathForItem:index inSection:0];
	NSSet *current = [NSSet setWithObject:indexpath];
	if (![[collectionview selectionIndexPaths] isEqual:current])
		[collectionview setSelectionIndexPaths:current];

	// Only follow the current image, so that a change in the folder does not scroll back a
	// strip that the user has scrolled elsewhere.
	if (index != shownindex) {
		[collectionview scrollToItemsAtIndexPaths:current
								   scrollPosition:NSCollectionViewScrollPositionCenteredHorizontally];
		shownindex = index;
	}

	// Another program, or Xee itself when saving, may have changed the file.
	XeeThumbnailItem *item = (XeeThumbnailItem *)[collectionview itemAtIndexPath:indexpath];
	if (item)
		[self showEntry:[_imageSource entryAtIndex:index] inItem:item];
}

- (void)viewDidChangeBackingProperties
{
	[super viewDidChangeBackingProperties];
	[self reloadImages]; // another screen may need larger thumbnails
}

- (NSInteger)collectionView:(NSCollectionView *)view numberOfItemsInSection:(NSInteger)section
{
	return [_imageSource numberOfImages];
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)view itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexpath
{
	XeeThumbnailItem *item = [view makeItemWithIdentifier:XeeThumbnailItemIdentifier forIndexPath:indexpath];
	[item setThumbnailIdentifier:nil]; // it may have shown another image before
	[self showEntry:[_imageSource entryAtIndex:[indexpath item]] inItem:item];
	return item;
}

- (void)collectionView:(NSCollectionView *)view didEndDisplayingItem:(NSCollectionViewItem *)item forRepresentedObjectAtIndexPath:(NSIndexPath *)indexpath
{
	// When scrolling quickly through many images, those already gone need no thumbnail.
	NSString *identifier = [(XeeThumbnailItem *)item thumbnailIdentifier];
	NSOperation *operation = identifier ? operations[identifier] : nil;
	if (operation && ![operation isExecuting]) {
		[operation cancel];
		[operations removeObjectForKey:identifier];
	}
}

- (void)collectionView:(NSCollectionView *)view didSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexpaths
{
	// Only clicks get here, not the selections made by showCurrentImage.
	NSIndexPath *indexpath = [indexpaths anyObject];
	if (!indexpath)
		return;
	_clickedIndex = [indexpath item];
	if (_target && _action)
		[NSApp sendAction:_action to:_target from:self];
}

#pragma mark - Thumbnails

- (void)showEntry:(XeeListEntry *)entry inItem:(XeeThumbnailItem *)item
{
	NSString *name = [entry descriptiveName];
	[[item view] setToolTip:name];
	[[item imageView] setAccessibilityLabel:name];

	CGFloat scale = [[self window] backingScaleFactor] ?: 2;
	NSInteger pixels = (XeeThumbnailItemSide - 2 * XeeThumbnailMargin) * scale;
	// Whether pictures are turned upright is a setting, so there can be two thumbnails.
	NSString *identifier = !entry ? nil : [NSString stringWithFormat:@"%@|%ld|%d",
							[entry thumbnailIdentifier], (long)pixels,
							[[NSUserDefaults standardUserDefaults] boolForKey:XeeUseOrientationKey]];
	if (identifier && [identifier isEqual:[item thumbnailIdentifier]])
		return;
	[item setThumbnailIdentifier:identifier];

	id cached = identifier ? [[XeeThumbnailStrip cache] objectForKey:identifier] : nil;
	if ([cached isKindOfClass:[NSImage class]]) {
		[[item imageView] setImage:cached];
		return;
	}

	// Until the thumbnail is ready, and for images that cannot be read, show the icon of the kind.
	NSString *extension = [name pathExtension];
	UTType *type = [extension length] ? [UTType typeWithFilenameExtension:extension] : nil;
	[[item imageView] setImage:[[NSWorkspace sharedWorkspace] iconForContentType:type ?: UTTypeImage]];

	if (identifier && !cached && !operations[identifier])
		[self startMakingThumbnailOfEntry:entry pixelSize:pixels identifier:identifier];
}

- (void)startMakingThumbnailOfEntry:(XeeListEntry *)entry pixelSize:(NSInteger)pixels identifier:(NSString *)identifier
{
	XeeImageSource *source = _imageSource;
	NSBlockOperation *operation = [[NSBlockOperation alloc] init];
	__weak XeeThumbnailStrip *weakself = self;
	__weak NSBlockOperation *weakoperation = operation;

	[operation addExecutionBlock:^{
		NSImage *image = [XeeThumbnailStrip makeThumbnailOfEntry:entry pixelSize:pixels];
		NSOperation *finished = weakoperation;
		// The source has the temporary files of an archive, which the entry needs until here.
		(void)[source numberOfImages];

		dispatch_async(dispatch_get_main_queue(), ^{
			[[XeeThumbnailStrip cache] setObject:image ?: (id)[NSNull null] forKey:identifier];
			[weakself operation:finished madeThumbnail:image identifier:identifier];
		});
	}];

	operations[identifier] = operation;
	[queue addOperation:operation];
}

- (void)operation:(NSOperation *)operation madeThumbnail:(NSImage *)image identifier:(NSString *)identifier
{
	if (operations[identifier] == operation)
		[operations removeObjectForKey:identifier];
	if (!image)
		return;

	for (XeeThumbnailItem *item in [collectionview visibleItems])
		if ([[item thumbnailIdentifier] isEqual:identifier])
			[[item imageView] setImage:image];
}

+ (NSImage *)makeThumbnailOfEntry:(XeeListEntry *)entry pixelSize:(NSInteger)pixels
{
	CGImageRef thumbnail = NULL;
	@try {
		NSString *path = [entry extractedPath];
		if (path)
			thumbnail = [self createThumbnailWithImageIO:path pixelSize:pixels];
		if (!thumbnail)
			thumbnail = [self createThumbnailWithLoaderOfEntry:entry pixelSize:pixels];
	}
	@catch (id exception) {
		NSLog(@"Couldn't make a thumbnail of %@: %@", [entry descriptiveName], exception);
	}
	if (!thumbnail)
		return nil;

	NSImage *image = [[NSImage alloc] initWithCGImage:thumbnail size:NSZeroSize];
	CGImageRelease(thumbnail);
	return image;
}

// The quick way: ImageIO uses the thumbnail in the file, or decodes a JPEG at a smaller size.
+ (CGImageRef)createThumbnailWithImageIO:(NSString *)path pixelSize:(NSInteger)pixels CF_RETURNS_RETAINED
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
	if (!source)
		return NULL;

	NSDictionary *options = @{
		(id)kCGImageSourceCreateThumbnailFromImageIfAbsent : @YES,
		(id)kCGImageSourceCreateThumbnailWithTransform : @([[NSUserDefaults standardUserDefaults] boolForKey:XeeUseOrientationKey]),
		(id)kCGImageSourceThumbnailMaxPixelSize : @(pixels),
		(id)kCGImageSourceShouldCacheImmediately : @YES, // decode here, not on the main thread
	};
	CGImageRef thumbnail = NULL;
	if (CGImageSourceGetCount(source) > 0)
		thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
	CFRelease(source);
	return thumbnail;
}

// For the formats that only Xee reads, and for images inside of PDF and SWF files.
+ (CGImageRef)createThumbnailWithLoaderOfEntry:(XeeListEntry *)entry pixelSize:(NSInteger)pixels CF_RETURNS_RETAINED
{
	XeeImage *image = [entry produceImage];
	while ([image needsLoading])
		[image runLoader];
	if (!image || [image failed])
		return NULL;

	[image setFrame:0];
	[image resetTransformations]; // turns it upright, if the settings say so
	CGImageRef fullimage = [image createCGImage];
	if (!fullimage)
		return NULL;

	CGFloat width = CGImageGetWidth(fullimage), height = CGImageGetHeight(fullimage);
	CGFloat factor = MIN(1, pixels / MAX(MAX(width, height), 1));
	size_t thumbwidth = MAX(1, round(width * factor)), thumbheight = MAX(1, round(height * factor));

	CGImageRef thumbnail = NULL;
	CGColorSpaceRef colourspace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, thumbwidth, thumbheight, 8, 0, colourspace,
												 (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	if (context) {
		CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
		CGContextDrawImage(context, CGRectMake(0, 0, thumbwidth, thumbheight), fullimage);
		thumbnail = CGBitmapContextCreateImage(context);
		CGContextRelease(context);
	}
	CGColorSpaceRelease(colourspace);
	CGImageRelease(fullimage);
	return thumbnail;
}

@end
