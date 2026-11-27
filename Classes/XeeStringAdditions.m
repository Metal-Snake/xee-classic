#import "XeeStringAdditions.h"

@implementation NSString (XeeStringAdditions)

- (NSString *)stringByMappingColonToSlash
{
	NSMutableString *str = [NSMutableString stringWithString:self];
	[str replaceOccurrencesOfString:@":" withString:@"/" options:0 range:NSMakeRange(0, [self length])];
	return [NSString stringWithString:str];
}

- (NSString *)stringByMappingSlashToColon
{
	NSMutableString *str = [NSMutableString stringWithString:self];
	[str replaceOccurrencesOfString:@"/" withString:@":" options:0 range:NSMakeRange(0, [self length])];
	return [NSString stringWithString:str];
}

@end

NSString *XeeDescribeDate(NSDate *date)
{
	static NSDateFormatter *formatter = nil;
	if (!formatter) {
		formatter = [[NSDateFormatter alloc] init];
		[formatter setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
		[formatter setDateFormat:@"yyyy-MM-dd HH:mm"];
	}
	return [formatter stringFromDate:date];
}

NSString *XeeDescribeSize(uint64_t size)
{
	return [NSByteCountFormatter stringFromByteCount:size countStyle:NSByteCountFormatterCountStyleFile];
}
