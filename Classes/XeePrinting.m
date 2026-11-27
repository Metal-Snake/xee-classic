#import "XeePrinting.h"

static NSString *const XeePrintVisibleAreaOnlyKey = @"printVisibleAreaOnly";
static NSString *const XeePrintsVisibleAreaOnlyKeyPath = @"printsVisibleAreaOnly";

@implementation XeePrintOptionsController

- (instancetype)init
{
	if (self = [super initWithNibName:nil bundle:nil]) {
		_printsVisibleAreaOnly = [[NSUserDefaults standardUserDefaults] boolForKey:XeePrintVisibleAreaOnlyKey];
	}
	return self;
}

- (void)loadView
{
	NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 420, 44)] autorelease];

	NSTextField *label = [NSTextField labelWithString:NSLocalizedString(@"Print:", @"Label of the print area choice in the print panel")];
	[label setAlignment:NSTextAlignmentRight];
	[label setFrame:NSMakeRect(0, 12, 130, 20)];
	[view addSubview:label];

	NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(136, 8, 260, 26) pullsDown:NO] autorelease];
	[popup addItemWithTitle:NSLocalizedString(@"Whole Image", @"Print panel choice: print the whole image")];
	[popup addItemWithTitle:NSLocalizedString(@"Visible Part of the Window", @"Print panel choice: print only what the window shows")];
	[popup selectItemAtIndex:_printsVisibleAreaOnly ? 1 : 0];
	[popup setTarget:self];
	[popup setAction:@selector(printAreaChanged:)];
	[view addSubview:popup];

	[self setView:view];
}

- (void)printAreaChanged:(NSPopUpButton *)sender
{
	// Going through the setter notifies the print panel, which redraws the preview.
	[self setPrintsVisibleAreaOnly:[sender indexOfSelectedItem] == 1];
	[[NSUserDefaults standardUserDefaults] setBool:_printsVisibleAreaOnly forKey:XeePrintVisibleAreaOnlyKey];
}

- (NSSet<NSString *> *)keyPathsForValuesAffectingPreview
{
	return [NSSet setWithObject:XeePrintsVisibleAreaOnlyKeyPath];
}

- (NSArray<NSDictionary<NSPrintPanelAccessorySummaryKey, NSString *> *> *)localizedSummaryItems
{
	NSString *value = _printsVisibleAreaOnly
		? NSLocalizedString(@"Visible Part of the Window", @"Print panel choice: print only what the window shows")
		: NSLocalizedString(@"Whole Image", @"Print panel choice: print the whole image");
	return @[ @{
		NSPrintPanelAccessorySummaryItemNameKey : NSLocalizedString(@"Print", @"Summary name of the print area choice"),
		NSPrintPanelAccessorySummaryItemDescriptionKey : value,
	} ];
}

@end

@implementation XeePrintView

- (instancetype)initWithFrame:(NSRect)frame
						image:(CGImageRef)cgimage
				  visibleRect:(CGRect)visible
					  options:(XeePrintOptionsController *)printoptions
{
	if (self = [super initWithFrame:frame]) {
		image = CGImageRetain(cgimage);
		visiblerect = visible;
		options = [printoptions retain];
	}
	return self;
}

- (void)dealloc
{
	CGImageRelease(image);
	[options release];
	[super dealloc];
}

- (void)drawRect:(NSRect)dirtyrect
{
	CGImageRef printed = NULL;
	if ([options printsVisibleAreaOnly] && !CGRectIsEmpty(visiblerect))
		printed = CGImageCreateWithImageInRect(image, visiblerect); // origin top left
	if (!printed)
		printed = CGImageRetain(image);

	// Scale to fit the page, keeping the aspect ratio, and centre.
	NSRect bounds = [self bounds];
	CGFloat imagewidth = CGImageGetWidth(printed);
	CGFloat imageheight = CGImageGetHeight(printed);
	CGFloat scale = MIN(bounds.size.width / imagewidth, bounds.size.height / imageheight);
	CGRect target = CGRectMake(NSMidX(bounds) - imagewidth * scale / 2, NSMidY(bounds) - imageheight * scale / 2,
							   imagewidth * scale, imageheight * scale);

	CGContextRef context = [[NSGraphicsContext currentContext] CGContext];
	CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
	CGContextDrawImage(context, target, printed);

	CGImageRelease(printed);
}

@end
