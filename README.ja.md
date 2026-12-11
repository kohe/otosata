# Otosata

[English](README.md) | **日本語**

Otosata（音沙汰）は、周囲の音の変化をメニューバーの色と短い履歴で伝えるmacOSアプリです。マイクが拾った音はMac上で処理します。音声を録音したり、外部に送信したりすることはありません。

## ビルドと起動

対応OSはmacOS 13以降です。ビルドには、Icon Composerに対応したXcodeが必要です。

```sh
./scripts/build-app.sh
open build/Otosata.app
```

[MITライセンス](LICENSE)
