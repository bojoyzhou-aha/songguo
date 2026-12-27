"""Run on this project's dedicated emulator. Save evidence outside Git."""
from io import BytesIO
from pathlib import Path
import os
import re
import subprocess
import tempfile
import time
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


def wait_for(label):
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
            if node.get("package") == APP and label in text:
                return node
    screen("failure")
    raise RuntimeError(f"未出现 {label}")


def tap(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
    adb("shell", "input", "tap", str((x1 + x2)//2), str((y1 + y2)//2))


def center(image):
    width, height = image.size
    return image.crop((width//10, height*43//100, width*9//10, height*57//100))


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
    time.sleep(2)
    first = center(screen("video-1"))
    time.sleep(1)
    second = center(screen("video-2"))
    for frame in [first, second]:
        _, saturation, value = ImageStat.Stat(frame.convert("HSV")).mean
        require(saturation > 75 and value > 75, "未检测到彩色测试图案，可能黑屏或播放失败")
    change = sum(ImageStat.Stat(ImageChops.difference(first, second)).mean) / 3
    require(change > 1, "两帧差异过小，请检查是否卡住")
    print(f"测试图案动态变化通过，中央区域平均差异 {change:.2f}", flush=True)
    status = wait_for("hwdec-current")
    print(status.get("content-desc"))
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    wait_for("本地样片")
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    wait_for("海岸来信")
    screen("returned")
    print("返回片库通过。模拟器结果仅用于功能验收。")


if __name__ == "__main__":
    main()
