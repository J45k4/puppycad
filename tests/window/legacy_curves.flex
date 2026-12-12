import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_elliptic_sketch_attachment() {
    let path=tc_path("Legacy elliptic sketch.pcad");
    let source=ui_select_legacy("elliptic-sketch",1);tc_write(path,j_encode(source));
    ui_copy(path,ui_output("legacy-elliptic-sketch-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(94,264);
    ui_verify("Editing body");
    ui_key("F8");
    ui_verify("chord   20 mm");
    ui_repeat("Tab",3);
    ui_verify("ellipse-rim   Height 10 mm");
    ui_number("12 mm");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("ellipse-rim   Height 10 mm");
    ui_key("Control_L+y");
    ui_verify("ellipse-rim   Height 12 mm");
    ui_save();
    let before=tc_get(source,"items/1/data");let after=tc_get(tc_document(path),"items/1/data");
    let original=tc_row(before,"features",0);let sketch=ui_legacy_sketch(before,after);
    let entities=tc_copy(j_get(original,"entities"));cg_j_int(pc_find(entities,"ellipse-rim"),"height",12);
    tc_expect(j_get(sketch,"entities"),entities,"ellipse height and stable ids");
    tc_expect(j_get(sketch,"target"),j_get(original,"target"),"sketch target");
    tc_expect(j_get(sketch,"profiles"),j_get(original,"profiles"),"same profiles");
    tc_expect(j_get(sketch,"loops"),j_get(original,"loops"),"same loops");
    let current=j_get(sketch,"vertices");let old=j_get(original,"vertices");
    ft_eq(cg_j_count(current),cg_j_count(old),"same number of samples");
    ft_gt(load64(ui_extent(current,"y")+8),load64(ui_extent(old,"y")+8),"increased height");
    ft_str_eq(j_value(tc_get(after,"features/2/target/face/faceId")),"body-solid-face-39","face reference");
    ui_copy(path,ui_output("legacy-elliptic-sketch-edited.pcad"));
    ui_key("Home");
    ui_shot("legacy-elliptic-sketch.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[-10,10,0,6,0,11]",777025617,1000);
    ui_copy(stl,ui_output("legacy-elliptic-sketch-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_drag_spline_handle_with_boss() {
    let path=tc_path("Legacy spline handle.pcad");
    let source=tc_load(ui_legacy("splines"));tc_write(path,j_encode(source));
    ui_copy(path,ui_output("legacy-spline-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(94,238);
    ui_verify("Editing body");
    ui_key("F3");
    ui_key("Home");
    ui_key("j");
    ui_verify("Pick the source curve for Smooth");
    ui_click(480,250);
    ui_verify("Pick the curve that should follow");
    ui_drag(1,224,178,224,175);
    ui_verify("Sketch edit changes a face used by boss/sketch");
    tc_expect(tc_document(path),source,"invalid drag unchanged");
    ui_drag_begin(1,224,178);ui_pointer(224,184);ui_sync(130);ui_verify("Dragging joined curve");ui_key("Escape");ui_drag_end(1);
    ui_verify("Smooth drag cancelled");
    tc_expect(tc_document(path),source,"cancel drag unchanged");
    ui_drag(1,224,178,224,184);
    ui_verify("Smooth point moved");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(j_get(tc_document(path),"items"),j_get(source,"items"),"undo drag");
    ui_key("Control_L+y");
    ui_save();
    let before=tc_get(source,"items/0/data");let after=ui_data(path);
    let original=tc_row(before,"features",0);let sketch=ui_legacy_sketch(before,after);
    let expected=tc_copy(j_get(original,"entities"));let spline=pc_find(expected,"spline-rim");
    tc_set(spline,"points/1/y",tc_json("8.8125"));
    tc_expect(j_get(sketch,"entities"),expected,"only dragged point changed");
    tc_expect(j_get(sketch,"profiles"),j_get(original,"profiles"),"same profiles");
    tc_expect(j_get(sketch,"loops"),j_get(original,"loops"),"same loops");
    ft_eq(cg_j_count(j_get(original,"vertices")),51,"original samples");
    ft_eq(cg_j_count(j_get(sketch,"vertices")),51,"updated samples");
    ft_str_eq(j_value(tc_get(after,"features/2/target/face/faceId")),"body-solid-face-53","face reference");
    ui_copy(path,ui_output("legacy-spline-edited.pcad"));
    tc_write(ui_output("legacy-spline-target.json"),j_encode(tc_get(spline,"points/1")));
    ui_shot("legacy-spline.png");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");let body=ui_check_stl(stl,0,957831469,100);
    ft_eq(geo_bound(body,0),-12000000,"low x");ft_eq(geo_bound(body,1),12000000,"high x");
    ft_eq(geo_bound(body,4),0,"low z");ft_eq(geo_bound(body,5),11000000,"high z");
    ft_le(cg_abs(geo_bound(body,3)-6679688),2,"maximum spline y");
    ui_copy(stl,ui_output("legacy-spline-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn periodic_pixel(center,value,scale) {
    let delta=(value*1000000-center)*scale;
    if delta<0 {return (delta-500000000)/1000000000;}
    return (delta+500000000)/1000000000;
}

fn test_periodic_spline_last_handle() {
    let path=tc_path("Legacy periodic spline.pcad");
    let source=ui_select_legacy("splines",2);tc_write(path,j_encode(source));
    let periodic=tc_get(source,"items/2/data/features/0");
    ui_open(path,"selects a dimension",1);
    ui_click(94,264);
    ui_verify("Editing body");
    ui_key("F3");
    ui_key("Home");
    ui_key("j");
    let rx=ui_extent(j_get(periodic,"vertices"),"x");let ry=ui_extent(j_get(periodic,"vertices"),"y");
    let scale=32000;
    let sx=912000000000/(load64(rx+8)-load64(rx));let sy=516000000000/(load64(ry+8)-load64(ry));
    if scale>sx {scale=sx;}if scale>sy {scale=sy;}
    let cx=load64(rx+16);let cy=load64(ry+16);
    ui_click(480+periodic_pixel(cx,-2,scale),358-periodic_pixel(cy,9,scale));
    ui_verify("Drag a spline point");
    let x=480+periodic_pixel(cx,0,scale);let y=358-periodic_pixel(cy,-8,scale);
    ui_drag(1,x,y,x,(y-6));
    ui_verify("Smooth point moved");
    ui_save();
    let actual=tc_get(tc_document(path),"items/2/data/features/0/entities/0");
    let expected=tc_row(periodic,"entities",0);
    tc_fields(actual,"{\"closed\":true}");
    let index=cg_j_count(j_get(expected,"points"))-1;
    let last=tc_row(actual,"points",index);let moved=tc_num(j_get(last,"y"));
    ft_eq(tc_num(j_get(last,"x")),0,"periodic point x");
    ft_gt(moved,-7810000,"point above -7.81");ft_lt(moved,-7790000,"point below -7.79");
    cg_j_set(tc_row(expected,"points",index),"y",tc_copy(j_get(last,"y")));
    tc_expect(actual,expected,"only final point y changed");
    ui_shot("legacy-periodic-spline.png");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_key("Escape");
    ui_closed();
    return 0;
}
