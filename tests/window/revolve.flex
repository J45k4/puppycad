import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_revolve_axis_preview_and_flipped_angle() {
    let path=tc_path("Authored revolve.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_click(520,330);
    ui_click(580,365);
    ui_verify("Sketch edited");
    ui_save();
    let before=tc_read(path);let size=tc_file_size(path);
    ui_click(45,21);
    ui_verify("choose X or Y");
    ui_click(550,280);
    ui_click(550,390);
    ui_verify("crosses the revolve axis");
    ui_key("Escape");
    ui_verify("Revolve cancelled");
    tc_unchanged(path,before,size);
    ui_key("8");
    ui_click(490,398);
    ui_verify("Click the axis endpoint");
    ui_click(470,318);
    ui_verify("Revolve preview / New body / 360 deg");
    ui_type("361");
    ui_verify("Enter a positive angle up to 360 degrees");
    ui_key("Return");
    ui_verify("Enter a positive angle up to 360 degrees");
    tc_unchanged(path,before,size);
    ui_key("Control_L+a");
    ui_type("95.125");
    ui_verify("Revolve preview / New body / 95.125 deg");
    ui_key("f");
    ui_verify("95.125 deg / Flipped");
    let img=ui_frame("revolve-preview.png");let painted=0;let y=76;
    while y<image_height(img) {
        let x=0;
        while x<image_width(img) {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if b>g+12 && g>r+35 {painted=painted+1;}
            x=x+1;
        }
        y=y+1;
    }
    image_free(img);ft_gt(painted,1000,"blue revolve preview");
    ui_key("Return");
    ui_verify("Revolved");
    ui_verify("angle 95.125 deg");
    ui_key("Control_L+z");
    ui_verify("Sketch 1");
    ui_key("Control_L+y");
    ui_verify("angle 95.125 deg");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let authored=ui_data(path);let feature=tc_one(tc_get(authored,"cad/nodes"),"type","revolve");
    ft_ok(ft_p_has(j_encode(tc_get(authored,"cad/rootNodeIds")),j_encode(j_get(feature,"id"))),"revolve root");
    tc_expect(tc_last(tc_get(authored,"tree/orderedNodeIds")),j_get(feature,"id"),"revolve added to history");
    tc_fields(feature,"{\"axis\":{\"a\":{\"x\":-2.5,\"y\":10},\"b\":{\"x\":2.5,\"y\":-10}},\"angle\":95.125}");
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("reference-authored-revolve.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_partial_revolve_cut_about_construction_line() {
    let path=tc_path("Partial revolve cut.pcad");
    let original=tc_read(ui_fixture("revolve-cut.pcad"));tc_write(path,original);
    ui_open(path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Sketch 1");
    ui_key("Tab");
    ui_verify("Sketch 2");
    ui_key("8");
    ui_key("y");
    ui_verify("Revolve preview / New body / 360 deg");
    ui_key("Escape");
    ui_verify("Revolve cancelled");
    tc_unchanged(path,original,m_len(original));
    ui_key("8");
    ui_click(480,346);
    ui_verify("Revolve preview / New body / 360 deg");
    ui_key("o");
    ui_verify("Revolve preview / Cut / 360 deg / Boolean result is empty");
    ui_key("f");
    ui_verify("360 deg / Flipped / Boolean result is empty");
    ui_key("a");
    ui_type("15");
    ui_verify("Revolve preview / Cut / 15 deg / Flipped");
    tc_unchanged(path,original,m_len(original));
    ui_click(840,55);
    ui_verify("Revolved");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let feature=tc_one(ui_nodes(path),"type","revolve");
    tc_fields(feature,"{\"sketchId\":\"native-sketch-2\",\"angle\":15,\"operation\":\"cut\",\"axis\":{\"a\":{\"x\":0,\"y\":6},\"b\":{\"x\":0,\"y\":0}}}");
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("reference-partial-revolve-cut.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    geo_volume(ui_body(ref),123442100,1000);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_revolve_angle_dimension() {
    let path=tc_path("Revolve angle.pcad");
    let fixture=ui_fixture("revolve-angle.pcad");ui_copy(fixture,path);
    ui_open(path,"selects a dimension",0);
    ui_repeat("Tab",3);
    ui_verify("Revolve 1  angle 360 deg");
    ui_key("F2");
    ui_type("361");
    ui_key("Return");
    ui_verify("at most 360 degrees");
    ui_key("Control_L+a");
    ui_type("95.125");
    ui_key("Return");
    ui_verify("angle 95.125 deg");
    ui_key("Control_L+z");
    ui_verify("angle 360 deg");
    ui_key("Control_L+y");
    ui_verify("angle 95.125 deg");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let drawing=ui_revision(tc_load(fixture));
    tc_set(tc_find(ui_item_nodes(drawing,0),"type","revolve"),"angle",tc_json("95.125"));
    tc_expect(tc_document(path),drawing,"only angle and revision changed");
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    ui_shot("revolve-angle.png");
    let ref=tc_path("reference-revolve.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    ui_key("Escape");
    ui_closed();
    return 0;
}
