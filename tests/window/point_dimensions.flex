import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn point_handle(img,x0,x1,filled) {
    let count=0;let sx=0;let sy=0;let y=76;
    while y<image_height(img) {
        let x=x0;
        while x<x1 {
            if tc_pixel(img,x,y)==0x8fd9b8 {sx=sx+x;sy=sy+y;count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    ft_require(count>=20 && count<=100,"single point marker");
    let cx=(sx+count/2)/count;let cy=(sy+count/2)/count;
    ft_eq(tc_pixel(img,cx,cy)==0x8fd9b8,filled,"construction markers have a hollow center");
    return cg_v(cx,cy,count);
}

fn test_place_sketch_and_construction_points() {
    let path=tc_path("Placed points.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_click(576,20);
    ui_click(589,55);
    ui_verify("Click to place a sketch point");
    ui_click(410,310);
    ui_verify("Point added");
    ui_click(647,55);
    ui_verify("Click to place a construction point");
    ui_click(550,400);
    ui_key("Control_L+z");
    ui_key("Control_L+y");
    ui_save();
    let nodes=ui_nodes(path);let dots=ui_primitives(path,2);
    let first=tc_at(dots,0);let second=tc_at(dots,1);
    tc_fields(first,"{\"type\":\"point\"}");ft_ok(!tc_equal(j_get(first,"construction"),j_new(5,1)),"ordinary point");
    tc_fields(second,"{\"type\":\"point\",\"construction\":true}");
    ft_ok(!m_eq(j_string(first,"id"),j_string(second,"id")),"distinct point IDs");
    ft_lt(tc_num(tc_get(first,"center/x")),tc_num(tc_get(second,"center/x")),"point order");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("New distance to measure sketch points");
    ui_pointer(30,200);ui_sync(120);
    let img=ui_frame("placed-points.png");
    let a=point_handle(img,0,480,1);let b=point_handle(img,480,960,0);
    image_free(img);let x=load64(a);let y=load64(a+8);
    ui_cancel_drag(1,x,y,x+52,y+50,"Dragging sketch point");
    ui_save();tc_expect(ui_nodes(path),nodes,"cancelled point drag");
    ui_drag(1,x,y,x+52,y+50);
    let moved=ui_save_nodes(path);
    ft_ok(!tc_equal(ui_center(moved,j_string(first,"id")),j_get(first,"center")),"point moved");
    tc_expect(tc_last(moved),tc_last(nodes),"other point unchanged");
    ui_key("Control_L+z");
    ui_key("n");
    ui_key("x");
    ui_click(x,y);ui_click(load64(b),load64(b+8));
    ui_verify("native-distance-1   X distance");
    ui_key("F2");
    ui_type("22 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    let placed=ui_primitives(path,2);let dimension=tc_at(ui_relations(ui_nodes(path)),0);
    tc_expect(j_get(dimension,"a"),cg_j_text(tc_json("{\"point\":\"center\"}"),"entityId",j_string(first,"id")),"first point anchor");
    tc_expect(j_get(dimension,"b"),cg_j_text(tc_json("{\"point\":\"center\"}"),"entityId",j_string(second,"id")),"second point anchor");
    tc_expect(tc_at(placed,0),first,"first point held");
    ft_eq(tc_num(tc_get(placed,"1/center/x")),tc_num(tc_get(first,"center/x"))+22000000,"22 mm between points");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn rightmost(img,y0,y1,color) {
    let x=image_width(img)-1;
    while x>=0 {
        let y=y1-1;
        while y>=y0 {
            let c=tc_pixel(img,x,y);
            if c==color || (color==0x8fd9b8 && (c==0x527b6c || c==0x527b6d)) {return cg_v(x,y,0);}
            y=y-1;
        }
        x=x-1;
    }
    ft_require(0,"missing visible sketch anchor");return 0;
}

fn test_point_distances_and_reference_anchors() {
    let path=tc_path("Point dimensions.pcad");
    ui_copy(tc_fixture("dimensions.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("50.8 mm   DOF 3");
    ui_key("d");
    ui_verify("Reference Distance   31.622777 mm");
    ui_key("F2");
    ui_verify("Reference distance is measured");
    ui_key("d");
    ui_verify("X distance   -40.8 mm");
    ui_key("F2");
    ui_type("-32 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("X distance   -40.8 mm");
    ui_key("Control_L+y");
    ui_verify("X distance   -32 mm");
    ui_key("r");
    ui_verify("Reference X distance   -32 mm   DOF 4");
    ui_key("r");
    ui_verify("X distance   -32 mm   DOF 3");
    ui_key("F3");
    ui_verify("Clear to delete");
    ui_type("w = 2 cm");
    ui_key("Return");
    ui_verify("Variables updated");
    ui_save();
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    let nodes=ui_nodes(path);let center=ui_center(nodes,"point");
    tc_expect(center,tc_json("{\"x\":8,\"y\":24.6}"),"point location");
    let rels=ui_relations(nodes);
    tc_expect(j_get(pc_find(rels,"len"),"labelPosition"),ui_point(25,-12),"label position");
    tc_fields(pc_find(rels,"oy"),"{\"expression\":\"#w + 4.6 mm\"}");
    ui_distance(center,ui_point(0,0),tc_num(j_get(pc_find(rels,"dist"),"value")),1);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_key("d");
    ui_verify("Reference Distance");
    ui_key("d");
    ui_key("d");
    ui_verify("Y distance   24.6 mm   DOF 3");
    let img=ui_frame("point-distance.png");
    let upper=rightmost(img,80,320,0xffb045);let lower=rightmost(img,320,640,0x8fd9b8);
    image_free(img);
    let point_x=load64(upper);let point_y=load64(upper+8);
    let end_x=load64(lower);let end_y=load64(lower+8);
    ui_key("n");
    ui_verify("Pick first anchor");
    ui_key("y");
    ui_key("r");
    ui_click(end_x,end_y);
    ui_verify("Y reference distance   Pick second anchor");
    ui_click((point_x-2),(point_y-2));
    ui_verify("native-distance-1   Reference Y distance   24.6 mm");
    ui_save();
    nodes=ui_nodes(path);
    tc_fields(pc_find(ui_relations(nodes),"native-distance-1"),"{\"a\":{\"entityId\":\"line\",\"point\":\"p1\"},\"b\":{\"entityId\":\"point\",\"point\":\"center\"}}");
    ui_key("Delete");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(ui_nodes(path),nodes,"undo restored point dimension");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}
