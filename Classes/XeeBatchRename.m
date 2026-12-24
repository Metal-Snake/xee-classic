// This file is compiled with ARC, unlike most others (see the project's compiler flags).

#import "XeeBatchRename.h"
#import "XeeFileOperations.h"
#import "XeeStringAdditions.h"

// The longest name macOS file systems take, in bytes
static const NSUInteger XeeLongestName = 255;

@implementation XeeBatchRename

+ (NSString *)defaultPatternForFolder:(NSString *)folder count:(NSUInteger)count
{
	NSUInteger digits = [[NSString stringWithFormat:@"%lu", (unsigned long)count] length];
	NSString *number = [@"" stringByPaddingToLength:MAX(digits, 2) withString:@"#" startingAtIndex:0];
	return [NSString stringWithFormat:@"%@ %@", folder, number];
}

+ (NSString *)nameFromPattern:(NSString *)pattern oldName:(NSString *)oldname number:(NSInteger)number
{
	NSCharacterSet *placeholders = [NSCharacterSet characterSetWithCharactersInString:@"#*"];
	NSMutableString *name = [NSMutableString string];
	NSScanner *scanner = [NSScanner scannerWithString:pattern];
	[scanner setCharactersToBeSkipped:nil];

	while (![scanner isAtEnd]) {
		NSString *part = nil;
		if ([scanner scanUpToCharactersFromSet:placeholders intoString:&part]) {
			[name appendString:part];
		} else if ([scanner scanString:@"*" intoString:NULL]) {
			[name appendString:oldname];
		} else if ([scanner scanCharactersFromSet:[NSCharacterSet characterSetWithCharactersInString:@"#"] intoString:&part]) {
			[name appendFormat:@"%0*ld", (int)MIN([part length], XeeLongestName), (long)number];
		}
	}
	return name;
}

+ (NSArray<NSString *> *)newNamesForNames:(NSArray<NSString *> *)names pattern:(NSString *)pattern start:(NSInteger)start
{
	NSMutableArray *newnames = [NSMutableArray arrayWithCapacity:[names count]];
	NSInteger number = start;
	for (NSString *name in names) {
		NSString *extension = [name pathExtension];
		NSString *oldname = [[name stringByDeletingPathExtension] stringByMappingColonToSlash];
		NSString *newname = [self nameFromPattern:pattern oldName:oldname number:number++];
		newname = [newname stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		newname = [newname stringByMappingSlashToColon];
		if ([newname length] && [extension length])
			newname = [NSString stringWithFormat:@"%@.%@", newname, extension];
		[newnames addObject:newname];
	}
	return newnames;
}

+ (NSString *)problemWithNewNames:(NSArray<NSString *> *)newnames otherFiles:(NSSet<NSString *> *)otherkeys
{
	NSMutableSet *keys = [NSMutableSet setWithCapacity:[newnames count]];
	for (NSString *name in newnames) {
		if (![name length] || [name hasPrefix:@"."])
			return NSLocalizedString(@"A name must not be empty or start with a period.", @"Problem shown while renaming all files");
		if ([name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > XeeLongestName)
			return NSLocalizedString(@"The names are too long.", @"Problem shown while renaming all files");

		NSString *key = XeeNameKey(name);
		if ([keys containsObject:key])
			return [NSString stringWithFormat:NSLocalizedString(@"Several files would be named \"%@\". Add # for a number or * for the old name.", @"Problem shown while renaming all files"),
											  [name stringByMappingColonToSlash]];
		if ([otherkeys containsObject:key])
			return [NSString stringWithFormat:NSLocalizedString(@"There already is another file named \"%@\".", @"Problem shown while renaming all files"),
											  [name stringByMappingColonToSlash]];
		[keys addObject:key];
	}
	return nil;
}

@end

@implementation XeeBatchRenamePanel {
	NSString *folder;
	NSArray<NSString *> *names, *newnames;
	NSSet<NSString *> *otherkeys;

	NSWindow *panel;
	NSTextField *problemlabel;
	NSTableView *table;
	NSButton *renamebutton;
	void (^completionhandler)(NSArray<NSString *> *newpaths);
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths
{
	if (self = [super init]) {
		folder = [[paths firstObject] stringByDeletingLastPathComponent] ?: @"";
		names = [paths valueForKey:@"lastPathComponent"];

		// Read once, as asking for each new name would be slow on network volumes.
		NSMutableSet *keys = [NSMutableSet set];
		for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL])
			[keys addObject:XeeNameKey(name)];
		for (NSString *name in names)
			[keys removeObject:XeeNameKey(name)];
		otherkeys = keys;

		[self createPanel];
		[self updateNames];
	}
	return self;
}

#pragma mark Panel

- (void)createPanel
{
	NSString *foldername = [[folder lastPathComponent] stringByMappingColonToSlash];

	NSTextField *title = [NSTextField labelWithString:[NSString stringWithFormat:
																	NSLocalizedString(@"Rename the %lu files in \"%@\" in the order shown", @"Title of the panel for renaming all files"),
																	(unsigned long)[names count], foldername]];
	[title setFont:[NSFont boldSystemFontOfSize:[NSFont systemFontSize]]];
	[title setLineBreakMode:NSLineBreakByTruncatingMiddle];
	[title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

	_patternField = [NSTextField textFieldWithString:[XeeBatchRename defaultPatternForFolder:foldername count:[names count]]];
	[_patternField setDelegate:self];

	NSTextField *help = [NSTextField labelWithString:NSLocalizedString(@"# becomes a number (### gives 001), * the old name.", @"Explanation below the name field in the panel for renaming all files")];
	[help setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
	[help setTextColor:[NSColor secondaryLabelColor]];

	NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
	[formatter setAllowsFloats:NO];
	[formatter setMinimum:@0];
	[formatter setMaximum:@999999999];
	_startField = [NSTextField textFieldWithString:@""];
	[_startField setFormatter:formatter];
	[_startField setIntegerValue:1];
	[_startField setDelegate:self];
	[[_startField widthAnchor] constraintEqualToConstant:90].active = YES;

	NSGridView *fields = [NSGridView gridViewWithViews:@[
		@[ [NSTextField labelWithString:NSLocalizedString(@"New name:", @"Label in the panel for renaming all files")], _patternField ],
		@[ [NSGridCell emptyContentView], help ],
		@[ [NSTextField labelWithString:NSLocalizedString(@"First number:", @"Label in the panel for renaming all files")], _startField ]
	]];
	[fields setRowAlignment:NSGridRowAlignmentFirstBaseline];
	[[fields columnAtIndex:0] setXPlacement:NSGridCellPlacementTrailing];
	[[fields rowAtIndex:1] setTopPadding:-2];

	table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 500, 200)];
	for (NSString *identifier in @[ @"old", @"new" ]) {
		NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
		[column setTitle:[identifier isEqual:@"old"] ? NSLocalizedString(@"Old Name", @"Column title in the panel for renaming all files")
													 : NSLocalizedString(@"New Name", @"Column title in the panel for renaming all files")];
		[column setWidth:240];
		[table addTableColumn:column];
	}
	[table setColumnAutoresizingStyle:NSTableViewUniformColumnAutoresizingStyle];
	[table setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleNone];
	[table setUsesAlternatingRowBackgroundColors:YES];
	[table setDataSource:self];
	[table setDelegate:self];

	NSScrollView *scrollview = [[NSScrollView alloc] init];
	[scrollview setDocumentView:table];
	[scrollview setHasVerticalScroller:YES];
	[scrollview setBorderType:NSBezelBorder];
	[[scrollview heightAnchor] constraintGreaterThanOrEqualToConstant:180].active = YES;

	problemlabel = [NSTextField wrappingLabelWithString:@""];
	[problemlabel setTextColor:[NSColor systemRedColor]];
	[problemlabel setSelectable:NO];
	// Always room for two lines, so that the panel does not jump while typing
	[[problemlabel heightAnchor] constraintEqualToConstant:34].active = YES;

	NSButton *cancelbutton = [NSButton buttonWithTitle:NSLocalizedString(@"Cancel", @"Cancel button") target:self action:@selector(cancel:)];
	[cancelbutton setKeyEquivalent:@"\033"];
	renamebutton = [NSButton buttonWithTitle:NSLocalizedString(@"Rename", @"Rename file toolbar button") target:self action:@selector(rename:)];
	[renamebutton setKeyEquivalent:@"\r"];
	NSStackView *buttons = [[NSStackView alloc] init];
	[buttons addView:cancelbutton inGravity:NSStackViewGravityTrailing];
	[buttons addView:renamebutton inGravity:NSStackViewGravityTrailing];

	NSStackView *content = [NSStackView stackViewWithViews:@[ title, fields, scrollview, problemlabel, buttons ]];
	[content setOrientation:NSUserInterfaceLayoutOrientationVertical];
	[content setAlignment:NSLayoutAttributeLeading];
	[content setSpacing:12];
	[content setEdgeInsets:NSEdgeInsetsMake(20, 20, 20, 20)];
	for (NSView *view in @[ title, fields, scrollview, problemlabel, buttons ])
		[[view widthAnchor] constraintEqualToAnchor:[content widthAnchor] constant:-40].active = YES;

	panel = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 540, 420)
										styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
										  backing:NSBackingStoreBuffered
											defer:YES];
	[panel setReleasedWhenClosed:NO];
	[panel setContentView:content];
	[panel setContentMinSize:NSMakeSize(460, 380)];
	[panel setInitialFirstResponder:_patternField];
}

- (void)beginSheetForWindow:(NSWindow *)window completionHandler:(void (^)(NSArray<NSString *> *newpaths))handler
{
	completionhandler = [handler copy];
	[window beginSheet:panel completionHandler:nil];
}

- (void)endWithPaths:(NSArray<NSString *> *)newpaths
{
	[[panel sheetParent] endSheet:panel];
	[panel orderOut:nil];

	void (^handler)(NSArray *) = completionhandler;
	completionhandler = nil;
	if (handler)
		handler(newpaths);
}

- (void)rename:(id)sender
{
	[self updateNames];
	if (_problem) {
		NSBeep();
		return;
	}

	NSMutableArray *newpaths = [NSMutableArray arrayWithCapacity:[newnames count]];
	for (NSString *name in newnames)
		[newpaths addObject:[folder stringByAppendingPathComponent:name]];
	[self endWithPaths:newpaths];
}

- (void)cancel:(id)sender
{
	[self endWithPaths:nil];
}

- (void)updateNames
{
	newnames = [XeeBatchRename newNamesForNames:names pattern:[_patternField stringValue] start:[_startField integerValue]];
	_problem = [XeeBatchRename problemWithNewNames:newnames otherFiles:otherkeys];
	[problemlabel setStringValue:_problem ?: @""];
	[renamebutton setEnabled:!_problem];
	[table reloadData];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
	[self updateNames];
}

#pragma mark Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableview
{
	return [names count];
}

- (NSView *)tableView:(NSTableView *)tableview viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	NSTextField *label = [tableview makeViewWithIdentifier:[column identifier] owner:nil];
	if (!label) {
		label = [NSTextField labelWithString:@""];
		[label setIdentifier:[column identifier]];
		[label setLineBreakMode:NSLineBreakByTruncatingMiddle];
	}
	NSString *name = [([[column identifier] isEqual:@"old"] ? names : newnames) objectAtIndex:row];
	[label setStringValue:[name stringByMappingColonToSlash]];
	return label;
}

@end
