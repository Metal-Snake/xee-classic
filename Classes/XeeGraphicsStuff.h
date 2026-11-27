#import <Cocoa/Cocoa.h>

CGShadingRef XeeMakeGradient(NSColor *startcol, NSColor *endcol, NSPoint start,
							 NSPoint end) CF_RETURNS_RETAINED;

void XeeDrawRoundedBar(NSRect rect);

@interface NSColor (XeeGLAdditions)

- (void)glSet;
- (void)glSetWithAlpha:(float)alpha;
- (void)glSetForClear;

@end

// Colours stored in the user defaults are keyed archives of NSColor.
NSData *XeeArchivedColor(NSColor *colour);
NSColor *XeeColorFromDefaults(NSString *key);
// Registers the "XeeColorTransformer" value transformer used by the
// preference bindings, and drops stored colours in the obsolete
// NSArchiver format so the registered defaults are used instead.
void XeeSetUpColorDefaults(NSArray<NSString *> *keys);

@interface NSNib (XeeAdditions)
// Instantiates the nib and keeps its top-level objects alive for the rest of
// the program, like the deprecated -instantiateNibWithOwner:topLevelObjects:
// did when passed nil. Xee's panels and windows rely on this.
- (BOOL)xeeInstantiateWithOwner:(id)owner;
@end

// Paths of the file URLs on a pasteboard (replacement for NSFilenamesPboardType).
NSArray<NSString *> *XeeFilePathsFromPasteboard(NSPasteboard *pboard);
