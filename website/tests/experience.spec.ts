import { test, expect, chromium, type Page } from '@playwright/test';

type Probe = {
  requests: number;
  tracks: MediaStreamTrack[];
  contexts: AudioContext[];
  release?: () => void;
};
declare global {
  interface Window {
    probe: Probe;
  }
}

async function observe(
  page: Page,
  behavior: 'normal' | 'delay' | 'denied' | 'missing' | 'unsupported' | 'silent-default' = 'normal',
) {
  await page.addInitScript((behavior) => {
    const probe: Probe = (window.probe = { requests: 0, tracks: [], contexts: [] });
    const NativeAudio = window.AudioContext;
    window.AudioContext = class extends NativeAudio {
      constructor() {
        super();
        probe.contexts.push(this);
      }
    };
    const media = navigator.mediaDevices;
    const getInput = media.getUserMedia.bind(media);
    if (behavior === 'unsupported') {
      Object.defineProperty(media, 'getUserMedia', { value: undefined });
      return;
    }
    media.getUserMedia = async (constraints) => {
      probe.requests++;
      if (behavior === 'denied' || behavior === 'missing') {
        throw new DOMException('test input', behavior === 'denied' ? 'NotAllowedError' : 'NotFoundError');
      }
      const input = await getInput(constraints);
      if (behavior === 'silent-default' && constraints?.audio === true) {
        input.getAudioTracks()[0].enabled = false;
      }
      probe.tracks.push(...input.getTracks());
      if (behavior === 'delay')
        await new Promise<void>((resolve) => {
          probe.release = resolve;
        });
      return input;
    };
  }, behavior);
  await page.goto('./');
}

async function released(page: Page) {
  await expect
    .poll(() =>
      page.evaluate(
        () =>
          window.probe.tracks.every((t) => t.readyState === 'ended') &&
          window.probe.contexts.every((c) => c.state === 'closed'),
      ),
    )
    .toBe(true);
}

test('loads in silence and runs all four muted samples without requesting input', async ({ page }) => {
  await observe(page);
  const off = page.getByRole('switch');
  await expect(off).not.toBeChecked();
  await expect(page.getByRole('status')).toHaveText('音の監視はオフです。');
  await expect(page.locator('#ring')).not.toHaveAttribute('style', /./);
  await expect(page.locator('#frequency')).toHaveText('— Hz');
  await page.getByRole('button', { name: 'サンプルを試す' }).focus();
  await page.keyboard.press('Enter');
  const sample = page.getByRole('combobox');
  for (const kind of ['キーボード', '拍手', 'チャイム', '会話']) {
    await sample.selectOption({ label: kind });
    await expect(page.getByRole('status')).toHaveText('サンプル表示中。');
    await expect(sample.locator('option:checked')).toHaveText(kind);
    await expect(page.locator('.meter .on').first()).toBeVisible();
  }
  await expect(page.locator('#frequency')).toHaveText(/[0-9]+ Hz/);
  await page.getByRole('button', { name: 'サンプルを停止' }).click();
  await expect(page.locator('#bar-1')).not.toHaveAttribute('style', /./);
  await expect(page.locator('#frequency')).toHaveText('— Hz');
  expect(await page.evaluate(() => [window.probe.requests, window.probe.contexts.length])).toEqual([0, 0]);
});

test('native Web Audio reads a Chromium test microphone and releases it on OFF and sample handoff', async ({
  page,
  context,
}) => {
  await context.grantPermissions(['microphone']);
  await observe(page);
  const mic = page.getByRole('switch');
  await mic.click();
  // Chromium's fake input emits brief tones. Check both readings in the same animation frame.
  await page.waitForFunction(
    () => document.querySelector('#status')?.textContent === '音沙汰あり。' &&
      /[0-9]+ Hz/.test(document.querySelector('#frequency')?.textContent ?? ''),
    undefined,
    { timeout: 10000 },
  );
  const tracks = () => page.evaluate(() => window.probe.tracks.map((t) => t.readyState));
  expect(await tracks()).toEqual(['live']);
  await page.evaluate(() => {
    window.probe.tracks[0].enabled = false;
  });
  await expect(page.getByRole('status')).toHaveText('音沙汰なし。');
  await expect(page.locator('.meter .on')).toHaveCount(0);
  await expect(mic).toBeChecked();
  await mic.click();
  await released(page);
  await expect(page.getByRole('status')).toHaveText('音の監視はオフです。');
  await mic.click();
  await expect.poll(tracks).toEqual(['ended', 'live']);
  await page.getByRole('button', { name: 'サンプルを試す' }).click();
  await released(page);
  await expect(mic).not.toBeChecked();
  await expect(page.getByRole('status')).toHaveText('サンプル表示中。');
});

test('cancelling permission startup discards a late stream even with a sample now playing', async ({
  page,
  context,
}) => {
  await context.grantPermissions(['microphone']);
  await observe(page, 'delay');
  const mic = page.getByRole('switch');
  await mic.click();
  await expect(page.getByRole('status')).toHaveText('マイクを準備しています。');
  await expect.poll(() => page.evaluate(() => !!window.probe.release)).toBe(true);
  await mic.click();
  await page.locator('#demo').click();
  await page.evaluate(() => window.probe.release!());
  await released(page);
  await expect(page.getByRole('status')).toHaveText('サンプル表示中。');
  await expect(mic).not.toBeChecked();
});

for (const [fault, expected] of [
  ['denied', '許可されませんでした'],
  ['missing', '見つかりません'],
  ['unsupported', 'マイクを使えません'],
] as const) {
  test(`${fault} leaves a usable page and sample mode`, async ({ page }) => {
    await observe(page, fault);
    await page.getByRole('switch').click();
    await expect(page.locator('#status')).toHaveText('音を確認できません。');
    await expect(page.getByRole('status')).toContainText(expected);
    await expect(page.getByRole('switch')).not.toBeChecked();
    await released(page);
    await page.locator('#demo').click();
    await expect(page.getByRole('status')).toHaveText('サンプル表示中。');
    await expect(page.getByRole('combobox')).toBeVisible();
  });
}

test('an interrupted track and page exit stop monitoring', async ({ page, context }) => {
  await context.grantPermissions(['microphone']);
  await observe(page);
  const mic = page.getByRole('switch');
  await mic.click();
  await expect(page.locator('.scope')).toHaveAttribute('data-mode', 'mic');
  await page.evaluate(() => window.probe.tracks[0].dispatchEvent(new Event('ended')));
  await released(page);
  await expect(page.getByRole('status')).toContainText('接続が切れました');
  await mic.click();
  await expect(page.locator('.scope')).toHaveAttribute('data-mode', 'mic');
  await page.evaluate(() => window.dispatchEvent(new Event('pagehide')));
  await released(page);
});

test('mobile, dark and reduced-motion views support both languages and subdirectory navigation', async ({
  page,
}) => {
  await page.emulateMedia({ colorScheme: 'dark', reducedMotion: 'reduce' });
  await page.setViewportSize({ width: 320, height: 720 });
  const failed: string[] = [];
  page.on('pageerror', (e) => failed.push(e.message));
  page.on('response', (r) => {
    if (r.status() >= 400) failed.push(r.url());
  });
  await observe(page);
  await page.locator('#demo').click();
  await expect(page.locator('.meter .on').first()).toBeVisible();
  expect(await page.locator('#bar-3').evaluate((el) => getComputedStyle(el).transform)).toBe('none');
  await page.getByRole('link', { name: 'English', exact: true }).click();
  await expect(page.locator('html')).toHaveAttribute('lang', 'en');
  await expect(page.getByRole('status')).toHaveText('Monitoring off.');
  await expect(page.getByRole('switch')).not.toBeChecked();
  const fits = () => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth);
  expect(await fits()).toBe(true);
  await page.getByRole('link', { name: 'Read the privacy policy' }).click();
  await expect(page).toHaveURL(/\/otosata\/en\/privacy\/$/);
  await page.getByRole('link', { name: '日本語', exact: true }).click();
  await expect(page).toHaveURL(/\/otosata\/privacy\/$/);
  expect(await fits()).toBe(true);
  expect((await page.request.get('./license.txt')).status()).toBe(200);
  expect(failed).toEqual([]);
});

test('native browser permission denial gives an explanation and still allows samples', async ({
  baseURL,
}) => {
  // A separate browser leaves the fake permission UI disabled.
  const browser = await chromium.launch({ args: ['--use-fake-device-for-media-stream'] });
  try {
    const context = await browser.newContext({ baseURL });
    const page = await context.newPage();
    await observe(page);
    const session = await context.newCDPSession(page);
    const { targetInfo } = await session.send('Target.getTargetInfo');
    await session.send('Browser.setPermission', {
      permission: { name: 'microphone' },
      setting: 'denied',
      origin: new URL(baseURL!).origin,
      browserContextId: targetInfo.browserContextId,
    });
    await page.getByRole('switch').click();
    await expect(page.getByRole('status')).toContainText('許可されませんでした');
    await released(page);
    await page.locator('#demo').click();
    await expect(page.locator('.meter .on').first()).toBeVisible();
  } finally {
    await browser.close();
  }
});

test('remote HTTP visitors can open the matching HTTPS page or use a silent sample', async ({ page, baseURL }) => {
  // Serve the same build at two browser origins so Chromium applies its actual secure-context rules.
  await page.route(/^https?:\/\/(?:shared|mic)\.example\.test\//, async (route) => {
    const path = new URL(route.request().url()).pathname;
    await route.fulfill({ response: await page.request.get(new URL(path, baseURL).href) });
  });
  for (const lang of ['', 'en/']) {
    await page.goto('http://shared.example.test/otosata/' + lang);
    const link = page.locator('#mic-https');
    await expect(page.getByRole('switch')).toBeHidden();
    await expect(link).toBeVisible();
    await expect(page.getByRole('status')).toHaveText(lang ? 'Unable to monitor sound.' : '音を確認できません。');
    await page.locator('#demo').click();
    await expect(page.getByRole('status')).toHaveText(lang ? 'Sample mode.' : 'サンプル表示中。');
    await expect(page.getByRole('combobox')).toBeVisible();
    await page.locator('#demo').click();
    await expect(page.getByRole('status')).toHaveText(lang ? 'Unable to monitor sound.' : '音を確認できません。');
    await link.click();
    await expect(page).toHaveURL('https://mic.example.test/otosata/' + lang);
    await expect(link).toBeHidden();
    await expect(page.getByRole('switch')).not.toBeChecked();
    await expect(page.getByRole('switch')).toBeEnabled();
  }
});


test('switching from a silent default to a named microphone uses the selected track', async ({ page, context }) => {
  await context.grantPermissions(['microphone']);
  await observe(page, 'silent-default');
  const choose = page.getByRole('button', { name: 'マイクを選ぶ' });
  const dialog = page.getByRole('dialog', { name: '使うマイク' });
  const toggle = page.getByRole('switch');
  await expect(choose).toBeHidden();
  await toggle.click();
  await expect(choose).toBeVisible();
  await expect(dialog).toBeHidden();
  await expect(page.getByRole('status')).toHaveText('音沙汰なし。');
  await choose.focus();
  await page.keyboard.press('Enter');
  const label = await page.evaluate(() => window.probe.tracks[0].label);
  const current = dialog.getByRole('button', { pressed: true });
  await expect(current).toContainText(label);
  await expect(current).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(choose).toBeFocused();
  expect(await page.evaluate(() => window.probe.requests)).toBe(1);
  await choose.click();
  const device = await page.evaluate(async () => {
    const inputs = await navigator.mediaDevices.enumerateDevices();
    return inputs.find(input => input.kind === 'audioinput' && input.deviceId && input.deviceId !== 'default')!.toJSON();
  });
  await dialog.getByRole('button', { name: device.label, exact: true }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByRole('status')).toHaveText('音沙汰あり。', { timeout: 10000 });
  expect(await page.evaluate(() => window.probe.tracks.map(t => t.readyState))).toEqual(['ended', 'live']);
  expect(await page.evaluate(() => window.probe.tracks[1].getSettings().deviceId)).toBe(device.deviceId);
  await toggle.click();
  await released(page);
  await choose.click();
  await expect(current).toHaveText(device.label);
  await dialog.getByRole('button', { name: 'ブラウザの標準マイク', exact: true }).click();
  await expect(dialog).toBeHidden();
  expect(await page.evaluate(() => window.probe.requests)).toBe(2);
});

test('the menu recording loops, pauses out of view and remembers a manual pause', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await observe(page);
  const frames = page.locator('.frames');
  const film = frames.locator('.film');
  const play = page.getByRole('checkbox', { name: 'メニューバーの映像を再生' });
  await frames.scrollIntoViewIfNeeded();
  await expect(film).toHaveJSProperty('naturalHeight', 2880);
  await expect(film).toHaveCSS('animation-play-state', 'running');
  await film.evaluate(el => { el.getAnimations()[0].currentTime = 7850; });
  await expect.poll(() => film.evaluate(el => el.getAnimations()[0].effect?.getComputedTiming().currentIteration)).toBe(1);
  await page.locator('footer').scrollIntoViewIfNeeded();
  await expect(film).toHaveCSS('animation-play-state', 'paused');
  await frames.scrollIntoViewIfNeeded();
  await expect(film).toHaveCSS('animation-play-state', 'running');
  await play.focus();
  await page.keyboard.press('Space');
  await expect(play).not.toBeChecked();
  await page.locator('footer').scrollIntoViewIfNeeded();
  await frames.scrollIntoViewIfNeeded();
  await expect(film).toHaveCSS('animation-play-state', 'paused');
  expect(await page.evaluate(() => window.probe.requests)).toBe(0);
});

test('reduced motion shows the still, then plays once on request', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await page.emulateMedia({ colorScheme: 'dark', reducedMotion: 'reduce' });
  await page.goto('./en/#macos');
  const play = page.getByRole('checkbox', { name: 'Play menu bar recording' });
  const film = page.locator('.film');
  await expect(page.getByRole('img', { name: /Finder/ })).toBeVisible();
  await expect(film).toBeHidden();
  await page.locator('.toggle:visible').click();
  await expect(play).toBeChecked();
  await expect(film).toHaveCSS('animation-play-state', 'running');
  await page.locator('.toggle:visible').click();
  await expect(film).toHaveCSS('animation-play-state', 'paused');
  await page.locator('.toggle:visible').click();
  await film.evaluate(el => { el.getAnimations()[0].currentTime = 7850; });
  await expect(play).not.toBeChecked();
  await expect(film).toBeHidden();
});

test('with scripts disabled the actual image moves and pauses inline without a video decoder', async ({ browser, baseURL }) => {
  const context = await browser.newContext({ baseURL, javaScriptEnabled: false, reducedMotion: 'no-preference' });
  try {
    const page = await context.newPage();
    const mediaFiles: string[] = [];
    page.on('request', req => { if (req.url().endsWith('.mp4')) mediaFiles.push(req.url()); });
    await page.goto('./');
    const frames = page.locator('.frames');
    const toggle = page.locator('.toggle:visible');
    await frames.scrollIntoViewIfNeeded();
    await expect(frames.locator('.film')).toHaveJSProperty('naturalHeight', 2880);
    const before = await frames.screenshot();
    await expect.poll(async () => (await frames.screenshot()).equals(before)).toBe(false);
    await toggle.click();
    await expect(frames.locator('.film')).toHaveCSS('animation-play-state', 'paused');
    const held = await frames.screenshot();
    await page.waitForTimeout(300);
    expect((await frames.screenshot()).equals(held)).toBe(true);
    await toggle.click();
    await expect.poll(async () => (await frames.screenshot()).equals(held)).toBe(false);
    await expect(page).toHaveURL(baseURL!);
    expect(mediaFiles).toEqual([]);
  } finally {
    await context.close();
  }
});
