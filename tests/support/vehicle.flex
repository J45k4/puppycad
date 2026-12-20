import "cli.flex";

fn vt_fixture() {return "tests/fixtures/physics/four-post.pcad";}
fn vt_analysis(path,spec,status) {
    return tc_output(ft_vec_push(tc_project(path,"analyze vehicle"),spec),status);
}
fn vt_run(spec) {
    let result=vt_analysis(vt_fixture(),spec,0);
    tc_fields(result,"{\"ok\":true,\"fault\":0,\"kind\":\"vehicle\",\"degreesOfFreedom\":14,\"validatedAgainstVehicle\":false}");
    return result;
}
fn vt_num(result,path) {return tc_num(tc_get(result,path));}
fn vt_near(result,path,num,tol) {return tc_near(tc_get(result,path),num,tol,path);}
fn vt_error(path,spec,expected) {
    let err=vt_analysis(path,spec,1);
    tc_fields(err,"{\"ok\":false}");ft_str_has(j_string(err,"error"),expected,"vehicle input diagnostics");return 1;
}
fn vt_first_road(samples,id) {
    let sample=pc_first(samples);
    while sample {
        if tc_num(j_get(j_get(j_get(sample,"wheels"),id),"roadMm")) {return j_integer(sample,"timeMs");}
        sample=load64(sample+24);
    }
    return -1;
}
