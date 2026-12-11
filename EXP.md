# OnePlus Ace (OP5911 / PGZ110 / MT6895) Android 17 适配经验总结

> 适用环境：Evolution X 12.4（Android 17 / `cp2a` / `lineage_op5911-cp2a-userdebug`），Stage 2 自编译 `vendor` / `odm` / `vendor_dlkm` / `odm_dlkm`，构建机 `10.55.153.140`（31Gi RAM + 55Gi Swap）。

---

## 1. 构建环境与编译加速

1. **`CCACHE_DIR` 不能是软链接**
   - `/home/kevin/.ccache -> /opt/kevin/ccache/` 会触发 `nsjail` bind-mount 报 `Invalid argument (exit 255)`。
   - 编译前必须显式设置真实路径：`export CCACHE_DIR=/opt/kevin/ccache`。
2. **内存与 Swap**
   - Android 17 的 `soong_build` 峰值常驻内存约 28.5GB，31Gi RAM + 23Gi Swap 会 OOM（`exit 137`）；扩充到 55Gi Swap 后配合 `export SOONG_INCREMENTAL_ANALYSIS=true` 可稳定完成。
3. **避免无谓的 15 分钟 Soong 全量重分析**
   - 在 `sepolicy/` 等目录**新增或删除文件**会改变 `*.te` glob，触发 Soong 重分析（约 15 分钟）。
   - **仅修改已有文件**（如在 `sepolicy/vendor/bringup.te`、`file_contexts` 中追加规则）不会改变 glob，Soong 在 ~0.9s 内直接跳过。
4. **Git LFS 依赖**
   - `vendor/gms` 若出现预编译 APK/JAR 校验失败，先检查是否存在未拉取的 LFS 指针文件（`git -C vendor/gms lfs pull`）。
5. **Evolution X `userdebug` 调试开关**
   - 上游 `build/soong/scripts/gen_build_prop.py` 默认把 `enable_target_debugging` 关掉了，导致 `userdebug` 编出来 `ro.debuggable=0`。Bring-up 期间需临时改为 `True`（正式版前还原）。
6. **`build.prop` 分区优先级与 `post_process_props` 重复属性限制**
   - `init`（`PropertyLoadBootDefaults`）按 `system → system_ext → vendor → odm → product` 顺序加载，**`product` 分区优先级最高**，会静默覆盖 `system_ext`/`vendor` 中的同名属性。
   - `post_process_props.py` 默认禁止同一分区对同一属性出现不同值的 `=` 重复赋值（除非开启 `BUILD_BROKEN_DUP_SYSPROP`）；若需要覆盖上游 `inherit-product`（如 `vendor/*/*.mk`）写入 `PRODUCT_PRODUCT_PROPERTIES` 的属性，应直接内联所需配置并修改对应键值，而不是在后面追加冲突项。

---

## 2. Stage 2 自编译 Vendor 核心坑点（Android 17 + 原厂 VNDK-31）

1. **必须剔除 `vendor/lib{,64}` 中多余的 177 个 AOSP-17 库**
   - 原厂 MT6895 vendor 二进制基于 Android 12（VNDK-31）。AOSP 17 构建时会自动往 `VENDOR/lib{,64}` 塞入 ~177 个 AOSP-17 共享库，遮蔽 `com.android.vndk.v31.apex`，导致 `keymint`、`keystore2`、`vold`、`apexd`、`zygote`、`hwcomposer` 连锁崩溃。
   - 解决：`ota/make-ota.sh` 步骤 `[3/8]`（以及任何单刷 `vendor.img` 的重打包流程）必须对照 `vendor/oneplus/op5911/proprietary/vendor/lib{,64}` 删掉所有多余 `.so` 后再打包 `vendor.img`。
2. **29 个原厂 VINTF manifest 与 `mmagent`/`mms` 服务**
   - `populate-blobs.sh` 需完整拷贝原厂 29 个 `vendor/etc/vintf/manifest/*.xml` 并在 `device.mk` 安装。
   - `mmagent@1.1-service.rc` 和 `mms@1.6-service.rc` 需注释掉 `oneshot` / `disabled`，否则相关 HAL 无法常驻。
3. **必须保留 32 位支持**
   - 原厂 `/vendor/bin` 下仍有 9 个关键 32 位 ELF（`ccci_fsd`、`gsm0710muxd`、`rcs_volte_stack`、`volte_rcs_ua`、`vpud`、`media.c2@1.2-mediatek`、`media.omx@1.0-service`、`cas@1.2-service-lazy`、`boringssl_self_test32`），不可切纯 64 位。
4. **`host_init_verifier` 与 `xmllint` 校验**
   - 16 个原厂 `.rc`（`occe_create.rc`、`subsys_daemon.rc`、`factory_init*.rc`、`meta_init.rc` 及 11 个 HIDL `.rc`）需在 `populate-blobs.sh` 中统一修补。
   - `vendor-oplus-hardware-cryptoeng.xml` 存在重复 `<permissions>` 根节点需合并；加密的 `odm/etc/orms/orms_core_config.xml` 改走 `Android.bp` 的 `prebuilt_etc` 绕过 `xmllint`。
5. **Recovery Sideload 挂载**
   - 改用 ext4 分区时 `device.mk` 必须同步设置 `FILESYSTEM_TYPE_system=ext4`，否则 recovery sideload 报 `kPostinstallMountError`。

---

## 3. OTA 打包与快速迭代技巧

1. **`ota/local.env` 默认值**
   - 必须显式配置 `OP5911_RELEASE=cp2a`（否则 `make-ota.sh` 默认 `bp1a` 导致 `lunch` 失败找不到 `add_img_to_target_files`）和 `OP5911_SPL=2026-11-01`（否则低于源包 SPL 触发 `ota_from_target_files` 拒绝降级）。
2. **差分包（Incremental OTA）**
   - 保留每次 `make-ota.sh` 产出的 `target_files-<tag>.zip`，下次用 `--incremental-from` 打差分包仅 ~2.4 MB，可直接在手机「系统更新 → 本地更新」完成升级。
   - **严禁**对准备接收差分包的机器执行 `remount,rw` 修改 `/vendor` 等只读分区的文件或 SELinux xattr，否则会破坏块哈希导致 `update_engine` 校验失败。
3. **快速调试 SELinux：直接 `fastbootd` 刷镜像**
   - 比打全量/差分 OTA 快得多：
     - 改了 `sepolicy/vendor/file_contexts` → 编 `vendorimage`，**务必先剔除 177 个多余 AOSP-17 库并 `build_image` 重打包**，再 `fastboot flash vendor_<slot>`。
     - 改了 `.te` / `genfs_contexts` 策略规则 → 必须同步编并刷 `odmimage`（`fastboot flash odm_<slot>`），因为有 `odm` 分区的设备上 **`precompiled_sepolicy` 存放在 `/odm/etc/selinux/precompiled_sepolicy`**，只刷 `vendor` 不会更新内核加载的预编译策略！
4. **开机即用 Root ADB 与 `ext4` + `remount rw` 快速迭代**
   - **Bring-up 调试配置**：在 `lineage_op5911.mk` 开启 `WITH_ADB_INSECURE := true`，配好 `persist.sys.usb.config=adb`、`service.adb.root=1`、`ro.adb.secure=0`（含 debug recovery），预置 `configs/adb_keys`，并确保 `ro.debuggable=1`（见第 1 节）。这样即使卡开机动画、黑屏或还没解开锁屏，也能第一时间用 root `adb shell` 抓 `dmesg`/`logcat`、排障或热恢复。
   - **`ext4` + `remount rw` 秒级验证**：调试阶段将 `system`/`system_ext`/`product`/`vendor`/`odm` 设为 `ext4`（`BOARD_EXT4_SHARE_DUP_BLOCKS := false` + 32MB 预留空间），可配合 `adb root && adb remount`（或 `mount -o remount,rw /vendor`）直接 `adb push` 替换单个 `.so` / `.xml` / `.rc` / `build.prop` 快速验证改动，省去十几分钟编镜像。
   - **迭代优先级建议**：
     1. **免改分区热测**（最快、不破坏差分 OTA 哈希）：`setprop` + `stop/start` 软重启 UI、`chcon /dev/*`、`/system/bin/secilc` + `dd bs=2M of=/sys/fs/selinux/load`；
     2. **只读文件改动**：`remount rw` 直接替换测试（注意：动过只读分区的槽位不能再直接刷基于原镜像的差分 OTA，测完需刷回干净镜像或打全量包；**且刚刷完 Virtual A/B 差分 OTA 后、在 `snapshotctl dump` 变为 `Update state: none` 前严禁对动态分区执行 `remount,rw`**，否则会撑爆极小的 `*-cow` 导致 `Snapshot Overflow` 无法合并——若不慎触发，可进 `fastbootd` 切回完好基线槽执行 `fastboot snapshot-update cancel` 清理）；
     3. **大改动/最终验证**：`fastbootd` 单刷分区镜像 → 全部稳定后再打全量/差分 OTA。

---

## 4. 触控不跟手与 120Hz 毛玻璃模糊首滑卡顿排查

### 4.1 SurfaceFlinger 120Hz 管线延迟（滑动整体发涩）
- **现象**：屏幕正常跑在 120Hz、CPU 空闲、无 AVC 风暴，但滑动明显拖泥带水。
- **根因**：原厂 ColorOS `vendor.prop` 把 `debug.sf.{late,early,earlyGl}.{sf,app}.duration` 写死为 `27600000` + `20000000`（合计 **47.6ms**，120Hz 下近 6 帧延迟），并依赖 ColorOS 魔改 SurfaceFlinger 读取私有属性 `vendor.debug.sf.dynamic_duration.*.120` 动态降延迟。AOSP SurfaceFlinger 不认私有属性，直接死用 47.6ms。
- **修复**：在 `device/oneplus/op5911/vendor.prop` 中改为 120Hz 低延迟值：
  ```ini
  debug.sf.late.sf.duration=6500000
  debug.sf.late.app.duration=11600000
  debug.sf.early.sf.duration=10500000
  debug.sf.early.app.duration=11600000
  debug.sf.earlyGl.sf.duration=10500000
  debug.sf.earlyGl.app.duration=11600000
  ```
  总管线延迟从 `47.6ms` 降至 `18.1ms`，且可通过 `adb shell setprop` + `stop/start` 在线热验证后再提交。
  > 对比实测：改为 ColorOS 120Hz 标定值 `12.3ms + 11.6ms = 23.9ms` 时触控跟手度明显不如 `6.5ms / 10.5ms`，最终保留 `6.5ms / 10.5ms + 11.6ms`。

### 4.2 实时窗口模糊「第一次滑卡、再滑一下丝滑」（GPU 冷爬频）
- **现象**：无模糊界面很顺，首次滑入带实时毛玻璃模糊（`KawaseDualFilterV2`）的通知栏/抽屉/多任务时明显卡一下，紧接着再滑就丝滑；`dumpsys SurfaceFlinger` 显示掉帧几乎全在 GPU 侧（`GPU missed frame count` 暴涨）。
- **根因**：无模糊时走纯 HWC 合成，GPU 会降到最低频或掉电（如 219 MHz）；首次滑入模糊瞬间切 GPU 合成，撞上 GPU 从最低 OPP 冷爬频延迟 + `SurfaceFlinger` 缺乏 ADPF 提频且 `ro.surface_flinger.uclamp.min` 偏低（150）。
- **验证与修复**：
  - 快速实锤法：通过平台 GPU 锁频节点（如 MTK `gpufreqv2/fix_target_opp_index`）临时锁定中高频（~600 MHz）做 10 秒首滑对照，若首滑立刻变顺即可确认是 GPU 爬频慢；
  - 设备树治本：在 PowerHAL 触摸场景（如 `powerscntbl.xml` 的 `MTKPOWER_HINT_APP_TOUCH`）补短时中档 GPU 最低频保底 + GED 爬频参数，并将 `ro.surface_flinger.uclamp.min` 适当提高（如 `150 → 384`）。

---

## 5. 一加原厂相机（OplusCamera）与仓库合并

1. **启动崩溃（`NoClassDefFoundError: com.oplus.util.OplusTypeCastingHelper`）**
   - Android 17 上需在 `device/oneplus/op5911/oplus-fwk` 补齐 `OplusTypeCastingHelper.java` stub。
2. **6400W 模式卡死（`unsupported size 9248x6936 for format 0x23`）**
   - 原厂 MTK/OPLUS 相机 HAL（`libcustomer_cameradata.so` / `ACameraDeviceSession::OplusCheckStream`）读取系统属性 `oplus.camera.packname` 识别一加相机；Evolution X 17 的 `frameworks/av` 未写入该属性，导致 6400W 流配置被拒（`-22 EINVAL`）。
   - 修复：在 `frameworks/av/services/camera/libcameraservice/api2/CameraDeviceClient.cpp` 构造函数中增加 `android::base::SetProperty("oplus.camera.packname", getPackageName());`，并导出为 `device/oneplus/op5911/patches/frameworks_av/0001-*.patch`。
3. **合并 `vendor/oplus/camera` 到 `device` + `vendor`**
   - 权限 XML、白名单、私有 SELinux 迁入 `device/oneplus/op5911`，`README.md` 注明原作者致谢。
   - 仅迁入 `camera-vendor.mk` / `Android.bp` 实际引用的 APK 分片、JAR 和 33 个 `system_ext/lib64/*.so` 到 `vendor/oneplus/op5911/camera/`，彻底剔除 7 个失效 Git LFS 指针及 OP12 残留。
   - `vendor/oneplus/op5911/.gitignore` 需将 `proprietary/` 锚定为 `/proprietary/`，否则会误忽略 `camera/proprietary/`；同时忽略 `vendorsetup.sh` 拼装出的两个完整 APK。

---

## 6. 通信、音频、蓝牙与 NFC

1. **IMS 崩溃与紧急呼叫兼容（Android 17 框架 API 变更）**
   - `NoClassDefFoundError: Telemetry/TelephonyMetrics`：Android 17 移除了 `com.android.internal.telephony.metrics.TelephonyMetrics`，导致旧版 TrebleDroid `ims-mtk-u`（`MtkIms.apk`）开机即崩溃；切换为 `vendor/mediatek/ims`（BP4A 预编译版 `ImsService`）后缺失类为 0。
   - **无卡拨打 112/紧急电话时 `com.mediatek.ims` 闪退**：预置 `ImsLocationHandler` 会调用 `android.os.PackageTagsList.includes(String)`，而 Android 17 已将其重命名为 `containsPackage(String)`。在 `frameworks/base/core/java/android/os/PackageTagsList.java` 中补回 `@hide includes(String)` 桥接方法（转发至 `containsPackage(String)`）并导出为 `patches/frameworks_base/` 即可无副作用修复。
2. **通话录音说明**
   - 通话录音走 Audio Policy / Audio HAL，与 IMS 无关；当前 `vendor-patch/files/etc/audio_policy_configuration.xml` 移除了 `"Voice Call In"`（`AUDIO_DEVICE_IN_TELEPHONY_RX`），后续如需要通话录音需单独调整 `voice_rx` / `TELEPHONY_RX` 音频路由。
3. **蓝牙能配对但连不上音频/耳机（`bluetooth.profile.*` 属性缺失）**
   - Android 13+ 起 AOSP 蓝牙 Profile 开关从 XML overlay 迁移到了 `bluetooth.profile.*.enabled` 系统属性。若设备树未配置这组属性，`dumpsys bluetooth_manager` 里只会启动 `GattService` / `HearingAidService`，`A2dpService`、`HeadsetService`、`Avrcp`、`Hid` 等全部缺失（表现为能配对、但设置里看不到音频/通话开关且连接立刻断开）。
   - **快速验证与修复**：开机状态下可直接 `adb shell setprop bluetooth.profile.a2dp.source.enabled true` 等属性 + `cmd bluetooth_manager disable && cmd bluetooth_manager enable` 热验证；确认后将完整的 `bluetooth.profile.{a2dp.source,asha.central,avrcp.target,gatt,hfp.ag,hid.device,hid.host,map.server,opp,pan.nap,pan.panu,pbap.server,sap.server}.enabled=true` 写入设备树 `system.prop`。
4. **蓝牙耳机已连接但无声 / 回退扬声器（MTK A2DP Offload 与 `audio.bluetooth.default.so` session 隔离）**
   - **现象与双层根因**：
     1. **Offload 路由不匹配**：原厂 `/vendor/etc/audio_policy_configuration.xml` 把 `BT A2DP Out`（SBC/AAC）挂在 `primary` MTK DSP 上走硬件 Offload（日志狂刷 `AudioDspStreamManager: btOutWriteAction mA2dpStatus[0] resume`），而 AOSP 蓝牙栈只调标准 `android.hardware.bluetooth.audio@2.1`、不调 MTK 私有 `@2.2`。仅设 `persist.bluetooth.a2dp_offload.disabled=true` 还不够，必须同步把 `audio_policy_configuration.xml` 里的 `BT A2DP` 从 `primary` 移除并改 `<xi:include href="bluetooth_audio_policy_configuration.xml"/>`。
     2. **Session 单例隔离**：切到软件通路后，若日志报 `BTAudioHalDeviceProxy: session_type=A2DP_SOFTWARE_ENCODING_DATAPATH is not ready`（尽管 `BTAudioProviderSession` 已 `OnSessionStarted`），说明原厂预编译的 `/vendor/lib64/hw/audio.bluetooth.default.so` 链接了 `libbluetooth_audio_session_mediatek.so`，而 AOSP 蓝牙栈把 session 注册在标准 `libbluetooth_audio_session.so`，两边单例隔离。
   - **修复与 VNDK 31 ABI 避坑**：
     - 用 AOSP `packages/modules/Bluetooth/system/audio_bluetooth_hw/` 的纯 HIDL 2.1 源码编译替换 `audio.bluetooth.default.so`（只链接标准 `libbluetooth_audio_session.so`）；
     - **关键坑点**：在 VNDK 31（Android 12/13）vendor 上用新版 Android 源码编译 `.so` 时，**切勿用 `stl: "libc++_static"`**（与 VNDK 31 动态 `libbase.so` 混用 `std::ostream` 会因虚表偏移不同触发 `SIGSEGV` 导致 `audioserver` 反复重启卡死）；应保持动态链接 `libc++.so`，并在库内补齐 VNDK 31 `libc++.so` 缺失的 2 个符号（`std::__1::__libcpp_verbose_abort`、`std::__1::__hash_memory`），实测 0 缺失符号、零崩溃、零额外依赖。
5. **NFC 贴卡无反应排查（区分硬件故障与无接收 App）**
   - 贴卡后屏幕没弹窗不一定是 NFC 故障：先看 `dumpsys nfc`（`mState=on`、`pollTech` 非 0），再抓 `logcat` 里的 `libnfc_nci` / `NfcService`。
   - 若日志已出现 `reSelect: select completed; sConnectOk=1`、`NFA_NDEF_DETECT_EVT: status = 0x3` 与 `NfcService: dispatchTagEndpoint: Tag dispatch failed`，说明 **NFC 射频芯片和选卡完全正常**，只是卡片为非 NDEF 格式（如门禁卡/IC卡）且系统未安装监听 `ACTION_TAG_DISCOVERED` 的第三方 App（如 NFC Tools、微信、支付宝）。

---

## 7. SELinux Enforcing 适配踩坑记录（Stage 2）

### SELinux Permissive 快速适配开机法（先开机、再修规则）
跨大版本（Android 15 → 17）或切 Stage 2 自编译 vendor 时，**不要一开始就死磕 Enforcing 盲猜开机黑屏**，按三步走效率最高：
1. **先 Permissive 点亮进桌面**：打包时加 `OP5911_PERMISSIVE=1`（向 `vendor_boot` 写入 `androidboot.selinux=permissive`），先确保能稳定开机拿到 root ADB，把 VNDK、VINTF、HAL、相机、通话、IMS 等非 SELinux 问题全部排干净。
2. **Permissive 下收割首轮大头**：正常开机跑一遍基础功能后，汇总 `dmesg` / `logcat` 的 `avc: denied`（以及对照原厂 `vendor_file_contexts` 补齐 `gpu_device`、`tee_device`、`same_process_hal_file`、`proc_ged`），把 95% 的规则一次性落库并刷 `vendor` + `odm`。
3. **在线 `setenforce 1` + `secilc` 1 秒热加载收尾**：仍保留 Permissive 启动兜底（不怕变砖扣 `retry count`），开机后手动 `adb shell setenforce 1` 逐项压测亮屏、PIN 解锁、桌面、指纹、人脸、相机、音频、通话；遇阻立刻 `setenforce 0` 抓 `permissive=0`（必要时加 `secilc -D` 查 `dontaudit`），用 `secilc` + `dd bs=2M of=/sys/fs/selinux/load` 1 秒热加载验证，全部零拒绝后再用 `build-recovery.sh` 去掉 `permissive` 正式切换默认 **Enforcing**。

Stage 2 自编译 vendor 相比原厂 vendor 缺少大量设备节点标签、SP-HAL 标签和 HAL 域转换规则，切换 `setenforce 1` 时按以下顺序暴露并逐一击破：

| 现象 | 根因（AVC 拒绝） | 修复方式 |
|---|---|---|
| `setenforce 1` 立刻花屏 | `/dev/mali0`、`/dev/dri/card0` 为默认 `device`，`priv_app` 被拒 | `sepolicy/vendor/file_contexts` 标为 `gpu_device`（并补齐 MTK `dma_heap` 标签） |
| 桌面反复崩溃 `gralloc-mapper is missing` | `/vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-mediatek.so` 及 EGL/GPU/APS 库为 `vendor_file`，App 无法 `dlopen` | 从原厂 `vendor_file_contexts` 导入去重后的 398 条 `same_process_hal_file` 标签 |
| `setenforce 1` 后屏幕点不亮 + 3500+ 条 `/proc/ged` 刷屏 | `/proc/ged` 未标 `proc_ged` 且缺 `allowxperm`（`0x6700-0x6710`, `0x6764-0x676b`, `0x67c8`），同时未刷 `odm_b` 导致旧 `precompiled_sepolicy` 仍在生效 | `file.te` + `genfs_contexts` 标 `proc_ged`，`bringup.te` 加 `allowxperm`，并同步刷 `odm_b` |
| 解锁提示 PIN 错误 | `/dev/mobicore-user` 为默认 `device`，`hal_gatekeeper_default` 无法访问 TEE | `file_contexts` 将 `/dev/mobicore.*` 及 TEE 节点标为 `tee_device`（NFC 标 `nfc_device`） |
| 输完 PIN 卡死 + 桌面报 `Failed to load matching allocator for mapper version 4` | `graphics.allocator@4.0` 与 `keymint` 均运行在 `init` 域下：`appdomain` 被拒 `binder call` 到 `init`，`init` 被拒 `ioctl` `/dev/mobicore-user`（`tee_device`） | `bringup.te` 放行 `appdomain`/`cameraserver` 与 `init` 的 `binder { call transfer }`、放行 `init` 访问 `tee_device`、放行 `hal_gatekeeper_default` 搜索 `mnt_vendor_file` |
| 热加载后点不亮屏 | `hal_graphics_composer_default` 写 `/sys/.../leds/lcd-backlight/brightness`（`sysfs`）被拒 | `bringup.te` 放行 `hal_graphics_composer_default` 读写 `sysfs`/`sysfs_leds` 及 `init` 读写 `dmabuf_system_secure_heap_device` |
| 仍有 PIN 失败 | `/mnt/vendor/persist/mcRegistry` 保留原厂 `persist_data_file` 磁盘标签未映射（显示为 `unlabeled`），`hal_gatekeeper_default` 被拒 `search` | `bringup.te` 放行 `hal_gatekeeper_default` 和 `init` 访问 `unlabeled` 目录/文件 |
| `Enforcing` 下相机无法预览 | `camerahalserver`（运行在 `init` 域）对 `/dev/video*`（`video_device`）做 V4L2 `ioctl` 被拒；另 `eara_io` 写 `vendor_data_file:fifo_file` 被拒 | `bringup.te` 放行 `init` 访问 `{ camera_device graphics_device nfc_device sensors_device video_device }:chr_file` 及 `vendor_data_file:fifo_file` |
| 音频 HAL 隐藏拒绝（`secilc -D` 抓出） | `init` 对 `/dev/snd/pcmC0D*`（`audio_device`）缺少 `map` 权限 | `bringup.te` 补全 `allow init audio_device:chr_file { getattr ioctl map open read write };` |
| 默认 `Enforcing` 冷启动卡开机 logo（第 1 层：`init` 硬性域转换拦截） | `system/core/init/service.cpp:105-115` 在 `security_getenforce() != 0` 时，**硬性拒绝启动任何没有从 `u:r:init:s0` 切出域转换的 `vendor_file` 服务**（哪怕把 `init` 设 `typepermissive` 也没用），导致 `keymint-trustonic`、`mcDriverDaemon`、`allocator@4.0` 根本没启动，`vold` 死等 `keystore2` | 新建 `sepolicy/vendor/op5911_vendor_hal.te`，定义兜底域 `op5911_vendor_hal`（`permissive`）并加 `type_transition init vendor_file:process op5911_vendor_hal;` 及 `domain` 双向 binder/`fd` 与 `service_manager`/`hwservice_manager` 规则 |
| 默认 `Enforcing` 冷启动卡开机 logo（第 2 层：早期挂载与服务注册） | `init` 缺 `servicemanager`/`hwservicemanager` `binder transfer`、`mnt_vendor_file:dir mounton`、模块加载权限；`fsck`/`vold` 缺 `block_device`；`vendor_init`/`system_server` 缺属性读写；`hal_wifi_default` 缺 `/dev/wmtWifi`（`device:chr_file`）；`netutils_wrapper` 缺 `op5911_vendor_hal` 管道/socket | 全部补入 `sepolicy/vendor/bringup.te`，去掉临时 `perm_boot` 后实现 17 秒纯冷启动直进 `Enforcing` 桌面 |
| 设置 → 指纹修改时输入 PIN 验证失败 | `TlcTeeGatekeeper::saveFile` 需向 `/mnt/vendor/persist/mcRegistry/failure_records.dat`（原厂 xattr `persist_data_file`，新策略中映射为 `unlabeled`）写入，而此前只给了 `hal_gatekeeper_default` 对 `unlabeled` 的只读权限（且未打印显式 AVC） | `sepolicy/vendor/bringup.te` 给 `hal_gatekeeper_default` 补齐 `unlabeled:dir` 与 `unlabeled:file` 的读写创建权限 |
| `system_suspend` 读取 `sysfs:file`（`name`/`active_count` 等）被拒 | `system_suspend` 是平台 **private** type（定义在 `system/sepolicy/private/system_suspend.te`，不在 `plat_pub_versioned.cil`），写进 `sepolicy/vendor/` 会导致编译报未知类型 | 必须放到 `sepolicy/private/bringup.te` 中添加 `allow system_suspend sysfs:file { getattr open read };` |
| 录像失败 `MediaRecorder: stop failed: -1007`（音频 `framesRead=0`） | `hal_audio_default` 对 `/dev/snd/pcm*`（`audio_device:chr_file`）缺 `map` 权限，且缺 `boot_status_prop:file` 读与 `default_android_service` find | `sepolicy/vendor/bringup.te` 为 `hal_audio_default` 补齐 `audio_device:chr_file map`、`boot_status_prop:file` 只读与 `default_android_service` find |
| 夜景模式闪退（NPU + ISP 算法） | Android 17 下预置相机跑在独立域 `platform_app_36`，访问 `/dev/apusys`（`apusys_device`）与 `mtk_hal_bgs_hwservice`（`IISPModule`）及 `mtk_hal_camera` 双向 binder 被拒 | `sepolicy/vendor/bringup.te` 对 `appdomain` 放行 `apusys_device`、`mtk_hal_bgs_hwservice` find 与 `mtk_hal_camera` 双向 binder/fd |

### 高效 SELinux 调试法（1 秒热编热加载，免编译免重启）
1. **手机端直接用 `/system/bin/secilc` + `/sys/fs/selinux/load` 热加载策略**：
   - 将新增规则写成 CIL 放到 `/data/local/tmp/extra.cil`，用 `/system/bin/secilc -m -M true -G -N -c 30 ... -o /data/local/tmp/sepolicy.hot -f /dev/null` 编译（约 1 秒）。
   - **关键坑点**：
     - `/sys/fs/selinux/load` 要求**单次 `write()` 系统调用**写入完整策略文件，用 `cat > /sys/fs/selinux/load` 会因分块写报 `xwrite: Invalid argument`，必须用 **`dd if=/data/local/tmp/sepolicy.hot of=/sys/fs/selinux/load bs=2M`**（0.03 秒生效，无需重启、不破坏 `/vendor`/`/odm` 分区哈希）。
     - 若当前处于 `Enforcing`，灌入前先 `setenforce 0`，`dd` 完立刻 `setenforce 1`。
     - 若在构建机只编了 `m odmimage`，`out/target/product/op5911/vendor/etc/selinux/vendor_sepolicy.cil` **不会被同步更新**，拉取最新 CIL 必须从 `out/soong/.intermediates/system/sepolicy/vendor_sepolicy.cil/android_common/op5911/vendor_sepolicy.cil` 取。
2. **用 `secilc -D`（`--disable-dontaudit`）排查隐藏拒绝**：
   - **运行期隐藏拒绝**：功能在 `Enforcing` 下异常或怀疑有静默调频/权限失败、但正常日志看不到 `permissive=0` 时，给 `secilc` 加上 `-D` 去掉所有 `dontaudit` 后热加载复现，抓完立刻切回正常策略，可 100% 暴露隐藏拒绝。
   - **冷启动全量收割（`Permissive` + `secilc -D`）**：保持 `vendor_boot-recovery-debug.img`（`Permissive` 模式不卡死），用 `secilc -D` 编出无 `dontaudit` 的 `precompiled_sepolicy` 临时覆盖 `/odm/etc/selinux/precompiled_sepolicy` 后重启开机，即可在正常进桌面的同时把**冷启动期间 100% 的拒绝（含全部 `dontaudit`）**一网打尽；提取日志时重点过滤关键系统/HAL 域（`init`、`vendor_init`、`vold`、`keystore`、`servicemanager`、`hal_*`、`surfaceflinger`、`cameraserver`、`audioserver`、`radio`），跳过 AOSP 无害噪音。
   - **冷启动策略秒级验证 + `typepermissive` 域隔离法**：在构建机上 `m selinux_policy` 和 `m odmimage` 同样要花 ~12 分钟加载 ninja 图；快速迭代冷启动策略时，可直接手机上 `secilc` 1 秒编出新策略 + `mount -o remount,rw /odm` 覆盖 `/odm/etc/selinux/precompiled_sepolicy` + `dd if=vendor_boot-enforcing.img of=/dev/block/by-name/vendor_boot_b bs=1M` 后重启测试（全程 10 秒，免进 fastboot）。遇到卡 logo 时，可在 CIL 里用 `(typepermissive <具体域>)` 临时放宽候选启动域（注意必须写具体 type 名如 `init`，不能写 versioned attribute 如 `init_202604`），开机后直接读干净的 `dmesg` 精准定位。
3. **日志抓取与批量规则生成（避免逐条手写）**：
   - 同时检查 `dmesg | grep permissive=0` 和 `logcat -d | grep permissive=0`（部分早期/内核层拒绝只在 `dmesg` 出现）。
   - 临时验证 `/dev/*` 节点标签（`tmpfs`）可直接 `adb shell chcon` 热测。
   - **`audit2allow` 批量汇总**：在 `Permissive`（或 `secilc -D`）下跑完一轮开机与核心功能后，导出日志用 AOSP 自带 `audit2allow -p precompiled_sepolicy -i avc.log` 一键去重合并成 `.te` 规则，再人工剔除不合规或触碰 `neverallow` 的条目即可。
   - **优先复用现成策略基准**：从原厂 `/vendor/etc/selinux/vendor_file_contexts` 批量核对 `/dev/*`、`/dev/block/.../by-name/*` 与 `same_process_hal_file` 标签；平台通用规则（如 MTK 的 `device/mediatek/sepolicy_vndr`）尽量直接参考或引入社区维护的平台策略库，设备树只保留机型特有规则。
4. **Treble 合规与通配符避坑（`treble_sepolicy_tests`）**：
   - **不要把通用 `vendor_file` 当作自定义域的 `entrypoint`**：`/cache/overlay/vendor/upper` 等路径也带 `vendor_file` 标签，会直接导致 `treble_sepolicy_tests` 报错；自定义兜底域应定义专用 `*_exec`（`exec_type, vendor_file_type, file_type`）并用 `init_daemon_domain()`。
   - **标注 `/odm/bin` 切勿写 `/odm/bin(/.*)?`**：`/odm/bin/` 子目录下可能混放数据库或配置文件（如 `/odm/bin/crossbuild/.../*.db`），递归标成 `*_exec` 会导致其他 HAL 访问数据文件被拒；应精确写为 `/odm/bin/[^/]+` 与 `/odm/bin/hw/[^/]+`。
   - **校验平台物理块路径**：社区策略库（如 `sepolicy_vndr`）里的 `by-name` 物理路径正则可能与具体 SoC 不同（如 `mtk-ufs.0` vs `soc/112b0000.ufshci`），需核对 `/dev/block/platform/.../by-name/*` 补齐 `vbmeta*`/`dtbo`/固件分区标签，否则 `Enforcing` 下 `update_engine` 仍会报 `kInstallDeviceOpenError (7)`。
   - **Android 17 的 `platform_app_36` 与 `platform_app` 是独立域**：部分预置平台 App 在 Android 17 下跑在 `platform_app_36`（如一加相机），只给 `platform_app` 写 `allow` 规则不会生效，需用 `appdomain`（或明确包含 `platform_app_36`）。
   - **改完 `.te` 先用 `checkpolicy` 0.5 秒干跑**：构建机加载一次 Ninja 图需要 10+ 分钟；改完策略后可直接用 `out/host/linux-x86/bin/checkpolicy -C -M -L -c 30` 对 `vendor_sepolicy.conf` 秒级验证语法与重复类型定义，避免等十几分钟才发现拼写错。
   - **5 秒免编译替换 `odm.img` 中的 `precompiled_sepolicy`**：当需要固化策略进镜像但不想等完整/差分 OTA 打包时，可直接对 raw ext4 `odm.img` 用 `debugfs -w -f <脚本>` 执行 `rm` → `write` → `set_inode_field mode/uid/gid` → `ea_set security.selinux u:object_r:vendor_file:s0\0` 并跑 `e2fsck -fy` 即可直接 `fastboot flash odm_<slot>`（注意：`debugfs` 多条命令必须用 `-f` 脚本文件，连写多个 `-R` 只会执行最后一条）。

---

## 8. A/B 槽位 `retry count` 与刷机防变砖注意事项

1. **刷实验镜像前务必确认 `slot-retry-count` 和 `slot-successful`**
   - 每次通过 `fastbootd` 刷入实验性镜像（尤其是首次切换默认 `Enforcing` 或修改 `vendor`/`odm`/`vendor_boot`）前，先检查双槽状态：
     ```bash
     fastboot getvar current-slot
     fastboot getvar slot-successful:a
     fastboot getvar slot-successful:b
     fastboot getvar slot-retry-count:a
     fastboot getvar slot-retry-count:b
     ```
   - 当槽位处于未成功状态（`slot-successful: no`）时，每次未完整开机到 `sys.boot_completed=1`（由 `update_verifier` / `bootctl` 标为 successful）就重启，bootloader 会扣减 1 次 `slot-retry-count`（通常初始 3~7 次）。
   - **风险**：如果连续多次启动失败把当前槽位 `retry count` 耗尽，bootloader 会强制切到另一槽位；如果另一槽位恰好也是空的（例如为了单槽塞下动态分区而清掉了非活动槽），双槽都可能被标为 `unbootable`。
2. **保护与恢复措施**
   - 每次开机失败、进不去桌面时，**不要盲目反复强行重启耗光 `retry count`**；应尽早进 bootloader 或 recovery 查看 `console-ramoops-0` 定位原因。
   - **高危教训（血的教训）**：在经过多轮冷启动/卡 logo 排障后，**切勿直接 `adb reboot recovery` 去 sideload**！如果期间 `update_verifier` / `hal_bootctl_default` 未成功将当前槽标为 `slot-successful: yes`，多次重启会把 `slot-retry-count` 悄悄扣到 0，最后一次 `adb reboot recovery` 就会直接触发双槽不可启动变砖（黑屏进 BROM）。
   - **强制检查流程**：多轮重启调试后、或任何准备重启进 recovery/sideload 之前，务必先 **`adb reboot bootloader`** 检查 `fastboot getvar slot-successful:<a|b>` 与 `slot-retry-count:<a|b>`；若 `successful: no` 或 `retry-count <= 2`，立刻先执行 **`fastboot set_active <a|b>`** 重置重试计数，再进入下一步操作。
   - **启动成功后也要确保 `markBootSuccessful` 真正执行成功**：
     - 即使系统已经完整开机进桌面（`sys.boot_completed=1`），也不代表当前槽已经被标成 `slot-successful: yes`！如果 `update_verifier` 或 `hal_bootctl_default`（如联发科 UFS 平台缺少 `block_device` `ioctl`、`self:capability sys_rawio`、`sysfs` 读或 `ufs_bsg` 权限）在 Enforcing 下静默失败，桌面照样能正常使用，但 `slot-retry-count` 会在后续每次重启时悄悄扣减直到归零变砖。
     - 首次刷完 Enforcing 包正常进桌面后，务必同时核对：① 开机状态下直接用 `/system/bin/bootctl` 查双槽状态（`bootctl get-current-slot`、`bootctl get-active-boot-slot`、`bootctl is-slot-bootable <0|1>`、`bootctl is-slot-marked-successful <0|1>` 确认为 **`1`**）；② `logcat` / `dmesg` 中 `update_verifier` 与 `hal_bootctl_default` 无拒绝（必要时进 bootloader 复核 `fastboot getvar slot-successful:<当前槽>` 为 **`yes`**）。
   - **绝对禁令（Rule 1）**：永远用 `adb reboot recovery` 或组合键进入 Recovery，切勿在 bootloader 下执行 `fastboot reboot recovery`。
