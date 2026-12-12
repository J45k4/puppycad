import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_mirrored_sketch_and_profiles() {
    let path=tc_path("Mirror sketch.pcad");
    let fixture=tc_fixture("mirror-symmetry.pcad");ui_copy(fixture,path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("DOF 11");
    ui_drag(1,609,315,652,272);
    ui_save();
    let graph=ui_nodes(path);
    tc_expect(ui_center(graph,"native-entity-2"),ui_point(40,20),"moved source");
    tc_expect(ui_center(graph,"native-entity-3"),ui_point(-40,20),"mirrored center");
    ui_click(256,272);
    ui_verify("Diameter 24 mm");
    ui_key("F2");
    ui_type("28 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("Diameter 24 mm");
    ui_key("Control_L+y");
    ui_verify("Diameter 28 mm");
    ui_key("m");
    ui_verify("Pick the mirror line");
    ui_click(480,200);
    ui_verify("Pick the point, line, circle or arc to mirror");
    ui_click(351,520);
    ui_verify("Mirror copy added");
    ui_key("m");
    ui_key("p");
    ui_click(480,200);
    ui_verify("Pick the first symmetry anchor");
    ui_click(480,100);
    ui_verify("Choose an anchor on a different entity");
    ui_click(566,487);
    ui_verify("Pick the opposite symmetry anchor");
    ui_click(394,487);
    ui_verify("Point symmetry updated");
    ui_save();
    graph=ui_nodes(path);
    ui_length(tc_get(pc_find(graph,"native-entity-2"),"primitive/radius"),14,0);
    ui_length(tc_get(pc_find(graph,"native-entity-3"),"primitive/radius"),14,0);
    tc_fields(pc_find(graph,"native-entity-6"),"{\"p0\":{\"x\":20,\"y\":-30},\"p1\":{\"x\":40,\"y\":-45}}");
    ft_ok(!tc_find(ui_relations(graph),"type","symmetric"),"no redundant symmetry");
    ui_key("Control_L+z");
    ui_save();
    let relations=ui_relations(ui_nodes(path));let original=ui_relations(ui_nodes(fixture));
    ft_eq(cg_j_count(original),2,"two original relations");
    tc_expect(tc_at(relations,0),tc_at(original,0),"first relation restored");
    tc_expect(tc_at(relations,1),tc_at(original,1),"second relation restored");
    ui_key("m");
    ui_click(480,200);
    ui_verify("Pick the point, line, circle or arc to mirror");
    ui_shot("sketch-mirror.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();

    // Extrude both regions from separate copies of the reopened sketch.
    let saved=path;let profile=1;let first=0;
    while profile<=2 {
        path=tc_path(ft_p_cat3("Mirrored profile ",j_signed(profile),".pcad"));
        ui_copy(saved,path);
        ui_open(path,"Click two rectangle corners",0);
        if profile==2 {
            ui_key("p");
            ui_verify("Profile 2");
        }
        ui_key("e");
        ui_verify("Extruded");
        ui_key("Control_L+s");
        ui_verify("Saved");
        ui_key("Control_L+Alt_L+e");
        ui_verify("Exported");
        let ref=ui_suffix(path,"-cli.3mf");
        geo_export(path,ref);
        geo_compare_packages(ui_suffix(path,".3mf"),ref);
        let body=ui_body(ref);
        ft_eq(geo_bound(body,2),6000000,"mirrored Y minimum");ft_eq(geo_bound(body,3),34000000,"mirrored Y maximum");
        geo_volume(body,ui_sine_volume(31360,32),61180);
        if profile==1 {first=body;}
        else {
            ft_eq(geo_bound(first,0),-geo_bound(body,1),"reflected X minimum");
            ft_eq(geo_bound(first,1),-geo_bound(body,0),"reflected X maximum");
        }
        ui_key("Escape");
        ui_closed();
        profile=profile+1;
    }

    let stale=tc_path("Stale mirror.pcad");
    let damaged=tc_document(path);
    tc_set(ui_center(ui_item_nodes(damaged,0),"native-entity-2"),"x",tc_json("41"));
    let source=j_encode(damaged);tc_write(stale,source);
    ui_open(stale,"Read-only",0);
    ui_verify("Saved geometry disagrees with symmetry: mirror-1");
    ui_key("Control_L+s");
    ui_key("Control_L+e");
    ui_key("Escape");
    ui_closed();
    ui_protected(stale,source);
    return 0;
}

fn mirror_reference(field) {
    ui_key("Tab");ui_verify(m_cat("native-entity-2   ",field));
    ui_key("r");return ui_verify(m_cat("Reference ",field));
}
fn mirror_edit(field,edited) {
    ui_key("Tab");ui_verify(m_cat("native-entity-3   ",field));
    ui_key("F2");ui_type(edited);ui_key("Return");return ui_verify("Edited");
}

fn test_mirror_finite_arc_and_edit_copy() {
    let path=tc_path("Arc mirror.pcad");
    ui_copy(ui_fixture("arc-mirror.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("DOF 9");
    ui_key("m");
    ui_verify("Pick the mirror line");
    ui_click(351,358);
    let mirror_hint="Pick the point, line, circle or arc to mirror";
    // A hit on the supporting circle outside the finite arc must be ignored.
    ui_verify(mirror_hint);
    ui_click(499,339);
    ui_verify(mirror_hint);
    ui_click(590,248);
    ui_verify("Mirror copy added");
    mirror_reference("Radius 10 mm");mirror_reference("Sweep 90 deg");
    mirror_edit("Radius 10 mm","12 mm");mirror_edit("Sweep -90 deg","-110 deg");
    ui_key("Control_L+z");
    ui_verify("Sweep -90 deg");
    ui_key("Control_L+y");
    ui_verify("Sweep -110 deg");
    ui_save();
    let graph=ui_nodes(path);
    let first=j_get(pc_find(graph,"native-entity-2"),"arc");let second=j_get(pc_find(graph,"native-entity-3"),"arc");
    tc_fields(first,"{\"center\":{\"x\":30,\"y\":10},\"radius\":12}");
    tc_fields(second,"{\"center\":{\"x\":-30,\"y\":10},\"radius\":12}");
    let sweep=ui_radians(j_get(first,"sweep"));
    ft_le(cg_abs(sweep-1919862177194),1,"110 degrees");
    ft_eq(sweep,-ui_radians(j_get(second,"sweep")),"opposite sweep");
    ft_le(cg_abs(cg_abs(ui_radians(j_get(second,"startAngle")))-3141592653590),1,"start at pi");
    let relations=ui_relations(graph);
    tc_expect(tc_at(relations,0),tc_json("{\"id\":\"mirror-1\",\"type\":\"mirror\",\"symmetryLine\":\"native-entity-1\",\"a\":\"native-entity-2\",\"b\":\"native-entity-3\"}"),"arc mirror");
    let references=tc_json("[]");let row=pc_first(relations);
    while row {
        if tc_equal(j_get(row,"reference"),tc_json("true")) {j_add(references,0,tc_copy(row));}
        row=load64(row+24);
    }
    ft_eq(cg_j_count(references),2,"two reference dimensions");
    tc_fields(tc_one(references,"type","radius"),"{\"value\":12}");
    tc_fields(tc_one(references,"type","arcSweep"),"{\"value\":110}");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("DOF 7");
    ui_key("Tab");
    ui_verify("Reference Radius 12 mm");
    ui_key("Tab");
    ui_verify("Reference Sweep 110 deg");
    ui_shot("sketch-arc-mirror.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}
