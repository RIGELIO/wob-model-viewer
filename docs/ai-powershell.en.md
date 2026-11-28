# Control WoB Model Viewer with AI and PowerShell

[Česky](ai-powershell.cs.md) · [Viewer tutorial](tutorial.en.md)

Claude Code, Codex and Google Antigravity can use their local terminal to run the Viewer from PowerShell. The commands work without an AI account and can also run in a script. Keep model inputs in a folder you allow the agent to read and give it a separate output folder. A glTF model may also read its referenced textures and buffers, so include those dependencies in the allowed scope. Ask the agent to show you the command and planned output paths before it runs an export.

| Task | Interface | Output |
| --- | --- | --- |
| Inspect a model or scan a folder | `--export-info` and `--headless` | JSON or CSV with geometry, dimensions, materials, scene and animation details |
| Inventory a folder and its subfolders | `--recursive` and `--summary-csv` | One CSV row per model with path, triangle count and status |
| Review motion over a time range | `--viewer-job` with `type: analyze` and `--headless` | JSON with clip, sampling rate and findings |
| Render an animation range | `--viewer-job` with `type: gif` | GIF rendered in a graphical session using the bundled encoder |
| Open a model or take a screenshot | Model path and optional `--screenshot` | Viewer window or PNG |
| Inspect the selected scene layer or play a cut | Viewer Terminal, **Ctrl+T** | Layer report or control of the open Viewer window |
| Propose a new animation for a draft rig | `.wobmotion`, imported with an active test pose in the Viewer | Editable keyframes and a preview before export |

The command examples use Viewer **1.5.7 or later**. The draft-motion exchange and `.blend` preview require **1.5.8 or later**. Use **File → Blender location…** to select a local Blender installation for opening `.blend` scenes in the window. For automated animation jobs, use GLB, glTF or FBX. The optional AI tab in 1.5.8 uses local Ollama. External agents use their own terminal and file permissions.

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

### Review motion and render a GIF

Use the exact clip name from the Viewer's clip list or the `clips` command in **Ctrl+T**. For an automated job with a single clip, omit `clip` to select the first one. Times are in seconds and must fall inside the selected clip. This example takes a range from 0.4 to 1.2 seconds.

```powershell
$job = @{
    version = 1
    type = 'analyze'
    model = $model
    clip = 'Walk Cycle'
    start = 0.4
    finish = 1.2
    fps = 30
    result = 'walk-review.json'
}
$utf8 = [System.Text.UTF8Encoding]::new($false)
$jobPath = Join-Path $out 'analyze-walk.json'
[IO.File]::WriteAllText($jobPath, ($job | ConvertTo-Json -Depth 8), $utf8)
& $viewer --headless -- "--viewer-job=$jobPath"
$analysisExit = $LASTEXITCODE
$result = Get-Content -LiteralPath (Join-Path $out $job.result) -Raw | ConvertFrom-Json
if ($analysisExit -ne 0 -or !$result.ok) { throw $result.message }
$result.report.findings | Select-Object type,bone,start,end,value,unit
```

Relative paths in a job resolve from the job JSON's folder. For a GIF use the same model, clip and range and run without `--headless`. GIF jobs require the packaged encoder and a graphical session.

```powershell
$job.type = 'gif'
$job.fps = 20
$job.output = 'walk-cut.gif'
$job.result = 'walk-gif-result.json'
$job.width = 640
$job.height = 360
$gifJob = Join-Path $out 'gif-walk.json'
[IO.File]::WriteAllText($gifJob, ($job | ConvertTo-Json -Depth 8), $utf8)
& $viewer -- "--viewer-job=$gifJob"
if ($LASTEXITCODE -ne 0) { throw 'GIF export failed.' }

$png = Join-Path $out 'character.png'
& $viewer -- "$model" "--screenshot=$png"
```

Analysis accepts 5–60 FPS and up to 900 samples. GIF export accepts 5–30 FPS, up to 240 frames and up to 1280 × 720. Jobs print `WOB_VIEWER_JOB_RESULT ` followed by JSON. Read `ok`, `code` and `message` on failure. A motion finding is a candidate for review. For example, foot checks depend on recognizable bone names and a loop seam describes the difference between the two ends of the selected interval.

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

### Codex · diagnose motion

> Run a local Viewer analyze job on `D:\Models\character.glb`. Ask me for the exact walk clip name if I haven't provided it. Sample 0.4 to 1.2 seconds at 30 FPS and write the JSON under `D:\Viewer Review`. Summarize each finding with bone, start and end in seconds, value and unit. Mark which findings I can check with `seek` in the Viewer Terminal. Ask before creating a GIF and preserve the original model.

Run this in a local Codex workspace and allow access to the required paths through its sandbox and approvals. [Codex permissions](https://developers.openai.com/codex/agent-approvals-security)

### Google Antigravity · prepare a review GIF

> Draft a PowerShell command that renders a 640 × 360 GIF at 20 FPS from the clip and time range I specify. Show the exact model, clip and output path first. After I approve, use the local Viewer and save the GIF and result JSON under `D:\Viewer Review`. Check the result and tell me how to replay the same range with `cut` and `loop on` in the Viewer Terminal.

Use a local project and review terminal execution and non-workspace access in Antigravity's permissions. [Antigravity agent settings](https://antigravity.google/docs/agent-settings)

### Any agent · draft editable motion

Enable a test pose for your draft skeleton. Give the agent the exact joint names and the axes you want it to move. Ask for one UTF-8 JSON file named `head-turn.wobmotion`. Request local XYZ rotation offsets in degrees, times in seconds on a 30 FPS timeline and one key per joint per frame. Choose the base from the presets offered for your rig. A minimal non-looping example for a joint named `Head` follows.

```json
{
  "format": "wob-motion",
  "version": 1,
  "name": "Head turn",
  "base": "blank",
  "duration": 1.2,
  "loop": false,
  "keys": [
    {"bone": "Head", "time": 0.0, "degrees": [0, 0, 0]},
    {"bone": "Head", "time": 0.6, "degrees": [0, 20, 0]},
    {"bone": "Head", "time": 1.2, "degrees": [0, 20, 0]}
  ]
}
```

Drop the file into the viewport with the test pose active. Preview and edit the keys in the Viewer. Export a separate GLB when ready. This workflow uses the Viewer draft rig. To change a finished imported animation, use its source rig and animation editor.
