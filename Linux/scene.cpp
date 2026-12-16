#include "scene.hpp"
#include <algorithm>
#include <cmath>
#include <random>

namespace {
constexpr double pi = 3.141592653589793;
constexpr Point axes[] = {{-1, 0}, {1, 0}, {0, -1}, {0, 1}};
constexpr const char* facing[] = {"left", "right", "up", "down"};
Point polar(double angle, double length) {
    return {std::cos(angle) * length, std::sin(angle) * length};
}
double heading(Point p) { return std::atan2(p.y, p.x); }
double limit(double value, double low, double high) {
    return low > high ? (low + high) / 2 : std::clamp(value, low, high);
}
int randomInt(int low, int high) {
    static std::mt19937 rng(std::random_device{}());
    return std::uniform_int_distribution<int>(low, high)(rng);
}
}

// One sample per 30 Hz game tick. Lock the target at the release frame.
Bolt::Bolt(Point start, Point target, double size, int side) : scale(size) {
    Point delta = target - start;
    double distance = std::hypot(delta.x, delta.y);
    int ticks = std::clamp(int((std::sqrt(576 + 6 * distance / scale) - 24) / 1.5 + .5), 12, 48);
    path.reserve(ticks + 1);
    if (distance < 45 * scale) {
        // An unmoved pointer should still get a visible arc out and back.
        Point control = start + Point{119.0 * side, -54} * scale;
        for (int i = 0; i <= ticks; ++i) {
            double t = double(i) / ticks, s = 1 - t;
            Point p = start * (s * s) + control * (2 * s * t) + target * (t * t);
            Point tangent = (control - start) * s + (target - control) * t;
            path.push_back({p, heading(tangent)});
        }
        return;
    }
    double angle = heading(delta) + side * pi / 9;
    double total = ticks * (24 + .75 * (ticks - 1));
    Point p = start;
    for (int i = 0; i < ticks; ++i) {
        if (i > 0) {
            double turn = heading(target - p) - angle;
            angle += std::atan2(std::sin(turn), std::cos(turn)) / 4;
        }
        path.push_back({p, angle});
        p = p + polar(angle, (24 + 1.5 * i) * distance / total);
    }
    // Ease the remaining error out along the curve to avoid a jump at impact.
    for (int i = 0; i < ticks; ++i) {
        double t = double(i) / ticks;
        path[i].point = path[i].point + (target - p) * (t * t);
    }
    path.push_back({target, angle});
}

void Bolt::paint(cairo_t* cr) const {
    int hit = std::max(0, age - arrival());
    for (int i = std::max(0, age - 17); i <= std::min(age, arrival()); ++i) {
        int lag = age - i;
        double alpha = std::min(1., .25 * (i + 1)) - .2 - .04 * lag - .07 * hit;
        double stretch = (1.7 - .1 * lag) * std::pow(.9, hit) / 2;
        if (alpha > 0 && stretch > 0)
            draw(cr, "beam", 4 + lag / 2, path[i].point, scale, false, alpha, path[i].angle, stretch);
    }
    if (age < arrival()) {
        draw(cr, "beam", age, path[age].point, scale, false, std::min(1., .25 * (age + 1)), path[age].angle);
        return;
    }
    double shrink = std::pow(.8, hit);
    for (double drag : {.75, .8}) {
        double radius = 12.5 * scale * (1 - std::pow(drag, hit)) / (1 - drag);
        for (int i = 0; i < 4; ++i) {
            double angle = pi / 4 + i * pi / 2;
            draw(cr, "beam", arrival() + hit / 2, path.back().point + polar(angle, radius),
                 scale * shrink, false, 1 - .04 * hit, angle, 1 / shrink);
        }
    }
}

Point Scene::clamp(Point p) const {
    return {limit(p.x, 35 * scale, width - 35 * scale), limit(p.y, 70 * scale, height - 8)};
}

void Scene::cancel(Pet& p) {
    if (p.action >= 0) stopSounds();
    p.action = -1;
    p.direction = 3;
    p.remaining = p.stride = 0;
    p.wait = 90;
}

void Scene::attack(Pet& p) {
    if (rest) {
        boost = 27;
        play("move");
        return;
    }
    if (!p.enabled || p.action >= 0 || (p.id == "susie" && !bolts.empty())) return;
    p.side = p.direction == 0 || p.feet.x > width - 55 * scale ? -1 : 1;
    cancel(p);
    p.wait = 50;
    p.action = 0;
    play(p.id == "kris" ? "select" : p.id == "susie" ? "charge" : "voice");
}

void Scene::walk(Pet& p) {
    if (p.wait > 0) {
        --p.wait;
        return;
    }
    if (p.remaining <= 0) {
        p.direction = randomInt(0, 3);
        p.remaining = randomInt(36, 111) * scale;
    }
    double speed = .83 * scale;
    Point next = clamp(p.feet + axes[p.direction] * speed);
    auto occupied = [&](Point at) {
        return std::any_of(pets.begin(), pets.end(), [&](const Pet& other) {
            return &other != &p && other.enabled && std::abs(other.feet.x - at.x) < 23 * scale
                && std::abs(other.feet.y - at.y) < 16 * scale;
        });
    };
    if ((next.x == p.feet.x && next.y == p.feet.y) || std::abs(next.x - p.home.x) > 200 * scale
        || std::abs(next.y - p.home.y) > 85 * scale || (occupied(next) && !occupied(p.feet))) {
        p.remaining = 0;
    } else {
        p.feet = next;
        p.remaining -= speed;
        ++p.stride;
    }
    if (p.remaining <= 0) {
        p.wait = randomInt(42, 141);
        p.direction = 3;
        p.stride = 0;
    }
}

void Scene::tick(Point cursor) {
    clock = (clock + 1) % 180000;
    if (boost > 0) --boost;
    if (rest) return;
    for (auto& p : pets) {
        if (!p.enabled || p.held) continue;
        if (p.action < 0) {
            if (!paused) walk(p);
            continue;
        }
        int t = ++p.action;
        if (p.id == "kris") {
            if (t == 3) play("sword");
            if (t >= 20) p.action = -1;
        } else if (p.id == "susie") {
            if (t <= 45 && std::abs(cursor.x - p.feet.x) > 8) p.side = cursor.x < p.feet.x ? -1 : 1;
            if (t == 45) {
                bolts.emplace_back(p.feet + Point{3.0 * p.side, -29} * scale, cursor, scale, p.side);
                play("swing");
            }
            if (t >= 63 && (bolts.empty() || bolts.back().age >= bolts.back().arrival())) p.action = -1;
        } else {
            if (t >= 2 && t <= 14 && t != 8 && t % 2 == 0) play("voice");
            if (t == 28) play("cast");
            if (t == 44) play("heal");
            if (t >= 65) p.action = -1;
        }
    }
    for (auto& bolt : bolts)
        if (++bolt.age == bolt.arrival()) play("hit");
    bolts.erase(std::remove_if(bolts.begin(), bolts.end(), [](const Bolt& b) {
        return b.age >= b.arrival() + 18;
    }), bolts.end());
}

void Scene::pose(cairo_t* cr, const Pet& p) const {
    int t = p.action;
    std::string key = p.id + "_" + facing[p.direction];
    int cel = p.remaining > 0 ? p.stride / 5 % 4 : 0;
    bool flip = false;
    if (rest) {
        key = p.id + "_sit";
        cel = 0;
        flip = p.feet.x > fire.x;
        if (p.id == "susie") {
            double time = clock / 30., phase = std::fmod(time + 1.64, 4.35);
            cel = phase < .83 ? 0 : phase < 1.48 ? 1 : phase < 2.41 ? 2 : phase < 3.16 ? 1 : 0;
            if (std::fmod(time + 7, 12.8) < 1.14) key = "susie_glance";
        }
    } else if (t >= 0) {
        if (p.id == "kris") {
            key = t < 3 ? "kris_ready" : "kris_swing";
            cel = t < 3 ? 0 : std::min(6, (t - 3) / 2);
            flip = p.side < 0;
        } else if (p.id == "susie") {
            bool casting = t >= 35 && t < 63;
            key = casting ? "susie_cast" : "susie_ready";
            cel = casting ? (t - 35) / 2 : t / 5 % 4;
            flip = p.side < 0;
        } else {
            key = t < 28 ? "ralsei_blush" : t < 36 ? "ralsei_ready" : "ralsei_cast";
            cel = t < 28 ? 0 : t < 36 ? (t - 28) / 2 : std::min(10, (t - 36) / 2);
        }
    }
    draw(cr, key, cel, p.feet, scale, flip);
    if (rest || t < 0) return;
    if (p.id == "susie" && t < 35) {
        Point axe = p.feet + Point{19.0 * p.side, -46} * scale;
        for (int i = 0; i < 6 && t + 1 >= 3 * i; ++i) {
            int age = (t + 3 * i) % 18;
            Point spark = axe + polar(i * 2.4 + age * .035, (18 - age) * 1.12 * scale);
            draw(cr, "star", age / 3, spark, scale, false, .85);
        }
    }
    if (p.id == "ralsei" && t >= 44 && t < 64) {
        for (int i = 0; i < 10; ++i) {
            int age = t - 44 - i / 2;
            if (age < 0 || age > 15) continue;
            double x = (i % 2 == 0 ? 1 : -1) * (4 + i * 7 % 13 + age * .55);
            double y = -(2 + i * 13 % 29 + age * (3.5 + i % 3 * .4) - .1 * age * age);
            draw(cr, "sparkle", age / 4, p.feet + Point{x, y} * scale, scale * .6,
                 false, std::min(1., (16 - age) / 9.), i * 2.4 - std::max(0, age - 5) * .175);
        }
    }
}

void Scene::paint(cairo_t* cr) const {
    if (rest) drawFire(cr);
    std::array<const Pet*, 3> order{&pets[0], &pets[1], &pets[2]};
    std::sort(order.begin(), order.end(), [](const Pet* a, const Pet* b) {
        return a->feet.y < b->feet.y;
    });
    for (const Pet* p : order)
        if (p->enabled) pose(cr, *p);
    for (const auto& bolt : bolts) bolt.paint(cr);
}

void Scene::toggleRest() {
    auto first = std::find_if(pets.begin(), pets.end(), [](const Pet& p) { return p.enabled; });
    if (!rest && first == pets.end()) return;
    rest = !rest;
    stopSounds();
    bolts.clear();
    if (rest) {
        fire = first->feet + Point{0, 10 * scale};
        clock = boost = 0;
    }
    for (auto& p : pets) {
        p.action = -1;
        cancel(p);
        if (rest) p.before = p.feet;
        else p.feet = clamp(p.before);
    }
    if (rest) seat();
}

void Scene::seat() {
    // Clamp the seated formation together so dragging to a corner never stacks pets.
    int count = std::count_if(pets.begin(), pets.end(), [](const Pet& p) { return p.enabled; });
    int index = 0;
    double left = -55, right = 55, top = -50;
    for (int i : {0, 2, 1}) {
        auto& p = pets[i];
        if (!p.enabled) continue;
        double x = count == 1 ? (p.id == "ralsei" ? 0 : -33) : index == 0 ? -33 : index == count - 1 ? 33 : 0;
        double y = x == 0 ? -25 : -8;
        p.feet = {x, y};
        ++index;
        const auto& sprite = frame(p.id + "_sit");
        double half = std::max(sprite.x, sprite.width - sprite.x);
        left = std::min(left, x - half);
        right = std::max(right, x + half);
        top = std::min(top, y - std::max(sprite.y, i == 1 ? 43. : 41.));
    }
    fire = {limit(fire.x, -left * scale, width - right * scale),
            limit(fire.y, -top * scale, height - 26 * scale)};
    for (auto& p : pets)
        if (p.enabled) p.feet = fire + p.feet * scale;
}

void Scene::drawFire(cairo_t* cr) const {
    cairo_save(cr);
    cairo_translate(cr, std::round(fire.x), std::round(fire.y));
    cairo_scale(cr, scale, -scale);
    cairo_set_antialias(cr, CAIRO_ANTIALIAS_NONE);
    double t = clock / 3;
    double heat = .90 + .08 * std::sin(t * 1.8) + .06 * std::sin(t * .71) + boost / 90.;
    auto box = [cr](int x, int y, int w, int h, int rgb, double alpha = 1) {
        cairo_set_source_rgba(cr, (rgb >> 16) / 255., ((rgb >> 8) & 255) / 255., (rgb & 255) / 255., alpha);
        cairo_rectangle(cr, x, y, w, h);
        cairo_fill(cr);
    };
    auto glow = [cr, heat](double y, double radius, double alpha, double squash) {
        cairo_save(cr);
        cairo_translate(cr, 0, y);
        cairo_scale(cr, 1, squash);
        auto gradient = cairo_pattern_create_radial(0, 0, 0, 0, 0, radius);
        cairo_pattern_add_color_stop_rgba(gradient, 0, 1, .58, .12, alpha * heat);
        cairo_pattern_add_color_stop_rgba(gradient, .5, 1, .25, .04, alpha * heat * .38);
        cairo_pattern_add_color_stop_rgba(gradient, 1, 1, .23, .04, 0);
        cairo_set_source(cr, gradient);
        cairo_rectangle(cr, -radius, -radius, 2 * radius, 2 * radius);
        cairo_fill(cr);
        cairo_pattern_destroy(gradient);
        cairo_restore(cr);
    };
    for (const auto& p : pets) {
        if (!p.enabled) continue;
        int x = std::lround((p.feet.x - fire.x) / scale), y = std::lround((fire.y - p.feet.y) / scale);
        box(x - 12, y - 1, 24, 3, 0x1c1024, .25);
        box(x - 9, y - 2, 18, 1, 0x1c1024, .16);
    }
    box(-15, -3, 30, 5, 0x211329, .34);
    box(-11, -4, 22, 1, 0x211329, .22);
    glow(9, 55, .17, .46);
    glow(0, 46, .35, .42);
    glow(10, 32, .38, 1);
    auto stone = [&box](int x, int y, int w) {
        box(x, y, w, 3, 0x27192c);
        box(x + 1, y + 3, w - 2, 1, 0x27192c);
        box(x + 1, y + 1, w - 2, 2, 0x685060);
        box(x + 1, y + 2, w - 3, 1, 0xab7462);
        box(x + 2, y + 3, w - 4, 1, 0xf29553);
    };
    for (int x : {-12, -6, 0, 6}) stone(x, 3, 6);
    for (int x = -10; x <= 10; ++x) {
        int y = 2 + std::lround(x * .19);
        box(x, y - 2, 1, 6, 0x361727);
        box(x, y, 1, 3, 0x934328);
        box(x, y + 2, 1, 1, 0xff8940);
        box(x, 2 - y, 1, 5, 0x381623);
        box(x, 3 - y, 1, 3, 0x713120);
        box(x, 5 - y, 1, 1, 0xce5a25);
    }
    auto tongue = [t, &box](int x, int height, double width, double phase, int color) {
        for (int row = 0; row < height; ++row) {
            double u = double(row) / height;
            double drift = (1.8 * std::sin(phase + u * 5 - t * .84) + 1.2 * std::sin(phase + t * .43)) * u;
            int radius = std::lround(width * std::pow(1 - u, .83) * (.8 + .2 * std::sin(u * 7 + phase + t)));
            box(x + std::lround(drift) - radius, 3 + row, 2 * radius + 1, 1, color);
        }
    };
    int height = int(17 * heat + 2 * std::sin(t * .88));
    tongue(-5, 10 + int(3 * std::sin(t)), 4, 0, 0xe53d20);
    tongue(5, 12 + int(3 * std::cos(t * .65)), 4, 1, 0xf24718);
    tongue(0, height + 2, 7, 1.7, 0xff5716);
    tongue(-4, 10 + int(2 * std::sin(t)), 3, .3, 0xff9e16);
    tongue(4, 9 + int(2 * std::cos(t)), 3, 1, 0xffac24);
    tongue(0, height, 6, 1.7, 0xffa419);
    tongue(-1, int(10 * heat), 5, 1.2, 0xffec55);
    tongue(2, 6 + int(2 * std::sin(t)), 3, .4, 0xffec55);
    tongue(0, int(6 * heat), 3, 2, 0xfffed1);
    stone(-16, 0, 6);
    stone(-12, -3, 7);
    stone(-6, -5, 6);
    stone(0, -5, 7);
    stone(7, -3, 6);
    stone(11, 0, 5);
    for (int i = 0; i < 5; ++i) {
        double duration = 19 + i * 7 % 17;
        double progress = std::fmod(t + i * 7, duration) / duration;
        double y = 10 + progress * (19 + i * 13 % 17);
        double x = 5 * std::sin(i * 13) + std::sin(t * .32 + i) * 3 + progress * (i % 2 == 0 ? 8 : -8);
        box(int(x), int(y), 1, i % 3 == 0 ? 2 : 1, i % 2 == 0 ? 0xffde63 : 0xff8430,
            std::sin(pi * progress) * .95);
    }
    cairo_restore(cr);
}
