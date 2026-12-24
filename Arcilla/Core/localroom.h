// A room for the wireless of the Nintendo DS: it carries its packets between the phones that are in the same Wi-Fi.
// The very same two files are in the Android app and in the iPhone app, because both have to understand each other.
//
// One phone creates the room and the others join it. Everything goes through the one that created it.
// Packets can be lost, as in the real wireless, and the games already know what to do then.

#ifndef LOCALROOM_H
#define LOCALROOM_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LOCAL_ROOM_PORT 24873
#define LOCAL_ROOM_EVERYBODY 0xFF
#define LOCAL_ROOM_MAX_PLAYERS 8
/** The longest packet that can be sent */
#define LOCAL_ROOM_MAX_DATA 4096

enum {
    LOCAL_ROOM_OK = 0,
    LOCAL_ROOM_NOT_READY = -1,
    LOCAL_ROOM_COULD_NOT_CREATE = -2,
    LOCAL_ROOM_COULD_NOT_CONNECT = -3,
    LOCAL_ROOM_FULL = -5,
    LOCAL_ROOM_WRONG_VERSION = -6,
    /** Somebody in the room has the same address in the wireless, and the games would mix up both consoles */
    LOCAL_ROOM_SAME_CONSOLE = -7,
};

/** @param mac The 6 bytes of the address of this console in the wireless */
int local_room_create(const char *name, const uint8_t *mac, uint16_t port);

/** It waits until the room answers, up to 5 seconds. */
int local_room_join(const char *name, const uint8_t *mac, const char *address, uint16_t port);

void local_room_leave(void);

/** The number of this player: 0 for the one that created the room. -1 out of a room, also when the connection has been lost. */
int local_room_player(void);

/** Writes the names of the players, one in each line, and returns how many there are. -1 out of a room. */
int local_room_members(char *names, size_t size);

/** @param player Who it is for, or LOCAL_ROOM_EVERYBODY */
void local_room_send(const void *data, size_t size, uint8_t player);

/**
 * Takes the next packet that has arrived.
 *
 * @param data Room for LOCAL_ROOM_MAX_DATA bytes
 * @param wait_micros How long to wait if there is none
 * @return Its size, or -1 if there is none
 */
int local_room_receive(void *data, uint8_t *player, int wait_micros);

#ifdef __cplusplus
}
#endif

#endif
