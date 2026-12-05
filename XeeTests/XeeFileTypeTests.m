//
//  XeeFileTypeTests.m
//  XeeTests
//
//  Tests which files Xee takes for pictures:
//  - folders and archives pick pictures by filename extension, so every format Xee
//    reads, ImageIO's included, must be known by its extensions.
//

#import <XCTest/XCTest.h>
#import "XeeImage.h"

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

@end
