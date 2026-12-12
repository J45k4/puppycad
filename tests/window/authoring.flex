import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn picked_pocket(stl) {
    ui_check_stl(stl,"[-80,80,-50,50,0,60]",956000000000,956);
    return geo_surfaces(stl,1250000,2500000,"[0,50]");
}
fn picked_boss(stl) {
    ui_check_stl(stl,"[-80,90,-50,50,0,60]",960000000000,960);
    return geo_surfaces(stl,85000000,-21000000,"[20,40]");
}

fn test_author_pocket_and_side_boss_on_picked_faces() {
    let path=tc_path("picked-face.pcad");
    let fixture=tc_fixture("extruded-rectangle.pcad");ui_copy(fixture,path);
    ui_open(path,"selects a dimension",0);
    ui_click(211,55);
    ui_verify("Choose a plane for the new sketch");
    ui_shot("new-sketch-on-part.png");
    ui_click(420,55);
    ui_verify("Click a face for the new sketch");
    ui_click(100,120);
    ui_verify("Click a visible extrusion face");
    ui_click(480,270);
    ui_verify("Sketch 2  |  Click two rectangle corners");
    ui_click(440,398);
    ui_click(520,318);
    ui_verify("Sketch edited");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let data=ui_data(path);let nodes=tc_get(data,"cad/nodes");let before=ui_nodes(fixture);
    let n=cg_j_count(before);ft_eq(cg_j_count(nodes),n+3,"three new nodes");
    let i=0;
    while i<n {tc_expect(tc_at(nodes,i),tc_at(before,i),"existing features unchanged");i=i+1;}
    let face=tc_at(nodes,n);let sketch=tc_at(nodes,n+1);let rect=tc_at(nodes,n+2);
    tc_fields(face,"{\"sourceId\":\"extrude-1\",\"faceId\":\"extrude-1-solid-face-6\"}");
    tc_expect(j_get(sketch,"targetId"),j_get(face,"id"),"sketch on top face");
    tc_expect(j_get(rect,"sketchId"),j_get(sketch,"id"),"rectangle on sketch");
    tc_expect(tc_last(tc_get(data,"tree/orderedNodeIds")),j_get(sketch,"id"),"sketch last in tree");
    tc_expect(tc_last(tc_get(data,"cad/rootNodeIds")),j_get(sketch,"id"),"sketch last in graph");
    ui_open(path,"Sketch 2  |  Click two rectangle corners",0);
    ui_key("v");
    ui_verify("|  Solid");
    ui_key("v");
    ui_verify("|  Sketch  |  Sketch 2");
    ui_capture("picked-face-sketch.png",1,-1,0x77a382);
    ui_click(645,55);
    ui_verify("|  cut");
    ui_key("e");
    ui_verify("depth 10 mm");
    ui_key("Control_L+z");
    ui_verify("|  Sketch  |  Sketch 2");
    ui_key("Control_L+y");
    ui_verify("|  Solid");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_capture("picked-face-pocket.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let reference=tc_path("reference-pocket.stl");
    geo_export(path,reference);
    picked_pocket(ui_suffix(path,".stl"));picked_pocket(reference);
    ui_key("Left");
    ui_key("f");
    ui_verify("Click a face for the new sketch");
    ui_click(565,330);
    ui_verify("Sketch 3  |  Click two rectangle corners");
    ui_click(560,278);
    ui_click(640,198);
    ui_verify("Sketch edited");
    ui_key("e");
    ui_verify("depth 10 mm");
    ui_save();
    nodes=ui_nodes(path);
    tc_fields(tc_at(nodes,cg_j_count(nodes)-4),"{\"faceId\":\"extrude-1-solid-face-2\"}");
    tc_fields(tc_last(nodes),"{\"operation\":\"join\"}");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_capture("picked-side-boss.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let exported=ui_suffix(path,"-2.stl");ui_verify(m_cat("Exported ",exported));
    geo_export(path,reference);
    picked_boss(exported);picked_boss(reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn inspect_part(part,name,low,high,volume) {
    ft_str_eq(j_string(part,"name"),name,"instance name");
    ft_eq(geo_bound(part,0),low*1000000,"left bound");ft_eq(geo_bound(part,1),high*1000000,"right bound");
    geo_volume(part,volume*1000000,499999);return 0;
}

fn test_author_assembly_and_insert_repeated_parts() {
    let path=tc_path("authored-assembly.pcad");
    let document=tc_load(tc_fixture("extruded-rectangle.pcad"));
    let base=tc_row(document,"items",0);cg_j_text(base,"name","Base");tc_write(path,j_encode(document));
    ui_open(path,"selects a dimension",0);
    ui_key("Shift_L+n");
    ui_verify("Created Part 2");ui_key("Shift_L+s");ui_verify("Choose a plane");ui_key("1");ui_verify("Editing Sketch");
    ui_click(440,398);
    ui_click(520,318);
    ui_verify("Sketch edited");
    ui_key("e");
    ui_verify("depth 10 mm");
    ui_key("Shift_L+a");
    ui_verify("Choose a part to insert");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let empty=tc_document(path);
    tc_expect(j_get(empty,"selectedPath"),tc_json("[2]"),"new assembly selected");
    tc_expect(tc_row(empty,"items",0),base,"base unchanged");
    tc_expect(j_get(tc_data(empty),"instances"),j_array(),"assembly starts empty");
    ui_open(path,"Assembly opened",0);
    ui_key("i");ui_verify("Inserted Base");ui_key("p");ui_verify("Insert part: Part 2");
    ui_key("i");ui_verify("Inserted Part 2");ui_key("i");ui_verify("Inserted Part 2");
    ui_key("Control_L+z");
    ui_save();
    ft_eq(cg_j_count(j_get(ui_assembly(path),"instances")),2,"undo insertion");
    ui_key("Control_L+y");
    ui_verify("|  Assembly");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let saved=tc_document(path);tc_expect(j_get(saved,"selectedPath"),tc_json("[2]"),"assembly selection retained");
    tc_expect(tc_row(saved,"items",0),tc_row(empty,"items",0),"base unchanged");
    tc_expect(tc_row(saved,"items",1),tc_row(empty,"items",1),"new part unchanged");
    let instances=j_get(tc_data(saved),"instances");ft_require_eq(cg_j_count(instances),3,"three occurrences");
    let i=0;
    while i<3 {
        let row=tc_at(instances,i);tc_one(instances,"id",j_string(row,"id"));
        let part="native-part-2";if !i {part="native-part-1";}
        ft_str_eq(j_string(row,"partId"),part,"occurrence part");
        tc_expect(tc_get(row,"transform/translation/x"),tc_at(tc_json("[0,100,130]"),i),"translated occurrence");
        i=i+1;
    }
    ui_open(path,"Assembly opened",0);
    ui_capture("authored-assembly.png",0,-1,0x77a382);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("reference-authored.3mf");
    geo_export(path,reference);
    let pkg=geo_package(ui_suffix(path,".3mf"));tc_expect(pkg,geo_package(reference),"authored assembly export");
    ft_str_eq(j_string(pkg,"title"),"Assembly 1","authored assembly title");
    let objects=j_get(pkg,"bodies");ft_eq(cg_j_count(objects),3,"three bodies");
    inspect_part(tc_at(objects,0),"Base 1",-80,80,960000);
    inspect_part(tc_at(objects,1),"Part 2 1",90,110,4000);
    inspect_part(tc_at(objects,2),"Part 2 2",120,140,4000);
    ui_key("Escape");
    ui_closed();
    return 0;
}
