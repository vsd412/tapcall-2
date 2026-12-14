"""Call Stand camera entry point for CanMV."""
TEST_ONLY = False

import gc
import os
import sys
import time

for _p in ("/sdcard", "/sdcard/app"):
    if _p not in sys.path:
        sys.path.append(_p)

from libs.PipeLine import PipeLine
from libs.AIBase import AIBase
from libs.AI2D import Ai2d
from machine import TOUCH
import nncase_runtime as nn
import ulab.numpy as np
import aidemo
from fall_logic import PoseFallDetector

EDGES = [(0,1),(0,2),(1,3),(2,4),(3,5),(4,6),(5,6),(5,7),(7,9),
         (6,8),(8,10),(5,11),(6,12),(11,12),(11,13),(13,15),(12,14),(14,16)]
COLORS = {"UPRIGHT": (255,60,220,110), "BENDING_OR_LOW": (255,255,205,0),
          "FALL_CANDIDATE": (255,255,205,0), "LYING_SLOW": (255,50,215,240),
          "FALL_CONFIRMED": (255,255,55,55)}


class PoseApp(AIBase):
    def __init__(self):
        super().__init__("/sdcard/kmodel/yolov8n-pose.kmodel", [320,320], [640,480], 0)
        self.ai2d = Ai2d(0)

    def configure(self):
        self.ai2d.set_ai2d_dtype(nn.ai2d_format.NCHW_FMT, nn.ai2d_format.NCHW_FMT,
                                 np.uint8, np.uint8)
        # 640x480 scales to 320x240, centered on the square model canvas.
        self.ai2d.pad([0,0,0,0,40,40,0,0], 0, [0,0,0])
        self.ai2d.resize(nn.interp_method.tf_bilinear, nn.interp_mode.half_pixel)
        self.ai2d.build([1,3,480,640], [1,3,320,320])

    def postprocess(self, results):
        return aidemo.person_kp_postprocess(results[0], [480,640], [320,320], 0.35, 0.40)


def parse_people(res):
    boxes = res[0] if res and len(res) >= 2 and res[0] else []
    poses = res[1] if boxes else []
    persons = []
    for i in range(min(len(boxes), len(poses) if poses is not None else 0)):
        try:
            row = poses[i]
            if len(row) == 17:
                points = [[float(p[0]), float(p[1]), float(p[2])] for p in row]
                if all(abs(x) < 1e7 and abs(y) < 1e7 and 0 <= c <= 1
                       for x, y, c in points):
                    persons.append(points)
        except (TypeError, IndexError, KeyError, ValueError, OverflowError):
            continue
    return len(boxes), persons


def draw(osd, persons, frame, fps, last, disp_size):
    osd.clear()
    dw, dh = disp_size[0], disp_size[1]
    sx, sy = dw / 640.0, dh / 480.0
    angle = speed = 0
    for row in frame["tracks"]:
        color = COLORS[row["state"]]
        pts = persons[row["person_index"]]
        for a,b in EDGES:
            x,y,c = pts[a]
            u,v,d = pts[b]
            if min(c,d) >= 0.25:
                osd.draw_line(int(x*sx),int(y*sy),int(u*sx),int(v*sy),color,3)
        for x,y,c in pts:
            if c >= 0.25:
                osd.draw_circle(int(x*sx),int(y*sy),3,color,2)
        if row["state"] == frame["status"]:
            angle, speed = row["torso_deg"], row["drop_vel"]
    osd.draw_rectangle(0,0,dw,29,color=(210,16,24,32),fill=True)
    osd.draw_string_advanced(5,2,17,"%s  %.1f FPS  %.0f deg  %.2f H/s  %s" %
                             (frame["status"],fps,angle,speed,last),color=(255,255,255,255))


def main(shadow=None, motion=None, landing=None):
    if landing is not None and motion is None:
        raise ValueError("Landing review requires motion review")
    if motion is not None and shadow is None:
        raise ValueError("Motion review requires the shadow model")
    if shadow is not None and not TEST_ONLY:
        raise ValueError("Shadow diagnostics require UART-disabled test mode")
    pl = PipeLine(rgb888p_size=[640,480], display_size=[640,480], display_mode="lcd")
    app = uart = touch = None
    try:
        pl.create(to_ide=True)
        disp_size = pl.get_display_size()
        app = PoseApp()
        app.configure()
        try:
            touch = TOUCH(0)
        except Exception as exc:
            print("Touch unavailable", exc)
        detector = PoseFallDetector()
        if not TEST_ONLY:
            try:
                try:
                    from ybUtils.YbUart import YbUart
                except ImportError:
                    from YbUart import YbUart
                uart = YbUart(baudrate=115200)
                if not hasattr(uart, "uart"):
                    uart = None
            except Exception as exc:
                print("UART unavailable", exc)
        else:
            print("Camera test only. UART disabled.")
        # Let the IDE interrupt the loop even when the camera returns no frame.
        exitpoint = getattr(os, "exitpoint", None)
        if exitpoint and hasattr(os, "EXITPOINT_ENABLE"):
            exitpoint(os.EXITPOINT_ENABLE)
        start = prev = time.ticks_ms()
        elapsed = 0
        confirmed_at = -3000
        confirmation = ""
        last = "TEST" if TEST_ONLY else "--"
        while True:
            if exitpoint:
                exitpoint()
            if TEST_ONLY and time.ticks_diff(time.ticks_ms(), start) >= 300000:
                break
            if touch:
                hits = touch.read(1)
                if hits and hits[0].event == TOUCH.EVENT_DOWN and hits[0].x < 100 and hits[0].y < 100:
                    break
            img = pl.get_frame()
            if img is None:
                continue
            res = app.run(img)
            box_count, persons = parse_people(res)
            now = time.ticks_ms()
            dt = max(1,time.ticks_diff(now,prev))
            prev = now
            elapsed += dt
            frame = detector.update(persons, elapsed/1000)
            event = frame["triggered_event"]
            if event:
                confirmed_at, confirmation = elapsed, "RULE"
                last = event["uart_line"].strip()
                if TEST_ONLY:
                    last = "TEST " + str(event["score"])
                print(last, "track", event["track_id"])
                if uart:
                    try:
                        uart.send(event["uart_line"])
                    except Exception as exc:
                        print("UART write failed", exc)
            if TEST_ONLY:
                print("TRACE", elapsed, dt, box_count, len(frame["tracks"]), frame["status"])
            draw(pl.osd_img, persons, frame, 1000/dt, last, disp_size)
            if shadow is not None:
                peak, last_hit = shadow.update(detector.tracks, frame["tracks"], elapsed)
                if last_hit == elapsed:
                    print("SHADOW", elapsed, peak)
                if motion is not None:
                    grid = sample_grid(img)
                    source = motion.update(elapsed, detector.tracks, frame["tracks"],
                                           grid, last_hit == elapsed)
                    if source:
                        print("REVIEW", elapsed, source)
                    notice = elapsed-motion.last_hit < 3000
                    label = motion.source + " REVIEW" if notice else "TEST"
                    if landing is not None:
                        hit = landing.update(elapsed, detector.tracks, frame["tracks"], grid, source)
                        if hit:
                            confirmed_at, confirmation = elapsed, hit[0]
                            print("LANDING", elapsed, hit[0], hit[1], hit[2])
                        if elapsed-confirmed_at < 3000:
                            label = confirmation + " FALL"
                    text = "%s  NN %.2f  UART OFF" % (label,peak)
                else:
                    notice = elapsed-last_hit < 3000
                    label = "REVIEW" if notice else "TEST"
                    text = "NN %s  %.2f  UART OFF" % (label,peak)
                color = (255,255,215,0) if notice else (255,255,255,255)
                if landing is not None and elapsed-confirmed_at < 3000:
                    color = (255,255,80,80)
                pl.osd_img.draw_rectangle(0,29,disp_size[0],29,color=(210,16,24,32),fill=True)
                pl.osd_img.draw_string_advanced(5,31,17,text,color=color)
            pl.show_image()
            gc.collect()
    except KeyboardInterrupt:
        pass
    finally:
        try:
            if uart:
                uart.deinit()
        finally:
            try:
                if app:
                    app.deinit()
            finally:
                pl.destroy()
                gc.collect()
                nn.shrink_memory_pool()


if __name__ == "__main__":
    main()
