#import "XeeInterleavingHandle.h"

@implementation XeeInterleavingHandle

- (id)initWithHandles:(NSArray *)handlearray elementSize:(int)bitsize;
{
	if (self = [super init]) {
		handles = [handlearray copy];
		channels = (int)[handles count];
		bits = bitsize;
	}
	return self;
}

- (void)dealloc
{
	[handles release];
	free(planes);
	[super dealloc];
}

- (int)readAtMost:(int)num toBuffer:(void *)buffer
{
	if (num <= 0)
		return 0;

	int elementbytes = bits / 8;
	if (elementbytes < 1 || channels < 1 || num % (elementbytes * channels) != 0)
		[self _raiseNotSupported:_cmd];

	if (planesize < num) {
		free(planes);
		planes = malloc(num);
		planesize = planes ? num : 0;
		if (!planes)
			[NSException raise:NSMallocException format:@"Out of memory while reading channels"];
	}

	// All channels must get equally far; the shortest one decides.
	int channelbytes = num / channels;
	int available = channelbytes;
	for (int channel = 0; channel < channels; channel++) {
		int bytes = [[handles objectAtIndex:channel] readAtMost:channelbytes toBuffer:planes + channel * channelbytes];
		if (bytes < available)
			available = bytes;
	}

	int elements = available / elementbytes;
	for (int channel = 0; channel < channels; channel++) {
		const uint8_t *source = planes + channel * channelbytes;
		uint8_t *dest = (uint8_t *)buffer + channel * elementbytes;
		for (int i = 0; i < elements; i++) {
			for (int byte = 0; byte < elementbytes; byte++)
				dest[byte] = *source++;
			dest += channels * elementbytes;
		}
	}

	return elements * elementbytes * channels;
}

@end
