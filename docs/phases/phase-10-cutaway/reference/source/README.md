# Source of the boards

Builds every board on the [canvas](https://claude.ai/artifact/H48fmpxgZ7WhpGLfbuckVx). On 2026-12-30 its output matched the canvas byte for byte: 40 boards and `canvas.json`.

| Command | Does |
|---|---|
| `./build.sh` | Builds all boards into `out/` (not committed). Needs Node |
| `python3 serve.py` | Shows them at `http://127.0.0.1:8791/`, one at `/A-CPU.dc.html` |
| `python3 check.py [names]` | Text contrast, small and cut-off text, and every button. Needs Chrome, numpy and Pillow |
| `python3 check.py shot out.png A-CPU,A-CPU-Dark 2` | A picture at 2x |

| File | Content |
|---|---|
| `theme.js`, `fin.js`, `art.js`, `machine.js` | Colours and light, tinted parts, heat and fans, the outline of each Mac |
| `lib.js`, `appdata.js` | Icons, curves and page format; the sample apps |
| `part0.js` to `part4.js` | Frame and shared pieces, then the panels. `build.sh` joins them into one program |
| `nset.js`, `variants.js`, `canvas.js` | Settings; the app table and app card; the place of each board on the canvas |

A new board needs its panel code, an entry through `emit`, and a place in `canvas.js`.

`../recipe/` is the reading copy for the Swift work. If `theme.js`, `fin.js`, `art.js` or `machine.js` changes here, change it there too.

**Updating the canvas.** Use the claude-artifacts tools on artifact `82022cfd-ec67-440f-a637-e2684436a793`: list its files and read its `SKILL.md`, then send only the changed files as `project/<name>.dc.html` and `project/canvas.json`, with the current version as `base_version`. The canvas stays private.
