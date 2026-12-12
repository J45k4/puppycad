import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_rename_design_and_file_then_save_as() {
    let rename_src=tc_path("untitled.pcad");
    let existing_dst=tc_path("taken.pcad");
    tc_write(existing_dst,"keep existing");
    ui_open(rename_src,"Click two rectangle corners",1);
    ui_save();
    ft_ok(ft_exists(rename_src),"saved unnamed drawing");
    ui_clicks(64,160,3,1);
    ui_verify("Selected Part 1");
    ui_shot("rename-design-menu.png");
    ui_click(90,227);
    ui_verify("Rename Part 1");
    ui_type("bracket");
    ui_key("Return");
    ui_verify("Renamed to bracket");
    ui_key("Control_L+z");
    ui_verify("untitled");
    ui_key("Control_L+y");
    ui_verify("bracket");
    ui_clicks(64,264,3,1);
    ui_verify("Selected Sketch 1");
    ui_key("Up");
    ui_key("Return");
    ui_verify("Rename Sketch 1");
    ui_type("profile");
    ui_key("Return");
    ui_verify("Renamed to profile");
    ui_key("Control_L+Shift_L+s");
    ui_verify("Rename file");
    ui_shot("rename-file-bar.png");
    ui_type("taken");
    ui_key("Return");
    ui_verify("File already exists");
    ft_str_eq(tc_read(existing_dst),"keep existing","existing destination protected");
    ui_key("Control_L+a");
    ui_type("housing");
    ui_key("Return");
    ui_verify("Renamed to housing.pcad");
    let rename_dst=tc_path("housing.pcad");
    ft_ok(ft_exists(rename_dst) && !ft_exists(rename_src),"moved drawing to new filename");
    let saved=tc_document(rename_dst);tc_fields(tc_row(saved,"items",0),"{\"name\":\"bracket\"}");
    ft_ok(tc_find(ui_item_nodes(saved,0),"name","profile"),"renamed sketch");
    tc_wait(1600);
    ui_click(172,55);
    let k=0;
    while k<18 {ui_pointer(190+k%4*10,86+k%3*28);ui_sync(20);k=k+1;}
    let menu=ui_frame("save-dropdown-hover.png");let first=0;let last=0;let n=0;let y=60;
    while y<240 {
        if tc_count_pixels(menu,120,y,390,y+1,0x596f6d,0)>200 {
            if !n {first=y;}last=y;n=n+1;
        }
        y=y+1;
    }
    image_free(menu);ft_eq(n,2,"two menu borders");ft_eq(last-first+1,142,"dropdown height");
    ui_click(200,117);
    ui_verify("Save as");
    ui_type("housing-copy");
    ui_key("Return");
    ui_verify("Saved as housing-copy.pcad");
    let save_as_dst=tc_path("housing-copy.pcad");
    ft_ok(ft_exists(rename_dst) && ft_exists(save_as_dst),"both copies exist");
    tc_fields(tc_row(tc_document(save_as_dst),"items",0),"{\"name\":\"bracket\"}");
    ui_key("F3");
    ui_clicks(480,350,5,10);
    ui_click(480,350);
    ui_pointer(880,150);
    ui_sync(200);
    let img=ui_frame("sketch-big-rect-preview.png");
    ft_gt(ui_sketch_samples(img,76,640),1600,"large rectangle preview visible");image_free(img);
    ui_click(880,150);
    ui_verify("Sketch edited");
    ui_key("Escape");
    ui_verify("Click a sketch region to select");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_curved_edge_context_finishes_and_new_items() {
    let curved_path=tc_path("curved-finish.pcad");
    ui_copy(ui_fixture("curved-finish.pcad"),curved_path);
    ui_open(curved_path,"Tab selects a dimension",0);
    ui_key("0");
    ui_verify("Isometric view");
    // Locate the front-right end of the 6 mm fillet from its rendered silhouette.
    let img=ui_frame("curved-edge-base.png");let bottom=0;let left=0;let y=96;
    while y<620 {
        let x=240;
        while x<950 {
            let c=tc_pixel(img,x,y);let green=(c>>8)&255;
            if green>(c>>16)+15 && green>90 && green>(c&255)+5 && y>bottom {bottom=y;left=x;}
            x=x+2;
        }
        y=y+2;
    }
    image_free(img);ft_require(bottom,"found front edge");
    let x=0;let dy=-180;let found=0;
    while dy< -30 && !found {
        let dx=-20;
        while dx<40 && !found {
            x=left+dx;y=bottom+dy;ui_click(x,y);
            found=ft_p_has(ui_title(),"Edge (9.");dx=dx+6;
        }
        dy=dy+8;
    }
    ft_require(found,m_cat("quarter-circle edge missing: ",ui_title()));
    ui_clicks(x,y,3,1);ui_sync(200);ui_click(x+40,y+20);
    ui_verify("Selected edges 1");
    ui_key("Return");
    ui_verify("Fillet created");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(curved_path,".stl");geo_stl(stl);
    ui_move(stl,tc_path("curved-fillet.stl"));
    ui_key("Control_L+z");
    ui_verify("Extrusion 1  depth 20 mm");
    ui_clicks(x,y,3,1);ui_sync(200);ui_click(x+40,y+48);
    ui_verify("Selected edges 1");
    ui_key("Return");
    ui_verify("Chamfer created");
    ui_key("Control_L+e");
    ui_verify("Exported");
    geo_stl(stl);
    ui_key("F3");
    tc_wait(200);
    ui_clicks(110,510,3,1);
    tc_wait(200);
    ui_click(140,526);
    ui_verify("Part 2");
    ui_clicks(110,510,3,1);
    tc_wait(200);
    ui_click(140,552);
    ui_verify("Assembly 1");
    ui_save();
    let items=j_get(tc_document(curved_path),"items");ft_eq(cg_j_count(items),3,"three items");
    tc_fields(tc_at(items,0),"{\"type\":\"part\"}");tc_fields(tc_at(items,1),"{\"type\":\"part\"}");
    tc_fields(tc_at(items,2),"{\"type\":\"assembly\"}");
    ui_key("Escape");
    ui_closed();
    return 0;
}
