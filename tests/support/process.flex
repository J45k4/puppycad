// Long-lived editor, MCP and server children. Short commands use ft_proc_run.
import "cli.flex";

fn tc_wait(ms) {
    let ts=m_take(16);
    store64(ts,ms/1000);store64(ts+8,(ms%1000)*1000000);
    syscall(35,ts,0,0,0,0,0);
    return 0;
}

fn tc_start(args,cwd,input,output) {
    let exe=ft_find_exe(ft_vec_get(args,0));
    ft_require(syscall(21,exe,1,0,0,0,0)==0,m_cat("executable required: ",exe));
    let n=ft_vec_len(args);
    let argv=m_take((n+1)*8);let i=0;
    while i<n {store64(argv+i*8,ft_vec_get(args,i));i=i+1;}
    store64(argv+n*8,0);
    let parent=syscall(39,0,0,0,0,0,0);
    let pid=syscall(57,0,0,0,0,0,0);
    if pid==0 {
        // A fatal assertion or flextest timeout must not leave a server running.
        syscall(157,1,9,0,0,0,0);
        if syscall(110,0,0,0,0,0,0)!=parent {syscall(60,125,0,0,0,0,0);}
        if cwd && syscall(80,cwd,0,0,0,0,0)<0 {syscall(60,126,0,0,0,0,0);}
        let nullfd=syscall(2,"/dev/null",2,0,0,0,0);
        if input<0 {input=nullfd;}
        if output<0 {output=nullfd;}
        syscall(33,input,0,0,0,0,0);syscall(33,output,1,0,0,0,0);
        syscall(436,3,0xffffffff,0,0,0,0);
        syscall(59,exe,argv,ft__p_envp,0,0,0);
        syscall(60,127,0,0,0,0,0);
    }
    ft_require(pid>0,m_cat("start ",exe));
    return pid;
}

fn tc_reap(pid,timeout) {
    let status=m_take(8);store64(status,0);
    let until=ft_proc_now_ms()+timeout;
    while 1 {
        let r=syscall(61,pid,status,1,0,0,0);
        if r==pid {return load64(status);}
        if r<0 && r!= -4 {return -2;}
        if ft_proc_now_ms()>=until {return -1;}
        tc_wait(10);
    }
    return -1;
}

fn tc_stop(pid) {
    if pid>0 && tc_reap(pid,0)== -1 {
        syscall(62,pid,15,0,0,0,0);
        if tc_reap(pid,3000)== -1 {
            syscall(62,pid,9,0,0,0,0);
            syscall(61,pid,0,0,0,0,0);
        }
    }
    return 0;
}
