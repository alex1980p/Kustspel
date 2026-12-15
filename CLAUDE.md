# Kustspel (KustSkate)

Mysigt 3D-skatespel nedför en brant väg, för dator och mobilens webbläsare.
Spelas på https://alex1980p.github.io/Kustspel/ (GitHub Pages, repo `alex1980p/Kustspel`).

## Teknik

- **Godot 4.8**, Forward+ på dator; webben/mobilen kör **Compatibility (WebGL)**.
- **GDScript** överallt (inget C#). Kommentarer, UI-text och commit-meddelanden på **svenska**.
- **Jolt Physics**, physics interpolation på.
- 3D-modeller: **.glb** (exporterade från Blender, `blender/*.blend`). Texturer .png/.jpg, ljud .mp3/.wav.
- Shaders: egna `.gdshader` (toon-stil), gemensamt i `shaders/toon_common.gdshaderinc`.
- Python-verktyg (Pillow, numpy, scipy) i `tools/` förbereder målade bilder.

## Arbeta med användaren

- Svara på svenska. Använd hen/de om användaren. Användaren är ny på git och terminal:
  förklara enkelt, ge kommandon i egna kodblock.
- **Ladda aldrig upp (push) utan ett uttryckligt "Ja, ladda upp" för just den ändringen.**
  Ett ja gäller en ändring, inte senare.
- Godot-editorn bör vara stängd när filer ändras utanför den (annars kan den skriva över).

## Struktur

```
Main.tscn              Kustvägen (rot: scripts/coast_level.gd)
scenes/AlpineLevel.tscn  Alpvägen (rot: scripts/alpine_level.gd)
scenes/                Vägbit, mållinje, publik, by, horisont, AlpineBackdrop, props/
scripts/               All spellogik (.gd), se arkitektur nedan
shaders/               toon, road, sea, sky, grass, puddle, backdrop, valley, horizon_ring, painted_strip
models/                character.glb (+ Tex_*.png), skateboard.glb, houses/, props/, outfit_alpine/
assets/environment/    Kustens horisontbilder (berg, moln)
assets/alpine/         Alpvägens bilder; source/ = råbilder (.gdignore, följer inte med i spelet)
audio/                 Musik, hav, hjul, sfx/ (source/ exkluderas ur exporten)
blender/               .blend-filer + scripts/ (bygger/animerar karaktär, rekvisita) – ej i export
tools/                 prepare_backdrop.py, prepare_alpine.py, make_alpine_outfit.py, make_sfx*.py
build/web/             Webbexporten (gitignorerad; kopieras till grenen gh-pages)
```

## Arkitektur

- **Banor:** `levels.gd` listar banorna (id, namn, scen). Rotnoden ärver `level_root.gd`, som i
  `_init()` anropar `COURSE.configure(id)` – alltså innan barnen skapas.
- **`course.gd`:** banans värden som **statiska variabler** (inte konstanter), så samma
  spelar-/väg-/spelkod fungerar för båda banorna (FINISH_S, LAST_CHUNK, HEADING_WAVES, ALLEYS …).
  Kustvägens värden får inte ändras av misstag när alpvägen justeras.
- **Väg:** `road_path.gd` = mittlinjen (kurvor från `COURSE.HEADING_WAVES`). Kusten bygger
  60 m-bitar med `road_generator.gd` + `road_chunk.gd`; alpvägen med `alpine_road.gd` +
  `alpine_chunk.gd` (samma gränssnitt: `world_point`, `grind_lines`, `player_s`, origin shift).
- **Origin shift:** världen flyttas tillbaka mot origo; noder i gruppen `origin_shift` får
  `shift_origin(shift)`.
- **Spelare:** `player.gd` (fart, styrning, tricks, grind, vurpa), `follow_camera.gd`,
  `character_animation.gd` (AnimationTree, ragdoll), `rider_balance.gd`, `hair_wind.gd`.
- **Spelflöde:** `game.gd` (grupp `game`): startskärm med banval → åk → mål/game over.
  `finish_run()` avslutar. Rekord sparas per bana i `user://kustskate.cfg`
  (sektion `score` för kusten, `score_<bana>` annars).
- **Omvägar:** `alley.gd` har en form per bana (statiska variabler, sätts i `_ensure()` från
  `HARBOR`/`PASTURE`); kustens gränder får inte ändras. Alpvägens "Betesvägar" (4 st, inte vid
  checkpoints eller skarpa högersvängar): slingrande grusväg ut i betet till höger, klättrar
  med ängen och över en rundad kulle (flyger i fart). `alpine_chunk.gd` bygger terrängen
  (8-punktsprofil), jordvägen, staket/lada/skylt (en mesh med hörnfärger) och flyttar
  elstolpar ur vägen. Hindren i `pasture.gd`: färist (manual), höbal (hoppa/styr runt), bom
  (huka/hoppa); reglerna `on_rough_ground`, `on_obstacle_crash`, `on_obstacle_passed`.
  Rakt in i balen eller bommen = vurpa (ragdoll); balen har en krockyta, bommen bryts loss
  (RigidBody) och flyger iväg. Betesvägens vägbitar får terrängens krockyta på kraschmarkens
  lager (`_build_crash_body`), så kroppen landar på ängen.
- **Checkpoints:** `COURSE.CHECKPOINTS` (400/800/1150 m på båda banorna, före byn/målrakan).
  `game.gd`: tidsgräns = måltiden i proportion till sträckan (+5 %, uppåt till 5 s), poäng
  `checkpoint_points` + `checkpoint_second_points`/sekund kvar; HUD-pill med nedräkning.
  Läget sparas i `static var resume` (s, poäng, tid, lyktor). Efter en vurpa: "Fortsätt från
  checkpoint" sätter `COURSE.START_S` och laddar om banan; spelaren börjar där (`distance`
  initieras från START_S). Börja om/Byt bana/mål rensar läget. Portarna: `checkpoints.gd`.
  Allt som följer spelaren måste klara start mitt på banan (kulissband, kor, hinder).
- **Spöket:** `ghost.gd` (skapas av `game.gd`, grupp `ghost`): spelar in åket 10 ggr/s i
  vägens ram (sträcka + läge, bräda, åkare, animation) och sparar bästa åket per bana i
  `user://ghost_<bana>.dat` (i mål slår vurpa; snabbaste tid, annars längsta sträcka). Spelas
  upp efter `game.run_time` (fungerar även från checkpoint; sådana åk spelas inte in) som en
  ljusblå kopia av åkaren utan skript. På från början; knapp i hörnet (`settings`/`ghost`).
- **Meny och ljud:** `game_menu.gd` (CanvasLayer, går även i paus): musik på/av, spöke på/av och menyknapp
  uppe till höger; menyn pausar och erbjuder Fortsätt / Börja om / Byt bana (`game.leave()`),
  Esc öppnar den. Musikvalet sparas i `user://kustskate.cfg` (sektion `settings`, `audio.gd`
  `music_on()`/`set_music_on()`, mutar bussen Music). Alpvägen har egen musik
  (`Flying_Downhill.mp3`). `controls_guide.gd` ritar styrguiden (hand/tangenter) på startskärmen
  och i pausen – anpassad efter mobil/dator och bana.
- **Delat:** `hazards.gd` (ramper, funbox, pölar), `collectibles.gd`, `hud.gd`, `audio.gd`,
  `FinishLine.tscn` (alpvägen anropar `_on_launched()` och rullar ut innan resultatet).
- **Alpvägens tricks:** `alpine_tricks.gd` (barn till spelaren, `player.alpine_tricks`, null på
  kusten): state machine RIDE/POWERSLIDE/AIR/GRAB/UNWIND/MANUAL. Actions `powerslide` (Q),
  `grab` (mellanslag: hopp, håll i luften = 360 grab) och `manual` (E); mobilknappar Sladd,
  Manual, Hopp och Huka (`touch_buttons.gd`). Poäng via `game.trick_points()`; manualen håller
  kombon vid liv och använder balansmätaren. Spelaren läser `drift_scale`, `side_scale`,
  `edge_safe` och `visual_basis()`; `pop_jump()` och `on_landed()` kopplar hopp och landning.
- **Alpvägens hinder:** `hazards.gd` lägger ut grus (`gravel.gdshader`) och smältvatten i
  stället för pölar, träramper med avspärrning/vedtrave (genvägsrampen på kurvans insida i
  skarpa svängar) och skapar `cows.gd` (korsande kor i 3 sektioner, hörnfärgade former).
  Reglerna för hur åkaren klarar dem ligger i `alpine_tricks.gd`: `on_rough_ground()` (manual
  glider över, annars inbromsning + bruten kombo), `on_ramp_launch()`, `on_cow_hit()`
  (snubbla, ingen vurpa) och `on_cow_passed()` (Kohopp / Sladd runt kon).
- **Mobil:** `platform.gd` (är det mobil?), `touch_controls.gd` (dra för att styra, tryck för
  att sparka, svep ner för att bromsa), `touch_buttons.gd` (Ollie, Kickflip, Shove-it, Huka),
  `rotate_prompt.gd` (spelas stående), `perf_governor.gd` (sänker grafiken stegvis vid låg FPS),
  `shader_warmup.gd` (förkompilerar shaders på webben).
- **Utseende:** `toon_model.gd` byter glb-material mot toon-shadern; `outfit` = "alpine" ger
  grön vindjacka, ljusa shorts, mörkblått hår (texturer i `models/outfit_alpine/`, shader-
  uniform `inflate` gör jackan pösig) och `roller_skates.gd` i stället för skateboarden.
- **Rullskridskorörelser:** `blender/scripts/char_skate.py` gör `skate_glide`, `skate_stride`,
  `skate_carve_left/right`, `skate_brake`, `skate_tuck` (skateboardens rörelser rörs inte).
  `character_animation.gd` blandar glid/sväng ↔ skär för outfit "alpine"; spark = skär, låg fart
  = skär av sig själv. Exportera: kör char_tricks + char_anim + char_skate i Blender, sedan
  `export_character()` (Blender i bakgrunden: `Blender -b blender/kustspel_modeller.blend --python …`).

## Alpvägen – 2.5D-miljö (`alpine_backdrop.gd`, `AlpineBackdrop.tscn`)

Vägen slutar strax efter målet bakom ett krön (`COURSE.CREST_S`): man rullar ut uppför och
slutet syns aldrig. Vägbitar långt fram är dolda tills de är färdigbyggda.
Smal 3D-väg (grönt vägren, räcke på dalsidan, elstolpar), resten är målade bilder,
oskuggade, utan skuggor – för 60 FPS på mobil.
- **Dalbotten:** `valley_map.jpg` på ett stort lutande plan med speglad upprepning
  (`valley.gdshader`), parallax 0.5. Når förbi bergen så att bergen står på dalen.
- **Sidoberg:** obrutna band längs en utjämnad väg (`painted_strip.gdshader`, speglad
  upprepning, tonas bort sett från kanten). Foten under dalbotten → svävar aldrig.
  Klippremsa bara till höger; vänster är öppen dalbotten. Remsans slut framför spelaren
  sjunker mjukt ner i dalen (`end_s`/`taper` i shadern, `wings_taper`).
- **Horisont:** `alpine_mountain.png` (berget med byn) mitt fram + `mountain_panorama.png`
  på en ring runt kameran (`horizon_ring.gdshader`, 2 kopior = större berg) – berg åt alla håll.
- **Bildregler:** råbilder på vit bakgrund läggs i `assets/alpine/source/`, frilägg med
  `tools/prepare_alpine.py` (flood fill från kanterna så snö/moln blir kvar). Remsor och
  panorama får inga tonade sidokanter (de speglas i spelet). Diset vid bergens fot behåller
  sin ljusa färg (`mist_from`) – annars blir det mörkblått.

## Designbeslut att respektera

- Mysig, solig stil: toon-shading, målade bakgrunder, inga hårda kanter eller "kort i himlen".
- Inget får sluta tvärt i bild: kulisser, remsor och horisont ska tona eller fortsätta.
- Undvik synlig upprepning (variation, spegling, ringar i stället för enstaka kopior).
- Mobilen är huvudmålet: stående läge, få draw calls, inga skuggor på bakgrunder.
- Hinder får inte orsaka vurpor eller blockera hela vägen. Undantag (användarens önskan):
  höbalen och bommen på Betesvägarna fäller en om man åker rakt in.

## Köra och testa

Godot: `/Applications/Godot.app/Contents/MacOS/Godot` (det finns inget `timeout`-kommando).
```
Godot --headless --path . --import                       # importera nya filer
Godot --path . --rendering-method gl_compatibility --resolution 600x800 --script <s.gd> -- --mobile
Godot --headless --path . --export-release "Web" build/web/index.html
```
- `--mobile` efter `--` får spelet att bete sig som på mobil.
- Tester i `tests/` (har `.gdignore`, följer inte med i spelet): kör med
  `--headless --fixed-fps 60 --path . --script tests/<test>.gd -- [läge]`, skriver PASS/FAIL.
  Viktigast: `test_game`, `test_course`, `test_alpine -- finish|grind|crash|switch|skate|tricks|obstacles`,
  `test_buttons -- --mobile`, `test_menu -- alpine|coast`,
  `test_checkpoint -- alpine|coast`, `test_pasture`, `test_ghost -- alpine|coast`.
  `render_detour.gd` (env IDX, SHOTS) tar bilder längs en Betesväg.
  `render_menu.gd` (env SCENE) tar bilder av startskärmen, åket och pausmenyn.
  `render_warmup.gd` (env SCENE) tar bilder av startskärmen medan shaders förbereds
  (rutnätet i `shader_warmup.gd` ska vara osynligt, under en pixel).
  `render_alp.gd` (env SHOTS, FAST, SCENE, HIDE) sparar skärmbilder; `render_pose.gd` (env POSES,
  OUTFIT) visar en rörelse utan bana; `bench.gd` mäter FPS.
- Efter tester: ta bort `~/Library/Application Support/Godot/app_userdata/Kustspel/{kustskate,prestanda}.cfg`
  och `ghost_*.dat`.
- Kontrollera båda banorna efter ändringar i delad kod (course, road_path, game, player, shaders).

## Publicera (bara efter "Ja, ladda upp")

1. Exportera webben (ovan). 2. Commit på `main` (avsluta med Co-Authored-By-raden).
3. `git worktree add <tmp> gh-pages`, kopiera `build/web/*` dit, commit, `git worktree remove`.
4. `git push origin main gh-pages`.
5. Verifiera: `gh run list/watch --repo alex1980p/Kustspel` och att
   `curl -sI https://alex1980p.github.io/Kustspel/index.pck` har samma content-length som
   `build/web/index.pck`. Fastnar det: `gh api -X POST repos/alex1980p/Kustspel/pages/builds`.
- Exporten utesluter `blender/`, `tools/`, `audio/source/` och råbilderna (export_presets.cfg).
- Mobilens webbläsare kan visa gammal version i upp till 10 min (cache).
