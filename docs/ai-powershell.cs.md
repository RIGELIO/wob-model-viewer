# Ovládání WoB Model Vieweru přes AI a PowerShell

[English](ai-powershell.en.md) · [Tutoriál Vieweru](tutorial.cs.md)

Claude Code, Codex a Google Antigravity mohou spouštět Viewer ze svého místního terminálu přes PowerShell. Příkazy fungují samostatně ve skriptu a nevyžadují účet u AI služby. Agentovi povol čtení složky s vybranými modely a zápis do samostatné výstupní složky. U glTF zahrň do rozsahu i odkazované textury a datové soubory. Před exportem si od agenta nech ukázat příkaz a cílové cesty.

| Úloha | Rozhraní | Výstup |
| --- | --- | --- |
| Prohlédnout model nebo složku | `--export-info` a `--headless` | JSON nebo CSV s geometrií, rozměry, materiály, scénou a animacemi |
| Projít složku včetně podsložek | `--recursive` a `--summary-csv` | Jeden řádek CSV na model s cestou, počtem trojúhelníků a stavem |
| Prověřit vybraný úsek pohybu | `--viewer-job` s `type: analyze` a `--headless` | JSON s názvem klipu, FPS a nálezy |
| Vyrenderovat úsek animace | `--viewer-job` s `type: gif` | GIF v grafické relaci pomocí přibaleného enkodéru |
| Otevřít model nebo pořídit snímek | Cesta k modelu a volitelně `--screenshot` | Okno Vieweru nebo PNG |
| Přečíst údaje o vybrané vrstvě nebo přehrát výřez | Terminál prohlížeče přes **Ctrl+T** | Údaje o vrstvě nebo ovládání otevřeného okna |
| Navrhnout animaci pro rozpracovanou kostru | Soubor `.wobmotion` importovaný při aktivní zkušební póze | Upravitelné klíče a náhled před exportem |

Ukázkové příkazy fungují ve Vieweru **1.5.7 a novějším**. Import návrhu pohybu a náhled `.blend` vyžadují **1.5.8 nebo novější**. Pro otevření scén `.blend` v okně zadej umístění místního Blenderu přes **Soubor → Umístění Blenderu…**. Pro dávkové úlohy s animacemi použij GLB, glTF nebo FBX. Volitelná záložka AI ve verzi 1.5.8 používá místní Ollamu. Externí agenti pracují ve vlastním terminálu a podle oprávnění svého klienta.

## Příprava v PowerShellu

Nahraď cesty k aplikaci, modelům a výstupu. V portable balíčku najdeš konzolovou variantu i `wob-gif.exe` vedle spustitelného souboru Vieweru.

```powershell
$viewer = 'D:\Tools\WoB Viewer\WoB Model Viewer.console.exe'
$models = 'D:\Models'
$model = Join-Path $models 'character.glb'
$out = 'D:\Viewer Review'
New-Item -ItemType Directory -Path $out -Force | Out-Null
```

Agent může použít `Test-Path -LiteralPath` k ověření vstupů, `Get-ChildItem -LiteralPath` k výpisu povolených souborů, `ConvertFrom-Json` a `Import-Csv` ke čtení reportů a `Get-FileHash -LiteralPath` k porovnání zdroje před úlohou a po ní. Pro práci se samotným modelem použij příkazy Vieweru níže.

### Načtení modelu a přehled geometrie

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

Pro jednotlivé výstupy ve formátu CSV použij `--format=csv`. Soubory pro jednotlivé modely můžeš vytvořit současně s přehledem přidáním `--output-dir=$out` k rekurzivnímu příkazu. U modelu, který se nepodařilo načíst, je počet trojúhelníků prázdný a stav `load_failed`. Nejdřív zkontroluj tyto řádky a pak porovnávej geometrii. Při opakování použij nové výstupní cesty. Přepsání existujících reportů vyžaduje `--overwrite`. Strojově čitelný řádek ve výstupu začíná `WOB_VIEWER_INFO_RESULT `.

### Analýza pohybu a export GIFu

Přesný název klipu zjistíš ze seznamu klipů ve Vieweru nebo příkazem `clips` přes **Ctrl+T**. Pokud pro automatickou úlohu s jediným klipem vynecháš položku `clip`, Viewer vybere první klip. Časy se zadávají v sekundách a musí ležet v rozsahu klipu. Příklad zpracuje úsek od 0,4 do 1,2 s.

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

Relativní cesty se vyhodnocují od složky s JSON souborem úlohy. Pro GIF použij stejný model, klip a časový rozsah a vynechej `--headless`. Export vyžaduje přibalený enkodér a grafickou relaci.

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

Analýza podporuje 5–60 FPS a nejvýše 900 vzorků. GIF podporuje 5–30 FPS, nejvýše 240 snímků a rozlišení do 1280 × 720. Úlohy vypisují `WOB_VIEWER_JOB_RESULT ` následovaný JSON. Při chybě zkontroluj položky `ok`, `code` a `message`. Nálezy slouží ke kontrole. Například kontrola chodidel závisí na rozpoznatelném názvu kosti a nález na švu smyčky porovnává dva konce vybraného úseku.

### Ovládání otevřeného Vieweru

Stiskni **Ctrl+T**. Tyto příkazy pracují s právě otevřeným modelem. Kompletní nabídku vypíše `help`. Před exportem údajů o vrstvě ji vyber ve stromu scény.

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

PowerShell spouští pro každou úlohu samostatný proces Vieweru. Příkazy jako `play` a `seek` patří do **Ctrl+T**. Externí agent ti může připravit příkazy ke vložení nebo po udělení oprávnění využít nástroj pro ovládání plochy, pokud ho má.

## Prompty pro AI

V klientu otevři místní projekt, který obsahuje povolené vstupy a výstupy. Navržený příkaz schval ve stejném klientu. Pokud konverzace běží v cloudu, práci s místními disky a aplikací spusť v místní relaci s terminálem.

### Claude Code · přehled a porovnání LOD

> Použij příkazy pro vytvoření přehledu složky z tohoto návodu. Čti modely z `D:\Models\Cabins` a zapisuj jen do `D:\Viewer Review`. Před spuštěním ukaž příkaz a výstupní cesty. Zvlášť vypiš modely, které nešlo načíst. Seskup LOD podle modelu a uveď počty trojúhelníků a procentuální úsporu vůči LOD0. Chybějící LOD ponech prázdné. Neupravuj ani nenahrávej zdrojové soubory.

Terminál a přístup ke složkám povol v nastavení klienta. [Oprávnění Claude Code](https://code.claude.com/docs/en/permissions)

### Codex · kontrola pohybu

> Spusť místní analýzu Vieweru pro `D:\Models\character.glb`. Zeptej se na přesný název klipu chůze, pokud ho ještě nemáš. Analyzuj 0,4 až 1,2 sekundy při 30 FPS a ulož JSON do `D:\Viewer Review`. U každého nálezu uveď kost, začátek a konec v sekundách, hodnotu a jednotku. Označ, které nálezy si můžu prohlédnout příkazem `seek` v terminálu Vieweru. Před vytvořením GIFu se zeptej a zachovej původní model.

Použij místní projekt v Codexu a cesty zpřístupni pomocí nastavení sandboxu a schvalování. [Oprávnění Codexu](https://developers.openai.com/codex/agent-approvals-security)

### Google Antigravity · vytvoření GIFu pro revizi

> Připrav příkaz PowerShellu pro GIF 640 × 360 při 20 FPS. Klip a časový rozsah ti zadám. Nejdřív ukaž přesný název modelu, klipu a cílovou cestu. Po schválení spusť místní Viewer a ulož GIF i výsledný JSON do `D:\Viewer Review`. Zkontroluj výstup a ukaž mi, jak si přehraju stejný rozsah přes `cut` a `loop on` v terminálu Vieweru.

V místním projektu zkontroluj pravidla pro spouštění příkazů a přístup mimo složky projektu. [Nastavení agenta Antigravity](https://antigravity.google/docs/agent-settings)

### Libovolný agent · návrh upravitelného pohybu

Zapni zkušební pózu rozpracované kostry. Agentovi poskytni přesné názvy kloubů a osy, kterými má pohybovat. Požádej o jeden JSON soubor `head-turn.wobmotion` v kódování UTF-8. Rotace zadej jako místní odchylky XYZ ve stupních, časy v sekundách na časové ose 30 FPS a nejvýše jeden klíč na kloub v každém snímku. Základ pohybu zvol z předloh dostupných pro svou kostru. Ukázka bez smyčky používá kloub `Head`.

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

Přetáhni soubor do pohledu s aktivní zkušební pózou. Zkontroluj pohyb a uprav klíče ve Vieweru. Hotový výsledek vyexportuj do samostatného GLB. Tímto postupem pracuješ s rozpracovanou kostrou Vieweru. Pro změnu hotové importované animace použij její zdrojovou kostru a editor animací.
