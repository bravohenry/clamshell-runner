# clamshell-runner

> **Archived.** Use [KeepScreen](https://github.com/wenhaoqiasd/KeepScreen) instead, a menu bar app that builds on this work. 本仓库已归档，请改用 KeepScreen。

Run a MacBook with the lid closed and no monitor attached as a headless machine that still has a working screen, so screenshots and GUI browsers keep working.

## The problem

When you close a MacBook's lid, the built-in display goes offline. With no external monitor there is no active display at all. `screencapture` fails or returns nothing useful, and GUI apps such as a headed Chrome have nowhere to draw. That breaks agents and CI runners that take screenshots or drive a real browser.

Keeping the Mac awake does not fix this. You also need a display, and that display must not sleep or lock.

## How it works

Two small launchd jobs:

- **`virtual-display`** (LaunchAgent, runs in your login session) creates a 1920×1080 virtual display through the private `CGVirtualDisplay` API whenever no real display is awake. As soon as a real display is awake (an external monitor, or the built-in panel when you open the lid), it releases the virtual one. It checks every 3 seconds.
  - Only awake, non-virtual displays count. It ignores the placeholder display (`unkn`/`virt`) that WindowServer adds when nothing else is connected, and every display with vendor ID `0x3456`: its own leftovers and DeskPad.
  - A monitor that is connected but asleep does not count, so the virtual display comes up and screenshots keep working. With `displaysleep 0` (see below) an attached monitor never sleeps and this does not happen. With a non-zero `displaysleep`, expect the virtual display to appear each time the monitor goes to sleep, and macOS may move windows onto it.
  - While the displays sleep, macOS keeps a released virtual display listed as online until they wake. On start and on `SIGTERM`/`SIGINT`, the tool declares brief user activity (like `caffeinate -u`) to wake the displays and drop such leftovers. A `SIGKILL`ed copy is cleaned up the same way by the next start.
- **`keep-awake-on-ac`** (LaunchDaemon, runs as root) disables lid-closed sleep while on AC power with `pmset -a disablesleep 1`. On battery with the lid closed it puts the Mac to sleep right away, so it won't cook in a bag.

Each part works on its own. You can install only the agent if you already keep the Mac awake another way.

## Install

Requires Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/bravohenry/clamshell-runner
cd clamshell-runner
./install.sh            # both parts
./install.sh agent      # virtual display only, no sudo
./install.sh daemon     # keep-awake-on-ac only
```

What needs `sudo`: only the daemon part. It copies `scripts/keep-awake-on-ac` to `/usr/local/bin`, the plist to `/Library/LaunchDaemons`, and loads it into the system domain.

The agent installs `virtual-display` to `~/.local/bin` and its plist to `~/Library/LaunchAgents`, with no sudo. Override with `BIN_DIR=...`, `WIDTH=...`, `HEIGHT=...`.

Uninstall with `./uninstall.sh` (same `agent` / `daemon` arguments). Removing the daemon also runs `sudo pmset -a disablesleep 0`.

## Manual steps

These change security or power settings, so the installer only prints them. Do them once:

1. **Displays never sleep on AC.** A sleeping display, virtual or not, disappears from `screencapture`.
   ```sh
   sudo pmset -c displaysleep 0
   ```
2. **No password after display sleep or screen saver.** A locked session shows only the wallpaper on secondary displays, so your windows won't be captured.
   ```sh
   sysadminctl -screenLock off -password -
   defaults -currentHost write com.apple.screensaver idleTime -int 0
   ```
3. **Unlock the session once.** Changing the settings does not unlock a session that is already locked, and nothing can type into the lock screen for you. Unlock with a keyboard on an external monitor, or over Screen Sharing (`vnc://<host>`). After a reboot you have to log in once again.
4. **Allow Screen Recording** for the app that takes screenshots (System Settings → Privacy & Security → Screen & System Audio Recording). macOS shows a prompt the first time. Until you answer, the prompt sits in the middle of every screenshot.

Check the state:

```sh
pmset -g | grep -E 'SleepDisabled|displaysleep'
sysadminctl -screenLock status
system_profiler SPDisplaysDataType | grep -E '^        [A-Z]|Online|Asleep'
cat /tmp/clamshell-runner.virtual-display.log
```

## Taking screenshots

**Don't hard-code a display number or ID.** The virtual display gets a new `CGDirectDisplayID` each time it is recreated, and its `screencapture -D` index depends on what else is connected: with the lid closed and no monitor it is `-D 1`; with an external monitor attached it does not exist at all.

With the lid closed and nothing attached it is the only display, so plain `screencapture -x out.png` captures it. If you need a specific display, look the ID up at capture time, for example with `CGGetOnlineDisplayList`.

## Known limitations

- `CGVirtualDisplay` is a **private API**. A macOS update can change or remove it without notice.
- Tested only on **macOS 27.3** on a MacBook Pro (M1 Pro, MacBookPro18,1) and **macOS 27.0** on a MacBook Pro (M5 Pro, Mac17,8).
- Switching between the virtual display and a monitor was tested with a second virtual display standing in for the monitor. **Plugging and unplugging a real monitor has not been tested yet.**
- Detection polls every 3 seconds, because display reconfiguration callbacks never fire in a bare command-line process. Expect up to ~3 seconds with no display after you unplug a monitor.
- The agent needs a logged-in GUI session. It does not run at the login window.
- A lid-closed MacBook with a lit display and a busy browser runs warm. Give it airflow.

## 中文说明

**解决什么问题**：MacBook 合盖、又没接外接显示器时，系统里没有任何在线显示器，截图和有界面的浏览器都会失败。

**怎么做的**：`virtual-display` 在没有其他显示器时，用私有 API `CGVirtualDisplay` 建一块 1920×1080 的虚拟屏；接上外接屏或打开盖子后自动释放。`keep-awake-on-ac` 在插电时禁止合盖睡眠，用电池且合盖时立即睡眠。

**安装**：`./install.sh`，只有 daemon 部分需要 sudo。装完后要手动做四件事：`sudo pmset -c displaysleep 0`、关掉显示器睡眠后的锁屏密码、手动解锁一次会话、给截图的应用开屏幕录制权限。

**注意**：截图时不要写死屏幕编号或 displayID，虚拟屏每次重建 ID 都会变。目前在 macOS 27.3（M1 Pro）和 macOS 27.0（M5 Pro，Mac17,8）上测过，真实显示器插拔还没实测。只把醒着的非虚拟屏算作“有屏”：外接屏睡着时也会建虚拟屏，所以建议 `displaysleep 0`。显示器睡眠期间释放的虚拟屏会残留，程序启动和退出时会短暂唤醒显示器来清掉残留。

## License

MIT. The private API declarations are based on [DeskPad](https://github.com/Stengo/DeskPad) (MIT).
