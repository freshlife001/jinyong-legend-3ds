# Building 3DS packages

## Game assets

Game art, sound, maps and dialogue are not in git. A 3DS build needs these two
files, which you supply:

```
assets/jinyong-legend-dos.zip       the DOS game's files and the port's extras
assets/canglong-zhuri-assets.zip    the whole Canglong Zhuri mod
```

`make cia` needs the first, `make clzr-cia` the second. Linux and Windows builds
need neither: players supply the assets on first run.

## Container build

Install Docker or Podman with Linux container support. All compilation and
packaging tools are installed in the image; the host does not need devkitARM,
Python, makerom, FluidSynth, or FFmpeg.

On Linux, macOS, or Windows through WSL with GNU Make available, run from the
project root:

```sh
make package-container
```

The Makefile selects Podman when available, otherwise Docker. To choose explicitly:

```sh
make package-container CONTAINER_RUNTIME=docker
```

Build just one edition with `make package-container-original` or
`make package-container-clzr`. Each target builds the tool image first, reusing
cached layers on subsequent runs. Image creation needs internet access;
compilation and packaging run with container networking disabled.

The image uses Linux amd64 for compatibility with the devkitARM tools. ARM hosts,
including Apple Silicon, need amd64 emulation enabled in their container runtime.
The VM used by Podman on macOS or Windows must also support that emulation.

### Direct Docker commands

GNU Make is optional on the host. With Docker Desktop configured for Linux
containers, these commands work from the project root in **Windows PowerShell**:

```powershell
docker build --platform linux/amd64 -t jinyong-legend-3ds-builder .
docker run --rm --network=none --platform linux/amd64 -v "${PWD}:/jinyong-legend-3ds" jinyong-legend-3ds-builder -j4 package
```

On **Linux or macOS**:

```sh
docker build --platform linux/amd64 -t jinyong-legend-3ds-builder .
docker run --rm --network=none --platform linux/amd64 --user "$(id -u):$(id -g)" -v "$PWD:/jinyong-legend-3ds:Z" jinyong-legend-3ds-builder -j4 package
```

Replace the final `package` with `cia` for the original edition or `clzr-cia` for
Canglong Zhuri. For direct rootless Podman use, replace `docker` with `podman` and
replace `--user "$(id -u):$(id -g)"` with `--userns=keep-id`.

### Outputs and configuration

The checkout is mounted at a fixed path so output filenames are independent of
the host checkout's directory name. Packages appear in the project root, with
versioned copies in `build/v<version>/`, using `CONFIG.Version` from `config.lua`.
Avoid running native and container builds concurrently in the same checkout.
When switching toolchain versions, use a clean checkout or remove previous build
artifacts so objects compiled by the old toolchain are not reused.

Makefile overrides include `BUILD_JOBS` (default `4`), `CONTAINER_IMAGE`,
`DEVKIT_IMAGE` (default `docker.io/devkitpro/devkitarm:latest`), and
`CONTAINER_RUN_FLAGS` for runtime-specific options. makerom is built from the
checksum-verified v0.19.0 source archive. FluidSynth is pinned to 2.3.7 to include
the [upstream fix for MIDI rendering that never terminates](https://github.com/FluidSynth/fluidsynth/issues/1257).
Pin `DEVKIT_IMAGE` to a digest if you
need a fixed toolchain; the default base image and distribution packages may
change over time.

## Native build

With devkitARM installed locally and `DEVKITARM` configured, use `make cia` for
the original edition, `make clzr-cia` for Canglong Zhuri, or `make package` for
both. Native packaging requires Python 3 with Pillow, and `makerom` on `PATH`
(or set `MAKEROM=/path/to/makerom`). The original edition also converts its
asset zip on the build machine, which needs GCC, pkg-config, the SDL, SDL_image,
SDL_ttf, SDL_mixer, Lua 5.1, minizip and zlib development files, and a General
MIDI soundfont (`JY_SOUNDFONT=/path/to/TimGM6mb.sf2`). The container has all of
these.

## Linux and AppImage

With Podman or Docker installed, from the project root:

```sh
make -C linux            # engines and scripts in build/linux/
make -C linux appimage   # one AppImage per edition in build/appimage/
```

See [linux/README.md](linux/README.md) for running the game, controls and system
requirements.

## Windows

Cross-compiled on Linux. With Podman or Docker installed, from the project root:

```sh
make -C windows          # one zip per edition in build/windows/
```

See [windows/README.md](windows/README.md) for running the game, controls and
system requirements.
