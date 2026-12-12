import "cli.flex";
import "image";

global im_context=0;
fn tc_images() {
    if !im_context {im_context=image_context();ft_require(im_context,"image codecs available");}
    return im_context;
}

fn tc_image_read(path) {
    let size=m_take(8);
    let raw=ft_read_file(path,size);
    ft_require(raw,m_cat("read image ",path));
    let img=image_decode(tc_images(),raw,load64(size));
    ft_require(img,m_cat("decode image ",path));
    return img;
}

fn tc_image_save(img,path) {
    let blob=image_encode_png(tc_images(),img);
    ft_require(blob,"encode screenshot");
    ft_require_eq(ft_write_file(path,image_blob_data(blob),image_blob_size(blob),384),0,m_cat("save ",path));
    image_blob_free(blob);
    return 0;
}

fn tc_pixel(img,x,y) {
    if x<0 || x>=image_width(img) || y<0 || y>=image_height(img) {
        ft_require(0,ft_p_cat3("pixel outside image at ",j_signed(x),m_cat(",",j_signed(y))));
    }
    let p=image_pixels(img)+image_stride(img)*y+x*4;
    return (load8(p)<<16)|(load8(p+1)<<8)|load8(p+2);
}

fn tc_color_near(rgb,color,tol) {
    return cg_abs((rgb>>16)-(color>>16))<=tol && cg_abs(((rgb>>8)&255)-((color>>8)&255))<=tol && cg_abs((rgb&255)-(color&255))<=tol;
}

fn tc_count_pixels(img,x0,y0,x1,y1,color,tol) {
    let count=0;let y=y0;
    while y<y1 {
        let x=x0;
        while x<x1 {
            if tc_color_near(tc_pixel(img,x,y),color,tol) {count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    return count;
}

fn tc_region_equal(a,b,x0,y0,x1,y1) {
    ft_require(x0>=0 && y0>=0 && x1>x0 && y1>y0,"nonempty image region");
    ft_require(image_width(a)>=x1 && image_width(b)>=x1 && image_height(a)>=y1 && image_height(b)>=y1,"region inside both images");
    let y=y0;
    while y<y1 {
        let pa=image_pixels(a)+image_stride(a)*y+4*x0;
        let pb=image_pixels(b)+image_stride(b)*y+4*x0;
        if !tc_bytes_same(pa,pb,(x1-x0)*4) {return 0;}
        y=y+1;
    }
    return 1;
}

// Find disconnected patches in a pixel mask. Include diagonal neighbors.
fn tc_components(mask,w,h,minimum) {
    cg_begin();
    let groups=cg_array();let todo=m_take(w*h*8);let i=0;
    while i<w*h {
        if load8(mask+i) {
            let lo_x=w;let lo_y=h;let hi_x=0;let hi_y=0;
            let at=0;let count=1;store64(todo,i);store8(mask+i,0);
            while at<count {
                let idx=load64(todo+at*8);at=at+1;
                let x=idx%w;let y=idx/w;
                if x<lo_x {lo_x=x;}if x>hi_x {hi_x=x;}
                if y<lo_y {lo_y=y;}if y>hi_y {hi_y=y;}
                let ny=y-1;
                while ny<=y+1 {
                    let nx=x-1;
                    while nx<=x+1 {
                        let j=ny*w+nx;
                        if nx>=0 && nx<w && ny>=0 && ny<h && load8(mask+j) {
                            store8(mask+j,0);store64(todo+count*8,j);count=count+1;
                        }
                        nx=nx+1;
                    }
                    ny=ny+1;
                }
            }
            if count>=minimum {cg_push(groups,cg_v((lo_x+hi_x+1)/2,(lo_y+hi_y+1)/2,count));}
        }
        i=i+1;
    }
    return groups;
}

fn tc_changed(a,b,x0,y0,x1,y1) {
    let count=0;let y=y0;
    while y<y1 {
        let x=x0;
        while x<x1 {
            if tc_pixel(a,x,y)!=tc_pixel(b,x,y) {count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    return count;
}
