import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn listed_suites(executable,options) {
    let cmd=ft_vec_push(ft_vec_new(),executable);
    return ft_proc_stdout(tc_run(tc_args(cmd,options),0));
}

fn test_discovery_excludes_the_local_sdk() {
    let compiler=ft_getenv("FLEX_COMPILER");
    let runner=ft_getenv("FLEXTEST");
    ft_require(compiler && runner,"project provides its compiler and test runner");
    // The SDK clone has its own tests/ directories under the project root.
    let expected=listed_suites(runner,"--list tests");
    ft_str_has(expected,"tests/test_discovery.flex","PuppyCAD suite is present");
    let actual=listed_suites(compiler,"test --list -v");
    ft_ok(m_eq(actual,expected),"default discovery selects only PuppyCAD tests");

    // Option values are not paths. An explicit path after options still wins.
    let filtered=listed_suites(compiler,"test --list --mode native -f test_");
    ft_ok(m_eq(filtered,listed_suites(runner,"--list tests -f test_")),"filtered discovery stays in tests");
    let single=listed_suites(compiler,"test --list --filter test_ tests/test_discovery.flex");
    ft_str_eq(single,listed_suites(runner,"--list tests/test_discovery.flex"),"explicit suite after options");
    return 0;
}
