import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_constrained_line_edit_and_drag_freedom() {
    let path=tc_path("Constrained line.pcad");
    ui_copy(tc_fixture("graph-constrained-line.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_click(631,55);
    ui_verify("100 mm   DOF 2");
    ui_click(57,55);
    ui_verify("Set value");
    ui_type("125.125");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("100 mm   DOF 2");
    ui_key("Control_L+y");
    ui_verify("125.125 mm   DOF 2");
    ui_save();
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    let saved=ui_nodes(path);
    tc_fields(tc_one(saved,"type","sketchLine"),"{\"p0\":{\"x\":-50,\"y\":20},\"p1\":{\"x\":75.125,\"y\":20}}");
    let records=tc_select(saved,"type","sketchConstraint");
    tc_expect(ui_ids(records),tc_json("[\"horizontal-1\",\"length-1\"]"),"constraint order");
    tc_fields(tc_get(records,"0/constraint"),"{\"type\":\"horizontal\"}");
    tc_fields(tc_get(records,"1/constraint"),"{\"type\":\"lineLength\",\"value\":125.125}");
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("125.125 mm   DOF 2");
    let img=ui_frame("constrained-line.png");
    let x=0;let lo=640;let hi=0;let samples=0;let y=80;
    while y<640 {
        let i=0;
        while i<960 {
            let c=tc_pixel(img,i,y);
            if c==0xffb045 || c==0x91713e || c==0x8a6733 || c==0x8a6633 {
                if c==0xffb045 {samples=samples+4;}else {samples=samples+2;}
                if i>x {x=i;}
                if y<lo {lo=y;}if y>hi {hi=y;}
            }
            i=i+1;
        }
        y=y+1;
    }
    image_free(img);ft_require(samples>2000,"selected line spans over 500 pixels");
    x=x-3;y=(lo+hi)/2;
    ui_drag(1,x,y,x-60,y-40);
    ui_save();
    tc_expect(ui_nodes(path),saved,"locked line cannot be dragged");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    // Remove only the length constraint and repeat the same gesture.
    let free=tc_document(path);let nodes=ui_item_nodes(free,0);
    tc_remove(nodes,pc_find(nodes,"length-1"));
    path=tc_write(tc_path("Horizontal line.pcad"),j_encode(free));
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("125.125 mm   DOF 3");
    ui_cancel_drag(1,x,y,x-60,y-40,"Dragging endpoint");
    ui_verify("Drag cancelled");
    ui_drag(1,x,y,x-60,y-40);
    ui_save();
    let line=tc_one(ui_nodes(path),"type","sketchLine");
    tc_expect(j_get(line,"p0"),ui_point(-50,20),"fixed starting point");
    ui_length(tc_get(line,"p1/y"),20,0);
    let pos=tc_num(tc_get(line,"p1/x"));
    ft_gt(pos,-50000000,"endpoint to the right of start");ft_lt(pos,75125000,"length shortened");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(ui_nodes(path),nodes,"undo restored unlocked line");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_constrained_plate_variables_and_expression_editing() {
    let path=tc_path("Constrained plate.pcad");
    ui_copy(ui_cad("constrained-plate"),path);
    ui_open(path,"selects a dimension",0);
    ui_click(411,55);
    ui_verify("bottom   20 mm   DOF 0");
    ui_click(480,55);
    ui_verify("New variable");
    ui_type("w = 1 in");
    ui_key("Return");
    ui_verify("Variables updated");
    ui_save();
    let sketch=tc_one(ui_nodes(path),"type","sketch");
    tc_expect(j_get(sketch,"variables"),tc_json("[{\"name\":\"w\",\"kind\":\"length\",\"expression\":\"1 in\"}]"),"inch variable");
    ui_key("F2");
    ui_type("#w + 6.725 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let package=ui_suffix(path,".3mf");
    let reference=tc_path("reference-constrained-plate.3mf");
    geo_export(path,reference);
    geo_compare_packages(package,reference);
    geo_volume(ui_body(package),1606250000,1000);
    ui_click(411,55);
    ui_verify("bottom   32.125 mm   DOF 0");
    ui_shot("constrained-plate.png");
    ui_key("F2");
    ui_verify("Set value");
    ui_shot("line-expression.png");
    ui_key("End");
    ui_type(" + 1 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("32.125 mm");
    ui_key("F3");
    ui_verify("Clear to delete");
    ui_type("w = 2 cm");
    ui_key("Return");
    ui_verify("Variables updated");
    ui_save();
    let nodes=ui_nodes(path);sketch=tc_one(nodes,"type","sketch");
    tc_expect(j_get(sketch,"variables"),tc_json("[{\"name\":\"w\",\"kind\":\"length\",\"expression\":\"2 cm\"}]"),"centimeter variable");
    tc_fields(pc_find(j_get(sketch,"relations"),"width"),"{\"expression\":\"#w + 6.725 mm\",\"value\":26.725}");
    tc_expect(tc_get(pc_find(nodes,"top"),"p0/x"),tc_json("26.725"),"updated X coordinate");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}
