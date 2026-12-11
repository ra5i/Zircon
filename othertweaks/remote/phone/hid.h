#pragma once
#include <stdbool.h>
#include <stdint.h>

bool hidup(void);
void hidrst(void);
void touch(int phase, int id, double x, double y, uint32_t macus);
void keyev(uint32_t page, uint32_t use, bool down);
void relall(void);
