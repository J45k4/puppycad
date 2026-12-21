import "eps.flex";
import "steering-sweep.flex";

fn veh_eps_rpm(e,rate) {
    return f64_div(f64_mul(load64(e+EP_N),veh_deg(rate)),f64_from_i64(6));
}
fn veh_eps_energy(v,s) {
    let e=load64(v+VE_EPS);let o=j_object();
    let magnetic=veh_eps_magnetic(e,s);
    let loss=f64_add(f64_add(load64(s+VS_COPPER_J),load64(s+VS_INVERTER_J)),
        f64_add(load64(s+VS_REDUCER_J),load64(s+VS_DUMP_J)));
    let heat=f64_mul(load64(e+EP_CAPACITY),f64_sub(load64(s+VS_WINDING),load64(e+EP_START)));
    veh_number(o,"driverJ",load64(s+VS_HAND_J));veh_number(o,"assistJ",load64(s+VS_ASSIST_J));
    veh_number(o,"busJ",load64(s+VS_BUS_J));veh_number(o,"magneticJ",magnetic);
    veh_number(o,"copperJ",load64(s+VS_COPPER_J));veh_number(o,"inverterJ",load64(s+VS_INVERTER_J));
    veh_number(o,"clampJ",load64(s+VS_DUMP_J));veh_number(o,"reducerJ",load64(s+VS_REDUCER_J));
    veh_number(o,"coolingJ",load64(s+VS_COOLING_J));veh_number(o,"windingChangeJ",heat);
    veh_number(o,"electricalErrorJ",f64_sub(f64_sub(load64(s+VS_BUS_J),load64(s+VS_ASSIST_J)),f64_add(loss,magnetic)));
    veh_number(o,"thermalErrorJ",f64_sub(f64_sub(load64(s+VS_COPPER_J),load64(s+VS_COOLING_J)),heat));
    return o;
}
fn veh_eps_sample(v,s) {
    let e=load64(v+VE_EPS);let o=j_object();let rate=load64(s+VS_COLUMN_RATE);
    let flags=load64(v+VE_EPS_FLAGS);
    cg_j_text(o,"status",veh_eps_status(v));j_add(o,"powered",j_new(5,!load64(v+VE_EPS_STATUS)));
    veh_number(o,"driverTorqueNm",load64(v+VE_EPS_HAND));
    veh_number(o,"handwheelRateDegPerSec",veh_deg(veh_eps_hand_rate(v,s)));
    veh_number(o,"columnDeg",veh_deg(load64(s+VS_COLUMN)));
    veh_number(o,"columnRateDegPerSec",veh_deg(rate));
    veh_number(o,"twistDeg",veh_deg(f64_sub(veh_hand_angle(v,s),load64(s+VS_COLUMN))));
    veh_number(o,"sensorNm",load64(v+VE_EPS_SENSE));
    veh_number(o,"boostGain",load64(v+VE_EPS_GAIN));
    veh_number(o,"assistNm",load64(v+VE_EPS_ASSIST));
    veh_number(o,"motorNm",f64_mul(load64(e+EP_KT),load64(s+VS_CURRENT)));
    veh_number(o,"motorRpm",veh_eps_rpm(e,rate));
    veh_number(o,"currentA",load64(s+VS_CURRENT));veh_number(o,"targetA",load64(v+VE_EPS_TARGET));
    veh_number(o,"limitA",load64(v+VE_EPS_LIMIT));veh_number(o,"backEmfV",load64(v+VE_EPS_EMF));
    veh_number(o,"driveV",load64(v+VE_EPS_VOLTS));
    let volts=load64(e+EP_SUPPLY);let current=0;
    if load64(v+VE_EPS_STATUS)==EP_POWER {volts=0;}
    if f64_gt(volts,0) {current=f64_div(load64(v+VE_EPS_BUS_W),volts);}
    veh_number(o,"supplyV",volts);veh_number(o,"busA",current);
    veh_number(o,"busW",load64(v+VE_EPS_BUS_W));veh_number(o,"copperW",load64(v+VE_EPS_HEAT));
    veh_number(o,"windingC",load64(s+VS_WINDING));
    j_add(o,"currentLimited",j_new(5,!!(flags&1)));j_add(o,"voltageLimited",j_new(5,!!(flags&2)));
    j_add(o,"derated",j_new(5,!!(flags&4)));j_add(o,"energy",veh_eps_energy(v,s));
    return o;
}
fn veh_eps_report(v,warnings) {
    let e=load64(v+VE_EPS);let s=load64(v+VE_STATE);let o=j_object();
    let status=load64(v+VE_EPS_STATUS);
    cg_j_text(o,"model","column");cg_j_text(o,"status",veh_eps_status(v));
    let source="angle";if load64(v+VE_TORQUE_INPUT) {source="torque";}
    cg_j_text(o,"input",source);
    veh_number(o,"reduction",load64(e+EP_N));veh_number(o,"supplyV",load64(e+EP_SUPPLY));
    veh_number(o,"maxAbsDriverTorqueNm",load64(v+VE_EPS_PEAK_HAND));
    veh_number(o,"maxAbsAssistNm",load64(v+VE_EPS_PEAK_ASSIST));
    veh_number(o,"maxAbsCurrentA",load64(v+VE_EPS_PEAK_CURRENT));
    veh_number(o,"maxBusW",load64(v+VE_EPS_PEAK_INPUT));
    veh_number(o,"maxWindingC",load64(v+VE_EPS_PEAK_TEMP));
    veh_number(o,"maxAbsTwistDeg",veh_deg(load64(v+VE_EPS_PEAK_TWIST)));
    veh_number(o,"maxAbsMotorRpm",veh_eps_rpm(e,load64(v+VE_EPS_PEAK_RATE)));
    j_add(o,"currentLimited",j_new(5,load64(v+VE_EPS_I_LIMIT)));
    j_add(o,"voltageLimited",j_new(5,load64(v+VE_EPS_V_LIMIT)));
    j_add(o,"derated",j_new(5,load64(v+VE_EPS_DERATE)));
    if status>=EP_POWER {
        veh_number(o,"tripMs",cad_f64_frac(load64(v+VE_EPS_TRIP_US),1000));
        j_add(warnings,0,j_text(m_cat("EPS assist disconnected after ",veh_eps_status(v))));
    }
    if load64(v+VE_EPS_DERATE) {j_add(warnings,0,j_text("EPS current derated by winding temperature"));}
    j_add(o,"energy",veh_eps_energy(v,s));
    return o;
}
