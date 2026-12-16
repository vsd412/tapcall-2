"""Build local recording tests or an explicitly selected phone or stand adapter."""
import argparse
import inspect
from pathlib import Path

from build_focus import live_window, source, write
from event_video import EventVideo
from stand_boot import open_camera_menu
from video_review import Engine


def recording(home, target, pre=10, post=10, suspects=False, seconds=180, test_at=0, load=False,
              phone=False, wireless=False, wireless_test=False):
    EventVideo(None, pre, post)
    if wireless or wireless_test:
        if phone or test_at or load or (wireless and wireless_test) or pre not in (5, 10) or post != 10:
            raise ValueError('Use a separate stand build with 5 or 10 s pre-roll and 10 s post-roll')
    if not 1 <= seconds <= 300 or test_at < 0 or (test_at and test_at + post + 1 > seconds):
        raise ValueError('Allow time to finish the test clip within 300 seconds')
    mode = 'load' if load else 'rescue'
    root = Path(__file__).parent
    code = source(target.parent, Engine(home).params)
    camera = (root/'k230_fall_stand.py').read_text()
    code += '\n' + camera[camera.index('def draw(osd,'):camera.index('def main(')]
    code += '\n' + inspect.getsource(live_window)
    code += '\n' + inspect.getsource(EventVideo)
    code += '\n' + (root/'camera_video.py').read_text().replace('from event_video import EventVideo\n', '')
    init = 'CameraVideo(PRE_SECONDS, POST_SECONDS, SAVE_SUSPECTS, TEST_AT_SECONDS)'
    if phone or wireless or wireless_test:
        if test_at or load:
            raise ValueError('Phone mode cannot inject a test or load event')
        code += '\n' + (root/'phone_video.py').read_text()
        init = 'PhoneVideo(TC_SESSION, TC_PRE, TC_SUSPECTS, TC_TRIAL)'
    if wireless or wireless_test:
        for module in ('wifi_clip.py', 'button_pair.py', 'wifi_video.py'):
            code += '\n' + (root/module).read_text()
        init = 'StandVideo(PRE_SECONDS, SAVE_SUSPECTS, %r)' % wireless_test
        seconds = 40 if wireless_test else 0
    code = ("""# Local recording test. UART OFF. No audio. No automatic startup.
PRE_SECONDS = %d
POST_SECONDS = %d
SAVE_SUSPECTS = %r
TEST_AT_SECONDS = %d
""" % (pre, post, suspects, test_at)) + code + """
print('Local camera recording UART OFF')
pl = PipeLine(rgb888p_size=[640,480], display_size=[640,480], display_mode='lcd')
app = None
recorder = %s
try:
    recorder.create(pl)
    app = PoseApp()
    app.configure()
    pl.sensor.run()
    summary = live_window(pl, app, %r, %s, recorder)
    time.sleep_ms(400)
finally:
    recorder.close()
    if hasattr(recorder, 'shutdown'):
        recorder.shutdown()
    if app:
        app.deinit()
    pl.destroy()
    gc.collect()
    nn.shrink_memory_pool()
print('Camera test finished', summary)
""" % (init, mode, '28 if TC_TRIAL else %d' % seconds if phone else str(seconds))
    if wireless:
        code += "\n" + inspect.getsource(open_camera_menu)
        code += """
if summary == 'menu':
    del recorder, app, pl
    gc.collect()
    open_camera_menu()
"""
    if wireless or wireless_test:
        name = 'tapcall_wireless.py' if wireless else 'tapcall_wireless_test.py'
        if target.name != name:
            raise ValueError('Use the dedicated filename ' + name)
        header = 'Live stand alerts enabled' if wireless else 'Wi-Fi self-test. UART OFF'
        code = code.replace('Local recording test. UART OFF', header).replace(
            'Local camera recording UART OFF', header).replace('TEST_ONLY = True', 'TEST_ONLY = %r' % wireless_test)
        compile(code, str(target), 'exec')
        with target.open('x', encoding='utf-8') as f:
            f.write(code)
    else:
        write(target, code)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=Path)
    parser.add_argument('target', type=Path)
    parser.add_argument('--pre', type=int, default=10)
    parser.add_argument('--post', type=int, default=10)
    parser.add_argument('--suspects', action='store_true')
    parser.add_argument('--seconds', type=int, default=180)
    parser.add_argument('--test-at', type=int, default=0,
                        help='Inject one test event at this second. Zero disables it.')
    parser.add_argument('--load', action='store_true', help='Force two pose passes per frame')
    parser.add_argument('--phone', action='store_true', help='USB phone session only, no test trigger')
    parser.add_argument('--wireless', action='store_true', help='Live stand alerts until manually stopped')
    parser.add_argument('--wireless-test', action='store_true', help='40 s wireless test, no UART')
    recording(**vars(parser.parse_args()))
