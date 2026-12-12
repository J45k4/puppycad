import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn solid_pixel(c) {
    let green=(c>>8)&255;
    return green>(c>>16)+15 && green>(c&255)+5 && green<200;
}

fn context_solid(img) {
    let count=0;let y=79;
    while y<image_height(img)-2 {
        let x=257;
        while x<image_width(img)-2 {
            // Thin antialiased sketch strokes can share the color of a face.
            if solid_pixel(tc_pixel(img,x,y)) && solid_pixel(tc_pixel(img,x-2,y))
                && solid_pixel(tc_pixel(img,x+2,y)) && solid_pixel(tc_pixel(img,x,y-2))
                && solid_pixel(tc_pixel(img,x,y+2)) {count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    return count;
}

fn context_row(img,index,dim) {
    let y0=152+index*26;let y=y0;let peak=0;
    while y<y0+18 {
        let x=38;
        while x<180 {
            let c=tc_pixel(img,x,y);let i=0;
            while i<3 {if (c&255)>peak {peak=c&255;}c=c>>8;i=i+1;}
            x=x+1;
        }
        y=y+1;
    }
    if dim {ft_lt(peak,150,"later feature dimmed");}
    else {ft_gt(peak,190,"feature visible in edit context");}
    return 0;
}

fn context_frame(name,solid,sky) {
    let img=ui_frame(m_cat("sketch-ctx-",name));
    if solid>0 {ft_gt(context_solid(img),solid,name);}
    else if !solid {ft_eq(context_solid(img),0,name);}
    if sky>=0 {
        let n=tc_count_pixels(img,255,77,960,640,0x8ad7e8,0);
        // Include 3/4 coverage of the sky stroke against the orbit plane.
        n=n+tc_count_pixels(img,255,77,960,640,0x70adbd,1)*3/4;
        if sky {ft_gt(n,sky,name);}else {ft_eq(n,0,name);}
    }
    return img;
}

fn test_edit_context_hides_later_features_and_toggles_prior_sketch() {
    let ctx_path=tc_path("sketch-context.pcad");
    ui_copy(ui_fixture("sketch-context.pcad"),ctx_path);
    ui_open(ctx_path,"selects a dimension",1);
    ui_click(80,264);
    ui_verify("Editing Sketch 1");
    let img=context_frame("sketch1-2d.png",0,-1);
    context_row(img,4,0);context_row(img,5,1);context_row(img,6,1);context_row(img,10,1);image_free(img);
    ui_drag(3,560,320,650,260);
    tc_wait(150);
    image_free(context_frame("sketch1-3d.png",0,-1));
    ui_key("n");
    ui_verify("Normal to sketch");
    ui_click(80,316);
    ui_verify("Editing Sketch 2");
    img=context_frame("sketch2-2d.png",5000,-1);
    context_row(img,5,0);context_row(img,6,0);context_row(img,7,1);image_free(img);
    ui_drag(3,560,320,650,260);
    tc_wait(150);
    image_free(context_frame("sketch2-3d.png",3000,-1));
    ui_click(80,394);
    ui_verify("Editing Sketch 4");
    img=context_frame("sketch4-2d.png",5000,150);
    let boss=tc_pixel(img,500,272);
    ft_gt((boss>>8)&255,(boss>>16)+15,"second extrusion visible");
    ft_eq(tc_pixel(img,500,154),0x141d21,"third extrusion absent");
    context_row(img,8,0);context_row(img,9,0);context_row(img,10,1);image_free(img);
    ui_drag(3,560,320,650,260);
    tc_wait(150);
    image_free(context_frame("sketch4-3d.png",3000,100));
    ui_click(232,368);
    ui_verify("Hidden Sketch 3");
    image_free(context_frame("sketch4-hidden.png",-1,0));
    ui_click(232,368);
    ui_verify("Shown Sketch 3");
    image_free(context_frame("sketch4-shown.png",-1,100));
    ui_key("n");
    ui_verify("Normal to sketch");
    image_free(context_frame("sketch4-normal.png",5000,150));
    ui_key("F12");
    ui_verify("Part workspace");
    img=context_frame("part.png",5000,-1);context_row(img,10,0);image_free(img);
    return ui_stop();
}

fn test_rename_caret_word_navigation_and_toolbar_edit() {
    let ctx_path=ui_copy(ui_fixture("sketch-context.pcad"),tc_path("rename-context.pcad"));
    ui_open(ctx_path,"selects a dimension",1);
    ui_clicks(80,294,1,2);
    ui_verify("Rename Extrusion 1");
    let img=ui_frame("text-editor-inline-selected.png");
    ft_gt(tc_count_pixels(img,36,282,220,306,0x366662,0),100,"select all on rename");image_free(img);
    ui_click(80,294);
    tc_wait(100);
    img=ui_frame("text-editor-inline-caret.png");let x=40;let columns=0;
    while x<210 {
        if tc_count_pixels(img,x,284,x+1,304,0xe6f8f0,0)>=10 {columns=columns+1;}
        x=x+1;
    }
    image_free(img);ft_eq(columns,1,"one inline caret");
    ui_key("Control_L+a");
    ui_type("main body boss");
    ui_key("Control_L+Left");
    ui_key("Control_L+BackSpace");
    ui_key("End");
    ui_key("Shift_L+Control_L+Left");
    tc_wait(100);
    ui_shot("text-editor-inline-selection.png");
    ui_type("housing");
    ui_key("Return");
    ui_verify("Renamed to main housing");
    ui_save();
    tc_fields(pc_find(ui_nodes(ctx_path),"extrude-1"),"{\"name\":\"main housing\"}");
    ui_click(500,300);
    ui_key("F2");
    ui_verify("Set value");
    ui_type("25.5");
    ui_key("Left");
    ui_key("Left");
    tc_wait(100);
    ui_shot("text-editor-toolbar-bar.png");
    ui_key("Escape");
    ui_verify("Edit cancelled");
    ui_key("Escape");
    return ui_stop();
}
