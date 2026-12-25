---
title: 多端同步与数据迁移（坚果云 / NAS / KeePass）
description: 锁匣手机与电脑加密同步教程：3 步配置坚果云 WebDAV、Nextcloud 或家庭 NAS，支持条目级智能合并、KeePass (.kdbx + Keyfile)、2FA 批量导入及主流浏览器/密码管理器迁移。
---

# 多端同步与数据迁移

锁匣没有官方云端服务器，所有密码默认只存在你自己的手机里。当你想在**多部手机**或**手机与电脑**之间同步数据时，提供两种既私密又省心的方式。

## 方式一：用你自己的网盘自动同步（推荐）

锁匣支持标准 **WebDAV** 协议。只要在手机和电脑上填好**同一个网盘地址**、并使用**相同的主密码**，两端就会自动加密双向同步。

::: tip 网盘能看到我的密码吗？
**不能。** 你的所有账号密码都会先在手机本地加密成一个密文文件（`vault.enc`）再上传。哪怕网盘服务商拿到这个文件，没有你的主密码也完全无法打开。
:::

### 以坚果云为例（普通用户最省事，免费版可用）

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">第 1 步</span>
    <div class="gd-step-title">生成应用专用密码</div>
    <div class="gd-step-body">用浏览器登录坚果云网页版，进入「账户信息 → 安全选项 → 第三方应用管理」，新增一个名为「锁匣」的应用，复制系统生成的<strong>应用密码</strong>（注意不是登录密码）。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">第 2 步</span>
    <div class="gd-step-title">在锁匣中填写配置</div>
    <div class="gd-step-body">打开锁匣「首选项 → 云端同步」，服务地址填写：<code>https://dav.jianguoyun.com/dav/SecureVault</code>账号填你的坚果云邮箱，密码填第 1 步复制的应用密码。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">第 3 步</span>
    <div class="gd-step-title">测试并开启同步</div>
    <div class="gd-step-body">点击测试连接通过后保存即可。目录不存在时锁匣会自动帮你建好；另一台设备填写完全相同的地址和主密码，就能双向同步。</div>
  </div>
</div>

### 其他支持的私有云与家庭 NAS

| 服务类型 | 说明 |
| --- | --- |
| **Nextcloud / ownCloud** | 自建私有云或托管服务，填入标准 HTTPS WebDAV 地址即可 |
| **家庭 NAS** | 群晖、飞牛、威联通、Alist 等开启 HTTPS WebDAV 后均可直连 |

### 日常同步细节
- **断网照常改**：出门没信号时照常添加或修改密码，恢复网络后会自动静默补传。
- **双端同时改也不覆盖（条目级智能合并）**：手机和电脑离线时修改了不同条目会自动智能融合；若并发修改同一条目，会自动保留旧密码进历史记录并弹出可视化冲突选择页，不会悄悄丢数据。
- **仅允许加密传输**：为了防止密码在传输途中泄露，同步强制使用加密的 HTTPS 连接。

## 方式二：离线导出与从其他软件搬家

如果你不想连任何网盘，也可以完全离线在设备间迁移，或把旧密码一键导入锁匣：

| 文件格式 | 适用场景 | 说明 |
| --- | --- | --- |
| **锁匣加密备份 (`.json`)** | 锁匣手机/电脑互导、换机备份 | 完整保留所有账号、银行卡、文件夹和独立两步验证码（自动跳过回收站） |
| **KeePass 数据库 (`.kdbx`)** | 与 KeePass 生态互通或迁出 | 支持双向导入导出，导入支持「仅密码 / 密码 + Keyfile 密钥文件 / 仅密钥文件」解锁 |
| **浏览器 / 密码管理器 (`.csv` / `.json`)** | 从旧工具搬家到锁匣 | 支持 Chrome、Edge、Safari、Firefox、Bitwarden、1Password 与 LastPass 导出文件，导入前可预览新增与重复条数 |
| **2FA 验证器批量导入** | 一次性迁移两步验证码 | 支持扫描 Google Authenticator 迁移二维码（`otpauth-migration://`），以及导入 Aegis JSON、2FAS（`.2fas` / `.json`）、Ente Auth / FreeOTP+（`.txt`），支持勾选预览与自动去重 |

::: info 导入时不会重复乱套
应用内自带三步导入引导：导入前会自动识别已有的重复条目，你可以自由选择「跳过重复项」「全部合并」或「完全覆盖」。所有解析都在手机本地离线完成，用完自动清理临时文件。
:::
