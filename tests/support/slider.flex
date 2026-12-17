import "cli.flex";

fn ground_link(data,id,position) {
    let world=m_cat("world-",id);let anchor=m_cat("anchor-",id);
    let loc=j_object();j_add(loc,"instanceId",j_new(0,0));cg_j_text(loc,"connectorId",world);
    let link=j_object();cg_j_text(link,"instanceId",id);cg_j_text(link,"connectorId",anchor);
    let joint=tc_json("{\"type\":\"fasten\"}");
    cg_j_text(joint,"id",m_cat("ground-",id));j_add(joint,"a",loc);j_add(joint,"b",link);
    j_add(j_get(data,"mates"),0,joint);
    let origin=tc_json("{\"instanceId\":null}");
    cg_j_text(origin,"id",world);j_add(origin,"position",tc_json(position));
    let local=j_object();cg_j_text(local,"id",anchor);cg_j_text(local,"instanceId",id);
    j_add(j_get(data,"connectors"),0,origin);j_add(j_get(data,"connectors"),0,local);
    return 0;
}

fn grounded_arm() {
    let doc=tc_load(tc_arm);
    ground_link(tc_data(doc),"base-1","{\"x\":0,\"y\":0,\"z\":0}");
    return doc;
}

// Reuse the arm's solids to make a small powered slide without local car files.
// The link's bottom face goes from Z=70 to Z=30. The fixed base ends at Z=15.
fn slider_doc() {
    let doc=grounded_arm();let data=tc_data(doc);
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    tc_set(data,"connectors/2/position",tc_json("{\"x\":0,\"y\":15,\"z\":60}"));
    tc_set(data,"actuators",j_array());
    tc_update(tc_row(data,"mates",1),"{\"type\":\"prismatic\",\"name\":\"Lift\",\"limits\":[-40,0],\"electricDrive\":{\"positionMm\":0,\"commandRangeMm\":[-40,0],\"motorId\":\"motor\",\"controlId\":\"button\",\"powerPath\":[\"loom\",\"battery\"]}}");
    let items=j_array();let bom=j_object();j_add(bom,"items",items);cg_j_set(doc,"bom",bom);
    let links=tc_json("[[\"motor\",[\"arm-2\"]],[\"button\",[\"motor\"]],[\"loom\",[\"motor\",\"button\",\"battery\"]],[\"battery\",[]]]");
    let p=pc_first(links);let x=100;
    while p {
        let id=j_value(tc_at(p,0));let inst=tc_json("{\"partId\":\"part-arm\",\"bomUses\":[]}");
        cg_j_text(inst,"name",id);cg_j_text(inst,"id",id);
        let item=tc_json("{\"quantity\":1,\"part_id\":\"part-arm\"}");
        cg_j_text(item,"id",id);cg_j_text(item,"part_number",m_cat("ref-",id));j_add(items,0,item);
        let use=tc_json("{\"method\":\"part\",\"quantity\":1,\"role\":\"installed\"}");
        cg_j_text(use,"itemId",id);j_add(use,"targets",tc_copy(tc_at(p,1)));
        j_add(j_get(inst,"bomUses"),0,use);j_add(j_get(data,"instances"),0,inst);
        ground_link(data,id,ft_p_cat3("{\"x\":",m_int(x),",\"y\":0,\"z\":0}"));
        x=x+50;p=load64(p+24);
    }
    return doc;
}

fn slider_rule() {
    return tc_json("{\"id\":\"window\",\"type\":\"electricSlide\",\"axis\":\"Z\",\"rangeMm\":[-40,0],\"target\":\"Forearm\",\"motor\":\"motor\",\"motorPartNumber\":\"ref-motor\",\"control\":\"button\",\"powerPath\":[\"loom\",\"battery\"],\"stationary\":[\"Base\",\"Upper arm\"]}");
}
