// SPDX-License-Identifier: Apache-2.0
//
// Made up: the lab tool's header.

typedef enum {
    S6LabProgramTrue = 0,
} S6LabProgram;

typedef enum {
    S6LabWaySpawn = 0,
    S6LabWayForkThenExec = 1,
} S6LabWay;

int s6_lab_run(S6LabProgram program, S6LabWay way, int *status);
