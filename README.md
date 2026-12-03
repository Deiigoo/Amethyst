# Amethyst

[English](#english) · [Español](#español)

Amethyst is a fork of [VIctory](https://github.com/Marvisak/VIctory), by way of
[Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD): a
compatibility layer that runs an Xbox Series title natively on Windows from
files you supply. Amethyst adds a launcher window, AMD FSR 4 upscaling and FSR
frame generation, a borderless window, a performance panel and fixes for RAM
leaks in long sessions.

**This repository contains no game files, code, keys or assets.** You need your
own legally obtained copy of the game. Amethyst is not affiliated with or
endorsed by the game's developer or publisher, by Microsoft, or by AMD.

---

## English

### What Amethyst adds

| Feature | Switch | Default |
|---|---|---|
| Launcher window (Spanish or English, following Windows) | `Amethyst.cmd` | — |
| Performance panel: FPS (native vs generated), frame graph, GPU, VRAM, CPU per thread, RAM. **F3** shows/hides it | `VICTORY_PANEL=1` | on in the launcher |
| Borderless fullscreen (also needed for AMD's driver-level AFMF) | `VICTORY_BORDERLESS=1` | off |
| AMD FSR 4 upscaling to 3840×2160 (quality / balanced / performance) | `VICTORY_FSR_4K=<preset>` | off |
| FSR 3.1 or FSR 4 frame generation on top of FSR 4 (from ReVIctory) | `VICTORY_FSR_FRAMEGEN=1`, `VICTORY_FRAMEGEN_VERSION=4` | off |
| Bigger title ring buffer (8 → 16 MB, 256-byte aligned) | `VICTORY_TITLE_RING_PAGES=64`, `VICTORY_TITLE_CBV_ALIGN=256` | off |
| RAM leak fix 1: unused placed textures are let go | `VICTORY_PLACED_EVICT` | on (`=0` off) |
| RAM leak fix 2: garbage bytes in texture views are zeroed so they dedupe | `VICTORY_PLACED_FILLER` | on (`=1` off) |
| Idle draw lists are freed | `VICTORY_LIST_TRIM` | on (`=0` off) |
| Shaders that crash AMD's compiler are translated another way | `VICTORY_NO_REUSE` | on (`=0` off) |
| The title's memory mapped in sections, against stutters | `VICTORY_SECTION_MB=16` | 16 in the launcher |
| Pipeline warm-up: `-Warm` (what you used) / `-WarmAll` (everything recorded) | `victory warm` | — |

Everything experimental is **off by default**. Turn on one thing at a time.

Known issues: with frame generation on, the HUD can still flicker; trees, signs
and far objects can flicker in some places; the first run of a new build or
driver stutters until pipelines are prepared.

### Requirements

- Windows 10/11 x64, a CPU with AVX2
- A Direct3D 12 GPU with Shader Model 6.6 and mesh shaders (developed on AMD Radeon RX 9070 / RX 7900 XTX)
- 32 GB of RAM at least (64 GB recommended) and a large page file
- [Rust](https://rustup.rs) (the toolchain version is pinned in `rust-toolchain.toml`) and the MSVC build tools (Visual Studio Build Tools, "Desktop development with C++")
- Your own dump of the title

### Build

```powershell
git clone https://github.com/Deiigoo/Amethyst
cd Amethyst
copy victory.example.toml victory.toml      # then set your paths, OUTSIDE this folder
cargo build --locked --profile diag -p victory --features diagnostics   # target\diag (recommended)
cargo build --locked --release -p victory                               # target\release (optional)
```

Optional, a build tuned for your own CPU (the launcher's "Tuned for your CPU"
build); replace `native` with e.g. `znver5` if you want:

```powershell
$env:CARGO_TARGET_DIR='target-native'; $env:RUSTFLAGS='-C target-cpu=native'
cargo build --locked --profile diag -p victory --features diagnostics
```

### Run

Double-click **`Amethyst.cmd`**. Pick your copy's executable on the *Game* page,
then press **Play**. A PowerShell window opens next to the game; leave it open.
Close the game with its own window (X / Alt+F4).

From a terminal instead:

```powershell
scripts\amethyst-play.ps1 -Exe <path of your copy's executable>
scripts\amethyst-play.ps1 -Warm          # with the game closed: prepare the pipelines you used
```

Run it from a normal (not administrator) window, so the driver keeps one shader cache.
`scripts\amethyst-play.ps1` lists all its options at the top; the original
`scripts\play.ps1` is still there.

### FSR 4 and frame generation

Set `[paths].fidelityfx_dir` in `victory.toml` (or `VICTORY_FIDELITYFX_DIR`) to
a folder with AMD's signed DLLs: `amd_fidelityfx_upscaler_dx12.dll` for FSR 4,
plus `amd_fidelityfx_framegeneration_dx12.dll` for frame generation. Get them
from the `Kits/FidelityFX/signedbin` folder of the
[AMD FidelityFX SDK](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK).
They are not included here. Then choose *FSR 4 to 4K* and *Frame generation* on
the launcher's *Experimental* page.

### Data and logs

Saves and caches live in `%LOCALAPPDATA%\victory` (logs as `run-<date>.log`),
never inside the repository. The launcher keeps its options in
`%LOCALAPPDATA%\victory\amethyst-launcher.json`.

### More

The upstream fork's README with measurements and every renderer switch:
[docs/upstream-README.md](docs/upstream-README.md). Asset policy:
[docs/asset-policy.md](docs/asset-policy.md). Every `VICTORY_...` switch is
described in a comment where it is read.

---

## Español

### Qué añade Amethyst

| Función | Ajuste | Por defecto |
|---|---|---|
| Lanzador con ventana (en español o inglés, según Windows) | `Amethyst.cmd` | — |
| Recuadro de rendimiento: FPS (nativos y generados), gráfica de frames, GPU, VRAM, CPU por hilo, RAM. **F3** lo muestra u oculta | `VICTORY_PANEL=1` | activo en el lanzador |
| Pantalla completa sin bordes (también hace falta para AFMF del driver de AMD) | `VICTORY_BORDERLESS=1` | desactivado |
| Escalado AMD FSR 4 a 3840×2160 (calidad / equilibrado / rendimiento) | `VICTORY_FSR_4K=<preset>` | desactivado |
| Generación de fotogramas FSR 3.1 o FSR 4 sobre FSR 4 (de ReVIctory) | `VICTORY_FSR_FRAMEGEN=1`, `VICTORY_FRAMEGEN_VERSION=4` | desactivado |
| Búfer circular del juego más grande (8 → 16 MB, alineado a 256 bytes) | `VICTORY_TITLE_RING_PAGES=64`, `VICTORY_TITLE_CBV_ALIGN=256` | desactivado |
| Arreglo 1 de fuga de RAM: se sueltan las texturas sin usar | `VICTORY_PLACED_EVICT` | activo (`=0` lo quita) |
| Arreglo 2 de fuga de RAM: se limpian bytes basura de las vistas de textura | `VICTORY_PLACED_FILLER` | activo (`=1` lo quita) |
| Se liberan las listas de dibujo sin usar | `VICTORY_LIST_TRIM` | activo (`=0` lo quita) |
| Los shaders que hacen fallar al compilador de AMD se traducen de otra forma | `VICTORY_NO_REUSE` | activo (`=0` lo quita) |
| La memoria del juego en trozos, contra los tirones | `VICTORY_SECTION_MB=16` | 16 en el lanzador |
| Preparar pipelines: `-Warm` (lo usado) / `-WarmAll` (todo lo apuntado) | `victory warm` | — |

Todo lo experimental viene **desactivado**. Activa una cosa cada vez.

Problemas conocidos: con la generación de fotogramas el HUD aún puede parpadear;
árboles, carteles y objetos lejanos pueden parpadear en algunas zonas; la primera
partida con un build o driver nuevo da tirones hasta preparar los pipelines.

### Requisitos

- Windows 10/11 x64, CPU con AVX2
- Gráfica Direct3D 12 con Shader Model 6.6 y mesh shaders (desarrollado con AMD Radeon RX 9070 / RX 7900 XTX)
- 32 GB de RAM como mínimo (se recomiendan 64 GB) y un archivo de paginación grande
- [Rust](https://rustup.rs) (la versión está fijada en `rust-toolchain.toml`) y las herramientas de compilación de MSVC (Visual Studio Build Tools, "Desarrollo para el escritorio con C++")
- Tu propia copia del juego

### Compilar

```powershell
git clone https://github.com/Deiigoo/Amethyst
cd Amethyst
copy victory.example.toml victory.toml      # pon tus rutas, FUERA de esta carpeta
cargo build --locked --profile diag -p victory --features diagnostics   # target\diag (recomendado)
cargo build --locked --release -p victory                               # target\release (opcional)
```

Opcional, un build optimizado para tu CPU (el "Optimizado para tu CPU" del
lanzador); puedes cambiar `native` por, por ejemplo, `znver5`:

```powershell
$env:CARGO_TARGET_DIR='target-native'; $env:RUSTFLAGS='-C target-cpu=native'
cargo build --locked --profile diag -p victory --features diagnostics
```

### Jugar

Doble clic en **`Amethyst.cmd`**. En la página *Juego* elige el ejecutable de tu
copia y pulsa **Jugar**. Se abre una ventana de PowerShell junto al juego: déjala
abierta. Cierra el juego desde su propia ventana (X / Alt+F4).

Desde una terminal:

```powershell
scripts\amethyst-play.ps1 -Exe <ruta del ejecutable de tu copia>
scripts\amethyst-play.ps1 -Warm          # con el juego cerrado: prepara los pipelines que usaste
```

Ábrelo desde una ventana normal (no de administrador), para que el driver use una
sola caché de shaders. `scripts\amethyst-play.ps1` explica todas sus opciones al
principio; el `scripts\play.ps1` original sigue ahí.

### FSR 4 y generación de fotogramas

Pon en `[paths].fidelityfx_dir` de `victory.toml` (o en `VICTORY_FIDELITYFX_DIR`)
una carpeta con las DLL firmadas por AMD: `amd_fidelityfx_upscaler_dx12.dll` para
FSR 4 y además `amd_fidelityfx_framegeneration_dx12.dll` para la generación de
fotogramas. Están en la carpeta `Kits/FidelityFX/signedbin` del
[AMD FidelityFX SDK](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK);
no se incluyen aquí. Después elige *FSR 4 a 4K* y *Generación de fotogramas* en la
página *Experimental* del lanzador.

### Datos y registros

Las partidas y cachés van en `%LOCALAPPDATA%\victory` (los registros como
`run-<fecha>.log`), nunca dentro del repositorio. El lanzador guarda sus opciones
en `%LOCALAPPDATA%\victory\amethyst-launcher.json`.

---

## Credits / Créditos

Amethyst is built on other people's work; the full history is kept and commits
taken from elsewhere name their source. / Amethyst se basa en el trabajo de otros;
se conserva todo el historial.

- **[VIctory](https://github.com/Marvisak/VIctory)** by Marvisak and contributors: the loader, runtime services, Direct3D 12 back end and shader recompiler.
- **[Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD)**: the fork Amethyst starts from, with its renderer patches and AMD fixes.
- **[fxceless/victory-fork](https://github.com/fxceless/victory-fork)**, **[DexNom/VIctory](https://github.com/DexNom/VIctory)** (PC FidelityFX bridge), **[myokex/victory-amd](https://github.com/myokex/victory-amd)**, **[FQY55kai/ZJOU-VICTORY](https://github.com/FQY55kai/ZJOU-VICTORY)**, Geckomacabre and cxy0072019-sketch: see [docs/upstream-README.md](docs/upstream-README.md).
- **ReVIctory** by zeex64: FSR frame generation, borderless window and several experimental switches.
- AMD FidelityFX is AMD's; its DLLs are not distributed here.
- Amethyst's changes were made with [Claude Code](https://claude.com/claude-code).

## License / Licencia

GPL-3.0-or-later, as VIctory. See [LICENSE](LICENSE); the one file that is not
covered is named in [docs/asset-policy.md](docs/asset-policy.md).
