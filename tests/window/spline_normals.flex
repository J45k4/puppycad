import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn spline_normal(index,name,x0,y0,x1,y1) {
    let fixture=ui_cad_doc("spline-normal",index);let path=ui_legacy_path(fixture,name);
    let baseline=ui_baseline(path);
    ui_open(path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Spline normals");
    let before=ui_item_nodes(fixture,index);let source=tc_copy(j_get(pc_find(before,"spline-guide"),"spline"));
    if !index {
        ui_key("F8");
        ui_verify("normal-line   5 mm   DOF 1");
        ui_click(890,20);
        ui_verify("Choose a relation");
        ui_key("n");
        ui_verify("Pick the source curve for Normal");
        ui_key("Escape");
        ui_number("8 mm");
        ui_verify("Edited");
        ui_key("Control_L+z");
        ui_verify("normal-line   5 mm");
        ui_key("Control_L+y");
        ui_verify("normal-line   8 mm");
    }else {
        ui_key("Home");
        ui_clicks(480,358,4,12);
        ui_key("j");
        if index==1 {
            ui_click(112,294);ui_drag(1,80,278,80,270);
            tc_set(source,"points/1",tc_json("{\"x\":5,\"y\":10.25}"));
        }else {
            ui_clicks(480,358,5,7);
            ui_click(730,383);
            ui_verify("Drag a spline point");
            ui_drag(1,480,133,480,83);tc_set(source,"points/3",ui_point(0,12));
        }
        ui_verify("Smooth point moved");
    }
    ui_key("Home");ui_shot(m_cat(name,".png"));ui_save();
    let after=ui_unchanged_items(fixture,tc_document(path),index);
    tc_expect(j_get(pc_find(after,"spline-guide"),"spline"),source,"edited spline points");
    tc_expect(pc_first(ui_relations(after)),pc_first(ui_relations(before)),"normal preserved");
    let line=pc_find(after,"normal-line");
    ui_near(j_get(line,"p0"),x0,y0,80);ui_near(j_get(line,"p1"),x1,y1,80);
    ui_edited(path,name);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    if index==2 {
        let body=geo_stl(stl);ft_eq(geo_bound(body,2),-8000000,"low y");ft_eq(geo_bound(body,3),12000000,"high y");
        ft_gt(j_integer(body,"volume"),j_integer(geo_stl(baseline),"volume"),"drag enlarged periodic contour");
    }else {ft_ok(tc_files_same(stl,baseline),"unchanged solid");}
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_normals_on_control_fit_and_periodic_splines() {
    spline_normal(0,"normal-spline-control",5000000,7500000,5000000,15500000);
    spline_normal(1,"normal-spline-fit",5000000,10250000,5000000,15250000);
    spline_normal(2,"normal-spline-periodic",0,12000000,0,7000000);
    return 0;
}

fn test_normal_to_saved_split_spline() {
    let path=tc_path("Normal on a saved split spline.pcad");
    let fixture=ui_cad("typescript-split-spline-normal");ui_copy(fixture,path);
    ui_copy(path,ui_output("normal-spline-split-input.pcad"));
    let baseline=ui_baseline(path);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-line   5 mm");
    ui_number("8 mm");
    ui_verify("Edited");
    ui_key("Home");
    ui_shot("normal-spline-split.png");
    ui_save();
    let before=ui_nodes(fixture);let after=ui_nodes(path);
    ui_same_nodes(before,after,"[\"spline-guide\",\"spline-guide-split-1\"]");
    let old=ui_relations(before);let current=ui_relations(after);
    tc_expect(tc_last(current),tc_last(old),"same split relation");
    tc_expect(tc_at(current,0),tc_at(old,0),"same normal");
    ft_str_eq(j_string(tc_at(current,0),"b"),"spline-guide-split-1","normal attached to second piece");
    tc_expect(tc_at(current,1),tc_update(tc_copy(tc_at(old,1)),"{\"value\":8,\"expression\":\"8 mm\"}"),"normal length");
    let line=pc_find(after,"normal-line");let foot=j_get(line,"p0");
    ui_near(foot,8960000,4800000,40);ui_distance(foot,j_get(line,"p1"),8000000,40);
    ui_copy(path,ui_output("normal-spline-split-edited.pcad"));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_same_stl(path,"normal-spline-split",baseline);
    ui_key("Escape");
    ui_closed();
    return 0;
}
