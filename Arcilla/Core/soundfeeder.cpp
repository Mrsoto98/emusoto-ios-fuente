#include "soundfeeder.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

const uint32_t RING_FRAMES = 1u << 16;
const uint32_t RING_MASK = RING_FRAMES - 1;
const int64_t LINE_FRAMES = 1 << 15;
/** The speaker can ask for a lot at once. It is made in pieces of this size, so that they always fit in the line. */
const size_t PIECE_FRAMES = 256;

const int TAPS = 32;
const int PHASES = 256;

/** Nobody notices a change of pitch this small. */
const double QUICK_ADJUSTMENT = 0.004;
/** For the difference between the clocks of the game and the speaker, which is always the same. */
const double MAXIMUM_DRIFT = 0.01;
const double DRIFT_SPEED = 0.0002;
const double SMOOTHING_SECONDS = 0.4;

double bessel(double x) {
    double sum = 1, term = 1;
    for (int k = 1; k < 30; k++) {
        term *= (x / (2 * k)) * (x / (2 * k));
        sum += term;
    }
    return sum;
}

/** From 0 to 1, smoothly. */
float ramp(int64_t i, int64_t length) {
    return 0.5f - 0.5f * std::cos((float) M_PI * ((float) i + 0.5f) / (float) length);
}

} // namespace

SoundFeeder::SoundFeeder(double contentRate, double outputRate, double reserve) : contentRate(contentRate > 0 ? contentRate : 32768) {
    ring.resize(RING_FRAMES * 2);
    line.resize(LINE_FRAMES * 2);

    auto frames = [this](double seconds) { return (int64_t) std::lround(seconds * this->contentRate); };
    overlap = frames(0.006);
    minimumLag = frames(0.006);
    maximumLag = frames(0.014);
    low = frames(0.012);
    baseTarget = target = averageRemaining = std::max(reserve, 0.025) * this->contentRate;
    scratch.resize((maximumLag * 2 + overlap) * 2);

    // The sound that was "played" before the start
    lineEnd = maximumLag + overlap + TAPS;
    position = (double) (lineEnd - TAPS / 2);

    setOutputRate(outputRate);
}

void SoundFeeder::setOutputRate(double newOutputRate) {
    outputRate = newOutputRate > 0 ? newOutputRate : 48000;

    // Windowed sinc. What the speaker cannot play has to be removed, or it would come back as noise
    double cutoff = 0.9 * std::min(1.0, outputRate / contentRate);
    filter.assign((PHASES + 1) * TAPS, 0);
    for (int phase = 0; phase <= PHASES; phase++) {
        float* taps = &filter[phase * TAPS];
        double sum = 0;
        for (int i = 0; i < TAPS; i++) {
            double x = i - (TAPS / 2 - 1) - (double) phase / PHASES;
            double sinc = std::abs(x) < 1e-9 ? cutoff : std::sin(M_PI * cutoff * x) / (M_PI * x);
            double edge = x / (TAPS / 2);
            double window = std::abs(edge) >= 1 ? 0 : bessel(6 * std::sqrt(1 - edge * edge)) / bessel(6);
            taps[i] = (float) (sinc * window);
            sum += taps[i];
        }
        for (int i = 0; i < TAPS; i++) taps[i] = (float) (taps[i] / sum);
    }
}

void SoundFeeder::write(const int16_t* data, size_t frames) {
    uint32_t end = written.load(std::memory_order_relaxed);
    uint32_t start = consumed.load(std::memory_order_acquire);
    // It only fills up if nobody is listening
    uint32_t count = (uint32_t) std::min<size_t>(frames, RING_FRAMES - (end - start));
    uint32_t index = end & RING_MASK;
    uint32_t first = std::min(count, RING_FRAMES - index);
    memcpy(&ring[index * 2], data, first * 2 * sizeof(int16_t));
    memcpy(ring.data(), data + first * 2, (count - first) * 2 * sizeof(int16_t));
    written.store(end + count, std::memory_order_release);
}

void SoundFeeder::read(int16_t* data, size_t frames, double speed) {
    float buffer[PIECE_FRAMES * 2];
    size_t total = frames;
    for (size_t done = 0; done < total; done += PIECE_FRAMES) {
        size_t piece = std::min(PIECE_FRAMES, total - done);
        double step = contentRate / outputRate * speed * adjustRate(piece / outputRate);
        remaining = available() + lineEnd - (int64_t) (position + (double) (total - done) * step) - TAPS / 2;
        render(buffer, buffer + 1, 2, piece, step);
        for (size_t i = 0; i < piece * 2; i++) {
            data[done * 2 + i] = (int16_t) std::lrint(std::max(-32768.0f, std::min(buffer[i] * 32768.0f, 32767.0f)));
        }
    }
}

void SoundFeeder::read(float* left, float* right, size_t stride, size_t frames, double speed) {
    for (size_t done = 0; done < frames; done += PIECE_FRAMES) {
        size_t piece = std::min(PIECE_FRAMES, frames - done);
        double step = contentRate / outputRate * speed * adjustRate(piece / outputRate);
        remaining = available() + lineEnd - (int64_t) (position + (double) (frames - done) * step) - TAPS / 2;
        render(left + done * stride, right ? right + done * stride : nullptr, stride, piece, step);
    }
}

/** Keeps the reserve near the target, some thousandths faster or slower. */
double SoundFeeder::adjustRate(double seconds) {
    if (waiting) return 1 + learnedDrift;
    averageRemaining += ((double) remaining - averageRemaining) * std::min(1.0, seconds / SMOOTHING_SECONDS);
    double error = std::max(-1.0, std::min((averageRemaining - target) / target, 1.0));
    learnedDrift = std::max(-MAXIMUM_DRIFT, std::min(learnedDrift + error * DRIFT_SPEED * seconds, MAXIMUM_DRIFT));
    // The extra reserve of a bad moment is given back little by little: a millisecond every ten seconds
    target = std::max(baseTarget, target - seconds * 0.0001 * contentRate);
    return 1 + QUICK_ADJUSTMENT * error + learnedDrift;
}

void SoundFeeder::render(float* left, float* right, size_t stride, size_t frames, double step) {
    int64_t needed = (int64_t) (position + (double) frames * step) + TAPS / 2 + 1;
    while (lineEnd < needed) {
        extend(needed - lineEnd);
        // Extending can move the line to its beginning
        needed = (int64_t) (position + (double) frames * step) + TAPS / 2 + 1;
    }

    for (size_t i = 0; i < frames; i++) {
        auto whole = (int64_t) position;
        float phase = (float) (position - (double) whole) * PHASES;
        int row = std::min((int) phase, PHASES - 1);
        float between = phase - (float) row;
        const float* a = &filter[row * TAPS];
        const float* b = a + TAPS;
        const float* samples = &line[(whole - (TAPS / 2 - 1)) * 2];
        float l = 0, r = 0;
        for (int t = 0; t < TAPS; t++) {
            float weight = a[t] + (b[t] - a[t]) * between;
            l += samples[t * 2] * weight;
            r += samples[t * 2 + 1] * weight;
        }
        left[i * stride] = l;
        if (right) right[i * stride] = r;
        position += step;
    }
}

/** Adds to the line at least one more sample: what comes next in the game, or what has to be heard instead. */
void SoundFeeder::extend(int64_t missing) {
    int64_t ready = available();

    if (waiting) {
        // Some more is asked for the first time than after a cut, when the silence has to be as short as possible
        double enough = everStarted ? target * 0.75 : target;
        if ((double) remaining < enough) {
            appendSilence(missing);
            return;
        }
        waiting = false;
        everStarted = true;
        averageRemaining = (double) remaining;
        fadeInLeft = overlap;
        untilNextEdit = overlap;
    }

    if (ready == 0) {
        fadeOut();
        waiting = true;
        target = std::min(target + 0.01 * contentRate, baseTarget + 0.06 * contentRate);
        return;
    }

    if (untilNextEdit <= 0) {
        double excess = (double) remaining - target;
        if (remaining < low && ready >= overlap) {
            repeatSome();
            return;
        }
        if (excess > 0.15 * contentRate) {
            // Far too much, like after fast forwarding: all of it goes at once
            if (skipSome((int64_t) excess - (maximumLag - minimumLag), (int64_t) excess)) return;
        } else if (excess > 0.05 * contentRate) {
            if (skipSome(minimumLag, maximumLag)) return;
        }
    }

    int64_t count = std::min({ missing, ready, untilNextEdit > 0 ? untilNextEdit : missing });
    makeRoom(count);
    float* out = &line[lineEnd * 2];
    copyFromRing(out, 0, count);
    for (int64_t i = 0; i < count && fadeInLeft > 0; i++, fadeInLeft--) {
        float gain = ramp(overlap - fadeInLeft, overlap);
        out[i * 2] *= gain;
        out[i * 2 + 1] *= gain;
    }
    lineEnd += count;
    consume(count);
    untilNextEdit -= count;
}

/** Plays again the last milliseconds before going on. */
void SoundFeeder::repeatSome() {
    makeRoom(maximumLag);
    float* next = scratch.data();
    copyFromRing(next, 0, overlap);
    float* end = &line[lineEnd * 2];
    int64_t lag = findLag(next, end, minimumLag, maximumLag, -1);

    const float* past = end - lag * 2;
    for (int64_t i = 0; i < lag; i++) {
        float gain = i < overlap ? ramp(i, overlap) : 1;
        for (int side = 0; side < 2; side++) {
            float before = i < overlap ? next[i * 2 + side] * (1 - gain) : 0;
            end[i * 2 + side] = before + past[i * 2 + side] * gain;
        }
    }
    lineEnd += lag;
    remaining += lag;
    averageRemaining += (double) lag;
    // At most, the sound lasts twice as much
    untilNextEdit = lag;
}

/** Leaves out between [minimum] and [maximum] samples. */
bool SoundFeeder::skipSome(int64_t minimum, int64_t maximum) {
    if (available() < maximum + overlap) return false;
    makeRoom(overlap);
    float* next = scratch.data();
    float* later = next + overlap * 2;
    copyFromRing(next, 0, overlap);
    copyFromRing(later, minimum, maximum - minimum + overlap);
    int64_t lag = minimum + findLag(next, later, 0, maximum - minimum, 1);

    const float* there = later + (lag - minimum) * 2;
    float* out = &line[lineEnd * 2];
    for (int64_t i = 0; i < overlap; i++) {
        float gain = ramp(i, overlap);
        for (int side = 0; side < 2; side++) out[i * 2 + side] = next[i * 2 + side] * (1 - gain) + there[i * 2 + side] * gain;
    }
    lineEnd += overlap;
    consume(lag + overlap);
    remaining -= lag;
    averageRemaining -= (double) lag;
    untilNextEdit = overlap;
    return true;
}

/** The end of the sound when the game doesn't give any more: it goes on repeating itself, more and more quietly. */
void SoundFeeder::fadeOut() {
    int64_t length = overlap * 3;
    makeRoom(length);
    float* end = &line[lineEnd * 2];
    int64_t lag = findLag(end - overlap * 2, end - overlap * 2, minimumLag, maximumLag, -1);
    float jump[2] = { end[-2] - end[(-lag - 1) * 2], end[-1] - end[(-lag - 1) * 2 + 1] };
    // First the repetitions, and then the volume, because each one is a copy of the one before
    for (int64_t i = 0; i < length * 2; i++) end[i] = end[i - lag * 2];
    for (int64_t i = 0; i < length; i++) {
        float gain = 1 - ramp(i, length);
        float correction = i < overlap ? 1 - ramp(i, overlap) : 0;
        for (int side = 0; side < 2; side++) end[i * 2 + side] = (end[i * 2 + side] + jump[side] * correction) * gain;
    }
    lineEnd += length;
}

void SoundFeeder::appendSilence(int64_t frames) {
    makeRoom(frames);
    std::fill_n(&line[lineEnd * 2], frames * 2, 0.0f);
    lineEnd += frames;
}

/**
 * Finds where the wave looks the most like [reference], which lasts [overlap].
 * @param direction 1 to look forwards from [candidates], -1 to look backwards
 */
int64_t SoundFeeder::findLag(const float* reference, const float* candidates, int64_t minimum, int64_t maximum, int direction) const {
    auto likeness = [&](int64_t lag, int64_t jump) {
        const float* other = candidates + lag * direction * 2;
        float product = 0, energy = 1e-6f;
        for (int64_t i = 0; i < overlap; i += jump) {
            float a = reference[i * 2] + reference[i * 2 + 1];
            float b = other[i * 2] + other[i * 2 + 1];
            product += a * b;
            energy += b * b;
        }
        return product / std::sqrt(energy);
    };

    // First roughly, and then exactly around the best one
    const int64_t rough = 4;
    int64_t best = maximum;
    float bestLikeness = -1e30f;
    for (int64_t lag = minimum; lag <= maximum; lag += rough) {
        float value = likeness(lag, rough);
        if (value > bestLikeness) {
            bestLikeness = value;
            best = lag;
        }
    }
    int64_t from = std::max(minimum, best - rough + 1), to = std::min(maximum, best + rough - 1);
    bestLikeness = -1e30f;
    for (int64_t lag = from; lag <= to; lag++) {
        float value = likeness(lag, 1);
        if (value > bestLikeness) {
            bestLikeness = value;
            best = lag;
        }
    }
    return best;
}

int64_t SoundFeeder::available() const {
    return (int64_t) (written.load(std::memory_order_acquire) - consumed.load(std::memory_order_relaxed));
}

void SoundFeeder::copyFromRing(float* out, int64_t offset, int64_t frames) const {
    uint32_t start = consumed.load(std::memory_order_relaxed) + (uint32_t) offset;
    for (int64_t i = 0; i < frames; i++) {
        const int16_t* sample = &ring[((start + (uint32_t) i) & RING_MASK) * 2];
        out[i * 2] = (float) sample[0] / 32768.0f;
        out[i * 2 + 1] = (float) sample[1] / 32768.0f;
    }
}

void SoundFeeder::consume(int64_t frames) {
    consumed.store(consumed.load(std::memory_order_relaxed) + (uint32_t) frames, std::memory_order_release);
}

/** Forgets the oldest part of the line if the new samples don't fit. */
void SoundFeeder::makeRoom(int64_t frames) {
    if (lineEnd + frames <= LINE_FRAMES) return;
    int64_t keepFrom = std::min((int64_t) position - TAPS, lineEnd - maximumLag - overlap);
    memmove(line.data(), &line[keepFrom * 2], (lineEnd - keepFrom) * 2 * sizeof(float));
    lineEnd -= keepFrom;
    position -= (double) keepFrom;
}
