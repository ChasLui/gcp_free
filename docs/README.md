# 文档索引

三篇操作文档，三篇原理文档，一篇索引。第一次用从操作文档开始。

## 按你的目标选

| 你想做什么 | 看这篇 | 类型 |
| --- | --- | --- |
| 十分钟内跑通，先拿到一台能用的实例 | [quickstart.md](quickstart.md) | 操作 |
| 照着屏幕一步步走，知道每步在做什么 | [step-by-step.md](step-by-step.md) | 操作 |
| 卡在某个报错 | [troubleshooting.md](troubleshooting.md) | 查表 |
| 弄清单个菜单项的 GCP 调用与设计取舍 | [gcp-py.md](gcp-py.md) | 参考 |
| 弄清远端脚本改了什么、留下哪些文件 | [scripts.md](scripts.md) | 参考 |
| 弄清本地、控制面、实例之间的调用链与认证 | [architecture.md](architecture.md) | 参考 |
| 只想看仓库怎么用 | [../README.md](../README.md) | 简介 |

## 阅读顺序

第一次使用：

1. [quickstart.md](quickstart.md)：装、建实例、装 dae、加流量保护。
2. 操作时对着 [step-by-step.md](step-by-step.md) 看分支与判断。
3. 出错查 [troubleshooting.md](troubleshooting.md)。
4. 想深挖时读 [architecture.md](architecture.md) 的启动链路与认证。

只想用某个功能：直接看 [gcp-py.md](gcp-py.md) 的主菜单表，再跳到对应条目。

## 四类文档的分工

| 类型 | 回答的问题 | 写作要求 |
| --- | --- | --- |
| 操作（quickstart、step-by-step） | 我要按什么顺序、输入什么 | 用第二人称，每步给出要输入的值和会看到的输出，命令可直接复制 |
| 查表（troubleshooting） | 这句话是什么意思、怎么办 | 一行一个问题，先原因后动作，不提实现细节 |
| 参考（gcp-py、scripts） | 这条命令实际调了什么、写到哪 | 每条菜单四段：做什么、为什么、怎么实现、注意 |
| 结构（architecture） | 整体怎么连起来 | 分层描述链路，只写能验证的事实 |

## 文档约定

- 「原理」只写能验证的事实：调用的 API、写入的路径、读的字段编号。
- 数值与上限都给出处（官方文档链接或源码位置）。
- 命令与参数以当前 `gcp.py` 为准，改动代码时同步改文档。
- 报错文本按源码原文抄写，方便直接搜索定位。
