// Reverse SSH tunnel so the headset's localhost:5173 reaches this PC's dev server.
// Cross-platform (Windows PowerShell/cmd, macOS, Linux).
//   npm run tunnel                   -> steamos@frame
//   npm run tunnel -- 192.168.1.50   -> steamos@192.168.1.50
//   FRAME_HOST=192.168.1.50 npm run tunnel   (env var also works)
import { spawn } from 'node:child_process';

const host = process.argv[2] || process.env.FRAME_HOST || 'frame';
const target = host.includes('@') ? host : `steamos@${host}`;
const args = ['-N', '-o', 'ServerAliveInterval=30', '-o', 'ExitOnForwardFailure=yes', '-R', '5173:localhost:5173', target];

console.log(`Tunnel: headset localhost:5173 -> this PC's localhost:5173 (ssh ${target})`);
console.log('Enter the headset\'s Developer Mode password if asked. Leave this running, then open http://localhost:5173 on the headset.');
const ssh = spawn('ssh', args, { stdio: 'inherit' });
ssh.on('error', (e) => {
  console.error(`Could not start ssh (${e.message}). On Windows, enable "OpenSSH Client" under Settings > System > Optional features.`);
  process.exit(1);
});
ssh.on('exit', (code) => {
  if (code) console.error(`ssh exited with code ${code}. If "${host}" didn't resolve, pass the headset's IP: npm run tunnel -- <headset-ip>`);
  process.exit(code ?? 0);
});
