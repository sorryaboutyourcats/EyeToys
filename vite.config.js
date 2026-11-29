import { defineConfig } from 'vite';
import basicSsl from '@vitejs/plugin-basic-ssl';
import fs from 'node:fs';
import path from 'node:path';

// Receives console output from the headset (see src/debug.js) over Vite's
// HMR websocket and writes it to the terminal and logs/xr.log, so you
// (and Claude Code) can read headset logs without taking the headset off.
function xrLogBridge() {
  const logDir = path.resolve('logs');
  const logFile = path.join(logDir, 'xr.log');
  return {
    name: 'xr-log-bridge',
    configureServer(server) {
      fs.mkdirSync(logDir, { recursive: true });
      fs.writeFileSync(logFile, `--- dev server started ${new Date().toISOString()} ---\n`);
      server.ws.on('xr:log', ({ level, args, ua }) => {
        const line = `[${new Date().toISOString().slice(11, 23)}] [${level}] ${args.join(' ')}`;
        fs.appendFileSync(logFile, line + '\n');
        const color = level === 'error' ? '\x1b[31m' : level === 'warn' ? '\x1b[33m' : '\x1b[36m';
        console.log(`${color}[headset]\x1b[0m ${line}`);
      });
    },
  };
}

export default defineConfig(({ mode }) => ({
  plugins: [xrLogBridge(), ...(mode === 'https' || process.env.HTTPS ? [basicSsl()] : [])],
  server: {
    port: 5173,
    strictPort: true, // the SSH tunnel expects exactly 5173
  },
}));
