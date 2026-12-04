// Interactive sketch dimension tool (D): hover and select any side or curve
// in Sketch mode to inspect or set its driving dimension constraint.
import "cad/sketch-dimension.flex";

global puppy_dim_target_id=0;
global puppy_dim_target_kind=0;
global puppy_dim_target_field=0;
global puppy_dim_target_label=0;
global puppy_dim_target_value=0;
global puppy_dim_sel_valid=0;
global puppy_dim_sel_ax=0;
global puppy_dim_sel_ay=0;
global puppy_dim_sel_bx=0;
global puppy_dim_sel_by=0;
global puppy_dim_sel_cx=0;
global puppy_dim_sel_cy=0;
global puppy_dim_sel_has_center=0;

global puppy_dim_hover_valid=0;
global puppy_dim_hover_id=0;
global puppy_dim_hover_field=0;
global puppy_dim_hover_val=0;
global puppy_dim_hover_ax=0;
global puppy_dim_hover_ay=0;
global puppy_dim_hover_bx=0;
global puppy_dim_hover_by=0;
global puppy_dim_hover_cx=0;
global puppy_dim_hover_cy=0;
global puppy_dim_hover_has_center=0;

global puppy_dim_tex=0;
global puppy_dim_box_x=0;
global puppy_dim_box_y=0;
global puppy_dim_box_w=0;
global puppy_dim_box_h=0;
global puppy_dim_text_x=0;

fn puppy_dim_clear_target() {
    if puppy_dim_target_id {puppy_drop(puppy_dim_target_id);puppy_dim_target_id=0;}
    puppy_dim_target_kind=0;
    puppy_dim_target_field=0;
    puppy_dim_target_label=0;
    puppy_dim_target_value=0;
    puppy_dim_sel_valid=0;
    puppy_dim_box_x=0;puppy_dim_box_y=0;puppy_dim_box_w=0;puppy_dim_box_h=0;
    puppy_dim_text_x=0;
    return 1;
}

fn puppy_dim_hover_clear() {
    let changed=puppy_dim_hover_valid!=0 || puppy_dim_hover_id!=0;
    if puppy_dim_hover_id {puppy_drop(puppy_dim_hover_id);puppy_dim_hover_id=0;}
    puppy_dim_hover_valid=0;
    puppy_dim_hover_field=0;
    puppy_dim_hover_val=0;
    return changed;
}

fn puppy_dim_cleanup() {
    puppy_dim_clear_target();
    puppy_dim_hover_clear();
    puppy_dim_tex=0;
    return 1;
}

fn puppy_dim_static_field(field) {
    if m_eq(field,"length") || m_eq(field,"lineLength") {return "length";}
    if m_eq(field,"width") || m_eq(field,"rectangleWidth") {return "width";}
    if m_eq(field,"height") || m_eq(field,"rectangleHeight") {return "height";}
    if m_eq(field,"diameter") {return "diameter";}
    if m_eq(field,"radius") {return "radius";}
    return 0;
}

fn puppy_dim_label_for(kind,entity,field) {
    if kind==1 || m_eq(field,"length") {return "Length  mm";}
    if m_eq(field,"width") {
        if entity && pc_capsule_entity(entity) {return "Slot width  mm";}
        return "Width  mm";
    }
    if m_eq(field,"height") {return "Height  mm";}
    if m_eq(field,"diameter") {return "Diameter  mm";}
    if m_eq(field,"radius") {
        if entity && pc_polygon_entity(entity) {return "Polygon radius  mm";}
        return "Radius  mm";
    }
    return "Dimension  mm";
}

fn puppy_dim_rel_matches(rel,entity_id,field) {
    if !rel || j_value(j_get(rel,"reference")) {return 0;}
    if !m_eq(j_string(rel,"entityId"),entity_id) {return 0;}
    let kind=j_string(rel,"type");
    if m_eq(field,"length") {return pc_line_length_kind(kind);}
    if m_eq(field,"width") {return m_eq(kind,"width") || m_eq(kind,"rectangleWidth");}
    if m_eq(field,"height") {return m_eq(kind,"height") || m_eq(kind,"rectangleHeight");}
    return m_eq(kind,field);
}

fn puppy_dim_find_relation(nodes,sketch,entity_id,field) {
    let rel=pc_first(j_get(sketch,"relations"));
    while rel {
        if puppy_dim_rel_matches(rel,entity_id,field) {return rel;}
        rel=load64(rel+24);
    }
    let sk=j_string(sketch,"id");
    let row=pc_first(nodes);
    while row {
        if m_eq(j_string(row,"sketchId"),sk) && m_eq(j_string(row,"type"),"sketchConstraint") {
            let c=j_get(row,"constraint");
            if puppy_dim_rel_matches(c,entity_id,field) {return c;}
        }
        row=load64(row+24);
    }
    return 0;
}

fn puppy_dim_circle_field(nodes,sketch,entity_id) {
    let has_rad=puppy_dim_find_relation(nodes,sketch,entity_id,"radius");
    let has_dia=puppy_dim_find_relation(nodes,sketch,entity_id,"diameter");
    if has_rad && !has_dia {return "radius";}
    return "diameter";
}

fn puppy_dim_offset_vec(ax,ay,bx,by,has_center,cx,cy,px_off) {
    let dx=f64_from_i64(bx-ax);
    let dy=f64_from_i64(by-ay);
    let len=f64_sqrt(f64_add(f64_mul(dx,dx),f64_mul(dy,dy)));
    if !f64_lt(0,len) {return cg_v(0,0,0);}
    let off=f64_div(f64_from_i64(px_off*1000000000),f64_from_i64(puppy_draft_scale));
    let nx=f64_div(f64_mul(f64_math_neg(dy),off),len);
    let ny=f64_div(f64_mul(dx,off),len);
    if has_center {
        let mx=f64_mul(f64_from_i64(ax+bx),0x3fe0000000000000);
        let my=f64_mul(f64_from_i64(ay+by),0x3fe0000000000000);
        let vx=f64_sub(mx,f64_from_i64(cx));
        let vy=f64_sub(my,f64_from_i64(cy));
        if f64_lt(f64_add(f64_mul(vx,nx),f64_mul(vy,ny)),0) {
            nx=f64_math_neg(nx);
            ny=f64_math_neg(ny);
        }
    }
    return cg_v(f64_to_i64_round(nx),f64_to_i64_round(ny),0);
}

fn puppy_dim_measure_span(ax,ay,bx,by) {
    let dx=f64_from_i64(bx-ax);
    let dy=f64_from_i64(by-ay);
    return f64_to_i64_round(f64_sqrt(f64_add(f64_mul(dx,dx),f64_mul(dy,dy))));
}

fn puppy_dim_rect_loop_edge(loop,point,best_d) {
    if !loop || cg_count(loop)<4 {return 0;}
    let p0=cg_at(loop,0);let p1=cg_at(loop,1);let p2=cg_at(loop,2);let p3=cg_at(loop,3);
    let cx=(load64(p0)+load64(p2))/2;
    let cy=(load64(p0+8)+load64(p2+8))/2;
    let best_edge=-1;let d_best=best_d;
    let e=0;
    while e<4 {
        let a=cg_at(loop,e);let b=cg_at(loop,(e+1)%4);
        let d=puppy_segment_distance(point,a,b);
        if d<d_best {d_best=d;best_edge=e;}
        e=e+1;
    }
    if best_edge<0 {return 0;}
    let a=cg_at(loop,best_edge);let b=cg_at(loop,(best_edge+1)%4);
    let field="width";
    let wlen=puppy_dim_measure_span(load64(p0),load64(p0+8),load64(p1),load64(p1+8));
    let hlen=puppy_dim_measure_span(load64(p1),load64(p1+8),load64(p2),load64(p2+8));
    let measured=wlen;
    if best_edge==1 || best_edge==3 {field="height";measured=hlen;}
    let out=m_take(80);
    store64(out,d_best);store64(out+8,field);store64(out+16,measured);
    store64(out+24,load64(a));store64(out+32,load64(a+8));
    store64(out+40,load64(b));store64(out+48,load64(b+8));
    store64(out+56,1);store64(out+64,cx);store64(out+72,cy);
    return out;
}

fn puppy_dim_rect_edge_geom(nodes,row,field) {
    let kind=j_string(row,"type");
    let loop=pc_primitive_loop(row);
    if cg_error {cg_error=0;loop=0;}
    if !loop || cg_count(loop)<4 {return 0;}
    let p0=cg_at(loop,0);let p1=cg_at(loop,1);let p2=cg_at(loop,2);let p3=cg_at(loop,3);
    let cx=(load64(p0)+load64(p2))/2;
    let cy=(load64(p0+8)+load64(p2+8))/2;
    let a=p2;let b=p3;
    if m_eq(field,"height") {a=p1;b=p2;}
    let measured=puppy_dim_measure_span(load64(a),load64(a+8),load64(b),load64(b+8));
    if m_eq(kind,"sketchCornerRectangle") {measured=cad_rectangle_dimension(row,field);}
    else {
        let g=pc_curve_geometry(row);
        if g && j_get(g,field) {measured=pc_circle_measure(row,field);}
    }
    let out=m_take(64);
    store64(out,load64(a));store64(out+8,load64(a+8));
    store64(out+16,load64(b));store64(out+24,load64(b+8));
    store64(out+32,1);store64(out+40,cx);store64(out+48,cy);store64(out+56,measured);
    return out;
}

fn puppy_dim_curve_geom(nodes,row,field) {
    let type=j_string(row,"type");
    if m_eq(type,"sketchLine") {
        let a=pc_uv(j_get(row,"p0"));let b=pc_uv(j_get(row,"p1"));
        let out=m_take(64);
        store64(out,load64(a));store64(out+8,load64(a+8));
        store64(out+16,load64(b));store64(out+24,load64(b+8));
        store64(out+32,0);store64(out+40,0);store64(out+48,0);
        store64(out+56,puppy_dim_measure_span(load64(a),load64(a+8),load64(b),load64(b+8)));
        return out;
    }
    if m_eq(type,"sketchCornerRectangle") || pc_rectangular_entity(row) {
        return puppy_dim_rect_edge_geom(nodes,row,field);
    }
    if pc_sketch_circle(row) {
        let c=pc_uv(j_get(pc_curve_geometry(row),"center"));
        let r=pc_pose_number(j_get(pc_curve_geometry(row),"radius"));
        let cx=load64(c);let cy=load64(c+8);
        let ax=cx;if m_eq(field,"diameter") {ax=cx-r;}
        let out=m_take(64);
        store64(out,ax);store64(out+8,cy);store64(out+16,cx+r);store64(out+24,cy);
        store64(out+32,1);store64(out+40,cx);store64(out+48,cy-r);
        store64(out+56,pc_circle_measure(row,field));
        return out;
    }
    if pc_circular_arc(row) {
        let g=pc_curve_geometry(row);
        let c=pc_uv(j_get(g,"center"));
        let path=pc_arc_path(row);if cg_error {cg_error=0;return 0;}
        if !path || !cg_count(path) {return 0;}
        let p=cg_at(path,cg_count(path)/2);
        let out=m_take(64);
        store64(out,load64(c));store64(out+8,load64(c+8));
        store64(out+16,load64(p));store64(out+24,load64(p+8));
        store64(out+32,0);store64(out+40,0);store64(out+48,0);
        store64(out+56,pc_circle_measure(row,"radius"));
        return out;
    }
    if pc_ellipse_entity(row) {
        let g=pc_curve_geometry(row);
        let c=pc_uv(j_get(g,"center"));
        let rot=pc_ellipse_rotation(g);
        let f="width";if m_eq(field,"height") {f="height";rot=f64_add(rot,0x3ff921fb54442d18);}
        let r=f64_from_i64(pc_pose_number(j_get(g,f))/2);
        let dx=f64_to_i64_round(f64_mul(r,f64_cos(rot)));
        let dy=f64_to_i64_round(f64_mul(r,f64_sin(rot)));
        let cx=load64(c);let cy=load64(c+8);
        let out=m_take(64);
        store64(out,cx-dx);store64(out+8,cy-dy);store64(out+16,cx+dx);store64(out+24,cy+dy);
        store64(out+32,0);store64(out+40,0);store64(out+48,0);
        store64(out+56,pc_circle_measure(row,f));
        return out;
    }
    if pc_polygon_entity(row) {
        let c=pc_uv(j_get(pc_curve_geometry(row),"center"));
        let loop=pc_primitive_loop(row);if cg_error {cg_error=0;return 0;}
        if !loop || !cg_count(loop) {return 0;}
        let p=cg_at(loop,0);
        let out=m_take(64);
        store64(out,load64(c));store64(out+8,load64(c+8));
        store64(out+16,load64(p));store64(out+24,load64(p+8));
        store64(out+32,0);store64(out+40,0);store64(out+48,0);
        store64(out+56,pc_circle_measure(row,"radius"));
        return out;
    }
    if pc_capsule_entity(row) {
        let prim=j_get(row,"primitive");
        let a=pc_uv(j_get(prim,"from"));let b=pc_uv(j_get(prim,"to"));
        let span=pc_line_span(a,b);if !span {return 0;}
        let mx=(load64(a)+load64(b))/2;let my=(load64(a+8)+load64(b+8))/2;
        let half=pc_circle_measure(row,"width")/2;
        let dx=f64_to_i64_round(f64_div(f64_mul(f64_from_i64(load64(a+8)-load64(b+8)),f64_from_i64(half)),f64_from_i64(span)));
        let dy=f64_to_i64_round(f64_div(f64_mul(f64_from_i64(load64(b)-load64(a)),f64_from_i64(half)),f64_from_i64(span)));
        let out=m_take(64);
        store64(out,mx-dx);store64(out+8,my-dy);store64(out+16,mx+dx);store64(out+24,my+dy);
        store64(out+32,0);store64(out+40,0);store64(out+48,0);
        store64(out+56,pc_circle_measure(row,"width"));
        return out;
    }
    return 0;
}

fn puppy_dim_build_hit(id,kind,field,label,measured,ax,ay,bx,by,has_center,cx,cy) {
    let out=m_take(96);
    store64(out,id);store64(out+8,kind);store64(out+16,field);store64(out+24,label);store64(out+32,measured);
    store64(out+40,ax);store64(out+48,ay);store64(out+56,bx);store64(out+64,by);
    store64(out+72,has_center);store64(out+80,cx);store64(out+88,cy);
    return out;
}

fn puppy_dim_hit(nodes,sketch,point,tol) {
    let sk=j_string(sketch,"id");
    let best=tol+1;
    let hit=0;
    let row=pc_first(nodes);
    while row {
        if m_eq(j_string(row,"sketchId"),sk) && !pc_model_feature(row) {
            let type=j_string(row,"type");
            let id=j_string(row,"id");
            if m_eq(type,"sketchLine") {
                let a=pc_uv(j_get(row,"p0"));let b=pc_uv(j_get(row,"p1"));
                let d=puppy_segment_distance(point,a,b);
                if d<best {
                    best=d;
                    let ax=load64(a);let ay=load64(a+8);let bx=load64(b);let by=load64(b+8);
                    hit=puppy_dim_build_hit(id,1,"length","Length  mm",puppy_dim_measure_span(ax,ay,bx,by),ax,ay,bx,by,0,0,0);
                }
            }else if m_eq(type,"sketchCornerRectangle") {
                let loop=pc_primitive_loop(row);
                if cg_error {cg_error=0;loop=0;}
                let pick=puppy_dim_rect_loop_edge(loop,point,best);
                if pick {
                    best=load64(pick);
                    let field=load64(pick+8);
                    let measured=cad_rectangle_dimension(row,field);
                    hit=puppy_dim_build_hit(id,2,field,puppy_dim_label_for(2,row,field),measured,
                        load64(pick+24),load64(pick+32),load64(pick+40),load64(pick+48),load64(pick+56),load64(pick+64),load64(pick+72));
                }
            }else if pc_rectangular_entity(row) {
                let loop=pc_primitive_loop(row);
                if cg_error {cg_error=0;loop=0;}
                let pick=puppy_dim_rect_loop_edge(loop,point,best);
                if pick {
                    best=load64(pick);
                    let field=load64(pick+8);
                    let measured=pc_circle_measure(row,field);
                    hit=puppy_dim_build_hit(id,3,field,puppy_dim_label_for(3,row,field),measured,
                        load64(pick+24),load64(pick+32),load64(pick+40),load64(pick+48),load64(pick+56),load64(pick+64),load64(pick+72));
                }
            }else if pc_sketch_circle(row) {
                let picked=cad_sketch_circular_pick(row,point,best-1);
                if cg_error {cg_error=0;picked=0;}
                if picked {
                    let d=load64(picked+8);
                    if d<best {
                        best=d;
                        let field=puppy_dim_circle_field(nodes,sketch,id);
                        let g=puppy_dim_curve_geom(nodes,row,field);
                        if g {
                            hit=puppy_dim_build_hit(id,3,field,puppy_dim_label_for(3,row,field),load64(g+56),
                                load64(g),load64(g+8),load64(g+16),load64(g+24),load64(g+32),load64(g+40),load64(g+48));
                        }
                    }
                }
            }else if pc_circular_arc(row) {
                let picked=cad_sketch_circular_pick(row,point,best-1);
                if cg_error {cg_error=0;picked=0;}
                if picked {
                    let d=load64(picked+8);
                    if d<best {
                        best=d;
                        let g=puppy_dim_curve_geom(nodes,row,"radius");
                        if g {
                            hit=puppy_dim_build_hit(id,3,"radius","Radius  mm",load64(g+56),
                                load64(g),load64(g+8),load64(g+16),load64(g+24),load64(g+32),load64(g+40),load64(g+48));
                        }
                    }
                }
            }else if pc_ellipse_entity(row) {
                let picked=cad_sketch_elliptic_pick(row,point,best-1);
                if cg_error {cg_error=0;picked=0;}
                if picked {
                    let d=load64(picked+8);
                    if d<best {
                        best=d;
                        let field="width";
                        if !pc_elliptic_arc(row) {
                            let geom=pc_curve_geometry(row);
                            let c=pc_uv(j_get(geom,"center"));
                            let rot=pc_ellipse_rotation(geom);
                            let cs=f64_cos(rot);let sn=f64_sin(rot);
                            let px=f64_from_i64(load64(point)-load64(c));
                            let py=f64_from_i64(load64(point+8)-load64(c+8));
                            let lx=f64_add(f64_mul(px,cs),f64_mul(py,sn));
                            let ly=f64_sub(f64_mul(py,cs),f64_mul(px,sn));
                            let rw=f64_from_i64(pc_pose_number(j_get(geom,"width")));
                            let rh=f64_from_i64(pc_pose_number(j_get(geom,"height")));
                            if f64_lt(0,rw) && f64_lt(0,rh) && f64_lt(f64_div(f64_magnitude(lx),rw),f64_div(f64_magnitude(ly),rh)) {
                                field="height";
                            }
                        }
                        let g=puppy_dim_curve_geom(nodes,row,field);
                        if g {
                            hit=puppy_dim_build_hit(id,3,field,puppy_dim_label_for(3,row,field),load64(g+56),
                                load64(g),load64(g+8),load64(g+16),load64(g+24),load64(g+32),load64(g+40),load64(g+48));
                        }
                    }
                }
            }else if pc_polygon_entity(row) || pc_capsule_entity(row) {
                let loop=pc_primitive_loop(row);
                if cg_error {cg_error=0;loop=0;}
                if loop {
                    let n=cg_count(loop);let k=0;let poly_d=best;
                    while n && k<n {
                        let d=puppy_segment_distance(point,cg_at(loop,k),cg_at(loop,(k+1)%n));
                        if d<poly_d {poly_d=d;}
                        k=k+1;
                    }
                    if poly_d<best {
                        best=poly_d;
                        let field="width";if pc_polygon_entity(row) {field="radius";}
                        let g=puppy_dim_curve_geom(nodes,row,field);
                        if g {
                            hit=puppy_dim_build_hit(id,3,field,puppy_dim_label_for(3,row,field),load64(g+56),
                                load64(g),load64(g+8),load64(g+16),load64(g+24),load64(g+32),load64(g+40),load64(g+48));
                        }
                    }
                }
            }
        }
        row=load64(row+24);
    }
    if hit {return hit;}
    // Also allow clicking an existing saved constraint's offset witness line.
    let rel=pc_first(j_get(sketch,"relations"));
    while rel {
        if !j_value(j_get(rel,"reference")) {
            let field=puppy_dim_static_field(j_string(rel,"type"));
            if field {
                let eid=j_string(rel,"entityId");
                let node=pc_find(nodes,eid);
                if node && m_eq(j_string(node,"sketchId"),sk) {
                    let g=puppy_dim_curve_geom(nodes,node,field);
                    if g {
                        let ax=load64(g);let ay=load64(g+8);let bx=load64(g+16);let by=load64(g+24);
                        let off=puppy_dim_offset_vec(ax,ay,bx,by,load64(g+32),load64(g+40),load64(g+48),30);
                        let nx=load64(off);let ny=load64(off+8);
                        let d=puppy_segment_distance(point,cg_v(ax+nx,ay+ny,0),cg_v(bx+nx,by+ny,0));
                        if d<best {
                            best=d;
                            let kind=3;
                            if m_eq(j_string(node,"type"),"sketchLine") {kind=1;}
                            else if m_eq(j_string(node,"type"),"sketchCornerRectangle") {kind=2;}
                            hit=puppy_dim_build_hit(eid,kind,field,puppy_dim_label_for(kind,node,field),load64(g+56),
                                ax,ay,bx,by,load64(g+32),load64(g+40),load64(g+48));
                        }
                    }
                }
            }
        }
        rel=load64(rel+24);
    }
    return hit;
}

fn puppy_dim_hover_update(x,y) {
    if !puppy_draft || puppy_tool!=-11 || puppy_number_text || puppy_reader_report {
        return puppy_dim_hover_clear();
    }
    let project=cad_project_open(puppy_history+24);
    let sketch=puppy_draft_sketch(project);
    if !sketch {return puppy_dim_hover_clear();}
    let sk=j_string(sketch,"id");
    let model=puppy_sketch_model(project,sk);
    if !model {cg_error=0;return puppy_dim_hover_clear();}
    let nodes=pc_nodes(cad_project_part(model));
    let msk=pc_find(nodes,sk);
    let tol=puppy_limit(12000000000/puppy_draft_scale,1,500000000);
    let hit=puppy_dim_hit(nodes,msk,puppy_draft_point(x,y),tol);
    if !hit {return puppy_dim_hover_clear();}
    let nid=load64(hit);let nfield=load64(hit+16);let nval=load64(hit+32);
    let nax=load64(hit+40);let nay=load64(hit+48);let nbx=load64(hit+56);let nby=load64(hit+64);
    let nhc=load64(hit+72);let ncx=load64(hit+80);let ncy=load64(hit+88);
    let same=puppy_dim_hover_valid && puppy_dim_hover_id && m_eq(puppy_dim_hover_id+24,nid)
        && puppy_dim_hover_field==nfield && puppy_dim_hover_ax==nax && puppy_dim_hover_ay==nay
        && puppy_dim_hover_bx==nbx && puppy_dim_hover_by==nby;
    if same {return 0;}
    if puppy_dim_hover_id {puppy_drop(puppy_dim_hover_id);}
    puppy_dim_hover_id=puppy_snapshot(nid);
    puppy_dim_hover_field=nfield;
    puppy_dim_hover_val=nval;
    puppy_dim_hover_ax=nax;puppy_dim_hover_ay=nay;
    puppy_dim_hover_bx=nbx;puppy_dim_hover_by=nby;
    puppy_dim_hover_has_center=nhc;puppy_dim_hover_cx=ncx;puppy_dim_hover_cy=ncy;
    puppy_dim_hover_valid=1;
    return 1;
}

fn puppy_dim_click(project,point) {
    let sketch=puppy_draft_sketch(project);
    if !sketch {return puppy_title(project,"Sketch is missing");}
    let sk=j_string(sketch,"id");
    let model=puppy_sketch_model(project,sk);
    if !model {return puppy_title(project,cg_error);}
    let nodes=pc_nodes(cad_project_part(model));
    let msk=pc_find(nodes,sk);
    let tol=puppy_limit(12000000000/puppy_draft_scale,1,500000000);
    let hit=puppy_dim_hit(nodes,msk,point,tol);
    if !hit {return puppy_title(project,"Click a side or curve to set its dimension");}
    let eid=load64(hit);let kind=load64(hit+8);let field=load64(hit+16);
    let label=load64(hit+24);let measured=load64(hit+32);
    let rel=puppy_dim_find_relation(nodes,msk,eid,field);
    let initial_text=puppy_display_number(measured);
    if rel && j_get(rel,"expression") {initial_text=j_string(rel,"expression");}
    puppy_dim_clear_target();
    puppy_dim_target_id=puppy_snapshot(eid);
    puppy_dim_target_kind=kind;
    puppy_dim_target_field=field;
    puppy_dim_target_label=label;
    puppy_dim_target_value=measured;
    puppy_dim_sel_ax=load64(hit+40);puppy_dim_sel_ay=load64(hit+48);
    puppy_dim_sel_bx=load64(hit+56);puppy_dim_sel_by=load64(hit+64);
    puppy_dim_sel_has_center=load64(hit+72);
    puppy_dim_sel_cx=load64(hit+80);puppy_dim_sel_cy=load64(hit+88);
    puppy_dim_sel_valid=1;
    return puppy_text_open(project,initial_text);
}

fn puppy_dim_upsert_relation(nodes,sketch,entity_id,field,value,expr_text) {
    let rel=puppy_dim_find_relation(nodes,sketch,entity_id,field);
    let relations=j_get(sketch,"relations");
    if !relations {relations=j_array();j_add(sketch,"relations",relations);}
    if j_kind(relations)!=3 {return cg_fail("Invalid sketch relations");}
    if !rel {
        let base=m_cat("native-dimension-",m_cat(entity_id,m_cat("-",field)));
        let id=base;let n=2;
        while pc_find(nodes,id) || pc_find(relations,id) {
            id=m_cat(base,m_cat("-",m_int(n)));n=n+1;
        }
        rel=j_object();
        cg_j_text(rel,"id",id);
        cg_j_text(rel,"type",field);
        cg_j_text(rel,"entityId",entity_id);
        j_add(relations,0,rel);
    }
    cg_j_set(rel,"value",cg_json_number(value));
    if expr_text && m_len(expr_text) {cg_j_text(rel,"expression",expr_text);}
    else {pc_remove_field(rel,"expression");}
    return rel;
}

fn puppy_dim_apply_corner_rect(model,sk_id,entity_id,field,text) {
    cg_begin();
    let result=j_parse(j_encode(model));
    let nodes=pc_nodes(cad_project_part(result));
    let sketch=pc_find(nodes,sk_id);
    let rect=pc_find(nodes,entity_id);
    if !m_eq(j_string(rect,"type"),"sketchCornerRectangle") || !m_eq(j_string(rect,"sketchId"),sk_id) {
        return cg_fail("Select a rectangular sketch entity");
    }
    let axis=pc_field_axis(field);
    if !axis {return cg_fail("Select width or height");}
    if j_get(pp_targets(sketch),entity_id) {return cg_fail("Edit the pattern source rectangle");}
    if pc_line_projection(sketch,entity_id) {return cg_fail("Projected edges follow their source geometry");}
    let relations=j_get(sketch,"relations");
    if relations && j_kind(relations)!=3 {return cg_fail("Invalid sketch relations");}
    let records=pc_line_records(nodes,sketch);
    if records && po_owner(records,entity_id) {return cg_fail("Edit the source rectangle or its offset distance");}
    if cg_error {cg_error=0;}
    let trimmed=pcv_trim(text);
    let span=pcv_length(trimmed,pcv_bind(j_get(sketch,"variables")));
    if cg_error {return 0;}
    if span<10000 || span>500000000 {return cg_fail("Dimension must be from 0.01 to 500 mm");}
    let fixed0=0;let fixed1=0;
    let row=pc_first(relations);
    while row {
        if m_eq(j_string(row,"type"),"fixed") {
            let anchor=j_get(row,"anchor");
            if m_eq(j_string(anchor,"entityId"),entity_id) {
                let corner=j_string(anchor,"point");
                if m_eq(corner,"p0") {fixed0=1;}
                else if m_eq(corner,"p1") {fixed1=1;}
            }
        }
        row=load64(row+24);
    }
    if fixed0 && fixed1 {return cg_fail("Both rectangle corners are fixed");}
    let p0=j_get(rect,"p0");let p1=j_get(rect,"p1");
    let a=pc_pose_number(j_get(p0,axis));let b=pc_pose_number(j_get(p1,axis));
    if cg_error {return 0;}
    let signed_span=span;if a>b {signed_span=-span;}
    let new_a=(a+b-signed_span)/2;
    if fixed0 {new_a=a;}else if fixed1 {new_a=b-signed_span;}
    let new_b=new_a+signed_span;
    if new_a<-500000000 || new_a>500000000 || new_b<-500000000 || new_b>500000000 {
        return cg_fail("Sketch point exceeds coordinate range");
    }
    cg_j_set(p0,axis,cg_json_number(new_a));
    cg_j_set(p1,axis,cg_json_number(new_b));
    if !pc_primitive_loop(rect) {return 0;}
    if !puppy_dim_upsert_relation(nodes,sketch,entity_id,field,span,0) {return 0;}
    if pc_linked_sketch(sketch) && !pc_evaluate_links(nodes,sketch,1) {return 0;}
    return pc_checked_feature_edit(model,result);
}

fn puppy_dim_apply_standalone_line(model,sk_id,entity_id,text) {
    cg_begin();
    let result=j_parse(j_encode(model));
    let nodes=pc_nodes(cad_project_part(result));
    let sketch=pc_find(nodes,sk_id);
    let line=pc_find(nodes,entity_id);
    if !m_eq(j_string(line,"type"),"sketchLine") || !m_eq(j_string(line,"sketchId"),sk_id) {
        return cg_fail("Select a sketch line");
    }
    if j_get(pp_targets(sketch),entity_id) {return cg_fail("Edit the pattern source or its parameters");}
    if pc_line_projection(sketch,entity_id) {return cg_fail("Projected edges follow their source geometry");}
    let trimmed=pcv_trim(text);
    let length=pcv_length(trimmed,pcv_bind(j_get(sketch,"variables")));
    if cg_error {return 0;}
    if length<10000 || length>500000000 {return cg_fail("Line length must be from 0.01 to 500 mm");}
    let expr=0;if !pcv_plain(trimmed) {expr=trimmed;}
    let fixed0=0;let fixed1=0;
    let row=pc_first(j_get(sketch,"relations"));
    while row {
        if m_eq(j_string(row,"type"),"fixed") {
            let anchor=j_get(row,"anchor");
            if m_eq(j_string(anchor,"entityId"),entity_id) {
                let pt=j_string(anchor,"point");
                if m_eq(pt,"p0") {fixed0=1;}else if m_eq(pt,"p1") {fixed1=1;}
            }
        }
        row=load64(row+24);
    }
    if fixed0 && fixed1 {return cg_fail("Both line endpoints are fixed");}
    let p0=j_get(line,"p0");let p1=j_get(line,"p1");
    let x0=pc_pose_number(j_get(p0,"x"));let y0=pc_pose_number(j_get(p0,"y"));
    let x1=pc_pose_number(j_get(p1,"x"));let y1=pc_pose_number(j_get(p1,"y"));
    let dx=f64_from_i64(x1-x0);let dy=f64_from_i64(y1-y0);
    let cur=f64_sqrt(f64_add(f64_mul(dx,dx),f64_mul(dy,dy)));
    if !f64_lt(0,cur) {return cg_fail("A line needs distinct endpoints");}
    let scale=f64_div(f64_from_i64(length),cur);
    let nx=x0+f64_to_i64_round(f64_mul(dx,scale));
    let ny=y0+f64_to_i64_round(f64_mul(dy,scale));
    if fixed1 && !fixed0 {
        let ox=x1-f64_to_i64_round(f64_mul(dx,scale));
        let oy=y1-f64_to_i64_round(f64_mul(dy,scale));
        if cg_abs(ox)>500000000 || cg_abs(oy)>500000000 {return cg_fail("Sketch point exceeds coordinate range");}
        cg_j_set(p0,"x",cg_json_number(ox));cg_j_set(p0,"y",cg_json_number(oy));
    }else {
        if cg_abs(nx)>500000000 || cg_abs(ny)>500000000 {return cg_fail("Sketch point exceeds coordinate range");}
        cg_j_set(p1,"x",cg_json_number(nx));cg_j_set(p1,"y",cg_json_number(ny));
    }
    if !puppy_dim_upsert_relation(nodes,sketch,entity_id,"length",length,expr) {return 0;}
    if pc_linked_sketch(sketch) && !pc_evaluate_links(nodes,sketch,1) {return 0;}
    return pc_checked_feature_edit(model,result);
}

fn puppy_dim_apply_standalone_curve(model,sk_id,entity_id,field,text) {
    cg_begin();
    let result=j_parse(j_encode(model));
    let nodes=pc_nodes(cad_project_part(result));
    let sketch=pc_find(nodes,sk_id);
    let curve=pc_find(nodes,entity_id);
    if !curve || !m_eq(j_string(curve,"sketchId"),sk_id) {return cg_fail("Select a sketch curve");}
    if j_get(pp_targets(sketch),entity_id) {return cg_fail("Edit the pattern source or its parameters");}
    if pc_line_projection(sketch,entity_id) {return cg_fail("Projected edges follow their source geometry");}
    let trimmed=pcv_trim(text);
    let value=pc_circle_input(trimmed,field,pcv_bind(j_get(sketch,"variables")));
    if cg_error {return 0;}
    let expr=0;if !pcv_plain(trimmed) {expr=trimmed;}
    let geom=pc_curve_geometry(curve);
    if !geom {return cg_fail("Select a supported curve dimension");}
    if pc_axis_field(field) {
        cg_j_set(geom,field,cg_json_number(value));
    }else {
        let radius=value;if m_eq(field,"diameter") {radius=(value+1)/2;}
        cg_j_set(geom,"radius",cg_json_number(radius));
    }
    if pc_finite_arc(curve) {if !pc_arc_path(curve) {return 0;}}
    else if !pc_primitive_loop(curve) {return 0;}
    if !puppy_dim_upsert_relation(nodes,sketch,entity_id,field,value,expr) {return 0;}
    if pc_linked_sketch(sketch) && !pc_evaluate_links(nodes,sketch,1) {return 0;}
    return pc_checked_feature_edit(model,result);
}

fn puppy_dim_apply(project,text) {
    if !puppy_dim_target_id {return 0;}
    let sk_id=j_string(puppy_draft_sketch(project),"id");
    let model=puppy_sketch_model(project,sk_id);
    if !model {return puppy_title(project,cg_error);}
    let eid=m_slice(puppy_dim_target_id+24,m_len(puppy_dim_target_id+24));
    let kind=puppy_dim_target_kind;
    let field=puppy_dim_target_field;
    let updated=0;
    if kind==2 {
        updated=puppy_dim_apply_corner_rect(model,sk_id,eid,field,text);
    }else if kind==1 {
        let nodes=pc_nodes(cad_project_part(model));
        let sk=pc_find(nodes,sk_id);
        if pc_line_entities(nodes,sk) {updated=cad_project_set_line_expression(model,sk_id,eid,text);}
        else {cg_error=0;updated=puppy_dim_apply_standalone_line(model,sk_id,eid,text);}
    }else {
        let nodes=pc_nodes(cad_project_part(model));
        let sk=pc_find(nodes,sk_id);
        let node=pc_find(nodes,eid);
        if pc_capsule_entity(node) || pc_line_entities(nodes,sk) {
            updated=cad_project_set_curve_dimension(model,sk_id,eid,field,text);
        }else {
            cg_error=0;
            updated=puppy_dim_apply_standalone_curve(model,sk_id,eid,field,text);
        }
    }
    if !updated {puppy_draft_notice_set(cg_error);return puppy_title(project,cg_error);}
    updated=puppy_sketch_result(project,sk_id,updated);
    if !updated {puppy_draft_notice_set(cg_error);return puppy_title(project,cg_error);}
    puppy_draft_notice_clear();
    let next_model=puppy_sketch_model(updated,sk_id);
    let next_node=0;
    if next_model {
        let next_nodes=pc_nodes(cad_project_part(next_model));
        next_node=pc_find(next_nodes,eid);
        let next_g=0;if next_node {next_g=puppy_dim_curve_geom(next_nodes,next_node,field);}
        let final_val=puppy_dim_target_value;
        if next_g {final_val=load64(next_g+56);}
        if !m_eq(j_encode(project),j_encode(updated)) {puppy_push(updated);}
        puppy_fit_sketch(updated,1);
        puppy_dim_hover_clear();
        puppy_number_close();
        let noun="Dimension";
        if m_eq(field,"width") {noun="Width";}
        else if m_eq(field,"height") {noun="Height";}
        else if m_eq(field,"length") {noun="Length";}
        else if m_eq(field,"diameter") {noun="Diameter";}
        else if m_eq(field,"radius") {noun="Radius";}
        return puppy_title(updated,m_cat(noun,m_cat(" set to ",m_cat(puppy_display_number(final_val)," mm"))));
    }
    cg_error=0;
    if !m_eq(j_encode(project),j_encode(updated)) {puppy_push(updated);}
    puppy_fit_sketch(updated,1);
    puppy_dim_hover_clear();
    puppy_number_close();
    return puppy_title(updated,"Dimension updated");
}

fn puppy_dim_draw_witness(ax,ay,bx,by,nx,ny,style,color,w,h) {
    render_gl(puppy_device,"glUniform1i",color,style,0,0,0,0);
    let ext0=cg_array();cg_push(ext0,cg_v(ax,ay,0));cg_push(ext0,cg_v(ax+nx,ay+ny,0));
    if !puppy_draft_path(ext0,1,w,h) {return 0;}
    let ext1=cg_array();cg_push(ext1,cg_v(bx,by,0));cg_push(ext1,cg_v(bx+nx,by+ny,0));
    if !puppy_draft_path(ext1,1,w,h) {return 0;}
    let dim=cg_array();cg_push(dim,cg_v(ax+nx,ay+ny,0));cg_push(dim,cg_v(bx+nx,by+ny,0));
    return puppy_draft_path(dim,1,w,h);
}

fn puppy_dim_draw_guides(nodes,sketch,sk_id,color,w,h) {
    let active_id=0;let active_field=0;
    let has_active=0;
    let a_ax=0;let a_ay=0;let a_bx=0;let a_by=0;
    let a_hc=0;let a_cx=0;let a_cy=0;
    if puppy_dim_sel_valid && puppy_dim_target_id {
        has_active=1;active_id=puppy_dim_target_id+24;active_field=puppy_dim_target_field;
        a_ax=puppy_dim_sel_ax;a_ay=puppy_dim_sel_ay;a_bx=puppy_dim_sel_bx;a_by=puppy_dim_sel_by;
        a_hc=puppy_dim_sel_has_center;a_cx=puppy_dim_sel_cx;a_cy=puppy_dim_sel_cy;
    }else if puppy_dim_hover_valid && puppy_dim_hover_id {
        has_active=1;active_id=puppy_dim_hover_id+24;active_field=puppy_dim_hover_field;
        a_ax=puppy_dim_hover_ax;a_ay=puppy_dim_hover_ay;a_bx=puppy_dim_hover_bx;a_by=puppy_dim_hover_by;
        a_hc=puppy_dim_hover_has_center;a_cx=puppy_dim_hover_cx;a_cy=puppy_dim_hover_cy;
    }
    let rel=pc_first(j_get(sketch,"relations"));
    while rel {
        if !j_value(j_get(rel,"reference")) {
            let field=puppy_dim_static_field(j_string(rel,"type"));
            if field {
                let eid=j_string(rel,"entityId");
                let skip=has_active && m_eq(eid,active_id) && m_eq(field,active_field);
                if !skip {
                    let node=pc_find(nodes,eid);
                    if node && m_eq(j_string(node,"sketchId"),sk_id) {
                        let g=puppy_dim_curve_geom(nodes,node,field);
                        if g {
                            let ax=load64(g);let ay=load64(g+8);let bx=load64(g+16);let by=load64(g+24);
                            let off=puppy_dim_offset_vec(ax,ay,bx,by,load64(g+32),load64(g+40),load64(g+48),30);
                            if !puppy_dim_draw_witness(ax,ay,bx,by,load64(off),load64(off+8),7,color,w,h) {return 0;}
                        }
                    }
                }
            }
        }
        rel=load64(rel+24);
    }
    if has_active {
        let side=cg_array();cg_push(side,cg_v(a_ax,a_ay,0));cg_push(side,cg_v(a_bx,a_by,0));
        render_gl(puppy_device,"glUniform1i",color,2,0,0,0,0);
        if !puppy_draft_path(side,1,w,h) {return 0;}
        render_gl(puppy_device,"glUniform1i",color,8,0,0,0,0);
        render_gl(puppy_device,"glEnable",0x8642,0,0,0,0,0);
        if !puppy_draft_path(side,0,w,h) {return 0;}
        render_gl(puppy_device,"glDisable",0x8642,0,0,0,0,0);
        let off=puppy_dim_offset_vec(a_ax,a_ay,a_bx,a_by,a_hc,a_cx,a_cy,30);
        if !puppy_dim_draw_witness(a_ax,a_ay,a_bx,a_by,load64(off),load64(off+8),2,color,w,h) {return 0;}
    }
    return 1;
}

fn puppy_dim_screen_pt(ux,uy,w,h) {
    let sx=w/2+(ux-puppy_draft_cx)*puppy_draft_scale/1000000000;
    let sy=(h+76)/2-(uy-puppy_draft_cy)*puppy_draft_scale/1000000000;
    return cg_v(sx,sy,0);
}

fn puppy_dim_badge_text(field,val) {
    let num=m_cat(puppy_display_number(val)," mm");
    if m_eq(field,"diameter") {return m_cat("Ø ",num);}
    if m_eq(field,"radius") {return m_cat("R ",num);}
    return num;
}

fn puppy_dim_draw_tex_box(pw,ph,w,h,bx,by,bw,bh,rgb) {
    if !puppy_dim_tex {
        let p=m_take(8);store64(p,0);render_gl(puppy_device,"glGenTextures",1,p,0,0,0,0);
        puppy_dim_tex=render_track(puppy_device,4,gui__u32(p));
        if !puppy_dim_tex {return 0;}
    }
    render_gl(puppy_device,"glUseProgram",puppy_toolbar_program,0,0,0,0,0);
    render_gl(puppy_device,"glActiveTexture",0x84c0,0,0,0,0,0);
    render_gl(puppy_device,"glBindTexture",0x0de1,puppy_dim_tex,0,0,0,0);
    puppy_ui_upload(rgb,bw,bh);
    let x0=bx*pw/w;let x1=(bx+bw)*pw/w;
    let y0=ph-(by+bh)*ph/h;let y1=ph-by*ph/h;
    render_gl(puppy_device,"glViewport",x0,y0,x1-x0,y1-y0,0,0);
    render_gl(puppy_device,"glDisable",0x0b71,0,0,0,0,0);
    render_gl(puppy_device,"glDisable",0x0b44,0,0,0,0,0);
    return render_draw(puppy_device,puppy_toolbar_vao,4,0,3);
}

fn puppy_dim_draw_badge(pw,ph,w,h,left_edge,mx,my,text,active) {
    let bw=puppy_limit(puppy_toolbar_text_width(text)+14,34,w-left_edge-8);
    let bh=22;
    let bx=puppy_limit(mx-bw/2,left_edge,w-bw-4);
    let by=puppy_limit(my-bh/2,80,h-bh-4);
    let rgb=m_take(bw*bh*4);
    if active {
        puppy_ui_rect(rgb,bw,bh,0,0,bw,bh,255,176,68);
        puppy_ui_rect(rgb,bw,bh,1,1,bw-2,bh-2,44,36,24);
    }else {
        puppy_ui_rect(rgb,bw,bh,0,0,bw,bh,112,191,245);
        puppy_ui_rect(rgb,bw,bh,1,1,bw-2,bh-2,24,36,42);
    }
    puppy_ui_text(rgb,bw,bh,7,16,text,bw-5);
    return puppy_dim_draw_tex_box(pw,ph,w,h,bx,by,bw,bh,rgb);
}

fn puppy_dim_draw_inline_editor(pw,ph,w,h,left_edge,mx,my,field) {
    let edit=puppy_number_text+24;
    let prefix="";
    if m_eq(field,"diameter") {prefix="Ø ";}
    else if m_eq(field,"radius") {prefix="R ";}
    let prefix_w=0;if m_len(prefix) {prefix_w=puppy_toolbar_text_width(prefix);}
    let unit="mm";
    let unit_w=puppy_toolbar_text_width(unit);
    let text_w=puppy_toolbar_text_width(edit);
    let bh=26;
    let bw=puppy_limit(prefix_w+text_w+unit_w+28,92,w-left_edge-8);
    let bx=puppy_limit(mx-bw/2,left_edge,w-bw-4);
    let by=puppy_limit(my-bh/2,80,h-bh-4);
    puppy_dim_box_x=bx;puppy_dim_box_y=by;puppy_dim_box_w=bw;puppy_dim_box_h=bh;
    let rgb=m_take(bw*bh*4);
    puppy_ui_rect(rgb,bw,bh,0,0,bw,bh,255,176,68);
    puppy_ui_rect(rgb,bw,bh,1,1,bw-2,bh-2,20,30,34);
    let tx=7;
    if prefix_w {
        puppy_ui_tinted_text(rgb,bw,bh,tx,18,prefix,bw-unit_w-10,puppy_toolbar_font,180);
        tx=tx+prefix_w+2;
    }
    let text_right=bw-unit_w-10;
    let avail=text_right-tx;
    if avail<12 {text_right=bw-6;avail=text_right-tx;}
    else {puppy_ui_tinted_text(rgb,bw,bh,bw-unit_w-6,18,unit,bw-4,puppy_toolbar_font,164);}
    puppy_number_scroll=puppy_text_scroll_update(edit,puppy_number_cursor,avail,puppy_number_scroll);
    puppy_dim_text_x=bx+tx;
    puppy_ui_text_field(rgb,bw,bh,tx,text_right,18,4,18,edit,puppy_number_cursor,puppy_number_anchor,puppy_number_scroll,1,puppy_caret_visible());
    return puppy_dim_draw_tex_box(pw,ph,w,h,bx,by,bw,bh,rgb);
}

fn puppy_dim_overlay_draw(pw,ph) {
    if !puppy_draft || puppy_draft_3d || puppy_tool!=-11 || puppy_reader_report || puppy_line_report || puppy_patterns || puppy_loft_open {return 1;}
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    if w<80 || h<110 {return 1;}
    let left_edge=4;if puppy_design_open && puppy_design_available() {left_edge=puppy_design_width()+4;}
    if left_edge>=w-48 {return 1;}
    let project=cad_project_open(puppy_history+24);
    let sketch=puppy_draft_sketch(project);if !sketch {return 1;}
    let sk_id=j_string(sketch,"id");
    let model=puppy_sketch_model(project,sk_id);if !model {cg_error=0;return 1;}
    let nodes=pc_nodes(cad_project_part(model));
    let msk=pc_find(nodes,sk_id);
    let has_active=0;let active_id=0;let active_field=0;let active_val=0;
    let a_ax=0;let a_ay=0;let a_bx=0;let a_by=0;let a_hc=0;let a_cx=0;let a_cy=0;
    if puppy_dim_sel_valid && puppy_dim_target_id {
        has_active=1;active_id=puppy_dim_target_id+24;active_field=puppy_dim_target_field;active_val=puppy_dim_target_value;
        a_ax=puppy_dim_sel_ax;a_ay=puppy_dim_sel_ay;a_bx=puppy_dim_sel_bx;a_by=puppy_dim_sel_by;
        a_hc=puppy_dim_sel_has_center;a_cx=puppy_dim_sel_cx;a_cy=puppy_dim_sel_cy;
    }else if puppy_dim_hover_valid && puppy_dim_hover_id {
        has_active=1;active_id=puppy_dim_hover_id+24;active_field=puppy_dim_hover_field;active_val=puppy_dim_hover_val;
        a_ax=puppy_dim_hover_ax;a_ay=puppy_dim_hover_ay;a_bx=puppy_dim_hover_bx;a_by=puppy_dim_hover_by;
        a_hc=puppy_dim_hover_has_center;a_cx=puppy_dim_hover_cx;a_cy=puppy_dim_hover_cy;
    }
    let rel=pc_first(j_get(msk,"relations"));
    while rel {
        if !j_value(j_get(rel,"reference")) {
            let field=puppy_dim_static_field(j_string(rel,"type"));
            if field {
                let eid=j_string(rel,"entityId");
                let skip=has_active && m_eq(eid,active_id) && m_eq(field,active_field);
                if !skip {
                    let node=pc_find(nodes,eid);
                    if node && m_eq(j_string(node,"sketchId"),sk_id) {
                        let g=puppy_dim_curve_geom(nodes,node,field);
                        if g {
                            let ax=load64(g);let ay=load64(g+8);let bx=load64(g+16);let by=load64(g+24);
                            let off=puppy_dim_offset_vec(ax,ay,bx,by,load64(g+32),load64(g+40),load64(g+48),30);
                            let mid=puppy_dim_screen_pt((ax+bx)/2+load64(off),(ay+by)/2+load64(off+8),w,h);
                            if !puppy_dim_draw_badge(pw,ph,w,h,left_edge,load64(mid),load64(mid+8),puppy_dim_badge_text(field,load64(g+56)),0) {
                                render_gl(puppy_device,"glViewport",0,0,pw,ph,0,0);return 0;
                            }
                        }
                    }
                }
            }
        }
        rel=load64(rel+24);
    }
    if has_active {
        let off=puppy_dim_offset_vec(a_ax,a_ay,a_bx,a_by,a_hc,a_cx,a_cy,30);
        let mid=puppy_dim_screen_pt((a_ax+a_bx)/2+load64(off),(a_ay+a_by)/2+load64(off+8),w,h);
        let ok=1;
        if puppy_dim_sel_valid && puppy_dim_target_id && puppy_number_text {
            ok=puppy_dim_draw_inline_editor(pw,ph,w,h,left_edge,load64(mid),load64(mid+8),active_field);
        }else {
            ok=puppy_dim_draw_badge(pw,ph,w,h,left_edge,load64(mid),load64(mid+8),puppy_dim_badge_text(active_field,active_val),1);
        }
        if !ok {
            render_gl(puppy_device,"glViewport",0,0,pw,ph,0,0);return 0;
        }
    }
    render_gl(puppy_device,"glViewport",0,0,pw,ph,0,0);
    return 1;
}
