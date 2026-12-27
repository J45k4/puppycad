import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn gear_reject(spec) {
    let path=tc_write(tc_path("bad.json"),spec);
    let r=tc_run(ft_vec_push(tc_cmd("--gear-profile"),path),1);
    ft_gt(m_len(ft_proc_stderr(r)),0,"explain invalid input");
    ft_eq(m_len(ft_proc_stdout(r)),0,"no incomplete contour");
    return 0;
}

fn gear_outline(spec,segments) {
    let result=tc_input(tc_cmd("--gear-profile -"),spec,0);
    let points=j_get(result,"pointsMm");
    ft_eq(cg_j_count(points),segments,"number of points");
    let start=pc_first(points);let p=start;let area=0;
    while p {
        let q=load64(p+24);if !q {q=start;}
        let x=tc_num(tc_at(p,0));let y=tc_num(tc_at(p,1));
        let u=tc_num(tc_at(q,0));let v=tc_num(tc_at(q,1));
        ft_ok(x!=u || y!=v,"no coincident edge");
        area=area+x*v-y*u;p=load64(p+24);
    }
    ft_gt(area,0,"counterclockwise boundary");
    return result;
}

fn test_pinion_shift_pitch_and_profile_symmetry() {
    let profile=gear_outline("{\"teeth\":13,\"moduleMm\":0.75,\"profileShift\":0.3,\"tipReliefMm\":0.03,\"thinningMm\":0.03375}",364);
    tc_fields(profile,"{\"ok\":true,\"teeth\":13,\"internal\":false,\"pitchDiameterMm\":9.75,\"baseDiameterMm\":9.162003,\"tipDiameterMm\":11.64,\"rootDiameterMm\":8.325,\"pitchThicknessMm\":1.308134}");
    let points=j_get(profile,"pointsMm");let i=0;
    while i<13 {
        let a=tc_at(points,i);let b=tc_at(points,26-i);
        ft_eq(tc_num(tc_at(a,0)),tc_num(tc_at(b,0)),"flank symmetry x");
        ft_eq(tc_num(tc_at(a,1)),-tc_num(tc_at(b,1)),"flank symmetry y");i=i+1;
    }
    tc_expect(tc_get(profile,"pointsMm/13"),tc_json("[5.82,0]"),"tooth axis");
    return 0;
}

fn test_internal_space_phase_and_refinement() {
    let gear=gear_outline("{\"teeth\":78,\"internal\":true,\"moduleMm\":0.75,\"profileShift\":0.3,\"tipReliefMm\":0.03,\"thinningMm\":0.03375,\"flankSegments\":7,\"phaseDeg\":90}",1872);
    tc_fields(gear,"{\"internal\":true,\"pitchDiameterMm\":58.5,\"rootDiameterMm\":60.825,\"tipDiameterMm\":57.51,\"pitchThicknessMm\":0.980561}");
    tc_expect(tc_get(gear,"pointsMm/11"),tc_json("[0,30.4125]"),"space axis");
    let fine=gear_outline("{\"teeth\":35,\"moduleMm\":0.75,\"flankSegments\":32,\"filletSegments\":8,\"arcSegments\":4}",3080);
    ft_gt(tc_num(j_get(fine,"startRoll")),0,"fillet meets involute above base");
    tc_fields(fine,"{\"flankSegments\":32,\"filletSegments\":8,\"arcSegments\":4}");
    let coarse=tc_input(tc_cmd("--gear-profile -"),"{\"teeth\":35,\"moduleMm\":0.75}",0);
    ft_lt(tc_num(j_get(fine,"chordErrorBoundMm")),tc_num(j_get(coarse,"chordErrorBoundMm")),"refinement lowers chord bound");
    ft_gt(tc_num(j_get(fine,"chordErrorBoundMm")),0,"finite sampling still carries an error bound");
    return 0;
}

fn test_refuse_impossible_or_ambiguous_teeth() {
    gear_reject("{\"teeth\":13,\"moduleMm\":0.75}");
    gear_reject("{\"teeth\":12,\"internal\":true,\"moduleMm\":1}");
    gear_reject("{\"teeth\":30,\"moduleMm\":0}");
    gear_reject("{\"teeth\":30,\"moduleMm\":1,\"filletMm\":0.6}");
    gear_reject("{\"teeth\":30,\"moduleMm\":1,\"flankSegments\":1}");
    gear_reject("{\"teeth\":30,\"moduleMm\":1,\"thiningMm\":0.03}");
    gear_reject("{\"teeth\":400,\"moduleMm\":1,\"flankSegments\":128}");
    gear_reject("{\"teeth\":30,\"moduleMm\":1,\"internal\":1}");
    gear_reject("{\"teeth\":30,\"moduleMm\":1,\"teeth\":35}");
    gear_reject("null");
    return 0;
}
