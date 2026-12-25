'use strict';
// Packages the Electron app with @electron/packager.
//   node scripts/package.js                 -> windows x64 into dist/ParsDiag-win32-x64
//   PARSDIAG_PLATFORM=darwin PARSDIAG_ARCH=x64 node scripts/package.js -> macOS build
//   PARSDIAG_ARCH=arm64 ...                  -> Apple Silicon build

const path = require('node:path');
const fs = require('node:fs');
const packager = require('@electron/packager');
const pkg = require('../package.json');

const root = path.join(__dirname, '..');
const platform = process.env.PARSDIAG_PLATFORM || 'win32';
const arch = process.env.PARSDIAG_ARCH || 'x64';
const out = path.join(root, 'dist');
const iconFile = platform === 'win32' ? 'icon.ico' : 'icon.icns';
const icon = path.join(root, 'renderer', 'assets', iconFile);

async function main() {
  const appPaths = await packager({
    dir: root,
    out,
    name: 'ParsDiag',
    platform,
    arch,
    electronVersion: require('electron/package.json').version,
    overwrite: true,
    asar: true,
    prune: true,
    appVersion: pkg.version,
    appCopyright: 'ParsDiag — GPL-3.0-or-later',
    icon: fs.existsSync(icon) ? icon : undefined,
    ignore: [
      /^\/dist($|\/)/,
      /^\/screenshots($|\/)/,
      /^\/test($|\/)/,
      /^\/scripts($|\/)/,
      /^\/README\.md$/,
      /^\/package-lock\.json$/,
    ],
  });
  for (const p of appPaths) console.log('packaged:', p);
}

main().catch((err) => { console.error(err); process.exit(1); });
