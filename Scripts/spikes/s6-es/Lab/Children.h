// SPDX-License-Identifier: Apache-2.0
//
// The lab tool's one place that starts programs, in C, and the header the lab's Swift code reads it through
// (project.yml names this file as the lab's bridging header). Swift cannot call fork, so a child made by fork then exec is made
// here, beside one made by the system's spawn call, so that the test Mac can show whether Endpoint Security reports a
// fork for each.
// A program is chosen from a fixed list, each by an absolute path in Children.c; nothing passes a path in. Part 3c adds
// the scenarios that use it.

#ifndef S6_LAB_CHILDREN_H
#define S6_LAB_CHILDREN_H

// The programs the lab tool may start.
typedef enum {
    S6LabProgramTrue = 0,
} S6LabProgram;

// How a child is made: by the system's spawn call, or by fork then exec.
typedef enum {
    S6LabWaySpawn = 0,
    S6LabWayForkThenExec = 1,
} S6LabWay;

// Starts the program the given way, with no argument and an empty environment, and waits for it to end. Returns 0 and
// the child's wait status in `status`, or an error number.
int s6_lab_run(S6LabProgram program, S6LabWay way, int *status);

#endif
