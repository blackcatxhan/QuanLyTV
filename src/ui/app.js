'use strict';
const token = new URLSearchParams(location.search).get('t');
const $ = id => document.getElementById(id);
const all = sel => document.querySelectorAll(sel);
const el = (tag, props = {}, ...kids) => { const e = Object.assign(document.createElement(tag), props); e.append(...kids); return e; };

let state = {apps: [], info: {}}, page = 'home', tab = 'mine', folder = '/sdcard';
let seen = null, appKey = '', ram = [], uploading = null, queue = [], closedJob = '', jobWas = '';

const known = {'com.gathin.tvhome': 'TV Home', 'com.family.velvetcinema': 'Velvet Cinema', 'com.alphainventor.filemanager': 'File Manager +',
  'com.plexapp.android': 'Plex', 'vn.vtv.vtvgotv': 'VTV Go', 'com.tungpv.lichvannien': 'Lịch Vạn Niên', 'org.smarttube.stable': 'SmartTube'};
const nice = p => {
  const real = state.details && state.details[p];
  if (real && real.label) return real.label;
  if (known[p]) return known[p];
  const skip = ['com', 'org', 'net', 'vn', 'android', 'tv', 'app', 'apps', 'stable', 'one'];
  const word = p.split('.').reverse().find(w => !skip.includes(w)) || p;
  return word[0].toUpperCase() + word.slice(1);
};
const size = n => n >= 1073741824 ? (n / 1073741824).toFixed(1).replace('.', ',') + ' GB'
  : n >= 1048576 ? (n / 1048576).toFixed(1).replace('.', ',') + ' MB' : Math.ceil(n / 1024) + ' KB';

/* ---------- talking to the program ---------- */
function toast(message, bad) {
  const t = $('toast');
  t.textContent = message; t.className = bad ? 'error' : ''; t.hidden = false;
  clearTimeout(t.timer);
  t.timer = setTimeout(() => t.hidden = true, bad ? 6000 : 2500);
}
async function api(name, data = {}) {
  try {
    const r = await fetch('/api/' + name, {method: 'POST', headers: {'X-Token': token}, body: JSON.stringify(data)});
    const json = await r.json().catch(() => ({}));
    if (!r.ok) { toast(json.error || 'Không làm được.', true); return null; }
    return {result: json.result};
  } catch { toast('Chương trình đã tắt. Hãy đóng cửa sổ và mở lại.', true); return null; }
}
async function act(name, data, done) {
  const answer = await api(name, data);
  if (answer && done) toast(done);
  return answer;
}

function ask(title, text, yes, input) {
  $('askTitle').textContent = title; $('askText').textContent = text; $('askYes').textContent = yes;
  $('askInput').hidden = input === undefined; $('askInput').value = input || '';
  $('ask').returnValue = ''; $('ask').showModal();
  return new Promise(resolve => $('ask').onclose = () =>
    resolve($('ask').returnValue === 'yes' ? (input === undefined ? true : $('askInput').value.trim()) : false));
}
$('askInput').onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); $('askYes').click(); } };

/* ---------- sending files, one after another ---------- */
function send(files, kind) {
  if (!state.connected) return toast('Hãy kết nối TV trước.', true);
  for (const file of files) {
    if (kind === 'install' && !file.name.toLowerCase().endsWith('.apk')) { toast(`${file.name} không phải tệp .apk`, true); continue; }
    queue.push({file, kind, dir: folder});
  }
  nextUpload();
}
function nextUpload() {
  if (uploading || !queue.length || (state.job && state.job.state === 'running')) return;
  const {file, kind, dir} = queue.shift();
  const x = new XMLHttpRequest();
  x.open('POST', '/api/' + kind);
  x.setRequestHeader('X-Token', token);
  x.setRequestHeader('X-Name', encodeURIComponent(file.name));
  x.setRequestHeader('X-Dir', encodeURIComponent(dir));
  uploading = {name: file.name, percent: 0, accepted: false};
  closedJob = '';
  x.upload.onprogress = e => { uploading.percent = Math.round(e.loaded / e.total * 100); drawJob(); };
  x.onloadend = () => {
    if (x.status !== 202) {
      let message = 'Không gửi được tệp.';
      try { message = JSON.parse(x.responseText).error; } catch {}
      toast(message, true);
    }
    uploading = null;
    drawJob();
    setTimeout(nextUpload, 600);
  };
  x.send(file);
  drawJob();
}

/* ---------- drawing ---------- */
const titles = {install: ['Đang cài', 'Đã cài', 'Cài không thành công'], uninstall: ['Đang gỡ', 'Đã gỡ', 'Gỡ không thành công'],
  upload: ['Đang chép lên TV', 'Đã chép', 'Chép không thành công'], download: ['Đang tải về máy', 'Đã tải về', 'Tải không thành công'],
  theme: ['Đang đổi giao diện TV', 'Đã đổi giao diện', 'Đổi giao diện không thành công'],
  backup: ['Đang sao lưu APK', 'Đã sao lưu', 'Sao lưu không thành công'], record: ['Đang quay màn hình', 'Đã quay', 'Quay không thành công']};

function drawJob() {
  const j = state.job;
  let title, text, pct = null, kind = '';
  if (j && j.state === 'running') {
    title = titles[j.kind][0]; text = j.name; pct = ['uninstall', 'record'].includes(j.kind) || j.stage === 'install' ? -1 : j.percent;
    if (j.kind === 'install') title = j.stage === 'fetch' ? `Đang tải từ link ${j.percent}%` : j.stage === 'push' ? `Đang gửi sang TV ${j.percent}%` : 'Đang cài trên TV';
    else if (pct >= 0) title += ` ${pct}%`;
  } else if (uploading) {
    title = `Đang đọc tệp ${uploading.percent}%`; text = uploading.name; pct = uploading.percent;
  } else if (j && closedJob !== JSON.stringify(j)) {
    kind = j.state; title = titles[j.kind][j.state === 'done' ? 1 : 2]; text = j.message || j.name;
  }
  $('job').hidden = !title;
  if (!title) return;
  $('job').className = kind;
  $('jobTitle').textContent = title;
  $('jobText').textContent = text + (queue.length ? ` (còn ${queue.length} tệp chờ)` : '');
  $('jobClose').hidden = !kind;
  $('jobBar').hidden = pct === null;
  $('jobBar').classList.toggle('wait', pct === -1);
  $('jobBar').firstChild.style.width = Math.max(pct || 0, 0) + '%';
}
$('jobClose').onclick = () => { closedJob = JSON.stringify(state.job); drawJob(); };

const working = () => !!(uploading || (state.job && state.job.state === 'running'));

function draw() {
  const i = state.info || {};
  $('lamp').className = 'lamp' + (state.connecting || working() ? ' busy' : state.connected ? ' on' : '');
  $('status').textContent = state.connecting ? 'Đang kết nối, chọn Cho phép nếu TV hỏi' : state.connected ? i.model || 'Đã kết nối' : 'Chưa kết nối';
  $('scan').disabled = state.scanning; $('scan').textContent = state.scanning ? 'Đang tìm' : 'Tìm TV';
  const saved = Object.values(state.saved || {});
  const others = [...new Set([...saved.map(t => t.host), ...(state.found || [])])].filter(ip => !state.connected || ip !== state.host);
  $('found').replaceChildren(...others.map(ip => {
    const tv = saved.find(t => t.host === ip);
    return el('button', {textContent: tv && tv.model ? `${tv.model} (${ip})` : ip, onclick: () => connect(ip)});
  }));
  if (state.sleep_at) $('timerNote').textContent = `TV sẽ ngủ lúc ${new Date(state.sleep_at * 1000).toLocaleTimeString('vi-VN', {hour: '2-digit', minute: '2-digit'})}. Giữ cửa sổ này mở.`;
  else { $('timerNote').textContent = 'Hẹn giờ chạy trên máy tính: giữ cửa sổ này mở.'; $('timer').value = '0'; }
  all('[data-key],[data-act],[data-screen],#installUrl,#usage,#volume,#timeout,#timer,#dockSave,#themeReset,#dnsForm button,#install,#shoot,#record,#reboot,#loadLog,#mkdir,#filePick').forEach(b => b.disabled = !state.connected);

  $('model').textContent = i.model || 'TV của bạn';
  const hours = i.uptime ? `, đã bật ${Math.floor(i.uptime / 3600)} giờ ${Math.floor(i.uptime % 3600 / 60)} phút` : '';
  $('about').textContent = state.connected ? `Android ${i.android} (SDK ${i.sdk}), bo mạch ${i.board}, ${i.screen || ''}, ${state.host}${hours}` : 'Kết nối để xem thông tin.';
  if (i.total) { $('disk').value = 1 - i.free / i.total; $('diskText').textContent = `còn ${size(i.free)} / ${size(i.total)}`; }
  if (i.ram_total) $('ramText').textContent = `${size(i.ram_total - i.ram_free)} / ${size(i.ram_total)}`;
  $('heroBig').textContent = state.connected ? (i.front === 'com.gathin.tvhome' ? 'Màn hình chính' : i.front ? nice(i.front) : i.model) : 'Chưa kết nối';
  $('heroSmall').textContent = state.connected ? 'đang mở trên TV' : 'Bấm Tìm TV hoặc nhập địa chỉ IP';
  if (!state.connected) { $('heroShot').hidden = $('bigShot').hidden = true; $('shotNote').hidden = false; ram = []; }
  $('heroText').hidden = !$('heroShot').hidden;
  drawJob();
  drawApps();
}

function drawApps() {
  const q = $('search').value.trim().toLowerCase();
  const apps = state.apps.filter(a => (tab === 'off') === a.disabled && (a.package + ' ' + nice(a.package)).toLowerCase().includes(q));
  const systemOff = tab === 'off' ? (state.systemOff || []).filter(p => !state.apps.some(a => a.package === p) && p.includes(q)) : [];
  const front = state.info && state.info.front;
  const usage = state.usage || {}, by = $('sort').value;
  apps.sort((a, b) => by === 'name' ? nice(a.package).localeCompare(nice(b.package), 'vi')
    : ((usage[b.package] || {})[by] || 0) - ((usage[a.package] || {})[by] || 0));
  const key = JSON.stringify([apps, systemOff, front, working(), tab, usage, apps.map(a => nice(a.package))]);
  if (key === appKey) return;
  appKey = key;
  $('appCount').textContent = state.apps.length ? `${state.apps.length} ứng dụng` : 'Ứng dụng';
  const cards = apps.map(a => {
    const p = a.package, name = nice(p);
    const hue = [...p].reduce((h, c) => (h * 31 + c.charCodeAt(0)) % 360, 0);
    const real = state.details && state.details[p];
    const icon = real && real.icon ? el('img', {className: 'icon', alt: '', src: 'data:image/png;base64,' + real.icon})
      : el('span', {className: 'icon', textContent: name[0]});
    if (!(real && real.icon)) icon.style.background = `hsl(${hue} 48% 42%)`;
    const used = usage[p];
    const about = [front === p ? 'Đang mở' : p];
    if (used && used.size) about.push(size(used.size));
    if (used && used.ram) about.push('RAM ' + size(used.ram));
    const button = (label, work, cls = '') => el('button', {textContent: label, className: cls, disabled: working(), onclick: work});
    const actions = [];
    if (a.disabled) actions.push(button('Bật lại', () => act('enable', {package: p}, `Đã bật ${name}`)));
    else {
      actions.push(button('Mở', () => act('launch', {package: p}, `Đã mở ${name}`), 'primary'));
      if (p !== 'com.gathin.tvhome') actions.push(button('Buộc dừng', () => act('stop', {package: p}, `Đã dừng ${name}`)));
    }
    actions.push(button('Sao lưu APK', () => api('backup', {package: p})));
    if (a.removable) {
      if (!a.disabled) actions.push(button('Tắt', async () => await ask(`Tắt ${name}?`, 'Ứng dụng biến mất khỏi TV cho tới khi bạn bật lại. Dữ liệu được giữ.', 'Tắt ứng dụng') && act('disable', {package: p}, `Đã tắt ${name}`)));
      actions.push(button('Xóa dữ liệu', async () => await ask(`Xóa dữ liệu của ${name}?`, 'Mất đăng nhập và cài đặt của ứng dụng này. Không hoàn tác được.', 'Xóa dữ liệu') && act('clear', {package: p}, `Đã xóa dữ liệu ${name}`), 'danger'));
      actions.push(button('Gỡ', async () => await ask(`Gỡ ${name}?`, 'Ứng dụng và dữ liệu của nó bị xóa khỏi TV. Không hoàn tác được.', 'Gỡ ứng dụng') && api('uninstall', {package: p}), 'danger'));
    }
    return el('article', {className: 'card app' + (seen && !seen.has(p) ? ' new' : '') + (front === p ? ' open' : '')},
      el('div', {className: 'row'}, icon, el('span', {className: 'name'}, el('b', {textContent: name}),
        el('small', {className: 'dim', textContent: about[0], title: p}),
        ...(about.length > 1 ? [el('small', {className: 'dim', textContent: about.slice(1).join(', ')})] : []))),
      el('div', {className: 'row'}, ...actions));
  });
  for (const p of systemOff) cards.push(el('article', {className: 'card app'},
    el('span', {className: 'name'}, el('b', {textContent: nice(p)}), el('small', {className: 'dim', textContent: p, title: p})),
    el('div', {className: 'row'}, el('button', {textContent: 'Bật lại', onclick: async () => {
      if (await ask(`Bật lại ${p}?`, 'Gói của hãng đã được tắt trước đó. Bật lại có thể làm quảng cáo hoặc màn hình chính cũ xuất hiện.', 'Bật lại') && await act('enable', {package: p}, 'Đã bật lại')) loadOff();
    }}))));
  if (!cards.length) cards.push(el('p', {className: 'dim', textContent: !state.connected ? 'Kết nối TV để xem ứng dụng.' : tab === 'off' ? 'Không có ứng dụng nào đang tắt.' : 'Không có ứng dụng nào khớp.'}));
  $('appGrid').replaceChildren(...cards);
  if (state.apps.length) seen = new Set(state.apps.map(a => a.package));
}
async function loadOff() {
  if (!state.connected) return;
  const answer = await api('disabled');
  if (answer) { state.systemOff = answer.result; appKey = ''; drawApps(); }
}

/* ---------- files ---------- */
async function openFolder(path) {
  if (!state.connected) return;
  const answer = await api('files', {path});
  if (!answer) return;
  folder = answer.result.path;
  const parts = folder.split('/').filter(Boolean);
  $('crumbs').replaceChildren(...parts.map((part, n) => el('button', {textContent: n ? part : 'Bộ nhớ TV', onclick: () => openFolder('/' + parts.slice(0, n + 1).join('/'))})));
  const rows = answer.result.entries.map(f => {
    const path = `${folder}/${f.name}`;
    const li = el('li', {},
      el('span', {textContent: f.folder ? '📁' : '📄'}),
      el('span', {className: 'name'}, f.folder ? el('button', {className: 'open', textContent: f.name, onclick: () => openFolder(path)}) : el('b', {textContent: f.name}),
        el('small', {className: 'dim', textContent: f.folder ? f.time : `${size(f.size)}, ${f.time}`})));
    if (!f.folder) li.append(el('button', {textContent: 'Tải về', onclick: () => api('download', {path})}));
    li.append(el('button', {textContent: 'Xóa', className: 'danger', onclick: async () => {
      if (await ask(`Xóa ${f.name}?`, f.folder ? 'Cả thư mục và mọi thứ bên trong bị xóa khỏi TV. Không hoàn tác được.' : 'Tệp bị xóa khỏi TV. Không hoàn tác được.', 'Xóa')
        && await act('delete', {path}, 'Đã xóa')) openFolder(folder);
    }}));
    return li;
  });
  if (!rows.length) rows.push(el('li', {className: 'dim', textContent: 'Thư mục trống.'}));
  $('fileList').replaceChildren(...rows);
}
$('mkdir').onclick = async () => {
  const name = await ask('Thư mục mới', `Tạo trong ${folder}`, 'Tạo', '');
  if (name && await act('mkdir', {path: folder, name}, 'Đã tạo')) openFolder(folder);
};

/* ---------- the TV's screen ---------- */
let grabbing = false;
async function grab(quiet) {
  if (grabbing || !state.connected || working()) return;
  grabbing = true;
  try {
    const r = await fetch('/screen.png', {headers: {'X-Token': token}});
    if (r.ok) {
      const url = URL.createObjectURL(await r.blob());
      for (const img of [$('heroShot'), $('bigShot')]) {
        const old = img.src; img.src = url; img.hidden = false;
        if (old.startsWith('blob:')) setTimeout(() => URL.revokeObjectURL(old), 1000);
      }
      $('heroText').hidden = true; $('shotNote').hidden = true;
    } else if (!quiet) toast((await r.json()).error, true);
  } catch {} finally { grabbing = false; }
}
function screenLoop() {
  const wanted = !document.hidden && ((page === 'home' && $('mirror').checked) || (page === 'screen' && $('live').checked));
  (wanted ? grab(true) : Promise.resolve()).finally(() => setTimeout(screenLoop, page === 'screen' ? 700 : 2500));
}
$('mirror').onchange = () => { if (!$('mirror').checked) { $('heroShot').hidden = true; $('heroText').hidden = false; } };
$('shoot').onclick = async () => {
  const answer = await api('savescreen');
  if (answer) { toast('Đã lưu ' + answer.result); grab(); }
};
$('record').onclick = () => api('record', {seconds: $('seconds').value});

/* ---------- customise ---------- */
let dock = [];
async function loadCustom() {
  const themes = await api('themes');
  if (themes) $('themes').replaceChildren(...themes.result.map(t => el('button', {disabled: !state.connected, onclick: async () => {
    if (await ask(`Đổi sang ${t.name}?`, 'Màn hình chính của TV khởi động lại với giao diện mới. Hình nền đang dùng được thay, dock giữ nguyên.', 'Áp dụng')) api('theme', {name: t.name});
  }}, ...(t.picture ? [el('img', {loading: 'lazy', alt: '', src: `/theme.jpg?name=${encodeURIComponent(t.name)}&t=${token}`})] : []), el('span', {textContent: t.name}))));
  if (!state.connected) return;
  const s = await api('settings');
  if (s) {
    const v = s.result;
    if (v.max) { $('volume').max = v.max; $('volume').value = v.volume; $('volumeText').textContent = v.volume; }
    $('timeout').value = String(v.timeout);
    $('dnsMode').value = v.dns_mode === 'off' || v.dns_mode === 'hostname' ? v.dns_mode : 'opportunistic';
    $('dnsHost').value = v.dns_host;
  }
  const d = await api('dock');
  if (d) { dock = d.result; drawDock(); }
}
function drawDock() {
  const small = (label, title, work) => el('button', {type: 'button', textContent: label, title, onclick: () => { work(); drawDock(); }});
  $('dock').replaceChildren(...dock.map((p, n) => el('span', {className: 'slot'}, el('b', {textContent: nice(p), title: p}),
    small('◀', 'Sang trái', () => { if (n) [dock[n - 1], dock[n]] = [dock[n], dock[n - 1]]; }),
    small('▶', 'Sang phải', () => { if (n < dock.length - 1) [dock[n + 1], dock[n]] = [dock[n], dock[n + 1]]; }),
    small('✕', 'Bỏ khỏi dock', () => dock.splice(n, 1)))));
  if (!dock.length) $('dock').append(el('span', {className: 'dim', textContent: 'Chưa đặt riêng: TV đang dùng dock mặc định của bản build.'}));
  const free = state.apps.filter(a => !a.disabled && a.package !== 'com.gathin.tvhome' && !dock.includes(a.package));
  $('dockAdd').replaceChildren(el('option', {value: '', textContent: 'Chọn ứng dụng'}), ...free.map(a => el('option', {value: a.package, textContent: nice(a.package)})));
  $('dockSave').disabled = !state.connected || !dock.length;
}
$('dockAdd').onchange = () => { if ($('dockAdd').value && dock.length < 8) dock.push($('dockAdd').value); drawDock(); };
$('dockSave').onclick = () => act('setdock', {apps: dock}, 'Đã lưu dock');
$('themeReset').onclick = async () => await ask('Về giao diện gốc?', 'Xóa theme và hình nền hiện tại trên TV. Dock giữ nguyên.', 'Về gốc') && api('theme', {name: ''});
$('volume').oninput = () => $('volumeText').textContent = $('volume').value;
$('volume').onchange = () => api('volume', {value: $('volume').value});
$('timeout').onchange = () => $('timeout').value && act('timeout', {value: $('timeout').value}, 'Đã đổi');
$('timer').onchange = () => act('timer', {minutes: $('timer').value}, $('timer').value === '0' ? 'Đã tắt hẹn giờ' : 'Đã hẹn giờ');
$('dnsForm').onsubmit = e => { e.preventDefault(); act('dns', {mode: $('dnsMode').value, host: $('dnsHost').value.trim()}, 'Đã đổi DNS'); };
$('usage').onclick = async () => {
  toast('Đang đọc dung lượng…');
  const a = await api('usage');
  if (a) { state.usage = a.result; if ($('sort').value === 'name') $('sort').value = 'size'; drawApps(); }
};
$('sort').onchange = () => state.usage || $('sort').value === 'name' ? drawApps() : $('usage').click();
$('installUrl').onclick = async () => {
  const url = await ask('Cài từ link', 'Dán liên kết trực tiếp tới tệp .apk. Chỉ dùng nguồn bạn tin cậy.', 'Tải và cài', '');
  if (url) api('install_url', {url});
};

/* touching the picture: a short press is a tap, a drag is a swipe */
let pressed = null;
function spot(e) {
  const img = $('bigShot'), box = img.getBoundingClientRect();
  const scale = Math.min(box.width / img.naturalWidth, box.height / img.naturalHeight);
  const w = img.naturalWidth * scale, h = img.naturalHeight * scale;
  const x = (e.clientX - box.left - (box.width - w) / 2) / w, y = (e.clientY - box.top - (box.height - h) / 2) / h;
  return x >= 0 && x <= 1 && y >= 0 && y <= 1 ? {x, y} : null;
}
$('bigShot').draggable = false;
$('bigShot').onpointerdown = e => { pressed = $('touch').checked ? spot(e) : null; };
$('bigShot').onpointerup = async e => {
  const end = pressed && spot(e);
  if (!end) return;
  const moved = Math.hypot(end.x - pressed.x, end.y - pressed.y) > .03;
  await api('tap', moved ? {...pressed, x2: end.x, y2: end.y} : pressed);
  pressed = null;
  setTimeout(() => grab(true), 500);
};
$('touch').onchange = () => { $('bigShot').classList.toggle('touch', $('touch').checked); if ($('touch').checked) { $('live').checked = true; } };

/* ---------- wiring ---------- */
function show(name) {
  page = name;
  all('nav [data-page]').forEach(b => b.classList.toggle('on', b.dataset.page === name));
  all('section').forEach(s => s.hidden = s.id !== 'page-' + name);
  if (name === 'files') openFolder(folder);
  if (name === 'custom') loadCustom();
}
all('nav [data-page]').forEach(b => b.onclick = () => show(b.dataset.page));
all('[data-tab]').forEach(b => b.onclick = () => {
  tab = b.dataset.tab; all('[data-tab]').forEach(x => x.classList.toggle('on', x === b));
  appKey = ''; drawApps(); if (tab === 'off') loadOff();
});
$('digits').replaceChildren(...[1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map(n => { const b = el('button', {textContent: n}); b.dataset.key = n; return b; }));
all('[data-key]').forEach(b => b.onclick = () => api('key', {key: b.dataset.key}));
all('[data-act]').forEach(b => b.onclick = () => act(b.dataset.act, {}, b.dataset.done));
all('[data-screen]').forEach(b => b.onclick = () => act('screen', {name: b.dataset.screen}, 'Đã mở trên TV'));
const connect = ip => { $('ip').value = ip; api('connect', {host: ip}); };
$('connectForm').onsubmit = e => { e.preventDefault(); connect($('ip').value.trim()); };
$('scan').onclick = () => api('scan');
$('reveal').onclick = () => api('reveal');
$('search').oninput = drawApps;
$('textForm').onsubmit = async e => { e.preventDefault(); if (await act('text', {text: $('textInput').value}, 'Đã gõ lên TV')) $('textInput').value = ''; };
$('urlForm').onsubmit = e => { e.preventDefault(); act('url', {url: $('urlInput').value.trim()}, 'Đã mở trên TV'); };
$('install').onclick = () => $('apkFile').click();
$('apkFile').onchange = () => { send([...$('apkFile').files], 'install'); $('apkFile').value = ''; };
$('filePick').onclick = () => $('anyFile').click();
$('anyFile').onchange = () => { send([...$('anyFile').files], 'upload'); $('anyFile').value = ''; };
$('reboot').onclick = async () => await ask('Khởi động lại TV?', 'Chương trình đang xem sẽ dừng. Kết nối lại sau khoảng một phút.', 'Khởi động lại') && act('reboot', {}, 'TV đang khởi động lại');
$('loadLog').onclick = async () => { const a = await api('log'); if (a) $('log').textContent = a.result || 'Không có lỗi nào.'; };

addEventListener('keydown', e => {
  if (page !== 'remote' || $('ask').open || /INPUT|SELECT/.test(e.target.tagName) || e.ctrlKey || e.altKey) return;
  const key = {ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right', Enter: 'ok', Backspace: 'back', Escape: 'back', Home: 'home'}[e.key];
  if (key && state.connected) { e.preventDefault(); api('key', {key}); }
});
addEventListener('dragover', e => { e.preventDefault(); $('dropHint').hidden = false; $('dropHint').textContent = page === 'files' ? `Thả để chép vào ${folder}` : 'Thả tệp APK để cài'; });
addEventListener('dragleave', e => { if (!e.relatedTarget) $('dropHint').hidden = true; });
addEventListener('drop', e => { e.preventDefault(); $('dropHint').hidden = true; send([...e.dataTransfer.files], page === 'files' ? 'upload' : 'install'); });

const events = new EventSource('/events?t=' + token);
events.onmessage = e => {
  const off = state.systemOff, used = state.usage, was = state.connected;
  state = JSON.parse(e.data);
  state.systemOff = off; state.usage = used;
  if (state.host && !$('ip').value && document.activeElement !== $('ip')) $('ip').value = state.host;
  if (state.error && state.error !== draw.error) toast(state.error, true);
  draw.error = state.error;
  if (state.info.ram_total) {
    ram = [...ram, 1 - state.info.ram_free / state.info.ram_total].slice(-40);
    $('spark').firstElementChild.setAttribute('points', ram.map((v, n) => `${n * 120 / 39},${32 - v * 32}`).join(' '));
  }
  const now = state.job ? state.job.kind + state.job.state : '';
  if (now !== jobWas) {
    if (jobWas.endsWith('running') && page === 'files') openFolder(folder);
    jobWas = now;
    if (state.job && state.job.state !== 'running') setTimeout(nextUpload, 600);
  }
  draw();
  if (!was && state.connected && page === 'files') openFolder(folder);
  if (!was && state.connected && page === 'custom') loadCustom();
};
events.onerror = () => toast('Chương trình đã tắt. Hãy đóng cửa sổ và mở lại.', true);
draw();
screenLoop();
