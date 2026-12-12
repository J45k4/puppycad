import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn arrow_tones(img,undo,redo,u,r) {
    ft_eq(ui_peak(img,undo,48,undo+16,64),u,"undo arrow tone");
    ft_eq(ui_peak(img,redo,48,redo+16,64),r,"redo arrow tone");
    image_free(img);return 0;
}

fn test_window_save_blank_sketch() {
    let part_link=0;
    let blank=tc_path("Workspace blank.pcad");
    ui_open(blank,"Click two rectangle corners",1);
    ui_click(65,160);
    ui_verify("Opened Part 1");
    let toolbar=ui_frame("toolbar-sketch-icons.png");
    let x=194;
    while x<=234 {
        ft_gt(tc_count_pixels(toolbar,x,44,x+34,66,0xececec,0),0,"sketch icon outline");
        ft_gt(tc_count_pixels(toolbar,x,44,x+34,66,0x58b0ff,0),0,"sketch icon blue accent");
        x=x+40;
    }
    arrow_tones(toolbar,30,88,126,126);
    ui_resize(420,460);
    let compact=ui_frame("toolbar-compact-history.png");
    ft_eq(image_width(compact),420,"compact width");ft_eq(image_height(compact),460,"compact height");
    arrow_tones(compact,84,200,126,126);
    ui_click(395,55);
    compact=ui_frame("toolbar-compact-sketch.png");
    ft_eq(tc_pixel(compact,41,62),0x8fd9b8,"compact sketch tool");
    ft_eq(tc_pixel(compact,157,62),0x8fd9b8,"second compact tool");image_free(compact);
    ui_click(80,55);
    ui_verify("Editing Sketch 1");
    part_link=ui_link("workspace-sketch-breadcrumb-compact.png",1,0);
    ui_click(part_link,20);
    ui_verify("Part workspace");
    ui_resize(960,640);
    ui_click(251,55);
    ui_verify("Editing Sketch 1");
    ui_click(440,378);
    ui_click(520,338);
    ui_verify("Sketch edited");
    arrow_tones(ui_frame("toolbar-undo.png"),30,88,236,126);
    ui_click(38,55);
    arrow_tones(ui_frame("toolbar-redo.png"),30,88,126,236);
    ui_click(96,55);
    ui_save();
    ft_bytes_eq(tc_read(blank),"PCAD",4,"binary save by default");
    let graph=j_get(ui_data(blank),"cad");let entity=pc_first(j_get(graph,"nodes"));let count=0;
    while entity {
        if m_eq(j_string(entity,"type"),"sketchCornerRectangle") {count=count+1;}
        entity=load64(entity+24);
    }
    ft_eq(count,1,"saved one rectangle after undo and redo");
    ui_click(900,20);
    ui_verify("Part workspace");
    hide_reference_planes();
    ft_gt(sketch_pixels("part-sketch-visible.png"),200,"visible part sketch");
    ui_pointer(232,264);ui_sync(250);
    let tooltip=ui_frame("part-sketch-visibility-tooltip.png");
    ft_eq(tc_pixel(tooltip,136,278),0x596f6d,"eye tooltip");image_free(tooltip);
    ui_drag(3,560,320,646,296);
    ft_gt(sketch_pixels("part-sketch-orbit.png"),150,"visible after orbit");
    ui_key("3");
    ui_verify("Top view");
    ui_key("Home");
    ui_verify("View fitted");
    ft_gt(sketch_pixels("part-sketch-top.png"),200,"visible from top");
    ui_click(232,264);
    ui_verify("Hidden Sketch 1");
    ft_eq(sketch_pixels("part-sketch-hidden.png"),0,"hidden sketch");
    ui_key("Control_L+z");
    ft_gt(sketch_pixels("part-sketch-visibility-undone.png"),200,"undo visibility");
    ui_key("Control_L+y");
    ft_eq(sketch_pixels("part-sketch-visibility-redone.png"),0,"redo visibility");
    ui_save();
    let saved=ui_data(blank);
    tc_expect(tc_get(saved,"tree/sketchVisibility"),tc_json("{\"native-sketch-1\":false}"),"hidden flag preserved");
    tc_expect(j_get(saved,"cad"),graph,"visibility does not modify geometry");
    ui_key("Escape");
    ui_closed();
    ui_open(blank,"Click two rectangle corners",1);
    ui_click(900,20);
    ui_verify("Part workspace");
    ft_eq(sketch_pixels("part-sketch-reopened.png"),0,"hidden on reopen");
    ui_click(232,264);
    ui_verify("Shown Sketch 1");
    ft_gt(sketch_pixels("part-sketch-shown.png"),200,"shown again");
    ui_save();
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_window_new_sketch_on_front_plane() {
    let plane_path=tc_path("Front plane.pcad");
    ui_open(plane_path,"Click two rectangle corners",1);
    ui_click(900,20);
    ui_verify("Part workspace");
    ui_click(211,55);
    ui_verify("Choose a plane for the new sketch");
    ui_shot("new-sketch-planes.png");
    ui_key("Escape");
    ui_verify("New sketch cancelled");
    ui_key("Shift_L+s");
    ui_verify("Choose a plane for the new sketch");
    ui_click(180,55);
    ui_verify("Editing Sketch 2");
    ui_click(440,378);
    ui_click(520,338);
    ui_verify("Sketch edited");
    ui_click(900,20);
    ui_verify("Part workspace");
    ui_key("1");
    ui_verify("Front view");
    hide_reference_planes();
    ft_gt(sketch_pixels("part-front-plane-sketch.png"),100,"sketch visible on front plane");
    ui_save();
    ft_bytes_eq(tc_read(plane_path),"PCAD",4,"binary drawing");
    let graph=j_get(ui_data(plane_path),"cad");
    let sketch=pc_find(j_get(graph,"nodes"),"native-sketch-2");
    ft_str_eq(j_string(sketch,"targetId"),"plane-front","target plane");
    let roots=j_get(graph,"rootNodeIds");
    ft_eq(tc_count(j_encode(roots),"\"plane-front\""),1,"front plane referenced once");
    ft_str_eq(j_value(tc_at(roots,cg_j_count(roots)-1)),j_string(sketch,"id"),"sketch at end of history");
    ui_key("Escape");
    ui_closed();
    ui_open(plane_path,"Click two rectangle corners",1);
    ui_click(228,125);
    ui_type("sketch 2");
    ui_key("Return");
    ui_click(80,186);
    ui_verify("Editing Sketch 2");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Control_L+e");
    ui_verify("Exported");
    let reference=tc_path("front-reference.stl");
    geo_export(plane_path,reference);
    let body=geo_stl(ui_suffix(plane_path,".stl"));let other=geo_stl(reference);
    geo_bounds(body,"[-10,10,0,10,-5,5]",0);geo_volume(body,2000000000,1);
    tc_expect(j_get(body,"bounds"),j_get(other,"bounds"),"front sketch CLI bounds");
    geo_volume(other,2000000000,1);
    ui_copy(plane_path,ui_output("front-plane.pcad"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
