// SPDX-License-Identifier: Apache-2.0
//
// The only file of the lab tool that starts a program. Each program is named once, by an absolute path, in the list
// below; a child is made by posix_spawn or by fork then exec, never through a shell or a search of PATH, and with an
// empty environment.

#include "Children.h"

#include <errno.h>
#include <spawn.h>
#include <stddef.h>
#include <sys/wait.h>
#include <unistd.h>

static const char *const programs[] = {
    [S6LabProgramTrue] = "/usr/bin/true",
};

static int spawned(const char *path, pid_t *child) {
    char *const arguments[] = {(char *)path, NULL};
    char *const environment[] = {NULL};
    return posix_spawn(child, path, NULL, NULL, arguments, environment);
}

static int forked(const char *path, pid_t *child) {
    char *const arguments[] = {(char *)path, NULL};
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

int s6_lab_run(S6LabProgram program, S6LabWay way, int *status) {
    if ((size_t)program >= sizeof programs / sizeof programs[0]) {
        return EINVAL;
    }
    pid_t child = 0;
    int error = way == S6LabWayForkThenExec ? forked(programs[program], &child) : spawned(programs[program], &child);
    if (error != 0) {
        return error;
    }
    int waited = 0;
    while (waitpid(child, &waited, 0) < 0) {
        if (errno != EINTR) {
            return errno;
        }
    }
    *status = waited;
    return 0;
}
