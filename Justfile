# mallorca — native Odin port of Orca

karl2d_repo := "https://github.com/karl-zylinski/karl2d"

default:
    @just --list

# pinned karl2d revision (update deliberately)
karl2d_rev := "a1114e8210a6c7c39c99b28339671d7a85073162"

# Rust workspace for the mesh FFI
fofoca_repo := "https://github.com/fofoca-network/fofoca"

# Pin a published commit from the fofoca repository.
fofoca_rev := "53df47bf4f4a55ddff476faec7e496339006cfce"

fofoca_manifest := "fofoca/Cargo.toml"

# clone the two vendored dependencies at their pinned revisions
setup:
    test -d karl2d || git clone {{karl2d_repo}} karl2d
    git -C karl2d fetch --quiet origin
    # Only undo the exact modifier patch left by older setups. Preserve custom edits.
    if [ "$(git -C karl2d hash-object platform_mac.odin)" = b9ccb4097e490ffda9e94c3af5f4ed770fc35cdf ]; then git -C karl2d restore --worktree platform_mac.odin; fi
    git -C karl2d checkout --detach {{karl2d_rev}}
    test -d fofoca || git clone {{fofoca_repo}} fofoca
    git -C fofoca fetch --quiet origin
    git -C fofoca checkout --detach --quiet {{fofoca_rev}}

# MIDI uses CoreMIDI directly. The unused CoreAudio backend retains
# AudioToolbox allocations while idle.
defines := "-define:KARL2D_AUDIO_BACKEND=nil"

# Match LSMinimumSystemVersion in Info.plist. Odin 2026-07a defaulted to
# minos 28.0, which caused LaunchServices error -10825 on older systems.
min_os := "-minimum-os-version:11.0.0"

# build the fofoca static library for the Odin linker
fofoca:
    @test -d fofoca || just setup
    cargo build --release -p fofoca-ffi --manifest-path {{fofoca_manifest}}
    mkdir -p fofoca/lib
    cp fofoca/target/release/libfofoca_ffi.a fofoca/lib/

# type-check the host, core and mesh packages
check: fofoca
    odin check src {{defines}}
    odin check src/core -no-entry-point
    odin check src/p2p -no-entry-point

# regenerate assets/mallorca.icns from the CoreGraphics scene in
# assets/icon/render_icon.swift (no SVG rasterizer on the build machine)
icon:
    rm -rf assets/icon/mallorca.iconset
    swift assets/icon/render_icon.swift assets/icon/mallorca.iconset
    iconutil -c icns assets/icon/mallorca.iconset -o assets/mallorca.icns

# format all Odin packages
fmt:
    for f in src/*.odin src/core/*.odin src/p2p/*.odin; do [ -f "$f" ] && odinfmt -w "$f"; done

# AppKit reads the name and icon from the enclosing bundle.
# Launching its executable directly preserves stdout, arguments and relative
# paths.
app_exe := "bin/Mallorca.app/Contents/MacOS/mallorca"

# debug build & run; pass an .orca file to load, and extra flags (see docs/p2p-protocol.md)
run file="" *flags="": build
    {{app_exe}} "{{file}}" {{flags}}

# create a p2p room and open `file` (optional), optionally naming the room
create-room file="" room_name="": build
    {{app_exe}} "{{file}}" --create-room {{ if room_name != "" { "--room-name=" + room_name } else { "" } }}

# host the browser demo after starting the Phoenix relay
host room="" *flags="": build
    {{app_exe}} --net-host --room={{room}} {{flags}}

# join a p2p room by its bare base58 hash (printed by create-room)
join-room hash file="": build
    {{app_exe}} "{{file}}" --join-room={{hash}}

# debug build, wrapped in bin/Mallorca.app
build: fofoca && app-bundle
    mkdir -p bin
    odin build src -debug {{defines}} {{min_os}} -out:bin/mallorca

# optimized build
release: fofoca
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -out:bin/mallorca

# build an optimized, ad-hoc signed .app bundle with the island icon
bundle: fofoca && app-bundle app-sign
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -out:bin/mallorca

# The linker signs before the plist and icon exist. Sign again to seal them.
[private]
app-sign:
    codesign --force --sign - bin/Mallorca.app

# package the current debug or optimized executable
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

# optimized build with timing instrumentation compiled in (see src/profile.odin);
# accepts --profile-run=<seconds> and --profile-no-play
profile: fofoca
    mkdir -p bin
    odin build src -o:speed {{defines}} {{min_os}} -define:MALLORCA_PROFILE=true -out:bin/mallorca-prof

# measure what the mesh FFI costs: size, CPU, RAM (see docs/ffi-cost.md).
# `just measure size` skips the runtime matrix, which needs an idle machine.
measure phase="all": fofoca
    ./scripts/measure-ffi-cost.sh {{phase}}

# run core, mesh and host tests
test: fofoca
    odin test src/core
    odin test src/p2p
    odin test src {{defines}}

# fetch server deps and create the SQLite dev database (run once after setup)
server-setup:
    cd server && mix deps.get && mix ecto.create

# run the Phoenix server (relay transport) at http://localhost:4000
server:
    cd server && mix phx.server

# remove build artifacts
clean:
    rm -rf bin

# remove the fofoca workspace's build output (not part of `clean`)
clean-fofoca:
    cargo clean --manifest-path {{fofoca_manifest}}
