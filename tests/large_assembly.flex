import "support/geometry.flex";
import "support/cylinder-grid.flex";
import "cad/project.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_large_pose_lookup_handles_collisions_and_invalid_references() {
    cg_begin();
    let data=tc_json("{\"instances\":[],\"mates\":[],\"connectors\":[]}");
    let i=0;
    while i<40 {
        let id=m_cat("panel-",m_int(i));
        // These two IDs hash to the final slot of the 81-slot table.
        if i==0 {id="A54Aa";}
        if i==39 {id="A54BB";}
        let part=j_object();cg_j_text(part,"id",id);
        j_add(j_get(data,"instances"),0,part);
        let anchor=tc_json("{\"instanceId\":null,\"position\":{\"y\":0,\"z\":0}}");
        cg_j_text(anchor,"id",id);cg_j_int(j_get(anchor,"position"),"x",i+1);
        let pin=tc_json("{\"id\":\"pin\"}");cg_j_text(pin,"instanceId",id);
        j_add(j_get(data,"connectors"),0,anchor);j_add(j_get(data,"connectors"),0,pin);
        let mate=tc_json("{\"type\":\"fasten\",\"a\":{\"instanceId\":null},\"b\":{\"connectorId\":\"pin\"}}");
        cg_j_text(mate,"id",id);cg_j_text(j_get(mate,"a"),"connectorId",id);
        cg_j_text(j_get(mate,"b"),"instanceId",id);j_add(j_get(data,"mates"),0,mate);
        i=i+1;
    }
    let rows=pc_assembly_poses(data);
    ft_require(rows,"indexed ground fastens");
    ft_eq(cg_count(rows),40,"one solved pose per occurrence");
    i=0;
    while i<40 {
        ft_eq(load64(load64(cg_at(rows,i)+24)+72),(i+1)*1000000,"distinct anchors in document order");
        i=i+1;
    }
    let part=tc_row(data,"instances",39);let mate=tc_row(data,"mates",39);
    cg_j_text(part,"id","A54Aa");
    ft_ok(!pc_assembly_poses(data),"reject repeated occurrence");
    ft_str_eq(cg_error,"Duplicate or empty assembly instance ID","duplicate instance");
    cg_begin();cg_j_text(part,"id","A54BB");cg_j_text(mate,"id","A54Aa");
    ft_ok(!pc_assembly_poses(data),"reject repeated mate");
    ft_str_eq(cg_error,"Duplicate or empty assembly mate ID","duplicate mate");
    cg_begin();cg_j_text(mate,"id","A54BB");cg_j_text(j_get(mate,"b"),"instanceId","missing");
    ft_ok(!pc_assembly_poses(data),"reject unknown endpoint after an edit");
    ft_str_eq(cg_error,"Unknown mate instance","missing occurrence");
    cg_begin();
    return 0;
}

fn test_body_edge_index_after_xl_mesh() {
    cg_begin();
    cg_vertex_index(131072);
    ft_eq(cg_vertex(cg_v(10000000,0,0)),0,"first vertex");
    ft_eq(cg_vertex(cg_v(10000100,0,0)),0,"100 nm weld range");
    ft_eq(cg_vertex(cg_v(10000101,0,0)),1,"outside weld range");
    pc_body_edges(cg_array());
    ft_eq(cg_mesh_bin_mask,4095,"straight-edge table and hash agree");
    cg_vertex_index(131072);
    pc_body_curved_edges(cg_array());
    ft_eq(cg_mesh_bin_mask,4095,"curved-edge table and hash agree");
    return 0;
}

fn test_extended_xl_limits_and_reduced_budget() {
    let previous=pc_extended_xl;
    pc_extended_xl=0;
    cg_begin();
    let data=tc_json("{\"meshBudget\":\"xl\",\"instances\":[{\"id\":\"one\"}]}");
    ft_require(pc_assembly_poses(data),"reduced XL pose");
    ft_eq(cg_triangle_limit,393216,"reduced triangle ceiling");
    ft_eq(cg_vertex_limit,196608,"reduced vertex ceiling");
    pc_extended_xl=1;
    cg_begin();
    let rows=pc_assembly_poses(data);
    pc_extended_xl=previous;
    ft_require(rows,"editor XL pose");
    ft_eq(cg_triangle_limit,1048576,"editor triangle ceiling");
    ft_eq(cg_vertex_limit,524288,"editor vertex ceiling");
    return 0;
}

fn test_xl_export_crosses_response_limit_with_local_vertex_numbers() {
    // 1,600 closed cylinders have 204,800 vertices and 403,200 triangles.
    let doc=tc_cylinder_grid(40,40,64);
    let data=j_get(tc_row(doc,"items",1),"data");
    cg_j_text(data,"meshBudget","xl");
    tc_update(tc_row(doc,"items",0),"{\"color\":\"#3b434a\",\"material\":\"steel\"}");
    cg_j_text(tc_row(data,"instances",0),"material","rubber");
    cg_j_text(tc_row(data,"instances",1599),"color","#3a9b96");
    let input=tc_write(tc_path("xl.json"),j_encode(doc));
    let file=geo_export(input,tc_path("xl.3mf"));
    ft_gt(tc_file_size(file),8388608,"XL model exceeds a normal UI response");
    tc_run(ft_vec_push(tc_args(ft_vec_new(),"unzip -tq"),file),0);
    let response=tc_output(tc_project(input,"query --bom --bom-usage --mrc"),0);
    ft_eq(cg_j_count(j_get(response,"objects")),1600,"geometry for every occurrence");
    tc_fields(tc_row(response,"objects",0),"{\"id\":\"cylinder-0\",\"color\":\"#3b434a\",\"material\":\"rubber\"}");
    tc_fields(tc_row(response,"objects",1),"{\"id\":\"cylinder-1\",\"color\":\"#3b434a\",\"material\":\"steel\"}");
    tc_fields(tc_row(response,"objects",1599),"{\"id\":\"cylinder-1599\",\"color\":\"#3a9b96\",\"material\":\"steel\"}");
    tc_fields(tc_get(response,"bom/summary"),"{\"lineCount\":1,\"totalQuantity\":1600}");
    tc_fields(j_get(response,"bomUsage"),"{\"lines\":1,\"quantity\":1600,\"allocated\":1600,\"issues\":[]}");
    let report=j_get(response,"mrc");
    tc_issue(report,"missing_geometry",0);
    ft_eq(j_integer(report,"checkedPairs"),1600*1599/2,"index all XL bodies before measuring pairs");
    return 0;
}

fn test_incomplete_mesh_stops_before_connection_probes() {
    // The part grid exceeds the default mesh budget. Do not pretend to
    // evaluate any connections, contacts or sweeps with missing solids.
    let input=tc_write(tc_path("incomplete.json"),j_encode(tc_cylinder_grid(10,10,32)));
    let result=tc_output(tc_project(input,"query --mrc --sweep"),0);
    let report=j_get(result,"mrc");
    tc_fields(report,"{\"status\":\"failed\",\"checkedConnections\":0,\"checkedPairs\":0,\"errorCount\":1,\"sweepComplete\":false}");
    tc_issue(report,"missing_geometry",1);
    return 0;
}

fn test_large_assembly_budget_preserves_occurrences() {
    let doc=tc_cylinder_grid(10,10,32);
    let data=j_get(tc_row(doc,"items",1),"data");
    let input=tc_write(tc_path("cad.json"),j_encode(doc));
    let output=tc_path("large.3mf");
    let rejected=tc_run(ft_vec_push(ft_vec_push(tc_cmd("--export"),input),output),1);
    ft_str_has(ft_proc_stderr(rejected),"10000 triangles","default budget enforced");
    cg_j_text(data,"meshBudget","large");tc_write(input,j_encode(doc));
    let pkg=geo_package(geo_export(input,output));
    ft_eq(cg_j_count(j_get(pkg,"bodies")),100,"all occurrences");
    let triangles=0;let i=0;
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

fn test_xl_json_encode_above_8mib() {
    let chunk="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    let pad=chunk;
    let d=0;while d<4 {pad=m_cat(pad,pad);d=d+1;} // 1024 bytes
    let arr=j_array();let tail=0;let count=9000;let i=0;
    while i<count {
        let item=j_text(pad);
        if !tail {store64(arr+16,item);}else {store64(tail+24,item);}
        tail=item;i=i+1;
    }
    let previous=j_large_documents;j_large_documents=1;
    let encoded=j_encode(arr);
    j_large_documents=previous;
    let elen=m_len(encoded);
    ft_gt(elen,8388608,"encoded JSON crosses 8 MiB response limit");
    let parsed=j_parse(encoded);
    ft_require(parsed,"large JSON re-parses cleanly");
    ft_eq(cg_j_count(parsed),count,"all elements preserved");
    let first=load64(parsed+16);
    ft_str_eq(j_value(first),pad,"first element matches");
    return 0;
}

fn tc_make_faceted_prism(sides,radius_mm,height_mm,perturb_neg) {
    let sha="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    let node=tc_json("{\"type\":\"faceted\",\"vertices\":[],\"triangles\":[],\"import\":{\"format\":\"step-faceted-v1\",\"entity\":1,\"file\":\"prism.step\",\"name\":\"Prism\"}}");
    cg_j_text(j_get(node,"import"),"sha256",sha);
    let verts=j_get(node,"vertices");
    let tris=j_get(node,"triangles");
    // Build a closed prism with no cap-center vertices (2*sides verts, 4*sides-4 tris).
    let two_pi=0x401921fb54442d18;
    let ring=0;
    while ring<2 {
        let z=-5000000;
        if ring==1 {z=z+height_mm*1000000;}
        let k=0;
        while k<sides {
            let ang=f64_div(f64_mul(two_pi,f64_from_i64(k)),f64_from_i64(sides));
            let x=f64_to_i64_round(f64_mul(f64_from_i64(radius_mm*1000000),f64_cos(ang)));
            let y=f64_to_i64_round(f64_mul(f64_from_i64(radius_mm*1000000),f64_sin(ang)));
            // Offset into negative XYZ to exercise negative floor-cell hashing.
            x=x-5000000;y=y-5000000;
            if perturb_neg && ring==1 && k==sides-1 {
                // Place within 100 nm of vertex 0 on the bottom ring when height_mm==0,
                // or directly perturb vertex 1 to match vertex 0 within 100 nm.
                x=load64(cg_vector(tc_row(node,"vertices",0),0))+100;
                y=load64(cg_vector(tc_row(node,"vertices",0),0)+8)-100;
                z=load64(cg_vector(tc_row(node,"vertices",0),0)+16)+100;
            }
            let p=j_array();
            cg_json_push(p,cg_json_number(x));
            cg_json_push(p,cg_json_number(y));
            cg_json_push(p,cg_json_number(z));
            cg_json_push(verts,p);
            k=k+1;
        }
        ring=ring+1;
    }
    let k=1;
    while k<sides-1 {
        cg_json_push(tris,j_number(0));
        cg_json_push(tris,j_number(k+1));
        cg_json_push(tris,j_number(k));
        cg_json_push(tris,j_number(sides));
        cg_json_push(tris,j_number(sides+k));
        cg_json_push(tris,j_number(sides+k+1));
        k=k+1;
    }
    k=0;
    while k<sides {
        let kn=(k+1)%sides;
        let b0=k;let b1=kn;let t0=sides+k;let t1=sides+kn;
        cg_json_push(tris,j_number(b0));
        cg_json_push(tris,j_number(b1));
        cg_json_push(tris,j_number(t1));
        cg_json_push(tris,j_number(b0));
        cg_json_push(tris,j_number(t1));
        cg_json_push(tris,j_number(t0));
        k=k+1;
    }
    return node;
}

fn test_faceted_spatial_hash_weld_and_work() {
    // 300-sided prism = 600 vertices (old O(V^2) cf_points alone took 179,700 steps).
    let node=tc_make_faceted_prism(300,10,12,0);
    cg_begin();
    let body=cf_solid(node);
    ft_ok(!cg_error,"600-vertex faceted solid validates cleanly");
    ft_eq(cg_count(body),1196,"closed 300-sided prism face count");
    ft_lt(cg_work,30000,"spatial-hash validation stays far below O(V^2)");

    // Positive & negative 100 nm weld tolerance collision must still be rejected.
    let dup=tc_make_faceted_prism(8,10,12,1);
    cg_begin();
    let bad=cf_solid(dup);
    ft_eq(cg_count(bad),0,"100 nm duplicate vertex rejected");
    ft_str_eq(cg_error,"Faceted vertices must be distinct at native weld tolerance","negative-coord weld error");
    return 0;
}

fn test_closed_triangle_fast_path_and_tjunction_fallback() {
    let node=tc_make_faceted_prism(300,10,12,0);
    cg_begin();
    cg_triangle_limit=100000;
    cg_vertex_limit=65536;
    cg_work_limit=40000000;
    let body=cf_solid(node);
    ft_ok(!cg_error,"closed faceted prism builds");
    let bodies=cg_array();
    cad_part(bodies,body,"prism","Prism","#82b38e");
    let before_tess=cg_work;
    let mesh=cg_tessellate(bodies);
    ft_ok(!j_get(mesh,"error"),"fast-path tessellation succeeds");
    ft_ok(j_value(j_get(mesh,"closed")),"fast-path prism is closed");
    let part=tc_row(mesh,"parts",0);
    ft_ok(j_value(j_get(part,"closed")),"part closed flag is true");
    ft_eq(cg_j_count(j_get(part,"triangles")),1196*3,"exact triangle count preserved");
    ft_gt(cg_number(j_get(part,"volume_mm3")),3000000000,"positive prism volume > 3000 mm^3");
    let bounds=j_get(part,"bounds");
    let lo=tc_row(part,"bounds",0);
    let hi=tc_row(part,"bounds",1);
    ft_eq(cg_number(load64(lo+16)),-15000000,"xmin matches");
    ft_eq(cg_number(load64(hi+16)),5000000,"xmax matches");
    ft_eq(cg_number(load64(load64(load64(lo+16)+24)+24)),-5000000,"zmin matches");
    ft_eq(cg_number(load64(load64(load64(hi+16)+24)+24)),7000000,"zmax matches");
    let tess_work=cg_work-before_tess;
    ft_lt(tess_work,30000,"closed triangle fast path skips KD-tree edge search");

    // Verify CSG subtract with T-junctions still closes via the fallback path.
    cg_begin();
    cg_triangle_limit=100000;
    cg_vertex_limit=65536;
    cg_work_limit=40000000;
    let outer=cg_box(cg_v(20000000,20000000,20000000));
    let inner=cg_transform(cg_box(cg_v(8000000,8000000,8000000)),cg_v(0,0,10000000),cg_v(0,0,0));
    let cut=cg_boolean(outer,inner,"subtract");
    let csg_bodies=cg_array();
    cad_part(csg_bodies,cut,"cut","Cut","#82b38e");
    let csg_mesh=cg_tessellate(csg_bodies);
    ft_ok(!j_get(csg_mesh,"error"),"CSG subtract tessellation succeeds");
    ft_ok(j_value(j_get(csg_mesh,"closed")),"CSG T-junction fallback keeps solid closed");
    return 0;
}
