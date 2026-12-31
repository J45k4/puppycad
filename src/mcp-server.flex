// Native zero-dependency MCP (Model Context Protocol, JSON-RPC 2.0 over stdio) server
// in Flexscript. Invoked via `puppycad --mcp [--socket PATH]`.

// Parsed once before the stdio loop. Tool arguments cannot replace these rules.
global puppy_mcp_requirements=0;
global puppy_mcp_sandbox_dir=0;
global puppy_mcp_rbuf=0;
global puppy_mcp_rpos=0;
global puppy_mcp_rlen=0;
global puppy_mcp_eof=0;

fn puppy_mcp_write_str(s) {
    if !s {return 1;}
    return puppy_write_all(1,s,m_len(s));
}
fn puppy_mcp_json_str(s) {
    let b=m_buffer();
    m_escape(b,s,1);
    return m_data(b);
}
fn puppy_mcp_b64_encode(src,len,dst) {
    let alpha="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let i=0;let j=0;
    while i<len {
        let b0=load8(src+i);
        let b1=0;let has1=0;
        if i+1<len {b1=load8(src+i+1);has1=1;}
        let b2=0;let has2=0;
        if i+2<len {b2=load8(src+i+2);has2=1;}
        let n=(b0<<16)|(b1<<8)|b2;
        store8(dst+j,load8(alpha+((n>>18)&63)));
        store8(dst+j+1,load8(alpha+((n>>12)&63)));
        if has1 {store8(dst+j+2,load8(alpha+((n>>6)&63)));}else {store8(dst+j+2,61);}
        if has2 {store8(dst+j+3,load8(alpha+(n&63)));}else {store8(dst+j+3,61);}
        i=i+3;j=j+4;
    }
    return j;
}

// Reads one newline-terminated line from stdin using the persistent 64 KiB heap buffer.
// Returns NUL-terminated string inside the current UI arena, or 0 on EOF.
fn puppy_mcp_read_line() {
    if puppy_mcp_eof && puppy_mcp_rpos>=puppy_mcp_rlen {return 0;}
    let line=m_buffer();
    while 1 {
        if puppy_mcp_rpos>=puppy_mcp_rlen {
            if puppy_mcp_eof {
                let sz=load64(line+8);
                if sz<=0 {return 0;}
                if load8(m_data(line)+sz-1)==13 {store8(m_data(line)+sz-1,0);}
                return m_data(line);
            }
            let n=syscall(0,0,puppy_mcp_rbuf,65536,0,0,0);
            if n== -4 {n=0;}
            else if n<=0 {puppy_mcp_eof=1;}
            else {puppy_mcp_rpos=0;puppy_mcp_rlen=n;}
        }else {
            let start=puppy_mcp_rpos;
            let cur=start;
            let nl=0;
            while cur<puppy_mcp_rlen && !nl {
                if load8(puppy_mcp_rbuf+cur)==10 {nl=1;}
                else {cur=cur+1;}
            }
            if cur>start {
                let chunk=cur-start;
                if load64(line+8)+chunk<4194304 {
                    m_append(line,puppy_mcp_rbuf+start,chunk);
                }
            }
            if nl {
                puppy_mcp_rpos=cur+1;
                let sz=load64(line+8);
                let data=m_data(line);
                if sz>0 && load8(data+sz-1)==13 {store8(data+sz-1,0);}
                return data;
            }
            puppy_mcp_rpos=cur;
        }
    }
    return 0;
}

fn puppy_mcp_send_result_raw(id_json,result_json) {
    puppy_mcp_write_str("{\"jsonrpc\":\"2.0\",\"id\":");
    puppy_mcp_write_str(id_json);
    puppy_mcp_write_str(",\"result\":");
    puppy_mcp_write_str(result_json);
    puppy_mcp_write_str("}\n");
    return 1;
}
fn puppy_mcp_send_error(id_json,code,msg) {
    puppy_mcp_write_str("{\"jsonrpc\":\"2.0\",\"id\":");
    puppy_mcp_write_str(id_json);
    puppy_mcp_write_str(",\"error\":{\"code\":");
    puppy_mcp_write_str(j_signed(code));
    puppy_mcp_write_str(",\"message\":");
    puppy_mcp_write_str(puppy_mcp_json_str(msg));
    puppy_mcp_write_str("}}\n");
    return 1;
}
fn puppy_mcp_send_tool_text(id_json,text,is_error) {
    puppy_mcp_write_str("{\"jsonrpc\":\"2.0\",\"id\":");
    puppy_mcp_write_str(id_json);
    puppy_mcp_write_str(",\"result\":{\"content\":[{\"type\":\"text\",\"text\":");
    puppy_mcp_write_str(puppy_mcp_json_str(text));
    puppy_mcp_write_str("}],\"isError\":");
    if is_error {puppy_mcp_write_str("true");}else {puppy_mcp_write_str("false");}
    puppy_mcp_write_str("}}\n");
    return 1;
}
fn puppy_mcp_is_blank(s) {
    if !s {return 1;}
    let i=0;
    while load8(s+i) {
        let c=load8(s+i);
        if c!=32 && c!=9 && c!=13 && c!=10 {return 0;}
        i=i+1;
    }
    return 1;
}

fn puppy_mcp_tools_json() {
    let b=m_buffer();
    m_text(b,"{\"tools\":[");
    m_text(b,"{\"name\":\"cad_status\",\"description\":\"Get the live PuppyCAD GUI status: open file path, format (binary, JSON or text IR), workspace mode, active Part/Assembly, itemCount, camera state, and current selection.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{},\"additionalProperties\":false}},");
    m_text(b,"{\"name\":\"cad_inspect\",\"description\":\"Read the live PuppyCAD document (full JSON or compact summary of items/sketches/features/instances/mates).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"summary\":{\"type\":\"boolean\",\"description\":\"Return compact item/feature/mate outline instead of full geometry.\"}}}},");
    m_text(b,"{\"name\":\"cad_query\",\"description\":\"Query live evaluated 3D geometry: scene bounds, per-body/occurrence bounds in mm, colors/materials, selection, and optional part edges/faces, electrical netlist/ERC, PCB boards & DRC, Bill of Materials (BOM), mass properties / center of gravity / weight distribution / inertia tensor, Mechanical Rules Check (MRC), shell audit, beam FEA, or aerodynamics.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"include_edges\":{\"type\":\"boolean\",\"description\":\"Include indexed straight edges for the active part.\"},\"include_faces\":{\"type\":\"boolean\",\"description\":\"Include planar/cylindrical face IDs, origins, and normals for the active part.\"},\"include_netlist\":{\"type\":\"boolean\",\"description\":\"Include the electrical netlist and live ERC diagnostic report.\"},\"include_pcb\":{\"type\":\"boolean\",\"description\":\"Include PCB boards and live DRC diagnostic report.\"},\"include_bom\":{\"type\":\"boolean\",\"description\":\"Include the structured Bill of Materials (mechanical parts, actuators/smart servos, PCBs, electrical components, hardware) annotated with mass properties.\"},\"include_bom_usage\":{\"type\":\"boolean\",\"description\":\"Report unused BOM items, mismatched quantities and invalid allocations. Omit assembly for unusedInProject across all assemblies.\"},\"include_mass\":{\"type\":\"boolean\",\"description\":\"Include massProperties: solid-volume mass estimates, overrides, unknown-mass warnings, center of gravity, inertia tensor, surface area, weight distribution (byKind, byCategory, balance), and per-occurrence details.\"},\"include_audit\":{\"type\":\"boolean\",\"description\":\"Include shellAudit solid-slab mass-savings report.\"},\"include_fea\":{\"type\":\"boolean\",\"description\":\"Include beamFea spaceframe structural analysis.\"},\"include_aero\":{\"type\":\"boolean\",\"description\":\"Include aero frontal area and EV energy/range estimate.\"},\"include_section_props\":{\"type\":\"boolean\",\"description\":\"Include sectionProps cross-section summary.\"},\"include_mrc\":{\"type\":\"boolean\",\"description\":\"Return mechanical connections, joint coverage, mesh collisions, clearances and saved mechanical checks. Use mrc.status to determine success.\"},\"require_joint_specs\":{\"type\":\"boolean\",\"description\":\"With include_mrc, require physical connections for rotating and sliding mates.\"},\"sweep_joints\":{\"type\":\"boolean\",\"description\":\"With include_mrc, check travel between poses of hinges, wheels and sliders. Inspect sweepComplete and issues.\"},\"board\":{\"type\":\"string\",\"description\":\"Optional PCB board ID or name for DRC.\"},\"assembly\":{\"type\":\"string\",\"description\":\"Optional assembly ID or name for BOM, mass, or MRC scoping.\"},\"animation\":{\"type\":\"string\",\"description\":\"With include_mrc, check all tracks together including motion between keyframes.\"},\"samples\":{\"type\":\"integer\",\"description\":\"With include_mrc, request 2 to 4096 poses per joint or clip. Keyframes and adaptive probes are additional.\"},\"include_pdn\":{\"type\":\"boolean\",\"description\":\"Include 4-layer copper PDN DC resistance analysis.\"},\"pdn\":{\"type\":\"object\",\"description\":\"Optional PDN query {net, fromRef, toRef, fromPos, toPos, gridMm, outerCopperUm, innerCopperUm}.\"},\"include_section\":{\"type\":\"boolean\",\"description\":\"Include 2D cross-section slice summary.\"},\"axis\":{\"type\":\"string\",\"description\":\"Section axis (X|Y|Z).\"},\"offsetMm\":{\"type\":\"number\",\"description\":\"Section plane offset in mm.\"}}}},");
    m_text(b,"{\"name\":\"cad_analyze\",\"description\":\"Run native Flexscript engineering simulation & optimization: shell_audit, section_props, beam_fea, size_opt, solid_fea, topo_opt, aero (frontal area + optional 3D LBM LES CFD + EV Wh/km/range), crash (explicit dynamic elastoplastic crush-can/shell impact), vehicle (four-corner dynamics), motor (coupled drive review) or an individual motor study. Inspect status and issues separately from ok.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"kind\":{\"type\":\"string\",\"enum\":[\"shell_audit\",\"section_props\",\"beam_fea\",\"size_opt\",\"solid_fea\",\"topo_opt\",\"aero\",\"crash\",\"vehicle\",\"motor\",\"winding\",\"electromagnetics\",\"thermal_network\",\"gear_analysis\",\"tolerance_stack\",\"bearing_load\",\"power_integrity\",\"fatigue\",\"drive_cycle\"],\"description\":\"Simulation/optimization analysis kind.\"},\"spec\":{\"type\":\"object\",\"description\":\"Optional analysis specification fields merged into the request.\"}},\"required\":[\"kind\"]}},");
    if puppy_mcp_requirements {
        m_text(b,"{\"name\":\"cad_check_requirements\",\"description\":\"Read the product rules pinned at startup and check them against the current assembly. After each edit, inspect requirements.passed and resolve the remaining failures.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{},\"additionalProperties\":false}},");
    }else {
        m_text(b,"{\"name\":\"cad_check_requirements\",\"description\":\"Check the current assembly against independent version 1 product rules (present, rotation, electricSlide, mechanical, bomUsage, mass). Mass rules accept maxMassKg, minMassKg, centerOfMassBoundsMm and requireLocated, and fail on unknown mass or quantity mismatches. Mechanical rules accept connectionPaths (each with id, ordered instances and optional kinds per adjacent pair), sweepJoints, animation, samples, requireJointSpecs, minCableConnections, minClearanceMm, toleranceMm and checks for motion, clearance, pinch, ground, insertion, removal, assemblyPath (axial approach), bearingFit (coaxial lands and diametral limits) and toolAccess. Insertion and removal accept optional waypointsMm in travel order. Read only. Fix failing IDs via cad_apply and rerun the same rules until passed is true. An ok response alone does not mean the design passed.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"requirements\":{\"type\":\"object\",\"required\":[\"version\",\"assembly\",\"rules\"],\"properties\":{\"version\":{\"type\":\"integer\",\"enum\":[1]},\"assembly\":{\"type\":\"string\"},\"rules\":{\"type\":\"array\",\"minItems\":1,\"items\":{\"type\":\"object\",\"required\":[\"id\",\"type\"]}}}}},\"required\":[\"requirements\"],\"additionalProperties\":false}},");
    }
    m_text(b,"{\"name\":\"cad_measure\",\"description\":\"Measure pairwise clearance/overlap between two objects, scan all pairs (AABB or exact BVH mesh), or sweep an assembly animation clip for minGapMm & collisions.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"a\":{\"type\":\"string\",\"description\":\"First object ID or name (omit both a and b to scan all pairs for overlaps).\"},\"b\":{\"type\":\"string\",\"description\":\"Second object ID or name.\"},\"animation\":{\"type\":\"string\",\"description\":\"Optional animation ID/name to collision-sweep across its duration.\"},\"samples\":{\"type\":\"integer\",\"description\":\"Timeline buckets for an animation sweep, 2 to 4096, default 16.\"},\"mesh\":{\"type\":\"boolean\",\"description\":\"Optional: use exact BVH triangle-mesh overlap instead of AABB bounds.\"},\"clearance\":{\"type\":\"boolean\",\"description\":\"Return minClearanceMm and meshOverlapping for the two evaluated solids. minGapMm and overlapping describe their boxes.\"}}}},");
    m_text(b,"{\"name\":\"cad_apply\",\"description\":\"Apply an atomic batch of CAD operations directly to the live open PuppyCAD GUI (one Ctrl+Z Undo step, immediate 3D update). Ops: create_part (supports massKg, densityKgM3), create_assembly, delete_item, open_item, rename, add_sketch (plane|face), add_rectangle, add_circle (segments), add_line, add_polygon, add_arc, add_spline, add_ellipse, add_slot, add_regular_polygon, add_point, toggle_construction, extrude (endCondition,flip,targetId,startOffset), revolve, loft, solid_tool (kind: union, subtract, intersect, hull, hull-pair, point-hull, minkowski-sum, minkowski-difference, clearance, cleanup, repair-mesh, simplify, refine, warp, twist, bend, implicit), fillet, chamfer, edge_finish, set_dimension, suppress_feature, delete_feature, rollback, set_plane_visibility, insert_occurrence (translation,rotation,scale,color,material,massKg,densityKgM3), move_occurrence, remove_occurrence, replace_occurrence_part, set_collision, set_appearance, add_mate (prismatic supports limits and electricDrive), ground_occurrence, remove_mate, drive_mate (angle or electric slider control and distanceMm), solve_assembly, add_coupling, remove_coupling, set_mate_limits, create_animation, delete_animation, set_keyframe (electric sliders use distanceMm), open_motion, add_net_class, remove_net_class, add_component (supports massKg, densityKgM3), remove_component, add_net, remove_net, connect_pin, disconnect_pin, set_pin_no_connect, open_netlist, generate_schematic, place_symbol, wire_pins, open_schematic, generate_pcb, set_board_outline, place_footprint, add_track, remove_track, add_via, add_mounting_hole, add_copper_zone, add_pcb_text, update_pcb_text, remove_pcb_text, auto_place_pcb (seed, seeds), auto_route_pcb (preserveExisting, seed, seeds), start_autoroute_race (baseSeed, seeds, cols, rows, preserveExisting, paused, hideSidebar, optimizePlacement), step_autoroute_race, apply_autoroute_race (index, keepOpen), cancel_autoroute_race, sync_pcb_to_3d, open_pcb (view: 2d|3d, visibleLayers, showLayers, focusComponent, focusNet), focus_pcb_item (component|net), set_bom_meta (target|instance|part|actuator|board|component, manufacturer, part_number, supplier, supplier_sku, procurement, unit_cost, material, category, massKg, densityKgM3), set_mass (target|instance|part|actuator|board|component, massKg, densityKgM3, material; null clears), add_bom_item (supports massKg, densityKgM3), remove_bom_item, open_bom, set_mech_rules (minClearanceMm, toleranceMm per part, checkRevoluteJoints, checkPrismaticJoints, minCableConnections, checkCables, minCableBendRadiusMm, cablePortSeatToleranceMm, maxCableGuideOffsetMm, strictCableSeating, strictCableRouting, checks), add_mount_interface, remove_mount_interface, add_mech_connection, remove_mech_connection, auto_route_cables (assembly, cables, snapPorts, fixBadPorts, clearanceMm, minSlackMm, maxGuides, anchorToSurface, maxGuideOffsetMm, animations, sweepSamples, autoLength, preserveExisting), add_joint_type, remove_joint_type, open_mrc (filter gaps for clearance or collisions for penetration), set_mesh_budget, import_step, add_pipe_sweep, add_hardware, import_footprint, add_land_pattern, set_board_stackup, add_keepout, add_registration_check, set_footprint_model, export_pcb_fab, export_section, set_section, create_checkpoint (name), restore_history (id, name), open_history (open, filter, compareId), set_camera, view, undo, redo, save.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"ops\":{\"type\":\"array\",\"items\":{\"type\":\"object\"},\"description\":\"Ordered list of operation objects, each with an 'op' field.\"},\"fit\":{\"type\":\"boolean\",\"description\":\"Optional: fit camera to updated geometry.\"},\"save\":{\"type\":\"boolean\",\"description\":\"Optional: save to disk after applying the batch.\"}},\"required\":[\"ops\"]}},");
    m_text(b,"{\"name\":\"cad_set_doc\",\"description\":\"Replace the full live PuppyCAD document atomically (for advanced features or biscuit studio-v1 docs). Updates the live 3D GUI immediately as one Undo step.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"document\":{\"type\":\"object\",\"description\":\"Full PuppyCAD v4 or studio-v1 document JSON.\"},\"fit\":{\"type\":\"boolean\",\"description\":\"Optional: fit camera to updated geometry.\"},\"save\":{\"type\":\"boolean\",\"description\":\"Optional: save to disk after updating.\"}},\"required\":[\"document\"]}},");
    m_text(b,"{\"name\":\"cad_screenshot\",\"description\":\"Capture a PNG screenshot directly from the live PuppyCAD 3D viewport with optional preset, camera, clean/overlay, and native HUD controls.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"view\":{\"type\":\"string\",\"enum\":[\"current\",\"iso\",\"top\",\"front\",\"right\",\"back\",\"left\",\"bottom\",\"fit\"],\"description\":\"Optional camera preset to switch to before capturing.\"},\"yaw\":{\"type\":\"number\",\"description\":\"Camera yaw in degrees.\"},\"pitch\":{\"type\":\"number\",\"description\":\"Camera pitch in degrees.\"},\"roll\":{\"type\":\"number\",\"description\":\"Camera roll in degrees.\"},\"zoom\":{\"type\":\"number\",\"description\":\"Camera zoom (12..2000).\"},\"pan\":{\"type\":\"array\",\"items\":{\"type\":\"number\"},\"description\":\"Camera pan [x, y, z] in mm.\"},\"orthographic\":{\"type\":\"boolean\",\"description\":\"Use orthographic projection.\"},\"fit\":{\"type\":\"boolean\",\"description\":\"Fit camera to scene bounds.\"},\"out\":{\"type\":\"string\",\"description\":\"Optional output PNG path (defaults to a temporary file).\"},\"animation\":{\"type\":\"string\",\"description\":\"Vehicle study name or ID.\"},\"hud\":{\"type\":\"string\",\"description\":\"Optional HUD spec JSON path or inline JSON object for multi-pane layout and mate telemetry.\"},\"at_ms\":{\"type\":\"integer\",\"description\":\"Vehicle or HUD simulation time in milliseconds.\"},\"clean\":{\"type\":\"boolean\",\"description\":\"Hide all GUI chrome (toolbar, Design tree, ViewCube) and render pure 3D.\"},\"studio\":{\"type\":\"boolean\",\"description\":\"Use Studio lighting, soft shadows and a light background. False selects Design. Omit to keep the current lighting.\"},\"grid\":{\"type\":\"boolean\",\"description\":\"Show reference floor grid.\"},\"planes\":{\"type\":\"boolean\",\"description\":\"Show/hide Top/Front/Right reference planes.\"},\"sketches\":{\"type\":\"boolean\",\"description\":\"Show/hide 3D sketches.\"},\"dimensions\":{\"type\":\"boolean\",\"description\":\"Show 3D bounding-box dimensions.\"}}}},");
    m_text(b,"{\"name\":\"cad_record\",\"description\":\"Record a clean 3D turntable, camera orbit, assembly motion animation, or multi-pane HUD explainer video to .gif, .mp4, .webm, or a PNG frame directory.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"out\":{\"type\":\"string\",\"description\":\"Output .gif, .mp4, .webm path, or directory for PNG frames.\"},\"animation\":{\"type\":\"string\",\"description\":\"Optional assembly animation clip name/ID to play during recording.\"},\"hud\":{\"type\":\"string\",\"description\":\"Optional HUD spec JSON path or inline JSON object for multi-pane layout, timeline segments, and mate telemetry.\"},\"frames\":{\"type\":\"integer\",\"description\":\"Frame count (2..240, or up to 1200 with hud timeline, default 36).\"},\"fps\":{\"type\":\"integer\",\"description\":\"Frames per second (1..60, default 24).\"},\"yaw_span\":{\"type\":\"number\",\"description\":\"Turntable yaw sweep in degrees (default 360 for turntable, 0 for clip).\"},\"view\":{\"type\":\"string\",\"enum\":[\"current\",\"iso\",\"top\",\"front\",\"right\",\"back\",\"left\",\"bottom\",\"fit\"]},\"yaw\":{\"type\":\"number\"},\"pitch\":{\"type\":\"number\"},\"zoom\":{\"type\":\"number\"},\"orthographic\":{\"type\":\"boolean\"},\"fit\":{\"type\":\"boolean\"},\"clean\":{\"type\":\"boolean\",\"description\":\"Hide GUI chrome (default true).\"},\"studio\":{\"type\":\"boolean\",\"description\":\"Use Studio lighting, soft shadows and a light background. False selects Design. Omit to keep the current lighting.\"},\"grid\":{\"type\":\"boolean\",\"description\":\"Show reference floor grid.\"},\"planes\":{\"type\":\"boolean\",\"description\":\"Show/hide Top/Front/Right reference planes.\"},\"sketches\":{\"type\":\"boolean\",\"description\":\"Show/hide 3D sketches.\"},\"dimensions\":{\"type\":\"boolean\",\"description\":\"Show 3D bounding-box dimensions.\"}},\"required\":[\"out\"]}},");
    m_text(b,"{\"name\":\"cad_catalog_list\",\"description\":\"List and search designs stored in the PuppyCAD FlexDB project catalog (--server mode).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"q\":{\"type\":\"string\",\"description\":\"Optional search query matching name, id, description, tags, or summary.\"},\"domain\":{\"type\":\"string\",\"enum\":[\"all\",\"3d\",\"pcb\",\"3d+pcb\"],\"description\":\"Optional domain filter.\"},\"live\":{\"type\":\"boolean\",\"description\":\"Only show designs with active multiplayer peers.\"}}}},");
    m_text(b,"{\"name\":\"cad_catalog_open\",\"description\":\"Switch the active remote project on the PuppyCAD server (or create a new blank design with create=true).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\",\"description\":\"Project slug ID in the server catalog.\"},\"create\":{\"type\":\"boolean\",\"description\":\"Create the project on the server if it does not exist.\"},\"name\":{\"type\":\"string\",\"description\":\"Optional display filename when creating.\"},\"description\":{\"type\":\"string\",\"description\":\"Optional project description.\"},\"tags\":{\"type\":\"string\",\"description\":\"Optional comma-separated tags.\"}},\"required\":[\"project\"]}},");
    m_text(b,"{\"name\":\"cad_export\",\"description\":\"Export a saved .pcad, .pcad.ir or .json file to .step, .stl, .3mf, .pdf, .net (KiCad netlist), .net.json (JSON netlist + ERC), .kicad_pcb (KiCad 8 board), .bom.csv, .csv, or .bom.json, or convert and inspect PCAD files. Use mode ir for Git-friendly .pcad.ir output.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"input\":{\"type\":\"string\",\"description\":\"Input .pcad, .pcad.ir or .json path (defaults to currently open GUI file).\"},\"output\":{\"type\":\"string\",\"description\":\"Output file path (.step, .stl, .3mf, .pdf, .net, .net.json, .kicad_pcb, .bom.csv, .csv, .bom.json, .pcad, .pcad.ir, or .json, omitted for mode=inspect).\"},\"mode\":{\"type\":\"string\",\"enum\":[\"export\",\"pack\",\"unpack\",\"ir\",\"inspect\"],\"description\":\"Default 'export'.\"},\"assembly\":{\"type\":\"string\",\"description\":\"Optional assembly ID or name to export.\"}}}}");
    m_text(b,"]}");
    return m_data(b);
}

fn puppy_mcp_resp_ok(resp) {
    let p=j_parse(resp);
    if !p {return 0;}
    return j_value(j_get(p,"ok"))!=0;
}

fn puppy_mcp_copy_cam(req,args) {
    let view=j_string(args,"view");
    if m_len(view) {cg_j_text(req,"view",view);}
    let hud=j_string(args,"hud");if m_len(hud) {cg_j_text(req,"hud",hud);}
    if j_get(args,"at_ms") {cg_j_int(req,"at_ms",j_integer(args,"at_ms"));}
    let anim=j_string(args,"animation");if m_len(anim) {cg_j_text(req,"animation",anim);}
    let keys=cg_array();cg_push(keys,"yaw");cg_push(keys,"pitch");cg_push(keys,"roll");cg_push(keys,"zoom");
    let i=0;
    while i<cg_count(keys) {
        let k=cg_at(keys,i);let v=j_get(args,k);
        if v {j_add(req,k,j_parse(j_encode(v)));}
        i=i+1;
    }
    if j_get(args,"pan") {j_add(req,"pan",j_parse(j_encode(j_get(args,"pan"))));}
    if j_get(args,"orthographic") {j_add(req,"orthographic",j_new(5,j_value(j_get(args,"orthographic"))!=0));}
    if j_value(j_get(args,"fit")) {j_add(req,"fit",j_new(5,1));}
    if j_get(args,"clean") {j_add(req,"clean",j_new(5,j_value(j_get(args,"clean"))!=0));}
    if j_get(args,"studio") {j_add(req,"studio",j_new(5,j_value(j_get(args,"studio"))!=0));}
    if j_get(args,"grid") {j_add(req,"grid",j_new(5,j_value(j_get(args,"grid"))!=0));}
    if j_get(args,"planes") {j_add(req,"planes",j_new(5,j_value(j_get(args,"planes"))!=0));}
    if j_get(args,"sketches") {j_add(req,"sketches",j_new(5,j_value(j_get(args,"sketches"))!=0));}
    if j_get(args,"dimensions") {j_add(req,"dimensions",j_new(5,j_value(j_get(args,"dimensions"))!=0));}
    return 1;
}

fn puppy_mcp_record(sock,id_json,args) {
    let out_path=j_string(args,"out");
    if !m_len(out_path) {return puppy_mcp_send_tool_text(id_json,"Missing 'out' path",1);}
    let req=j_object();
    cg_j_text(req,"cmd","record");
    cg_j_text(req,"out",out_path);
    if j_get(args,"frames") {cg_j_int(req,"frames",j_integer(args,"frames"));}
    if j_get(args,"fps") {cg_j_int(req,"fps",j_integer(args,"fps"));}
    if j_get(args,"yaw_span") {j_add(req,"yaw_span",j_parse(j_encode(j_get(args,"yaw_span"))));}
    puppy_mcp_copy_cam(req,args);
    let resp=puppy_live_client_rpc(sock,j_encode(req));
    if !resp {
        if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        return puppy_mcp_send_tool_text(id_json,"Failed to communicate with live PuppyCAD GUI",1);
    }
    return puppy_mcp_send_tool_text(id_json,resp,!puppy_mcp_resp_ok(resp));
}

fn puppy_mcp_screenshot(sock,id_json,args) {
    let out_path=j_string(args,"out");
    let is_temp=0;
    if !m_len(out_path) {
        is_temp=1;
        out_path=m_cat("/tmp/puppycad-mcp-",m_cat(m_int(syscall(39,0,0,0,0,0,0)),".png"));
    }
    let req=j_object();
    cg_j_text(req,"cmd","screenshot");
    cg_j_text(req,"out",out_path);
    puppy_mcp_copy_cam(req,args);
    let resp=puppy_live_client_rpc(sock,j_encode(req));
    if !resp {
        if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        return puppy_mcp_send_tool_text(id_json,"Failed to communicate with live PuppyCAD GUI",1);
    }
    if !puppy_mcp_resp_ok(resp) {return puppy_mcp_send_tool_text(id_json,resp,1);}
    let fd=syscall(2,out_path,0x80000,0,0,0,0);
    if fd<0 {
        if is_temp {syscall(87,out_path,0,0,0,0,0);}
        return puppy_mcp_send_tool_text(id_json,"Cannot read captured PNG screenshot",1);
    }
    // Stream PNG -> base64 directly to stdout in 3072-byte (exact 3-byte aligned) chunks.
    puppy_mcp_write_str("{\"jsonrpc\":\"2.0\",\"id\":");
    puppy_mcp_write_str(id_json);
    puppy_mcp_write_str(",\"result\":{\"content\":[{\"type\":\"text\",\"text\":");
    puppy_mcp_write_str(puppy_mcp_json_str(resp));
    puppy_mcp_write_str("},{\"type\":\"image\",\"mimeType\":\"image/png\",\"data\":\"");
    let in_buf=m_take(3072);
    let b64_buf=m_take(4096);
    let eof=0;
    while !eof {
        let have=0;
        while have<3072 && !eof {
            let n=syscall(0,fd,in_buf+have,3072-have,0,0,0);
            if n>0 {have=have+n;}
            else if n==0 {eof=1;}
            else if n!=-4 {eof=1;}
        }
        if have>0 {
            let enc_len=puppy_mcp_b64_encode(in_buf,have,b64_buf);
            puppy_write_all(1,b64_buf,enc_len);
        }
    }
    puppy_mcp_write_str("\"}],\"isError\":false}}\n");
    syscall(3,fd,0,0,0,0,0);
    if is_temp {syscall(87,out_path,0,0,0,0,0);}
    return 1;
}

fn puppy_mcp_export(sock,id_json,args) {
    let mode=j_string(args,"mode");
    if !m_len(mode) {mode="export";}
    let output=j_string(args,"output");
    if !m_eq(mode,"inspect") && !m_len(output) {return puppy_mcp_send_tool_text(id_json,"Missing 'output' path",1);}
    let in_path=j_string(args,"input");
    if !m_len(in_path) {
        let st_resp=puppy_live_client_rpc(sock,"{\"cmd\":\"status\"}");
        if !st_resp {
            if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
            return puppy_mcp_send_tool_text(id_json,"No input path provided and no live PuppyCAD session found.",1);
        }
        let st=j_parse(st_resp);
        in_path=j_string(st,"path");
        if !st || !j_value(j_get(st,"ok")) || !m_len(in_path) {
            return puppy_mcp_send_tool_text(id_json,"No input path provided and no open GUI path found.",1);
        }
    }
    if m_eq(mode,"inspect") {
        let raw_in=puppy_read_bytes(in_path);
        if !raw_in {return puppy_mcp_send_tool_text(id_json,"Cannot open input file",1);}
        let summary=puppy_file_summary(raw_in,in_path);
        if !summary {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"input",in_path);cg_j_text(res,"summary",summary);
        return puppy_mcp_send_tool_text(id_json,j_encode(res),0);
    }
    if m_eq(mode,"pack") || m_eq(mode,"unpack") || m_eq(mode,"ir") {
        let raw=puppy_read_bytes(in_path);
        if !raw {return puppy_mcp_send_tool_text(id_json,"Cannot open input file",1);}
        let payload=puppy_convert_payload(raw,in_path,mode,output);
        if !payload {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        if !puppy_write(output,load64(payload),load64(payload+8)) {
            return puppy_mcp_send_tool_text(id_json,"Cannot write PCAD output",1);
        }
        let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"output",output);
        cg_j_text(res,"detail",m_cat("Wrote ",m_cat(m_int(load64(payload+8))," bytes")));
        return puppy_mcp_send_tool_text(id_json,j_encode(res),0);
    }
    if !m_eq(mode,"export") {
        return puppy_mcp_send_tool_text(id_json,m_cat("Unknown export mode: ",mode),1);
    }
    let src=puppy_load_pcad_source(in_path,0);
    if !src {
        if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        return puppy_mcp_send_tool_text(id_json,"Cannot open input file",1);
    }
    let project=cad_project_open(src);
    if !project {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
    let wanted_asm=j_string(args,"assembly");
    if m_len(wanted_asm) {
        let target=puppy_live_find_item_by_id_or_name(j_get(project,"items"),wanted_asm);
        if !target || !m_eq(j_string(target,"type"),"assembly") {
            return puppy_mcp_send_tool_text(id_json,"Assembly not found",1);
        }
        let path=pc_item_path_json(j_get(project,"items"),j_string(target,"id"));
        if !path {return puppy_mcp_send_tool_text(id_json,"Assembly not found",1);}
        cg_j_set(project,"selectedPath",path);
    }
    if !puppy_export(project,output,0) {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
    let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"output",output);
    return puppy_mcp_send_tool_text(id_json,j_encode(res),0);
}

fn puppy_mcp_call_tool(sock,id_json,name,args) {
    if !args {args=j_object();}
    if puppy_mcp_requirements && (m_eq(name,"cad_check_requirements") || m_eq(name,"cad_apply") || m_eq(name,"cad_set_doc")) {
        if j_get(args,"requirements") {return puppy_mcp_send_tool_text(id_json,"This session has pinned product requirements",1);}
        cg_j_set(args,"requirements",j_parse(j_encode(puppy_mcp_requirements)));
        if m_eq(name,"cad_check_requirements") {cg_j_set(args,"includeSpec",j_new(5,1));}
    }
    if m_len(puppy_remote_server) {return puppy_remote_mcp_call(id_json,name,args);}
    if m_eq(name,"cad_status") || m_eq(name,"cad_inspect") || m_eq(name,"cad_query") || m_eq(name,"cad_check_requirements") || m_eq(name,"cad_measure") || m_eq(name,"cad_analyze") {
        let req=j_object();
        if m_eq(name,"cad_status") {cg_j_text(req,"cmd","status");}
        else if m_eq(name,"cad_inspect") {
            cg_j_text(req,"cmd","inspect");
            if j_value(j_get(args,"summary")) {j_add(req,"summary",j_new(5,1));}
        }else if m_eq(name,"cad_check_requirements") {
            cg_j_text(req,"cmd","check_requirements");
            let spec=j_get(args,"requirements");
            if spec {j_add(req,"requirements",j_parse(j_encode(spec)));}
            if puppy_mcp_requirements {j_add(req,"includeSpec",j_new(5,1));}
        }else if m_eq(name,"cad_query") {
            cg_j_text(req,"cmd","query");
            if j_value(j_get(args,"include_edges")) {j_add(req,"include_edges",j_new(5,1));}
            if j_value(j_get(args,"include_faces")) {j_add(req,"include_faces",j_new(5,1));}
            if j_value(j_get(args,"include_netlist")) {j_add(req,"include_netlist",j_new(5,1));}
            if j_value(j_get(args,"include_pcb")) {j_add(req,"include_pcb",j_new(5,1));}
            if j_value(j_get(args,"include_bom")) {j_add(req,"include_bom",j_new(5,1));}
            if j_value(j_get(args,"include_bom_usage")) {j_add(req,"include_bom_usage",j_new(5,1));}
            if j_value(j_get(args,"include_mass")) {j_add(req,"include_mass",j_new(5,1));}
            if j_value(j_get(args,"include_audit")) {j_add(req,"include_audit",j_new(5,1));}
            if j_value(j_get(args,"include_fea")) {j_add(req,"include_fea",j_new(5,1));}
            if j_value(j_get(args,"include_aero")) {j_add(req,"include_aero",j_new(5,1));}
            if j_value(j_get(args,"include_section_props")) {j_add(req,"include_section_props",j_new(5,1));}
            if j_value(j_get(args,"include_mrc")) {j_add(req,"include_mrc",j_new(5,1));}
            if j_value(j_get(args,"require_joint_specs")) {j_add(req,"require_joint_specs",j_new(5,1));}
            if j_value(j_get(args,"sweep_joints")) {j_add(req,"sweep_joints",j_new(5,1));}
            if m_len(j_string(args,"board")) {cg_j_text(req,"board",j_string(args,"board"));}
            if m_len(j_string(args,"assembly")) {cg_j_text(req,"assembly",j_string(args,"assembly"));}
            if m_len(j_string(args,"animation")) {cg_j_text(req,"animation",j_string(args,"animation"));}
            if j_get(args,"samples") {cg_j_int(req,"samples",j_integer(args,"samples"));}
            if j_value(j_get(args,"include_pdn")) {j_add(req,"include_pdn",j_new(5,1));}
            if j_get(args,"pdn") {j_add(req,"pdn",j_parse(j_encode(j_get(args,"pdn"))));}
            if j_value(j_get(args,"include_section")) {j_add(req,"include_section",j_new(5,1));}
            if m_len(j_string(args,"axis")) {cg_j_text(req,"axis",j_string(args,"axis"));}
            if j_get(args,"offsetMm") {j_add(req,"offsetMm",j_parse(j_encode(j_get(args,"offsetMm"))));}
        }else if m_eq(name,"cad_analyze") {
            let spec=j_get(args,"spec");
            if spec && j_kind(spec)==4 {req=j_parse(j_encode(spec));}
            cg_j_set(req,"cmd",j_new(2,"analyze"));
            if m_len(j_string(args,"kind")) {cg_j_set(req,"kind",j_new(2,j_string(args,"kind")));}
        }else {
            cg_j_text(req,"cmd","measure");
            if m_len(j_string(args,"a")) {cg_j_text(req,"a",j_string(args,"a"));}
            if m_len(j_string(args,"b")) {cg_j_text(req,"b",j_string(args,"b"));}
            if m_len(j_string(args,"animation")) {cg_j_text(req,"animation",j_string(args,"animation"));}
            if j_get(args,"samples") {cg_j_int(req,"samples",j_integer(args,"samples"));}
            if j_value(j_get(args,"mesh")) {j_add(req,"mesh",j_new(5,1));}
            if j_value(j_get(args,"clearance")) {j_add(req,"clearance",j_new(5,1));}
        }
        let resp=puppy_live_client_rpc(sock,j_encode(req));
        if !resp {
            if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
            return puppy_mcp_send_tool_text(id_json,"Live PuppyCAD RPC failed",1);
        }
        return puppy_mcp_send_tool_text(id_json,resp,!puppy_mcp_resp_ok(resp));
    }
    if m_eq(name,"cad_apply") {
        let req=j_object();cg_j_text(req,"cmd","apply");
        if puppy_mcp_requirements {j_add(req,"requirements",j_parse(j_encode(puppy_mcp_requirements)));}
        let ops=j_get(args,"ops");
        if !ops || j_kind(ops)!=3 {ops=j_array();}
        j_add(req,"ops",j_parse(j_encode(ops)));
        if j_value(j_get(args,"fit")) {j_add(req,"fit",j_new(5,1));}
        if j_value(j_get(args,"save")) {j_add(req,"save",j_new(5,1));}
        let resp=puppy_live_client_rpc(sock,j_encode(req));
        if !resp {
            if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
            return puppy_mcp_send_tool_text(id_json,"Live PuppyCAD RPC failed",1);
        }
        return puppy_mcp_send_tool_text(id_json,resp,!puppy_mcp_resp_ok(resp));
    }
    if m_eq(name,"cad_set_doc") {
        let doc=j_get(args,"document");
        if !doc || j_kind(doc)!=4 {
            return puppy_mcp_send_tool_text(id_json,"Missing 'document' object",1);
        }
        let req=j_object();cg_j_text(req,"cmd","set_doc");
        if puppy_mcp_requirements {j_add(req,"requirements",j_parse(j_encode(puppy_mcp_requirements)));}
        j_add(req,"document",j_parse(j_encode(doc)));
        if j_value(j_get(args,"fit")) {j_add(req,"fit",j_new(5,1));}
        if j_value(j_get(args,"save")) {j_add(req,"save",j_new(5,1));}
        let resp=puppy_live_client_rpc(sock,j_encode(req));
        if !resp {
            if cg_error {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
            return puppy_mcp_send_tool_text(id_json,"Live PuppyCAD RPC failed",1);
        }
        return puppy_mcp_send_tool_text(id_json,resp,!puppy_mcp_resp_ok(resp));
    }
    if m_eq(name,"cad_screenshot") {return puppy_mcp_screenshot(sock,id_json,args);}
    if m_eq(name,"cad_record") {return puppy_mcp_record(sock,id_json,args);}
    if m_eq(name,"cad_export") {return puppy_mcp_export(sock,id_json,args);}
    return puppy_mcp_send_tool_text(id_json,m_cat("Unknown tool: ",name),1);
}

fn puppy_mcp_cli(argc,argv) {
    let sock="";
    let srv="";let proj="";let auth="";let tok="";
    let ai=2;
    while ai<argc {
        let a=load64(argv+ai*8);
        if m_eq(a,"--socket") && ai+1<argc {sock=load64(argv+(ai+1)*8);ai=ai+2;}
        else if m_eq(a,"--server") && ai+1<argc {srv=load64(argv+(ai+1)*8);ai=ai+2;}
        else if m_eq(a,"--project") && ai+1<argc {proj=load64(argv+(ai+1)*8);ai=ai+2;}
        else if m_eq(a,"--token") && ai+1<argc {tok=load64(argv+(ai+1)*8);ai=ai+2;}
        else if m_eq(a,"--requirements") && ai+1<argc && !puppy_mcp_requirements {
            let path=load64(argv+(ai+1)*8);ai=ai+2;
            if m_eq(path,"-") {return puppy_error("MCP requires a requirements file path");}
            puppy_mcp_requirements=puppy_req_input(path);
            let validated=puppy_req_validate(puppy_mcp_requirements);
            if !j_value(j_get(validated,"ok")) {return puppy_error(j_string(validated,"error"));}
        }
        else if m_eq(a,"--author") && ai+1<argc {auth=load64(argv+(ai+1)*8);ai=ai+2;}
        else {
            m_print(2,"PuppyCAD: Usage: puppycad --mcp [--requirements FILE] [--socket PATH | --server URL --project SLUG --token TOKEN --author NAME]\n");
            return 1;
        }
    }
    if !m_len(tok) {
        let etok=puppy_getenv("PUPPYCAD_TOKEN");
        if etok {tok=etok;}
    }
    if m_len(tok) {puppy_remote_token=puppy_remote_persist_str(tok);}
    if !m_len(srv) {
        let esrv=puppy_getenv("PUPPYCAD_SERVER");
        if esrv {srv=esrv;}
    }
    if !m_len(proj) {
        let eproj=puppy_getenv("PUPPYCAD_PROJECT");
        if eproj {proj=eproj;}
    }
    if m_len(srv) {
        puppy_remote_server=puppy_remote_trim_slash(srv);
        if m_len(proj) {puppy_remote_slug=proj;}
        if m_len(auth) {puppy_remote_author=auth;}
        if m_len(puppy_remote_slug) {
            let mk=m_mark();cg_begin();
            puppy_remote_send_presence(puppy_remote_slug,"Connected (MCP)");
            m_reset(mk);
        }
    }
    puppy_mcp_rbuf=alloc(65536);
    if puppy_mcp_rbuf<=0 {
        m_print(2,"PuppyCAD: Cannot allocate MCP stdin buffer\n");
        return 1;
    }
    puppy_mcp_rpos=0;puppy_mcp_rlen=0;puppy_mcp_eof=0;
    let running=1;
    while running {
        let mark=m_mark();cg_begin();
        let line=puppy_mcp_read_line();
        if !line {running=0;}
        else if !puppy_mcp_is_blank(line) {
            let req=j_parse(line);
            if req && j_kind(req)==4 {
                let req_id=j_get(req,"id");
                let method=j_string(req,"method");
                if req_id && j_kind(req_id)>0 && !m_eq(method,"notifications/initialized") {
                    let id_json=j_encode(req_id);
                    let params=j_get(req,"params");
                    if m_eq(method,"initialize") {
                        let proto=j_string(params,"protocolVersion");
                        if !m_len(proto) {proto="2024-11-05";}
                        let res=j_object();
                        cg_j_text(res,"protocolVersion",proto);
                        let caps=j_object();j_add(caps,"tools",j_object());j_add(res,"capabilities",caps);
                        let info=j_object();cg_j_text(info,"name","puppycad-mcp");cg_j_text(info,"version","0.1.0");
                        j_add(res,"serverInfo",info);
                        if puppy_mcp_requirements {cg_j_text(res,"instructions","Call cad_check_requirements before designing. Keep its rules fixed. After each batch of edits, inspect requirements.results and repair the failing IDs. Repeat until requirements.passed is true. Recheck the final design. If blocked, report unmet IDs and evidence.");}
                        puppy_mcp_send_result_raw(id_json,j_encode(res));
                    }else if m_eq(method,"tools/list") {
                        puppy_mcp_send_result_raw(id_json,puppy_mcp_tools_json());
                    }else if m_eq(method,"tools/call") {
                        puppy_mcp_call_tool(sock,id_json,j_string(params,"name"),j_get(params,"arguments"));
                    }else if m_eq(method,"ping") {
                        puppy_mcp_send_result_raw(id_json,"{}");
                    }else {
                        puppy_mcp_send_error(id_json,-32601,m_cat("Method not found: ",method));
                    }
                }
            }
        }
        m_reset(mark);
    }
    syscall(11,puppy_mcp_rbuf,65536,0,0,0,0);puppy_mcp_rbuf=0;
    return 0;
}

// --- Sandboxed one-shot execution (`puppycad --mcp-exec --project FILE --sandbox-dir DIR`) ---

fn puppy_mcp_exec_has_bad_path(s) {
    if !s {return 0;}
    let i=0;
    while load8(s+i) {
        let c=load8(s+i);
        if c==47 || c==92 {return 1;}
        if c==46 && load8(s+i+1)==46 {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_mcp_exec_write_result(ok,mutated,label,text,artifacts_json) {
    puppy_mcp_write_str("{\"ok\":");
    if ok {puppy_mcp_write_str("true");}else {puppy_mcp_write_str("false");}
    puppy_mcp_write_str(",\"mutated\":");
    if mutated {puppy_mcp_write_str("true");}else {puppy_mcp_write_str("false");}
    if label && m_len(label) {
        puppy_mcp_write_str(",\"label\":");
        puppy_mcp_write_str(puppy_mcp_json_str(label));
    }
    if artifacts_json && m_len(artifacts_json) {
        puppy_mcp_write_str(",\"artifacts\":");
        puppy_mcp_write_str(artifacts_json);
    }
    puppy_mcp_write_str(",\"content\":[{\"type\":\"text\",\"text\":");
    puppy_mcp_write_str(puppy_mcp_json_str(text));
    puppy_mcp_write_str("}]}\n");
    return 0;
}

fn puppy_mcp_exec_check_ops_sandbox(ops) {
    let op=pc_first(ops);let idx=0;
    while op {
        let kind=j_string(op,"op");
        if m_eq(kind,"import_step") || m_eq(kind,"import_footprint")
            || m_eq(kind,"export_pcb_fab") || m_eq(kind,"export_section")
            || m_eq(kind,"save") {
            return m_cat("Operation not permitted in sandboxed remote mode: ",kind);
        }
        if m_eq(kind,"set_footprint_model") {
            if m_len(j_string(op,"stlPath")) || m_len(j_string(op,"stepPath"))
                || m_len(j_string(op,"stl_path")) || m_len(j_string(op,"step_path"))
                || m_len(j_string(op,"path")) {
                return "File path references are not permitted in sandboxed set_footprint_model";
            }
        }
        op=load64(op+24);idx=idx+1;
    }
    return 0;
}

fn puppy_mcp_exec_atomic_save(proj_path,doc,format) {
    let packed=puppy_serialize_document(doc,format,0);
    if !packed {return 0;}
    let tmp_path=m_cat(proj_path,".tmp");
    if !puppy_write(tmp_path,load64(packed),load64(packed+8)) {
        return cg_fail("Failed to write updated project file");
    }
    if syscall(82,tmp_path,proj_path,0,0,0,0)!=0 {
        syscall(87,tmp_path,0,0,0,0,0);
        return cg_fail("Failed to commit updated project file");
    }
    return 1;
}

fn puppy_mcp_exec_export_mime(fmt) {
    if m_eq(fmt,"step") {return "application/step";}
    if m_eq(fmt,"stl") {return "model/stl";}
    if m_eq(fmt,"3mf") {return "model/3mf";}
    if m_eq(fmt,"pdf") {return "application/pdf";}
    if m_eq(fmt,"net") {return "text/plain; charset=utf-8";}
    if m_eq(fmt,"net.json") {return "application/json; charset=utf-8";}
    if m_eq(fmt,"kicad_pcb") {return "text/plain; charset=utf-8";}
    if m_eq(fmt,"bom.csv") {return "text/csv; charset=utf-8";}
    if m_eq(fmt,"bom.json") {return "application/json; charset=utf-8";}
    if m_eq(fmt,"pcad.ir") {return "text/plain; charset=utf-8";}
    if m_eq(fmt,"json") {return "application/json; charset=utf-8";}
    return 0;
}

fn puppy_mcp_exec_basename(path) {
    let base=path;let i=0;
    while load8(path+i) {
        if load8(path+i)==47 {base=path+i+1;}
        i=i+1;
    }
    return base;
}

fn puppy_mcp_exec_screenshot(proj_path,sandbox_dir,args) {
    if m_len(j_string(args,"out")) {
        return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Custom 'out' path is not permitted in remote mode\"}",0);
    }
    let hud_node=j_get(args,"hud");
    if hud_node && j_kind(hud_node)!=4 {
        return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Only inline JSON object 'hud' is permitted in remote mode\"}",0);
    }
    let rw=960;let rh=640;
    if j_get(args,"width") {rw=puppy_limit(j_integer(args,"width"),128,1600);}
    if j_get(args,"height") {rh=puppy_limit(j_integer(args,"height"),128,1200);}
    puppy_setenv("PUPPYCAD_LIVE_DISABLE","1");
    let source=puppy_load_pcad_source(proj_path,1);
    if !source {
        let em=cg_error;if !em || !m_len(em) {em="Cannot load project for screenshot";}
        let eo=puppy_live_err(em);
        return puppy_mcp_exec_write_result(0,0,"",j_encode(eo),0);
    }
    let report=cad_project_inspect_source(source);
    if !report {
        let em=cg_error;if !em || !m_len(em) {em="Invalid project for screenshot";}
        return puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
    }
    puppy_headless_render=1;
    puppy_render_w=rw;
    puppy_render_h=rh;
    if !puppy_editor_init(proj_path,source,j_get(report,"document"),report) {
        puppy_headless_render=0;
        return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Cannot initialize headless render context\"}",0);
    }
    let out_path=m_cat(sandbox_dir,"/screenshot.png");
    let req=j_object();
    cg_j_text(req,"out",out_path);
    puppy_mcp_copy_cam(req,args);
    if !j_get(args,"clean") {j_add(req,"clean",j_new(5,1));}
    let proj=puppy_project_ro();
    puppy_pcb3d_cam_sync(proj);
    if !puppy_live_apply_camera(req) {
        let em=cg_error;if !em || !m_len(em) {em="Invalid camera arguments";}
        puppy_editor_cleanup();puppy_headless_render=0;
        return puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
    }
    puppy_capture_apply_json(req);
    let anim_still=j_string(args,"animation");
    let posed_still=0;
    if m_len(anim_still) && j_get(args,"at_ms") && proj && !cad_project_is_studio(proj) {
        let item=cad_project_item(proj);
        if item && m_eq(j_string(item,"type"),"assembly") {
            let clip=puppy_motion_find_clip(j_get(item,"data"),anim_still);
            if !clip {
                puppy_editor_cleanup();puppy_headless_render=0;
                return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Animation clip not found\"}",0);
            }
            let t_ms=j_integer(args,"at_ms");
            let posed=0;
            if veh_is_clip(clip) {
                if !veh_preview(proj,clip,t_ms) {
                    let msg="Failed to simulate requested frame";
                    if veh_preview_error {msg=m_slice(veh_preview_error+24,m_len(veh_preview_error+24));}
                    puppy_editor_cleanup();puppy_headless_render=0;
                    return puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(msg)),0);
                }
                posed_still=1;
            }else {posed=puppy_motion_eval_project(proj,clip,t_ms,1);}
            if posed {
                let pmesh=cad_project_mesh(posed);
                if pmesh && !j_get(pmesh,"error") {
                    puppy_keep_camera=1;
                    puppy_upload(posed,pmesh);
                    puppy_keep_camera=0;
                    posed_still=1;
                }
            }
        }
    }
    if j_value(j_get(args,"mrc_overlay")) {
        puppy_mrc_overlay_apply(proj);
        puppy_refresh(proj);
    }
    puppy_draw_frame(0);
    let shot_ok=puppy_live_capture_png(out_path);
    puppy_capture_reset_opts();
    let sw=puppy_last_shot_w;let sh=puppy_last_shot_h;
    if posed_still {puppy_motion_restore_preview(proj);}
    if j_value(j_get(args,"mrc_overlay")) {puppy_mrc_overlay_clear();}
    puppy_editor_cleanup();
    puppy_headless_render=0;
    if !shot_ok {
        syscall(87,out_path,0,0,0,0,0);
        return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Failed to capture PNG\"}",0);
    }
    let fd=syscall(2,out_path,0x80000,0,0,0,0);
    if fd<0 {
        syscall(87,out_path,0,0,0,0,0);
        return puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Cannot read captured PNG\"}",0);
    }
    let meta=j_object();
    j_add(meta,"ok",j_new(5,1));
    cg_j_int(meta,"width",sw);
    cg_j_int(meta,"height",sh);
    cg_j_text(meta,"mimeType","image/png");
    let meta_s=j_encode(meta);
    puppy_mcp_write_str("{\"ok\":true,\"mutated\":false,\"content\":[{\"type\":\"text\",\"text\":");
    puppy_mcp_write_str(puppy_mcp_json_str(meta_s));
    puppy_mcp_write_str("},{\"type\":\"image\",\"mimeType\":\"image/png\",\"data\":\"");
    let in_buf=m_take(3072);
    let b64_buf=m_take(4096);
    let eof=0;
    while !eof {
        let have=0;
        while have<3072 && !eof {
            let n=syscall(0,fd,in_buf+have,3072-have,0,0,0);
            if n>0 {have=have+n;}
            else if n==0 {eof=1;}
            else if n!=-4 {eof=1;}
        }
        if have>0 {
            let enc_len=puppy_mcp_b64_encode(in_buf,have,b64_buf);
            puppy_write_all(1,b64_buf,enc_len);
        }
    }
    puppy_mcp_write_str("\"}]}\n");
    syscall(3,fd,0,0,0,0,0);
    syscall(87,out_path,0,0,0,0,0);
    return 0;
}

fn puppy_mcp_exec_cli(argc,argv) {
    let proj_path="";let sandbox_dir="";
    let ai=2;
    while ai<argc {
        let a=load64(argv+ai*8);
        if m_eq(a,"--project") && ai+1<argc {proj_path=load64(argv+(ai+1)*8);ai=ai+2;}
        else if m_eq(a,"--sandbox-dir") && ai+1<argc {sandbox_dir=load64(argv+(ai+1)*8);ai=ai+2;}
        else {
            m_print(2,"PuppyCAD: Usage: puppycad --mcp-exec --project FILE --sandbox-dir DIR\n");
            return 1;
        }
    }
    if !m_len(proj_path) || !m_len(sandbox_dir) {
        m_print(2,"PuppyCAD: --mcp-exec requires --project FILE and --sandbox-dir DIR\n");
        return 1;
    }
    puppy_mcp_sandbox_dir=sandbox_dir;
    cg_begin();
    let raw_in=puppy_read_stdin();
    if !raw_in || !m_len(raw_in) {
        puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Empty stdin request\"}",0);
        return 0;
    }
    let req=j_parse(raw_in);
    if !req || j_kind(req)!=4 {
        puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Invalid JSON request\"}",0);
        return 0;
    }
    let name=j_string(req,"name");
    let args=j_get(req,"arguments");
    if !args || j_kind(args)!=4 {args=j_object();}

    if m_eq(name,"cad_screenshot") {
        return puppy_mcp_exec_screenshot(proj_path,sandbox_dir,args);
    }

    let doc=puppy_offline_load_doc(proj_path);
    if !doc {
        let em=cg_error;if !em || !m_len(em) {em="Cannot open project file";}
        puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
        return 0;
    }
    let saved_format=puppy_file_format;

    if m_eq(name,"cad_status") {
        let resp=puppy_live_cmd_status(doc);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_inspect") {
        let resp=puppy_live_cmd_inspect(doc,args);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_query") {
        let resp=puppy_live_cmd_query(doc,args);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_measure") {
        let resp=puppy_live_measure_doc(doc,args);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_check_requirements") {
        let resp=puppy_req_report(doc,args);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_analyze") {
        let areq=j_object();
        let spec=j_get(args,"spec");
        if spec && j_kind(spec)==4 {areq=j_parse(j_encode(spec));}
        if m_len(j_string(args,"kind")) {cg_j_set(areq,"kind",j_new(2,j_string(args,"kind")));}
        let resp=puppy_sim_run(doc,areq);
        puppy_mcp_exec_write_result(j_value(j_get(resp,"ok"))!=0,0,"",j_encode(resp),0);
        return 0;
    }
    if m_eq(name,"cad_apply") {
        let ops=j_get(args,"ops");
        if !ops || j_kind(ops)!=3 {
            puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Missing 'ops' array\"}",0);
            return 0;
        }
        let bad=puppy_mcp_exec_check_ops_sandbox(ops);
        if bad {
            puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(bad)),0);
            return 0;
        }
        let flags=m_take(64);gui__zero(flags,64);
        let first_kind="";let has_cp=0;
        let op=pc_first(ops);let idx=0;
        while op {
            let prev_mut=load64(flags);
            let okind=j_string(op,"op");
            if m_eq(okind,"create_checkpoint") {has_cp=1;}
            cg_begin();
            let next=puppy_live_exec_op(doc,op,flags);
            if !next {
                let err=puppy_live_err(cg_error);
                cg_j_int(err,"failedOpIndex",idx);
                puppy_mcp_exec_write_result(0,0,"",j_encode(err),0);
                return 0;
            }
            if !m_len(first_kind) && (load64(flags) && !prev_mut || m_eq(okind,"create_checkpoint")) {
                first_kind=okind;
            }
            doc=next;
            op=load64(op+24);idx=idx+1;
        }
        let lbl=puppy_remote_op_label(first_kind);
        let mutated=(load64(flags)!=0 || has_cp!=0);
        if mutated {
            puppy_ehist_inject_into_doc(doc);
            if !puppy_mcp_exec_atomic_save(proj_path,doc,saved_format) {
                puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(cg_error)),0);
                return 0;
            }
        }
        let out=puppy_live_ok();
        cg_j_int(out,"applied",idx);
        cg_j_text(out,"label",lbl);
        if load64(flags+48) {cg_j_text(out,"lastCreatedId",load64(flags+48));}
        if j_get(args,"requirements") {j_add(out,"requirements",puppy_req_report(doc,args));}
        puppy_mcp_exec_write_result(1,mutated,lbl,j_encode(out),0);
        return 0;
    }
    if m_eq(name,"cad_set_doc") {
        let next_doc=j_get(args,"document");
        if !next_doc || j_kind(next_doc)!=4 {
            puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Missing 'document' object\"}",0);
            return 0;
        }
        let staged=j_parse(j_encode(next_doc));
        if !staged {
            puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Invalid document JSON\"}",0);
            return 0;
        }
        if !puppy_mcp_exec_atomic_save(proj_path,staged,saved_format) {
            puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(cg_error)),0);
            return 0;
        }
        let out=puppy_live_ok();
        cg_j_text(out,"label","Replaced document");
        if j_get(args,"requirements") {j_add(out,"requirements",puppy_req_report(staged,args));}
        puppy_mcp_exec_write_result(1,1,"Replaced document",j_encode(out),0);
        return 0;
    }
    if m_eq(name,"cad_export") {
        let bad_in=j_string(args,"input");
        let bad_out=j_string(args,"output");
        if puppy_mcp_exec_has_bad_path(bad_in) || puppy_mcp_exec_has_bad_path(bad_out) || m_len(bad_in) || m_len(bad_out) {
            puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Raw 'input'/'output' paths are forbidden in remote mode; pass 'format' enum instead\"}",0);
            return 0;
        }
        let fmt=j_string(args,"format");
        let mime=puppy_mcp_exec_export_mime(fmt);
        if !mime {
            puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Unsupported export format. Allowed: step, stl, 3mf, pdf, net, net.json, kicad_pcb, bom.csv, bom.json, pcad.ir, json\"}",0);
            return 0;
        }
        let fname=m_cat("export.",fmt);
        let out_path=m_cat(sandbox_dir,m_cat("/",fname));
        if m_eq(fmt,"pcad.ir") || m_eq(fmt,"json") {
            let raw=puppy_read_bytes(proj_path);
            if !raw {
                puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Cannot read project bytes\"}",0);
                return 0;
            }
            let mode="unpack";if m_eq(fmt,"pcad.ir") {mode="ir";}
            let payload=puppy_convert_payload(raw,proj_path,mode,out_path);
            if !payload || !puppy_write(out_path,load64(payload),load64(payload+8)) {
                let em=cg_error;if !em || !m_len(em) {em="Export conversion failed";}
                puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
                return 0;
            }
        }else {
            let wanted_asm=j_string(args,"assembly");
            if m_len(wanted_asm) {
                let target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),wanted_asm);
                if !target || !m_eq(j_string(target,"type"),"assembly") {
                    puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Assembly not found\"}",0);
                    return 0;
                }
                let apath=pc_item_path_json(j_get(doc,"items"),j_string(target,"id"));
                if !apath {
                    puppy_mcp_exec_write_result(0,0,"","{\"ok\":false,\"error\":\"Assembly not found\"}",0);
                    return 0;
                }
                cg_j_set(doc,"selectedPath",apath);
            }
            if !puppy_export(doc,out_path,0) {
                let em=cg_error;if !em || !m_len(em) {em="Export failed";}
                puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
                return 0;
            }
        }
        let arts=j_array();
        let aobj=j_object();
        cg_j_text(aobj,"file",fname);
        cg_j_text(aobj,"filename",fname);
        cg_j_text(aobj,"mime",mime);
        j_add(arts,0,aobj);
        let resp=puppy_live_ok();
        cg_j_text(resp,"format",fmt);
        cg_j_text(resp,"filename",fname);
        cg_j_text(resp,"mime",mime);
        puppy_mcp_exec_write_result(1,0,"",j_encode(resp),j_encode(arts));
        return 0;
    }
    if m_eq(name,"cad_export_fab") {
        let board_w=j_string(args,"board");
        let fab_dir=m_cat(sandbox_dir,"/fab");
        syscall(83,fab_dir,448,0,0,0,0); // mkdir 0700
        let man_path_p=m_take(8);store64(man_path_p,0);
        let man=puppy_pcb_export_fab(doc,fab_dir,board_w,"",1,man_path_p);
        if !man {
            let em=cg_error;if !em || !m_len(em) {em="PCB fab export failed";}
            puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(em)),0);
            return 0;
        }
        let arts=j_array();
        let fitem=pc_first(j_get(man,"files"));
        while fitem {
            let fp=j_value(fitem);
            let bn=puppy_mcp_exec_basename(fp);
            if m_len(bn) && !puppy_mcp_exec_has_bad_path(bn) {
                let aobj=j_object();
                cg_j_text(aobj,"file",m_cat("fab/",bn));
                cg_j_text(aobj,"filename",bn);
                let mm="text/plain; charset=utf-8";
                if puppy_capture_ends_with(bn,".csv") {mm="text/csv; charset=utf-8";}
                cg_j_text(aobj,"mime",mm);
                j_add(arts,0,aobj);
            }
            fitem=load64(fitem+24);
        }
        let mp=load64(man_path_p);
        if mp && m_len(mp) {
            let mbn=puppy_mcp_exec_basename(mp);
            if m_len(mbn) && !puppy_mcp_exec_has_bad_path(mbn) {
                let aobj=j_object();
                cg_j_text(aobj,"file",m_cat("fab/",mbn));
                cg_j_text(aobj,"filename",mbn);
                cg_j_text(aobj,"mime","application/json; charset=utf-8");
                j_add(arts,0,aobj);
            }
        }
        puppy_mcp_exec_write_result(1,0,"",j_encode(man),j_encode(arts));
        return 0;
    }

    puppy_mcp_exec_write_result(0,0,"",j_encode(puppy_live_err(m_cat("Unsupported tool in --mcp-exec: ",name))),0);
    return 0;
}
