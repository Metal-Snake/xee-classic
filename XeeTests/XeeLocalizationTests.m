//
//  XeeLocalizationTests.m
//  XeeTests
//
//  Tests that every language has every text. Xcode does not add a new text of a window
//  or menu to the translated .strings files, and a missing translation shows up in
//  English without any warning, so these tests compare:
//  - the English .strings of each window and menu with its Base xib, so that no new
//    text is left out of English and thus out of the list translators work from;
//  - every language's .strings in the built app with the English ones: no key missing,
//    no key left over, and the same format specifiers (%@, %d, ...) in each text.
//

#import <XCTest/XCTest.h>

@interface XeeLocalizationTests : XCTestCase
@end

@implementation XeeLocalizationTests

// The folder with the app's resources in the source tree, found from this file's path.
static NSString *XeeSourceResourcesFolder(void)
{
	NSString *testsFolder = [@__FILE__ stringByDeletingLastPathComponent];
	return [[[testsFolder stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Resources"]
		stringByStandardizingPath];
}

// The app the tests run in: its bundle holds the .strings files as they ship.
static NSBundle *XeeAppBundle(void)
{
	return [NSBundle mainBundle];
}

// The format specifiers of a text, sorted, without positions: "%2$@ of %1$d" and
// "%d ... %@" use the same values.
static NSArray<NSString *> *XeeFormatSpecifiers(NSString *text)
{
	static NSRegularExpression *specifier;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		specifier = [[NSRegularExpression alloc]
			initWithPattern:@"%(?:\\d+\\$)?[-+ #0]*\\d*(?:\\.\\d+)?(?:qu|ld|lu|lld|llu|[@dfuxXcsSi%])"
					options:0
					  error:NULL];
	});
	NSMutableArray<NSString *> *found = [NSMutableArray array];
	for (NSTextCheckingResult *match in [specifier matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
		NSString *spec = [text substringWithRange:match.range];
		if ([spec isEqual:@"%%"])
			continue;
		NSRange position = [spec rangeOfString:@"^%\\d+\\$" options:NSRegularExpressionSearch];
		if (position.location != NSNotFound)
			spec = [@"%" stringByAppendingString:[spec substringFromIndex:NSMaxRange(position)]];
		[found addObject:spec];
	}
	return [found sortedArrayUsingSelector:@selector(compare:)];
}

// The names of the English .strings tables in the built app (Localizable, EXIF,
// MainMenu, ...).
static NSArray<NSString *> *XeeEnglishTables(void)
{
	NSMutableArray *tables = [NSMutableArray array];
	for (NSString *path in [XeeAppBundle() pathsForResourcesOfType:@"strings" inDirectory:nil forLocalization:@"en"])
		[tables addObject:[[path lastPathComponent] stringByDeletingPathExtension]];
	return [tables sortedArrayUsingSelector:@selector(compare:)];
}

static NSDictionary<NSString *, NSString *> *XeeTable(NSString *table, NSString *language)
{
	NSString *path = [XeeAppBundle() pathForResource:table ofType:@"strings" inDirectory:nil forLocalization:language];
	return path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
}

- (void)testAppHasTheLanguagesAndTables
{
	// Guards the other tests: if the bundle were the wrong one, they would find nothing
	// to compare and pass.
	NSArray *languages = [XeeAppBundle() localizations];
	for (NSString *language in @[ @"en", @"de", @"cs", @"es", @"ja", @"ru", @"zh_CN" ])
		XCTAssertTrue([languages containsObject:language], @"%@ is missing", language);
	NSArray *tables = XeeEnglishTables();
	for (NSString *table in @[ @"Localizable", @"EXIF", @"MainMenu", @"PrefsWindow" ])
		XCTAssertTrue([tables containsObject:table], @"%@.strings is missing", table);
}

- (void)testEnglishHasEveryTextOfTheWindowsAndMenus
{
	NSString *resources = XeeSourceResourcesFolder();
	NSString *baseFolder = [resources stringByAppendingPathComponent:@"Base.lproj"];
	NSArray *xibs = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:baseFolder error:NULL]
		filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"self ENDSWITH '.xib'"]];
	if (![xibs count])
		XCTSkip(@"The source tree is not at %@", resources);

	NSString *exportFolder = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:exportFolder withIntermediateDirectories:YES attributes:nil error:NULL];

	for (NSString *xib in xibs) {
		NSString *table = [xib stringByDeletingPathExtension];
		NSString *exported = [exportFolder stringByAppendingPathComponent:[table stringByAppendingPathExtension:@"strings"]];

		// ibtool writes the texts of a xib in the same form as the .strings files.
		NSTask *task = [[[NSTask alloc] init] autorelease];
		task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/xcrun"];
		task.arguments = @[ @"ibtool", @"--export-strings-file", exported, [baseFolder stringByAppendingPathComponent:xib] ];
		task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
		task.standardError = [NSFileHandle fileHandleWithNullDevice];
		if (![task launchAndReturnError:NULL])
			XCTSkip(@"ibtool cannot be run");
		[task waitUntilExit];
		NSDictionary *fromXib = [NSDictionary dictionaryWithContentsOfFile:exported];
		XCTAssertNotNil(fromXib, @"ibtool could not read %@", xib);

		NSString *englishPath = [[resources stringByAppendingPathComponent:@"en.lproj"]
			stringByAppendingPathComponent:[table stringByAppendingPathExtension:@"strings"]];
		NSDictionary *english = [NSDictionary dictionaryWithContentsOfFile:englishPath];
		XCTAssertNotNil(english, @"en.lproj/%@.strings is missing", table);

		for (NSString *key in fromXib) {
			if (!english[key])
				XCTFail(@"en.lproj/%@.strings lacks %@ = \"%@\"", table, key, fromXib[key]);
			else if (![english[key] isEqual:fromXib[key]])
				XCTFail(@"en.lproj/%@.strings: %@ is \"%@\", the xib says \"%@\"", table, key, english[key], fromXib[key]);
		}
		for (NSString *key in english)
			if (!fromXib[key])
				XCTFail(@"en.lproj/%@.strings has %@, which %@ no longer has", table, key, xib);
	}
	[[NSFileManager defaultManager] removeItemAtPath:exportFolder error:NULL];
}

- (void)testEveryLanguageHasEveryText
{
	NSArray *tables = XeeEnglishTables();
	for (NSString *language in [XeeAppBundle() localizations]) {
		if ([language isEqual:@"en"] || [language isEqual:@"Base"])
			continue;
		for (NSString *table in tables) {
			NSDictionary *english = XeeTable(table, @"en");
			NSDictionary *translated = XeeTable(table, language);
			if (!translated) {
				XCTFail(@"%@.lproj has no %@.strings", language, table);
				continue;
			}
			for (NSString *key in english) {
				NSString *text = translated[key];
				if (!text)
					XCTFail(@"%@.lproj/%@.strings lacks %@ (\"%@\")", language, table, key, english[key]);
				else if (![XeeFormatSpecifiers(text) isEqual:XeeFormatSpecifiers(english[key])])
					XCTFail(@"%@.lproj/%@.strings: %@ has other format specifiers than English: \"%@\"", language, table, key, text);
			}
			for (NSString *key in translated)
				if (!english[key])
					XCTFail(@"%@.lproj/%@.strings has %@, which English no longer has", language, table, key);
		}
	}
}

@end
