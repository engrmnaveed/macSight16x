// SPDX-License-Identifier: Apache-2.0
//
// The lab tool's one place that makes processes, in C, and the header the lab's Swift code reads it through
// (project.yml names this file as the lab's bridging header). Swift cannot call fork, and a forked child of a Swift
// program may run nothing but plain system calls, so every fork is made here, and no child returns to Swift.
//
// A program is chosen from a fixed list, each by an absolute path in Children.c; nothing passes a program's path in.
// Every child ends by itself after a fixed time and is waited for; nothing here sends a signal.

#ifndef S6_LAB_CHILDREN_H
#define S6_LAB_CHILDREN_H

#include <stddef.h>

// The programs the lab tool may start.
typedef enum {
    S6LabProgramTrue = 0,
    // The system's open, which asks the system to start an app: the lab tool gives it its own bundle, and nothing else.
    S6LabProgramOpen = 1,
} S6LabProgram;

// How a child is made: by the system's spawn call, or by fork then exec.
typedef enum {
    S6LabWaySpawn = 0,
    S6LabWayForkThenExec = 1,
} S6LabWay;

// The bounds of what one call may ask for: the arguments of a program, the children of a burst or the links of a chain
// (a chain reports its length in an exit status, which holds up to 255), and the time a child may live.
enum {
    S6LabMostArguments = 8,
    S6LabMostChildren = 100,
    S6LabMostMilliseconds = 999,
};

// Starts the program the given way, with `count` arguments after its own name and an empty environment, and waits for
// it to end. Returns 0 and the child's wait status in `status`, or an error number.
int s6_lab_run(S6LabProgram program, S6LabWay way, const char *const *arguments, size_t count, int *status);

// Forks `children` children at once, each of which lives `milliseconds` and ends without starting a program, and waits
// for them all. Returns 0 or the last error number, and in `done` how many were made and ended as they should.
int s6_lab_burst(int children, int milliseconds, int *done);

// Forks a chain `depth` deep: each process forks the next and waits for it, and the last lives `milliseconds`. Returns
// 0 or an error number, and in `reached` how deep the chain got.
int s6_lab_chain(int depth, int milliseconds, int *reached);

// Forks a child that forks a grandchild and ends at once, as `nohup` in a shell's background leaves a program: the
// grandchild waits until another process is its parent (one second at most), lives `milliseconds` more and ends.
// Returns 0 or an error number, and in `adopted` 1 when the grandchild saw its parent change.
int s6_lab_double_fork(int milliseconds, int *adopted);

#endif
