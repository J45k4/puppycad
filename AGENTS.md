# Instructions for agents

## 1. After changes

**If changes made to Flexscript code run:**

- `./build.sh build`
- `python3 tests/project.py` (with `FLEXSCRIPT_LIB` and `FLEX_COMPILER` set or via `./build.sh test`)

## 2. Documentation

When making changes always check docs folder if it needs to be updated and update it if needed.

if modifying the spec rerender the pdf version

## 3. Testing

- When making changes always check if there are relevant unit tests and if not add them. If there are relevant unit tests, run them and update them if needed.
- When making changes to rendering take screenshots into ./workdir folder to check your work visually and make changes if needed.
- Run GUI tests headlessly. Use the native test harness’s Xvfb display and software rendering for window and screenshot checks.
