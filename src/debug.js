// Forwards console output and uncaught errors from the page (in the headset)
// back to the dev server, which prints them and appends them to logs/xr.log.
// Only active under the Vite dev server; does nothing in a production build.

function fmt(a) {
  if (a instanceof Error) return `${a.name}: ${a.message}\n${a.stack ?? ''}`;
  if (typeof a === 'object') {
    try { return JSON.stringify(a); } catch { return String(a); }
  }
  return String(a);
}

if (import.meta.hot) {
  const send = (level, args) => {
    try { import.meta.hot.send('xr:log', { level, args: args.map(fmt) }); } catch {}
  };
  for (const level of ['log', 'info', 'warn', 'error']) {
    const orig = console[level].bind(console);
    console[level] = (...args) => { orig(...args); send(level, args); };
  }
  window.addEventListener('error', (e) => send('error', [e.error ?? e.message]));
  window.addEventListener('unhandledrejection', (e) => send('error', ['Unhandled rejection:', e.reason]));
  send('info', [`page loaded: ${location.href} | ${navigator.userAgent}`]);
}
