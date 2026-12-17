import "cli.flex";

fn tc_cylinder_grid(columns,rows,segments) {
    let doc=tc_load(tc_arm);
    tc_remove(j_get(doc,"items"),tc_row(doc,"items",1));
    cg_j_set(doc,"selectedPath",tc_json("[1]"));
    let part=tc_row(doc,"items",0);
    let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
    let sketch=pc_first(nodes);
    while sketch && !m_eq(j_string(sketch,"type"),"sketchCornerRectangle") {sketch=load64(sketch+24);}
    ft_require(sketch,"rectangle in assembly fixture");
    tc_drop(sketch,"p0");tc_drop(sketch,"p1");
    cg_j_text(sketch,"type","sketchPrimitive");
    let circle=tc_json("{\"type\":\"circle\",\"radius\":3,\"center\":{\"x\":0,\"y\":0}}");
    cg_j_int(circle,"segments",segments);
    cg_j_text(circle,"id",j_string(sketch,"id"));j_add(sketch,"primitive",circle);
    let data=j_get(tc_row(doc,"items",1),"data");
    tc_update(data,"{\"mates\":[],\"connectors\":[],\"actuators\":[],\"instances\":[]}");
    let i=0;
    while i<columns*rows {
        let item=tc_json("{\"transform\":{\"translation\":{\"z\":0}}}");
        cg_j_text(item,"id",m_cat("cylinder-",m_int(i)));
        cg_j_text(item,"name",m_cat("Cylinder ",m_int(i)));
        cg_j_text(item,"partId",j_string(part,"id"));
        let pos=j_get(j_get(item,"transform"),"translation");
        cg_j_int(pos,"x",12*(i%columns));cg_j_int(pos,"y",12*(i/columns));
        j_add(j_get(data,"instances"),0,item);i=i+1;
    }
    return doc;
}
