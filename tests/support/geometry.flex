// Independent checks of exported STL and 3MF geometry. Accumulate signed
// tetrahedral volumes and require one opposite half-edge for every edge.
import "cli.flex";
global geo_xml=0;

fn geo_export(source,dest) {
    tc_run(ft_vec_push(ft_vec_push(tc_cmd("--export"),source),dest),0);
    return dest;
}

fn geo_new() {
    // [xmin,xmax,ymin,ymax,zmin,zmax, volume*6, triangles, edge buckets]
    let mesh=ft_p_zero(m_take(72),72);
    store64(mesh+64,ft_p_zero(m_take(1024*8),1024*8));
    return mesh;
}

fn geo_hash(p) {
    return (load64(p)*73856093)^(load64(p+8)*19349663)^(load64(p+16)*83492791);
}

fn geo_compare(a,b) {
    let i=0;
    while i<24 {
        let d=load64(a+i)-load64(b+i);
        if d {return d;}
        i=i+8;
    }
    return 0;
}

fn geo_edge(mesh,a,b) {
    let order=geo_compare(a,b);
    if !order {ft_require(0,"triangle has repeated vertices");}
    let direction=1;
    if order>0 {let tmp=a;a=b;b=tmp;direction=2;}
    let hash=geo_hash(a)*31+geo_hash(b);
    let slot=load64(mesh+64)+(((hash>>20)^(hash>>7)^hash)&1023)*8;
    let edge=load64(slot);
    while edge {
        if !geo_compare(load64(edge),a) && !geo_compare(load64(edge+8),b) {
            if load64(edge+16)&direction {ft_require(0,"directed edge repeated");}
            store64(edge+16,3);return 0;
        }
        edge=load64(edge+24);
    }
    edge=m_take(32);store64(edge,a);store64(edge+8,b);store64(edge+16,direction);
    store64(edge+24,load64(slot));store64(slot,edge);
    return 0;
}

fn geo_triangle(mesh,a,b,c) {
    geo_edge(mesh,a,b);geo_edge(mesh,b,c);geo_edge(mesh,c,a);
    let i=0;
    while i<3 {
        let lo=mesh+i*16;let x=load64(a+i*8);
        if !load64(mesh+56) || x<load64(lo) {store64(lo,x);}
        if !load64(mesh+56) || x>load64(lo+8) {store64(lo+8,x);}
        let y=load64(b+i*8);let z=load64(c+i*8);
        if y<load64(lo) {store64(lo,y);}
        if y>load64(lo+8) {store64(lo+8,y);}
        if z<load64(lo) {store64(lo,z);}
        if z>load64(lo+8) {store64(lo+8,z);}
        let j=((i+1)%3)*8;let k=((i+2)%3)*8;
        let cross=f64_sub(f64_mul(f64_from_i64(load64(b+j)),f64_from_i64(load64(c+k))),
                          f64_mul(f64_from_i64(load64(b+k)),f64_from_i64(load64(c+j))));
        store64(mesh+48,f64_add(load64(mesh+48),f64_mul(f64_from_i64(x),cross)));
        i=i+1;
    }
    store64(mesh+56,load64(mesh+56)+1);
    return 0;
}

fn geo_summary(mesh,name) {
    let i=0;let missing=0;
    while i<1024 {
        let edge=load64(load64(mesh+64)+i*8);
        while edge {
            if load64(edge+16)!=3 {missing=missing+1;}
            edge=load64(edge+24);
        }
        i=i+1;
    }
    ft_eq(missing,0,m_cat("unpaired edges in ",name));
    ft_gt(load64(mesh+56),0,"nonempty mesh");
    let bounds=j_array();i=0;
    while i<6 {j_add(bounds,0,j_number(load64(mesh+i*8)));i=i+1;}
    let obj=j_object();cg_j_text(obj,"name",name);
    j_add(obj,"bounds",bounds);cg_j_int(obj,"triangles",load64(mesh+56));
    // Convert from nm^3 to millionths of a cubic mm.
    cg_j_int(obj,"volume",f64_to_i64_round(f64_div(load64(mesh+48),f64_from_i64(6000000000000))));
    return obj;
}

fn geo_u32(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}

fn geo_vertex(p) {
    return cg_v(cg_f32_nm(geo_u32(p)),cg_f32_nm(geo_u32(p+4)),cg_f32_nm(geo_u32(p+8)));
}

fn geo_stl(path) {
    let size=m_take(8);let raw=ft_read_file(path,size);
    ft_require(raw && load64(size)>=84,m_cat("STL header ",path));
    let n=geo_u32(raw+80);
    ft_require_eq(load64(size),84+50*n,"binary STL records");
    let mesh=geo_new();let i=0;
    while i<n {
        let p=raw+84+i*50+12;
        geo_triangle(mesh,geo_vertex(p),geo_vertex(p+12),geo_vertex(p+24));i=i+1;
    }
    return geo_summary(mesh,path);
}

fn geo_cross(a,b,x,y) {
    return (load64(b)-load64(a))*(y-load64(a+8))-(load64(b+8)-load64(a+8))*(x-load64(a));
}

// Trace a vertical line to distinguish equal-volume pockets on opposite faces.
fn geo_surfaces(path,x,y,expected) {
    let raw=tc_read(path);let n=geo_u32(raw+80);let i=0;
    ft_require_eq(tc_file_size(path),84+n*50,"complete triangles");
    let hits=j_object();
    while i<n {
        let p=raw+84+i*50+12;
        let a=geo_vertex(p);let b=geo_vertex(p+12);let c=geo_vertex(p+24);
        if load64(a+16)==load64(b+16) && load64(a+16)==load64(c+16) {
            let d=geo_cross(a,b,x,y);let e=geo_cross(b,c,x,y);let f=geo_cross(c,a,x,y);
            if (d>=0 && e>=0 && f>=0) || (d<=0 && e<=0 && f<=0) {
                cg_j_int(hits,j_signed(load64(a+16)),1);
            }
        }
        i=i+1;
    }
    let wanted=tc_json(expected);
    ft_eq(cg_j_count(hits),cg_j_count(wanted),"horizontal surface count");
    let row=pc_first(wanted);
    while row {
        ft_ok(j_get(hits,j_signed(cg_number(row))),m_cat("surface heights ",expected));
        row=load64(row+24);
    }
    return 0;
}

// Use a separate ZIP validator and XML parser, independent of PuppyCAD's writer.
fn geo_xml_fn(name) {
    if !geo_xml {
        geo_xml=ffi_open("libxml2.so.2");
        if !geo_xml {geo_xml=ffi_open("libxml2.so.16");}
        ft_require(geo_xml,"libxml2 is required for 3MF tests");
    }
    let fnptr=ffi_symbol(geo_xml,name);
    if !fnptr {ft_require(0,name);}
    return fnptr;
}

fn geo_xml_attr(reader,name) {
    let found=ffi_call_i32(geo_xml_fn("xmlTextReaderMoveToAttribute"),reader,name,0,0,0,0);
    if found!=1 {ft_require(0,m_cat("missing XML attribute ",name));}
    let s=ffi_call(geo_xml_fn("xmlTextReaderConstValue"),reader,0,0,0,0,0);
    let text=m_slice(s,m_len(s));
    ffi_call(geo_xml_fn("xmlTextReaderMoveToElement"),reader,0,0,0,0,0);
    return text;
}

fn geo_xml_vertex(reader,verts,key) {
    let index=m_number(geo_xml_attr(reader,key));
    if index<0 || index>=cg_count(verts) {ft_require(0,"3MF vertex index out of bounds");}
    let v=cg_at(verts,index);store64(v+24,1);
    return v;
}

fn geo_xml_coord(reader,key) {
    let value=cg_number(tc_json(geo_xml_attr(reader,key)));
    if cg_error {ft_require(0,cg_error);}
    return value;
}

fn geo_archive(path,member) {
    let args=tc_args(ft_vec_new(),"unzip -p");ft_vec_push(args,path);ft_vec_push(args,member);
    return ft_proc_stdout(tc_run(args,0));
}

fn geo_package(path) {
    let types=geo_archive(path,"[[]Content_Types].xml");
    ft_str_has(types,"Extension=\"model\" ContentType=\"application/vnd.ms-package.3dmanufacturing-3dmodel+xml\"","model content type");
    ft_str_has(types,"Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"","relationship content type");
    let rels=geo_archive(path,"_rels/.rels");
    ft_str_has(rels,"Target=\"/3D/3dmodel.model\"","model target");
    ft_str_has(rels,"/3dmodel\"","3D model link");
    let text=geo_archive(path,"3D/3dmodel.model");
    let reader=ffi_call(geo_xml_fn("xmlReaderForMemory"),text,m_len(text),0,0,2048,0);
    ft_require(reader,"open 3MF model XML");
    let result=j_object();let objects=j_object();let build=j_array();let used=j_object();
    let id=0;let name=0;let mesh=0;let vertices=0;let title=0;let model=0;
    let read=geo_xml_fn("xmlTextReaderRead");let kind=geo_xml_fn("xmlTextReaderNodeType");
    let tag=geo_xml_fn("xmlTextReaderConstLocalName");let status=ffi_call_i32(read,reader,0,0,0,0,0);
    cg_begin();
    while status==1 {
        let type=ffi_call_i32(kind,reader,0,0,0,0,0);
        let key=ffi_call(tag,reader,0,0,0,0,0);
        if type==1 {
            if m_eq(key,"model") {
                model=1;
                ft_str_eq(geo_xml_attr(reader,"unit"),"millimeter","3MF units");
                ft_str_eq(ffi_call(geo_xml_fn("xmlTextReaderConstNamespaceUri"),reader,0,0,0,0,0),"http://schemas.microsoft.com/3dmanufacturing/core/2015/02","3MF schema");
            }else if m_eq(key,"metadata") {title=m_eq(geo_xml_attr(reader,"name"),"Title");}
            else if m_eq(key,"object") {
                ft_str_eq(geo_xml_attr(reader,"type"),"model","3MF model object");
                id=geo_xml_attr(reader,"id");name=geo_xml_attr(reader,"name");
                ft_require(!j_get(objects,id),"unique object id");
                mesh=geo_new();vertices=cg_array();
            }else if m_eq(key,"vertex") {
                let v=m_take(32);store64(v,geo_xml_coord(reader,"x"));store64(v+8,geo_xml_coord(reader,"y"));
                store64(v+16,geo_xml_coord(reader,"z"));store64(v+24,0);cg_push(vertices,v);
            }else if m_eq(key,"triangle") {
                geo_triangle(mesh,geo_xml_vertex(reader,vertices,"v1"),geo_xml_vertex(reader,vertices,"v2"),geo_xml_vertex(reader,vertices,"v3"));
            }else if m_eq(key,"item") {
                let ref=geo_xml_attr(reader,"objectid");
                ft_require(j_get(objects,ref) && !j_get(used,ref),"each object built once");
                cg_j_int(used,ref,1);j_add(build,0,tc_copy(j_get(objects,ref)));
            }
        }else if type==15 && m_eq(key,"object") {
            let i=0;
            while i<cg_count(vertices) {
                if !load64(cg_at(vertices,i)+24) {ft_require(0,"unused 3MF vertex");}
                i=i+1;
            }
            j_add(objects,id,geo_summary(mesh,name));
        }else if type==3 && title {
            let value=ffi_call(geo_xml_fn("xmlTextReaderConstValue"),reader,0,0,0,0,0);
            cg_j_text(result,"title",m_slice(value,m_len(value)));title=0;
        }
        status=ffi_call_i32(read,reader,0,0,0,0,0);
    }
    ffi_call(geo_xml_fn("xmlFreeTextReader"),reader,0,0,0,0,0);
    ft_eq(status,0,"well-formed XML");
    ft_ok(model && j_get(result,"title"),"model and title present");
    ft_eq(cg_j_count(objects),cg_j_count(build),"all objects in build");
    j_add(result,"bodies",build);
    return result;
}

fn geo_bound(body,i) {return j_value(tc_row(body,"bounds",i));}

fn geo_bounds(body,expected,tolerance) {
    let i=0;let limits=tc_json(expected);
    while i<6 {
        let want=pc_pose_number(tc_at(limits,i));
        ft_le(cg_abs(geo_bound(body,i)-want),tolerance,m_cat("expected bounds ",expected));
        i=i+1;
    }
    return 0;
}

fn geo_volume(body,expected,tolerance) {
    let actual=j_integer(body,"volume");
    ft_le(cg_abs(actual-expected),tolerance,m_cat("volume in millionths of mm³: ",j_signed(expected)));
    return 0;
}

fn geo_compare_packages(actual,expected) {
    let a=geo_package(actual);let b=geo_package(expected);
    ft_str_eq(j_string(a,"title"),j_string(b,"title"),"3MF titles");
    let n=cg_j_count(j_get(a,"bodies"));
    ft_require_eq(n,cg_j_count(j_get(b,"bodies")),"3MF object counts");
    let i=0;
    while i<n {
        let x=tc_row(a,"bodies",i);let y=tc_row(b,"bodies",i);
        ft_str_eq(j_string(x,"name"),j_string(y,"name"),"object names");
        let k=0;
        while k<6 {
            ft_le(cg_abs(geo_bound(x,k)-geo_bound(y,k)),100,"body bounds");
            k=k+1;
        }
        let volume=j_integer(y,"volume");
        ft_gt(j_integer(x,"volume"),0,"positive signed volume");
        geo_volume(x,volume,volume/100000);
        i=i+1;
    }
    return 0;
}

// Optional independent STEP reader. Ask Open CASCADE's DRAW batch tool for
// measured solids and compare them in Flexscript. Never interpolate a path
// into the Tcl command, which is fixed test infrastructure.
fn geo_step_enabled() {
    return m_eq(ft_getenv("PUPPYCAD_TEST_OCCT"),"1") || m_eq(ft_getenv("PUPPYCAD_TEST_FREECAD"),"1");
}

fn geo_step_check(path,bodies,exact) {
    if !geo_step_enabled() {return 0;}
    ft_setenv("PUPPYCAD_TEST_STEP",path);
    let query="pload ALL; ReadStep doc $env(PUPPYCAD_TEST_STEP); XGetOneShape s doc; set parts [explode s So]; if {[string first {shape SOLID} [whatis s]]>=0} {set parts {s}}; foreach shape $parts {puts [checkshape $shape]; regexp {Mass : +([^\\n]+)} [vprops $shape -full] all volume; puts \"BODY $volume [bounding $shape -optimal]\"}";
    let args=ft_vec_push(tc_args(ft_vec_new(),"DRAWEXE -b -c"),query);
    let text=ft_proc_stdout(tc_run(args,0));
    ft_eq(tc_count(text,"This shape seems to be valid"),cg_j_count(bodies),"valid solids in STEP");
    ft_require_eq(tc_count(text,"BODY "),cg_j_count(bodies),"STEP solid count");
    let body=pc_first(bodies);
    while body {
        text=tc_after(text,"BODY ");
        let fields=tc_args(ft_vec_new(),tc_before(text,"\n"));
        ft_require_eq(ft_vec_len(fields),7,"volume and six bounding coordinates");
        let value=tc_num(tc_json(ft_vec_get(fields,0)));
        // The imported brackets have integral dimensions and volume. General
        // meshes allow 1e-5 relative volume error and less than 0.001 mm per axis.
        let volume_tol=value/100000;let coord_tol=999;
        if exact {volume_tol=0;coord_tol=0;}
        ft_le(cg_abs(value-j_integer(body,"volume")),volume_tol,"STEP volume matches mesh");
        let i=0;
        while i<6 {
            let actual=tc_num(tc_json(ft_vec_get(fields,1+i/2+3*(i%2))));
            ft_le(cg_abs(actual-geo_bound(body,i)),coord_tol,"STEP bounds match mesh");
            i=i+1;
        }
        body=load64(body+24);
    }
    return 0;
}
