// build/build-blood-win.js — assemble the OpenShelf Blood portable folder and its zip.
//
// Copies the Blood server exe, its web UI, the tray launcher, the icon, the
// license and the VC++ runtime DLL (vcruntime140.dll, app-local) into
// dist/OpenShelf-Blood-portable, then zips it. No Node, no npm packages.
//
// The server exe is renamed to openshelf-blood.exe so its image name is
// distinct from the JS launcher (OpenShelf.exe): the JS uninstaller runs
// `taskkill /IM OpenShelf.exe`, which on Windows would also match a process
// named openshelf.exe.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { writeZip } from './zip.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.dirname(here);
const dist = path.join(root, 'dist');
const outDir = path.join(dist, 'OpenShelf-Blood-portable');

const pkgText = fs.readFileSync(path.join(root, 'blood', 'package.blood'), 'utf8');
const version = (pkgText.match(/version:\s*"([^"]+)"/) || [])[1];
if (!version) throw new Error('could not read version from blood/package.blood');

const APP_FILES = ['LICENSE', 'README.md'];
const LAUNCHER = path.join(here, 'out', 'OpenShelf Blood.exe');

function rmrf(p) {
  fs.rmSync(p, { recursive: true, force: true });
}

function copyFile(from, to) {
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.copyFileSync(from, to);
}

function copyDir(from, to) {
  fs.mkdirSync(to, { recursive: true });
  for (const e of fs.readdirSync(from, { withFileTypes: true })) {
    const s = path.join(from, e.name);
    const d = path.join(to, e.name);
    if (e.isDirectory()) copyDir(s, d);
    else copyFile(s, d);
  }
}

// The Blood exe links VCRUNTIME140.dll (the UCRT api-ms-win-crt-* DLLs are
// part of Windows 10+). Ship the VC++ redistributable copy next to the exe so
// a clean PC without the VC++ runtime still runs it.
function findVcruntime() {
  const candidates = [];
  if (process.env.VC_REDIST_VCRUNTIME) candidates.push(process.env.VC_REDIST_VCRUNTIME);
  const redist = 'C:/Program Files (x86)/Microsoft Visual Studio/2019/BuildTools/VC/Redist/MSVC';
  if (fs.existsSync(redist)) {
    for (const v of fs.readdirSync(redist).sort().reverse()) {
      candidates.push(path.join(redist, v, 'x64', 'Microsoft.VC142.CRT', 'vcruntime140.dll'));
    }
  }
  candidates.push('C:/Windows/System32/vcruntime140.dll');
  for (const c of candidates) if (fs.existsSync(c)) return c;
  throw new Error('vcruntime140.dll not found (set VC_REDIST_VCRUNTIME to its path)');
}

if (!fs.existsSync(LAUNCHER)) {
  throw new Error(`missing ${LAUNCHER} — compile build/launcher-blood.cs first (see AGENTS.md)`);
}

rmrf(outDir);
fs.mkdirSync(outDir, { recursive: true });

for (const f of APP_FILES) copyFile(path.join(root, f), path.join(outDir, f));
copyDir(path.join(root, 'blood', 'public'), path.join(outDir, 'public'));
copyFile(path.join(root, 'blood', 'openshelf.exe'), path.join(outDir, 'openshelf-blood.exe'));
copyFile(path.join(root, 'blood', 'icon.ico'), path.join(outDir, 'icon.ico'));
copyFile(LAUNCHER, path.join(outDir, 'OpenShelf Blood.exe'));
copyFile(findVcruntime(), path.join(outDir, 'vcruntime140.dll'));

const zip = path.join(dist, `OpenShelf-Blood-${version}-portable-win-x64.zip`);
rmrf(zip);
const { entries } = writeZip(outDir, zip);

const mb = (p) => (fs.statSync(p).size / 1048576).toFixed(1) + ' MB';
console.log(`portable folder: ${outDir}`);
console.log(`zip: ${zip} (${mb(zip)}, ${entries} entries)`);
