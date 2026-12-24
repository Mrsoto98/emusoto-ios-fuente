#include "localroom.h"

#include <algorithm>
#include <arpa/inet.h>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <fcntl.h>
#include <mutex>
#include <netinet/in.h>
#include <netinet/ip.h>
#include <poll.h>
#include <string>
#include <sys/socket.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;
using std::chrono::milliseconds;

// Every packet starts with these 4 bytes. The last one is the version
constexpr uint8_t MAGIC[4] = {'E', 'M', 'R', 1};

enum Type : uint8_t {
    Hello = 1,   // To the room: mac and name
    Welcome = 2, // From the room: the number of the player
    Reject = 3,  // From the room: the reason, as a positive number
    Alive = 4,   // Both ways, so that everybody knows who is still there. From the room, with the names
    Data = 5,
    Bye = 6,
};

// MAGIC, type, who sends it, who it is for
constexpr size_t HEADER = 7;
constexpr size_t MAC = 6;
constexpr size_t MAX_NAME = 40;
constexpr size_t MAX_WAITING = 256;
constexpr auto ALIVE_EVERY = milliseconds(500);
constexpr auto LOST_AFTER = milliseconds(8000);
constexpr auto JOIN_FOR = milliseconds(5000);
constexpr int MAX_FAILURES = 20;

struct Player {
    bool isHere = false;
    sockaddr_in address{};
    uint8_t mac[MAC]{};
    std::string name;
    Clock::time_point lastHeard;
};

struct Packet {
    uint8_t player;
    std::vector<uint8_t> data;
};

// Creating, joining and leaving, one at a time
std::mutex actionMutex;
std::thread worker;

std::atomic<bool> isRunning{false};
std::atomic<int> me{-1};
std::atomic<int> rejection{0};
std::atomic<int> sock{-1};

// Everything below
std::mutex mutex;
std::condition_variable arrived;
Player players[LOCAL_ROOM_MAX_PLAYERS];
std::string memberNames;
std::deque<Packet> waiting;

bool isSame(const sockaddr_in& a, const sockaddr_in& b) {
    return a.sin_addr.s_addr == b.sin_addr.s_addr && a.sin_port == b.sin_port;
}

std::string cleanName(const char* name, size_t size) {
    std::string clean(name, strnlen(name, std::min(size, MAX_NAME)));
    std::replace(clean.begin(), clean.end(), '\n', ' ');
    return clean;
}

void sendTo(const sockaddr_in& address, Type type, uint8_t from, uint8_t to, const void* data = nullptr, size_t size = 0) {
    uint8_t buffer[HEADER + LOCAL_ROOM_MAX_DATA];
    if (size > LOCAL_ROOM_MAX_DATA) return;
    memcpy(buffer, MAGIC, sizeof(MAGIC));
    buffer[4] = type;
    buffer[5] = from;
    buffer[6] = to;
    if (size > 0) memcpy(buffer + HEADER, data, size);
    sendto(sock, buffer, HEADER + size, 0, reinterpret_cast<const sockaddr*>(&address), sizeof(address));
}

/** With the mutex */
void updateNames() {
    memberNames.clear();
    for (auto& player : players) {
        if (player.isHere) memberNames += player.name + "\n";
    }
}

/** With the mutex */
void sendAlive() {
    if (me == 0) {
        for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
            if (players[i].isHere) sendTo(players[i].address, Alive, 0, i, memberNames.data(), memberNames.size());
        }
    } else {
        sendTo(players[0].address, Alive, me, 0);
    }
}

/** With the mutex */
void keep(uint8_t player, const uint8_t* data, size_t size) {
    // Nobody is reading them, as when the game is paused. The new ones are the ones that matter
    if (waiting.size() >= MAX_WAITING) waiting.pop_front();
    waiting.push_back({player, std::vector<uint8_t>(data, data + size)});
    arrived.notify_one();
}

/** With the mutex. In the phone that created the room */
void onHello(const sockaddr_in& address, const uint8_t* data, size_t size) {
    if (size < MAC) return;
    int place = -1;
    for (int i = 0; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
        // It did not get the answer, so it asks again
        if (players[i].isHere && i > 0 && isSame(players[i].address, address)) {
            sendTo(address, Welcome, 0, i, memberNames.data(), memberNames.size());
            return;
        }
        if (players[i].isHere && memcmp(players[i].mac, data, MAC) == 0) {
            uint8_t reason = -LOCAL_ROOM_SAME_CONSOLE;
            sendTo(address, Reject, 0, 0, &reason, 1);
            return;
        }
        if (!players[i].isHere && place < 0) place = i;
    }
    if (place < 0) {
        uint8_t reason = -LOCAL_ROOM_FULL;
        sendTo(address, Reject, 0, 0, &reason, 1);
        return;
    }
    auto& player = players[place];
    player.isHere = true;
    player.address = address;
    memcpy(player.mac, data, MAC);
    player.name = cleanName(reinterpret_cast<const char*>(data + MAC), size - MAC);
    player.lastHeard = Clock::now();
    updateNames();
    sendTo(address, Welcome, 0, place, memberNames.data(), memberNames.size());
    sendAlive();
}

/** With the mutex */
void onPacketInHost(const sockaddr_in& address, Type type, uint8_t to, const uint8_t* data, size_t size) {
    if (type == Hello) {
        onHello(address, data, size);
        return;
    }
    int from = 0;
    for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
        if (players[i].isHere && isSame(players[i].address, address)) from = i;
    }
    if (from == 0) return;

    players[from].lastHeard = Clock::now();
    if (type == Bye) {
        players[from] = {};
        updateNames();
        sendAlive();
    } else if (type == Data) {
        if (to == 0 || to == LOCAL_ROOM_EVERYBODY) keep(from, data, size);
        for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
            if (i != from && players[i].isHere && (to == i || to == LOCAL_ROOM_EVERYBODY)) sendTo(players[i].address, Data, from, i, data, size);
        }
    }
}

/** With the mutex */
void onPacketInGuest(const sockaddr_in& address, Type type, uint8_t from, uint8_t to, const uint8_t* data, size_t size) {
    if (!isSame(players[0].address, address)) return;

    players[0].lastHeard = Clock::now();
    if (type == Reject && me < 0) {
        rejection = size > 0 ? -static_cast<int>(data[0]) : LOCAL_ROOM_COULD_NOT_CONNECT;
        arrived.notify_all();
    } else if (type == Welcome && me < 0) {
        memberNames.assign(reinterpret_cast<const char*>(data), size);
        me = to;
        arrived.notify_all();
    } else if (type == Alive) {
        memberNames.assign(reinterpret_cast<const char*>(data), size);
    } else if (type == Data && me > 0) {
        keep(from, data, size);
    } else if (type == Bye) {
        me = -1;
    }
}

void work(bool isHost) {
    uint8_t buffer[HEADER + LOCAL_ROOM_MAX_DATA];
    auto nextAlive = Clock::now();
    int failures = 0;
    while (isRunning) {
        pollfd waitFor{sock, POLLIN, 0};
        int ready = poll(&waitFor, 1, 100);
        if (ready < 0 && errno != EINTR) break;

        bool hasFailed = ready > 0;
        for (int i = 0; i < 64; i++) {
            sockaddr_in address{};
            socklen_t length = sizeof(address);
            ssize_t size = recvfrom(sock, buffer, sizeof(buffer), 0, reinterpret_cast<sockaddr*>(&address), &length);
            if (size < 0) break;
            hasFailed = false;
            if (size < static_cast<ssize_t>(HEADER) || memcmp(buffer, MAGIC, 3) != 0) continue;
            if (buffer[3] != MAGIC[3]) {
                // Another version of the app
                uint8_t reason = -LOCAL_ROOM_WRONG_VERSION;
                if (isHost && buffer[4] == Hello) sendTo(address, Reject, 0, 0, &reason, 1);
                else if (!isHost && me < 0 && isSame(players[0].address, address)) rejection = LOCAL_ROOM_WRONG_VERSION;
                continue;
            }
            std::lock_guard lock(mutex);
            auto type = static_cast<Type>(buffer[4]);
            if (isHost) onPacketInHost(address, type, buffer[6], buffer + HEADER, size - HEADER);
            else onPacketInGuest(address, type, buffer[5], buffer[6], buffer + HEADER, size - HEADER);
        }

        // The iPhone takes the connections away from the apps that are in the background, and they never work again
        failures = hasFailed ? failures + 1 : 0;
        if (failures >= MAX_FAILURES) break;
        if (hasFailed) std::this_thread::sleep_for(milliseconds(50));

        auto now = Clock::now();
        if (now < nextAlive || me < 0) continue;
        nextAlive = now + ALIVE_EVERY;
        std::lock_guard lock(mutex);
        if (isHost) {
            for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
                if (players[i].isHere && now - players[i].lastHeard > LOST_AFTER) players[i] = {};
            }
            updateNames();
        } else if (now - players[0].lastHeard > LOST_AFTER) {
            me = -1;
            continue;
        }
        sendAlive();
    }
    me = -1;
}

/** With actionMutex */
void leave() {
    if (sock >= 0) {
        std::lock_guard lock(mutex);
        if (me == 0) {
            for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
                if (players[i].isHere) sendTo(players[i].address, Bye, 0, i);
            }
        } else if (me > 0) {
            sendTo(players[0].address, Bye, me, 0);
        }
    }
    isRunning = false;
    if (worker.joinable()) worker.join();
    std::lock_guard lock(mutex);
    if (sock >= 0) close(sock);
    sock = -1;
    me = -1;
    rejection = 0;
    for (auto& player : players) player = {};
    memberNames.clear();
    waiting.clear();
}

bool open(uint16_t port) {
    int newSocket = socket(AF_INET, SOCK_DGRAM, 0);
    if (newSocket < 0) return false;
    fcntl(newSocket, F_SETFL, O_NONBLOCK);
    int size = 512 * 1024;
    setsockopt(newSocket, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
    setsockopt(newSocket, SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
    // The Wi-Fi sends first what is marked as voice
    int voice = 0xB8;
    setsockopt(newSocket, IPPROTO_IP, IP_TOS, &voice, sizeof(voice));
#ifdef SO_NOSIGPIPE
    int yes = 1;
    setsockopt(newSocket, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
#endif
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons(port);
    if (bind(newSocket, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0) {
        close(newSocket);
        return false;
    }
    sock = newSocket;
    return true;
}

} // namespace

int local_room_create(const char* name, const uint8_t* mac, uint16_t port) {
    std::lock_guard action(actionMutex);
    leave();
    if (!open(port)) return LOCAL_ROOM_COULD_NOT_CREATE;
    {
        std::lock_guard lock(mutex);
        players[0].isHere = true;
        players[0].name = cleanName(name, MAX_NAME);
        memcpy(players[0].mac, mac, MAC);
        updateNames();
    }
    me = 0;
    isRunning = true;
    worker = std::thread(work, true);
    return LOCAL_ROOM_OK;
}

int local_room_join(const char* name, const uint8_t* mac, const char* address, uint16_t port) {
    std::lock_guard action(actionMutex);
    leave();
    sockaddr_in room{};
    room.sin_family = AF_INET;
    room.sin_port = htons(port);
    if (inet_pton(AF_INET, address, &room.sin_addr) != 1 || !open(0)) return LOCAL_ROOM_COULD_NOT_CONNECT;
    {
        std::lock_guard lock(mutex);
        players[0].address = room;
        players[0].lastHeard = Clock::now();
    }
    isRunning = true;
    worker = std::thread(work, false);

    std::vector<uint8_t> hello(mac, mac + MAC);
    std::string clean = cleanName(name, MAX_NAME);
    hello.insert(hello.end(), clean.begin(), clean.end());
    auto end = Clock::now() + JOIN_FOR;
    while (me < 0 && rejection == 0 && Clock::now() < end) {
        std::unique_lock lock(mutex);
        sendTo(room, Hello, 0, 0, hello.data(), hello.size());
        arrived.wait_for(lock, milliseconds(250), [] { return me >= 0 || rejection != 0; });
    }
    if (me > 0) return LOCAL_ROOM_OK;
    int reason = rejection;
    leave();
    return reason != 0 ? reason : LOCAL_ROOM_COULD_NOT_CONNECT;
}

void local_room_leave(void) {
    std::lock_guard action(actionMutex);
    leave();
}

int local_room_player(void) {
    return me;
}

int local_room_members(char* names, size_t size) {
    std::lock_guard lock(mutex);
    if (me < 0) return -1;
    if (names && size > 0) {
        size_t length = std::min(size - 1, memberNames.size());
        memcpy(names, memberNames.data(), length);
        names[length] = 0;
    }
    return static_cast<int>(std::count(memberNames.begin(), memberNames.end(), '\n'));
}

void local_room_send(const void* data, size_t size, uint8_t player) {
    std::lock_guard lock(mutex);
    int from = me;
    if (from < 0) return;
    if (from > 0) {
        sendTo(players[0].address, Data, from, player, data, size);
        return;
    }
    for (int i = 1; i < LOCAL_ROOM_MAX_PLAYERS; i++) {
        if (players[i].isHere && (player == i || player == LOCAL_ROOM_EVERYBODY)) sendTo(players[i].address, Data, 0, i, data, size);
    }
}

int local_room_receive(void* data, uint8_t* player, int wait_micros) {
    std::unique_lock lock(mutex);
    if (waiting.empty() && wait_micros > 0 && me >= 0) {
        arrived.wait_for(lock, std::chrono::microseconds(wait_micros), [] { return !waiting.empty(); });
    }
    if (waiting.empty()) return -1;
    Packet packet = std::move(waiting.front());
    waiting.pop_front();
    lock.unlock();
    if (packet.data.size() > 0) memcpy(data, packet.data.data(), packet.data.size());
    if (player) *player = packet.player;
    return static_cast<int>(packet.data.size());
}
