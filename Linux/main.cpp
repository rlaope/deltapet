#include "overlay.hpp"
#include "chooser.hpp"
#include "version.hpp"
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <glib-unix.h>

namespace {
Overlay view;
Scene scene;
Picker picker;
Pet* grip = nullptr;
Point cursor, start, origin;
bool moved=false, silent=false, behind=false, hidden=false;
std::string prefs;

void settings(bool save) {
    auto* file=g_key_file_new();
    if (!save && !g_key_file_load_from_file(file,prefs.c_str(),G_KEY_FILE_NONE,nullptr)) {
        g_key_file_unref(file);
        return;
    }
    auto flag=[&](const char* key, bool& value) {
        if(save) g_key_file_set_boolean(file,"party",key,value);
        else if(g_key_file_has_key(file,"party",key,nullptr))
            value=g_key_file_get_boolean(file,"party",key,nullptr);
    };
    flag("paused",scene.paused);
    flag("behind",behind);
    flag("silentFire",silent);
    for(auto& p:scene.pets) {
        const char* id=p.id.c_str();
        flag(id,p.enabled);
        Point at=scene.rest ? p.before : p.feet;
        if(save) {
            g_key_file_set_integer(file,id,"x",std::round(at.x));
            g_key_file_set_integer(file,id,"y",std::round(at.y));
        } else if(g_key_file_has_key(file,id,"x",nullptr)) {
            at.x=g_key_file_get_integer(file,id,"x",nullptr);
            at.y=g_key_file_get_integer(file,id,"y",nullptr);
            p.feet=p.home=scene.clamp(at);
        }
    }
    if(save) {
        auto dir=std::filesystem::path(prefs).parent_path();
        if(g_mkdir_with_parents(dir.c_str(),0700) || !g_key_file_save_to_file(file,prefs.c_str(),nullptr))
            g_warning("Unable to save DeltaPet preferences");
    }
    if(std::none_of(scene.pets.begin(),scene.pets.end(),[](auto& p){return p.enabled;}))
        scene.pets.front().enabled=true;
    g_key_file_unref(file);
}

void gather() {
    if(scene.rest) scene.toggleRest();
    int i=-1;
    for(auto& p:scene.pets) {
        scene.cancel(p);
        p.feet=p.home=scene.clamp({scene.width*.5+90*i++,scene.height-80.});
    }
}

cairo_rectangle_int_t body(const Pet& p) {
    auto& f=frame(p.id+(scene.rest?"_sit":"_down"));
    return {int(p.feet.x-f.x*scene.scale)-3,int(p.feet.y-f.y*scene.scale)-3,
            int(f.width*scene.scale)+6,int(f.height*scene.scale)+6};
}

void update() {
    // Never claim the entire desktop, even while a menu or a projectile is visible.
    auto* region=cairo_region_create();
    auto add=[&](cairo_rectangle_int_t r){cairo_region_union_rectangle(region,&r);};
    if(hidden) add({scene.width-54,scene.height-54,44,44});
    else {
        for(auto& p:scene.pets) if(p.enabled) add(body(p));
        if(picker.open) add({picker.x,picker.y,picker.width,picker.height});
    }
    gtk_widget_input_shape_combine_region(view.window,region);
    cairo_region_destroy(region);
    gtk_widget_queue_draw(view.window);
}

void changed() {
    setFire(scene.rest && !silent && !hidden);
    update();
    settings(true);
}

void paint(cairo_t* cr) {
    cairo_set_operator(cr,CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr,0,0,0,0);
    cairo_paint(cr);
    cairo_set_operator(cr,CAIRO_OPERATOR_OVER);
    if(hidden) draw(cr,"soul",0,{scene.width-32.,scene.height-32.},2);
    else {
        scene.paint(cr);
        if(picker.open) picker.paint(cr,scene,cursor,silent,behind);
    }
}

gboolean render(GtkWidget* w,cairo_t* cr,gpointer) {
    if(!view.nativeLayer && !gdk_screen_is_composited(gtk_widget_get_screen(w))) {
        // A legacy X11 server without a compositor needs an explicit bounding shape.
        auto* image=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,scene.width,scene.height);
        auto* buffer=cairo_create(image);
        paint(buffer);
        cairo_destroy(buffer);
        auto* shape=gdk_cairo_region_create_from_surface(image);
        gtk_widget_shape_combine_region(w,shape);
        cairo_region_destroy(shape);
        cairo_set_source_surface(cr,image,0,0);
        cairo_paint(cr);
        cairo_surface_destroy(image);
    } else paint(cr);
    return TRUE;
}

void releaseGrip() {
    if(grip) grip->held=false;
    grip=nullptr;
}

bool command(std::string action) {
    releaseGrip();
    picker.open=false;
    if(action=="--quit") {
        g_application_quit(g_application_get_default());
        return true;
    }
    if(action=="--toggle") {
        hidden=!hidden;
        if(hidden) stopSounds();
    }
    else if(action=="--layer") {
        behind=!behind;
        view.stack(behind);
    } else {
        hidden=false;
        if(action=="--campfire") scene.toggleRest();
        else if(action=="--gather") gather();
        else if(action=="--pause") scene.paused=!scene.paused;
        else if(action=="--all") {
            for(auto& p:scene.pets) p.enabled=true;
            if(scene.rest) scene.seat();
        } else if(action!="--show") return false;
    }
    changed();
    return true;
}

using Status=Picker::Status;
GSubprocess* request=nullptr;

void notice(Status status) {
    static guint timer=0;
    if(timer) { g_source_remove(timer); timer=0; }
    picker.status=status;
    if(status==Status::Failed || status==Status::Current || status==Status::BrowserError)
        timer=g_timeout_add(3500,[](gpointer)->gboolean {
            timer=0;
            picker.status=Status::Idle;
            gtk_widget_queue_draw(view.window);
            return G_SOURCE_REMOVE;
        },nullptr);
    gtk_widget_queue_draw(view.window);
}

void checkRelease() {
    if(request) return;
    // No shell, curl configuration or server-provided URL. A check is always user initiated.
    request=g_subprocess_new(GSubprocessFlags(G_SUBPROCESS_FLAGS_STDOUT_PIPE |
                             G_SUBPROCESS_FLAGS_STDERR_SILENCE),nullptr,
                             "curl","-q","-fsS","--connect-timeout","3","--max-time","7",
                             "--max-filesize","64","--header","Cache-Control: no-cache",
                             "https://rlaope.github.io/deltapet/version.txt",nullptr);
    if(!request) { notice(Status::Failed); return; }
    notice(Status::Checking);
    g_subprocess_communicate_async(request,nullptr,nullptr,[](GObject* child,GAsyncResult* res,gpointer) {
        GBytes* bytes=nullptr;
        auto* process=G_SUBPROCESS(child);
        Status result=Status::Failed;
        if(g_subprocess_communicate_finish(process,res,&bytes,nullptr,nullptr) &&
           g_subprocess_get_successful(process) && bytes && g_bytes_get_size(bytes)>0) {
            const char* data=static_cast<const char*>(g_bytes_get_data(bytes,nullptr));
            auto latest=parseVersion({data,g_bytes_get_size(bytes)});
            auto current=parseVersion(DELTAPET_VERSION);
            if(latest && current) result=*latest>*current ? Status::Newer : Status::Current;
        }
        if(bytes) g_bytes_unref(bytes);
        g_clear_object(&request);
        notice(result);
    },nullptr);
}

gboolean tooltip(GtkWidget*,gint x,gint y,gboolean keyboard,GtkTooltip* tip,gpointer) {
    if(keyboard) return FALSE;
    int item=picker.hit({double(x),double(y)});
    if(item!=Picker::Check && item!=Picker::Quit) return FALSE;
    gtk_tooltip_set_text(tip,item==Picker::Check ? "Check for updates" : "Quit DeltaPet");
    GdkRectangle area{picker.x+(item==Picker::Check ? 223 : 259),picker.y+121,36,36};
    gtk_tooltip_set_tip_area(tip,&area);
    return TRUE;
}

void choose(int item) {
    if(item==Picker::Check) { checkRelease(); return; }
    if(item==Picker::Notice) {
        if(picker.status==Status::Checking) return;
        if(picker.status==Status::Newer &&
           !gtk_show_uri_on_window(GTK_WINDOW(view.window),"https://rlaope.github.io/deltapet/",
                                   GDK_CURRENT_TIME,nullptr)) {
            notice(Status::BrowserError);
            return;
        }
        notice(Status::Idle);
        return;
    }
    picker.open=false;
    if(item<0) { update(); return; }
    if(item<6) {
        auto& pet=scene.pets[item%3];
        if(item<3) {
            for(auto& p:scene.pets) p.enabled=(&p==&pet);
        } else {
            int count=std::count_if(scene.pets.begin(),scene.pets.end(),[](auto& p){return p.enabled;});
            if(!pet.enabled || count>1) pet.enabled=!pet.enabled;
            picker.open=true;
        }
        for(auto& p:scene.pets) if(!p.enabled) scene.cancel(p);
        if(scene.rest) scene.seat();
    } else if(item==6) scene.toggleRest();
    else if(item==7) { silent=!silent; picker.open=true; }
    else if(item==8) scene.paused=!scene.paused;
    else if(item==9) { command("--layer"); return; }
    else if(item==10) { command("--toggle"); return; }
    else if(item==Picker::Quit) { command("--quit"); return; }
    play("select");
    changed();
}

gboolean press(GtkWidget*,GdkEventButton* e,gpointer) {
    if(e->type!=GDK_BUTTON_PRESS) return TRUE;
    cursor={e->x,e->y};
    if(hidden) { command("--show"); return TRUE; }
    if(picker.open) { choose(e->button==1 ? picker.hit(cursor) : -1); return TRUE; }
    if(grip) return TRUE;
    for(auto& p:scene.pets) {
        auto r=body(p);
        if(!p.enabled || cursor.x<r.x || cursor.x>=r.x+r.width ||
           cursor.y<r.y || cursor.y>=r.y+r.height) continue;
        if(e->button==3) {
            stopSounds();
            picker.show(scene,p.feet);
            update();
        } else if(e->button==1) {
            start=cursor;
            origin=scene.rest?scene.fire:p.feet;
            grip=&p;
            moved=false;
            p.held=true;
        }
        break;
    }
    return TRUE;
}

void drag(Point at) {
    cursor=at;
    if(!grip) return;
    Point delta=at-start;
    if(!moved && std::hypot(delta.x,delta.y)<5) return;
    if(!moved) scene.cancel(*grip);
    moved=true;
    if(scene.rest) {
        scene.fire=origin+delta;
        scene.seat();
    } else grip->feet=grip->home=scene.clamp(origin+delta);
    update();
}

gboolean release(GtkWidget*,GdkEventButton* e,gpointer) {
    if(grip && e->button==1) {
        drag({e->x,e->y});
        if(!moved) scene.attack(*grip);
        releaseGrip();
        if(moved) settings(true);
    }
    return TRUE;
}

gboolean motion(GtkWidget*,GdkEventMotion* e,gpointer) {
    drag({e->x,e->y});
    if(picker.open) gtk_widget_queue_draw(view.window);
    return TRUE;
}

gboolean advance(gpointer) {
    if(hidden || picker.open) return G_SOURCE_CONTINUE;
    if(!view.nativeLayer && scene.pets[1].action>=0) {
        auto* window=gtk_widget_get_window(view.window);
        auto* seat=gdk_display_get_default_seat(gdk_window_get_display(window));
        int x=0,y=0;
        gdk_window_get_device_position(window,gdk_seat_get_pointer(seat),&x,&y,nullptr);
        cursor={double(x),double(y)};
    }
    if(scene.paused && !scene.rest && scene.bolts.empty() &&
       std::none_of(scene.pets.begin(),scene.pets.end(),[](auto& p){return p.action>=0;}))
        return G_SOURCE_CONTINUE;
    scene.tick(cursor);
    update();
    return G_SOURCE_CONTINUE;
}

void resized(GtkWidget* w,GdkRectangle* size,gpointer) {
    // GTK can allocate 200x200 before layer-shell receives the monitor geometry.
    if(!gtk_widget_get_mapped(w) || size->width<2 || size->height<2) return;
    if(scene.width==size->width && scene.height==size->height) return;
    scene.width=size->width;
    scene.height=size->height;
    for(auto& p:scene.pets) {
        p.home=scene.clamp(p.home);
        p.feet=scene.clamp(p.feet);
    }
    if(scene.rest) scene.seat();
    picker.open=false;
    update();
}

void startApp(GtkApplication* app) {
    auto root=std::filesystem::canonical("/proc/self/exe").parent_path();
    loadAssets((root/"Resources").string());
    prefs=std::string(g_get_user_config_dir())+"/deltapet/party.ini";
    auto* display=gdk_display_get_default();
    auto* monitor=gdk_display_get_primary_monitor(display);
    if(!monitor) monitor=gdk_display_get_monitor(display,0);
    GdkRectangle bounds{};
    gdk_monitor_get_geometry(monitor,&bounds);
    scene.width=bounds.width;
    scene.height=bounds.height;
    gather();
    settings(false);
    if(!view.open(app,monitor,bounds))
        throw std::runtime_error("This desktop needs XWayland. Run GDK_BACKEND=x11 ./deltapet");
    auto* w=view.window;
    gtk_window_set_icon_from_file(GTK_WINDOW(w),(root/"icon.png").c_str(),nullptr);
    gtk_widget_add_events(w,GDK_BUTTON_PRESS_MASK|GDK_BUTTON_RELEASE_MASK|GDK_POINTER_MOTION_MASK);
    gtk_widget_set_has_tooltip(w,true);
    g_signal_connect(w,"query-tooltip",G_CALLBACK(tooltip),nullptr);
    g_signal_connect(w,"draw",G_CALLBACK(render),nullptr);
    g_signal_connect(w,"button-press-event",G_CALLBACK(press),nullptr);
    g_signal_connect(w,"button-release-event",G_CALLBACK(release),nullptr);
    g_signal_connect(w,"motion-notify-event",G_CALLBACK(motion),nullptr);
    g_signal_connect(w,"size-allocate",G_CALLBACK(resized),nullptr);
    view.stack(behind);
    gtk_widget_realize(w);
    update();
    gtk_widget_show(w);
    g_timeout_add(33,advance,nullptr);
    g_unix_signal_add(SIGTERM,[](gpointer)->gboolean{ command("--quit"); return G_SOURCE_REMOVE; },nullptr);
}

int dispatch(GtkApplication* app,GApplicationCommandLine* line,gpointer) {
    int n=0;
    auto** args=g_application_command_line_get_arguments(line,&n);
    std::string action=n>1 ? args[1] : "--show";
    g_strfreev(args);
    try {
        if(!view.window && action=="--quit") return 0;
        if(!view.window) startApp(app);
        if(!command(action)) {
            g_application_command_line_printerr(line,"Unknown DeltaPet command\n");
            if(!g_application_command_line_get_is_remote(line)) g_application_quit(G_APPLICATION(app));
            return 2;
        }
    } catch(const std::exception& e) {
        g_application_command_line_printerr(line,"DeltaPet: %s\n",e.what());
        g_application_quit(G_APPLICATION(app));
        return 1;
    }
    return 0;
}
}

int main(int argc,char** argv) {
    view.selectBackend();
    auto* app=gtk_application_new("io.github.rlaope.DeltaPet",G_APPLICATION_HANDLES_COMMAND_LINE);
    g_signal_connect(app,"command-line",G_CALLBACK(dispatch),nullptr);
    int status=g_application_run(G_APPLICATION(app),argc,argv);
    if(request) {
        g_subprocess_force_exit(request);
        g_clear_object(&request);
    }
    shutdownAudio();
    g_object_unref(app);
    return status;
}
