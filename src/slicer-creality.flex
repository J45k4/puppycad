fn sl_material_warning(job,result) {
    let design=load64(load64(job+32)+56);let actual=j_string(result,"material");
    if !m_len(design) || !m_len(actual) || (m_len(design)==m_len(actual) && puppy_matches(design,actual)) {return 0;}
    return m_cat("Design uses ",m_cat(design,m_cat(". Preset uses ",m_cat(actual,"."))));
}

// Optional, explicitly requested Creality Print dry run. The adapter only
// receives the oriented triangles and chosen process settings. Anonymous
// descriptors avoid pipe back-pressure and files beside the drawing.
fn sl_write_plate(fd,job) {
    let src=load64(job+32);let v=load64(job+24);let n=load64(src+24);
    let header=gui__zero(m_take(84),84);cg_put32(header+80,n);
    if !puppy_write_all(fd,header,84) {return 0;}
    let buf=gui__zero(m_take(512*50),512*50);let i=0;
    while i<n {
        let mark=m_mark();let used=0;
        while i<n && used<512*50 {
            let t=load64(src+16)+i*32;
            let a=v+load64(t);let b=v+load64(t+8);let c=v+load64(t+16);
            let normal=cg_normal(cg_cross(cg_sub(b,a),cg_sub(c,a)));
            if !normal {m_reset(mark);return 0;}
            let k=0;
            while k<3 {
                cg_put32(buf+used+k*4,cg_f32(load64(normal+k*8),1000000000));
                cg_put32(buf+used+12+k*4,cg_f32(load64(a+k*8),1000000));
                cg_put32(buf+used+24+k*4,cg_f32(load64(b+k*8),1000000));
                cg_put32(buf+used+36+k*4,cg_f32(load64(c+k*8),1000000));
                k=k+1;
            }
            used=used+50;i=i+1;
        }
        m_reset(mark);if !puppy_write_all(fd,buf,used) {return 0;}
    }
    return syscall(8,fd,0,0,0,0,0)==0;
}

fn sl_check_env() {
    let env=gui__zero(m_take(64),64);
    store64(env,"PATH=/usr/bin:/bin");store64(env+8,"LANG=C.UTF-8");
    let keys=cg_array();cg_push(keys,"HOME");cg_push(keys,"XDG_RUNTIME_DIR");
    cg_push(keys,"XDG_DATA_HOME");cg_push(keys,"DBUS_SESSION_BUS_ADDRESS");
    let i=0;let at=16;
    while i<cg_count(keys) {
        let key=cg_at(keys,i);let value=puppy_getenv(key);
        if value {store64(env+at,m_cat(key,m_cat("=",value)));at=at+8;}
        i=i+1;
    }
    return env;
}

fn sl_start_check(job) {
    if puppy_web_mode {return cg_fail("Creality Print checks require native PuppyCAD");}
    if !m_eq(j_string(load64(job+40),"printer"),"k1-max") {return cg_fail("Select the K1 Max printer");}
    if sl_blocked(job) {return cg_fail("Resolve the build volume or layer height first");}
    if load64(load64(job+32)+48) {return cg_fail("Choose an individual part before checking in Creality Print");}
    let path=m_take(4096);let n=syscall(89,"/proc/self/exe",path,4095,0,0,0);
    if n<=0 || n>=4095 {return cg_fail("Cannot locate Creality Print adapter");}
    store8(path+n,0);
    let adapter=m_cat(puppy_path_dir(path),"puppycad-creality.py");
    if syscall(21,adapter,4,0,0,0,0)!=0 {return cg_fail("Missing Creality Print adapter beside PuppyCAD");}
    if syscall(21,"/usr/bin/python3",1,0,0,0,0)!=0 {return cg_fail("Creality Print checks need Python 3");}
    let input=syscall(319,"puppycad-plate",1,0,0,0,0);
    let output=syscall(319,"puppycad-report",1,0,0,0,0);
    let pid=-1;
    if input>=0 && output>=0 && sl_write_plate(input,job) {
        let args=m_take(40);
        store64(args,"/usr/bin/python3");store64(args+8,"-I");store64(args+16,adapter);
        store64(args+24,j_encode(load64(job+40)));store64(args+32,0);
        let env=sl_check_env();
        pid=syscall(57,0,0,0,0,0,0);
        if !pid {
            // After fork in the graphical process, use only raw syscalls.
            if syscall(33,input,0,0,0,0,0)>=0 && syscall(33,output,1,0,0,0,0)>=0 {
                syscall(436,3,0xffffffff,0,0,0,0);
                syscall(59,"/usr/bin/python3",args,env,0,0,0);
            }
            syscall(60,127,0,0,0,0,0);
        }
    }
    if input>=0 {syscall(3,input,0,0,0,0,0);}
    if pid<0 {
        if output>=0 {syscall(3,output,0,0,0,0,0);}
        return cg_fail("Cannot start Creality Print check");
    }
    return cg_v(pid,output,0);
}

// A null return means the child is still busy. Both the CLI and the
// asynchronous window use the same validated, bounded result channel.
fn sl_poll_check(pid,fd,wait) {
    let status=m_take(8);store64(status,0);
    let rc=-4;
    while rc==-4 {rc=syscall(61,pid,status,!wait,0,0,0);}
    if !rc {return 0;}
    let data=m_take(16385);
    let n=syscall(17,fd,data,16384,0,0,0);
    syscall(3,fd,0,0,0,0,0);
    if rc==pid && !load64(status) && n>0 && n<16384 {
        store8(data+n,0);
        let obj=j_parse(data);
        if j_kind(j_get(obj,"ok"))==5 {return obj;}
    }
    return puppy_live_err("Creality Print check failed to return a report");
}
