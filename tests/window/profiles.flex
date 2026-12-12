import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn construction_flags(path,expected) {
    let row=pc_first(ui_save_nodes(path));let flags=j_array();
    while row {
        if m_eq(j_string(row,"sketchId"),"native-sketch-1") && ft_p_starts(j_string(row,"type"),"sketch") {
            let flag=j_value(j_get(row,"construction")) || j_value(tc_get(row,"primitive/construction"));
            j_add(flags,0,j_new(5,flag));
        }
        row=load64(row+24);
    }
    return tc_expect(flags,tc_json(expected),"construction flags");
}

fn construction_dashes(img,y) {
    let x=442;let prev=0;let changes=0;
    while x<518 {
        let color=tc_pixel(img,x,y);
        let blue=color==0x3894bd || tc_color_near(color,0x26596f,1);
        if x>442 && blue!=prev {changes=changes+1;}
        x=x+1;prev=blue;
    }
    return changes;
}

fn test_construction_toggle_and_dashed_geometry() {
    let path=tc_path("Construction plate.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_click(400,398);
    ui_click(560,318);
    ui_key("c");
    ui_click(480,358);
    ui_click(496,358);
    ui_key("l");
    ui_click(440,334);
    ui_click(520,334);
    ui_key("w");
    ui_verify("Pick sketch geometry, then Apply");
    ui_click(460,334);
    ui_verify("1 selected");
    ui_key("Return");
    ui_verify("Construction geometry");
    ui_key("w");
    ui_click(460,334);
    ui_click(496,358);
    ui_verify("2 selected");
    ui_click(496,358);
    ui_verify("1 selected");
    ui_click(496,358);
    ui_click(50,56);
    ui_verify("Construction geometry");
    construction_flags(path,"[false,true,true]");
    ui_key("Control_L+z");
    construction_flags(path,"[false,false,true]");
    ui_key("Control_L+y");
    construction_flags(path,"[false,true,true]");
    ui_key("w");
    ui_click(400,358);
    ui_key("Escape");
    ui_verify("Construction edit cancelled");
    construction_flags(path,"[false,true,true]");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_capture("construction-geometry.png",1,-1,0x77a382);
    let img=tc_image_read(ui_output("construction-geometry.png"));
    let blue=tc_count_pixels(img,390,305,570,415,0x3894bd,0);
    blue=blue+tc_count_pixels(img,390,305,570,415,0x26596f,1)/2;
    ft_gt(blue,80,"blue construction geometry");
    ft_ok(construction_dashes(img,334)>=10 || construction_dashes(img,333)>=10,"dashed centerline");
    image_free(img);
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("construction-cli.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    let objects=j_get(geo_package(reference),"bodies");
    ft_eq(cg_j_count(objects),1,"construction geometry omitted");
    geo_volume(pc_first(objects),8000000000,1000);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_centered_rectangle_and_circle() {
    let path=tc_path("Centered plate.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_key("Shift_L+t");
    ui_verify("Click the rectangle center");
    ui_click(480,358);
    ui_verify("Click a side midpoint");
    ui_click(540,278);
    ui_verify("Click to set the perpendicular height");
    ui_pointer(448,334);
    ui_sync(180);
    ui_capture("centered-rectangle-preview.png",1,-1,0x77a382);
    ui_click(510,318);
    ui_verify("nonzero width and height");
    ui_click(448,334);
    ui_verify("Curve added");
    ui_click(255,55);
    ui_verify("Click one end of the diameter");
    ui_click(464,358);
    ui_verify("Click the opposite end of the diameter");
    ui_click(464,358);
    ui_verify("Choose distinct ends of the diameter");
    ui_click(496,358);
    ui_verify("Curve added");
    ui_key("F8");
    ui_verify("Width 50 mm");
    ui_key("F2");
    ui_type("60");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Escape");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    let shapes=ui_primitives(path,2);
    tc_fields(tc_at(shapes,0),"{\"width\":60,\"height\":20,\"rotation\":53.130102,\"center\":{\"x\":0,\"y\":0}}");
    tc_fields(tc_at(shapes,1),"{\"center\":{\"x\":0,\"y\":0},\"radius\":4}");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("centered-rectangle-cli.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_copy(path,ui_output("centered-plate.pcad"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_polygon_and_slot() {
    let path=tc_path("Polygon and slot.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_key("Shift_L+g");
    ui_verify("Click the polygon center");
    ui_click(480,358);
    ui_verify("Click a vertex");
    ui_click(540,278);
    ui_verify("Curve added");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("2");
    ui_key("Return");
    ui_verify("Enter a whole number of sides from 3 to 64");
    ui_key("Control_L+a");
    ui_type("8");
    ui_key("Return");
    ui_verify("Profile updated");
    ui_key("Shift_L+s");
    ui_verify("Click the first cap center");
    ui_click(456,358);
    ui_verify("Click the second cap center");
    ui_click(504,358);
    ui_verify("Click a side wall");
    ui_pointer(480,346);
    ui_sync(150);
    ui_capture("polygon-slot-preview.png",1,-1,0x77a382);
    ui_click(480,358);
    ui_verify("Choose a side wall away from the slot axis");
    ui_click(480,346);
    ui_verify("Curve added");
    ui_key("F8");
    ui_verify("Radius 25 mm   DOF 9");
    ui_key("F2");
    ui_type("24");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Escape");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",1);
    ui_click(50,125);
    ui_type("native-entity-2");
    ui_key("Return");
    ui_click(99,211);
    ui_verify("Selected Slot");
    ui_click(76,615);
    ui_verify("Set value");
    ui_type("8");
    ui_key("Return");
    ui_verify("Profile updated");
    ui_key("Control_L+z");
    ui_key("Control_L+y");
    ui_verify("|  Sketch");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    let shapes=ui_primitives(path,2);
    tc_fields(tc_at(shapes,0),"{\"radius\":24,\"sides\":8,\"rotation\":53.130102}");
    tc_fields(tc_at(shapes,1),"{\"width\":8,\"arcSegments\":48,\"from\":{\"x\":-6,\"y\":0},\"to\":{\"x\":6,\"y\":0}}");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("polygon-slot-cli.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_copy(path,ui_output("polygon-slot.pcad"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
