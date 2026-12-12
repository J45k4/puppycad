import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn face_outline(img) {
    // Locate the top and bottom of the supporting face, excluding full-width axes.
    let top=640;let bottom=0;let left=960;let right=0;let y=96;
    while y<620 {
        let n=0;let x=0;let lo=960;let hi=0;
        while x<960 {
            let c=tc_pixel(img,x,y);
            if c==0x76aa90 {
                if x<lo {lo=x;}hi=x;n=n+1;
            }
            x=x+1;
        }
        if n>50 && n<860 {
            if top==640 {top=y;left=lo;right=hi;}
            bottom=y;
        }
        y=y+1;
    }
    ft_require(bottom>top,"visible supporting face outline");
    return cg_v(left,(left+right)/2,(top+bottom)/2);
}

fn check_extrude_icon() {
    let img=ui_frame("extrude-icon-toolbar.png");
    let bright=0;let shaded=0;let y=47;
    while y<63 {
        let x=531;
        while x<547 {
            let r=tc_pixel(img,x,y)>>16;
            if r>200 {bright=bright+1;}else if r>110 {shaded=shaded+1;}
            x=x+1;
        }
        y=y+1;
    }
    ft_gt(bright,50,"bright extrusion icon");ft_ge(shaded,16,"shaded icon faces");
    image_free(img);return 0;
}

fn wake_face_midpoints() {
    let frame=ui_frame("face-sketch-outline.png");
    let outline=face_outline(frame);
    let left=load64(outline);let mx=load64(outline+8);let my=load64(outline+16);
    let top=96;
    while top<my && !ui_filled(frame,mx-10,top) {top=top+1;}
    image_free(frame);
    ui_pointer(mx,top);ui_sync(200);
    ui_highlight("face-sketch-midpoint-hover.png",0xffd60a,40);
    ui_pointer(mx,top+150);ui_sync(200);
    let vertical=ui_frame("face-sketch-infer-line.png");let ink=ui_ink(vertical,0xffd60a);
    ft_gt(load64(ink+32),100,"vertical inference line");
    ft_gt(load64(ink+24)-load64(ink+8),120,"inference line length");image_free(vertical);
    ui_pointer(left,my);ui_sync(200);ui_pointer(mx,my);ui_sync(200);
    let dual=ui_frame("face-sketch-infer-center.png");ink=ui_ink(dual,0xffd60a);
    ft_gt(load64(ink+32),200,"dual inference lines");
    ft_gt(load64(ink+16)-load64(ink),150,"horizontal extent");
    ft_gt(load64(ink+24)-load64(ink+8),120,"vertical extent");
    ft_gt(tc_count_pixels(dual,mx-7,my-7,mx+8,my+8,0xffd60a,0),45,"intersection of inference lines");
    image_free(dual);return 0;
}

fn pick_profile(x,y,name) {
    ui_click(x,y);ui_verify("Profile ");ui_shot(name);
    let profile=load8(tc_after(ui_title(),"Profile "))-48;
    ft_require(profile>=1 && profile<=3,"valid profile index");return 1<<profile;
}

fn sketch_centroid(name) {
    let frame=ui_frame(name);let ink=ui_ink(frame,0);image_free(frame);return ink+40;
}

fn test_face_midpoint_inference_and_overlapping_profiles() {
    let path=tc_path("inference.pcad");// Offset the face center from the origin. A direct origin snap takes
    // precedence over the intersection of two midpoint guides.
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    let rect=tc_find(ui_item_nodes(doc,0),"type","sketchCornerRectangle");
    tc_set(rect,"p0/x",j_number(-72));tc_set(rect,"p1/x",j_number(88));
    tc_write(path,j_encode(doc));
    ui_open(path,"selects a dimension",0);
    ui_click(480,290);
    ui_verify("Selected Block   |   Face");
    ui_click(251,55);
    ui_verify("Click two rectangle corners");
    ui_key("Control_L+z");
    ui_verify("Block");
    ui_click(480,290);
    ui_verify("Selected Block   |   Face");
    ui_key("Shift_L+s");
    ui_verify("Click two rectangle corners");
    ui_pointer(100,150);
    ui_sync(200);
    wake_face_midpoints();check_extrude_icon();
    ui_key("c");
    ui_click(440,290);
    ui_click(495,290);
    ui_verify("Sketch edited");
    ui_key("e");
    ui_verify("Extruded");
    ui_key("F12");
    ui_verify("Sketch 2");
    ui_key("r");
    ui_click(470,310);
    ui_clicks(550,400,3,1);
    ui_verify("Drawing cancelled");
    ui_click(470,310);
    ui_click(580,440);
    ui_verify("Sketch edited");
    ui_highlight("sketch-cuts-highlighted.png",0xffb045,60);
    ui_key("p");
    ui_verify("Profile 2");
    ui_key("p");
    ui_verify("Profile 3");
    ui_key("p");
    ui_verify("Profile 1");
    ui_key("r");
    ui_verify("Click two rectangle corners");
    ui_click(470,310);
    ui_verify("Click the opposite corner");
    ui_key("Escape");
    ui_verify("Click a sketch region to select");
    ui_click(291,55);
    ui_verify("Click two rectangle corners");
    ui_key("Escape");
    ui_verify("Click a sketch region to select");
    ui_pointer(291,55);
    ui_sync(200);
    ui_tooltip("sketch-icon-tooltip.png",210,380);
    ui_key("c");
    ui_verify("Click the centre");
    ui_click(211,55);
    ui_verify("Click a sketch region to select");
    ui_pointer(100,150);
    ui_sync(150);
    ui_shot("sketch-select-toolbar.png");
    let before=sketch_centroid("sketch-before-pan.png");
    ui_drag(2,480,340,600,420);
    let after=sketch_centroid("sketch-after-pan.png");
    let dx=load64(after)-load64(before);let dy=load64(after+8)-load64(before+8);
    ft_ok(dx>95000 && dx<145000 && dy>55000 && dy<105000,"sketch follows pan");
    ui_drag(2,600,420,480,340);
    ui_click(415,285);
    ui_verify("Profile unselected");
    let cleared=ui_frame("sketch-cut-unselected.png");
    ft_eq(ui_view_color(cleared,0xffb045),0,"profile highlight cleared");image_free(cleared);
    let picked=pick_profile(415,285,"sketch-cut-circle.png");
    picked=picked|pick_profile(482,322,"sketch-cut-lens.png");
    picked=picked|pick_profile(545,405,"sketch-cut-rect.png");
    ft_eq(picked,14,"picked all three distinct profiles");
    ui_clicks(545,405,3,1);
    ui_verify("Extrude profile ");
    ui_shot("sketch-cut-context-menu.png");
    ui_key("Return");
    ui_verify("Extrusion preview");
    ui_shot("sketch-cut-extrude-preview.png");
    ui_key("p");
    ui_verify("Extrusion preview");
    ui_shot("sketch-cut-extrude-preview-next.png");
    if ft_p_has(ui_title(),"already has an extrusion") {
        ui_key("p");
        ui_verify("Extrusion preview");
    }
    ui_key("Return");
    ui_verify("Extruded");
    let solid=ui_frame("sketch-cut-extruded-part.png");
    ft_eq(tc_count_pixels(solid,180,82,780,118,0xffa600,0),0,"no orange sketch overlay after extrusion");
    image_free(solid);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}
