godot := env_var_or_default("GODOT", "/usr/local/bin/godot")
blender := env_var_or_default("BLENDER", "/opt/blender/5.3.1/blender")
unity := env_var_or_default("UNITY", env_var("HOME") + "/Unity/Hub/Editor/6000.6.4f1/Editor/Unity")

default:
    @just --list

# 実装一覧（project.godotを持つ直下ディレクトリとweb実装）
implementations:
    @for d in */project.godot; do echo "${d%/project.godot}"; done
    @for d in web-*/package.json; do echo "${d%/package.json}"; done

# 開発ツールの版を表示する
versions:
    {{godot}} --version
    {{blender}} --version | head -1
    ffmpeg -version | head -1
    python3 --version
    just --version

# MarkdownとHTMLの相対リンク切れを確認する
check-links:
    python3 tools/check_links.py

# 代表カットから歩行GIFを生成する（引数で実装名を絞れる）
make-gifs *args:
    python3 tools/make_walk_gifs.py {{args}}

# godot-100styleの入力再生スモーク（計測要約を表示する）
check-godot-100style:
    {{godot}} --headless --fixed-fps 60 --path godot-100style -- --replay

# godot-100styleのデモを起動する
demo:
    {{godot}} --path godot-100style

# godot-100styleの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-100style:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-100style/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-100style -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-100style/reports/replay.json
    cat godot-100style/reports/replay.json

# godot-100styleの代表カット（3カメラ・通常速度と0.5倍速）と動作ギャラリーを録画する
record-godot-100style:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-100style/previews
    # 代表カットもSubViewport強制描画で撮る。画面ロック中は
    # --write-movieのフレームが凍結するため。stride2で30fps分を撮る。
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 1800 {{godot}} --display-driver wayland --rendering-driver opengl3 \
            --fixed-fps 60 --resolution 960x540 \
            --path godot-100style -- --preview --camera="$cam" \
            --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-100style/previews/godot-100style-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 15 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-100style/previews/godot-100style-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000090.png" \
                -vf "scale=960:540" godot-100style/previews/godot-100style-side.png
        fi
        rm -rf "$frames"
    done
    # ギャラリーはSubViewport強制描画。画面ロック中のWayland提示間引きを
    # 避けるためx11で撮る。
    frames=$(mktemp -d)
    timeout 1800 {{godot}} --display-driver x11 --rendering-driver vulkan \
        --fixed-fps 60 --path godot-100style \
        -- --gallery --camera=diag --capture="$frames" --capture-stride=2
    ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
        -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
        -movflags +faststart "godot-100style/previews/godot-100style-gallery-diag-1x.mp4"
    rm -rf "$frames"

# godot-kaykitの入力再生スモーク（計測要約を表示する）
check-godot-kaykit:
    {{godot}} --headless --fixed-fps 60 --path godot-kaykit -- --replay

# godot-kaykitのデモを起動する
demo-godot-kaykit:
    {{godot}} --path godot-kaykit

# godot-kaykitの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-kaykit:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-kaykit/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-kaykit -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-kaykit/reports/replay.json
    cat godot-kaykit/reports/replay.json

# godot-kaykitの代表カットとギャラリー録画を録画する
record-godot-kaykit: record-gallery-godot-kaykit
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-kaykit/previews
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 300 {{godot}} --display-driver wayland --rendering-driver opengl3 \
            --fixed-fps 60 --resolution 1280x720 \
            --path godot-kaykit -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-kaykit/previews/godot-kaykit-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-kaykit/previews/godot-kaykit-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                -vf "scale=960:540" godot-kaykit/previews/godot-kaykit-side.png
        fi
        rm -rf "$frames"
    done

# godot-kaykitの日常動作ギャラリーを斜め・通常速度で録画する
record-gallery-godot-kaykit:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-kaykit/previews
    frames=$(mktemp -d)
    trap 'rm -rf "$frames"' EXIT
    timeout 300 {{godot}} --display-driver wayland --rendering-driver opengl3 \
        --fixed-fps 60 --resolution 1280x720 \
        --path godot-kaykit -- --gallery --camera=diag \
        --capture="$frames" --capture-stride=2
    ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
        -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
        -movflags +faststart "godot-kaykit/previews/godot-kaykit-gallery-diag-1x.mp4"

# godot-mesh2motionの入力再生スモーク（計測要約を表示する）
check-godot-mesh2motion:
    {{godot}} --headless --fixed-fps 60 --path godot-mesh2motion -- --replay

# godot-mesh2motionのデモを起動する
demo-godot-mesh2motion:
    {{godot}} --path godot-mesh2motion

# godot-mesh2motionの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-mesh2motion:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-mesh2motion/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-mesh2motion -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-mesh2motion/reports/replay.json
    cat godot-mesh2motion/reports/replay.json

# godot-mesh2motionの代表カットを3カメラ・通常速度と0.5倍速で録画する
record-godot-mesh2motion:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-mesh2motion/previews
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 300 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-mesh2motion \
            -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-mesh2motion/previews/godot-mesh2motion-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-mesh2motion/previews/godot-mesh2motion-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                -vf "scale=960:540" godot-mesh2motion/previews/godot-mesh2motion-side.png
        fi
        rm -rf "$frames"
    done
    frames=$(mktemp -d)
    timeout 300 {{godot}} --display-driver wayland --rendering-driver vulkan \
        --fixed-fps 60 --path godot-mesh2motion \
        -- --gallery --camera=diag --capture="$frames"
    ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
        -vf "scale=960:540,fps=30" -c:v libx264 -crf 26 -pix_fmt yuv420p \
        -movflags +faststart "godot-mesh2motion/previews/godot-mesh2motion-gallery-diag-1x.mp4"
    rm -rf "$frames"

# godot-rocketboxの入力再生スモーク（計測要約を表示する）
check-godot-rocketbox:
    {{godot}} --headless --fixed-fps 60 --path godot-rocketbox -- --replay

# godot-rocketboxのデモを起動する
demo-godot-rocketbox:
    {{godot}} --path godot-rocketbox

# godot-rocketboxの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-rocketbox:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-rocketbox/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-rocketbox -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-rocketbox/reports/replay.json
    cat godot-rocketbox/reports/replay.json

# godot-rocketboxの代表カット（3カメラ・通常速度と0.5倍速）とギャラリーを録画する
record-godot-rocketbox:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-rocketbox/previews
    {{godot}} --headless --import --path godot-rocketbox > /dev/null 2>&1
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 400 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 \
            --path godot-rocketbox -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-rocketbox/previews/godot-rocketbox-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-rocketbox/previews/godot-rocketbox-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                -vf "scale=960:540" -frames:v 1 godot-rocketbox/previews/godot-rocketbox-side.png
        fi
        rm -rf "$frames"
    done
    frames=$(mktemp -d)
    timeout 900 {{godot}} --display-driver wayland --rendering-driver vulkan \
        --fixed-fps 60 \
        --path godot-rocketbox -- --gallery --capture="$frames" --capture-stride=2
    ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
        -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
        -movflags +faststart "godot-rocketbox/previews/godot-rocketbox-gallery-diag-1x.mp4"
    rm -rf "$frames"
    rm -f godot-rocketbox/previews/*.png.import

# godot-mpfbの入力再生スモーク（計測要約を表示する）
check-godot-mpfb:
    {{godot}} --headless --fixed-fps 60 --path godot-mpfb -- --replay-all

# godot-mpfbのデモを起動する
demo-godot-mpfb:
    {{godot}} --path godot-mpfb

# godot-mpfbの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-mpfb:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-mpfb/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 600 {{godot}} --headless --fixed-fps 60 --path godot-mpfb -- --replay-all > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-mpfb/reports/replay.json
    cat godot-mpfb/reports/replay.json

# godot-mpfbの代表カット（3カメラ・通常速度と0.5倍速）とギャラリーを録画する
record-godot-mpfb:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-mpfb/previews
    {{godot}} --headless --import --path godot-mpfb > /dev/null 2>&1
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 400 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 \
            --path godot-mpfb -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-mpfb/previews/godot-mpfb-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-mpfb/previews/godot-mpfb-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                -vf "scale=960:540" -frames:v 1 godot-mpfb/previews/godot-mpfb-side.png
        fi
        rm -rf "$frames"
    done
    frames=$(mktemp -d)
    timeout 900 {{godot}} --display-driver wayland --rendering-driver vulkan \
        --fixed-fps 60 \
        --path godot-mpfb -- --gallery --capture="$frames" --capture-stride=2
    ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
        -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
        -movflags +faststart "godot-mpfb/previews/godot-mpfb-gallery-diag-1x.mp4"
    rm -rf "$frames"
    rm -f godot-mpfb/previews/*.png.import

# godot-mpfbの髪の揺れ物をON/OFF撮影して画像差分をreports/spring.jsonへ保存する
measure-godot-mpfb-spring:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-mpfb/reports
    {{godot}} --headless --import --path godot-mpfb > /dev/null 2>&1
    out=$(mktemp)
    echo "{" > "$out"
    first=1
    for body in female_adult female_heavy female_elderly male_adult; do
        on=$(mktemp -d); off=$(mktemp -d)
        timeout 300 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-mpfb -- --spring --body="$body" \
            --capture="$on" --capture-stride=5 > "$on.log" 2>&1
        timeout 300 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-mpfb -- --spring --spring=off \
            --body="$body" --capture="$off" --capture-stride=5 > "$off.log" 2>&1
        traj_on=$(grep '^SPRING_SUMMARY ' "$on.log" | sed 's/^SPRING_SUMMARY //')
        traj_off=$(grep '^SPRING_SUMMARY ' "$off.log" | sed 's/^SPRING_SUMMARY //')
        diff=$(python3 godot-mpfb/tools/spring_report.py "$on" "$off" 5)
        if [ $first -eq 0 ]; then echo "," >> "$out"; fi
        first=0
        printf '  "%s": {"on": %s, "off": %s, "diff": %s}' \
            "$body" "$traj_on" "$traj_off" "$diff" >> "$out"
        rm -rf "$on" "$off" "$on.log" "$off.log"
    done
    echo "" >> "$out"
    echo "}" >> "$out"
    python3 -m json.tool "$out" > godot-mpfb/reports/spring.json
    rm -f "$out"
    cat godot-mpfb/reports/spring.json

# godot-mpfbの髪の揺れ物のON/OFF録画（ポニーテールとボブ）
record-godot-mpfb-spring:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-mpfb/previews
    {{godot}} --headless --import --path godot-mpfb > /dev/null 2>&1
    for spec in "female_adult on" "female_adult off" "female_heavy on"; do
        set -- $spec
        frames=$(mktemp -d)
        timeout 300 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-mpfb -- --spring --spring="$2" \
            --body="$1" --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 \
            -i "$frames/frame%08d.png" -vf "scale=960:540" \
            -c:v libx264 -crf 32 -pix_fmt yuv420p -movflags +faststart \
            "godot-mpfb/previews/godot-mpfb-spring-$1-$2.mp4"
        rm -rf "$frames"
    done
    rm -f godot-mpfb/previews/*.png.import

# godot-accadの入力再生スモーク（計測要約を表示する）
check-godot-accad:
    {{godot}} --headless --fixed-fps 60 --path godot-accad -- --replay

# godot-accadのデモを起動する
demo-godot-accad:
    {{godot}} --path godot-accad

# godot-accadの共通定義による計測を行いreports/replay.jsonへ保存する
measure-godot-accad:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-accad/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-accad -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-accad/reports/replay.json
    cat godot-accad/reports/replay.json

# godot-accadの代表カット（3カメラ・通常速度と0.5倍速）とギャラリーを録画する
record-godot-accad:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-accad/previews
    {{godot}} --headless --import --path godot-accad > /dev/null 2>&1
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 \
            --path godot-accad -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-accad/previews/godot-accad-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-accad/previews/godot-accad-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.jpg" \
                -vf "scale=960:540" -frames:v 1 godot-accad/previews/godot-accad-side.png
        fi
        rm -rf "$frames"
    done
    frames=$(mktemp -d)
    timeout 1200 {{godot}} --display-driver wayland --rendering-driver vulkan \
        --fixed-fps 60 \
        --path godot-accad -- --gallery --capture="$frames" --capture-stride=2
    ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.jpg" \
        -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
        -movflags +faststart "godot-accad/previews/godot-accad-gallery-diag-1x.mp4"
    rm -rf "$frames"
    rm -f godot-accad/previews/*.png.import

# godot-body-swapの入力再生スモーク（3体分、計測要約を表示する）
check-godot-body-swap:
    #!/usr/bin/env bash
    set -euo pipefail
    for body in mesh2motion rocketbox mpfb; do
        timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-body-swap -- --replay --body="$body"
    done

# godot-body-swapのデモを起動する（キー1/2/3で体を切り替える）
demo-godot-body-swap:
    {{godot}} --path godot-body-swap

# godot-body-swapの共通定義による計測を3体分行いreports/replay-<体>.jsonへ保存する
measure-godot-body-swap:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-body-swap/reports
    for body in mesh2motion rocketbox mpfb; do
        out=$(mktemp)
        timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-body-swap -- --replay --body="$body" > "$out"
        grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > "godot-body-swap/reports/replay-$body.json"
        rm -f "$out"
        cat "godot-body-swap/reports/replay-$body.json"
    done

# godot-body-swapの代表カットとギャラリーを3体分録画する（体ごとに3カメラ・通常速度と0.5倍速、ギャラリーは斜め・通常速度）
record-godot-body-swap:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-body-swap/previews
    for body in mesh2motion rocketbox mpfb; do
        for cam in front side diag; do
            frames=$(mktemp -d)
            timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
                --fixed-fps 60 --path godot-body-swap \
                -- --preview --camera="$cam" --body="$body" --capture="$frames"
            ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.png" \
                -vf "scale=960:540,fps=30" -c:v libx264 -crf 32 -pix_fmt yuv420p \
                -movflags +faststart "godot-body-swap/previews/godot-body-swap-$body-$cam-1x.mp4"
            ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
                -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
                -movflags +faststart "godot-body-swap/previews/godot-body-swap-$body-$cam-0.5x.mp4"
            if [ "$cam" = side ]; then
                ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                    -vf "scale=960:540" "godot-body-swap/previews/godot-body-swap-$body-side.png"
            fi
            rm -rf "$frames"
        done
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-body-swap \
            -- --gallery --camera=diag --body="$body" --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-body-swap/previews/godot-body-swap-$body-gallery-diag-1x.mp4"
        rm -rf "$frames"
    done

# godot-motion-matchingの入力再生スモーク（両方式の計測要約を表示する）
check-godot-motion-matching:
    {{godot}} --headless --fixed-fps 60 --path godot-motion-matching -- --replay

# godot-motion-matchingのデモを起動する（Tabで方式を切り替える）
demo-godot-motion-matching:
    {{godot}} --path godot-motion-matching

# godot-motion-matchingの計測を行いreports/replay.jsonへ保存する
measure-godot-motion-matching:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-motion-matching/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-motion-matching -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-motion-matching/reports/replay.json
    cat godot-motion-matching/reports/replay.json

# godot-motion-matchingの代表カット（3カメラ・通常速度と0.5倍速）を録画する
record-godot-motion-matching:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-motion-matching/previews
    {{godot}} --headless --import --path godot-motion-matching > /dev/null 2>&1
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 \
            --path godot-motion-matching -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-motion-matching/previews/godot-motion-matching-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-motion-matching/previews/godot-motion-matching-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.jpg" \
                -vf "scale=960:540" -frames:v 1 godot-motion-matching/previews/godot-motion-matching-side.png
        fi
        rm -rf "$frames"
    done
    rm -f godot-motion-matching/previews/*.png.import

# godot-mm-hybridの入力再生スモーク（3方式の計測要約を表示する）
check-godot-mm-hybrid:
    {{godot}} --headless --fixed-fps 60 --path godot-mm-hybrid -- --replay

# godot-mm-hybridのデモを起動する（Tabで方式、Cでしゃがみ、Eで日常動作）
demo-godot-mm-hybrid:
    {{godot}} --path godot-mm-hybrid

# godot-mm-hybridの計測を行いreports/replay.jsonへ保存する
measure-godot-mm-hybrid:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-mm-hybrid/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 300 {{godot}} --headless --fixed-fps 60 --path godot-mm-hybrid -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-mm-hybrid/reports/replay.json
    cat godot-mm-hybrid/reports/replay.json

# godot-mm-hybridの代表カット（3カメラ・通常速度と0.5倍速）と日常動作ギャラリーを録画する
record-godot-mm-hybrid:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-mm-hybrid/previews
    {{godot}} --headless --import --path godot-mm-hybrid > /dev/null 2>&1
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 \
            --path godot-mm-hybrid -- --preview --camera="$cam" --capture="$frames"
        ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540,fps=30" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-mm-hybrid/previews/godot-mm-hybrid-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.jpg" \
            -vf "scale=960:540" -c:v libx264 -crf 32 -pix_fmt yuv420p \
            -movflags +faststart "godot-mm-hybrid/previews/godot-mm-hybrid-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.jpg" \
                -vf "scale=960:540" -frames:v 1 godot-mm-hybrid/previews/godot-mm-hybrid-side.png
        fi
        rm -rf "$frames"
    done
    frames=$(mktemp -d)
    timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
        --fixed-fps 60 \
        --path godot-mm-hybrid -- --gallery --camera=diag --capture="$frames"
    ffmpeg -nostdin -y -loglevel error -framerate 60 -i "$frames/frame%08d.jpg" \
        -vf "scale=960:540,fps=30" -c:v libx264 -crf 32 -pix_fmt yuv420p \
        -movflags +faststart "godot-mm-hybrid/previews/godot-mm-hybrid-gallery-diag-1x.mp4"
    rm -rf "$frames"
    rm -f godot-mm-hybrid/previews/*.png.import

# web-threejsの依存を取得する（npm ci）
setup-web-threejs:
    cd web-threejs && mise exec -- npm ci --no-audit --no-fund

# web-threejsの入力再生スモーク（Nodeで計測要約を表示する）
check-web-threejs:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -d web-threejs/node_modules ]; then
        echo "web-threejs/node_modules がありません。just setup-web-threejs を実行してください" >&2
        exit 1
    fi
    cd web-threejs && mise exec -- node tools/measure.mjs

# web-threejsのデモを起動する（静的サーバ）
demo-web-threejs:
    cd web-threejs && mise exec -- node tools/serve.mjs

# web-threejsの共通定義による計測を行いreports/replay.jsonへ保存する
measure-web-threejs:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p web-threejs/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    (cd web-threejs && timeout 180 mise exec -- node tools/measure.mjs) > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > web-threejs/reports/replay.json
    cat web-threejs/reports/replay.json

# web-threejsの代表カット（3カメラ・通常速度と0.5倍速）を録画する
record-web-threejs:
    cd web-threejs && timeout 1800 mise exec -- node tools/record.mjs

# unity-humanoidの素材取得とプレイヤービルド（Unity EditorとPersonalライセンスが必要）
setup-unity-humanoid:
    #!/usr/bin/env bash
    set -euo pipefail
    cd unity-humanoid
    python3 tools/fetch_assets.py
    timeout 900 "{{unity}}" -batchmode -nographics -projectPath . -executeMethod Build.Setup -logFile "$PWD/.cache/build.log"

# unity-humanoidの入力再生スモーク（計測と集計。プレイヤーが無ければ先にビルドする）
check-unity-humanoid: measure-unity-humanoid

# unity-humanoidのデモを起動する（Unity Editor）
demo-unity-humanoid:
    "{{unity}}" -projectPath unity-humanoid

# unity-humanoidの共通定義による計測を行いreports/replay.jsonへ保存する
measure-unity-humanoid:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -x unity-humanoid/.cache/player/unity-humanoid ]; then
        just setup-unity-humanoid
    fi
    cd unity-humanoid
    timeout 300 ./.cache/player/unity-humanoid -batchmode -nographics -logFile "$PWD/.cache/measure.log" -mode measure -outdir "$PWD/.cache" >/dev/null 2>&1
    grep -q REPLAY_DONE .cache/measure.log
    python3 tools/aggregate.py

# unity-humanoidの代表カット（3カメラ・通常速度と0.5倍速）を録画する
record-unity-humanoid:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -x unity-humanoid/.cache/player/unity-humanoid ]; then
        just setup-unity-humanoid
    fi
    cd unity-humanoid
    timeout 600 env DISPLAY=:0 XAUTHORITY="$(ls /run/user/1000/.mutter-Xwaylandauth.* | head -1)" XDG_RUNTIME_DIR=/run/user/1000 ./.cache/player/unity-humanoid -batchmode -logFile "$PWD/.cache/preview.log" -mode preview -outdir "$PWD/.cache" >/dev/null 2>&1
    grep -q REPLAY_DONE .cache/preview.log
    for cam in front side diag; do
        ffmpeg -y -v error -framerate 60 -i .cache/frames-$cam/frame%08d.jpg -c:v libx264 -pix_fmt yuv420p -crf 32 -preset medium previews/unity-humanoid-$cam-1x.mp4
        ffmpeg -y -v error -framerate 30 -i .cache/frames-$cam/frame%08d.jpg -c:v libx264 -pix_fmt yuv420p -crf 32 -preset medium previews/unity-humanoid-$cam-0.5x.mp4
    done
    ffmpeg -y -v error -framerate 30 -i .cache/frames-diag/frame%08d.jpg -c:v libx264 -pix_fmt yuv420p -crf 35 -preset medium previews/unity-humanoid-diag-0.5x.mp4
    ffmpeg -y -v error -i .cache/frames-side/frame00000180.jpg previews/unity-humanoid-side.png

# リンク確認と一括検査をまとめて実行する
check: check-links check-godot-100style check-godot-kaykit check-godot-mesh2motion check-godot-rocketbox check-godot-mpfb check-godot-accad check-godot-body-swap check-godot-motion-matching check-godot-mm-hybrid check-web-threejs

# 全実装の共通定義による計測をまとめて実行する
measure-all: measure-godot-100style measure-godot-kaykit measure-godot-mesh2motion measure-godot-rocketbox measure-godot-mpfb measure-godot-accad measure-godot-body-swap measure-godot-motion-matching measure-godot-mm-hybrid measure-web-threejs

# 全実装の録画（代表カット。ギャラリー録画がある実装はそれも含む）をまとめて実行する
# 二次モーションのON/OFF同一シナリオ録画と、表情の近距離録画。
record-godot-body-swap-secondary:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-body-swap/previews
    record() {
        name=$1; shift
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-body-swap \
            -- "$@" --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 34 -pix_fmt yuv420p \
            -movflags +faststart "godot-body-swap/previews/$name.mp4"
        rm -rf "$frames"
    }
    record godot-body-swap-rocketbox-secondary-on --secondary --body=rocketbox
    record godot-body-swap-rocketbox-secondary-off --secondary --secondary=off --body=rocketbox
    record godot-body-swap-mpfb-secondary-on --secondary --body=mpfb
    record godot-body-swap-rocketbox-facial-face-on --secondary-face --body=rocketbox-facial
    record godot-body-swap-rocketbox-facial-face-off --secondary-face --secondary=off --body=rocketbox-facial

# godot-body-swapの二次モーションシナリオを3体分計測する（録画なし、要約を表示）
measure-godot-body-swap-secondary:
    #!/usr/bin/env bash
    set -euo pipefail
    for body in mesh2motion rocketbox mpfb; do
        timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-body-swap -- --secondary --body="$body" | grep '^EVAL_SUMMARY '
    done

# godot-body-swapの反応レイヤー衝撃シナリオを案A・案Bで計測しreports/reaction-<案>.jsonへ保存する
measure-godot-body-swap-reaction:
    #!/usr/bin/env bash
    set -euo pipefail
    {{godot}} --headless --path godot-body-swap --import >/dev/null 2>&1 || true
    mkdir -p godot-body-swap/reports
    for mode in anim ragdoll; do
        out="$(mktemp)"
        timeout 600 {{godot}} --headless --fixed-fps 60 --path godot-body-swap -- --reaction --body=rocketbox --reaction-mode="$mode" > "$out"
        grep '^REACTION_SUMMARY ' "$out" | sed 's/^REACTION_SUMMARY //' > "godot-body-swap/reports/reaction-$mode.json"
        rm -f "$out"
        cat "godot-body-swap/reports/reaction-$mode.json"
    done

# godot-body-swapの反応レイヤー代表条件を案A・案Bで録画する（斜め・通常速度）
record-godot-body-swap-reaction:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-body-swap/previews
    record() {
        name=$1; shift
        frames=$(mktemp -d)
        timeout 600 {{godot}} --display-driver wayland --rendering-driver vulkan \
            --fixed-fps 60 --path godot-body-swap \
            -- --reaction --body=rocketbox "$@" --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 34 -pix_fmt yuv420p \
            -movflags +faststart "godot-body-swap/previews/$name.mp4"
        rm -rf "$frames"
    }
    record godot-body-swap-rocketbox-reaction-anim --reaction-mode=anim
    record godot-body-swap-rocketbox-reaction-ragdoll --reaction-mode=ragdoll

record-all: record-godot-100style record-godot-kaykit record-godot-mesh2motion record-godot-rocketbox record-godot-mpfb record-godot-accad record-godot-body-swap record-godot-motion-matching record-godot-mm-hybrid record-web-threejs

# godot-cmu-stairsの素材を取得する（固定コミットのミラーから対象9ファイルのみ）
setup-godot-cmu-stairs:
    python3 godot-cmu-stairs/tools/fetch_assets.py

# godot-cmu-stairsの入力再生スモーク（計測要約を表示する。要setup）
check-godot-cmu-stairs:
    {{godot}} --headless --fixed-fps 60 --path godot-cmu-stairs -- --replay

# godot-cmu-stairsのデモを起動する（要setup）
demo-godot-cmu-stairs:
    {{godot}} --path godot-cmu-stairs

# godot-cmu-stairsの計測を行いreports/replay.jsonへ保存する（要setup）
measure-godot-cmu-stairs:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p godot-cmu-stairs/reports
    out=$(mktemp)
    trap 'rm -f "$out"' EXIT
    timeout 180 {{godot}} --headless --fixed-fps 60 --path godot-cmu-stairs -- --replay > "$out"
    grep '^EVAL_SUMMARY ' "$out" | sed 's/^EVAL_SUMMARY //' > godot-cmu-stairs/reports/replay.json
    cat godot-cmu-stairs/reports/replay.json

# godot-cmu-stairsの代表カット（3カメラ・通常速度と0.5倍速）を録画する（要setup）
record-godot-cmu-stairs:
    #!/usr/bin/env bash
    set -euo pipefail
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
    mkdir -p godot-cmu-stairs/previews
    for cam in front side diag; do
        frames=$(mktemp -d)
        timeout 300 {{godot}} --display-driver wayland --rendering-driver opengl3 \
            --fixed-fps 60 --path godot-cmu-stairs \
            -- --preview --camera="$cam" --capture="$frames" --capture-stride=2
        ffmpeg -nostdin -y -loglevel error -framerate 30 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-cmu-stairs/previews/godot-cmu-stairs-$cam-1x.mp4"
        ffmpeg -nostdin -y -loglevel error -framerate 15 -i "$frames/frame%08d.png" \
            -vf "scale=960:540" -c:v libx264 -crf 26 -pix_fmt yuv420p \
            -movflags +faststart "godot-cmu-stairs/previews/godot-cmu-stairs-$cam-0.5x.mp4"
        if [ "$cam" = side ]; then
            ffmpeg -nostdin -y -loglevel error -i "$frames/frame00000180.png" \
                -vf "scale=960:540" -frames:v 1 godot-cmu-stairs/previews/godot-cmu-stairs-side.png
        fi
        rm -rf "$frames"
    done
