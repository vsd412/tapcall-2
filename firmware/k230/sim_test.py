"""Deterministic 15 Hz projected COCO motion fixtures and offline playback."""
import argparse
import json
import math
import random
from pathlib import Path

from fall_logic import PoseFallDetector

NAMES = ("sudden_side_fall", "sudden_forward_fall", "sudden_backward_fall",
         "stumble_then_delayed_fall", "fall_from_chair",
         "slow_lie_down", "sit_on_chair", "bend_pick_up_object", "normal_walking",
         "fall_then_quick_recovery", "static_boxes_and_empty_room", "multi_person", "cooldown")
BODY = [(0,178),(-4,181),(4,181),(-8,178),(8,178),(-18,153),(18,153),
        (-24,122),(24,122),(-24,96),(24,96),(-13,95),(13,95),(-14,49),(14,49),
        (-14,4),(14,4)]


def ramp(t, duration):
    u = max(0, min(1, (t-1)/duration))
    return u*u*(3-2*u)


def skeleton(name, t, origin, rng, dropout=0.012):
    if name == "slow_lie_down":
        duration = 4.2
    elif name == "stumble_then_delayed_fall":
        duration = 1.15
    elif name == "fall_from_chair":
        duration = 0.85
    else:
        duration = 0.52
    progress = ramp(t, duration)
    if name == "fall_then_quick_recovery":
        progress -= ramp(t-0.85, 0.45)
    angle = 1.53*progress
    direction = {"sudden_forward_fall":1.36, "sudden_backward_fall":-1.42}.get(name, 0)
    pts = []
    for i,(x,h) in enumerate(BODY):
        z = 0
        if name == "normal_walking":
            phase = 5*t + (i%2)*math.pi
            x += 10*t + (10 if i >= 13 or i in (9,10) else 1)*math.sin(phase)
            h += 2*math.cos(10*t)
        elif name == "sit_on_chair":
            u = ramp(t, 1)
            h -= min(48,max(0,h-48))*u
            z += 35*u if i >= 13 else 0
        elif name == "fall_from_chair":
            # Start seated (lower initial height), then rapidly tip sideways to floor.
            h_seat = h - min(45, max(0, h-48))
            reach = h_seat*math.sin(angle)
            x += reach
            h = h_seat*math.cos(angle)
        elif name == "bend_pick_up_object":
            a = 1.35*(ramp(t, 0.8)-ramp(t-2, 1))
            pivot = max(0,h-95)
            x += pivot*math.sin(a)
            h -= pivot*(1-math.cos(a))
        else:
            reach = h*math.sin(angle)
            x += reach*math.cos(direction)
            z = reach*math.sin(direction)
            h *= math.cos(angle)
        scale = 1.25/(1-z/1000)
        pts.append([round(origin+x*scale+rng.gauss(0,0.45),2),
                    round(415-h*scale+z*0.18+rng.gauss(0,0.45),2),
                    0.1 if rng.random()<dropout else 0.95])
    return pts


def simulate(name):
    detector = PoseFallDetector()
    rng = random.Random(42)
    frames, events, states = [], [], []
    candidate_since = None
    target = None
    checks = []
    for n in range(15*(18 if name == "cooldown" else 7)):
        t = n/15
        if name == "static_boxes_and_empty_room":
            people = [[], [[12,20,0.05]]*17, [[7,8,1]]*17] if n%3 else []
        elif name == "multi_person":
            people = [skeleton("normal_walking", t, 85, rng),
                      skeleton("sudden_side_fall", t, 340, rng)]
            if n%2:
                people.reverse()
        else:
            people = [skeleton(name, t, 230, rng)]
        frame = detector.update(people,t)
        rows = frame["tracks"]
        if name == "multi_person":
            if n == 0:
                target = rows[1]["track_id"] if len(rows)==2 else None
            checks.append(len(rows)==2 and all(
                (r["track_id"]==target)==(r["person_index"]==(0 if n%2 else 1))
                and (r["track_id"]==target or r["state"]=="UPRIGHT") for r in rows))
        if name == "static_boxes_and_empty_room":
            checks.append(not rows)
        event = frame["triggered_event"]
        if event:
            events.append(event)
            checks.append(0 <= event["score"] <= 100 and
                          event["uart_line"] == "FALL:%d\n"%event["score"])
        if rows:
            row = next((r for r in rows if r["track_id"]==target),rows[0])
            if row["state"] == "FALL_CANDIDATE" and (not states or states[-1] != row["state"]):
                candidate_since = t
            if event:
                minimum = detector.cfg.strong_confirm_sec if event["fast"] else detector.cfg.confirm_sec
                checks.append(candidate_since is not None and t-candidate_since >= minimum)
            states.append(row["state"])
        frames.append([[r["track_id"], r["state"],round(r["torso_deg"],1),
                        round(r["drop_vel"],2), [[round(x),round(y)] if c>=0.25 else None
                        for x,y,c in people[r["person_index"]]]] for r in rows])
    expected = (name.startswith("sudden")
                or name in ("stumble_then_delayed_fall", "fall_from_chair", "multi_person", "cooldown"))
    checks.append(len(events)==int(expected))
    if expected:
        checks.append("FALL_CANDIDATE" in states and states[-1]=="FALL_CONFIRMED")
    if name == "multi_person":
        checks.append(all(e["track_id"]==target for e in events))
    if name == "slow_lie_down":
        checks.append("LYING_SLOW" in states)
    if name == "fall_then_quick_recovery":
        checks.append("FALL_CANDIDATE" in states and states[-1]=="UPRIGHT")
    return all(checks), frames, events


PAGE = """<!doctype html><meta charset="utf-8"><title>Call Stand motion lab</title>
<style>body{background:#101a24;color:#eff5f9;font:17px system-ui;max-width:760px;margin:4vh auto;padding:1rem}
canvas{background:#192935;width:100%;border-radius:8px;margin:.5rem 0}button,select,input{padding:.5rem}
input{width:55%}small{color:#adc5d1}</style><h1>Call Stand motion lab</h1>
<label>Scenario <select id="scene"></select></label> <label>Track <select id="track"></select></label>
<canvas id="view" width="640" height="480"></canvas><button id="play">Pause</button>
<input aria-label="Playback position" type="range" min="0" id="seek"><output id="stamp"></output>
<p id="metrics"></p><small>Torso angle (blue, 0-90 degrees) / descent speed (amber, 0-4 heights/s)</small>
<canvas id="plot" width="640" height="105"></canvas><script>
const data=DATA, edges=[[0,1],[0,2],[1,3],[2,4],[3,5],[4,6],[5,6],[5,7],[7,9],[6,8],[8,10],
[5,11],[6,12],[11,12],[11,13],[13,15],[12,14],[14,16]];
const colors={UPRIGHT:'#55da98',LYING_SLOW:'#5ed9e9',FALL_CONFIRMED:'#ff746c'};
let frames, i=0, running=true;
function line(c,x,y,u,v){c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke()}
function render(){
 const c=view.getContext('2d'),g=plot.getContext('2d');
 c.clearRect(0,0,640,480);g.clearRect(0,0,640,105);c.lineWidth=3;
 for(const [id,state,a,v,p] of frames[i]){
 c.strokeStyle=c.fillStyle=colors[state]||'#ffcd56';
 for(const [a,b] of edges)if(p[a]&&p[b])line(c,...p[a],...p[b]);
 for(const q of p)if(q){c.beginPath();c.arc(...q,3,0,7);c.fill()}
 }
 const selected=f=>f.find(r=>r[0]==track.value), r=selected(frames[i]);
 metrics.textContent=r?r[1]+'   |   '+r[2]+' degrees   |   '+r[3]+' heights/s':'Empty room';
 for(const [k,max,color] of [[2,90,'#75beff'],[3,4,'#ffcb68']]){
 g.strokeStyle=color;g.beginPath();let gap=true;
 frames.forEach((f,j)=>{let r=selected(f);if(!r){gap=true;return}
 let x=639*j/(frames.length-1),y=99-94*Math.min(1,r[k]/max);
 if(gap)g.moveTo(x,y);else g.lineTo(x,y);gap=false});g.stroke()}
 g.strokeStyle='white';let x=i*639/(frames.length-1);line(g,x,0,x,105);
 seek.value=i;stamp.value=(i/15).toFixed(2)+' s';
}
function load(){frames=data[scene.value];i=0;seek.max=frames.length-1;track.replaceChildren();
 for(const id of new Set(frames.flat().map(r=>r[0])))track.add(new Option(id,id));render()}
for(const name of Object.keys(data))scene.add(new Option(name.replaceAll('_',' '),name));
scene.onchange=load;track.onchange=render;seek.oninput=()=>{i=+seek.value;render()};
play.onclick=()=>{running=!running;play.textContent=running?'Pause':'Play'};
load();setInterval(()=>{if(running){i=(i+1)%frames.length;render()}},1000/15)
</script>"""


def check_sampling():
    # Exercise frame-rate and phase changes, including a brief loss of pose.
    for name in NAMES[:10]:
        for fps in (5, 10, 15, 30):
            for phase in range(5):
                detector = PoseFallDetector()
                rng = random.Random(42)
                count = 0
                for i in range(6*fps):
                    t = (i+phase/5)/fps
                    pose = skeleton(name, t, 230, rng)
                    missing = name == "sudden_side_fall" and 1.55 <= t < 1.72
                    result = detector.update([] if missing else [pose], t)
                    if result["triggered_event"]:
                        assert not missing
                        count += 1
                assert count == int(name in NAMES[:5]), (name, fps, phase, count)
    print("PASS 200 sampling and recovery checks")


def main():
    check_sampling()
    detector = PoseFallDetector()
    rng = random.Random(42)
    for i in range(150):
        t = i / 15
        pose = skeleton("sudden_side_fall", t, 230, rng)
        if detector.update([pose], t)["status"] == "FALL_CANDIDATE":
            detector.update([], t + 0.1)
            after = detector.update([pose], t + 2.1)
            assert after["status"] != "FALL_CONFIRMED" and not after["triggered_event"]
            break
    else:
        raise AssertionError("Expected a fall candidate before the observation gap")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--html", type=Path, default=Path(__file__).with_name("sim_report.html"))
    args = parser.parse_args()
    data, failures = {}, []
    for name in NAMES:
        ok, data[name], events = simulate(name)
        if not ok:
            failures.append(name)
        print("%s %-28s %s" % ("PASS" if ok else "FAIL", name,
                                ", ".join(e["uart_line"].strip() for e in events) or "no event"))
    args.html.write_text(PAGE.replace("=DATA,", "="+json.dumps(data,separators=(",",":"))+","))
    print("%d/%d passed. Report: %s" % (len(NAMES)-len(failures), len(NAMES), args.html))
    return bool(failures)


if __name__ == "__main__":
    raise SystemExit(main())
