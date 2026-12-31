import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_create_grid_and_ring() {
    let path=tc_path("Create patterns.pcad");
    ui_copy(ui_fixture("pattern-source.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F5");
    ui_click(536,318);
    ui_verify("1 selected");
    ui_key("g");
    ui_verify("linear-pattern-1   Columns   2");
    ui_click(500,238);
    ui_verify("1 selected");
    ui_key("c");
    ui_verify("circular-pattern-1   Count   4");
    ui_key("r");
    ui_verify("Pick the rotation center");
    ui_click(480,158);
    ui_verify("circular-pattern-1   Count   4");
    ui_save();
    let records=ui_relations(ui_nodes(path));ft_eq(cg_j_count(records),2,"two pattern relations");
    let grid=tc_at(records,0);let ring=tc_at(records,1);
    tc_fields(grid,"{\"sources\":[\"native-entity-1\"]}");
    tc_fields(ring,"{\"sources\":[\"native-entity-7\"],\"centerAnchor\":{\"entityId\":\"native-entity-8\",\"point\":\"center\"},\"center\":{\"x\":0,\"y\":50}}");
    ft_eq(cg_j_count(j_get(grid,"instances")),1,"grid copy");
    ft_eq(cg_j_count(j_get(ring,"instances")),3,"ring copies");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn handles(img,axis) {
    let w=image_width(img);let h=image_height(img);
    let mask=ft_p_zero(m_take(w*h),w*h);
    let y=76;
    while y<h {
        let x=0;
        while x<w {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            // The sketch origin carries the same white rim as a pattern handle.
            if cg_abs(x-w/2)<8 && cg_abs(y-(h+76)/2)<8 {r=0;}
            if r>=220 && r<=224 && g>=238 && g<=242 && b>=245 && b<=250 {store8(mask+y*w+x,1);}
            x=x+1;
        }
        y=y+1;
    }
    let centers=tc_components(mask,w,h,21);
    ft_require_eq(cg_count(centers),2,"two pattern handles");
    let first=cg_at(centers,0);let second=cg_at(centers,1);
    if load64(first+axis)>load64(second+axis) {return cg_v(second,first,0);}
    return cg_v(first,second,0);
}

fn ring_handles(name) {
    let img=ui_frame(name);let centers=handles(img,8);image_free(img);return centers;
}
fn saved_pattern(path,i) {return tc_at(ui_relations(ui_save_nodes(path)),i);}
fn delta_px(scale,amount) {return (amount*scale+10)/20;}
fn near_handle(handle,x,y) {return cg_abs(load64(handle)-x)+cg_abs(load64(handle+8)-y);}

fn test_drag_pattern_handles() {
    let path=tc_path("Pattern handles.pcad");
    ui_copy(tc_fixture("patterns.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F5");
    ui_verify("linear-pattern-1   Columns   3");
    // Keep hover highlighting out of the before/after comparison.
    ui_pointer(120,500);ui_sync(120);
    let before=ui_frame("pattern-grid-handles.png");let pair=handles(before,0);
    let row=load64(pair);let column=load64(pair+8);
    let rx=load64(row);let ry=load64(row+8);let cx=load64(column);let cy=load64(column+8);
    let scale=cx-rx;let tx=cx+delta_px(scale,5);let ty=cy-delta_px(scale,2);
    ui_drag_begin(1,cx,cy);ui_pointer(tx,ty);ui_sync(140);ui_verify("Dragging pattern");
    let preview=ui_frame("pattern-grid-preview.png");
    ft_ok(!tc_region_equal(before,preview,0,76,960,640),"drag preview visible");image_free(preview);
    ui_key("Escape");ui_drag_end(1);ui_verify("Pattern drag cancelled");
    ui_pointer(120,500);ui_sync(120);
    let cancelled=ui_frame("pattern-grid-cancelled.png");
    ft_ok(tc_region_equal(before,cancelled,0,76,960,640),"cancel restored preview");image_free(cancelled);image_free(before);
    ui_drag(1,cx,cy,tx,ty);
    let nodes=ui_save_nodes(path);let grid=tc_at(ui_relations(nodes),0);
    ui_length(tc_get(grid,"step/x"),25,199999);ui_length(tc_get(grid,"step/y"),2,199999);
    ui_length(j_get(ui_center(nodes,"native-entity-2"),"x"),35,199999);
    tc_expect(j_get(grid,"rowStep"),ui_point(0,15),"row pitch unchanged");
    // Let history replace the previous Saved title before saving again.
    ui_key("Control_L+z");ui_verify("linear-pattern-1");
    tc_expect(j_get(saved_pattern(path,0),"step"),ui_point(20,0),"undo column");
    ui_key("Control_L+y");ui_verify("linear-pattern-1");
    tc_expect(j_get(saved_pattern(path,0),"step"),j_get(grid,"step"),"redo column");

    // Shift holds the original row direction.
    tx=rx+delta_px(scale,2);ty=ry-delta_px(scale,4);
    ui_hold("Shift_L",1);ui_drag(1,rx,ry,tx,ty);ui_hold("Shift_L",0);
    let step=j_get(saved_pattern(path,0),"rowStep");
    ui_length(j_get(step,"x"),0,199999);ui_length(j_get(step,"y"),19,199999);
    ui_key("Control_L+z");
    ui_drag(1,rx,ry,tx,ty);
    nodes=ui_save_nodes(path);step=j_get(tc_at(ui_relations(nodes),0),"rowStep");
    ui_length(j_get(step,"x"),2,199999);ui_length(j_get(step,"y"),19,199999);
    ui_length(j_get(ui_center(nodes,"native-entity-4"),"y"),29,199999);
    ui_key("p");
    ui_verify("circular-pattern-1   Count   4");
    pair=ring_handles("pattern-ring-handles.png");
    let center=load64(pair);let sweep=load64(pair+8);cx=load64(center);cy=load64(center+8);
    ui_drag(1,load64(sweep),load64(sweep+8),cx-(load64(sweep+8)-cy),cy);
    ui_length(j_get(saved_pattern(path,1),"angle"),270,999999);
    // Refitting after a sweep moves the center. At 270 degrees the handle on the right is the anchor.
    let rotated=ui_frame(0);pair=handles(rotated,0);image_free(rotated);
    center=load64(pair+8);cx=load64(center);cy=load64(center+8);
    ui_drag(1,cx,cy,cx+delta_px(scale,5),cy+delta_px(scale,3));
    nodes=ui_save_nodes(path);let ring=tc_at(ui_relations(nodes),1);
    tc_fields(ring,"{\"centerAnchor\":{\"entityId\":\"native-entity-8\",\"point\":\"center\"}}");
    tc_expect(j_get(ring,"center"),ui_center(nodes,"native-entity-8"),"ring follows anchor");
    ui_length(tc_get(ring,"center/x"),5,199999);ui_length(tc_get(ring,"center/y"),47,199999);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F5");
    ui_key("p");
    ui_key("Tab");
    ui_verify("Angle (deg)");
    tc_expect(saved_pattern(path,1),ring,"reopened pattern");
    ui_key("r");
    ui_click(350,275);
    ui_verify("Angle (deg)");
    let previous=j_get(saved_pattern(path,1),"center");
    pair=ring_handles("pattern-free-center.png");let handle=load64(pair);let other=load64(pair+8);
    if near_handle(other,350,275)<near_handle(handle,350,275) {handle=other;}
    cx=load64(handle);cy=load64(handle+8);ui_drag(1,cx,cy,cx+8,cy-4);
    nodes=ui_save_nodes(path);let free=tc_at(ui_relations(nodes),1);
    ft_ok(!j_get(free,"centerAnchor"),"free center");
    ui_length(j_get(ui_center(nodes,"native-entity-8"),"x"),5,199999);
    ft_gt(tc_num(tc_get(free,"center/x")),tc_num(j_get(previous,"x")),"moved right");
    ft_gt(tc_num(tc_get(free,"center/y")),tc_num(j_get(previous,"y")),"moved up");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_pattern_anchor_on_spline_and_sweep_snap() {
    let path=tc_path("Spline pattern center.pcad");
    ui_copy(ui_fixture("pattern-spline.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F5");
    ui_key("p");
    ui_verify("circular-pattern-1   Count   4");
    let pair=ring_handles("pattern-spline-center.png");let center=load64(pair);
    let x=load64(center);let y=load64(center+8);
    ui_key("r");ui_click(x,y);ui_verify("Count   4");ui_drag(1,x,y,x-14,y-10);
    let nodes=ui_save_nodes(path);let ring=tc_at(ui_relations(nodes),1);
    tc_fields(ring,"{\"centerAnchor\":{\"entityId\":\"native-entity-8\",\"point\":\"point1\"}}");
    let points=tc_get(pc_find(nodes,"native-entity-8"),"spline/points");
    tc_expect(j_get(ring,"center"),tc_at(points,1),"anchored fit point");
    ft_lt(tc_num(tc_get(points,"1/x")),0,"moved left");ft_gt(tc_num(tc_get(points,"1/y")),50000000,"moved up");
    tc_expect(tc_at(points,0),ui_point(-12,40),"fixed first point");tc_expect(tc_at(points,2),ui_point(12,45),"fixed third point");
    ui_key("Control_L+z");
    tc_expect(j_get(saved_pattern(path,1),"center"),ui_point(0,50),"undo center movement");
    pair=ring_handles("pattern-spline-center.png");center=load64(pair);let sweep=load64(pair+8);
    let radius=load64(sweep+8)-load64(center+8);
    let tx=load64(center)-(radius*cg_sin(68000)+500000)/1000000;
    let ty=load64(center+8)+(radius*cg_cos(68000)+500000)/1000000;
    ui_hold("Shift_L",1);ui_drag(1,load64(sweep),load64(sweep+8),tx,ty);ui_hold("Shift_L",0);
    ui_length(j_get(saved_pattern(path,1),"angle"),285,0);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn pattern_field(value,wanted) {
    ui_key("F2");ui_type(value);ui_key("Return");return ui_verify(wanted);
}

fn test_edit_pattern_fields_and_drive_diameter() {
    let path=tc_path("Patterned pads.pcad");
    ui_copy(tc_fixture("patterns.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_click(671,55);
    ui_verify("linear-pattern-1   Columns   3");
    pattern_field("2","Columns   2");ui_key("Tab");
    pattern_field("3","Rows   3");ui_key("Tab");
    pattern_field("25 mm","Step X (mm)   25");ui_repeat("Tab",3);
    pattern_field("12","Row Y (mm)   12");
    ui_key("p");
    ui_verify("circular-pattern-1   Count   4");
    pattern_field("3","Count   3");ui_key("Tab");pattern_field("-180 deg","Angle (deg)   -180");
    ui_key("Control_L+z");
    ui_verify("Angle (deg)   360");
    ui_key("Control_L+y");
    ui_verify("Angle (deg)   -180");
    ui_shot("sketch-pattern.png");
    ui_save();
    let made=ui_nodes(path);let grid=tc_at(ui_relations(made),0);let ring=tc_at(ui_relations(made),1);
    tc_expect(tc_row(grid,"instances",1),tc_json("[\"native-entity-4\"]"),"second copy");
    tc_expect(tc_row(grid,"instances",2),tc_json("[\"native-entity-5\"]"),"third copy");
    tc_expect(j_get(grid,"step"),ui_point(25,0),"grid pitch");
    tc_expect(ui_center(made,"native-entity-5"),ui_point(35,22),"pattern position");
    tc_fields(ring,"{\"centerAnchor\":{\"entityId\":\"native-entity-8\",\"point\":\"center\"},\"angle\":-180}");
    tc_expect(j_get(pc_find(made,"native-entity-10"),"p0"),ui_point(0,70),"last ring copy");
    ft_ok(!pc_find(made,"native-entity-11"),"removed extra copy");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("DOF 9");
    ui_key("Tab");
    ui_verify("Diameter 8 mm");
    ui_key("F2");
    ui_type("10");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    let row=pc_first(ui_nodes(path));let count=0;
    while row {
        let primitive=j_get(row,"primitive");
        if m_eq(j_string(primitive,"type"),"circle") {ui_length(j_get(primitive,"radius"),5,0);count=count+1;}
        row=load64(row+24);
    }
    ft_eq(count,6,"all copied circles resized");
    ui_key("Escape");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("pattern-cli.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    let body=ui_body(ref);geo_bounds(body,"[5,15,5,15,0,10]",0);
    geo_volume(body,ui_sine_volume(4000,32),7804);
    ui_key("Escape");
    ui_closed();
    return 0;
}
