# gcp.py 命令手册

`gcp.py` 是交互式程序，没有命令行参数。所有「命令」都是主菜单的编号，「子命令」是菜单项内部的追问。本篇按执行顺序逐条说明：它做什么、为什么这样做、实现落在哪段代码上、有什么边界。

## 启动阶段

### 依赖自检

脚本第一件事是导入 `google.cloud.compute_v1` 与 `resourcemanager_v3`。导入失败时打印安装提示并 `sys.exit(1)`。

**为什么放在导入处**：Python 的延迟导入会让缺库错误在第一次调用时才暴露，此时用户已经选完项目与区域，体验更差。前置检查让错误发生在第 0 秒。

### 选择项目（启动时唯一无法跳过的命令）

`select_gcp_project()` 调用 `resourcemanager_v3.ProjectsClient.search_projects(query="")`，只保留 `state == ACTIVE` 的项目，列出后让用户选择。

**原理**：`search_projects` 返回当前 ADC 身份可见的项目，不需要用户记住项目 ID。已删除、已关闭的项目会被 `ACTIVE` 过滤掉，避免选到一个所有调用都返回 403 的目标。

**失败路径**：调用异常或列表为空时，退化为手动输入项目 ID。空输入会被拒绝。

**注意**：项目 ID 在本次会话内固定。要切换项目只能重启程序。

### 主菜单

选定项目后进入无限循环。每轮先打印当前项目与当前服务器，再打印 10 个选项。

| 编号 | 名称 | 需要先选服务器 | 需要远程执行方式 |
| --- | --- | --- | --- |
| 1 | 新建免费实例 | 否 | 否 |
| 2 | 选择服务器 | 否 | 否 |
| 3 | 刷 AMD CPU | 是（缺省时自动进入） | 否 |
| 4 | 配置防火墙规则 | 是（缺省时自动进入） | 否 |
| 5 | Debian换源 | 是 | 是 |
| 6 | 安装 dae | 是 | 是 |
| 7 | 上传 config.dae 并启用 dae | 是 | 是 |
| 8 | 安装流量监控脚本（仅适配 Debian） | 是 | 是 |
| 9 | 删除当前免费资源 | 是 | 否 |
| 10 | 设置预算提醒 | 否 | 否 |
| 0 | 退出 | 否 | 否 |

两条状态被缓存：`current_instance` 保存当前实例的名称、区域、网络、内外网 IP 与 CPU 平台；`remote_config` 保存远程执行方式与 SSH 参数。

**为什么缓存**：每轮都重新扫描实例与重新询问 SSH 参数会让连续操作很慢。菜单 3 到 9 只在缺省时才触发选择，选中后整个会话复用。

---

## [1] 新建免费实例

三个子命令依次执行：选区域、选可用区、选系统，然后创建。

### 1.1 选择部署区域

固定三个选项，都是 Always Free 覆盖的区域：

| 选项 | region | 默认可用区 |
| --- | --- | --- |
| 俄勒冈（推荐） | `us-west1` | `us-west1-b` |
| 爱荷华 | `us-central1` | `us-central1-f` |
| 南卡罗来纳 | `us-east1` | `us-east1-b` |

**为什么写死**：[免费额度页](https://cloud.google.com/free/docs/free-cloud-features) 的 Compute Engine 条目只覆盖三个美国区域内的 1 台非抢占式 `e2-micro`，另含每月 30 GB 标准盘。其他区域的 e2-micro 正常计费。做成自由输入只增加误操作。

**免费是按小时算的**：同一页面写明「Your Free Tier e2-micro instance limit is by time, not by instance」，每月可用时长等于当月总小时数，多个区域与多台实例的用量合并计算。开两台各跑半个月同样用满额度。

### 1.2 选择可用区

`list_zones_for_region()` 调用 `ZonesClient.list(project=...)`，遍历全部可用区，过滤两个条件：`status == "UP"`，且 `zone.region` 的末段等于所选 region。结果排序后列出。

**原理**：可用区列表随项目与时间变化，硬编码 `us-west1-a/b/c` 会在维护窗口选到不可用的可用区。先查一次再选，代价是两次 API 调用。

**失败路径**：调用异常或过滤后为空时，回退到该区域的默认可用区。

### 1.3 选择操作系统

`select_os_image()` 从两个镜像族里选：

| 选项 | 镜像项目 | family |
| --- | --- | --- |
| Debian 12 | `debian-cloud` | `debian-12` |
| Ubuntu 22.04 LTS | `ubuntu-os-cloud` | `ubuntu-2204-lts` |

创建时用 `ImagesClient.get_from_family(project, family)` 取 `self_link`。

**原理**：family 是滚动指针，总指向该系列最新的非弃用镜像。写死具体镜像名会在上游发布新版本后失效。

### 1.4 创建实例

`create_instance()` 组装 `compute_v1.Instance` 后调用 `insert`，再等待区域级 operation 完成。

资源形状：

| 字段 | 值 | 为什么 |
| --- | --- | --- |
| `machine_type` | `e2-micro` | Always Free 唯一覆盖的机型 |
| 引导盘 | 30 GB `pd-standard`，`boot=True`，`auto_delete=True` | 30 GB 标准盘是免费额度上限；`auto_delete` 让删实例时盘一起删 |
| 网络 | `global/networks/default` | 免建 VPC |
| 外部 IP | `access_configs` 一条，`ONE_TO_ONE_NAT` | 不配外部地址就无法从本地 SSH |
| 网络层 | `STANDARD` | Standard Tier 出站单价低于 Premium，且每区域每月有 200 GB 免费额度，见 [scripts.md](scripts.md) |
| 标签 | `http-server`、`https-server` | 匹配 `default` 网络自带的 `default-allow-http`、`default-allow-https` 规则，自动放行 80 与 443 |
| 名称 | `free-tier-vm` | 固定名称，便于识别与清理 |

**为什么等待 operation**：`insert` 是异步接口，立即返回 operation。不等就打印成功，用户可能在一个还没起来的实例上执行下一步。

**等待不是保证**：SDK 的 `wait()` 对应 `zoneOperations.wait`，官方说明它会「最多等约 2 分钟，到点返回当前状态，可能仍是 RUNNING」，并要求调用方非 DONE 时重试。本程序只调用一次，随后读 `operation.error`。创建通常 30 到 60 秒完成，因此在正常路径下够用；慢操作可能提前返回，此时打印的成功只代表请求已被接受。

**失败路径**：`operation.error` 非空时打印错误；实例创建成功但读取外部 IP 失败时静默跳过，不阻断流程。

**注意**：

- 实例名固定为 `free-tier-vm`。同区域重复创建会得到「已存在」错误，需要先删除或改名。
- 创建需要项目已绑定结算账号。仅靠赠金也要求账号处于有效状态。

---

## [2] 选择服务器

`list_instances()` 用 `InstancesClient.aggregated_list` 一次取回项目内所有区域的实例。

**为什么用 `aggregated_list`**：逐区域调用需要先枚举全部可用区，请求数是 O(区域数)。聚合接口一次请求返回全部，`zone_path` 形如 `zones/us-west1-b`，取末段即区域名。

每个实例提取六个字段：名称、区域、状态、CPU 平台、网络、内网 IP、外网 IP。状态用颜色区分：`RUNNING` 绿色，其他红色。

**注意**：`cpu_platform` 只在实例处于 `RUNNING` 一段时间后才有值。刚创建或刚启动时为空，界面显示 `Unknown CPU Platform`。

---

## [3] 刷 AMD CPU

`reroll_cpu_loop()` 反复「启动 → 读 CPU 平台 → 不是 AMD 就关机」。

单轮流程：

1. `get` 当前状态。不是 `RUNNING` 就 `start` 并等待 operation。
2. 轮询 `cpu_platform`，最多 60 次，每次间隔 2 秒（约 2 分钟）。
3. 轮询中出现状态变化（不是 `RUNNING`）就记 `Instability Detected` 并结束本轮。
4. 平台字符串大写后包含 `AMD` 则成功退出；否则 `stop` 并等待 operation，`sleep 2` 后进入下一轮。

**原理**：实例停止后计算资源被释放回可用区，再次启动时重新调度。不同物理主机使用不同 CPU 平台。Google 文档写明「停止再启动后 Guest OS 会显示新的 CPU 平台」，所以反复停止再启动等价于重新抽签。

E2 的可用平台固定为两代：Intel Broadwell 与 AMD EPYC Milan。E2 不支持 `minCpuPlatform`，官方限制原文是「You can't select a minimum CPU platform for any E2 virtual machine (VM) instance.」。因此本功能只能靠重新调度命中 AMD，没有任何接口能直接指定。

**为什么用 `"AMD" in platform.upper()`**：`cpu_platform` 的具体字符串随世代变化（如 `AMD Rome`、`AMD Milan`），按厂商名匹配比按型号匹配稳定。

**为什么限制 60 次轮询**：启动后元数据同步有延迟。无限等待会在极端情况下挂死；2 分钟足够覆盖正常启动。`cpuPlatform` 的官方定义是「实例实际使用的 CPU 平台」，运行期间不变，开机完成前可能为空，所以只能轮询，不能读一次就信。

**注意**：

- 每轮都会停机。刷的过程中实例不可用，正在跑的服务会中断。
- 不保证成功。区域库存、配额限制都会让 `start` 失败，此时整个函数抛出异常，由 `main` 的兜底捕获。
- E2 不支持指定 CPU 平台，只能靠重新调度。可用平台只有 Intel Broadwell 与 AMD EPYC Milan 两种。
- 创建的实例带 `auto_delete` 盘，关机不影响数据。

---

## [4] 配置防火墙规则

`configure_firewall()` 先打印目标网络，再依次询问两条规则。

目标网络取自 `current_instance["network"]`，未选实例时为 `global/networks/default`。

**为什么用实例的网络**：自定义 VPC 的实例不在 `default` 网络上，写死 `default` 会让规则对实例不生效。

### 4.1 子命令：允许所有入站

规则形状：

| 字段 | 值 |
| --- | --- |
| 名称 | `allow-all-ingress-custom` |
| 方向 | `INGRESS` |
| 优先级 | `1000` |
| 源 | `0.0.0.0/0` |
| 协议 | `all` |

**原理**：GCP 每个网络末尾有两条隐式规则，优先级 65535：拒绝所有入站，允许所有出站。优先级数值越小越先匹配，所以 1000 的放行规则先于隐式拒绝生效。

**为什么协议写 `all`**：`Allowed` 对象需要设置 `ip_protocol`。旧版 SDK 生成的是 `I_p_protocol`，`set_protocol_field()` 依次尝试两个名字，都失败时打印对象可用属性后抛错。

**失败路径**：规则已存在时打印警告，不算失败。其他异常打印堆栈。

### 4.2 子命令：拒绝对 CDN 网段出站

先读 `cdnip.txt`：逐行取第一个空白分隔字段作为网段，跳过空行。文件缺失时打印错误并跳过。

然后创建规则：

| 字段 | 值 |
| --- | --- |
| 名称 | `deny-cdn-egress-custom` |
| 方向 | `EGRESS` |
| 优先级 | `900` |
| 目标 | `cdnip.txt` 中的网段，脚本截断到前 256 条 |
| 协议 | `all` |

**原理**：出站的隐式规则是「全部允许」，优先级 65535。900 的拒绝规则先匹配，命中 CDN 网段即丢弃。这条规则配合 `config.dae` 中的 `dip(geoip:cdnip) -> my_group`，阻止实例自己向 CDN 网段发起出站流量。

**为什么截断到 256**：脚本沿用一个保守上限。Google 当前的官方配额是每条规则各 5,000 个源段与 5,000 个目标段，且不可提高（[VPC 防火墙配额](https://cloud.google.com/firewall/docs/quotas)）。`cdnip.txt` 有 53 个网段，永远碰不到截断分支；保留截断是为了配置变大时不至于发出必然失败的请求。

**优先级数值的含义**：0 到 65535，数字越小越优先，默认 1000。只有优先级最高且其他条件匹配的一条规则生效。入站放行用 1000 压过隐式拒绝，出站拒绝用 900 压过隐式允许，两条规则的相对顺序没有问题。

**注意**：

- 规则操作的是全局资源，等待时用 `GlobalOperationsClient`，不是 `ZoneOperationsClient`。
- 防火墙是有状态的。已建立的连接可能在规则生效后继续一段时间。
- `cdnip.txt` 每行可带制表符或空格，脚本只取第一个字段。

---

## [5] Debian换源

先确定远程执行方式（见文末「远程执行层」），再用统一链路下发 `scripts/apt.sh`：

```text
curl -fsSL https://raw.githubusercontent.com/<repo>/<branch>/scripts/apt.sh > /tmp/gcp_free.XXXXXX.sh
sudo bash /tmp/gcp_free.XXXXXX.sh
rm -f /tmp/gcp_free.XXXXXX.sh
```

脚本内容见 [scripts.md](scripts.md#aptsh)。

**为什么远端现取**：本地不保存远端脚本副本，仓库里的版本就是部署的版本。改仓库即改部署。

**注意**：只适配 Debian 12。Ubuntu 实例上执行不会报错，但也没有效果。

---

## [6] 安装 dae

同一条链路下发 `scripts/dae.sh`，不带参数，等同 `install`：比较版本后安装或升级，下载 `geoip.dat`、`geosite.dat`，注册 systemd 或 OpenRC 服务并启动。

脚本内部流程见 [scripts.md](scripts.md#daesh)。

**为什么装完还不能用**：`dae` 需要节点配置。菜单 `[6]` 只装二进制与服务，配置由菜单 `[7]` 上传。

---

## [7] 上传 config.dae 并启用 dae

两步：

1. 把本地仓库根目录的 `config.dae` 上传到 `/tmp/config.dae`。`gcloud` 通路用 `gcloud compute scp`，SSH 通路用 `scp`。
2. 在远端执行：

```text
sudo mkdir -p /usr/local/etc/dae
sudo cp /tmp/config.dae /usr/local/etc/dae/config.dae
sudo chmod 600 /usr/local/etc/dae/config.dae
sudo systemctl enable dae
sudo systemctl restart dae
rm -f /tmp/config.dae
```

**为什么 `chmod 600`**：配置里含节点链接与订阅地址，等同于凭据。放宽权限会让同机其他用户读到。

**为什么 `enable` 加 `restart`**：`enable` 保证开机自启，`restart` 让新配置立即生效。两者都要，缺 `enable` 机器重启后 dae 不再启动。

**注意**：本地 `config.dae` 是模板，节点与订阅段是注释。上传前必须填好，否则 dae 启动后没有可用节点。

---

## [8] 安装流量监控脚本

先选脚本，再选远程执行方式，然后下发。

| 子命令 | 脚本 | 效果 |
| --- | --- | --- |
| `[1]` | `net_iptables.sh` | 超额后封锁入站，只留 SSH，每月 1 号自动解锁 |
| `[2]` | `net_shutdown.sh` | 超额后重置统计并关机 |
| `[0]` | 无 | 返回主菜单 |

两个脚本都依赖 `vnstat` 与 `bc`，都生成 `/root/check_traffic.sh`，都由 cron 每 5 分钟执行。区别在触发后的动作与是否有月度重置。

详细口径、字段编号与对比见 [scripts.md](scripts.md#两个流量监控脚本的共同部分)。

**注意**：两者不要同时安装。后装的会覆盖 `/root/check_traffic.sh`，并删除对方的 cron 任务。

---

## [9] 删除当前免费资源

`delete_free_resources()` 依次清理实例、磁盘与防火墙规则，每一步都容忍「不存在」。

流程：

1. 打印将删除的资源，要求输入 `DELETE` 确认。其他输入直接取消。
2. `get` 实例，收集 `disks[].source` 的末段作为磁盘名。
3. `delete` 实例并等待 operation。
4. 逐个删除磁盘。实例带 `auto_delete`，磁盘通常已随实例删除，这一步是兜底。
5. 删除 `allow-all-ingress-custom` 与 `deny-cdn-egress-custom`。
6. 成功时把 `current_instance` 置空，主菜单回到「未选择」。

**为什么每步都容忍 404**：`is_not_found_error()` 统一判断 `notfound`、`not found`、`404` 三种写法。重复执行或部分资源已被手工删除时，整体流程仍然成功，不会卡在中间。

**注意**：

- 确认字符串是 `DELETE`，全大写。
- 防火墙规则属于 VPC 网络，不属于项目。删除会影响同一网络上所有依赖这两条规则的实例。
- 清理完建议到控制台复核，脚本只处理自己创建的资源。
- 删除实例的 `wait()` 同样是最多等约 2 分钟，超时后返回仍未完成的 operation。紧随其后的读磁盘、删规则可能撞上残留资源，此时靠 `is_not_found_error()` 与再次执行菜单 `[9]` 收敛。

---

## [10] 设置预算提醒

`configure_budget_alert()` 通过 `gcloud billing` 在结算账号上建一条月度预算。流程：

1. `gcloud billing projects describe PROJECT --format=value(billingAccountName)` 取项目关联的结算账号，取末段作为 account id。
2. 询问预算金额。留空为 1，币种跟随结算账号。
3. `gcloud services enable billingbudgets.googleapis.com`。命令幂等。
4. `gcloud billing budgets list --format=json` 查同名预算（`gcp-free-<project_id>`）。存在时询问是否删除重建。
5. `gcloud billing budgets create` 建预算，三条阈值规则：1%、50%、100%。

**为什么用 gcloud 而不是 Billing Budgets SDK**：`gcloud billing` 子命令已覆盖创建、查询、删除。`requirements.txt` 不变，不加 Python 依赖。

**提醒发到哪里**：默认收件人是结算账号上具备 Billing Account Administrator 或 Billing Account User 角色的用户。没有这两个角色就收不到邮件，需先在控制台 IAM 里加。

**预算不是限额**：GCP 预算只发提醒，不阻止消费。金额设 1 的作用是任何零星扣费都会越线报警。账单数据每天更新数次，提醒不是实时的。

**为什么阈值从 1% 起**：1 美元预算的 1% 是 0.01 美元，用来尽早发现零星扣费。50% 与 100% 是主提醒。

**失败路径**：查不到结算账号时直接返回；创建失败打印 stderr，常见原因是 API 刚启用未传播，或当前账号没有该结算账号的预算权限。

---

## [0] 退出

打印「已退出。」并跳出主循环。

程序没有命令行参数，只从标准输入读取编号。当前项目需要一次选择，因此可以重定向喂入编号：`printf '1\n0\n' | python gcp.py` 等于「选第一个项目后退出」。输入耗尽时 `input()` 抛 `EOFError`，`main` 不捕获它，会带堆栈退出。

---

## 远程执行层

菜单 5 到 8 共用这一层。理解它是理解「为什么远端能拿到脚本」的前提。

### pick_remote_method

先检查 `gcloud` 与 `ssh` 是否存在。

- 有 `gcloud` 时询问是否使用 `gcloud compute ssh`，默认 `Y`。
- 选 `n` 或没有 `gcloud` 时，改用 SSH：询问用户名（默认当前系统用户）、端口（默认 22）、私钥路径（留空用默认密钥）。
- 两者都没有时返回 `None`，各菜单项直接跳过。

**为什么优先 `gcloud`**：`gcloud compute ssh` 自动处理密钥、元数据与区域路由，不需要实例暴露 22 端口给公网。

### build_remote_download_command

生成一段 shell，在远端执行：

```text
set -e;
curl 存在用 curl -fsSL，否则 wget -qO-，都没有则报错退出;
tmp=$(mktemp /tmp/gcp_free.XXXXXX.sh);
$DL "<script_url>" > "$tmp";
sudo bash "$tmp";
rm -f "$tmp"
```

**为什么写临时文件再执行**：`curl ... | sudo bash` 在下载中断时会把半截脚本喂给 shell，行为不可预测。先落盘再执行，下载失败时不会执行任何内容。

**为什么 `set -e`**：下载失败后不应继续执行 `sudo bash`。

### build_remote_exec_command

| 方式 | 命令 |
| --- | --- |
| `gcloud` | `gcloud compute ssh NAME --project P --zone Z --command "…"` |
| `ssh` | `ssh [-p PORT] [-i KEY] USER@EXTERNAL_IP "…"` |

**失败路径**：SSH 通路下实例没有外网 IP 时返回 `None` 并打印警告。

### build_remote_upload_command

| 方式 | 命令 |
| --- | --- |
| `gcloud` | `gcloud compute scp LOCAL NAME:REMOTE --project P --zone Z` |
| `ssh` | `scp [-P PORT] [-i KEY] LOCAL USER@EXTERNAL_IP:REMOTE` |

注意 `ssh` 用 `-p`，`scp` 用 `-P`，两者大小写不同。

### run_remote_script

从 `REMOTE_SCRIPT_URLS` 取 URL，组装下载命令与执行命令，`subprocess.run` 执行，按退出码判断成功。

| 键 | URL 末段 |
| --- | --- |
| `apt` | `scripts/apt.sh` |
| `dae` | `scripts/dae.sh` |
| `net_iptables` | `scripts/net_iptables.sh` |
| `net_shutdown` | `scripts/net_shutdown.sh` |

URL 前缀由 `GITHUB_RAW_BASE` 拼出，默认 `https://raw.githubusercontent.com/ChasLui/gcp_free/master`。

---

## 环境变量

| 变量 | 默认值 | 作用 |
| --- | --- | --- |
| `GCP_FREE_REPO` | `ChasLui/gcp_free` | 远程脚本与 `geoip.dat` 的来源仓库 |
| `GCP_FREE_BRANCH` | `master` | 上面的分支或标签 |

两者在进程启动时读取一次，写进 `GITHUB_RAW_BASE`。`scripts/dae.sh` 里的 `geoip_url` 读同样的变量，因此 `gcp.py` 与直接执行 `dae.sh` 的来源一致。

**注意**：`gcp.py` 用 `sudo bash` 下发脚本，环境变量不进入远端进程。远端 `dae.sh` 看到的始终是脚本内的默认值。

---

## 错误处理

| 位置 | 行为 |
| --- | --- |
| 缺 Python 库 | 打印 uv 启动命令，退出码 1 |
| 项目列表为空或调用失败 | 退化为手动输入项目 ID |
| 可用区列表为空 | 用区域默认可用区 |
| 实例创建 | operation 有 `error` 时打印；其他异常打印堆栈 |
| 防火墙规则已存在 | 打印警告，不视为失败 |
| 删除时资源不存在 | 跳过，继续下一步 |
| 远程脚本非零退出 | 打印退出码，返回 `False`，不中断菜单 |
| 等待 operation 期间网络或代理中断 | 每次等待最多重试 5 次，间隔 5 秒；仍失败时打印警告并回到主菜单 |
| `Ctrl+C` | 捕获 `KeyboardInterrupt`，打印「用户终止」后正常退出 |
| 任一菜单项抛异常 | 打印警告，回到主菜单，不退出程序 |
| 启动阶段（选项目）异常 | 打印异常与堆栈，退出 |

**为什么远程脚本失败不退出程序**：一次网络抖动不该让用户重选项目、重选实例、重选区域。失败信息保留在终端，用户可以重试单条菜单。

**为什么菜单异常不退出程序**：同上。重试耗尽后 operation 状态未知，重跑同一菜单即可，菜单 3 会先读实例状态再决定是否启动。
