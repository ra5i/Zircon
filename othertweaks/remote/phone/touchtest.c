// zircon-rc-touchtest: inject one tap or a drag through the HID event system.
//   zircon-rc-touchtest tap X Y          (X, Y in 0..1 of the portrait screen)
//   zircon-rc-touchtest drag X0 Y0 X1 Y1 MS
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef double IOHIDFloat;

static IOHIDEventSystemClientRef (*ClientCreate)(CFAllocatorRef);
static IOHIDEventRef (*DigitizerEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                                       IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, Boolean, Boolean, uint32_t);
static IOHIDEventRef (*FingerEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                                    IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, Boolean, Boolean, uint32_t);
static void (*AppendEvent)(IOHIDEventRef, IOHIDEventRef, uint32_t);
static void (*SetInt)(IOHIDEventRef, uint32_t, int);
static void (*SetSender)(IOHIDEventRef, uint64_t);
static IOHIDEventRef (*KeyEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t);
static void (*SetFloat)(IOHIDEventRef, uint32_t, IOHIDFloat);
static void (*Dispatch)(IOHIDEventSystemClientRef, IOHIDEventRef);

// Event layout: a hand event marked built-in and display-integrated, with one finger child.
// Coordinates are normalized to the portrait screen. The sender ID is one the HID system accepts
// for synthetic touches on iOS 14.8+ (documented by TrollVNC; facts only, no code taken).
enum { MASK_TOUCH = 1 << 1, MASK_POSITION = 1 << 2, MASK_IDENTITY = 1 << 5, MASK_ATTRIBUTE = 1 << 6 };
#define FIELD_IS_BUILT_IN 4
#define FIELD_DISPLAY_INTEGRATED 0xB0019
#define FIELD_MAJOR_RADIUS 0xB0014
#define FIELD_MINOR_RADIUS 0xB0015
#define TRANSDUCER_HAND 3
#define SENDER 0x8000000817319372ULL

static IOHIDEventSystemClientRef client;

static void send(double x, double y, int down, int moved) {
    uint64_t t = mach_absolute_time();
    uint32_t mask = moved ? (MASK_POSITION | MASK_ATTRIBUTE) : (MASK_TOUCH | MASK_IDENTITY);
    IOHIDEventRef hand = DigitizerEvent(NULL, t, TRANSDUCER_HAND, 0, 0, mask, 0, 0, 0, 0, 0, 0, 0, down, 0);
    SetInt(hand, FIELD_IS_BUILT_IN, 1);
    SetInt(hand, FIELD_DISPLAY_INTEGRATED, 1);
    IOHIDEventRef finger = FingerEvent(NULL, t, 2, 2, mask, x, y, 0, 0, 90, down, down, 0);
    SetFloat(finger, FIELD_MAJOR_RADIUS, down ? 5 : 0);
    SetFloat(finger, FIELD_MINOR_RADIUS, down ? 5 : 0);
    AppendEvent(hand, finger, 0);
    CFRelease(finger);
    SetSender(hand, SENDER);
    Dispatch(client, hand);
    CFRelease(hand);
}

#define LOAD(v, n) if (!(*(void **)&v = dlsym(h, n))) { fprintf(stderr, "missing %s\n", n); return 1; }

int main(int argc, char **argv) {
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    LOAD(ClientCreate, "IOHIDEventSystemClientCreate");
    LOAD(DigitizerEvent, "IOHIDEventCreateDigitizerEvent");
    LOAD(FingerEvent, "IOHIDEventCreateDigitizerFingerEvent");
    LOAD(AppendEvent, "IOHIDEventAppendEvent");
    LOAD(SetInt, "IOHIDEventSetIntegerValue");
    LOAD(SetSender, "IOHIDEventSetSenderID");
    LOAD(Dispatch, "IOHIDEventSystemClientDispatchEvent");
    LOAD(KeyEvent, "IOHIDEventCreateKeyboardEvent");
    LOAD(SetFloat, "IOHIDEventSetFloatValue");
    client = ClientCreate(NULL);
    if (!client) { fprintf(stderr, "no client\n"); return 1; }
    if (argc == 4 && !strcmp(argv[1], "tap")) {
        double x = atof(argv[2]), y = atof(argv[3]);
        send(x, y, 1, 0);
        usleep(60000);
        send(x, y, 0, 0);
    } else if (argc == 7 && !strcmp(argv[1], "drag")) {
        double x0 = atof(argv[2]), y0 = atof(argv[3]), x1 = atof(argv[4]), y1 = atof(argv[5]);
        int ms = atoi(argv[6]), steps = ms / 8 > 2 ? ms / 8 : 2;
        send(x0, y0, 1, 0);
        for (int i = 1; i <= steps; i++) {
            usleep(8000);
            send(x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps, 1, 1);
        }
        send(x1, y1, 0, 0);
    } else if (argc == 2 && !strcmp(argv[1], "home")) {
        for (int d = 1; d >= 0; d--) {
            IOHIDEventRef e = KeyEvent(NULL, mach_absolute_time(), 0x0C, 0x40, d, 0);
            SetSender(e, SENDER);
            Dispatch(client, e); CFRelease(e); usleep(80000);
        }
    } else {
        fprintf(stderr, "usage: tap X Y | drag X0 Y0 X1 Y1 MS\n");
        return 2;
    }
    usleep(50000);
    puts("sent");
    return 0;
}
