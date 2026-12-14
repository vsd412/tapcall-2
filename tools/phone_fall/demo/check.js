// Run with Node after building the offline page. No browser or network required.
const {readFileSync} = require("node:fs");
const assert = require("node:assert/strict");
const {infer,peakIndex} = require("./network.js");
const html = readFileSync(process.argv[2],"utf8");
const json = name => JSON.parse(html.split("const "+name+" = ")[1].split(";")[0]);
const weights = json("weights"), clips = json("clips");
assert.equal(clips.length,8);
assert.equal(weights.w1.length,8);
assert(weights.w1.every(row => row.length===8));
assert.equal(weights.w2.length,8);
assert(html.includes(readFileSync(__dirname+"/network.js","utf8")));
let warm=0, blocked=0, evaluated=0, largestError=0;
for(const {frames,name} of clips) {
  const focus=frames[peakIndex(frames)];
  assert.equal(focus[3],Math.max(...frames.map(f => f[3] ?? -1)));
  for(const [i,frame] of frames.entries()) {
    const calculation=infer(frame,weights);
    const [,,,score,,gate,features,reason]=frame;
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
