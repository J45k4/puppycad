// A small, independent witness makes both containment directions observable.
import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn arc_box(ops,name,part,edge,position,angle,port) {
    let a="Arc";
    let sketch=m_cat("Face",name);
    let add=tc_json("{\"op\":\"create_part\"}");
    cg_j_text(add,"name",part);j_add(ops,0,add);
    add=tc_json("{\"op\":\"add_sketch\",\"plane\":\"Top\"}");
    cg_j_text(add,"name",sketch);j_add(ops,0,add);
    add=tc_json("{\"op\":\"add_rectangle\",\"cx\":0,\"cy\":0}");
    cg_j_text(add,"sketch",sketch);
    j_add(add,"width",j_number(edge));j_add(add,"height",j_number(edge));j_add(ops,0,add);
    add=tc_json("{\"op\":\"extrude\",\"profile\":1,\"endCondition\":\"blind\"}");
    cg_j_text(add,"name",m_cat("Shape",name));cg_j_text(add,"sketch",sketch);
    j_add(add,"depth",j_number(edge));j_add(ops,0,add);
    if m_eq(name,"First") {j_add(ops,0,tc_json("{\"op\":\"create_assembly\",\"name\":\"Arc\"}"));}
    add=tc_json("{\"op\":\"insert_occurrence\",\"rotation\":[0,0,0]}");
    cg_j_text(add,"assembly",a);cg_j_text(add,"part",part);cg_j_text(add,"name",name);
    j_add(add,"translation",tc_json(position));tc_set(add,"rotation/2",j_number(angle));j_add(ops,0,add);
    add=tc_json("{\"op\":\"ground_occurrence\"}");
    cg_j_text(add,"assembly",a);cg_j_text(add,"instance",name);j_add(ops,0,add);
    add=tc_json("{\"op\":\"set_collision\",\"enabled\":true}");
    cg_j_text(add,"assembly",a);cg_j_text(add,"instance",name);j_add(ops,0,add);
    if port {
        add=tc_json("{\"op\":\"add_mount_interface\",\"name\":\"Port\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"PWR\",\"required\":true,\"origin\":[0,10,10],\"axis\":[0,1,0],\"uAxis\":[1,0,0]}");
        cg_j_text(add,"part",part);j_add(ops,0,add);
    }
    return 0;
}

fn arc_probe(angle,second,position) {
    let ops=tc_json("[]");
    arc_box(ops,"First","FirstBody",20,"[0,0,0]",angle,1);
    arc_box(ops,"Second","SecondBody",20,second,angle,1);
    arc_box(ops,"Probe","Guard",1,position,angle,0);
    j_add(ops,0,tc_json("{\"op\":\"set_mech_rules\",\"checkCables\":true,\"checkSupport\":false,\"checkBom\":false,\"strictCableSeating\":true,\"strictCableRouting\":true}"));
    j_add(ops,0,tc_json("{\"op\":\"add_mech_connection\",\"assembly\":\"Arc\",\"name\":\"Lead\",\"kind\":\"cable\",\"a\":{\"instance\":\"First\",\"interface\":\"Port\"},\"b\":{\"instance\":\"Second\",\"interface\":\"Port\"},\"flex\":true,\"diameterMm\":3,\"bendMm\":32,\"maxLengthMm\":130}"));
    let path=tc_write(tc_path("arc.json"),tc_read(tc_arm));
    tc_fields(tc_input(tc_project(path,"apply -"),j_encode(ops),0),"{\"ok\":true,\"saved\":true}");
    let report=j_get(tc_output(tc_project(path,"query --mrc"),0),"mrc");
    tc_fields(report,"{\"cableConnections\":1}");
    return report;
}

fn test_clear_inside_cable_bend_after_rigid_rotation() {
    // y = 10 + 96 t(1-t), x = 60 t^2(3-2t). The closest sampled segment
    // stays over 4 mm from the 1 mm cube. The cable radius is 1.5 mm.
    tc_fields(arc_probe(0,"[60,0,0]","[38,28,9.5]"),"{\"errorCount\":0,\"warningCount\":0}");
    tc_fields(arc_probe(90,"[0,60,0]","[-28,38,9.5]"),"{\"errorCount\":0,\"warningCount\":0}");
    tc_fields(arc_probe(-90,"[0,-60,0]","[28,-38,9.5]"),"{\"errorCount\":0,\"warningCount\":0}");
    return 0;
}

fn test_cable_detects_enclosed_and_crossing_parts() {
    // First cube is wholly inside the jacket. The second cuts its wall.
    tc_issue(arc_probe(0,"[60,0,0]","[38,33,9.5]"),"cable_collision",1);
    tc_issue(arc_probe(90,"[0,60,0]","[-33,38,9.5]"),"cable_collision",1);
    tc_issue(arc_probe(0,"[60,0,0]","[30,35.4,9.5]"),"cable_collision",1);
    return 0;
}
