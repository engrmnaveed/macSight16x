// SPDX-License-Identifier: Apache-2.0
//
// The only file of the lab tool that makes a process. Each program is named once, by an absolute path, in the list
// below; a child is made by posix_spawn or by fork then exec, never through a shell or a search of PATH, and with an
// empty environment. The children of the three trees start no program at all: they stay the lab tool's own, live a
// fixed time and end.
//
// Between a fork and its end or its exec, a child makes plain calls to the kernel only (fork, waitpid, usleep, getpid,
// getppid, write, close, execve, _exit): it allocates nothing, prints nothing and never returns to Swift.

#include "Children.h"

#include <errno.h>
#include <spawn.h>
#include <stddef.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

static const char *const programs[] = {
    [S6LabProgramTrue] = "/usr/bin/true",
    [S6LabProgramOpen] = "/usr/bin/open",
};

// Waits for one child to end. Returns 0 and its wait status, or an error number.
static int ended(pid_t child, int *status) {
    while (waitpid(child, status, 0) < 0) {
        if (errno != EINTR) {
            return errno;
        }
    }
    return 0;
}

static void live(int milliseconds) {
    usleep((useconds_t)milliseconds * 1000);
}

static int spawned(const char *path, char *const *arguments, pid_t *child) {
    char *const environment[] = {NULL};
    return posix_spawn(child, path, NULL, NULL, arguments, environment);
}

static int forked(const char *path, char *const *arguments, pid_t *child) {
    char *const environment[] = {NULL};
    pid_t made = fork();
    if (made < 0) {
        return errno;
    }
    if (made == 0) {
        execve(path, arguments, environment);
        _exit(127);
    }
    *child = made;
    return 0;
}

int s6_lab_run(S6LabProgram program, S6LabWay way, const char *const *arguments, size_t count, int *status) {
    if ((size_t)program >= sizeof programs / sizeof programs[0] || count > S6LabMostArguments) {
        return EINVAL;
    }
    const char *path = programs[program];
    // The program's own name, its arguments, and the empty entry that ends the list.
    char *list[S6LabMostArguments + 2] = {(char *)path};
    for (size_t index = 0; index < count; index += 1) {
        list[index + 1] = (char *)arguments[index];
    }
    pid_t child = 0;
    int error = way == S6LabWayForkThenExec ? forked(path, list, &child) : spawned(path, list, &child);
    return error != 0 ? error : ended(child, status);
}

int s6_lab_burst(int children, int milliseconds, int *done) {
    *done = 0;
    if (children < 1 || children > S6LabMostChildren || milliseconds < 0 || milliseconds > S6LabMostMilliseconds) {
        return EINVAL;
    }
    pid_t made[S6LabMostChildren];
    int count = 0;
    int error = 0;
    while (count < children) {
        pid_t child = fork();
        if (child < 0) {
            error = errno;
            break;
        }
        if (child == 0) {
            live(milliseconds);
            _exit(0);
        }
        made[count] = child;
        count += 1;
    }
    for (int index = 0; index < count; index += 1) {
        int status = 0;
        int failed = ended(made[index], &status);
        if (failed != 0) {
            error = failed;
        } else if (status == 0) {
            *done += 1;
        }
    }
    return error;
}

// One link of the chain, in its own process, with `left` links to make, itself among them. Returns how many there are
// from it down, which its process gives as its exit status.
static int link_down(int left, int milliseconds) {
    if (left <= 1) {
        live(milliseconds);
        return 1;
    }
    pid_t child = fork();
    if (child == 0) {
        _exit(link_down(left - 1, milliseconds));
    }
    int status = 0;
    if (child < 0 || ended(child, &status) != 0 || !WIFEXITED(status)) {
        return 1;
    }
    return 1 + WEXITSTATUS(status);
}

int s6_lab_chain(int depth, int milliseconds, int *reached) {
    *reached = 0;
    if (depth < 1 || depth > S6LabMostChildren || milliseconds < 0 || milliseconds > S6LabMostMilliseconds) {
        return EINVAL;
    }
    pid_t child = fork();
    if (child < 0) {
        return errno;
    }
    if (child == 0) {
        _exit(link_down(depth, milliseconds));
    }
    int status = 0;
    int error = ended(child, &status);
    if (error == 0 && WIFEXITED(status)) {
        *reached = WEXITSTATUS(status);
    }
    return error;
}

// The grandchild of the double fork: waits until `parent` is no longer its parent, says so through `end`, and ends.
static _Noreturn void outlive(pid_t parent, int milliseconds, int end) {
    for (int tries = 0; tries < 100 && getppid() == parent; tries += 1) {
        live(10);
    }
    char adopted = getppid() != parent;
    live(milliseconds);
    _exit(write(end, &adopted, 1) == 1 ? 0 : 1);
}

int s6_lab_double_fork(int milliseconds, int *adopted) {
    *adopted = 0;
    if (milliseconds < 0 || milliseconds > S6LabMostMilliseconds) {
        return EINVAL;
    }
    int ends[2];
    if (pipe(ends) != 0) {
        return errno;
    }
    pid_t middle = fork();
    if (middle < 0) {
        int error = errno;
        close(ends[0]);
        close(ends[1]);
        return error;
    }
    if (middle == 0) {
        pid_t parent = getpid();
        pid_t last = fork();
        if (last == 0) {
            close(ends[0]);
            outlive(parent, milliseconds, ends[1]);
        }
        _exit(last < 0 ? 1 : 0);
    }
    close(ends[1]);
    int status = 0;
    int error = ended(middle, &status);
    // The grandchild's one byte, or the end of the pipe once no process holds its other end.
    char seen = 0;
    ssize_t count = 0;
    do {
        count = read(ends[0], &seen, 1);
    } while (count < 0 && errno == EINTR);
    if (count < 0 && error == 0) {
        error = errno;
    }
    close(ends[0]);
    *adopted = count == 1 && seen == 1;
    return error;
}
