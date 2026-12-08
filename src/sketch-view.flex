global puppy_sketch=0;
global puppy_sketch_material=0;
global puppy_sketch_mesh=0;

fn puppy_sketch_open() {
    puppy_sketch_material=render_sketch_material(puppy_device);
    puppy_sketch_mesh=render_sketch_mesh(puppy_device);
    return puppy_sketch_material && puppy_sketch_mesh;
}
fn puppy_draw_sketch(w,h) {
    let project=cad_project_open(puppy_history+24);
    let region=puppy_profile(project,puppy_feature(project));
    if !region {return 0;}
    // Holes are strictly inside the outer loop, so its bounds frame the region.
    let outer=load64(cg_at(region,0));let first=cg_at(outer,0);
    let xmin=load64(first);let xmax=xmin;let ymin=load64(first+8);let ymax=ymin;let i=1;
    while i<cg_count(outer) {
        let point=cg_at(outer,i);let x=load64(point);let y=load64(point+8);
        if x<xmin {xmin=x;}if x>xmax {xmax=x;}if y<ymin {ymin=y;}if y>ymax {ymax=y;}
        i=i+1;
    }
    let width=xmax-xmin;let height=ymax-ymin;
    if width*h>height*w {height=width*h/w;}else {width=height*w/h;}
    if !width || !height {return 0;}
    render_sketch_set_2d(puppy_sketch_material);
    render_sketch_set_guide(puppy_sketch_material,0);
    render_material_depth(puppy_sketch_material,0,1);
    i=0;
    while i<cg_count(region) {
        let points=load64(cg_at(region,i));let count=cg_count(points);let data=m_take(count*12);let j=0;
        while j<count {
            let p=cg_at(points,j);
            render_float(data+j*12,(2*load64(p)-xmin-xmax)*7,width*10);
            render_float(data+j*12+4,(2*load64(p+8)-ymin-ymax)*7,height*10);
            render_float(data+j*12+8,0,1);j=j+1;
        }
        if !render_mesh_upload(puppy_sketch_mesh,data,count,0x88e8)
            || !render_sketch_draw(puppy_sketch_material,puppy_sketch_mesh,2,0,count) {return 0;}
        i=i+1;
    }
    return 1;
}
