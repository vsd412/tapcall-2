// Reconstruct the two affine layers from the exact Kotlin input features.
// Kotlin owns every alert. Preview can show a hypothetical score for a skipped input.
function infer(frame, model) {
  if (!frame[5]) return null;
  const z = frame[6].map((x,i) => (x - model.mean[i]) / model.std[i]);
  const hidden = model.w1.map((row,h) =>
    Math.max(0, row.reduce((sum,w,i) => sum + w*z[i], model.b1[h])));
  const logit = hidden.reduce((sum,v,h) => sum + v*model.w2[h], model.b2);
  return {z, hidden, logit, score:1 / (1 + Math.exp(-logit))};
}

function peakIndex(frames) {
  // If no window passes, show the strongest input peak and the blocked gate.
  const col = frames.some(f => f[5]) ? f => f[5] ? f[3] : -1 : f => f[6]?.[1] ?? -1;
  return frames.reduce((best,f,i) => col(f) > col(frames[best]) ? i : best, 0);
}

function makeNetwork() {
  const links = [], nodes = [], units = ["g","g","g²","g","°","g²","g²","g"];
  let selected = -1;
  const fmt = (value, digits=2) => value == null ? "—" : value.toFixed(digits);
  function node(i) {
    const b = document.createElement("button");
    const input = i < 8;
    b.className = input ? "columns inputNode" : "hiddenNode";
    b.innerHTML = input ? '<span></span><b></b><em></em><i></i>' :
       '<i></i><span>H'+(i-7)+'</span><b></b><i></i>';
    if (input) b.querySelector("span").dataset.t = "input"+i;
    b.onclick = () => {
      selected = selected === i ? -1 : i;
      nodes.forEach((n,j) => n.b.setAttribute("aria-pressed",String(j===selected)));
      paint(index);
    };
    b.setAttribute("aria-pressed","false");
    $(input ? "inputs" : "hidden").append(b);
    nodes.push({b, number:b.querySelector("b"), normalized:b.querySelector("em"),
                left:b.querySelector("i"), right:b.querySelector("i:last-child")});
  }
  for (let i=0;i<16;i++) node(i);
  function edge(from,to,weight) {
    const path=document.createElementNS("http://www.w3.org/2000/svg","path");
    path.style.stroke=weight>=0 ? "#57dcc0" : "#f5ae73";
    $("edges").append(path);
    links.push({from,to,path,weight});
  }
  weights.w1.forEach((row,h) => {
    row.forEach((w,i) => edge(i,8+h,w));
    edge(8+h,16,weights.w2[h]);
  });

  function layout() {
    const box=$("layers").getBoundingClientRect();
    function point(el, output=false) {
      const b=el.getBoundingClientRect();
      return [b.left-box.left+(output ? 0 : b.width/2),b.top-box.top+b.height/2];
    }
    const starts=nodes.map(n=>point(n.right)), ends=nodes.map(n=>point(n.left));
    ends.push(point($("outNode"),true));
    for (const {from,to,path} of links) {
      const [x,y]=starts[from], [a,b]=ends[to], c=(x+a)*.5;
      path.setAttribute("d", "M"+x+" "+y+" C"+c+" "+y+" "+c+" "+b+" "+a+" "+b);
    }
  }
  function display(frame, result, warm, done, triggered, reviewed, liveNumber=0) {
    const trial = Boolean(liveNumber && !warm && !frame[5] && $("previewNet").checked);
    const net = infer(trial ? [...frame.slice(0,5),true,frame[6]] : frame,weights);
    $("network").classList.toggle("previewing",trial);
    $("nodeLabel").textContent = trial ? t("trialOnly") : "v2";
    $("network").classList.toggle("idle", !net);
    nodes.forEach(({b,number,normalized},i) => {
      const val = i<8 ? frame[6]?.[i] : net?.hidden[i-8];
      number.textContent = fmt(val,i===4 ? 1 : i<8 ? 3 : 2) +
        (val != null && i<8 ? " "+units[i] : "");
      if (normalized) normalized.textContent = fmt(net?.z[i]);
      const v = i<8 ? net?.z[i] : val;
      b.style.setProperty("--level", Math.min(1, Math.abs(v||0)/3));
      b.classList.toggle("negative", v<0);
    });
    for (const {from,to,path,weight} of links) {
      const value = from<8 ? net?.z[from] : net?.hidden[from-8];
      const magnitude = Math.min(1, Math.abs((value||0)*weight)/3);
      const focus = selected===from || selected===to;
      path.style.opacity = selected>=0 ? (focus ? .92 : .065) : !net ? .15 : .13 + magnitude*.65;
      path.style.strokeWidth = focus ? 2.4 : 1 + magnitude*1.5;
    }
    $("outValue").textContent = fmt(trial ? net.score : net ? frame[3] : null,3);
    $("gate").textContent = warm ? (liveNumber || index+1)+" / 150" : t(!frame[5] ? "skipped" :
      frame[3] >= +$("threshold").value ? "above" : "below");
    const earlier = triggered && frame[3] < +$("threshold").value && !done;
    $("outcome").textContent = earlier ? t("prior") :
      liveNumber || triggered || done ? t(result) : t(warm ? "warm" : "waiting");
    let note=t(warm ? "firstWindow" : "paths");
    if (selected>=0 && selected<8) note=t("explain"+selected);
    else if (selected>=8) {
      const h=selected-8;
      note="H"+(h+1)+" · "+t("bias")+" "+fmt(weights.b1[h],3)+"  ·  "+
           t("outputWeight")+" "+fmt(weights.w2[h],3)+"  ·  "+t("contribution")+" "+
           fmt(net ? net.hidden[h]*weights.w2[h] : null,3);
    } else if (liveNumber) {
      if (trial) note=t("previewHint");
      else if (!warm && !net) note=t("liveGate");
    } else if (triggered || done) {
      note=t("review")+" · "+reviewed+"    /    "+t("paths");
    }
    $("note").textContent=(trial && selected>=0 ? t("trialOnly")+" · " : "")+note;
  }
  // Explanations can wrap when the language or selection changes.
  new ResizeObserver(() => { if (inspecting()) layout(); }).observe($("layers"));
  return {layout,display};
}

if (typeof module !== "undefined") module.exports = {infer,peakIndex};
