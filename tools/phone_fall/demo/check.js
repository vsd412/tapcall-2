// Run with Node after building the offline page. No browser or network required.
const {readFileSync} = require("node:fs");
const assert = require("node:assert/strict");
const {infer,peakIndex} = require("./network.js");
const {advance,sampleRange,orientation} = require("./motion.js");
const {LiveBuffer} = require("./live.js");
const html = readFileSync(process.argv[2],"utf8");
const json = name => JSON.parse(html.split("const "+name+" = ")[1].split(";")[0]);
const weights = json("weights"), clips = json("clips");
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
const stream=new LiveBuffer(orientation);
const first=[1,true,.8,0,0,[0,0,1,null,null,null,null]];
for (const bad of [null,[],[1,true,.8,0,0],[2,...first.slice(1)],
    [1,true,.8,0,0,[0,0,NaN,null,null,null,null]],[1,false,.8,0,0,[0,0,1,0,0,false,[]]]])
  assert.equal(stream.push(bad),false);
let liveFrames=0;
for (const {frames} of clips) {
  let fired=null, peak=null;
  for (const [i,f] of frames.entries()) {
    if (f[5]) peak=Math.max(peak ?? 0,f[3]);
    if (!fired && f[3]>=.8) fired={i,score:f[3]};
    const packet=[i+1,i%2===0,.8,+!!fired,fired?60000-(i-fired.i)*20:0,f.slice(0,7)];
    assert(stream.push(packet));
    assert.equal(stream.frames.length,Math.min(i+1,300));
    assert.equal(stream.peak,peak);
    assert.equal(stream.alertScore,fired?.score ?? null);
    assert.equal(stream.silent,packet[1]);
    assert.equal(stream.count,packet[3]);
    assert(!stream.pose.includes("NaN"));
    liveFrames++;
  }
  assert(!stream.push([frames.length+2,true,.8,0,0,frames.at(-1).slice(0,7)]));
}
assert(stream.push(first));
assert.equal(stream.peak,null);
assert.equal(stream.alertScore,null);
assert.equal(stream.frames.length,1);
console.log({liveFrames});
