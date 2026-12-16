// SPDX-License-Identifier: Apache-2.0
//
// Made up: what the lab tool's one file that starts a program may do.

#include "Children.h"

#include <errno.h>
#include <spawn.h>
#include <stddef.h>
#include <sys/wait.h>
#include <unistd.h>

static const char *const programs[] = {
    [S6LabProgramTrue] = "/usr/bin/true",
};

int s6_lab_run(S6LabProgram program, S6LabWay way, int *status) {
    const char *path = programs[program];
    char *const arguments[] = {(char *)path, NULL};
    char *const environment[] = {NULL};
    pid_t child = 0;
    if (way == S6LabWaySpawn) {
        int error = posix_spawn(&child, path, NULL, NULL, arguments, environment);
        if (error != 0) {
            return error;
        }
    } else {
        child = fork();
        if (child == 0) {
            execve(path, arguments, environment);
            _exit(127);
        }
    }
    return waitpid(child, status, 0) < 0 ? errno : 0;
}
