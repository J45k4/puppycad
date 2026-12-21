import "poses.flex";
import "driver.flex";

// Playback owns the numeric state and a sparse set of exact checkpoints.
// A seek restores a checkpoint, then integrates only the missing ticks.
// No study writes to the mate graph, project history or base buffers.
global VH_ARENA=0;
global VH_SOLVER=8;
global VH_ID=16;
global VH_DURATION=24;
global VH_CHECKPOINTS=32;
global VH_LAST=40;
global VH_MANUAL=48;
global VH_BYTES=56;
global VH_INTERVAL=50;

fn veh_checkpoint_bytes() {return VE_BYTES+VS_BYTES+4*VC_BYTES+104;}
fn veh_checkpoint(scene,k) {return load64(scene+VH_CHECKPOINTS)+k*veh_checkpoint_bytes();}
fn veh_restore_interval(d) {
    let n=load64(d+VI_COUNT);
    if n && n<=VEH_INTERVAL_RECORDS {store64(load64(d+VI_DATA)+n*16-8,load64(d+VI_LAST));}
    return 1;
}
fn veh_copy_checkpoint(scene,k,save) {
    let v=load64(scene+VH_SOLVER);let p=veh_checkpoint(scene,k);
    let s=load64(v+VE_STATE);let g=load64(v+VE_CORNERS);let keys=load64(v+VE_INPUT);
    let q=p+VE_BYTES;let r=q+VS_BYTES;let u=r+4*VC_BYTES;
    if save {
        m_copy(p,v,VE_BYTES);m_copy(q,s,VS_BYTES);m_copy(r,g,4*VC_BYTES);m_copy(u,keys,104);
        if k>load64(scene+VH_LAST) {store64(scene+VH_LAST,k);}
    }else {
        // Manual post commands belong to the session, not to the past pose.
        let count=load64(v+VE_NPOSTS);
        m_copy(v,p,VE_BYTES);m_copy(s,q,VS_BYTES);m_copy(g,r,4*VC_BYTES);m_copy(keys,u,104);
        store64(v+VE_NPOSTS,count);
        // Checkpoints share the event log buffers. Entries before this
        // instant are immutable except the ends of open intervals.
        let i=0;
        while i<4 {
            let wheel=veh_corner(v,i);
            veh_restore_interval(wheel+VC_LIFT_LOG);veh_restore_interval(wheel+VC_HOLD_LOG);
            i=i+1;
        }
    }
    return 1;
}
fn veh_scene_open(data,clip,rows) {
    return veh_scene_build(data,clip,rows,0);
}
fn veh_scene_build(data,clip,rows,driving) {
    if !rows || (!driving && !veh_is_clip(clip)) {return cg_fail("Missing vehicle clip or poses");}
    let duration=60000;
    if !driving {duration=puppy_motion_num_ms(clip,"durationMs");}
    if duration<1 || duration>60000 {return cg_fail("Vehicle study must last 1..60000 ms");}
    let saved=m_state();m_fresh();cg_begin();
    let scene=veh_zero(VH_BYTES);
    let study=j_get(clip,"vehicle");
    let v=veh_create(data,study,0);
    if v && veh_bind(v,data,rows) {
        let id=j_string(clip,"id");if driving {id="live-slalom";}
        store64(scene+VH_SOLVER,v);store64(scene+VH_ID,m_slice(id,m_len(id)));
        store64(scene+VH_DURATION,duration);
        if j_value(j_get(study,"manualRig")) {
            store64(v+VE_POSTS,veh_zero(512*24));store64(scene+VH_MANUAL,1);
        }
        // The project and pose cache may be retired before the playback
        // cache. Keep no borrowed pointers to an editor or capture arena.
        store64(v+VE_PROFILE,0);store64(v+VE_STUDY,0);
        let i=0;
        while i<load64(v+VE_COUNT) {
            let b=veh_binding(v,i);let rest=m_take(96);
            m_copy(rest,load64(b+VB_REST),96);store64(b+VB_REST,rest);
            store64(b+VB_ID,0);i=i+1;
        }
        veh_init_logs(v);
        if driving {
            // A live course is forward-only. Reset starts a fresh solver.
            veh_drive_new(v,0,0);
        }else {
            store64(scene+VH_CHECKPOINTS,m_take((duration/VH_INTERVAL+1)*veh_checkpoint_bytes()));
            veh_copy_checkpoint(scene,0,1);
        }
    }
    let arena=m_state();store64(scene+VH_ARENA,arena);
    m_restore(saved);
    if cg_error || !v {
        let message="Could not start the vehicle study";if cg_error {message=m_slice(cg_error,m_len(cg_error));}
        m_free_state(arena);cg_error=message;return 0;
    }
    return scene;
}
fn veh_scene_seek(scene,ms) {
    let v=load64(scene+VH_SOLVER);ms=puppy_limit(ms,0,load64(scene+VH_DURATION));
    if load64(v+VE_DRIVER) {return cg_fail("Cannot seek an interactive driving session");}
    let now=load64(v+VE_TIME_US)/1000;
    let k=ms/VH_INTERVAL;if k>load64(scene+VH_LAST) {k=load64(scene+VH_LAST);}
    if now>ms || now<k*VH_INTERVAL {veh_copy_checkpoint(scene,k,0);now=k*VH_INTERVAL;}
    while now<ms {
        let target=(now/VH_INTERVAL+1)*VH_INTERVAL;if target>ms {target=ms;}
        if !veh_advance(v,target) {return 0;}
        if target%VH_INTERVAL==0 {veh_copy_checkpoint(scene,target/VH_INTERVAL,1);}
        now=target;
    }
    return v;
}
fn veh_scene_close(scene) {if scene {m_free_state(load64(scene+VH_ARENA));}return 1;}

// A control changes the desired post height over 240 ms, with a continuous
// command. Editing after a rewind creates a new run from that point.
fn veh_scene_post(scene,i,delta_mm) {
    if !load64(scene+VH_MANUAL) || i<0 || i>=4 {return 0;}
    let v=load64(scene+VH_SOLVER);let now=load64(v+VE_TIME_US)/1000;
    let posts=load64(v+VE_POSTS);let n=load64(v+VE_NPOSTS);
    let time=cad_f64_frac(now,1000);
    if now+240>load64(scene+VH_DURATION) {return cg_fail("Reset the rig to start a new run");}
    while n>0 && f64_gt(load64(posts+(n-1)*24),time) {n=n-1;}
    if n>=512 {return cg_fail("Reset the rig to enter more commands");}
    // Ramp contributions superpose. A second press during a ramp cannot
    // change the already integrated part of the preceding command.
    let j=0;let previous=0;
    while j<n {
        let row=posts+j*24;
        if load64(row+8)==i {previous=previous+load64(row+16);}
        j=j+1;
    }
    let change=puppy_limit(previous+delta_mm,-60,60)-previous;
    if change {
        veh_put3(posts+n*24,time,i,change);store64(v+VE_NPOSTS,n+1);
        store64(scene+VH_LAST,now/VH_INTERVAL);
    }
    return 1;
}
