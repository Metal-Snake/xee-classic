#import <Cocoa/Cocoa.h>
#import <sys/event.h>

#import "XeeFSRef.h"

NS_ASSUME_NONNULL_BEGIN

@class XeeKEvent, XeeKEventKey;

// Watches files and folders and tells the observers on the main thread. A thread of its own
// waits for the kernel's events. The kernel only knows a number for each observation, not the
// object, as the object can go away between the event and its handling.
@interface XeeKQueue : NSObject {
	int queue;
	// Both guarded by @synchronized(observers); they hold the same events.
	NSMutableDictionary<XeeKEventKey *, XeeKEvent *> *observers;
	NSMutableDictionary<NSNumber *, XeeKEvent *> *eventsByNumber;
	uintptr_t lastnumber;
}

- (id)init;

- (void)addObserver:(id)observer selector:(SEL)selector ref:(XeeFSRef *)ref;
- (void)addObserver:(id)observer
		   selector:(SEL)selector
				ref:(XeeFSRef *)ref
			  flags:(int)flags;
- (void)removeObserver:(id)observer ref:(XeeFSRef *)ref;

- (void)eventLoop;

+ (XeeKQueue *)defaultKQueue;
@property (class, readonly, retain) XeeKQueue *defaultKQueue;

@end

@interface XeeKEvent : NSObject {
	int fd;
	uintptr_t number;
	XeeFSRef *ref;
	__unsafe_unretained id target;
	SEL sel;
	int flags;
}

- (id)initWithFileDescriptor:(int)filedesc
					  number:(uintptr_t)eventnumber
					observer:(id)observer
					selector:(SEL)selector
						 ref:(XeeFSRef *)ref;

@property (readonly) uintptr_t number;
@property (readonly, retain) XeeFSRef *ref;
@property (readonly) int flags;
// Calls the observer, on the main thread, unless it was removed in the meantime.
- (void)deliverFlags:(NSNumber *)newflags;
- (void)stop;

@end

@interface XeeKEventKey : NSObject <NSCopying> {
	XeeFSRef *ref;
	id target;
}

+ (XeeKEventKey *)keyWithRef:(XeeFSRef *)fsref target:(id)observer;

- (instancetype)initWithRef:(XeeFSRef *)fsref target:(id)observer;
@property (readonly, assign) XeeFSRef *ref;
@property (readonly, assign) id target;

@end

NS_ASSUME_NONNULL_END
