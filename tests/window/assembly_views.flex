import "../support/live.flex";
import "../support/cylinder-grid.flex";

fn before_all() {return ui_setup("1100x780x24");}
fn after_all() {return ui_cleanup();}

fn view_pick(y,title) {
    ui_click(908,181);ui_sync(90);
    ui_click(908,y);ui_verify(title);ui_sync(120);
    let status=tc_output(live_cmd("status"),0);
    ft_require(!j_value(j_get(status,"unsaved")),"inspection is outside document history");
    let camera=j_get(status,"camera");
    ft_require(!j_value(j_get(camera,"orthographic")),"inspection views use perspective");
    return j_get(camera,"panMm");
}

fn test_assembly_inspection_views_are_world_space_and_non_editing() {
    let doc=tc_cylinder_grid(3,3,16);
    let data=j_get(tc_row(doc,"items",1),"data");
    // Invalid entries must neither poison the model nor take up a visible row.
    let views=tc_json("[{\"name\":\"Broken\",\"eyeMm\":[12,0],\"targetMm\":[0,0,1]},{\"name\":\"First\",\"eyeMm\":[62,12,5],\"targetMm\":[12,12,5]},{\"name\":\"Empty\",\"eyeMm\":[0,0,0],\"targetMm\":[0,0,0]},{\"name\":\"Second\",\"eyeMm\":[62,22,5],\"targetMm\":[12,22,5]}]");
    j_add(data,"cameraViews",views);
    let json=tc_write(tc_path("inspection.json"),j_encode(doc));
    let path=tc_convert("--pack",json,tc_path("inspection.pcad"));
    ui_open(path,"Assembly opened",0);
    ui_resize(960,640);
    let a=view_pick(374,"First view");
    let b=view_pick(398,"Second view");
    ft_require_eq(tc_num(tc_at(b,1))-tc_num(tc_at(a,1)),10000000,"translate the eye by 10 mm");
    ft_require_eq(tc_num(tc_at(a,0)),tc_num(tc_at(b,0)),"unchanged distance along the sight line");
    let c=view_pick(374,"First view");
    ft_require(tc_equal(a,c),"returning to an inspection view restores its pose");
    ui_click(908,181);ui_click(908,254);ui_verify("Top view");
    ui_key("Escape");ui_closed();
    tc_expect(tc_load(tc_convert("--unpack",path,tc_path("roundtrip.json"))),doc,"camera navigation preserves the assembly");
    return 0;
}

fn test_inspection_views_on_a_short_window() {
    let doc=tc_cylinder_grid(2,2,12);
    let views=j_array();let i=0;
    while i<6 {
        let view=tc_json("{\"eyeMm\":[6,6,60],\"targetMm\":[6,6,0]}");
        cg_j_text(view,"name",m_cat("View",m_int(i+1)));
        j_add(views,0,view);i=i+1;
    }
    j_add(j_get(tc_row(doc,"items",1),"data"),"cameraViews",views);
    ui_open(tc_write(tc_path("short.json"),j_encode(doc)),"Assembly opened",0);
    ui_resize(960,450);
    // At 450 px the fourteen menu rows share the last 280 px.
    view_pick(440,"View6 view");
    view_pick(340,"View1 view");
    ui_key("Escape");ui_closed();
    return 0;
}
