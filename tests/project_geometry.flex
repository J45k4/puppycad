// Each series starts with a known drawing, edits it, and compares exported
// solids or solver reports with checked-in reference measurements.
import "support/geometry.flex";
import "cad/project-offset-author.flex";
import "cad/author.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_face_sketch_paths_at_arena_boundary() {
    let doc=tc_document(tc_fixture("face-sketch.pcad"));
    let ids=cg_array();cg_push(ids,"native-sketch-2");cg_push(ids,"native-sketch-3");
    // Keep an actual guard just beyond the available arena. Leave space for
    // the clock, result, sources and a 24-byte vector, but not a JSON node.
    // The feature walker appends to a JSON array, including its tail at +40.
    let mark=m_mark();m_take(8);m_capacity=m_capacity-24;
    m_take(m_capacity-m_used-(16+24+24+24));
    let guard=m_blocks+16+m_capacity;store64(guard+16,12345);
    let paths=cad_project_world_sketch_paths(doc,ids);
    let intact=load64(guard+16);let count=cg_count(paths);
    m_reset(mark);
    ft_eq(intact,12345,"face history stays inside its allocation");
    ft_eq(count,2,"both face sketches resolve in world space");
    return 0;
}

fn series_edit(doc,row) {
    let before=j_encode(doc);
    cg_begin();
    let sketch=j_string(row,"sketch");let op=j_string(row,"command");
    let id=j_string(row,"target");let v=j_get(row,"value");let result=0;
    if m_eq(op,"inspect") {result=cad_project_line_sketch(doc,sketch);}
    else if m_eq(op,"offset") {result=cad_project_add_offset(doc,sketch,id,j_value(v));}
    else if m_eq(op,"length") {result=cad_project_set_line_length(doc,sketch,id,pc_pose_number(v));}
    else if m_eq(op,"center") {result=cad_project_move_point(doc,sketch,id,v);}
    else if m_eq(op,"distance") {result=cad_project_set_distance_expression(doc,sketch,id,j_value(v));}
    else if m_eq(op,"reference") {result=cad_project_toggle_distance_reference(doc,sketch,id);}
    else if m_eq(op,"variable") {result=cad_project_edit_line_variable(doc,sketch,id,j_string(v,"name"),j_string(v,"expression"));}
    else if m_eq(op,"expression") {result=cad_project_set_line_expression(doc,sketch,id,j_value(v));}
    else {
        ft_require(m_eq(op,"p0") || m_eq(op,"p1"),"known sketch command");
        result=cad_project_move_line_endpoint(doc,sketch,id,op,v);
    }
    ft_str_eq(j_encode(doc),before,"line edit preserves its input");
    if j_get(row,"reject") {
        ft_ok(!result,"invalid edit rejected");
        ft_str_has(cg_error,j_string(row,"reject"),op);
        return doc;
    }
    if !result {ft_require(0,cg_error);}
    if j_get(row,"report") {
        tc_expect(result,j_get(row,"report"),"constraint report");
        return doc;
    }
    let expected=tc_patch(tc_copy(doc),j_get(row,"edit"));
    tc_expect(result,expected,op);
    // Reopen edits just as the editor would from the saved graph.
    return tc_copy(result);
}

fn series_ellipse(path,spec) {
    // The exported base rim must be a one-to-one sampling of the analytic
    // rotated ellipse, even when the aspect ratio exceeds 23 to 1.
    let segments=j_integer(spec,"segments");let angle=pc_radians(tc_num(j_get(spec,"rotation")));
    let cosine=f64_cos(angle);let sine=f64_sin(angle);
    let rim=cg_array();let i=0;
    while i<segments {
        let t=f64_div(f64_mul(f64_from_i64(i),0x401921fb54442d18),f64_from_i64(segments));
        let x=f64_mul(f64_from_i64(210000000),f64_cos(t));
        let y=f64_mul(f64_from_i64(9000000),f64_sin(t));
        cg_push(rim,cg_v(f64_to_i64_round(f64_sub(f64_mul(x,cosine),f64_mul(y,sine))),
                         f64_to_i64_round(f64_add(f64_mul(x,sine),f64_mul(y,cosine))),0));
        i=i+1;
    }
    let raw=tc_read(path);let n=geo_u32(raw+80);let found=j_object();i=0;
    while i<n {
        let p=raw+84+i*50+12;
        if geo_u32(p+8) || geo_u32(p+20) || geo_u32(p+32) {
            let j=0;
            while j<3 {
                let v=geo_vertex(p+12*j);
                if !load64(v+16) {
                    let k=0;
                    while k<segments && cg_distance(v,cg_at(rim,k))>=20 {k=k+1;}
                    ft_lt(k,segments,"rim point within 20 nm of ellipse");
                    cg_j_int(found,m_int(k),1);
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    ft_eq(cg_j_count(found),segments,"every rim angle represented");
    return 0;
}

fn series_body(body,expected) {
    if j_get(expected,"name") && load8(j_string(expected,"name")) {
        ft_str_eq(j_string(body,"name"),j_string(expected,"name"),"manufacturing body name");
    }
    geo_bounds(body,j_encode(j_get(expected,"bounds")),100);
    let volume=tc_num(j_get(expected,"volume"));
    ft_gt(j_integer(body,"volume"),0,"positive volume");
    geo_volume(body,volume,volume/100000+1);
    return 0;
}

fn series_export(doc,row) {
    let format=j_string(row,"format");
    let base=tc_path("design");
    let input=tc_write(m_cat(base,".json"),j_encode(doc));
    let dest=m_cat(m_cat(base,"."),format);
    let args=ft_vec_push(ft_vec_push(tc_cmd("--export"),input),dest);
    let option=pc_first(j_get(row,"options"));
    while option {ft_vec_push(args,j_value(option));option=load64(option+24);}
    if j_get(row,"reject") {
        let len=m_take(8);let previous=ft_read_file(dest,len);
        let failure=tc_run(args,1);
        ft_str_has(ft_proc_stderr(failure),j_string(row,"reject"),"invalid design rejected");
        if previous {tc_unchanged(dest,previous,load64(len));}
        else {ft_ok(!ft_exists(dest),"failed export creates no file");}
        return 0;
    }
    if j_get(row,"outputs") {syscall(87,dest,0,0,0,0,0);}
    tc_run(args,0);
    if m_eq(format,"3mf") {
        let model=geo_package(dest);
        if j_get(row,"title") {ft_str_eq(j_string(model,"title"),j_string(row,"title"),"package title");}
        let n=cg_j_count(j_get(row,"bodies"));
        ft_require_eq(cg_j_count(j_get(model,"bodies")),n,"3MF body count");
        let i=0;
        while i<n {series_body(tc_row(model,"bodies",i),tc_row(row,"bodies",i));i=i+1;}
    }else if m_eq(format,"step") {
        ft_eq(tc_count(tc_read(dest),"=FACETED_BREP("),j_integer(row,"solids"),"STEP solid count");
        if geo_step_enabled() {
            geo_step_check(dest,j_get(geo_package(m_cat(base,".3mf")),"bodies"),0);
        }
    }else if j_get(row,"outputs") {
        ft_ok(!ft_exists(dest),"assembly exports separate solids");
        let file=load64(j_get(row,"outputs")+16);
        while file {
            series_body(geo_stl(ft_p_cat3(base,load64(file+32),".stl")),file);
            file=load64(file+24);
        }
    }else {
        series_body(geo_stl(dest),j_get(row,"solid"));
        let ray=pc_first(j_get(row,"surfaces"));
        while ray {
            geo_surfaces(dest,tc_num(tc_at(ray,0)),tc_num(tc_at(ray,1)),j_encode(tc_at(ray,2)));
            ray=load64(ray+24);
        }
        if j_get(row,"ellipse") {series_ellipse(dest,j_get(row,"ellipse"));}
    }
    return 0;
}

fn geometry_series(name,count) {
    let cases=tc_load(ft_p_cat3("tests/fixtures/geometry/",name,".json"));
    ft_require_eq(cg_j_count(cases),count,m_cat("number of cases for ",name));
    let row=pc_first(cases);let doc=0;let i=1;
    while row {
        let failed=ft_case_failed();
        if j_get(row,"fixture") {doc=tc_load(tc_fixture(j_string(row,"fixture")));}
        tc_patch(doc,row);
        if j_get(row,"command") {doc=series_edit(doc,row);}
        else {series_export(doc,row);}
        if !failed && ft_case_failed() {m_print(2,ft_p_cat3(name," case ",m_cat(m_int(i),"\n")));}
        row=load64(row+24);i=i+1;
    }
    return 0;
}

fn test_project_line_solver() {return geometry_series("line_solver",60);}
fn test_project_attached_faces() {return geometry_series("faces",19);}
fn test_project_curves() {return geometry_series("curves",4);}
fn test_project_closed_offsets() {return geometry_series("closed_offset",6);}
fn test_project_offset_profiles() {return geometry_series("offset_profiles",4);}
fn test_project_revolves() {return geometry_series("revolves",18);}
fn test_project_lofts() {return geometry_series("lofts",13);}
fn test_project_edge_finishes() {return geometry_series("edge_finishes",19);}
fn test_project_segmented_profiles() {return geometry_series("profiles",16);}
fn test_project_line_contours() {return geometry_series("line_contours",7);}
fn test_project_assembly() {return geometry_series("assembly",10);}
fn test_project_free_mates() {return geometry_series("free_mates",6);}
