> 📚 [MeoArch 主文档 / Master Doc](https://github.com/QwQdoge/MeoArch-os-workspace/blob/main/docs/MEOARCH_MASTER.md)：全部仓库地图、操作手册、Cloudflare 清单、全部文档链接。<!-- meoarch-master -->

# MeoArch 发布、频道、Installer 与 UI 总交接

这是本项目唯一的跨仓库实施交接与 Arch 执行 Runbook。它合并了原来的
`MEOARCH_IMPLEMENTATION_HANDOFF.md`、`ARCH_RELEASE_CHECKLIST.md` 和
`RELEASES.md`。复制到 Arch 工作站时只需要复制本文件。

更新时间：2026-09-12。

## 1. 不可改变的架构边界

```text
pacman repository configuration = 唯一频道真相
Installer = 初始频道和软件选择
OmniStore = 唯一官方 GUI 特权包管理入口
MeoSettings = 只读状态与跳转
meo-repo = 发布控制面
R2 = 包和 repo DB 分发
```

- Stable 只启用 `[meo]`。
- Beta 必须按 `[meo-beta]`、`[meo]` 排序；Beta 是稀疏 overlay，Stable 是完整 fallback。
- Dev（可选测试通道，默认不启用）按 `[meo-dev]`、`[meo-beta]`、`[meo]` 排序；支持两种方式：
  - **本地零等待构建（推荐测试）**：在测试机/VM 直接执行 `tools/meo-dev-local.sh <component>`，实时拉取上游 `main` 本地 `makepkg` 编译并写入本地 `[meo-dev-local]` pacman 仓库，无需等待云端 CI 即可直接 `pacman` 更新。
  - **云端签名 `[meo-dev]`**：由 `dev-publish.yml` 直接拉取上游 `main` 构建并独立发布到 R2 `meo-dev/os/x86_64/`，不干扰 Stable/Beta 契约。
- 频道由 `pacman-conf --repo-list` 的真实解析结果确定，不写客户端 preference。
- Beta → Stable 只能降级 `meo-release` catalog 中的官方 Meo 包，禁止 `pacman -Suu`。
- Settings 不运行 sudo、pacman 写事务或修改 pacman 配置。
- Build job 不接触 GPG 私钥、R2 写凭据或 Cloudflare purge token。

## 2. 当前真实实现

### meo-repo

已建立统一目录：`packages/`、`manifests/`、`scripts/`、`ci/`、`docs/`、`tests/`。
当前控制包和核心包配方包括：

```text
meoui-qml
meo-icons
meo-desktop
meo-account
meo-settings
omnistore-bin
meo-core-meta
meo-apps-meta
meo-recommended-meta
meo-keyring
meo-mirrorlist
meo-channel-stable
meo-channel-beta
meo-channel-dev
meo-release
```

已有实现：

- Stable manifest 固定 tag、40 位 commit、expected package version、source SHA-256 和 compatibility generation。
- `meo-account` 是正式核心包；Settings 强依赖它，OmniStore 安装自己的客户端 manifest 并可选接入系统账号。
- `meo-release` 同时安装 package catalog 与 application catalog；三类 meta 包分别覆盖核心桌面、Meo 应用和推荐全集。
- Stable 完整 train 构建所有核心包；紧急单包修复使用原子 Stable candidate，先验证现有签名 DB，再只合并一个新对象，禁止重建或覆盖未变化的 immutable 包。
- Beta workflow 只接受一个明确 candidate，保留稀疏 overlay；高优先级 Beta 必须先发布 runtime replacement，不能假设 Stable fallback 会胜出。
- 稀疏 candidate manifest 必须记录固定的 `sourceDateEpoch`；release build 以它设置 `SOURCE_DATE_EPOCH`，因此 runner 的时钟不影响最终包字节。
- 构建、签名/发布分 job；受保护 job 会重新校验 artifact hash 及包内 `.PKGINFO` 的 name/version/arch。
- 签名前逐个检查最终包的 numeric UID/GID 必须为 `0:0`，并在 isolated root 从上一公开状态执行一次完整 candidate `pacman -Syu`、tmpfiles 和 installed smoke。
- 包和签名先上传并远程确认，再更新、签名和上传 DB/files DB。
- Stable 与 Beta publication 共用全局不取消 concurrency lock；一个频道的发布不顺带改写另一个频道。
- 发布后由 fresh Arch runner 从真实签名仓库执行完整 `pacman -Syu`。若只有这个 smoke harness 出错，修复后使用只读 `repository-smoke.yml` 复验，绝不重传已经发布的 immutable object。
- `SigLevel = Required TrustedOnly` 属于 channel package-owned 配置。
- host-independent release contract tests 当前为 53 项。

### Installer / ISO

真实 Installer 位于 `MeoArch_os-workspace/installer/`，没有第二套 GUI Installer。

已实现：

- 共享 Python `InstallConfig` / `RepositoryPlan` / `PackagePlan` / `InstallPlan`。
- Recommended、Minimal、Custom 和 Stable/Beta 选择。
- Recommended 默认加入 Ark、Kate、Okular、Spectacle；Firefox、LibreOffice、VLC 与创作类第三方推荐均为明确勾选后才安装。
- 软件 ID 由 application catalog 映射到 Arch 官方签名仓库包名，未知 ID 和非官方 installer source 会在写盘前拒绝。
- Cage 内置自定义全盘分区布局，可调整 root 并创建独立 `/home`；不会尝试启动第二个 GParted GUI。
- Custom 会把 `meo-desktop` 真正写入 config，并由共享 backend 强制 MeoUI/icons 依赖闭包。
- Python backend 生成的 `generated/install-plan.json` 会回传给 Qt Controller；Review 显示真实 repo 顺序和最终 Meo 包集合，不在 QML 复制依赖规则。
- Review 同时显示解析后的系统应用包；目标验收逐个执行 `pacman -Q`，选择 OmniStore 时还验证 GUI、CLI 和跨应用 exporter 三个入口。
- 用户返回修改任何选择时，Controller 会废弃已准备 plan 和确认状态，必须重新 preflight，避免旧计划被安装。
- Review 在任何磁盘写入之前要求先准备计划，再单独确认擦除磁盘。
- QML 使用 MeoUI surfaces/theme roles；源测试禁止 raw Rectangle 和色值绕开设计系统。
- Installer 静态用户文字均进入 `qsTr()`，为完整翻译留下正确入口。
- sibling checkout 同时支持标准 `meo-ui` 和本机 `MeoUI` 名称，也可显式设置 `MEOUI_SOURCE_DIR`。
- CLI `meoarch-install` 与 GUI 复用包计划 backend，支持交互选择和 `--config` JSON/YAML。

### OmniStore

已有 `python/core/meo_channel.py`，频道从 pacman 读取，官方包集合从
`/usr/share/meo-release/package-catalog.json` 读取。

已实现：

- Stable → Beta：单独安装 channel package，事务结束后 `-Syyu` 正常升级。
- Beta → Stable：单独安装 Stable channel、刷新 DB、计算官方 Meo 包降级预览。
- Flutter Settings 中频道卡已接通 backend，无独立 preference。
- 频道卡使用 Material 3 segmented control、状态面板、repo priority、Beta 风险说明和降级待确认状态。
- 用户取消降级确认后仍保留“Review downgrades”入口，不会因频道已显示 Stable 而失去继续操作路径。
- backend 异常会保留上一次已知频道，不再把整个 UI 退回不明确的 Checking 状态。
- 离线精选优先读取 `/usr/share/meo-release/application-catalog.json`，开发/非 MeoArch 环境继续使用内置 fallback。
- `core.sources` 改为按需加载；频道 helper 不再为了导入 privilege helper 而提前加载 AUR/GitHub 等网络插件。
- 测试依赖修正为公开包索引真实可安装的 `pytest==8.4.2` 和 `pytest-asyncio==1.2.0`。

### MeoSettings

Updates 页面保持只读：

- 从 `pacman-conf --repo-list` 解析 Stable/Beta 与仓库顺序。
- 只读显示缓存更新、来源和缓存时间，不运行 `-Sy`/`-Syu`。
- 显示 Meo repository priority。
- 紧凑宽度的操作按钮使用自动换行，避免三按钮固定 Row 溢出。
- “Manage updates & channel in OmniStore” 只负责打开 OmniStore。

## 3. 完整度审查：已完成与仍需验收

| 优先级 | 仓库/区域 | 真实状态 | 需要完成 |
| --- | --- | --- | --- |
| Done | meo-repo trust root | 已提交可导入的公开 keyring payload，protected Environment 只持有可撤销签名子钥；自动 populate 与远端签名验证已通过 | 保持 master secret 离线并按轮换流程维护 |
| Done | Beta 6 / Stable 2 release inputs | `2026.09-beta.6.json` 与 `2026.09.2.json` 固定当前组件；`meo-desktop 0.4.0-7` 修复旧 runtime 与无主 decoration 文件迁移 | 临时 backup/adoption hook 只保留 1–2 个 package cycle；每个 candidate 继续跑完整升级与远端安装 smoke |
| Done | OmniStore Stable rollback | hash-bound 下载、local-package transaction、Pacman repository helper 与 release exporter 已进入最新 bundle | 真实用户降级仍需按第 9 节保留人工数据验收 |
| P0 | Installer target payload | 安装计划会安装 pacman 包，但 `apply-target-customizations.sh` 仍从 Live runtime 复制 MeoUI/MeoKDE 运行时到目标 | 首个签名 Stable repo 可用后删除目标源码/runtime copy，目标只验证已安装包；Live ISO staging 可继续消费已验证源码 |
| P0 | Installer bootstrap | `installer/bootstrap/` 只有说明，没有已评审公钥 material | 放入与 `meo-keyring` 同源且 hash 固定的公开 bootstrap 文件 |
| P1 | CLI parity | CLI 当前只生成/打印 Meo 软件与频道 plan，不是完整磁盘、用户、网络、archinstall CLI | 在同一 Installer 中补全 full InstallConfig 输入和 runner；不要另建 CLI backend |
| P1 | Installer visual QA | 源码遵守 MeoUI token，但未在 Qt 运行时进行逐页 compact/desktop 截图比较 | Arch/Qt 上渲染 960×600、1440×900；检查文本换行、焦点、键盘导航和弹层 |
| P1 | Installer translation | 字符串已进入 `qsTr()`，但目前只有不完整的简中 `.ts`，其他语言 UI 名称不等于翻译完成 | 用 `lupdate` 重建 TS，完成至少 en/zh_CN/zh_TW/ja，再用 `lrelease` 验证 |
| P1 | Installer storage | 只支持经过验证的 erase-disk；manual partition 与 disk encryption 明确阻塞 | 基于真实 archinstall schema 实现并加 destructive VM tests，不能只解除 UI 禁用 |
| P1 | offline install | ISO 不携带完整本地 Meo repo | 当前明确 online-only；未来建立签名 local ISO repo + 安装后在线 channel |
| P1 | mirror UI | backend 首期只允许 automatic/packages.meoarch.org | 有第二个真实官方镜像后再增加 mirror 选择；不能把 mirror 和 channel 混合 |
| Done | R2/CDN | protected Environment、Stable/Beta 仓库、签名 DB、精确 cache purge 与远程 Pacman smoke 已投入使用 | 继续保持全频道 publication serialization 与不可变对象预检 |
| P1 | end-to-end | 尚未完成 Live ISO → 安装 → reboot → pacman/Omni/Settings 一致性 | 按第 9 节跑 VM matrix 并保存证据 |
| P2 | OmniStore localization | 新频道卡的频道专用文案仍为英文，公共 Cancel/Refresh 已复用 l10n | 在 Flutter SDK 可用机器补 ARB 五语言并运行 `flutter gen-l10n` |
| P2 | OmniStore channel deep link | Settings 只能打开 OmniStore，不能直达频道锚点 | 为 OmniStore 定义稳定的内部 route/desktop action，再让 Settings 调用；不能以重复按钮假装 deep link |
| P2 | OmniStore Snap/custom repo | Snap plugin 仍是占位；Pacman custom repo 被安全禁用 | 是否支持由产品决定；若支持必须继续禁止编辑 `[meo]`/`[meo-beta]` |
| P2 | MeoSettings visual QA | MeoUI 结构已完成，当前机器无法渲染 Qt/KDE | 在 Plasma + MeoUI runtime 上验证 compact Flow、字体和仓库长名称 |

## 4. 创建不可变组件发布

不要强行创建旧 placeholder tag。对计划进入首个 train 的 commit 做评审 tag，并记录完整
40 位 commit ID。

当前 Beta train 使用 `manifests/beta/2026.09-beta.7.json`，Stable 使用
`manifests/stable/2026.09.2.json`。不要再回退到
旧 E2E source tag、Beta 1 package version 或 OmniStore `v0.1.2` bundle。
Beta 7 manifest 是冻结的历史输入；后续未发布集成工作统一以 Beta 8 为目标。
只有所有纳入组件都具备不可变 tag、commit、包版本、来源 URL 和已验证 checksum 后，
才创建 Beta 8 manifest。
Beta 8 是稳定化 train：只接收兼容性、无障碍、失败状态、打包和验证修复，
以首个 Stable train 的验收标准为目标，推迟无关功能扩张。
每个稀疏 `sourcePaths` 还必须包含对应包会安装的法律材料。对
`meo-desktop` 至少包括根 `LICENSE`、`THIRD_PARTY_NOTICES.md`、
`assets/licenses`、`assets/fonts` 和
`native/third_party/material-color-utilities/LICENSE`；缺少这些路径时，包配方
应失败，不得生成只带项目主许可证的候选包。完整源码与 release-bundle
组件同样必须在暂存后检查 `/usr/share/licenses/<pkgname>/` 的实际内容。
Meo Account 的 owning repository 是 private；公共 candidate 可独立验证和发布。
Account candidate 使用仅授权读取该单一私有仓库的 Deploy Key，经 SSH 拉取固定
commit 后生成确定性 tar，并再次核对 SHA-256；禁止把个人 GitHub token、私有源码
archive 或 service-role credential 搬进公共仓库。

下载每个 immutable commit archive/release bundle，记录 SHA-256。源码包 URL 必须绑定
commit；OmniStore bundle 与 verifier 必须绑定同一 commit。填写 manifest 后运行：

```bash
python3 scripts/validate_manifest.py manifests/stable/<release>.json
python3 scripts/verify_manifest_sources.py manifests/stable/<release>.json
```

`expectedVersion` 必须精确等于 PKGBUILD 的 `pkgver-pkgrel`。

## 5. 建立离线信任根

在离线机器：

1. 创建 certification-only master key。
2. 创建有期限、可撤销、只用于包/repo DB 的 CI signing subkey。
3. 离线保存 fingerprint 和 revocation certificate。
4. 仅导出 CI signing subkey 给 protected GitHub Environment；master secret 永不联网。
5. 导出公开 pacman keyring：`meo.gpg`、`meo-trusted`、`meo-revoked`。

只把公开文件放入：

```text
meo-repo/packages/meo-keyring/files/
MeoArch_os-workspace/installer/bootstrap/
```

在 Arch disposable root 验证：

```bash
python3 scripts/validate_keyring_payload.py packages/meo-keyring/files
gpgdir="$(mktemp -d)"
pacman-key --gpgdir "$gpgdir" --init
# 把三个公开文件安装到临时 root 的 /usr/share/pacman/keyrings 后：
pacman-key --gpgdir "$gpgdir" --populate meo
```

不要把 `--recv-key` 或 `--lsign-key` 设计为正常安装流程。

## 6. Cloudflare R2 与 GitHub protected Environment

R2 需要 bucket、`packages.meoarch.org` custom domain、bucket-scoped Object Read/Write
token，以及只允许 exact cache purge 的 Cloudflare token。

GitHub `release` Environment 仅保存：

```text
R2_ACCESS_KEY_ID
R2_SECRET_ACCESS_KEY
R2_ENDPOINT
R2_BUCKET
CLOUDFLARE_ZONE_ID
CLOUDFLARE_API_TOKEN
MEO_GPG_SIGNING_SUBKEY_B64
MEO_SIGNING_KEY_FINGERPRINT
```

必须启用 required reviewers。包对象使用 immutable long cache；DB/files DB 和签名使用
`no-cache,max-age=0,must-revalidate`，上传后只 purge 精确 URL。

R2 layout：

```text
meo/os/x86_64/<package>.pkg.tar.zst
meo/os/x86_64/<package>.pkg.tar.zst.sig
meo/os/x86_64/meo.db{,.sig}
meo/os/x86_64/meo.files{,.sig}
meo-beta/os/x86_64/<candidate>.pkg.tar.zst{,.sig}
meo-beta/os/x86_64/meo-beta.db{,.sig}
meo-beta/os/x86_64/meo-beta.files{,.sig}
meo-dev/os/x86_64/<dev-package>.pkg.tar.zst{,.sig}
meo-dev/os/x86_64/meo-dev.db{,.sig}
meo-dev/os/x86_64/meo-dev.files{,.sig}
```

首次 Beta 初始化临时设置 protected Environment variable：

```text
ALLOW_INITIAL_BETA_REPOSITORY=1
```

成功后立即移除或改为 `0`。后续 Beta 必须下载并验证现有签名 DB，再合并单一 candidate。

## 7. 发布操作

Stable dispatch：

```text
channel=stable
manifest=manifests/stable/<release>.json
candidate=<empty>
```

Stable 原子单包 hotfix：

```text
channel=stable
manifest=manifests/stable/<release>.json
candidate=<精确一个评审包名>
```

Beta dispatch：

```text
channel=beta
manifest=<包含 candidate 身份的评审 manifest>
candidate=<精确一个评审包名>
```

流水线顺序：

```text
unprivileged build/test/namcap
→ reject any final archive member whose numeric UID or GID is nonzero
→ previous-public isolated root + unsigned candidate pacman -Syu
→ verify /, /etc, /usr, /var ownership + package replacement + tmpfiles + installed smoke
→ hash-bound unsigned artifact
→ protected job 重新验证 hash 和 package metadata
→ preflight every immutable object name/content before the first upload
→ sign package
→ upload package + .sig
→ remote existence verification
→ repo-add/repo-remove + sign DB
→ upload mutable DB
→ exact URL cache purge
→ remote signed pacman smoke
```

如果发布后才发现 remote smoke 自身的依赖或断言遗漏，先确认 package、签名和 DB 已经
成功写入，再修复 smoke 并 dispatch `repository-smoke.yml`。禁止为了重跑验证而重新构建、
重签或覆盖同名 immutable package object。

### 旧系统 `exists in filesystem` 迁移

遇到 pacman 文件冲突时，必须先用精确 ownership 查询确认路径是否归包所有，比较现场
文件和候选包 payload 的 SHA-256，并枚举候选包全部路径交集。不能默认使用
`--overwrite`，也不能要求用户先删除文件。

对已经确认的一次性无主旧文件，可以临时把精确路径列为 package `backup`：pacman 先把
经过校验的 payload 写成 `.pacnew`，install/upgrade hook 再在同一事务内原子接管。门禁
必须验证最终 SHA 与候选 archive 一致、`pacman -Qo` 归属正确、`pacman -Qkk` 为
`0 altered files`、没有残留 `.pacnew`。该迁移只保留 1–2 个 package cycle。

验证旧包是否真正移除时使用 `pacman -Qq | grep -Fx <name>`；不能使用
`pacman -Q <name>`，因为某些 pacman 构建会返回声明了 `provides=<name>` 的新包。

Stable 后由 `ci/cleanup-beta-overlay.sh` 验证两个 DB 签名、用 `vercmp` 比较并只删除
Stable 已追平的同名 Beta entry。

## 8. OmniStore 最终 Stable rollback（必须在 Arch 实现）

修改 `OmniStore/python/core/meo_channel.py`，继续使用现有频道状态和包管理器。若 bundled
Python 不能 import system `pyalpm`，增加一个窄 root helper，并把 `python-pyalpm` 加入包依赖。
helper 只接受版本化 JSON stdin，拒绝未知字段、包名、URL、shell 文本和任意 pacman 参数。

算法：

1. 获取 pacman DB lock，重新打开配置；确认 Meo subsequence 恰好是 `meo` 且无 `meo-beta`。
2. 只读取 `/usr/share/meo-release/package-catalog.json`，验证全部名称。
3. 对已安装官方包，从 `meo` sync DB 解析精确 candidate，使用 libalpm 版本比较。
4. 下载到新建 root-owned staging；按 `Required TrustedOnly` 完整验证包签名。
5. prepare 但不 commit 一次 local-package transaction；检查 to_add、to_remove、replace/conflict。
6. 若任何变化不在 catalog，或出现 Arch/第三方 remove/replace/upgrade/downgrade，立即 abort。
7. 返回完整 preview：name、installed、stable、SHA-256、canonical plan hash。
8. 二次确认后重新获取锁、重新解析，并要求 plan hash 未漂移。
9. 只 commit 该 local-package transaction；成功或失败都清理 staging。永远不运行 `-Suu`。

Arch tests：官方 Meo-only downgrade、`omnistore-bin` 例外、非 Meo dependency abort、无效签名、
plan drift、lock contention、partial download、disk full、transaction failure。

## 9. 验证矩阵

Host-independent：

```bash
# meo-repo
python3 -m unittest discover -s tests -v
python3 scripts/validate_manifest.py manifests/stable/<release>.json
python3 scripts/validate_keyring_payload.py

# Installer
python3 -m unittest discover -s installer/tests -v
bash scripts/acceptance/10-source-validation.sh
bash -n installer/backend/preflight-meo-repository.sh \
  installer/backend/configure-meo-repository.sh \
  installer/backend/run-archinstall.sh
```

Disposable Arch pacman roots必须覆盖：

- Stable first install/update。
- Beta overlay 优先和 Stable fallback。
- Stable 追平后的 overlay cleanup。
- channel package conflict 且无 replaces。
- unsigned/unknown/tampered package fail closed。
- unsigned/tampered DB fail closed。
- DB 引用缺失包。
- R2 immutable 包不能被不同内容覆盖。
- 并发 publication 串行且不 cancel。

VM matrix：

```text
Stable Recommended
Stable Minimal
Beta Recommended + fallback
Custom dependency closure
invalid signature before disk mutation
installed pacman-conf order
OmniStore/Settings channel agreement
Stable → Beta upgrade
Beta → Stable Meo-only downgrade
```

安装后 Stable：`pacman-conf --repo-list` 必须含 `meo` 且不含 `meo-beta`。
安装后 Beta：`meo-beta` 必须出现在 `meo` 之前。

## 10. 当前测试事实

截至本文件更新：

- meo-repo unittest：14/14 PASS。
- Installer unittest：47/47 PASS。
- Installer `scripts/acceptance/10-source-validation.sh`：PASS。
- OmniStore `python/tests/test_meo_channel.py`：4/4 PASS（临时隔离 pytest 环境）。
- `git diff --check`：各修改仓库应在提交前再次执行。

## 11. NOT VERIFIED

以下不能写成“已通过”：

- 真实 GPG keyring payload 与 `pacman-key --populate meo`。
- R2 写入、exact purge、远程对象一致性。
- Arch clean chroot package builds、namcap、repo-add/repo-remove。
- 包/DB 签名负面 pacman-root 测试。
- OmniStore 最终 signed Meo-only rollback executor。
- Flutter build/analyze/widget tests（当前工作站无 Flutter/Dart）。
- MeoSettings Qt/KDE build/test 和视觉渲染（当前工作站无 Qt/KF6）。
- ISO build、UEFI VM、Live → install → first boot。
- full CLI/TUI 与 GUI 的磁盘/用户/网络功能对等。

在这些项真实通过之前，发布脚本和 Installer 的 fail-closed 行为必须保留，不能降级为未签名、
跳过验证或继续安装。
