# Geekworm X873 V2.0 电源管理

[English](README.md) · 简体中文

**v0.2.4 测试版，适用于 Raspberry Pi 4 Model B 和 X873 V2.0。** 尚未完成实机验证。请使用没有重要数据的测试用 microSD 卡。软件无法识别扩展板版本，安装前请核对板上的版本标记。

## 在 Raspberry Pi OS Bookworm 上安装

当前分支 `bookworm` 需要 **libgpiod 1.x**。如果你使用 Trixie，请切换到 [`main` 分支的中文说明](https://github.com/geekworm-com/x873-script/blob/main/README.zh-CN.md)。可运行 `cat /etc/os-release` 查看系统版本。

请使用干净的测试系统，确认弹簧针接触良好，GPIO4、GPIO17 和 GPIO23 没有被占用。如果 GPIO4 已用于 1-Wire，请先解除冲突。X873 不需要 PWM 配置或风扇服务。

先保存工作。安装脚本会启动电源管理服务，检测到空闲信号后设置开机自启。

```sh
sudo apt update
sudo apt install -y git
git clone -b bookworm https://github.com/geekworm-com/x873-script.git
cd x873-script
sudo bash install.sh
sudo systemctl status x873.service --no-pager
```

已有本地副本时，可直接进入对应分支的项目目录运行安装命令。安装脚本会按需安装 `gpiod` 和 `util-linux`，不会修改 `rc.local`、`config.txt` 或 Shell 配置文件。

## Manjaro ARM（暂未实测）

**Manjaro ARM 暂未进行实机测试。** 请使用运行 systemd 的 Raspberry Pi 4B，并确认 gpiochip0 对应 BCM2711。跳过上面的 APT 命令。缺少 GPIO 工具或 `flock` 时，安装脚本会提示以下安装命令并退出。第一条命令会同时升级整个系统，请确认后再手动执行。

```sh
sudo pacman -Syu --needed libgpiod util-linux
gpioset --version
```

libgpiod 2.x 请选择 [main](https://github.com/geekworm-com/x873-script/tree/main)，1.x 请选择 [bookworm](https://github.com/geekworm-com/x873-script/tree/bookworm)。进入对应分支的项目目录运行 `sudo bash install.sh`，然后用 `sudo systemctl status x873.service --no-pager` 检查服务状态。

## 电源按键和软件关机

| 操作 | 预期结果 |
| --- | --- |
| 关机后单击 | 开机 |
| 按住 1 秒后松开 | 重启 |
| 按住 3 秒后松开 | 请求系统安全关机 |
| 按住 7 秒 | 硬件强制断电，可能丢失数据 |
| 断开电源后装上自动开机跳线 | 恢复供电时自动开机 |

通过软件关机前请保存工作，然后执行以下命令。

```sh
sudo x873off
```

安装脚本会将 `x873off` 放到 `/usr/local/bin`。服务运行后，可在任意目录执行上述命令，无需设置别名。如果 sudo 找不到命令，请使用 `sudo /usr/local/bin/x873off`。

命令执行成功只表示发出了按键脉冲。请观察电源指示灯，并确认下次可以正常开机。普通系统关机命令可能让扩展板继续供电。详见[实物测试清单](TODO.md#board-checks)。

## 卸载或更新

**请先备份对已安装文件所做的修改。** 卸载脚本会停止服务并删除已安装的 `xPWR.sh`、`xSoft.sh`、`x873off` 和 `x873.service`，包括本地修改。若这些路径是符号链接，脚本会停止操作。其他文件、自定义 systemd 配置和调试日志会保留。

仅卸载时，在项目目录执行以下命令。已拉取新版代码也可以直接卸载。

```sh
sudo bash uninstall.sh
```

更新当前分支时，依次执行以下命令。任何一步失败都请先停止。

```sh
git pull --ff-only
sudo bash uninstall.sh
sudo bash install.sh
sudo systemctl status x873.service --no-pager
```

切换分支时，先卸载，再执行 `git switch main` 或 `git switch bookworm`。用 `git pull --ff-only` 更新所选分支后，重新安装并检查服务状态。

## 故障排查

```sh
gpiodetect
gpioset --version
sudo journalctl -u x873.service -b -n 60 --no-pager
sudo systemctl is-enabled x873.service
```

检查监听状态、GPIO 读取错误和电源操作记录。如果系统保留了上次启动的日志，可执行 `sudo journalctl -u x873.service -b -1` 查看。遇到设备忙、没有关机响应或意外断电时，先检查日志和弹簧针接触情况，再用 `gpioinfo gpiochip0` 查看 GPIO 占用。

## 工作原理

| BCM 编号 | 排针序号 | 用途 |
| --- | --- | --- |
| GPIO4 | 7 | 接收控制板发出的高电平信号 |
| GPIO17 | 11 | 服务运行期间维持 BOOT 高电平 |
| GPIO23 | 16 | 模拟按键，拉高约 2 秒后置低 |

安装时检查树莓派型号、GPIO 芯片和 libgpiod 版本。`x873.service` 直接调用 [xPWR.sh](xPWR.sh)（参数 `0 4 17`）监听按键，`x873off` 直接调用 [xSoft.sh](xSoft.sh)（参数 `0 23`）发送软件关机脉冲。两者安装在 `/usr/local/lib/x873`，不会覆盖其他项目的同名脚本。请使用 `x873.service` 和 `sudo x873off` 操作。

物理按键时长与 GPIO4 信号脉宽是两个不同的量。空闲时每次检查后等待 100 毫秒，检测到高电平后改为等待 20 毫秒。测得的高电平不超过 200 毫秒时忽略，超过 200 毫秒且不超过 600 毫秒时在信号结束后请求重启，超过 600 毫秒时请求关机。轮询延迟、系统调度和 10 毫秒的系统运行时间精度会影响临界值附近的判断。

启动时先等待 GPIO4 回到低电平。软件关机请求发出后，10 秒内拒绝重复请求。此时若收到异常重启脉冲，监听程序会退出并由 systemd 重启。GPIO 释放后的电平尚未实测，详见[可选硬件排查项](TODO.md#optional-diagnostics)。

## 参考资料

- [X873 V2.0 硬件和引脚图](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_hardware.html)
- [Bookworm 原始脚本](https://github.com/suptronics/x873v2.0/blob/HEAD/x873-bookworm.sh)
- [早期安装说明](https://suptronics.com/Raspberrypi/Storage/x873-v2.0_software.html)
- [Bookworm 的 gpioset 手册](https://manpages.debian.org/bookworm/gpiod/gpioset.1.en.html)

## 许可声明

`xPWR.sh` 和 `xSoft.sh` 的 MIT 许可声明见[英文 README](README.md#shared-script-license)。
