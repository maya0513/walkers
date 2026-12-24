# godot_100style

Godot 4.8向けの人型キャラクター部品です。内蔵Jolt、物理60Hzを
使います。

フォルダ全体（GLBの `.import` を含む）を `addons/godot_100style/`
へコピーし、`gray_humanoid.tscn` を配置します。ゲーム側からは
`set_move_input(direction_world, jogging)` で移動方向とジョグ要求を
渡します。入力とカメラは含みません。詳しいAPIは
`docs/integration.md` にあります。

コードはMIT、モデルはCC0、全15動作は100STYLE由来のCC BY 4.0です。
`assets/CREDITS.md` と `assets/licenses/` を、ゲームの配布物と
クレジットへ含めてください。
