#import "XeeAnimatedImage.h"
#import "XeeImageIOLoader.h"
#import "XeeOrientationSaving.h"

static const uint8_t PNGSignature[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};

static uint32_t UInt32BE(const uint8_t *bytes)
{
	return (uint32_t)bytes[0] << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3];
}

NSData *XeePNGWithoutHiddenPicture(NSData *file)
{
	const uint8_t *bytes = [file bytes];
	size_t length = [file length];
	if (length < sizeof(PNGSignature) || memcmp(bytes, PNGSignature, sizeof(PNGSignature)) != 0)
		return file;

	NSMutableData *result = [NSMutableData dataWithCapacity:length];
	[result appendBytes:PNGSignature length:sizeof(PNGSignature)];

	uint32_t canvaswidth = 0, canvasheight = 0;
	int framecontrols = 0;
	size_t position = sizeof(PNGSignature);
	while (length - position >= 12) {
		size_t size = UInt32BE(bytes + position);
		if (size > length - position - 12)
			break;
		const char *type = (const char *)bytes + position + 4;
		const uint8_t *contents = bytes + position + 8;

		if (memcmp(type, "IHDR", 4) == 0 && size >= 8) {
			canvaswidth = UInt32BE(contents);
			canvasheight = UInt32BE(contents + 4);
		}

		if (memcmp(type, "fcTL", 4) == 0 && size == 26) {
			// The new first picture has to fill the canvas.
			if (framecontrols == 0 && (UInt32BE(contents + 4) != canvaswidth || UInt32BE(contents + 8) != canvasheight))
				return file;
			framecontrols++;
		}

		if (memcmp(type, "IDAT", 4) == 0) {
			if (framecontrols)
				return file; // it is the first frame
		} else if (memcmp(type, "fdAT", 4) == 0 && size >= 4 && framecontrols == 1) {
			// The same pixels, only without the sequence number.
			XeeAppendPNGChunk(result, "IDAT", [NSData dataWithBytes:contents + 4 length:size - 4]);
		} else {
			[result appendBytes:bytes + position length:size + 12];
		}
		position += size + 12;
	}
	[result appendBytes:bytes + position length:length - position];
	if (!framecontrols)
		return file;

	// The chunks of the animation are numbered without gaps.
	uint32_t sequencenumber = 0;
	NSMutableData *renumbered = [NSMutableData dataWithCapacity:[result length]];
	[renumbered appendBytes:PNGSignature length:sizeof(PNGSignature)];
	bytes = [result bytes];
	length = [result length];
	position = sizeof(PNGSignature);
	while (length - position >= 12) {
		size_t size = UInt32BE(bytes + position);
		if (size > length - position - 12)
			break;
		const char *type = (const char *)bytes + position + 4;
		if ((memcmp(type, "fcTL", 4) == 0 || memcmp(type, "fdAT", 4) == 0) && size >= 4) {
			NSMutableData *contents = [NSMutableData dataWithBytes:bytes + position + 8 length:size];
			uint32_t number = CFSwapInt32HostToBig(sequencenumber++);
			[contents replaceBytesInRange:NSMakeRange(0, 4) withBytes:&number];
			XeeAppendPNGChunk(renumbered, memcmp(type, "fcTL", 4) == 0 ? "fcTL" : "fdAT", contents);
		} else {
			[renumbered appendBytes:bytes + position length:size + 12];
		}
		position += size + 12;
	}
	[renumbered appendBytes:bytes + position length:length - position];
	return renumbered;
}

#pragma mark Decoder

// Decodes frames into bitmaps of premultiplied ARGB, one of them in advance on a queue of its own.
// It is separate from the image so that the queue can finish its work after the image is gone.
@interface XeeAnimationDecoder : NSObject {
	CGImageSourceRef source; // after loading only used on the queue
	dispatch_queue_t queue;
	NSTimeInterval *durations;

	uint8_t *preparedpixels;
	NSInteger requestedframe, lastrequest; // only used on the main thread
	_Atomic NSInteger finishedrequest;
	BOOL preparedsuccessfully;

  @public
	NSInteger framecount;
	size_t width, height, bytesperrow;
	CGColorSpaceRef colorspace;
}

- (id)initWithSource:(CGImageSourceRef)imagesource width:(size_t)framewidth height:(size_t)frameheight;
- (NSTimeInterval)durationOfFrame:(NSInteger)frame;
- (BOOL)setUpBitmapWithBytesPerRow:(size_t)rowbytes;

// Decodes a frame now. Going back can take long, as the frames build on each other.
- (BOOL)decodeFrame:(NSInteger)frame into:(uint8_t *)pixels;

// Starts decoding a frame, unless that is already done or under way. YES when it is done.
- (BOOL)prepareFrame:(NSInteger)frame;
// Copies the prepared frame. NO if it could not be decoded.
- (BOOL)copyPreparedFrameTo:(uint8_t *)pixels;

@end

@implementation XeeAnimationDecoder

// The time a frame is shown, or 0 if the file has no animation. ImageIO raises short times, but
// also gives the original ones.
static NSTimeInterval XeeFrameDuration(CGImageSourceRef source, NSInteger frame)
{
	NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, frame, NULL));
	for (NSString *format in @[ (id)kCGImagePropertyPNGDictionary, (id)kCGImagePropertyWebPDictionary,
								(id)kCGImagePropertyHEICSDictionary, @"{AVIS}" ]) {
		NSDictionary *animation = [properties objectForKey:format];
		NSNumber *duration = [animation objectForKey:@"UnclampedDelayTime"] ?: [animation objectForKey:@"DelayTime"];
		if (!duration)
			continue;
		// Like browsers do, and XeeGIFImage: such files were not meant to run that fast.
		return [duration doubleValue] < 0.011 ? 0.1 : [duration doubleValue];
	}
	return 0;
}

- (id)initWithSource:(CGImageSourceRef)imagesource width:(size_t)framewidth height:(size_t)frameheight
{
	if (self = [super init]) {
		source = (CGImageSourceRef)CFRetain(imagesource);
		width = framewidth;
		height = frameheight;
		requestedframe = -1;
		queue = dispatch_queue_create("cx.c3.xee.animation", DISPATCH_QUEUE_SERIAL);

		framecount = CGImageSourceGetCount(source);
		durations = calloc(framecount, sizeof(NSTimeInterval));
		if (framecount < 2 || !durations) {
			[self release];
			return nil;
		}
		for (NSInteger i = 0; i < framecount; i++) {
			@autoreleasepool {
				durations[i] = XeeFrameDuration(source, i);
			}
			if (durations[i] == 0) { // several pictures in a file, but no animation
				[self release];
				return nil;
			}
		}
	}
	return self;
}

- (void)dealloc
{
	if (source)
		CFRelease(source);
	if (queue)
		dispatch_release(queue);
	CGColorSpaceRelease(colorspace);
	free(durations);
	free(preparedpixels);
	[super dealloc];
}

- (NSTimeInterval)durationOfFrame:(NSInteger)frame
{
	return durations[frame];
}

- (BOOL)setUpBitmapWithBytesPerRow:(size_t)rowbytes
{
	bytesperrow = rowbytes;
	preparedpixels = calloc(height, rowbytes);
	return preparedpixels != NULL;
}

- (CGImageRef)createImageOfFrame:(NSInteger)frame CF_RETURNS_RETAINED
{
	return CGImageSourceCreateImageAtIndex(source, frame, (CFDictionaryRef)@{(id)kCGImageSourceShouldCache : @NO});
}

- (BOOL)drawFrame:(NSInteger)frame into:(uint8_t *)pixels
{
	BOOL success = NO;
	@autoreleasepool {
		CGImageRef image = [self createImageOfFrame:frame];
		if (image && !colorspace) {
			// The colours stay as they are in the file, if it has any. All frames share them.
			CGColorSpaceRef imagespace = CGImageGetColorSpace(image);
			if (imagespace && CGColorSpaceGetModel(imagespace) == kCGColorSpaceModelRGB && CGColorSpaceSupportsOutput(imagespace))
				colorspace = CGColorSpaceRetain(imagespace);
			else
				colorspace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
		}
		CGContextRef context = !image ? NULL : CGBitmapContextCreate(pixels, width, height, 8, bytesperrow, colorspace,
																	 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
		if (context) {
			CGContextSetBlendMode(context, kCGBlendModeCopy); // also replace what is transparent now
			CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
			CGContextRelease(context);
			success = YES;
		}
		CGImageRelease(image);
	}
	return success;
}

- (BOOL)decodeFrame:(NSInteger)frame into:(uint8_t *)pixels
{
	__block BOOL success;
	dispatch_sync(queue, ^{
		success = [self drawFrame:frame into:pixels];
	});
	return success;
}

- (BOOL)prepareFrame:(NSInteger)frame
{
	if (requestedframe != frame) {
		requestedframe = frame;
		NSInteger request = ++lastrequest;
		dispatch_async(queue, ^{
			preparedsuccessfully = [self drawFrame:frame into:preparedpixels];
			finishedrequest = request;
		});
	}
	return finishedrequest == lastrequest; // then the queue has nothing left to do
}

- (BOOL)copyPreparedFrameTo:(uint8_t *)pixels
{
	if (!preparedsuccessfully)
		return NO;
	memcpy(pixels, preparedpixels, height * bytesperrow);
	return YES;
}

@end

#pragma mark Image

@implementation XeeAnimatedImage

// The other loaders offer these formats already.
+ (NSArray *)fileTypes
{
	return @[];
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes
{
	const uint8_t *bytes = [block bytes];
	size_t length = [block length];

	// WebP: a flag in the extended header
	if (length >= 21 && memcmp(bytes, "RIFF", 4) == 0 && memcmp(bytes + 8, "WEBPVP8X", 8) == 0)
		return (bytes[20] & 0x02) != 0;

	// HEIC and AVIF: the main brand
	if (length >= 12 && memcmp(bytes + 4, "ftyp", 4) == 0) {
		for (NSString *brand in @[ @"msf1", @"hevc", @"hevx", @"avis" ])
			if (memcmp(bytes + 8, [brand UTF8String], 4) == 0)
				return YES;
		return NO;
	}

	// PNG: the chunk acTL comes before the pixels.
	if (length > sizeof(PNGSignature) && memcmp(bytes, PNGSignature, sizeof(PNGSignature)) == 0) {
		size_t position = sizeof(PNGSignature);
		while (position < length && length - position >= 8) {
			if (memcmp(bytes + position + 4, "acTL", 4) == 0)
				return YES;
			if (memcmp(bytes + position + 4, "IDAT", 4) == 0)
				return NO;
			position += (size_t)UInt32BE(bytes + position) + 12;
		}
		return YES; // it lies beyond the first block, for example after a large colour profile
	}

	return NO;
}

- (void)dealloc
{
	[animationtimer invalidate];
	[animationtimer release];
	[decoder release];
	[super dealloc];
}

// Returning NULL here leaves the file to the loader for pictures without animation.
- (SEL)initLoader
{
	NSData *file = XeePNGWithoutHiddenPicture([[self handle] remainingFileContents]);
	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)file, NULL);
	if (!source)
		return NULL;
	[(id)source autorelease];

	if (CGImageSourceGetCount(source) < 2 || CGImageSourceGetStatusAtIndex(source, 0) != kCGImageStatusComplete)
		return NULL;

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
	NSInteger pixelwidth = [[cgproperties objectForKey:(id)kCGImagePropertyPixelWidth] integerValue];
	NSInteger pixelheight = [[cgproperties objectForKey:(id)kCGImagePropertyPixelHeight] integerValue];
	if (pixelwidth <= 0 || pixelheight <= 0)
		return NULL;

	decoder = [[XeeAnimationDecoder alloc] initWithSource:source width:pixelwidth height:pixelheight];
	if (!decoder)
		return NULL;

	width = pixelwidth;
	height = pixelheight;
	[XeeImageIOImage setDepthForImage:self properties:cgproperties];
	[self setFormat:[XeeImageIOImage formatForType:(NSString *)CGImageSourceGetType(source)]];
	[self setCorrectOrientation:[[cgproperties objectForKey:(id)kCGImagePropertyOrientation] intValue]];

	NSTimeInterval totalduration = 0;
	for (NSInteger i = 0; i < decoder->framecount; i++)
		totalduration += [decoder durationOfFrame:i];
	[properties addObject:[XeePropertyItem subSectionItemWithLabel:
											   NSLocalizedString(@"Animation", @"Animation toolbar segment label")
														identifier:@"common.animation"
												   labelsAndValues:
													   NSLocalizedString(@"Number of frames", @"Number of frames GIF property label"),
													   @(decoder->framecount),
													   NSLocalizedString(@"Total playing time", @"Total playing time GIF property label"),
													   [NSString localizedStringWithFormat:
																	 NSLocalizedString(@"%.2f seconds", @"A time in seconds with two decimals"),
																	 totalduration],
													   nil]];
	[properties addObjectsFromArray:[XeeImageIOImage convertCGProperties:cgproperties]];

	return @selector(loadFirstFrame);
}

- (SEL)loadFirstFrame
{
	if (![self allocWithType:XeeBitmapTypePremultipliedARGB8 width:width height:height])
		return NULL;

	if (![decoder setUpBitmapWithBytesPerRow:bytesperrow] || ![decoder decodeFrame:0 into:data])
		return NULL;
	[self setFileColorSpace:decoder->colorspace];

	loaded = YES;
	[self setCompleted];
	[self performSelectorOnMainThread:@selector(scheduleNextFrame) withObject:nil waitUntilDone:NO];
	return NULL;
}

#pragma mark Saving

- (BOOL)savesOrientation
{
	return [[self format] isEqual:@"PNG"];
}

- (XeeSaveFormatFlags)losslessSaveFlags
{
	return [self savesOrientation] ? [self orientationSaveFlags] : [super losslessSaveFlags];
}

- (NSString *)losslessFormat
{
	return [self savesOrientation] ? @"PNG" : [super losslessFormat];
}

- (NSString *)losslessExtension
{
	return [self savesOrientation] ? @"png" : [super losslessExtension];
}

- (BOOL)losslessSaveTo:(NSString *)path flags:(XeeSaveFormatFlags)flags
{
	return [self savesOrientation] ? [self saveOrientationTo:path] : [super losslessSaveTo:path flags:flags];
}

#pragma mark Frames

- (NSInteger)frames
{
	return loaded ? decoder->framecount : 1;
}

- (NSInteger)frame
{
	return currframe;
}

- (void)setFrame:(NSInteger)frame
{
	if (!loaded || frame == currframe || frame < 0 || frame >= decoder->framecount)
		return;

	// A frame that cannot be decoded keeps the picture before it.
	[decoder decodeFrame:frame into:data];
	currframe = frame;
	[self invalidate];

	nextframetime = 0;
	[self scheduleNextFrame];
}

- (BOOL)animated
{
	return [self frames] > 1;
}

- (BOOL)animating
{
	return animating;
}

- (void)setAnimating:(BOOL)animate
{
	animating = animate;
	nextframetime = 0;
	[self scheduleNextFrame];
}

- (void)setAnimatingDefault
{
	[self setAnimating:YES];
}

- (void)startTimer:(NSTimeInterval)interval
{
	[animationtimer invalidate];
	[animationtimer release];
	animationtimer = [[NSTimer scheduledTimerWithTimeInterval:interval target:self selector:@selector(showNextFrame:) userInfo:nil repeats:NO] retain];
}

// Lets the current frame stand for its time. Does nothing until the image is loaded; it is
// called again then.
- (void)scheduleNextFrame
{
	if (!animating) {
		[animationtimer invalidate];
		[animationtimer release];
		animationtimer = nil;
		return;
	}
	if (![self animated])
		return;

	// Count from when the frame was due, so that small delays do not add up; but do not try to
	// catch up after a long one.
	NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
	NSTimeInterval duration = [decoder durationOfFrame:currframe];
	if (nextframetime == 0 || now - nextframetime > duration)
		nextframetime = now;
	nextframetime += duration;

	[decoder prepareFrame:(currframe + 1) % decoder->framecount];
	[self startTimer:MAX(nextframetime - now, 0)];
}

- (void)showNextFrame:(NSTimer *)timer
{
	NSInteger frame = (currframe + 1) % decoder->framecount;
	if (![decoder prepareFrame:frame]) {
		[self startTimer:0.005]; // decoding takes longer than the frame before was to be shown
		return;
	}

	[decoder copyPreparedFrameTo:data];
	currframe = frame;
	[self invalidate];
	[self scheduleNextFrame];
}

@end
