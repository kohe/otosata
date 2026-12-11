export type Language = 'ja' | 'en';

export const showCommunity = true;
export const github = 'https://github.com/kohe/otosata';
export const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');

export function page(lang: Language, section = '') {
  return base + (lang === 'en' ? 'en/' : '') + section;
}

export const headline = {
  ja: '音も、静けさも、見える',
  en: 'See sound. See silence.',
};

export const statusText = {
  ja: {
    off: '音の監視はオフです。',
    starting: 'マイクを準備しています。',
    quiet: '音沙汰なし。',
    sound: '音沙汰あり。',
    sample: 'サンプル表示中。',
    unavailable: '音を確認できません。',
    denied: 'マイクの使用が許可されませんでした。サンプルはマイクなしで試せます。',
    missing: 'マイクが見つかりません。サンプルはマイクなしで試せます。',
    defaultInput: 'ブラウザの標準マイク',
    inputName: 'マイク',
    unavailableInput: '選んだマイクを使えません。別のマイクを選んでから、もう一度スイッチを入れてください。',
    secureRequired: 'マイクにはHTTPSが必要です',
    unsupported: 'このブラウザではマイクを使えません。SafariやChromeでこのページを開くか、サンプルをお試しください。',
    error: 'マイクに接続できなかったか、途中で接続が切れました。もう一度スイッチを入れるか、サンプルをお試しください。',
    play: 'サンプルを試す',
    stop: 'サンプルを停止',
  },
  en: {
    off: 'Monitoring off.',
    starting: 'Starting microphone…',
    quiet: 'No sound detected.',
    sound: 'Sound detected.',
    sample: 'Sample mode.',
    unavailable: 'Unable to monitor sound.',
    denied: 'Microphone permission was declined. You can still try a sample.',
    missing: 'No microphone was found. You can still try a sample.',
    defaultInput: 'Browser default',
    inputName: 'Microphone',
    unavailableInput: 'The selected microphone is unavailable. Choose another input and turn the switch on.',
    secureRequired: 'Mic requires HTTPS',
    unsupported: 'Microphone input is unavailable in this browser. Open the page in Safari or Chrome, or try a sample.',
    error: 'Microphone input was interrupted or could not start. Try again or choose a sample.',
    play: 'Try a sample',
    stop: 'Stop sample',
  },
};
