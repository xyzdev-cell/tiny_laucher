# tiny-forward

轻量的 Windows 原生进程转发器。用 C 和 Win32 API 实现，目标程序和参数由命令行提供，不绑定 Winc。支持直接转发和 IFEO 转发；EXE 不读写注册表、不提权、不经过脚本解释器、不常驻、不访问网络。

当前交付为 Windows x64，GUI 子系统，显式 `asInvoker`。本机 GCC 15.2 Release 构建为 **22,016 字节（21.5 KiB）**，仅依赖 Windows 自带的 KERNEL32、USER32、SHELL32 和 msvcrt，不需要安装 VC 运行库。其他编译器的产物大小可能不同。

## 直接使用

```powershell
.\dist\tiny-forward.exe --target 'C:\Apps\editor.exe' -- 'D:\notes\hello.txt'
```

命令格式：

```text
tiny-forward.exe --target <绝对 EXE 路径>
  [--ifeo <原程序文件名.exe>] [--wait] [--notepad]
  [--arg <固定参数>]... [--file-arg <有文件时的参数>]...
  -- [IFEO 附加的原程序路径] [传入参数 ...]
```

以上换行仅用于排版。`--target` 和最后的 `--` 必填；后者之后的数据不会被识别为转发器选项。

| 选项 | 行为 |
| --- | --- |
| `--target` | 显式启动的目标 EXE 绝对路径，不通过 PATH 搜索 |
| `--ifeo image.exe` | 校验并移除分隔符后第一个参数，其文件名须匹配 image.exe，不区分大小写 |
| `--arg value` | 在转发数据前添加固定参数，可重复，包括以 `-` 开头的值 |
| `--file-arg value` | 有传入参数时才添加，位于固定参数之后；通用模式下只判断有无参数 |
| `--wait` | 等待所创建的进程退出，并传播其退出码；默认创建成功就返回 |
| `--notepad` | 接受零或一个文件，将其转为绝对路径；拒绝 `/p`、`/pt` 等斜杠开关和多个参数 |
| `--help` | 显示简要帮助；双击无参数启动也显示帮助 |

始终继承调用方工作目录及环境，不继承无关句柄。正确引用空参数、Unicode、空格、双引号及连续反斜杠。通用模式原样传递参数；记事本模式不会把原记事本路径传给编辑器。

直接模拟一次 Winc 的 IFEO 转发（不修改注册表）：

```powershell
.\dist\tiny-forward.exe --target "$env:LOCALAPPDATA\Programs\winc\winc.exe" --ifeo notepad.exe --notepad --wait --file-arg --wait -- 'C:\Windows\notepad.exe' 'D:\notes\hello.txt'
```

两个 `--wait` 分属转发器和 Winc：前者等待子进程，后者仅在有文件时传给 Winc。不使用 Winc 内部的 `--launcher` 参数。

## 启用记事本替换

使用 **PowerShell 7 管理员终端**，先把 EXE 放到稳定位置，然后运行：

```powershell
.\scripts\install.ps1 -TargetPath "$env:LOCALAPPDATA\Programs\winc\winc.exe" -Wait -FileArgument '--wait'
```

默认使用本项目 `dist\tiny-forward.exe`。也可以通过 `-LauncherPath 'C:\Tools\tiny-forward.exe'` 指定部署位置。目标参数通过 `-TargetArgument` 和 `-FileArgument` 的字符串数组传入。

脚本会生成类似以下的 `Debugger`，其中目标路径和参数全部直接写在命令中：

```text
"C:\Tools\tiny-forward.exe" "--target" "C:\Apps\Winc\winc.exe" "--ifeo" "notepad.exe" "--notepad" "--wait" "--file-arg" "--wait" "--"
```

仅脚本需要管理员权限，不自动请求 UAC；请自行打开管理员终端。EXE 日常运行不需要提权。安装脚本不启动目标程序。

查询（无需管理员）：

```powershell
.\scripts\status.ps1
```

恢复（管理员）：

```powershell
.\scripts\uninstall.ps1
```

修改目标或参数：先卸载恢复，再用新参数安装。相同配置重复安装不会覆盖首次备份。若安装前已有其他 `Debugger`，脚本会拒绝，确认其用途后才能显式加 `-Replace`。

脚本使用 HKLM 的 64 位注册表视图：

```text
SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe
```

只修改 `Debugger` 和 `UseFilter`，保留已有子键及其他值；原值的存在性、类型和数据备份在 `HKLM\SOFTWARE\TinyForward\Notepad`。安装先保存备份，再写入配置；恢复成功后才删除备份。失败或中断可重试卸载；若发现第三方修改则保留备份并报错。

这是机器级替换。目标是用户目录下的 Winc 时，其他用户可能无法使用；请按实际使用范围选择路径。启用期间不要移动 EXE 或目标程序；删除文件前先运行卸载脚本。卸载 Notepad3 后若仍有残留配置，可先通过状态脚本查看。

## 行为边界

- 记事本适配支持无文件、一个正确引用的文件路径、相对路径和不存在的新文件。不支持打印、编码开关及未引用而被拆成多项的含空格路径。
- `-example.txt` 会转为绝对文件路径，避免 Winc 当作选项；以 `/` 开头的输入在记事本模式中拒绝。
- 无文件时不向 Winc 传 `--wait`，接受其恢复上次目录的行为，不创建临时文件模拟空白文档。转发器自身指定 `--wait` 时仍会等待所创建进程；首次启动可能等到窗口关闭，已有实例转交则取决于 Winc。
- 等待子进程已通过独立测试程序验证。**Winc 已有实例和无实例时是否都等到相应标签页关闭，仍需实际验收。** 转发器无法替目标程序实现标签页等待。
- IFEO 覆盖普通 `notepad.exe` 进程启动；文件关联和商店版记事本直接激活不保证经过此入口。真实 IFEO、System32 / SysWOW64 和不同调用方的覆盖尚未实测。
- 目标缺失或启动失败会显示一次错误，返回非零退出码。不通过重新运行记事本回退，以免递归。

成功不弹窗，不写日志。无等待模式返回 0 表示成功创建进程；等待模式传播子进程退出码。转发器自身错误码：2 参数/内存/命令行过长，3 目标不可用或递归，4 创建进程失败，5 等待失败。子进程也可能使用相同数字。

## 构建与验证

已验证的工具链是 MinGW-w64 GCC 15.2 和 PowerShell 7：

```powershell
.\build.ps1
.\build.ps1 -Test
```

需要 `gcc.exe` 在 PATH 中，旁边有 `windres.exe`；可通过 `-Compiler` 显式指定编译器。产物位于 `dist\tiny-forward.exe`。

本机工具链子进程遇到 DLL 查找问题，验证时将 cc1、collect2、as、ld、liblto_plugin 及其依赖 DLL 复制到项目内 `build\compiler`，用以下命令完成构建；未修改系统工具链。`-CompilerPrefix` 对应 GCC 的 `-B` 选项，普通工具链无需指定。

```powershell
.\build.ps1 -Test -CompilerPrefix .\build\compiler
```

也提供 CMake 工程，供安装 CMake 和 MSVC / MinGW 后使用；CMake/MSVC 路径尚未在本机验证：

```powershell
cmake -S . -B build\cmake -A x64
cmake --build build\cmake --config Release
```

自动验证包括参数边界及 5000 组生成测试、命令行长度溢出、实际子进程的 Unicode 与空参数转发、工作目录、IFEO 路径剥离、条件参数、等待和退出码，以及六种失败路径。错误对话框由测试自动关闭。

注册表测试仅使用随机的 `HKCU\SOFTWARE\TinyForwardTests\<guid>` 并在结束后清理，验证备份恢复、重复操作、外部冲突、部分操作状态、子键保留及多种数据类型。**构建和自动测试不会启用或修改系统记事本替换。** 目前未提供启动耗时基准，不承诺未经测量的速度。

## GitHub 自动打包

[Build and package](https://github.com/xyzdev-cell/tiny_laucher/actions/workflows/build.yml) 在推送 `main`、提交 PR 或手动运行时，自动构建 Windows x64 EXE、运行测试并上传下载包。在工作流运行页面的 **Artifacts** 中下载 `tiny-forward-windows-x64`，保留 30 天。

推送 `v` 开头的版本标签，会在构建测试成功后自动创建 [GitHub Release](https://github.com/xyzdev-cell/tiny_laucher/releases)，附带 ZIP 和 SHA256 校验文件。例如：

```powershell
git tag v0.1.0
git push origin v0.1.0
```

无需配置额外 Secret，发布使用 GitHub 自动提供的 `GITHUB_TOKEN`。普通构建只有仓库读取权限，标签发布任务有 Release 写入权限。

ZIP 内含 `dist\tiny-forward.exe`、`scripts\` 管理脚本及 README。完整解压后，在解压目录运行文档中的安装命令即可；脚本的默认 EXE 路径保持有效。

本地构建后也可以生成同样结构的包：

```powershell
.\package.ps1 -Version v0.1.0
```

输出为 `dist\tiny-forward-v0.1.0-windows-x64.zip` 和同名 `.zip.sha256`。标签决定发布包名称；EXE 帮助中的版本号目前仍由源码维护。
