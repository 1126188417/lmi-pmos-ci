#!/usr/bin/python3 -I
"""Touch-only recovery for lmi. No shell, credential files or network logging."""
import getpass
from pathlib import Path
import string
import subprocess
import sys
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk, Gdk

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
V = GLib.Variant
ROWS = ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"]
SYMS = [string.punctuation[i:i+8] for i in range(0, 32, 8)]


def request(ssid, key, dev, ap, sae=False):
    if not (1 <= len(ssid) <= 32 and key.isascii() and key.isprintable()
            and (8 <= len(key) <= 63 or
                 (not sae and len(key) == 64 and all(c in string.hexdigits for c in key)))):
        raise ValueError
    profile = {
        "connection": {"type": V("s", "802-11-wireless"),
                       "id": V("s", "B19 Wi-Fi"),
                       "autoconnect": V("b", False),
                       "permissions": V("as", ["user:" + getpass.getuser() + ":"])},
        "802-11-wireless": {"ssid": V("ay", ssid)},
        "802-11-wireless-security": {"key-mgmt": V("s", "sae" if sae else "wpa-psk"),
                                     "psk": V("s", key)}
    }
    return V("(a{sa{sv}}ooa{sv})", (profile, dev, ap, {"persist": V("s", "volatile")}))


def call(bus, path, iface, method, params=None, dest=NM):
    return bus.call_sync(dest, path, iface, method, params, None,
                         Gio.DBusCallFlags.NONE, 2500, None).unpack()[0]


def prop(bus, path, iface, name):
    return call(bus, path, "org.freedesktop.DBus.Properties", "Get",
                V("(ss)", (NM + iface, name)))


def networks(bus):
    found = {}
    for dev in call(bus, ROOT, NM, "GetDevices"):
        if prop(bus, dev, ".Device", "DeviceType") != 2:
            continue
        for ap in prop(bus, dev, ".Device.Wireless", "AccessPoints"):
            try:
                info = call(bus, ap, "org.freedesktop.DBus.Properties",
                            "GetAll", V("(s)", (NM + ".AccessPoint",)))
                ssid = bytes(info["Ssid"])
                flags = info["RsnFlags"] | info["WpaFlags"]
                if not ssid or not (flags & (0x100 | 0x400)):
                    continue
                sae = not (flags & 0x100)
                if ssid not in found or info["Strength"] > found[ssid][0]:
                    found[ssid] = (info["Strength"], ssid, dev, ap, sae)
            except GLib.Error:
                continue
    return sorted(found.values(), reverse=True)


def diagnostics():
    def read(path):
        try:
            return path.read_text().strip()
        except OSError:
            return "?"
    udc = [read(p / "state") for p in Path("/sys/class/udc").glob("*")]
    net = [p.name for p in Path("/sys/class/net").glob("*")
           if p.name.startswith(("usb", "rndis", "ncm", "wlan", "enx"))]
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        owner = call(bus, "/org/freedesktop/DBus", "org.freedesktop.DBus",
                     "NameHasOwner", V("(s)", ("sm.puri.OSK0",)), "org.freedesktop.DBus")
    except GLib.Error:
        owner = "?"
    return ("USB " + (", ".join(udc) or "无控制器") +
            "\n网卡 " + (", ".join(net) or "未发现") +
            "\nOSK " + str(owner) + "   SSH " +
            ("运行中" if Path("/run/sshd.pid").exists() else "未确认"))


def button(text, action):
    widget = Gtk.Button.new_with_label(text)
    widget.connect("clicked", lambda *_: action())
    return widget


class App(Gtk.Window):
    def __init__(self, test=False):
        super().__init__(title="B19 联网助手")
        self.connect("destroy", Gtk.main_quit)
        self.set_default_size(340, 570)
        css = Gtk.CssProvider()
        css.load_from_data(b"button {padding: 2px; min-width: 18px; min-height: 36px;}")
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css, 600)
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.add(scroll)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5, margin=8)
        scroll.add(box)
        self.status = Gtk.Label(label="请在系统设置中打开 Wi-Fi")
        self.status.set_line_wrap(True)
        self.status.set_max_width_chars(26)
        box.add(self.status)
        self.choice = Gtk.ComboBoxText()
        self.choice.connect("changed", lambda *_: self.secret.set_text(""))
        box.add(self.choice)
        self.secret = Gtk.Entry(visibility=False, placeholder_text="用下方按键输入密码")
        self.secret.set_input_purpose(Gtk.InputPurpose.PASSWORD)
        self.secret.set_can_focus(False)
        box.add(self.secret)
        self.keys = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        box.add(self.keys)
        self.upper = self.symbol = False
        self.draw_keys()
        self.row(box, [("大小写", self.shift), ("符号", self.symbols),
                       ("空格", lambda: self.type_key(" ")), ("退格", self.erase)])
        self.connect_btn = button("临时连接", self.join)
        actions = Gtk.Box(spacing=4, homogeneous=True)
        for item in (button("刷新", self.refresh), self.connect_btn, button("诊断", self.diag)):
            actions.add(item)
        box.add(actions)
        box.add(button("启动屏幕键盘", self.keyboard))
        box.add(Gtk.Label(label="断开后需重新输入密码"))
        self.aps = []
        self.bus = None
        self.show_all()
        if not test:
            GLib.idle_add(self.refresh)

    def row(self, box, items):
        row = Gtk.Box(spacing=2, homogeneous=True)
        for label, action in items:
            row.add(button(label, action))
        box.add(row)

    def draw_keys(self):
        for child in self.keys.get_children():
            child.destroy()
        for row in SYMS if self.symbol else ROWS:
            letters = row.upper() if self.upper else row
            self.row(self.keys, [(c, lambda c=c: self.type_key(c)) for c in letters])
        self.keys.show_all()

    def shift(self):
        self.upper = not self.upper
        self.symbol = False
        self.draw_keys()

    def symbols(self):
        self.symbol = not self.symbol
        self.draw_keys()

    def type_key(self, char):
        if self.choice.get_active() >= 0 and len(self.secret.get_text()) < 64:
            self.secret.set_text(self.secret.get_text() + char)

    def erase(self):
        self.secret.set_text(self.secret.get_text()[:-1])

    def diag(self):
        self.status.set_text(diagnostics())

    def keyboard(self):
        try:
            bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            owner = call(bus, "/org/freedesktop/DBus", "org.freedesktop.DBus",
                         "NameHasOwner", V("(s)", ("sm.puri.OSK0",)), "org.freedesktop.DBus")
            if owner:
                call(bus, "/sm/puri/OSK0", "sm.puri.OSK0", "SetVisible",
                     V("(b)", (True,)), "sm.puri.OSK0")
            else:
                subprocess.Popen(["/usr/bin/squeekboard"], stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
            GLib.timeout_add(1500, self.diag)
        except (GLib.Error, OSError):
            self.status.set_text("键盘请求失败，可继续用下方按键")

    def refresh(self):
        self.aps = []
        self.choice.remove_all()
        self.secret.set_text("")
        try:
            self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            self.aps = networks(self.bus)
            for level, name, *_ in self.aps:
                title = name.decode("utf-8", "replace")
                self.choice.append_text(f"{level}%  {title[:12]}" + ("…" if len(title) > 12 else ""))
            if self.aps:
                self.status.set_text("选择网络后输入密码")
            else:
                self.status.set_text("未发现个人加密网络，打开 Wi-Fi 后稍等再刷新")
        except GLib.Error:
            self.status.set_text("无法读取无线网卡，请点诊断")

    def join(self):
        idx = self.choice.get_active()
        if idx < 0:
            self.status.set_text("请先选择网络")
            return
        _, name, dev, ap, sae = self.aps[idx]
        try:
            params = request(name, self.secret.get_text(), dev, ap, sae)
        except ValueError:
            self.status.set_text("请检查密码长度，通常为 8 到 63 位")
            return
        self.secret.set_text("")
        self.connect_btn.set_sensitive(False)
        self.choice.set_sensitive(False)
        self.status.set_text("正在连接…")
        self.bus.call(NM, ROOT, NM, "AddAndActivateConnection2", params, None,
                      Gio.DBusCallFlags.NONE, 45000, None, self.started)

    def started(self, bus, result, *_):
        try:
            _, active, _ = bus.call_finish(result).unpack()
            self.left = 45
            GLib.timeout_add(1000, self.check, active)
        except GLib.Error:
            self.done("连接请求失败，请检查权限或刷新网络")

    def check(self, active):
        self.left -= 1
        try:
            state = prop(self.bus, active, ".Connection.Active", "State")
        except GLib.Error:
            state = 4
        if state == 2:
            self.done("Wi-Fi 已连接，互联网尚未验证")
        elif state >= 3 or self.left == 0:
            self.done("未确认连接，请检查密码和信号")
        else:
            return True
        return False

    def done(self, message):
        self.connect_btn.set_sensitive(True)
        self.choice.set_sensitive(True)
        self.status.set_text(message)


if __name__ == "__main__":
    App()
    Gtk.main()
