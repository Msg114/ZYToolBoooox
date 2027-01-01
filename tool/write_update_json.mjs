// 根据本次构建产物生成 update/stable/*.json。
// 若提供 oss-urls.json（tool/upload_oss.mjs 的产物），主下载地址用中育 OSS 直链，
// 同时把 GitHub Release 地址写入 mirrors 作为兜底；否则继续使用 GitHub Release。
//
// 用法：
//   node tool/write_update_json.mjs --dist dist --oss oss-urls.json

import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import path from 'node:path';

const argv = process.argv.slice(2);
function arg(name, def = '') {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && i + 1 < argv.length ? argv[i + 1] : def;
}
const dist = arg('dist', 'dist');
const ossFile = arg('oss', 'oss-urls.json');

const pubspec = readFileSync('pubspec.yaml', 'utf8');
const match = pubspec.match(/^version:\s*([\d.]+)\+(\d+)\s*$/m);
if (!match) throw new Error('无法从 pubspec.yaml 读取版本号');
const [, version, buildText] = match;
const build = Number(buildText);

let changelog = '';
try {
  const data = JSON.parse(readFileSync('assets/changelog.json', 'utf8'));
  const item = (data.changelog || []).find((x) => x.version === version);
  if (item) changelog = item.text || '';
} catch {
  /* ignore */
}

let oss = {};
if (ossFile && existsSync(ossFile)) {
  try {
    oss = JSON.parse(readFileSync(ossFile, 'utf8')) || {};
  } catch (error) {
    console.warn(`读取 ${ossFile} 失败，使用 GitHub 地址：${error.message}`);
  }
}

const releaseBase = `https://github.com/Msg114/ZYToolDock/releases/download/v${version}-mod`;
const asset = (fileName) => {
  const githubUrl = `${releaseBase}/${fileName}`;
  const ossUrl = String(oss[fileName] || '').trim();
  const url = ossUrl || githubUrl;
  return {
    url,
    mirrors: ossUrl ? [githubUrl] : [],
    size: 0,
    sha256: '',
  };
};

const publishedAt = Math.floor(Date.now() / 1000);
const latest = {
  version,
  build,
  publishedAt,
  changelog,
  hasUpdate: true,
  force: false,
};

const specs = {
  android: {
    apk: `zhongyu-tooldock-android-v${version}-mod.apk`,
  },
  windows: {
    installer: `zhongyu-tooldock-windows-v${version}-setup.exe`,
    portable: `zhongyu-tooldock-windows-v${version}.zip`,
  },
  ios: {},
  macos: {},
};

function buildConfig(platform, files) {
  const assets = {};
  for (const [kind, fileName] of Object.entries(files)) {
    if (dist && !existsSync(path.join(dist, fileName))) {
      console.warn(`警告：${path.join(dist, fileName)} 不存在，仍写入该资源`);
    }
    assets[kind] = asset(fileName);
  }
  return { channel: 'stable', platform, latest, assets };
}

for (const [platform, files] of Object.entries(specs)) {
  const config = buildConfig(platform, files);
  const text = JSON.stringify(config, null, 2) + '\n';
  writeFileSync(path.join('update', 'stable', `${platform}.json`), text);
  if (platform === 'windows') {
    // 兼容 1.6.7 及更早桌面端：它们固定请求 win.json
    writeFileSync(path.join('update', 'stable', 'win.json'), text);
  }
  console.log(`wrote update/stable/${platform}.json (${Object.keys(files).length} assets)`);
}
