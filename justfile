godot := env_var_or_default("GODOT", "/usr/local/bin/godot")
blender := env_var_or_default("BLENDER", "/opt/blender/5.3.1/blender")

default:
    @just --list

# 実装一覧（project.godotを持つ直下ディレクトリ）
implementations:
    @for d in */project.godot; do echo "${d%/project.godot}"; done

# 開発ツールの版を表示する
versions:
    {{godot}} --version
    {{blender}} --version | head -1
    python3 --version
    just --version

# MarkdownとHTMLの相対リンク切れを確認する
check-links:
    python3 tools/check_links.py

# godot-100styleの一括検査（mode: code-only / static / full）
check-godot-100style mode="full":
    cd godot-100style && python3 tools/check.py --{{mode}} --godot {{godot}} --blender {{blender}}

# godot-100styleのデモを起動する
demo:
    {{godot}} --path godot-100style

# リンク確認と一括検査をまとめて実行する
check: check-links (check-godot-100style "full")
