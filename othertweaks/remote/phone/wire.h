#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "rcproto.h"

void pw(uint8_t *p, uint16_t v);
void pd(uint8_t *p, uint32_t v);
void pq(uint8_t *p, uint64_t v);
uint16_t gw(const uint8_t *p);
uint32_t gd(const uint8_t *p);

int rdn(int fd, void *p, size_t n);
void hm(const uint8_t *key, const void *parts[], const size_t lens[], int n, uint8_t out[32]);
void hlab(const uint8_t *key, const char *label, uint8_t out[32]);

void mkhd(uint8_t h[ZR_HEADER], uint8_t kind, uint32_t ep, uint32_t seq, uint32_t len);
int putf(int fd, uint8_t kind, uint32_t ep, uint32_t seq, const void *body, uint32_t len);
int getf(int fd, uint8_t hd[ZR_HEADER], uint8_t *buf, uint32_t cap, uint32_t *len);

void ctrraw(const uint8_t key[32], const uint8_t iv[16], uint8_t *buf, size_t n);
void ctr(const uint8_t key[32], uint32_t ep, uint32_t seq, uint8_t dir, uint8_t *buf, size_t n);
void tagof(const uint8_t key[32], const uint8_t hd[ZR_HEADER], const uint8_t *body, uint32_t len, uint8_t out[ZR_TAG]);
bool tagok(const uint8_t key[32], const uint8_t hd[ZR_HEADER], const uint8_t *buf, uint32_t len);
