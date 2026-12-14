// Live frames are scored on Android. Keep only the last six seconds for the plot.
class LiveBuffer {
  constructor(rotate) {
    this.rotate = rotate;
    this.number = 0;
    this.frames = [];
    this.peak = null;
  }
  push(packet) {
    if (!Array.isArray(packet) || packet.length!==6) return false;
    const [number,silent,limit,count,cooldown,f] = packet;
    if (!Number.isSafeInteger(number) || number < 1 || typeof silent !== "boolean" ||
        ![.65,.8,.9].includes(limit) || !Number.isSafeInteger(count) || count<0 ||
        !Number.isInteger(cooldown) || cooldown<0 || cooldown>60000 ||
        !Array.isArray(f) || f.length !== 7 || !f.slice(0,3).every(Number.isFinite)) return false;
    if (number<150 ? f.slice(3).some(v=>v!==null) :
        ![f[3],f[4]].every(v=>Number.isFinite(v) && v>=0 && v<=1) ||
        typeof f[5]!=="boolean" || !Array.isArray(f[6]) || f[6].length!==8 ||
        !f[6].every(Number.isFinite)) return false;
    if (number===1) {
      this.frames.length=0;
      this.peak = null;
      if (!count) this.alertScore = null;
      this.tilt = this.rotate();
    } else if (number !== this.number+1) return false;
    if (count > (this.count ?? 0)) this.alertScore=f[3];
    this.frames.push(f);
    if (this.frames.length>300) this.frames.shift();
    this.pose = this.tilt(f);
    this.number=number;
    this.silent=silent;
    this.limit=limit;
    this.count=count;
    this.cooldown=cooldown;
    if (f[5]) this.peak=Math.max(this.peak ?? 0, f[3]);
    return true;
  }
}

if (typeof module !== "undefined") module.exports = {LiveBuffer};

let session=null, usbError="", watchdog, renderLive=0;

function setupUSB() {
  if (!native) return;
  $("usb").hidden=false;
  $("clipHeading").hidden=true;
  $("usbGuide").hidden=false;
  $("usb").onclick=() => session ? leaveUSB() : connectUSB();
  $("disconnect").onclick=() => leaveUSB();
  $("retry").onclick=connectUSB;
  $("dismiss").onclick=() => { usbError=""; $("usbBanner").hidden=true; };
  $("guest").onclick=() => native.postMessage("R");
  $("silent").onchange=() => {
    $("silent").disabled=true;
    native.postMessage($("silent").checked ? "S" : "B");
  };
  $("previewNet").onchange=paintLive;
  window.receiveMotion=receiveMotion;
}

function usbLabels() {
  $("usb").querySelector("span").textContent=t(session && !session.buffer.number ? "connecting" : "usb");
  $("usb").setAttribute("aria-busy",String(Boolean(session && !session.buffer.number)));
  $("usb").setAttribute("aria-pressed",String(!!session));
  $("usbBanner").hidden=!usbError;
  if (usbError) $("usbHint").textContent=t(usbError);
}

function connectUSB() {
  if (!native || session) return;
  step(0);
  usbError="";
  session={buffer:new LiveBuffer(orientation), model:"", previousThreshold:$("threshold").value};
  usbLabels();
  $("threshold").disabled=true;
  native.postMessage("usb");
  clearTimeout(watchdog);
  watchdog=setTimeout(()=>leaveUSB("noApp"),14000);
}

function leaveUSB(error="") {
  if (!session) return;
  clearTimeout(watchdog);
  cancelAnimationFrame(renderLive);
  renderLive=0;
  native.postMessage("leave");
  native.postMessage("pause");
  $("threshold").disabled=false;
  $("threshold").value=session.previousThreshold;
  // Never replace a lost live feed with a fall verdict from a paused clip.
  index=position=0;
  preview=false;
  session=null;
  usbError=error;
  document.body.classList.remove("stream");
  $("previewNet").checked=false;
  $("silent").disabled=false;
  usbLabels();
  compare();
  showTitle();
  resize();
  playLabel();
}

function receiveMotion(batch) {
  if (!session) return;
  const {buffer}=session;
  for (const packet of batch) {
    if (["noADB","noUSB","noApp","lostUSB"].includes(packet[0])) return leaveUSB(packet[0]);
    if (packet[0]==="motion-v1") {
      session.model = packet[1].slice(0,40);
      continue;
    }
    const first=!buffer.number;
    if (!buffer.push(packet)) return leaveUSB("lostUSB");
    if (first) {
      document.body.classList.add("stream");
      native.postMessage("play");
      usbLabels();
      showTitle();
      view(true);
    }
  }
  clearTimeout(watchdog);
  watchdog=setTimeout(()=>leaveUSB("lostUSB"),3000);
  if (!renderLive) renderLive=requestAnimationFrame(()=>{renderLive=0;paintLive();});
}

function paintLive() {
  const live=session?.buffer;
  if (!live?.number) return;
  const {number,frames,silent,pose,count,limit,cooldown,peak}=live;
  const frame=frames[frames.length-1];
  const warm=number<150, alert=cooldown>0;
  const result=alert ? (cooldown>=58000 ? "demoAlert" : "prior") : warm ? "warm" : "no";
  const tone=alert ? "--amber" : warm ? "--blue" : "--mint";
  document.documentElement.style.setProperty("--tone","var("+tone+")");
  document.documentElement.style.setProperty("--threshold",limit*100+"%");
  $("threshold").disabled=false;
  $("threshold").value=limit.toFixed(2);
  $("silent").checked=silent;
  $("silent").disabled=false;
  $("phone").style.transform=pose;
  $("time").textContent=time(number-1);
  for (let axis=0;axis<3;axis++) $("axis"+axis).textContent=frame[axis].toFixed(2);
  wave(frames,$("xyz").checked,number)(frames.length-1);
  const status=t(result)+(alert ? " "+(live.alertScore?.toFixed(3) ?? "—")+" · "+
    t("cooldown")+" "+Math.ceil(cooldown/1000)+" s" : "");
  if ($("usbStatus").textContent!==status) $("usbStatus").textContent=status;
  const summary=t("peakShort")+" "+(peak==null?"—":peak.toFixed(3))+"  ·  "+t("hits")+" "+count;
  if ($("usbPeak").textContent!==summary) $("usbPeak").textContent=summary;
  if (inspecting()) {
    network.display(frame,result,warm,false,alert,"",number);
    return;
  }
  $("verdict").textContent=t(result);
  $("detail").textContent=warm ? t("gathering")+" · "+number+" / 150" :
    t("current")+" · "+t(frame[5] ? "gatePass" : "skipped");
  for (const [j,key] of ["nn","rule"].entries()) {
    const value=frame[3+j];
    $(key).textContent=value==null ? "—" : value.toFixed(3);
    $(key+"Bar").style.width=(value||0)*100+"%";
    const hit=j===0 ? alert : value>=limit;
    $(key+"Alert").textContent=warm ? "" : t(hit ? (j===0 ? result : "yes") : "no");
    $(key+"Alert").classList.toggle("hit",hit);
  }
  $("caption").textContent=t(silent?"silentOn":"silentOff")+"  ·  "+t("liveTip");
}
