#pragma once
#include <stdint.h>

struct frame {
    uint32_t id, width, height, stride, format, rotation;
    uint64_t modifier;
};

struct event {
    int32_t type, id, x, y;
};

enum { RELEASE, DOWN, UP, MOVE, CANCEL };
