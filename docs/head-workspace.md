# Plán režimu Hlava

## Pracovní postup

1. Ve stromu scény vyber síť hlavy. V záložce **Hlava** Viewer ukáže rozpoznané části a chybějící předpoklady, například samostatnou duhovku, víčka nebo UV. Výběr lze opravit ručně.
2. Zvol vrstvu **Vlasy**, **Vousy**, **Obočí** nebo **Řasy**. Štětcem nastav hustotu přímo na povrchu. Samostatný štětec určí směr růstu, guma masku zeslabí. Zrcadlení je volitelné a tahy mají historii.
3. Vyber atlasový profil. Nastav délku a její rozptyl, šířku, hustotu a tvar. Náhled zobrazí kořínky i orientaci pramenů. Změna parametrů přegeneruje vrstvu se stejným rozmístěním kořenů, dokud uživatel nezmění masku nebo seed.
4. Přehraj zkoušku pohledu a mrknutí a zkontroluj výsledek zepředu i z profilu. Návrh odkazuje na původní hlavu. Export vytvoří nový model.

## Vrstvy a technická pravidla

| Vrstva | Generování a vazba |
| --- | --- |
| Vlasy | Maskou vymezit skalp, pěšinku, linii čela a chráněné oblasti uší. Hustotu vzorkovat podle plochy a karty vést po spojitém poli směru. Převzít typy vláken, normály a UV výřezy z atlasového manifestu. Při pohybu zůstanou kořeny ukotvené a reagují jen určené konce. |
| Vousy | Rozlišit čelist, tváře a knír. Pro strniště využít konformní vrstvy a StubbleShell. Delší vousy a knír použijí řídké nebo hrubší karty a směr od kořene ke špičce. Okraje rtů a nosní dírky mají ochrannou masku. |
| Obočí | Křivka s body pro začátek, vrchol a konec určí směr. Hustota a délka se plynule mění přes šířku obočí. Kořínky sledují deformaci čela. Levou a pravou stranu lze upravit zvlášť. |
| Řasy | Označit okraj horního a dolního víčka samostatnou křivkou. Generovat řídké krátké karty nebo vlákna s postupným zakřivením. Ukotvit kořínky do pohybu víčka a zkontrolovat oko v zavřené póze. |

Tah ukládat přes identitu sítě, povrch, trojúhelník a barycentrické souřadnice. Raycast využije akceleraci výběru nad trojúhelníky. Samostatné masky návrhu oddělí hustotu a směr od již existujících produkčních vertex barev. Generátor nastaví kanály a UV podle kontraktu konkrétního produkčního shaderu. Převod mezi UV a atlasovými řezy ověříme podle manifestu a normál se správnou orientací.

Znovu použijeme produkční generátory tam, kde vyhovují otevřenému modelu. Prezentace ve Vieweru má pracovat s místní knihovnou přes nastavitelnou cestu. Produkční soubory se čtou a výsledky se zapisují do zvolené výstupní složky.

## Duhovka a pleť

- **Duhovka.** Stávající obecný výběr barvy tónuje povrch PBR. Produkční oko má radius duhovky a bělmo ve stejném albedu. Pro samostatné přebarvení vezmeme UV masku duhovky, vyloučíme zornici i bělmo a vytvoříme lokální odvozené albedo se zachovaným jasem a kresbou. Nejdřív ověříme náhled na levém a pravém oku zvlášť a pak přidáme volitelné propojení odstínu.
- **Pleť.** Produkční shader již přijímá jas, sytost a nastavení prosvitu. Doplníme je jako samostatné ovladače. Pro změnu odstínu vytvoříme odvozené albedo v masce pleti, s oddělenou ochranou rtů a bez zásahu do normál, pórů nebo významu vertex barev.

## Mimika a pohyb

První klidová ukázka může být šestisekundová. Oči krátce změní cíl, hlava lehce reaguje, následuje mrknutí a jemné uvolnění čelisti. Viewer mapuje kosti očí a čelisti nebo dostupné morph targety. Při chybějících tvarech ukáže, co je potřeba doplnit, a umožní samostatně testovat podporované části. Zkouška současně ověří řasy na víčku a povrchový pohyb obočí.

Při čtení vlasového materiálu Viewer ověří, zda skutečný produkční shader podporuje masku pohyblivosti, fázi, vítr a setrvačnost hlavy. Pro dlouhé prameny s kostmi lze doplnit pružné řetězce a kolize. Pro výměnu modelů lze dynamiku uložit jako zapečený klip tam, kde to daná exportní cesta podporuje.

## Pořadí implementace a ověření

1. **Profil hlavy a materiály.** Otevřít lokální atlasový manifest, zobrazit výřezy, doplnit jas a sytost pleti a otestovat maskované přebarvení duhovky.
2. **Štětec a první generátor.** Vybrat síť hlavy, malovat masku s náhledem, uložit a znovu načíst návrh. První srovnání udělat na krátkých vlasech a na vnějším okraji obočí.
3. **Realistické vrstvy.** Napojit hustotu, růstové pole, fotometrické materiály, vousy a přesné hrany víček. Porovnat profil a detail pod různým HDRI, zkontrolovat kořínky, překryvy, místa u uší a LOD.
4. **Mimika a export.** Ověřit otevřené i zavřené oči, otáčení očí a jemný pohyb čelisti. Znovu otevřít export, ověřit váhy, UV, vertex masky, kvalitu v pohybu a shodný obsah původního souboru.

[Blender Generate Hair Curves](https://docs.blender.org/manual/en/4.2/modeling/geometry_nodes/hair/generation/generate_hair_curves.html) · [Blender Attach Hair Curves to Surface](https://docs.blender.org/manual/en/4.4/modeling/geometry_nodes/hair/utility/attach_hair_curves_to_surface.html) · [Godot SpringBoneSimulator3D](https://docs.godotengine.org/en/stable/classes/class_springbonesimulator3d.html) · [glTF 2.0](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)
