import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_fastened_vertex_and_edge_to_rim() {
    let path=tc_path("topology-mate.pcad");
    let fixture=ui_fixture("topology-mate.pcad");ui_copy(fixture,path);
    ui_open(path,"Assembly opened",0);
    ui_key("3");
    ui_verify("Top view");
    let img=ui_frame("topology-top.png");let mid=image_height(img)/2;
    let spans=ui_spans(img,mid,100,16);ft_require_eq(cg_count(spans),2,"one plate and one pin");
    let plate=cg_at(spans,0);let pin=cg_at(spans,1);
    let edge_x=load64(plate+16);let edge_y=100;
    while edge_y<mid && !ui_filled(img,edge_x,edge_y) {edge_y=edge_y+1;}
    ft_require(edge_y<mid,"top edge of plate");image_free(img);
    let vertex=1;
    while vertex>=0 {
        if vertex {ui_click(load64(plate)-1,edge_y-1);ui_verify("Selected Plate   |   Vertex");}
        else {ui_click(edge_x,edge_y);ui_verify("Selected Plate   |   Edge");}
        ui_pointer(load64(pin+8)+1,mid);ui_sync(0);
        ui_key("j");
        ui_verify("Curved edge selected   |   Choose a mate type");
        if !vertex {ui_shot("assembly-rim-mate.png");}
        ui_key("1");
        ui_verify("Created mate   fasten");
        ui_key("Control_L+s");
        ui_verify("Saved");
        let connectors=j_get(ui_assembly(path),"connectors");
        ft_require_eq(cg_j_count(connectors),2,"pair of connectors");
        tc_fields(tc_at(connectors,0),"{\"instanceId\":\"plate\"}");
        tc_fields(tc_at(connectors,1),"{\"instanceId\":\"pin\"}");
        let a=tc_get(connectors,"0/position");let b=tc_get(connectors,"1/position");
        let x=cg_abs(tc_num(j_get(a,"x")));let y=cg_abs(tc_num(j_get(a,"y")));
        ft_ok((x==20000000 && y==vertex*20000000) || (y==20000000 && x==vertex*20000000),"plate corner or edge midpoint");
        ui_length(j_get(a,"z"),10,0);
        ui_length(j_get(b,"x"),0,99);ui_length(j_get(b,"y"),0,99);ui_length(j_get(b,"z"),5,0);
        if vertex {
            ui_key("Control_L+z");
            ui_key("Control_L+s");
            ui_verify("Saved");
            tc_expect(j_get(tc_document(path),"items"),j_get(tc_load(fixture),"items"),"undo restored original assembly");
        }
        vertex=vertex-1;
    }
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("topology-cli.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}
