// End-to-end tests for native Flexscript CAD simulation & optimization stack.
import "support/cli.flex";

global sim_frame=0;

fn before_all() {
    tc_setup();
    let root=ft_getenv("PUPPYCAD_OPENCAR_DIR");
    if !root || !load8(root) {root="designs/opencar";}
    sim_frame=ft_path_join(root,"Frame.pcad.ir");
    return 0;
}

fn after_all() {
    return tc_cleanup();
}

fn sim_make_box_doc() {
    // Copy a valid single-part fixture and assign aluminum so massComplete is true.
    let p=tc_path("sim-box.pcad");
    let raw=tc_read("tests/fixtures/extruded-rectangle.pcad");
    tc_write(p,raw);
    let info=tc_output(tc_project(p,"inspect"),0);
    let pid=j_string(tc_row(j_get(info,"document"),"items",0),"id");
    let ops=m_cat("[{\"op\":\"set_appearance\",\"target\":\"",m_cat(pid,"\",\"material\":\"aluminum\"}]"));
    let args=ft_vec_new();
    ft_vec_push(args,tc_editor);
    ft_vec_push(args,"--project");ft_vec_push(args,p);
    ft_vec_push(args,"apply");ft_vec_push(args,ops);
    let r=tc_output(args,0);
    ft_ok(j_value(j_get(r,"ok")),"assign aluminum to box fixture");
    return p;
}

fn sim_target() {
    if ft_exists(sim_frame) {return sim_frame;}
    return sim_make_box_doc();
}

fn sim_analyze(path,kind,spec_json) {
    let args=ft_vec_new();
    ft_vec_push(args,tc_editor);
    ft_vec_push(args,"--project");
    ft_vec_push(args,path);
    ft_vec_push(args,"analyze");
    ft_vec_push(args,kind);
    if m_len(spec_json) {ft_vec_push(args,spec_json);}
    return tc_output(args,0);
}

fn test_section_props_and_shell_audit() {
    let target=sim_target();
    let j=sim_analyze(target,"section_props","{\"profile\":\"hollow_rect\",\"widthMm\":80,\"heightMm\":120,\"wallMm\":3,\"material\":\"Aluminum 6061-T6\"}");
    ft_ok(j_value(j_get(j,"ok")),"section_props ok");
    ft_ok(j_get(j,"areaMm2")!=0,"areaMm2");
    ft_ok(j_get(j,"IxxMm4")!=0,"IxxMm4");
    ft_ok(j_get(j,"JMm4")!=0,"JMm4");
    ft_ok(j_get(j,"massKgPerM")!=0,"massKgPerM");

    let ja=sim_analyze(target,"shell_audit","{\"targetWallMm\":3}");
    ft_ok(j_value(j_get(ja,"ok")),"shell_audit ok");
    ft_gt(j_integer(ja,"candidateCount"),0,"shell_audit finds solid slabs");
    if ft_exists(sim_frame) {ft_gt(j_integer(ja,"candidateCount"),9,"OpenCar finds >=10 solid slabs");}
    ft_ok(j_get(ja,"estimatedSavingsKg")!=0,"estimatedSavingsKg");
    return 0;
}

fn test_mass_inertia_and_surface_area() {
    // 1. Standalone complete aluminum box: verify massComplete, surface area, inertia tensor, principal moments, radii of gyration.
    let box_p=sim_make_box_doc();
    let jb=tc_output(tc_project(box_p,"query --mass"),0);
    let mpb=j_get(jb,"massProperties");
    ft_ok(mpb!=0,"box massProperties present");
    ft_ok(j_value(j_get(mpb,"massComplete")),"box massComplete true");
    ft_ok(j_get(mpb,"totalSurfaceAreaMm2")!=0,"box totalSurfaceAreaMm2");
    ft_eq(cg_j_count(j_get(mpb,"inertiaTensorKgM2")),6,"box inertiaTensorKgM2 len 6");
    ft_eq(cg_j_count(j_get(mpb,"principalInertiaKgM2")),3,"box principalInertiaKgM2 len 3");
    ft_eq(cg_j_count(j_get(mpb,"radiiOfGyrationMm")),3,"box radiiOfGyrationMm len 3");

    // 2. OpenCar Frame surface area smoke check.
    if ft_exists(sim_frame) {
        let j=tc_output(tc_project(sim_frame,"query --mass"),0);
        let mp=j_get(j,"massProperties");
        ft_ok(mp!=0,"OpenCar massProperties present");
        ft_ok(j_get(mp,"totalSurfaceAreaMm2")!=0,"OpenCar totalSurfaceAreaMm2 present");
    }
    return 0;
}

fn test_beam_fea_and_size_opt() {
    let target=sim_target();
    let spec="{\"model\":{\"nodes\":[[0,-600,0],[0,600,0],[0,-600,500],[0,600,500],[2000,-600,0],[2000,600,0],[2000,-600,500],[2000,600,500]],\"elements\":[{\"n0\":0,\"n1\":4},{\"n0\":1,\"n1\":5},{\"n0\":2,\"n1\":6},{\"n0\":3,\"n1\":7},{\"n0\":0,\"n1\":1},{\"n0\":2,\"n1\":3},{\"n0\":0,\"n1\":2},{\"n0\":1,\"n1\":3},{\"n0\":4,\"n1\":5},{\"n0\":6,\"n1\":7},{\"n0\":4,\"n1\":6},{\"n0\":5,\"n1\":7},{\"n0\":0,\"n1\":5},{\"n0\":2,\"n1\":7},{\"n0\":4,\"n1\":7}],\"supports\":[{\"node\":0,\"mask\":63},{\"node\":1,\"mask\":63}],\"loads\":[{\"node\":4,\"fz\":2000},{\"node\":5,\"fz\":-2000}],\"torsionNodes\":[4,5,0,1],\"joints\":[{\"kind\":\"bolt\",\"axialN\":5000,\"shearN\":8000,\"boltDiaMm\":10,\"proofMpa\":600,\"count\":2,\"plateThickMm\":6,\"plateYieldMpa\":276}]}}";
    let j=sim_analyze(target,"beam_fea",spec);
    ft_ok(j_value(j_get(j,"converged")),"beam_fea converged");
    ft_ok(j_get(j,"torsionalStiffnessNmPerDeg")!=0,"Kt populated");
    ft_ok(j_get(j,"joints")!=0,"joints populated");

    if ft_exists(sim_frame) {
        let j2=sim_analyze(sim_frame,"size_opt","{\"initWallMm\":6,\"minWallMm\":2,\"maxWallMm\":8,\"minSafetyFactor\":2.0}");
        ft_ok(j_value(j_get(j2,"feasible")),"size_opt feasible");
        ft_ok(j_get(j2,"massSavedPct")!=0,"size_opt saved mass");
    }
    return 0;
}

fn test_solid_fea_and_topo_opt() {
    let target=sim_target();
    let jf=sim_analyze(target,"solid_fea","{\"boxMm\":[160,40,40],\"resolution\":12,\"loadForceN\":-1000}");
    ft_ok(j_value(j_get(jf,"converged")),"solid_fea converged");
    ft_gt(j_integer(jf,"activeVoxels"),0,"activeVoxels > 0");
    ft_ok(j_get(jf,"maxDisplacementMm")!=0,"maxDisplacementMm");

    let stl_out=tc_path("topo.stl");
    let tspec=m_cat("{\"boxMm\":[120,40,60],\"resolution\":10,\"volumeFraction\":0.45,\"maxIter\":10,\"outStl\":\"",m_cat(stl_out,"\"}")) ;
    let jt=sim_analyze(target,"topo_opt",tspec);
    ft_ok(j_value(j_get(jt,"converged")),"topo_opt converged");
    ft_gt(j_integer(jt,"meshTriangles"),11,"meshTriangles >= 12");
    ft_ok(ft_exists(stl_out),"topo STL written");
    return 0;
}

fn test_aero_and_crash_cli() {
    let target=sim_target();
    let ja=sim_analyze(target,"aero","{\"cd\":0.28,\"massKg\":600,\"batteryKwh\":30,\"speedKmh\":100}");
    ft_ok(j_value(j_get(ja,"ok")),"aero ok");
    ft_ok(j_get(ja,"frontalAreaM2")!=0,"frontalAreaM2");
    ft_ok(j_get(ja,"whPerKm")!=0,"whPerKm");
    ft_ok(j_get(ja,"rangeKm")!=0,"rangeKm");

    let cspec="{\"wallMm\":2.5,\"strikerMassKg\":150,\"impactSpeedMs\":8}";
    if ft_exists(sim_frame) {cspec="{\"target\":\"CrashCan_Front_L\",\"wallMm\":2.5,\"strikerMassKg\":150,\"impactSpeedMs\":8}";}
    let jc=sim_analyze(target,"crash",cspec);
    ft_ok(j_value(j_get(jc,"converged")),"crash converged");
    ft_ok(j_get(jc,"peakForceKn")!=0,"peakForceKn");
    ft_ok(j_get(jc,"absorbedEnergyJ")!=0,"absorbedEnergyJ");
    return 0;
}

fn test_aero_rdna_gpu_and_slice() {
    let box_p=sim_make_box_doc();
    // Exercise automatic selection with a real CFD solve. Request a long
    // axis above the CPU limit to check clamping without running the large
    // GPU slice workload in software on every CPU-only CI worker.
    let spec=tc_json("{\"runCfd\":true,\"backend\":\"auto\",\"wallMode\":\"moving_ground\",\"voxelMode\":\"surface_fill\",\"direction\":[-1,0,0],\"nx\":96,\"ny\":16,\"nz\":16,\"steps\":20,\"speedKmh\":100,\"massKg\":600,\"batteryKwh\":30}");
    let probe=sim_analyze(box_p,"aero",j_encode(spec));
    tc_fields(probe,"{\"ok\":true,\"cfdRan\":true,\"converged\":true}");
    if m_eq(j_string(probe,"cfdBackend"),"cpu") {
        ft_ok(!m_eq(ft_getenv("PUPPYCAD_TEST_GPU"),"1"),"requested RDNA backend must be available");
        tc_fields(probe,"{\"nx\":64,\"ny\":16,\"nz\":16,\"steps\":20}");
        return 0;
    }
    ft_str_eq(j_string(probe,"cfdBackend"),"rdna-gfx1201","automatic RDNA selection");
    let sl=tc_path("aero-rdna.bin");
    cg_j_int(spec,"ny",48);cg_j_int(spec,"nz",48);cg_j_int(spec,"steps",180);
    cg_j_text(spec,"outSlice",sl);
    let ja=sim_analyze(box_p,"aero",j_encode(spec));
    tc_fields(ja,"{\"ok\":true,\"cfdRan\":true,\"converged\":true,\"cfdBackend\":\"rdna-gfx1201\",\"nx\":96,\"ny\":48,\"nz\":48,\"steps\":180}");
    ft_gt(j_integer(ja,"nx"),64,"gpu nx > 64");
    ft_gt(j_integer(ja,"solidVoxels"),0,"gpu solidVoxels > 0");
    ft_ok(j_get(ja,"mlups")!=0,"gpu mlups reported");
    ft_ok(ft_exists(sl),"gpu slice file written");
    let fd=syscall(2,sl,0,0,0,0,0);
    let sz=0;
    if fd>=0 {sz=syscall(8,fd,0,2,0,0,0);syscall(3,fd,0,0,0,0,0);}
    ft_gt(sz,64,"slice has payload");
    let raw=tc_read(sl);
    ft_eq(load8(raw+0),80,"PCADLBM1 P");
    ft_eq(load8(raw+1),67,"PCADLBM1 C");
    ft_eq(load8(raw+2),65,"PCADLBM1 A");
    ft_eq(load8(raw+3),68,"PCADLBM1 D");
    ft_eq(load8(raw+4),76,"PCADLBM1 L");
    ft_eq(load8(raw+5),66,"PCADLBM1 B");
    ft_eq(load8(raw+6),77,"PCADLBM1 M");
    ft_eq(load8(raw+7),49,"PCADLBM1 1");
    ft_eq(load8(raw+8),96,"slice header nx=96");
    return 0;
}

fn test_structural_and_aero_requirements() {
    if !ft_exists(sim_frame) {return 0;}
    let ok_spec="{\"version\":1,\"assembly\":\"Frame\",\"rules\":[{\"id\":\"kt\",\"type\":\"structural\",\"minTorsionalStiffnessNmPerDeg\":500,\"minSafetyFactor\":2.0},{\"id\":\"af\",\"type\":\"aero\",\"maxFrontalAreaM2\":5.0,\"maxWhPerKm\":250,\"cd\":0.30,\"massKg\":600,\"speedKmh\":100}]}";
    let jo=tc_input(tc_project(sim_frame,"check-requirements -"),ok_spec,0);
    ft_ok(j_value(j_get(jo,"passed")),"structural+aero rules pass");

    let bad_spec="{\"version\":1,\"assembly\":\"Frame\",\"rules\":[{\"id\":\"kt_hi\",\"type\":\"structural\",\"minTorsionalStiffnessNmPerDeg\":999999},{\"id\":\"af_lo\",\"type\":\"aero\",\"maxFrontalAreaM2\":0.01}]}";
    let jb=tc_input(tc_project(sim_frame,"check-requirements -"),bad_spec,1);
    ft_ok(!j_value(j_get(jb,"passed")),"bad structural+aero rules fail");
    ft_eq(j_integer(jb,"failedCount"),2,"both bad rules failed");
    return 0;
}

fn test_mcp_tools_include_cad_analyze() {
    let args=ft_vec_new();
    ft_vec_push(args,tc_editor);
    ft_vec_push(args,"--mcp");
    let raw=tc_input(args,"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\",\"params\":{}}\n",0);
    let list=j_encode(raw);
    ft_str_has(list,"cad_analyze","cad_analyze registered");
    ft_str_has(list,"include_fea","include_fea registered");
    ft_str_has(list,"include_audit","include_audit registered");
    ft_str_has(list,"include_aero","include_aero registered");
    return 0;
}

fn test_overlay_cg_and_audit_render() {
    let target=sim_target();
    let png=tc_path("frame-audit-cg.png");
    let args=ft_vec_new();
    ft_vec_push(args,tc_editor);
    ft_vec_push(args,"--render");
    ft_vec_push(args,target);
    ft_vec_push(args,png);
    tc_args(args,"--clean --studio --fit --cg-overlay --audit-overlay");
    let r=tc_output(args,0);
    ft_ok(j_value(j_get(r,"ok")),"render ok");
    ft_ok(ft_exists(png),"overlay PNG created");
    return 0;
}
