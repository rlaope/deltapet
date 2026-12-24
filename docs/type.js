// fnt_mainbig atlas, in source pixels: x, y, width, height, bearing, advance.
const glyphs = {" ":[198,122,6,32,0,6],"!":[188,122,8,26,2,12],"\"":[220,122,10,16,0,12],"#":[104,2,14,26,0,16],"$":[184,2,12,30,0,14],"%":[88,2,14,26,0,16],"&":[136,2,14,26,0,16],"'":[14,156,4,16,0,6],"(":[178,122,8,26,0,10],")":[158,122,8,26,0,10],"*":[212,2,16,22,0,18],"+":[16,122,12,22,0,14],",":[238,122,4,30,0,6],"-":[134,122,12,18,0,14],".":[2,156,4,26,0,6],"/":[2,36,12,28,0,14],"0":[114,66,12,26,0,14],"1":[58,66,12,26,0,14],"2":[240,66,12,26,0,14],"3":[156,36,12,26,0,14],"4":[100,36,12,26,0,14],"5":[44,66,12,26,0,14],"6":[170,36,12,26,0,14],"7":[226,36,12,26,0,14],"8":[2,94,12,26,0,14],"9":[184,66,12,26,0,14],":":[244,122,4,26,0,6],";":[232,122,4,30,0,6],"<":[66,122,10,26,0,12],"=":[120,122,12,20,0,14],">":[30,122,10,26,0,12],"?":[86,94,12,26,0,14],"@":[72,94,12,26,0,14],"A":[184,36,12,26,0,14],"B":[128,36,12,26,0,14],"C":[240,36,12,26,0,14],"D":[100,94,12,26,0,14],"E":[156,94,12,26,0,14],"F":[142,94,12,26,0,14],"G":[142,36,12,26,0,14],"H":[142,66,12,26,0,14],"I":[30,36,12,26,0,14],"J":[72,66,12,26,0,14],"K":[100,66,12,26,0,14],"L":[184,94,12,26,0,14],"M":[152,2,14,26,0,16],"N":[72,36,12,26,0,14],"O":[170,66,12,26,0,14],"P":[198,66,12,26,0,14],"Q":[198,2,12,30,0,14],"R":[128,66,12,26,0,14],"S":[170,94,12,26,0,14],"T":[86,66,12,26,0,14],"U":[212,66,12,26,0,14],"V":[114,94,12,26,0,14],"W":[72,2,14,26,0,16],"X":[16,36,12,26,0,14],"Y":[128,94,12,26,0,14],"Z":[2,122,12,26,0,14],"[":[168,122,8,26,0,10],"\\":[230,2,12,28,0,14],"]":[148,122,8,26,0,10],"^":[206,122,12,14,0,14],"_":[78,122,8,32,0,10],"`":[20,156,6,10,0,8],"a":[156,66,12,26,0,14],"b":[58,94,12,26,0,14],"c":[86,36,12,26,0,14],"d":[212,94,12,26,0,14],"e":[2,66,12,26,0,14],"f":[16,66,12,26,0,14],"g":[2,2,12,32,0,14],"h":[58,36,12,26,0,14],"i":[16,94,12,26,0,14],"j":[30,2,12,32,0,14],"k":[240,94,12,26,0,14],"l":[226,66,12,26,0,14],"m":[120,2,14,26,0,16],"n":[198,36,12,26,0,14],"o":[44,36,12,26,0,14],"p":[58,2,12,32,0,14],"q":[44,2,12,32,0,14],"r":[226,94,12,26,0,14],"s":[44,94,12,26,0,14],"t":[212,36,12,26,0,14],"u":[198,94,12,26,0,14],"v":[30,66,12,26,0,14],"w":[168,2,14,26,0,16],"x":[114,36,12,26,0,14],"y":[16,2,12,32,0,14],"z":[30,94,12,26,0,14],"{":[54,122,10,26,0,12],"|":[8,156,4,26,0,6],"}":[42,122,10,26,0,12],"~":[104,122,14,18,0,16],"\u007f":[88,122,14,18,0,16]};
const font = new Image();
let fontReady = false;

function renderPixel(label, value) {
  const raw = value !== undefined ? String(value) : (label.dataset.pixelText ?? label.textContent);
  label.dataset.pixelText = raw;
  if (!fontReady) {
    label.textContent = raw;
    return;
  }
  if (!raw) {
    label.replaceChildren();
    return;
  }
  const chars = Array.from(raw, ch => glyphs[ch]);
  if (!chars.every(Boolean)) {
    label.textContent = raw;
    return;
  }
  const canvas = document.createElement('canvas');
  canvas.width = chars.reduce((n, g) => n + g[5], 0);
  canvas.height = 32;
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  let x = 0;
  for (const [u, v, w, h, offset, shift] of chars) {
    ctx.drawImage(font, u, v, w, h, x + offset, 0, w, h);
    x += shift;
  }
  canvas.setAttribute('aria-hidden', 'true');
  const text = document.createElement('span');
  text.className = 'screen-reader';
  text.textContent = raw;
  label.replaceChildren(text, canvas);
}

font.onload = () => {
  fontReady = true;
  for (const label of document.querySelectorAll('[data-pixel]')) {
    renderPixel(label);
  }
};
font.src = 'letters.png';

const DOWNLOADS_CACHE_KEY = 'deltapet:downloads:v1';
const DOWNLOADS_CACHE_TTL_MS = 60_000;
const DOWNLOADS_SNAPSHOT_URL = 'https://raw.githubusercontent.com/rlaope/deltapet/downloads-data/downloads.json';
const CHECKSUM_ASSET_RE = /(?:^sha256sums|\.(?:sha256|sha512|sig|asc|txt)$)/i;

function readDownloadCache() {
  try {
    const raw = localStorage.getItem(DOWNLOADS_CACHE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed.total === 'number' ? parsed : null;
  } catch {
    return null;
  }
}

function writeDownloadCache(data) {
  try {
    localStorage.setItem(DOWNLOADS_CACHE_KEY, JSON.stringify(data));
  } catch {}
}

function showDownloadCount(link, data) {
  const label = link.querySelector('[data-pixel]');
  if (!label || typeof data.total !== 'number' || data.total <= 0) return;
  const formatted = `${data.total.toLocaleString('en-US')} ${data.total === 1 ? 'download' : 'downloads'}`;
  renderPixel(label, formatted);
  const parts = [
    ['Windows', data.platforms?.windows],
    ['Mac', data.platforms?.mac],
    ['Intel Mac', data.platforms?.intelMac],
    ['Linux', data.platforms?.linux],
  ]
    .filter(([, count]) => count > 0)
    .map(([name, count]) => `${name} ${count.toLocaleString('en-US')}`);
  if (parts.length) link.title = parts.join(' · ');
  link.hidden = false;
}

async function fetchDownloadSnapshot() {
  const res = await fetch(DOWNLOADS_SNAPSHOT_URL);
  if (!res.ok) throw new Error(`Snapshot ${res.status}`);
  const data = await res.json();
  if (!data || typeof data.total !== 'number') throw new Error('Invalid snapshot');
  return { total: data.total, platforms: data.platforms || {}, updatedAt: Date.now() };
}

async function fetchDownloadStats() {
  let total = 0;
  const platforms = { windows: 0, mac: 0, intelMac: 0, linux: 0 };
  for (let page = 1; page <= 10; page++) {
    const res = await fetch(
      `https://api.github.com/repos/rlaope/deltapet/releases?per_page=100&page=${page}`,
      { headers: { Accept: 'application/vnd.github+json' } }
    );
    if (!res.ok) throw new Error(`GitHub API ${res.status}`);
    const releases = await res.json();
    if (!Array.isArray(releases)) break;
    for (const release of releases) {
      if (release.draft || !Array.isArray(release.assets)) continue;
      for (const asset of release.assets) {
        const name = String(asset.name || '');
        if (CHECKSUM_ASSET_RE.test(name)) continue;
        const count = Number(asset.download_count) || 0;
        total += count;
        if (/intel-mac/i.test(name)) platforms.intelMac += count;
        else if (/mac/i.test(name)) platforms.mac += count;
        else if (/windows/i.test(name)) platforms.windows += count;
        else if (/linux/i.test(name)) platforms.linux += count;
      }
    }
    if (releases.length < 100) break;
  }
  return { total, platforms, updatedAt: Date.now() };
}

const downloadsLink = document.querySelector('[data-downloads]');
if (downloadsLink) {
  let best = readDownloadCache();
  if (best) showDownloadCount(downloadsLink, best);
  const apply = (stats, authoritative) => {
    if (!stats || typeof stats.total !== 'number' || stats.total <= 0) return;
    if (!best || stats.total > best.total || (authoritative && stats.total !== best.total)) {
      best = stats;
      writeDownloadCache(best);
      showDownloadCount(downloadsLink, best);
    } else {
      best = { ...best, updatedAt: Date.now() };
      writeDownloadCache(best);
    }
  };
  if (!best || Date.now() - (best.updatedAt || 0) >= DOWNLOADS_CACHE_TTL_MS) {
    fetchDownloadSnapshot().then(s => apply(s, false)).catch(() => {});
    fetchDownloadStats().then(s => apply(s, true)).catch(() => {});
  }
}
