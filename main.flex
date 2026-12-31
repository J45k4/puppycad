import "cad/hybrid.flex";
import "cad/sketch-dimension.flex";
import "cad/threemf.flex";
import "cad/step.flex";
import "cad/drawings.flex";
import "cad/author.flex";
import "cad/project-access.flex";
import "cad/studio-edit.flex";
import "src/files.flex";
import "src/gear-profile.flex";
import "src/editor.flex";
import "src/slicer-cli.flex";
import "src/slicer-view.flex";
import "src/web-entry.flex";
import "src/mcp-server.flex";
import "src/remote-mcp.flex";

fn puppy_error(message) {m_print(2,m_cat("PuppyCAD: ",m_cat(message,"\n")));return 1;}

// Convert the stored IR directly. Running an editor migration here could
// reorder or discard fields that belong to a newer version of PuppyCAD.
fn puppy_convert_file(cmd,path,output) {
    cg_begin();
    let raw=puppy_read_bytes(path);
    if !raw {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
    if m_eq(cmd,"--inspect") {
        let summary=puppy_file_summary(raw,path);
        if !summary {return puppy_error(cg_error);}
        m_print(1,summary);return 0;
    }
    let payload=puppy_convert_payload(raw,path,cmd+2,output);
    if !payload {return puppy_error(cg_error);}
    let ptr=load64(payload);let len=load64(payload+8);
    if !output {
        if !puppy_write_all(1,ptr,len) {return puppy_error("Cannot write standard output");}
        if m_eq(cmd,"--dump") {m_print(1,"\n");}
        return 0;
    }
    if !puppy_write(output,ptr,len) {return puppy_error("Cannot write PCAD output");}
    if m_eq(cmd,"--pack") {
        m_print(1,m_cat("Packed ",m_cat(m_int(load64(raw+8)),m_cat(" -> ",m_cat(m_int(len)," bytes\n")))));
    }
    return 0;
}

fn puppy_parse_capture_flags(argc,argv,start,req) {
    let i=start;
    while i<argc {
        let a=load64(argv+i*8);
        if m_eq(a,"--clean") {cg_j_set(req,"clean",j_new(5,1));}
        else if m_eq(a,"--with-ui") {cg_j_set(req,"clean",j_new(5,0));}
        else if m_eq(a,"--studio") {cg_j_set(req,"studio",j_new(5,1));}
        else if m_eq(a,"--design") {cg_j_set(req,"studio",j_new(5,0));}
        else if m_eq(a,"--grid") {j_add(req,"grid",j_new(5,1));}
        else if m_eq(a,"--planes") {j_add(req,"planes",j_new(5,1));}
        else if m_eq(a,"--no-planes") {j_add(req,"planes",j_new(5,0));}
        else if m_eq(a,"--sketches") {j_add(req,"sketches",j_new(5,1));}
        else if m_eq(a,"--no-sketches") {j_add(req,"sketches",j_new(5,0));}
        else if m_eq(a,"--dims") || m_eq(a,"--dimensions") {j_add(req,"dimensions",j_new(5,1));}
        else if m_eq(a,"--ortho") || m_eq(a,"--orthographic") {j_add(req,"orthographic",j_new(5,1));}
        else if m_eq(a,"--fit") {j_add(req,"fit",j_new(5,1));}
        else if m_eq(a,"--record") {j_add(req,"record",j_new(5,1));}
        else if m_eq(a,"--physics") {j_add(req,"physics",j_new(5,1));}
        else if m_eq(a,"--view") && i+1<argc {i=i+1;cg_j_text(req,"view",load64(argv+i*8));}
        else if m_eq(a,"--animation") && i+1<argc {i=i+1;cg_j_text(req,"animation",load64(argv+i*8));}
        else if m_eq(a,"--frames") && i+1<argc {i=i+1;cg_j_int(req,"frames",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--fps") && i+1<argc {i=i+1;cg_j_int(req,"fps",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--yaw-span") && i+1<argc {i=i+1;cg_j_int(req,"yaw_span",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--yaw") && i+1<argc {i=i+1;cg_j_int(req,"yaw",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--pitch") && i+1<argc {i=i+1;cg_j_int(req,"pitch",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--zoom") && i+1<argc {i=i+1;cg_j_int(req,"zoom",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--width") && i+1<argc {i=i+1;}
        else if m_eq(a,"--height") && i+1<argc {i=i+1;}
        else if m_eq(a,"--hud") && i+1<argc {i=i+1;cg_j_text(req,"hud",load64(argv+i*8));}
        else if m_eq(a,"--at") && i+1<argc {i=i+1;cg_j_int(req,"at_ms",m_number(load64(argv+i*8)));}
        else if m_eq(a,"--mrc-overlay") {j_add(req,"mrc_overlay",j_new(5,1));}
        else if m_eq(a,"--cg-overlay") {j_add(req,"cg_overlay",j_new(5,1));}
        else if m_eq(a,"--audit-overlay") {j_add(req,"audit_overlay",j_new(5,1));}
        else if m_eq(a,"--stress-overlay") {j_add(req,"stress_overlay",j_new(5,1));}
        i=i+1;
    }
    return 1;
}

// Keep file, local live and server queries on the same set of switches.
fn puppy_query_flags(args,argc,argv,start) {
    let i=start;
    while i<argc {
        let arg=load64(argv+i*8);
        if m_eq(arg,"--netlist") {j_add(args,"include_netlist",j_new(5,1));}
        else if m_eq(arg,"--pcb") {j_add(args,"include_pcb",j_new(5,1));}
        else if m_eq(arg,"--bom") {j_add(args,"include_bom",j_new(5,1));}
        else if m_eq(arg,"--bom-usage") {j_add(args,"include_bom_usage",j_new(5,1));}
        else if m_eq(arg,"--mass") {j_add(args,"include_mass",j_new(5,1));}
        else if m_eq(arg,"--audit") {j_add(args,"include_audit",j_new(5,1));}
        else if m_eq(arg,"--aero") {j_add(args,"include_aero",j_new(5,1));}
        else if m_eq(arg,"--fea") {j_add(args,"include_fea",j_new(5,1));}
        else if m_eq(arg,"--mrc") {j_add(args,"include_mrc",j_new(5,1));}
        else if m_eq(arg,"--require-joint-specs") {j_add(args,"require_joint_specs",j_new(5,1));}
        else if m_eq(arg,"--sweep") {j_add(args,"sweep_joints",j_new(5,1));}
        else if m_eq(arg,"--edges") {j_add(args,"include_edges",j_new(5,1));}
        else if m_eq(arg,"--faces") {j_add(args,"include_faces",j_new(5,1));}
        else if m_eq(arg,"--assembly") || m_eq(arg,"--animation") || m_eq(arg,"--samples") {
            if i+1>=argc {return cg_fail(m_cat("Missing value for ",arg));}
            i=i+1;let value=load64(argv+i*8);
            if m_eq(arg,"--samples") {cg_j_int(args,"samples",m_number(value));}
            else if m_eq(arg,"--assembly") {cg_j_text(args,"assembly",value);}
            else {cg_j_text(args,"animation",value);}
        }
        i=i+1;
    }
    return 1;
}

fn puppy_measure_flags(args,argc,argv,start) {
    let i=start;
    while i<argc {
        let value=load64(argv+i*8);
        if m_eq(value,"--animation") || m_eq(value,"--samples") {
            if i+1>=argc {return cg_fail(m_cat("Missing value for ",value));}
            i=i+1;let arg=load64(argv+i*8);
            if m_eq(value,"--samples") {cg_j_int(args,"samples",m_number(arg));}
            else {cg_j_text(args,"animation",arg);}
        }else if m_eq(value,"--mesh") {cg_j_set(args,"mesh",j_new(5,1));}
        else if !j_get(args,"a") {cg_j_text(args,"a",value);}
        else if !j_get(args,"b") {cg_j_text(args,"b",value);j_add(args,"clearance",j_new(5,1));}
        else {return cg_fail("Expected at most two occurrence names");}
        i=i+1;
    }
    if j_get(args,"samples") && !j_get(args,"animation") {return cg_fail("--samples requires --animation");}
    if j_get(args,"animation") && (!m_len(j_string(args,"animation")) || j_get(args,"a") || j_get(args,"mesh")) {
        return cg_fail("Expected measure --animation NAME [--samples N]");
    }
    return 1;
}

fn puppy_live_cli(argc,argv) {
    cg_begin();
    let idx=2;let sock="";let srv="";let proj="";let auth="";let tok="";let parsing=1;
    while parsing && idx+1<argc {
        let f=load64(argv+idx*8);
        if m_eq(f,"--socket") {sock=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--server") {srv=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--project") {proj=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--author") {auth=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--token") {tok=load64(argv+(idx+1)*8);idx=idx+2;}
        else {parsing=0;}
    }
    if !m_len(tok) {
        let etok=puppy_getenv("PUPPYCAD_TOKEN");
        if etok {tok=etok;}
    }
    if m_len(tok) {puppy_remote_token=puppy_remote_persist_str(tok);}
    if idx>=argc {
        return puppy_error("Usage: puppycad --live [--socket PATH] status|inspect|query|check-requirements RULES.json|measure [A] [B]|camera JSON_OR_FILE|save|undo|redo|view PRESET|screenshot OUT.png [VIEW] [--design|--studio] [--clean|--grid|--planes|--no-planes|--dims]|record OUT [--animation NAME] [--frames N] [--fps N]|apply JSON_OR_FILE|set-doc JSON_OR_FILE|rpc JSON_OR_FILE");
    }
    let sub=load64(argv+idx*8);
    if m_len(srv) {return puppy_remote_live_cli(srv,proj,auth,sub,argc,argv,idx);}
    let req=0;
    if m_eq(sub,"check-requirements") {
        if argc!=idx+2 {return puppy_req_cli_invalid("Expected one requirements file");}
        let spec=puppy_req_input(load64(argv+(idx+1)*8));
        let valid=puppy_req_validate(spec);
        if !j_value(j_get(valid,"ok")) {return puppy_req_cli_invalid(j_string(valid,"error"));}
        let o=j_object();cg_j_text(o,"cmd","check_requirements");j_add(o,"requirements",spec);req=j_encode(o);
    }else if m_eq(sub,"status") || m_eq(sub,"inspect") || m_eq(sub,"query")
        || m_eq(sub,"save") || m_eq(sub,"undo") || m_eq(sub,"redo") {
        let o=j_object();cg_j_text(o,"cmd",sub);
        if m_eq(sub,"query") && !puppy_query_flags(o,argc,argv,idx+1) {return puppy_error(cg_error);}
        req=j_encode(o);
    }else if m_eq(sub,"measure") {
        let o=j_object();cg_j_text(o,"cmd","measure");
        if !puppy_measure_flags(o,argc,argv,idx+1) {return puppy_error(cg_error);}
        req=j_encode(o);
    }else if m_eq(sub,"view") {
        let o=j_object();cg_j_text(o,"cmd","view");
        let preset="fit";if idx+1<argc {preset=load64(argv+(idx+1)*8);}
        cg_j_text(o,"preset",preset);req=j_encode(o);
    }else if m_eq(sub,"screenshot") {
        if idx+1>=argc {return puppy_error("Expected output PNG path: puppycad --live screenshot OUT.png [VIEW] [OPTIONS]");}
        let o=j_object();cg_j_text(o,"cmd","screenshot");
        cg_j_text(o,"out",load64(argv+(idx+1)*8));
        let flag_start=idx+2;
        if flag_start<argc && load8(load64(argv+flag_start*8))!=45 {
            cg_j_text(o,"view",load64(argv+flag_start*8));
            flag_start=flag_start+1;
        }
        puppy_parse_capture_flags(argc,argv,flag_start,o);
        req=j_encode(o);
    }else if m_eq(sub,"record") {
        if idx+1>=argc {return puppy_error("Expected output path: puppycad --live record OUT.gif|OUT.mp4|OUTDIR [OPTIONS]");}
        let o=j_object();cg_j_text(o,"cmd","record");
        cg_j_text(o,"out",load64(argv+(idx+1)*8));
        puppy_parse_capture_flags(argc,argv,idx+2,o);
        req=j_encode(o);
    }else if m_eq(sub,"apply") || m_eq(sub,"set-doc") || m_eq(sub,"rpc") || m_eq(sub,"camera") {
        let src=0;
        if idx+1>=argc || m_eq(load64(argv+(idx+1)*8),"-") {src=puppy_read_stdin();}
        else {
            let arg=load64(argv+(idx+1)*8);
            let first=load8(arg);
            if first==123 || first==91 {src=arg;}
            else {src=puppy_load_pcad_source(arg,0);}
        }
        if !src || !m_len(src) {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot read JSON input");}
        if m_eq(sub,"rpc") {req=src;}
        else {
            let parsed=j_parse(src);
            if !parsed {return puppy_error("Invalid JSON payload");}
            if m_eq(sub,"camera") {
                if j_kind(parsed)!=4 {return puppy_error("Expected JSON camera object");}
                cg_j_text(parsed,"cmd","camera");
                req=j_encode(parsed);
            }else {
                let o=j_object();
                if m_eq(sub,"apply") {
                    cg_j_text(o,"cmd","apply");
                    if j_kind(parsed)==3 {j_add(o,"ops",parsed);}
                    else if j_kind(parsed)==4 && j_get(parsed,"ops") {
                        j_add(o,"ops",j_parse(j_encode(j_get(parsed,"ops"))));
                        if j_value(j_get(parsed,"save")) {j_add(o,"save",j_new(5,1));}
                        if j_value(j_get(parsed,"fit")) {j_add(o,"fit",j_new(5,1));}
                    }else if j_kind(parsed)==4 {
                        let arr=j_array();j_add(arr,0,parsed);j_add(o,"ops",arr);
                    }else {return puppy_error("Expected JSON op object or ops array");}
                }else {
                    cg_j_text(o,"cmd","set_doc");
                    if j_kind(parsed)==4 && j_get(parsed,"document") {
                        j_add(o,"document",j_parse(j_encode(j_get(parsed,"document"))));
                        if j_value(j_get(parsed,"save")) {j_add(o,"save",j_new(5,1));}
                        if j_value(j_get(parsed,"fit")) {j_add(o,"fit",j_new(5,1));}
                    }else {j_add(o,"document",parsed);}
                }
                req=j_encode(o);
            }
        }
    }else {
        return puppy_error(m_cat("Unknown --live subcommand: ",sub));
    }
    let resp=puppy_live_client_rpc(sock,req);
    if !resp && m_eq(sub,"check-requirements") {return puppy_req_cli_invalid(cg_error);}
    if !resp {return puppy_error(cg_error);}
    m_print(1,resp);
    let rlen=m_len(resp);
    if !rlen || load8(resp+rlen-1)!=10 {m_print(1,"\n");}
    let parsed_resp=j_parse(resp);
    if m_eq(sub,"check-requirements") {return puppy_req_exit(parsed_resp);}
    if parsed_resp && !j_value(j_get(parsed_resp,"ok")) {return 1;}
    return 0;
}

fn puppy_render_file(in_path,out_path,argc,argv,flag_start) {
    cg_begin();
    let source=puppy_load_pcad_source(in_path,1);
    if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
    let report=cad_project_inspect_source(source);
    if !report {return puppy_error(cg_error);}
    let use_window=0;let rw=1280;let rh=800;let saw_w=0;let saw_h=0;let hud_arg="";let fi=flag_start;
    if fi<argc && load8(load64(argv+fi*8))!=45 {fi=fi+1;}
    while fi<argc {
        let fa=load64(argv+fi*8);
        if m_eq(fa,"--window") {use_window=1;}
        else if m_eq(fa,"--headless") {use_window=0;}
        else if m_eq(fa,"--width") && fi+1<argc {fi=fi+1;rw=puppy_limit(m_number(load64(argv+fi*8)),64,4096);saw_w=1;}
        else if m_eq(fa,"--height") && fi+1<argc {fi=fi+1;rh=puppy_limit(m_number(load64(argv+fi*8)),64,4096);saw_h=1;}
        else if m_eq(fa,"--hud") && fi+1<argc {fi=fi+1;hud_arg=load64(argv+fi*8);}
        fi=fi+1;
    }
    if m_len(hud_arg) && (!saw_w || !saw_h) {
        let hw_p=m_take(8);let hh_p=m_take(8);
        puppy_hud_peek_dims(hud_arg,hw_p,hh_p);
        if !saw_w {rw=load64(hw_p);}
        if !saw_h {rh=load64(hh_p);}
    }
    puppy_setenv("PUPPYCAD_LIVE_DISABLE","1");
    puppy_headless_render=!use_window;
    puppy_render_w=rw;
    puppy_render_h=rh;
    if !puppy_editor_init(in_path,source,j_get(report,"document"),report) {
        puppy_headless_render=0;
        return puppy_error("Cannot initialize render context");
    }
    let req=j_object();
    cg_j_text(req,"out",out_path);
    j_add(req,"clean",j_new(5,1));
    let fs=flag_start;
    if fs<argc && load8(load64(argv+fs*8))!=45 {
        cg_j_text(req,"view",load64(argv+fs*8));
        fs=fs+1;
    }
    puppy_parse_capture_flags(argc,argv,fs,req);
    let is_rec=j_value(j_get(req,"record")) || puppy_capture_ends_with(out_path,".gif") || puppy_capture_ends_with(out_path,".mp4") || puppy_capture_ends_with(out_path,".webm");
    if is_rec {
        let resp=puppy_capture_record_frames(puppy_project_ro(),req);
        puppy_editor_cleanup();
        puppy_headless_render=0;
        m_print(1,j_encode(resp));m_print(1,"\n");
        if !j_value(j_get(resp,"ok")) {return 1;}
        return 0;
    }
    let proj=puppy_project_ro();
    if j_get(req,"hud") && m_len(j_string(req,"hud")) {
        let resp=puppy_hud_render_still(proj,req,out_path);
        puppy_editor_cleanup();
        puppy_headless_render=0;
        m_print(1,j_encode(resp));m_print(1,"\n");
        if !j_value(j_get(resp,"ok")) {return 1;}
        return 0;
    }
    puppy_pcb3d_cam_sync(proj);
    if !puppy_live_apply_camera(req) {
        puppy_editor_cleanup();
        puppy_headless_render=0;
        return puppy_error(cg_error);
    }
    puppy_capture_apply_json(req);
    let anim_still=j_string(req,"animation");
    let posed_still=0;
    if m_len(anim_still) && j_get(req,"at_ms") && proj && !cad_project_is_studio(proj) {
        let item=cad_project_item(proj);
        if item && m_eq(j_string(item,"type"),"assembly") {
            let clip=puppy_motion_find_clip(j_get(item,"data"),anim_still);
            if !clip {
                puppy_editor_cleanup();puppy_headless_render=0;
                return puppy_error("Animation clip not found");
            }
            if clip {
                let t_ms=j_integer(req,"at_ms");
                let posed=0;
                if veh_is_clip(clip) {
                    if !veh_preview(proj,clip,t_ms) {
                        let msg="Failed to simulate the requested frame";
                        if veh_preview_error {msg=m_slice(veh_preview_error+24,m_len(veh_preview_error+24));}
                        puppy_editor_cleanup();puppy_headless_render=0;return puppy_error(msg);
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
    }
    if j_value(j_get(req,"mrc_overlay")) {
        puppy_mrc_overlay_apply(proj);
        puppy_refresh(proj);
    }
    if j_value(j_get(req,"audit_overlay")) {
        puppy_sov_apply_audit(proj);
        puppy_refresh(proj);
    }else if j_value(j_get(req,"stress_overlay")) {
        puppy_sov_apply_stress(proj);
        puppy_refresh(proj);
    }
    if j_value(j_get(req,"cg_overlay")) {
        puppy_sov_apply_cg(proj);
    }
    let shot_ok=puppy_draw_frame(0) && puppy_live_capture_png(out_path);
    let viewport=puppy_scene_status();
    puppy_capture_reset_opts();
    let w=puppy_last_shot_w;let h=puppy_last_shot_h;
    if posed_still {puppy_motion_restore_preview(proj);}
    if j_value(j_get(req,"mrc_overlay")) {puppy_mrc_overlay_clear();}
    if j_value(j_get(req,"cg_overlay")) || j_value(j_get(req,"audit_overlay")) || j_value(j_get(req,"stress_overlay")) {
        puppy_sov_clear();
    }
    puppy_editor_cleanup();
    puppy_headless_render=0;
    if !shot_ok {return puppy_error("Failed to capture PNG");}
    let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"path",out_path);cg_j_int(res,"width",w);cg_j_int(res,"height",h);
    j_add(res,"viewport",viewport);
    m_print(1,j_encode(res));m_print(1,"\n");
    return 0;
}

fn puppy_simulate_file(in_path,argc,argv,flag_start) {
    cg_begin();
    let source=puppy_load_pcad_source(in_path,0);
    if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
    let project=cad_project_open(source);
    if !project {return puppy_error(cg_error);}
    let anim_name="";let dur_ms=-1;
    let ai=flag_start;
    while ai<argc {
        let arg=load64(argv+ai*8);
        if m_eq(arg,"--animation") && ai+1<argc {ai=ai+1;anim_name=load64(argv+ai*8);}
        else if m_eq(arg,"--duration") && ai+1<argc {ai=ai+1;dur_ms=m_number(load64(argv+ai*8));}
        ai=ai+1;
    }
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return puppy_error("Expected an assembly project");}
    let clip=0;
    if !m_len(anim_name) {anim_name=j_string(j_get(j_get(item,"data"),"vehicleDynamics"),"defaultStudy");}
    if m_len(anim_name) {
        clip=puppy_motion_find_clip(j_get(item,"data"),anim_name);
        if !clip {return puppy_error(m_cat("Animation clip not found: ",anim_name));}
    }
    if dur_ms<0 {
        if clip {dur_ms=puppy_motion_num_ms(clip,"durationMs");}
        if dur_ms<=0 {dur_ms=1000;}
    }
    if veh_is_clip(clip) {
        let req=j_object();j_add(req,"includePoses",j_new(5,1));
        let result=veh_run(project,req,clip,dur_ms);let json=j_encode(result);
        if !puppy_write_all(1,json,m_len(json)) {return 1;}
        m_print(1,"\n");return !j_value(j_get(result,"ok"));
    }
    let sim=puppy_phys_create(project,clip);
    if !sim {return puppy_error("Failed to create physics simulation");}
    puppy_phys_step_to(sim,dur_ms);
    let tel=j_encode(puppy_phys_telemetry(sim));
    puppy_phys_close(sim);
    m_print(1,tel);m_print(1,"\n");
    return 0;
}

fn puppy_offline_load_doc(proj_path) {
    let source=puppy_load_pcad_source(proj_path,1);
    if !source {
        if !cg_error {cg_fail("Cannot open project file");}
        return 0;
    }
    let rep=cad_project_inspect_source(source);
    if !rep {return 0;}
    let doc=j_get(rep,"document");
    puppy_path=proj_path;
    let eh_saved=j_get(doc,"editHistory");
    if eh_saved {puppy_j_remove(doc,"editHistory");}
    puppy_history=0;puppy_root=0;puppy_saved_history=0;
    let sn=puppy_history_snapshot(j_encode(doc));
    puppy_history=sn;puppy_root=sn;puppy_saved_history=sn;puppy_doc_gen=puppy_doc_gen+1;
    puppy_ehist_init(doc,sn,eh_saved);
    return doc;
}

fn puppy_req_input(path) {
    let source=0;
    if m_eq(path,"-") {source=puppy_read_stdin();}
    else {source=puppy_read(path);}
    if !source {return 0;}
    return j_parse(source);
}

fn puppy_req_exit(report) {
    if !j_value(j_get(report,"ok")) {return 2;}
    if !j_value(j_get(report,"passed")) {return 1;}
    return 0;
}

fn puppy_req_cli_invalid(message) {
    m_print(1,j_encode(puppy_req_error(message)));m_print(1,"\n");
    return 2;
}

fn puppy_project_cli(argc,argv) {
    if argc<4 {
        return puppy_error("Usage: puppycad --project FILE status|inspect|query|route-cables|check-requirements RULES.json|measure|apply|set-doc|render|screenshot|simulate|slice|export|export-fab [ARGS...]");
    }
    let proj_path=load64(argv+16);
    let sub=load64(argv+24);
    if m_eq(sub,"check-requirements") {
        if argc!=5 {return puppy_req_cli_invalid("Expected one requirements file");}
        let spec=puppy_req_input(load64(argv+32));
        let report=puppy_req_validate(spec);
        if j_value(j_get(report,"ok")) {
            let doc=puppy_offline_load_doc(proj_path);
            if doc {report=puppy_check_requirements(doc,spec);}
            else {report=puppy_req_error(cg_error);}
        }
        m_print(1,j_encode(report));m_print(1,"\n");
        return puppy_req_exit(report);
    }
    if m_eq(sub,"render") || m_eq(sub,"screenshot") {
        if argc<5 {return puppy_error("Expected output path: puppycad --project FILE render OUT.png|OUT.gif|OUT.mp4 [VIEW] [OPTIONS]");}
        return puppy_render_file(proj_path,load64(argv+32),argc,argv,5);
    }
    if m_eq(sub,"simulate") {
        return puppy_simulate_file(proj_path,argc,argv,4);
    }
    cg_begin();
    let doc=puppy_offline_load_doc(proj_path);
    if !doc {return puppy_error(cg_error);}
    if m_eq(sub,"status") {
        let resp=j_encode(puppy_live_cmd_status(doc));
        m_print(1,resp);m_print(1,"\n");
        return 0;
    }
    if m_eq(sub,"inspect") {
        let resp=j_encode(puppy_live_cmd_inspect(doc,j_object()));
        m_print(1,resp);m_print(1,"\n");
        return 0;
    }
    if m_eq(sub,"query") {
        let args=j_object();
        if !puppy_query_flags(args,argc,argv,4) {return puppy_error(cg_error);}
        let response=puppy_live_cmd_query(doc,args);
        m_print(1,j_encode(response));m_print(1,"\n");
        if !j_value(j_get(response,"ok")) {return 1;}
        return 0;
    }
    if m_eq(sub,"route-cables") {
        let target_format=puppy_file_format;
        let spec=j_object();let do_save=0;let ri=4;
        while ri<argc {
            let ra=load64(argv+ri*8);
            if m_eq(ra,"--save") {do_save=1;}
            else if m_eq(ra,"-") {
                let raw_in=puppy_read_stdin();
                if !raw_in {return puppy_error("Cannot read route-cables spec from stdin");}
                let ps=j_parse(raw_in);
                if !ps || j_kind(ps)!=4 {return puppy_error("Expected JSON object spec for route-cables");}
                spec=ps;
            }else {
                let raw_sp=ra;
                if load8(ra)!=123 {raw_sp=puppy_read(ra);}
                if !raw_sp {return puppy_error(cg_error);}
                let ps=j_parse(raw_sp);
                if !ps || j_kind(ps)!=4 {return puppy_error("Expected JSON object spec for route-cables");}
                spec=ps;
            }
            ri=ri+1;
        }
        if j_get(spec,"save") && j_value(j_get(spec,"save"))!=0 {do_save=1;}
        let report=j_object();
        let next_doc=puppy_cables_auto_route(doc,spec,report);
        if !next_doc {return puppy_error(cg_error);}
        let saved=0;
        if do_save {
            if !cad_project_is_studio(next_doc) {cg_j_int(next_doc,"revision",j_integer(next_doc,"revision")+1);}
            puppy_ehist_inject_into_doc(next_doc);
            let payload=puppy_serialize_document(next_doc,target_format,0);
            if !payload {return puppy_error(cg_error);}
            if !puppy_disk_matches(proj_path) {return puppy_error("File changed on disk");}
            if !puppy_write(proj_path,load64(payload),load64(payload+8)) {return puppy_error("Cannot write project file");}
            saved=1;
        }
        j_add(report,"saved",j_new(5,saved));
        let out_txt=j_encode(report);
        if !puppy_write_all(1,out_txt,m_len(out_txt)) {return 1;}
        m_print(1,"\n");
        return 0;
    }
    if m_eq(sub,"analyze") {
        if argc<5 {return puppy_error("Expected kind: puppycad --project FILE analyze shell_audit|section_props|beam_fea|size_opt|solid_fea|topo_opt|aero|crash|vehicle|motor|winding|electromagnetics|thermal_network|gear_analysis|tolerance_stack|bearing_load|power_integrity|fatigue|drive_cycle [SPEC_JSON_OR_FILE]");}
        let kind=load64(argv+32);
        let req=j_object();
        if argc>=6 {
            let spec_arg=load64(argv+40);
            let raw_spec=spec_arg;
            if load8(spec_arg)!=123 {raw_spec=puppy_read(spec_arg);}
            if !raw_spec {return puppy_error(cg_error);}
            let parsed=j_parse(raw_spec);
            if !parsed || j_kind(parsed)!=4 {return puppy_error("Expected JSON object spec for analyze");}
            req=parsed;
        }
        cg_j_set(req,"kind",j_new(2,kind));
        let response=puppy_sim_run(doc,req);
        let output=j_encode(response);if !puppy_write_all(1,output,m_len(output)) {return 1;}m_print(1,"\n");
        if !j_value(j_get(response,"ok")) {return 1;}
        return 0;
    }
    if m_eq(sub,"measure") {
        let args=j_object();
        if !puppy_measure_flags(args,argc,argv,4) {return puppy_error(cg_error);}
        let result=puppy_live_measure_doc(doc,args);
        m_print(1,j_encode(result));m_print(1,"\n");
        if !j_value(j_get(result,"ok")) {return 1;}
        return 0;
    }
    if m_eq(sub,"slice") {return sl_cli(doc,argc,argv,4);}
    if m_eq(sub,"export") {
        if argc<5 {return puppy_error("Expected output path: puppycad --project FILE export OUTPUT [--assembly NAME]");}
        let out_path=load64(argv+32);
        if argc>=7 && m_eq(load64(argv+40),"--assembly") {
            let wanted=load64(argv+48);let row=pc_first(j_get(doc,"items"));let index=0;let path=j_array();
            while row && !pc_first(path) {
                if m_eq(j_string(row,"type"),"assembly") && (m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)) {j_add(path,0,j_number(index));}
                row=load64(row+24);index=index+1;
            }
            if !pc_first(path) {return puppy_error("Assembly not found");}
            cg_j_set(doc,"selectedPath",path);
        }
        if !puppy_export(doc,out_path,0) {return puppy_error(cg_error);}
        return 0;
    }
    if m_eq(sub,"export-fab") {
        if argc<5 {return puppy_error("Expected output dir: puppycad --project FILE export-fab OUTDIR [--board NAME]");}
        let out_dir=load64(argv+32);let board_w="";
        if argc>=7 && m_eq(load64(argv+40),"--board") {board_w=load64(argv+48);}
        let man=puppy_pcb_export_fab(doc,out_dir,board_w,"",1,0);
        if !man {return puppy_error(cg_error);}
        m_print(1,j_encode(man));m_print(1,"\n");
        return 0;
    }
    if m_eq(sub,"apply") || m_eq(sub,"set-doc") {
        let target_format=puppy_file_format;
        let src=0;
        if argc<5 || m_eq(load64(argv+32),"-") {src=puppy_read_stdin();}
        else {
            let arg=load64(argv+32);
            let first=load8(arg);
            if first==123 || first==91 {src=arg;}
            else if m_eq(sub,"set-doc") {src=puppy_load_pcad_source(arg,0);}
            else {src=puppy_read(arg);}
        }
        if !src || !m_len(src) {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot read JSON input");}
        let parsed=j_parse(src);
        if !parsed {return puppy_error("Invalid JSON input");}
        if m_eq(sub,"set-doc") {
            let next_doc=parsed;
            if j_kind(parsed)==4 && j_get(parsed,"document") {next_doc=j_get(parsed,"document");}
            if j_kind(next_doc)!=4 {return puppy_error("Expected JSON document object");}
            let payload=puppy_serialize_document(next_doc,target_format,0);
            if !payload {return puppy_error(cg_error);}
            if !puppy_disk_matches(proj_path) {return puppy_error("File changed on disk");}
            if !puppy_write(proj_path,load64(payload),load64(payload+8)) {return puppy_error("Cannot write project file");}
            let out=puppy_live_ok();cg_j_text(out,"project",proj_path);
            m_print(1,j_encode(out));m_print(1,"\n");
            return 0;
        }
        let ops=0;
        if j_kind(parsed)==3 {ops=parsed;}
        else if j_kind(parsed)==4 && j_get(parsed,"ops") {ops=j_get(parsed,"ops");}
        else if j_kind(parsed)==4 {ops=j_array();j_add(ops,0,parsed);}
        else {return puppy_error("Expected JSON op object or ops array");}
        let flags=m_take(64);gui__zero(flags,64);
        let has_cp=0;let op=pc_first(ops);let idx=0;
        while op {
            let okind=j_string(op,"op");
            if m_eq(okind,"create_checkpoint") {has_cp=1;}
            cg_begin();
            let next=puppy_live_exec_op(doc,op,flags);
            if !next {
                let err=puppy_live_err(cg_error);
                cg_j_int(err,"failedOpIndex",idx);
                m_print(1,j_encode(err));m_print(1,"\n");
                return 1;
            }
            doc=next;
            op=load64(op+24);idx=idx+1;
        }
        let saved=0;
        if load64(flags) || has_cp {
            if !cad_project_is_studio(doc) {cg_j_int(doc,"revision",j_integer(doc,"revision")+1);}
            puppy_ehist_inject_into_doc(doc);
            let payload=puppy_serialize_document(doc,target_format,0);
            if !payload {return puppy_error(cg_error);}
            if !puppy_disk_matches(proj_path) {return puppy_error("File changed on disk");}
            if !puppy_write(proj_path,load64(payload),load64(payload+8)) {return puppy_error("Cannot write project file");}
            saved=1;
        }
        let out=puppy_live_ok();
        cg_j_int(out,"applied",idx);
        cg_j_text(out,"project",proj_path);
        j_add(out,"saved",j_new(5,saved!=0));
        if load64(flags+48) {cg_j_text(out,"lastCreatedId",load64(flags+48));}
        m_print(1,j_encode(out));m_print(1,"\n");
        return 0;
    }
    return puppy_error(m_cat("Unknown --project subcommand: ",sub));
}

fn puppy_cli_usage() {
    return "Global options before a command: --compute auto|cpu|gpu  --compute-stats\n       puppycad --compute-info\nUsage: puppycad FILE.pcad | FILE.pcad.ir | FILE.json | FILE.step\n       puppycad --view-mode FILE.pcad\n       puppycad --slicer FILE [--part NAME_OR_ID] [--printer generic|k1-max] [SLICE OPTIONS]\n       puppycad --project FILE status|inspect|query|route-cables [SPEC] [--save]|analyze KIND [SPEC]|check-requirements RULES.json|measure|apply|set-doc|render|screenshot|simulate|slice|export|export-fab [ARGS...]\n       puppycad --render INPUT.pcad OUT.png|OUT.gif|OUT.mp4|OUTDIR [--design|--studio] [OPTIONS] [--cg-overlay|--audit-overlay|--stress-overlay]\n       puppycad --project FILE slice [--part NAME_OR_ID|--all-parts] [--printer generic|k1-max] [--orientation z|-z|y|-y|x|-x] [--layer-height MM] [--walls N] [--infill PERCENT] [--layer N] [--all-layers] [--svg OUT.svg] [--supports [--bed-only]] [--check-creality [--gyroid] [--filament PRESET]]\n       puppycad --simulate INPUT.pcad [--animation NAME] [--duration MS]\n       puppycad --gear-profile SPEC.json|-\n       puppycad --validate-requirements RULES.json\n       puppycad --live [--socket PATH] [--server URL --project SLUG --token TOKEN] status|inspect|query|check-requirements RULES.json|save|undo|redo|view|screenshot|record|apply|set-doc\n       puppycad --mcp [--requirements RULES.json] [--socket PATH | --server URL --project SLUG --token TOKEN]\n       puppycad --mcp-exec --project FILE --sandbox-dir DIR\n       puppycad --step-bodies INPUT.step\n       puppycad --import-step INPUT.step NEW.pcad [--body ID | --assembly]\n       puppycad --ir INPUT [OUTPUT.pcad.ir]\n       puppycad --pack INPUT.json|INPUT.pcad.ir OUTPUT.pcad\n       puppycad --unpack INPUT.pcad OUTPUT.json|OUTPUT.pcad.ir\n       puppycad --inspect FILE | --dump FILE\n       puppycad --roundtrip INPUT.pcad OUTPUT.pcad\n       puppycad --export INPUT.pcad OUTPUT [--assembly NAME]\n       puppycad --export-fab INPUT.pcad OUTDIR [--board NAME]";
}

// Keep global compute options separate from every existing subcommand.
// A job, project path or working directory can never redirect this loader.
fn puppy_kernel_directory() {
    let path=m_take(4096);let n=syscall(89,"/proc/self/exe",path,4095,0,0,0);
    if n<=0 || n>=4095 {return 0;}
    store8(path+n,0);return m_cat(puppy_path_dir(path),"cad-kernels");
}
fn main(argc,argv) {
    pc_extended_xl=1;j_large_documents=1;
    let mode="auto";let stats=0;let start=1;let parsing=1;
    while start<argc && parsing {
        let arg=load64(argv+start*8);
        if m_eq(arg,"--compute") {
            if start+1>=argc {return puppy_error("Expected --compute auto, cpu or gpu");}
            mode=load64(argv+(start+1)*8);start=start+2;
            if !m_eq(mode,"auto") && !m_eq(mode,"cpu") && !m_eq(mode,"gpu") {
                return puppy_error("Expected --compute auto, cpu or gpu");
            }
        }else if m_eq(arg,"--compute-stats") {stats=1;start=start+1;}
        else {parsing=0;}
    }
    if start>1 {
        let name=load64(argv);argv=argv+(start-1)*8;argc=argc-start+1;store64(argv,name);
    }
    if !cad_compute_open(mode,puppy_kernel_directory()) {cad_compute_open("cpu",0);}
    let result=0;
    if argc==2 && m_eq(load64(argv+8),"--compute-info") {
        m_print(1,j_encode(cad_compute_probe()));m_print(1,"\n");
    }else {result=puppy_main(argc,argv);}
    if stats {m_print(2,j_encode(cad_compute_stats()));m_print(2,"\n");}
    cad_compute_close();return result;
}
fn puppy_main(argc,argv) {
    if argc>=2 && m_eq(load64(argv+8),"--gear-profile") {
        if argc!=3 {return puppy_error("Expected a gear file or -");}
        let gear=puppy_gear_profile(puppy_req_input(load64(argv+16)));
        if !gear {return puppy_error(cg_error);}
        m_print(1,j_encode(gear));m_print(1,"\n");return 0;
    }
    if argc==2 && (m_eq(load64(argv+8),"--help") || m_eq(load64(argv+8),"-h")) {
        m_print(1,puppy_cli_usage());m_print(1,"\n");return 0;
    }
    if argc>=2 && m_eq(load64(argv+8),"--validate-requirements") {
        if argc!=3 {return puppy_req_cli_invalid("Expected one requirements file");}
        let report=puppy_req_validate(puppy_req_input(load64(argv+16)));
        m_print(1,j_encode(report));m_print(1,"\n");
        if !j_value(j_get(report,"ok")) {return 2;}
        return 0;
    }
    if argc>=2 && m_eq(load64(argv+8),"--live") {return puppy_live_cli(argc,argv);}
    if argc>=2 && m_eq(load64(argv+8),"--mcp") {return puppy_mcp_cli(argc,argv);}
    if argc>=2 && m_eq(load64(argv+8),"--mcp-exec") {return puppy_mcp_exec_cli(argc,argv);}
    if argc>=2 && m_eq(load64(argv+8),"--project") {return puppy_project_cli(argc,argv);}
    if argc>=2 && m_eq(load64(argv+8),"--view-mode") {
        if argc!=3 {return puppy_error("Usage: puppycad --view-mode FILE.pcad");}
        puppy_product_startup=1;
    }
    if argc>=2 && m_eq(load64(argv+8),"--slicer") {
        if argc<3 {return puppy_error("Usage: puppycad --slicer FILE.pcad [--part NAME_OR_ID] [--printer generic|k1-max]");}
        cg_begin();sl_startup=sl_options(argc,argv,3,1);
        if !sl_startup {return puppy_error(cg_error);}
    }
    if argc==2 || puppy_product_startup || sl_startup {
        let path=load64(argv+8);if puppy_product_startup || sl_startup {path=load64(argv+16);}
        let ext=puppy_step_extension(path);
        if sl_startup && ext>=0 {return puppy_error("Import the STEP model into a project before slicing");}
        if puppy_product_startup && ext>=0 {return puppy_error("View mode needs a PCAD assembly");}
        if ext>=0 {
            let mark=m_mark();if !puppy_step_prepare(path) {return puppy_error(cg_error);}m_reset(mark);
            let stem=m_slice(path,ext);let destination=m_cat(stem,".pcad");let n=2;let stat=m_take(144);
            while !syscall(6,destination,stat,0,0,0,0) {destination=m_cat(stem,m_cat("-",m_cat(m_int(n),".pcad")));n=n+1;}
            puppy_file_format=PUPPY_FILE_BINARY;
            return puppy_editor(destination,0,cad_project_new(puppy_step_basename(stem)),0);
        }
        cg_begin();
        let source=puppy_load_pcad_source(path,1);
        if !source {
            if cg_error {return puppy_error(cg_error);}
            if puppy_product_startup || sl_startup || syscall(6,path,m_take(144),0,0,0,0)!=-2 {return puppy_error("Cannot read project file");}
            puppy_file_format=puppy_path_format(path);
            return puppy_editor(path,0,cad_project_new(puppy_new_name(path)),0);
        }
        let report=cad_project_inspect_source(source);
        if !report {return puppy_error(cg_error);}
        if puppy_product_startup && !m_eq(j_string(cad_project_item(j_get(report,"document")),"type"),"assembly") {
            return puppy_error("View mode needs a PCAD assembly");
        }
        return puppy_editor(path,source,j_get(report,"document"),report);
    }
    if argc==3 || argc==4 {
        let cmd=load64(argv+8);
        if m_eq(cmd,"--ir") || (argc==3 && (m_eq(cmd,"--dump") || m_eq(cmd,"--inspect")))
            || (argc==4 && (m_eq(cmd,"--pack") || m_eq(cmd,"--unpack"))) {
            let output=0;if argc==4 {output=load64(argv+24);}
            return puppy_convert_file(cmd,load64(argv+16),output);
        }
    }
    if argc==3 && m_eq(load64(argv+8),"--step-bodies") || (argc>=4 && argc<=6) && m_eq(load64(argv+8),"--import-step") {
        let path=load64(argv+16);let source=puppy_read_limit(path,2097152);if !source {return puppy_error("Choose a readable STEP file up to 2 MiB");}
        let file=cad_step_read(source);if !file {return puppy_error(cg_error);}let bodies=cad_step_bodies(file);if !bodies {return puppy_error(cg_error);}
        if argc==3 {m_print(1,j_encode(bodies));m_print(1,"\n");return 0;}
        let digest=puppy_step_sha(source);if !digest {return puppy_error(cg_error);}
        let filename=puppy_step_basename(path);let project=0;
        if argc==5 {
            if !m_eq(load64(argv+32),"--assembly") {return puppy_error("Expected --assembly or --body ID");}
            project=cad_step_assembly(file,filename,digest);
        }else {
            let body=pc_first(bodies);let id=j_integer(body,"id");
            if argc==6 {
                if !m_eq(load64(argv+32),"--body") {return puppy_error("Expected --body ID");}
                let number=load64(argv+40);id=m_number(number);if id<=0 || !m_eq(m_int(id),number) {return puppy_error("Invalid STEP body ID");}
            }else if load64(body+24) {return puppy_error("Choose a solid with --body ID from --step-bodies or use --assembly");}
            let shape=cad_step_shape(file,id,filename,digest);if shape {project=cad_step_apply(0,shape,0);}
        }
        if !project {return puppy_error(cg_error);}
        let output=load64(argv+24);
        let payload=puppy_serialize_document(project,puppy_path_format(output),0);
        if !payload {return puppy_error(cg_error);}
        let temp=puppy_stage(output,load64(payload),load64(payload+8));
        if !temp {return puppy_error("Cannot write imported drawing");}
        if syscall(316,-100,temp,-100,output,1,0) {syscall(87,temp,0,0,0,0,0);return puppy_error("Choose a new output file");}return 0;
    }
    if argc>=4 && m_eq(load64(argv+8),"--render") {
        return puppy_render_file(load64(argv+16),load64(argv+24),argc,argv,4);
    }
    if argc>=3 && m_eq(load64(argv+8),"--simulate") {
        return puppy_simulate_file(load64(argv+16),argc,argv,3);
    }
    if argc!=4 && argc!=6 {return puppy_error(puppy_cli_usage());}
    let command=load64(argv+8);let in_path=load64(argv+16);let output=load64(argv+24);
    cg_begin();
    let source=puppy_load_pcad_source(in_path,0);
    if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
    if argc==4 && m_eq(command,"--roundtrip") {
        let report=cad_project_inspect_source(source);
        if !report {return puppy_error(cg_error);}
        let out_ptr=0;let out_len=0;
        if j_get(report,"readOnly") {
            let input_stat=m_take(144);let output_stat=m_take(144);
            if syscall(4,load64(argv+16),input_stat,0,0,0,0)==0 && syscall(4,output,output_stat,0,0,0,0)==0
                && load64(input_stat)==load64(output_stat) && load64(input_stat+8)==load64(output_stat+8) {return 0;}
            let raw_in=puppy_read_bytes(in_path);
            if !raw_in {return puppy_error("Cannot open input file");}
            out_ptr=load64(raw_in);out_len=load64(raw_in+8);
        }else {
            let format=puppy_path_format(output);
            // Legacy .pcad files containing JSON stay JSON on roundtrip.
            if format==PUPPY_FILE_BINARY && puppy_file_format==PUPPY_FILE_JSON {format=PUPPY_FILE_JSON;}
            let payload=puppy_serialize_document(j_get(report,"document"),format,0);
            if !payload {return puppy_error(cg_error);}
            out_ptr=load64(payload);out_len=load64(payload+8);
        }
        if !puppy_write(output,out_ptr,out_len) {return puppy_error("Cannot write output");}
        return 0;
    }
    let project=cad_project_open(source);
    if !project {return puppy_error(cg_error);}
    if m_eq(command,"--export-fab") {
        let board_w="";
        if argc==6 {
            if !m_eq(load64(argv+32),"--board") {return puppy_error("Expected --export-fab INPUT OUTDIR --board NAME");}
            board_w=load64(argv+40);
        }
        let man=puppy_pcb_export_fab(project,output,board_w,"",1,0);
        if !man {return puppy_error(cg_error);}
        m_print(1,j_encode(man));m_print(1,"\n");
        return 0;
    }
    if argc==6 {
        if !m_eq(command,"--export") || !m_eq(load64(argv+32),"--assembly") {return puppy_error("Expected --export INPUT OUTPUT --assembly NAME");}
        let wanted=load64(argv+40);let row=pc_first(j_get(project,"items"));let index=0;let path=j_array();
        while row && !pc_first(path) {
            if m_eq(j_string(row,"type"),"assembly") && (m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)) {j_add(path,0,j_number(index));}
            row=load64(row+24);index=index+1;
        }
        if !pc_first(path) {return puppy_error("Assembly not found");}cg_j_set(project,"selectedPath",path);
    }
    if !m_eq(command,"--export") {return puppy_error("Unknown command");}
    if !puppy_export(project,output,0) {return puppy_error(cg_error);}
    return 0;
}
