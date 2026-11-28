# Ovládání WoB Model Vieweru přes AI a PowerShell

[English](ai-powershell.en.md) · [Tutoriál Vieweru](tutorial.cs.md)

Claude Code, Codex a Google Antigravity mohou spouštět Viewer ze svého místního terminálu přes PowerShell. Příkazy fungují samostatně ve skriptu a nevyžadují účet u AI služby. Agentovi povol čtení složky s vybranými modely a zápis do samostatné výstupní složky. U glTF zahrň do rozsahu i odkazované textury a datové soubory. Před exportem si od agenta nech ukázat příkaz a cílové cesty.

| Úloha | Rozhraní | Výstup |
| --- | --- | --- |
| Prohlédnout model nebo složku | `--export-info` a `--headless` | JSON nebo CSV s geometrií, rozměry, materiály, scénou a animacemi |
| Projít složku včetně podsložek | `--recursive` a `--summary-csv` | Jeden řádek CSV na model s cestou, počtem trojúhelníků a stavem |
| Otevřít model nebo pořídit snímek | Cesta k modelu a volitelně `--screenshot` | Okno Vieweru nebo PNG |
| Přečíst údaje o vybrané vrstvě nebo přehrát výřez | Terminál prohlížeče přes **Ctrl+T** | Údaje o vrstvě nebo ovládání otevřeného okna |

Příklady jsou pro Viewer **1.5.10**. Pro otevření scén `.blend` nastav místní Blender přes **Soubor → Umístění Blenderu…**. Příkaz pro export údajů čte soubory glTF, GLB, FBX, OBJ, STL a 3MF. Externí agenti spouštějí příkazy s oprávněními svého místního terminálu.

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

### Pořízení 4K snímku

Příkaz spusť v grafické relaci a zvol novou výstupní cestu. Viewer otevře model, uloží PNG o rozměrech 3840 × 2160 a ukončí se.

```powershell
$png = Join-Path $out 'character.png'
& $viewer -- "$model" "--screenshot=$png"
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $png)) { throw 'Snímek se nepodařilo uložit.' }
```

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

### Codex · přehled klipů animace

> Vyexportuj údaje o modelu `D:\Models\character.glb` bez okna do JSON v `D:\Viewer Review`. Vypiš názvy a délky klipů. Napiš mi, jaké příkazy `clip`, `cut` a `seek` mohu vložit do terminálu Vieweru pro kontrolu přechodu. Zdrojový model zachovej.

### Google Antigravity · snímek pro kontrolu

> Ukaž mi místní příkaz PowerShellu pro uložení 4K PNG z `D:\Models\character.glb` do `D:\Viewer Review\character.png`. Po schválení ho spusť v grafické relaci. Ověř, že PNG vznikl, a vypiš jeho cestu.
