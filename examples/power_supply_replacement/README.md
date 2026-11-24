# Power supply replacement / 电源更换

Replay one synthetic controller, one power supply bay and three snapshots taken before removal, with the bay empty, and after installation. A fourth case repeats the original snapshot with a failed FRU read. Run from a source checkout with Python 3, the project's native toolchain and its MoonBit dependencies already available.

在已经具备项目原生工具链和依赖的源码目录运行以下命令。它在临时目录构建原生 CLI，把连接和传输替换为进程内的合成响应，运行实际的参数分派、SDK 读取和文本输出。无需设备地址、口令或监听服务。

```sh
python3 examples/power_supply_replacement/replay.py
```

The source ZIP includes the replay and recorded results. The optional comparison
adapter and its build script are available in the Git checkout. Use that
checkout for the `--reference-profile` command below.

源码 ZIP 包含回放和预期结果。使用下方的 `--reference-profile` 选项时，请从含对照适配器和构建脚本的 Git 源码检出运行。

The replay prints `sdr elist all` and `fru print` for each case. It checks the SDK's outgoing requests and compares both commands' stdout, stderr and exit status with the recorded ipmitool 1.8.19 results. To repeat the comparison against the command handlers from an existing pinned reference build, pass its profile.

默认回放对照随例保存的参考输出。如果本地已有固定参考构建，可在同一次回放中用同一份合成数据运行参考实现。将下例中的路径换成已有的 profile 文件。[Reference build](../../docs/IPMITOOL_REFERENCE.md)

```sh
python3 examples/power_supply_replacement/replay.py --reference-profile path/to/profile.json
```

| Snapshot / 快照 | Entity Presence, sensor `31h` | Product Serial | Product Asset Tag | `fru print` exit |
|---|---|---|---|---:|
| Original / 原件 | Present | SN-010 | AT-ORIGINAL | 0 |
| Empty bay / 空槽 | Absent | — | — | 1 |
| Replacement / 更换件 | Present | SN-020 | AT-NEW | 0 |
| Original, FRU unreadable / 原件在位、库存读取失败 | Present | — | — | 1 |

**How to identify the part.** In all snapshots, SDR entity `10.1` identifies the bay. Both locator names, `PSU inventory` and `PSU slot alias`, refer to logical FRU `0Ah` (decimal 10) on this controller. Each name produces a FRU section. Count those sections as one part within the snapshot. The same local ID is reused after replacement. The changed serial number and asset tag identify the new part in this fixture.

**如何区分空槽和读取失败。** 两种情况下，`fru print` 都会为两个名称输出相同的 `Device not present` 诊断。同一快照中，`PSU 1 presence` 对空槽明确报告 `Absent`，读取失败的原件仍报告 `Present`。定位记录中的 `ns` 是元数据状态。两个定位名在同一控制器、同一快照中指向本地 FRU 10，只计一个部件。更换后这个 ID 会复用。跨快照核对时，使用实体、在位状态和实际读到的序列号及标签。

An inventory read failure leaves the serial and tag unknown. The empty bay is confirmed by its explicit `Absent` sensor event. Every `sdr elist all` exits 0. The two expected `fru print` exits of 1 are successful checks for the replay itself. Both clients use the same fixture bytes, with their own SDR and FRU read sizes and ordering.
