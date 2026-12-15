// Live frames and all decisions originate on Android. Only the latest event and
// six seconds of graph samples are retained in memory for this connection.
class LiveBuffer {
  constructor(rotate) {
    this.rotate = rotate;
    this.number = 0;
    this.frames = [];
    this.last = null;
  }
  push(packet) {
    if (!Array.isArray(packet) || packet.length!==8) return false;
    const [number,tone,silent,sync,limit,reason,event,f] = packet;
    if (!Number.isSafeInteger(number) || number < 1 ||
        typeof tone !== "boolean" || typeof silent !== "boolean" ||
        ![0,1,2,3,4].includes(sync) ||
        ![.65,.8,.9].includes(limit) || !Number.isInteger(reason) || reason< -1 || reason>5 ||
        !Array.isArray(f) || f.length !== 7 || !f.slice(0,3).every(Number.isFinite)) return false;
    if (number<150 ? f.slice(3).some(v=>v!==null) :
        ![f[3],f[4]].every(v=>Number.isFinite(v) && v>=0 && v<=1) ||
        typeof f[5]!=="boolean" || !Array.isArray(f[6]) || f[6].length!==8 ||
        !f[6].every(Number.isFinite) || (!f[5] && f[3]!==0)) return false;
    if ((f[3]>=limit)!==(reason>=0)) return false;
    if (event!==null && (reason!==0 || !Array.isArray(event) || event.length!==4 ||
        !event.every(Number.isFinite) || !Number.isSafeInteger(event[0]) ||
        event[0]<1 || event[0]>8640000000000000 || event[1]!==f[3] ||
        event[2]!==f[6][1] || event[3]!==f[6][4])) return false;
    if (number===1) {
      this.frames.length=0;
      this.tilt=this.rotate();
    } else if (number!==this.number+1) return false;
    if (event) this.last=event;
    this.frames.push(f);
    if (this.frames.length>300) this.frames.shift();
    this.pose=this.tilt(f);
    Object.assign(this,{number,tone,silent,sync,limit,reason});
    return true;
  }
}

function stamp(ms) {
  const d=new Date(ms);
  const two=v=>String(v).padStart(2,"0");
  return d.getFullYear()+"-"+two(d.getMonth()+1)+"-"+two(d.getDate())+"  "+
    two(d.getHours())+":"+two(d.getMinutes())+":"+two(d.getSeconds());
}

if (typeof module !== "undefined") module.exports = {LiveBuffer,stamp};

// Desktop choice survives USB reconnects. Every fresh app launch starts in silent test.
let macSilent=true;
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
  $("tone").onchange=() => native.postMessage($("tone").checked ? "T" : "t");
  $("silent").onchange=() => {
    if (!$("silent").checked) {
      $("silent").checked=true;
      $("confirmOff").hidden=false;
      $("keepSilent").focus();
      return;
    }
    setSilent(true);
  };
  $("keepSilent").onclick=() => { $("confirmOff").hidden=true; $("silent").focus(); };
  $("disableSilent").onclick=() => {
    $("confirmOff").hidden=true;
    if (session?.buffer.number) setSilent(false);
  };
  window.receiveMotion=receiveMotion;
}

function setSilent(value) {
  macSilent=value;
  $("silent").checked=value;
  native.postMessage(value ? "S" : "s");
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
  $("tone").checked=false;
  $("confirmOff").hidden=true;
  $("lastTime").textContent=$("lastStats").textContent="";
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
    if (packet[0]==="motion-v3") {
      setSilent(macSilent);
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
  const {number,frames,pose,limit,reason,last}=live;
  const frame=frames[frames.length-1];
  const warm=number<150, alert=reason===0;
  const result=warm ? "warm" : alert ? "demoAlert" : reason>0 ? "filtered" : "no";
  const tone=alert ? "--amber" : warm ? "--blue" : "--mint";
  document.documentElement.style.setProperty("--tone","var("+tone+")");
  document.documentElement.style.setProperty("--threshold",limit*100+"%");
  $("threshold").disabled=false;
  $("threshold").value=limit.toFixed(2);
  $("tone").checked=live.tone;
  // A delayed packet may acknowledge an earlier setting. It must not flip the Mac control.
  const state=live.silent===macSilent ? live.sync : 0;
  const syncText=t(state===1 && !macSilent ? "syncOff" : "sync"+state);
  if ($("syncState").textContent!==syncText) {
    $("syncState").textContent=syncText;
    $("syncState").classList.toggle("warning",state!==1 || !macSilent);
  }
  $("phone").style.transform=pose;
  $("time").textContent=time(number-1);
  for (let axis=0;axis<3;axis++) $("axis"+axis).textContent=frame[axis].toFixed(2);
  wave(frames,$("xyz").checked,number)(frames.length-1);
  if ($("lastTime").textContent==="" || session.shown!==last) {
    session.shown=last;
    $("lastTime").textContent=last ? stamp(last[0]) : "—";
    $("lastStats").textContent=last ?
      "v2 "+last[1].toFixed(3)+"  ·  "+last[2].toFixed(2)+" g  ·  "+last[3].toFixed(1)+"°" : "";
  }
  const check=reason>0 ? t("reason"+reason) : "";
  if (inspecting()) {
    network.display(frame,result,warm,false,alert,check,number);
    return;
  }
  $("verdict").textContent=t(result);
  $("detail").textContent=warm ? t("gathering")+" · "+number+" / 150" :
    t("current")+" · "+(check || t(frame[5] ? "gatePass" : "skipped"));
  for (const [j,key] of ["nn","rule"].entries()) {
    const value=frame[3+j];
    $(key).textContent=value==null ? "—" : value.toFixed(3);
    $(key+"Bar").style.width=(value||0)*100+"%";
    const hit=j===0 ? alert : value>=limit;
    $(key+"Alert").textContent=warm ? "" : t(hit ? (j===0 ? result : "yes") : "no");
    $(key+"Alert").classList.toggle("hit",hit);
  }
  $("caption").textContent=state===1 && macSilent ? t("liveTip") : syncText;
}
