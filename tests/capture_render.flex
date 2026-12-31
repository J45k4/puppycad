import "support/display.flex";
import "support/images.flex";
import "support/cylinder-grid.flex";

fn before_all() {
    xv_setup("1280x800x24");
    ft_setenv("PUPPYCAD_LIVE_DISABLE","1");
    return 0;
}
fn after_all() {
    if im_context {image_context_free(im_context);}
    return xv_cleanup();
}

fn clean_frame(name,options,preset) {
    let path=tc_path(name);
    let meta=tc_render(tc_arm,path,options);
    let scene=j_get(meta,"viewport");
    ft_require(j_value(j_get(scene,"retained")),"retained engine submitted the geometry");
    ft_str_eq(j_string(scene,"preset"),preset,"requested lighting");
    ft_gt(j_integer(scene,"geometryBytes"),0,"initial geometry upload");
    ft_eq(j_integer(scene,"shadowUpdates"),m_eq(preset,"studio"),"only Studio renders the shadow map");
    ft_gt(tc_file_size(path),15000,"full PNG");
    let image=tc_image_read(path);
    ft_eq(image_width(image),j_integer(meta,"width"),"PNG width");
    ft_eq(image_height(image),j_integer(meta,"height"),"PNG height");
    tc_image_save(image,ft_path_join("workdir",name));
    image_free(image);
    return path;
}

fn test_capture_two_lighting_presets() {
    let studio=clean_frame("render-clean-studio.png","--clean --studio --grid --dims --no-planes --fit","studio");
    let dark=clean_frame("render-clean-design.png","--clean --studio --design --grid --dims --no-planes --fit","design");
    ft_ok(!tc_files_same(studio,dark),"lighting changes with identical camera and overlays");
    clean_frame("render-dark-planes.png","--clean --planes --grid --fit","design");
    return 0;
}

// 1,008 cylinders with 252 triangles apiece exercise the full XL viewport.
fn test_capture_large_assembly_picking_cache() {
    // The full picking cache and vertex upload both exceed 16 MiB here.
    let doc=tc_cylinder_grid(28,36,64);
    cg_j_text(j_get(tc_row(doc,"items",1),"data"),"meshBudget","xl");
    let assembly=tc_write(tc_path("grid.json"),j_encode(doc));
    let path=tc_path("grid.png");
    let meta=tc_render(assembly,path,"--clean --no-planes --fit --width 800 --height 640");
    let scene=j_get(meta,"viewport");
    ft_eq(j_integer(scene,"parts"),1008,"all cylinders in the retained scene");
    ft_eq(j_integer(scene,"geometryBytes"),252*3*32,"one full-resolution cylinder mesh");
    ft_eq(j_integer(scene,"instanceBytes"),1008*80,"one transform per cylinder");
    ft_eq(j_integer(scene,"draws"),2,"one instanced depth pass and one colour pass");
    let image=tc_image_read(path);
    let background=tc_pixel(image,0,0);
    let pixels=tc_count_pixels(image,0,0,800,640,background,3);
    ft_gt(800*640-pixels,10000,"cylinders appear in the rendered assembly");
    tc_image_save(image,"workdir/render-xl-assembly.png");
    image_free(image);
    return 0;
}

fn test_capture_turntable() {
    let path=tc_path("turntable.gif");
    let meta=tc_render(tc_arm,path,"--clean --studio --grid --dims --no-planes --frames 12 --fps 12 --fit");
    ft_eq(j_integer(meta,"frames"),12,"turntable frames");
    ft_gt(tc_file_size(path),10000,"turntable output");
    let raw=tc_read(path);
    ft_bytes_eq(raw,"GIF",3,"GIF header");
    ft_eq(ft_write_file("workdir/render-turntable.gif",raw,tc_file_size(path),384),0,"save preview");
    return 0;
}

fn test_capture_moving_assembly_returns_home() {
    let doc=tc_load(tc_arm);
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    cg_j_set(tc_data(doc),"animations",tc_json("[{\"id\":\"test-cycle\",\"name\":\"Cycle\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"mate-elbow\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":30},{\"t\":500,\"angle\":-50},{\"t\":1000,\"angle\":30}]}]}]"));
    let source=tc_write(tc_path("moving.pcad"),j_encode(doc));
    let frames=tc_path("frames");
    let meta=tc_render(source,frames,"--record --animation Cycle --frames 5 --no-planes --width 480 --height 320");
    ft_eq(j_integer(meta,"frames"),5,"five recorded frames");
    let files=ft_dir_entries(frames);
    ft_require_eq(ft_vec_len(files),5,"one PNG per sample");
    ft_vec_sort_strings(files);
    let paths=ft_vec_new();let i=0;
    while i<5 {
        let name=ft_vec_get(files,i);
        ft_ok(ft_p_starts(name,"frame-") && ft_p_ends(name,".png"),"frame file name");
        let path=ft_path_join(frames,name);
        let k=0;
        while k<i {
            ft_eq(tc_files_same(ft_vec_get(paths,k),path),i+k==4,"only mirrored poses are identical");
            k=k+1;
        }
        ft_vec_push(paths,path);i=i+1;
    }
    return 0;
}
