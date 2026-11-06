# -*- coding: utf-8 -*-
"""注册 Stelarith-idp 开机自启计划任务（快速版）。

设计（遵循 stelarith-win-autostart-ops）：
- 双触发器：BootTrigger + TimeTrigger(每 5 分钟，XML 不写 Duration 才无限重复)
- ExecutionTimeLimit=PT0S（默认 PT72H 会在第 3 天掐掉长跑服务）
- MultipleInstancesPolicy=IgnoreNew
- Principal: N7-20091211\\Administrator, LogonType=S4U, RunLevel=HighestAvailable
  （SYSTEM 读不了 dsh-vault 的 master.key，ACL 只授 Administrator）
- 启动器自带循环自愈，故 RestartCount 只是二级兜底

用法：
  python _idp_task.py install   注册并立即启动
  python _idp_task.py status    查任务 + health
  python _idp_task.py remove    卸载
"""
import os
import subprocess
import sys
import xml.sax.saxutils as sx

ROOT = r"D:\Stelarith\Stelarith-xingjikong-qt"
PY = r"C:\Users\Administrator\.workbuddy\binaries\python\versions\3.14.3\python.exe"
LAUNCHER = os.path.join(ROOT, "scripts", "_idp_launcher.py")
TASK = "StelarithIdp"
USER_ID = r"N7-20091211\Administrator"
XML_PATH = os.path.join(os.environ.get("TEMP", r"C:\Windows\Temp"), "stelarith_idp_task.xml")

XML = """<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Stelarith-idp 独立认证服务常驻（127.0.0.1:8861；S4U 读 dsh-vault）</Description>
    <URI>\\{task}</URI>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Delay>PT30S</Delay>
    </BootTrigger>
    <TimeTrigger>
      <Enabled>true</Enabled>
      <StartBoundary>2026-11-07T00:00:00</StartBoundary>
      <Repetition>
        <Interval>PT5M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>{user}</UserId>
      <LogonType>S4U</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>3</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>{py}</Command>
      <Arguments>"{launcher}"</Arguments>
      <WorkingDirectory>{root}</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"""


def run(args, **kw):
    p = subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", **kw)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def install():
    xml = XML.format(task=TASK, user=sx.escape(USER_ID), py=sx.escape(PY),
                     launcher=sx.escape(LAUNCHER), root=sx.escape(ROOT))
    # schtasks /XML 要求文件为 UTF-16（带 BOM）
    with open(XML_PATH, "wb") as f:
        f.write(b"\xff\xfe" + xml.replace("\n", "\r\n").encode("utf-16-le"))
    print("[install] XML -> %s (%d bytes)" % (XML_PATH, os.path.getsize(XML_PATH)))
    rc, out = run(["schtasks", "/Create", "/TN", TASK, "/XML", XML_PATH, "/F"])
    print("[schtasks /Create] rc=%d\n%s" % (rc, out.strip()))
    if rc != 0:
        return rc
    rc, out = run(["schtasks", "/Run", "/TN", TASK])
    print("[schtasks /Run] rc=%d\n%s" % (rc, out.strip()))
    return rc


def status():
    rc, out = run(["schtasks", "/Query", "/TN", TASK, "/V", "/FO", "LIST"])
    print("[schtasks /Query] rc=%d\n%s" % (rc, out.strip()[:3000]))
    import urllib.request
    try:
        with urllib.request.urlopen("http://127.0.0.1:8861/health", timeout=5) as r:
            print("[health] HTTP %d %s" % (r.status, r.read(400).decode("utf-8", "replace")))
    except Exception as e:
        print("[health] FAIL %r" % (e,))
    for name in ("launcher.log", "child.log"):
        p = os.path.join(ROOT, "Stelarith-idp", "logs", name)
        if os.path.exists(p):
            print("--- %s (tail) ---" % name)
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                print("".join(f.readlines()[-12:]))
    return 0


def remove():
    rc, out = run(["schtasks", "/End", "/TN", TASK])
    print("[schtasks /End] rc=%d %s" % (rc, out.strip()))
    rc, out = run(["schtasks", "/Delete", "/TN", TASK, "/F"])
    print("[schtasks /Delete] rc=%d %s" % (rc, out.strip()))
    return rc


if __name__ == "__main__":
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    sys.exit({"install": install, "status": status, "remove": remove}[action]())
