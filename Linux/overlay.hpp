#pragma once
#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <gdk/gdkwayland.h>
#include <dlfcn.h>
#include <string>

// Only load the optional Wayland provider on desktops that can use it.
class Overlay {
    void* lib = nullptr;
    template<typename T> T symbol(const char* name) {
        return reinterpret_cast<T>(dlsym(lib, name));
    }
    decltype(&gtk_layer_set_layer) changeLayer = nullptr;
public:
    GtkWidget* window = nullptr;
    bool nativeLayer = false;

    void selectBackend() {
        if (!g_getenv("WAYLAND_DISPLAY")) return;
        const char* desktop = g_getenv("XDG_CURRENT_DESKTOP");
        if (!desktop || std::string(desktop).find("GNOME") == std::string::npos)
            lib = dlopen("libgtk-layer-shell.so.0", RTLD_NOW | RTLD_LOCAL);
        if (!g_getenv("GDK_BACKEND"))
            g_setenv("GDK_BACKEND", lib ? "wayland,x11" : "x11,wayland", false);
    }

    bool open(GtkApplication* app, GdkMonitor* monitor, const GdkRectangle& bounds) {
        auto* display = gdk_display_get_default();
        nativeLayer = GDK_IS_WAYLAND_DISPLAY(display);
        if (nativeLayer) {
            if (!lib) return false;
            auto supported = symbol<decltype(&gtk_layer_is_supported)>("gtk_layer_is_supported");
            if (!supported || !supported()) return false;
        }
        window = gtk_application_window_new(app);
        auto w = GTK_WINDOW(window);
        gtk_window_set_title(w, "DeltaPet");
        gtk_window_set_decorated(w, false);
        gtk_window_set_accept_focus(w, false);
        gtk_window_set_skip_taskbar_hint(w, true);
        gtk_window_set_skip_pager_hint(w, true);
        gtk_widget_set_app_paintable(window, true);
        auto visual = gdk_screen_get_rgba_visual(gtk_widget_get_screen(window));
        if (visual) gtk_widget_set_visual(window, visual);
        if (nativeLayer) {
            auto init = symbol<decltype(&gtk_layer_init_for_window)>("gtk_layer_init_for_window");
            auto anchor = symbol<decltype(&gtk_layer_set_anchor)>("gtk_layer_set_anchor");
            auto zone = symbol<decltype(&gtk_layer_set_exclusive_zone)>("gtk_layer_set_exclusive_zone");
            auto screen = symbol<decltype(&gtk_layer_set_monitor)>("gtk_layer_set_monitor");
            changeLayer = symbol<decltype(&gtk_layer_set_layer)>("gtk_layer_set_layer");
            if (!init || !anchor || !zone || !screen || !changeLayer) return false;
            init(w);
            screen(w, monitor);
            for (auto e : {GTK_LAYER_SHELL_EDGE_TOP, GTK_LAYER_SHELL_EDGE_BOTTOM,
                           GTK_LAYER_SHELL_EDGE_LEFT, GTK_LAYER_SHELL_EDGE_RIGHT})
                anchor(w, e, true);
            zone(w, -1);
        } else {
            gtk_window_set_type_hint(w, GDK_WINDOW_TYPE_HINT_UTILITY);
            gtk_window_stick(w);
            gtk_window_move(w, bounds.x, bounds.y);
            gtk_window_set_default_size(w, bounds.width, bounds.height);
        }
        return true;
    }

    void stack(bool behind) {
        auto w = GTK_WINDOW(window);
        if (nativeLayer)
            changeLayer(w, behind ? GTK_LAYER_SHELL_LAYER_BOTTOM : GTK_LAYER_SHELL_LAYER_TOP);
        else {
            gtk_window_set_keep_above(w, !behind);
            gtk_window_set_keep_below(w, behind);
        }
    }
};
