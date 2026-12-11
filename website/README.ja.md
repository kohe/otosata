# Otosata 公式サイト

[English](README.md) | **日本語**

Otosataを紹介する日英の静的サイト。
「Silence is monochrome. Sound brings color.」は、静けさをモノクロで、音を色で表すサイトのデザインコンセプトです。

## ローカル開発

Node.js 24.22以降の24系とnpmを使います。

```sh
cd website
npm ci
npm run dev
```

日本語は `/`、英語は `/en/`、プライバシーポリシーは `/privacy/` と `/en/privacy/` です。
マイクのWebデモはHTTPSまたはlocalhostで動作します。

## ビルドとテスト

```sh
npm run check
SITE_BASE=/otosata/ npm run build
npx playwright install chromium
npm test
```

ビルド先は `dist/` です。
ドメイン直下に配置する場合は `SITE_BASE` を省略します。
ロゴの原本は [`Resources/Logo/otosata.svg`](../Resources/Logo/otosata.svg) です。
