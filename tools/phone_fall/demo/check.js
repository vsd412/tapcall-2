// Run with Node after building the offline page. No browser or network required.
const {readFileSync} = require("node:fs");
const assert = require("node:assert/strict");
const {infer,peakIndex} = require("./network.js");
const {advance,sampleRange,orientation} = require("./motion.js");
const {LiveBuffer,stamp} = require("./live.js");
const html = readFileSync(process.argv[2],"utf8");
const json = name => JSON.parse(html.split("const "+name+" = ")[1].split(";")[0]);
const weights = json("weights"), clips = json("clips");
// Dataset citations retain their own identifiers.
assert.doesNotMatch(html.replace(/<p class="citation">.*?<\/p>/gs,""), /(?:^|[\s>"(])v\d+\b/i);
assert.equal(clips.length,8);
assert.equal(weights.w1.length,8);
assert(weights.w1.every(row => row.length===8));
assert.equal(weights.w2.length,8);
assert(html.includes(readFileSync(__dirname+"/network.js","utf8")));
assert(html.includes(readFileSync(__dirname+"/motion.js","utf8")));
assert(html.includes(readFileSync(__dirname+"/live.js","utf8")));
assert.deepEqual(sampleRange(148),[1,149]);
assert.deepEqual(sampleRange(149),[1,150]);
assert.deepEqual(sampleRange(150),[2,151]);
assert.deepEqual(sampleRange(299),[151,300]);
assert.deepEqual(advance(399.5,20,1,400,"loop"),{position:.5,switchBy:0});
assert.deepEqual(advance(399.5,20,1,400,"once"),{position:399,stop:true});
for (const speed of [.25,.5,1,1.5,2]) {
  let clip=0, pos=0, elapsed=0;
  const total=clips.reduce((sum,c)=>sum+c.frames.length,0);
  while (clip<clips.length) {
    const next=advance(pos,16,speed,clips[clip].frames.length,"tour");
    elapsed+=16;
    pos=next.position;
    clip+=next.switchBy ?? 0;
    assert(elapsed < total*20/speed+17);
  }
  assert(Math.abs(elapsed - pos*20/speed - total*20/speed)<1e-6);
}
let warm=0, blocked=0, evaluated=0, largestError=0;
for(const {frames,name} of clips) {
  const focus=frames[peakIndex(frames)];
  assert.equal(focus[3],Math.max(...frames.map(f => f[3] ?? -1)));
  for(const [i,frame] of frames.entries()) {
    const calculation=infer(frame,weights);
    const [,,,score,,gate,features,reason]=frame;
    const [start,end]=sampleRange(i);
    assert.equal(end-start+1,Math.min(i+1,150));
    if(i<149) {
      assert.deepEqual(frame.slice(3),[null,null,null,null,null]);
      assert.equal(calculation,null);
      warm++;
      continue;
    }
    assert.equal(features.length,8);
    assert(features.every(Number.isFinite));
    assert.equal(reason==null,score<.65);
    if(!gate) {
      assert.equal(calculation,null);
      assert.equal(score,0);
      blocked++;
      continue;
    }
    assert(calculation.hidden.every(n => Number.isFinite(n) && n>=0));
    const diff=Math.abs(calculation.score-score);
    assert(diff < 1e-12,name+" frame "+i);
    largestError=Math.max(largestError,diff);
    evaluated++;
  }
  if(name==="call") {
    assert(frames.some(f=>f[3]>=.8 && f[7]===3));
    assert(!frames.some(f=>f[3]>=.8 && f[7]===0));
  }
}
assert(warm && blocked && evaluated);
console.log({warm,blocked,evaluated,largestError});

// Exercise the live protocol using the public and synthetic replays only.
const first=[1,false,false,1,.8,-1,null,[0,0,1,null,null,null,null]];
const malformed=new LiveBuffer(orientation);
for (const bad of [null,[],[1,true,.8,0,0],[2,...first.slice(1)],
    [1,true,false,1,.8,-1,null,[0,0,NaN,null,null,null,null]],
    [1,false,false,1,.8,0,[1,.9,2,80],first[7]]])
  assert.equal(malformed.push(bad),false);
let liveFrames=0,events=0,vetoes=0;
for (const {frames} of clips) {
  const stream=new LiveBuffer(orientation);
  let event=null, previous=false;
  for (const [i,f] of frames.entries()) {
    const reason=f[3]>=.8 ? f[7] : -1;
    const hit=reason===0;
    let update=null;
    if (hit && !previous) {
      update=event=[1700000000000+i*20,f[3],f[6][1],f[6][4]];
      assert.match(stamp(event[0]),/^\d{4}-\d\d-\d\d  \d\d:\d\d:\d\d$/);
      events++;
    }
    if (reason>0) {
      assert(!stream.push([i+1,false,false,1,.8,reason,[1,f[3],f[6][1],f[6][4]],f.slice(0,7)]));
      vetoes++;
    }
    previous=hit;
    const packet=[i+1,i%2===0,i%3===0,i%5,.8,reason,update,f.slice(0,7)];
    assert(stream.push(packet));
    assert.equal(stream.frames.length,Math.min(i+1,300));
    assert.deepEqual(stream.last,event);
    assert.equal(stream.tone,packet[1]);
    assert.equal(stream.silent,packet[2]);
    assert.equal(stream.sync,packet[3]);
    assert.equal(stream.reason,reason);
    assert(!stream.pose.includes("NaN"));
    liveFrames++;
  }
  assert(!stream.push([frames.length+2,...first.slice(1)]));
  assert(stream.push(first));
  assert.equal(stream.frames.length,1);
  assert.deepEqual(stream.last,event); // Sensor gaps retain the last alert.
}
assert(events>0 && vetoes>0);
assert.equal(new LiveBuffer(orientation).last,null);
console.log({liveFrames,events,vetoes});
// Simulate the web view without a device, including delayed phone ACKs.
const controls = {}, sent = [];
const element = id => controls[id] ??= {
  focus(){}, querySelector(){ return {}; }, setAttribute(){}, classList:{toggle(){}}, style:{}
};
const mock = {
  native:{postMessage:v=>sent.push(v)}, window:{}, $:element, orientation,
  document:{body:{classList:{add(){},remove(){}}},documentElement:{style:{setProperty(){}}}},
  t:x=>x, time:()=>"", wave:()=>()=>{}, inspecting:()=>true, network:{display(){}},
  requestAnimationFrame:()=>1, step(){}, view(){}, showTitle(){}, compare(){}, resize(){},
  playLabel(){}, clearTimeout(){}, setTimeout(){}, cancelAnimationFrame(){}
};
require("node:vm").runInNewContext(readFileSync(__dirname+"/live.js","utf8"),mock);
mock.setupUSB();
const handshake = () => {
  controls.usb.onclick();
  mock.receiveMotion([["motion-v3","Test",2]]);
  return sent.at(-1);
};
function ack(n,silent,status=1) {
  mock.receiveMotion([[n,false,silent,status,.8,-1,null,first[7]]]);
  mock.paintLive();
  return controls.syncState.textContent;
}
assert.equal(handshake(),"S");
assert.equal(ack(1,false),"sync0");
assert.equal(controls.silent.checked,true);
assert.equal(ack(2,true),"sync1");
controls.silent.checked=false;
controls.silent.onchange();
assert.equal(controls.confirmOff.hidden,false);
controls.keepSilent.onclick();
assert.equal(controls.silent.checked,true);
assert(!sent.includes("s"));
controls.silent.checked=false;
controls.silent.onchange();
controls.disableSilent.onclick();
assert.equal(sent.at(-1),"s");
assert.equal(ack(3,true),"sync0");
assert.equal(controls.silent.checked,false);
assert.equal(ack(4,false),"syncOff");
controls.disconnect.onclick();
assert.equal(handshake(),"s");
assert.equal(ack(1,true),"sync0");
controls.silent.checked=true;
controls.silent.onchange();
assert.equal(sent.at(-1),"S");
[2,3,4,1].forEach((status,i)=>assert.equal(ack(i+2,true,status),"sync"+status));
console.log("Mac priority, confirmation, reconnect and phone ACKs passed");
