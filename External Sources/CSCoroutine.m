#import <Foundation/Foundation.h>
#import "CSCoroutine.h"
#include <pthread.h>
#include <sys/mman.h>
#include <unistd.h>
#include <stdlib.h>

// Coroutines implemented by switching stacks on the same thread.
//
// The original implementation patched jmp_buf contents, which only worked
// on i386/PPC (and is impossible on modern Darwin, where setjmp mangles the
// saved registers). Here a tiny assembly routine saves the callee-saved
// registers on the current stack, stores the stack pointer, loads the other
// stack pointer and restores that context.
//
// Exceptions cannot unwind across stacks with zero-cost exception handling,
// so an exception escaping the coroutine body is caught at the coroutine's
// entry point and rethrown in the caller after switching back.

// void CSCoroutineSwap(void **savesp, void *newsp);
extern void CSCoroutineSwap(void **savesp, void *newsp);

#if defined(__aarch64__) || defined(__arm64__)
__asm__(
	".text\n"
	".globl _CSCoroutineSwap\n"
	".p2align 2\n"
	"_CSCoroutineSwap:\n"
	"	sub sp, sp, #0xa0\n"
	"	stp x19, x20, [sp, #0x00]\n"
	"	stp x21, x22, [sp, #0x10]\n"
	"	stp x23, x24, [sp, #0x20]\n"
	"	stp x25, x26, [sp, #0x30]\n"
	"	stp x27, x28, [sp, #0x40]\n"
	"	stp x29, x30, [sp, #0x50]\n"
	"	stp d8,  d9,  [sp, #0x60]\n"
	"	stp d10, d11, [sp, #0x70]\n"
	"	stp d12, d13, [sp, #0x80]\n"
	"	stp d14, d15, [sp, #0x90]\n"
	"	mov x9, sp\n"
	"	str x9, [x0]\n"
	"	mov sp, x1\n"
	"	ldp x19, x20, [sp, #0x00]\n"
	"	ldp x21, x22, [sp, #0x10]\n"
	"	ldp x23, x24, [sp, #0x20]\n"
	"	ldp x25, x26, [sp, #0x30]\n"
	"	ldp x27, x28, [sp, #0x40]\n"
	"	ldp x29, x30, [sp, #0x50]\n"
	"	ldp d8,  d9,  [sp, #0x60]\n"
	"	ldp d10, d11, [sp, #0x70]\n"
	"	ldp d12, d13, [sp, #0x80]\n"
	"	ldp d14, d15, [sp, #0x90]\n"
	"	add sp, sp, #0xa0\n"
	"	ret\n");

static void *CSCoroutinePrepareStack(void *stacktop, void (*entry)(void))
{
	uintptr_t top = (uintptr_t)stacktop & ~(uintptr_t)15;
	uint64_t *frame = (uint64_t *)(top - 0xa0);
	memset(frame, 0, 0xa0);
	frame[10] = 0;                  // x29 (frame pointer): end of frame chain
	frame[11] = (uint64_t)entry;    // x30 (return address): entry point
	return frame;
}

#elif defined(__x86_64__)
__asm__(
	".text\n"
	".globl _CSCoroutineSwap\n"
	".p2align 4\n"
	"_CSCoroutineSwap:\n"
	"	pushq %rbp\n"
	"	pushq %rbx\n"
	"	pushq %r12\n"
	"	pushq %r13\n"
	"	pushq %r14\n"
	"	pushq %r15\n"
	"	subq $8, %rsp\n"
	"	stmxcsr (%rsp)\n"
	"	fnstcw 4(%rsp)\n"
	"	movq %rsp, (%rdi)\n"
	"	movq %rsi, %rsp\n"
	"	ldmxcsr (%rsp)\n"
	"	fldcw 4(%rsp)\n"
	"	addq $8, %rsp\n"
	"	popq %r15\n"
	"	popq %r14\n"
	"	popq %r13\n"
	"	popq %r12\n"
	"	popq %rbx\n"
	"	popq %rbp\n"
	"	ret\n");

static void *CSCoroutinePrepareStack(void *stacktop, void (*entry)(void))
{
	uintptr_t top = (uintptr_t)stacktop & ~(uintptr_t)15;
	uint64_t *sp = (uint64_t *)top;
	*--sp = 0;                  // fake return address of the entry function
	*--sp = (uint64_t)entry;    // popped by ret
	for (int i = 0; i < 6; i++)
		*--sp = 0;              // rbp, rbx, r12-r15
	*--sp = 0;
	((uint32_t *)sp)[0] = 0x1f80; // default MXCSR
	((uint16_t *)sp)[2] = 0x037f; // default x87 control word
	return sp;
}

#else
#error unknown architecture
#endif

@interface NSProxy (Hidden)
- (void)doesNotRecognizeSelector:(SEL)sel;
@end

static pthread_key_t currkey, mainkey;

static void CSCoroutineFreeMain(void *main)
{
	[(CSCoroutine *)main release];
}

static CSCoroutine *CSMainCoroutine(void)
{
	CSCoroutine *main = (CSCoroutine *)pthread_getspecific(mainkey);
	if (!main) {
		main = [[CSCoroutine alloc] initWithTarget:nil stackSize:0];
		pthread_setspecific(mainkey, main);
	}
	return main;
}

static CSCoroutine *CSCurrentCoroutine(void)
{
	CSCoroutine *curr = (CSCoroutine *)pthread_getspecific(currkey);
	if (curr) {
		return curr;
	} else {
		return CSMainCoroutine();
	}
}

static CSCoroutine *CSSetCurrentCoroutine(CSCoroutine *new)
{
	CSCoroutine *curr = CSCurrentCoroutine();
	pthread_setspecific(currkey, new);
	return curr;
}

static void CSCoroutineStart(void);

@implementation CSCoroutine

+ (void)initialize
{
	if (self == [CSCoroutine class]) {
		pthread_key_create(&currkey, NULL);
		pthread_key_create(&mainkey, CSCoroutineFreeMain);
	}
}

+ (CSCoroutine *)mainCoroutine
{
	return CSMainCoroutine();
}

+ (CSCoroutine *)currentCoroutine
{
	return CSCurrentCoroutine();
}

+ (void)setCurrentCoroutine:(CSCoroutine *)curr
{
	CSSetCurrentCoroutine(curr);
}

+ (void)returnFromCurrent
{
	[CSCurrentCoroutine() returnFrom];
}

- (id)initWithTarget:(id)targetobj stackSize:(size_t)stackbytes
{
	target = targetobj;
	stack = NULL;
	stacksize = 0;
	if (stackbytes) {
		size_t pagesize = (size_t)getpagesize();
		// Generous minimum, plus a guard page at the bottom to catch overflows.
		if (stackbytes < 1024 * 1024)
			stackbytes = 1024 * 1024;
		stacksize = ((stackbytes + pagesize - 1) / pagesize + 1) * pagesize;
		stack = mmap(NULL, stacksize, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
		if (stack == MAP_FAILED) {
			stack = NULL;
			stacksize = 0;
		} else {
			mprotect(stack, pagesize, PROT_NONE);
		}
	}
	fired = target ? NO : YES;

	caller = nil;
	savedsp = NULL;
	pendingexception = nil;
	inv = nil;

	return self;
}

- (void)dealloc
{
	if (stack)
		munmap(stack, stacksize);
	[inv release];
	[pendingexception release];
	[super dealloc];
}

- (void)switchTo
{
	if (!savedsp) {
		[NSException raise:@"CSCoroutineException" format:@"Attempted to switch to a coroutine that is not suspended"];
	}

	CSCoroutine *curr = CSSetCurrentCoroutine(self);
	caller = curr;
	void *target_sp = savedsp;
	savedsp = NULL;
	CSCoroutineSwap(&curr->savedsp, target_sp);

	// Back in the caller. Propagate any exception that escaped the coroutine.
	if (pendingexception) {
		id e = [pendingexception autorelease];
		pendingexception = nil;
		@throw e;
	}
}

- (void)returnFrom
{
	CSCoroutine *back = caller;
	CSSetCurrentCoroutine(back);
	void *target_sp = back->savedsp;
	back->savedsp = NULL;
	CSCoroutineSwap(&savedsp, target_sp);
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel
{
	return [target methodSignatureForSelector:sel];
}

static void CSCoroutineStart(void)
{
	CSCoroutine *coro = CSCurrentCoroutine();
	@try {
		[coro->inv invoke];
	}
	@catch (id e) {
		coro->pendingexception = [e retain];
	}

	// Finished; return to the caller for good. The coroutine must never be
	// resumed again (savedsp stays NULL, so switchTo raises instead).
	CSCoroutine *back = coro->caller;
	CSSetCurrentCoroutine(back);
	void *target_sp = back->savedsp;
	back->savedsp = NULL;
	void *dummy;
	CSCoroutineSwap(&dummy, target_sp);
	abort();
}

- (void)forwardInvocation:(NSInvocation *)invocation
{
	if (fired) {
		[NSException raise:@"CSCoroutineException" format:@"Attempted to start a coroutine that is already running"];
	}
	if (!stack) {
		[NSException raise:@"CSCoroutineException" format:@"Could not allocate coroutine stack"];
	}
	fired = YES;

	inv = [invocation retain];
	[inv setTarget:target]; // not retained: the target owns the coroutine

	savedsp = CSCoroutinePrepareStack((char *)stack + stacksize, CSCoroutineStart);

	[self switchTo];
}

@end

@implementation NSObject (CSCoroutine)

- (CSCoroutine *)newCoroutine
{
	return [[CSCoroutine alloc] initWithTarget:self stackSize:1024 * 1024];
}

- (CSCoroutine *)newCoroutineWithStackSize:(size_t)stacksize
{
	return [[CSCoroutine alloc] initWithTarget:self stackSize:stacksize];
}

@end
