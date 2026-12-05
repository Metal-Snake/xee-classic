//
//  XeeFileTypeTests.m
//  XeeTests
//
//  Tests which files Xee takes for pictures:
//  - folders and archives pick pictures by filename extension, so every format Xee
//    reads, ImageIO's included, must be known by its extensions;
//  - the Formats settings list the modern formats and the ones the "Select common"
//    button sets, in their groups.
//

#import <XCTest/XCTest.h>
#import "XeeImage.h"
#import "CSFileTypeList.h"

@interface XeeFileTypeTests : XCTestCase
@end

@implementation XeeFileTypeTests

- (void)testFoldersKnowImageIOExtensions
{
	// These formats are read only through ImageIO; before, their extensions were missing
	// and browsing a folder skipped them.
	NSDictionary *types = [XeeImage fileTypeDictionary];
	for (NSString *extension in @[ @"tiff", @"tif", @"bmp", @"jp2", @"heic", @"heif", @"webp", @"avif" ])
		XCTAssertNotNil(types[extension], @"%@ files are skipped in folders", extension);
	// Formats with loaders of their own still come by extension too.
	for (NSString *extension in @[ @"jpg", @"png", @"gif", @"psd", @"pcx" ])
		XCTAssertNotNil(types[extension], @"%@", extension);
}

- (void)testFormatsListShowsModernAndCommonTypes
{
	CSFileTypeListSource *source = [[[CSFileTypeListSource alloc] initWithOutlineView:nil] autorelease];
	NSArray *types = [source allTypes];
	for (NSString *type in @[ @"public.jpeg", @"public.png", @"com.compuserve.gif", @"public.tiff",
			 @"public.heic", @"public.heif", @"org.webmproject.webp", @"public.avif" ])
		XCTAssertTrue([types containsObject:type], @"%@ is missing from the Formats list", type);
}

- (void)testFormatsListIsGrouped
{
	CSFileTypeListSource *source = [[[CSFileTypeListSource alloc] initWithOutlineView:nil] autorelease];
	NSArray *groups = [source groups];
	NSArray *expected = @[ @"common", @"modern", @"hdr", @"raw", @"apple", @"windows", @"other", @"comics" ];
	XCTAssertEqualObjects([groups valueForKey:@"group"], expected);

	// Every document type of Info.plist names its group; one without would end up
	// under "other" by mistake.
	for (NSDictionary *documentType in [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDocumentTypes"]) {
		NSString *type = [documentType[@"LSItemContentTypes"] firstObject];
		if (type && ![[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CSHiddenDocumentTypes"] containsObject:type])
			XCTAssertNotNil(documentType[@"XeeFormatGroup"], @"%@ has no XeeFormatGroup", type);
	}

	NSDictionary *common = groups.firstObject;
	XCTAssertEqualObjects([common[@"children"] valueForKey:@"type"],
						  (@[ @"public.jpeg", @"public.jpeg-2000", @"public.png", @"com.compuserve.gif",
							  @"com.adobe.photoshop-image", @"public.tiff" ]));
	XCTAssertEqual([[source allTypes] count], 38u);
}

- (void)testFormatsSearch
{
	CSFileTypeListSource *source = [[[CSFileTypeListSource alloc] initWithOutlineView:nil] autorelease];
	NSUInteger all = [[source allTypes] count];

	// By extension, with or without the dot: only the group that has it, with only it.
	for (NSString *text in @[ @"webp", @".webp", @" WebP " ]) {
		source.filterText = text;
		XCTAssertEqualObjects([[source shownGroups] valueForKey:@"group"], @[ @"modern" ], @"%@", text);
		XCTAssertEqualObjects([source shownTypes], @[ @"org.webmproject.webp" ], @"%@", text);
	}

	// A group's name shows the whole group.
	NSDictionary *raw = nil;
	for (NSDictionary *group in [source groups])
		if ([group[@"group"] isEqual:@"raw"])
			raw = group;
	source.filterText = raw[@"description"];
	XCTAssertTrue([[source shownGroups] containsObject:raw]);
	XCTAssertEqual([[source shownChildrenOfGroup:raw] count], [raw[@"children"] count]);

	source.filterText = @"no such format at all";
	XCTAssertEqual([[source shownGroups] count], 0u);
	XCTAssertEqual([[source shownTypes] count], 0u);

	source.filterText = @"";
	XCTAssertEqual([[source shownTypes] count], all);
}

@end
