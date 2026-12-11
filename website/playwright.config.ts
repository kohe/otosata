import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: './tests',
  workers: 2,
  use: {
    baseURL: 'http://127.0.0.1:4385/otosata/',
    colorScheme: 'light',
    launchOptions: { args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] },
  },
  webServer: {
    command: 'npm run build -- --outDir .astro/test-dist && npm run preview -- --outDir .astro/test-dist --host 127.0.0.1 --port 4385 --ignore-lock',
    env: { SITE_BASE: '/otosata/', PUBLIC_MIC_HTTPS_ORIGIN: 'https://mic.example.test' },
    url: 'http://127.0.0.1:4385/otosata/',
  },
});
