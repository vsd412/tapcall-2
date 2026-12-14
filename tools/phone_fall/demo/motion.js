// Each rotation maps the smoothed local acceleration direction to world up.
// Keep the previous horizontal basis projected onto the new tangent plane.
// This fixes the unobservable heading by convention, without integrating position.
const unit = v => {
  const m = Math.hypot(...v);
  return v.map(x => x / m);
};
const cross = (u,v) => [u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]];
function rotations(frames) {
  let right = [1,0,0], vertical = null;
  return frames.map(([x,y,z]) => {
    const g = Math.hypot(x,y,z);
    if (g > .45 && g < 1.65) {
      const down = unit([-x,y,-z]);
      vertical = vertical ? unit(vertical.map((v,i) => v*.88 + down[i]*.12)) : down;
    }
    if (!vertical) vertical = [0,1,0];
    let forward = cross(right,vertical);
    if (Math.hypot(...forward) < .001) forward = cross([0,1,0],vertical);
    forward = unit(forward);
    right = unit(cross(vertical,forward));
    const values = [];
    for (let i=0;i<3;i++) values.push(right[i], vertical[i], forward[i], 0);
    return "rotateX(-23deg) rotateY(22deg) matrix3d(" + values.join(",") + ",0,0,0,1)";
  });
}

function initializePhone() {
  // Layered metallic bezel retains a visible thickness at grazing angles.
  const rim = document.querySelector(".rim");
  for (let i=-12;i<=12;i++) {
    const layer = document.createElement("div");
    layer.style.transform = "translateZ(" + i*.0046 + "em)";
    rim.append(layer);
  }
}

// Index is zero-based. The graph labels use one-based inclusive sample numbers.
function sampleRange(index) {
  return [Math.max(1,index-148), index+1];
}

// All clips have 20 ms frames. Carry any fractional time across the boundary.
function advance(position, deltaMs, speed, count, mode) {
  const next = position + deltaMs * speed / 20;
  if (next < count) return {position:next};
  if (mode === "once") return {position:count-1, stop:true};
  return {position:next-count, switchBy:mode === "tour" ? 1 : 0};
}

if (typeof module !== "undefined") module.exports = {sampleRange,advance};

function wave(frames, axes) {
  const canvas = $("graph");
  const underlay = document.createElement("canvas");
  const w = canvas.clientWidth, h = canvas.clientHeight, scale = devicePixelRatio;
  canvas.width = underlay.width = Math.ceil(w * scale);
  canvas.height = underlay.height = Math.ceil(h * scale);
  const c = underlay.getContext("2d");
  c.scale(scale,scale);
  const magnitude = frames.map(r => Math.hypot(r[0], r[1], r[2]));
  const top = Math.max(2,Math.ceil(Math.max(...magnitude)));
  const bottom = axes ? -Math.ceil(Math.max(...frames.map(f => -Math.min(f[0],f[1],f[2])))) : 0;
  const x = i => i / (frames.length - 1) * (w - 4) + 2;
  const y = v => 9 + (top-v) / (top-bottom) * (h-31);
  c.font = Math.max(12, Math.min(17, w/64)) + "px system-ui";
  c.fillStyle = "#a9bdcd";
  c.lineWidth = 1;
  for (let i=0;i<frames.length;i+=50) {
    c.strokeStyle = "#233448";
    c.beginPath(); c.moveTo(x(i),6); c.lineTo(x(i),h-20); c.stroke();
    c.fillText(i/50+"s", x(i), h-4);
  }
  for (const g of [0,1]) {
    c.strokeStyle = g ? "#466074" : "#354b5c";
    c.setLineDash(g ? [4,4] : []);
    c.beginPath(); c.moveTo(0,y(g)); c.lineTo(w,y(g)); c.stroke();
  }
  c.setLineDash([]);
  function curve(series, color, width) {
    c.lineWidth = width;
    c.strokeStyle = color;
    c.lineJoin = "round";
    c.beginPath();
    series.forEach((v,i) => c.lineTo(x(i), y(v)));
    c.stroke();
  }
  if (axes) ["#89aafa","#e9ad6e","#d5a1f3"].forEach((color,i) =>
    curve(frames.map(row => row[i]), color, 1.35));
  curve(magnitude, "#56e8c5", 2.3);
  const ctx = canvas.getContext("2d");
  ctx.scale(scale,scale);
  return i => {
    const marker = x(i);
    ctx.clearRect(0,0,w,h);
    ctx.drawImage(underlay,0,0,w,h);
    ctx.fillStyle = "rgba(17,29,43,.42)";
    ctx.fillRect(marker,0,w-marker,h-20);
    ctx.fillStyle = "rgba(86,232,197,.12)";
    const [start,end] = sampleRange(i);
    const left = x(start-1);
    ctx.fillRect(left,0,marker-left,h-20);
    ctx.fillStyle = "#56e8c5";
    ctx.fillRect(left-1,0,2,h-20);
    $("windowText").textContent = end < 150 ? t("collecting")+" "+end+" / 150"
      : t("samples")+" "+start+"–"+end;
    ctx.fillStyle = "#f2f9ff";
    ctx.fillRect(marker-1,0,2,h-20);
    ctx.beginPath(); ctx.arc(marker,y(magnitude[i]),4,0,Math.PI*2); ctx.fill();
    $("g").textContent = magnitude[i].toFixed(2) + " g";
  };
}
