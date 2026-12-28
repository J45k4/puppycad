// Fixed-point live cable geometry. Poses and local port offsets use nm.
// Curves store um positions and unit tangents scaled by one million.
import "cad/math.flex";

fn puppy_cables_xform_pt_um_inline(pose,lx_nm,ly_nm,lz_nm,out_um) {
    let r00=load64(pose);let r01=load64(pose+8);let r02=load64(pose+16);
    let r10=load64(pose+24);let r11=load64(pose+32);let r12=load64(pose+40);
    let r20=load64(pose+48);let r21=load64(pose+56);let r22=load64(pose+64);
    let wx=(r00*lx_nm+r01*ly_nm+r02*lz_nm)/1000000+load64(pose+72);
    let wy=(r10*lx_nm+r11*ly_nm+r12*lz_nm)/1000000+load64(pose+80);
    let wz=(r20*lx_nm+r21*ly_nm+r22*lz_nm)/1000000+load64(pose+88);
    store64(out_um,wx/1000);
    store64(out_um+8,wy/1000);
    store64(out_um+16,wz/1000);
    return 1;
}

fn puppy_cables_xform_pts_tans_i64(dmat,src_pts,src_tans,npts,dst_pts,dst_tans) {
    let r00=load64(dmat);let r01=load64(dmat+8);let r02=load64(dmat+16);
    let r10=load64(dmat+24);let r11=load64(dmat+32);let r12=load64(dmat+40);
    let r20=load64(dmat+48);let r21=load64(dmat+56);let r22=load64(dmat+64);
    // Compose the rotation and translation before truncating to micrometres.
    // Rotated um * 1e6 and translated nm * 1000 share the same scale.
    let tx=load64(dmat+72)*1000;let ty=load64(dmat+80)*1000;let tz=load64(dmat+88)*1000;
    let s=0;
    while s<npts {
        let sp=src_pts+s*24;let dp=dst_pts+s*24;
        let px=load64(sp);let py=load64(sp+8);let pz=load64(sp+16);
        store64(dp,(r00*px+r01*py+r02*pz+tx)/1000000);
        store64(dp+8,(r10*px+r11*py+r12*pz+ty)/1000000);
        store64(dp+16,(r20*px+r21*py+r22*pz+tz)/1000000);
        if src_tans && dst_tans {
            let st=src_tans+s*24;let dt=dst_tans+s*24;
            let vx=load64(st);let vy=load64(st+8);let vz=load64(st+16);
            store64(dt,(r00*vx+r01*vy+r02*vz)/1000000);
            store64(dt+8,(r10*vx+r11*vy+r12*vz)/1000000);
            store64(dt+16,(r20*vx+r21*vy+r22*vz)/1000000);
        }
        s=s+1;
    }
    return 1;
}

// Test against precisely the same two world-space points used when sampling
// a fresh curve. A cache miss keeps the current radius, length and contact
// tests tied to the same geometry that is drawn.
fn puppy_cables_on_ports_i64(crec,pa,pb,pts,npts) {
    if npts<2 {return 0;}
    let seat=m_take(24);
    let last=pts+(npts-1)*24;
    puppy_cables_xform_pt_um_inline(pa,load64(crec+40),load64(crec+48),load64(crec+56),seat);
    if load64(pts)!=load64(seat) || load64(pts+8)!=load64(seat+8) || load64(pts+16)!=load64(seat+16) {return 0;}
    puppy_cables_xform_pt_um_inline(pb,load64(crec+64),load64(crec+72),load64(crec+80),seat);
    return load64(last)==load64(seat) && load64(last+8)==load64(seat+8) && load64(last+16)==load64(seat+16);
}
