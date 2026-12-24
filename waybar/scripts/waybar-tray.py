#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
waybar-tray — системный трей попапом для waybar (Wayland / gtk-layer-shell)
Тот же стиль, что у widgetL / widgetM / waybar-sysinfo: один Cairo-холст, Catppuccin Mocha,
aurora-фон, градиентная рамка, пружинные анимации.

  sudo pacman -S python-gtk-layer-shell python-gobject python-cairo gdk-pixbuf2

Как это работает
  Трей в Linux — это протокол StatusNotifierItem (SNI) по D-Bus: приложения регистрируют иконки
  у «StatusNotifierWatcher», а «хост» (обычно waybar) их рисует. Этот скрипт — ещё один хост:
  читает список иконок, рисует их сеткой, шлёт клики (ЛКМ / СКМ / колесо) приложениям, а меню
  приложений (dbusmenu) рисует сам, в том же стиле, прямо внутри карточки (с подменю и прокруткой).

Два способа запуска
  A) Рядом со штатным tray waybar — просто запускай попап. Watcher держит waybar, иконки
     остаются и в панели. Чтобы в панели их не было, трей-модуль из waybar надо убрать (см. B).
  B) Вместо tray waybar — убрать модуль "tray" из конфига waybar и поднять фоновый watcher:
         exec-once = python3 ~/.config/bin/waybar-tray.py --daemon
     Попап дальше работает как обычно. Без watcher'а приложения не покажут иконки вообще.
     (Если запустить только попап, а watcher'а нет, попап сам станет им, но только пока открыт.)

Кнопка в waybar (custom-модуль):
      "custom/tray": { "format": "󰀻", "tooltip": false,
                       "on-click": "python3 ~/.config/bin/waybar-tray.py" }

Управление
  ЛКМ по иконке — открыть приложение (если у иконки только меню — откроется меню)
  ПКМ по иконке — меню приложения;  СКМ — второе действие;  колесо над иконкой — Scroll
  в меню: ЛКМ — пункт, ← / Esc / ПКМ — назад, ↑ ↓ Enter — с клавиатуры, колесо — прокрутка
  Esc / q — закрыть (в меню Esc = назад); повторный запуск = закрыть (toggle)

Отладка:  waybar-tray.py --list   — напечатать, что видит хост
"""

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GtkLayerShell', '0.1')
gi.require_version('Pango', '1.0')
gi.require_version('PangoCairo', '1.0')
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import Gtk, Gdk, GtkLayerShell, GLib, Gio, Pango, PangoCairo, GdkPixbuf

import cairo
import math
import os
import re
import signal
import sys
import tempfile
import time


# ═════════════════════════════════════════════════════════════
#  НАСТРОЙКИ
# ═════════════════════════════════════════════════════════════
ANCHOR       = 'left'       # 'left' | 'right' | 'center'
X_OFFSET     = 430            # отступ от края (подгони под положение кнопки в waybar)
TOP_TARGET   = 42            # отступ сверху (под waybar)
NAMESPACE    = 'waybar-tray' # для layerrule в Hyprland (blur / ignore_alpha)

CARD_W       = 360
CARD_RADIUS  = 24
CARD_OPACITY = 0.96          # < 1 -> сквозь карточку видно blur композитора
PAD          = 16
M            = 22            # запас вокруг карточки под тень/свечение

FONT         = 'JetBrainsMono Nerd Font'

ANIM_FPS     = 60
OPEN_DUR     = 0.55
CLOSE_DUR    = 0.26
IDLE_FPS     = 20            # частота перерисовки в покое (aurora-фон)

COLS         = 6             # иконок в ряду
ROWS_MAX     = 5             # максимум рядов (больше иконок не показываем)
ICON_PX      = 26            # размер иконки в ячейке
SHOW_PASSIVE = True          # показывать «спящие» (Passive) иконки приглушённо
CLOSE_AFTER_ACTIVATE = True  # закрывать попап после клика по иконке
CLOSE_AFTER_MENU     = True  # закрывать попап после выбора пункта меню
TOGGLE       = True          # повторный запуск закрывает окно

# Catppuccin Mocha
LAVENDER = (0.706, 0.745, 0.996)   # #b4befe
MAUVE    = (0.796, 0.651, 0.969)   # #cba6f7
BLUE     = (0.537, 0.706, 0.980)   # #89b4fa
TEAL     = (0.580, 0.886, 0.835)   # #94e2d5
GREEN    = (0.651, 0.890, 0.631)   # #a6e3a1
PEACH    = (0.980, 0.702, 0.529)   # #fab387
RED      = (0.953, 0.545, 0.659)   # #f38ba8
TEXT     = (0.804, 0.839, 0.957)   # #cdd6f4
SUBTEXT  = (0.651, 0.678, 0.784)   # #a6adc8
TINT     = (0.130, 0.130, 0.250)
WHITE    = (1.0, 1.0, 1.0)
DARK     = (0.10, 0.10, 0.18)


# ═════════════════════════════════════════════════════════════
#  D-BUS: СЛОЙ StatusNotifier (watcher + host + item + dbusmenu)
#  Не зависит от GTK — работает и в режиме --daemon.
# ═════════════════════════════════════════════════════════════
SNW_NAME  = 'org.kde.StatusNotifierWatcher'
SNW_PATH  = '/StatusNotifierWatcher'
SNW_IFACE = 'org.kde.StatusNotifierWatcher'
SNI_IFACE = 'org.kde.StatusNotifierItem'
DBM_IFACE = 'com.canonical.dbusmenu'
PROPS_IFACE = 'org.freedesktop.DBus.Properties'

WATCHER_XML = """
<node>
  <interface name="org.kde.StatusNotifierWatcher">
    <method name="RegisterStatusNotifierItem"><arg type="s" name="service" direction="in"/></method>
    <method name="RegisterStatusNotifierHost"><arg type="s" name="service" direction="in"/></method>
    <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
    <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
    <property name="ProtocolVersion" type="i" access="read"/>
    <signal name="StatusNotifierItemRegistered"><arg type="s" name="service"/></signal>
    <signal name="StatusNotifierItemUnregistered"><arg type="s" name="service"/></signal>
    <signal name="StatusNotifierHostRegistered"/>
    <signal name="StatusNotifierHostUnregistered"/>
  </interface>
</node>
"""

NONE_FLAGS = Gio.DBusCallFlags.NONE


def split_item_key(key):
    """'bus/path' → (bus, path). Без пути — стандартный /StatusNotifierItem."""
    bus, sep, rest = key.partition('/')
    return bus, ('/' + rest) if sep else '/StatusNotifierItem'


def name_has_owner(conn, name):
    try:
        r = conn.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                           'NameHasOwner', GLib.Variant('(s)', (name,)), GLib.VariantType('(b)'),
                           NONE_FLAGS, 2000, None)
        return bool(r.unpack()[0])
    except GLib.Error:
        return False


class Watcher:
    """StatusNotifierWatcher: принимает регистрации иконок и хостов. Нужен, если его нет у waybar."""

    def __init__(self, conn, always_host=False):
        self.conn = conn
        self.items = []
        self.hosts = []
        self.always_host = always_host        # в daemon-режиме считаем, что хост «есть всегда»
        self._watch = {}
        self.owned = False
        info = Gio.DBusNodeInfo.new_for_xml(WATCHER_XML)
        self.reg_id = conn.register_object(SNW_PATH, info.interfaces[0],
                                           self._on_call, self._on_get, None)
        self.own_id = Gio.bus_own_name_on_connection(conn, SNW_NAME, Gio.BusNameOwnerFlags.NONE,
                                                     self._acquired, self._lost)

    def _acquired(self, *_a):
        self.owned = True
        if self.always_host:
            self._emit('StatusNotifierHostRegistered', GLib.Variant('()', ()))

    def _lost(self, *_a):
        self.owned = False

    def _emit(self, name, params):
        try:
            self.conn.emit_signal(None, SNW_PATH, SNW_IFACE, name, params)
        except GLib.Error:
            pass

    def _watch_name(self, bus):
        if bus in self._watch:
            return
        self._watch[bus] = Gio.bus_watch_name_on_connection(
            self.conn, bus, Gio.BusNameWatcherFlags.NONE, None, self._vanished)

    def _vanished(self, _conn, name, *_a):
        wid = self._watch.pop(name, None)
        if wid is not None:
            Gio.bus_unwatch_name(wid)
        for key in [k for k in self.items if split_item_key(k)[0] == name]:
            self.items.remove(key)
            self._emit('StatusNotifierItemUnregistered', GLib.Variant('(s)', (key,)))
        if name in self.hosts:
            self.hosts.remove(name)
            if not self.hosts and not self.always_host:
                self._emit('StatusNotifierHostUnregistered', GLib.Variant('()', ()))

    def _on_call(self, conn, sender, path, iface, method, params, invocation, *_a):
        (service,) = params.unpack()
        if method == 'RegisterStatusNotifierItem':
            if service.startswith('/'):                    # libappindicator: передаёт только путь
                bus, ipath = sender, service
            else:                                           # Qt: передаёт своё имя на шине
                bus, ipath = service, '/StatusNotifierItem'
            key = bus + ipath
            if key not in self.items:
                self.items.append(key)
                self._watch_name(bus)
                self._emit('StatusNotifierItemRegistered', GLib.Variant('(s)', (key,)))
        elif method == 'RegisterStatusNotifierHost':
            if service not in self.hosts:
                self.hosts.append(service)
                self._watch_name(service)
                self._emit('StatusNotifierHostRegistered', GLib.Variant('()', ()))
        invocation.return_value(None)

    def _on_get(self, conn, sender, path, iface, prop, *_a):
        if prop == 'RegisteredStatusNotifierItems':
            return GLib.Variant('as', list(self.items))
        if prop == 'IsStatusNotifierHostRegistered':
            return GLib.Variant('b', bool(self.hosts) or self.always_host)
        if prop == 'ProtocolVersion':
            return GLib.Variant('i', 0)
        return None


def clean_label(s):
    """dbusmenu: '_' — мнемоника (убираем), '__' — настоящее подчёркивание."""
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '_':
            if i + 1 < len(s) and s[i + 1] == '_':
                out.append('_')
                i += 2
                continue
            i += 1
            continue
        out.append(c)
        i += 1
    return ''.join(out)


class MenuNode:
    __slots__ = ('id', 'label', 'enabled', 'visible', 'separator', 'toggle_type', 'toggle_state',
                 'icon_name', 'icon_data', 'has_sub', 'children')

    def __init__(self, nid, props, children):
        self.id = nid
        self.label = clean_label(str(props.get('label', '')))
        self.enabled = bool(props.get('enabled', True))
        self.visible = bool(props.get('visible', True))
        self.separator = props.get('type', 'standard') == 'separator'
        self.toggle_type = props.get('toggle-type', '') or ''
        self.toggle_state = int(props.get('toggle-state', -1))
        self.icon_name = props.get('icon-name', '') or ''
        self.icon_data = props.get('icon-data') or b''
        self.has_sub = props.get('children-display', '') == 'submenu' or bool(children)
        self.children = [parse_menu_node(c) for c in children]

    @property
    def shown_children(self):
        return [c for c in self.children if c.visible]


def parse_menu_node(t):
    nid, props, children = t
    return MenuNode(nid, props, children)


class DbusMenu:
    """Клиент com.canonical.dbusmenu: дерево меню + события."""

    def __init__(self, conn, bus, path):
        self.conn, self.bus, self.path = conn, bus, path
        self.on_update = None
        self._sub = conn.signal_subscribe(bus, DBM_IFACE, 'LayoutUpdated', path, None,
                                          Gio.DBusSignalFlags.NONE, self._sig, None)

    def close(self):
        if self._sub is not None:
            self.conn.signal_unsubscribe(self._sub)
            self._sub = None

    def _sig(self, *_a):
        if self.on_update:
            self.on_update()

    def _call(self, method, params, reply, cb):
        def done(conn, res, *_a):
            try:
                v = conn.call_finish(res)
            except GLib.Error:
                v = None
            if cb:
                cb(v)
        self.conn.call(self.bus, self.path, DBM_IFACE, method, params,
                       GLib.VariantType(reply) if reply else None, NONE_FLAGS, 3000, None, done, None)

    def load(self, cb):
        """AboutToShow(0) → GetLayout(0) → cb(root MenuNode | None)."""
        self._call('AboutToShow', GLib.Variant('(i)', (0,)), '(b)',
                   lambda _v: self.layout(0, lambda n: cb(n)))

    def layout(self, nid, cb):
        def got(v):
            if v is None:
                cb(None)
                return
            try:
                _rev, node = v.unpack()
                cb(parse_menu_node(node))
            except Exception:
                cb(None)
        self._call('GetLayout', GLib.Variant('(iias)', (nid, -1, [])), '(u(ia{sv}av))', got)

    def refresh_sub(self, node, cb):
        """Перед открытием подменю: AboutToShow(id) + GetLayout(id) → cb(MenuNode | None)."""
        self._call('AboutToShow', GLib.Variant('(i)', (node.id,)), '(b)',
                   lambda _v: self.layout(node.id, cb))

    def event(self, nid, name='clicked'):
        self._call('Event', GLib.Variant('(isvu)', (nid, name, GLib.Variant('i', 0), int(time.time()))),
                   None, None)


class Item:
    """Одна иконка трея (StatusNotifierItem)."""

    def __init__(self, host, key):
        self.host, self.conn, self.key = host, host.conn, key
        self.bus, self.path = split_item_key(key)
        self.info = {}
        self.loaded = False
        self.pixbuf = None
        self.overlay = None
        self._menu = None
        self._retries = 0
        self._subs = []
        for member in ('NewIcon', 'NewAttentionIcon', 'NewOverlayIcon', 'NewToolTip', 'NewTitle', 'NewStatus'):
            self._subs.append(self.conn.signal_subscribe(
                self.bus, SNI_IFACE, member, self.path, None, Gio.DBusSignalFlags.NONE, self._sig, None))
        self.refresh()

    def close(self):
        for s in self._subs:
            self.conn.signal_unsubscribe(s)
        self._subs = []
        if self._menu:
            self._menu.close()
            self._menu = None

    def _sig(self, *_a):
        self.refresh()

    def refresh(self):
        self.conn.call(self.bus, self.path, PROPS_IFACE, 'GetAll', GLib.Variant('(s)', (SNI_IFACE,)),
                       GLib.VariantType('(a{sv})'), NONE_FLAGS, 3000, None, self._got, None)

    def _got(self, conn, res, *_a):
        try:
            props = conn.call_finish(res).unpack()[0]
        except GLib.Error:
            if not self.loaded and self._retries < 3:        # приложение ещё не успело поднять объект
                self._retries += 1
                GLib.timeout_add(500, lambda: (self.refresh(), False)[1])
            elif not self.loaded:
                self.host.drop(self.key)
            return
        tt = props.get('ToolTip') or ('', [], '', '')
        self.info = {
            'id': str(props.get('Id', '')),
            'title': str(props.get('Title', '')),
            'status': str(props.get('Status', 'Active')),
            'icon_name': str(props.get('IconName', '')),
            'icon_pix': props.get('IconPixmap') or [],
            'att_name': str(props.get('AttentionIconName', '')),
            'att_pix': props.get('AttentionIconPixmap') or [],
            'overlay_name': str(props.get('OverlayIconName', '')),
            'theme_path': str(props.get('IconThemePath', '')),
            'tt_title': str(tt[2]) if len(tt) > 2 else '',
            'tt_desc': str(tt[3]) if len(tt) > 3 else '',
            'is_menu': bool(props.get('ItemIsMenu', False)),
            'menu': str(props.get('Menu', '')),
        }
        if self._menu is not None and self._menu.path != self.info['menu']:
            self._menu.close()
            self._menu = None
        try:
            self.pixbuf = pick_icon(self.info, ICON_PX)
            self.overlay = overlay_icon(self.info, 12)
        except Exception:
            self.pixbuf = self.overlay = None
        self.loaded = True
        self.host.changed()

    # ── свойства для UI ──
    @property
    def status(self):
        return self.info.get('status', 'Active')

    @property
    def name(self):
        i = self.info
        return i.get('title') or i.get('tt_title') or i.get('id') or self.bus

    @property
    def has_menu(self):
        m = self.info.get('menu', '')
        return bool(m) and m != '/'

    def menu(self):
        if self._menu is None and self.has_menu:
            self._menu = DbusMenu(self.conn, self.bus, self.info['menu'])
        return self._menu

    # ── действия ──
    def _fire(self, method, params):
        self.conn.call(self.bus, self.path, SNI_IFACE, method, params, None, NONE_FLAGS, 3000, None, None, None)

    def activate(self, x=0, y=0):
        self._fire('Activate', GLib.Variant('(ii)', (x, y)))

    def secondary(self, x=0, y=0):
        self._fire('SecondaryActivate', GLib.Variant('(ii)', (x, y)))

    def context(self, x=0, y=0):
        self._fire('ContextMenu', GLib.Variant('(ii)', (x, y)))

    def scroll(self, delta, orientation='vertical'):
        self._fire('Scroll', GLib.Variant('(is)', (delta, orientation)))


class Host:
    """Хост StatusNotifier: следит за watcher'ом и ведёт словарь Item'ов."""

    def __init__(self, conn, on_change=None):
        self.conn = conn
        self.items = {}
        self.on_change = on_change
        self.host_name = f'org.kde.StatusNotifierHost-{os.getpid()}'
        self._own = Gio.bus_own_name_on_connection(conn, self.host_name, Gio.BusNameOwnerFlags.NONE, None, None)
        for member, cb in (('StatusNotifierItemRegistered', self._sig_reg),
                           ('StatusNotifierItemUnregistered', self._sig_unreg)):
            conn.signal_subscribe(SNW_NAME, SNW_IFACE, member, SNW_PATH, None,
                                  Gio.DBusSignalFlags.NONE, cb, None)
        self._wid = Gio.bus_watch_name_on_connection(conn, SNW_NAME, Gio.BusNameWatcherFlags.NONE,
                                                     self._appeared, self._gone)

    def changed(self):
        if self.on_change:
            self.on_change()

    def _appeared(self, *_a):
        self.conn.call(SNW_NAME, SNW_PATH, SNW_IFACE, 'RegisterStatusNotifierHost',
                       GLib.Variant('(s)', (self.host_name,)), None, NONE_FLAGS, 3000, None,
                       lambda c, r, *a: self._after_register(c, r), None)

    def _after_register(self, conn, res):
        try:
            conn.call_finish(res)
        except GLib.Error:
            pass
        self.conn.call(SNW_NAME, SNW_PATH, PROPS_IFACE, 'Get',
                       GLib.Variant('(ss)', (SNW_IFACE, 'RegisteredStatusNotifierItems')),
                       GLib.VariantType('(v)'), NONE_FLAGS, 3000, None, self._got_list, None)

    def _got_list(self, conn, res, *_a):
        try:
            keys = list(conn.call_finish(res).unpack()[0])
        except GLib.Error:
            return
        for k in keys:
            self.add(k)
        for k in [k for k in self.items if k not in keys]:
            self.drop(k)

    def _gone(self, *_a):
        for k in list(self.items):
            self.drop(k)

    def _sig_reg(self, _c, _s, _p, _i, _n, params, *_a):
        self.add(params.unpack()[0])

    def _sig_unreg(self, _c, _s, _p, _i, _n, params, *_a):
        self.drop(params.unpack()[0])

    def add(self, key):
        if key not in self.items:
            self.items[key] = Item(self, key)

    def drop(self, key):
        it = self.items.pop(key, None)
        if it:
            it.close()
            self.changed()


def ensure_watcher(conn, always_host=False):
    """Если watcher'а на шине нет — становимся им. Возвращает Watcher или None (уже есть чужой)."""
    if name_has_owner(conn, SNW_NAME):
        return None
    return Watcher(conn, always_host=always_host)


# ═════════════════════════════════════════════════════════════
#  ИКОНКИ: pixbuf из имени темы / IconPixmap
# ═════════════════════════════════════════════════════════════
def argb_to_rgba(data, w, h):
    """IconPixmap (ARGB, сетевой порядок байт) → RGBA для GdkPixbuf. None, если данных мало."""
    n = w * h * 4
    buf = bytes(data)
    if w <= 0 or h <= 0 or len(buf) < n:
        return None
    rgba = bytearray(n)
    rgba[0::4] = buf[1:n:4]
    rgba[1::4] = buf[2:n:4]
    rgba[2::4] = buf[3:n:4]
    rgba[3::4] = buf[0:n:4]
    return bytes(rgba)


def pixmap_to_pixbuf(pixmaps, size):
    best = None
    for w, h, data in pixmaps:
        if w <= 0 or h <= 0:
            continue
        if best is None:
            best = (w, h, data)
        elif (best[0] < size <= w) or (w >= size and w < best[0]) or (best[0] < size and w > best[0]):
            best = (w, h, data)
    if best is None:
        return None
    w, h, data = best
    rgba = argb_to_rgba(data, w, h)
    if rgba is None:
        return None
    return GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(rgba), GdkPixbuf.Colorspace.RGB,
                                           True, 8, w, h, w * 4)


def icon_by_name(name, size, theme_path=''):
    if not name:
        return None
    if name.startswith('/'):
        try:
            return GdkPixbuf.Pixbuf.new_from_file_at_size(name, size, size)
        except GLib.Error:
            return None
    theme = Gtk.IconTheme.get_default()
    if theme_path and theme_path not in theme.get_search_path():
        theme.append_search_path(theme_path)
    try:
        info = theme.lookup_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)
        return info.load_icon() if info else None
    except GLib.Error:
        return None


def fit(pb, size):
    if pb is None:
        return None
    if (pb.get_width(), pb.get_height()) != (size, size):
        pb = pb.scale_simple(size, size, GdkPixbuf.InterpType.BILINEAR)
    return pb


def pick_icon(info, size):
    order = []
    if info.get('status') == 'NeedsAttention':
        order.append((info.get('att_name', ''), info.get('att_pix', [])))
    order.append((info.get('icon_name', ''), info.get('icon_pix', [])))
    for name, pix in order:
        pb = icon_by_name(name, size, info.get('theme_path', '')) if name else None
        if pb is None and pix:
            pb = pixmap_to_pixbuf(pix, size)
        if pb is not None:
            return fit(pb, size)
    return None


def overlay_icon(info, size):
    name = info.get('overlay_name', '')
    return fit(icon_by_name(name, size, info.get('theme_path', '')), size) if name else None


def png_to_pixbuf(data, size):
    try:
        ld = GdkPixbuf.PixbufLoader()
        ld.write(bytes(data))
        ld.close()
        return fit(ld.get_pixbuf(), size)
    except Exception:
        return None


# ═════════════════════════════════════════════════════════════
#  МАТЕМАТИКА / ПРИМИТИВЫ
# ═════════════════════════════════════════════════════════════
def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x

def lerp(a, b, t):
    return a + (b - a) * t

def mix(c1, c2, t):
    return (lerp(c1[0], c2[0], t), lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t))

def ease_out_cubic(t):
    return 1 - (1 - t) ** 3

def ease_in_cubic(t):
    return t ** 3

def ease_out_back(t, s=1.5):
    t -= 1
    return t * t * ((s + 1) * t + s) + 1


class Spring:
    """Пружина: живой отклик с лёгким перелётом."""
    def __init__(self, value=0.0, k=170.0, d=19.0):
        self.x, self.v, self.t, self.k, self.d = value, 0.0, value, k, d

    def update(self, dt):
        dt = min(dt, 0.033)
        a = self.k * (self.t - self.x) - self.d * self.v
        self.v += a * dt
        self.x += self.v * dt

    @property
    def settled(self):
        return abs(self.t - self.x) < 1e-3 and abs(self.v) < 1e-3


def rrect(cr, x, y, w, h, r):
    r = max(0.0, min(r, w / 2, h / 2))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r,     r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0,            math.pi / 2)
    cr.arc(x + r,     y + h - r, r, math.pi / 2,  math.pi)
    cr.arc(x + r,     y + r,     r, math.pi,      1.5 * math.pi)
    cr.close_path()


def soft_shadow(cr, x, y, w, h, r, rgb, alpha, spread, steps=9):
    """Мягкая тень/свечение из набора расходящихся скруглённых прямоугольников."""
    a = alpha / steps
    for i in range(steps, 0, -1):
        e = spread * i / steps
        rrect(cr, x - e, y - e, w + 2 * e, h + 2 * e, r + e)
        cr.set_source_rgba(rgb[0], rgb[1], rgb[2], a)
        cr.fill()


def make_layout(cr, text, size, bold=False, spacing=0.0, maxw=None):
    lay = PangoCairo.create_layout(cr)
    fd = Pango.FontDescription()
    fd.set_family(FONT)
    fd.set_weight(Pango.Weight.BOLD if bold else Pango.Weight.NORMAL)
    fd.set_absolute_size(size * Pango.SCALE)
    lay.set_font_description(fd)
    if spacing:
        al = Pango.AttrList()
        al.insert(Pango.attr_letter_spacing_new(int(spacing * Pango.SCALE)))
        lay.set_attributes(al)
    if maxw is not None:
        lay.set_width(int(maxw * Pango.SCALE))
        lay.set_ellipsize(Pango.EllipsizeMode.END)
    lay.set_text(text, -1)
    return lay


def put_text(cr, text, x, y, size, rgb, alpha=1.0, bold=False, spacing=0.0, align='l', maxw=None):
    """Рисует строку; align: l / r / c относительно x. Возвращает ширину."""
    lay = make_layout(cr, text, size, bold, spacing, maxw)
    w, _h = lay.get_pixel_size()
    if align == 'r':
        x -= w
    elif align == 'c':
        x -= w / 2
    cr.set_source_rgba(rgb[0], rgb[1], rgb[2], alpha)
    cr.move_to(x, y)
    PangoCairo.show_layout(cr, lay)
    return w


def draw_spinner(cr, cx, cy, r, lw, t, col, alpha=1.0):
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_width(lw)
    cr.set_source_rgba(1, 1, 1, 0.08 * alpha)
    cr.new_sub_path()
    cr.arc(cx, cy, r, 0, 2 * math.pi)
    cr.stroke()
    a = t * 4.5
    cr.set_source_rgba(*col, 0.95 * alpha)
    cr.new_sub_path()
    cr.arc(cx, cy, r, a, a + 1.9)
    cr.stroke()


def draw_pixbuf(cr, pb, cx, cy, scale=1.0, alpha=1.0):
    if pb is None:
        return
    w, h = pb.get_width(), pb.get_height()
    cr.save()
    cr.translate(cx, cy)
    cr.scale(scale, scale)
    Gdk.cairo_set_source_pixbuf(cr, pb, -w / 2, -h / 2)
    cr.paint_with_alpha(alpha)
    cr.restore()


def plural_apps(n):
    if n % 10 == 1 and n % 100 != 11:
        return f'{n} приложение'
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return f'{n} приложения'
    return f'{n} приложений'


def strip_tags(s):
    return re.sub(r'<[^>]+>', '', s or '').strip()


STATUS_RU = {'Active': 'активно', 'Passive': 'в фоне', 'NeedsAttention': 'требует внимания'}
STATUS_ORDER = {'NeedsAttention': 0, 'Active': 1, 'Passive': 2}


# ═════════════════════════════════════════════════════════════
#  РАСКЛАДКА
# ═════════════════════════════════════════════════════════════
HEAD_H    = 68
GAP       = 9
FULL_W    = CARD_W - 2 * PAD
GRID_IN   = 10
CELL_W    = (FULL_W - 2 * GRID_IN) / COLS
CELL_H    = 54
EMPTY_H   = 84
INFO_H    = 46
MENU_HEAD = 44
ROW_H     = 30
SEP_H     = 9
MENU_MAX_BODY = 300

GRID_MAX_H = HEAD_H + 12 + ROWS_MAX * CELL_H + 8 + GAP + INFO_H + PAD
MENU_MAX_H = HEAD_H + MENU_HEAD + MENU_MAX_BODY + 8 + PAD
CARD_H_MAX = max(GRID_MAX_H, MENU_MAX_H)


class MenuView:
    """Состояние открытого меню приложения."""

    def __init__(self, item):
        self.item = item
        self.stack = []                # [(заголовок, MenuNode)]
        self.loading = True
        self.error = False
        self.scroll = Spring(0.0, 220.0, 26.0)
        self.hl_y = Spring(0.0, 320.0, 28.0)
        self.hl_a = Spring(0.0, 260.0, 26.0)
        self.kb = -1                   # индекс строки с клавиатуры
        self.rows = []                 # [(node, y, h)] в координатах содержимого
        self.content_h = 0.0


# ═════════════════════════════════════════════════════════════
#  КАРТОЧКА
# ═════════════════════════════════════════════════════════════
class Card:
    def __init__(self, host, close_cb):
        self.host = host
        self.close = close_cb
        self.t0 = time.monotonic()
        self.t_open = None
        self.items = []
        self._sig = None
        self.view = Spring(0.0, 190.0, 24.0)          # 0 — сетка, 1 — меню
        self.Hs = Spring(self._grid_total(), 180.0, 26.0)
        self.hov = {}                                  # key -> Spring (наведение на иконку)
        self.mx = self.my = -1.0
        self.moved = False
        self.mv = None
        self.kfoc = None                               # клавиатурный фокус в сетке
        self.enter = [0.0, 0.0]                        # сетка, подсказка
        self.over_clickable = False

    # ── данные ──
    def _sync_items(self):
        sig = tuple((k, it.status) for k, it in self.host.items.items() if it.loaded)
        if sig == self._sig:
            return
        self._sig = sig
        items = [it for it in self.host.items.values() if it.loaded]
        if not SHOW_PASSIVE:
            items = [it for it in items if it.status != 'Passive']
        items.sort(key=lambda it: (STATUS_ORDER.get(it.status, 1), it.name.lower()))
        self.items = items[:COLS * ROWS_MAX]
        if self.kfoc is not None and self.kfoc >= len(self.items):
            self.kfoc = None

    def _rows(self):
        return max(1, min(ROWS_MAX, math.ceil(len(self.items) / COLS)))

    def _grid_h(self):
        return EMPTY_H if not self.items else 12 + self._rows() * CELL_H + 8

    def _grid_total(self):
        return HEAD_H + self._grid_h() + GAP + INFO_H + PAD

    def _body_h(self):
        mv = self.mv
        if mv is None or mv.loading or mv.error:
            return 70.0
        return clamp(mv.content_h, 40.0, float(MENU_MAX_BODY))

    def _menu_total(self):
        return HEAD_H + MENU_HEAD + self._body_h() + 8 + PAD

    def spring_for(self, key):
        s = self.hov.get(key)
        if s is None:
            s = self.hov[key] = Spring(0.0, 230.0, 22.0)
        return s

    # ── геометрия сетки ──
    def cell_rect(self, i):
        r, c = divmod(i, COLS)
        return PAD + GRID_IN + c * CELL_W, HEAD_H + 12 + r * CELL_H, CELL_W, CELL_H

    def cell_at(self, x, y):
        for i in range(len(self.items)):
            cx, cy, w, h = self.cell_rect(i)
            if cx <= x <= cx + w and cy <= y <= cy + h:
                return i
        return None

    # ── геометрия меню ──
    def _build_rows(self):
        mv = self.mv
        rows, y = [], 0.0
        if mv and mv.stack:
            for n in mv.stack[-1][1].shown_children:
                h = SEP_H if n.separator else ROW_H
                rows.append((n, y, h))
                y += h
        mv.rows, mv.content_h = rows, y

    def _body_rect(self):
        return PAD, HEAD_H + MENU_HEAD, FULL_W, self._body_h()

    def row_at(self, x, y):
        mv = self.mv
        if not mv or mv.loading or mv.error:
            return None
        bx, by, bw, bh = self._body_rect()
        if not (bx <= x <= bx + bw and by <= y <= by + bh):
            return None
        cy = y - by + mv.scroll.x
        for i, (n, ry, rh) in enumerate(mv.rows):
            if ry <= cy < ry + rh and not n.separator:
                return i
        return None

    def back_hit(self, x, y):
        return PAD + 10 <= x <= PAD + 40 and HEAD_H + 8 <= y <= HEAD_H + 36

    # ── действия ──
    def activate_item(self, it):
        if it.info.get('is_menu') and it.has_menu:
            self.open_menu(it)
            return
        it.activate()
        if CLOSE_AFTER_ACTIVATE:
            self.close()

    def open_menu(self, it):
        if not it.has_menu:
            it.context()                       # приложение нарисует меню само (если умеет)
            if CLOSE_AFTER_ACTIVATE:
                self.close()
            return
        mv = self.mv = MenuView(it)
        self.view.t = 1.0
        menu = it.menu()
        menu.on_update = lambda: self._reload_menu(mv)
        menu.load(lambda root: self._menu_loaded(mv, root))

    def _menu_loaded(self, mv, root):
        if mv is not self.mv:
            return
        mv.loading = False
        if root is None:
            mv.error = True
            return
        if mv.stack:
            mv.stack[0] = (mv.stack[0][0], root)
        else:
            mv.stack = [(mv.item.name, root)]
        self._build_rows()

    def _reload_menu(self, mv):
        if mv is not self.mv or mv.loading:
            return
        menu = mv.item.menu()
        if menu:
            menu.layout(0, lambda root: self._reloaded(mv, root))

    def _reloaded(self, mv, root):
        if mv is self.mv and root is not None and len(mv.stack) == 1:
            mv.stack[0] = (mv.stack[0][0], root)
            self._build_rows()

    def back(self):
        mv = self.mv
        if mv is None:
            return False
        if len(mv.stack) > 1:
            mv.stack.pop()
            mv.scroll.x = mv.scroll.t = 0.0
            mv.kb = -1
            self._build_rows()
        else:
            self.view.t = 0.0
            if mv.item.menu():
                mv.item.menu().on_update = None
        return True

    def row_click(self, idx):
        mv = self.mv
        if mv is None or idx is None or idx >= len(mv.rows):
            return
        node = mv.rows[idx][0]
        if not node.enabled or node.separator:
            return
        menu = mv.item.menu()
        if node.has_sub:
            def opened(sub):
                if mv is not self.mv or sub is None:
                    return
                node.children = sub.children
                mv.stack.append((node.label, node))
                mv.scroll.x = mv.scroll.t = 0.0
                mv.kb = -1
                self._build_rows()
            menu.refresh_sub(node, opened)
            return
        menu.event(node.id)
        if CLOSE_AFTER_MENU:
            self.close()

    # ── ввод ──
    def on_motion(self, x, y):
        self.mx, self.my = x, y
        self.moved = True

    def on_leave(self):
        self.mx = self.my = -1.0

    def click(self, x, y, button):
        if self.view.t >= 0.5:                              # меню
            if button == 3:
                self.back()
            elif button == 1:
                if self.back_hit(x, y):
                    self.back()
                else:
                    self.row_click(self.row_at(x, y))
            return
        i = self.cell_at(x, y)
        if i is None:
            if button == 3:
                self.close()
            return
        it = self.items[i]
        if button == 1:
            self.activate_item(it)
        elif button == 2:
            it.secondary()
            if CLOSE_AFTER_ACTIVATE:
                self.close()
        elif button == 3:
            self.open_menu(it)

    def scroll(self, d, x, y):
        if self.view.t >= 0.5:
            mv = self.mv
            if mv:
                mx = max(0.0, mv.content_h - self._body_h())
                mv.scroll.t = clamp(mv.scroll.t + d * 44.0, 0.0, mx)
            return
        i = self.cell_at(x, y)
        if i is not None:
            self.items[i].scroll(-d)               # колесо вверх = +1

    def key(self, keyval):
        """Клавиши, зависящие от состояния. True — обработано."""
        self.moved = False
        in_menu = self.view.t >= 0.5
        if keyval == Gdk.KEY_Escape:
            if in_menu:
                self.back()
            else:
                self.close()
            return True
        if in_menu:
            mv = self.mv
            if mv is None or mv.loading or mv.error:
                return keyval in (Gdk.KEY_Left, Gdk.KEY_BackSpace) and self.back()
            if keyval in (Gdk.KEY_Left, Gdk.KEY_BackSpace):
                return self.back()
            if keyval in (Gdk.KEY_Up, Gdk.KEY_Down):
                self._kb_move(-1 if keyval == Gdk.KEY_Up else 1)
                return True
            if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space, Gdk.KEY_Right):
                if mv.kb >= 0:
                    n = mv.rows[mv.kb][0]
                    if keyval != Gdk.KEY_Right or n.has_sub:
                        self.row_click(mv.kb)
                return True
            return False
        n = len(self.items)
        if not n:
            return False
        if keyval in (Gdk.KEY_Left, Gdk.KEY_Right, Gdk.KEY_Up, Gdk.KEY_Down):
            cur = self.kfoc if self.kfoc is not None else -1
            step = {Gdk.KEY_Left: -1, Gdk.KEY_Right: 1, Gdk.KEY_Up: -COLS, Gdk.KEY_Down: COLS}[keyval]
            nxt = cur + step if cur >= 0 else 0
            self.kfoc = int(clamp(nxt, 0, n - 1))
            return True
        if self.kfoc is not None:
            it = self.items[self.kfoc]
            if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
                self.activate_item(it)
                return True
            if keyval in (Gdk.KEY_m, Gdk.KEY_Menu):
                self.open_menu(it)
                return True
        return False

    def _kb_move(self, d):
        mv = self.mv
        idxs = [i for i, (n, _y, _h) in enumerate(mv.rows) if not n.separator and n.enabled]
        if not idxs:
            return
        if mv.kb not in idxs:
            mv.kb = idxs[0] if d > 0 else idxs[-1]
        else:
            p = idxs.index(mv.kb) + d
            mv.kb = idxs[int(clamp(p, 0, len(idxs) - 1))]
        n, y, h = mv.rows[mv.kb]
        body = self._body_h()
        if y < mv.scroll.t:
            mv.scroll.t = y
        elif y + h > mv.scroll.t + body:
            mv.scroll.t = y + h - body

    # ── логика кадра ──
    def start_open(self, now):
        self.t_open = now

    def update(self, dt, now):
        self._sync_items()
        if self.mv and not self.mv.loading and not self.mv.error:
            self._build_rows()

        # куда наведена мышь
        hover_key = None
        self.over_clickable = False
        if self.view.t < 0.5:
            i = self.cell_at(self.mx, self.my)
            if i is not None:
                hover_key = self.items[i].key
                self.over_clickable = True
        else:
            self.over_clickable = (self.row_at(self.mx, self.my) is not None) or self.back_hit(self.mx, self.my)
        keys = {it.key for it in self.items}
        for k in list(self.hov):
            if k not in keys:
                del self.hov[k]
        for i, it in enumerate(self.items):
            s = self.spring_for(it.key)
            s.t = 1.0 if (it.key == hover_key or (self.kfoc == i and not self.moved)) else 0.0
            s.update(dt)

        self.view.update(dt)
        self.Hs.t = self._menu_total() if self.view.t >= 0.5 else self._grid_total()
        self.Hs.update(dt)
        if self.view.t < 0.5 and self.view.settled and self.mv is not None:
            self.mv = None

        # меню: подсветка строки и прокрутка
        mv = self.mv
        if mv:
            mv.scroll.t = clamp(mv.scroll.t, 0.0, max(0.0, mv.content_h - self._body_h()))
            mv.scroll.update(dt)
            hl = self.row_at(self.mx, self.my) if self.moved else None
            if hl is None and not self.moved and mv.kb >= 0:
                hl = mv.kb
            if hl is not None and hl < len(mv.rows):
                _n, ry, rh = mv.rows[hl]
                mv.hl_y.t = ry
                if mv.hl_a.x < 0.05:
                    mv.hl_y.x = ry
                mv.hl_a.t = 1.0 if mv.rows[hl][0].enabled else 0.35
            else:
                mv.hl_a.t = 0.0
            mv.hl_y.update(dt)
            mv.hl_a.update(dt)

        el = (now - self.t_open) if self.t_open is not None else -1.0
        for i in range(2):
            self.enter[i] = clamp((el - 0.10 - i * 0.09) / 0.38)

    def busy(self, now):
        if (self.enter[0] < 1.0 or self.enter[1] < 1.0 or not self.view.settled or not self.Hs.settled
                or any(not s.settled for s in self.hov.values())):
            return True
        mv = self.mv
        if mv and (mv.loading or not mv.scroll.settled or not mv.hl_y.settled or not mv.hl_a.settled):
            return True
        return any(it.status == 'NeedsAttention' for it in self.items)

    # ── отрисовка ──
    def draw(self, cr, now):
        t = now - self.t0
        W, H = CARD_W, self.Hs.x
        soft_shadow(cr, 0, 5, W, H, CARD_RADIUS, (0, 0, 0), 0.50, 15, 9)
        soft_shadow(cr, 0, 0, W, H, CARD_RADIUS, LAVENDER, 0.15, 13, 8)

        cr.save()
        rrect(cr, 0, 0, W, H, CARD_RADIUS)
        cr.clip()
        self._draw_bg(cr, t, H)
        self._draw_header(cr, t)

        v = clamp(self.view.x)
        ga = clamp(1.0 - v * 1.5)
        ma = clamp(v * 1.5 - 0.5)
        if ga > 0.01:
            cr.push_group()
            cr.translate(-v * 26, 0)
            self._draw_grid(cr, t)
            self._draw_info(cr, t)
            cr.pop_group_to_source()
            cr.paint_with_alpha(ga)
        if ma > 0.01 and self.mv is not None:
            cr.push_group()
            cr.translate((1 - v) * 26, 0)
            self._draw_menu(cr, t, H)
            cr.pop_group_to_source()
            cr.paint_with_alpha(ma)
        cr.restore()
        self._draw_border(cr, H)

    def _draw_bg(self, cr, t, H):
        W = CARD_W
        c0 = mix((0.105, 0.105, 0.155), TINT, 0.42)
        c1 = mix((0.040, 0.040, 0.070), TINT, 0.26)
        g = cairo.LinearGradient(0, 0, W, H)
        g.add_color_stop_rgba(0, *c0, CARD_OPACITY)
        g.add_color_stop_rgba(1, *c1, CARD_OPACITY)
        cr.set_source(g)
        cr.paint()

        sg = cairo.LinearGradient(0, 0, 0, H)
        sg.add_color_stop_rgba(0, 0, 0, 0, 0.10)
        sg.add_color_stop_rgba(1, 0, 0, 0, 0.40)
        cr.set_source(sg)
        cr.paint()

        blobs = (
            (W * (0.14 + 0.14 * math.sin(t * 0.31)),       H * (0.16 + 0.12 * math.cos(t * 0.23)),       250, LAVENDER, 0.22),
            (W * (0.90 + 0.10 * math.cos(t * 0.27 + 1.0)), H * (0.90 + 0.07 * math.sin(t * 0.19)),       280, MAUVE,    0.19),
            (W * (0.60 + 0.20 * math.sin(t * 0.17 + 2.0)), H * (0.50 + 0.30 * math.cos(t * 0.21 + 0.5)), 180, mix(LAVENDER, WHITE, 0.45), 0.06),
            (W * (0.85 + 0.08 * math.sin(t * 0.22)),       H * (0.45 + 0.12 * math.cos(t * 0.26)),       150, PEACH,    0.05),
        )
        for cx, cy, r, col, a in blobs:
            rg = cairo.RadialGradient(cx, cy, 0, cx, cy, r)
            rg.add_color_stop_rgba(0, *col, a)
            rg.add_color_stop_rgba(1, *col, 0.0)
            cr.set_source(rg)
            cr.paint()

        sh = cairo.RadialGradient(70, -20, 0, 70, -20, 300)
        sh.add_color_stop_rgba(0, 1, 1, 1, 0.085)
        sh.add_color_stop_rgba(1, 1, 1, 1, 0.0)
        cr.set_source(sh)
        cr.paint()

    def _draw_header(self, cr, t):
        s = 34
        x0, y0 = PAD, 14
        g = cairo.LinearGradient(x0, y0, x0 + s, y0 + s)
        g.add_color_stop_rgba(0, *mix(LAVENDER, WHITE, 0.25), 1)
        g.add_color_stop_rgba(1, *MAUVE, 1)
        rrect(cr, x0, y0, s, s, 11)
        cr.set_source(g)
        cr.fill()
        # логотип: сетка 2×2 с «мигающей» ячейкой
        for k in range(4):
            r, c = divmod(k, 2)
            a = 0.88 if k != 3 else 0.45 + 0.43 * (0.5 + 0.5 * math.sin(t * 2.2))
            cr.set_source_rgba(*DARK, a)
            rrect(cr, x0 + 8 + c * 9.5, y0 + 8 + r * 9.5, 8, 8, 2.6)
            cr.fill()

        mv = self.mv
        in_menu = self.view.x > 0.5 and mv is not None
        title = 'Меню' if in_menu else 'Трей'
        put_text(cr, title, x0 + s + 11, 13, 15, TEXT, 0.97, bold=True)
        sub = mv.item.name if in_menu else (plural_apps(len(self.items)) if self.items else 'пусто')
        put_text(cr, sub, x0 + s + 11, 33, 10, SUBTEXT, 0.55, maxw=190)

        px, py, pw, ph = CARD_W - PAD - 36, 22, 36, 19
        rrect(cr, px, py, pw, ph, 7)
        cr.set_source_rgba(1, 1, 1, 0.06)
        cr.fill_preserve()
        cr.set_source_rgba(1, 1, 1, 0.09)
        cr.set_line_width(1)
        cr.stroke()
        put_text(cr, 'esc', px + pw / 2, py + 3, 10, SUBTEXT, 0.65, align='c')

        dg = cairo.LinearGradient(PAD, 0, CARD_W - PAD, 0)
        dg.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
        dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.12)
        dg.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
        cr.set_source(dg)
        cr.rectangle(PAD, 56, CARD_W - 2 * PAD, 1)
        cr.fill()

    def _frame(self, cr, x, y, w, h, acc, hv=0.0):
        cr.save()
        cr.translate(x, y)
        if hv > 0.02:
            soft_shadow(cr, 0, 0, w, h, 16, acc, 0.14 * hv, 9, 6)
        rrect(cr, 0, 0, w, h, 16)
        cr.set_source_rgba(0, 0, 0, 0.22)
        cr.fill()
        g = cairo.LinearGradient(0, 0, w, 0)
        g.add_color_stop_rgba(0.0, *acc, 0.08 + 0.08 * hv)
        g.add_color_stop_rgba(0.6, 1, 1, 1, 0.035)
        g.add_color_stop_rgba(1.0, 1, 1, 1, 0.025)
        rrect(cr, 0, 0, w, h, 16)
        cr.set_source(g)
        cr.fill()
        rrect(cr, 0.5, 0.5, w - 1, h - 1, 15.5)
        cr.set_source_rgba(*mix(acc, WHITE, 0.25), 0.10 + 0.35 * hv)
        cr.set_line_width(1.0)
        cr.stroke()
        cr.restore()

    # ── сетка иконок ──
    def _draw_grid(self, cr, t):
        e = ease_out_cubic(self.enter[0])
        if e <= 0.002:
            return
        gh = self._grid_h()
        cr.push_group()
        cr.translate(0, (1 - e) * 14)
        self._frame(cr, PAD, HEAD_H, FULL_W, gh, LAVENDER)
        if not self.items:
            put_text(cr, 'В трее пока ничего нет', CARD_W / 2, HEAD_H + gh / 2 - 15, 12, TEXT, 0.80, bold=True, align='c')
            put_text(cr, 'приложения появятся, когда зарегистрируют иконку', CARD_W / 2, HEAD_H + gh / 2 + 4, 9,
                     SUBTEXT, 0.50, align='c')
        for i, it in enumerate(self.items):
            self._draw_cell(cr, i, it, t)
        cr.pop_group_to_source()
        cr.paint_with_alpha(e)

    def _draw_cell(self, cr, i, it, t):
        x, y, w, h = self.cell_rect(i)
        cx, cy = x + w / 2, y + h / 2
        hv = clamp(self.spring_for(it.key).x, 0.0, 1.2)
        bw = 44
        bx, by = cx - bw / 2, cy - bw / 2
        st = it.status
        dim = 0.45 if st == 'Passive' else 1.0

        if hv > 0.01:
            soft_shadow(cr, bx, by, bw, bw, 14, LAVENDER, 0.12 * hv, 7, 5)
            rrect(cr, bx, by, bw, bw, 14)
            cr.set_source_rgba(1, 1, 1, 0.07 * hv)
            cr.fill_preserve()
            cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.25), 0.40 * hv)
            cr.set_line_width(1)
            cr.stroke()
        if st == 'NeedsAttention':
            p = 0.5 + 0.5 * math.sin(t * 3.2)
            soft_shadow(cr, bx, by, bw, bw, 14, PEACH, 0.16 + 0.14 * p, 8, 6)
            rrect(cr, bx + 0.5, by + 0.5, bw - 1, bw - 1, 13.5)
            cr.set_source_rgba(*PEACH, 0.40 + 0.35 * p)
            cr.set_line_width(1.4)
            cr.stroke()

        if it.pixbuf is not None:
            draw_pixbuf(cr, it.pixbuf, cx, cy, 1.0 + 0.14 * hv, dim)
        else:                                               # нет иконки — буква-заглушка
            cr.set_source_rgba(*MAUVE, 0.25 * dim)
            cr.new_sub_path()
            cr.arc(cx, cy, 13, 0, 2 * math.pi)
            cr.fill()
            put_text(cr, (it.name[:1] or '?').upper(), cx, cy - 8, 14, TEXT, 0.9 * dim, bold=True, align='c')
        if it.overlay is not None:
            draw_pixbuf(cr, it.overlay, cx + 11, cy + 11, 1.0, dim)

    # ── подсказка под сеткой ──
    def _focus_item(self):
        if self.view.t >= 0.5:
            return None
        i = self.cell_at(self.mx, self.my)
        if i is None and self.kfoc is not None and not self.moved:
            i = self.kfoc
        return self.items[i] if i is not None and i < len(self.items) else None

    def _draw_info(self, cr, t):
        e = ease_out_cubic(self.enter[1])
        if e <= 0.002:
            return
        y = HEAD_H + self._grid_h() + GAP
        cr.push_group()
        cr.translate(0, (1 - e) * 14)
        self._frame(cr, PAD, y, FULL_W, INFO_H, MAUVE)
        it = self._focus_item()
        x = PAD + 14
        if it is None:
            put_text(cr, 'ЛКМ открыть  ·  СКМ действие  ·  ПКМ меню', x, y + INFO_H / 2 - 7, 10, SUBTEXT, 0.55)
        else:
            desc = strip_tags(it.info.get('tt_desc', '')) or strip_tags(it.info.get('tt_title', ''))
            sub = STATUS_RU.get(it.status, it.status)
            if desc and desc != it.name:
                sub = f'{sub} · {desc}'
            col = PEACH if it.status == 'NeedsAttention' else SUBTEXT
            put_text(cr, it.name, x, y + 8, 11.5, TEXT, 0.95, bold=True, maxw=FULL_W - 28)
            put_text(cr, sub, x, y + 26, 9.5, col, 0.70, maxw=FULL_W - 28)
        cr.pop_group_to_source()
        cr.paint_with_alpha(e)

    # ── меню приложения ──
    def _draw_menu(self, cr, t, H):
        mv = self.mv
        body_h = self._body_h()
        mh = MENU_HEAD + body_h + 8
        self._frame(cr, PAD, HEAD_H, FULL_W, mh, LAVENDER)

        # шапка меню: «назад», иконка приложения, путь
        bx, by = PAD + 10, HEAD_H + 8
        back_h = 1.0 if (self.moved and self.back_hit(self.mx, self.my)) else 0.0
        rrect(cr, bx, by, 30, 28, 10)
        cr.set_source_rgba(1, 1, 1, 0.05 + 0.08 * back_h)
        cr.fill_preserve()
        cr.set_source_rgba(*mix(WHITE, LAVENDER, 0.6), 0.08 + 0.40 * back_h)
        cr.set_line_width(1)
        cr.stroke()
        cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.2), 0.85)
        cr.set_line_width(2.0)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        cr.move_to(bx + 17, by + 9.5)
        cr.line_to(bx + 12.5, by + 14)
        cr.line_to(bx + 17, by + 18.5)
        cr.stroke()
        if mv.item.pixbuf is not None:
            draw_pixbuf(cr, mv.item.pixbuf, bx + 52, by + 14, 0.8)
        title = mv.stack[-1][0] if mv.stack else mv.item.name
        put_text(cr, title, bx + 72, by + 6, 12.5, TEXT, 0.95, bold=True, maxw=FULL_W - 110)

        x0, y0 = PAD, HEAD_H + MENU_HEAD
        if mv.loading:
            draw_spinner(cr, x0 + FULL_W / 2, y0 + body_h / 2, 11, 2.6, t, LAVENDER)
            return
        if mv.error:
            put_text(cr, 'Меню недоступно', x0 + FULL_W / 2, y0 + body_h / 2 - 14, 12, TEXT, 0.80, bold=True, align='c')
            put_text(cr, 'приложение не отдало dbusmenu', x0 + FULL_W / 2, y0 + body_h / 2 + 4, 9.5, SUBTEXT, 0.5, align='c')
            return

        cr.save()
        cr.rectangle(x0 + 4, y0, FULL_W - 8, body_h)
        cr.clip()
        cr.translate(x0, y0 - mv.scroll.x)

        # плавающая подсветка строки
        if mv.hl_a.x > 0.01:
            rrect(cr, 6, mv.hl_y.x + 1, FULL_W - 12, ROW_H - 2, 10)
            cr.set_source_rgba(1, 1, 1, 0.075 * clamp(mv.hl_a.x))
            cr.fill_preserve()
            cr.set_source_rgba(*LAVENDER, 0.30 * clamp(mv.hl_a.x))
            cr.set_line_width(1)
            cr.stroke()

        for n, ry, rh in mv.rows:
            if ry + rh < mv.scroll.x - 2 or ry > mv.scroll.x + body_h + 2:
                continue
            if n.separator:
                cr.set_source_rgba(1, 1, 1, 0.10)
                cr.rectangle(14, ry + rh / 2, FULL_W - 28, 1)
                cr.fill()
                continue
            self._draw_row(cr, n, ry)
        cr.restore()

        # индикаторы прокрутки
        if mv.content_h > body_h + 1:
            frac = mv.scroll.x / (mv.content_h - body_h)
            th = max(24.0, body_h * body_h / mv.content_h)
            ty = y0 + (body_h - th) * clamp(frac)
            rrect(cr, x0 + FULL_W - 5, ty, 3, th, 1.5)
            cr.set_source_rgba(*LAVENDER, 0.40)
            cr.fill()

    def _draw_row(self, cr, n, ry):
        al = 0.95 if n.enabled else 0.35
        cy = ry + ROW_H / 2
        # левая колонка: галочка / радио / иконка
        gx = 22
        if n.toggle_type == 'checkmark':
            if n.toggle_state == 1:
                cr.set_source_rgba(*GREEN, al)
                cr.set_line_width(2.0)
                cr.set_line_cap(cairo.LINE_CAP_ROUND)
                cr.set_line_join(cairo.LINE_JOIN_ROUND)
                cr.move_to(gx - 5, cy)
                cr.line_to(gx - 1.5, cy + 3.8)
                cr.line_to(gx + 5, cy - 4)
                cr.stroke()
        elif n.toggle_type == 'radio':
            cr.set_source_rgba(*LAVENDER, 0.45 * al)
            cr.set_line_width(1.4)
            cr.new_sub_path()
            cr.arc(gx, cy, 5, 0, 2 * math.pi)
            cr.stroke()
            if n.toggle_state == 1:
                cr.set_source_rgba(*LAVENDER, al)
                cr.new_sub_path()
                cr.arc(gx, cy, 2.6, 0, 2 * math.pi)
                cr.fill()
        else:
            pb = None
            if n.icon_data:
                pb = png_to_pixbuf(n.icon_data, 16)
            elif n.icon_name:
                pb = fit(icon_by_name(n.icon_name, 16), 16)
            if pb is not None:
                draw_pixbuf(cr, pb, gx, cy, 1.0, al)
        put_text(cr, n.label, 40, cy - 7.5, 11.5, TEXT, al, maxw=FULL_W - 40 - 34)
        if n.has_sub:
            cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.2), 0.75 * al)
            cr.set_line_width(1.8)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)
            ex = FULL_W - 18
            cr.move_to(ex - 2, cy - 4)
            cr.line_to(ex + 2, cy)
            cr.line_to(ex - 2, cy + 4)
            cr.stroke()

    def _draw_border(self, cr, H):
        W = CARD_W
        rrect(cr, 0.75, 0.75, W - 1.5, H - 1.5, CARD_RADIUS - 0.75)
        g = cairo.LinearGradient(0, 0, W, H)
        g.add_color_stop_rgba(0.0, *mix(LAVENDER, WHITE, 0.35), 0.95)
        g.add_color_stop_rgba(0.5, *MAUVE, 0.26)
        g.add_color_stop_rgba(1.0, *LAVENDER, 0.72)
        cr.set_source(g)
        cr.set_line_width(1.5)
        cr.stroke()
        rrect(cr, 2.3, 2.3, W - 4.6, H - 4.6, CARD_RADIUS - 2.3)
        cr.set_source_rgba(1, 1, 1, 0.05)
        cr.set_line_width(1.0)
        cr.stroke()


# ═════════════════════════════════════════════════════════════
#  ОКНО
# ═════════════════════════════════════════════════════════════
CSS = b'window { background-color: rgba(0,0,0,0); }'


class TrayPopup(Gtk.Window):

    def __init__(self, conn):
        super().__init__(title='waybar-tray')
        self.host = Host(conn, on_change=self._items_changed)
        self.card = Card(self.host, self.close_animated)
        W, H = CARD_W + 2 * M, CARD_H_MAX + 2 * M
        self._y_start = -(H + 26)
        self._y_end = TOP_TARGET - M

        self.set_decorated(False)
        self.set_app_paintable(True)
        self.set_resizable(False)
        self.set_default_size(W, H)
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)

        GtkLayerShell.init_for_window(self)
        GtkLayerShell.set_namespace(self, NAMESPACE)
        GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
        if ANCHOR in ('left', 'right'):      # без боковых якорей окно центрируется
            side = GtkLayerShell.Edge.RIGHT if ANCHOR == 'right' else GtkLayerShell.Edge.LEFT
            GtkLayerShell.set_anchor(self, side, True)
            GtkLayerShell.set_margin(self, side, X_OFFSET - M)
        GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, self._y_start)
        GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)
        self._margin = self._y_start

        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), prov,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self.canvas = Gtk.DrawingArea()
        self.canvas.set_size_request(W, H)
        self.canvas.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
                               Gdk.EventMask.LEAVE_NOTIFY_MASK | Gdk.EventMask.SCROLL_MASK |
                               Gdk.EventMask.SMOOTH_SCROLL_MASK)
        self.canvas.connect('draw', self._on_draw)
        self.canvas.connect('motion-notify-event', self._on_motion)
        self.canvas.connect('button-press-event', self._on_press)
        self.canvas.connect('leave-notify-event', self._on_leave)
        self.canvas.connect('scroll-event', self._on_scroll)
        self.add(self.canvas)

        self.connect('key-press-event', self._on_key)
        self.connect('realize', self._on_realize)

        self._open_a = 0.0
        self._t_open = None
        self._t_close = None
        self._last = time.monotonic()
        self._last_draw = 0.0
        self._done = False
        self._pointer = False
        self._region_h = -1
        self._scroll_acc = 0.0

        GLib.timeout_add(int(1000 / ANIM_FPS), self._tick)
        for sig in (signal.SIGTERM, signal.SIGINT):
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, self.close_animated)

    def _items_changed(self):
        self.canvas.queue_draw()

    # ── служебное ──
    def _on_realize(self, *_):
        self._update_region(force=True)

    def _update_region(self, force=False):
        """Кликабельна только сама карточка — высота пружинит, регион следует за ней."""
        h = int(math.ceil(self.card.Hs.x))
        if h == self._region_h and not force:
            return
        self._region_h = h
        try:
            self.input_shape_combine_region(cairo.Region(cairo.RectangleInt(M, M, CARD_W, max(h, 1))))
        except Exception:
            pass

    def close_animated(self, *_):
        if self._t_close is None:
            self._t_close = time.monotonic()
        return False

    def _shutdown(self):
        if self._done:
            return
        self._done = True
        Gtk.main_quit()

    def _set_pointer(self, on):
        if on == self._pointer:
            return
        self._pointer = on
        gw = self.get_window()
        if gw is None:
            return
        gw.set_cursor(Gdk.Cursor.new_from_name(self.get_display(), 'pointer') if on else None)

    # ── кадр ──
    def _tick(self):
        now = time.monotonic()
        dt = min(now - self._last, 0.05)
        self._last = now

        busy_win = True
        if self._t_close is not None:
            q = clamp((now - self._t_close) / CLOSE_DUR)
            y = lerp(self._y_end, self._y_start, ease_in_cubic(q))
            self._open_a = 1.0 - q
            if q >= 1.0:
                self._shutdown()
                return False
        elif self._t_open is None:
            y = self._y_start
            self._open_a = 0.0
            if self.get_mapped():
                self._t_open = now
                self.card.start_open(now)
        else:
            p = clamp((now - self._t_open) / OPEN_DUR)
            y = lerp(self._y_start, self._y_end, ease_out_back(p))
            self._open_a = clamp(p * 3.0)
            busy_win = p < 1.0
        iy = int(round(y))
        if iy != self._margin:
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, iy)
            self._margin = iy

        self.card.update(dt, now)
        self._update_region()
        self._set_pointer(self.card.over_clickable)
        if busy_win or self.card.busy(now) or now - self._last_draw > 1.0 / IDLE_FPS:
            self._last_draw = now
            self.canvas.queue_draw()
        return True

    def _on_draw(self, widget, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0, 0, 0, 0)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        a = self._open_a
        if a <= 0.001:
            return False
        grouped = a < 0.999
        if grouped:
            cr.push_group()
        cr.save()
        cr.translate(M, M)
        self.card.draw(cr, time.monotonic())
        cr.restore()
        if grouped:
            cr.pop_group_to_source()
            cr.paint_with_alpha(a)
        return False

    # ── ввод ──
    def _on_motion(self, _w, e):
        self.card.on_motion(e.x - M, e.y - M)
        return True

    def _on_leave(self, *_):
        self.card.on_leave()
        return True

    def _on_press(self, _w, e):
        self.card.click(e.x - M, e.y - M, e.button)
        return True

    def _on_scroll(self, _w, e):
        d = 0
        if e.direction == Gdk.ScrollDirection.UP:
            d = -1
        elif e.direction == Gdk.ScrollDirection.DOWN:
            d = 1
        elif e.direction == Gdk.ScrollDirection.SMOOTH:
            self._scroll_acc += e.delta_y
            if abs(self._scroll_acc) >= 1.0:
                d = 1 if self._scroll_acc > 0 else -1
                self._scroll_acc = 0.0
        if d:
            self.card.scroll(d, e.x - M, e.y - M)
        return True

    def _on_key(self, _w, e):
        if e.keyval == Gdk.KEY_q:
            self.close_animated()
        else:
            self.card.key(e.keyval)
        return True


# ═════════════════════════════════════════════════════════════
#  ЗАПУСК: popup / --daemon / --list
# ═════════════════════════════════════════════════════════════
def _pidfile(tag='waybar-tray'):
    return os.path.join(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()), f'{tag}.pid')


def toggle_existing():
    """Если окно уже открыто — закрываем его и выходим (повторный клик по кнопке в waybar)."""
    try:
        with open(_pidfile()) as f:
            pid = int(f.read().strip())
        if pid != os.getpid():
            with open(f'/proc/{pid}/cmdline', 'rb') as f:
                cmd = f.read()
            if os.path.basename(__file__).encode() in cmd and b'--daemon' not in cmd:
                os.kill(pid, signal.SIGTERM)
                return True
    except (OSError, ValueError):
        pass
    try:
        with open(_pidfile(), 'w') as f:
            f.write(str(os.getpid()))
    except OSError:
        pass
    return False


def cleanup_pidfile():
    try:
        with open(_pidfile()) as f:
            if int(f.read().strip()) == os.getpid():
                os.unlink(_pidfile())
    except (OSError, ValueError):
        pass


def run_daemon():
    conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    w = ensure_watcher(conn, always_host=True)
    if w is None:
        print('waybar-tray: StatusNotifierWatcher уже работает (tray waybar или другой демон) — выхожу.')
        return 0
    loop = GLib.MainLoop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, lambda *_: (loop.quit(), False)[1])
    print('waybar-tray: watcher запущен.')
    loop.run()
    return 0


def run_list():
    conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    ensure_watcher(conn)
    host = Host(conn)
    loop = GLib.MainLoop()
    GLib.timeout_add(1500, lambda: (loop.quit(), False)[1])
    loop.run()
    if not host.items:
        print('иконок нет (или watcher не ответил)')
    for it in host.items.values():
        i = it.info
        print(f"{it.key}\n   id={i.get('id')!r} title={i.get('title')!r} status={i.get('status')}"
              f" icon={i.get('icon_name')!r} pixmaps={len(i.get('icon_pix', []))}"
              f" menu={i.get('menu')!r} is_menu={i.get('is_menu')}")
    return 0


if __name__ == '__main__':
    if '--daemon' in sys.argv:
        sys.exit(run_daemon())
    if '--list' in sys.argv:
        sys.exit(run_list())

    if TOGGLE and toggle_existing():
        sys.exit(0)

    conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    _watcher = ensure_watcher(conn)            # нет watcher'а — становимся им, пока открыт попап
    win = TrayPopup(conn)
    win.connect('destroy', lambda *_: Gtk.main_quit())
    win.show_all()
    try:
        Gtk.main()
    finally:
        cleanup_pidfile()
