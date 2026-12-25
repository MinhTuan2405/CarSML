#!/usr/bin/env python3
"""Chạy và đo các bài test. Các script khác gọi, không cần chạy tay:

  run.py godot [bài...]          chạy các bài của godot.txt, nhiều bài cùng lúc; ghi log và mã thoát, không chấm đạt hay hỏng (test.sh chấm)
  run.py names [bài...]          tên các bài sẽ chạy
  run.py one <file test> ...     chạy một file test Rust và đo nó (cargo gọi qua CARGO_TARGET_..._RUNNER)
  run.py inventory <danh sách>   docs/tests.md có đủ và đúng mọi bài không; <danh sách> là đầu ra của `cargo test -- --list`
  run.py report                  bảng thời gian từng bước, mười bài tốn CPU nhất, bài vượt ngân sách

Số đo ghi thêm vào file $TIMES, mỗi dòng: loại, tên, giây thật, giây CPU, RAM GB. Giây CPU là số để so giữa các lần: máy dùng chung nên giây
thật tùy lúc. CPU của container docker (dựng DLL, Wine) không đo được ở đây.
"""
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
LOGS = Path(os.environ.get("LOG_DIR", ROOT / ".scratch/logs"))
SHORT = {"@": ["--path", "game"], "60": ["--fixed-fps", "60"], "mute": ["--audio-driver", "Dummy"]}
CORE_BUDGET = 10


def rows(file):
    lines = (HERE / file).read_text().splitlines()
    return [line.split() for line in lines if line.strip() and not line.startswith("#")]


def tests():
    out = {}
    for name, cpu, ram, limit, user, *command in rows("godot.txt"):
        if name in out:
            sys.exit(f"LỖI: godot.txt có hai dòng {name}")
        cut = command.index("--") if "--" in command else len(command)
        args = [a for word in command[:cut] for a in SHORT.get(word, [word])] + command[cut:]
        out[name] = dict(name=name, cpu=float(cpu), ram=float(ram), limit=float(limit), user=user, args=args)
    return out


def record(kind, name, wall, cpu, ram):
    if os.environ.get("TIMES"):
        with open(os.environ["TIMES"], "a") as f:
            f.write(f"{kind}\t{name}\t{wall:.1f}\t{cpu:.1f}\t{ram:.2f}\n")


def usage(pid, began):
    """Chờ tiến trình xong: mã thoát, giây thật, giây CPU, RAM nhiều nhất (GB), tính cả tiến trình con mà nó đã chờ."""
    _, status, used = os.wait4(pid, 0)
    return os.waitstatus_to_exitcode(status), time.time() - began, used.ru_utime + used.ru_stime, used.ru_maxrss / 2**20


def one(command):
    began = time.time()
    child = subprocess.Popen(command)
    rc, wall, cpu, ram = usage(child.pid, began)
    record("core", re.sub(r"-[0-9a-f]{16}$", "", Path(command[0]).name), wall, cpu, ram)
    sys.exit(rc if rc >= 0 else 128 - rc)


def chosen(wanted):
    """Các bài được gọi tên, `hnhp_queue` cũng là `drive-hnhp_queue`; kèm các bài phải chạy trước nó trong cùng thư mục user://."""
    table = tests()
    names = set()
    for w in wanted:
        found = [n for n in table if n == w] or [n for n in table if n.partition("-")[2] == w]
        if not found:
            sys.exit(f"LỖI: không có bài {w}. Các bài: {' '.join(table)}")
        names.update(found)
    out, after = [], set()
    for t in reversed(table.values()):
        if not wanted or t["name"] in names or t["user"] in after:
            out.insert(0, t)
            after |= {t["user"]} - {"-"}
    return out


def godot(wanted):
    # Các bài chung thư mục user:// nối thành một chuỗi, chạy lần lượt. Chuỗi nặng nhất chạy trước để không còn bài dài nào đứng một mình ở cuối.
    chains = {}
    for t in chosen(wanted):
        chains.setdefault(t["user"] if t["user"] != "-" else "=" + t["name"], []).append(t)
    waiting = sorted(chains.values(), key=lambda c: -sum(t["cpu"] for t in c))
    at_once = int(os.environ.get("TESTS_AT_ONCE", 24))
    free = int(re.search(r"MemAvailable:\s+(\d+)", Path("/proc/meminfo").read_text())[1]) / 2**20
    room = min(float(os.environ.get("TESTS_RAM_GB", 22)), free * 0.75)
    users = Path(os.environ["TEST_USERS"])
    running = {}

    def start(chain):
        t = chain[0]
        env = dict(os.environ)
        if t["user"] != "-":
            (users / t["user"]).mkdir(parents=True, exist_ok=True)
            env["XDG_DATA_HOME"] = str(users / t["user"])
        with open(LOGS / f"{t['name']}.log", "wb") as log:
            child = subprocess.Popen([os.environ["GODOT"], "--headless", *t["args"]], cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        # Giữ `child`: Popen bị bỏ giữa chừng thì lần Popen sau tự thu tiến trình đã xong, và os.wait4 ở dưới báo ChildProcessError.
        running[child.pid] = dict(chain=chain, began=time.time(), late=False, child=child)

    def stop(*_):
        for pid in running:
            os.killpg(pid, signal.SIGKILL)
        sys.exit(130)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    while waiting or running:
        for chain in list(waiting):
            used = sum(max(t["ram"] for t in r["chain"]) for r in running.values())
            if len(running) < at_once and (not running or used + max(t["ram"] for t in chain) <= room):
                waiting.remove(chain)
                start(chain)
        time.sleep(0.05)
        for pid, r in list(running.items()):
            t = r["chain"][0]
            wall = time.time() - r["began"]
            if wall > t["limit"] and not r["late"]:
                r["late"] = True
                os.killpg(pid, signal.SIGKILL)
            done, status, used = os.wait4(pid, os.WNOHANG)
            if not done:
                continue
            del running[pid]
            rc = r["child"].returncode = 124 if r["late"] else os.waitstatus_to_exitcode(status)
            (LOGS / f"{t['name']}.rc").write_text(f"{rc}\n")
            record("godot", t["name"], wall, used.ru_utime + used.ru_stime, used.ru_maxrss / 2**20)
            if len(r["chain"]) > 1:
                start(r["chain"][1:])


def inventory(listing):
    """So danh sách bài có thật với các dòng bảng `| `tên` | ...` của docs/tests.md, cả hai chiều."""
    real = {f"godot {n}" for n in tests()}
    where = None
    for line in Path(listing).read_text().splitlines():
        if m := re.match(r"\s*Running (?:unittests )?(\S+) \(", line):
            path = Path(m[1])
            where = path.stem if path.parent.name == "tests" else re.search(r"/(carsml_\w+)-", line)[1]
        elif (m := re.match(r"(\S+): test$", line)) and where:
            real.add(f"{where} {m[1]}")
    written, section = set(), None
    for line in (ROOT / "docs/tests.md").read_text().splitlines():
        if m := re.match(r"#+ .*`([\w-]+)`", line):
            section = m[1]
        elif line.startswith("#"):
            section = None
        elif section and (m := re.match(r"\| `([\w:-]+)` \|", line)):
            written.add(f"{section} {m[1]}")
    for what in sorted(real - written):
        print(f"THIẾU trong docs/tests.md: {what}")
    for what in sorted(written - real):
        print(f"THỪA trong docs/tests.md, không còn bài này: {what}")
    if real != written:
        sys.exit("LỖI: docs/tests.md không khớp các bài đang có. Thêm test thì thêm một dòng ghi nó bảo vệ yêu cầu nào.")
    print(f"docs/tests.md có đủ {len(real)} bài")


def report():
    done = [line.split("\t") for line in Path(os.environ["TIMES"]).read_text().splitlines()]
    done = [(kind, name, float(wall), float(cpu), float(ram)) for kind, name, wall, cpu, ram in done]
    print("  giây thật  giây CPU  bước")
    for kind, name, wall, cpu, _ in done:
        if kind in ("step", "script"):
            print(f"  {wall:9.0f}  {cpu:8.0f}  {'  ' if kind == 'step' else ''}{name}")
    budget = {"core " + r[0]: float(r[1]) for r in rows("core.txt")}
    budget |= {f"godot {n}": t["cpu"] for n, t in tests().items()}
    each = sorted((d for d in done if d[0] in ("core", "godot")), key=lambda d: -d[3])
    print(f"\n  Mười bài tốn CPU nhất, trên {len(each)}\n  giây thật  giây CPU  ngân sách  RAM GB  bài")
    late = []
    for kind, name, wall, cpu, ram in each:
        most = budget.get(f"{kind} {name}", CORE_BUDGET)
        if cpu > most:
            late.append(f"CẢNH BÁO ngân sách: {kind} {name} tốn {cpu:.0f} giây CPU, ngân sách {most:.0f}")
        if (kind, name, wall, cpu, ram) in each[:10]:
            print(f"  {wall:9.0f}  {cpu:8.0f}  {most:9.0f}  {ram:6.1f}  {kind} {name}")
    print("\n" + ("\n".join(late) if late else "  Không bài nào vượt ngân sách CPU"))


if __name__ == "__main__":
    what, *rest = sys.argv[1:] or [""]
    if what == "godot":
        godot(rest)
    elif what == "one":
        one(rest)
    elif what == "names":
        print("\n".join(t["name"] for t in chosen(rest)))
    elif what == "inventory":
        inventory(*rest)
    elif what == "report":
        report()
    else:
        sys.exit(__doc__)
