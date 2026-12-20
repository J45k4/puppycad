// Unit tests for shared Flexscript render_view, render_orbit, projection, frustum, and view-cube helpers.
import "test";
import "render";

fn rv_abs(n) {if n<0 {return -n;}return n;}

fn test_render_view_project_unproject_roundtrip() {
    let v=render_view();
    let xyd=alloc(24);let ro=alloc(24);let rd=alloc(24);let pt=alloc(24);
    ft_require(render_view_look_at_xyz(v,0,0,5000,0,0,0,0,1000000,0,801,601,1900000,50,50000),"look_at succeeds");
    ft_require(render_view_project_mm(v,400,-250,0,xyd),"project_mm perspective");
    ft_require(render_view_unproject_ray(v,load64(xyd),load64(xyd+8),ro,rd),"unproject perspective");
    ft_require(render_ray_point(pt,ro,rd,load64(xyd+16)),"ray point");
    ft_lt(rv_abs(load64(pt)/1000-400000),8000,"perspective round-trip X");
    ft_lt(rv_abs(load64(pt+8)/1000+250000),8000,"perspective round-trip Y");

    let orb=render_orbit(RENDER_UP_Z);
    render_orbit_set_ortho(orb,1);
    render_orbit_standard_view(orb,0);
    ft_require(render_orbit_sync_view(orb,v,801,601),"sync ortho-focal view");
    ft_require(render_view_project_nm(v,25000000,0,10000000,xyd),"project_nm ortho-focal");
    ft_require(render_view_unproject_ray(v,load64(xyd),load64(xyd+8),ro,rd),"unproject ortho-focal");
    ft_lt(rv_abs(load64(ro)-25000000),1000000,"ortho-focal origin X");
    ft_lt(rv_abs(load64(ro+16)-10000000),1000000,"ortho-focal origin Z");

    ft_require(render_view_ortho(v,0,5000,0,0,-1000000,0,400,300,8000,800,600,RENDER_UP_Y),"ortho-box vertical pole");
    ft_require(render_view_project_mm(v,100,4000,-50,xyd),"project_mm ortho-box");
    ft_require(render_view_unproject_ray(v,load64(xyd),load64(xyd+8),ro,rd),"unproject ortho-box");
    ft_eq(load64(rd+8),-1000000,"ortho-box forward -Y");
    ft_le(rv_abs(load64(ro)/1000000-100),1,"ortho-box origin X");
    ft_le(rv_abs(load64(ro+16)/1000000+50),1,"ortho-box origin Z");

    syscall(11,v,render_view_bytes(),0,0,0,0);
    syscall(11,orb,render_orbit_bytes(),0,0,0,0);
    syscall(11,xyd,24,0,0,0,0);syscall(11,ro,24,0,0,0,0);syscall(11,rd,24,0,0,0,0);syscall(11,pt,24,0,0,0,0);
    return 0;
}

fn test_render_orbit_z_and_y_up() {
    let v=render_view();
    let oz=render_orbit(RENDER_UP_Z);
    let oy=render_orbit(RENDER_UP_Y);
    let low=alloc(24);let high=alloc(24);let hit=alloc(24);let xyd=alloc(24);
    store64(low,-100000000);store64(low+8,-50000000);store64(low+16,0);
    store64(high,100000000);store64(high+8,50000000);store64(high+16,40000000);
    ft_require(render_orbit_frame_bounds(oz,low,high),"frame_bounds Z-up");
    ft_eq(render_orbit_radius(oz),200,"radius from 200 mm span");
    render_orbit_standard_view(oz,0);

    let snap=alloc(render_orbit_state_bytes());
    render_orbit_save(oz,snap);

    store64(hit,50000000);store64(hit+8,0);store64(hit+16,20000000);
    ft_require(render_orbit_begin(oz,v,RENDER_DRAG_ORBIT,480,300,hit,800,600),"orbit begin");
    ft_eq(render_orbit_move(oz,v,481,301,800,600),0,"deadzone suppresses small delta");
    ft_eq(render_orbit_moved(oz),0,"moved stays 0 inside deadzone");
    ft_require(render_orbit_move(oz,v,560,330,800,600),"orbit drag");
    ft_eq(render_orbit_moved(oz),1,"moved becomes 1 after drag");
    ft_require(render_view_project_nm(v,50000000,0,20000000,xyd),"project anchored point");
    ft_le(rv_abs(load64(xyd)-480),2,"pivot X anchored");
    ft_le(rv_abs(load64(xyd+8)-300),2,"pivot Y anchored");
    ft_require(render_orbit_end(oz) && !render_orbit_active(oz),"orbit end clears active");

    ft_require(render_orbit_zoom_wheel(oz,v,2,520,260,800,600,1),"zoom_wheel in");
    ft_lt(render_orbit_zoom(oz),280,"zoom decreased");
    render_orbit_load(oz,snap);
    ft_eq(render_orbit_zoom(oz),280,"save/load restores zoom");

    ft_eq(render_orbit_up_axis(oy),RENDER_UP_Y,"Y-up orbit axis");
    ft_require(render_orbit_begin(oy,v,RENDER_DRAG_PAN,400,300,0,800,600),"Y-up pan begin");
    ft_require(render_orbit_move(oy,v,440,320,800,600) && render_orbit_end(oy),"Y-up pan drag");

    syscall(11,v,render_view_bytes(),0,0,0,0);
    syscall(11,oz,render_orbit_bytes(),0,0,0,0);syscall(11,oy,render_orbit_bytes(),0,0,0,0);
    syscall(11,low,24,0,0,0,0);syscall(11,high,24,0,0,0,0);syscall(11,hit,24,0,0,0,0);
    syscall(11,xyd,24,0,0,0,0);syscall(11,snap,render_orbit_state_bytes(),0,0,0,0);
    return 0;
}

fn test_render_view_in_frustum() {
    let v=render_view();
    ft_require(render_view_look_at_xyz(v,0,0,5000,0,0,0,0,1000000,0,800,600,1900000,100,10000),"frustum setup");
    ft_eq(render_view_in_frustum(v,0,0,0,50),1,"target inside");
    ft_eq(render_view_in_frustum(v,0,0,4950,20),0,"behind near plane");
    ft_eq(render_view_in_frustum(v,0,0,-6000,20),0,"beyond far plane");
    ft_eq(render_view_in_frustum(v,5000,0,0,50),0,"outside lateral plane");
    syscall(11,v,render_view_bytes(),0,0,0,0);
    return 0;
}

fn test_render_view_cube_pick() {
    let oz=render_orbit(RENDER_UP_Z);
    let oy=render_orbit(RENDER_UP_Y);
    let cf=alloc(48);
    let f=0;
    while f<6 {
        render_orbit_standard_view(oz,f);
        ft_eq(render_view_cube_pick(render_orbit_basis(oz),RENDER_UP_Z,48,48,96,cf),f,"Z-up cube face pick");
        render_orbit_standard_view(oy,f);
        ft_eq(render_view_cube_pick(render_orbit_basis(oy),RENDER_UP_Y,48,48,96,cf),f,"Y-up cube face pick");
        f=f+1;
    }
    ft_eq(render_view_cube_pick(render_orbit_basis(oz),RENDER_UP_Z,-1,48,96,cf),-1,"outside cube rejected");
    syscall(11,oz,render_orbit_bytes(),0,0,0,0);
    syscall(11,oy,render_orbit_bytes(),0,0,0,0);
    syscall(11,cf,48,0,0,0,0);
    return 0;
}
