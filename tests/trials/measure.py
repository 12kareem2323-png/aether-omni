"""Child process measurements. CPU seconds are summed across threads, RSS in bytes."""
from pathlib import Path
import os
import platform
import subprocess
import time


def run(args, stderr, stdout=None, timeout=180, stdin=None):
    cmd = [str(x) for x in args]
    with Path(stderr).open("wb") as err, Path(stdout or os.devnull).open("wb") as out:
        start = time.perf_counter()
        with Path(stdin or os.devnull).open("rb") as incoming:
            p = subprocess.Popen(cmd, stdin=incoming, stdout=out, stderr=err)
        try:
            if os.name == "nt":
                # The handle remains open after the process finishes until p is released.
                import ctypes as c
                from ctypes import wintypes as wt

                class Counters(c.Structure):
                    _fields_ = [("cb", wt.DWORD), ("PageFaultCount", wt.DWORD)] + [
                        (key, c.c_size_t) for key in ("PeakWorkingSetSize", "WorkingSetSize",
                                                      "QuotaPeakPagedPoolUsage", "QuotaPagedPoolUsage",
                                                      "QuotaPeakNonPagedPoolUsage", "QuotaNonPagedPoolUsage",
                                                      "PagefileUsage", "PeakPagefileUsage")]

                status = p.wait(timeout=timeout)
                handle = wt.HANDLE(int(p._handle))
                info = Counters()
                info.cb = c.sizeof(info)
                times = [c.c_uint64() for _ in range(4)]
                if not c.windll.psapi.GetProcessMemoryInfo(handle, c.byref(info), info.cb):
                    raise c.WinError()
                if not c.windll.kernel32.GetProcessTimes(handle, *(c.byref(t) for t in times)):
                    raise c.WinError()
                cpu = (times[2].value + times[3].value) / 10000000
                peak = info.PeakWorkingSetSize
            else:
                while True:
                    pid, code, usage = os.wait4(p.pid, os.WNOHANG)
                    if pid == p.pid:
                        p.returncode = status = os.waitstatus_to_exitcode(code)
                        break
                    if time.perf_counter() > start + timeout:
                        raise TimeoutError(cmd[0])
                    time.sleep(.004)
                cpu = usage.ru_utime + usage.ru_stime
                peak = usage.ru_maxrss * (1 if platform.system() == "Darwin" else 1024)
            wall = time.perf_counter() - start
            if status != 0:
                raise subprocess.CalledProcessError(status, cmd)
            return dict(wall=round(wall, 5), cpu=round(cpu, 5), rss=peak)
        finally:
            if p.poll() is None:
                p.kill()
                p.wait()
