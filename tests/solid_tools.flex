// Exercise the shared CAD library through the actual editor/export binary.
import "support/geometry.flex";
import "cad/project-access.flex";
import "cad/author.flex";

fn before_all() {tc_setup();ft_setenv("DISPLAY","");ft_setenv("WAYLAND_DISPLAY","");return 0;}
fn after_all() {return tc_cleanup();}
fn tool_apply(path,ops) {return tc_output(ft_vec_push(tc_project(path,"apply"),ops),0);}
fn tool_export(path,name) {return geo_stl(geo_export(path,tc_path(name)));}

fn test_disjoint_cuts_preserve_the_garage_shoulder() {
    // Two remote cutter planes used to tear the small angled wall.
    let part=tool_export(tc_fixture("geometry/shoulder.pcad.ir"),"shoulder.stl");
    geo_volume(part,2288677000,15000);
    ft_le(j_integer(part,"triangles"),100,"avoid splitting unrelated polygons");
    return 0;
}
fn test_solid_tool_history_and_atomic_failure() {
    let path=tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("clearance.pcad"));
    let applied=tool_apply(path,"{\"op\":\"solid_tool\",\"kind\":\"clearance\",\"targetId\":\"Block\",\"margin\":0.25}");
    tc_fields(applied,"{\"lastCreatedId\":\"native-tool-1\",\"saved\":true}");
    let doc=tc_document(path);let node=pc_find(pc_nodes(cad_project_part(doc)),"native-tool-1");
    tc_fields(node,"{\"type\":\"solidTool\",\"kind\":\"clearance\",\"targetId\":\"extrude-1\",\"operation\":\"modify\"}");
    ft_ok(!j_get(node,"op"),"transport field stays out of the model");
    geo_bounds(tool_export(path,"wide.stl"),"[-80.25,80.25,-50.25,50.25,-0.25,60.25]",20);
    tool_apply(path,"{\"op\":\"suppress_feature\",\"feature\":\"native-tool-1\",\"suppressed\":true}");
    geo_bounds(tool_export(path,"plain.stl"),"[-80,80,-50,50,0,60]",20);
    let before=tc_read(path);
    let ops="[{\"op\":\"solid_tool\",\"kind\":\"hull\"},{\"op\":\"solid_tool\",\"kind\":\"refine\",\"maxEdge\":0}]";
    let failed=tc_output(ft_vec_push(tc_project(path,"apply"),ops),1);
    tc_fields(failed,"{\"ok\":false,\"failedOpIndex\":1}");
    tc_unchanged(path,before,m_len(before));
    return 0;
}
fn test_deformation_and_simplification_export() {
    let path=tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("twist.pcad"));
    tool_apply(path,"[{\"op\":\"solid_tool\",\"kind\":\"refine\",\"maxEdge\":35},{\"op\":\"solid_tool\",\"kind\":\"simplify\",\"tolerance\":0.001}]");
    let plain=tool_export(path,"simplified.stl");
    ft_eq(j_integer(plain,"triangles"),12,"remove coplanar subdivision vertices");
    geo_volume(plain,960000000000,1000);
    tool_apply(path,"{\"op\":\"solid_tool\",\"kind\":\"twist\",\"degrees\":30,\"tolerance\":0.25}");
    let twist=tool_export(path,"twist.stl");
    ft_gt(j_integer(twist,"triangles"),12,"adaptive tessellation");
    ft_gt(geo_bound(twist,1),80000000,"twisted upper corners");
    return 0;
}
fn test_implicit_and_binary_solid_tools() {
    let path=tc_write(tc_path("field.pcad"),j_encode(cad_project_new("Lattice")));
    tool_apply(path,"{\"op\":\"solid_tool\",\"kind\":\"implicit\",\"field\":\"gyroid\",\"size\":[20,20,20],\"period\":20,\"band\":0.65,\"cells\":10}");
    ft_gt(j_integer(tool_export(path,"gyroid.stl"),"triangles"),1000,"sampled sheet");
    let pair=tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("pair.pcad"));
    tool_apply(pair,"[{\"op\":\"solid_tool\",\"kind\":\"point-hull\",\"name\":\"Tool\",\"points\":[[0,0,0],[1,0,0],[0,2,0],[0,0,3]]},{\"op\":\"solid_tool\",\"kind\":\"minkowski-difference\",\"targetId\":\"Block\",\"toolId\":\"Tool\"}]");
    geo_bounds(tool_export(pair,"eroded.stl"),"[-80,79,-50,48,0,57]",20);
    return 0;
}
fn test_clipped_gyroid_export() {
    let path=tc_write(tc_path("clipped.pcad"),j_encode(cad_project_new("Thin sheet")));
    tool_apply(path,"{\"op\":\"solid_tool\",\"kind\":\"implicit\",\"field\":\"gyroid_clipped\",\"size\":[20,20,20],\"period\":20,\"band\":0.15,\"cells\":10}");
    let stl=tool_export(path,"clipped.stl");
    geo_bounds(stl,"[0,20,0,20,0,20]",20);
    geo_volume(stl,777726586,5000);
    return 0;
}
fn test_offset_profile_and_intersection() {
    let doc=cad_project_new("Offset");
    ft_ok(cad_project_add_primitive(doc,"native-sketch-1","rectangle",cg_v(0,0,0),cg_v(4000000,5000000,0)),"rectangle");
    let path=tc_write(tc_path("offset.pcad"),j_encode(doc));
    tool_apply(path,"{\"op\":\"extrude\",\"name\":\"Shutter\",\"sketch\":\"native-sketch-1\",\"depth\":4,\"startOffset\":-2}");
    geo_bounds(tool_export(path,"blank.stl"),"[0,4,0,5,-2,2]",20);
    tool_apply(path,"[{\"op\":\"solid_tool\",\"kind\":\"point-hull\",\"name\":\"Mask\",\"points\":[[0,0,0],[6,0,0],[0,6,0],[0,0,6]]},{\"op\":\"solid_tool\",\"kind\":\"intersect\",\"targetId\":\"Shutter\",\"toolId\":\"Mask\"}]");
    geo_bounds(tool_export(path,"intersect.stl"),"[0,4,0,5,0,2]",20);
    let before=tc_read(path);
    let error=tc_output(ft_vec_push(tc_project(path,"apply"),"{\"op\":\"solid_tool\",\"kind\":\"union\",\"targetId\":\"Shutter\",\"toolId\":\"Mask\"}"),1);
    tc_fields(error,"{\"ok\":false}");
    tc_unchanged(path,before,m_len(before));
    return 0;
}
fn test_repair_mesh_roundtrip_and_rejection() {
    let path=tc_write(tc_path("repair.pcad"),j_encode(cad_project_new("Repair")));
    tool_apply(path,"{\"op\":\"solid_tool\",\"kind\":\"repair-mesh\",\"vertices\":[[0,0,0],[6,0,0],[0,1,0],[0,0,1],[0,0,0]],\"triangles\":[0,2,1,1,2,3,0,1,3,2,4,3,1,3,4,0,4,1]}");
    let mesh=tool_export(path,"repaired.stl");
    ft_eq(j_integer(mesh,"triangles"),4,"weld and remove duplicate triangles");
    geo_volume(mesh,1000000,1);
    let original=tc_read(path);
    let error=tc_output(ft_vec_push(tc_project(path,"apply"),"{\"op\":\"solid_tool\",\"kind\":\"repair-mesh\",\"vertices\":[[0,0,0],[6,0,0],[0,1,0],[0,0,1]],\"triangles\":[0,2,1,1,2,3,0,1,3,2,0,9]}"),1);
    tc_fields(error,"{\"ok\":false}");
    tc_unchanged(path,original,m_len(original));
    return 0;
}

fn test_solid_tool_rejects_nonmanifold_union() {
    let path=tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("contact.pcad"));
    let before=tc_read(path);
    // The tetrahedron and block meet at a single corner.
    let ops="[{\"op\":\"solid_tool\",\"kind\":\"point-hull\",\"name\":\"Touch\",\"points\":[[80,50,60],[85,50,60],[80,55,60],[80,50,65]]},{\"op\":\"solid_tool\",\"kind\":\"union\",\"targetId\":\"Block\",\"toolId\":\"Touch\"}]";
    let failed=tc_output(ft_vec_push(tc_project(path,"apply"),ops),1);
    tc_fields(failed,"{\"ok\":false,\"failedOpIndex\":1}");
    tc_unchanged(path,before,m_len(before));
    return 0;
}
