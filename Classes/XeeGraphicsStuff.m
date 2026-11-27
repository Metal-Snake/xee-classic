#import "XeeGraphicsStuff.h"

#import <OpenGL/gl.h>

struct XeeGradientInfo {
	CGFloat start_r, start_g, start_b, start_a;
	CGFloat end_r, end_g, end_b, end_a;
};

static void XeeGradientCalc(void *infoptr, const CGFloat *in, CGFloat *out)
{
	struct XeeGradientInfo *info = (struct XeeGradientInfo *)infoptr;
	CGFloat t = *in;

	*out++ = info->start_r * (1 - t) + info->end_r * t;
	*out++ = info->start_g * (1 - t) + info->end_g * t;
	*out++ = info->start_b * (1 - t) + info->end_b * t;
	*out++ = info->start_a * (1 - t) + info->end_a * t;
}

static void XeeGradientFree(void *infoptr)
{
	free(infoptr);
}

CGShadingRef XeeMakeGradient(NSColor *startcol, NSColor *endcol, NSPoint start, NSPoint end)
{
	static const CGFloat input_value_range[2] = {0, 1};
	static const CGFloat output_value_ranges[8] = {0, 1, 0, 1, 0, 1, 0, 1};
	static const CGFunctionCallbacks callbacks = {0, &XeeGradientCalc, &XeeGradientFree};

	CGShadingRef shading = NULL;

	CGColorSpaceRef colorspace = CGColorSpaceCreateDeviceRGB();
	if (colorspace) {
		struct XeeGradientInfo *info = malloc(sizeof(struct XeeGradientInfo));
		if (info) {
			NSColor *devstart = [startcol colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
			NSColor *devend = [endcol colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];

			info->start_r = [devstart redComponent];
			info->start_g = [devstart greenComponent];
			info->start_b = [devstart blueComponent];
			info->start_a = [devstart alphaComponent];
			info->end_r = [devend redComponent];
			info->end_g = [devend greenComponent];
			info->end_b = [devend blueComponent];
			info->end_a = [devend alphaComponent];

			CGFunctionRef func = CGFunctionCreate(info, 1, input_value_range, 4, output_value_ranges, &callbacks);
			if (func) {
				shading = CGShadingCreateAxial(colorspace, CGPointMake(start.x, start.y), CGPointMake(end.x, end.y), func, FALSE, FALSE);

				info = NULL; // inhibit freeing
				CGFunctionRelease(func);
			}
			free(info);
		}
		CGColorSpaceRelease(colorspace);
	}

	return shading;
}

void XeeDrawRoundedBar(NSRect rect)
{
	NSBezierPath *path = [NSBezierPath bezierPath];
	[path setLineCapStyle:NSLineCapStyleRound];
	[path setLineWidth:rect.size.height - 3];
	CGFloat offs = rect.size.height / 2.0;
	CGFloat x = rect.origin.x + offs + 2;
	CGFloat y = rect.origin.y + offs;
	[path moveToPoint:NSMakePoint(x, y)];
	[path lineToPoint:NSMakePoint(x + rect.size.width - 2 * offs - 4, y)];
	[path stroke];
}

@implementation NSColor (XeeGLAdditions)

- (void)glSet
{
	NSColor *rgb = [self colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
	glColor4f([rgb redComponent], [rgb greenComponent], [rgb blueComponent], [rgb alphaComponent]);
}

- (void)glSetWithAlpha:(float)alpha
{
	NSColor *rgb = [self colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
	glColor4f([rgb redComponent], [rgb greenComponent], [rgb blueComponent], alpha);
}

- (void)glSetForClear
{
	NSColor *rgb = [self colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
	glClearColor([rgb redComponent], [rgb greenComponent], [rgb blueComponent], [rgb alphaComponent]);
}

@end

@interface XeeColorTransformer : NSSecureUnarchiveFromDataTransformer
@end

@implementation XeeColorTransformer

+ (NSArray<Class> *)allowedTopLevelClasses
{
	return @[ [NSColor class] ];
}

@end

NSData *XeeArchivedColor(NSColor *colour)
{
	return [NSKeyedArchiver archivedDataWithRootObject:colour requiringSecureCoding:YES error:NULL];
}

NSColor *XeeColorFromDefaults(NSString *key)
{
	NSData *data = [[NSUserDefaults standardUserDefaults] dataForKey:key];
	if (!data)
		return nil;
	return [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class] fromData:data error:NULL];
}

void XeeSetUpColorDefaults(NSArray<NSString *> *keys)
{
	[NSValueTransformer setValueTransformer:[[XeeColorTransformer new] autorelease]
									forName:@"XeeColorTransformer"];

	NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
	for (NSString *key in keys) {
		id value = [defs objectForKey:key];
		if (value && !([value isKindOfClass:[NSData class]] &&
					   [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class] fromData:value error:NULL])) {
			[defs removeObjectForKey:key];
		}
	}
}

@implementation NSNib (XeeAdditions)

- (BOOL)xeeInstantiateWithOwner:(id)owner
{
	NSArray *toplevel = nil;
	BOOL res = [self instantiateWithOwner:owner topLevelObjects:&toplevel];
	[toplevel retain]; // intentionally never released
	return res;
}

@end

NSArray<NSString *> *XeeFilePathsFromPasteboard(NSPasteboard *pboard)
{
	NSArray<NSURL *> *urls = [pboard readObjectsForClasses:@[ [NSURL class] ]
												   options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}];
	NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithCapacity:[urls count]];
	for (NSURL *url in urls) {
		[paths addObject:[url path]];
	}
	return paths;
}
