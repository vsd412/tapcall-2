const $ = id => document.getElementById(id);
const native = window.webkit?.messageHandlers?.presentation;
const lang = navigator.language.toLowerCase();
$("lang").selectedIndex = lang.startsWith("zh") || lang.startsWith("yue")
  ? (/hant|hk|mo|tw|yue/.test(lang) ? 1 : 0) : 2;
const t = k => words[k].split("|")[$("lang").selectedIndex];
const time = i => (i / 50).toFixed(2) + " s";
const playlist = clips.map((clip,i) => {
  const button = document.createElement("button");
  const number = document.createElement("span");
  number.className = "number";
  number.textContent = String(i+1).padStart(2,"0");
  const label = document.createElement("div");
  const name = document.createElement("span");
  const source = document.createElement("small");
  label.append(name,source);
  button.append(number,label);
  button.onclick = () => select(i);
  $("cases").append(button);
  return {button,name,source};
});
let current = 0, index = 0, position = 0, hold = 0, active = false;
let draw, poses, peaks, hits, previousTick = 0, frameId = 0;
const playing = () => clips[current];
const last = () => playing().frames.length - 1;

function translate() {
  document.documentElement.lang = ["zh-Hans","zh-Hant","en"][$("lang").selectedIndex];
  document.querySelectorAll("[data-t]").forEach(el => el.textContent = t(el.dataset.t));
  document.querySelectorAll("[data-tip]").forEach(el => {
    el.title = t(el.dataset.tip);
    el.setAttribute("aria-label", el.title);
  });
  playlist.forEach(({name,source}, i) => {
    name.textContent = t(clips[i].name);
    source.textContent = t(clips[i].source);
  });
  showTitle();
  playLabel();
  resize();
}

function showTitle() {
  const clip = playing();
  $("title").textContent = t(clip.name);
  $("source").textContent = clip.source === "Synthetic" ? t("Synthetic")
    : t("casesReal") + " · " + clip.source;
  $("credit").textContent = clip.id + " · " + t("changes");
  playlist.forEach(({button}, i) => button.setAttribute("aria-pressed", String(i === current)));
}

function compare() {
  const limit = +$("threshold").value;
  document.documentElement.style.setProperty("--threshold", limit * 100 + "%");
  const frames = playing().frames;
  hits = [3,4].map(col => frames.findIndex(f => f[col] !== null && f[col] >= limit));
  peaks = [3,4].map(col => Math.max(...frames.map(f => f[col] || 0)));
}

function resize() {
  const box = document.querySelector(".perspective");
  $("phone").style.fontSize = Math.min(box.clientHeight * .395, box.clientWidth * .36) + "px";
  draw = wave(playing().frames, $("xyz").checked);
  paint(index);
}

function paint(i) {
  index = Math.max(0, Math.min(last(), i));
  const clip = playing(), frame = clip.frames[index];
  const done = index === last(), warm = frame[3] === null;
  const triggered = hits[0] >= 0 && hits[0] <= index;
  const verdict = triggered ? (clip.fall ? "detected" : "falseAlarm") :
    done ? (clip.fall ? "missed" : "clear") :
    !index && !active ? "ready" : warm ? "warm" : "waiting";
  const text = t(verdict);
  if ($("verdict").textContent !== text) $("verdict").textContent = text;
  const color = {falseAlarm:"--amber", missed:"--amber", detected:"--red", warm:"--blue"};
  document.documentElement.style.setProperty("--tone", "var(" + (color[verdict] || "--mint") + ")");
  $("time").textContent = time(index) + " / " + time(last());
  $("seek").value = index;
  $("phone").style.transform = poses[index];
  draw(index);
  for (const [j,key] of ["nn","rule"].entries()) {
    const value = done ? peaks[j] : frame[3+j];
    $(key).textContent = value === null ? "—" : value.toFixed(3);
    $(key+"Bar").style.width = (value || 0) * 100 + "%";
    const hit = hits[j] >= 0 && hits[j] <= index;
    $(key+"Alert").textContent = hit ? t("yes") : done ? t("no") : "";
    $(key+"Alert").classList.toggle("hit", hit);
  }
  const hitTime = triggered ? " · v2 " + t("at") + " " + time(hits[0]) : "";
  $("detail").textContent = warm ? t("gathering") + " · " + (index+1) + " / 150" :
    (done ? t("peakScores") : t("current")) + hitTime;
  $("caption").textContent = done || triggered ? t(clip.name+"Tip") : t(warm ? "intro" : "live");
}

function select(i) {
  current = (i + clips.length) % clips.length;
  index = position = hold = 0;
  previousTick = performance.now();
  $("seek").max = last();
  poses = rotations(playing().frames);
  compare();
  showTitle();
  resize();
  playLabel();
  if (innerWidth <= 850) playlist[current].button.scrollIntoView({inline:"nearest",block:"nearest"});
}

function playLabel() {
  $("playWord").textContent = t(active ? "pause" : index === last() ? "restart" : "play");
  $("playIcon").setAttribute("href",active ? "#stop" : "#start");
}

function pause() {
  active = false;
  cancelAnimationFrame(frameId);
  native?.postMessage("pause");
  playLabel();
}

function step(i) {
  pause();
  paint(i);
  position = index;
  hold = 0;
  playLabel();
}

function tick(now) {
  const delta = Math.max(0, Math.min(250, now - previousTick));
  previousTick = now;
  if (index < last()) {
    position += delta * parseFloat($("speed").value) / 20;
    if (Math.floor(position) !== index) paint(Math.floor(position));
  } else if ($("mode").value === "once") {
    pause();
    return;
  } else {
    hold += delta;
    if (hold >= 3000) select(current + ($("mode").value === "tour" ? 1 : 0));
  }
  frameId = requestAnimationFrame(tick);
}

function play() {
  if (active) return;
  if (index === last()) select(current);
  active = true;
  playLabel();
  native?.postMessage("play");
  previousTick = performance.now();
  frameId = requestAnimationFrame(tick);
}

function toggle() { if (active) pause(); else play(); }
function fullscreen() {
  if (native) native.postMessage("full");
  else if (document.fullscreenElement) document.exitFullscreen();
  else if (document.webkitFullscreenElement) document.webkitExitFullscreen();
  else if (document.documentElement.requestFullscreen) document.documentElement.requestFullscreen();
  else document.documentElement.webkitRequestFullscreen?.();
}
$("play").onclick = toggle;
$("restart").onclick = () => { select(current); play(); };
$("jump").onclick = () => step(last());
$("next").onclick = () => select(current+1);
$("previous").onclick = () => select(current-1);
$("full").onclick = fullscreen;
$("seek").oninput = () => step(+$("seek").value);
$("threshold").onchange = () => { compare(); paint(index); };
$("xyz").onchange = resize;
$("lang").onchange = translate;
$("about").onclick = () => {
  pause();
  $("overlay").hidden = false;
  $("close").focus();
};
$("close").onclick = () => {
  $("overlay").hidden = true;
  $("about").focus();
};
$("overlay").onclick = e => { if (e.target === $("overlay")) $("close").click(); };
document.addEventListener("keydown", e => {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  if (!$("overlay").hidden) {
    if (e.key === "Escape") $("close").click();
    if (e.key === "Tab") { e.preventDefault(); $("close").focus(); }
    return;
  }
  if (e.target.tagName === "SELECT" && ["ArrowLeft","ArrowRight"," "].includes(e.key)) return;
  if (e.target.tagName === "INPUT" && e.target.type === "checkbox" && e.key === " ") return;
  const actions = {
    " ": toggle, "ArrowLeft": () => select(current-1), "ArrowRight": () => select(current+1),
    ",": () => step(index-1), ".": () => step(index+1), "f": fullscreen, "F": fullscreen
  };
  if (Object.hasOwnProperty.call(actions,e.key)) {
    e.preventDefault();
    if (!e.repeat || e.key === "," || e.key === ".") actions[e.key]();
  }
});
window.addEventListener("resize", resize);
initializePhone();
select(0);
translate();
