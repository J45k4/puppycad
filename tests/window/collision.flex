import "../support/window-checks.flex";
import "../support/live.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn blocks(path) {return tc_get(tc_document(path),"items/1/data");}
fn block(path,index) {return tc_row(blocks(path),"instances",index);}
fn translation(instance,axis) {return tc_num(j_get(tc_get(instance,"transform/translation"),axis));}

fn block_delta(before,after,id) {
    let a=pc_find(j_get(before,"instances"),id);
    let b=pc_find(j_get(after,"instances"),id);
    return translation(b,"y")-translation(a,"y");
}

fn block_mate(col_path,mx,expected_prompt,expected_kind,b1x,b1y,b2x2,b2y2) {
    ui_click(mx,55);
    ui_verify(expected_prompt);
    ui_click(b1x,b1y);
    ui_verify("Pick on the second instance");
    ui_click(b2x2,b2y2);
    ui_verify("preview");
    let fastened=m_eq(expected_kind,"fasten");
    if fastened {
        ui_key("f");
        ui_verify("preview");
    }
    ui_key("Return");ui_verify(m_cat("Created mate   ",expected_kind));
    if fastened {
        ui_save();let before=blocks(col_path);
        let ma=j_value(tc_get(before,"mates/0/a/instanceId"));
        let mb=j_value(tc_get(before,"mates/0/b/instanceId"));
        ui_drag(1,b1x,b1y,b1x,(b1y-80));
        ui_verify("Moved");
        ui_key("Control_L+s");
        ui_verify("Saved");
        let after=blocks(col_path);let dy=block_delta(before,after,ma);
        ft_gt(cg_abs(dy),10000000,"moved fastened block by more than 10 mm");
        ft_lt(cg_abs(dy-block_delta(before,after,mb)),10000,"fastened blocks move together");
        let p=pc_first(j_get(before,"instances"));
        while p {
            let id=j_string(p,"id");
            if !m_eq(id,ma) && !m_eq(id,mb) {ft_lt(cg_abs(block_delta(before,after,id)),10000,"other blocks stationary");}
            p=load64(p+24);
        }
        ui_key("Control_L+z");
        tc_wait(150);
    }
    ui_key("Control_L+z");
    tc_wait(150);
    return 0;
}

fn zoom_and_light(b2x2,b2y2) {
    let before=ui_frame("zoom-before.png");
    let nz=cg_count(ui_green_points(before,270,4,3));
    ui_clicks(b2x2,b2y2,4,12);
    let img=ui_await_view(before,0,800,"zoom-closeup.png");image_free(before);
    let points=ui_green_points(img,270,4,3);
    ft_gt(cg_count(points),nz*2,"cursor zoom enlarges the blocks");
    let seen=ft_p_zero(m_take(256),256);let count=0;let lo=255;let hi=0;let i=0;
    while i<cg_count(points) {
        let p=cg_at(points,i);let c=tc_pixel(img,load64(p),load64(p+8));
        let lum=((c>>16)*3+((c>>8)&255)*6+(c&255))/10;
        if !load8(seen+lum) {count=count+1;store8(seen+lum,1);}
        if lum<lo {lo=lum;}if lum>hi {hi=lum;}
        i=i+1;
    }
    image_free(img);ft_gt(count,2,"studio shading levels");ft_gt(hi-lo,19,"face lighting contrast");
    ui_key("Home");
    ui_verify("View fitted");
    return 0;
}

fn block_appearance(col_path) {
    ui_clicks(90,368,3,1);
    tc_wait(150);
    ui_click(110,457);
    ui_verify("Properties:");
    ui_click(460,198);
    ui_verify("Material: Brass");
    ui_save();
    tc_fields(block(col_path,1),"{\"material\":\"brass\",\"color\":\"#cca858\"}");
    ui_click(291,363);
    ui_verify("Color: #cf4d4d");
    ui_save();
    tc_fields(block(col_path,1),"{\"material\":\"brass\",\"color\":\"#cf4d4d\"}");
    let img=ui_frame("props-red-occ.png");let y=176;let red=0;
    while y<image_height(img)-20 {
        let x=550;
        while x<image_width(img)-60 {
            let c=tc_pixel(img,x,y);let r=c>>16;
            if r>((c>>8)&255)+40 && r>120 {red=red+1;}
            x=x+4;
        }
        y=y+4;
    }
    image_free(img);ft_gt(red,20,"crimson occurrence visible");
    ui_click(330,435);
    ui_verify("Reset appearance to part");
    ui_save();
    let reset=block(col_path,1);ft_ok(!j_get(reset,"color") && !j_get(reset,"material"),"restore inherited appearance");
    ui_key("Escape");
    ui_verify("Properties closed");
    img=ui_frame("asm-rmenu-scan.png");let points=ui_green_points(img,280,4,3);image_free(img);
    let center=cg_at(points,cg_count(points)/2);let rx=load64(center);let ry=load64(center+8);
    ui_clicks(rx,ry,3,1);
    ui_verify("Replace part");
    ui_click((rx+40),(((ry+1)+(3*26))+13));
    ui_verify("Properties:");
    ui_key("Escape");
    ui_verify("Properties closed");
    return 0;
}

fn collision_bridge() {
    ui_click(172,55);
    ui_click(200,145);
    ui_verify("Save as binary");
    ui_type("collision-bin");
    ui_key("Return");
    ui_verify("Saved binary: collision-bin.pcad");
    let bin_dst=tc_path("collision-bin.pcad");
    ft_ok(ft_p_starts(tc_read(bin_dst),"PCAD"),"binary file header");
    let insp=ft_proc_stdout(tc_run(ft_vec_push(tc_cmd("--inspect"),bin_dst),0));
    ft_str_has(insp,"[META v1]","metadata");ft_str_has(insp,"[IR01 v1]","document");ft_str_has(insp,"[MESH v1]","mesh");
    ft_eq(cg_j_count(j_get(blocks(bin_dst),"instances")),3,"binary roundtrip");
    ft_ok(ft_exists(ft_getenv("PUPPYCAD_LIVE_SOCK")),"live Unix socket");
    tc_fields(tc_output(live_cmd("status"),0),"{\"ok\":true,\"mode\":\"assembly\"}");
    let ops="[{\"op\":\"set_appearance\",\"target\":\"collision 2\",\"material\":\"copper\"}]";
    tc_fields(tc_output(ft_vec_push(live_cmd("apply"),ops),0),"{\"ok\":true,\"applied\":1}");
    let query=tc_output(live_cmd("query"),0);
    ft_ok(tc_find(j_get(query,"objects"),"material","copper"),"live edit in query");
    let png=ui_output("live-bridge-shot.png");
    tc_fields(tc_output(ft_vec_push(live_cmd("screenshot"),png),0),"{\"ok\":true}");
    image_free(tc_image_read(png));
    let bridge=rpc_open(ft_vec_push(ft_vec_new(),"mcp/puppycad_mcp.py"));
    rpc_init(bridge);let tools=j_get(rpc_request(bridge,"tools/list",0),"tools");
    ft_eq(cg_j_count(tools),10,"compatibility tools including cad_check_requirements and cad_analyze");
    let analysis=tc_named(tools,"cad_analyze");
    ft_str_has(j_encode(tc_get(analysis,"inputSchema/properties/kind/enum")),"vehicle","vehicle study in compatibility MCP schema");
    tc_fields(rpc_call(bridge,"cad_status",0),"{\"ok\":true}");rpc_close(bridge);
    tc_run(live_cmd("undo"),0);
    ui_click(172,55);
    ui_click(200,145);
    ui_verify("Save as JSON");
    ui_key("Return");
    ui_verify("Saved JSON: collision-bin.json");
    let json_dst=tc_path("collision-bin.json");
    ft_eq(cg_j_count(tc_get(tc_load(json_dst),"items/1/data/instances")),3,"JSON roundtrip");
    ft_ok(!tc_find(tc_get(tc_load(json_dst),"items/1/data/instances"),"material","copper"),"undo removed live appearance");
    return 0;
}

fn test_collision_stops_mates_appearance_and_live_binary_roundtrip() {
    let col_path=tc_path("collision.json");
    ui_open(col_path,"Click two rectangle corners",1);
    ui_click(460,320);
    ui_click(620,440);
    ui_verify("Sketch edited");
    ui_key("x");
    ui_verify("Extrusion");
    ui_key("Return");
    ui_verify("Extrusion 1");
    ui_key("Shift_L+a");
    ui_verify("Assembly 1");
    ui_key("i");
    ui_verify("Inserted");
    ui_key("i");
    ui_verify("Inserted");
    ui_key("3");
    ui_verify("Top view");
    ui_save();
    ft_eq(load8(tc_read(col_path)),123,"JSON format");
    let initial=blocks(col_path);
    let width=translation(tc_row(initial,"instances",1),"x")-translation(tc_row(initial,"instances",0),"x")-10000000;
    ft_eq(ui_pixel("collision-bar-on.png",891,66),0x8fd9b8,"collision indicator");
    let img=ui_frame("collision-top.png");let points=ui_green_points(img,270,3,0);image_free(img);
    let lo=960;let hi=0;let i=0;
    while i<cg_count(points) {
        let x=load64(cg_at(points,i));if x<lo {lo=x;}if x>hi {hi=x;}i=i+1;
    }
    let a=ui_green_center(points,0,(lo+hi)/2);let b=ui_green_center(points,(lo+hi)/2,960);
    let b1x=load64(a);let b1y=load64(a+8);
    ui_drag_begin(1,load64(b),load64(b+8));ui_pointer(b1x,b1y);ui_sync(130);ui_verify("Contact");ui_drag_end(1);
    ui_verify("Moved");
    ui_save();
    ft_ok(cg_abs(translation(block(col_path,1),"x")-width)<=500000,"stopped at contact");
    ui_drag(1,80,160,b1x,b1y);
    ui_verify("Inserted Part 1 into Assembly 1");
    ui_save();
    let third=block(col_path,2);
    ft_ok(cg_abs(translation(third,"x"))>=width-500000 || cg_abs(translation(third,"y"))>=19500000
        || cg_abs(translation(third,"z"))>=9500000,"insertion pushed outside existing block");
    ui_clicks(90,368,3,1);
    tc_wait(150);
    ui_click(110,409);
    ui_verify("Collision disabled for collision 2");
    img=ui_frame("collision-before-per-occ-off.png");
    let center=ui_green_center(ui_green_points(img,b1x+30,3,2),0,960);image_free(img);
    let b2x2=load64(center);let b2y2=load64(center+8);
    ui_drag(1,b2x2,b2y2,b1x,b1y);
    ui_verify("Moved");
    ui_save();
    let second=block(col_path,1);tc_fields(second,"{\"collision\":false}");
    ft_lt(translation(second,"x"),width-10000000,"per-occurrence toggle allows overlap");
    ui_key("Control_L+z");
    tc_wait(150);
    ui_click(232,368);
    ui_verify("Collision enabled for collision 2");
    ui_key("k");
    ui_verify("Collision stop disabled");
    ui_drag(1,b2x2,b2y2,b1x,b1y);
    ui_verify("Moved");
    ui_save();
    ft_lt(translation(block(col_path,1),"x"),width-10000000,"global toggle allows overlap");
    ui_key("k");
    ui_verify("Collision stop enabled");
    ui_key("Control_L+z");
    tc_wait(150);
    block_mate(col_path,211,"Fastened mate","fasten",b1x,b1y,b2x2,b2y2);
    block_mate(col_path,251,"Revolute mate","revolute",b1x,b1y,b2x2,b2y2);
    block_mate(col_path,291,"Slider mate","prismatic",b1x,b1y,b2x2,b2y2);
    zoom_and_light(b2x2,b2y2);block_appearance(col_path);collision_bridge();
    ui_key("Escape");return ui_closed();
}
