// Four independent suspensions, six body coordinates and four spinning wheels.
// Coordinates are right handed: +X forward, +Y left, +Z up. SI and binary64
// throughout the integrator. Only the project and report boundaries use mm.
import "cad/linalg.flex";

// 14 base coordinate/rate pairs, an optional shared steering gear and
// two optional lever angles per axle. The tread stores one or four 2D
// shear states per wheel. Linear velocity is in road axes, angular velocity
// in body axes. The suspension coordinates are positive in jounce.
global VS_POS=0;
global VS_EULER=24;
global VS_VEL=48;
global VS_ANG=72;
global VS_TRAVEL=96;
global VS_RATE=128;
global VS_ROT=160;
global VS_SPIN=192;
global VS_TREAD_X=224;
global VS_TREAD_Y=352;
global VS_STEER=480;
global VS_STEER_RATE=488;
global VS_BAR=496;
global VS_BAR_RATE=528;
// Accumulated work (signed inputs followed by positive losses).
global VS_DRIVE_J=560;
global VS_STEER_J=568;
global VS_POST_J=576;
global VS_CAMBER_J=584;
global VS_DAMPER_J=592;
global VS_BRAKE_J=600;
global VS_DRAG_J=608;
global VS_ROLL_J=616;
global VS_TIRE_J=624;
global VS_COLUMN_J=632;
global VS_BAR_J=640;
global VS_IMPACT_J=648;
// Keep the signed work ledger above separate from the optional EPS states.
// The handwheel coordinates are integrated only with a torque source.
global VS_COLUMN=656;
global VS_COLUMN_RATE=664;
global VS_HAND=672;
global VS_HAND_RATE=680;
global VS_CURRENT=688;
global VS_WINDING=696;
global VS_HAND_J=704;
global VS_ASSIST_J=712;
global VS_BUS_J=720;
global VS_COPPER_J=728;
global VS_INVERTER_J=736;
global VS_DUMP_J=744;
global VS_REDUCER_J=752;
global VS_COOLING_J=760;
global VS_BYTES=768;

// Vehicle data. All storage belongs to the caller's arena. No solver globals.
global VE_STATE=0;
global VE_AXLES=8;
global VE_CORNERS=16;
global VE_CG=24;
global VE_INERTIA=48;
global VE_MASS=72;
global VE_MU=80;
global VE_GRAVITY=88;
global VE_AERO=96;
global VE_CRR=104;
global VE_POSTS=112;
global VE_NPOSTS=120;
global VE_MAX_BODY_SPEED=128;
global VE_BIAS=136;
global VE_KEYS=144;
global VE_NKEYS=152;
global VE_ROAD=160;
global VE_NROAD=168;
global VE_STEP_US=176;
global VE_TIME_US=184;
global VE_STEPS=192;
global VE_ACCEL=200;
global VE_ANG_ACCEL=224;
global VE_PROFILE=248;
global VE_BINDINGS=256;
global VE_COUNT=264;
global VE_STUDY=272;
global VE_INPUT=280;
global VE_LIMITS=288;
global VE_MAX_AZ=296;
global VE_MAX_ROLL=304;
global VE_MAX_PITCH=312;
global VE_MAX_STEER_ERROR=320;
global VE_ENVELOPE=328;
global VE_BASE_MASS=336;
global VE_MAX_PATCHES=344;
global VE_MAX_STEER=352;
global VE_ORIGIN=360;
global VE_SECTION=384;
global VE_ANCHOR_ERROR=392;
global VE_MOVING=400;
global VE_ENERGY_START=408;
// Inertia, stiffness and damping are referred to the coupled crank shafts.
global VE_GEAR_I=416;
global VE_GEAR_K=424;
global VE_GEAR_C=432;
global VE_GEAR_LIMIT=440;
global VE_STOP_K=448;
global VE_STOP_C=456;
global VE_GEAR_TORQUE=464;
global VE_GEAR_PEAK=472;
global VE_GEAR_LAG=480;
global VE_GEAR_LOAD=488;
global VE_GEAR_ACCEL=496;
global VE_REQUEST_US=504;
global VE_CONTACTS=512;
global VE_HELD=520;
global VE_UPPER=528;
global VE_RELEASE=536;
global VE_TRACK=544;
global VE_STEER_INPUT=552;
global VE_FREE_TIRES=560;
global VE_ANCHORS=568;
global VE_INSPECT=576;
global VE_LOCKING=584;
global VE_STICK=592;
global VE_BACKWARD=600;
global VE_MU_LEFT=608;
global VE_MU_RIGHT=616;
global VE_MU_CENTER=624;
global VE_MU_WIDTH=632;
global VE_ROAD_VIEW=640;
global VE_SHELL=648;
global VE_DRIVER=656;
global VE_HANDWHEEL=664;         // Optional installed wheel frame, local Z toward driver.
// EPS constants are immutable. Instantaneous readouts, latched faults and
// peaks live here so the ordinary scene checkpoints capture them all.
global VE_EPS=672;
global VE_TORQUE_INPUT=680;
global VE_EPS_STATUS=688;
global VE_EPS_TRIP_US=696;
global VE_EPS_HAND=704;
global VE_EPS_SENSE=712;
global VE_EPS_ASSIST=720;
global VE_EPS_BUS_W=728;
global VE_EPS_VOLTS=736;
global VE_EPS_EMF=744;
global VE_EPS_TARGET=752;
global VE_EPS_GAIN=760;
global VE_EPS_LIMIT=768;
global VE_EPS_HEAT=776;
global VE_EPS_PEAK_HAND=784;
global VE_EPS_PEAK_ASSIST=792;
global VE_EPS_PEAK_CURRENT=800;
global VE_EPS_PEAK_INPUT=808;
global VE_EPS_PEAK_TEMP=816;
global VE_EPS_PEAK_TWIST=824;
global VE_EPS_PEAK_RATE=832;
global VE_EPS_V_LIMIT=840;
global VE_EPS_I_LIMIT=848;
global VE_EPS_DERATE=856;
global VE_EPS_FLAGS=864;
global VE_EPS_COLUMN=872;
global VE_EPS_ROTOR=880;
global VE_EPS_RATIO=888;
global VE_EPS_INPUT=896;
global VE_BYTES=904;
global VEH_COLUMN_RATIO=15;

// Per axle, using left-hand hardpoints. The right side is mirrored.
global VA_X=0;
global VA_Y=8;
global VA_RADIUS=16;
global VA_PIVOT=24;
global VA_LOWER=48;
global VA_TOP=72;
global VA_CRANK=96;
global VA_ROD=120;
global VA_MASS=144;
global VA_SPIN_I=152;
global VA_SPRING=160;
global VA_BUMP_C=168;
global VA_REBOUND_C=176;
global VA_ARB=184;
global VA_TIRE_K=192;
global VA_TIRE_C=200;
global VA_SLIP_K=208;
global VA_CORNER_K=216;
global VA_BUMP_GAP=224;
global VA_STROKE=232;
global VA_DROOP=240;
global VA_STOP_K=248;
global VA_REST_LOAD=256;
global VA_PRELOAD=264;
global VA_COIL_BOTTOM=272;
global VA_COIL_TOP=280;
global VA_BOOT_BOTTOM=288;
global VA_BOOT_TOP=296;
global VA_CV_IN=304;
global VA_CV_OUT=312;
global VA_CAMBER_K=320;
global VA_STOP_LENGTH=328;
global VA_DAMPER_MAP=336;
global VA_DAMPER_N=344;
global VA_HAS_BAR=352;
global VA_BAR=360;
global VA_EYE=384;
global VA_LINK=408;
global VA_ACTIVE=432;
global VA_END_TURNS=440;
global VA_END_MM=448;
global VA_SOLID=456;
global VA_K_GEOMETRY=464;
global VA_TRIM_MR=472;
global VA_RELAX_X=480;
global VA_RELAX_Y=488;
global VA_TREAD_C=496;
global VA_TREAD_KX=504;
global VA_TREAD_KY=512;
global VA_LINK_K=520;
global VA_LINK_C=528;
global VA_TRANSVERSE_I=536;
global VA_PATCH_WIDTH=544;
global VA_TRAIL=552;
global VA_LEVER_I=560;
global VA_TORSION_K=568;
global VA_TORSION_C=576;
global VA_PIVOT_C=584;
global VA_AXIAL_K=592;
global VA_AXIAL_C=600;
global VA_TORSION_REF=608;
global VA_TORSION_MODULUS=616;
global VA_PLANE_X=624;
global VA_PLANE_Z=632;
global VA_PLANE_HEIGHT=640;
global VA_MIN_LEVER=648;
global VA_PLANE_MR=656;
global VA_FRAME_ID=664;
global VA_FRAME_LOCAL=672;
global VA_WISH=696;
global VA_FRAME_SLOT=704;
global VA_DROP=712;
global VA_TRIM_STRETCH=720;
// Front linkage at zero steer. VA_ROD is the arm on the upright.
global VA_CRANK_ARM=728;
global VA_TIE=752;
global VA_TIE_LENGTH2=776;
global VA_REVERSE_ROOT=784;
global VA_STEER_GAIN=792;
global VA_BYTES=800;

// Rigid mass properties. The shell uses the first mass moment and
// inertia about the original sprung reference. A drop link uses its
// centre relative to the installed eye and its centroidal tensor.
global VM_MASS=0;
global VM_OFFSET=8;
global VM_INERTIA=32;
global VM_BYTES=104;

// Solved linkage geometry. The hub, ball/foot and tie rod endpoints use
// assembly coordinates in metres. Cosines and sines avoid angle wraparound.
global VG_HUB=0;
global VG_LOWER=24;
global VG_STROKE=48;
global VG_ARM_C=56;
global VG_ARM_S=64;
global VG_STRUT_C=72;
global VG_STRUT_S=80;
global VG_STEER_C=88;
global VG_STEER_S=96;
global VG_INNER=104;
global VG_OUTER=128;
global VG_ERROR=152;
global VG_BYTES=160;

// Corner records start with the geometry above.
global VC_J=160;
global VC_MR=184;
global VC_ROAD=192;
global VC_LOAD=200;
global VC_FX=208;
global VC_FY=216;
global VC_SPRING=224;
global VC_DAMPER=232;
global VC_STOP=240;
global VC_ARB=248;
global VC_SLIP=256;
global VC_SLIP_ANGLE=264;
global VC_DEFL=272;
global VC_DZ=280;
global VC_SPEED=288;
global VC_HUB_V=296;
global VC_PEAK_LOAD=320;
global VC_MIN_LOAD=328;
global VC_MAX_TRAVEL=336;
global VC_MIN_TRAVEL=344;
global VC_MAX_STROKE=352;
global VC_MIN_STROKE=360;
global VC_LIFT_NS=368;
global VC_MAX_SPEED=376;
global VC_MAX_STOP=384;
global VC_MAX_TIRE=392;
global VC_QACC=400;
global VC_WQ=408;
global VC_BAR_ANGLE=432;
global VC_BAR_ERROR=440;
global VC_BAR_MAX=448;
global VC_HUB_POS=456;
global VC_NORMAL=480;
global VC_LINK_POS=504;
global VC_EYE_POS=528;
global VC_W=552;
global VC_BEARING_SPEED=576;
global VC_DRIVE=584;
global VC_BRAKE=592;
global VC_ROLLING=600;
global VC_MAX_FOOT=608;
global VC_ROAD_PLANE=616;
global VC_PATCH_LENGTH=624;
global VC_PATCH_GAIN=632;
global VC_PATCH_COUNT=640;
// Joint excursions needed to realize the solved pose, not catalog ratings.
global VC_FOOT=648;
global VC_TIE_INNER=656;
global VC_TIE_OUTER=664;
global VC_MAX_INNER=672;
global VC_MAX_OUTER=680;
global VC_CV_ANGLE=688;
global VC_CV_PLUNGE=696;
global VC_MAX_CV=704;
global VC_MAX_PLUNGE=712;
global VC_LINK_J=720;
global VC_LINK_FORCE=728;
global VC_MAX_LINK_FORCE=736;
global VC_LINK_FIRST=744;
global VC_LINK_TRAVEL=752;
global VC_LIFT_LOG=760;
global VC_JS=784;
global VC_WS=808;
global VC_W_BIAS=832;
global VC_STEER_Q=856;
global VC_STEER_S=864;
global VC_SEAT_J=872;
global VC_KNUCKLE_ANGLE=896;
global VC_KNUCKLE_RATE=904;
global VC_STOP_TORQUE=912;
global VC_STOP_OFFSET=920;
global VC_STOP_PEAK=928;
global VC_ANGLE_PEAK=936;
global VC_STEER_FIRST=944;
global VC_TRANSVERSE_W2=952;
global VC_TIRE_MZ=960;
global VC_TIRE_MZ_PEAK=968;
global VC_TRAIL=976;
global VC_TURN_RATE=984;
global VC_TREAD_X=992;
global VC_TREAD_Y=1000;
global VC_LINK_STRETCH=1008;
global VC_LINK_STRETCH_MAX=1016;
global VC_ARM_TORQUE=1024;
global VC_TWIST=1032;
global VC_TORSION=1040;
global VC_MAX_TWIST=1048;
global VC_MAX_TORSION=1056;
global VC_PLANE_GAP=1064;
global VC_PLANE_FORCE=1072;
global VC_PEAK_PLANE=1080;
global VC_MIN_GAP=1088;
global VC_HIT_COUNT=1096;
global VC_IMPULSE=1104;
global VC_FIRST_HIT=1112;
global VC_LINK_ARM=1120;
global VC_TOGGLE_FIRST=1128;
global VC_HIT_LOG=1136;
// Each angular bound stores f(q), f'(q), f''(q) and the normal lever arm.
global VC_BOUND=1144;
global VC_UPPER=1176;
global VC_BAR_MARGIN=1208;
global VC_TRANSFER=1216;
global VC_BRAKE_L=1224;
global VC_BRAKE_BIAS=1312;
global VC_BRAKE_FREE=1320;
global VC_BRAKE_CAP=1328;
global VC_BRAKE_ACCEL=1336;
global VC_HOLD_NS=1344;
global VC_MU=1352;
global VC_HOLD_LOG=1360;
global VC_SEAT_QQ=1384;
global VC_BAR_I=1408;
global VC_BAR_COUPLING=1416;
global VC_DROP_KIN=1504;
global VC_DROP_GRAV=1512;
global VC_DROP_POS=1520;
global VC_DROP_VEL=1544;
global VC_DROP_W=1568;
global VC_BALL_TILT=1592;
global VC_MAX_BALL_TILT=1600;
global VC_STEER_ARM=1608;
global VC_BYTES=1616;
// Interval log descriptor. The final endpoint is checkpointed separately.
global VI_DATA=0;
global VI_COUNT=8;
global VI_LAST=16;
global VEH_HIT_BYTES=40;
global VEH_INTERVAL_RECORDS=128;
global VEH_HIT_RECORDS=128;

fn veh_axle(v,i) {return load64(v+VE_AXLES)+(i/2)*VA_BYTES;}
fn veh_corner(v,i) {return load64(v+VE_CORNERS)+i*VC_BYTES;}
fn veh_crank(v,s) {
    if load64(v+VE_GEAR_I) {return s+VS_STEER;}
    return load64(v+VE_INPUT);
}
// With a driver torque source the handwheel is a free coordinate. The
// angle source prescribes its motion upstream of the torsion sensor.
fn veh_hand_angle(v,s) {
    if load64(v+VE_TORQUE_INPUT) {return load64(s+VS_HAND);}
    return f64_mul(load64(load64(v+VE_INPUT)),f64_from_i64(VEH_COLUMN_RATIO));
}
fn veh_handwheel(v) {return veh_hand_angle(v,load64(v+VE_STATE));}
fn veh_requested_angle(v,s) {
    if load64(v+VE_TORQUE_INPUT) {return f64_div(load64(s+VS_HAND),f64_from_i64(VEH_COLUMN_RATIO));}
    return load64(load64(v+VE_INPUT));
}
fn veh_gear_input(v,s) {
    if load64(v+VE_EPS) {return f64_div(load64(s+VS_COLUMN),f64_from_i64(VEH_COLUMN_RATIO));}
    return load64(load64(v+VE_INPUT));
}
fn veh_id(i) {if i==0 {return "FL";}if i==1 {return "FR";}if i==2 {return "RL";}return "RR";}
fn veh_side(i,x) {if i&1 {return cad_f64_neg(x);}return x;}
fn veh_zero(n) {return cad_la_zero(m_take(n),n/8);}
fn veh_sq(x) {return f64_mul(x,x);}
fn veh_norm_sq(x,y) {return f64_add(veh_sq(x),veh_sq(y));}
fn veh_muladd(a,b,c) {return f64_add(f64_mul(a,b),c);}
fn veh_pair(a,b,c,d) {return f64_add(f64_mul(a,b),f64_mul(c,d));}
fn veh_dif(a,b,c,d) {return f64_sub(f64_mul(a,b),f64_mul(c,d));}
fn veh_one_minus(x) {return f64_sub(cad_f64_one(),x);}
fn veh_ns(t) {return f64_to_i64_round(f64_mul(t,f64_from_i64(1000000000)));}
fn veh_mm(x) {return f64_mul(x,f64_from_i64(1000));}
fn veh_m(x) {return f64_div(x,f64_from_i64(1000));}
fn veh_deg(x) {return f64_mul(x,0x404ca5dc1a63c1f8);}
fn veh_rad(x) {return f64_mul(x,0x3f91df46a2529d39);}
fn veh_put3(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn veh_xyz(x,y,z) {return veh_put3(m_take(24),x,y,z);}
fn veh_mirror(i,p) {return veh_xyz(load64(p),veh_side(i,load64(p+8)),load64(p+16));}
fn veh_add(a,b) {return veh_xyz(f64_add(load64(a),load64(b)),f64_add(load64(a+8),load64(b+8)),f64_add(load64(a+16),load64(b+16)));}
fn veh_sub(a,b) {return veh_xyz(f64_sub(load64(a),load64(b)),f64_sub(load64(a+8),load64(b+8)),f64_sub(load64(a+16),load64(b+16)));}
fn veh_scale(a,k) {return veh_xyz(f64_mul(load64(a),k),f64_mul(load64(a+8),k),f64_mul(load64(a+16),k));}
fn veh_dot(a,b) {return f64_add(veh_pair(load64(a),load64(b),load64(a+8),load64(b+8)),f64_mul(load64(a+16),load64(b+16)));}
fn veh_cross(a,b) {
    return veh_xyz(veh_dif(load64(a+8),load64(b+16),load64(a+16),load64(b+8)),
        veh_dif(load64(a+16),load64(b),load64(a),load64(b+16)),
        veh_dif(load64(a),load64(b+8),load64(a+8),load64(b)));
}
fn veh_length(a) {return f64_sqrt(veh_dot(a,a));}
fn veh_unit(a) {return veh_scale(a,f64_div(cad_f64_one(),veh_length(a)));}
fn veh_acc(p,x) {store64(p,f64_add(load64(p),x));return 1;}
fn veh_acc3(p,x) {veh_acc(p,load64(x));veh_acc(p+8,load64(x+8));veh_acc(p+16,load64(x+16));return 1;}
fn veh_rotate(R,x) {return veh_xyz(veh_dot(R,x),veh_dot(R+24,x),veh_dot(R+48,x));}
fn veh_unrotate(R,x) {
    return veh_add(veh_add(veh_scale(R,load64(x)),veh_scale(R+24,load64(x+8))),veh_scale(R+48,load64(x+16)));
}
// Rz(yaw) Ry(pitch) Rx(roll), row-major.
fn veh_rotation(roll,pitch,yaw) {
    let a=f64_cos(roll);let b=f64_sin(roll);let c=f64_cos(pitch);let d=f64_sin(pitch);
    let e=f64_cos(yaw);let f=f64_sin(yaw);let ed=f64_mul(e,d);let fd=f64_mul(f,d);
    let R=m_take(72);
    veh_put3(R,f64_mul(e,c),veh_dif(ed,b,f,a),veh_pair(ed,a,f,b));
    veh_put3(R+24,f64_mul(f,c),veh_pair(fd,b,e,a),veh_dif(fd,a,e,b));
    veh_put3(R+48,cad_f64_neg(d),f64_mul(c,b),f64_mul(c,a));
    return R;
}
fn veh_euler_rate(euler,omega,out) {
    let roll=load64(euler);let pitch=load64(euler+8);
    let c=f64_cos(roll);let s=f64_sin(roll);let q=load64(omega+8);let r=load64(omega+16);
    let yaw_rate=f64_div(veh_pair(s,q,c,r),f64_cos(pitch));
    return veh_put3(out,veh_muladd(f64_sin(pitch),yaw_rate,load64(omega)),veh_dif(c,q,s,r),yaw_rate);
}
