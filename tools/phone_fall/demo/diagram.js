// Rebuild the README animation from public excerpts in the offline demo.
// node diagram.js /path/to/Replay.html  (requires rsvg-convert and ffmpeg)
const {readFileSync,writeFileSync,mkdtempSync,rmSync} = require("node:fs");
const {join,dirname} = require("node:path");
const {tmpdir} = require("node:os");
const {execFileSync} = require("node:child_process");
const assert = require("node:assert/strict");
const {infer,peakIndex} = require("./network.js");
const {sampleRange} = require("./motion.js");
const file = process.argv[2], html = readFileSync(file,"utf8");
const read = name => JSON.parse(html.split("const "+name+" = ")[1].split(";")[0]);
const weights = read("weights"), clips = read("clips");
const rows = ["Unloading","Peak","Impact energy","Max step","Tilt change",
              "Tail variance","Start energy","Projection"];
const units = ["g","g","g²","g","°","g²","g²","g"];
const mint="#58e3c4", orange="#ffb778", ink="#f2f6ff", soft="#afc1d6";
const line="#273a4e", blue="#8db2ff", muted="#7090a8";
const titles = {forward:"Forward fall",call:"Taking a call"};

function diagram(clip,i) {
  const {frames,name} = clip, f = frames[i], net = infer(f,weights);
  const [first,last] = sampleRange(i);
  const above = f[3]>=.8, passes = above && f[7]===0;
  if (above) assert.equal(f[7],name==="forward" ? 0 : 3);
  if (net) assert(Math.abs(net.score-f[3])<1e-12);
  const accent = above ? (passes ? mint : orange) : blue;
  let svg = '<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" font-family="Arial, sans-serif">';
  const add = s=>{ svg+=s; };
  const box = (x,y,w,h,c,r=0) =>
    add(`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${c}"/>`);
  const dot = (x,y,r,c) => add(`<circle cx="${x}" cy="${y}" r="${r}" fill="${c}"/>`);
  const label = (x,y,text,size,c=ink,anchor="start",weight=400) =>
    add(`<text x="${x}" y="${y}" text-anchor="${anchor}" font-size="${size}" font-weight="${weight}" fill="${c}">${text}</text>`);
  const path = (d,color,width,opacity=1) =>
    add(`<path d="${d}" stroke="${color}" stroke-width="${width}" opacity="${opacity}" stroke-linecap="round" stroke-linejoin="round" fill="none"/>`);

  box(0,0,1280,720,"#09121f");
  path("M38 49h12l7-18 11 35 9-25 5 8h13",mint,4);
  label(115,59,titles[name],35,ink,"start",700);
  label(1240,55,"UMAFall    /    "+clip.id+"    /    50 Hz",21,soft,"end");
  box(32,89,1216,126,"#111f30",14);
  label(55,125,"Acceleration",22,ink,"start",700);
  label(55,155,"Samples "+first+"–"+last,20,mint);
  label(55,187,(i/50).toFixed(2)+" s   /   3 s window",19,soft);
  const x = j=>303+915*j/(frames.length-1);
  const y = j=>198-20*Math.hypot(...frames[j].slice(0,3));
  const start=x(i-149), end=x(i);
  box(start,99,end-start,105,"#173e42");
  for(const g of [1,3]) {
    label(289,204-g*20,g+" g",16,soft,"end");
    path("M303 "+(198-g*20)+"H1218",soft,1,.22);
  }
  const curve = (from,to) => frames.slice(from,to+1).map((_,k)=>
    (k ? "L":"M")+x(from+k).toFixed(1)+" "+y(from+k).toFixed(1)).join("");
  path(curve(0,frames.length-1),muted,2);
  path(curve(i-149,i),mint,3);
  path("M"+start+" 99v105",mint,2);
  path("M"+end+" 99v105",ink,2);
  dot(end,y(i),5,ink);

  label(42,259,"8 features",23,soft,"start",700);
  label(310,259,"Raw",20,soft,"end");
  label(398,259,"z",20,soft,"end");
  label(708,259,"8 ReLU units",23,soft,"middle",700);
  label(1082,259,"1 sigmoid output",23,soft,"middle",700);
  box(36,274,1208,1,line);
  const cy = j=>302+j*44;
  function edge(ax,ay,bx,by,w,value) {
    const intensity = Math.min(1,Math.abs(w*(value||0))/3), m=(ax+bx)/2;
    path(`M${ax} ${ay}C${m} ${ay} ${m} ${by} ${bx} ${by}`,
      w>=0 ? mint : orange,1.4+intensity*2,net ? .2+.78*intensity : .07);
  }
  weights.w1.forEach((row,h)=>{
    row.forEach((w,j)=>edge(420,cy(j),634,cy(h),w,net?.z[j]));
    edge(782,cy(h),932,378,weights.w2[h],net?.hidden[h]);
  });
  rows.forEach((text,j)=>{
    const mid=cy(j), z=net?.z[j], h=net?.hidden[j];
    label(42,mid+7,text,21);
    label(310,mid+7,f[6][j].toFixed(j===4 ? 1 : 3)+" "+units[j],20,ink,"end",700);
    label(398,mid+7,net ? z.toFixed(2) : "–",19,soft,"end");
    dot(420,mid,5,net ? (z<0 ? orange : mint) : muted);
    box(634,mid-17,148,34,"#172839",9);
    if (h) box(634,mid-17,Math.min(148,h*44),34,"#174e4a",9);
    label(649,mid+7,"H"+(j+1),19,soft);
    label(764,mid+7,net ? h.toFixed(2) : "–",21,h ? mint : soft,"end",700);
    for(const xx of [634,782]) dot(xx,mid,5,h ? mint : muted);
  });

  box(932,299,300,158,"#132435",15);
  dot(932,378,6,net ? blue : muted);
  label(1082,332,"Network score",21,soft,"middle",700);
  label(1082,395,net ? f[3].toFixed(4) : "–",56,ink,"middle",700);
  label(1082,432,net ? "Threshold   0.80" : "Gate closed",20,soft,"middle");
  path("M1082 459v27m-7-7 7 7 7-7",soft,2);
  box(932,499,300,111,above ? (passes ? "#113933" : "#392b26") : "#19293d",15);
  label(1082,535,above ? "Motion review C" : "Current window",20,soft,"middle");
  label(1082,580,above ? (passes ? "Fall detected" : "Handling filtered") :
    (net ? "Below threshold" : "Network skipped"),28,accent,"middle",700);
  box(36,648,1208,1,line);
  label(42,691,"Phone IMU    /    150 samples per window",19,soft);
  path("M735 684h32",mint,3);
  label(780,691,"Positive weight",19,soft);
  path("M991 684h32",orange,3);
  label(1036,691,"Negative weight",19,soft);
  return svg+"</svg>";
}

const out=dirname(file), temp=mkdtempSync(join(tmpdir(),"motion-"));
try {
  let count=0;
  for(const name of ["forward","call"]) {
    const clip=clips.find(c=>c.name===name), peak=peakIndex(clip.frames);
    assert.equal(clip.id,name==="forward" ? "uma-438-recorded" : "uma-149-recorded");
    const order=[];
    for(let i=peak-84;i<peak;i+=3) order.push(i);
    order.push(...Array(24).fill(peak));
    let previous, png;
    for(const i of order) {
      if(i!==previous) png=execFileSync("rsvg-convert",[],{input:diagram(clip,i)});
      previous=i;
      writeFileSync(join(temp,String(count++).padStart(3,"0")+".png"),png);
      if(i===peak) writeFileSync(join(out,name+".png"),png);
    }
  }
  const encode=(...args)=>execFileSync("ffmpeg",["-v","error","-y","-framerate","10",
    "-i",join(temp,"%03d.png"),...args],{stdio:"inherit"});
  encode("-c:v","libx264","-crf","16","-pix_fmt","yuv420p","-movflags","+faststart",join(out,"Motion-Replay.mp4"));
  // Start the loop on a scored frame for clients that display only a poster.
  encode("-filter_complex","split[a][b];[a]trim=start_frame=28,setpts=PTS-STARTPTS[x];"+
    "[b]trim=end_frame=28,setpts=PTS-STARTPTS[y];[x][y]concat=n=2:v=1:a=0,split[c][d];"+
    "[c]palettegen=max_colors=160[p];[d][p]paletteuse=dither=none:diff_mode=rectangle",
    "-loop","0",join(__dirname,"network.gif"));
} finally {
  rmSync(temp,{recursive:true,force:true});
}
