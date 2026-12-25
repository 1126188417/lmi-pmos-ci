from pathlib import Path
from runpy import run_path
import sys
from types import SimpleNamespace
import string

m = SimpleNamespace(**run_path("packages/device-xiaomi-lmi/lmi-connect.py", run_name="lmi"))
assert set(''.join(m.SYMS)) == set(string.punctuation)
assert set(''.join(m.ROWS)) == set(string.digits + string.ascii_lowercase)
for key in ("", "1234567", "X"*64, "A"*65, "a"*10+"\n"):
    try:
        m.request(b"fixture", key, "/d", "/ap")
    except ValueError:
        continue
    raise AssertionError
for sae in (False, True):
    v = m.request("测试".encode(), 'x$"#a!bq', '/dev', '/ap', sae)
    assert v.get_type_string() == "(a{sa{sv}}ooa{sv})"
    p, d, a, opt = v.unpack()
    assert opt == {"persist":"volatile"} and not p['connection']['autoconnect']
    assert p['802-11-wireless-security']['key-mgmt'] == ('sae' if sae else 'wpa-psk')
    assert bytes(p['802-11-wireless']['ssid']) == "测试".encode()
class Fake:
    def call_sync(self, dest, path, iface, method, params, *_):
        if method == "GetDevices":
            return m.V("(ao)", (["/wifi"],))
        if method == "Get":
            data = m.V("u", 2) if params.unpack()[1] == "DeviceType" else m.V("ao", ["/weak","/strong","/open"])
            return m.V("(v)", (data,))
        return m.V("(a{sv})", ({"Ssid":m.V("ay", b"test"), "WpaFlags":m.V("u",0),
                                  "RsnFlags":m.V("u",0 if path == "/open" else 256),
                                  "Strength":m.V("y",90 if path == "/strong" else 20)},))
assert m.networks(Fake()) == [(90, b"test", "/wifi", "/strong", False)]
print("PASS: mock Wi-Fi, SSIDs, secrets and keyboard layouts")
if "--gui" in sys.argv:
    app = m.App(test=True)
    app.choice.append_text("test network")
    app.choice.set_active(0)
    for c in "qZ1!@. ":
        if c == " ":
            app.type_key(" ")
            continue
        if c.isupper():
            app.shift()
        if c in string.punctuation and not app.symbol:
            app.symbols()
        next(b for row in app.keys.get_children() for b in row.get_children()
             if b.get_label()==c).clicked()
    app.erase()
    assert not app.secret.get_visibility() and app.secret.get_text()=="qZ1!@."
    assert app.get_preferred_width()[0] <= 360, app.get_preferred_width()
    print("PASS: virtual GTK touch controls, minimum width", app.get_preferred_width()[0])
