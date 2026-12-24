#import "XeeSafeFileOperations.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL FailWithErrno(NSError **error, int code)
{
	if (error)
		*error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
	return NO;
}

// A hidden, unused name in the same folder, so that rename() can put the file in place.
static NSString *TemporaryPathNextTo(NSString *path)
{
	NSString *name = [NSString stringWithFormat:@".xee-%@.tmp", [[NSUUID UUID] UUIDString]];
	return [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
}

BOOL XeeIsSameFile(NSString *path, NSString *otherpath)
{
	struct stat info, otherinfo;
	if (![path length] || ![otherpath length])
		return NO;
	if (stat([path fileSystemRepresentation], &info) != 0)
		return NO;
	if (stat([otherpath fileSystemRepresentation], &otherinfo) != 0)
		return NO;
	return info.st_dev == otherinfo.st_dev && info.st_ino == otherinfo.st_ino;
}

BOOL XeeCopyFileReplacing(NSString *source, NSString *destination, NSError **error)
{
	if (XeeIsSameFile(source, destination))
		return FailWithErrno(error, EEXIST);

	NSFileManager *manager = [NSFileManager defaultManager];
	NSString *temporary = TemporaryPathNextTo(destination);
	if (![manager copyItemAtPath:source toPath:temporary error:error]) {
		[manager removeItemAtPath:temporary error:NULL];
		return NO;
	}

	if (rename([temporary fileSystemRepresentation], [destination fileSystemRepresentation]) != 0) {
		int code = errno;
		[manager removeItemAtPath:temporary error:NULL];
		return FailWithErrno(error, code);
	}
	return YES;
}

BOOL XeeMoveFileReplacing(NSString *source, NSString *destination, NSError **error)
{
	if (XeeIsSameFile(source, destination))
		return FailWithErrno(error, EEXIST);

	if (rename([source fileSystemRepresentation], [destination fileSystemRepresentation]) == 0)
		return YES;
	if (errno != EXDEV)
		return FailWithErrno(error, errno);

	// Another volume: the original goes only after the copy is in place.
	if (!XeeCopyFileReplacing(source, destination, error))
		return NO;
	return [[NSFileManager defaultManager] removeItemAtPath:source error:error];
}

static BOOL WriteAll(int fd, NSData *data)
{
	const uint8_t *bytes = [data bytes];
	size_t remaining = [data length];
	while (remaining) {
		ssize_t written = write(fd, bytes, MIN(remaining, (size_t)1 << 30));
		if (written < 0) {
			if (errno == EINTR)
				continue;
			return NO;
		}
		bytes += written;
		remaining -= written;
	}
	return YES;
}

BOOL XeeWriteDataSafely(NSData *data, NSString *path, NSError **error)
{
	NSFileManager *manager = [NSFileManager defaultManager];

	if (![manager fileExistsAtPath:path])
		return [data writeToFile:path options:NSDataWritingAtomic error:error];

	// Replacing the file by a new one would lose its identity, by which Xee and the Finder
	// follow it. So it is overwritten, with a copy next to it as long as that takes.
	path = [path stringByResolvingSymlinksInPath];
	int fd = open([path fileSystemRepresentation], O_WRONLY);
	if (fd < 0)
		return FailWithErrno(error, errno);

	NSString *backup = TemporaryPathNextTo(path);
	if (![manager copyItemAtPath:path toPath:backup error:error]) {
		close(fd);
		[manager removeItemAtPath:backup error:NULL];
		return NO;
	}

	int code = 0;
	if (!WriteAll(fd, data) || ftruncate(fd, [data length]) != 0 || fsync(fd) != 0)
		code = errno;
	if (close(fd) != 0 && !code)
		code = errno;

	if (code) {
		// Renaming needs no space on the disk. If even that fails, the backup stays.
		rename([backup fileSystemRepresentation], [path fileSystemRepresentation]);
		return FailWithErrno(error, code);
	}

	[manager removeItemAtPath:backup error:NULL];
	return YES;
}
