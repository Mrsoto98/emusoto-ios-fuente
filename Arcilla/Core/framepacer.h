#ifndef EMUSOTO_FRAMEPACER_H
#define EMUSOTO_FRAMEPACER_H

#include <cstdint>
#include <mutex>

/**
 * Decides when each frame of a game has to be made and shown.
 *
 * The consoles go at 59.7 or 59.8 frames per second and the screens at almost exactly 60 or 120. With a clock for each one the frames slide
 * over the refreshes of the screen, and every few seconds one of them is shown for too long or not at all: a tiny jerk. Here the game
 * follows the refreshes of the screen instead, going some thousandths faster or slower, which nobody notices (the sound has to be
 * adjusted by the same amount: see getSpeed). When no multiple of the frames of the game fits the screen (90 or 144 Hz), it follows its own clock.
 *
 * All the times are nanoseconds of the monotonic clock. It can be used from any thread. The same file is in the apps of Android and iPhone.
 */
class FramePacer {
public:
    struct Plan {
        /** When to start making the frame. It can be in the past. */
        int64_t start;
        /** When it has to appear on the screen, or a bit before. */
        int64_t present;
        /** How many frames to make: more than 1 if the phone is so late that some have to be skipped. */
        unsigned frames;
    };

    /**
     * @param tolerance How much the speed of the game can change to follow the screen
     * @param work Part of the time between two frames that is left to make each one, from 0 to 1. More is safer, but the game answers later
     */
    void configure(double contentRate, double screenRate, double tolerance = 0.03, double work = 1.0);

    /** Forgets the last frame, after a pause. */
    void reset();

    /**
     * To be called on every refresh of the screen.
     * @param presentOffset From [time] to the moment when any refresh really appears
     * @param lead How long before appearing a frame has to be finished
     */
    void onVsync(int64_t time, int64_t presentOffset, int64_t lead);

    Plan next(int64_t now);

    /** Times that the game goes faster than in the console, to follow the screen. */
    double getSpeed() const;

    /** Whether the frame made since the last slot has to be shown in this refresh. If not, it is one between two frames of the game. */
    bool isPresentSlot(int64_t vsync) const;

private:
    bool isLocked(int64_t now) const;
    int64_t snap(double time) const;
    void measure(int64_t elapsed);

    mutable std::mutex mutex;

    double contentPeriod = 1e9 / 60;
    double tolerance = 0.03;
    double work = 1.0;

    // The screen
    double period = 1e9 / 60;
    int64_t lastVsync = 0;
    int64_t offset = 0;
    int64_t lead = 0;
    double candidate = 0;
    int candidateCount = 0;
    int multiple = 1;
    int multipleCount = 0;

    // The game
    int64_t lastStart = 0;
    double interval = 1e9 / 60;
    double speed = 1.0;
    bool locked = false;
    int presentVsyncs = -1;
};

#endif
