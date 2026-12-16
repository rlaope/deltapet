#pragma once
#include "platform.hpp"
#include <array>
#include <vector>

struct Pet {
    std::string id;
    Point feet, home, before;
    bool enabled = true, held = false;
    int action = -1, wait = 50, side = 1, stride = 0;
    double remaining = 0;
    int direction = 3;
    explicit Pet(const char* name) : id(name) {}
};

struct Bolt {
    struct Sample { Point point; double angle; };
    std::vector<Sample> path;
    double scale;
    int age = 0;
    int arrival() const { return static_cast<int>(path.size()) - 1; }
    Bolt(Point start, Point target, double size, int side);
    void paint(cairo_t* cr) const;
};

struct Scene {
    int width = 1280, height = 720;
    double scale = 2;
    bool rest = false, paused = false;
    Point fire;
    std::array<Pet, 3> pets{Pet("kris"), Pet("susie"), Pet("ralsei")};
    std::vector<Bolt> bolts;

    void tick(Point cursor);
    void paint(cairo_t* cr) const;
    Point clamp(Point p) const;
    void attack(Pet& pet);
    void cancel(Pet& pet);
    void toggleRest();
    void seat();

private:
    int clock = 0, boost = 0;
    void walk(Pet& pet);
    void pose(cairo_t* cr, const Pet& pet) const;
    void drawFire(cairo_t* cr) const;
};
