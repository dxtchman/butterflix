// Butterflix Hub admin panel. Plain JS, no build step.
'use strict';

const app = document.getElementById('app');
const colors = [
  ['#B66CF0', '#00A4DC'], ['#E23B3B', '#FF8A3D'], ['#2BB673', '#1D8CF8'],
  ['#F7B733', '#FC4A1A'], ['#8E2DE2', '#FF6FD8'], ['#11998E', '#38EF7D'],
];
const pages = [
  ['dashboard', 'Dashboard', '◎'],
  ['people', 'People', '☺'],
  ['devices', 'Devices', '▣'],
  ['sync', 'Watch sync', '⇄'],
  ['activity', 'Activity', '≡'],
  ['settings', 'Settings', '⚙'],
];
let state = { status: null, hub: { name: 'Butterflix Hub' } };

const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

async function api(path, { method = 'GET', body } = {}) {
  const res = await fetch(path, {
    method,
    headers: body ? { 'content-type': 'application/json' } : {},
    body: body ? JSON.stringify(body) : undefined,
    credentials: 'same-origin',
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && !path.includes('/login') && !path.includes('/password')) {
    return boot();
  }
  if (!res.ok) throw new Error(data.error || `Hub answered ${res.status}`);
  return data;
}

function toast(text) {
  const t = document.createElement('div');
  t.className = 'toast';
  t.textContent = text;
  document.body.appendChild(t);
  setTimeout(() => t.remove(), 2600);
}

function ago(ms) {
  if (!ms) return 'never';
  const s = Math.round((Date.now() - ms) / 1000);
  if (s < 0) return `in ${fmtSpan(-s)}`;
  if (s < 45) return 'just now';
  return `${fmtSpan(s)} ago`;
}
function fmtSpan(s) {
  if (s < 3600) return `${Math.max(1, Math.round(s / 60))} min`;
  if (s < 86400) return `${Math.round(s / 3600)} h`;
  return `${Math.round(s / 86400)} d`;
}
function avatar(p) {
  const [a, b] = colors[(p.color || 0) % colors.length];
  return `<div class="avatar" style="background:linear-gradient(135deg,${a},${b})">${esc((p.name || '?').trim()[0] || '?').toUpperCase()}</div>`;
}

// ------------------------------------------------------------- auth screens

async function boot() {
  try {
    const s = await (await fetch('/api/admin/state', { credentials: 'same-origin' })).json();
    state.hub = s.hub;
    document.title = s.hub.name;
    if (s.needsSetup) return setup();
    if (!s.signedIn) return login();
    route();
  } catch (e) {
    app.innerHTML = `<div class="center"><div class="auth"><div class="wordmark">Butterflix<small>Hub</small></div>
      <h1>Can't reach the Hub</h1><p>${esc(e.message)}</p></div></div>`;
  }
}

function authCard(title, text, fields, submit, onSubmit) {
  app.innerHTML = `<div class="center"><form class="auth" id="f">
    <div class="wordmark">Butterflix<small>Hub</small></div>
    <h1>${title}</h1><p>${text}</p>${fields}
    <div style="margin-top:22px"><button class="btn" type="submit">${submit}</button></div>
    <div class="error" id="err"></div></form></div>`;
  const f = document.getElementById('f');
  f.querySelector('input')?.focus();
  f.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const btn = f.querySelector('button');
    btn.disabled = true;
    try {
      await onSubmit(new FormData(f));
      route();
    } catch (e) {
      document.getElementById('err').textContent = e.message;
      btn.disabled = false;
    }
  });
}

function setup() {
  authCard(
    'Set up your Hub',
    'Choose a name and an admin password. The password protects this panel; Butterflix apps pair with one-time codes instead.',
    `<label>Hub name</label><input type="text" name="name" value="Butterflix Hub" maxlength="40">
     <label>Admin password</label><input type="password" name="password" minlength="8" required autocomplete="new-password">
     <label>Repeat password</label><input type="password" name="again" minlength="8" required autocomplete="new-password">`,
    'Create',
    async (d) => {
      if (d.get('password') !== d.get('again')) throw new Error("The passwords don't match.");
      await api('/api/admin/setup', { method: 'POST', body: { name: d.get('name'), password: d.get('password') } });
    },
  );
}

function login() {
  authCard(
    esc(state.hub.name),
    'Sign in to the admin panel.',
    `<label>Admin password</label><input type="password" name="password" required autocomplete="current-password">`,
    'Sign in',
    async (d) => api('/api/admin/login', { method: 'POST', body: { password: d.get('password') } }),
  );
}

// -------------------------------------------------------------------- shell

function route() {
  const page = (location.hash.replace('#/', '') || 'dashboard').split('?')[0];
  shell(pages.some((p) => p[0] === page) ? page : 'dashboard');
}
window.addEventListener('hashchange', route);

async function shell(page) {
  app.innerHTML = `<div class="shell"><nav>
      <div class="wordmark">Butterflix<small>${esc(state.hub.name)}</small></div>
      ${pages.map(([id, label, ico]) => `<a href="#/${id}" class="${id === page ? 'on' : ''}"><span class="ico">${ico}</span>${label}</a>`).join('')}
      <div class="spacer"></div>
      <a href="#" id="logout"><span class="ico">⏻</span>Sign out</a>
    </nav><main id="main"><div class="spinner"></div></main></div>`;
  document.getElementById('logout').onclick = async (e) => {
    e.preventDefault();
    await api('/api/admin/logout', { method: 'POST' });
    boot();
  };
  const main = document.getElementById('main');
  try {
    if (['dashboard', 'people', 'devices', 'sync'].includes(page)) state.status = await api('/api/admin/status');
    await views[page](main);
  } catch (e) {
    main.innerHTML = `<h2>Something went wrong</h2><p class="sub">${esc(e.message)}</p>`;
  }
}

// -------------------------------------------------------------------- views

const views = {
  async dashboard(main) {
    const s = state.status;
    const okCount = s.servers.filter((x) => x.ok).length;
    main.innerHTML = `<h2>Dashboard</h2>
      <p class="sub">${esc(s.hub.name)} · version ${esc(s.hub.version)} · up ${fmtSpan(s.uptimeSeconds)}</p>
      <div class="grid">
        <div class="card"><h3>Servers</h3>
          <div class="big">${okCount}<span class="hint"> / ${s.servers.length} online</span></div>
          ${serversList(s.servers)}</div>
        <div class="card"><h3>People</h3>
          ${s.people.length ? s.people.map((p) => `<div class="row">${avatar(p)}<div class="grow">
            <div class="title">${esc(p.name)}${p.kids ? '<span class="pill">Kids</span>' : ''}${p.private ? '<span class="pill">Private</span>' : ''}</div>
            <div class="meta">${p.servers.map((x) => esc(x.server)).join(' · ') || 'No servers'}</div></div></div>`).join('')
            : '<div class="empty">No profiles shared yet. In Butterflix: Settings → Butterflix Hub → Share profiles.</div>'}</div>
        <div class="card"><h3>Watch sync</h3>
          <div class="big">${s.sync.enabled ? (s.sync.lastChanges || 0) : 'Off'}<span class="hint">${s.sync.enabled ? ' changes last run' : ''}</span></div>
          <div class="row"><div class="grow"><div class="meta">Last run ${ago(s.sync.lastRun)} · next ${s.sync.nextRun ? ago(s.sync.nextRun) : '—'}</div></div>
          <button class="btn small soft" id="run">Run now</button></div></div>
        <div class="card"><h3>Watch Together</h3>
          ${s.rooms.length ? s.rooms.map((r) => `<div class="row"><div class="dot ok"></div><div class="grow">
            <div class="title">${esc(r.title || 'Untitled')}<span class="pill">${esc(r.code)}</span></div>
            <div class="meta">${r.members.map(esc).join(', ')}</div></div></div>`).join('')
            : '<div class="empty">Nobody is watching together right now.</div>'}</div>
        <div class="card"><h3>Devices</h3>
          <div class="big">${s.devices.length}<span class="hint"> paired</span></div>
          <div class="row"><div class="grow"><div class="meta">${s.devices.slice(0, 3).map((d) => esc(d.name)).join(' · ') || 'None yet'}</div></div>
          <a class="btn small" href="#/devices">Pair a device</a></div></div>
      </div>`;
    document.getElementById('run').onclick = runSync;
  },

  async people(main) {
    const s = state.status;
    main.innerHTML = `<h2>People</h2>
      <p class="sub">Profiles shared from Butterflix apps. Each person's servers are kept in step by Watch sync, and newly paired devices get everyone's profiles.</p>
      <div class="card">${s.people.length ? s.people.map((p) => `<div class="row">${avatar(p)}<div class="grow">
        <div class="title">${esc(p.name)}${p.kids ? '<span class="pill">Kids</span>' : ''}${p.private ? '<span class="pill">Private</span>' : ''}</div>
        <div class="meta">${p.servers.map((x) => `${esc(x.server)} as ${esc(x.user)}`).join(' · ') || 'No servers'}</div></div>
        <button class="btn danger" data-person="${esc(p.id)}">Remove</button></div>`).join('')
        : '<div class="empty">No profiles shared yet. In Butterflix: Settings → Butterflix Hub → Share profiles.</div>'}</div>`;
    main.querySelectorAll('[data-person]').forEach((b) => (b.onclick = async () => {
      if (!confirm('Remove this person from the Hub? Their profile stays on their devices.')) return;
      await api(`/api/admin/people/${encodeURIComponent(b.dataset.person)}`, { method: 'DELETE' });
      toast('Removed');
      route();
    }));
  },

  async devices(main) {
    const s = state.status;
    main.innerHTML = `<h2>Devices</h2>
      <p class="sub">Phones, TVs and computers running Butterflix that are paired with this Hub.</p>
      <div class="grid">
        <div class="card"><h3>Pair a device</h3>
          <p class="hint">In Butterflix open Settings → Butterflix Hub, enter this Hub's address and the code below.</p>
          <div id="pair"><button class="btn" id="newcode">Show a pairing code</button></div></div>
        <div class="card"><h3>Paired</h3>
          ${s.devices.length ? s.devices.map((d) => `<div class="row"><div class="grow">
            <div class="title">${esc(d.name)}<span class="pill">${esc(d.platform || '?')}</span></div>
            <div class="meta">Last seen ${ago(d.lastSeen)} · paired ${ago(d.created)}</div></div>
            <button class="btn danger" data-device="${esc(d.id)}">Unpair</button></div>`).join('')
            : '<div class="empty">No devices yet.</div>'}</div>
      </div>`;
    document.getElementById('newcode').onclick = async () => {
      const r = await api('/api/admin/pairing', { method: 'POST' });
      const until = Date.now() + r.expiresInSeconds * 1000;
      const box = document.getElementById('pair');
      const tick = () => {
        const left = Math.max(0, Math.round((until - Date.now()) / 1000));
        box.innerHTML = left > 0
          ? `<div class="code">${esc(r.code)}</div><p class="hint" style="text-align:center">Expires in ${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')} · works once</p>`
          : '<p class="hint">That code expired.</p><button class="btn" id="newcode2">New code</button>';
        if (left > 0) setTimeout(tick, 1000);
        else document.getElementById('newcode2').onclick = () => views.devices(main);
      };
      tick();
    };
    main.querySelectorAll('[data-device]').forEach((b) => (b.onclick = async () => {
      if (!confirm('Unpair this device? It will need a new code to connect again.')) return;
      await api(`/api/admin/devices/${encodeURIComponent(b.dataset.device)}`, { method: 'DELETE' });
      toast('Unpaired');
      route();
    }));
  },

  async sync(main) {
    const s = state.status.sync;
    const { events } = await api('/api/admin/events?kind=sync');
    main.innerHTML = `<h2>Watch sync</h2>
      <p class="sub">Keeps "watched" and resume points the same on each person's servers, whichever app they watched in.</p>
      <div class="card" style="margin-bottom:18px">
        <div class="toolbar">
          <label class="switch" style="margin:0"><input type="checkbox" id="en" ${s.enabled ? 'checked' : ''}> Sync automatically</label>
          <span class="hint">every</span>
          <select id="iv" style="width:auto">${[5, 15, 30, 60, 180].map((m) => `<option value="${m}" ${m === s.intervalMinutes ? 'selected' : ''}>${m < 60 ? `${m} minutes` : `${m / 60} hour${m > 60 ? 's' : ''}`}</option>`).join('')}</select>
          <span style="flex:1"></span>
          <button class="btn" id="run">Run now</button>
        </div>
        <div class="hint">Last run ${ago(s.lastRun)}${s.enabled && s.nextRun ? ` · next ${ago(s.nextRun)}` : ''}</div>
      </div>
      <div class="card log"><h3>Recent changes</h3>${logRows(events)}</div>`;
    const save = () => api('/api/admin/sync', {
      method: 'PUT',
      body: { enabled: document.getElementById('en').checked, intervalMinutes: Number(document.getElementById('iv').value) },
    }).then(() => toast('Saved'));
    document.getElementById('en').onchange = save;
    document.getElementById('iv').onchange = save;
    document.getElementById('run').onclick = runSync;
  },

  async activity(main) {
    const { events } = await api('/api/admin/events');
    main.innerHTML = `<h2>Activity</h2><p class="sub">Everything the Hub did recently.</p>
      <div class="card log">${logRows(events)}</div>`;
  },

  async settings(main) {
    main.innerHTML = `<h2>Settings</h2><p class="sub">${esc(state.hub.name)} · version ${esc(state.hub.version)}</p>
      <div class="grid"><form class="card" id="pw"><h3>Admin password</h3>
        <label>Current password</label><input type="password" name="current" required autocomplete="current-password">
        <label>New password</label><input type="password" name="password" minlength="8" required autocomplete="new-password">
        <div style="margin-top:18px"><button class="btn" type="submit">Change password</button></div>
        <div class="error" id="err"></div></form>
      <div class="card"><h3>Address</h3>
        <p class="hint">Butterflix apps connect to <b>${esc(location.origin)}</b>. The Hub listens on this computer only;
        phones and TVs reach it once it is published through your tunnel.</p></div></div>`;
    document.getElementById('pw').onsubmit = async (e) => {
      e.preventDefault();
      const d = new FormData(e.target);
      try {
        await api('/api/admin/password', { method: 'POST', body: { current: d.get('current'), password: d.get('password') } });
        e.target.reset();
        toast('Password changed');
      } catch (err) {
        document.getElementById('err').textContent = err.message;
      }
    };
  },
};

function serversList(servers) {
  if (!servers.length) return '<div class="empty">No servers yet: they appear once a Butterflix app shares its profiles.</div>';
  return servers.map((x) => `<div class="row"><div class="dot ${x.ok ? 'ok' : 'bad'}"></div><div class="grow">
    <div class="title">${esc(x.name)}<span class="pill">${esc(x.kind)}</span></div>
    <div class="meta">${x.ok ? `${x.libraries} libraries · ${x.ms} ms` : esc(x.error)}</div></div></div>`).join('');
}

function logRows(events) {
  if (!events.length) return '<div class="empty">Nothing yet.</div>';
  return events.map((e) => `<div class="row"><time>${new Date(e.at).toLocaleString()}</time>
    <span class="kind ${e.kind === 'error' ? 'error' : ''}">${esc(e.kind)}</span>
    <div class="grow">${esc(e.message)}</div></div>`).join('');
}

async function runSync() {
  const btn = document.getElementById('run');
  if (btn) { btn.disabled = true; btn.textContent = 'Syncing…'; }
  try {
    const r = await api('/api/admin/sync/run', { method: 'POST' });
    toast(r.changes ? `Updated ${r.changes} item(s)` : 'Everything already matched');
  } catch (e) {
    toast(e.message);
  }
  route();
}

boot();
