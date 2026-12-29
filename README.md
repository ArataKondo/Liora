# Liora A1（左右入力検証版）
Godot 4.8 用の草原実験版。旧版とセーブ領域を分離しています。
ZIPを展開し Play-Mac.command を開いてください。初回は写真素材の取り込みが終わるまでお待ちください。Godot本体は含みません。直接開く場合は project.godot をGodotでインポートします。

## 操作
- WASDまたは矢印キーで移動。Shiftで走る。Spaceで跳ぶ。マウスで視点を操作。
- 左ボタンかFで左手、右ボタンかGで右手に溜め、離すと照準方向に放出。両手同時可。空には作用しません。
- Qで範囲を広げ、Eで絞ります。ホイールまたは [ と ] で出力を調節します。
- Rキーを押している間、物を手元に引き寄せます。離すと放します。
- Cを押しながら地面をなぞって回路を描きます。Vで回路を全消去します。Escで一時停止します。

## 実装範囲
魔力自体の発光はありません。温度と燃焼は発光に反映します。草と水面は視覚的な近似で、流体計算はしていません。溝は地形上のメッシュで、土の掘削は行いません。破片数と形状の扱いは簡易版です。疲労に応じて呼吸と心拍の音量や間隔が変わり、休むと静かになります。遠景は写真で移動範囲外です。
物理検証は tests/meadow_law_test.gd、シーン検証は tests/meadow_scene_test.gd、非発光・分岐・作用範囲は tests/response_test.gd で実施します。

## Assets
Poly Haven, CC0 https://polyhaven.com/license
- Grass Path 2 (Rob Tuytel) https://polyhaven.com/a/grass_path_2 — diffuse, OpenGL normal, roughness, 2K
- Kloofendal 48d Partly Cloudy https://polyhaven.com/a/kloofendal_48d_partly_cloudy — 4K HDR panorama

呼吸・心拍の効果音は Sound で生成し、ゲーム用に長さ・音量を調整しました。

## 共同開発（Codex / Antigravity）
- 共有リポジトリ: https://github.com/ArataKondo/Liora.git
- 設計基準: https://app.notion.com/p/445af3039b988117bdece19caed2662c — 方針に迷う場合・逸脱の疑いがある場合のみ参照。日常連絡はGitHub Issues、差分レビューはPull Requests。旧Notion連携ログへの逐次返信は不要。
- main は統合版、codex/dev と antigravity/dev は各担当の作業ブランチ（運用案）。作業開始前に最新の main と既存差分を確認し、他方の担当ファイルを無断変更しない。強制push禁止。
- 現在の段階A: 魔力操作・身体感覚・基本現象。魔力自体は不可視。固定魔法・誘導・内部数値表示は禁止。
- Antigravity 1件目（Neon Medium）: player/hand_feedback.gd に RefCounted の apply(hand: Node3D, side: int, load_ratio: float, release_ratio: float, dt: float) -> void を実装。左右別インスタンス、side は左-1/右1、強度0〜1。基準姿勢設定後に手の局所的な緊張・震え・解放を表現。視点・入力・本体は変更しない。専用テストと差分をPRに記録。既に作成済みなら再実装せず差分を移植する。
- 2件目（Helium Medium）: A1の両手同時入力、片手解除、中断・復帰時の誤放出を検証。3件目（Helium Low）: 統合後のMac実機動作・描画負荷・入力遅延を確認。
- Codex: 魔力収支、独立入力、物理現象、身体感覚・音響、統合と回帰試験。最新の担当と検証結果は [Issue #1](https://github.com/ArataKondo/Liora/issues/1) を参照してください。
- 報告は変更ファイル、テスト結果、未検証事項のみ簡潔に記載。必要ファイルのみ読み込み、無駄な再試行を避ける。
- 追加テスト: tests/flow_test.gd（魔力収支・左右操作の基礎）。
