# Instructions for agents

## 1. After changes

**After changing Flexscript code, run both commands from the repository root.**

- `flexscript build`
- `flexscript test -v` (builds and runs the Flexscript suites with the selected SDK)

## 2. Documentation

When making changes always check docs folder if it needs to be updated and update it if needed.

if modifying the spec rerender the pdf version

## 3. Testing

- When making changes always check if there are relevant unit tests and if not add them. If there are relevant unit tests, run them and update them if needed.
- Write tests as zero-argument `fn test_*()` functions in `tests/*.flex` or its subdirectories. Use `flexscript test --list` for discovery and `flexscript test tests/project.flex -v` for a focused run.
- When making changes to rendering take screenshots into ./workdir folder to check your work visually and make changes if needed.
- Run GUI tests headlessly. Use the native test harness’s Xvfb display and software rendering for window and screenshot checks.
