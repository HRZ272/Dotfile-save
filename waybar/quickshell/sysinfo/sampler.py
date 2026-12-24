#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Сборщик данных для quickshell-sysinfo.
Раз в секунду печатает одну JSON-строку в stdout. Живёт, только пока открыт попап
(Quickshell запускает его при открытии и убивает при закрытии), так что в покое он ничего не ест.

  sudo pacman -S python-psutil
"""
import glob
import json
import os
import shutil
import subprocess
import sys
import threading
import time

import psutil

MAX_DISKS = 4
NET_HIST = 60
DISK_SKIP_PREFIX = ('/boot', '/efi', '/snap', '/var/lib/docker', '/var/lib/containers',
                    '/var/lib/flatpak', '/run')
DISK_SKIP_FS = {'squashfs', 'overlay', 'tmpfs', 'devtmpfs', 'iso9660', 'efivarfs'}


def read_num(path):
    try:
        with open(path) as f:
            return float(f.read().strip())
    except (OSError, ValueError):
        return None


# ── температура CPU: файл ищем один раз ──
def find_temp_file():
    for hw in sorted(glob.glob('/sys/class/hwmon/hwmon*')):
        try:
            with open(hw + '/name') as f:
                name = f.read().strip()
        except OSError:
            continue
        if name not in ('coretemp', 'k10temp', 'zenpower'):
            continue
        for lab in sorted(glob.glob(hw + '/temp*_label')):
            try:
                with open(lab) as f:
                    l = f.read().strip().lower()
            except OSError:
                continue
            if any(k in l for k in ('package', 'tctl', 'tdie')):
                return lab.replace('_label', '_input')
        if os.path.exists(hw + '/temp1_input'):
            return hw + '/temp1_input'
    return ''


TEMP_FILE = find_temp_file()


def cpu_temp():
    if TEMP_FILE:
        v = read_num(TEMP_FILE)
        if v is not None:
            return v / 1000.0
    try:
        temps = psutil.sensors_temperatures()
        for name in ('cpu_thermal', 'acpitz'):
            if temps.get(name):
                return temps[name][0].current
    except Exception:
        pass
    return 0.0


# ── GPU ──
class Gpu:
    def __init__(self):
        self.pct, self.mem_used, self.mem_total, self.temp = -1.0, -1, -1, -1.0
        self.kind = 'none'
        self.amd = None
        if shutil.which('nvidia-smi'):
            try:
                if subprocess.run(['nvidia-smi', '-L'], capture_output=True, timeout=3).returncode == 0:
                    self.kind = 'nvidia'
            except Exception:
                pass
        if self.kind == 'none':
            for p in sorted(glob.glob('/sys/class/drm/card[0-9]*/device/gpu_busy_percent')):
                self.kind, self.amd = 'amd', os.path.dirname(p)
                break
        if self.kind == 'nvidia':
            threading.Thread(target=self._nvidia_stream, daemon=True).start()

    def _nvidia_stream(self):          # один долгоживущий nvidia-smi вместо запуска каждую секунду
        try:
            p = subprocess.Popen(
                ['nvidia-smi', '--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu',
                 '--format=csv,noheader,nounits', '-l', '1'],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        except OSError:
            return
        for line in p.stdout:
            try:
                a = [x.strip() for x in line.split(',')]
                self.pct = float(a[0])
                self.mem_used = int(float(a[1])) * 1024 ** 2
                self.mem_total = int(float(a[2])) * 1024 ** 2
                self.temp = float(a[3])
            except (ValueError, IndexError):
                self.pct = -1.0

    def poll(self):
        if self.kind != 'amd':
            return
        be = self.amd
        busy = read_num(be + '/gpu_busy_percent')
        if busy is None:
            self.pct = -1.0
            return
        self.pct = busy
        vu, vt = read_num(be + '/mem_info_vram_used'), read_num(be + '/mem_info_vram_total')
        if vu is not None and vt:
            self.mem_used, self.mem_total = int(vu), int(vt)
        for p in glob.glob(be + '/hwmon/hwmon*/temp1_input'):
            v = read_num(p)
            if v is not None:
                self.temp = v / 1000.0
                break


def read_disks():
    seen = {}
    for p in psutil.disk_partitions(all=False):
        if p.fstype in DISK_SKIP_FS or p.mountpoint.startswith(DISK_SKIP_PREFIX):
            continue
        old = seen.get(p.device)
        if old is None or len(p.mountpoint) < len(old.mountpoint):
            seen[p.device] = p
    out = []
    for p in seen.values():
        try:
            u = psutil.disk_usage(p.mountpoint)
        except OSError:
            continue
        if u.total > 0:
            out.append({'mount': p.mountpoint, 'used': u.used, 'total': u.total, 'pct': u.percent})
    out.sort(key=lambda d: (d['mount'] != '/', -d['total']))
    return out[:MAX_DISKS]


def net_counters():
    rx = tx = 0
    for name, c in psutil.net_io_counters(pernic=True).items():
        if name == 'lo' or name.startswith(('veth', 'docker', 'br-', 'virbr')):
            continue
        rx += c.bytes_recv
        tx += c.bytes_sent
    return rx, tx


def main():
    gpu = Gpu()
    boot = psutil.boot_time()
    psutil.cpu_percent(None)
    psutil.cpu_percent(None, percpu=True)
    disks = read_disks()
    net_prev = (time.monotonic(),) + net_counters()
    net_up = net_dn = 0.0
    net_hist = []
    i = 0
    first = True
    while True:
        cores = psutil.cpu_percent(None, percpu=True)
        freq = psutil.cpu_freq()
        vm, sw = psutil.virtual_memory(), psutil.swap_memory()
        gpu.poll()
        if i % 5 == 0 and not first:
            try:
                disks = read_disks()
            except Exception:
                pass
        now = time.monotonic()
        rx, tx = net_counters()
        dt = now - net_prev[0]
        if dt > 0 and not first:
            net_dn = max(0.0, (rx - net_prev[1]) / dt)
            net_up = max(0.0, (tx - net_prev[2]) / dt)
            net_hist = (net_hist + [[net_up, net_dn]])[-NET_HIST:]
        net_prev = (now, rx, tx)

        data = {
            'cpu': psutil.cpu_percent(None) if not first else 0.0,
            'cores': cores,
            'freq': freq.current if freq else 0.0,
            'cpu_temp': cpu_temp(),
            'ram_used': vm.used, 'ram_total': vm.total, 'ram_pct': vm.percent,
            'swap_used': sw.used, 'swap_total': sw.total, 'swap_pct': sw.percent,
            'gpu_pct': gpu.pct, 'gpu_mem_used': gpu.mem_used, 'gpu_mem_total': gpu.mem_total,
            'gpu_temp': gpu.temp,
            'disks': disks,
            'net_up': net_up, 'net_dn': net_dn, 'net_hist': net_hist,
            'uptime': int(time.time() - boot),
        }
        try:
            sys.stdout.write(json.dumps(data) + '\n')
            sys.stdout.flush()
        except (BrokenPipeError, OSError):
            return
        time.sleep(0.4 if first else 1.0)
        first = False
        i += 1


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
