# Control WoB Model Viewer with AI and PowerShell

[Česky](ai-powershell.cs.md) · [Viewer tutorial](tutorial.en.md)

Claude Code, Codex and Google Antigravity can use their local terminal to run the Viewer from PowerShell. The commands work without an AI account and can also run in a script. Keep model inputs in a folder you allow the agent to read and give it a separate output folder. A glTF model may also read its referenced textures and buffers, so include those dependencies in the allowed scope. Ask the agent to show you the command and planned output paths before it runs an export.

| Task | Interface | Output |
| --- | --- | --- |
| Inspect a model or scan a folder | `--export-info` and `--headless` | JSON or CSV with geometry, dimensions, materials, scene and animation details |
| Inventory a folder and its subfolders | `--recursive` and `--summary-csv` | One CSV row per model with path, triangle count and status |
| Open a model or take a screenshot | Model path and optional `--screenshot` | Viewer window or PNG |
| Inspect the selected scene layer or play a cut | Viewer Terminal, **Ctrl+T** | Layer report or control of the open Viewer window |

These examples target Viewer **1.5.10**. Set **File → Blender location…** before opening `.blend` scenes. The export command reads glTF, GLB, FBX, OBJ, STL and 3MF files. External agents run commands using the file permissions of their local terminal.

## Set up PowerShell

Replace the three paths. In the portable package, the console executable and `wob-gif.exe` are beside the Viewer executable.

```powershell
$viewer = 'D:\Tools\WoB Viewer\WoB Model Viewer.console.exe'
$models = 'D:\Models'
$model = Join-Path $models 'character.glb'
$out = 'D:\Viewer Review'
New-Item -ItemType Directory -Path $out -Force | Out-Null
```

An agent can use `Test-Path -LiteralPath` to verify inputs, `Get-ChildItem -LiteralPath` to list allowed files, `ConvertFrom-Json` and `Import-Csv` to read reports, and `Get-FileHash -LiteralPath` to compare a source file before and after a job. Use the Viewer commands below for operations on the model itself.

### Inspect models and inventory geometry

```powershell
& $viewer --headless -- "--export-info=$model" "--output-dir=$out" --format=json
if ($LASTEXITCODE -ne 0) { throw 'Model report failed.' }
$info = Get-Content -LiteralPath (Join-Path $out 'character.glb.json') -Raw | ConvertFrom-Json

$inventory = Join-Path $out 'inventory.csv'
& $viewer --headless -- "--export-info=$models" --recursive "--summary-csv=$inventory"
$inventoryExit = $LASTEXITCODE
if ($inventoryExit -eq 2 -or !(Test-Path -LiteralPath $inventory)) {
    throw 'Inventory could not be written.'
}
Import-Csv -LiteralPath $inventory | Select-Object path,triangles,status
```

Use `--format=csv` for individual CSV reports. Add `--output-dir=$out` to the recursive command to get individual reports alongside the inventory. When a model fails to load, its triangle count is blank and its status is `load_failed`. Review those rows before ranking models by geometry. Use fresh output paths for repeat runs. The inventory command requires `--overwrite` to replace existing reports. A machine-readable stdout line starts with `WOB_VIEWER_INFO_RESULT `.

### Capture a 4K screenshot

Run in a graphical session with a fresh output path. The Viewer opens the model, saves a 3840 × 2160 PNG and exits.

```powershell
$png = Join-Path $out 'character.png'
& $viewer -- "$model" "--screenshot=$png"
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $png)) { throw 'Screenshot failed.' }
```

### Control the open Viewer window

Open the Viewer Terminal with **Ctrl+T**. The terminal commands below apply to the open model. Use `help` for the full list. To export a layer, select it in the Scene tree first.

```text
clips
clip "Walk Cycle"
cut 0.4 1.2
loop on
speed 0.5
play
pause
seek 0.8
grid on
view wireframe
info
export info "D:/Viewer Review/layer.json" selection
cut off
```

The PowerShell CLI starts a separate Viewer process for each job. Commands such as `play` and `seek` are entered in **Ctrl+T**. An external agent can provide the sequence for you to paste, or use an available desktop automation tool with permission.

## Prompts to paste into your AI agent

In each client, open a local project that contains your allowed inputs and outputs, and approve the proposed terminal command in that client. If the client session runs in the cloud, the local Viewer and drives need a local terminal session to be reachable.

### Claude Code · inventory and compare

> Use the PowerShell inventory commands from this guide. Read models from `D:\Models\Cabins` and write only to `D:\Viewer Review`. Show me the command and output paths before running it. List models that failed to load separately. Group LODs by model family and report triangle counts and percentage reductions using LOD0 as the baseline. Leave a blank where an LOD is absent. Do not edit or upload the source files.

Use Claude Code's terminal and file permission controls to grant access to the two folders. [Claude Code permissions](https://code.claude.com/docs/en/permissions)

### Codex · check animation clips

> Export a headless JSON report for `D:\Models\character.glb` into `D:\Viewer Review`. List the imported clip names and durations. Tell me which `clip`, `cut` and `seek` commands I can paste into the Viewer Terminal to inspect a transition. Preserve the source model.

### Google Antigravity · capture a review image

> Show me the local PowerShell command to save a 4K PNG from `D:\Models\character.glb` to `D:\Viewer Review\character.png`. Run it in a graphical session when I approve. Verify the PNG exists and share the path.
