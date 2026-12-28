import "slicer.flex";
import "slicer-paths.flex";
import "slicer-creality.flex";

fn sl_parse_mm(text,min_um,max_um) {
    if m_len(text)>16 {return cg_fail("Invalid slice dimension");}
    if load8(text)==46 {text=m_cat("0",text);}
    let n=cg_number(j_parse(text));
    if cg_error || n<min_um*1000 || n>max_um*1000 || n%1000 {
        return cg_fail(m_cat("Expected millimetres in ",m_cat(sl_mm(min_um),m_cat("..",m_cat(sl_mm(max_um)," with up to three decimals")))));
    }
    return n/1000;
}

fn sl_options(argc,argv,start,window) {
    let opts=j_object();let i=start;
    while i<argc {
        let arg=load64(argv+i*8);i=i+1;
        if j_get(opts,arg) {return cg_fail(m_cat("Duplicate slice option: ",arg));}
        if m_eq(arg,"--supports") || m_eq(arg,"--bed-only") || m_eq(arg,"--gyroid") || (!window && (m_eq(arg,"--check-creality") || m_eq(arg,"--all-layers") || m_eq(arg,"--all-parts"))) {
            cg_j_int(opts,arg,1);
        }else {
            if i>=argc {return cg_fail(m_cat("Missing value for ",arg));}
            let value=load64(argv+i*8);i=i+1;
            if !m_len(value) {return cg_fail(m_cat("Empty value for ",arg));}
            if m_eq(arg,"--part") || m_eq(arg,"--printer") || m_eq(arg,"--filament") || (!window && m_eq(arg,"--svg")) {
                cg_j_text(opts,arg,value);
            }else if m_eq(arg,"--orientation") {
                let axis=0;while axis<6 && !m_eq(value,sl_axis_name(axis)) {axis=axis+1;}
                if axis==6 {return cg_fail("Expected --orientation z, -z, y, -y, x or -x");}
                cg_j_int(opts,arg,axis);
            }else if m_eq(arg,"--layer-height") {
                let h=sl_parse_mm(value,40,1000);if cg_error {return 0;}cg_j_int(opts,arg,h);
            }else if m_eq(arg,"--layer") || m_eq(arg,"--infill") || m_eq(arg,"--walls") {
                let n=m_number(value);
                if m_eq(arg,"--layer") && n<1 {return cg_fail("Expected a positive layer number");}
                if m_eq(arg,"--infill") && (n<0 || n>100) {return cg_fail("Expected --infill 0..100 percent");}
                if m_eq(arg,"--walls") && (n<1 || n>6) {return cg_fail("Expected --walls 1..6");}
                cg_j_int(opts,arg,n);
            }else {return cg_fail(m_cat("Unknown slice option: ",arg));}
        }
    }
    if j_get(opts,"--all-parts") && (j_get(opts,"--part") || j_get(opts,"--svg") || j_get(opts,"--layer")) {
        return cg_fail("--all-parts cannot be combined with --part, --layer or --svg");
    }
    let printer=j_string(opts,"--printer");let check=j_integer(opts,"--check-creality");
    if j_get(opts,"--bed-only") && !j_get(opts,"--supports") {return cg_fail("--bed-only requires --supports");}
    let machine_options=j_get(opts,"--gyroid") || j_get(opts,"--filament");
    if !m_len(printer) && (check || (window && machine_options)) {printer="k1-max";}
    if m_len(printer) && !m_eq(printer,"generic") && !m_eq(printer,"k1-max") {
        return cg_fail("Expected --printer generic or k1-max");
    }
    if check && !m_eq(printer,"k1-max") {return cg_fail("Creality Print check requires --printer k1-max");}
    if machine_options && !window && !check {return cg_fail("--gyroid and --filament require --check-creality");}
    if machine_options && !m_eq(printer,"k1-max") {return cg_fail("Creality Print settings need the K1 Max check");}
    let settings=sl_profile(m_eq(printer,"k1-max"));
    cg_j_int(settings,"axis",j_integer(opts,"--orientation"));
    if j_get(opts,"--layer-height") {cg_j_int(settings,"layer",j_integer(opts,"--layer-height"));}
    if j_get(opts,"--walls") {cg_j_int(settings,"walls",j_integer(opts,"--walls"));}
    if j_get(opts,"--infill") {cg_j_int(settings,"infill",j_integer(opts,"--infill"));}
    if j_get(opts,"--filament") {
        let name=j_string(opts,"--filament");if m_len(name)>240 {return cg_fail("Invalid filament preset name");}
        cg_j_text(settings,"filament",name);
    }
    if j_get(opts,"--supports") {cg_j_int(settings,"supports",1);}
    if j_get(opts,"--bed-only") {cg_j_int(settings,"bedOnly",1);}
    if j_get(opts,"--gyroid") {cg_j_int(settings,"gyroid",1);}
    j_add(opts,"settings",settings);return opts;
}

fn sl_role_name(role) {
    if role==0 {return "outer";}if role==1 {return "inner";}
    if role==2 {return "infill";}if role==3 {return "skin";}
    if role==4 {return "support";}return "supportInterface";
}
fn sl_role_color(role) {
    if role==0 {return 0x60e6c1;}if role==1 {return 0x5cb6fa;}
    if role==2 {return 0xf6b863;}if role==3 {return 0xba9af5;}
    if role==4 {return 0xf674ae;}return 0xffc4df;
}

fn sl_report(job,layer,index) {
    let src=load64(job+32);let settings=load64(job+40);
    let out=j_object();let warnings=j_array();let errors=j_array();
    cg_j_text(out,"mode","simulation");cg_j_text(out,"name",load64(src+40));
    if m_len(load64(src+56)) {cg_j_text(out,"designMaterial",load64(src+56));}
    cg_j_int(out,"bodies",load64(src+32));cg_j_int(out,"triangles",load64(src+24));
    cg_j_text(out,"printer",j_string(settings,"name"));cg_j_text(out,"orientation",sl_axis_name(j_integer(settings,"axis")));
    j_add(out,"sizeMm",puppy_live_mm_vec(load64(job),load64(job+8),load64(job+16)));
    j_add(out,"buildVolumeMm",puppy_live_mm_vec(j_integer(settings,"bedX")*1000,j_integer(settings,"bedY")*1000,j_integer(settings,"bedZ")*1000));
    j_add(out,"nozzleMm",cg_json_number(j_integer(settings,"nozzle")*1000));
    j_add(out,"layerHeightMm",cg_json_number(j_integer(settings,"layer")*1000));
    j_add(out,"lineWidthMm",cg_json_number(j_integer(settings,"width")*1000));
    cg_j_int(out,"walls",j_integer(settings,"walls"));cg_j_int(out,"infillPercent",j_integer(settings,"infill"));
    cg_j_int(out,"layerCount",load64(job+48));
    j_add(out,"fits",j_new(5,load64(job+80)));j_add(out,"layerHeightValid",j_new(5,load64(job+88)));
    j_add(out,"bedContactMm2",cg_json_number(load64(job+56)));
    j_add(out,"overhangProjectionMm2",cg_json_number(load64(job+64)));
    j_add(out,"support",sl_support_report(job));
    let plan=load64(job+112);
    if plan && load64(plan+40) {j_add(warnings,0,j_text("Bed-only supports cannot reach every overhang"));}
    if plan && load64(job+72) && !load64(plan+16) {j_add(warnings,0,j_text("No support paths fit below the flagged faces"));}
    if load64(job+72) {cg_j_int(out,"firstOverhangLayer",load64(job+72));}
    if !load64(job+80) {j_add(errors,0,j_text("Model exceeds build volume in this orientation"));}
    if !load64(job+88) {j_add(errors,0,j_text("Layer height outside machine limits"));}
    if !load64(job+56) {j_add(warnings,0,j_text("No flat face on the bed"));}
    if load64(job+64)>0 {j_add(warnings,0,j_text("Check overhangs and bridges for support"));}
    if load64(src+48) {j_add(warnings,0,j_text("Assembly in place. Select a part for printing"));}
    let current=j_object();cg_j_int(current,"number",index);
    j_add(current,"zMm",cg_json_number(sl_layer_z(job,index)));
    j_add(current,"sampleMm",cg_json_number(sl_layer_mid(job,index)));
    j_add(current,"areaMm2",cg_json_number(load64(layer+8)/2));
    cg_j_int(current,"contours",load64(layer+16));cg_j_int(current,"holes",load64(layer+24));
    cg_j_int(current,"segments",cg_count(load64(layer)));
    let lengths=j_object();let k=0;
    let roles=4;if j_integer(settings,"supports") {roles=6;}
    while k<roles {j_add(lengths,sl_role_name(k),cg_json_number(load64(layer+32+k*8)*1000));k=k+1;}
    j_add(current,"pathLengthMm",lengths);j_add(out,"layer",current);
    if !cg_count(load64(layer)) {j_add(warnings,0,j_text("No paths on the selected layer"));}
    j_add(out,"errors",errors);j_add(out,"warnings",warnings);
    return out;
}

fn sl_svg(job,layer,index,path) {
    let n=m_len(path);if n<=4 || !m_eq(path+n-4,".svg") {return cg_fail("Expected a .svg output path");}
    let out=m_buffer();let paths=load64(layer);
    let dx=(load64(job)+999)/1000;let dy=(load64(job+8)+999)/1000;
    let pad=sl_max(1000,sl_max(dx,dy)/24);
    m_text(out,"<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"");
    m_text(out,cg_int(-pad));m_text(out," ");m_text(out,cg_int(-pad));m_text(out," ");
    m_text(out,m_int(dx+2*pad));m_text(out," ");m_text(out,m_int(dy+2*pad));
    m_text(out,"\"><title>");m_escape(out,load64(load64(job+32)+40),0);
    m_text(out," · Layer ");m_text(out,m_int(index));m_text(out,"</title>\n");
    m_text(out,"<rect x=\"");m_text(out,cg_int(-pad));m_text(out,"\" y=\"");m_text(out,cg_int(-pad));
    m_text(out,"\" width=\"100%\" height=\"100%\" fill=\"#122027\"/>\n");
    m_text(out,"<g stroke-width=\"");m_text(out,m_int(j_integer(load64(job+40),"width")));
    m_text(out,"\" stroke-linecap=\"round\">\n");
    let i=0;
    while i<cg_count(paths) {
        let p=cg_at(paths,i);let role=load64(p+32);
        m_text(out,"<path class=\"");m_text(out,sl_role_name(role));m_text(out,"\" stroke=\"#");
        let s=20;while s>=0 {m_append(out,"0123456789abcdef"+((sl_role_color(role)>>s)&15),1);s=s-4;}
        m_text(out,"\" d=\"M");m_text(out,cg_int(load64(p)));m_text(out," ");m_text(out,cg_int(dy-load64(p+8)));
        m_text(out," L");m_text(out,cg_int(load64(p+16)));m_text(out," ");m_text(out,cg_int(dy-load64(p+24)));
        m_text(out,"\"/>\n");i=i+1;
    }
    m_text(out,"</g></svg>\n");
    if !puppy_write(path,m_data(out),load64(out+8)) {return cg_fail("Cannot write slice SVG");}
    return 1;
}

fn sl_cli_part(doc,opts,wanted) {
    let evaluated=sl_evaluate(doc,wanted);if !evaluated {return 0;}
    let src=sl_source(evaluated);if !src {return 0;}
    let job=sl_plan(src,j_get(opts,"settings"));if !job {return 0;}
    let index=j_integer(opts,"--layer");if !index {index=(load64(job+48)+1)/2;}
    cg_begin();
    let layer=sl_layer(job,index);if !layer {return 0;}
    let report=sl_report(job,layer,index);
    let svg=j_string(opts,"--svg");
    if m_len(svg) {
        if !sl_svg(job,layer,index,svg) {return 0;}
        cg_j_text(report,"svg",svg);
    }
    let blocked=sl_blocked(job);
    if j_get(opts,"--all-layers") && !blocked {
        if !sl_scan_step(job,0) {return 0;}
        let summary=sl_summary(job);j_add(report,"build",summary);
        if j_integer(summary,"emptyLayers") {
            j_add(j_get(report,"warnings"),0,j_text("Some layers have no simulated paths"));
        }
    }
    if j_integer(opts,"--check-creality") {
        let child=sl_start_check(job);let result=0;
        if child {result=sl_poll_check(load64(child),load64(child+8),1);}
        else {result=puppy_live_err(cg_error);}
        j_add(report,"crealityPrint",result);
        if !j_value(j_get(result,"ok")) {
            blocked=1;j_add(j_get(report,"errors"),0,j_text(j_string(result,"error")));
        }else if m_len(j_string(result,"warning")) {
            j_add(j_get(report,"warnings"),0,j_text(j_string(result,"warning")));
        }
        let mismatch=sl_material_warning(job,result);
        if mismatch {j_add(j_get(report,"warnings"),0,j_text(mismatch));}
    }
    let status="clear";if pc_first(j_get(report,"warnings")) {status="review";}if blocked {status="blocked";}
    cg_j_text(report,"status",status);j_add(report,"ok",j_new(5,!blocked));
    return report;
}

// Evaluate each part definition once, even when the assembly contains many
// instances. Stream rows so the current mesh can be freed before the next.
fn sl_batch(doc,opts) {
    let parts=sl_list_parts(cg_array(),j_get(doc,"items"));if cg_error {return puppy_error(cg_error);}
    if !cg_count(parts) {return puppy_error("The project has no part definitions");}
    let i=0;let review=0;let blocked=0;
    m_print(1,"{\"mode\":\"batch\",\"parts\":[");
    while i<cg_count(parts) {
        let mark=m_mark();cg_begin();
        let part=cg_at(parts,i);let id=j_string(part,"id");
        let row=sl_cli_part(doc,opts,id);
        if !row {
            row=puppy_live_err(cg_error);cg_j_text(row,"name",j_string(part,"name"));cg_j_text(row,"status","blocked");
        }
        cg_j_text(row,"id",id);
        if m_eq(j_string(row,"status"),"blocked") {blocked=blocked+1;}
        else if m_eq(j_string(row,"status"),"review") {review=review+1;}
        if i {m_print(1,",");}
        let data=j_encode(row);if !puppy_write_all(1,data,m_len(data)) {return puppy_error("Cannot write slice report");}
        m_reset(mark);i=i+1;
    }
    cg_begin();
    let counts=j_object();cg_j_int(counts,"total",i);cg_j_int(counts,"clear",i-blocked-review);
    cg_j_int(counts,"review",review);cg_j_int(counts,"blocked",blocked);
    m_print(1,"],\"counts\":");m_print(1,j_encode(counts));
    if blocked {m_print(1,",\"ok\":false,\"status\":\"blocked\"}\n");return 1;}
    if review {m_print(1,",\"ok\":true,\"status\":\"review\"}\n");}
    else {m_print(1,",\"ok\":true,\"status\":\"clear\"}\n");}
    return 0;
}

fn sl_cli(doc,argc,argv,start) {
    let opts=sl_options(argc,argv,start,0);if !opts {return puppy_error(cg_error);}
    if j_get(opts,"--all-parts") {return sl_batch(doc,opts);}
    let report=sl_cli_part(doc,opts,j_string(opts,"--part"));if !report {return puppy_error(cg_error);}
    m_print(1,j_encode(report));m_print(1,"\n");return !j_value(j_get(report,"ok"));
}
