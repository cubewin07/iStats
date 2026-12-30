# Source of the boards

Builds every board on the [canvas](https://claude.ai/artifact/H48fmpxgZ7WhpGLfbuckVx). On 2026-12-30 its output matched the canvas byte for byte: the 40 approved boards. Task 10.1 added 40 for other Macs and other moments, in the rows that start with "New"; the first 40 since got only what the owner decided on 2026-12-30: in dark mode the contrast fix and the glass time ranges, in light mode darker labels on the time ranges and the app search field, in both the frosted pause bar and the corrected Mac mini.

| Command | Does |
|---|---|
| `./build.sh` | Builds all boards into `out/` (not committed). Needs Node |
| `python3 serve.py` | Shows them at `http://127.0.0.1:8791/`, one at `/A-CPU.dc.html` |
| `python3 check.py [names]` | Text contrast, small and cut-off text on every tab, Apps and History also 50 px lower (where an alert strip puts them) and History with every time range; then every button. Takes minutes for all boards, so name the ones you changed. Needs Chrome, numpy and Pillow |
| `python3 check.py paused [names]` | The same after a click on pause |
| `python3 check.py export [names]` | Each board at 2x into `../boards/` as `<board>.jpg` (quality 90, 4:4:4). Do this after every change to a board |
| `python3 check.py shot out.png A-CPU 2` | A lossless PNG of one board at 2x, with nothing around it: use this for exact comparisons, not the JPEG. Several names, `A-CPU,A-CPU-Dark`, give one picture side by side |

In every picture the fans and power dots stand still, so two pictures of the same board are the same.

| File | Content |
|---|---|
| `theme.js`, `fin.js`, `art.js`, `machine.js` | Colours and light, tinted parts, heat and fans, the outline of each Mac |
| `lib.js`, `appdata.js` | Icons, curves and page format; the sample apps |
| `part0.js` to `part4.js` | Frame and shared pieces, then the panels. `build.sh` joins them into one program |
| `part5.js` | Other Macs and other moments: Overview for each Mac (`GEO`), Power, no fans, many cores, a weak charger, no reading, paused, first seconds |
| `nset.js`, `variants.js`, `canvas.js` | Settings, also with the map of a mini, a Studio, an iMac and an Air; the app table and app card; the place of each board on the canvas |

A new board needs its panel code, an entry through `emit`, and a place in `canvas.js`.

`../recipe/` is the reading copy for the Swift work. If `theme.js`, `fin.js`, `art.js` or `machine.js` changes here, change it there too; `frame.js` there is the shared first part of `part0.js`.

**Updating the canvas.** Use the claude-artifacts tools on artifact `82022cfd-ec67-440f-a637-e2684436a793`: list its files and read its `SKILL.md`, then send only the changed files as `project/<name>.dc.html` and `project/canvas.json`, with the current version as `base_version`. The canvas stays private.
