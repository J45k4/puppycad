import "support/geometry.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_large_assembly_budget_preserves_occurrences() {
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
    let circle=tc_json("{\"type\":\"circle\",\"radius\":3,\"center\":{\"x\":0,\"y\":0},\"segments\":32}");
    cg_j_text(circle,"id",j_string(sketch,"id"));j_add(sketch,"primitive",circle);
    let data=j_get(tc_row(doc,"items",1),"data");
    tc_update(data,"{\"mates\":[],\"connectors\":[],\"actuators\":[],\"instances\":[]}");
    let i=0;
    while i<100 {
        let item=tc_json("{\"transform\":{\"translation\":{\"z\":0}}}");
        cg_j_text(item,"id",m_cat("cylinder-",m_int(i)));
        cg_j_text(item,"name",m_cat("Cylinder ",m_int(i)));
        cg_j_text(item,"partId",j_string(part,"id"));
        let pos=j_get(j_get(item,"transform"),"translation");
        cg_j_int(pos,"x",12*(i%10));cg_j_int(pos,"y",12*(i/10));
        j_add(j_get(data,"instances"),0,item);i=i+1;
    }
    let input=tc_write(tc_path("cad.json"),j_encode(doc));
    let output=tc_path("large.3mf");
    let rejected=tc_run(ft_vec_push(ft_vec_push(tc_cmd("--export"),input),output),1);
    ft_str_has(ft_proc_stderr(rejected),"10000 triangles","default budget enforced");
    cg_j_text(data,"meshBudget","large");tc_write(input,j_encode(doc));
    let pkg=geo_package(geo_export(input,output));
    ft_eq(cg_j_count(j_get(pkg,"bodies")),100,"all occurrences");
    let triangles=0;i=0;
    while i<100 {
        let body=tc_row(pkg,"bodies",i);
        ft_str_eq(j_string(body,"name"),m_cat("Cylinder ",m_int(i)),"occurrence name");
        let x=12000000*(i%10);let y=12000000*(i/10);
        ft_eq(geo_bound(body,0),x-3000000,"xmin");ft_eq(geo_bound(body,1),x+3000000,"xmax");
        ft_eq(geo_bound(body,2),y-3000000,"ymin");ft_eq(geo_bound(body,3),y+3000000,"ymax");
        triangles=triangles+j_integer(body,"triangles");i=i+1;
    }
    ft_gt(triangles,10000,"large budget used");ft_le(triangles,30000,"still bounded");
    return 0;
}
