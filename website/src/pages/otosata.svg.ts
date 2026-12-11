import logo from '../../../Resources/Logo/otosata.svg?raw';
export const GET = () =>
  new Response(logo, { headers: { 'Content-Type': 'image/svg+xml' } });
