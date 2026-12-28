// Exercise the deployed executable and the code objects beside it.
import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn compute_run(mode,command) {
    let args=tc_cmd("--compute-stats --compute");ft_vec_push(args,mode);
    return tc_run(tc_args(args,command),0);
}
fn compute_compare(command) {
    let cpu=compute_run("cpu",command);let gpu=compute_run("gpu",command);
    ft_str_eq(ft_proc_stdout(gpu),ft_proc_stdout(cpu),"CPU and GPU command output");
    let report=tc_json(ft_proc_stderr(gpu));
    ft_eq(j_integer(report,"fallbacks"),0,"No fallback during hardware test");
    ft_gt(j_integer(report,"gpu_jobs"),0,"Actual hardware dispatch");
    return j_get(report,"gpu_kernels");
}
fn test_compute_cli() {
    let info=tc_output(tc_cmd("--compute cpu --compute-info"),0);
    tc_fields(info,"{\"mode\":\"cpu\",\"cpu_jobs\":0,\"gpu_jobs\":0,\"fallbacks\":0}");
    ft_ok(!j_get(info,"device"),"CPU diagnostics do not initialize ROCr");
    ft_ok(!j_value(j_get(j_get(info,"available"),"gyroid")),"Device kernels disabled");
    let bad=tc_run(tc_cmd("--compute bogus --help"),1);
    ft_str_has(ft_proc_stderr(bad),"Expected --compute","Unknown mode");
    let run=compute_run("auto","--project tests/fixtures/assembly.pcad query --mrc");
    let stats=tc_json(ft_proc_stderr(run));
    ft_eq(j_integer(stats,"gpu_jobs"),0,"Small assembly stays on CPU");
    ft_ok(!j_get(stats,"device"),"Lazy startup");
    ft_ok(j_get(tc_json(ft_proc_stdout(run)),"mrc"),"Statistics do not pollute command JSON");
    return 0;
}
fn test_compute_missing_sidecars() {
    let command="--project examples/solid-tools.pcad.ir query --mrc";
    let cpu=compute_run("cpu",command);
    let len=m_take(8);let bin=ft_read_file(tc_editor,len);ft_require(bin,"Read editor binary");
    let copy=tc_path("standalone");ft_require_eq(ft_write_file(copy,bin,load64(len),448),0,"Copy editor without kernels");
    let args=tc_args(ft_vec_push(ft_vec_new(),copy),"--compute gpu --compute-stats");
    let result=tc_run(tc_args(args,command),0);
    ft_str_eq(ft_proc_stdout(result),ft_proc_stdout(cpu),"Missing kernels preserve command output");
    let stats=tc_json(ft_proc_stderr(result));
    ft_gt(j_integer(stats,"fallbacks"),0,"Missing kernels reported");
    ft_eq(j_integer(stats,"gpu_jobs"),0,"No pretend GPU dispatch");
    ft_str_eq(j_string(stats,"last_fallback"),"Kernel unavailable","Kernel directory belongs to executable");
    return 0;
}
fn test_compute_device_batch_paths() {
    if !m_eq(ft_getenv("PUPPYCAD_TEST_GPU"),"1") {ft_skip("set PUPPYCAD_TEST_GPU=1 on gfx1201");return 0;}
    let info=tc_output(tc_cmd("--compute-info"),0);
    ft_str_eq(j_string(info,"device"),"gfx1201","Native RDNA device");
    let jobs=compute_compare("--project examples/solid-tools.pcad.ir query --mrc");
    ft_gt(j_integer(jobs,"gyroid"),0,"Field");
    ft_gt(j_integer(jobs,"cells"),0,"Cell masks");
    ft_gt(j_integer(jobs,"normals"),0,"Face normals");
    ft_gt(j_integer(jobs,"warp"),0,"Bend and twist");
    ft_gt(j_integer(jobs,"pairs"),0,"Mechanical broad phase");
    let scan=compute_compare("--project examples/solid-tools.pcad.ir slice --part part-sheet --layer 5 --all-layers");
    ft_gt(j_integer(scan,"slices"),1,"More than one batch of layers");
    compute_compare("--project tests/fixtures/extruded-rectangle.pcad slice --layer-height 0.23 --all-layers");
    return 0;
}
fn test_compute_device_exports() {
    if !m_eq(ft_getenv("PUPPYCAD_TEST_GPU"),"1") {ft_skip("set PUPPYCAD_TEST_GPU=1 on gfx1201");return 0;}
    let cmd="--export examples/solid-tools.pcad.ir ";
    compute_run("cpu",m_cat(cmd,tc_path("cpu.stl")));
    let run=compute_run("gpu",m_cat(cmd,tc_path("gpu.stl")));
    ft_gt(j_integer(tc_json(ft_proc_stderr(run)),"gpu_jobs"),0,"GPU STL export");
    let names=j_parse("[\"Gyroid-sheet\",\"Twisted-bar\",\"Bent-strip\",\"Dovetail-key\",\"Dovetail-guide\"]");
    let name=pc_first(names);
    while name {
        let suffix=m_cat("-",m_cat(j_value(name),".stl"));
        let len=m_take(8);let data=ft_read_file(tc_path(m_cat("cpu",suffix)),len);ft_require(data,"Reference STL");
        tc_unchanged(tc_path(m_cat("gpu",suffix)),data,load64(len));
        name=load64(name+24);
    }
    return 0;
}
