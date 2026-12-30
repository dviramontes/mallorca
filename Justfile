karl2d_repo := "https://github.com/karl-zylinski/karl2d"

default:
    @just --list

karl2d_rev := "a1114e8210a6c7c39c99b28339671d7a85073162"

fofoca_repo := "https://github.com/fofoca-network/fofoca"

fofoca_rev := "07a7c9b1048d422c7eca580254ce9f0fc1fa6937"

fofoca_manifest := "fofoca/Cargo.toml"

setup:
    test -d karl2d || git clone {{karl2d_repo}} karl2d
    git -C karl2d fetch --quiet origin
    # Only revert the legacy macOS modifier patch when its contents match exactly.
    if [ "$(git -C karl2d hash-object platform_mac.odin)" = b9ccb4097e490ffda9e94c3af5f4ed770fc35cdf ]; then git -C karl2d restore --worktree platform_mac.odin; fi
    git -C karl2d checkout --detach {{karl2d_rev}}
    test -d fofoca || git clone {{fofoca_repo}} fofoca
    git -C fofoca fetch --quiet origin
    git -C fofoca cat-file -e {{fofoca_rev}}^{commit} 2>/dev/null || git -C fofoca fetch origin {{fofoca_rev}}
    git -C fofoca checkout --detach --quiet {{fofoca_rev}}

# Mallorca uses CoreMIDI directly. The unused CoreAudio backend retains
# AudioToolbox allocations while idle.
defines := "-define:KARL2D_AUDIO_BACKEND=nil"

# Match LSMinimumSystemVersion in Info.plist. A higher linker default
# can prevent LaunchServices from opening the app on older Macs.
min_os := "-minimum-os-version:11.0.0"

fofoca:
    @test -d fofoca || just setup
    cargo build --release -p fofoca-ffi --manifest-path {{fofoca_manifest}}
    mkdir -p fofoca/lib
    cp fofoca/target/release/libfofoca_ffi.a fofoca/lib/

check: fofoca
    odin check src {{defines}}
    odin check src/core -no-entry-point
    odin check src/p2p -no-entry-point

icon:
    rm -rf assets/icon/mallorca.iconset
    swift assets/icon/render_icon.swift assets/icon/mallorca.iconset
    iconutil -c icns assets/icon/mallorca.iconset -o assets/mallorca.icns

fmt:
    for f in src/*.odin src/core/*.odin src/p2p/*.odin; do [ -f "$f" ] && odinfmt -w "$f"; done

app_exe := "bin/Mallorca.app/Contents/MacOS/mallorca"

run file="" *flags="": build
    {{app_exe}} "{{file}}" {{flags}}

# Play a sketch: just sketch NAME [GRID] [--flags]. Edits are kept in tmp/, not in the original.
sketch name *args: build
    #!/usr/bin/env bash
    set -euo pipefail
    name="{{name}}" dir="sketches/{{name}}" grid="{{name}}" flags=()
    if [ ! -d "$dir" ]; then
        echo "No sketch named $name. Choose from:"
        ls -d sketches/*/ | xargs -n1 basename
        exit 1
    fi
    if [ "$name" = rotor ]; then grid=stochastic; fi
    for arg in {{args}}; do
        case "$arg" in --*) flags+=("$arg") ;; *) grid="$arg" ;; esac
    done
    if [ ! -f "$dir/$grid.orca" ]; then
        echo "No grid named $grid. Choose from:"
        ls "$dir"/*.orca | xargs -n1 basename -s .orca
        exit 1
    fi
    mkdir -p tmp
    copy="tmp/$name-$grid.orca"
    if [ ! -e "$copy" ]; then cp "$dir/$grid.orca" "$copy"; fi
    if [ -f "$dir/main.odin" ]; then
        odin build "$dir" -o:speed -out:"bin/$name"
        if [ "$name" != rotor ] && compgen -G "$dir/*.scd" >/dev/null; then
            open -a SuperCollider "$dir"/*.scd
        fi
        "bin/$name" ${flags[@]+"${flags[@]}"} &
        trap "kill $! 2>/dev/null || true" EXIT
        {{app_exe}} "$copy" --osc-port=57130
    else
        open -a SuperCollider "$dir"/*.scd
        {{app_exe}} "$copy" ${flags[@]+"${flags[@]}"}
    fi

create-room file="" room_name="": build
    {{app_exe}} "{{file}}" --create-room {{ if room_name != "" { "--room-name=" + room_name } else { "" } }}

host room="" *flags="": build
    {{app_exe}} --net-host --room={{room}} {{flags}}

join-room hash file="": build
    {{app_exe}} "{{file}}" --join-room={{hash}}

build: fofoca && app-bundle
    mkdir -p bin
    odin build src -debug {{defines}} {{min_os}} -out:bin/mallorca

release: fofoca
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -out:bin/mallorca

bundle: fofoca && app-bundle app-sign
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -out:bin/mallorca

# Sign after bundling so the signature covers Info.plist and the icon.
[private]
app-sign:
    codesign --force --sign - bin/Mallorca.app

[private]
app-bundle:
    rm -rf bin/Mallorca.app
    mkdir -p bin/Mallorca.app/Contents/MacOS bin/Mallorca.app/Contents/Resources
    cp bin/mallorca {{app_exe}}
    cp assets/mallorca.icns bin/Mallorca.app/Contents/Resources/mallorca.icns
    printf '%s\n' \
      '<?xml version="1.0" encoding="UTF-8"?>' \
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
      '<plist version="1.0">' \
      '<dict>' \
      '    <key>CFBundleName</key><string>Mallorca</string>' \
      '    <key>CFBundleDisplayName</key><string>Mallorca</string>' \
      '    <key>CFBundleExecutable</key><string>mallorca</string>' \
      '    <key>CFBundleIconFile</key><string>mallorca</string>' \
      '    <key>CFBundleIdentifier</key><string>com.dviramontes.mallorca</string>' \
      '    <key>CFBundleShortVersionString</key><string>0.5.0</string>' \
      '    <key>CFBundleVersion</key><string>0.5.0</string>' \
      '    <key>CFBundlePackageType</key><string>APPL</string>' \
      '    <key>LSMinimumSystemVersion</key><string>11.0</string>' \
      '    <key>NSHighResolutionCapable</key><true/>' \
      '</dict>' \
      '</plist>' \
      > bin/Mallorca.app/Contents/Info.plist
    plutil -lint bin/Mallorca.app/Contents/Info.plist
    @echo "built bin/Mallorca.app"

profile: fofoca
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -define:MALLORCA_PROFILE=true -out:bin/mallorca-prof

measure phase="all": fofoca
    ./scripts/measure-ffi-cost.sh {{phase}}

test: fofoca
    odin test src/core
    odin test src/p2p
    odin test src {{defines}}

server-setup:
    cd server && mix deps.get && mix ecto.create

server:
    cd server && mix phx.server

clean:
    rm -rf bin

clean-fofoca:
    cargo clean --manifest-path {{fofoca_manifest}}
