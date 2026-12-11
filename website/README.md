# Otosata website

**English** | [日本語](README.ja.md)

The official Otosata website is a static site in English and Japanese.
“Silence is monochrome. Sound brings color.” The site uses monochrome to represent quiet moments and color to represent sound.

## Local development

Use Node.js 24.x (24.22.0 or later) and npm. Run these commands from the repository root.

```sh
cd website
npm ci
npm run dev
```

The Japanese home page is at `/` and the English home page is at `/en/`. Their privacy policies are at `/privacy/` and `/en/privacy/`, respectively.
The microphone demo works over HTTPS or on localhost.

## Build and test

```sh
npm run check
SITE_BASE=/otosata/ npm run build
npx playwright install chromium
npm test
```

The build writes the site to `dist/`. Omit `SITE_BASE` when serving the site at the root of a domain.
The original logo is in [`Resources/Logo/otosata.svg`](../Resources/Logo/otosata.svg).
