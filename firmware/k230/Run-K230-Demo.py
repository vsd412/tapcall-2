# Open this file in CanMV IDE K230, connect to the prepared camera and click Run.
# Only the verified three-minute demo can run. No file is changed.
import binascii
import hashlib
import os

with open('/sdcard/tapcall_focus_demo.py', 'rb') as demo_file:
    source = demo_file.read(62190)
if (len(source) != 62189 or binascii.hexlify(hashlib.sha256(source).digest()) !=
        b'3b8f06ff994933d4e1dbef87e061bfec0e7ec269c822578530abdc456069e26e'):
    raise ValueError('Unexpected demo script. Check the original demo card.')
if os.stat('/sdcard/kmodel/yolov8n-pose.kmodel')[6] != 3665056:
    raise ValueError('Check the pose model on the original demo card.')
print('Starting local camera demo. UART OFF. 180 seconds.')
exec(source.decode())
