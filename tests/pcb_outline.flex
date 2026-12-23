import "support/live.flex";

fn before_all() {return live_setup("1100x800x24");}
fn after_all() {return live_cleanup();}

fn test_concave_board_and_copper_are_not_filled_across_the_notch() {
    live_action("{\"op\":\"set_board_outline\",\"width\":60,\"height\":40,\"thickness\":1.6}");
    live_action("{\"op\":\"add_net\",\"name\":\"BIAS\"}");
    // The winding of the zone is opposite to that of Edge.Cuts.
    live_action("{\"op\":\"add_copper_zone\",\"net\":\"BIAS\",\"layer\":\"F.Cu\",\"outline\":[[2,2],[2,38],[17,38],[17,15],[43,15],[43,38],[58,38],[58,2]]}");
    live_save();
    let doc=live_unpack("rectangle.json");
    tc_set(doc,"electrical/boards/0/outline",tc_json("[[0,0],[60,0],[60,40],[41,40],[41,17],[19,17],[19,40],[0,40]]"));
    tc_set(doc,"electrical/boards/0/holes",tc_json("[{\"id\":\"h1\",\"at\":[5,1.2],\"diameter\":1}]"));
    live_close();
    live_open(tc_convert("--pack",tc_write(tc_path("notch.json"),j_encode(doc)),tc_path("notch.pcad")));
    live_action("{\"op\":\"open_pcb\",\"view\":\"2d\",\"open\":true,\"fit\":true,\"visibleLayers\":\"all\"}");
    let flat=tc_image_read(live_shot("pcb-outline-2d.png","{}",2000));
    let x=image_width(flat);let y=image_height(flat);
    ft_gt(tc_count_pixels(flat,x/3,y/3,x/2,y/2,0x143225,0),100,"green left branch");
    ft_gt(tc_count_pixels(flat,x/3,y/3,x/2,y/2,0x983034,0),20,"copper on the left branch");
    let mid=x*5/8;
    ft_eq(tc_count_pixels(flat,mid-20,y/3,mid+20,y/2,0x143225,0),0,"no substrate in notch");
    ft_eq(tc_count_pixels(flat,mid-20,y/3,mid+20,y/2,0x983034,0),0,"no copper in notch");
    image_free(flat);
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"top\",\"visibleLayers\":\"all\"}");
    let top=tc_image_read(live_shot("pcb-outline-3d.png","{\"ortho\":true,\"clean\":true}",2000));
    let w=image_width(top);let h=image_height(top);
    let background=tc_pixel(top,4,4);
    ft_ok(tc_color_near(tc_pixel(top,w/2,h*2/5),background,2),"3D notch remains open");
    ft_ok(!tc_color_near(tc_pixel(top,w/2,h*3/5),background,2),"solid bridge below notch");
    image_free(top);
    live_action("{\"op\":\"sync_pcb_to_3d\",\"open\":\"part\",\"name\":\"Notched\"}");
    live_save();
    let part=tc_one(j_get(live_unpack("synced.json"),"items"),"name","Notched");
    let nodes=tc_get(part,"data/cad/nodes");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchLine")),8,"synchronised perimeter");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchPrimitive")),1,"retained drill");
    ft_eq(cg_j_count(tc_select(nodes,"type","extrude")),1,"one substrate");
    return 0;
}

fn test_sync_rejects_drilling_the_notch_and_keeps_a_rectangle_editable() {
    live_close();
    live_open(tc_path("board2.pcad"));
    live_action("{\"op\":\"set_board_outline\",\"width\":60,\"height\":40,\"thickness\":1.6}");
    live_save();
    let doc=live_unpack("outline2.json");
    tc_set(doc,"electrical/boards/0/outline",tc_json("[[0,0],[60,0],[60,40],[41,40],[41,17],[19,17],[19,40],[0,40]]"));
    tc_set(doc,"electrical/boards/0/holes",tc_json("[{\"id\":\"h1\",\"at\":[30,30],\"diameter\":2.4}]"));
    live_close();
    live_open(tc_convert("--pack",tc_write(tc_path("outside.json"),j_encode(doc)),tc_path("outside.pcad")));
    let before=live_doc();
    let invalid=tc_json("{\"ops\":[{\"op\":\"sync_pcb_to_3d\",\"name\":\"Invalid\"}]}");
    let rejected=rpc_tool(live_client,"cad_apply",invalid);
    ft_ok(j_value(j_get(rejected,"isError")),"reject a mounting hole in empty space");
    tc_expect(live_doc(),before,"rejected sync leaves project unchanged");
    live_close();
    tc_set(doc,"electrical/boards/0/outline",tc_json("[[60,40],[60,0],[0,0],[0,40]]"));
    live_open(tc_convert("--pack",tc_write(tc_path("reverse.json"),j_encode(doc)),tc_path("reverse.pcad")));
    live_action("{\"op\":\"sync_pcb_to_3d\",\"open\":\"part\",\"name\":\"Reversed\"}");
    live_save();
    let part=tc_one(j_get(live_unpack("reverse-synced.json"),"items"),"name","Reversed");
    let nodes=tc_get(part,"data/cad/nodes");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchLine")),0,"no unnecessary edges");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchCornerRectangle")),1,"one editable rectangle");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchPrimitive")),1,"one drill");
    return 0;
}
