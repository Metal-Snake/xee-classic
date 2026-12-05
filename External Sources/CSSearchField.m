#import "CSSearchField.h"

@implementation CSSearchField

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
	// The window offers key equivalents to its views before the menu bar. While the
	// field is being edited, its field editor (the text view that does the typing)
	// selects all of the text.
	NSText *editor = [self currentEditor];
	NSEventModifierFlags modifiers = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
	modifiers &= ~(NSEventModifierFlagCapsLock | NSEventModifierFlagNumericPad | NSEventModifierFlagFunction);
	if (editor && [event type] == NSEventTypeKeyDown && modifiers == NSEventModifierFlagCommand &&
		[[event charactersIgnoringModifiers] caseInsensitiveCompare:@"a"] == NSOrderedSame) {
		[editor selectAll:self];
		return YES;
	}
	return [super performKeyEquivalent:event];
}

@end
