"use strict";
const $ = id => document.getElementById(id);
const t = key => Object.hasOwn(words, key) ? words[key].split("|")[$("lang").selectedIndex] : key;
const fmt = ms => ms == null ? "—" : (ms / 1000).toFixed(2) + " s";
const pct = x => x == null ? "—" : (100 * x).toFixed(1) + "%";
const level = () => $("limit").value;
function action(name) {
  if ($("dataset").value === "Local") return name;
  return t(name === "run" ? "runAction" : name);
}
let items = [], selected = [], detail = null, index = 0, playId = 0;
let serial = 0, batchId = 0, position = 0, lastTick = 0;

async function request(url, body) {
  const reply = await fetch(url, body ? {
    method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)
  } : {});
  if (!reply.ok) throw Error(reply.status);
  return reply.json();
}

function choose(id, values, label = t, preferred = $(id).value) {
  const options = [...new Set(values)].map(key => new Option(label(key), key));
  $(id).replaceChildren(...options);
  if (values.includes(preferred)) $(id).value = preferred;
}

function result(row, model = "neural") {
  if (row.label === "unknown" || !row.windows) return "NA";
  const hit = row[model].events[level()].some(([ts]) => row.onset_ms == null ||
    (ts >= row.onset_ms && ts <= (row.end_ms ?? row.onset_ms) + 2500));
  return row.label === "fall" ? (hit ? "TP" : "FN") : (hit ? "FP" : "TN");
}

function filter(reset = false, preferred = $("item").value) {
  choose("dataset", items.map(r => r.dataset));
  const ds = $("dataset").value;
  const source = items.filter(r => r.dataset === ds);
  choose("profile", source.map(r => r.profile));
  const subset = source.filter(r => r.profile === $("profile").value);
  for (const id of ["activity", "subject"]) {
    choose(id, ["", ...subset.map(r => r[id])],
      k => !k ? t("all") : id === "activity" ? action(k) : k, reset ? "" : $(id).value);
  }
  choose("result", ["", "TP", "FN", "FP", "TN", "NA"], k => t(k || "all"), reset ? "" : $("result").value);
  selected = subset.filter(row => ["activity", "subject", "result"].every(key =>
    !$(key).value || $(key).value === (key === "result" ? result(row) : row[key])));
  const options = selected.map((r,i) => new Option(
    (i+1) + " / " + selected.length + "   ·   " + action(r.activity) + "   ·   " +
    r.subject + "   ·   " + t(r.label) + "   ·   " + t(result(r)), r.id));
  $("item").replaceChildren(...options);
  if (selected.some(r => r.id === preferred)) $("item").value = preferred;
  else if (!preferred && ds === "UMAFall") {
    const example = selected.find(r => r.activity === "forwardFall" && result(r) === "TP");
    if (example) $("item").value = example.id;
  }
  $("method").textContent = t(({Synthetic:"simNote", UMAFall:"umaNote", IPqM:"chestNote", Local:"localNote"})[ds]);
  $("count").textContent = selected.length;
  load();
  batch();
}

async function batch() {
  const current = ++batchId;
  $("rows").replaceChildren();
  $("run").disabled = true;
  if (!selected.length) return;
  try {
    const metrics = await request("/batch", {ids:selected.map(r => r.id)});
    if (current !== batchId) return;
    const line = (values, tag) => {
      const tr = document.createElement("tr");
      for (const v of values) {
        const cell = document.createElement(tag);
        cell.textContent = v;
        tr.append(cell);
      }
      return tr;
    };
    $("head").replaceChildren(line(["activity","sensors","model","excluded","TP","FN","FP","TN","recall","precision",
      "specificity","F1","latency","rate"].map(k => k.length === 2 ? k : t(k)), "th"));
    for (const m of metrics) {
      if (m.group === "subject" || m.threshold !== level()) continue;
      $("rows").append(line([m.group === "all" ? t("all") : action(m.value), m.sensors,
        m.model === "neural" ? "v" + selected[0].version : t("rule"), m.excluded, m.TP, m.FN, m.FP, m.TN,
        pct(m.recall), pct(m.precision), pct(m.specificity), pct(m.f1),
        m.median_latency_ms ?? "—", m.false_alarms_per_hour ?? "—"], "td"));
    }
  } finally { if (current === batchId) $("run").disabled = false; }
}

async function load() {
  const current = ++serial;
  stop();
  detail = null;
  $("note").textContent = selected.length ? t("loading") : t("empty");
  for (const id of ["nn","rule","axes","gyro","health","angle","state","flag","time","duration","features"])
    $(id).replaceChildren();
  for (const id of ["acc","scores"]) $(id).width = $(id).width;
  for (const id of ["prev","next","play","back","forward","seek","peak"]) $(id).disabled = true;
  if (!selected.length) return;
  const row = await request("/trace/" + $("item").value);
  if (current !== serial) return;
  detail = row;
  const hits = ["neural","rule"].map(key => fmt(row[key].events[level()][0]?.[1]));
  $("note").textContent = [row.id, t("trigger") + "  v" + row.version + " " + hits[0],
    t("rule") + " " + hits[1], row.onset_ms == null ? "" :
    t(row.anchor === "impact" ? "impact" : "anchor") + " " + fmt(row.onset_ms)].filter(Boolean).join("   ·   ");
  $("state").textContent = t(result(row));
  $("state").classList.toggle("hit", ["FP","FN"].includes(result(row)));
  $("health").textContent = [t("windows") + " " + row.windows, t("gaps") + " " + row.resets,
    t("dropped") + " " + row.dropped, t("delay") + " " + row.delay_ms + " ms"].join("  ·  ");
  $("seek").max = row.frames.length - 1;
  $("duration").textContent = fmt(row.duration_ms);
  const units = [""," g"," g²"," g","°"," g²"," g²"," g"];
  for (const [i,unit] of units.entries()) {
    const dt = document.createElement("dt"), dd = document.createElement("dd");
    dt.textContent = "f" + i + "  " + t("f" + i);
    dd.dataset.unit = unit;
    $("features").append(dt,dd);
  }
  for (const id of ["prev","next","play","back","forward","seek","peak"]) $(id).disabled = false;
  drawCharts();
  seekTime(row.neural.peak_ms || row.rule.peak_ms || row.duration_ms / 2);
}

function seekTime(ms) {
  let left = 0, right = detail.frames.length;
  while (left + 1 < right) {
    const mid = (left + right) >> 1;
    if (detail.frames[mid][0] <= ms) left = mid;
    else right = mid;
  }
  seek(left);
}

function seek(idx) {
  if (!detail) return;
  index = Math.max(0, Math.min(detail.frames.length-1, idx));
  const [ms,now,x,y,z,gyr,nn,rule,gate,f] = detail.frames[index];
  $("seek").value = index;
  $("time").textContent = fmt(ms);
  $("axes").textContent = [x,y,z,Math.hypot(x,y,z)].map(v => v.toFixed(2)).join("  /  ");
  $("gyro").textContent = gyr ? t("gyroNote") + "  " + gyr.map(v => v.toFixed(2)).join(" / ") + " rad/s" : "";
  $("nn").textContent = "v" + detail.version + "  " + (nn?.toFixed(3) ?? "—");
  $("rule").textContent = t("rule") + " " + (rule?.toFixed(3) ?? "—");
  const event = ["neural","rule"].some(k => detail[k].events[level()].some(e => e[0] === ms));
  const cooldown = detail.neural.events[level()].some(([at,callback]) =>
    ms > at && now - callback < 60000);
  $("flag").textContent = t(!f ? "warm" : event ? "hit" : cooldown ? "cooldown" : gate ? "candidate" : "normal");
  $("flag").classList.toggle("hit", event);
  $("angle").textContent = t("f4") + " " + (f ? f[4].toFixed(1) + "°" : "—");
  $("features").querySelectorAll("dd").forEach((node,i) =>
    node.textContent = f ? f[i].toFixed(3) + node.dataset.unit : "—");
  $("phone").style.transform = "rotateX(" + (Math.atan2(z,Math.hypot(x,y))*180/Math.PI - 12) +
    "deg) rotateZ(" + Math.atan2(x,y)*180/Math.PI + "deg)";
  for (const chart of charts) chart.cursor(ms);
}

function stop() {
  cancelAnimationFrame(playId);
  playId = 0;
  $("play").textContent = t("play");
}

function tick(now) {
  position += Math.min(500, now - lastTick) * parseFloat($("speed").value);
  lastTick = now;
  if (position >= detail.duration_ms) {
    if (!$("repeat").checked || !detail.duration_ms) {
      seek(detail.frames.length - 1);
      return stop();
    }
    position %= detail.duration_ms;
  }
  seekTime(position);
  playId = requestAnimationFrame(tick);
}
let charts = [];
function drawCharts() {
  if (!detail) return;
  const frames = detail.frames;
  const extent = frames.reduce((m,r) => Math.max(m,Math.hypot(r[2],r[3],r[4])), 1.5);
  const colors = ["#0065c4","#b64e00","#7342a8","#172d40"], models = ["#00685d","#aa5200"];
  charts = ["acc", "scores"].map((id, scores) => {
    const canvas = $(id), w = canvas.clientWidth, h = canvas.clientHeight, scale = devicePixelRatio;
    const image = document.createElement("canvas");
    canvas.width = image.width = w * scale;
    canvas.height = image.height = h * scale;
    const c = image.getContext("2d");
    c.scale(scale,scale);
    const max = scores ? 1 : Math.ceil(extent), min = scores ? 0 : -max;
    const x = time => 38 + (w-50) * time / Math.max(1, detail.duration_ms);
    const y = v => 12 + (max-v)/(max-min) * (h-33);
    function line(x1,y1,x2,y2,color,width=1) {
      c.beginPath(); c.strokeStyle = color; c.lineWidth = width;
      c.moveTo(x1,y1); c.lineTo(x2,y2); c.stroke();
    }
    c.font = "12px system-ui";
    c.fillStyle = "#496174";
    c.textAlign = "right";
    for (let j=0;j<=4;j++) {
      const v = min + (max-min)*j/4;
      line(38,y(v),w-12,y(v),v === 0 ? "#a7bcc9" : "#dbe4ea");
      c.fillText(String(v),31,y(v)+4);
    }
    const ticks = Math.max(2, Math.floor(w/95));
    for (let i=0;i<ticks;i++) {
      const ms = detail.duration_ms*i/ticks;
      line(x(ms),12,x(ms),h-21,"#e2eaf0");
      c.fillText((ms/1000).toFixed(1)+"s",x(ms)+16,h-4);
    }
    if (scores) {
      c.setLineDash([6,4]);
      line(38,y(+level()),w-12,y(+level()),"#8e3143",1.5);
      c.setLineDash([]);
    }
    if (detail.onset_ms != null) {
      c.fillStyle = "#5177bb1c";
      c.fillRect(x(detail.onset_ms),12,Math.max(3,x(detail.end_ms ?? detail.onset_ms)-x(detail.onset_ms)),h-33);
    }
    let previous = -100;
    for (const r of frames) {
      if (r[0]-previous > 250 && previous >= 0) {
        c.fillStyle = "#c1443926";
        c.fillRect(x(previous),12,x(r[0])-x(previous),h-33);
      }
      previous = r[0];
    }
    (scores ? models : colors).forEach((color,i) => {
      c.beginPath(); c.lineWidth = i === 3 || scores ? 2 : 1.4; c.strokeStyle = color;
      let prior = -1000;
      for (const r of frames) {
        const v = scores ? r[6+i] : i === 3 ? Math.hypot(r[2],r[3],r[4]) : r[2+i];
        if (v == null) continue;
        if (r[0]-prior > 250) c.moveTo(x(r[0]),y(v));
        else c.lineTo(x(r[0]),y(v));
        prior = r[0];
      }
      c.stroke();
    });
    if (scores) ["neural","rule"].forEach((k,i) => {
      for (const [ts] of detail[k].events[level()]) {
        line(x(ts),12,x(ts),h-21,models[i],1.5);
        c.beginPath(); c.arc(x(ts),y(+level()),4,0,Math.PI*2); c.fillStyle=models[i]; c.fill();
      }
    });
    canvas.onpointerdown = event => {
      stop();
      seekTime((event.offsetX-38)/(w-50)*detail.duration_ms);
    };
    const ctx = canvas.getContext("2d");
    return {cursor(ms) {
      ctx.clearRect(0,0,canvas.width,canvas.height);
      ctx.drawImage(image,0,0);
      ctx.fillStyle="#172d40"; ctx.fillRect(x(ms)*scale,7*scale,1.6*scale,(h-24)*scale);
    }};
  });
}

function translate() {
  document.documentElement.lang = ["zh-Hans","zh-Hant","en"][$("lang").selectedIndex];
  document.title = t("title");
  document.querySelectorAll("[data-t]").forEach(el => el.textContent = t(el.dataset.t));
  document.querySelectorAll("[data-label]").forEach(el => el.setAttribute("aria-label",t(el.dataset.label)));
  filter();
}
$("lang").onchange = translate;
for (const id of ["dataset","profile","activity","subject","result","limit"])
  $(id).onchange = () => filter(["dataset","profile"].includes(id));
$("run").onclick = batch;
$("item").onchange = load;
for (const [id,offset] of [["prev",-1],["next",1]]) $(id).onclick = () => {
  $("item").selectedIndex = ($("item").selectedIndex + offset + selected.length) % selected.length;
  load();
};
$("play").onclick = () => {
  if (playId) return stop();
  if (index === detail.frames.length-1) seek(0);
  position = detail.frames[index][0];
  lastTick = performance.now();
  $("play").textContent = t("pause");
  playId = requestAnimationFrame(tick);
};
$("back").onclick = () => { stop(); seek(index-1); };
$("forward").onclick = () => { stop(); seek(index+1); };
$("seek").oninput = () => { stop(); seek(+$("seek").value); };
$("peak").onclick = () => { stop(); seekTime(detail.neural.peak_ms); };
window.onresize = () => { if (detail) { drawCharts(); seek(index); } };
$("upload").onclick = () => { stop(); $("dialog").showModal(); };
$("close").onclick = () => $("dialog").close();
$("form").onsubmit = async event => {
  event.preventDefault();
  event.submitter.disabled = true;
  try {
    const file = $("file").files[0];
    if (file.size > 20*1024*1024) throw Error();
    const body = Object.fromEntries(new FormData($("form")));
    body.content = await file.text();
    body.continuous = $("continuous").checked;
    const key = await request("/import",body);
    items = await request("/records");
    choose("dataset",items.map(r=>r.dataset),t,"Local");
    choose("profile",items.filter(r=>r.dataset==="Local").map(r=>r.profile),t,
      items.find(r=>r.id===key).profile);
    $("dialog").close();
    $("invalid").textContent = "";
    filter(true,key);
  } catch { $("invalid").textContent = t("invalid"); }
  finally { event.submitter.disabled = false; }
};
window.onunhandledrejection = () => {
  $("error").hidden = false;
  $("error").textContent = t("error");
};
request("/records").then(rows => { items = rows; translate(); });
