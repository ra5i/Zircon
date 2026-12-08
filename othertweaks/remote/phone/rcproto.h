// Zircon RC wire protocol 1, shared by the phone service. The Mac side mirrors these values.
// TOUCH body: records of { phase u8, finger u8, x u16, y u16 (0..65535), mac_time_us u32 }.
#pragma once
#define ZR_VERSION 1
#define ZR_HEADER 16
#define ZR_TAG 16
#define ZR_CONTROL_MAX (64 * 1024)
#define ZR_MEDIA_MAX (8 * 1024 * 1024)
#define ZR_PORT_CONTROL 47101
#define ZR_PORT_MEDIA 47102

enum {
    ZR_HELLO = 1, ZR_HELLO_ACK = 2, ZR_ERROR = 3, ZR_RELEASE_ALL = 4,
    ZR_AUTH = 5, ZR_AUTH_OK = 6, ZR_PING = 7, ZR_PONG = 8,
    ZR_MEDIA_OPEN = 16, ZR_FORMAT = 17, ZR_VIDEO = 18, ZR_KEYFRAME = 19,
    ZR_TOUCH = 32, ZR_KEY = 33,
};

enum { ZR_TOUCH_DOWN = 0, ZR_TOUCH_MOVE = 1, ZR_TOUCH_UP = 2, ZR_TOUCH_CANCEL = 3 };
