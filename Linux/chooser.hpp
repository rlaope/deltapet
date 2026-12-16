#pragma once
#include "scene.hpp"
#include <algorithm>
#include <cmath>

struct Picker {
    int x=0, y=0;
    bool open=false;
    static constexpr int width=300, height=202;
    void show(const Scene& scene, Point at) {
        x = std::clamp(int(at.x + 60), 0, std::max(0, scene.width-width));
        if (x < at.x+30 && at.x > width+60) x = int(at.x)-width-60;
        y = std::clamp(int(at.y - height), 0, std::max(0, scene.height-height));
        open=true;
        play("open");
    }
    int hit(Point p) const {
        int px = std::floor(p.x-x), py = std::floor(p.y-y);
        if (!open || px<0 || py<0 || px>=width || py>=height) return -1;
        if (py < 116) return px/100 + (py<84 ? 0 : 3);
        if (py < 161) return 6 + px/150;
        return 8 + px/75;
    }
    void paint(cairo_t* cr, const Scene& scene, Point pointer, bool silent, bool behind) const {
        cairo_save(cr);
        cairo_translate(cr,x,y);
        int hover=hit(pointer);
        auto color=[&](int rgb) {
            cairo_set_source_rgb(cr, (rgb>>16)/255., ((rgb>>8)&255)/255., (rgb&255)/255.);
        };
        auto rect=[&](int x,int y,int w,int h,int rgb) {
            color(rgb);
            cairo_rectangle(cr,x,y,w,h);
            cairo_fill(cr);
        };
        int white=0xffffff, yellow=0xffff00;
        rect(0,0,width,height,white);
        rect(3,3,width-6,height-6,0);
        for(int i=0;i<3;i++) {
            const Pet& p=scene.pets[i];
            double mid=50+i*100;
            if(hover==i) rect(mid-43,8,86,75,0x383340);
            draw(cr,p.id+"_face",0,{mid,37},2);
            draw(cr,p.id+"_name",0,{mid,73},2);
            rect(mid-10,89,20,20,hover==i+3 ? yellow:white);
            rect(mid-8,91,16,16,0);
            if(p.enabled) draw(cr,"soul",0,{mid,99},.875);
        }
        rect(3,116,294,2,white);
        if(hover==6 || scene.rest) rect(5,120,144,39,0x42241a);
        if(hover==7) rect(151,120,144,39,0x383340);
        rect(62,150,27,4,0xa55423);
        rect(65,136,21,14,0xff4800);
        rect(71,126,7,13,0xff4800);
        rect(69,139,13,11,0xffaa00);
        rect(73,144,6,6,0xffffcc);
        rect(210,135,7,10,white);
        rect(217,131,4,18,white);
        rect(221,128,4,24,white);
        if(silent) {
            for(int i=0;i<11;i++) {
                rect(229+i,134+i,3,3,0xff3333);
                rect(229+i,144-i,3,3,0xff3333);
            }
        } else {
            rect(229,134,3,12,white);
            rect(235,129,3,22,white);
        }
        rect(3,161,294,2,white);
        cairo_select_font_face(cr,"monospace",CAIRO_FONT_SLANT_NORMAL,CAIRO_FONT_WEIGHT_BOLD);
        cairo_set_font_size(cr,14);
        const char* labels[]={scene.paused?"Walk":"Pause",behind?"Above":"Below","Hide","Quit"};
        for(int i=0;i<4;i++) {
            color(hover==8+i ? yellow:white);
            cairo_text_extents_t e{};
            cairo_text_extents(cr,labels[i],&e);
            cairo_move_to(cr, std::round(i*75+37.5-e.x_advance/2),186);
            cairo_show_text(cr,labels[i]);
        }
        cairo_restore(cr);
    }
};
