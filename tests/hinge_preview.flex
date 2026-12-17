// A door carrying motor-driven glass can rotate without re-meshing the car.
import "support/slider.flex";
import "cad/project-access.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_powered_slide_follows_parent_hinge_at_commanded_position() {
    cg_begin();
    let data=tc_data(slider_doc());
    let hinge=tc_row(data,"mates",0);let slide=tc_row(data,"mates",1);
    tc_update(hinge,"{\"type\":\"revolute\"}");
    tc_update(data,"{\"actuators\":[{\"id\":\"drive\",\"type\":\"servo\",\"mateId\":\"mate-fasten\",\"homeDeg\":0}]}");
    tc_set(slide,"electricDrive/positionMm",tc_json("-17"));
    let group=cad_project_hinge_followers(data,hinge);
    ft_require(group,"a held slide should use the rigid hinge preview");
    ft_eq(cg_count(group),2,"only the hinge and pane move");
    ft_ok(ca_find(group,"arm-1"),"door in preview");
    ft_ok(ca_find(group,"arm-2"),"powered window in preview");
    let base=pc_assembly_poses(data);
    ft_require(base,"closed pose");
    tc_set(data,"actuators/0/homeDeg",tc_json("60"));
    let moved=pc_assembly_poses(data);
    ft_require(moved,"open pose");
    let delta=ca_product(load64(ca_find(moved,"arm-1")+24),ca_inverse(load64(ca_find(base,"arm-1")+24)));
    let predicted=ca_product(delta,load64(ca_find(base,"arm-2")+24));
    let actual=load64(ca_find(moved,"arm-2")+24);
    let i=0;
    while i<96 {
        ft_le(cg_abs(load64(predicted+i)-load64(actual+i)),64,"preview agrees with saved pose");
        i=i+8;
    }
    tc_drop(slide,"electricDrive");
    ft_ok(!cad_project_hinge_followers(data,hinge),"free slides still need the constraint solver");
    return 0;
}

fn test_large_assembly_connector_lookup_keeps_owner_and_document_order() {
    cg_begin();
    let data=tc_data(grounded_arm());
    let refs=j_get(data,"connectors");
    let base=pc_assembly_poses(data);
    ft_require(base,"reference solve");
    let pos=load64(ca_find(base,"arm-2")+24);
    let i=0;
    while i<48 {
        let c=tc_json("{\"id\":\"arm2-pin\",\"position\":{\"x\":90,\"y\":3,\"z\":1}}");
        cg_j_text(c,"instanceId",m_cat("other-",m_int(i)));
        j_add(refs,0,c);
        i=i+1;
    }
    // A later matching key must not hide the first record.
    let duplicate=tc_copy(tc_row(data,"connectors",3));
    tc_set(duplicate,"position/y",tc_json("-25"));
    j_add(refs,0,duplicate);
    let solved=pc_assembly_poses(data);
    ft_require(solved,"indexed solve");
    let check=load64(ca_find(solved,"arm-2")+24);
    i=0;
    while i<96 {
        ft_eq(load64(check+i),load64(pos+i),"same pose with indexed lookup");
        i=i+8;
    }
    tc_set(data,"mates/1/b/connectorId",tc_json("\"arm1-end\""));
    ft_ok(!pc_assembly_poses(data),"same connector ID on the wrong occurrence cannot match");
    ft_str_eq(cg_error,"Unknown assembly connector","report unresolved reference");
    cg_begin();
    return 0;
}
