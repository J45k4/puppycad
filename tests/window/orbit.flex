import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

// The centroid of a thin red square is an independent measure of the pivot.
fn marker(img) {
    let sx=0;let sy=0;let n=0;let y=76;
    while y<640 {
        let x=0;
        while x<800 {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if r>g+110 && r>b+110 {sx=sx+x;sy=sy+y;n=n+1;}
            x=x+1;
        }
        y=y+1;
    }
    ft_require(n>8,"orbit marker visible");
    return cg_v(sx*1000000/n,sy*1000000/n,n);
}

fn orbit_about_mark(projection) {
    ui_key("0");ui_verify("Isometric view");
    let original=ui_frame(0);let before=marker(original);
    let x=(load64(before)+500000)/1000000;let y=(load64(before+8)+500000)/1000000;
    ui_drag(3,x,y,x+96,y+36);
    let rotated=ui_await_view(original,0,800,ft_p_cat3("orbit-pivot-",projection,".png"));
    let after=marker(rotated);
    ft_lt(cg_abs(load64(before)-load64(after)),1000000,"pivot X moved less than one pixel");
    ft_lt(cg_abs(load64(before+8)-load64(after+8)),1000000,"pivot Y moved less than one pixel");
    image_free(rotated);
    ui_drag(2,400,320,455,338);
    ui_clicks(455,338,4,1);
    ui_key("0");
    ui_verify("Isometric view");
    let refitted=ui_await_view(original,1,800,0);marker(refitted);
    image_free(original);image_free(refitted);
    return 0;
}

fn test_orbit_pivot_and_standard_view_reset() {
    let path=tc_path("Orbit pivot.pcad");
    ui_copy(ui_fixture("orbit.pcad"),path);
    ui_open(path,"PCAD design opened",0);
    orbit_about_mark("orthographic");ui_key("o");ui_verify("Perspective");orbit_about_mark("perspective");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn check_large_marker(before,dx,dy) {
    let img=ui_frame(0);let after=marker(img);image_free(img);
    ft_lt(cg_abs(load64(after)-load64(before)-dx*1000000),2000000,"large assembly marker X within two pixels");
    ft_lt(cg_abs(load64(after+8)-load64(before+8)-dy*1000000),2000000,"large assembly marker Y within two pixels");
    return 0;
}

fn orbit_large_assembly() {
    ui_key("3");ui_verify("Top view");
    let img=ui_frame(0);let before=marker(img);image_free(img);
    let x=(load64(before)+500000)/1000000;let y=(load64(before+8)+500000)/1000000;
    // The marker is 1.8 m from the centre. Keeping it fixed during this
    // turn takes more than a metre of camera travel on two different axes.
    ui_drag_begin(3,x,y);
    let dx=40;
    while dx<=160 {
        ui_pointer(x+dx,y);ui_sync(120);
        check_large_marker(before,0,0);
        dx=dx+40;
    }
    ui_drag_end(3);
    ui_key("3");ui_verify("Top view");
    ui_drag(2,x,y,x+80,y+30);
    check_large_marker(before,80,30);
    // Starting another orbit must not snap the panned view back.
    ui_drag(3,x+80,y+30,x+88,y+30);
    check_large_marker(before,80,30);
    return 0;
}

fn test_large_assembly_orbit_and_pan() {
    let doc=tc_load(ui_fixture("orbit.pcad"));
    tc_set(doc,"nodes/0/size",tc_json("[4000,1000,60]"));
    tc_set(doc,"nodes/1/size",tc_json("[240,240,8]"));
    tc_set(doc,"assembly/mates/1/parent_frame/position",tc_json("[80,380,60]"));
    let path=tc_write(tc_path("Long assembly.pcad"),j_encode(doc));
    ui_open(path,"PCAD design opened",0);
    orbit_large_assembly();
    ui_key("o");ui_verify("Perspective");orbit_large_assembly();
    ui_key("Escape");ui_closed();
    return 0;
}

fn opposite_view(index,label) {
    ui_click(905,182);ui_click(905,182+(index+1)*24);
    ui_verify(m_cat(label," view"));ui_click(904,128);return ui_verify(m_cat(label," view"));
}

fn test_view_cube_occlusion_isolation_and_compact_toolbar() {
    let path=tc_path("Pair.pcad");
    let original=tc_read(ui_fixture("pair.pcad"));tc_write(path,original);
    ui_open(path,"PCAD design opened",0);
    ui_click(923,135);
    ui_verify("Right view");
    opposite_view(3,"Back");opposite_view(4,"Left");opposite_view(5,"Bottom");
    ui_click(905,182);
    ui_click(905,350);
    ui_verify("Isometric view");
    ui_shot("view-cube.png");
    ui_key("3");
    ui_verify("Top view");
    ui_click(480,320);
    ui_verify("Selected Upper plate");
    ui_clicks(397,320,1,2);
    ui_verify("Isolated Lower plate");
    ui_click(480,320);
    ui_verify("Selected Lower plate");
    ui_click(646,320);
    let img=ui_frame("isolated-occurrence.png");
    ft_eq(tc_pixel(img,646,320),0x141d21,"upper plate hidden");
    ft_ok(tc_pixel(img,480,320)!=0x141d21,"lower plate visible");
    image_free(img);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let bodies=j_get(geo_package(ui_suffix(path,".3mf")),"bodies");
    ft_require_eq(cg_j_count(bodies),2,"isolation does not limit export");
    tc_fields(tc_at(bodies,0),"{\"name\":\"Lower plate\"}");tc_fields(tc_at(bodies,1),"{\"name\":\"Upper plate\"}");
    ui_click(55,20);
    ui_verify("Showing all parts");
    ui_click(480,320);
    ui_verify("Selected Upper plate");
    ui_click(46,20);
    ui_search(75,0);
    ui_key("Shift_L+l"); ui_key("o"); ui_key("w");
    ui_click(92,163);
    ui_verify("Selected Lower plate");
    ui_shot("occurrence-browser.png");
    ui_click(58,615);
    ui_verify("Isolated Lower plate");
    ui_click(55,20);
    ui_verify("Showing all parts");
    ui_search(260,0);
    ui_key("u");
    ui_key("p");
    ui_click(92,163);
    ui_verify("Selected Upper plate");
    ui_key("t");
    ui_resize(420,460);
    ui_click(397,55);
    ui_click(326,55);
    ui_verify("plate / y  30 mm");
    ui_click(206,55);
    ui_verify("plate / y  31 mm");
    img=ui_frame("compact-objects.png");
    ft_eq(image_width(img),420,"compact width");ft_eq(image_height(img),460,"compact height");
    image_free(img);
    ui_click(397,55);
    ui_click(206,55);
    ui_verify("Exported");
    let edited=j_get(geo_package(ui_suffix(path,"-2.3mf")),"bodies");
    ft_require_eq(cg_j_count(edited),2,"both occurrences exported");
    let body=pc_first(edited);
    while body {
        ft_eq(geo_bound(body,2),0,"minimum Y");ft_eq(geo_bound(body,3),31000000,"shared part edit");
        body=load64(body+24);
    }
    ui_key("Control_L+z");
    ui_verify("plate / y  30 mm");
    ui_key("Escape");
    ui_closed();
    tc_unchanged(path,original,m_len(original));return 0;
}

fn test_nested_occurrence_filter_pin_and_shared_edit() {
    let path=tc_path("Nested pairs.pcad");
    ui_copy(ui_fixture("nested-pairs.pcad"),path);
    ui_open(path,"PCAD design opened",0);
    ui_key("t");
    ui_search(75,0);
    ui_type("stock");
    ui_click(75,165);
    ui_verify("Occurrence left/lower");
    ui_click(157,617);ui_verify("Occurrence left/upper");
    ui_click(157,617);ui_verify("Occurrence right/lower");
    ui_click(157,617);ui_verify("Occurrence right/upper");
    ui_shot("nested-definition.png");
    ui_key("Return");
    ui_verify("Isolated Upper plate");
    ui_key("F11");
    ui_verify("Showing all parts");
    ui_search(260,0);
    ui_key("Escape");
    ui_click(75,163);
    ui_search(75,0);
    ui_key("r"); ui_key("i"); ui_key("g"); ui_key("h"); ui_key("t"); ui_key("slash"); ui_key("u"); ui_key("p");
    ui_click(95,192);
    ui_verify("Selected Upper plate");
    ui_key("p");
    ui_verify("Edited");
    ui_save();
    ui_pin(tc_document(path),"right/upper");
    ui_shot("nested-occurrence.png");
    ui_search(260,0);
    ui_key("y");
    ui_click(94,164);
    ui_verify("plate / y");
    ui_key("KP_Add");
    ui_verify("31 mm");
    ui_save();
    tc_expect(tc_get(tc_document(path),"nodes/0/size"),tc_json("[40,31,5]"),"shared size changed");
    ui_key("Escape");
    ui_closed();
    return 0;
}
