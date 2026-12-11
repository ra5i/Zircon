#pragma once
#define ZR_VERSION 2
#define ZR_HEADER 16
#define ZR_TAG 16
#define ZR_CONTROL_MAX (64 * 1024)
#define ZR_MEDIA_MAX (8 * 1024 * 1024)
#define ZR_PORT_CONTROL 47101
#define ZR_PORT_MEDIA 47102
#define ZR_SERVICE "_zrc._tcp"
#define ZR_NOTE_CMD "com.ra5i.zircon-rc.cmd"
#define ZR_NOTE_STATE "com.ra5i.zircon-rc.state"

enum {
    ZR_HELLO = 1, ZR_HELLO_ACK = 2, ZR_ERROR = 3, ZR_RELEASE_ALL = 4,
    ZR_AUTH = 5, ZR_AUTH_OK = 6, ZR_PING = 7, ZR_PONG = 8,
    ZR_PAIR = 9, ZR_PAIRED = 10,
    ZR_MEDIA_OPEN = 16, ZR_FORMAT = 17, ZR_VIDEO = 18, ZR_KEYFRAME = 19,
    ZR_MODE = 20, ZR_AUDIO = 21, ZR_IDLE = 22, ZR_AIR = 23,
    ZR_TOUCH = 32, ZR_KEY = 33, ZR_AI = 48,
};

enum { ZR_TOUCH_DOWN = 0, ZR_TOUCH_MOVE = 1, ZR_TOUCH_UP = 2, ZR_TOUCH_CANCEL = 3 };
enum { ZR_DIR_CONTROL = 1, ZR_DIR_MEDIA = 2 };
enum { ZR_CMD_ON = 1, ZR_CMD_OFF = 2, ZR_CMD_POKE = 3 };
enum { ZR_ST_HOST = 1, ZR_ST_LIVE = 2, ZR_ST_WIFI = 4, ZR_ST_UP = 8 };
