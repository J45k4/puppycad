import "support/bridge.flex";
import "support/base64.flex";

// Alternate the native server and compatibility bridge against one unsaved
// editor session. Each must observe edits made through the other.
global compat_client=0;

fn before_all() {
    live_setup("990x720x24");
    compat_client=rpc_open(bridge_args(1));bridge_tools(compat_client,1);
    return 0;
}

fn after_all() {
    rpc_close(compat_client);
    return live_cleanup();
}

fn compat_call(method,params) {return rpc_call(compat_client,method,tc_json(params));}
fn compat_doc() {return j_get(compat_call("cad_inspect","{}"),"document");}
fn compat_summary() {return j_get(compat_call("cad_inspect","{\"summary\":true}"),"summary");}
fn compat_undo() {return compat_call("cad_apply","{\"ops\":[{\"op\":\"undo\"}]}");}

fn mcp_batch(client,steps,name) {
    let params=tc_copy(j_get(steps,name));
    if j_kind(params)==3 {let array=params;params=j_object();j_add(params,"ops",array);}
    let result=rpc_call(client,"cad_apply",params);
    live_ok(result);
    ft_eq(j_integer(result,"applied"),cg_j_count(j_get(params,"ops")),name);
    return result;
}

fn mcp_shot(client,name,options) {
    let path=live_output(name);
    let mark=m_mark();
    let args=tc_json(options);cg_j_text(args,"out",path);
    let result=rpc_tool(client,"cad_screenshot",args);
    ft_require(!j_value(j_get(result,"isError")),rpc_text(result));
    live_ok(tc_json(rpc_text(result)));
    let image=tc_row(result,"content",1);
    tc_fields(image,"{\"type\":\"image\",\"mimeType\":\"image/png\"}");
    let payload=tc_decode_image(j_string(image,"data"),0);
    tc_unchanged(path,load64(payload),load64(payload+8));
    image_free(tc_image_read(path));
    m_reset(mark);return path;
}

fn mcp_export(client,mode,src,name,assembly) {
    let path=tc_path(name);
    let args=j_object();cg_j_text(args,"mode",mode);cg_j_text(args,"output",path);
    if src {cg_j_text(args,"input",src);}
    if assembly {cg_j_text(args,"assembly",assembly);}
    live_ok(rpc_call(client,"cad_export",args));
    ft_gt(tc_file_size(path),0,name);return path;
}

fn mcp_top_face(query) {
    let face=pc_first(j_get(query,"faces"));let best=0;
    while face {
        if tc_num(tc_get(face,"normal/2"))>900000 {
            if !best || tc_num(tc_get(face,"origin/2"))>tc_num(tc_get(best,"origin/2")) {best=face;}
        }
        face=load64(face+24);
    }
    ft_require(best,"top face");
    let ref=j_object();
    j_add(ref,"sourceId",tc_copy(j_get(best,"sourceId")));j_add(ref,"faceId",tc_copy(j_get(best,"faceId")));
    return ref;
}

fn mcp_bracket(steps) {
    let status=live_call("cad_status",0);live_ok(status);
    ft_ok(j_get(status,"camera"),"initial camera");ft_ge(j_integer(status,"itemCount"),1,"initial part");
    tc_set(steps,"base/ops/0/target",tc_copy(tc_get(status,"activeItem/id")));
    let plate=mcp_batch(live_client,steps,"base");
    ft_ok(load8(j_string(plate,"lastCreatedId")),"extrusion id");
    let query=compat_call("cad_query","{\"include_edges\":true,\"include_faces\":true}");
    ft_ge(cg_j_count(j_get(query,"edges")),4,"plate edges");ft_ge(cg_j_count(j_get(query,"faces")),4,"plate faces");
    let face=mcp_top_face(query);
    tc_set(steps,"boss/0/face",tc_copy(face));tc_set(steps,"boss/3/face",face);
    mcp_batch(live_client,steps,"boss");
    let edge=pc_first(j_get(compat_call("cad_query","{\"include_edges\":true}"),"edges"));
    let indices=j_array();
    while edge && cg_j_count(indices)<2 {
        if tc_num(j_get(edge,"lengthMm"))>=20000000 {j_add(indices,0,tc_copy(j_get(edge,"index")));}
        edge=load64(edge+24);
    }
    ft_require_eq(cg_j_count(indices),2,"two long edges for chamfer");
    let chamfer=tc_json("{\"op\":\"chamfer\",\"size\":1.5,\"name\":\"TopChamfer\"}");
    j_add(chamfer,"edgeIndices",indices);
    tc_fields(live_op(chamfer),"{\"ok\":true,\"applied\":1}");
    mcp_batch(compat_client,steps,"primitives");
    mcp_batch(live_client,steps,"guide");
    tc_set(steps,"collar/0/face",mcp_top_face(live_query("{\"include_faces\":true}")));
    let line=mcp_batch(live_client,steps,"collar");
    ft_require(load8(j_string(line,"lastCreatedId")),"construction line id");
    tc_set(steps,"loft/0/ids/0",tc_copy(j_get(line,"lastCreatedId")));
    mcp_batch(live_client,steps,"loft");
    mcp_batch(live_client,steps,"assembly");
    return 0;
}

fn mcp_requirements() {
    let spec=tc_json("{\"version\":1,\"assembly\":\"MainAssembly\",\"rules\":[{\"id\":\"installed\",\"type\":\"present\",\"instances\":[\"BaseOcc\",\"PinOcc\",\"SpareOcc\"]},{\"id\":\"unmet\",\"type\":\"present\",\"instances\":[\"MissingPart\"]}]}");
    bridge_readonly(spec);
    spec=tc_json("{\"version\":1,\"assembly\":\"MainAssembly\",\"rules\":[{\"id\":\"pin.turn\",\"type\":\"rotation\",\"target\":\"PinOcc\",\"axis\":\"Z\",\"homeDeg\":35,\"rangeDeg\":[0,60],\"stationary\":[\"BaseOcc\"]}]}");
    return bridge_pinned(spec,"PinHinge",-45,0);
}

fn mcp_gap(report) {
    live_ok(report);
    ft_gt(tc_num(j_get(report,"minGapMm")),10000000,"separated pair has over 10 mm clearance");
    return 0;
}

fn mcp_motion(steps) {
    live_action("{\"op\":\"set_camera\",\"yaw\":35,\"pitch\":25,\"zoom\":100,\"pan\":[0,0,0],\"orthographic\":false}");
    let status=live_call("cad_status",0);live_ok(status);
    tc_fields(j_get(status,"camera"),"{\"zoom\":100,\"orthographic\":false}");
    ft_eq(cg_j_count(j_get(compat_summary(),"items")),3,"two parts and one assembly");
    let measure=live_json("cad_measure","{\"a\":\"BaseOcc\",\"b\":\"SpareOcc\"}");
    mcp_gap(measure);tc_fields(measure,"{\"overlapping\":false}");
    let all=compat_call("cad_measure","{}");live_ok(all);
    ft_ge(j_integer(all,"objectCount"),3,"whole assembly");
    mcp_gap(tc_output(live_cmd("measure BaseOcc SpareOcc"),0));
    live_ok(tc_output(ft_vec_push(live_cmd("camera"),"{\"yaw\":38,\"pitch\":28,\"zoom\":110}"),0));

    mcp_batch(live_client,steps,"motion");
    let asm=tc_named(j_get(compat_summary(),"items"),"MainAssembly");
    ft_eq(cg_j_count(j_get(asm,"animations")),1,"one animation");
    ft_str_eq(j_value(tc_get(asm,"animations/0/name")),"HingeSweep","motion name");
    let sweep=compat_call("cad_measure","{\"animation\":\"HingeSweep\",\"samples\":8}");
    tc_fields(sweep,"{\"ok\":true,\"samples\":8}");
    ft_eq(cg_j_count(j_get(sweep,"timeline")),8,"animation timeline");
    live_apply("{\"ops\":[],\"fit\":true,\"save\":true}");
    mcp_shot(compat_client,"mcp-test-assembly.png","{\"yaw\":35,\"pitch\":25,\"fit\":true,\"orthographic\":false}");
    let step=mcp_export(live_client,"export",0,"main-assembly.step","MainAssembly");
    tc_file_has(step,"ISO-10303-21");
    let info=compat_call("cad_export","{\"mode\":\"inspect\"}");live_ok(info);
    ft_str_has(j_string(info,"summary"),"[META v1]","container metadata");
    let json=mcp_export(live_client,"unpack",0,"unpacked.json",0);
    let items=j_get(tc_load(json),"items");ft_eq(cg_j_count(items),3,"saved items");
    let data=j_get(tc_named(items,"MainAssembly"),"data");
    ft_str_eq(j_value(tc_get(data,"animations/0/name")),"HingeSweep","saved animation");
    tc_fields(tc_named(j_get(data,"mates"),"PinHinge"),"{\"limits\":[-45,90]}");
    let packed=mcp_export(compat_client,"pack",json,"repacked.pcad",0);
    ft_str_starts(tc_read(packed),"PCAD","binary round trip");
    let ir=mcp_export(live_client,"ir",packed,"assembly.pcad.ir",0);
    ft_str_starts(tc_read(ir),"pcad-ir 1 {\n","native IR export");
    ft_ok(tc_files_same(ir,mcp_export(compat_client,"ir",json,"compat.pcad.ir",0)),"both MCP bridges agree");
    ft_ok(tc_files_same(packed,mcp_export(live_client,"pack",ir,"from-ir.pcad",0)),"native IR import");
    ft_ok(tc_files_same(json,mcp_export(compat_client,"unpack",ir,"from-ir.json",0)),"compatibility IR import");
    mcp_batch(live_client,steps,"remove");
    live_ok(live_undo());
    return 0;
}

fn mcp_netlist(steps) {
    // Use the tree's context menu before authoring through MCP.
    ui_clicks(80,486,3,1);ui_click(120,580);
    tc_fields(j_get(compat_doc(),"electrical"),"{\"name\":\"Electrical\"}");
    mcp_shot(live_client,"new-netlist-treeview.png","{}");
    live_apply("{\"ops\":[{\"op\":\"open_netlist\",\"open\":false},{\"op\":\"undo\"}]}");
    mcp_batch(live_client,steps,"netlist");
    tc_fields(j_get(compat_summary(),"electrical"),"{\"componentCount\":3,\"netCount\":3,\"netClassCount\":1}");
    let erc=j_get(compat_call("cad_query","{\"include_netlist\":true}"),"erc");
    tc_fields(erc,"{\"status\":\"passed\",\"errorCount\":0,\"warningCount\":0}");
    mcp_shot(compat_client,"netlist-panel-test.png","{\"fit\":true}");
    mcp_batch(compat_client,steps,"conflict");
    erc=j_get(live_query("{\"include_netlist\":true}"),"erc");
    tc_fields(erc,"{\"status\":\"errors\"}");tc_issue(erc,"driver_conflict",1);tc_issue(erc,"unconnected_pin",1);
    compat_undo();
    tc_fields(j_get(live_query("{\"include_netlist\":true}"),"erc"),"{\"status\":\"passed\"}");
    tc_file_has(mcp_export(compat_client,"export",0,"mcp-board.net",0),"(comp (ref \"U1\")");
    let exported=tc_load(mcp_export(live_client,"export",0,"mcp-board.net.json",0));
    tc_fields(j_get(exported,"erc"),"{\"status\":\"passed\"}");
    live_action("{\"op\":\"open_netlist\",\"open\":false}");
    return 0;
}

fn mcp_drag(client,x,y,tx,ty,n,name) {
    ui_pointer(x,y);ui_sync(50);ui_button(1,1);ui_sync(50);
    let i=1;
    while i<=n {ui_pointer(x+(tx-x)*i/n,y+(ty-y)*i/n);ui_sync(20);i=i+1;}
    if name {tc_wait(100);mcp_shot(client,name,"{}");}
    ui_button(1,0);ui_sync(150);return 0;
}

fn mcp_min(a,b) {if a<b {return a;}return b;}
fn mcp_max(a,b) {if a>b {return a;}return b;}

// Project the desired symbol into the fitted 706 x 564 Circuit panel.
fn mcp_symbol(elec,index) {
    let places=tc_get(elec,"sheets/0/placements");
    let left=100000;let right=-100000;let top=100000;let bottom=-100000;
    let p=pc_first(places);
    while p {
        let x=j_integer(p,"x");let y=j_integer(p,"y");
        let sym=j_string(p,"symbol");
        let comp=tc_one(j_get(elec,"components"),"id",j_string(p,"component_id"));
        let pins=cg_j_count(j_get(comp,"pins"));
        let w=176;let h=mcp_max(76,34+((pins+1)/2)*22);
        if m_eq(sym,"resistor") || m_eq(sym,"capacitor") || m_eq(sym,"diode") || m_eq(sym,"led") || m_eq(sym,"inductor") {
            w=100;h=48;
        }else if m_eq(sym,"voltage") {w=56;h=100;}
        else if m_eq(sym,"connector") {w=96;h=mcp_max(56,24+pins*22);}
        let hw=mcp_max(120,w/2+70);let hh=mcp_max(90,h/2+65);
        left=mcp_min(left,x-hw);top=mcp_min(top,y-hh);
        right=mcp_max(right,x+hw);bottom=mcp_max(bottom,y+hh);
        p=load64(p+24);
    }
    let z=mcp_min(706*92/mcp_max(240,right-left),497*88/mcp_max(180,bottom-top));
    z=mcp_max(22,mcp_min(145,z));
    let pan_x=(left+right)/2-706*50/z;let pan_y=(top+bottom)/2-497*50/z;
    p=tc_at(places,index);
    return cg_v(254+(j_integer(p,"x")-pan_x)*z/100,117+(j_integer(p,"y")-pan_y)*z/100,0);
}

fn mcp_coords(p) {
    let xy=j_get(p,"at");
    if xy {return cg_v(tc_num(tc_at(xy,0))/1000,tc_num(tc_at(xy,1))/1000,0);}
    return cg_v(tc_num(j_get(p,"x")),tc_num(j_get(p,"y")),0);
}

fn mcp_deltas(before,after,multi) {
    ft_require_eq(cg_j_count(before),cg_j_count(after),"placement count stable");
    let a=pc_first(before);let b=pc_first(after);let moved=0;let dx=0;let dy=0;
    while a {
        let start=mcp_coords(a);let end=mcp_coords(b);
        let x=load64(end)-load64(start);let y=load64(end+8)-load64(start+8);
        if x || y {
            if multi && moved {ft_eq(x,dx,"common horizontal delta");ft_eq(y,dy,"common vertical delta");}
            moved=moved+1;dx=x;dy=y;
        }
        a=load64(a+24);b=load64(b+24);
    }
    ft_ge(moved,1+multi,"placements moved");
    return 0;
}

fn mcp_schematic(steps) {
    mcp_batch(compat_client,steps,"schematic");
    let summary=tc_get(live_json("cad_inspect","{\"summary\":true}"),"summary/electrical");
    tc_fields(summary,"{\"sheetCount\":1}");tc_fields(tc_row(summary,"sheets",0),"{\"placementCount\":4}");
    let off=tc_image_read(mcp_shot(compat_client,"schematic-editor-test.png","{}"));
    ft_require_eq(image_width(off),960,"standard window width");ft_require_eq(image_height(off),640,"standard window height");
    ui_click(733,96);
    let on=tc_image_read(mcp_shot(compat_client,"schematic-inspector-toggled.png","{}"));
    ui_click(733,96);
    ft_gt((tc_pixel(on,733,83)>>8)&255,150,"enabled inspector border");
    ft_lt((tc_pixel(off,733,83)>>8)&255,70,"disabled inspector border");
    image_free(on);image_free(off);
    compat_call("cad_apply","{\"ops\":[{\"op\":\"open_schematic\",\"open\":true,\"tool\":\"wire\",\"fit\":true}]}");
    let elec=j_get(compat_doc(),"electrical");let before=tc_get(elec,"sheets/0/placements");
    ft_ok(tc_find(before,"component_id",j_string(tc_row(elec,"components",3),"id")),"capacitor placed");
    let p=mcp_symbol(elec,1);let x=load64(p);let y=load64(p+8);
    mcp_drag(compat_client,x,y,x+56,y+56,7,0);
    mcp_deltas(before,tc_get(compat_doc(),"electrical/sheets/0/placements"),0);
    compat_undo();

    compat_call("cad_apply","{\"ops\":[{\"op\":\"open_schematic\",\"open\":true,\"tool\":\"select\",\"fit\":true}]}");
    elec=j_get(compat_doc(),"electrical");before=tc_get(elec,"sheets/0/placements");
    p=mcp_symbol(elec,1);x=load64(p);y=load64(p+8);
    mcp_drag(compat_client,274,138,932,586,7,"circuit-marquee-select.png");
    mcp_drag(compat_client,x,y,x+56,y+56,7,0);
    mcp_deltas(before,tc_get(compat_doc(),"electrical/sheets/0/placements"),1);
    compat_undo();
    tc_expect(tc_get(compat_doc(),"electrical/sheets/0/placements"),before,"single undo restores symbols");
    live_action("{\"op\":\"open_schematic\",\"open\":false}");
    return 0;
}

fn mcp_track_point(node,x,y) {
    return cg_abs(tc_num(tc_at(node,0))-x*1000000)<10000 && cg_abs(tc_num(tc_at(node,1))-y*1000000)<10000;
}

fn mcp_routing(steps) {
    mcp_batch(live_client,steps,"board");
    let summary=j_get(compat_summary(),"electrical");
    tc_fields(summary,"{\"boardCount\":1}");tc_fields(tc_row(summary,"boards",0),"{\"placementCount\":4}");
    let drc=j_get(live_board(),"drc");
    tc_fields(drc,"{\"status\":\"passed\",\"errorCount\":0,\"unroutedCount\":0,\"holeCount\":4,\"zoneCount\":1}");
    ft_ge(j_integer(drc,"trackCount"),4,"routed tracks");
    mcp_shot(live_client,"pcb-editor-test.png","{}");
    let t=pc_first(tc_get(live_doc(),"electrical/boards/0/tracks"));let diagonal=0;
    while t {
        let dx=cg_abs(tc_num(tc_get(t,"end/0"))-tc_num(tc_get(t,"start/0")));
        let dy=cg_abs(tc_num(tc_get(t,"end/1"))-tc_num(tc_get(t,"start/1")));
        if dx>50000 && dy>50000 && cg_abs(dx-dy)<10000 {diagonal=1;}
        t=load64(t+24);
    }
    ft_ok(diagonal,"octilinear route contains a diagonal");
    mcp_batch(live_client,steps,"preserve");
    t=pc_first(tc_get(live_doc(),"electrical/boards/0/tracks"));let found=0;
    while t {
        if mcp_track_point(j_get(t,"start"),12,39) && mcp_track_point(j_get(t,"end"),22,39) {found=1;}
        t=load64(t+24);
    }
    ft_ok(found,"incremental autoroute preserved the manual track");
    tc_fields(j_get(live_board(),"drc"),"{\"errorCount\":0,\"unroutedCount\":0}");
    live_apply("{\"save\":true,\"ops\":[{\"op\":\"auto_route_pcb\"}]}");
    return 0;
}

fn mcp_board_drag(steps) {
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\",\"tool\":\"select\",\"fit\":true}");
    let before=tc_get(live_doc(),"electrical/boards/0/placements");
    let first=mcp_coords(tc_at(before,0));
    // Fit the 64 x 42 mm board in the same 706 x 564 panel.
    let z=mcp_min((706-76)*100000/64000,(564-110)*100000/42000);
    let pan_x=(64000-706*100000/z)/2;let pan_y=(42000-497*100000/z)/2;
    let x=254+(load64(first)-pan_x)*z/100000;
    let y=614-(load64(first+8)-pan_y)*z/100000;
    mcp_drag(live_client,268,136,933,584,7,"pcb-marquee-select.png");
    mcp_drag(live_client,x,y,x+28,y+28,7,0);
    mcp_deltas(before,tc_get(live_doc(),"electrical/boards/0/placements"),1);
    live_undo();
    tc_expect(tc_get(live_doc(),"electrical/boards/0/placements"),before,"single undo restores footprints");

    mcp_batch(compat_client,steps,"clearance");
    let report=j_get(compat_call("cad_query","{\"include_pcb\":true}"),"drc");
    tc_fields(report,"{\"status\":\"errors\"}");tc_issue(report,"copper_clearance",1);
    compat_undo();
    tc_file_has(mcp_export(compat_client,"export",0,"mcp-controller.kicad_pcb",0),"(kicad_pcb");
    return 0;
}

fn mcp_board_size(row) {
    let size=j_get(row,"sizeMm");
    tc_near(tc_at(size,0),64000000,199999,"board width");
    tc_near(tc_at(size,1),42000000,199999,"board height");
    tc_near(tc_at(size,2),1600000,199999,"board thickness");
    return 0;
}

fn mcp_board_views(steps) {
    mcp_batch(live_client,steps,"layers");
    ui_click(561,95);
    let all=mcp_shot(live_client,"pcb-layers-popover-2d.png","{}");
    mcp_batch(live_client,steps,"front");
    let front=mcp_shot(live_client,"pcb-layers-fcu-2d.png","{}");
    ft_ok(!tc_files_same(front,all),"front layer distinct from full board");
    mcp_batch(live_client,steps,"all");
    mcp_batch(compat_client,steps,"iso");
    let iso=mcp_shot(live_client,"pcb-3d-view-test.png","{}");
    mcp_batch(live_client,steps,"bottom");
    mcp_shot(compat_client,"pcb-3d-bottom-test.png","{}");
    mcp_batch(live_client,steps,"camera");
    let status=live_call("cad_status",0);live_ok(status);
    tc_fields(j_get(status,"camera"),"{\"zoom\":40,\"orthographic\":true}");
    mcp_shot(live_client,"pcb-3d-ortho-test.png","{}");
    mcp_batch(live_client,steps,"xray");
    let xray=mcp_shot(live_client,"pcb-layers-3d-xray.png","{}");
    ft_ok(!tc_files_same(xray,iso),"X-ray distinct from solid 3D view");
    mcp_batch(live_client,steps,"solid");

    let sync=mcp_batch(live_client,steps,"sync");
    let id=j_string(sync,"lastCreatedId");ft_require(load8(id),"synced board occurrence");
    let objects=j_get(compat_call("cad_query","{}"),"objects");
    mcp_board_size(tc_named(objects,"ControllerPCB3D"));
    let args=tc_json("{\"b\":\"BaseOcc\"}");cg_j_text(args,"a",id);
    tc_fields(live_call("cad_measure",args),"{\"ok\":true,\"minGapMm\":5}");
    mcp_shot(live_client,"pcb-in-assembly-test.png","{\"view\":\"iso\",\"fit\":true}");
    let file=mcp_export(compat_client,"export",0,"pcb-assembly.step","MainAssembly");
    ft_gt(tc_file_size(file),200,"board in assembly STEP");
    return 0;
}

fn mcp_one_board(query) {
    let item=pc_first(j_get(query,"objects"));let count=0;
    while item {
        if j_get(item,"sizeMm") {mcp_board_size(item);count=count+1;}
        item=load64(item+24);
    }
    ft_eq(count,1,"one board inserted");return 0;
}

fn mcp_drop_board(steps) {
    mcp_batch(live_client,steps,"rename");
    let electrical=j_get(compat_summary(),"electrical");
    tc_fields(electrical,"{\"name\":\"ServoController\"}");
    tc_fields(tc_row(electrical,"boards",0),"{\"name\":\"ServoMainPCB\"}");
    let items=j_get(live_doc(),"items");
    tc_fields(tc_last(items),"{\"name\":\"EnclosureAsm\"}");
    let tree_y=76+72+cg_j_count(items)*26+13;
    // Drop the electrical design on the previous tree row, then undo.
    mcp_drag(live_client,80,tree_y,80,tree_y-26,6,0);
    mcp_one_board(live_query("{}"));
    live_undo();
    tc_expect(j_get(compat_call("cad_query","{}"),"objects"),j_array(),"undo board insertion");
    // Drag the PCB row directly into the enclosure viewport.
    mcp_drag(live_client,80,tree_y+52,560,340,8,"electrical-drag-preview.png");
    mcp_one_board(compat_call("cad_query","{}"));
    mcp_shot(live_client,"electrical-renamed-dragged.png","{\"view\":\"iso\",\"fit\":true}");
    return 0;
}

fn mcp_bom(steps) {
    let result=mcp_batch(live_client,steps,"bom");
    let remove=tc_json("{\"save\":true,\"ops\":[{\"op\":\"remove_bom_item\"}]}");
    cg_j_text(tc_row(remove,"ops",0),"id",j_string(result,"lastCreatedId"));
    live_ok(live_call("cad_apply",remove));
    let report=compat_call("cad_query","{\"include_bom\":true,\"assembly\":\"MainAssembly\"}");live_ok(report);
    ft_ok(!tc_find(tc_get(report,"bom/items"),"name","Temp Spacer"),"removed temporary item by id");
    live_apply("{\"save\":true,\"ops\":[{\"op\":\"undo\"}]}");
    report=compat_call("cad_query","{\"include_bom\":true}");live_ok(report);
    let bom=j_get(report,"bom");let items=j_get(bom,"items");
    tc_fields(bom,"{\"format\":\"puppycad-bom-1\",\"scope\":\"MainAssembly\"}");
    tc_fields(tc_named(items,"Temp Spacer"),"{\"quantity\":2}");
    let servo=tc_named(items,"Feetech STS3215 Smart Servo");
    tc_fields(servo,"{\"kind\":\"actuator\",\"part_number\":\"STS3215-C018\",\"unit_cost_text\":\"19.99\",\"purchasing_identity\":\"declared\"}");
    tc_fields(tc_named(items,"BracketBase"),"{\"quantity\":1,\"extended_cost_text\":\"8.50\"}");
    tc_fields(tc_named(items,"ArmPin"),"{\"quantity\":2}");
    tc_fields(tc_named(items,"M3x10 Socket Head Screw"),"{\"quantity\":8,\"extended_cost_text\":\"1.20\"}");
    tc_fields(tc_named(items,"ATmega328P"),"{\"part_number\":\"ATMEGA328P-AU\"}");
    tc_fields(j_get(bom,"summary"),"{\"actuatorLines\":1}");
    ft_ge(j_integer(j_get(bom,"summary"),"declaredSourcingCount"),4,"declared sourcing");
    live_apply("{\"save\":true,\"ops\":[{\"op\":\"remove_bom_item\",\"name\":\"Temp Spacer\"}]}");
    let csv=mcp_export(compat_client,"export",0,"mcp-test.bom.csv",0);
    tc_file_has(csv,"STS3215-C018");tc_file_has(csv,"91290A115");tc_file_has(csv,"ATMEGA328P-AU");
    let json=mcp_export(compat_client,"export",0,"mcp-test.bom.json",0);
    tc_fields(tc_load(json),"{\"format\":\"puppycad-bom-1\"}");
    let studio=mcp_export(compat_client,"export",ft_path_abs(tc_fixture("sensor-unit.pcad")),"sensor-unit.bom.csv",0);
    tc_file_has(studio,"Controller");
    let packed=mcp_export(compat_client,"pack",0,"bom.pcad",0);
    let doc=tc_load(mcp_export(compat_client,"unpack",packed,"bom-unpacked.json",0));
    tc_fields(tc_get(doc,"bom/items/0"),"{\"part_number\":\"91290A115\"}");
    live_ok(live_action("{\"op\":\"open_bom\",\"open\":true,\"filter\":\"all\",\"select\":\"Feetech STS3215 Smart Servo\"}"));
    mcp_shot(live_client,"bom-view-test.png","{}");
    live_ok(live_action("{\"op\":\"open_bom\",\"open\":true,\"filter\":\"hardware\"}"));
    live_action("{\"op\":\"open_bom\",\"open\":false}");
    return 0;
}

fn test_live_mcp_project() {
    let steps=live_scenario("mcp-bracket");
    mcp_bracket(steps);
    mcp_requirements();
    mcp_motion(steps);
    let electrical=live_scenario("mcp-electrical");
    mcp_netlist(electrical);
    mcp_schematic(electrical);
    mcp_routing(electrical);
    mcp_board_drag(electrical);
    mcp_board_views(electrical);
    mcp_drop_board(electrical);
    mcp_bom(electrical);
    return 0;
}
