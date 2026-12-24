#import "XeePropertiesController.h"
#import "XeeController.h"
#import "XeeDelegate.h"
#import "XeeImage.h"
#import "XeeGraphicsStuff.h"

#import <XADMaster/XADRegex.h>

@implementation XeePropertiesController

- (void)awakeFromNib
{
	dataarray = nil;
	dateFormatter = [[NSDateFormatter alloc] init];
	dateFormatter.dateFormat = @"yyyy-MM-dd HH:mm";

	NSMutableParagraphStyle *sectpara = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
	[sectpara setAlignment:NSTextAlignmentRight];
	[sectpara setLineBreakMode:NSLineBreakByTruncatingTail];

	sectionattributes = [[NSDictionary dictionaryWithObjectsAndKeys:
										   [NSFont boldSystemFontOfSize:14], NSFontAttributeName,
										   sectpara, NSParagraphStyleAttributeName,
										   nil] retain];
	[sectpara release];

	NSMutableParagraphStyle *labelpara = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
	[labelpara setAlignment:NSTextAlignmentRight];
	[labelpara setLineBreakMode:NSLineBreakByTruncatingTail];

	labelattributes = [[NSDictionary dictionaryWithObjectsAndKeys:
										 [NSFont boldSystemFontOfSize:12], NSFontAttributeName,
										 labelpara, NSParagraphStyleAttributeName,
										 nil] retain];
	[labelpara release];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(frontImageDidChange:)
												 name:XeeFrontImageDidChangeNotification
											   object:nil];

	[outlineview setDoubleAction:@selector(doubleClick:)];
	[outlineview setTarget:self];

	XeeController *delegate = [maindelegate focusedController];
	if (delegate)
		[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:delegate];
}

- (void)toggleVisibility
{
	if ([infopanel isVisible]) {
		[infopanel orderOut:nil];
	} else {
		[infopanel orderFront:nil];
		XeeController *delegate = [maindelegate focusedController];
		if (delegate)
			[self setFullscreenMode:[delegate isFullscreen]];
	}
}

- (BOOL)closeIfOpen
{
	if (![infopanel isVisible])
		return NO;
	[infopanel performClose:nil];
	return YES;
}

- (void)setFullscreenMode:(BOOL)fullscreen
{
	// controlBackgroundColor follows light and dark mode; white made the text, which is
	// light in dark mode, unreadable.
	if (fullscreen) {
		[outlineview setBackgroundColor:[[NSColor controlBackgroundColor] colorWithAlphaComponent:0.5]];
		[infopanel setOpaque:NO];
	} else {
		[outlineview setBackgroundColor:[NSColor controlBackgroundColor]];
		[infopanel setOpaque:YES];
	}
	[outlineview setNeedsDisplay:YES];
}

- (void)frontImageDidChange:(NSNotification *)notification
{
	[dataarray release];
	dataarray = [[[notification object] currentProperties] retain];

	[outlineview reloadData];
	[self restoreCollapsedStatusForArray:dataarray];
}

// The web address a property holds, or nil. Properties come from the picture file, which can
// come from anywhere: other kinds of addresses could start programs or open local files.
+ (NSURL *)webAddressIn:(id)value
{
	NSURL *url = nil;
	if ([value isKindOfClass:[NSURL class]])
		url = value;
	else if ([value isKindOfClass:[NSString class]])
		url = [NSURL URLWithString:value];

	NSString *scheme = [[url scheme] lowercaseString];
	if (([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) && [[url host] length])
		return url;
	return nil;
}

- (IBAction)doubleClick:(id)sender
{
	XeePropertyItem *item = [outlineview itemAtRow:[outlineview selectedRow]];
	id value = [item value];

	if ([value isKindOfClass:[NSArray class]]) {
		if ([outlineview isItemExpanded:item])
			[outlineview collapseItem:item];
		else
			[outlineview expandItem:item];
	} else {
		NSURL *url = [[self class] webAddressIn:value];
		if (url)
			[[NSWorkspace sharedWorkspace] openURL:url];
	}
}

- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(XeePropertyItem *)item
{
	if ([item isSubSection])
		return YES;
	else
		return NO;
}

- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(XeePropertyItem *)item
{
	NSArray *children;
	if (!item)
		children = dataarray;
	else
		children = [item value];

	if (!children)
		return 0;
	return [children count];
}

- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(XeePropertyItem *)item
{
	NSArray *children;
	if (!item)
		children = dataarray;
	else
		children = [item value];

	return [children objectAtIndex:index];
}

- (id)outlineView:(NSOutlineView *)view objectValueForTableColumn:(NSTableColumn *)col byItem:(XeePropertyItem *)item
{
	NSString *identifier = [col identifier];

	if ([item isSubSection] && [view levelForItem:item] == 0) {
		/*		if([identifier isEqual:@"label"]) return [[[NSAttributedString alloc]
		initWithString:[item label] attributes:sectionattributes] autorelease];
		else return nil;*/
		return nil;
	} else {
		if ([identifier isEqual:@"label"])
			return [[[NSAttributedString alloc]
				initWithString:[item label]
					attributes:[item isSubSection] ? sectionattributes : labelattributes] autorelease];
		// return [item label];
		else if (![item isSubSection]) {
			id value = [item value];
			if ([value isKindOfClass:[NSDate class]]) {
				return [dateFormatter stringFromDate:value];
			} else if ([value isKindOfClass:[NSNumber class]]) {
				// Numbers are shown with the region's decimal separator (0.5 or 0,5);
				// whole numbers and flags stay as they are.
				return [value descriptionWithLocale:[NSLocale currentLocale]];
			} else {
				return value;
			}
		} else {
			return nil;
		}
	}
}

- (BOOL)outlineView:(NSOutlineView *)view shouldEditTableColumn:(NSTableColumn *)col item:(XeePropertyItem *)item
{
	return NO;
}

- (CGFloat)outlineView:(NSOutlineView *)view heightOfRowByItem:(XeePropertyItem *)item
{
	if ([item isSubSection])
		return 18;
	//	if([item isSubSection]&&[view levelForItem:item]==0) return 18;
	//	else if([item isSubSection]&&[view levelForItem:item]==1) return 24;
	else
		return 16;
}

- (void)outlineViewItemDidCollapse:(NSNotification *)notification
{
	XeePropertyItem *item = [[notification userInfo] objectForKey:@"NSObject"];
	NSString *defname = [NSString stringWithFormat:@"propertyListCollapsed.%@", [item identifier]];
	[[NSUserDefaults standardUserDefaults] setBool:YES forKey:defname];
}

- (void)outlineViewItemDidExpand:(NSNotification *)notification
{
	XeePropertyItem *item = [[notification userInfo] objectForKey:@"NSObject"];
	NSString *defname = [NSString stringWithFormat:@"propertyListCollapsed.%@", [item identifier]];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:defname];

	//	id value=[item value];
	//	if([value isKindOfClass:[NSArray class]]) [self performSelector:@selector(restoreCollapsedStatusForArray:) withObject:value afterDelay:0];
}

- (NSString *)outlineView:(NSOutlineView *)view toolTipForCell:(NSCell *)cell rect:(NSRectPointer)rect
			  tableColumn:(NSTableColumn *)col
					 item:(XeePropertyItem *)item
			mouseLocation:(NSPoint)mouse
{
	if ([item isSubSection])
		return @"";
	if ([[col identifier] isEqual:@"label"])
		return [item label];
	else
		return [[item value] description];
}

- (void)restoreCollapsedStatusForArray:(NSArray *)array
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSEnumerator *enumerator = [array objectEnumerator];
	XeePropertyItem *item;
	while (item = [enumerator nextObject]) {
		id value = [item value];
		if ([value isKindOfClass:[NSArray class]]) {
			NSString *defname = [NSString stringWithFormat:@"propertyListCollapsed.%@", [item identifier]];
			if ([defaults boolForKey:defname])
				[outlineview collapseItem:item];
			else
				[outlineview expandItem:item];
			[self restoreCollapsedStatusForArray:value];
		}
	}
}

- (void)dealloc
{
	[dateFormatter release];

	[super dealloc];
}

@end

// evil hack

@interface NSOutlineView (EvilHack)
- (NSRect)_frameOfOutlineCellAtRow:(NSInteger)row;
@end

@implementation XeePropertyOutlineView

- (id)initWithCoder:(NSCoder *)coder
{
	if (self = [super initWithCoder:coder]) {
		// The text colours are system colours, which resolve to the current light or dark
		// appearance when they are drawn. The gradients are picked in drawRow:.
		attrs_normal = [[NSDictionary dictionaryWithObjectsAndKeys:
										  [NSFont boldSystemFontOfSize:14], NSFontAttributeName,
										  [NSColor labelColor], NSForegroundColorAttributeName,
										  nil] retain];
		attrs_selected = [[NSDictionary dictionaryWithObjectsAndKeys:
											[NSFont boldSystemFontOfSize:14], NSFontAttributeName,
											[NSColor alternateSelectedControlTextColor], NSForegroundColorAttributeName,
											nil] retain];

		[self setAutoresizesOutlineColumn:NO];
	}
	return self;
}

- (void)dealloc
{
	[attrs_normal release];
	[attrs_selected release];
	[super dealloc];
}

- (BOOL)isDarkAppearance
{
	NSAppearanceName name = [[self effectiveAppearance] bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
	return [name isEqualToString:NSAppearanceNameDarkAqua];
}

// The colours of a section header's gradient, from top to bottom, for the current
// appearance and the panel's transparency in full screen.
- (void)headerGradientSelected:(BOOL)selected top:(NSColor **)top bottom:(NSColor **)bottom
{
	CGFloat alpha = [[self backgroundColor] alphaComponent];
	if (selected) {
		NSColor *accent = [[NSColor selectedContentBackgroundColor] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
		*top = [accent blendedColorWithFraction:0.2 ofColor:[NSColor whiteColor]];
		*bottom = [accent blendedColorWithFraction:0.2 ofColor:[NSColor blackColor]];
	} else if ([self isDarkAppearance]) {
		*top = [NSColor colorWithCalibratedWhite:0.32 alpha:alpha];
		*bottom = [NSColor colorWithCalibratedWhite:0.22 alpha:alpha];
	} else {
		*top = [NSColor colorWithCalibratedWhite:0.95 alpha:alpha];
		*bottom = [NSColor colorWithCalibratedWhite:0.8 alpha:alpha];
	}
}

- (void)drawRow:(int)row clipRect:(NSRect)clip
{
	XeePropertyItem *item = [self itemAtRow:row];
	if ([item isSubSection] && [self levelForRow:row] == 0) {
		NSRect rect = [self rectOfRow:row];

		NSColor *top, *bottom;
		BOOL selected = [self isRowSelected:row];
		[self headerGradientSelected:selected top:&top bottom:&bottom];
		NSDictionary *attrs = selected ? attrs_selected : attrs_normal;

		CGShadingRef shading = XeeMakeGradient(top, bottom,
											   rect.origin, NSMakePoint(rect.origin.x, rect.origin.y + rect.size.height));

		NSGraphicsContext *context = [NSGraphicsContext currentContext];
		[context saveGraphicsState];

		[context setCompositingOperation:NSCompositingOperationCopy];
		[[NSBezierPath bezierPathWithRect:rect] addClip];
		CGContextDrawShading([context CGContext], shading);

		[context restoreGraphicsState];

		CFRelease(shading);

		rect.origin.x += 24;
		rect.size.width -= 24;
		[[item label] drawInRect:rect withAttributes:attrs];
	}
	[super drawRow:row clipRect:clip];
}

- (NSRect)frameOfCellAtColumn:(int)column row:(int)row
{
	XeePropertyItem *item = [self itemAtRow:row];

	//if(column<0) return [super frameOfCellAtColumn:-column-1 row:row];
	if ([item isSubSection] && [self levelForRow:row] == 0) {
		return NSZeroRect;
	} else if (column == 0 && ![item isSubSection]) {
		NSRect rect = [super frameOfCellAtColumn:column row:row];
		rect.size.width += rect.origin.x;
		rect.origin.x = 0;
		return rect;
	} else
		return [super frameOfCellAtColumn:column row:row];
}

/*-(NSRect)_frameOfOutlineCellAtRow:(int)row;
{
	if([self levelForRow:row]==0)
	{
//		return [super _frameOfOutlineCellAtRow:row];
	NSRect rect=[self frameOfCellAtColumn:-1 row:row];
	rect.size.width=24;
	return rect;
	}
	else
	{
		NSRect rect=[self frameOfCellAtColumn:-2 row:row];
		rect.size.width=24;
		return rect;
	}
//	return [super _frameOfOutlineCellAtRow:row];
}*/

- (IBAction)copy:(id)sender
{
	NSInteger sel = [self selectedRow];
	if (sel < 0) {
		NSBeep();
		return;
	}

	XeePropertyItem *item = [self itemAtRow:sel];
	if (!item || [item isSubSection]) {
		NSBeep();
		return;
	}

	NSPasteboard *pboard = [NSPasteboard generalPasteboard];
	[pboard declareTypes:[NSArray arrayWithObjects:NSPasteboardTypeString, nil] owner:nil];
	[pboard setString:[NSString stringWithFormat:@"%@ %@", [item label], [item value]]
			  forType:NSPasteboardTypeString];
}

@end
