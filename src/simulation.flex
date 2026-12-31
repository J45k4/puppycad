// Unified native PuppyCAD simulation & optimization bridge.
// Dispatches engineering studies directly to the Flexscript CAD solvers.
import "cad/motor-geometry.flex";
import "cad/section-props.flex";
import "cad/profiles.flex";
import "cad/shell-audit.flex";
import "cad/beam-fea.flex";
import "cad/joint-margin.flex";
import "cad/size-opt.flex";
import "cad/voxel.flex";
import "cad/solid-fea.flex";
import "cad/topo-opt.flex";
import "cad/aero-metrics.flex";
import "cad/lbm-cfd.flex";
import "cad/lbm-gpu.flex";
import "cad/explicit-fem.flex";
import "vehicle/report.flex";

fn puppy_sim_num(obj,key,def_f64) {
    if !obj {return def_f64;}
    let n=j_get(obj,key);
    if !n {return def_f64;}
    let k=j_kind(n);
    if k==1 {return f64_from_i64(j_value(n));}
    if k==6 {return cad_f64_parse_str(j_encode(n));}
    return def_f64;
}

fn puppy_sim_node_num(n,def_f64) {
    if !n {return def_f64;}
    let k=j_kind(n);
    if k==1 {return f64_from_i64(j_value(n));}
    if k==6 {return cad_f64_parse_str(j_encode(n));}
    return def_f64;
}

fn puppy_sim_vec3(arr,out3,dx,dy,dz) {
    store64(out3+0,dx);store64(out3+8,dy);store64(out3+16,dz);
    if !arr || j_kind(arr)!=3 {return 0;}
    let a=pc_first(arr);if !a {return 0;}
    let b=load64(a+24);if !b {return 0;}
    let c=load64(b+24);if !c {return 0;}
    store64(out3+0,puppy_sim_node_num(a,dx));
    store64(out3+8,puppy_sim_node_num(b,dy));
    store64(out3+16,puppy_sim_node_num(c,dz));
    return 1;
}

fn puppy_sim_mat_lookup(name,out_rec) {
    if m_len(name) && cad_mat_lookup(name,out_rec) {return 1;}
    return cad_mat_lookup("Aluminum 6061-T6",out_rec);
}

// Build a synthetic closed box mesh (verts_f64, tris_i64) from [sx, sy, sz] mm.
fn puppy_sim_box_mesh(sx,sy,sz,out_mesh) {
    let v=cad_sim_alloc(8*24);
    let t=cad_sim_alloc(12*24);
    if !v || !t {cad_sim_free(v,192);cad_sim_free(t,288);return 0;}
    let idx=0;let iz=0;
    while iz<2 {
        let z=0;if iz==1 {z=sz;}
        let iy=0;
        while iy<2 {
            let y=0;if iy==1 {y=sy;}
            let ix=0;
            while ix<2 {
                let x=0;if ix==1 {x=sx;}
                store64(v+idx*24+0,x);store64(v+idx*24+8,y);store64(v+idx*24+16,z);
                idx=idx+1;ix=ix+1;
            }
            iy=iy+1;
        }
        iz=iz+1;
    }
    let f=m_take(36*8);let k=0;
    store64(f+k*8,0);k=k+1;store64(f+k*8,2);k=k+1;store64(f+k*8,3);k=k+1;
    store64(f+k*8,0);k=k+1;store64(f+k*8,3);k=k+1;store64(f+k*8,1);k=k+1;
    store64(f+k*8,4);k=k+1;store64(f+k*8,5);k=k+1;store64(f+k*8,7);k=k+1;
    store64(f+k*8,4);k=k+1;store64(f+k*8,7);k=k+1;store64(f+k*8,6);k=k+1;
    store64(f+k*8,0);k=k+1;store64(f+k*8,1);k=k+1;store64(f+k*8,5);k=k+1;
    store64(f+k*8,0);k=k+1;store64(f+k*8,5);k=k+1;store64(f+k*8,4);k=k+1;
    store64(f+k*8,2);k=k+1;store64(f+k*8,6);k=k+1;store64(f+k*8,7);k=k+1;
    store64(f+k*8,2);k=k+1;store64(f+k*8,7);k=k+1;store64(f+k*8,3);k=k+1;
    store64(f+k*8,0);k=k+1;store64(f+k*8,4);k=k+1;store64(f+k*8,6);k=k+1;
    store64(f+k*8,0);k=k+1;store64(f+k*8,6);k=k+1;store64(f+k*8,2);k=k+1;
    store64(f+k*8,1);k=k+1;store64(f+k*8,3);k=k+1;store64(f+k*8,7);k=k+1;
    store64(f+k*8,1);k=k+1;store64(f+k*8,7);k=k+1;store64(f+k*8,5);k=k+1;
    let i=0;while i<36 {store64(t+i*8,load64(f+i*8));i=i+1;}
    store64(out_mesh+0,v);store64(out_mesh+8,8);
    store64(out_mesh+16,t);store64(out_mesh+24,12);
    return 1;
}

// Extract flat f64 mm vertices + i64 triangle indices from the active assembly/part (or named target).
// out_mesh (32 bytes): [verts_f64, nverts, tris_i64, ntris]
fn puppy_sim_extract_mesh(project,asm_name,target_name,out_mesh) {
    store64(out_mesh+0,0);store64(out_mesh+8,0);store64(out_mesh+16,0);store64(out_mesh+24,0);
    let doc=j_parse(j_encode(project));
    let asm=0;
    if m_len(asm_name) {asm=puppy_mass_assembly(doc,asm_name);if cg_error {cg_error=0;}}
    let active=cad_project_item(doc);
    if !asm {asm=active;}
    cg_begin();
    puppy_assembly_report_begin(asm);
    let mesh=0;
    if !cad_project_is_studio(doc) && asm && m_eq(j_string(asm,"type"),"assembly") {
        mesh=cg_tessellate(pc_assembly_bodies(doc,asm));
    }else {mesh=cad_project_mesh(doc);}
    if !mesh || j_get(mesh,"error") {return 0;}
    let jverts=j_get(mesh,"vertices");
    let nv_raw=cg_j_count(jverts);
    if nv_raw<3 {return 0;}
    // Count matching triangles first.
    let nt=0;let parts=j_get(mesh,"parts");let p=pc_first(parts);
    while p {
        let keep=!m_len(target_name) || m_eq(j_string(p,"id"),target_name) || m_eq(j_string(p,"name"),target_name);
        if keep {
            let cnt=cg_j_count(j_get(p,"triangles"));
            nt=nt+cnt/3;
        }
        p=load64(p+24);
    }
    if nt<1 {return 0;}
    let vbuf=cad_sim_alloc(nv_raw*24);
    let tbuf=cad_sim_alloc(nt*24);
    if !vbuf || !tbuf {cad_sim_free(vbuf,nv_raw*24);cad_sim_free(tbuf,nt*24);return 0;}
    let vi=0;let vp=pc_first(jverts);
    while vp && vi<nv_raw {
        let c0=pc_first(vp);let c1=load64(c0+24);let c2=load64(c1+24);
        store64(vbuf+vi*24+0,puppy_sim_node_num(c0,0));
        store64(vbuf+vi*24+8,puppy_sim_node_num(c1,0));
        store64(vbuf+vi*24+16,puppy_sim_node_num(c2,0));
        vi=vi+1;vp=load64(vp+24);
    }
    let ti=0;p=pc_first(parts);
    while p {
        let keep=!m_len(target_name) || m_eq(j_string(p,"id"),target_name) || m_eq(j_string(p,"name"),target_name);
        if keep {
            let tp=pc_first(j_get(p,"triangles"));
            while tp && load64(tp+24) && load64(load64(tp+24)+24) && ti<nt {
                let ia=j_value(tp);tp=load64(tp+24);
                let ib=j_value(tp);tp=load64(tp+24);
                let ic=j_value(tp);tp=load64(tp+24);
                store64(tbuf+(ti*3+0)*8,ia);
                store64(tbuf+(ti*3+1)*8,ib);
                store64(tbuf+(ti*3+2)*8,ic);
                ti=ti+1;
            }
        }
        p=load64(p+24);
    }
    // Compact vertices when filtering to a single target so crash/vox don't allocate unused nodes.
    if m_len(target_name) && ti>0 {
        let vmap=cad_sim_alloc(nv_raw*8);
        let i=0;while i<nv_raw {store64(vmap+i*8,-1);i=i+1;}
        let n_used=0;
        i=0;
        while i<ti*3 {
            let old=load64(tbuf+i*8);
            if old>=0 && old<nv_raw {
                let nu=load64(vmap+old*8);
                if nu<0 {nu=n_used;store64(vmap+old*8,nu);n_used=n_used+1;}
                store64(tbuf+i*8,nu);
            }
            i=i+1;
        }
        let vnew=cad_sim_alloc(n_used*24);
        i=0;
        while i<nv_raw {
            let nu=load64(vmap+i*8);
            if nu>=0 {
                store64(vnew+nu*24+0,load64(vbuf+i*24+0));
                store64(vnew+nu*24+8,load64(vbuf+i*24+8));
                store64(vnew+nu*24+16,load64(vbuf+i*24+16));
            }
            i=i+1;
        }
        cad_sim_free(vbuf,nv_raw*24);cad_sim_free(vmap,nv_raw*8);
        vbuf=vnew;nv_raw=n_used;
    }
    store64(out_mesh+0,vbuf);store64(out_mesh+8,nv_raw);
    store64(out_mesh+16,tbuf);store64(out_mesh+24,ti);
    return 1;
}

// 1. Solid-slab / wall-thickness audit.
fn puppy_sim_shell_audit(project,req) {
    let out=puppy_live_ok();
    cg_j_text(out,"kind","shell_audit");
    let target_wall=puppy_sim_num(req,"targetWallMm",f64_from_i64(3));
    if !f64_gt(target_wall,0) {target_wall=f64_from_i64(3);}
    cg_j_set(out,"targetWallMm",puppy_mass_f64_json(target_wall));
    let asm_name=j_string(req,"assembly");
    let asm=puppy_mass_assembly(project,asm_name);
    if cg_error {cg_error=0;asm=0;}
    puppy_assembly_report_begin(asm);
    let solids=puppy_mass_solids(project,asm,0);
    if !solids || cg_error {return puppy_live_err(cg_error);}

    let recs=cg_array();
    let total_cur=0;let total_save=0;let cand_cnt=0;
    let srec=m_take(200);let ares=m_take(64);
    let is_studio=cad_project_is_studio(project);
    if asm && !is_studio {
        let lookup=j_object();
        let parts=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"part",parts);
        let pi=0;while pi<cg_count(parts) {let pt=cg_at(parts,pi);cg_j_int(lookup,j_string(pt,"id"),pt);pi=pi+1;}
        let inst=pc_first(j_get(j_get(asm,"data"),"instances"));
        while inst {
            if !j_value(j_get(inst,"suppressed")) {
                let iid=j_string(inst,"id");
                let solid=j_integer(solids,iid);
                if solid>0 {
                    let pt=j_integer(lookup,j_string(inst,"partId"));
                    let mat=j_string(inst,"material");
                    if !m_len(mat) {mat=puppy_bom_part_material(pt);}
                    let rho_i=puppy_mass_density(mat);
                    if !rho_i {rho_i=2700;}
                    let z=0;while z<200 {store64(srec+z,0);z=z+8;}
                    store64(srec+0,load64(solid));
                    store64(srec+8,load64(solid+80));
                    store64(srec+40,load64(solid+32));store64(srec+48,load64(solid+40));store64(srec+56,load64(solid+48));
                    store64(srec+64,load64(solid+56));store64(srec+72,load64(solid+64));store64(srec+80,load64(solid+72));
                    store64(srec+160,1);
                    if cad_audit_part(srec,f64_from_i64(rho_i),target_wall,ares) {
                        let cur_kg=load64(ares);let save_kg=load64(ares+32);
                        total_cur=f64_add(total_cur,cur_kg);
                        total_save=f64_add(total_save,save_kg);
                        let is_cand=load64(ares+48);
                        if is_cand {cand_cnt=cand_cnt+1;}
                        let nm=j_string(inst,"name");if !m_len(nm) {nm=iid;}
                        let entry=m_take(40);
                        let o=j_object();
                        cg_j_text(o,"id",iid);cg_j_text(o,"name",nm);cg_j_text(o,"material",mat);
                        cg_j_set(o,"currentMassKg",puppy_mass_f64_json(cur_kg));
                        cg_j_set(o,"effectiveThicknessMm",puppy_mass_f64_json(load64(ares+8)));
                        cg_j_set(o,"fillRatio",puppy_mass_f64_json(load64(ares+16)));
                        cg_j_set(o,"estimatedHollowMassKg",puppy_mass_f64_json(load64(ares+24)));
                        cg_j_set(o,"estimatedSavingsKg",puppy_mass_f64_json(save_kg));
                        cg_j_set(o,"savingsPct",puppy_mass_f64_json(load64(ares+40)));
                        cg_j_set(o,"candidate",j_new(5,is_cand!=0));
                        cg_j_text(o,"recommendation",load64(ares+56));
                        store64(entry,save_kg);store64(entry+8,o);
                        cg_push(recs,entry);
                    }
                }
            }
            inst=load64(inst+24);
        }
    }else {
        let parts=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"part",parts);
        let pi=0;
        while pi<cg_count(parts) {
            let pt=cg_at(parts,pi);let pid=j_string(pt,"id");
            let solid=j_integer(solids,pid);
            if solid>0 {
                let mat=puppy_bom_part_material(pt);
                let rho_i=puppy_mass_density(mat);if !rho_i {rho_i=2700;}
                let z=0;while z<200 {store64(srec+z,0);z=z+8;}
                store64(srec+0,load64(solid));store64(srec+8,load64(solid+80));
                store64(srec+40,load64(solid+32));store64(srec+48,load64(solid+40));store64(srec+56,load64(solid+48));
                store64(srec+64,load64(solid+56));store64(srec+72,load64(solid+64));store64(srec+80,load64(solid+72));
                store64(srec+160,1);
                if cad_audit_part(srec,f64_from_i64(rho_i),target_wall,ares) {
                    let cur_kg=load64(ares);let save_kg=load64(ares+32);
                    total_cur=f64_add(total_cur,cur_kg);total_save=f64_add(total_save,save_kg);
                    let is_cand=load64(ares+48);if is_cand {cand_cnt=cand_cnt+1;}
                    let o=j_object();
                    cg_j_text(o,"id",pid);cg_j_text(o,"name",j_string(pt,"name"));cg_j_text(o,"material",mat);
                    cg_j_set(o,"currentMassKg",puppy_mass_f64_json(cur_kg));
                    cg_j_set(o,"effectiveThicknessMm",puppy_mass_f64_json(load64(ares+8)));
                    cg_j_set(o,"fillRatio",puppy_mass_f64_json(load64(ares+16)));
                    cg_j_set(o,"estimatedHollowMassKg",puppy_mass_f64_json(load64(ares+24)));
                    cg_j_set(o,"estimatedSavingsKg",puppy_mass_f64_json(save_kg));
                    cg_j_set(o,"savingsPct",puppy_mass_f64_json(load64(ares+40)));
                    cg_j_set(o,"candidate",j_new(5,is_cand!=0));
                    cg_j_text(o,"recommendation",load64(ares+56));
                    let entry=m_take(16);store64(entry,save_kg);store64(entry+8,o);
                    cg_push(recs,entry);
                }
            }
            pi=pi+1;
        }
    }
    // Emit candidates sorted by descending estimatedSavingsKg.
    let cands=j_array();let rc=cg_count(recs);
    let used=m_take(rc+1);gui__zero(used,rc+1);
    let picked=0;
    while picked<rc {
        let best=-1;let best_s=0;let i=0;
        while i<rc {
            if !load8(used+i) {
                let sv=load64(cg_at(recs,i));
                if best<0 || f64_gt(sv,best_s) {best=i;best_s=sv;}
            }
            i=i+1;
        }
        store8(used+best,1);
        j_add(cands,0,load64(cg_at(recs,best)+8));
        picked=picked+1;
    }
    let save_pct=0;
    if f64_gt(total_cur,0) {save_pct=f64_mul(f64_div(total_save,total_cur),f64_from_i64(100));}
    cg_j_set(out,"totalCurrentMassKg",puppy_mass_f64_json(total_cur));
    cg_j_set(out,"estimatedSavingsKg",puppy_mass_f64_json(total_save));
    cg_j_set(out,"estimatedSavingsPct",puppy_mass_f64_json(save_pct));
    cg_j_int(out,"candidateCount",cand_cnt);
    j_add(out,"candidates",cands);
    return out;
}

// 2. 2D Cross-section properties.
fn puppy_sim_section_props(req) {
    let out=puppy_live_ok();
    cg_j_text(out,"kind","section_props");
    let sec=cad_sim_alloc(160);
    let prof=j_string(req,"profile");
    let ok=0;
    if j_get(req,"loops") && j_kind(j_get(req,"loops"))==3 {
        let jloops=j_get(req,"loops");
        let nloops=cg_j_count(jloops);
        let lbuf=cad_sim_alloc(nloops*16);
        let l=0;let jl=pc_first(jloops);
        while jl && l<nloops {
            let npts=cg_j_count(jl);
            let pts=cad_sim_alloc(npts*16);
            let i=0;let jp=pc_first(jl);
            while jp && i<npts {
                let x0=pc_first(jp);let y0=0;if x0 {y0=load64(x0+24);}
                store64(pts+i*16+0,puppy_sim_node_num(x0,0));
                store64(pts+i*16+8,puppy_sim_node_num(y0,0));
                i=i+1;jp=load64(jp+24);
            }
            store64(lbuf+l*16+0,npts);store64(lbuf+l*16+8,pts);
            l=l+1;jl=load64(jl+24);
        }
        ok=cad_sec_from_loops(lbuf,nloops,sec);
        l=0;
        while l<nloops {cad_sim_free(load64(lbuf+l*16+8),load64(lbuf+l*16)*16);l=l+1;}
        cad_sim_free(lbuf,nloops*16);
    }else {
        if !m_len(prof) {prof="hollow_rect";}
        let w=puppy_sim_num(req,"widthMm",f64_from_i64(80));
        let h=puppy_sim_num(req,"heightMm",f64_from_i64(120));
        let t=puppy_sim_num(req,"wallMm",f64_from_i64(3));
        if m_eq(prof,"round_tube") {ok=cad_sec_round_tube(puppy_sim_num(req,"odMm",w),t,sec);}
        else if m_eq(prof,"i_beam") {ok=cad_sec_i_beam(w,h,puppy_sim_num(req,"flangeMm",t),puppy_sim_num(req,"webMm",t),sec);}
        else if m_eq(prof,"c_channel") {ok=cad_sec_c_channel(w,h,t,sec);}
        else if m_eq(prof,"solid_rect") {ok=cad_sec_solid_rect(w,h,sec);}
        else if m_eq(prof,"solid_circle") {ok=cad_sec_solid_circle(puppy_sim_num(req,"odMm",w),sec);}
        else {ok=cad_sec_hollow_rect(w,h,t,sec);}
    }
    if !ok {cad_sim_free(sec,160);return puppy_live_err("Invalid cross-section profile");}
    let mat=m_take(64);
    puppy_sim_mat_lookup(j_string(req,"material"),mat);
    let area=load64(sec+0);
    let kg_per_m=f64_mul(f64_mul(area,load64(mat)),cad_f64_pow10(-6));
    cg_j_set(out,"areaMm2",puppy_mass_f64_json(area));
    let cen=j_array();j_add(cen,0,puppy_mass_f64_json(load64(sec+8)));j_add(cen,0,puppy_mass_f64_json(load64(sec+16)));
    j_add(out,"centroidMm",cen);
    cg_j_set(out,"IxxMm4",puppy_mass_f64_json(load64(sec+24)));
    cg_j_set(out,"IyyMm4",puppy_mass_f64_json(load64(sec+32)));
    cg_j_set(out,"IxyMm4",puppy_mass_f64_json(load64(sec+40)));
    cg_j_set(out,"I1Mm4",puppy_mass_f64_json(load64(sec+48)));
    cg_j_set(out,"I2Mm4",puppy_mass_f64_json(load64(sec+56)));
    cg_j_set(out,"ZxMm3",puppy_mass_f64_json(load64(sec+72)));
    cg_j_set(out,"ZyMm3",puppy_mass_f64_json(load64(sec+80)));
    cg_j_set(out,"JMm4",puppy_mass_f64_json(load64(sec+88)));
    cg_j_set(out,"perimeterOuterMm",puppy_mass_f64_json(load64(sec+96)));
    cg_j_set(out,"massKgPerM",puppy_mass_f64_json(kg_per_m));
    cad_sim_free(sec,160);
    return out;
}

// Helper: find extreme chassis corner nodes [fL, fR, rL, rR] on a beam model.
fn puppy_sim_pick_corners(bm,out4) {
    let nn=load64(bm);let xyz=load64(bm+32);
    let fl=0;let fr=0;let rl=0;let rr=0;
    let s_fl=0;let s_fr=0;let s_rl=0;let s_rr=0;
    let i=0;
    while i<nn {
        let x=load64(xyz+i*24);let y=load64(xyz+i*24+8);
        let vf_l=f64_add(x,y);let vf_r=f64_sub(x,y);
        let vr_l=f64_sub(y,x);let vr_r=cad_f64_neg(f64_add(x,y));
        if i==0 || f64_gt(vf_l,s_fl) {s_fl=vf_l;fl=i;}
        if i==0 || f64_gt(vf_r,s_fr) {s_fr=vf_r;fr=i;}
        if i==0 || f64_gt(vr_l,s_rl) {s_rl=vr_l;rl=i;}
        if i==0 || f64_gt(vr_r,s_rr) {s_rr=vr_r;rr=i;}
        i=i+1;
    }
    store64(out4+0,fl);store64(out4+8,fr);store64(out4+16,rl);store64(out4+24,rr);
    return 1;
}

// Auto-extract primary connected spaceframe from assembly solids (returns beam model, part_names array, corner4).
fn puppy_sim_auto_beam_model(project,req,names_out,corners_out,meta_out) {
    let asm_name=j_string(req,"assembly");
    let asm=puppy_mass_assembly(project,asm_name);
    if cg_error {cg_error=0;asm=0;}
    if !asm || cad_project_is_studio(project) {return 0;}
    puppy_assembly_report_begin(asm);
    let solids=puppy_mass_solids(project,asm,0);
    if !solids || cg_error {return 0;}
    let lookup=j_object();
    let parts=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"part",parts);
    let pi=0;while pi<cg_count(parts) {let pt=cg_at(parts,pi);cg_j_int(lookup,j_string(pt,"id"),pt);pi=pi+1;}
    // Collect valid closed parts into temp array.
    let raw_cnt=0;
    let inst=pc_first(j_get(j_get(asm,"data"),"instances"));
    while inst {
        if !j_value(j_get(inst,"suppressed")) && j_integer(solids,j_string(inst,"id"))>0 {raw_cnt=raw_cnt+1;}
        inst=load64(inst+24);
    }
    if raw_cnt<2 {return 0;}
    let pbuf=cad_sim_alloc(raw_cnt*88);
    let raw_ids=cg_array();let raw_names=cg_array();
    let mat=m_take(64);
    let n=0;inst=pc_first(j_get(j_get(asm,"data"),"instances"));
    while inst && n<raw_cnt {
        if !j_value(j_get(inst,"suppressed")) {
            let iid=j_string(inst,"id");
            let solid=j_integer(solids,iid);
            if solid>0 {
                let pt=j_integer(lookup,j_string(inst,"partId"));
                let mn=j_string(inst,"material");if !m_len(mn) {mn=puppy_bom_part_material(pt);}
                puppy_sim_mat_lookup(mn,mat);
                let E=load64(mat+8);let nu=load64(mat+16);
                let G=f64_div(E,f64_mul(cad_f64_two(),f64_add(cad_f64_one(),nu)));
                let p=pbuf+n*88;
                store64(p+0,load64(solid+32));store64(p+8,load64(solid+40));store64(p+16,load64(solid+48));
                store64(p+24,load64(solid+56));store64(p+32,load64(solid+64));store64(p+40,load64(solid+72));
                store64(p+48,load64(solid+0));
                store64(p+56,E);store64(p+64,G);store64(p+72,load64(mat+24));store64(p+80,load64(mat+0));
                cg_push(raw_ids,iid);
                let nm=j_string(inst,"name");if !m_len(nm) {nm=iid;}
                cg_push(raw_names,nm);
                n=n+1;
            }
        }
        inst=load64(inst+24);
    }
    let snap=puppy_sim_num(req,"snapMm",f64_from_i64(220));
    let raw_bm=cad_beam_from_parts(pbuf,n,snap);
    if !raw_bm || load64(raw_bm+16)<2 {
        cad_sim_free(pbuf,raw_cnt*88);if raw_bm {cad_beam_model_free(raw_bm);}return 0;
    }
    // Extract largest connected component via BFS so floating brackets never make K singular.
    let nn=load64(raw_bm);let ne=load64(raw_bm+16);let elems=load64(raw_bm+56);
    let comp=cad_sim_alloc(nn*8);let q=cad_sim_alloc(nn*8);
    let i=0;while i<nn {store64(comp+i*8,-1);i=i+1;}
    let best_c=0;let best_sz=0;let cid=0;
    let seed=0;
    while seed<nn {
        if load64(comp+seed*8)<0 {
            let head=0;let tail=0;store64(q+tail*8,seed);tail=tail+1;store64(comp+seed*8,cid);
            while head<tail {
                let u=load64(q+head*8);head=head+1;
                let ei=0;
                while ei<ne {
                    let e=elems+ei*128;let a=load64(e);let b=load64(e+8);
                    if a==u && load64(comp+b*8)<0 {store64(comp+b*8,cid);store64(q+tail*8,b);tail=tail+1;}
                    else if b==u && load64(comp+a*8)<0 {store64(comp+a*8,cid);store64(q+tail*8,a);tail=tail+1;}
                    ei=ei+1;
                }
            }
            if tail>best_sz {best_sz=tail;best_c=cid;}
            cid=cid+1;
        }
        seed=seed+1;
    }
    let nmap=cad_sim_alloc(nn*8);i=0;while i<nn {store64(nmap+i*8,-1);i=i+1;}
    let bm=cad_beam_model_new(best_sz+2,ne+2);
    let xyz=load64(raw_bm+32);
    i=0;
    while i<nn {
        if load64(comp+i*8)==best_c {
            let nid=cad_beam_add_node(bm,load64(xyz+i*24),load64(xyz+i*24+8),load64(xyz+i*24+16));
            store64(nmap+i*8,nid);
        }
        i=i+1;
    }
    let ne_kept=0;let sec_tmp=cad_sim_alloc(160);
    let ei=0;
    while ei<ne {
        let e=elems+ei*128;let a=load64(e);let b=load64(e+8);
        if load64(comp+a*8)==best_c && load64(comp+b*8)==best_c {
            let na=load64(nmap+a*8);let nb=load64(nmap+b*8);
            let gid=load64(e+120);
            let d=load64(bm+56)+ne_kept*128;
            let z=0;while z<128 {store64(d+z,load64(e+z));z=z+8;}
            store64(d+0,na);store64(d+8,nb);
            if names_out {
                let rec=m_take(24);
                store64(rec,cg_at(raw_ids,gid));store64(rec+8,cg_at(raw_names,gid));store64(rec+16,gid);
                cg_push(names_out,rec);
            }
            ne_kept=ne_kept+1;
        }
        ei=ei+1;
    }
    store64(bm+16,ne_kept);
    cad_sim_free(sec_tmp,160);cad_sim_free(comp,nn*8);cad_sim_free(q,nn*8);cad_sim_free(nmap,nn*8);
    cad_beam_model_free(raw_bm);
    if meta_out {store64(meta_out,pbuf);store64(meta_out+8,raw_cnt);store64(meta_out+16,ne-ne_kept);}
    else {cad_sim_free(pbuf,raw_cnt*88);}
    puppy_sim_pick_corners(bm,corners_out);
    // Default gravity + rear supports so direct solve works immediately.
    cad_beam_set_fix(bm,load64(corners_out+16),63);
    cad_beam_set_fix(bm,load64(corners_out+24),63);
    cad_beam_add_gravity(bm,0,0,cad_f64_neg(cad_f64_frac(980665,100000)));
    return bm;
}

// Build explicit beam model from JSON {"nodes":[[x,y,z]...], "elements":[...], "supports":[...], "loads":[...]}.
fn puppy_sim_json_beam_model(model_obj,corners_out,names_out) {
    let jnodes=j_get(model_obj,"nodes");let jelems=j_get(model_obj,"elements");
    let nn=cg_j_count(jnodes);let ne=cg_j_count(jelems);
    if nn<2 || ne<1 {return 0;}
    let bm=cad_beam_model_new(nn+2,ne+2);
    let np=pc_first(jnodes);
    while np {
        let p=m_take(24);puppy_sim_vec3(np,p,0,0,0);
        cad_beam_add_node(bm,load64(p),load64(p+8),load64(p+16));
        np=load64(np+24);
    }
    let sec=cad_sim_alloc(160);let mat=m_take(64);
    let ep=pc_first(jelems);let eidx=0;
    while ep {
        let n0=j_integer(ep,"n0");let n1=j_integer(ep,"n1");
        puppy_sim_mat_lookup(j_string(ep,"material"),mat);
        let E=puppy_sim_num(ep,"E_mpa",load64(mat+8));
        let nu=load64(mat+16);
        let G=puppy_sim_num(ep,"G_mpa",f64_div(E,f64_mul(cad_f64_two(),f64_add(cad_f64_one(),nu))));
        let sy=puppy_sim_num(ep,"yield_mpa",load64(mat+24));
        let rho=puppy_sim_num(ep,"rho_kg_m3",load64(mat+0));
        let pk=j_string(ep,"profile");if !m_len(pk) {pk="hollow_rect";}
        let w=puppy_sim_num(ep,"widthMm",f64_from_i64(80));
        let h=puppy_sim_num(ep,"heightMm",f64_from_i64(80));
        let t=puppy_sim_num(ep,"wallMm",f64_from_i64(3));
        let ok=0;
        if m_eq(pk,"round_tube") {ok=cad_sec_round_tube(puppy_sim_num(ep,"odMm",w),t,sec);}
        else if m_eq(pk,"solid_rect") {ok=cad_sec_solid_rect(w,h,sec);}
        else {ok=cad_sec_hollow_rect(w,h,t,sec);}
        if ok {
            cad_beam_add_elem(bm,n0,n1,E,G,sec,sy,rho,j_integer(ep,"group"));
            if names_out {
                let rec=m_take(24);let nm=j_string(ep,"name");if !m_len(nm) {nm=m_cat("elem-",m_int(eidx));}
                store64(rec,nm);store64(rec+8,nm);store64(rec+16,eidx);cg_push(names_out,rec);
            }
        }
        eidx=eidx+1;ep=load64(ep+24);
    }
    cad_sim_free(sec,160);
    let sp=pc_first(j_get(model_obj,"supports"));
    while sp {
        let mask=j_integer(sp,"mask");if !mask {mask=63;}
        cad_beam_set_fix(bm,j_integer(sp,"node"),mask);
        sp=load64(sp+24);
    }
    let lp=pc_first(j_get(model_obj,"loads"));
    while lp {
        let nid=j_integer(lp,"node");
        if j_get(lp,"fx") {cad_beam_add_load(bm,nid,0,puppy_sim_num(lp,"fx",0));}
        if j_get(lp,"fy") {cad_beam_add_load(bm,nid,1,puppy_sim_num(lp,"fy",0));}
        if j_get(lp,"fz") {cad_beam_add_load(bm,nid,2,puppy_sim_num(lp,"fz",0));}
        if j_get(lp,"mx") {cad_beam_add_load(bm,nid,3,puppy_sim_num(lp,"mx",0));}
        if j_get(lp,"my") {cad_beam_add_load(bm,nid,4,puppy_sim_num(lp,"my",0));}
        if j_get(lp,"mz") {cad_beam_add_load(bm,nid,5,puppy_sim_num(lp,"mz",0));}
        lp=load64(lp+24);
    }
    let tn=j_get(model_obj,"torsionNodes");
    if tn && cg_j_count(tn)>=4 {
        let p0=pc_first(tn);let p1=load64(p0+24);let p2=load64(p1+24);let p3=load64(p2+24);
        store64(corners_out+0,j_value(p0));store64(corners_out+8,j_value(p1));
        store64(corners_out+16,j_value(p2));store64(corners_out+24,j_value(p3));
    }else {puppy_sim_pick_corners(bm,corners_out);}
    return bm;
}

// 3. 3D Spaceframe Beam FEA + Torsional Stiffness + Joint Margins.
fn puppy_sim_beam_fea(project,req) {
    let corners=m_take(32);let names=cg_array();let meta=m_take(24);
    store64(meta,0);store64(meta+8,0);store64(meta+16,0);
    let bm=0;
    if j_get(req,"model") {bm=puppy_sim_json_beam_model(j_get(req,"model"),corners,names);}
    else {bm=puppy_sim_auto_beam_model(project,req,names,corners,meta);}
    if load64(meta) {cad_sim_free(load64(meta),load64(meta+8)*88);}
    if !bm {return puppy_live_err("Could not build spaceframe beam model");}
    let res=cad_sim_alloc(88);
    let ok=cad_beam_solve(bm,res);
    let kt_res=cad_sim_alloc(88);
    let kt=cad_beam_torsional_stiffness(bm,load64(corners+0),load64(corners+8),
        load64(corners+16),load64(corners+24),f64_from_i64(1000),kt_res);
    cad_beam_free_result_n(kt_res,load64(bm+16));cad_sim_free(kt_res,88);
    let out=puppy_live_ok();
    cg_j_text(out,"kind","beam_fea");
    cg_j_set(out,"converged",j_new(5,ok!=0));
    cg_j_int(out,"nodeCount",load64(bm));
    cg_j_int(out,"elementCount",load64(bm+16));
    if load64(meta+16)>0 {cg_j_int(out,"skippedDisconnected",load64(meta+16));}
    if ok {
        cg_j_set(out,"totalMassKg",puppy_mass_f64_json(load64(res+8)));
        cg_j_set(out,"torsionalStiffnessNmPerDeg",puppy_mass_f64_json(kt));
        cg_j_set(out,"maxDisplacementMm",puppy_mass_f64_json(load64(res+16)));
        cg_j_set(out,"maxStressMpa",puppy_mass_f64_json(load64(res+24)));
        cg_j_set(out,"minSafetyFactor",puppy_mass_f64_json(load64(res+32)));
        cg_j_set(out,"minBucklingFactor",puppy_mass_f64_json(load64(res+40)));
        cg_j_set(out,"complianceNmm",puppy_mass_f64_json(load64(res+48)));
        let earr=j_array();let er_base=load64(res+64);let ne=load64(bm+16);let i=0;
        while i<ne {
            let er=er_base+i*80;let eo=j_object();
            let rec=cg_at(names,i);
            if rec {cg_j_text(eo,"id",load64(rec));cg_j_text(eo,"name",load64(rec+8));}
            cg_j_set(eo,"axialForceN",puppy_mass_f64_json(load64(er+0)));
            cg_j_set(eo,"vonMisesMpa",puppy_mass_f64_json(load64(er+48)));
            cg_j_set(eo,"safetyFactor",puppy_mass_f64_json(load64(er+56)));
            cg_j_set(eo,"bucklingFactor",puppy_mass_f64_json(load64(er+64)));
            j_add(earr,0,eo);i=i+1;
        }
        j_add(out,"elements",earr);
        cad_beam_free_result_n(res,ne);
    }
    // Optional joint margin checks passed inside req.joints or model.joints.
    let jlist=j_get(req,"joints");
    if !jlist && j_get(req,"model") {jlist=j_get(j_get(req,"model"),"joints");}
    if jlist {
        let jout=j_array();let jres=m_take(48);let jp=pc_first(jlist);
        while jp {
            let jk=j_string(jp,"kind");let jo=j_object();cg_j_text(jo,"kind",jk);
            if m_eq(jk,"weld") {
                cad_joint_check_weld(puppy_sim_num(jp,"axialN",0),puppy_sim_num(jp,"shearN",0),
                    puppy_sim_num(jp,"momentNmm",0),puppy_sim_num(jp,"throatMm",f64_from_i64(4)),
                    puppy_sim_num(jp,"lengthMm",f64_from_i64(100)),puppy_sim_num(jp,"allowMpa",f64_from_i64(150)),jres);
                cg_j_set(jo,"safetyFactor",puppy_mass_f64_json(load64(jres+24)));
                cg_j_set(jo,"passed",j_new(5,load64(jres+32)!=0));
            }else if m_eq(jk,"adhesive") {
                cad_joint_check_adhesive(puppy_sim_num(jp,"shearN",0),puppy_sim_num(jp,"peelN",0),
                    puppy_sim_num(jp,"areaMm2",f64_from_i64(1000)),puppy_sim_num(jp,"tauAllowMpa",f64_from_i64(12)),
                    puppy_sim_num(jp,"peelAllowMpa",f64_from_i64(4)),jres);
                cg_j_set(jo,"safetyFactor",puppy_mass_f64_json(load64(jres+16)));
                cg_j_set(jo,"passed",j_new(5,load64(jres+24)!=0));
            }else {
                let nb=j_integer(jp,"count");if nb<1 {nb=1;}
                let ns=j_integer(jp,"shearPlanes");if ns<1 {ns=1;}
                cad_joint_check_bolt(puppy_sim_num(jp,"axialN",0),puppy_sim_num(jp,"shearN",0),
                    puppy_sim_num(jp,"boltDiaMm",f64_from_i64(10)),puppy_sim_num(jp,"proofMpa",f64_from_i64(600)),
                    nb,ns,puppy_sim_num(jp,"plateThickMm",f64_from_i64(6)),puppy_sim_num(jp,"plateYieldMpa",f64_from_i64(276)),jres);
                cg_j_set(jo,"safetyFactor",puppy_mass_f64_json(load64(jres+32)));
                cg_j_set(jo,"passed",j_new(5,load64(jres+40)!=0));
            }
            j_add(jout,0,jo);jp=load64(jp+24);
        }
        j_add(out,"joints",jout);
    }
    cad_sim_free(res,88);cad_beam_model_free(bm);
    return out;
}

// 4. Parametric Spaceframe Sizing Optimizer.
fn puppy_sim_size_opt(project,req) {
    let corners=m_take(32);let names=cg_array();let meta=m_take(24);
    store64(meta,0);store64(meta+8,0);store64(meta+16,0);
    let bm=0;
    if j_get(req,"model") {bm=puppy_sim_json_beam_model(j_get(req,"model"),corners,names);}
    else {bm=puppy_sim_auto_beam_model(project,req,names,corners,meta);}
    if !bm {
        if load64(meta) {cad_sim_free(load64(meta),load64(meta+8)*88);}
        return puppy_live_err("Could not build beam model for sizing optimization");
    }
    let min_wall=puppy_sim_num(req,"minWallMm",cad_f64_two());
    let max_wall=puppy_sim_num(req,"maxWallMm",f64_from_i64(10));
    let init_wall=puppy_sim_num(req,"initWallMm",f64_from_i64(6));
    let jgroups=j_get(req,"groups");
    let ng=0;let gbuf=0;
    if jgroups && cg_j_count(jgroups)>0 {
        ng=cg_j_count(jgroups);
        gbuf=cad_sim_alloc(ng*72);
        let i=0;let gp=pc_first(jgroups);
        while gp && i<ng {
            let g=gbuf+i*72;
            let pk=0;if m_eq(j_string(gp,"profile"),"round_tube") {pk=1;}
            store64(g+0,pk);
            store64(g+8,puppy_sim_num(gp,"widthMm",puppy_sim_num(gp,"odMm",f64_from_i64(80))));
            store64(g+16,puppy_sim_num(gp,"heightMm",f64_from_i64(80)));
            store64(g+24,puppy_sim_num(gp,"initWallMm",init_wall));
            store64(g+32,puppy_sim_num(gp,"minWallMm",min_wall));
            store64(g+40,puppy_sim_num(gp,"maxWallMm",max_wall));
            i=i+1;gp=load64(gp+24);
        }
    }else {
        // Assign one sizing group per beam member inferred from its bounding box.
        let ne=load64(bm+16);let elems=load64(bm+56);
        ng=ne;gbuf=cad_sim_alloc(ng*72);
        let pbuf=load64(meta);let raw_cnt=load64(meta+8);
        let i=0;
        while i<ne {
            let e=elems+i*128;let gid_orig=load64(e+120);
            let w=f64_from_i64(80);let h=f64_from_i64(80);
            if pbuf && gid_orig>=0 && gid_orig<raw_cnt {
                let pb=pbuf+gid_orig*88;
                let dx=f64_sub(load64(pb+24),load64(pb+0));
                let dy=f64_sub(load64(pb+32),load64(pb+8));
                let dz=f64_sub(load64(pb+40),load64(pb+16));
                w=dy;h=dz;
                if f64_gt(dy,dx) && f64_ge(dy,dz) {w=dx;h=dz;}
                else if f64_gt(dz,dx) {w=dx;h=dy;}
            }
            let max_t=cad_f64_min(max_wall,f64_mul(cad_f64_min(w,h),cad_f64_frac(4,10)));
            let min_t=cad_f64_min(min_wall,f64_mul(max_t,cad_f64_half()));
            let ini_t=cad_f64_clamp(init_wall,min_t,max_t);
            let g=gbuf+i*72;
            store64(g+0,0);store64(g+8,w);store64(g+16,h);
            store64(g+24,ini_t);store64(g+32,min_t);store64(g+40,max_t);
            store64(e+120,i);
            i=i+1;
        }
    }
    if load64(meta) {cad_sim_free(load64(meta),load64(meta+8)*88);}
    let spec=cad_sim_alloc(72);let sres=cad_sim_alloc(64);
    store64(spec+0,puppy_sim_num(req,"minSafetyFactor",cad_f64_two()));
    store64(spec+8,puppy_sim_num(req,"minBucklingFactor",cad_f64_frac(25,10)));
    store64(spec+16,puppy_sim_num(req,"minTorsionalStiffnessNmPerDeg",0));
    store64(spec+24,puppy_sim_num(req,"maxDisplacementMm",0));
    let mi=j_integer(req,"maxIter");if mi<1 {mi=20;}
    store64(spec+32,mi);
    store64(spec+40,load64(corners+0));store64(spec+48,load64(corners+8));
    store64(spec+56,load64(corners+16));store64(spec+64,load64(corners+24));
    let ok=cad_sopt_run(bm,gbuf,ng,spec,sres);
    let out=puppy_live_ok();
    cg_j_text(out,"kind","size_opt");
    cg_j_set(out,"feasible",j_new(5,ok && load64(sres+0)!=0));
    cg_j_set(out,"baselineMassKg",puppy_mass_f64_json(load64(sres+8)));
    cg_j_set(out,"optimizedMassKg",puppy_mass_f64_json(load64(sres+16)));
    cg_j_set(out,"massSavedKg",puppy_mass_f64_json(f64_sub(load64(sres+8),load64(sres+16))));
    cg_j_set(out,"massSavedPct",puppy_mass_f64_json(load64(sres+24)));
    cg_j_set(out,"finalTorsionalStiffnessNmPerDeg",puppy_mass_f64_json(load64(sres+32)));
    cg_j_set(out,"finalMinSafetyFactor",puppy_mass_f64_json(load64(sres+40)));
    cg_j_set(out,"finalMinBucklingFactor",puppy_mass_f64_json(load64(sres+48)));
    cg_j_int(out,"iterations",load64(sres+56));
    let ga=j_array();let i=0;
    while i<ng && i<64 {
        let g=gbuf+i*72;let go=j_object();
        let rec=cg_at(names,i);if rec {cg_j_text(go,"name",load64(rec+8));}
        cg_j_set(go,"initWallMm",puppy_mass_f64_json(load64(g+24)));
        cg_j_set(go,"optWallMm",puppy_mass_f64_json(load64(g+48)));
        j_add(ga,0,go);i=i+1;
    }
    j_add(out,"groups",ga);
    cad_sim_free(gbuf,ng*72);cad_sim_free(spec,72);cad_sim_free(sres,64);cad_beam_model_free(bm);
    return out;
}

// Helper: tag default cantilever BCs (min-X fixed, max-X force) or explicit supports[]/loads[] boxes.
fn puppy_sim_apply_vox_bcs(vg,req,fixed_u8,F_vec) {
    let lo=m_take(24);let hi=m_take(24);
    let nx=load64(vg+0);let ny=load64(vg+8);let nz=load64(vg+16);
    let h=load64(vg+48);
    let ox=load64(vg+24);let oy=load64(vg+32);let oz=load64(vg+40);
    let jsup=j_get(req,"supports");
    if jsup && cg_j_count(jsup)>0 {
        let sp=pc_first(jsup);
        while sp {
            puppy_sim_vec3(j_get(sp,"minMm"),lo,ox,oy,oz);
            puppy_sim_vec3(j_get(sp,"maxMm"),hi,f64_add(ox,h),f64_add(oy,f64_mul(f64_from_i64(ny),h)),f64_add(oz,f64_mul(f64_from_i64(nz),h)));
            cad_vox_tag_box(vg,lo,hi,3);sp=load64(sp+24);
        }
    }else {
        store64(lo+0,ox);store64(lo+8,oy);store64(lo+16,oz);
        store64(hi+0,f64_add(ox,f64_mul(h,cad_f64_frac(11,10))));
        store64(hi+8,f64_add(oy,f64_mul(f64_from_i64(ny),h)));
        store64(hi+16,f64_add(oz,f64_mul(f64_from_i64(nz),h)));
        cad_vox_tag_box(vg,lo,hi,3);
    }
    let jkeep=j_get(req,"keepIn");
    if jkeep {
        let kp=pc_first(jkeep);
        while kp {
            puppy_sim_vec3(j_get(kp,"minMm"),lo,ox,oy,oz);
            puppy_sim_vec3(j_get(kp,"maxMm"),hi,ox,oy,oz);
            cad_vox_tag_box(vg,lo,hi,1);kp=load64(kp+24);
        }
    }
    let jload=j_get(req,"loads");
    let fx=0;let fy=0;let fz=puppy_sim_num(req,"loadForceN",f64_from_i64(-1000));
    if jload && cg_j_count(jload)>0 {
        let lp=pc_first(jload);
        if lp {
            puppy_sim_vec3(j_get(lp,"minMm"),lo,f64_add(ox,f64_mul(f64_from_i64(nx-1),h)),oy,oz);
            puppy_sim_vec3(j_get(lp,"maxMm"),hi,f64_add(ox,f64_mul(f64_from_i64(nx),h)),
                f64_add(oy,f64_mul(f64_from_i64(ny),h)),f64_add(oz,f64_mul(f64_from_i64(nz),h)));
            cad_vox_tag_box(vg,lo,hi,5);
            let fv=m_take(24);puppy_sim_vec3(j_get(lp,"forceN"),fv,0,0,fz);
            fx=load64(fv);fy=load64(fv+8);fz=load64(fv+16);
        }
    }else {
        store64(lo+0,f64_add(ox,f64_mul(f64_sub(f64_from_i64(nx),cad_f64_frac(11,10)),h)));
        store64(lo+8,oy);store64(lo+16,oz);
        store64(hi+0,f64_add(ox,f64_mul(f64_from_i64(nx),h)));
        store64(hi+8,f64_add(oy,f64_mul(f64_from_i64(ny),h)));
        store64(hi+16,f64_add(oz,f64_mul(f64_from_i64(nz),h)));
        cad_vox_tag_box(vg,lo,hi,5);
    }
    return cad_sfea_bcs_from_roles(vg,fixed_u8,F_vec,fx,fy,fz);
}

// 5. 3D H8 Solid FEA.
fn puppy_sim_solid_fea(project,req) {
    let res_n=j_integer(req,"resolution");if res_n<4 {res_n=14;}if res_n>28 {res_n=28;}
    let mesh=cad_sim_alloc(32);
    let ok_m=0;
    if j_get(req,"boxMm") {
        let sz=m_take(24);puppy_sim_vec3(j_get(req,"boxMm"),sz,f64_from_i64(160),f64_from_i64(40),f64_from_i64(40));
        ok_m=puppy_sim_box_mesh(load64(sz),load64(sz+8),load64(sz+16),mesh);
    }else {
        ok_m=puppy_sim_extract_mesh(project,j_string(req,"assembly"),j_string(req,"target"),mesh);
    }
    if !ok_m {cad_sim_free(mesh,32);return puppy_live_err("Could not extract mesh for solid FEA");}
    let vg=cad_vox_from_triangles(load64(mesh),load64(mesh+8),load64(mesh+16),load64(mesh+24),res_n,0);
    cad_vox_free_mesh(mesh);cad_sim_free(mesh,32);
    if !vg {return puppy_live_err("Voxelization failed");}
    let mat=m_take(64);puppy_sim_mat_lookup(j_string(req,"material"),mat);
    let E=load64(mat+8);let nu=load64(mat+16);let sy=load64(mat+24);
    let ndof=(load64(vg)+1)*(load64(vg+8)+1)*(load64(vg+16)+1)*3;
    let fixed=cad_sim_alloc(ndof+8);let F=cad_sim_alloc(ndof*8);let u=cad_sim_alloc(ndof*8);
    puppy_sim_apply_vox_bcs(vg,req,fixed,F);
    let ke=cad_sim_alloc(576*8);let comp_ptr=cad_sim_alloc(8);let sum=cad_sim_alloc(48);
    cad_sfea_build_ke(nu,ke);
    let iters=cad_sfea_solve(vg,ke,E,fixed,F,u,1500,cad_f64_pow10(-5),1,cad_f64_pow10(-6),comp_ptr);
    let out=puppy_live_ok();cg_j_text(out,"kind","solid_fea");
    cg_j_set(out,"converged",j_new(5,iters>0));
    cg_j_set(out,"voxelPitchMm",puppy_mass_f64_json(load64(vg+48)));
    cg_j_int(out,"pcgIterations",iters);
    if iters>0 {
        cad_sfea_stress(vg,E,nu,sy,u,0,sum);
        cg_j_set(out,"complianceNmm",puppy_mass_f64_json(load64(comp_ptr)));
        cg_j_set(out,"maxDisplacementMm",puppy_mass_f64_json(load64(sum+0)));
        cg_j_set(out,"maxVonMisesMpa",puppy_mass_f64_json(load64(sum+8)));
        cg_j_set(out,"minSafetyFactor",puppy_mass_f64_json(load64(sum+16)));
        cg_j_int(out,"activeVoxels",load64(sum+24));
    }
    cad_sim_free(fixed,ndof+8);cad_sim_free(F,ndof*8);cad_sim_free(u,ndof*8);
    cad_sim_free(ke,576*8);cad_sim_free(comp_ptr,8);cad_sim_free(sum,48);
    cad_vox_free(vg);
    return out;
}

// 6. 3D SIMP Topology Optimization.
fn puppy_sim_topo_opt(project,req) {
    let res_n=j_integer(req,"resolution");if res_n<4 {res_n=12;}if res_n>22 {res_n=22;}
    let vf=puppy_sim_num(req,"volumeFraction",cad_f64_frac(4,10));
    let rmin=puppy_sim_num(req,"filterRadius",cad_f64_frac(15,10));
    let max_it=j_integer(req,"maxIter");if max_it<1 {max_it=14;}
    let mesh=cad_sim_alloc(32);let ok_m=0;
    if j_get(req,"boxMm") {
        let sz=m_take(24);puppy_sim_vec3(j_get(req,"boxMm"),sz,f64_from_i64(120),f64_from_i64(40),f64_from_i64(60));
        ok_m=puppy_sim_box_mesh(load64(sz),load64(sz+8),load64(sz+16),mesh);
    }else {
        ok_m=puppy_sim_extract_mesh(project,j_string(req,"assembly"),j_string(req,"target"),mesh);
    }
    if !ok_m {cad_sim_free(mesh,32);return puppy_live_err("Could not extract design domain mesh");}
    let vg=cad_vox_from_triangles(load64(mesh),load64(mesh+8),load64(mesh+16),load64(mesh+24),res_n,0);
    cad_vox_free_mesh(mesh);cad_sim_free(mesh,32);
    if !vg {return puppy_live_err("Voxelization failed");}
    let mat=m_take(64);puppy_sim_mat_lookup(j_string(req,"material"),mat);
    let ndof=(load64(vg)+1)*(load64(vg+8)+1)*(load64(vg+16)+1)*3;
    let fixed=cad_sim_alloc(ndof+8);let F=cad_sim_alloc(ndof*8);let tres=cad_sim_alloc(48);
    puppy_sim_apply_vox_bcs(vg,req,fixed,F);
    let ok=cad_topo_run(vg,load64(mat+8),load64(mat+16),fixed,F,vf,rmin,max_it,tres);
    let out=puppy_live_ok();cg_j_text(out,"kind","topo_opt");
    cg_j_set(out,"converged",j_new(5,ok!=0));
    cg_j_set(out,"initialComplianceNmm",puppy_mass_f64_json(load64(tres+8)));
    cg_j_set(out,"finalComplianceNmm",puppy_mass_f64_json(load64(tres+16)));
    cg_j_set(out,"targetVolumeFraction",puppy_mass_f64_json(load64(tres+24)));
    cg_j_set(out,"finalVolumeFraction",puppy_mass_f64_json(load64(tres+32)));
    cg_j_int(out,"iterations",load64(tres+40));
    let out_mesh=cad_sim_alloc(32);
    if ok && cad_vox_extract_mesh(vg,cad_f64_half(),out_mesh) {
        cg_j_int(out,"meshVertices",load64(out_mesh+8));
        cg_j_int(out,"meshTriangles",load64(out_mesh+24));
        let stl_path=j_string(req,"outStl");
        if m_len(stl_path) {
            let desc=cad_sim_alloc(16);
            if cad_vox_mesh_to_stl(out_mesh,desc) {
                if puppy_write(stl_path,load64(desc),load64(desc+8)) {cg_j_text(out,"outStl",stl_path);}
                cad_sim_free(load64(desc),load64(desc+8));
            }
            cad_sim_free(desc,16);
        }
        cad_vox_free_mesh(out_mesh);
    }
    cad_sim_free(out_mesh,32);cad_sim_free(fixed,ndof+8);cad_sim_free(F,ndof*8);cad_sim_free(tres,48);
    cad_vox_free(vg);
    return out;
}

fn puppy_sim_file_readable(path) {
    if !path || !load8(path) {return 0;}
    let fd=syscall(2,path,0,0,0,0,0);
    if fd<0 {return 0;}
    syscall(3,fd,0,0,0,0,0);
    return 1;
}

fn puppy_sim_rdna_dir() {
    let env=puppy_getenv("PUPPYCAD_RDNA_DIR");
    if env && load8(env) {return env;}
    let buf=cad_sim_alloc(512);
    let r=syscall(89,"/proc/self/exe",buf,511,0,0,0);
    if r>0 {
        store8(buf+r,0);
        let slash=r-1;
        while slash>=0 && load8(buf+slash)!=47 {slash=slash-1;}
        if slash>=0 {
            store8(buf+slash,0);
            let sib=cad_lbm_gpu_join(buf,"kernels");
            let probe=cad_lbm_gpu_join(sib,"lbm_step.hsaco");
            if puppy_sim_file_readable(probe) {
                cad_sim_free(buf,512);
                return sib;
            }
        }
    }
    cad_sim_free(buf,512);
    return "workdir/flexscript/kernels";
}

// 7. Aerodynamics (Exact Frontal Area + Optional RDNA4 GPU / CPU 3D LBM LES CFD + EV Range).
fn puppy_sim_aero(project,req) {
    let mesh=cad_sim_alloc(32);
    if !puppy_sim_extract_mesh(project,j_string(req,"assembly"),j_string(req,"target"),mesh) {
        cad_sim_free(mesh,32);return puppy_live_err("Could not extract mesh for aero analysis");
    }
    let dir=m_take(24);puppy_sim_vec3(j_get(req,"direction"),dir,cad_f64_one(),0,0);
    let gres=j_integer(req,"gridRes");if gres<32 {gres=256;}
    let ares=m_take(32);
    cad_aero_frontal_area(load64(mesh),load64(mesh+8),load64(mesh+16),load64(mesh+24),dir,gres,ares);
    let af_m2=load64(ares+8);
    let speed_kmh=puppy_sim_num(req,"speedKmh",f64_from_i64(100));
    let speed_ms=f64_div(speed_kmh,cad_f64_frac(36,10));
    let rho_air=puppy_sim_num(req,"rhoAir",cad_f64_frac(1225,1000));
    let cd=puppy_sim_num(req,"cd",cad_f64_frac(3,10));
    let cl=0;let drag_n=0;let lift_n=0;let wake=0;let cfd_ran=0;
    let cfd_backend="none";
    let nx_out=0;let ny_out=0;let nz_out=0;let steps_out=0;
    let vox_mm=0;let solid_vox=0;let elapsed_ms=0;let mlups=0;let re_eff=0;let vox_af_m2=0;let converged=0;
    if j_value(j_get(req,"runCfd")) {
        let req_be=j_string(req,"backend");
        let wm_str=j_string(req,"wallMode");
        let vm_str=j_string(req,"voxelMode");
        let out_slice=j_string(req,"outSlice");
        let nu_min=puppy_sim_num(req,"nuMinLb",0);
        let gc_mm=puppy_sim_num(req,"groundClearanceMm",0);
        let dir_x=1;if f64_lt(load64(dir),0) {dir_x=-1;}
        let kdir=puppy_sim_rdna_dir();
        let use_gpu=0;
        if m_eq(req_be,"cpu") {use_gpu=0;}
        else if m_eq(req_be,"rdna") {
            if !cad_lbm_gpu_available(kdir) {
                cad_vox_free_mesh(mesh);cad_sim_free(mesh,32);
                return puppy_live_err("RDNA4 GPU CFD requested but HSA device or .hsaco kernels are unavailable");
            }
            use_gpu=1;
        } else {
            if cad_lbm_gpu_available(kdir) {use_gpu=1;}
        }
        if use_gpu {
            let nx=j_integer(req,"nx");if nx<16 {nx=128;}if nx>768 {nx=768;}
            let ny=j_integer(req,"ny");if ny<8 {ny=64;}if ny>384 {ny=384;}
            let nz=j_integer(req,"nz");if nz<8 {nz=48;}if nz>256 {nz=256;}
            let steps=j_integer(req,"steps");if steps<20 {steps=400;}if steps>10000 {steps=10000;}
            let avg=j_integer(req,"avgWindow");if avg<1 || avg>steps {avg=steps/3;if avg<1 {avg=1;}}
            let wall_mode=2;
            if m_eq(wm_str,"slip") {wall_mode=0;}
            else if m_eq(wm_str,"channel") {wall_mode=1;}
            let vox_mode=0;
            if m_eq(vm_str,"parity") {vox_mode=1;}
            let cfg=cad_sim_alloc(136);
            store64(cfg+0,nx);store64(cfg+8,ny);store64(cfg+16,nz);
            store64(cfg+24,steps);store64(cfg+32,avg);
            store64(cfg+40,speed_ms);store64(cfg+48,rho_air);store64(cfg+56,cad_f64_frac(15,1000000));
            store64(cfg+64,dir_x);store64(cfg+72,wall_mode);store64(cfg+80,vox_mode);
            store64(cfg+88,kdir);
            if m_len(out_slice) {store64(cfg+96,out_slice);} else {store64(cfg+96,0);}
            store64(cfg+104,af_m2);
            store64(cfg+112,nu_min);
            store64(cfg+128,gc_mm);
            let gres_out=cad_sim_alloc(128);
            if cad_lbm_gpu_run_mesh(load64(mesh),load64(mesh+8),load64(mesh+16),load64(mesh+24),cfg,gres_out) {
                cd=load64(gres_out+0);cl=load64(gres_out+8);
                drag_n=load64(gres_out+16);lift_n=load64(gres_out+24);
                wake=load64(gres_out+32);vox_mm=load64(gres_out+40);
                elapsed_ms=load64(gres_out+48);mlups=load64(gres_out+56);
                re_eff=load64(gres_out+64);solid_vox=load64(gres_out+80);
                converged=load64(gres_out+88);
                nx_out=load64(gres_out+96);ny_out=load64(gres_out+104);nz_out=load64(gres_out+112);
                vox_af_m2=load64(gres_out+120);
                steps_out=steps;cfd_ran=1;cfd_backend="rdna-gfx1201";
            }
            cad_sim_free(gres_out,128);cad_sim_free(cfg,136);
        } else {
            let nx=j_integer(req,"nx");if nx<16 {nx=32;}if nx>64 {nx=64;}
            let ny=j_integer(req,"ny");if ny<8 {ny=16;}if ny>40 {ny=40;}
            let nz=j_integer(req,"nz");if nz<8 {nz=16;}if nz>40 {nz=40;}
            let steps=j_integer(req,"steps");if steps<20 {steps=80;}if steps>400 {steps=400;}
            let use_verts=load64(mesh);let mirrored=0;let nv=load64(mesh+8);
            if dir_x<0 {
                mirrored=cad_sim_alloc(nv*24);
                let i=0;
                while i<nv {
                    let s=use_verts+i*24;let d=mirrored+i*24;
                    store64(d+0,cad_f64_neg(load64(s+0)));
                    store64(d+8,load64(s+8));store64(d+16,load64(s+16));
                    i=i+1;
                }
                use_verts=mirrored;
            }
            let wt=cad_lbm_from_mesh(use_verts,nv,load64(mesh+16),load64(mesh+24),
                nx,ny,nz,speed_ms,cad_f64_frac(15,1000000));
            cad_sim_free(mirrored,nv*24);
            if wt {
                let lres=cad_sim_alloc(64);
                if cad_lbm_run(wt,steps,steps/4,af_m2,speed_ms,rho_air,lres) {
                    cd=load64(lres+0);cl=load64(lres+8);drag_n=load64(lres+16);lift_n=load64(lres+24);wake=load64(lres+40);
                    cfd_ran=1;cfd_backend="cpu";converged=1;
                    nx_out=nx;ny_out=ny;nz_out=nz;steps_out=steps;
                }
                cad_sim_free(lres,64);cad_lbm_free(wt);
            }
        }
    }
    cad_vox_free_mesh(mesh);cad_sim_free(mesh,32);
    let mass_kg=puppy_sim_num(req,"massKg",f64_from_i64(600));
    let crr=puppy_sim_num(req,"crr",cad_f64_frac(1,100));
    let eff=puppy_sim_num(req,"drivetrainEff",cad_f64_frac(88,100));
    let bat=puppy_sim_num(req,"batteryKwh",f64_from_i64(30));
    let ev=m_take(64);
    cad_aero_ev_range(cd,af_m2,mass_kg,crr,rho_air,eff,bat,speed_kmh,ev);
    if !cfd_ran {drag_n=load64(ev+0);}
    let out=puppy_live_ok();cg_j_text(out,"kind","aero");
    cg_j_set(out,"frontalAreaM2",puppy_mass_f64_json(af_m2));
    cg_j_set(out,"frontalAreaMm2",puppy_mass_f64_json(load64(ares+0)));
    cg_j_set(out,"projectedWidthMm",puppy_mass_f64_json(load64(ares+16)));
    cg_j_set(out,"projectedHeightMm",puppy_mass_f64_json(load64(ares+24)));
    cg_j_set(out,"cfdRan",j_new(5,cfd_ran!=0));
    cg_j_text(out,"cfdBackend",cfd_backend);
    cg_j_set(out,"converged",j_new(5,converged!=0));
    cg_j_int(out,"nx",nx_out);
    cg_j_int(out,"ny",ny_out);
    cg_j_int(out,"nz",nz_out);
    cg_j_int(out,"steps",steps_out);
    cg_j_set(out,"voxelSizeMm",puppy_mass_f64_json(vox_mm));
    cg_j_int(out,"solidVoxels",solid_vox);
    cg_j_set(out,"elapsedMs",puppy_mass_f64_json(elapsed_ms));
    cg_j_set(out,"mlups",puppy_mass_f64_json(mlups));
    cg_j_set(out,"reynoldsEff",puppy_mass_f64_json(re_eff));
    cg_j_set(out,"voxFrontalAreaM2",puppy_mass_f64_json(vox_af_m2));
    cg_j_set(out,"cd",puppy_mass_f64_json(cd));
    cg_j_set(out,"cl",puppy_mass_f64_json(cl));
    cg_j_set(out,"cdaM2",puppy_mass_f64_json(load64(ev+56)));
    cg_j_set(out,"dragForceN",puppy_mass_f64_json(drag_n));
    cg_j_set(out,"liftForceN",puppy_mass_f64_json(lift_n));
    cg_j_set(out,"wakeDeficit",puppy_mass_f64_json(wake));
    cg_j_set(out,"speedKmh",puppy_mass_f64_json(speed_kmh));
    cg_j_set(out,"massKg",puppy_mass_f64_json(mass_kg));
    cg_j_set(out,"whPerKm",puppy_mass_f64_json(load64(ev+32)));
    cg_j_set(out,"rangeKm",puppy_mass_f64_json(load64(ev+40)));
    cg_j_set(out,"aeroSharePct",puppy_mass_f64_json(load64(ev+48)));
    return out;
}

// 8. Explicit Dynamic Impact / Crash FEM.
fn puppy_sim_crash(project,req) {
    let mat=m_take(64);puppy_sim_mat_lookup(j_string(req,"material"),mat);
    let wall=puppy_sim_num(req,"wallMm",cad_f64_frac(25,10));
    let striker=puppy_sim_num(req,"strikerMassKg",f64_from_i64(150));
    let v_imp=puppy_sim_num(req,"impactSpeedMs",f64_from_i64(8));
    let dur=puppy_sim_num(req,"durationMs",f64_from_i64(8));
    let target=j_string(req,"target");
    let model=0;
    if m_len(target) && j_value(j_get(req,"useMesh")) {
        let mesh=cad_sim_alloc(32);
        if puppy_sim_extract_mesh(project,j_string(req,"assembly"),target,mesh) {
            model=cad_crash_from_mesh(load64(mesh),load64(mesh+8),load64(mesh+16),load64(mesh+24),
                wall,mat,j_integer(req,"axis"),v_imp,striker);
            cad_vox_free_mesh(mesh);
        }
        cad_sim_free(mesh,32);
    }
    if !model {
        let len=puppy_sim_num(req,"lengthMm",f64_from_i64(250));
        let wid=puppy_sim_num(req,"widthMm",f64_from_i64(90));
        let hgt=puppy_sim_num(req,"heightMm",f64_from_i64(90));
        if m_len(target) && !j_get(req,"lengthMm") {
            // Pull outer dimensions directly from the named target part bounding box.
            let mesh=cad_sim_alloc(32);
            if puppy_sim_extract_mesh(project,j_string(req,"assembly"),target,mesh) {
                let bb=cad_sim_alloc(48);
                if cad_vox_mesh_bounds(load64(mesh),load64(mesh+8),bb) {
                    len=f64_sub(load64(bb+24),load64(bb+0));
                    wid=f64_sub(load64(bb+32),load64(bb+8));
                    hgt=f64_sub(load64(bb+40),load64(bb+16));
                }
                cad_sim_free(bb,48);cad_vox_free_mesh(mesh);
            }
            cad_sim_free(mesh,32);
        }
        let trig=puppy_sim_num(req,"triggerMm",cad_f64_frac(15,10));
        model=cad_crash_box_tube(len,wid,hgt,wall,6,2,trig,mat,striker,v_imp);
    }
    if !model {return puppy_live_err("Could not build crash model");}
    let res=cad_sim_alloc(80);
    let ok=cad_crash_run(model,dur,cad_f64_frac(4,10),res);
    let out=puppy_live_ok();cg_j_text(out,"kind","crash");
    cg_j_set(out,"converged",j_new(5,ok!=0));
    cg_j_set(out,"peakForceKn",puppy_mass_f64_json(load64(res+8)));
    cg_j_set(out,"meanForceKn",puppy_mass_f64_json(load64(res+16)));
    cg_j_set(out,"absorbedEnergyJ",puppy_mass_f64_json(load64(res+24)));
    cg_j_set(out,"peakDecelG",puppy_mass_f64_json(load64(res+32)));
    cg_j_set(out,"maxIntrusionMm",puppy_mass_f64_json(load64(res+40)));
    cg_j_set(out,"maxPlasticStrain",puppy_mass_f64_json(load64(res+48)));
    cg_j_int(out,"fracturedElements",load64(res+56));
    cg_j_set(out,"energyRatio",puppy_mass_f64_json(load64(res+64)));
    cg_j_int(out,"steps",load64(res+72));
    cad_sim_free(res,80);cad_crash_model_free(model);
    return out;
}

fn puppy_drive_bound(project,bodies,kind,input) {
    let data=j_get(cad_project_item(project),"data");
    let out=drv_bound_result(data,bodies,kind,input);
    if !j_get(input,"mechanicalChecks") {return out;}
    if !m_eq(kind,"motor") {return drv_invalid(out,"mechanicalChecks","Select a motor review");}
    let queue=cg_array();let report=drv_mounts_plan(project,bodies,input,queue);
    let i=0;
    while i<cg_count(queue) {
        cg_begin();
        let rule=cg_at(queue,i);let detail=j_object();let issues=j_array();
        let problem=puppy_geo_validate_check(rule);let passed=0;
        if !problem {
            if m_eq(j_string(rule,"type"),"bearingFit") {passed=puppy_bearing_fit(rule,detail,data,bodies,issues);}
            else {passed=puppy_assembly_path(rule,detail,data,bodies,issues);}
            if cg_error {problem=cg_error;}
        }
        drv_mounts_record(report,rule,detail,issues,problem,passed);
        cg_begin();i=i+1;
    }
    return drv_add_report(out,report);
}

// A bare review may use project metadata or the characteristic names of a
// QDD subassembly. Never infer a material, motor constant or rated load.
fn puppy_motor_detect(project) {
    let data=j_get(cad_project_item(project),"data");
    let saved=j_get(data,"motorAnalysis");
    if saved {return cg_json_copy(saved);}
    let instances=j_get(data,"instances");let spec=j_object();
    if pc_find(instances,"Stator") && pc_find(instances,"Magnets") && pc_find(instances,"RotorBell") {
        let geometry=j_object();
        j_add(geometry,"originMm",j_parse("[0,0,0]"));cg_j_text(geometry,"axis","z");
        cg_j_text(geometry,"stator","Stator");cg_j_text(geometry,"magnets","Magnets");cg_j_text(geometry,"rotor","RotorBell");
        if pc_find(instances,"WindingPacks") {
            j_add(geometry,"section",j_new(5,1));cg_j_text(geometry,"windings","WindingPacks");
        }
        j_add(spec,"geometry",geometry);
        let rules=j_get(j_get(project,"mechanical"),"rules");
        let p=drv_first(j_get(rules,"checks"));let ids=j_array();
        while p {
            let kind=j_string(p,"type");
            if m_eq(kind,"bearingFit") || m_eq(kind,"assemblyPath") {j_add(ids,0,j_text(j_string(p,"id")));}
            p=drv_next(p);
        }
        if drv_first(ids) && cg_j_count(ids)<=48 {j_add(spec,"mechanicalChecks",ids);}
        cg_j_text(spec,"basis","QDD envelope assumes a Z axis through the origin. Add a .motor.json profile for winding and load data.");
    }else {
        cg_j_text(spec,"basis","Add a profile next to this file (for example, arm.pcad.motor.json) and click Refresh.");
    }
    return spec;
}

fn puppy_sim_run(project,req) {
    if !project {return puppy_live_err("No active project");}
    let kind=j_string(req,"kind");
    if !m_len(kind) {kind="shell_audit";}
    if m_eq(kind,"shell_audit") {return puppy_sim_shell_audit(project,req);}
    if m_eq(kind,"section_props") {return puppy_sim_section_props(req);}
    if m_eq(kind,"beam_fea") {return puppy_sim_beam_fea(project,req);}
    if m_eq(kind,"size_opt") {return puppy_sim_size_opt(project,req);}
    if m_eq(kind,"solid_fea") {return puppy_sim_solid_fea(project,req);}
    if m_eq(kind,"topo_opt") {return puppy_sim_topo_opt(project,req);}
    if m_eq(kind,"aero") {return puppy_sim_aero(project,req);}
    if m_eq(kind,"crash") {return puppy_sim_crash(project,req);}
    if m_eq(kind,"vehicle") {return veh_run(project,req,0,-1);}
    if cad_drive_kind_known(kind) {
        let profile=req;
        if m_eq(kind,"motor") && cg_j_count(req)==1+(j_get(req,"cmd")!=0) {
            profile=puppy_motor_detect(project);
        }
        let bodies=0;
        if drv_projection_needed(profile,kind) {
            let mesh=cad_project_mesh(project);
            bodies=puppy_mrc_build_bodies(project,mesh);
        }
        let result=puppy_drive_bound(project,bodies,kind,profile);
        puppy_mrc_free_bodies(bodies);return result;
    }
    return puppy_live_err(m_cat("Unknown analysis kind: ",kind));
}
