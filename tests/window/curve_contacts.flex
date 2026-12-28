import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn contact(index,guide,before,after,value,x,y,volume) {
    let name=m_cat("point-on-",guide);let fixture=ui_cad_doc("point-on-ellipse",index);
    let path=ui_legacy_path(fixture,name);
    let baseline=geo_export(path,ui_suffix(path,"-initial.stl"));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    let old_label=ft_p_cat3(guide,"   ",before);let label=ft_p_cat3(guide,"   ",after);
    ui_verify(old_label);ui_number(value);ui_verify("Edited");
    ui_key("Control_L+z");ui_verify(old_label);ui_key("Control_L+y");ui_verify(label);
    ui_key("Home");if index {ui_clicks(480,358,5,2);}
    ui_shot(m_cat(name,".png"));ui_save();
    let saved=tc_document(path);let nodes=ui_item_nodes(saved,index);
    tc_expect(tc_row(saved,"items",1-index),tc_row(fixture,"items",1-index),"other item untouched");
    let g=pc_find(nodes,guide);
    if index {
        ft_str_eq(j_string(g,"type"),"sketchArc","arc retained");ft_ok(!j_get(g,"primitive"),"no duplicate primitive");
        let arc=j_get(g,"arc");tc_fields(arc,"{\"construction\":true}");
        ft_le(cg_abs(pc_serial_number(j_get(arc,"sweep"),12,1000000000000,8)+1047197551197),1,"-π/3 sweep");
    }else {tc_fields(j_get(g,"primitive"),"{\"width\":46,\"height\":12,\"rotation\":32}");}
    ui_near(ui_center(nodes,"probe"),x,y,3);
    tc_expect(pc_first(ui_relations(nodes)),pc_first(ui_relations(ui_item_nodes(fixture,index))),"original relation");
    ui_copy(path,ui_output(m_cat(name,"-edited.pcad")));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify(label);
    ui_key("Escape");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,0,volume,4000);
    ft_eq(tc_files_same(stl,baseline),index,"only the construction arc leaves the mesh unchanged");
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_edit_saved_ellipse_and_arc_contact() {
    contact(0,"ellipse-guide","Width 40","Width 46","46 mm",8640774,11892268,ui_sine_volume(640*23*6,128));
    contact(1,"swept-guide","Sweep -120","Sweep -60","-60 deg",16218547,-13492040,ui_sine_volume(160*25,32));
    return 0;
}

fn test_create_point_on_rotated_ellipse() {
    let path=tc_path("Author point on ellipse.pcad");
    let fixture=ui_cad_doc("point-on-ellipse",0);let nodes=ui_item_nodes(fixture,0);
    let relations=ui_relations(nodes);tc_remove(relations,pc_first(relations));
    tc_set(pc_find(nodes,"probe"),"primitive/center",ui_point(3,0));tc_write(path,j_encode(fixture));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("ellipse-guide   Width 40 mm");
    ui_key("Home");
    // Fitted 40 by 12 mm ellipse at 32 degrees, 21.945 pixels/mm.
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_click(68,55);
    ui_verify("Pick the source curve for Point on curve");
    ui_click(852,125);
    ui_verify("Pick the follower anchor for Point on curve");
    ui_click(480,402);
    ui_verify("Point on curve updated");
    ui_save();
    let saved=ui_nodes(path);
    ui_anchor_relation(saved,"native-point-on-curve-probe-ellipse-guide","pointOnCurve","probe","ellipse-guide");
    let center=ui_center(saved,"probe");
    let dx=tc_num(j_get(center,"x"))-3000000;let dy=tc_num(j_get(center,"y"))-2000000;
    // Rotate back into the ellipse frame and check (x/20)² + (y/6)² = 1.
    let x=(dx*848048096+dy*529919264)/20000000;
    let y=(dy*848048096-dx*529919264)/6000000;
    ft_le(cg_abs(x*x+y*y-1000000000000000000),1000000000000,"on rotated ellipse");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_crossing_spline_contact_and_history() {
    let path=tc_path("Crossing spline contact.pcad");
    let source=tc_load(ui_cad("point-on-spline"));tc_write(path,j_encode(source));
    ui_copy(path,ui_output("spline-contact-input.pcad"));
    let baseline=tc_path("Crossing spline contact original.stl");
    geo_export(path,baseline);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("body-profile   Diameter 10 mm");
    // Sketch spans [-18,47] x [-12,18] mm, with center (14.5,3).
    ui_drag(1,277,400,389,316);
    ui_near(ui_center(ui_save_nodes(path),"probe"),8307692,5538462,50000);
    ui_key("Control_L+z");tc_expect(ui_center(ui_save_nodes(path),"probe"),ui_point(0,0),"undo upper branch");
    ui_drag(1,277,400,389,484);
    ui_key("Control_L+z");tc_expect(ui_center(ui_save_nodes(path),"probe"),ui_point(0,0),"undo lower branch");
    ui_key("Control_L+y");ui_save();
    let saved=tc_document(path);let lower=ui_center(ui_item_nodes(saved,0),"probe");
    ui_near(lower,8307692,-5538462,50000);
    cg_j_int(source,"revision",j_integer(saved,"revision"));
    tc_set(pc_find(ui_item_nodes(source,0),"probe"),"primitive/center",tc_copy(lower));
    tc_expect(saved,source,"only the probe position changed");
    let scale=912000/65;
    let raw=j_object();
    j_add(raw,"x",cg_json_number(14500000+(389-480)*1000000000/scale));
    j_add(raw,"y",cg_json_number(3000000+(358-484)*1000000000/scale));
    tc_write(ui_output("spline-contact-target.json"),j_encode(raw));
    ui_copy(path,ui_output("spline-contact-edited.pcad"));
    ui_shot("spline-contact.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[37,47,-5,5,0,10]",780362060,1000);
    ft_ok(tc_files_same(stl,baseline),"construction spline did not change mesh");
    ui_copy(stl,ui_output("spline-contact-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_periodic_spline_follows_control_point() {
    let path=tc_path("Periodic spline contact.pcad");
    let fixture=ui_cad_doc("point-on-spline",2);let original=ui_item_nodes(fixture,2);
    let sketch=ui_sketch(original);cg_j_set(sketch,"relations",j_array());tc_write(path,j_encode(fixture));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("Choose New distance");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_click(68,55);
    ui_verify("Pick the source curve for Point on curve");
    ui_click(550,100);
    ui_verify("Pick the follower anchor for Point on curve");
    ui_click(134,374);
    ui_verify("Point on curve updated");
    ui_save();
    cg_j_set(sketch,"relations",tc_json("[{\"id\":\"native-point-on-curve-probe-periodic-spline\",\"type\":\"pointOnCurve\",\"a\":{\"entityId\":\"probe\",\"point\":\"center\"},\"b\":\"periodic-spline\"}]"));
    tc_expect(ui_item_nodes(tc_document(path),2),original,"new periodic contact");
    ui_shot("periodic-spline-contact.png");
    ui_copy(path,ui_output("spline-source-contact-input.pcad"));
    let baseline=tc_path("Periodic contact original.stl");
    geo_export(path,baseline);
    ui_key("Escape");
    ui_key("F12");
    ui_verify("Editing Spline contact");
    ui_key("Home");
    ui_key("j");
    ui_click(550,100);
    ui_verify("Drag a spline point");
    ui_drag(1,134,374,134,355);
    ui_verify("Smooth point moved");
    ui_save();
    let moved=ui_item_nodes(tc_document(path),2);
    let points=tc_get(pc_find(original,"periodic-spline"),"spline/points");
    let actual=tc_get(pc_find(moved,"periodic-spline"),"spline/points");
    tc_set(points,"0",tc_json("{\"x\":-20,\"y\":1.057258}"));
    tc_expect(actual,points,"only first control point moved");
    let follower=ui_center(moved,"probe");
    let dx=pc_serial_number(j_get(follower,"x"),9,1000000000,1000)+20149122614;
    let dy=pc_serial_number(j_get(follower,"y"),9,1000000000,1000)-10223545;
    ft_lt(dx*dx+dy*dy,1000000,"updated follower within one nanometer");
    tc_expect(ui_sketch(moved),sketch,"contact constraint unchanged");
    tc_write(ui_output("spline-source-contact-target.json"),j_encode(tc_at(actual,0)));
    ui_copy(path,ui_output("spline-source-contact-edited.pcad"));
    ui_shot("spline-source-contact.png");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    // Shoelace area of the 157 sampled rim points times the 10 mm depth.
    // The old fan introduced rounded intermediate points on the side walls.
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,0,8395521497,100);
    ft_ok(!tc_files_same(stl,baseline),"source edit changes mesh");
    ui_copy(stl,ui_output("spline-source-contact-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
