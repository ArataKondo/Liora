# Liora の共同開発

- 作業を始める前に `gh issue view 1 -R ArataKondo/Liora --json body,comments` を実行し、最新の担当と対象コミットを確認してください。リンク先の担当Issueで受け入れ条件も確認してください。
- このリポジトリのルートを Antigravity で開いてください。操作と起動手順は README.md にあります。
- 統合先は `main` です。最新の main と既存の PR を確認し、Codex は `codex/dev`、Antigravity は `antigravity/dev` で作業してください。他方の担当ファイルに変更が必要な場合は Issue で調整してください。強制 push は行いません。
- 段階Aでは魔力操作、身体感覚、基本現象を扱います。魔力自体は不可視です。固定魔法、誘導、内部数値表示は追加しません。方針の判断が必要な場合は README.md の設計基準を参照してください。
- Godot 4.8 でプロジェクトをインポートし、関連する `tests/*_test.gd` を `godot --headless --path . --script res://tests/〈ファイル名〉` で実行してください。変更ファイル、検証結果、未検証事項を Issue または PR に記録してください。
