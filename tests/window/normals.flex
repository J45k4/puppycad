import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_signed_elliptic_arc_normal() {
    let path=tc_path("Signed elliptic normal.pcad");
    let doc=ui_cad_doc("elliptic-normal",1);tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("normal-signed-input.pcad"));
    let original_stl=tc_path("Signed elliptic normal original.stl");
    geo_export(path,original_stl);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-line   12 mm");
    ui_repeat("Tab",3);
    ui_verify("oval-guide   Height 8 mm");
    ui_number("14 mm");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("oval-guide   Height 8 mm");
    ui_key("Control_L+y");
    ui_verify("oval-guide   Height 14 mm");
    ui_key("Home");
    ui_shot("normal-signed.png");
    ui_save();
    let before=ui_item_nodes(doc,1);let after=ui_unchanged_items(doc,tc_document(path),1);
    let arc=j_get(pc_find(before,"oval-guide"),"arc");cg_j_int(arc,"height",14);
    tc_expect(j_get(pc_find(after,"oval-guide"),"arc"),arc,"height changed");
    let relations=ui_relations(before);
    tc_update(pc_find(relations,"oval-height"),"{\"value\":14,\"expression\":\"14 mm\"}");
    tc_expect(ui_relations(after),relations,"driving expression");
    let line=pc_find(after,"normal-line");
    ui_near(j_get(line,"p0"),8263825,11782664,3);ui_near(j_get(line,"p1"),11778370,23256459,3);
    ui_copy(path,ui_output("normal-signed-edited.pcad"));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ft_ok(tc_files_same(stl,original_stl),"construction arc leaves mesh unchanged");
    ui_copy(stl,ui_output("normal-signed-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_author_ellipse_normal_and_change_width() {
    let path=tc_path("Author a closed ellipse normal.pcad");
    let doc=ui_cad_doc("elliptic-normal",2);let nodes=ui_item_nodes(doc,2);
    let relations=ui_relations(nodes);tc_remove(relations,tc_find(relations,"type","normal"));
    let line=pc_find(nodes,"normal-line");
    tc_set(line,"p0/y",cg_json_number(tc_num(tc_get(line,"p0/y"))+2000000));
    tc_set(line,"p1/y",cg_json_number(tc_num(tc_get(line,"p1/y"))+2000000));
    tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("normal-ellipse-input.pcad"));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-line   10 mm");
    ui_key("Home");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_key("n");
    ui_verify("Pick the source curve for Normal");
    // Pick the left end of the major axis, then the line's lower endpoint.
    ui_click(221,598);
    ui_verify("Pick the line endpoint for Normal");
    ui_click(603,245);
    ui_verify("Normal updated");
    ui_key("Tab");
    ui_verify("oval-guide   Width 40 mm");
    ui_number("46 mm");
    ui_verify("Edited");
    ui_save();
    let result=ui_item_nodes(tc_document(path),2);let records=ui_relations(result);
    let normal=tc_one(records,"type","normal");
    tc_expect(normal,tc_json("{\"id\":\"native-normal-normal-line-oval-guide\",\"type\":\"normal\",\"a\":{\"entityId\":\"normal-line\",\"point\":\"p1\"},\"b\":\"oval-guide\"}"),"normal relation");
    let foot=j_get(pc_find(result,"normal-line"),"p1");let tip=j_get(pc_find(result,"normal-line"),"p0");
    let x=tc_num(j_get(foot,"x"))-3000000;let y=tc_num(j_get(foot,"y"))-2000000;
    let c=848048096;let s=529919264;
    // Rotate through -32 degrees, then normalize by the ellipse radii.
    let u=(x*c+y*s)/23000000;let v=(y*c-x*s)/6000000;
    ft_le(cg_abs(u*u+v*v-1000000000000000000),1000000000000,"ellipse equation");
    ui_distance(foot,tip,10000000,40);
    ui_length(j_get(pc_find(records,"line-length"),"value"),10,0);
    // Check the dot product against the parametric tangent in the local frame.
    let dx=tc_num(j_get(tip,"x"))-tc_num(j_get(foot,"x"));
    let dy=tc_num(j_get(tip,"y"))-tc_num(j_get(foot,"y"));
    let du=(dx*c+dy*s)/10000000;let dv=(dy*c-dx*s)/10000000;
    let dot= -23*du*(v/100)+6*dv*(u/100);
    ft_lt(cg_abs(dot),30000000000,"normal perpendicular to tangent");
    ui_copy(path,ui_output("normal-ellipse-edited.pcad"));
    ui_key("Home");
    ui_shot("normal-ellipse.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,0,ui_sine_volume(640*23*6,128),4000);
    ui_copy(stl,ui_output("normal-ellipse-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn round_normal(index,name,field,old,value,x0,y0,x1,y1) {
    let doc=ui_cad_doc("round-normal",index);let path=ui_legacy_path(doc,name);
    let baseline=geo_export(path,ui_suffix(path,"-before.stl"));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-line");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_key("n");
    ui_verify("Pick the source curve for Normal");
    ui_key("Escape");
    ui_repeat("Tab",2);
    let label=ft_p_cat3("round-guide   ",field," ");
    ui_verify(m_cat(label,old));ui_number(value);ui_verify("Edited");
    ui_key("Control_L+z");ui_verify(m_cat(label,old));ui_key("Control_L+y");ui_verify(m_cat(label,value));
    ui_key("Home");ui_shot(m_cat(name,".png"));ui_save();
    let before=ui_item_nodes(doc,index);let after=ui_unchanged_items(doc,tc_document(path),index);
    let i=0;
    while i<2 {
        tc_expect(tc_at(ui_relations(after),i),tc_at(ui_relations(before),i),"existing normal and constraint");
        i=i+1;
    }
    let line=pc_find(after,"normal-line");
    ui_near(j_get(line,"p0"),x0,y0,40);ui_near(j_get(line,"p1"),x1,y1,40);
    let guide=pc_find(after,"round-guide");let original=pc_find(before,"round-guide");
    if index {
        let arc=j_get(guide,"arc");let sweep=j_get(arc,"sweep");
        tc_set(original,"arc/sweep",tc_copy(sweep));
        tc_expect(arc,j_get(original,"arc"),"only sweep changed");
        ft_le(cg_abs(pc_serial_number(sweep,12,1000000000000,8)+523598775598),1,"-π/6 sweep");
    }else {
        tc_set(original,"primitive/radius",j_number(25));
        tc_expect(j_get(guide,"primitive"),j_get(original,"primitive"),"only radius changed");
    }
    ui_copy(path,ui_output(m_cat(name,"-edited.pcad")));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    if index {ft_ok(tc_files_same(stl,baseline),"arc is construction geometry");}
    else {ui_check_stl(stl,"[-25,25,-25,25,0,10]",ui_sine_volume(100000,32),25000);}
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_round_normals() {
    round_normal(0,"normal-circle","Radius","20 mm","25 mm",0,25000000,0,30000000);
    round_normal(1,"normal-circular-arc","Sweep","-90 deg","-30 deg",19318517,-5176381,30909626,-8282209);
    return 0;
}

fn test_normal_to_finite_line() {
    let path=tc_path("Finite line Normal.pcad");
    let fixture=ui_cad("linear-normal");ui_copy(fixture,path);
    ui_copy(path,ui_output("normal-line-input.pcad"));
    let baseline=tc_path("Finite line Normal before.stl");
    geo_export(path,baseline);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-source   10 mm");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_key("n");
    ui_verify("Pick the source curve for Normal");
    ui_key("Escape");
    ui_number("15 mm");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("normal-source   10 mm");
    ui_key("Control_L+y");
    ui_verify("normal-source   15 mm");
    ui_shot("normal-line.png");
    ui_save();
    let before=ui_nodes(fixture);let after=ui_nodes(path);
    let guide=pc_find(after,"normal-source");let line=pc_find(after,"normal-line");
    tc_expect(j_get(guide,"p0"),j_get(pc_find(before,"normal-source"),"p0"),"fixed endpoint");
    tc_expect(j_get(guide,"p1"),ui_point(15,0),"new guide length");
    ui_near(j_get(line,"p0"),7500000,0,40);ui_near(j_get(line,"p1"),7500000,5000000,40);
    tc_expect(tc_one(ui_relations(after),"type","normal"),tc_one(ui_relations(before),"type","normal"),"normal retained");
    ui_copy(path,ui_output("normal-line-edited.pcad"));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ft_ok(tc_files_same(stl,baseline),"construction line leaves mesh unchanged");
    ui_copy(stl,ui_output("normal-line-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
