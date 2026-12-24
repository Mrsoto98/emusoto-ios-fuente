#include "framepacer.h"

#include <algorithm>
#include <cmath>

namespace {

constexpr double SECOND = 1e9;

/** Without news of the screen for this long, the game goes on with its own clock. */
constexpr int64_t STALE = 250'000'000;

/** Refreshes in a row that have to agree before believing that the screen has changed its speed. */
constexpr int CHANGE_SAMPLES = 3;
constexpr int MULTIPLE_SAMPLES = 12;

/** Part of a refresh that the measures can move without changing the moment when the frames appear. */
constexpr double HYSTERESIS = 0.15;

}

void FramePacer::configure(double contentRate, double screenRate, double newTolerance, double newWork) {
    std::lock_guard<std::mutex> lock(mutex);
    contentPeriod = SECOND / (contentRate > 1 ? contentRate : 60);
    period = SECOND / (screenRate > 1 ? screenRate : 60);
    tolerance = newTolerance;
    work = newWork;
    interval = contentPeriod;
    speed = 1.0;
    lastVsync = 0;
    candidateCount = 0;
    multipleCount = 0;
    lastStart = 0;
    locked = false;
    presentVsyncs = -1;
}

void FramePacer::reset() {
    std::lock_guard<std::mutex> lock(mutex);
    lastStart = 0;
}

void FramePacer::onVsync(int64_t time, int64_t presentOffset, int64_t newLead) {
    std::lock_guard<std::mutex> lock(mutex);
    if (lastVsync != 0 && time <= lastVsync) return;
    if (lastVsync != 0 && time - lastVsync < STALE) measure(time - lastVsync);
    lastVsync = time;
    offset = presentOffset;
    lead = std::max<int64_t>(newLead, 0);
}

void FramePacer::measure(int64_t elapsed) {
    // Some refreshes can be missed, if the thread that listens to them was busy
    int count = std::max(1, static_cast<int>(std::lround(elapsed / period)));
    double error = elapsed - count * period;
    if (std::abs(error) > 0.1 * period) {
        // Either one bad measure or a screen that has changed its speed
        bool agrees = candidateCount > 0 && std::abs(elapsed - candidate) < 0.05 * candidate;
        candidateCount = agrees ? candidateCount + 1 : 1;
        candidate = static_cast<double>(elapsed);
        if (candidateCount >= CHANGE_SAMPLES) {
            period = candidate;
            candidateCount = 0;
            multipleCount = 0;
        }
        return;
    }
    candidateCount = 0;
    period += 0.05 * error / count;

    // From 120 to 60 Hz it looks as if half of them were always missed
    multipleCount = count == multiple ? multipleCount + 1 : 1;
    multiple = count;
    if (multiple > 1 && multipleCount >= MULTIPLE_SAMPLES) {
        period *= multiple;
        multipleCount = 0;
    }
}

bool FramePacer::isLocked(int64_t now) const {
    if (lastVsync == 0 || std::abs(now - lastVsync) > STALE) return false;
    double refreshes = std::max(1.0, std::round(contentPeriod / period));
    return std::abs(refreshes * period / contentPeriod - 1) <= tolerance;
}

int64_t FramePacer::snap(double time) const {
    return lastVsync + std::llround(std::round((time - lastVsync) / period) * period);
}

FramePacer::Plan FramePacer::next(int64_t now) {
    std::lock_guard<std::mutex> lock(mutex);
    locked = isLocked(now);
    interval = locked ? std::max(1.0, std::round(contentPeriod / period)) * period : contentPeriod;
    speed = contentPeriod / interval;

    int64_t start = lastStart == 0 ? now : lastStart + std::llround(interval);
    if (locked) start = snap(lastStart == 0 ? start + period / 2 : static_cast<double>(start));

    // If the phone is too slow it is better to skip some frames than to play in slow motion
    int64_t skipped = now > start ? static_cast<int64_t>((now - start) / interval) : 0;
    lastStart = start + std::llround(skipped * interval);

    // The frame is asked for half a refresh before, so that small errors in the measures never move it to the next one
    double ready = work * interval + std::min(static_cast<double>(lead), interval);
    double present = lastStart + ready;
    if (locked) {
        double base = std::fmod(static_cast<double>(offset), period);
        if (base < 0) base += period;
        double needed = (ready - base) / period;
        if (presentVsyncs < 0 || needed > presentVsyncs + HYSTERESIS || needed <= presentVsyncs - 1 - HYSTERESIS) {
            presentVsyncs = std::max(0, static_cast<int>(std::ceil(needed)));
        }
        present = lastStart + base + (presentVsyncs - 0.5) * period;
    } else {
        presentVsyncs = -1;
    }
    return { lastStart, std::llround(present), static_cast<unsigned>(std::min<int64_t>(skipped + 1, 2)) };
}

double FramePacer::getSpeed() const {
    std::lock_guard<std::mutex> lock(mutex);
    return speed;
}

bool FramePacer::isPresentSlot(int64_t vsync) const {
    std::lock_guard<std::mutex> lock(mutex);
    if (!locked || lastStart == 0 || std::abs(vsync - lastStart) > STALE) return true;
    double phase = std::fmod(static_cast<double>(vsync - lastStart), interval);
    if (phase < 0) phase += interval;
    return phase < period / 2 || phase > interval - period / 2;
}
