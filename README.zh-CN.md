# SSH Login Alert

Linux 服务器 SSH 成功登录后，自动发送美化通知到邮箱，或同时发送到 Telegram。

## 特性

- 支持 **仅邮箱** 与 **邮箱 + Telegram** 两种模式。
- 仅在 SSH 成功建立会话时通知，不对失败登录、`sudo`、本机控制台登录刷屏。
- Telegram 使用 HTML 加粗与代码框样式。
- 邮箱使用 HTML 卡片样式，同时包含纯文本备用内容。
- 支持 SMTP SSL/TLS（常见 465）与 STARTTLS（常见 587）。
- 自动备份 `/etc/pam.d/sshd` 和已有 `/etc/msmtprc`。

## 安装

```bash
curl -fsSL -o install-ssh-login-alert.sh \
  https://raw.githubusercontent.com/<你的GitHub用户名>/<仓库名>/main/install-ssh-login-alert.sh
chmod +x install-ssh-login-alert.sh
sudo ./install-ssh-login-alert.sh
```

安装期间全部输入会明文显示。请不要截图，也不要将 SMTP 授权码、Telegram Bot Token 或 Chat ID 发给他人。

### 选择通知方式

- `1`：仅邮箱通知。国内服务器建议使用这个模式。
- `2`：邮箱 + Telegram。服务器必须能访问 `api.telegram.org`。

## QQ 邮箱参考

| 项目 | 填写内容 |
| --- | --- |
| SMTP 服务器 | `smtp.qq.com` |
| 端口 | `465` |
| 加密方式 | `1`（SSL/TLS） |
| SMTP 用户名 | 完整 QQ 邮箱地址 |
| SMTP 密码 | QQ 邮箱生成的 SMTP 授权码，不是 QQ 登录密码 |

请先在 QQ 邮箱网页开启 SMTP/IMAP 服务，并生成授权码。

## 测试与日志

安装脚本会先发送一条测试通知。确认收件成功后，它才会写入 SSH 登录触发规则。

查看日志：

```bash
tail -n 100 /var/log/ssh-login-alert.log
```

手动测试：

```bash
/usr/local/sbin/ssh-login-alert-send.sh root 127.0.0.1 manual-test "手动测试通知"
```

## 卸载

```bash
curl -fsSL -o uninstall-ssh-login-alert.sh \
  https://raw.githubusercontent.com/<你的GitHub用户名>/<仓库名>/main/uninstall-ssh-login-alert.sh
chmod +x uninstall-ssh-login-alert.sh
sudo ./uninstall-ssh-login-alert.sh
```

卸载脚本不会卸载 `msmtp`，也不会自动删除 `/etc/msmtprc`，避免影响其他邮件用途。

## 安全说明

- 配置文件位于 `/etc/ssh-login-alert`，权限设置为 `600`。
- 不要把该目录、`/etc/msmtprc`、终端截图、安装记录提交到 GitHub。
- 使用 Telegram 时，建议将机器人限制在你自己的私聊或受控群组中。

## License

MIT
