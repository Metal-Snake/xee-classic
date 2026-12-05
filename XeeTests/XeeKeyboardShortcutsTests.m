//
//  XeeKeyboardShortcutsTests.m
//  XeeTests
//
//  Tests the sections of the keyboard shortcuts list: actions read from the menu bar
//  are listed under the menu they are in, in menu order; and the search, which finds an
//  action by a shortcut typed as text.
//

#import <XCTest/XCTest.h>
#import "CSKeyboardShortcuts.h"

@interface XeeKeyboardShortcutsTests : XCTestCase
@end

@implementation XeeKeyboardShortcutsTests

static NSMenuItem *XeeTestItem(NSString *title, SEL action)
{
	return [[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""] autorelease];
}

- (void)testMenuActionsKeepMenuAndOrder
{
	NSMenu *bar = [[[NSMenu alloc] initWithTitle:@"Main"] autorelease];

	NSMenu *file = [[[NSMenu alloc] initWithTitle:@"File"] autorelease];
	[file addItem:XeeTestItem(@"Open", @selector(testOpen:))];
	[file addItem:XeeTestItem(@"Close", @selector(testClose:))];
	NSMenuItem *fileItem = XeeTestItem(@"File", NULL);
	[fileItem setSubmenu:file];
	[bar addItem:fileItem];

	// A submenu inside a menu stays in the section of the menu bar menu.
	NSMenu *view = [[[NSMenu alloc] initWithTitle:@"View"] autorelease];
	NSMenu *zoom = [[[NSMenu alloc] initWithTitle:@"Automatic Zoom"] autorelease];
	[zoom addItem:XeeTestItem(@"Shrink", @selector(testShrink:))];
	NSMenuItem *zoomItem = XeeTestItem(@"Automatic Zoom", NULL);
	[zoomItem setSubmenu:zoom];
	[view addItem:XeeTestItem(@"Zoom In", @selector(testZoomIn:))];
	[view addItem:zoomItem];
	NSMenuItem *viewItem = XeeTestItem(@"View", NULL);
	[viewItem setSubmenu:view];
	[bar addItem:viewItem];

	NSArray<CSAction *> *actions = [CSKeyboardShortcuts parseMenu:bar];
	XCTAssertEqualObjects([actions valueForKey:@"title"], (@[ @"Open", @"Close", @"Zoom In", @"Shrink" ]));
	XCTAssertEqualObjects([actions valueForKey:@"section"], (@[ @"File", @"File", @"View", @"View" ]));
}

static CSAction *XeeTestAction(NSString *title, NSArray<CSKeyStroke *> *keys)
{
	CSAction *action = [[[CSAction alloc] initWithTitle:title
											 identifier:[@"XeeSearchTest" stringByAppendingString:title]
											   selector:NULL
												 target:nil
										defaultShortcut:nil] autorelease];
	[action setDefaultShortcuts:keys];
	[action resetToDefaults];
	return action;
}

- (void)testSearchFindsShortcutsTypedAsText
{
	CSAction *orientation = XeeTestAction(@"Automatic Orientation",
		@[ [CSKeyStroke keyForCharacter:@"a" modifiers:NSEventModifierFlagCommand] ]);
	CSAction *shifted = XeeTestAction(@"Select Something",
		@[ [CSKeyStroke keyForCharacter:@"A" modifiers:NSEventModifierFlagCommand] ]);
	CSAction *zoomOut = XeeTestAction(@"Zoom Out",
		@[ [CSKeyStroke keyForCharacter:@"-" modifiers:NSEventModifierFlagCommand] ]);
	CSAction *previous = XeeTestAction(@"Previous Image",
		@[ [CSKeyStroke keyForCharCode:NSLeftArrowFunctionKey modifiers:NSEventModifierFlagOption |
															   NSEventModifierFlagControl] ]);

	for (NSString *text in @[ @"cmd+a", @"Cmd-A", @"\u2318A", @"command a", @"Befehl+a", @"\u2318 a" ]) {
		XCTAssertTrue(CSActionMatchesSearchText(orientation, text), @"%@", text);
		XCTAssertTrue(CSActionMatchesSearchText(shifted, text), @"%@ also finds Shift-Command-A", text);
	}
	XCTAssertTrue(CSActionMatchesSearchText(shifted, @"cmd+shift+a"));
	XCTAssertTrue(CSActionMatchesSearchText(shifted, @"\u21e7\u2318A"));
	XCTAssertFalse(CSActionMatchesSearchText(orientation, @"cmd+shift+a"));

	XCTAssertTrue(CSActionMatchesSearchText(zoomOut, @"cmd+-"));
	XCTAssertTrue(CSActionMatchesSearchText(zoomOut, @"cmd -"));
	XCTAssertFalse(CSActionMatchesSearchText(orientation, @"cmd+-"));

	XCTAssertTrue(CSActionMatchesSearchText(previous, @"ctrl-alt-left"));
	XCTAssertTrue(CSActionMatchesSearchText(previous, @"Strg Wahl links"));
	XCTAssertTrue(CSActionMatchesSearchText(previous, @"ctrl+left"));
	XCTAssertFalse(CSActionMatchesSearchText(previous, @"cmd+left"));
	XCTAssertFalse(CSActionMatchesSearchText(previous, @"ctrl+right"));

	// Only modifiers: every shortcut that uses them.
	XCTAssertTrue(CSActionMatchesSearchText(previous, @"opt"));
	XCTAssertTrue(CSActionMatchesSearchText(orientation, @"cmd"));
	XCTAssertFalse(CSActionMatchesSearchText(orientation, @"ctrl"));

	// Plain words still search the titles, and a word that begins with a modifier's
	// name is no modifier.
	XCTAssertTrue(CSActionMatchesSearchText(orientation, @"orient"));
	XCTAssertFalse(CSActionMatchesSearchText(orientation, @"alternative"));
}

@end
