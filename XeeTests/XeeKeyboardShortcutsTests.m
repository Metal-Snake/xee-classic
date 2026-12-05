//
//  XeeKeyboardShortcutsTests.m
//  XeeTests
//
//  Tests the sections of the keyboard shortcuts list: actions read from the menu bar
//  are listed under the menu they are in, in menu order.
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

@end
