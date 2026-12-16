#pragma once

#include <cairo.h>
#include <string>

struct Point {
    double x = 0, y = 0;
    Point operator+(Point v) const { return {x + v.x, y + v.y}; }
    Point operator-(Point v) const { return {x - v.x, y - v.y}; }
    Point operator*(double factor) const { return {x * factor, y * factor}; }
};

struct Frame {
    cairo_surface_t* image;
    double x, y;
    int width, height;
};

void loadAssets(const std::string& directory);
const Frame& frame(const std::string& key, int index = 0);
void draw(cairo_t* context, const std::string& key, int index, Point feet, double scale,
          bool flip = false, double alpha = 1, double angle = 0, double stretch = 1);
void play(const std::string& name);
void stopSounds();
void setFire(bool playing);
void shutdownAudio();
