// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every name and spelling Scripts/check-notify-only refuses in the client, one rule to a line, for its self-test: a
// refused name is refused in a comment as in code, so a list in a comment is enough to show that each is held. The
// realistic routes are in the other files beside this one. This file is never built: no target or package includes
// Scripts/fixtures.

// Process NSProcessInfo  // expect: spawn
// typealias  // expect: alias
// withMemoryRebound assumingMemoryBound bindMemory Unmanaged toOpaque fromOpaque storeBytes memcpy  // expect: forge
// memmove memset bcopy bzero initializeMemory moveInitializeMemory withUnsafeMutableBytes  // expect: forge
// withUnsafeMutablePointer UnsafeMutableRawPointer UnsafeMutableRawBufferPointer copyMemory  // expect: forge
// copyBytes unsafeBitCast unsafeDowncast load loadUnaligned  // expect: forge
// FileManager FileDescriptor InputStream fopen fseek fileno opendir readdir closedir scandir openat  // expect: io
// readlink symlink unlink rmdir mkdirat renameat lstat statfs getattrlist getdirentries getxattr  // expect: io
// chmod ftruncate mmap pread readv lseek fsync fcntl ioctl dup2 mkfifo mknod mkstemp mktemp tmpfile  // expect: io
// tmpnam copyfile clonefile exchangedata realpath chdir chroot faccessat contentsOfFile  // expect: io
// contentsAtPath atPath toFile fileURLWithPath NSData resourceValues fileExists FILE  // expect: io
// sendto recvfrom getaddrinfo gethostbyname getnameinfo URLSession NSURLConnection URLRequest  // expect: network
// NWConnection nw_connection_create CFSocketCreate SCNetworkReachabilityCreateWithName NSStream  // expect: network
// NSHost NetService DNSServiceQueryRecord WebSocket  // expect: network
// sigaction sigprocmask pthread_sigmask sigwait sigsuspend sigset sigvec sigblock kill killpg  // expect: signal
// pthread_kill makeSignalSource DispatchSourceSignal SIGTERM  // expect: signal
// fatalError preconditionFailure exit _exit quick_exit atexit abort sleep usleep nanosleep  // expect: hold
// DispatchSemaphore DispatchGroup dispatch_semaphore_wait NSCondition NSConditionLock  // expect: hold
// pthread_cond_wait await async Task Thread asyncAndWait  // expect: hold
// xpc_connection_create NSXPCConnection XPCSession mach_port_allocate bootstrap_look_up task_for_pid  // expect: ipc
// pid_suspend proc_pidpath NSMachPort NSConnection CFMessagePortCreateRemote NotificationCenter  // expect: ipc
// CFNotificationCenterGetDarwinNotifyCenter notify_post shm_open kqueue kevent  // expect: ipc
// makeFileSystemObjectSource  // expect: ipc
// CommandLine ProcessInfo getenv setenv environ _NSGetArgv getprogname argv argc stdin  // expect: input
// STDIN_FILENO readLine scanf getchar UserDefaults CFPreferencesCopyAppValue Bundle  // expect: input
// CFBundleGetMainBundle infoDictionary SecCodeCopySelf SecTaskCreateFromSelf csops sysctlbyname  // expect: input
// getpwuid getlogin NSUserName NSHomeDirectory homeDirectoryForCurrentUser JSONDecoder  // expect: input
// PropertyListSerialization NSKeyedUnarchiver unarchivedObject NSCoder NSPasteboard  // expect: input
// NSLog os_log Logger OSLog os_signpost OSSignposter syslog asl_log printf perror putchar debugPrint  // expect: log
// stderr stdout STDERR_FILENO TextOutputStream  // expect: log
// pointee OpaquePointer  // expect: pointer
// open(x) read(x) write(x) close(x) rename(x) mkdir(x) stat(x) access(x) link(x) remove(x) creat(x)  // expect: io
// truncate(x) dup(x) pipe(x)  // expect: io
// socket(x) connect(x) bind(x) listen(x) accept(x) send(x) recv(x) shutdown(x)  // expect: network
// signal(x) raise(x)  // expect: signal
// wait(x)  // expect: hold
// print(x) dump(x) puts(x)  // expect: log
// es_event_type_t(7)  // expect: raw
// extension es_event_type_t  // expect: raw
// type(of: kind).init  // expect: raw
// .init(7)  // expect: forge
// .sync {  // expect: hold
// @unchecked  // expect: sendable
// nonisolated(unsafe)  // expect: sendable
// @preconcurrency  // expect: sendable
// deadline  // expect: deadline
