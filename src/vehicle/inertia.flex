import "energy.flex";

// Body acceleration and angular acceleration, four jounce accelerations,
// and a common steering crank. For prescribed steering, retain row 10 to
// measure the constraint torque, eliminating its known acceleration.
global VD_SIZE=11;
global VD_STRIDE=88;
global VD_DIAG=96;
global VD_GEAR_ROW=880;

fn veh_index(i,j) {
    if j<6 {return j;}
    if j==6 {return 6+i;}
    return 10;
}
fn veh_mass_row(M,rhs,i,jac,force,mass) {
    let n=7;if i<2 {n=8;}
    let j=0;
    while j<n {
        let row=veh_index(i,j);
        let column=jac+j*24;
        veh_acc(rhs+row*8,veh_dot(column,force));
        let k=0;
        while k<=j {
            let col=veh_index(i,k);
            veh_acc(M+row*VD_STRIDE+col*8,f64_mul(mass,veh_dot(column,jac+k*24)));
            k=k+1;
        }
        j=j+1;
    }
    return 1;
}

// A wheel is an axisymmetric rotor. Absolute angular momentum is
// I_transverse*P*carrier + I_axial*spin*axis, P=I-axis*axis^T. The axial
// spin acceleration has its own equation. Only the transverse acceleration
// contributes to the mass matrix for the body, suspension and cranks.
fn veh_perp(w,axis) {return veh_sub(w,veh_scale(axis,veh_dot(axis,w)));}
fn veh_rotor_mass(M,i,g,axis,basis,inertia) {
    let cols=m_take(5*24);let j=0;
    let n=4;if i<2 {n=5;}
    while j<n {
        let u=basis+j*24;
        if j==3 {u=g+VC_WQ;}if j==4 {u=g+VC_WS;}
        let col=cols+j*24;m_copy(col,veh_perp(u,axis),24);
        let row=M+veh_index(i,j+3)*VD_STRIDE;let k=0;
        while k<=j {
            veh_acc(row+veh_index(i,k+3)*8,f64_mul(inertia,veh_dot(col,cols+k*24)));k=k+1;
        }
        j=j+1;
    }
    return 1;
}

// Factor only the lower triangle. Scratch is arena-local to a stage of
// the integrator, avoiding a pair of mmap calls for every force evaluation.
fn veh_solve(M,rhs,n) {
    let i=0;
    while i<n {
        let row=M+i*VD_STRIDE;let j=0;
        while j<=i {
            let x=f64_sub(load64(row+j*8),cad_la_dot(row,M+j*VD_STRIDE,j));
            if j==i {
                if !f64_gt(x,0) || !f64_is_finite(x) {return 0;}
                store64(row+i*8,f64_sqrt(x));
            }else {store64(row+j*8,f64_div(x,load64(M+j*VD_DIAG)));}
            j=j+1;
        }
        store64(rhs+i*8,f64_div(f64_sub(load64(rhs+i*8),cad_la_dot(row,rhs,i)),load64(row+i*8)));
        i=i+1;
    }
    while i>0 {
        i=i-1;let j=i+1;let value=load64(rhs+i*8);
        while j<n {value=f64_sub(value,f64_mul(load64(M+j*VD_STRIDE+i*8),load64(rhs+j*8)));j=j+1;}
        value=f64_div(value,load64(M+i*VD_DIAG));if !f64_is_finite(value) {return 0;}
        store64(rhs+i*8,value);
    }
    return 1;
}
