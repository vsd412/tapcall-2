"""Install as main.py only on the exhibition camera with its original card."""


def open_camera_menu():
    """Keep the saved WLAN switch and the factory status bar in sync."""
    import ybMain.main as ui
    original_manager = ui.AppManager
    original_init = ui.wlan_init

    def manager(config, *args):
        instance = original_manager(config, *args)
        # The status thread disconnects a working link if this starts at zero.
        instance.logic_wifi_status = int(bool(config.get_section('WLAN').get('status', 0)))
        return instance

    def resume():
        # The stock wlan_init overwrites the switch with zero on every visit.
        # Leave changes to the user's own switch in Settings.
        try:
            saved = ui.config.get_section('WLAN')
            station = ui.ybnet.sta
            # In the menu, manual connect/disconnect takes priority.
            try:
                station.config(auto_reconnect=False)
            except Exception:
                pass
            if saved.get('status') and saved.get('SSID') and not station.isconnected():
                station.connect(saved['SSID'], saved.get('PASSWORD', ''))
        except Exception:
            print('Select a network in Settings.')

    ui.AppManager = manager
    ui.wlan_init = resume
    try:
        ui.start()
    finally:
        ui.AppManager = original_manager
        ui.wlan_init = original_init


if __name__ == '__main__':
    import time
    from ybUtils.YbKey import YbKey

    key = YbKey()
    use_key = False
    if key.is_pressed():
        time.sleep_ms(10)
        use_key = key.is_pressed()

    if use_key:
        # Release for settings. Keep holding for the maintenance console.
        for _ in range(160):
            time.sleep_ms(50)
            if not key.is_pressed():
                time.sleep_ms(30)
                if not key.is_pressed():
                    open_camera_menu()
                    break
    else:
        with open('/sdcard/tapcall_wireless.py', 'rb') as program:
            source = program.read()
        exec(source.decode())
