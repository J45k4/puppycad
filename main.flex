import "cad/sketch-dimension.flex";
import "cad/threemf.flex";
import "cad/step.flex";
import "cad/drawings.flex";
import "cad/author.flex";
import "cad/project-access.flex";
import "cad/studio-edit.flex";
import "src/files.flex";
import "src/editor.flex";
import "src/web-entry.flex";
import "src/mcp-server.flex";
import "src/remote-mcp.flex";

fn puppy_error(message) {m_print(2,m_cat("PuppyCAD: ",m_cat(message,"\n")));return 1;}

fn puppy_load_pcad_source(path) {
    let raw=puppy_read_bytes(path);
    if !raw {return 0;}
    let ptr=load64(raw);let len=load64(raw+8);
    if puppy_is_binary_pcad(ptr,len) {
        cg_begin();
        let doc=puppy_bin_unpack_doc(ptr,len);
        if !doc {return 0;}
        puppy_file_binary=1;
        return j_encode(doc);
    }
    puppy_file_binary=0;
    return puppy_read(path);
}

fn puppy_parse_capture_flags(argc,argv,start,req) {
    let i=start;
    while i<argc {
        let a=load64(argv+i*8);
        if m_eq(a,"--clean") {cg_j_set(req,"clean",j_new(5,1));}
        else if m_eq(a,"--with-ui") {cg_j_set(req,"clean",j_new(5,0));}
        else if m_eq(a,"--studio") {j_add(req,"studio",j_new(5,1));}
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
        i=i+1;
    }
    return 1;
}

fn puppy_live_cli(argc,argv) {
    cg_begin();
    let idx=2;let sock="";let srv="";let proj="";let auth="";let parsing=1;
    while parsing && idx+1<argc {
        let f=load64(argv+idx*8);
        if m_eq(f,"--socket") {sock=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--server") {srv=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--project") {proj=load64(argv+(idx+1)*8);idx=idx+2;}
        else if m_eq(f,"--author") {auth=load64(argv+(idx+1)*8);idx=idx+2;}
        else {parsing=0;}
    }
    if idx>=argc {
        return puppy_error("Usage: puppycad --live [--socket PATH] status|inspect|query|measure [A] [B]|camera JSON_OR_FILE|save|undo|redo|view PRESET|screenshot OUT.png [VIEW] [--clean|--studio|--grid|--planes|--no-planes|--dims]|record OUT [--animation NAME] [--frames N] [--fps N]|apply JSON_OR_FILE|set-doc JSON_OR_FILE|rpc JSON_OR_FILE");
    }
    let sub=load64(argv+idx*8);
    if m_len(srv) {return puppy_remote_live_cli(srv,proj,auth,sub,argc,argv,idx);}
    let req=0;
    if m_eq(sub,"status") || m_eq(sub,"inspect") || m_eq(sub,"query")
        || m_eq(sub,"save") || m_eq(sub,"undo") || m_eq(sub,"redo") {
        let o=j_object();cg_j_text(o,"cmd",sub);
        if m_eq(sub,"query") {
            let qi=idx+1;
            while qi<argc {
                let qarg=load64(argv+qi*8);
                if m_eq(qarg,"--netlist") {j_add(o,"include_netlist",j_new(5,1));}
                else if m_eq(qarg,"--pcb") {j_add(o,"include_pcb",j_new(5,1));}
                else if m_eq(qarg,"--bom") {j_add(o,"include_bom",j_new(5,1));}
                else if m_eq(qarg,"--mrc") {j_add(o,"include_mrc",j_new(5,1));}
                else if m_eq(qarg,"--edges") {j_add(o,"include_edges",j_new(5,1));}
                else if m_eq(qarg,"--faces") {j_add(o,"include_faces",j_new(5,1));}
                qi=qi+1;
            }
        }
        req=j_encode(o);
    }else if m_eq(sub,"measure") {
        let o=j_object();cg_j_text(o,"cmd","measure");
        if idx+1<argc {cg_j_text(o,"a",load64(argv+(idx+1)*8));}
        if idx+2<argc {cg_j_text(o,"b",load64(argv+(idx+2)*8));}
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
            else {src=puppy_load_pcad_source(arg);}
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
    if !resp {return puppy_error(cg_error);}
    m_print(1,resp);
    let rlen=m_len(resp);
    if !rlen || load8(resp+rlen-1)!=10 {m_print(1,"\n");}
    let parsed_resp=j_parse(resp);
    if parsed_resp && !j_value(j_get(parsed_resp,"ok")) {return 1;}
    return 0;
}

fn main(argc,argv) {
    if argc>=2 && m_eq(load64(argv+8),"--live") {return puppy_live_cli(argc,argv);}
    if argc>=2 && m_eq(load64(argv+8),"--mcp") {return puppy_mcp_cli(argc,argv);}
    if argc==2 {
        let path=load64(argv+8);let ext=puppy_step_extension(path);
        if ext>=0 {
            let mark=m_mark();if !puppy_step_prepare(path) {return puppy_error(cg_error);}m_reset(mark);
            let stem=m_slice(path,ext);let destination=m_cat(stem,".pcad");let n=2;let stat=m_take(144);
            while !syscall(6,destination,stat,0,0,0,0) {destination=m_cat(stem,m_cat("-",m_cat(m_int(n),".pcad")));n=n+1;}
            puppy_file_binary=1;
            return puppy_editor(destination,0,cad_project_new(puppy_step_basename(stem)),0);
        }
        cg_begin();
        let source=puppy_load_pcad_source(path);
        if !source {
            if cg_error {return puppy_error(cg_error);}
            if syscall(6,path,m_take(144),0,0,0,0)!=-2 {return puppy_error("Cannot read project file");}
            let start=0;let end=m_len(path);let i=0;
            while i<end {if load8(path+i)==47 {start=i+1;}i=i+1;}
            if end-start>=10 && m_eq(path+end-10,".pcad.json") {end=end-10;}
            else if end-start>=5 && (m_eq(path+end-5,".pcad") || m_eq(path+end-5,".json")) {end=end-5;}
            let name="Untitled";if end>start {name=m_slice(path+start,end-start);}
            puppy_file_binary=!puppy_path_is_json(path);
            return puppy_editor(path,0,cad_project_new(name),0);
        }
        let report=cad_project_inspect_source(source);
        if !report {return puppy_error(cg_error);}
        return puppy_editor(path,source,j_get(report,"document"),report);
    }
    if argc==3 && (m_eq(load64(argv+8),"--inspect") || m_eq(load64(argv+8),"--dump")) {
        let cmd=load64(argv+8);let path=load64(argv+16);
        let raw=puppy_read_bytes(path);
        if !raw {return puppy_error("Cannot open input file");}
        cg_begin();
        if m_eq(cmd,"--inspect") {
            let summary=puppy_bin_inspect_text(load64(raw),load64(raw+8));
            if !summary {return puppy_error(cg_error);}
            m_print(1,summary);return 0;
        }
        let doc=puppy_bin_unpack_doc(load64(raw),load64(raw+8));
        if !doc {return puppy_error(cg_error);}
        m_print(1,j_encode(doc));m_print(1,"\n");return 0;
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
        let output=load64(argv+24);let out_ptr=0;let out_len=0;
        if puppy_path_is_json(output) {
            let bytes=j_encode(project);out_ptr=bytes;out_len=m_len(bytes);
        }else {
            let packed=puppy_bin_pack(project,0);
            if !packed {return puppy_error(cg_error);}
            out_ptr=load64(packed);out_len=load64(packed+8);
        }
        let temp=puppy_stage(output,out_ptr,out_len);
        if !temp {return puppy_error("Cannot write imported drawing");}
        if syscall(316,-100,temp,-100,output,1,0) {syscall(87,temp,0,0,0,0,0);return puppy_error("Choose a new output file");}return 0;
    }
    if argc>=4 && m_eq(load64(argv+8),"--render") {
        let in_path=load64(argv+16);let out_path=load64(argv+24);
        cg_begin();
        let source=puppy_load_pcad_source(in_path);
        if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
        let report=cad_project_inspect_source(source);
        if !report {return puppy_error(cg_error);}
        if !puppy_editor_init(in_path,source,j_get(report,"document"),report) {return puppy_error("Cannot initialize render context");}
        let req=j_object();
        cg_j_text(req,"out",out_path);
        j_add(req,"clean",j_new(5,1));
        puppy_parse_capture_flags(argc,argv,3,req);
        let is_rec=j_value(j_get(req,"record")) || puppy_capture_ends_with(out_path,".gif") || puppy_capture_ends_with(out_path,".mp4") || puppy_capture_ends_with(out_path,".webm");
        if is_rec {
            let resp=puppy_capture_record_frames(puppy_project_ro(),req);
            puppy_editor_cleanup();
            m_print(1,j_encode(resp));m_print(1,"\n");
            if !j_value(j_get(resp,"ok")) {return 1;}
            return 0;
        }
        let proj=puppy_project_ro();
        puppy_pcb3d_cam_sync(proj);
        if !puppy_live_apply_camera(req) {puppy_editor_cleanup();return puppy_error(cg_error);}
        puppy_capture_apply_json(req);
        puppy_draw_frame(0);
        let shot_ok=puppy_live_capture_png(out_path);
        puppy_capture_reset_opts();
        let w=puppy_last_shot_w;let h=puppy_last_shot_h;
        puppy_editor_cleanup();
        if !shot_ok {return puppy_error("Failed to capture PNG");}
        let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"path",out_path);cg_j_int(res,"width",w);cg_j_int(res,"height",h);
        m_print(1,j_encode(res));m_print(1,"\n");
        return 0;
    }
    if argc>=3 && m_eq(load64(argv+8),"--simulate") {
        let in_path=load64(argv+16);
        cg_begin();
        let source=puppy_load_pcad_source(in_path);
        if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
        let project=cad_project_open(source);
        if !project {return puppy_error(cg_error);}
        let anim_name="";let dur_ms=-1;
        let ai=3;
        while ai<argc {
            let arg=load64(argv+ai*8);
            if m_eq(arg,"--animation") && ai+1<argc {ai=ai+1;anim_name=load64(argv+ai*8);}
            else if m_eq(arg,"--duration") && ai+1<argc {ai=ai+1;dur_ms=m_number(load64(argv+ai*8));}
            ai=ai+1;
        }
        let item=cad_project_item(project);
        if !item || !m_eq(j_string(item,"type"),"assembly") {return puppy_error("Expected an assembly project");}
        let clip=0;
        if m_len(anim_name) {
            clip=puppy_motion_find_clip(j_get(item,"data"),anim_name);
            if !clip {return puppy_error(m_cat("Animation clip not found: ",anim_name));}
        }
        if dur_ms<0 {
            if clip {dur_ms=puppy_motion_num_ms(clip,"durationMs");}
            if dur_ms<=0 {dur_ms=1000;}
        }
        let sim=puppy_phys_create(project,clip);
        if !sim {return puppy_error("Failed to create physics simulation");}
        puppy_phys_step_to(sim,dur_ms);
        let tel=j_encode(puppy_phys_telemetry(sim));
        puppy_phys_close(sim);
        m_print(1,tel);m_print(1,"\n");
        return 0;
    }
    if argc!=4 && argc!=6 {return puppy_error("Usage: puppycad FILE.pcad | FILE.json | FILE.step\n       puppycad --render INPUT.pcad OUT.png|OUT.gif|OUT.mp4|OUTDIR [OPTIONS]\n       puppycad --simulate INPUT.pcad [--animation NAME] [--duration MS]\n       puppycad --live [--socket PATH] status|inspect|query|save|undo|redo|view|screenshot|record|apply|set-doc\n       puppycad --mcp [--socket PATH]\n       puppycad --step-bodies INPUT.step\n       puppycad --import-step INPUT.step NEW.pcad [--body ID | --assembly]\n       puppycad --pack INPUT.json OUTPUT.pcad\n       puppycad --unpack INPUT.pcad OUTPUT.json\n       puppycad --inspect FILE.pcad | --dump FILE.pcad\n       puppycad --roundtrip INPUT.pcad OUTPUT.pcad\n       puppycad --export INPUT.pcad OUTPUT [--assembly NAME]\n       puppycad --export-fab INPUT.pcad OUTDIR [--board NAME]");}
    let command=load64(argv+8);let in_path=load64(argv+16);let output=load64(argv+24);
    cg_begin();
    if argc==4 && m_eq(command,"--pack") {
        let raw_in=puppy_read_bytes(in_path);
        if !raw_in {return puppy_error("Cannot open input file");}
        let src=puppy_load_pcad_source(in_path);
        if !src {return puppy_error(cg_error);}
        let doc=j_parse(src);if !doc {return puppy_error("Invalid PCAD document");}
        let packed=puppy_bin_pack(doc,0);
        if !packed {return puppy_error(cg_error);}
        if !puppy_write(output,load64(packed),load64(packed+8)) {return puppy_error("Cannot write binary PCAD output");}
        m_print(1,m_cat("Packed ",m_cat(m_int(load64(raw_in+8)),m_cat(" -> ",m_cat(m_int(load64(packed+8))," bytes\n")))));
        return 0;
    }
    if argc==4 && m_eq(command,"--unpack") {
        let raw_in=puppy_read_bytes(in_path);
        if !raw_in {return puppy_error("Cannot open input file");}
        let doc=puppy_bin_unpack_doc(load64(raw_in),load64(raw_in+8));
        if !doc {return puppy_error(cg_error);}
        let text=j_encode(doc);
        if !puppy_write(output,text,m_len(text)) {return puppy_error("Cannot write JSON output");}
        return 0;
    }
    let source=puppy_load_pcad_source(in_path);
    if !source {if cg_error {return puppy_error(cg_error);}return puppy_error("Cannot open input file");}
    if argc==4 && m_eq(command,"--roundtrip") {
        let report=cad_project_inspect_source(source);
        if !report {return puppy_error(cg_error);}
        let out_ptr=0;let out_len=0;
        if j_get(report,"readOnly") {
            let input_stat=m_take(144);let output_stat=m_take(144);
            if syscall(4,load64(argv+16),input_stat,0,0,0,0)==0 && syscall(4,output,output_stat,0,0,0,0)==0
                && load64(input_stat)==load64(output_stat) && load64(input_stat+8)==load64(output_stat+8) {return 0;}
            if puppy_file_binary {
                let raw_in=puppy_read_bytes(in_path);
                if !raw_in {return puppy_error("Cannot open input file");}
                out_ptr=load64(raw_in);out_len=load64(raw_in+8);
            }else {
                out_ptr=source;out_len=m_len(source);
            }
        }else if !puppy_path_is_json(output) && puppy_file_binary {
            let packed=puppy_bin_pack(j_get(report,"document"),0);
            if !packed {return puppy_error(cg_error);}
            out_ptr=load64(packed);out_len=load64(packed+8);
        }else {
            let bytes=j_encode(j_get(report,"document"));
            out_ptr=bytes;out_len=m_len(bytes);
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
