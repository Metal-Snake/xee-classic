#import "XeeKQueue.h"

#include <errno.h>
#include <string.h>
#include <unistd.h>

@implementation XeeKQueue

- (id)init
{
	if (self = [super init]) {
		observers = [[NSMutableDictionary alloc] init];
		eventsByNumber = [[NSMutableDictionary alloc] init];

		queue = kqueue();
		if (queue == -1) {
			[self release];
			return nil;
		}

		[NSThread detachNewThreadSelector:@selector(eventLoop) toTarget:self withObject:nil];
	}

	return self;
}

- (void)dealloc
{
	[observers release];
	[eventsByNumber release];

	if (queue > 0)
		close(queue);

	[super dealloc];
}

- (void)addObserver:(id)observer selector:(SEL)selector ref:(XeeFSRef *)ref
{
	[self addObserver:observer
			 selector:selector
				  ref:ref
				flags:NOTE_DELETE | NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB | NOTE_LINK | NOTE_RENAME | NOTE_REVOKE];
}

- (void)addObserver:(id)observer selector:(SEL)selector ref:(XeeFSRef *)ref flags:(int)flags;
{
	if (!observer || !ref)
		return;
	[self removeObserver:observer ref:ref];

	int fd = open([[ref path] fileSystemRepresentation], O_EVTONLY | O_CLOEXEC, 0);
	if (fd < 0)
		return;

	@synchronized(observers) {
		uintptr_t number = ++lastnumber;
		XeeKEvent *event = [[[XeeKEvent alloc] initWithFileDescriptor:fd number:number observer:observer selector:selector ref:ref] autorelease];
		[observers setObject:event forKey:[XeeKEventKey keyWithRef:ref target:observer]];
		[eventsByNumber setObject:event forKey:@(number)];

		struct kevent ev;
		EV_SET(&ev, fd, EVFILT_VNODE, (EV_ADD | EV_ENABLE | EV_CLEAR), flags, 0, (void *)number);
		if (kevent(queue, &ev, 1, NULL, 0, NULL) == -1)
			[self removeObserver:observer ref:ref];
	}
}

- (void)removeObserver:(id)observer ref:(XeeFSRef *)ref
{
	if (!observer || !ref)
		return;

	@synchronized(observers) {
		XeeKEventKey *key = [XeeKEventKey keyWithRef:ref target:observer];
		XeeKEvent *event = [observers objectForKey:key];
		if (!event)
			return;

		[event stop];
		[eventsByNumber removeObjectForKey:@([event number])];
		[observers removeObjectForKey:key];
	}
}

- (void)eventLoop
{
	[NSThread currentThread].name = @"XeeKQueue";

	for (;;) {
		@autoreleasepool {
			struct kevent ev;
			int count = kevent(queue, NULL, 0, &ev, 1, NULL);
			if (count < 0 && errno != EINTR) {
				NSLog(@"Can no longer watch files for changes: %s", strerror(errno));
				return;
			}
			if (count < 1)
				continue;

			@synchronized(observers) {
				// Retains the event until it is delivered.
				[[eventsByNumber objectForKey:@((uintptr_t)ev.udata)] performSelectorOnMainThread:@selector(deliverFlags:)
																					   withObject:@(ev.fflags)
																					waitUntilDone:NO];
			}
		}
	}
}

+ (XeeKQueue *)defaultKQueue
{
	static XeeKQueue *defaultqueue = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		defaultqueue = [[XeeKQueue alloc] init];
	});
	return defaultqueue;
}

@end

@implementation XeeKEvent
@synthesize number;
@synthesize ref;
@synthesize flags;

- (id)initWithFileDescriptor:(int)filedesc number:(uintptr_t)eventnumber observer:(id)observer selector:(SEL)selector ref:(XeeFSRef *)fsref
{
	if (self = [super init]) {
		fd = filedesc;
		number = eventnumber;
		target = observer;
		sel = selector;
		ref = [fsref retain];
	}
	return self;
}

- (void)dealloc
{
	[self stop];
	[ref release];
	[super dealloc];
}

- (void)deliverFlags:(NSNumber *)newflags
{
	flags = [newflags intValue];
	// The observer may be released while it handles the event.
	id observer = [[target retain] autorelease];
	[observer performSelector:sel withObject:self];
}

- (void)stop
{
	target = nil;
	if (fd >= 0)
		close(fd); // ends the watching, too
	fd = -1;
}

@end

@implementation XeeKEventKey
@synthesize ref;
@synthesize target;

+ (XeeKEventKey *)keyWithRef:(XeeFSRef *)fsref target:(id)observer
{
	return [[[self alloc] initWithRef:fsref target:observer] autorelease];
}

- (id)initWithRef:(XeeFSRef *)fsref target:(id)observer
{
	if (self = [super init]) {
		ref = [fsref retain];
		target = observer;
	}
	return self;
}

- (void)dealloc
{
	[ref release];
	[super dealloc];
}

- (BOOL)isEqual:(XeeKEventKey *)other
{
	if (![other isKindOfClass:[self class]])
		return NO;
	return [ref isEqual:[other ref]] && target == [other target];
}

- (NSUInteger)hash
{
	return (uintptr_t)target;
}

- (id)copyWithZone:(NSZone *)zone
{
	return [[XeeKEventKey allocWithZone:zone] initWithRef:ref target:target];
}

@end
