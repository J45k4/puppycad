import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

// llvmpipe versions differ in which samples a one-pixel outline covers.
// Measure coverage in fourths of a pixel using the actual underlying fill.
// Count full ink and three of four samples, excluding lightly tinted faces.
fn outline_samples(img,ink,fill) {
    let blend=0;let shift=0;
    while shift<24 {
        let channel=(3*((ink>>shift)&255)+((fill>>shift)&255)+2)/4;
        blend=blend|(channel<<shift);
        shift=shift+8;
    }
    let full=ui_view_color(img,ink);
    ft_gt(full,0,"outline includes the exact highlight color");
    let partial=tc_count_pixels(img,0,76,image_width(img),image_height(img),blend,1);
    return 4*full+3*partial;
}

fn test_orbit_through_pole_and_reset() {
    let path=tc_path("free-orbit.pcad");ui_copy(tc_fixture("sensor-unit.pcad"),path);
    ui_open(path,"PCAD design opened",0);
    ui_key("1");
    ui_verify("Front view");
    ui_pointer(100,150);ui_sync(120);
    let front=ui_frame("free-orbit-front.png");
    ui_drag(3,480,100,480,580);
    let pole=ui_frame("free-orbit-past-pole.png");
    ui_drag(3,480,200,480,360);
    ft_ok(!tc_region_equal(front,pole,0,76,960,640),"orbit passed the pole");
    ui_check_view(pole,"free-orbit-upside-down.png",0);image_free(pole);
    ui_key("1");
    ui_verify("Front view");
    ui_pointer(100,150);ui_sync(120);
    ui_check_view(front,"free-orbit-front-reset.png",1);image_free(front);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_orthographic_hover_face_vertex_and_crease_edge() {
    let flange_path=tc_path("flanged-box.pcad");
    ui_copy(ui_fixture("flanged-box.pcad"),flange_path);
    ui_open(flange_path,"PCAD design opened",0);
    ui_key("0");
    ui_verify("Isometric view");
    ui_pointer(100,150);
    ui_sync(200);
    let before=ui_frame("face-sel-unselected.png");
    ui_pointer(410,270);
    ui_sync(200);
    let hover=ui_frame("face-hover-ortho.png");
    ft_gt(outline_samples(hover,0xffb833,tc_pixel(hover,410,270)),150*4,"hovered face rim");
    image_free(hover);
    ui_pointer(362,294);
    ui_sync(200);
    ui_highlight("vertex-hover-ortho.png",0xffa600,20);
    ui_pointer(100,150);
    ui_sync(200);
    ui_check_view(before,"hover-ortho-cleared.png",1);
    ui_click(410,270);
    ui_verify("Selected Flanged housing   |   Face");
    let rim=ui_frame("face-sel-top-rim.png");
    ft_gt(outline_samples(rim,0xffa600,tc_pixel(rim,410,270)),150*4,"selected face rim");
    let blue=0;let y=76;
    while y<640 {
        let x=0;
        while x<960 {
            let c=tc_pixel(rim,x,y);
            if (c&255)>(c>>16)+20 {blue=blue+1;}
            x=x+1;
        }
        y=y+1;
    }
    image_free(rim);ft_gt(blue,3000,"housing stays blue");
    ui_click(362,312);
    ui_verify("Selected Flanged housing   |   Edge");
    ft_lt(ui_highlight("edge-sel-vertical.png",0xffa600,40),1500,"only one crease highlighted");
    ui_click(100,150);
    ui_check_view(before,"face-sel-cleared.png",1);image_free(before);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn cylinder_outline(img,color) {
    // At this zoom most of the one-pixel circular outline is antialiased.
    // Require solid ink in the intended color and count its blended rim.
    ft_gt(outline_samples(img,color,tc_pixel(img,480,275)),15*4,"rim over the cylinder cap");
    let n=0;let y=220;
    while y<400 {
        let x=404;
        while x<549 {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if r>=135 && r>g+5 && g>b+20 {n=n+1;}
            x=x+1;
        }
        y=y+1;
    }
    ft_gt(n,80,"continuous cylinder outline");
    return 0;
}

fn test_cylinder_hover_selection_and_continuous_rim() {
    let peg_path=tc_path("pegged-plate.pcad");
    ui_copy(ui_fixture("pegged-plate.pcad"),peg_path);
    ui_open(peg_path,"PCAD design opened",0);
    ui_key("0");
    ui_verify("Isometric view");
    ui_pointer(100,150);
    ui_sync(200);
    ui_pointer(470,320);
    ui_sync(200);
    let hover=ui_frame("cyl-surface-hover-a.png");
    ui_pointer(490,320);
    ui_sync(200);
    ui_check_view(hover,"cyl-surface-hover-b.png",1);
    cylinder_outline(hover,0xffb833);
    ft_eq(ui_view_color(hover,0xffa600),0,"no tessellation vertex badge");image_free(hover);
    ui_click(480,320);
    ui_verify("Selected Pegged plate   |   Face");
    let selected=ui_frame("cyl-surface-selected.png");cylinder_outline(selected,0xffa600);image_free(selected);
    ui_click(100,150);
    let clean=ui_frame("cyl-rim-clean.png");let bg=tc_pixel(clean,100,176);
    let top=620;let left=840;let right=0;let y=116;
    while y<=top+2 && y<620 {
        let x=100;
        while x<840 {
            if tc_pixel(clean,x,y)!=bg {
                if top==620 {top=y;}
                if x<left {left=x;}if x>right {right=x;}
            }
            x=x+1;
        }
        y=y+1;
    }
    image_free(clean);ft_require(top<620 && left<right,"found top of peg");
    let x=(left+right)/2;y=top+1;ui_pointer(x,y);ui_sync(200);
    ui_highlight("cyl-rim-hover.png",0xffb833,80);
    ui_click(x,y);
    ui_verify("Selected Pegged plate   |   Edge (43.86 mm)");
    ui_highlight("cyl-rim-selected.png",0xffa600,80);
    ui_key("Escape");
    ui_closed();
    return 0;
}
