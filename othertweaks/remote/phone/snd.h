#pragma once
#include <stdbool.h>
#include <stdint.h>

bool sndup(void (*out)(const void *, uint32_t));
void snddn(void);
void sndchk(void);
