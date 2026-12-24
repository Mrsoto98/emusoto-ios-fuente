#ifndef EMUSOTO_SOUNDFEEDER_H
#define EMUSOTO_SOUNDFEEDER_H

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <vector>

/**
 * Takes the sound that a game makes, one frame at a time, and hands it to the speaker, which asks for it at its own pace.
 *
 * The two paces never match exactly, a frame can be late and a game can be too heavy for the phone. When the sound that was waiting ran out,
 * or there was too much of it, the wave was cut short, and each cut is heard as a crackle. Here the wave is never cut:
 *  - It waits until there is some sound saved before starting, and goes some thousandths faster or slower to keep that amount.
 *  - If it is running out, a few milliseconds are repeated, joined where the wave looks the same. If there is too much, they are skipped in the
 *    same way. The pitch doesn't change.
 *  - If there is nothing left, it fades out, and fades in when the game goes on.
 *  - The change from the rate of the console to that of the phone is a single continuous filter, no matter how the speaker splits its requests.
 *
 * One thread writes and another one reads, and neither waits for the other. The same file is in the apps of Android and iPhone.
 */
class SoundFeeder {
public:
    /**
     * @param contentRate Samples per second of the game
     * @param outputRate Samples per second of the speaker
     * @param reserve Seconds of sound to keep saved. More is safer, but it is heard later
     */
    SoundFeeder(double contentRate, double outputRate, double reserve = 0.04);

    /** Only while nobody is reading. */
    void setOutputRate(double outputRate);

    /** Adds interleaved stereo sound. */
    void write(const int16_t* data, size_t frames);

    /**
     * Fills [frames] samples for the speaker. It doesn't allocate memory or wait.
     * @param stride Distance between two samples of the same side: 2 if the sides are interleaved, 1 if not
     * @param speed Times that the game goes faster than in the console
     */
    void read(float* left, float* right, size_t stride, size_t frames, double speed);

    /** The same, in interleaved 16 bits. */
    void read(int16_t* data, size_t frames, double speed);

private:
    void render(float* left, float* right, size_t stride, size_t frames, double step);
    void extend(int64_t missing);
    double adjustRate(double seconds);

    int64_t available() const;
    void copyFromRing(float* out, int64_t offset, int64_t frames) const;
    void consume(int64_t frames);
    void makeRoom(int64_t frames);

    void repeatSome();
    bool skipSome(int64_t minimum, int64_t maximum);
    void fadeOut();
    void appendSilence(int64_t frames);
    int64_t findLag(const float* reference, const float* candidates, int64_t minimum, int64_t maximum, int direction) const;

    double contentRate;
    double outputRate = 48000;

    // Written by the thread of the game and read by that of the speaker
    std::vector<int16_t> ring;
    std::atomic<uint32_t> written { 0 };
    std::atomic<uint32_t> consumed { 0 };

    // What is about to be played, already without cuts, and a bit of what was played. Everything from here on belongs to the thread that reads
    std::vector<float> line;
    int64_t lineEnd = 0;
    double position = 0;
    std::vector<float> scratch;
    std::vector<float> filter;

    // In samples of the game
    int64_t overlap;
    int64_t minimumLag;
    int64_t maximumLag;
    int64_t low;
    double baseTarget;
    double target;

    // Samples that will be left when the current request is done
    int64_t remaining = 0;
    double averageRemaining;
    double learnedDrift = 0;
    int64_t untilNextEdit = 0;
    int64_t fadeInLeft = 0;
    bool waiting = true;
    bool everStarted = false;
};

#endif
