const dashboardPage = r'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>TapCall · Caregiver dashboard</title><style>
:root { color-scheme: light; font: 100%/1.5 system-ui, sans-serif; color: #29332c; background: #f5f2ea; }
* { box-sizing: border-box; }
body { max-width: 66rem; margin: auto; padding: clamp(1rem, 4vw, 3rem); }
header { margin-bottom: 2rem; }
header strong { color: #226354; }
h1 { font: 500 clamp(2.4rem, 6vw, 4rem)/1.1 Georgia, serif; margin: .5rem 0; }
h2 { font-size: 1.25rem; margin: 0 0 1rem; }
main { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 1rem; }
section { padding: clamp(1rem, 3vw, 1.75rem); border: 1px solid #dedbd3; border-radius: 1rem; background: #fffcf7; }
#login { max-width: 25rem; }
label { display: block; margin-bottom: .9rem; font-weight: 550; }
input, textarea, button { font: inherit; padding: .7rem; border-radius: .5rem; }
input, textarea { display: block; width: 100%; border: 1px solid #878f88; margin-top: .3rem; }
textarea { resize: vertical; }
button { cursor: pointer; border: 0; color: white; background: #226354; }
button:disabled { opacity: .6; }
ul { list-style: none; padding: 0; margin: 0; }
li { padding: .55rem 0; border-bottom: 1px solid #e5e0d7; overflow-wrap: anywhere; }
li:last-child { border-bottom: 0; }
a { color: #226354; }
[hidden] { display: none !important; }
@media (max-width: 40rem) { main { grid-template-columns: 1fr; } }
</style><script defer src="/dashboard.js"></script></head><body><header><strong>TapCall</strong><h1>Caregiver dashboard</h1></header>
<section id="login"><form id="unlock"><label>Caregiver PIN<input id="pin" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" required></label><button>Unlock dashboard</button></form></section>
<p id="connection" role="status"></p><main hidden>
<section><h2>Live status</h2><ul id="status"></ul></section><section><h2>Contacts &amp; home buttons</h2><ul id="contacts"></ul></section>
<section><h2>SOS history</h2><ul id="sos"></ul></section><section><h2>Send a family notice</h2><form id="notice"><label>From<input id="sender" maxlength="40" required></label>
<label>Message<textarea id="message" maxlength="400" rows="3" required></textarea></label><button>Send to Senior’s Screen</button></form><p id="feedback" role="status"></p></section></main>
</body></html>''';

const dashboardScript = r'''
'use strict';
const el = selector => document.querySelector(selector);
let pin = '';
let loading = false;

function clearLists() {
  for (const id of ['status', 'contacts', 'sos']) {
    el('#' + id).replaceChildren();
  }
}

async function api(path, data) {
  const options = {headers: {'X-TapCall-Pin': pin}};
  if (data) {
    options.method = 'POST';
    options.headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(data);
  }
  const response = await fetch('/api/' + path, options);
  if (response.ok) return response.json();
  if (response.status === 401 || response.status === 429) {
    pin = '';
    clearLists();
    el('#notice').reset();
    el('main').hidden = true;
    el('#login').hidden = false;
  }
  const errors = {
    400: 'Enter a sender name and a message.',
    401: 'Check the six-digit PIN.',
    409: 'The previous notice is still on screen.',
    429: 'Too many attempts. Try again in one minute.'
  };
  throw Error(errors[response.status] || 'Request failed. Check the phone and Wi-Fi.');
}

function row(list, text) {
  const item = document.createElement('li');
  item.textContent = text;
  el('#' + list).append(item);
  return item;
}

async function refresh() {
  if (loading || !pin) return;
  loading = true;
  try {
    const status = await api('status');
    const contacts = await api('contacts');
    const events = await api('sos');
    clearLists();
    row('status', 'Call Stand · ' + (status.connected ? 'Connected' : 'Offline'));
    row('status', 'Language · ' + status.language);
    row('status', 'Theme · ' + status.theme);
    row('status', 'Elderly Lock · ' + (status.lockEnabled ? status.holdSeconds + ' seconds' : 'Off'));
    row('status', 'Home buttons · ' + status.totalButtons);
    for (const tile of contacts) {
      const number = tile.number ? ' · +' + tile.number : '';
      row('contacts', 'P' + tile.page + ' · ' + tile.slot + '　' + tile.name + number);
    }
    if (!contacts.length) row('contacts', 'No home buttons configured.');
    for (const event of events) {
      const item = row('sos', new Date(event.time).toLocaleString());
      if (event.coordinates) {
        const link = document.createElement('a');
        link.textContent = 'View map';
        link.target = '_blank';
        link.rel = 'noreferrer';
        link.href = 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(event.coordinates);
        item.append(' · ', link);
      }
    }
    if (!events.length) row('sos', 'No recent SOS events.');
    el('main').hidden = false;
    el('#login').hidden = true;
    el('#connection').textContent = '';
  } catch (error) {
    el('#connection').textContent = error.message;
  } finally {
    loading = false;
  }
}

el('#unlock').onsubmit = async event => {
  event.preventDefault();
  pin = el('#pin').value;
  el('#pin').value = '';
  await refresh();
};
el('#notice').onsubmit = async event => {
  event.preventDefault();
  const button = el('#notice button');
  button.disabled = true;
  try {
    await api('notice', {sender: el('#sender').value, message: el('#message').value});
    el('#message').value = '';
    el('#feedback').textContent = 'Notice delivered.';
  } catch (error) {
    el('#feedback').textContent = error.message;
  } finally {
    button.disabled = false;
  }
};
setInterval(() => {
  if (!document.hidden) refresh();
}, 5000);
''';
