"""Run on this project's dedicated emulator. Save evidence outside Git."""
from io import BytesIO
from pathlib import Path
import os
import re
import subprocess
import tempfile
import time
import uuid
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops, ImageStat


TV = os.environ.get("TV") == "1"
API = 36 if TV else int(os.environ.get("API", "35"))
APP = "dev.songguo.songguo"
APK = "build/app/outputs/flutter-apk/app-debug.apk"
SERIAL = os.environ["SG_SERIAL"]
AVD = os.environ["SG_AVD"]
OUT = Path("build") / {
    "sg35": "smoke",
    "sgtv36": "smoke-tv",
    "sg372": "smoke-37.2",
}.get(AVD, f"smoke-{API}")


def adb(*args, binary=False):
    data = subprocess.check_output(["adb", "-s", SERIAL, *args], timeout=90)
    return data if binary else data.decode().strip()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def screen(label):
    if API == 37:
        # This image's guest screencap can abort in gfxstream. Capture the
        # same display from the emulator console and check the same pixels.
        with tempfile.TemporaryDirectory(dir=OUT.resolve()) as directory:
            adb("emu", "screenrecord", "screenshot", directory)
            files = list(Path(directory).glob("*.png"))
            require(len(files) == 1, "模拟器截屏失败")
            data = files[0].read_bytes()
    else:
        data = adb("exec-out", "screencap", "-p", binary=True)
    image = Image.open(BytesIO(data)).convert("RGB")
    (OUT / f"{label}.png").write_bytes(data)
    return image


def wait_for(label, package=APP, exact=False):
    path = "/sdcard/sg-window.xml"
    for _ in range(5):
        adb("shell", "rm", "-f", path)
        adb("shell", "uiautomator", "dump", path)
        try:
            root = ET.fromstring(adb("exec-out", "cat", path))
        except (subprocess.CalledProcessError, ET.ParseError):
            continue
        for node in root.iter("node"):
            text = " ".join(node.get(key, "") for key in ("content-desc", "text", "class"))
            matches = label in (node.get("text"), node.get("content-desc")) if exact else label in text
            if node.get("package") == package and matches:
                return node
    screen("failure")
    raise RuntimeError(f"未出现 {label}")


def tap(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
    adb("shell", "input", "tap", str((x1 + x2)//2), str((y1 + y2)//2))


def center(image):
    width, height = image.size
    return image.crop((width//10, height*43//100, width*9//10, height*57//100))


def check_video(label):
    time.sleep(2)
    image = screen(f"{label}-1")
    first = center(image)
    time.sleep(1)
    second = center(screen(f"{label}-2"))
    for frame in [first, second]:
        _, saturation, value = ImageStat.Stat(frame.convert("HSV")).mean
        require(saturation > 75 and value > 75, "未检测到彩色测试图案，可能黑屏或播放失败")
    change = sum(ImageStat.Stat(ImageChops.difference(first, second)).mean) / 3
    require(change > 1, "两帧差异过小，请检查是否卡住")
    print(f"测试图案动态变化通过，中央区域平均差异 {change:.2f}", flush=True)
    if TV:
        adb("shell", "input", "keyevent", "KEYCODE_DPAD_CENTER")
    else:
        # Pause with touch. A keyboard event on a phone can first switch input modes.
        width, height = image.size
        adb("shell", "input", "tap", str(width // 16), str(height * 865 // 1000))


def check_picker():
    # The stock English DocumentsUI navigation below is specific to sg35.
    require(AVD == "sg35", "本地选片脚本仅用于 sg35")
    picker = "com.android.documentsui"
    name = f"sg-{uuid.uuid4().hex[:8]}.mp4"
    remote = "/sdcard/Download/" + name
    try:
        adb("push", "assets/samples/sg-smoke.mp4", remote)
        adb("shell", "am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
            "-d", "file://" + remote)
        tap(wait_for("打开本地视频"))
        wait_for("Show roots", picker)
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
        tap(wait_for("打开本地视频"))
        tap(wait_for("Show roots", picker))
        tap(wait_for("Downloads", picker))
        tap(wait_for(name, picker, exact=True))
        check_video("local")
        wait_for("libmpv · 本地视频")
        status = wait_for("hwdec-current").get("content-desc")
        require(re.search(r"00:0[1-8] / 00:12", status), "本地短片未在播放中暂停")
        paused_frame = screen("local-paused")
        paused = center(paused_frame)
        time.sleep(1)
        still = center(screen("local-still"))
        require(sum(ImageStat.Stat(ImageChops.difference(paused, still)).mean) / 3 < 1,
                "暂停后测试画面仍在变化")
        require(wait_for("hwdec-current").get("content-desc") == status, "暂停后进度仍在变化")
        print(f"触控暂停 {status.splitlines()[0]}", flush=True)
        # Drag the thumb on the stock portrait sg35 image. Check the actual
        # position after release, not just the drag preview.
        thumb = wait_for("%")
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", thumb.get("bounds")))
        y = str((y1 + y2) // 2)
        width = paused_frame.width
        adb("shell", "input", "swipe", str((x1 + x2) // 2), y, str(width * 48 // 100), y, "450")
        time.sleep(1)
        after = wait_for("hwdec-current").get("content-desc")
        require(after != status and re.search(r"00:0[567] / 00:12", after), "拖动进度条后时间未定位")
        seek = center(screen("local-seek"))
        require(sum(ImageStat.Stat(ImageChops.difference(paused, seek)).mean) / 3 > 1,
                "拖动后画面没有变化")
        print(f"拖动定位 {after.splitlines()[0]}", flush=True)
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
        wait_for("打开本地视频")
        print("系统选片、取消、重选、暂停、拖动定位和退出通过", flush=True)
    finally:
        adb("shell", "rm", "-f", remote)


def check_library():
    """Dedicated sg35 only. Reuse the bundled, silent clip for every item."""
    require(AVD == "sg35", "片库流程仅用于 sg35")

    def key(code):
        adb("shell", "input", "keyevent", "KEYCODE_" + code)

    def back(count=1):
        for _ in range(count):
            key("BACK")
            time.sleep(.7)

    tap(wait_for("家里的资源"))
    tap(wait_for("载入测试数据"))
    wait_for("频道 6 · 搜索站 2")
    back()
    tap(wait_for("我的片库", exact=True))
    tap(wait_for("共 2 季"))
    tap(wait_for("第2季 · 2 集"))
    tap(wait_for("第2季 第1集"))
    tap(wait_for("导演剪辑版"))
    # Repeated runs can start with a saved position.
    dialog = wait_for("导演剪辑版")
    if "上次看到" in dialog.get("content-desc", ""):
        tap(wait_for("从头开始", exact=True))
    else:
        tap(wait_for("播放", exact=True))
    check_video("library")
    status = wait_for("Songguo subtitle test").get("content-desc")
    position = re.search(r"00:0([1-8]) / 00:12", status)
    require(position and "松果字幕测试" in status, "缺少双语字幕或播放进度")
    tap(wait_for("音轨与字幕"))
    tap(wait_for("延后 0.1 秒"))
    wait_for("偏移 0.1 秒")
    screen("library-tracks")
    back(2)
    tap(wait_for("导演剪辑版"))
    wait_for(f"上次看到 {position[1]} 秒")
    screen("library-resume")
    tap(wait_for("继续播放", exact=True))
    time.sleep(1.5)
    adb("shell", "input", "tap", "65", "2050")
    resumed = wait_for("hwdec-current").get("content-desc")
    current = re.search(r"00:(\d+) / 00:12", resumed)
    require(current and int(position[1]) <= int(current[1]) <= int(position[1])+3,
            "未按版本恢复定位")
    back(5)
    print("测试片库、选季集版本、双语字幕、偏移与续播通过", flush=True)
    tap(wait_for("直播", exact=True))
    tap(wait_for("CCTV-5"))
    wait_for("正在播")
    # First key on a touch device may just change input mode. Navigate to
    # a known starting channel in the guide using the directional controls.
    key("DPAD_UP")
    time.sleep(.7)
    key("DPAD_CENTER")
    wait_for("节目单 · 北京时间")
    tap(wait_for("CCTV-1\n测试节目"))
    time.sleep(.8)
    for _ in range(5):
        key("DPAD_UP")
    time.sleep(1.2)
    status = wait_for("正在播").get("content-desc")
    require("东方卫视" in status and "接下来" in status, "连续换台结果或节目单不匹配")
    screen("library-live")
    key("DPAD_CENTER")
    wait_for("节目单 · 北京时间")
    wait_for("正在播 ·")
    screen("library-guide")
    back()
    key("DPAD_RIGHT")
    wait_for("线路 2")
    back(3)
    wait_for("海岸来信")
    print("连续五次换台、当前和下一节目、线路与返回通过", flush=True)


def main():
    require(adb("emu", "avd", "name").splitlines()[0] == AVD, "需要专用 " + AVD + " 模拟器")
    require(adb("shell", "getprop", "sys.boot_completed") == "1", "请等待启动完成")
    require(adb("shell", "getprop", "ro.build.version.sdk") == str(API), "Android API 级别不匹配")
    print(f"正在验证 {AVD}，API {API}", flush=True)
    OUT.mkdir(parents=True, exist_ok=True)
    print(adb("install", "-r", APK))
    adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
    adb("shell", "wm", "dismiss-keyguard")
    if TV:
        adb("shell", "am", "force-stop", APP)
        category = "android.intent.category.LEANBACK_LAUNCHER"
        resolved = adb("shell", "cmd", "package", "resolve-activity", "--brief",
                       "-a", "android.intent.action.MAIN", "-c", category, APP)
        require(APP + "/.MainActivity" in resolved, "电视启动入口未注册")
        adb("shell", "monkey", "-p", APP, "-c", category, "1")
    else:
        adb("shell", "am", "start", "-S", "-W", "-n", APP + "/.MainActivity")
    wait_for("海岸来信")
    screen("catalog")
    if TV:
        adb("shell", "input", "keyevent", "KEYCODE_DPAD_DOWN")
        require(wait_for("播放测试").get("focused") == "true", "遥控器未选中播放测试")
        adb("shell", "input", "keyevent", "KEYCODE_DPAD_CENTER")
        require(wait_for("sg-smoke.mp4").get("focused") == "true", "首个样片没有获得焦点")
        screen("focused")
        adb("shell", "input", "keyevent", "KEYCODE_DPAD_CENTER")
        print("Leanback、方向键和确定键通过", flush=True)
    else:
        tap(wait_for("android.widget.EditText"))
        adb("shell", "input", "text", "sgmissing")
        wait_for("没有找到")
        screen("empty")
        tap(wait_for("清空搜索"))
        wait_for("星海以外")
        print("搜索、空结果、清空恢复通过", flush=True)
        tap(wait_for("播放测试"))
        tap(wait_for("sg-smoke.mp4"))
    check_video("video")
    status = wait_for("hwdec-current")
    print(status.get("content-desc"))
    require(re.search(r"00:0[1-9] / 00:12", status.get("content-desc")),
            "未在样片播放中暂停")
    if TV:
        adb("shell", "input", "keyevent", "KEYCODE_DPAD_LEFT")
        wait_for("00:00 / 00:12")
        print("遥控器确定暂停、左键回到开头通过", flush=True)
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    wait_for("本地样片")
    if os.environ.get("SG_PICKER") == "1":
        check_picker()
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    wait_for("海岸来信")
    screen("returned")
    if os.environ.get("SG_LIBRARY") == "1":
        check_library()
    print("返回片库通过。模拟器结果仅用于功能验收。")


if __name__ == "__main__":
    main()
