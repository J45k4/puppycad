import "poses.flex";

// Optional checks of named rigid parts use the same transformed triangle
// meshes and BVHs as PuppyCAD's motion sweeps. These are sampled clearances,
// not a continuous collision certificate or an extra contact-force model.
global VP_A=0;
global VP_B=8;
global VP_MESH_A=16;
global VP_MESH_B=24;
global VP_MIN=32;
global VP_MIN_MS=40;
global VP_HITS=48;
global VP_FIRST_MS=56;
global VP_INITIAL=64;
global VP_SAMPLES=72;
global VP_GAP=80;
global VP_OVERLAP=88;
global VP_BYTES=96;

fn veh_check_part(v,rows,key) {
    if !key || j_kind(key)!=2 || !m_len(j_value(key)) {return cg_fail("Expected an occurrence ID or name");}
    let name=j_value(key);let j=0;let hit=0;
    while j<cg_count(rows) {
        let row=cg_at(rows,j);
        if m_eq(load64(row),name) || m_eq(j_string(load64(row+8),"name"),name) {
            if hit {return cg_fail(m_cat("Ambiguous clearance instance ",name));}
            hit=veh_binding(v,j);
        }
        j=j+1;
    }
    if !hit {return cg_fail(m_cat("Unknown clearance instance ",name));}
    let role=load64(hit+VB_ROLE);
    if role==VR_COIL || role==VR_BOOT || role==VR_STOP || role==VR_SHAFT {
        return cg_fail(m_cat("Clearance requires rigid parts or a nominal tire envelope, received ",name));
    }
    return hit;
}
fn veh_pairs(v,rows,requested) {
    let n=cg_j_count(requested);
    if j_kind(requested)!=3 || !n || n>16 {return cg_fail("clearancePairs requires 1..16 instance pairs");}
    let pairs=cg_array();let pair=pc_first(requested);
    while pair {
        if j_kind(pair)!=3 || cg_j_count(pair)!=2 {return cg_fail("Expected two instances per vehicle clearance pair");}
        let a=veh_check_part(v,rows,pc_first(pair));if !a {return 0;}
        let b=veh_check_part(v,rows,load64(pc_first(pair)+24));if !b {return 0;}
        if a==b {return cg_fail("Expected different clearance instances");}
        let rec=veh_zero(VP_BYTES);store64(rec+VP_A,a);store64(rec+VP_B,b);
        store64(rec+VP_MIN,1000000000000);store64(rec+VP_FIRST_MS,-1);
        cg_push(pairs,rec);pair=load64(pair+24);
    }
    return pairs;
}
fn veh_pair_meshes(project,pairs) {
    let mesh=cad_project_mesh(project);let bodies=puppy_mrc_build_bodies(project,mesh);
    if !bodies || cg_error {puppy_mrc_free_bodies(bodies);return cg_fail("Could not mesh vehicle clearance parts");}
    let i=0;
    while i<cg_count(pairs) {
        let rec=cg_at(pairs,i);let j=0;
        while j<2 {
            let id=load64(load64(rec+j*8)+VB_ID);
            let b=puppy_mrc_find_body(bodies,id);
            if !b || !load64(b+16) || !load64(b+32) {
                puppy_mrc_free_bodies(bodies);return cg_fail(m_cat("Missing solid mesh for ",id));
            }
            store64(rec+VP_MESH_A+j*8,b);j=j+1;
        }
        i=i+1;
    }
    return bodies;
}
// Match the renderer's two lever transforms, including triangles bridging
// the shaft. Rebuild triangle bounds and normals before refitting the BVH.
// The subframe check therefore uses the full forged eye mesh independently
// of the single contact vertex specified in the dynamics profile.
fn veh_posed_bar(b,maps,i,owned) {
    let left=load64(maps+(i*VR_COUNT+VR_EYE)*8);
    let right=load64(maps+((i+1)*VR_COUNT+VR_EYE)*8);
    if puppy_motion_is_ident_pose(left) && puppy_motion_is_ident_pose(right) {return b;}
    let moved=puppy_motion_transform_body(b,ca_identity(),left);
    if !moved {return cg_fail("Failed to transform stabilizer geometry");}
    cg_push(owned,moved);
    let tbuf=load64(moved+16);let base=load64(b+16);let bytes=load64(b+24);
    let offset=0;let mark=m_mark();
    while offset<bytes {
        let src=base+offset;let dst=tbuf+offset;let j=0;let changed=0;
        while j<72 {
            if load64(src+j+8)<0 {m_copy(dst+j,ca_point(right,src+j),24);changed=1;}
            j=j+24;
        }
        if changed {
            puppy_col_store_tri(dst,load64(dst),load64(dst+8),load64(dst+16),
                load64(dst+24),load64(dst+32),load64(dst+40),load64(dst+48),load64(dst+56),load64(dst+64));
        }
        offset=offset+144;m_reset(mark);
    }
    let j=0;
    while j<load64(b+112) {
        let p=load64(b+120)+j*24;
        if load64(p+8)<0 {m_copy(load64(moved+120)+j*24,ca_point(right,p),24);}
        j=j+1;
    }
    let bounds=puppy_motion_refit(load64(b+32),load64(moved+32),load64(b+48),tbuf);
    m_copy(moved+64,bounds,48);return moved;
}
fn veh_posed_body(b,maps,binding,owned) {
    if load64(binding+VB_ROLE)==VR_BAR {return veh_posed_bar(b,maps,load64(binding+VB_CORNER),owned);}
    let delta=veh_delta(maps,binding);
    if puppy_motion_is_ident_pose(delta) {return b;}
    let moved=puppy_motion_transform_body(b,ca_identity(),delta);
    if !moved {return cg_fail("Failed to transform vehicle clearance geometry");}
    cg_push(owned,moved);return moved;
}
fn veh_pair_sample(v,pairs,ms) {
    // Each sampled frame is a separate geometry check. The original mesh
    // build deadline can expire during a long integration between frames.
    // Preserve earlier errors and apply the normal limits to each frame.
    if cg_error {return 0;}
    cg_begin();
    let mark=m_mark();
    // Common chassis motion cancels. Avoid measuring a millimetre-scale
    // gap in road coordinates many metres from the model's origin.
    let maps=veh_maps(v,2);if !maps {m_reset(mark);return 0;}
    let i=0;let owned=cg_array();
    // Clearance studies reuse the same tie, cup or upright in several
    // pairs. Refit each requested mesh just once per pose.
    let seen=m_take(cg_count(pairs)*16);let posed=m_take(cg_count(pairs)*16);let n=0;
    let bodies=m_take(16);
    while i<cg_count(pairs) && !cg_error {
        let rec=cg_at(pairs,i);let side=0;
        while side<16 {
            let mesh=load64(rec+VP_MESH_A+side);let k=0;
            while k<n && load64(seen+k)!=mesh {k=k+8;}
            if k==n {
                store64(seen+k,mesh);
                store64(posed+k,veh_posed_body(mesh,maps,load64(rec+VP_A+side),owned));
                n=n+8;
            }
            store64(bodies+side,load64(posed+k));side=side+8;
        }
        let a=load64(bodies);let b=load64(bodies+8);
        if a && b {
            let gap=0;
            let overlap=puppy_geo_overlap(a,b,0);
            if overlap {
                if !load64(rec+VP_HITS) {store64(rec+VP_FIRST_MS,ms);}
                store64(rec+VP_HITS,load64(rec+VP_HITS)+1);
            }else {gap=puppy_geo_surface_gap(a,b,1000000000000);}
            store64(rec+VP_GAP,gap);store64(rec+VP_OVERLAP,overlap);
            if !load64(rec+VP_SAMPLES) {store64(rec+VP_INITIAL,gap);}
            if gap<load64(rec+VP_MIN) {store64(rec+VP_MIN,gap);store64(rec+VP_MIN_MS,ms);}
            store64(rec+VP_SAMPLES,load64(rec+VP_SAMPLES)+1);
        }
        i=i+1;
    }
    puppy_mrc_free_bodies(owned);
    m_reset(mark);return !cg_error;
}
// A touching pair can have zero gap without intersecting. Preserve both
// readings in request order at the same time as the wheel coordinates.
fn veh_pair_state(state,pairs) {
    let rows=j_array();let i=0;
    while i<cg_count(pairs) {
        let rec=cg_at(pairs,i);let row=j_object();
        j_add(row,"gapMm",cg_json_number(load64(rec+VP_GAP)));
        j_add(row,"overlap",j_new(5,!!load64(rec+VP_OVERLAP)));
        j_add(rows,0,row);i=i+1;
    }
    return j_add(state,"clearances",rows);
}
fn veh_pair_report(result,pairs) {
    let report=j_array();let i=0;let overlaps=0;
    while i<cg_count(pairs) {
        let rec=cg_at(pairs,i);let row=j_object();let a=load64(rec+VP_A);let b=load64(rec+VP_B);
        cg_j_text(row,"a",load64(a+VB_ID));cg_j_text(row,"b",load64(b+VB_ID));
        j_add(row,"nominalTireEnvelope",j_new(5,load64(a+VB_ROLE)==VR_TIRE || load64(b+VB_ROLE)==VR_TIRE));
        cg_j_int(row,"samples",load64(rec+VP_SAMPLES));
        j_add(row,"firstGapMm",cg_json_number(load64(rec+VP_INITIAL)));
        j_add(row,"minGapMm",cg_json_number(load64(rec+VP_MIN)));
        cg_j_int(row,"minGapTimeMs",load64(rec+VP_MIN_MS));
        cg_j_int(row,"overlapSamples",load64(rec+VP_HITS));
        if load64(rec+VP_HITS) {cg_j_int(row,"firstOverlapMs",load64(rec+VP_FIRST_MS));overlaps=overlaps+1;}
        j_add(report,0,row);i=i+1;
    }
    if overlaps {j_add(j_get(result,"warnings"),0,j_text("Interference at sampled CAD poses"));}
    cg_j_int(result,"interferingPairs",overlaps);j_add(result,"sampledClearances",report);return 1;
}
