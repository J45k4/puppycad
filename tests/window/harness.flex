import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn routed_sensor(angle,placement) {
    let doc=tc_load(tc_fixture("sensor-unit.pcad"));
    tc_set(doc,"assembly/mates/1/value",j_number(angle));
    let wiring=tc_get(doc,"electrical/harness");
    tc_set(wiring,"cables/0/jacket",tc_json("{\"breakouts\":[{\"id\":\"opening\",\"position\":[36,20,9]},{\"id\":\"closing\",\"position\":[59,20,9]}],\"guides\":[{\"id\":\"clip\",\"position\":[47,24,9]}],\"lead_mm\":2,\"bend_radius_mm\":3,\"allowance_mm\":3,\"diameter_mm\":3.4,\"clearance_mm\":0.25,\"cut_length_mm\":40}"));
    tc_update(tc_get(wiring,"wires/0/route"),"{\"jacket_direction\":\"forward\",\"branches\":[[],[]]}");
    tc_set(wiring,"splices",tc_json("[{\"id\":\"inspection-splice\",\"name\":\"Inspection splice\"}]"));
    tc_set(wiring,"splices/0/placement",tc_json(placement));
    return doc;
}

// Include half-covered wire and jacket samples over the green board.
// Four-sample antialiasing mixes thin routes with the lit surface beneath
// them. Use the actual PCB or lid shade for the partially covered pixels.
fn route_blend(ink,surface,coverage) {
    let c=0;let shift=0;
    while shift<24 {
        let a=(ink>>shift)&255;let b=(surface>>shift)&255;
        c=c|(((coverage*a+(4-coverage)*b+2)/4)<<shift);
        shift=shift+8;
    }
    return c;
}

fn route_count(img,color) {
    let count=tc_count_pixels(img,300,170,700,480,color,1);
    if color==0xe07a1a || color==0x267ab8 {
        let pcb=tc_pixel(img,405,307);
        count=count+tc_count_pixels(img,300,170,700,480,route_blend(color,pcb,2),1)
            +tc_count_pixels(img,300,170,700,480,route_blend(color,pcb,3),1);
    }
    if color==0x8c30ad {count=tc_count_pixels(img,300,170,700,480,color,36);}
    return count;
}

fn test_routed_sensor_wires_jacket_and_splice() {
    let path=tc_path("Routed sensor.pcad");
    let routed=routed_sensor(90,"{\"instance_id\":\"base\",\"datum_id\":\"sensor-seat\",\"position\":[-7,17,5]}");
    tc_write(path,j_encode(routed));
    ui_open(path,"PCAD design opened",0);
    ui_key("3");
    ui_verify("Top view");
    let img=ui_frame("sensor-harness.png");
    ft_ge(route_count(img,0xe07a1a),15,"wire");ft_ge(route_count(img,0x267ab8),25,"jacket");
    ft_ge(route_count(img,0x8c30ad),3,"splice");
    ft_ge(tc_count_pixels(img,300,170,700,480,0xe07a1a,1),8,"solid wire samples");
    ft_ge(tc_count_pixels(img,300,170,700,480,0x267ab8,1),16,"solid jacket samples");
    ft_gt(route_count(img,0x869ba5),1000,"enclosure");ft_gt(route_count(img,0x3f9971),1000,"PCB");
    image_free(img);
    ui_clicks(485,310,1,2);
    ui_verify("Isolated");
    img=ui_frame(0);
    ft_eq(route_count(img,0xe07a1a)+route_count(img,0x267ab8)+route_count(img,0x8c30ad),0,"routes hidden during isolation");
    image_free(img);
    ui_key("F11");
    ui_verify("Showing all parts");
    ui_pointer(150,110);ui_sync(120);img=ui_frame("restored-harness.png");
    ft_gt(route_count(img,0xe07a1a),0,"wire restored");ft_gt(route_count(img,0x267ab8),0,"jacket restored");
    ft_gt(route_count(img,0x8c30ad),0,"splice restored");image_free(img);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn splice_mask(name) {
    let img=ui_frame(name);let mask=m_take(400*280);let count=0;let y=180;
    while y<460 {
        let x=300;
        while x<700 {
            let c=tc_pixel(img,x,y);
            let present=tc_color_near(c,0x8c30ad,36);
            if !present && (c>>16)>((c>>8)&255)+20 {
                present=tc_color_near(c,route_blend(0x8c30ad,tc_pixel(img,x-3,y),2),3)
                    || tc_color_near(c,route_blend(0x8c30ad,tc_pixel(img,x+3,y),2),3);
            }
            count=count+present;
            // Compare fully covered pixels. The selected lid changes the color of boundary samples.
            store8(mask+(y-180)*400+x-300,c==0x8c30ad);
            x=x+1;
        }
        y=y+1;
    }
    ft_gt(tc_count_pixels(img,300,180,700,460,0x8c30ad,0),0,"opaque splice center");
    image_free(img);ft_ge(count,3,m_cat("visible splice in ",name));return mask;
}

fn test_splice_tracks_lid_and_cancel_restores_pixels() {
    let routed=routed_sensor(46,"{\"instance_id\":\"lid\",\"position\":[50,28,4]}");
    let path=tc_write(tc_path("Sensor lid.pcad"),j_encode(routed));
    ui_open(path,"PCAD design opened",0);
    ui_key("o");
    ui_verify("Perspective");
    ui_click(470,305);ui_verify("Selected Enclosure lid");
    let initial=splice_mask("hinge-harness.png");
    ui_drag_begin(1,470,305);ui_pointer(493,261);ui_sync(140);ui_verify("Dragging hinge");
    let moved=splice_mask("hinge-harness-preview.png");let i=0;let overlap=0;
    while i<400*280 {overlap=overlap+(load8(moved+i)&load8(initial+i));i=i+1;}
    ft_eq(overlap,0,"drag moved splice away from initial position");
    ui_key("Escape");ui_drag_end(1);ui_verify("Drag cancelled");
    ft_ok(tc_bytes_same(splice_mask("hinge-harness-restored.png"),initial,400*280),"restored splice mask");
    tc_expect(tc_document(path),routed,"cancel preserved harness");
    ui_key("Escape");
    ui_closed();
    return 0;
}
