#include "platform.hpp"

#include <gdk/gdk.h>
#include <json-glib/json-glib.h>
#include <pulse/simple.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <map>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <thread>
#include <vector>

namespace {
using Surface = std::unique_ptr<cairo_surface_t, decltype(&cairo_surface_destroy)>;
std::vector<Surface> images;
std::map<std::string, std::vector<Frame>> sprites;

Frame loadFrame(const std::string& path, double x, double y) {
    std::unique_ptr<GdkPixbuf, decltype(&g_object_unref)> pixels(
        gdk_pixbuf_new_from_file(path.c_str(), nullptr), g_object_unref);
    if (!pixels) throw std::runtime_error("Cannot read sprite " + path);
    const int w = gdk_pixbuf_get_width(pixels.get());
    const int h = gdk_pixbuf_get_height(pixels.get());
    auto* image = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
    images.emplace_back(image, cairo_surface_destroy);
    auto* cr = cairo_create(image);
    gdk_cairo_set_source_pixbuf(cr, pixels.get(), 0, 0);
    cairo_paint(cr);
    cairo_destroy(cr);
    return {image, x, y, w, h};
}

// Decode the bundled PCM WAVs once. A 48 kHz stereo mix accommodates both
// the mono voice samples and the 32-bit stereo fire loop.
constexpr uint32_t rate = 48000;
using Clip = std::vector<float>;
std::map<std::string, Clip> sounds;

Clip readWave(const std::string& path) {
    const std::runtime_error invalid("Unsupported sound " + path);
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    const auto length = input.tellg();
    if (length < 44 || length > 32 * 1024 * 1024) throw invalid;
    std::vector<unsigned char> data(static_cast<size_t>(length));
    input.seekg(0);
    if (!input.read(reinterpret_cast<char*>(data.data()), length)) throw invalid;
    auto tag = [&](size_t pos, const char* id) {
        return std::memcmp(data.data() + pos, id, 4) == 0;
    };
    auto u16 = [&](size_t pos) -> uint32_t { return data[pos] | data[pos + 1] << 8; };
    auto u32 = [&](size_t pos) { return u16(pos) | (u16(pos + 2) << 16); };
    if (!tag(0, "RIFF") || !tag(8, "WAVE")) throw invalid;
    size_t fmt = 0, start = 0, bytes = 0;
    for (size_t p = 12; p + 8 <= data.size();) {
        const size_t n = u32(p + 4);
        if (n > data.size() - p - 8) throw invalid;
        if (tag(p, "fmt ") && n >= 16) fmt = p + 8;
        if (tag(p, "data")) {
            start = p + 8;
            bytes = n;
        }
        p += 8 + n + (n & 1);
    }
    if (!fmt || !bytes || u16(fmt) != 1) throw invalid;
    const auto channels = u16(fmt + 2), hz = u32(fmt + 4), bits = u16(fmt + 14);
    if ((channels != 1 && channels != 2) || (hz != 44100 && hz != rate) ||
        (bits != 16 && bits != 32)) throw invalid;
    const size_t stride = channels * (bits / 8);
    if (bytes % stride) throw invalid;
    const size_t frames = bytes / stride;
    auto sample = [&](size_t i, size_t channel) {
        const auto offset = start + i * stride + (channel % channels) * (bits / 8);
        return bits == 16 ? static_cast<int16_t>(u16(offset)) / 32768.f
                          : static_cast<int32_t>(u32(offset)) / 2147483648.f;
    };
    Clip clip(2 * (frames * rate / hz));
    for (size_t i = 0; i < clip.size() / 2; ++i) {
        const size_t src = i * hz / rate;
        const float f = float(i * hz % rate) / rate;
        for (int c = 0; c < 2; ++c) {
            const float a = sample(src, c), b = sample(std::min(src + 1, frames - 1), c);
            clip[2 * i + c] = a + f * (b - a);
        }
    }
    return clip;
}

struct Voice {
    const Clip* clip;
    size_t cursor = 0;
};

struct Mixer {
    std::mutex mutex;
    std::condition_variable wake;
    std::vector<Voice> voices;
    Voice fire{nullptr};
    bool closing = false;
    std::thread worker;

    void run() {
        const pa_sample_spec spec{PA_SAMPLE_FLOAT32NE, rate, 2};
        constexpr uint32_t automatic = UINT32_MAX;
        const pa_buffer_attr attr{automatic, rate / 20 * 2 * sizeof(float), 0, automatic, automatic};
        std::unique_ptr<pa_simple, decltype(&pa_simple_free)> stream(
            pa_simple_new(nullptr, "DeltaPet", PA_STREAM_PLAYBACK, nullptr, "Party",
                          &spec, nullptr, &attr, nullptr), pa_simple_free);
        if (!stream) return; // A desktop without an audio server is still usable.
        std::unique_lock<std::mutex> lock(mutex);
        for (;;) {
            wake.wait(lock, [&] { return closing || fire.clip || !voices.empty(); });
            if (closing) return;
            std::array<float, rate / 100 * 2> output{};
            if (fire.clip) {
                for (auto& value : output) {
                    value = (*fire.clip)[fire.cursor++] * .45f;
                    if (fire.cursor == fire.clip->size()) fire.cursor = 0;
                }
            }
            for (auto& voice : voices) {
                for (auto& value : output) {
                    if (voice.cursor == voice.clip->size()) break;
                    value += (*voice.clip)[voice.cursor++] * .65f;
                }
            }
            voices.erase(std::remove_if(voices.begin(), voices.end(), [](const Voice& v) {
                return v.cursor == v.clip->size();
            }), voices.end());
            const bool idle = voices.empty() && !fire.clip;
            lock.unlock();
            for (auto& sample : output) sample = std::clamp(sample, -1.f, 1.f);
            if (pa_simple_write(stream.get(), output.data(), sizeof(output), nullptr) < 0) return;
            if (idle) pa_simple_drain(stream.get(), nullptr);
            lock.lock();
        }
    }

    void finish() {
        {
            std::lock_guard<std::mutex> lock(mutex);
            closing = true;
        }
        wake.notify_one();
        if (worker.joinable()) worker.join();
    }
    ~Mixer() { finish(); }
} mixer;
} // namespace

void loadAssets(const std::string& directory) {
    const auto path = directory + "/manifest.json";
    std::unique_ptr<JsonParser, decltype(&g_object_unref)> parser(json_parser_new(), g_object_unref);
    if (!json_parser_load_from_file(parser.get(), path.c_str(), nullptr))
        throw std::runtime_error("Cannot read " + path);
    auto* root = json_node_get_object(json_parser_get_root(parser.get()));
    auto* groups = json_object_get_object_member(root, "sprites");
    auto* audio = json_object_get_object_member(root, "sounds");
    if (!groups || !audio) throw std::runtime_error("Incomplete " + path);
    JsonObjectIter iter;
    const char* key;
    JsonNode* value;
    json_object_iter_init(&iter, groups);
    while (json_object_iter_next(&iter, &key, &value)) {
        auto* array = json_node_get_array(value);
        auto& sequence = sprites[key];
        for (guint i = 0; i < json_array_get_length(array); ++i) {
            auto* item = json_array_get_object_element(array, i);
            const char* file = json_object_get_string_member(item, "file");
            if (!file) throw std::runtime_error("Missing sprite file in " + path);
            sequence.push_back(loadFrame(directory + "/" + file,
                                         json_object_get_double_member(item, "x"),
                                         json_object_get_double_member(item, "y")));
        }
        if (sequence.empty()) throw std::runtime_error("Empty sprite sequence in " + path);
    }
    json_object_iter_init(&iter, audio);
    while (json_object_iter_next(&iter, &key, &value)) {
        const char* file = json_node_get_string(value);
        if (!file) throw std::runtime_error("Missing sound file in " + path);
        sounds[key] = readWave(directory + "/" + file);
    }
    mixer.worker = std::thread([] { mixer.run(); });
}

const Frame& frame(const std::string& key, int index) {
    const auto& frames = sprites.at(key);
    return frames[std::abs(static_cast<long long>(index)) % frames.size()];
}

void draw(cairo_t* context, const std::string& key, int index, Point feet, double scale,
          bool flip, double alpha, double angle, double stretch) {
    if (scale == 0 || stretch == 0 || alpha <= 0) return;
    const auto& sprite = frame(key, index);
    cairo_save(context);
    cairo_translate(context, feet.x, feet.y);
    cairo_rotate(context, angle);
    cairo_scale(context, flip ? -scale : scale, scale * stretch);
    cairo_set_source_surface(context, sprite.image, -sprite.x, -sprite.y);
    cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_NEAREST);
    cairo_paint_with_alpha(context, std::min(1.0, alpha));
    cairo_restore(context);
}

void play(const std::string& name) {
    std::lock_guard<std::mutex> lock(mixer.mutex);
    if (mixer.voices.size() >= 16) mixer.voices.erase(mixer.voices.begin());
    mixer.voices.push_back({&sounds.at(name)});
    mixer.wake.notify_one();
}

void stopSounds() {
    std::lock_guard<std::mutex> lock(mixer.mutex);
    mixer.voices.clear();
}

void setFire(bool playing) {
    std::lock_guard<std::mutex> lock(mixer.mutex);
    if (playing != bool(mixer.fire.clip)) {
        mixer.fire = {playing ? &sounds.at("fire") : nullptr};
        mixer.wake.notify_one();
    }
}

void shutdownAudio() { mixer.finish(); }
