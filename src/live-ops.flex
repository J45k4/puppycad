// Extended live bridge helpers & operations for `--live` CLI and MCP agents.
// Kept separate from `live-bridge.flex` so transport/UI glue and CAD ops stay modular.

// --- Vector & lookup helpers ---
fn puppy_live_vec3(arr) {
    if !arr || j_kind(arr)!=3 || cg_j_count(arr)!=3 {cg_fail("Expected [x, y, z] array");return 0;}
    let p0=pc_first(arr);let p1=load64(p0+24);let p2=load64(p1+24);
    let x=cg_number(p0);let y=cg_number(p1);let z=cg_number(p2);
    if cg_error {return 0;}
    return cg_v(x,y,z);
}
fn puppy_live_pt2(val) {
    if !val {cg_fail("Expected [x, y] point");return 0;}
    if j_kind(val)==3 && cg_j_count(val)>=2 {
        let p0=pc_first(val);let p1=load64(p0+24);
        let x=cg_number(p0);let y=cg_number(p1);
        if cg_error {return 0;}
        return cg_v(x,y,0);
    }
    if j_kind(val)==4 {
        let x=cg_number(j_get(val,"x"));let y=cg_number(j_get(val,"y"));
        if cg_error {return 0;}
        return cg_v(x,y,0);
    }
    cg_fail("Expected [x, y] array or {x, y} object");
    return 0;
}
fn puppy_live_find_feature(part,wanted) {
    if !part || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(pc_nodes(part));
    while row {
        if pc_model_feature(row) && (m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)) {
            return row;
        }
        row=load64(row+24);
    }
    return 0;
}
fn puppy_live_find_mate(asm,wanted) {
    if !asm || !wanted || !m_len(wanted) {return 0;}
    let mate=pc_first(j_get(j_get(asm,"data"),"mates"));
    while mate {
        if m_eq(j_string(mate,"id"),wanted) || m_eq(j_string(mate,"name"),wanted) {return mate;}
        mate=load64(mate+24);
    }
    return 0;
}
fn puppy_live_plane_id(name) {
    if !name || !m_len(name) {return "plane-top";}
    if m_eq(name,"plane-top") || m_eq(name,"Top") || m_eq(name,"XY") {return "plane-top";}
    if m_eq(name,"plane-front") || m_eq(name,"Front") || m_eq(name,"XZ") {return "plane-front";}
    if m_eq(name,"plane-right") || m_eq(name,"Right") || m_eq(name,"YZ") {return "plane-right";}
    return 0;
}
fn puppy_live_count_cad_items(items) {
    let n=0;let it=pc_first(items);
    while it {
        let t=j_string(it,"type");
        if m_eq(t,"part") || m_eq(t,"assembly") {n=n+1;}
        else if m_eq(j_string(it,"kind"),"folder") {n=n+puppy_live_count_cad_items(j_get(it,"items"));}
        it=load64(it+24);
    }
    return n;
}
fn puppy_live_part_in_use(items,part_id) {
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"type"),"assembly") {
            let inst=pc_first(j_get(j_get(it,"data"),"instances"));
            while inst {
                if m_eq(j_string(inst,"partId"),part_id) {return 1;}
                inst=load64(inst+24);
            }
        }else if m_eq(j_string(it,"kind"),"folder") {
            if puppy_live_part_in_use(j_get(it,"items"),part_id) {return 1;}
        }
        it=load64(it+24);
    }
    return 0;
}
fn puppy_live_unlink_item(items,id) {
    if !items || j_kind(items)!=3 {return 0;}
    let link=items+16;
    while load64(link) {
        let row=load64(link);
        if m_eq(j_string(row,"id"),id) {store64(link,load64(row+24));return 1;}
        if m_eq(j_string(row,"kind"),"folder") {
            if puppy_live_unlink_item(j_get(row,"items"),id) {return 1;}
        }
        link=row+24;
    }
    return 0;
}
fn puppy_live_first_cad_item(items) {
    let it=pc_first(items);
    while it {
        let t=j_string(it,"type");
        if m_eq(t,"part") || m_eq(t,"assembly") {return it;}
        if m_eq(j_string(it,"kind"),"folder") {
            let sub=puppy_live_first_cad_item(j_get(it,"items"));
            if sub {return sub;}
        }
        it=load64(it+24);
    }
    return 0;
}

// --- Edge, face & document summary introspection ---
fn puppy_live_part_edges_list(part) {
    let list=cg_array();
    if !part || !m_eq(j_string(part,"type"),"part") {return list;}
    let bodies=pc_part_bodies(part);
    if cg_error {cg_error=0;return list;}
    let bi=0;
    while bi<cg_count(bodies) {
        let shape=load64(cg_at(bodies,bi)+24);
        let edges=pc_body_edges(shape);
        let ei=0;
        while ei<cg_count(edges) {
            let e=cg_at(edges,ei);
            if load64(e+48) {cg_push(list,e);}
            ei=ei+1;
        }
        bi=bi+1;
    }
    return list;
}
fn puppy_live_edge_ref_json(e) {
    let n0=load64(e+16);let n1=load64(e+24);
    let ref=j_object();
    j_add(ref,"a",pcd_json_vector(load64(e)));
    j_add(ref,"b",pcd_json_vector(load64(e+8)));
    let pair=j_array();j_add(ref,"normals",pair);
    j_add(pair,0,pcd_json_vector(cg_v(load64(n0)/1000,load64(n0+8)/1000,load64(n0+16)/1000)));
    j_add(pair,0,pcd_json_vector(cg_v(load64(n1)/1000,load64(n1+8)/1000,load64(n1+16)/1000)));
    return ref;
}
fn puppy_live_part_edges_json(part) {
    let out=j_array();
    let list=puppy_live_part_edges_list(part);
    let i=0;
    while i<cg_count(list) {
        let e=cg_at(list,i);
        let row=puppy_live_edge_ref_json(e);
        cg_j_int(row,"index",i);
        let len_um=cg_sqrt(cg_distance2(load64(e),load64(e+8))/1000000);
        j_add(row,"lengthMm",cg_json_number(len_um*1000));
        j_add(out,0,row);
        i=i+1;
    }
    return out;
}
fn puppy_live_part_faces_json(part) {
    let out=j_array();
    if !part || !m_eq(j_string(part,"type"),"part") {return out;}
    let sources=cg_array();
    pc_evaluate_part(part,sources);
    if cg_error {cg_error=0;return out;}
    let si=0;
    while si<cg_count(sources) {
        let src=cg_at(sources,si);
        let sid=load64(src);
        let count=pc_source_face_count(src);
        let fi=1;
        while fi<=count {
            let frame=pc_source_frame(src,fi);
            if frame {
                let fid=m_cat(sid,m_cat("-solid-face-",m_int(fi)));
                let row=j_object();
                cg_j_text(row,"sourceId",sid);
                cg_j_text(row,"faceId",fid);
                j_add(row,"origin",pcd_json_vector(load64(frame)));
                let norm=load64(frame+24);
                j_add(row,"normal",pcd_json_vector(cg_v(load64(norm)/1000,load64(norm+8)/1000,load64(norm+16)/1000)));
                j_add(out,0,row);
            }else {cg_error=0;}
            fi=fi+1;
        }
        si=si+1;
    }
    return out;
}

fn puppy_live_summary_items(items,out) {
    let it=pc_first(items);
    while it {
        let t=j_string(it,"type");
        if m_eq(t,"part") {
            let row=j_object();
            cg_j_text(row,"id",j_string(it,"id"));
            cg_j_text(row,"type","part");
            cg_j_text(row,"name",j_string(it,"name"));
            if m_len(j_string(it,"material")) {cg_j_text(row,"material",j_string(it,"material"));}
            if m_len(j_string(it,"color")) {cg_j_text(row,"color",j_string(it,"color"));}
            let sketches=j_array();let features=j_array();
            let node=pc_first(pc_nodes(it));
            while node {
                let nt=j_string(node,"type");
                if m_eq(nt,"sketch") {
                    let s=j_object();cg_j_text(s,"id",j_string(node,"id"));
                    cg_j_text(s,"name",j_string(node,"name"));cg_j_text(s,"targetId",j_string(node,"targetId"));
                    j_add(sketches,0,s);
                }else if pc_model_feature(node) {
                    let f=j_object();cg_j_text(f,"id",j_string(node,"id"));
                    cg_j_text(f,"type",nt);cg_j_text(f,"name",j_string(node,"name"));
                    if j_value(j_get(node,"suppressed")) {j_add(f,"suppressed",j_new(5,1));}
                    j_add(features,0,f);
                }
                node=load64(node+24);
            }
            j_add(row,"sketches",sketches);
            j_add(row,"features",features);
            j_add(out,0,row);
        }else if m_eq(t,"assembly") {
            let row=j_object();
            cg_j_text(row,"id",j_string(it,"id"));
            cg_j_text(row,"type","assembly");
            cg_j_text(row,"name",j_string(it,"name"));
            let data=j_get(it,"data");
            let insts=j_array();let inst=pc_first(j_get(data,"instances"));
            while inst {
                let io=j_object();cg_j_text(io,"id",j_string(inst,"id"));
                cg_j_text(io,"name",j_string(inst,"name"));cg_j_text(io,"partId",j_string(inst,"partId"));
                j_add(insts,0,io);inst=load64(inst+24);
            }
            let mates=j_array();let m=pc_first(j_get(data,"mates"));
            while m {
                let mo=j_object();cg_j_text(mo,"id",j_string(m,"id"));
                cg_j_text(mo,"type",j_string(m,"type"));
                if m_len(j_string(m,"name")) {cg_j_text(mo,"name",j_string(m,"name"));}
                j_add(mates,0,mo);m=load64(m+24);
            }
            j_add(row,"instances",insts);
            j_add(row,"mates",mates);
            let anims=j_array();let an=pc_first(j_get(data,"animations"));
            while an {
                let ao=j_object();
                cg_j_text(ao,"id",j_string(an,"id"));cg_j_text(ao,"name",j_string(an,"name"));
                cg_j_int(ao,"durationMs",puppy_motion_num_ms(an,"durationMs"));
                cg_j_int(ao,"fps",puppy_motion_num_ms(an,"fps"));
                cg_j_int(ao,"trackCount",cg_j_count(j_get(an,"tracks")));
                j_add(anims,0,ao);an=load64(an+24);
            }
            j_add(row,"animations",anims);
            j_add(out,0,row);
        }else if m_eq(j_string(it,"kind"),"folder") {
            let row=j_object();
            cg_j_text(row,"id",j_string(it,"id"));
            cg_j_text(row,"kind","folder");
            cg_j_text(row,"name",j_string(it,"name"));
            let sub=j_array();
            puppy_live_summary_items(j_get(it,"items"),sub);
            j_add(row,"items",sub);
            j_add(out,0,row);
        }
        it=load64(it+24);
    }
    return out;
}

// --- Camera & Measurement ---
fn puppy_live_apply_camera(obj) {
    if !obj {return 1;}
    let preset=j_string(obj,"preset");
    if !m_len(preset) {preset=j_string(obj,"view");}
    if m_len(preset) && !m_eq(preset,"current") {
        if !puppy_live_apply_view_preset(preset) {cg_fail("Unknown view preset");return 0;}
        puppy_live_dirty=1;
    }
    let jy=j_get(obj,"yaw");let jp=j_get(obj,"pitch");let jr=j_get(obj,"roll");
    if jy || jp || jr {
        let yaw=42000;let pitch=26000;let roll=0;
        if jy {yaw=cg_number(jy)/1000;}
        if jp {pitch=cg_number(jp)/1000;}
        if jr {roll=cg_number(jr)/1000;}
        if cg_error {return 0;}
        puppy_camera_set_angles(yaw,pitch,roll);
        puppy_live_dirty=1;
    }
    let jz=j_get(obj,"zoom");
    if jz {
        let z=cg_number(jz)/1000000;
        if cg_error {return 0;}
        render_orbit_set_zoom(puppy_orbit,puppy_limit(z,12,2000));
        puppy_live_dirty=1;
    }
    let jpan=j_get(obj,"pan");
    if jpan {
        let pv=puppy_live_vec3(jpan);
        if !pv {return 0;}
        m_copy(puppy_pan,pv,24);
        puppy_live_dirty=1;
    }
    let jorth=j_get(obj,"orthographic");
    if jorth {
        render_orbit_set_ortho(puppy_orbit,j_value(jorth)!=0);
        puppy_live_dirty=1;
    }
    if j_value(j_get(obj,"fit")) {
        puppy_fit();
        puppy_live_dirty=1;
    }
    return 1;
}

fn puppy_live_find_catalog_box(catalog,wanted) {
    if !wanted || !m_len(wanted) {return 0;}
    let entry=pc_first(catalog);
    while entry {
        if m_eq(j_string(entry,"id"),wanted) || m_eq(j_string(entry,"name"),wanted) {
            let eb=j_get(entry,"bounds");
            if eb {
                let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
                if p0 && p1 {
                    let lo=cg_vector(p0,0);let hi=cg_vector(p1,0);
                    let rec=m_take(24);
                    store64(rec,entry);store64(rec+8,lo);store64(rec+16,hi);
                    return rec;
                }
            }
        }
        entry=load64(entry+24);
    }
    return 0;
}
fn puppy_live_measure_doc(project,req) {
    let want_anim=j_string(req,"animation");
    if m_len(want_anim) {
        let item=cad_project_item(project);
        if !item || !m_eq(j_string(item,"type"),"assembly") {return puppy_live_err("Active item is not an assembly");}
        let clip=puppy_motion_find_clip(j_get(item,"data"),want_anim);
        if !clip {return puppy_live_err("Animation not found");}
        let samples=16;if j_get(req,"samples") {samples=j_integer(req,"samples");}
        let res=puppy_motion_sweep_clip(project,clip,samples,puppy_motion_limits_on);
        if !j_get(res,"ok") {j_add(res,"ok",j_new(5,1));}
        return res;
    }
    // File and server queries have no uploaded viewport catalog.
    let catalog=0;let mesh=0;
    if puppy_catalog && !puppy_empty {catalog=j_parse(puppy_catalog+24);}
    else {
        mesh=cad_project_mesh(project);catalog=j_get(mesh,"parts");
        if !catalog {return puppy_live_err("Cannot evaluate geometry for measurement");}
    }
    let out=puppy_live_ok();
    let wa=j_string(req,"a");let wb=j_string(req,"b");
    if m_len(wa) && m_len(wb) {
        let ba=puppy_live_find_catalog_box(catalog,wa);if !ba {return puppy_live_err("Object 'a' not found");}
        let bb=puppy_live_find_catalog_box(catalog,wb);if !bb {return puppy_live_err("Object 'b' not found");}
        let alo=load64(ba+8);let ahi=load64(ba+16);
        let blo=load64(bb+8);let bhi=load64(bb+16);
        let gap=m_take(24);let sep=m_take(24);let k=0;
        while k<24 {
            let g1=load64(alo+k)-load64(bhi+k);
            let g2=load64(blo+k)-load64(ahi+k);
            let g=g1;if g2>g {g=g2;}
            store64(gap+k,g);
            if g>0 {store64(sep+k,g);}else {store64(sep+k,0);}
            k=k+8;
        }
        let gx=load64(gap);let gy=load64(gap+8);let gz=load64(gap+16);
        let overlapping=(gx<0 && gy<0 && gz<0);
        let sx=load64(sep)/1000;let sy=load64(sep+8)/1000;let sz=load64(sep+16)/1000;
        let min_gap_nm=cg_sqrt(sx*sx+sy*sy+sz*sz)*1000;
        let ca_x=(load64(alo)+load64(ahi))/2;let ca_y=(load64(alo+8)+load64(ahi+8))/2;let ca_z=(load64(alo+16)+load64(ahi+16))/2;
        let cb_x=(load64(blo)+load64(bhi))/2;let cb_y=(load64(blo+8)+load64(bhi+8))/2;let cb_z=(load64(blo+16)+load64(bhi+16))/2;
        let dx=(ca_x-cb_x)/1000;let dy=(ca_y-cb_y)/1000;let dz=(ca_z-cb_z)/1000;
        let cdist_nm=cg_sqrt(dx*dx+dy*dy+dz*dz)*1000;
        cg_j_text(out,"a",j_string(load64(ba),"id"));
        cg_j_text(out,"b",j_string(load64(bb),"id"));
        j_add(out,"overlapping",j_new(5,overlapping));
        j_add(out,"axisGapMm",puppy_live_mm_vec(gx,gy,gz));
        j_add(out,"minGapMm",cg_json_number(min_gap_nm));
        j_add(out,"centerDistanceMm",cg_json_number(cdist_nm));
        if j_value(j_get(req,"clearance")) {
            if !mesh {mesh=cad_project_mesh(project);}
            let bodies=puppy_mrc_build_bodies(project,mesh);
            if bodies {
                let b_a=puppy_mrc_find_body(bodies,j_string(load64(ba),"id"));
                let b_b=puppy_mrc_find_body(bodies,j_string(load64(bb),"id"));
                if b_a && b_b {
                    let distance=puppy_geo_gap(b_a,b_b,1000000000000);
                    j_add(out,"minClearanceMm",cg_json_number(distance));
                    let overlap=puppy_geo_overlap(b_a,b_b,PATH_TOL);
                    j_add(out,"meshOverlapping",j_new(5,overlap));
                    if overlap {
                        let threads=puppy_thread_measure(project,bodies);
                        if threads {puppy_thread_measure_pair(out,threads,puppy_geo_index(bodies,load64(b_a)),puppy_geo_index(bodies,load64(b_b)));}
                    }
                }
                puppy_mrc_free_bodies(bodies);
            }
            if !j_get(out,"minClearanceMm") {return puppy_live_err("Cannot evaluate both solids for clearance");}
        }
        return out;
    }
    if m_len(wa) {
        let ba=puppy_live_find_catalog_box(catalog,wa);if !ba {return puppy_live_err("Object 'a' not found");}
        let entry=load64(ba);let lo=load64(ba+8);let hi=load64(ba+16);
        let obj=j_object();
        cg_j_text(obj,"id",j_string(entry,"id"));cg_j_text(obj,"name",j_string(entry,"name"));
        cg_j_text(obj,"color",puppy_resolve_part_color_str(project,entry));
        cg_j_text(obj,"material",puppy_mat_key(puppy_resolve_part_mat_id(project,entry)));
        j_add(obj,"minMm",puppy_live_mm_vec(load64(lo),load64(lo+8),load64(lo+16)));
        j_add(obj,"maxMm",puppy_live_mm_vec(load64(hi),load64(hi+8),load64(hi+16)));
        j_add(obj,"sizeMm",puppy_live_mm_vec(load64(hi)-load64(lo),load64(hi+8)-load64(lo+8),load64(hi+16)-load64(lo+16)));
        j_add(obj,"centerMm",puppy_live_mm_vec((load64(lo)+load64(hi))/2,(load64(lo+8)+load64(hi+8))/2,(load64(lo+16)+load64(hi+16))/2));
        j_add(out,"object",obj);
        return out;
    }
    let boxes=cg_array();
    if catalog {
        let entry=pc_first(catalog);
        while entry {
            let eb=j_get(entry,"bounds");
            if eb {
                let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
                if p0 && p1 {
                    let rec=m_take(24);
                    store64(rec,entry);store64(rec+8,cg_vector(p0,0));store64(rec+16,cg_vector(p1,0));
                    cg_push(boxes,rec);
                }
            }
            entry=load64(entry+24);
        }
    }
    let use_mesh=j_value(j_get(req,"mesh"))!=0;
    let overlaps=j_array();let total=0;let n=cg_count(boxes);
    if use_mesh {
        if !mesh {mesh=cad_project_mesh(project);}
        let bodies=puppy_mrc_build_bodies(project,mesh);
        let contacts=0;let examples=cg_array();
        if bodies {
            let threads=puppy_thread_measure(project,bodies);
            let bn=cg_count(bodies);let bi=0;
            while bi<bn {
                let ba=cg_at(bodies,bi);
                if load64(ba+56) {
                    let bj=bi+1;
                    while bj<bn {
                        let bb=cg_at(bodies,bj);
                        if load64(bb+56) && puppy_col_mesh_pair_overlap(
                            load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                            load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                            50000) {
                            total=total+1;
                            let contact=threads && puppy_thread_pair(threads,bi,bj);
                            if contact {contacts=contacts+1;}
                            if total<=64 || (!contact && total-contacts<=64) {
                                let row=j_object();
                                cg_j_text(row,"a",load64(ba));
                                cg_j_text(row,"b",load64(bb));
                                if contact {
                                    puppy_thread_measure_pair(row,threads,bi,bj);
                                    cg_push(examples,row);
                                }else {j_add(overlaps,0,row);}
                            }
                        }
                        bj=bj+1;
                    }
                }
                bi=bi+1;
            }
            puppy_mrc_free_bodies(bodies);
        }
        // Keep the 64-row cap without burying a defect behind good threads.
        let ex=0;
        while ex<cg_count(examples) && total-contacts+ex<64 {
            j_add(overlaps,0,cg_at(examples,ex));ex=ex+1;
        }
        cg_j_int(out,"objectCount",n);
        cg_j_int(out,"overlapCount",total);
        cg_j_int(out,"threadContactCount",contacts);
        cg_j_int(out,"otherOverlapCount",total-contacts);
        j_add(out,"overlaps",overlaps);
        j_add(out,"mesh",j_new(5,1));
        return out;
    }
    let i=0;
    while i<n {
        let a=cg_at(boxes,i);let alo=load64(a+8);let ahi=load64(a+16);
        let j=i+1;
        while j<n {
            let b=cg_at(boxes,j);let blo=load64(b+8);let bhi=load64(b+16);
            let ox=load64(ahi);if load64(bhi)<ox {ox=load64(bhi);}
            let lx=load64(alo);if load64(blo)>lx {lx=load64(blo);}
            let oy=load64(ahi+8);if load64(bhi+8)<oy {oy=load64(bhi+8);}
            let ly=load64(alo+8);if load64(blo+8)>ly {ly=load64(blo+8);}
            let oz=load64(ahi+16);if load64(bhi+16)<oz {oz=load64(bhi+16);}
            let lz=load64(alo+16);if load64(blo+16)>lz {lz=load64(blo+16);}
            if ox>lx && oy>ly && oz>lz {
                total=total+1;
                if total<=64 {
                    let row=j_object();
                    cg_j_text(row,"a",j_string(load64(a),"id"));
                    cg_j_text(row,"b",j_string(load64(b),"id"));
                    j_add(row,"overlapMm",puppy_live_mm_vec(ox-lx,oy-ly,oz-lz));
                    j_add(overlaps,0,row);
                }
            }
            j=j+1;
        }
        i=i+1;
    }
    cg_j_int(out,"objectCount",n);
    cg_j_int(out,"overlapCount",total);
    j_add(out,"overlaps",overlaps);
    return out;
}

// --- Sketch entity authoring ops ---
fn puppy_live_exec_sketch_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    let part=cad_project_part(doc);
    if !part {cg_fail("Active item is not a part");return 0;}
    if m_eq(kind,"add_sketch") {
        let fobj=j_get(op,"face");
        let next=0;
        if fobj && j_kind(fobj)==4 {
            let sid=j_string(fobj,"sourceId");let fid=j_string(fobj,"faceId");
            if !m_len(sid) || !m_len(fid) {cg_fail("Sketch face needs sourceId and faceId");return 0;}
            let face=j_object();cg_j_text(face,"sourceId",sid);cg_j_text(face,"faceId",fid);
            next=cad_project_add_face_sketch(doc,face);
        }else {
            let plane=j_string(op,"plane");
            let pcode="XY";
            if m_eq(plane,"Front") || m_eq(plane,"XZ") {pcode="XZ";}
            else if m_eq(plane,"Right") || m_eq(plane,"YZ") {pcode="YZ";}
            next=cad_project_add_plane_sketch(doc,pcode);
        }
        if !next {return 0;}
        let sk=puppy_live_find_sketch(cad_project_part(next),"");
        if sk {
            let nm=j_string(op,"name");
            if m_len(nm) {cg_j_text(sk,"name",nm);}
            store64(flags_out+48,j_string(sk,"id"));
        }
        store64(flags_out,1);return next;
    }
    let sk=puppy_live_find_sketch(part,j_string(op,"sketch"));
    if !sk {cg_fail("Sketch not found");return 0;}
    let sk_id=j_string(sk,"id");
    let nodes=pc_nodes(part);

    if m_eq(kind,"add_rectangle") || m_eq(kind,"add_line") || m_eq(kind,"add_circle") {
        let p0=0;let p1=0;let pk="rectangle";
        if m_eq(kind,"add_circle") {
            pk="circle";
            let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
            let r=cg_number(j_get(op,"radius"));
            if cg_error || r<=0 {cg_fail("Circle radius must be positive");return 0;}
            p0=cg_v(cx,cy,0);p1=cg_v(cx+r,cy,0);
        }else {
            if m_eq(kind,"add_line") {pk="line";}
            if j_get(op,"width") && j_get(op,"height") && m_eq(kind,"add_rectangle") {
                let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
                let hw=cg_number(j_get(op,"width"))/2;let hh=cg_number(j_get(op,"height"))/2;
                if cg_error {return 0;}
                p0=cg_v(cx-hw,cy-hh,0);p1=cg_v(cx+hw,cy+hh,0);
            }else {
                p0=cg_v(cg_number(j_get(op,"x0")),cg_number(j_get(op,"y0")),0);
                p1=cg_v(cg_number(j_get(op,"x1")),cg_number(j_get(op,"y1")),0);
                if cg_error {return 0;}
            }
        }
        let ent=cad_project_add_primitive(doc,sk_id,pk,p0,p1);
        if !ent {return 0;}
        if m_eq(kind,"add_circle") && j_get(op,"segments") {
            let segs=j_integer(op,"segments");
            if segs<3 || segs>128 {cg_fail("Circle segments must be 3 to 128");return 0;}
            cg_j_int(j_get(ent,"primitive"),"segments",segs);
        }
        store64(flags_out+48,j_string(ent,"id"));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_point") {
        let p=0;
        if j_get(op,"point") {p=puppy_live_pt2(j_get(op,"point"));}
        else {p=cg_v(cg_number(j_get(op,"x")),cg_number(j_get(op,"y")),0);}
        if cg_error || !p {return 0;}
        let pk="point";
        if j_value(j_get(op,"construction")) {pk="constructionPoint";}
        let ent=cad_project_add_primitive(doc,sk_id,pk,p,0);
        if !ent {return 0;}
        store64(flags_out+48,j_string(ent,"id"));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_polygon") {
        let pts_arr=j_get(op,"points");
        if !pts_arr || j_kind(pts_arr)!=3 || cg_j_count(pts_arr)<3 {cg_fail("Polygon needs at least 3 points");return 0;}
        let count=cg_j_count(pts_arr);
        let pts=cg_array();let row=pc_first(pts_arr);
        while row {
            let p=puppy_live_pt2(row);if !p {return 0;}
            cg_push(pts,p);row=load64(row+24);
        }
        let i=0;
        while i<count {
            let a=cg_at(pts,i);let b=cg_at(pts,(i+1)%count);
            if !cad_project_add_primitive(doc,sk_id,"line",a,b) {return 0;}
            i=i+1;
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_arc") {
        let p0=puppy_live_pt2(j_get(op,"p0"));let th=puppy_live_pt2(j_get(op,"through"));let p1=puppy_live_pt2(j_get(op,"p1"));
        if !p0 || !th || !p1 {return 0;}
        let pts=cg_array();cg_push(pts,p0);cg_push(pts,th);cg_push(pts,p1);
        let ent=cad_project_add_curve(doc,sk_id,"arc",pts);
        if !ent {return 0;}
        store64(flags_out+48,j_string(ent,"id"));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_spline") {
        let pts_arr=j_get(op,"points");
        if !pts_arr || j_kind(pts_arr)!=3 || cg_j_count(pts_arr)<2 {cg_fail("Spline needs at least 2 points");return 0;}
        let pts=cg_array();let row=pc_first(pts_arr);
        while row {
            let p=puppy_live_pt2(row);if !p {return 0;}
            cg_push(pts,p);row=load64(row+24);
        }
        let mode=j_string(op,"mode");if !m_len(mode) {mode="fit";}
        let ent=cad_project_add_curve(doc,sk_id,mode,pts);
        if !ent {return 0;}
        store64(flags_out+48,j_string(ent,"id"));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_ellipse") || m_eq(kind,"add_slot") || m_eq(kind,"add_regular_polygon") {
        let id=m_cat("native-entity-",m_int(pc_free_index(nodes,"native-entity-")));
        let entity=j_object();cg_j_text(entity,"id",id);cg_j_text(entity,"sketchId",sk_id);
        cg_j_text(entity,"type","sketchPrimitive");let shape=j_object();j_add(entity,"primitive",shape);
        cg_j_text(shape,"id",id);
        if m_eq(kind,"add_ellipse") {
            let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
            let w=cg_number(j_get(op,"width"));let h=cg_number(j_get(op,"height"));
            let rot=0;if j_get(op,"rotation") {rot=cg_number(j_get(op,"rotation"));}
            if cg_error || w<=0 || h<=0 {cg_fail("Ellipse width and height must be positive");return 0;}
            let segs=48;if j_get(op,"segments") {segs=j_integer(op,"segments");}
            if segs<3 || segs>128 {cg_fail("Ellipse segments must be 3 to 128");return 0;}
            cg_j_text(shape,"type","ellipse");cg_j_int(shape,"segments",segs);
            j_add(shape,"center",pc_json_point(cg_v(cx,cy,0)));
            j_add(shape,"width",cg_json_number(w));j_add(shape,"height",cg_json_number(h));
            j_add(shape,"rotation",cg_json_number(rot));
        }else if m_eq(kind,"add_slot") {
            let x0=cg_number(j_get(op,"x0"));let y0=cg_number(j_get(op,"y0"));
            let x1=cg_number(j_get(op,"x1"));let y1=cg_number(j_get(op,"y1"));
            let w=cg_number(j_get(op,"width"));
            if cg_error || w<=0 {cg_fail("Slot width must be positive");return 0;}
            let segs=16;if j_get(op,"segments") {segs=j_integer(op,"segments");}
            if segs<4 || segs>64 {cg_fail("Slot segments must be 4 to 64");return 0;}
            cg_j_text(shape,"type","capsule");cg_j_int(shape,"arcSegments",segs);
            j_add(shape,"from",pc_json_point(cg_v(x0,y0,0)));
            j_add(shape,"to",pc_json_point(cg_v(x1,y1,0)));
            j_add(shape,"width",cg_json_number(w));
        }else {
            let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
            let r=cg_number(j_get(op,"radius"));
            let rot=0;if j_get(op,"rotation") {rot=cg_number(j_get(op,"rotation"));}
            let sides=j_integer(op,"sides");if !sides {sides=6;}
            if cg_error || r<=0 || sides<3 || sides>64 {cg_fail("Polygon needs positive radius and 3 to 64 sides");return 0;}
            cg_j_text(shape,"type","polygon");cg_j_int(shape,"sides",sides);
            j_add(shape,"center",pc_json_point(cg_v(cx,cy,0)));
            j_add(shape,"radius",cg_json_number(r));
            j_add(shape,"rotation",cg_json_number(rot));
        }
        if !pc_primitive_loop(entity) || cg_error {return 0;}
        if !pc_append_sketch_entity(doc,nodes,entity) {return 0;}
        store64(flags_out+48,id);
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"toggle_construction") {
        let arr=j_get(op,"ids");
        if !arr || j_kind(arr)!=3 || !pc_first(arr) {cg_fail("toggle_construction needs non-empty 'ids' array");return 0;}
        let next=cad_project_toggle_construction(doc,sk_id,arr);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    return 0;
}

// --- 3D feature & history ops ---
fn puppy_live_exec_feature_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    let part=cad_project_part(doc);
    if !part {cg_fail("Active item is not a part");return 0;}

    if m_eq(kind,"solid_tool") {
        let config=j_parse(j_encode(op));
        let target=puppy_live_find_feature(part,j_string(op,"targetId"));
        let tool=puppy_live_find_feature(part,j_string(op,"toolId"));
        if target {cg_j_text(config,"targetId",j_string(target,"id"));}
        if tool {cg_j_text(config,"toolId",j_string(tool,"id"));}
        let next=cad_project_add_solid_tool(doc,config);
        if !next {return 0;}
        let row=pc_first(pc_nodes(cad_project_part(next)));
        while row && load64(row+24) {row=load64(row+24);}
        store64(flags_out+48,j_string(row,"id"));store64(flags_out,1);return next;
    }
    if m_eq(kind,"extrude") {
        let sk=puppy_live_find_sketch(part,j_string(op,"sketch"));
        if !sk {cg_fail("Sketch not found");return 0;}
        let prof=j_integer(op,"profile");if prof<=0 {prof=1;}
        let oper=j_string(op,"operation");if !m_len(oper) {oper="newBody";}
        let end=j_string(op,"endCondition");if !m_len(end) {end="blind";}
        let flip=j_value(j_get(op,"flip"))!=0;
        let depth=10000000;
        if j_get(op,"depth") {depth=cg_number(j_get(op,"depth"));}
        else if !m_eq(end,"through-all") && !m_eq(end,"up-to-body") {cg_fail("Extrude depth must be positive");return 0;}
        if cg_error || depth<=0 {cg_fail("Extrude depth must be positive");return 0;}
        let tid=j_string(op,"targetId");
        if !m_len(tid) {tid=j_string(op,"target");}
        if m_len(tid) {
            let tf=puppy_live_find_feature(part,tid);
            if tf {tid=j_string(tf,"id");}
        }
        let offset=0;
        if j_get(op,"startOffset") {offset=cg_number(j_get(op,"startOffset"));if cg_error {return 0;}}
        let next=cad_project_add_extrusion_at(doc,j_string(sk,"id"),prof,depth,oper,end,flip,tid,offset);
        if !next {return 0;}
        let row=pc_first(pc_nodes(cad_project_part(next)));let last=0;
        while row {if m_eq(j_string(row,"type"),"extrude") {last=row;}row=load64(row+24);}
        if last {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(last,"name",nm);}
            store64(flags_out+48,j_string(last,"id"));
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"revolve") {
        let sk=puppy_live_find_sketch(part,j_string(op,"sketch"));
        if !sk {cg_fail("Sketch not found");return 0;}
        let prof=j_integer(op,"profile");if prof<=0 {prof=1;}
        let axis=j_get(op,"axis");
        if !axis || j_kind(axis)!=3 || cg_j_count(axis)!=2 {cg_fail("Revolve needs 'axis': [[x0,y0],[x1,y1]]");return 0;}
        let p0=puppy_live_pt2(pc_first(axis));let p1=puppy_live_pt2(load64(pc_first(axis)+24));
        if !p0 || !p1 {return 0;}
        let angle=360000000;if j_get(op,"angle") {angle=cg_number(j_get(op,"angle"));}
        if cg_error {return 0;}
        let oper=j_string(op,"operation");if !m_len(oper) {oper="newBody";}
        let next=cad_project_add_revolve(doc,j_string(sk,"id"),prof,p0,p1,angle,oper);
        if !next {return 0;}
        let row=pc_first(pc_nodes(cad_project_part(next)));let last=0;
        while row {if m_eq(j_string(row,"type"),"revolve") {last=row;}row=load64(row+24);}
        if last {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(last,"name",nm);}
            store64(flags_out+48,j_string(last,"id"));
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"loft") {
        let sk1=puppy_live_find_sketch(part,j_string(op,"firstSketch"));
        let sk2=puppy_live_find_sketch(part,j_string(op,"secondSketch"));
        if !sk1 || !sk2 {cg_fail("Loft requires existing firstSketch and secondSketch");return 0;}
        let p1=j_integer(op,"firstProfile");if p1<=0 {p1=1;}
        let p2=j_integer(op,"secondProfile");if p2<=0 {p2=1;}
        let oper=j_string(op,"operation");if !m_len(oper) {oper="newBody";}
        let next=cad_project_add_loft(doc,j_string(sk1,"id"),p1,j_string(sk2,"id"),p2,oper);
        if !next {return 0;}
        let row=pc_first(pc_nodes(cad_project_part(next)));let last=0;
        while row {if m_eq(j_string(row,"type"),"loft") {last=row;}row=load64(row+24);}
        if last {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(last,"name",nm);}
            store64(flags_out+48,j_string(last,"id"));
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"fillet") || m_eq(kind,"chamfer") || m_eq(kind,"edge_finish") {
        let fk=j_string(op,"kind");
        if !m_len(fk) {if m_eq(kind,"edge_finish") {fk="chamfer";}else {fk=kind;}}
        let size=cg_number(j_get(op,"size"));
        if cg_error || size<=0 {cg_fail("Edge finish size must be positive");return 0;}
        let refs=j_get(op,"edges");
        if !refs || j_kind(refs)!=3 || !pc_first(refs) {
            let idxs=j_get(op,"edgeIndices");
            if !idxs || j_kind(idxs)!=3 || !pc_first(idxs) {
                cg_fail("Provide 'edges' references or 'edgeIndices' array");return 0;
            }
            let elist=puppy_live_part_edges_list(part);
            refs=j_array();
            let it=pc_first(idxs);
            while it {
                let ei=j_value(it);
                if j_kind(it)!=1 || ei<0 || ei>=cg_count(elist) {
                    cg_fail("Edge index out of range");return 0;
                }
                j_add(refs,0,puppy_live_edge_ref_json(cg_at(elist,ei)));
                it=load64(it+24);
            }
        }
        let next=cad_project_add_edge_finish(doc,fk,size,refs);
        if !next {return 0;}
        let row=pc_first(pc_nodes(cad_project_part(next)));let last=0;
        while row {if m_eq(j_string(row,"type"),"edgeFinish") {last=row;}row=load64(row+24);}
        if last {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(last,"name",nm);}
            store64(flags_out+48,j_string(last,"id"));
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"set_dimension") {
        let want=j_string(op,"feature");
        let node=0;let row=pc_first(pc_nodes(part));
        while row && !node {
            if (!m_len(want) && puppy_driving_feature(row))
                || (m_len(want) && (m_eq(j_string(row,"id"),want) || m_eq(j_string(row,"name"),want))) {
                node=row;
            }
            row=load64(row+24);
        }
        if !node {cg_fail("Feature not found");return 0;}
        let val=j_get(op,"value");if !val {cg_fail("Missing 'value'");return 0;}
        let ftype=j_string(node,"type");
        if m_eq(ftype,"extrude") {
            if !cad_project_set_depth(doc,j_string(node,"id"),val) {return 0;}
        }else if m_eq(ftype,"edgeFinish") {
            if !cad_project_set_edge_size(doc,j_string(node,"id"),val) {return 0;}
        }else {
            let field=j_string(op,"field");if !m_len(field) {field="depth";}
            cg_j_set(node,field,val);
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"suppress_feature") {
        let node=puppy_live_find_feature(part,j_string(op,"feature"));
        if !node {cg_fail("Feature not found");return 0;}
        let next=cad_project_suppress_feature(doc,j_string(node,"id"),j_value(j_get(op,"suppressed"))!=0);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"delete_feature") {
        let node=puppy_live_find_feature(part,j_string(op,"feature"));
        if !node {cg_fail("Feature not found");return 0;}
        let next=cad_project_delete_feature(doc,j_string(node,"id"));
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"rollback") {
        let jcnt=j_get(op,"count");
        let next=0;
        if !jcnt || j_kind(jcnt)==0 {
            next=j_parse(j_encode(doc));
            let tree=puppy_part_tree(cad_project_part(next));
            if tree {pc_remove_field(tree,"rollbackIndex");}
        }else {
            next=cad_project_roll_to(doc,j_value(jcnt));
            if !next {return 0;}
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"set_plane_visibility") {
        let pid=puppy_live_plane_id(j_string(op,"plane"));
        if !pid {cg_fail("Unknown reference plane");return 0;}
        let tree=puppy_part_tree(part);
        if !tree {tree=j_object();j_add(j_get(part,"data"),"tree",tree);}
        let flags=j_get(tree,"planeVisibility");
        if j_kind(flags)!=4 {flags=j_object();cg_j_set(tree,"planeVisibility",flags);}
        cg_j_set(flags,pid,j_new(5,j_value(j_get(op,"visible"))!=0));
        store64(flags_out,1);return doc;
    }
    return 0;
}

// --- Assembly authoring ops ---
fn puppy_live_set_tf_vec(tf,key,arr) {
    if !arr || j_kind(arr)!=3 || cg_j_count(arr)!=3 {cg_fail("Transform vector needs 3 numbers");return 0;}
    let p0=pc_first(arr);let p1=load64(p0+24);let p2=load64(p1+24);
    let obj=j_object();
    j_add(obj,"x",cg_json_number(cg_number(p0)));
    j_add(obj,"y",cg_json_number(cg_number(p1)));
    j_add(obj,"z",cg_json_number(cg_number(p2)));
    if cg_error {return 0;}
    cg_j_set(tf,key,obj);
    return 1;
}
fn puppy_live_mate_frame(asm,spec) {
    if !spec || j_kind(spec)!=4 {cg_fail("Mate endpoint needs an object with position");return 0;}
    let owner_name=j_string(spec,"instance");
    if !m_len(owner_name) {owner_name=j_string(spec,"instanceId");}
    let owner_id=0;
    if m_len(owner_name) {
        let inst=puppy_live_find_instance(asm,owner_name);
        if !inst {cg_fail(m_cat("Unknown mate instance: ",owner_name));return 0;}
        owner_id=j_string(inst,"id");
    }
    let frame=j_object();
    if owner_id {cg_j_text(frame,"instanceId",owner_id);}else {j_add(frame,"instanceId",j_new(0,0));}
    let jpos=j_get(spec,"position");
    if jpos && j_kind(jpos)==3 {
        if !puppy_live_set_tf_vec(frame,"position",jpos) {return 0;}
    }else if jpos && j_kind(jpos)==4 {
        j_add(frame,"position",j_parse(j_encode(jpos)));
    }else {
        j_add(frame,"position",pc_pose_json(0,0,0));
    }
    let jrot=j_get(spec,"rotation");
    if jrot && j_kind(jrot)==3 {
        if !puppy_live_set_tf_vec(frame,"rotation",jrot) {return 0;}
    }else if jrot && j_kind(jrot)==4 {
        j_add(frame,"rotation",j_parse(j_encode(jrot)));
    }else {
        j_add(frame,"rotation",pc_pose_json(0,0,0));
    }
    return frame;
}
fn puppy_live_exec_assembly_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    let asm=cad_project_item(doc);
    if m_len(j_string(op,"assembly")) {
        asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));
    }
    if m_eq(kind,"insert_occurrence") {
        let part_ref=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"part"));
        if !part_ref || !m_eq(j_string(part_ref,"type"),"part") {cg_fail("Part not found");return 0;}
        if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_insert_instance(doc,j_string(part_ref,"id"));
        if !next {return 0;}
        let a=cad_project_item(next);
        let inst=pc_first(j_get(j_get(a,"data"),"instances"));
        while inst && load64(inst+24) {inst=load64(inst+24);}
        if inst {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(inst,"name",nm);}
            let tr_arr=j_get(op,"translation");let rot_arr=j_get(op,"rotation");let sc_arr=j_get(op,"scale");
            if tr_arr || rot_arr || sc_arr {
                let tf=j_get(inst,"transform");if !tf {tf=j_object();j_add(inst,"transform",tf);}
                if tr_arr && !puppy_live_set_tf_vec(tf,"translation",tr_arr) {return 0;}
                if rot_arr && !puppy_live_set_tf_vec(tf,"rotation",rot_arr) {return 0;}
                if sc_arr && !puppy_live_set_tf_vec(tf,"scale",sc_arr) {return 0;}
            }
            let mat=j_string(op,"material");let col=j_string(op,"color");
            if m_len(mat) {puppy_props_store_material(inst,mat,col);}
            if m_len(col) {
                let norm=puppy_props_normalize_hex(col);
                if !norm {cg_fail("Invalid hex color");return 0;}
                cg_j_text(inst,"color",norm);
            }
            if !puppy_mass_apply(inst,op) {return 0;}
            store64(flags_out+48,j_string(inst,"id"));
        }
        store64(flags_out,1);return next;
    }
    if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found");return 0;}
    if m_eq(kind,"move_occurrence") {
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        let tf=j_get(inst,"transform");if !tf {tf=j_object();j_add(inst,"transform",tf);}
        let tr_arr=j_get(op,"translation");let d_arr=j_get(op,"delta");
        if tr_arr || d_arr {
            let cur_t=j_get(tf,"translation");
            let cx=0;let cy=0;let cz=0;
            if cur_t {cx=cg_number(j_get(cur_t,"x"));cy=cg_number(j_get(cur_t,"y"));cz=cg_number(j_get(cur_t,"z"));}
            if tr_arr {
                let tv=puppy_live_vec3(tr_arr);if !tv {return 0;}
                cx=load64(tv);cy=load64(tv+8);cz=load64(tv+16);
            }
            if d_arr {
                let dv=puppy_live_vec3(d_arr);if !dv {return 0;}
                cx=cx+load64(dv);cy=cy+load64(dv+8);cz=cz+load64(dv+16);
            }
            let t=j_object();j_add(t,"x",cg_json_number(cx));j_add(t,"y",cg_json_number(cy));j_add(t,"z",cg_json_number(cz));
            cg_j_set(tf,"translation",t);
        }
        let rot_arr=j_get(op,"rotation");let sc_arr=j_get(op,"scale");
        if rot_arr && !puppy_live_set_tf_vec(tf,"rotation",rot_arr) {return 0;}
        if sc_arr && !puppy_live_set_tf_vec(tf,"scale",sc_arr) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_occurrence") {
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_remove_instance(doc,j_string(inst,"id"));
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"replace_occurrence_part") {
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        let part_ref=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"part"));
        if !part_ref || !m_eq(j_string(part_ref,"type"),"part") {cg_fail("Part not found");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_replace_instance_part(doc,j_string(inst,"id"),j_string(part_ref,"id"));
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"set_collision") {
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        cg_j_set(inst,"collision",j_new(5,j_value(j_get(op,"enabled"))!=0));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_mate") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let mtype=j_string(op,"type");if !m_len(mtype) {mtype="fasten";}
        let fa=puppy_live_mate_frame(asm,j_get(op,"a"));if !fa {return 0;}
        let fb=puppy_live_mate_frame(asm,j_get(op,"b"));if !fb {return 0;}
        let next=cad_project_add_mate(doc,mtype,fa,fb);
        if !next {return 0;}
        let row=pc_first(j_get(j_get(cad_project_item(next),"data"),"mates"));
        while row && load64(row+24) {row=load64(row+24);}
        if row {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(row,"name",nm);}
            let drive=j_get(op,"electricDrive");
            if drive {
                let limits=j_get(op,"limits");
                if j_kind(drive)!=4 || !puppy_slide_range(limits,0)
                    || !puppy_slide_range(j_get(drive,"commandRangeMm"),0) {
                    return cg_fail("An electric slide needs limits and commandRangeMm including zero");
                }
                j_add(row,"limits",j_parse(j_encode(limits)));
                j_add(row,"electricDrive",j_parse(j_encode(drive)));
                let mm=0;if j_get(drive,"positionMm") {mm=cg_number(j_get(drive,"positionMm"));}
                let data=j_get(cad_project_item(next),"data");
                if cg_error || !puppy_slide_command(row,j_string(drive,"controlId"),mm)
                    || !puppy_slide_hardware(next,data,row,0) || !pc_apply_assembly(next,data) {return 0;}
            }
            store64(flags_out+48,j_string(row,"id"));
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"ground_occurrence") {
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_fasten_to_world(doc,j_string(inst,"id"));
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"remove_mate") {
        let mate=puppy_live_find_mate(asm,j_string(op,"mate"));
        if !mate {cg_fail("Mate not found");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_remove_mate(doc,j_string(mate,"id"));
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"drive_mate") {
        let mate=puppy_live_find_mate(asm,j_string(op,"mate"));
        if !mate {cg_fail("Mate not found");return 0;}
        if j_get(op,"distanceMm") || j_get(mate,"electricDrive") {
            if j_get(op,"angle") {return cg_fail("An electric slider takes distanceMm");}
            let data=j_get(asm,"data");
            let value=cg_number(j_get(op,"distanceMm"));if cg_error {return 0;}
            let control=puppy_req_match(j_get(data,"instances"),j_string(op,"control"));if !control {return 0;}
            if !puppy_slide_hardware(doc,data,mate,0) || !puppy_slide_command(mate,j_string(control,"id"),value) {return 0;}
            cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
            store64(flags_out,1);return pc_apply_assembly(doc,data);
        }
        let deg=cg_number(j_get(op,"angle"));
        if cg_error {return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=puppy_drive_mate_coupled(doc,j_string(mate,"id"),deg);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"solve_assembly") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let next=cad_project_solve_assembly(doc);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"set_mate_limits") {
        let mate=puppy_live_find_mate(asm,j_string(op,"mate"));
        if !mate {cg_fail("Mate not found");return 0;}
        let min_nm=cg_number(j_get(op,"min"));let max_nm=cg_number(j_get(op,"max"));
        if cg_error {return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        if !puppy_motion_set_mate_limits(doc,j_string(mate,"id"),min_nm,max_nm) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"create_animation") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let dur=puppy_motion_num_ms(op,"durationMs");if dur<=0 {dur=2000;}
        let fps=puppy_motion_num_ms(op,"fps");if fps<=0 {fps=12;}
        let lp=1;if j_get(op,"loop") && !j_value(j_get(op,"loop")) {lp=0;}
        let cid=m_take(8);store64(cid,0);
        if !puppy_motion_create_clip(doc,j_string(op,"name"),dur,fps,lp,cid) {return 0;}
        if load64(cid) {store64(flags_out+48,load64(cid));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"delete_animation") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        if !puppy_motion_delete_clip(doc,j_string(op,"animation")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_keyframe") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let t_ms=puppy_motion_num_ms(op,"t");
        let has_ang=j_get(op,"angle")!=0;let ang_nm=0;
        if has_ang {ang_nm=cg_number(j_get(op,"angle"));if cg_error {return 0;}}
        let jpos=j_get(op,"position");let jrot=j_get(op,"rotation");
        let distance=j_get(op,"distanceMm");
        if !distance && !has_ang && !jpos && !jrot {return cg_fail("Keyframe needs angle, distanceMm or position/rotation");}
        if jpos && j_kind(jpos)!=3 {cg_fail("Keyframe position must be [x,y,z]");return 0;}
        if jrot && j_kind(jrot)!=3 {cg_fail("Keyframe rotation must be [rx,ry,rz]");return 0;}
        if !puppy_motion_set_keyframe(doc,j_string(op,"animation"),j_string(op,"mate"),t_ms,has_ang,ang_nm,jpos,jrot,distance,j_string(op,"easing")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"open_motion") {
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        puppy_motion_open=open_flag;
        let data=j_get(asm,"data");
        let want_anim=j_string(op,"animation");
        if m_len(want_anim) {
            let anims=puppy_motion_animations(data);
            let target=puppy_motion_find_clip(data,want_anim);
            if !target {cg_fail("Animation not found");return 0;}
            let idx=0;let c=pc_first(anims);
            while c && c!=target {c=load64(c+24);idx=idx+1;}
            puppy_motion_clip_idx=idx;puppy_motion_sweep_valid=0;
        }
        if j_get(op,"t") {puppy_motion_time_ms=puppy_motion_num_ms(op,"t");}
        if j_get(op,"limits") {puppy_motion_limits_on=j_value(j_get(op,"limits"))!=0;puppy_motion_sweep_valid=0;}
        if j_get(op,"collision") {puppy_motion_col_on=j_value(j_get(op,"collision"))!=0;}
        if j_get(op,"playing") {puppy_motion_playing=j_value(j_get(op,"playing"))!=0;puppy_motion_last_tick=gui_ticks();}
        else if !open_flag {puppy_motion_playing=0;}
        puppy_motion_sync_pending=1;
        return doc;
    }
    return 0;
}

// --- Netlist summary & live authoring operations ---
fn puppy_live_summary_electrical(project) {
    let elec=puppy_netlist_electrical(project);
    if !elec {return 0;}
    let nc=puppy_netlist_arr(elec,"net_classes");
    let cs=puppy_netlist_arr(elec,"components");
    let ns=puppy_netlist_arr(elec,"nets");
    let sh=puppy_sch_sheets(elec);
    let bs=puppy_pcb_boards(elec);
    let out=j_object();
    let ename=j_string(elec,"name");if !m_len(ename) {ename="Electrical";}
    cg_j_text(out,"name",ename);
    cg_j_int(out,"netClassCount",cg_j_count(nc));
    cg_j_int(out,"componentCount",cg_j_count(cs));
    cg_j_int(out,"netCount",cg_j_count(ns));
    cg_j_int(out,"sheetCount",cg_j_count(sh));
    cg_j_int(out,"boardCount",cg_j_count(bs));

    let nc_arr=j_array();let r=pc_first(nc);
    while r {
        let o=j_object();cg_j_text(o,"id",j_string(r,"id"));cg_j_text(o,"name",j_string(r,"name"));
        if j_get(r,"minimum_width") {j_add(o,"minimum_width",j_parse(j_encode(j_get(r,"minimum_width"))));}
        if j_get(r,"clearance") {j_add(o,"clearance",j_parse(j_encode(j_get(r,"clearance"))));}
        j_add(nc_arr,0,o);r=load64(r+24);
    }
    j_add(out,"net_classes",nc_arr);

    let c_arr=j_array();r=pc_first(cs);
    while r {
        let o=j_object();cg_j_text(o,"id",j_string(r,"id"));cg_j_text(o,"reference",j_string(r,"reference"));
        if m_len(j_string(r,"value")) {cg_j_text(o,"value",j_string(r,"value"));}
        if m_len(j_string(r,"footprint")) {cg_j_text(o,"footprint",j_string(r,"footprint"));}
        cg_j_int(o,"pinCount",cg_j_count(j_get(r,"pins")));
        j_add(c_arr,0,o);r=load64(r+24);
    }
    j_add(out,"components",c_arr);

    let n_arr=j_array();r=pc_first(ns);
    while r {
        let o=j_object();cg_j_text(o,"id",j_string(r,"id"));cg_j_text(o,"name",j_string(r,"name"));
        if m_len(j_string(r,"class_id")) {cg_j_text(o,"class_id",j_string(r,"class_id"));}
        cg_j_int(o,"endpointCount",cg_j_count(j_get(r,"endpoints")));
        j_add(n_arr,0,o);r=load64(r+24);
    }
    j_add(out,"nets",n_arr);

    let s_arr=j_array();r=pc_first(sh);
    while r {
        let o=j_object();cg_j_text(o,"id",j_string(r,"id"));cg_j_text(o,"name",j_string(r,"name"));
        cg_j_int(o,"placementCount",cg_j_count(j_get(r,"placements")));
        cg_j_int(o,"connectionCount",cg_j_count(j_get(r,"connections")));
        j_add(s_arr,0,o);r=load64(r+24);
    }
    j_add(out,"sheets",s_arr);

    let b_arr=j_array();r=pc_first(bs);
    while r {
        let o=j_object();cg_j_text(o,"id",j_string(r,"id"));cg_j_text(o,"name",j_string(r,"name"));
        let wh=m_take(16);puppy_pcb_board_size_um(r,wh);
        let sz=j_array();j_add(sz,0,puppy_pcb_um_to_json(load64(wh)));j_add(sz,0,puppy_pcb_um_to_json(load64(wh+8)));
        j_add(o,"size",sz);
        cg_j_int(o,"placementCount",cg_j_count(j_get(r,"placements")));
        cg_j_int(o,"trackCount",cg_j_count(j_get(r,"tracks")));
        cg_j_int(o,"viaCount",cg_j_count(j_get(r,"vias")));
        cg_j_int(o,"holeCount",cg_j_count(j_get(r,"holes")));
        cg_j_int(o,"zoneCount",cg_j_count(j_get(r,"zones")));
        j_add(b_arr,0,o);r=load64(r+24);
    }
    j_add(out,"boards",b_arr);
    return out;
}

fn puppy_live_pcb_layer_bit(name) {
    if !name || !m_len(name) {return 0;}
    if m_eq(name,"F.Cu") || m_eq(name,"f.cu") {return 1;}
    if m_eq(name,"B.Cu") || m_eq(name,"b.cu") {return 2;}
    if m_eq(name,"In1.Cu") || m_eq(name,"in1.cu") {return 256;}
    if m_eq(name,"In2.Cu") || m_eq(name,"in2.cu") {return 512;}
    if m_eq(name,"Vias") || m_eq(name,"vias") || m_eq(name,"Drills") || m_eq(name,"drills") || m_eq(name,"Drill") || m_eq(name,"drill") {return 4;}
    if m_eq(name,"F.Silk") || m_eq(name,"f.silk") || m_eq(name,"Top3D") || m_eq(name,"Top") || m_eq(name,"top") {return 8;}
    if m_eq(name,"B.Silk") || m_eq(name,"b.silk") || m_eq(name,"Bot3D") || m_eq(name,"Bottom") || m_eq(name,"bottom") {return 16;}
    if m_eq(name,"Board") || m_eq(name,"board") || m_eq(name,"Substrate") || m_eq(name,"substrate") || m_eq(name,"FR-4") || m_eq(name,"FR4") {return 32;}
    if m_eq(name,"Zones") || m_eq(name,"zones") || m_eq(name,"Zone") || m_eq(name,"zone") {return 64;}
    if m_eq(name,"Ratsnest") || m_eq(name,"ratsnest") || m_eq(name,"DRC") || m_eq(name,"drc") {return 128;}
    return 0;
}
fn puppy_live_pcb_layer_mask(v) {
    if !v {return 1023;}
    let k=j_kind(v);
    if k==1 {return j_value(v)&1023;}
    if k==2 {
        let s=j_value(v);
        if m_eq(s,"all") || m_eq(s,"All") {return 1023;}
        if m_eq(s,"F.Cu") || m_eq(s,"f.cu") {return 237;}
        if m_eq(s,"B.Cu") || m_eq(s,"b.cu") {return 246;}
        if m_eq(s,"In1.Cu") || m_eq(s,"in1.cu") {return 484;}
        if m_eq(s,"In2.Cu") || m_eq(s,"in2.cu") {return 740;}
        let b=puppy_live_pcb_layer_bit(s);
        if b {return b;}
        return 1023;
    }
    if k==3 {
        let mask=0;
        let el=pc_first(v);
        while el {
            let ek=j_kind(el);
            if ek==2 {mask=mask|puppy_live_pcb_layer_bit(j_value(el));}
            else if ek==1 {mask=mask|(j_value(el)&1023);}
            el=load64(el+24);
        }
        return mask;
    }
    return 1023;
}

fn puppy_live_exec_pcb_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if cad_project_is_studio(doc) && !m_eq(kind,"open_pcb") {
        cg_fail("PCB editing requires a native v4 project");return 0;
    }
    let bw=j_string(op,"board");
    if m_eq(kind,"generate_pcb") {
        let w_um=puppy_pcb_mm_to_um(j_get(op,"width"),0);
        let h_um=puppy_pcb_mm_to_um(j_get(op,"height"),0);
        let th_um=puppy_pcb_mm_to_um(j_get(op,"thickness"),1600);
        let clr_um=puppy_pcb_mm_to_um(j_get(op,"clearance"),250);
        let route=j_value(j_get(op,"autoRoute"))!=0 || j_value(j_get(op,"auto_route"))!=0;
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_generate(doc,bw,j_string(op,"name"),w_um,h_um,th_um,clr_um,route,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_board_outline") {
        let w_um=puppy_pcb_mm_to_um(j_get(op,"width"),0);
        let h_um=puppy_pcb_mm_to_um(j_get(op,"height"),0);
        let th_um=puppy_pcb_mm_to_um(j_get(op,"thickness"),0);
        let clr_um=puppy_pcb_mm_to_um(j_get(op,"clearance"),0);
        if !puppy_pcb_set_outline(doc,bw,w_um,h_um,th_um,clr_um,j_get(op,"holes")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"place_footprint") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        let x_um=puppy_pcb_mm_to_um(j_get(op,"x"),15000);
        let y_um=puppy_pcb_mm_to_um(j_get(op,"y"),20000);
        let xy=m_take(16);
        if puppy_pcb_xy_um(j_get(op,"at"),xy) {x_um=load64(xy);y_um=load64(xy+8);}
        let has_rot=j_get(op,"rotation")!=0;let rot=0;if has_rot {rot=j_integer(op,"rotation");}
        if !puppy_pcb_place_footprint(doc,bw,cw,x_um,y_um,rot,has_rot,j_string(op,"side"),j_string(op,"footprint")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_track") {
        let nw=j_string(op,"net");if !m_len(nw) {nw=j_string(op,"net_id");}
        let xy0=m_take(16);let xy1=m_take(16);
        if !puppy_pcb_xy_um(j_get(op,"start"),xy0) || !puppy_pcb_xy_um(j_get(op,"end"),xy1) {
            cg_fail("add_track requires start: [x,y] and end: [x,y] in mm");return 0;
        }
        let w_um=puppy_pcb_mm_to_um(j_get(op,"width"),0);
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_add_track(doc,bw,nw,j_string(op,"layer"),load64(xy0),load64(xy0+8),load64(xy1),load64(xy1+8),w_um,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_track") {
        let tid=j_string(op,"id");if !m_len(tid) {tid=j_string(op,"track");}
        if !puppy_pcb_remove_track(doc,bw,tid) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_via") {
        let nw=j_string(op,"net");if !m_len(nw) {nw=j_string(op,"net_id");}
        let x_um=puppy_pcb_mm_to_um(j_get(op,"x"),0);
        let y_um=puppy_pcb_mm_to_um(j_get(op,"y"),0);
        let xy=m_take(16);
        if puppy_pcb_xy_um(j_get(op,"at"),xy) {x_um=load64(xy);y_um=load64(xy+8);}
        let diam_um=puppy_pcb_mm_to_um(j_get(op,"diameter"),1000);
        let drill_um=puppy_pcb_mm_to_um(j_get(op,"drill"),500);
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_add_via(doc,bw,nw,x_um,y_um,diam_um,drill_um,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_mounting_hole") {
        let x_um=puppy_pcb_mm_to_um(j_get(op,"x"),4000);
        let y_um=puppy_pcb_mm_to_um(j_get(op,"y"),4000);
        let xy=m_take(16);
        if puppy_pcb_xy_um(j_get(op,"at"),xy) {x_um=load64(xy);y_um=load64(xy+8);}
        let diam_um=puppy_pcb_mm_to_um(j_get(op,"diameter"),3200);
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_add_hole(doc,bw,x_um,y_um,diam_um,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_copper_zone") {
        let nw=j_string(op,"net");if !m_len(nw) {nw=j_string(op,"net_id");}
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_add_zone(doc,bw,nw,j_string(op,"layer"),j_get(op,"outline"),out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_pcb_text") {
        let x_um=puppy_pcb_mm_to_um(j_get(op,"x"),0);
        let y_um=puppy_pcb_mm_to_um(j_get(op,"y"),0);
        let xy=m_take(16);
        if puppy_pcb_xy_um(j_get(op,"at"),xy) {x_um=load64(xy);y_um=load64(xy+8);}
        let sz_um=puppy_pcb_mm_to_um(j_get(op,"size"),1200);
        let th_um=puppy_pcb_mm_to_um(j_get(op,"thickness"),0);
        let rot=j_integer(op,"rotation");
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_pcb_add_text(doc,bw,j_string(op,"text"),j_string(op,"layer"),x_um,y_um,sz_um,th_um,rot,j_string(op,"align"),out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"update_pcb_text") {
        let tid=j_string(op,"id");if !m_len(tid) {tid=j_string(op,"text_id");}
        if !puppy_pcb_update_text(doc,bw,tid,op) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_pcb_text") {
        let tid=j_string(op,"id");if !m_len(tid) {tid=j_string(op,"text_id");}
        if !puppy_pcb_remove_text(doc,bw,tid) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"place_ref_label") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        if !m_len(cw) {cw=j_string(op,"reference");}
        if !puppy_pcb_place_ref_label(doc,bw,cw,op) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"solve_silkscreen") {
        let lock_f=j_value(j_get(op,"lock"))!=0 || j_value(j_get(op,"ref_locked"))!=0;
        let bake_f=1;
        let bk_n=j_get(op,"bake");
        if bk_n && j_kind(bk_n)==5 && !j_value(bk_n) {bake_f=0;}
        if bake_f {
            if !puppy_pcb_bake_silk_labels(doc,bw,lock_f) {return 0;}
            store64(flags_out,1);
        }
        return doc;
    }
    if m_eq(kind,"auto_route_pcb") {
        let pres=0;
        let jp=j_get(op,"preserveExisting");if !jp {jp=j_get(op,"preserve_existing");}
        if jp && j_value(jp) {pres=1;}
        let sd=0;if j_get(op,"seed") {sd=j_integer(op,"seed");}
        let nsd=1;if j_get(op,"seeds") {nsd=j_integer(op,"seeds");}
        if !puppy_pcb_auto_route_seeded(doc,bw,pres,sd,nsd) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"start_autoroute_race") {
        let bsd=0;if j_get(op,"baseSeed") {bsd=j_integer(op,"baseSeed");}
        else if j_get(op,"base_seed") {bsd=j_integer(op,"base_seed");}
        let pres=0;
        let jp=j_get(op,"preserveExisting");if !jp {jp=j_get(op,"preserve_existing");}
        if jp && j_value(jp) {pres=1;}
        let nsd=0;
        if j_get(op,"seeds") {nsd=j_integer(op,"seeds");}
        else if j_get(op,"count") {nsd=j_integer(op,"count");}
        let rcols=0;if j_get(op,"cols") {rcols=j_integer(op,"cols");}
        let rrows=0;if j_get(op,"rows") {rrows=j_integer(op,"rows");}
        let paused=1;
        let jpa=j_get(op,"paused");
        if jpa && j_kind(jpa)==5 && !j_value(jpa) {paused=0;}
        let hs=j_get(op,"hideSidebar");if !hs {hs=j_get(op,"hide_sidebar");}
        if hs && j_value(hs) {puppy_design_open=0;}
        let opt_p=0;
        let jop=j_get(op,"optimizePlacement");if !jop {jop=j_get(op,"optimize_placement");}
        if jop && j_value(jop) {opt_p=1;}
        if !puppy_ar_race_start_full(bw,bsd,pres,paused,nsd,rcols,rrows,opt_p) {cg_fail("Cannot start autoroute race");return 0;}
        puppy_pcb_sync_pending=1;
        return doc;
    }
    if m_eq(kind,"auto_place_pcb") {
        let sd=0;if j_get(op,"seed") {sd=j_integer(op,"seed");}
        let nsd=6;if j_get(op,"seeds") {nsd=j_integer(op,"seeds");}
        if !puppy_pcb_auto_place_seeded(doc,bw,sd,nsd) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"step_autoroute_race") {
        if j_value(j_get(op,"finish")) {puppy_ar_race_finish_all();}
        else {
            let steps=1;if j_get(op,"steps") {steps=j_integer(op,"steps");}
            puppy_ar_race_step_all(steps);
        }
        puppy_pcb_sync_pending=1;
        return doc;
    }
    if m_eq(kind,"apply_autoroute_race") {
        let idx=-1;
        if j_get(op,"index") {idx=j_integer(op,"index");}
        let ko=0;
        let jko=j_get(op,"keepOpen");if !jko {jko=j_get(op,"keep_open");}
        if jko && j_value(jko) {ko=1;}
        if !puppy_ar_race_apply_to_doc_ex(doc,idx,ko) {cg_fail("Cannot apply autoroute race");return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"cancel_autoroute_race") {
        puppy_ar_race_close();
        puppy_pcb_sync_pending=1;
        return doc;
    }
    if m_eq(kind,"sync_pcb_to_3d") {
        let asm_w=j_string(op,"assembly");
        let open_w=j_string(op,"open");
        if !m_len(asm_w) && m_eq(open_w,"assembly") {asm_w="@active";}
        let out_pid=m_take(8);store64(out_pid,0);
        let out_iid=m_take(8);store64(out_iid,0);
        let next=puppy_pcb_sync_to_3d(doc,bw,asm_w,j_string(op,"name"),j_get(op,"translation"),j_get(op,"rotation"),out_pid,out_iid);
        if !next {return 0;}
        let pid=load64(out_pid);let iid=load64(out_iid);
        if iid && m_len(iid) {store64(flags_out+48,iid);}
        else if pid && m_len(pid) {store64(flags_out+48,pid);}
        if m_eq(open_w,"part") && pid && m_len(pid) {
            cg_j_set(next,"selectedPath",pc_item_path_json(j_get(next,"items"),pid));
            puppy_pcb_open=0;puppy_pcb_view_3d=0;puppy_pcb3d_cam_leave();puppy_netlist_open=0;puppy_sch_open=0;
            store64(flags_out+8,1);
        }else if m_eq(open_w,"assembly") {
            let ta=asm_w;if m_eq(ta,"@active") {ta="";}
            if m_len(ta) {
                let ait=puppy_live_find_item_by_id_or_name(j_get(next,"items"),ta);
                if ait {cg_j_set(next,"selectedPath",pc_item_path_json(j_get(next,"items"),j_string(ait,"id")));}
            }
            puppy_pcb_open=0;puppy_pcb_view_3d=0;puppy_pcb3d_cam_leave();puppy_netlist_open=0;puppy_sch_open=0;
            store64(flags_out+8,1);
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"open_pcb") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        if open_flag {
            if m_eq(j_string(op,"layer"),"B.Cu") {puppy_pcb_layer=1;}
            else if m_eq(j_string(op,"layer"),"In1.Cu") {puppy_pcb_layer=2;}
            else if m_eq(j_string(op,"layer"),"In2.Cu") {puppy_pcb_layer=3;}
            else if m_len(j_string(op,"layer")) {puppy_pcb_layer=0;}
            if m_eq(j_string(op,"tool"),"route") {puppy_pcb_tool=1;}
            else if m_eq(j_string(op,"tool"),"via") {puppy_pcb_tool=2;}
            else if m_len(j_string(op,"tool")) {puppy_pcb_tool=0;}
            puppy_pcb_open_board(doc,bw);
            let elec=puppy_netlist_electrical(doc);
            let b=puppy_pcb_find_board(elec,bw);
            if m_eq(j_string(op,"view"),"3d") {
                puppy_pcb3d_enter(doc);
                if b {puppy_pcb3d_fit(b);}
                let pr=j_string(op,"preset");
                if m_len(pr) {puppy_pcb3d_set_preset(pr);}
                if j_get(op,"yaw") || j_get(op,"pitch") {
                    let yaw=45000;if j_get(op,"yaw") {yaw=cg_number(j_get(op,"yaw"))/1000;}
                    let pitch=35264;if j_get(op,"pitch") {pitch=cg_number(j_get(op,"pitch"))/1000;}
                    let roll=0;if j_get(op,"roll") {roll=cg_number(j_get(op,"roll"))/1000;}
                    puppy_camera_set_angles(yaw,pitch,roll);
                }
                if j_get(op,"zoom") {render_orbit_set_zoom(puppy_orbit,puppy_limit(j_integer(op,"zoom"),12,2000));}
                if j_get(op,"orthographic") {render_orbit_set_ortho(puppy_orbit,j_value(j_get(op,"orthographic"))!=0);}
            }else if m_eq(j_string(op,"view"),"2d") {
                puppy_pcb3d_exit();
            }
            let vl=j_get(op,"visibleLayers");if !vl {vl=j_get(op,"visible_layers");}
            if vl {puppy_pcb_layer_mask=puppy_live_pcb_layer_mask(vl);}
            let sl=j_get(op,"showLayers");if !sl {sl=j_get(op,"show_layers");}
            if sl {puppy_pcb_layers_open=j_value(sl)!=0;}
            if j_get(op,"fit") && !j_value(j_get(op,"fit")) {puppy_pcb_fit_pending=0;}
            let fcomp=j_string(op,"focusComponent");if !m_len(fcomp) {fcomp=j_string(op,"focus_component");}
            let fnet=j_string(op,"focusNet");if !m_len(fnet) {fnet=j_string(op,"focus_net");}
            if m_len(fcomp) {
                let comp=puppy_netlist_find_component(elec,fcomp);
                if !comp {cg_fail("Component not found on board");return 0;}
                let cid=j_string(comp,"id");
                puppy_design_focus_in_active_viewer(doc,1,cid);
                puppy_design_sync_electrical(doc,"component",cid);
            }else if m_len(fnet) {
                let net=puppy_netlist_find_net(elec,fnet);
                if !net {cg_fail("Net not found on board");return 0;}
                let nid=j_string(net,"id");
                puppy_design_focus_in_active_viewer(doc,0,nid);
                puppy_design_sync_electrical(doc,"net",nid);
            }
        }else {
            puppy_pcb_open=0;
            puppy_pcb_layers_open=0;
            puppy_pcb3d_cam_leave();
        }
        puppy_pcb_sync_pending=1;
        return doc;
    }
    if m_eq(kind,"focus_pcb_item") {
        let elec=puppy_netlist_electrical(doc);
        if !elec {cg_fail("Document has no electrical netlist");return 0;}
        if !puppy_pcb_open && !puppy_sch_open && !puppy_netlist_open && puppy_pcb3d_scene_items_n<=0 {
            puppy_pcb3d_upload_scene(doc,0);
        }
        let fc=j_string(op,"component");if !m_len(fc) {fc=j_string(op,"comp");}
        if !m_len(fc) {fc=j_string(op,"focusComponent");}
        let fn_w=j_string(op,"net");if !m_len(fn_w) {fn_w=j_string(op,"focusNet");}
        if m_len(fc) {
            let comp=puppy_netlist_find_component(elec,fc);
            if !comp {cg_fail("Component not found");return 0;}
            let cid=j_string(comp,"id");
            if !puppy_design_focus_in_active_viewer(doc,1,cid) {cg_fail("No active PCB or synced 3D board contains that component");return 0;}
            puppy_design_sync_electrical(doc,"component",cid);
            return doc;
        }
        if m_len(fn_w) {
            let net=puppy_netlist_find_net(elec,fn_w);
            if !net {cg_fail("Net not found");return 0;}
            let nid=j_string(net,"id");
            if !puppy_design_focus_in_active_viewer(doc,0,nid) {cg_fail("No active PCB or synced 3D board contains that net");return 0;}
            puppy_design_sync_electrical(doc,"net",nid);
            return doc;
        }
        cg_fail("focus_pcb_item requires component or net");
        return 0;
    }
    return 0;
}

fn puppy_live_exec_netlist_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if cad_project_is_studio(doc) && !m_eq(kind,"open_netlist") && !m_eq(kind,"open_schematic") {
        cg_fail("Netlist editing requires a native v4 project");return 0;
    }
    if m_eq(kind,"add_net_class") {
        let mw=j_get(op,"minimum_width");if !mw {mw=j_get(op,"minimumWidth");}
        if !mw {mw=j_get(op,"minWidthMm");}
        let clr=j_get(op,"clearance");if !clr {clr=j_get(op,"clearanceMm");}
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_netlist_add_net_class(doc,j_string(op,"id"),j_string(op,"name"),mw,clr,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_net_class") {
        let w=j_string(op,"class");if !m_len(w) {w=j_string(op,"target");}
        if !m_len(w) {w=j_string(op,"id");}if !m_len(w) {w=j_string(op,"name");}
        if !puppy_netlist_remove_net_class(doc,w) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_component") {
        let ref=j_string(op,"reference");if !m_len(ref) {ref=j_string(op,"ref");}
        let part_id=j_string(op,"partId");if !m_len(part_id) {part_id=j_string(op,"part_id");}
        let want_part=j_string(op,"part");
        if !m_len(part_id) && m_len(want_part) {
            let pit=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),want_part);
            if pit {part_id=j_string(pit,"id");}else {part_id=want_part;}
        }
        let pc=j_integer(op,"pinCount");if pc<=0 {pc=j_integer(op,"pin_count");}
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_netlist_add_component(doc,j_string(op,"id"),ref,j_string(op,"value"),j_string(op,"footprint"),part_id,j_get(op,"pins"),pc,out_id) {
            return 0;
        }
        let cid=load64(out_id);
        if cid {
            let comp=puppy_netlist_find_component(puppy_netlist_electrical(doc),cid);
            if comp && !puppy_bom_apply_sourcing(comp,op) {return 0;}
            store64(flags_out+48,cid);
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_component") {
        let w=j_string(op,"component");if !m_len(w) {w=j_string(op,"target");}
        if !m_len(w) {w=j_string(op,"id");}if !m_len(w) {w=j_string(op,"reference");}
        if !puppy_netlist_remove_component(doc,w) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_net") {
        let cls=j_string(op,"class");if !m_len(cls) {cls=j_string(op,"class_id");}
        if !m_len(cls) {cls=j_string(op,"netClass");}
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_netlist_add_net(doc,j_string(op,"id"),j_string(op,"name"),cls,j_get(op,"endpoints"),out_id) {
            return 0;
        }
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_net") {
        let w=j_string(op,"net");if !m_len(w) {w=j_string(op,"target");}
        if !m_len(w) {w=j_string(op,"id");}if !m_len(w) {w=j_string(op,"name");}
        if !puppy_netlist_remove_net(doc,w) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"connect_pin") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        let allow_move=!j_get(op,"move") || j_value(j_get(op,"move"))!=0;
        let auto_create=!j_get(op,"create") || j_value(j_get(op,"create"))!=0;
        if !puppy_netlist_connect_pin(doc,j_string(op,"net"),cw,j_string(op,"pin"),allow_move,auto_create) {
            return 0;
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"disconnect_pin") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        if !puppy_netlist_disconnect_pin(doc,cw,j_string(op,"pin"),j_string(op,"net")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_pin_no_connect") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        let nc=1;
        if j_get(op,"noConnect") {nc=j_value(j_get(op,"noConnect"))!=0;}
        else if j_get(op,"no_connect") {nc=j_value(j_get(op,"no_connect"))!=0;}
        else if j_get(op,"enabled") {nc=j_value(j_get(op,"enabled"))!=0;}
        if !puppy_netlist_set_pin_nc(doc,cw,j_string(op,"pin"),nc) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"open_netlist") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        if open_flag {
            let tab=puppy_netlist_tab;
            let tw=j_string(op,"tab");
            if m_eq(tw,"nets") {tab=0;}
            else if m_eq(tw,"components") || m_eq(tw,"comps") {tab=1;}
            else if m_eq(tw,"erc") {tab=2;}
            puppy_netlist_open_item(doc,tab,j_string(op,"select"));
        }else {
            puppy_sch_open=0;puppy_netlist_open=0;
        }
        puppy_netlist_sync_pending=1;
        return doc;
    }
    if m_eq(kind,"generate_schematic") {
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_sch_generate(doc,j_string(op,"sheet"),j_string(op,"name"),out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"place_symbol") {
        let cw=j_string(op,"component");if !m_len(cw) {cw=j_string(op,"comp");}
        let jx=j_get(op,"x");let jy=j_get(op,"y");
        let x=140;let y=120;
        if jx {
            if j_kind(jx)==1 {x=j_value(jx);}else {x=cg_number(jx)/1000000;}
        }
        if jy {
            if j_kind(jy)==1 {y=j_value(jy);}else {y=cg_number(jy)/1000000;}
        }
        if cg_error {return 0;}
        if x<-10000 || x>10000 || y<-10000 || y>10000 {cg_fail("Schematic coordinates must be within +/-10000");return 0;}
        let has_rot=j_get(op,"rotation")!=0;let rot=0;
        if has_rot {rot=j_integer(op,"rotation");}
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_sch_place_symbol(doc,j_string(op,"sheet"),cw,x,y,rot,j_string(op,"symbol"),has_rot,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"wire_pins") {
        let from=j_get(op,"from");let to=j_get(op,"to");
        let c1=j_string(op,"fromComponent");let p1=j_string(op,"fromPin");
        let c2=j_string(op,"toComponent");let p2=j_string(op,"toPin");
        if from && j_kind(from)==4 {c1=j_string(from,"component");p1=j_string(from,"pin");}
        if to && j_kind(to)==4 {c2=j_string(to,"component");p2=j_string(to,"pin");}
        if !puppy_sch_wire_pins(doc,j_string(op,"sheet"),c1,p1,c2,p2,j_string(op,"net")) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"open_schematic") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        if open_flag {
            if m_eq(j_string(op,"tool"),"wire") {puppy_sch_tool=1;}
            else if m_eq(j_string(op,"tool"),"nc") {puppy_sch_tool=2;}
            else if m_len(j_string(op,"tool")) {puppy_sch_tool=0;}
            puppy_sch_open_sheet(doc,j_string(op,"sheet"));
            if j_get(op,"inspector") && j_value(j_get(op,"inspector")) {puppy_sch_inspector_open=1;}
            if j_get(op,"fit") && !j_value(j_get(op,"fit")) {puppy_sch_fit_pending=0;}
        }else {
            puppy_sch_open=0;puppy_netlist_open=0;
        }
        puppy_sch_sync_pending=1;
        return doc;
    }
    return 0;
}

fn puppy_live_exec_bom_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if m_eq(kind,"set_bom_meta") {
        if !puppy_bom_set_meta(doc,op) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_mass") {
        if !puppy_bom_set_mass(doc,op) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"add_bom_item") {
        let out_id=m_take(8);store64(out_id,0);
        if !puppy_bom_add_item(doc,op,out_id) {return 0;}
        if load64(out_id) {store64(flags_out+48,load64(out_id));}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"remove_bom_item") {
        let w=j_string(op,"id");
        if !m_len(w) {w=j_string(op,"item");}
        if !m_len(w) {w=j_string(op,"target");}
        if !m_len(w) {w=j_string(op,"name");}
        if !puppy_bom_remove_item(doc,w) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"open_bom") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        if open_flag {
            let flt=0;
            let fw=j_string(op,"filter");
            if m_eq(fw,"mech") || m_eq(fw,"mechanical") {flt=1;}
            else if m_eq(fw,"elec") || m_eq(fw,"electrical") {flt=2;}
            else if m_eq(fw,"hardware") || m_eq(fw,"hw") || m_eq(fw,"cots") {flt=3;}
            let sel=j_string(op,"select");
            if !m_len(sel) {sel=j_string(op,"item");}
            puppy_bom_open_view(doc,flt,sel);
        }else {
            puppy_bom_open=0;puppy_toolbar_dirty=1;
        }
        return doc;
    }
    return 0;
}

fn puppy_live_exec_mrc_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if m_eq(kind,"set_mech_rules") {
        let next=puppy_mrc_set_rules(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"add_mount_interface") {
        let next=puppy_mrc_add_interface(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"remove_mount_interface") {
        let next=puppy_mrc_remove_interface(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"add_mech_connection") {
        let next=puppy_mrc_add_connection(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"remove_mech_connection") {
        let next=puppy_mrc_remove_connection(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"add_joint_type") {
        let next=puppy_mrc_add_joint_type(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"remove_joint_type") {
        let next=puppy_mrc_remove_joint_type(doc,op);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"auto_route_cables") {
        let next=puppy_cables_auto_route(doc,op,0);
        if !next {return 0;}
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"open_mrc") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        if open_flag {
            let flt=0;
            let fw=j_string(op,"filter");
            if m_eq(fw,"errors") || m_eq(fw,"error") || m_eq(fw,"err") {flt=1;}
            else if m_eq(fw,"connections") || m_eq(fw,"conns") {flt=2;}
            else if m_eq(fw,"collisions") || m_eq(fw,"collision") || m_eq(fw,"cols") {flt=3;}
            else if m_eq(fw,"joints") || m_eq(fw,"joint_types") {flt=4;}
            else if m_eq(fw,"graph") || m_eq(fw,"netlist") {flt=5;}
            else if m_eq(fw,"rules") {flt=6;}
            else if m_eq(fw,"gaps") || m_eq(fw,"clearance") {flt=7;}
            else if m_eq(fw,"motor") {flt=8;}
            let sw=j_value(j_get(op,"sweep_joints"))!=0;
            puppy_mrc_open_view(doc,flt,sw);
            puppy_mrc_apply_select(op);
        }else {
            puppy_mrc_open=0;puppy_toolbar_dirty=1;
        }
        // A view-only batch has no document commit to request a frame.
        puppy_live_dirty=1;
        return doc;
    }
    return 0;
}

fn puppy_live_exec_history_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if m_eq(kind,"create_checkpoint") {
        let nm=j_string(op,"name");
        puppy_ehist_create_checkpoint(nm,1);
        puppy_live_dirty=1;
        return doc;
    }
    if m_eq(kind,"restore_history") {
        let nid=j_integer(op,"id");
        if nid<=0 {
            let nm=j_string(op,"name");
            let nd=puppy_ehist_find_by_label(nm);
            if nd {nid=load64(nd);}
        }
        if nid<=0 || !puppy_ehist_jump(nid) {cg_fail("History entry not found");return 0;}
        puppy_live_dirty=1;
        return cad_project_open(puppy_history+24);
    }
    if m_eq(kind,"open_history") {
        let open_flag=1;
        if j_get(op,"open") && !j_value(j_get(op,"open")) {open_flag=0;}
        puppy_ehist_open=open_flag;
        if open_flag {puppy_design_open=0;puppy_tree_open=0;}
        let fw=j_string(op,"filter");
        if m_eq(fw,"all") {puppy_ehist_filter=0;}
        else if m_eq(fw,"checkpoints") || m_eq(fw,"pinned") {puppy_ehist_filter=1;}
        else if m_eq(fw,"pcb") {puppy_ehist_filter=2;}
        else if m_eq(fw,"3d") {puppy_ehist_filter=3;}
        if j_get(op,"compareId") {puppy_ehist_compare_id=j_integer(op,"compareId");}
        else if j_get(op,"compare_id") {puppy_ehist_compare_id=j_integer(op,"compare_id");}
        puppy_ehist_scroll=0;
        puppy_tree_dirty=1;puppy_toolbar_dirty=1;puppy_live_dirty=1;
        return doc;
    }
    return 0;
}
