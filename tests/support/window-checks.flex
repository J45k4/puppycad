import "window.flex";
import "geometry.flex";

fn ui_output(name) {return ft_path_join("workdir/flexscript",name);}
fn ui_sdk(name) {return ft_path_join(ft_getenv("FLEXSCRIPT_LIB"),name);}
fn ui_save() {ui_key("Control_L+s");return ui_verify("Saved");}
fn ui_shot(name) {image_free(ui_frame(name));return 0;}
fn ui_repeat(stroke,count) {
    while count>0 {ui_key(stroke);count=count-1;}
    return 0;
}
fn ui_copy(source,dest) {return tc_copy_file(source,dest);}
fn ui_suffix(path,extension) {
    let i=m_len(path);
    while i>0 && load8(path+i)!=46 {i=i-1;}
    ft_require(i>0,path);
    return m_cat(m_slice(path,i),extension);
}
fn ui_data(path) {return tc_get(tc_document(path),"items/0/data");}
fn ui_nodes(path) {return tc_get(ui_data(path),"cad/nodes");}
fn ui_save_nodes(path) {ui_save();return ui_nodes(path);}

fn ui_search(x,design) {
    let y=100;if design {y=126;}
    ui_click(x,y);
    let deadline=ft_proc_now_ms()+3500;
    while ft_proc_now_ms()<deadline {
        let img=ui_frame(0);let pixel=tc_pixel(img,20,y+13);image_free(img);
        if pixel==0x8fd9b8 {return 1;}
        tc_wait(40);
    }
    ft_require(0,"search box gained focus");return 0;
}

// A one-pixel stroke may straddle two pixels with 4x MSAA. Count the
// resolved green samples against the canvas, including partial coverage.
fn ui_stroke_coverage(rgb) {
    if rgb==0x8fd9b8 {return 4;}
    if rgb==0x70aa92 || rgb==0x70aa93 {return 3;}
    if rgb==0x527b6c || rgb==0x527b6d || rgb==0x83c2a4 {return 2;}
    if rgb==0x334c47 || rgb==0x334c46 {return 1;}
    return 0;
}
fn ui_sketch_samples(img,y0,y1) {
    let count=0;let y=y0;let w=image_width(img);
    while y<y1 {
        let x=0;
        while x<w {count=count+ui_stroke_coverage(tc_pixel(img,x,y));x=x+1;}
        y=y+1;
    }
    return count;
}

fn ui_sketch_crossings(img,y) {
    let count=0;let x=0;let prev=0;
    while x<image_width(img) {
        let ink=ui_stroke_coverage(tc_pixel(img,x,y));
        if ink && !prev {count=count+1;}
        prev=ink;x=x+1;
    }
    return count;
}

fn ui_capture(name,sketch,crossing,surface) {
    let deadline=ft_proc_now_ms()+6000;
    while ft_proc_now_ms()<deadline {
        let img=ui_frame(0);let w=image_width(img);let h=image_height(img);let ok=0;
        if sketch {
            ok=ui_sketch_samples(img,80,h)>400;
            if crossing>=0 {ok=ok && ui_sketch_crossings(img,crossing)==4;}
        }else {ok=tc_count_pixels(img,0,80,w,h,surface,45)>1000;}
        if ok {
            tc_image_save(img,ui_output(name));image_free(img);
            return 1;
        }
        image_free(img);tc_wait(60);
    }
    ui_shot(name);ft_require(0,m_cat("expected geometry in ",name));return 0;
}

fn ui_peak(img,x0,y0,x1,y1) {
    let peak=0;let y=y0;
    while y<y1 {
        let x=x0;while x<x1 {
            let red=tc_pixel(img,x,y)>>16;
            if red>peak {peak=red;}
            x=x+1;
        }
        y=y+1;
    }
    return peak;
}

// Detect the actual toolbar links instead of assuming fixed label widths.
fn ui_links(img,count) {
    cg_begin();
    let links=cg_array();let x=0;
    while x<image_width(img) {
        let start=x;
        while x<image_width(img) && tc_pixel(img,x,29)==0x8fd9b8 {x=x+1;}
        if x-start>=7 {cg_push(links,cg_v(start,x-1,(start+x-1)/2));}
        x=x+1;
    }
    ft_require_eq(cg_count(links),count,"breadcrumb count");
    return links;
}

fn ui_link(name,count,index) {
    let img=ui_frame(name);
    let links=ui_links(img,count);image_free(img);
    if !count {return 0;}
    return load64(cg_at(links,index)+16);
}

fn ui_save_data(path) {ui_save();return ui_data(path);}
fn ui_save_graph(path) {return j_get(ui_save_data(path),"cad");}
fn ui_fixture(filename) {return ft_path_join("tests/fixtures/window",filename);}

fn ui_artifacts(prefix,extension) {
    let files=ft_dir_entries(tc_dir);let i=0;let count=0;
    while i<ft_vec_len(files) {
        let name=ft_vec_get(files,i);
        if ft_p_starts(name,prefix) && ft_p_ends(name,extension) {
            ui_copy(tc_path(name),ui_output(name));count=count+1;
        }
        i=i+1;
    }
    ft_gt(count,0,m_cat("saved artifacts for ",prefix));
    return count;
}

fn ui_solid(body,bounds,mm3) {
    geo_bounds(body,bounds,0);geo_volume(body,mm3*1000000,mm3);
    return 0;
}

fn ui_stl_pair(path,reference,bounds,volume) {
    ui_solid(geo_stl(ui_suffix(path,".stl")),bounds,volume);
    ui_solid(geo_stl(reference),bounds,volume);
    return 0;
}

fn ui_new_node(before,after) {
    let n=pc_first(after);let added=0;
    while n {
        if !pc_find(before,j_string(n,"id")) {ft_require(!added,"only one new node");added=n;}
        n=load64(n+24);
    }
    ft_require(added,"one node added");
    return added;
}

fn ui_point(x,y) {
    let point=j_object();cg_j_int(point,"x",x);cg_j_int(point,"y",y);return point;
}

fn ui_matches_line(line,a,b) {
    return tc_pair_matches(j_get(line,"p0"),j_get(line,"p1"),a,b);
}

fn ui_xy(point) {
    let pair=j_array();
    j_add(pair,0,tc_copy(j_get(point,"x")));j_add(pair,0,tc_copy(j_get(point,"y")));
    return pair;
}

fn ui_line_endpoints(path) {
    let nodes=ui_nodes(path);let row=pc_first(nodes);let result=j_object();
    while row {
        if m_eq(j_string(row,"type"),"sketchLine") {
            let pair=j_array();
            j_add(pair,0,ui_xy(j_get(row,"p0")));j_add(pair,0,ui_xy(j_get(row,"p1")));
            j_add(result,j_string(row,"id"),pair);
        }
        row=load64(row+24);
    }
    return result;
}

fn ui_lines(path,expected) {
    return tc_expect(ui_line_endpoints(path),tc_json(expected),m_cat("line endpoints in ",path));
}

fn ui_cli_stl(path) {return geo_stl(geo_export(path,ui_suffix(path,"-cli.stl")));}
fn sketch_pixels(name) {
    // Fit includes the reference planes. Zoom before measuring the sketch.
    ui_key("Home");ui_clicks(480,320,4,16);
    let img=ui_frame(name);
    let w=image_width(img);let h=image_height(img);
    // The resolved 4x MSAA image includes strokes with fractional coverage.
    let pixels=4*tc_count_pixels(img,254,76,w,h,0x8ad7e8,0);
    pixels=pixels+3*tc_count_pixels(img,254,76,w,h,0x6ca9b6,0);
    pixels=pixels+2*tc_count_pixels(img,254,76,w,h,0x4f7a85,0);
    pixels=pixels+tc_count_pixels(img,254,76,w,h,0x324c53,0);
    image_free(img);return pixels/4;
}

fn hide_reference_planes() {
    ui_click(232,186);ui_click(232,212);ui_click(232,238);
    return 0;
}

fn ui_pixel(name,x,y) {
    let img=ui_frame(name);let color=tc_pixel(img,x,y);image_free(img);return color;
}

fn ui_number(text) {
    ui_key("F2");ui_verify("Set value");ui_key("Control_L+a");ui_type(text);return ui_key("Return");
}

fn ui_revision(doc) {
    let copy=tc_copy(doc);cg_j_int(copy,"revision",j_integer(doc,"revision")+1);
    return copy;
}

fn ui_legacy(name) {return ui_sdk(ft_p_cat3("cad/tests/fixtures/legacy-typescript-",name,".pcad"));}

fn ui_only_item(doc,item) {
    ft_require(item,"fixture item");
    let list=j_array();j_add(list,0,tc_copy(item));
    cg_j_set(doc,"items",list);cg_j_set(doc,"selectedPath",tc_json("[0]"));
    return doc;
}

fn ui_legacy_item(name,index) {
    let doc=tc_load(ui_legacy(name));
    return ui_only_item(doc,tc_row(doc,"items",index));
}

fn ui_legacy_id(name,id) {
    let doc=tc_load(ui_legacy(name));
    return ui_only_item(doc,pc_find(j_get(doc,"items"),id));
}

fn ui_check_stl(path,bounds,volume,tolerance) {
    let body=geo_stl(path);
    if bounds {geo_bounds(body,bounds,0);}
    geo_volume(body,volume,tolerance);
    return body;
}

fn ui_has_vertex(path,x,y,z) {
    let raw=tc_read(path);let count=geo_u32(raw+80);let i=0;
    let target=cg_v(x*1000000,y*1000000,z*1000000);
    while i<count {
        let p=raw+84+i*50+12;let j=0;
        while j<3 {
            if !geo_compare(geo_vertex(p+j*12),target) {return 1;}
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}

fn ui_legacy_sketch(before,after) {
    ft_ok(!j_get(after,"cad"),"legacy sketch kept its storage format");
    tc_expect(j_get(after,"solidSteps"),j_get(before,"solidSteps"),"solid steps unchanged");
    let source=j_get(before,"features");let saved=j_get(after,"features");
    let count=cg_j_count(source);ft_eq(cg_j_count(saved),count,"feature count");
    let i=1;
    while i<count {tc_expect(tc_at(saved,i),tc_at(source,i),"dependent feature preserved");i=i+1;}
    return pc_first(saved);
}

fn ui_ids(rows) {
    let ids=j_array();let row=pc_first(rows);
    while row {j_add(ids,0,j_text(j_string(row,"id")));row=load64(row+24);}
    return ids;
}

fn ui_legacy_path(doc,name) {
    let path=tc_write(tc_path(m_cat(name,".pcad")),j_encode(doc));
    ui_copy(path,ui_output(m_cat(name,"-input.pcad")));return path;
}

fn ui_legacy_export(path,name,volume) {
    ui_copy(path,ui_output(m_cat(name,"-edited.pcad")));
    ui_key("Escape");ui_closed();
    ui_open(path,"selects a dimension",0);ui_key("Control_L+e");ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,0,volume,2000);
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));ui_key("Escape");return ui_closed();
}

fn ui_cancel_drag(button,x,y,tx,ty,expected) {
    ui_drag_begin(button,x,y);ui_pointer(tx,ty);ui_sync(130);ui_verify(expected);
    ui_key("Escape");return ui_drag_end(button);
}

fn ui_sketch_entity(sketch,old,fields) {
    let entities=tc_copy(j_get(old,"entities"));tc_update(pc_first(entities),fields);
    tc_expect(j_get(sketch,"entities"),entities,"edited sketch entities");
    return 0;
}

fn ui_select_legacy(name,index) {
    let source=tc_load(ui_legacy(name));tc_set(source,"selectedPath/0",j_number(index));
    return source;
}

fn ui_extent(points,axis) {
    let p=pc_first(points);ft_require(p,"nonempty vertex list");
    let low=tc_num(j_get(p,axis));let high=low;
    while p {
        let v=tc_num(j_get(p,axis));
        if v<low {low=v;}if v>high {high=v;}p=load64(p+24);
    }
    return cg_v(low,high,(low+high)/2);
}

fn ui_primitives(path,count) {
    let rows=tc_select(ui_nodes(path),"type","sketchPrimitive");
    ft_require_eq(cg_j_count(rows),count,"sketch primitive count");
    let list=j_array();let row=pc_first(rows);
    while row {j_add(list,0,tc_copy(j_get(row,"primitive")));row=load64(row+24);}
    return list;
}
fn ui_sketch(nodes) {return pc_find(nodes,"native-sketch-1");}
fn ui_relations(nodes) {return j_get(ui_sketch(nodes),"relations");}
fn ui_body(path) {return tc_row(geo_package(path),"bodies",0);}

fn ui_relation(relation,id,kind,a,b) {
    let want=j_object();
    cg_j_text(want,"id",id);cg_j_text(want,"type",kind);
    cg_j_text(want,"a",a);cg_j_text(want,"b",b);
    return tc_expect(relation,want,kind);
}

fn ui_length(value,mm,tolerance) {
    ft_le(cg_abs(tc_num(value)-mm*1000000),tolerance,m_cat("dimension in mm ",j_signed(mm)));
    return 0;
}

// Volume of a regular polygon extrusion or an affine scaling of one.
// Factor includes half the segment count, the two radii and the depth.
fn ui_sine_volume(factor,segments) {
    let tau=f64_div(f64_from_i64(6283185307179586),f64_from_i64(1000000000000000));
    let sine=f64_sin(f64_div(tau,f64_from_i64(segments)));
    return f64_to_i64_round(f64_mul(f64_from_i64(factor*1000000),sine));
}

fn ui_z_bounds(body,low,high) {
    ft_eq(geo_bound(body,4),low*1000000,"low z");ft_eq(geo_bound(body,5),high*1000000,"high z");return 0;
}

fn ui_cad(name) {return ui_sdk(ft_p_cat3("cad/tests/fixtures/",name,".pcad"));}
fn ui_cad_doc(name,index) {
    let source=tc_load(ui_cad(name));tc_set(source,"selectedPath/0",j_number(index));
    return source;
}
fn ui_item_nodes(doc,index) {return tc_get(tc_row(doc,"items",index),"data/cad/nodes");}
fn ui_center(nodes,id) {return tc_get(pc_find(nodes,id),"primitive/center");}

fn ui_anchor_relation(nodes,id,kind,entity,target) {
    let expected=j_object();let anchor=j_object();
    cg_j_text(expected,"id",id);cg_j_text(expected,"type",kind);
    cg_j_text(anchor,"entityId",entity);cg_j_text(anchor,"point","center");
    j_add(expected,"a",anchor);cg_j_text(expected,"b",target);
    return tc_expect(pc_find(ui_relations(nodes),id),expected,kind);
}

// Coordinates and tolerances in nanometers.
fn ui_near(point,x,y,tolerance) {
    let dx=tc_num(j_get(point,"x"))-x;let dy=tc_num(j_get(point,"y"))-y;
    ft_le(cg_abs(dx),tolerance,"x tolerance");ft_le(cg_abs(dy),tolerance,"y tolerance");
    ft_le(dx*dx+dy*dy,tolerance*tolerance,m_cat("point position ",j_encode(point)));
    return 0;
}

fn ui_unchanged_items(before,after,edited) {
    let n=cg_j_count(j_get(before,"items"));let i=0;
    ft_eq(cg_j_count(j_get(after,"items")),n,"same item count");
    while i<n {
        if i!=edited {tc_expect(tc_row(after,"items",i),tc_row(before,"items",i),"other item preserved");}
        i=i+1;
    }
    return ui_item_nodes(after,edited);
}

fn ui_distance(a,b,expected,tolerance) {
    let x=tc_num(j_get(a,"x"))-tc_num(j_get(b,"x"));
    let y=tc_num(j_get(a,"y"))-tc_num(j_get(b,"y"));
    ft_le(cg_abs(cg_sqrt(x*x+y*y)-expected),tolerance,"point distance in nm");
    return 0;
}

fn ui_same_nodes(before,after,ids) {
    let n=pc_first(tc_json(ids));
    while n {
        let id=j_value(n);let row=pc_find(before,id);
        ft_require(row,id);tc_expect(pc_find(after,id),row,id);
        n=load64(n+24);
    }
    return 0;
}

fn ui_tweak_relation(before,after,id,patch) {
    let rows=tc_copy(ui_relations(before));let row=pc_find(rows,id);
    ft_require(row,id);tc_update(row,patch);
    return tc_expect(ui_relations(after),rows,"only requested relation changed");
}

fn ui_baseline(path) {return geo_export(path,ui_suffix(path,"-before.stl"));}
fn ui_edited(path,name) {return ui_copy(path,ui_output(m_cat(name,"-edited.pcad")));}

fn ui_same_stl(path,name,baseline) {
    let stl=ui_suffix(path,".stl");ft_ok(tc_files_same(stl,baseline),"export unchanged");
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));return 0;
}

fn ui_radians(number) {
    ft_require(j_kind(number)==1 || j_kind(number)==6,"numeric angle");
    return pc_serial_number(number,12,1000000000000,9000000);
}

fn ui_protected(path,source) {
    tc_unchanged(path,source,m_len(source));
    ft_ok(!ft_exists(ui_suffix(path,".stl")),"no read-only export");
    return 0;
}

fn ui_arm() {return tc_set(tc_load(tc_arm),"selectedPath",tc_json("[2]"));}
fn ui_assembly(path) {return tc_data(tc_document(path));}

fn ui_filled(img,x,y) {
    let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
    return g>r+20 && r>50 && g>b+15;
}

// Locate rendered solids so picks track camera scale. Each span holds its
// inclusive left and right edges and its midpoint.
fn ui_spans(img,y,margin,minimum) {
    cg_begin();
    let spans=cg_array();let x=margin;let end=image_width(img)-margin;
    while x<end {
        if ui_filled(img,x,y) {
            let start=x;
            while x<end && ui_filled(img,x,y) {x=x+1;}
            if x-start>=minimum {cg_push(spans,cg_v(start,x-1,(x+start)/2));}
        } else {x=x+1;}
    }
    return spans;
}

fn ui_move(source,dest) {
    ft_require(!ft_exists(dest),m_cat("unused destination ",dest));
    ft_require_eq(syscall(82,source,dest,0,0,0,0),0,m_cat("move ",source));
    return dest;
}

// Await the rendered viewport, excluding the toolbar and optional view cube.
fn ui_await_view(reference,equal,width,name) {
    return ui_await_view_with_timeout(reference,equal,width,name,3000);
}
fn ui_await_view_with_timeout(reference,equal,width,name,timeout_ms) {
    let deadline=ft_proc_now_ms()+timeout_ms;
    while ft_proc_now_ms()<deadline {
        let img=ui_frame(0);
        if tc_region_equal(img,reference,0,76,width,640)==equal {
            if name {tc_image_save(img,ui_output(name));}
            return img;
        }
        image_free(img);tc_wait(50);
    }
    ui_shot("failed-viewport.png");ft_require(0,"viewport did not reach expected state");
    return 0;
}

fn ui_pin(doc,id) {
    let pins=tc_get(doc,"assembly/fixed_instances");
    ft_eq(cg_j_count(pins),1,"only the selected occurrence pinned");ft_ok(j_get(pins,id),id);return pins;
}

fn ui_vertices(path,expected,tolerance) {
    let raw=tc_read(path);let count=geo_u32(raw+80);let row=pc_first(tc_json(expected));
    while row {
        let x=tc_num(tc_at(row,0));let y=tc_num(tc_at(row,1));let z=tc_num(tc_at(row,2));
        let found=0;let i=0;
        while !found && i<count {
            let p=raw+84+i*50+12;let j=0;
            while !found && j<3 {
                let v=geo_vertex(p+j*12);
                let a=load64(v)-x;let b=load64(v+8)-y;let c=load64(v+16)-z;
                found=a*a+b*b+c*c<tolerance*tolerance;
                j=j+1;
            }
            i=i+1;
        }
        ft_ok(found,m_cat("expected vertex ",j_encode(row)));
        row=load64(row+24);
    }
    return 0;
}

fn ui_view_color(img,color) {return tc_count_pixels(img,0,76,image_width(img),image_height(img),color,0);}

fn ui_highlight(name,color,minimum) {
    let img=ui_frame(name);let count=ui_view_color(img,color);
    ft_gt(count,minimum,m_cat("highlight in ",name));image_free(img);return count;
}

fn ui_check_view(reference,name,equal) {
    let other=ui_frame(name);ft_eq(tc_region_equal(reference,other,0,76,960,640),equal,name);
    image_free(other);return 0;
}

// Collect bounds and centroid of a set of colored samples below the toolbar.
// With color zero, use the sketch stroke coverage including antialiasing.
fn ui_ink(img,color) {
    let n=0;let sx=0;let sy=0;let x0=image_width(img);let y0=image_height(img);let x1=0;let y1=0;
    let y=76;
    while y<image_height(img) {
        let x=0;
        while x<image_width(img) {
            let c=tc_pixel(img,x,y);let weight=c==color;
            if !color {weight=ui_stroke_coverage(c);}
            if color==0xffd60a && c==0xbbc04d {weight=1;}
            if weight {
                n=n+weight;sx=sx+x*weight;sy=sy+y*weight;
                if x<x0 {x0=x;}if x>x1 {x1=x;}if y<y0 {y0=y;}if y>y1 {y1=y;}
            }
            x=x+1;
        }
        y=y+1;
    }
    ft_require(n,"expected visible ink");
    let result=m_take(56);
    store64(result,x0);store64(result+8,y0);store64(result+16,x1);store64(result+24,y1);
    store64(result+32,n);store64(result+40,sx*1000/n);store64(result+48,sy*1000/n);
    return result;
}

fn ui_tooltip(name,left,right) {
    let img=ui_frame(name);
    ft_gt(tc_count_pixels(img,left,74,right,100,0x5c868c,0),150,"toolbar tooltip outline");
    image_free(img);return 0;
}

// Sample the actual shaded geometry, avoiding the tree, toolbar and view cube.
// Mode 1 samples a translucent preview, 2 includes the selected occurrence,
// and 3 includes the upper band of the viewport when zoomed.
fn ui_green_points(img,start,step,mode) {
    cg_begin();
    let points=cg_array();let y=196;if mode==1 || mode==3 {y=176;}
    while y<image_height(img)-20 {
        let x=start;
        while x<image_width(img)-140 {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            let keep=g>r+15 && g>85;
            if mode==1 {keep=g>120 && b>100 && g>r+25;}
            if mode==2 && r>180 && g>120 && b<100 {keep=1;}
            if keep {cg_push(points,cg_v(x,y,0));}
            x=x+step;
        }
        y=y+step;
    }
    ft_require(cg_count(points),"found rendered solid");return points;
}

fn ui_green_center(points,lo,hi) {
    let x=0;let y=0;let n=0;let i=0;
    while i<cg_count(points) {
        let p=cg_at(points,i);
        if load64(p)>lo && load64(p)<hi {x=x+load64(p);y=y+load64(p+8);n=n+1;}
        i=i+1;
    }
    ft_require(n,"nonempty part silhouette");return cg_v(x/n,y/n,n);
}
