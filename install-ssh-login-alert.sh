#!/usr/bin/env bash
# shellcheck shell=bash
# SSH Login Alert - Email / Telegram unified notification installer
# Version: 1.0.0
set -Eeuo pipefail

[ "$(id -u)" -eq 0 ] || {
  echo "请使用 root 用户执行。"
  exit 1
}

ALERT_DIR="/etc/ssh-login-alert"
PAM_FILE="/etc/pam.d/sshd"
SENDER="/usr/local/sbin/ssh-login-alert-send.sh"
HOOK="/usr/local/sbin/ssh-login-alert-pam.sh"
LOG_FILE="/var/log/ssh-login-alert.log"
MSMTP_FILE="/etc/msmtprc"

cleanup_old_pam_rule() {
  sed -i \
    -e '/^# SSH-LOGIN-ALERT-BEGIN$/,/^# SSH-LOGIN-ALERT-END$/d' \
    -e '/^# SSH-LOGIN-EMAIL-BEGIN$/,/^# SSH-LOGIN-EMAIL-END$/d' \
    -e '\|pam_exec\.so.*ssh-login-alert-pam\.sh|d' \
    -e '\|pam_exec\.so.*ssh-login-email-pam\.sh|d' \
    "$PAM_FILE"
}

echo "========================================"
echo " SSH 登录 邮箱 / Telegram 通知安装"
echo "========================================"
echo
echo "请选择通知方式："
echo "1) 仅邮箱通知（国内服务器推荐）"
echo "2) 邮箱 + Telegram 通知（海外服务器推荐）"
read -rp "请选择 [1]： " NOTIFY_MODE
NOTIFY_MODE="${NOTIFY_MODE:-1}"

if [[ "$NOTIFY_MODE" != "1" && "$NOTIFY_MODE" != "2" ]]; then
  echo "错误：只能输入 1 或 2。"
  exit 1
fi

echo
echo "提示：SMTP 授权码请填写邮箱后台生成的授权码。"
echo "不要填写邮箱网页登录密码。"
echo
echo "注意：以下输入都会明文显示，请不要截图或发送终端截图。"
echo

read -rp "节点显示名称（例如：搬瓦工 Megabox，留空则自动读取主机名）： " SERVER_LABEL
read -rp "收件邮箱： " MAIL_TO
read -rp "SMTP 服务器（例如 smtp.qq.com）： " SMTP_HOST
read -rp "SMTP 端口 [465]： " SMTP_PORT
SMTP_PORT="${SMTP_PORT:-465}"

echo
echo "SMTP 加密方式："
echo "1) SSL/TLS，通常对应 465"
echo "2) STARTTLS，通常对应 587"
read -rp "请选择 [1]： " TLS_MODE
TLS_MODE="${TLS_MODE:-1}"

read -rp "发件邮箱： " MAIL_FROM
read -rp "SMTP 用户名（直接回车默认使用发件邮箱）： " SMTP_USER
SMTP_USER="${SMTP_USER:-$MAIL_FROM}"
read -rp "SMTP 授权码 / 应用专用密码： " SMTP_PASSWORD

TG_BOT_TOKEN=""
TG_CHAT_ID=""

if [[ "$NOTIFY_MODE" == "2" ]]; then
  echo
  echo "Telegram 配置："
  read -rp "Telegram Bot Token： " TG_BOT_TOKEN
  read -rp "Telegram Chat ID： " TG_CHAT_ID
fi

echo

if [[ -z "$MAIL_TO" || -z "$SMTP_HOST" || -z "$MAIL_FROM" || -z "$SMTP_USER" || -z "$SMTP_PASSWORD" ]]; then
  echo "错误：邮箱和 SMTP 信息均不能为空。"
  exit 1
fi

if [[ "$NOTIFY_MODE" == "2" && ( -z "$TG_BOT_TOKEN" || -z "$TG_CHAT_ID" ) ]]; then
  echo "错误：已选择 Telegram，但 Token 或 Chat ID 为空。"
  exit 1
fi

if [[ "$TLS_MODE" == "2" ]]; then
  TLS_STARTTLS="on"
else
  TLS_STARTTLS="off"
fi

export DEBIAN_FRONTEND=noninteractive

echo
echo "正在安装依赖……"
apt-get update
apt-get install -y curl msmtp-mta ca-certificates

install -d -m 700 "$ALERT_DIR"
touch "$LOG_FILE"
chmod 600 "$LOG_FILE"

printf '%s' "$NOTIFY_MODE" >"$ALERT_DIR/notify_mode"
printf '%s' "$SERVER_LABEL" >"$ALERT_DIR/server_label"
printf '%s' "$MAIL_TO" >"$ALERT_DIR/mail_to"
printf '%s' "$MAIL_FROM" >"$ALERT_DIR/mail_from"
printf '%s' "$SMTP_HOST" >"$ALERT_DIR/smtp_host"
printf '%s' "$SMTP_PORT" >"$ALERT_DIR/smtp_port"
printf '%s' "$SMTP_USER" >"$ALERT_DIR/smtp_user"
printf '%s' "$SMTP_PASSWORD" >"$ALERT_DIR/smtp_password"
printf '%s' "$TG_BOT_TOKEN" >"$ALERT_DIR/tg_bot_token"
printf '%s' "$TG_CHAT_ID" >"$ALERT_DIR/tg_chat_id"
chmod 600 "$ALERT_DIR"/*

if [ -f "$MSMTP_FILE" ]; then
  MSMTP_BACKUP="${MSMTP_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "$MSMTP_FILE" "$MSMTP_BACKUP"
else
  MSMTP_BACKUP="无（此前不存在 $MSMTP_FILE）"
fi

cat >"$MSMTP_FILE" <<EOF
# Managed by SSH Login Alert
# Backup of the previous config: $MSMTP_BACKUP

defaults
auth           on
tls            on
tls_starttls   $TLS_STARTTLS
tls_trust_file /etc/ssl/certs/ca-certificates.crt
logfile        $LOG_FILE

account sshalert
host           $SMTP_HOST
port           $SMTP_PORT
from           $MAIL_FROM
user           $SMTP_USER
passwordeval   "cat $ALERT_DIR/smtp_password"

account default : sshalert
EOF
chmod 600 "$MSMTP_FILE"

cat >"$SENDER" <<'EOF'
#!/usr/bin/env bash
# shellcheck shell=bash
set -u

ALERT_DIR="/etc/ssh-login-alert"
LOG_FILE="/var/log/ssh-login-alert.log"

read_cfg() {
  cat "$ALERT_DIR/$1" 2>/dev/null || true
}

escape_html() {
  local text="${1:-}"
  text="${text//&/\&amp;}"
  text="${text//</\&lt;}"
  text="${text//>/\&gt;}"
  text="${text//\"/\&quot;}"
  text="${text//\'/\&#39;}"
  printf '%s' "$text"
}

safe_header() {
  printf '%s' "${1:-}" | tr -d '\r\n'
}

NOTIFY_MODE="$(read_cfg notify_mode)"
SERVER_LABEL="$(read_cfg server_label)"
MAIL_TO="$(read_cfg mail_to)"
MAIL_FROM="$(read_cfg mail_from)"
TG_BOT_TOKEN="$(read_cfg tg_bot_token)"
TG_CHAT_ID="$(read_cfg tg_chat_id)"

NOTIFY_MODE="${NOTIFY_MODE:-1}"
LOGIN_USER="${1:-未知用户}"
REMOTE_IP="${2:-未知来源}"
LOGIN_TTY="${3:-未知终端}"
EVENT="${4:-SSH 登录成功}"

HOSTNAME_FULL="$(hostname -f 2>/dev/null || hostname)"
SERVER_NAME="${SERVER_LABEL:-$HOSTNAME_FULL}"
BJ_TIME="$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M:%S 北京时间')"

SERVER_NAME_HTML="$(escape_html "$SERVER_NAME")"
LOGIN_USER_HTML="$(escape_html "$LOGIN_USER")"
REMOTE_IP_HTML="$(escape_html "$REMOTE_IP")"
LOGIN_TTY_HTML="$(escape_html "$LOGIN_TTY")"
EVENT_HTML="$(escape_html "$EVENT")"
BJ_TIME_HTML="$(escape_html "$BJ_TIME")"

EMAIL_TEXT=$(cat <<MAIL
🔐 SSH 安全登录提醒
━━━━━━━━━━━━━━━━━━

🖥️ 节点名称：${SERVER_NAME}
📌 登录事件：${EVENT}

👤 登录账户：${LOGIN_USER}
🌐 来源地址：${REMOTE_IP}
💻 登录终端：${LOGIN_TTY}

🕒 登录时间：${BJ_TIME}

━━━━━━━━━━━━━━━━━━
✅ SSH 会话已成功建立
⚠️ 若非本人操作，请立即检查 SSH 密钥、用户权限与登录日志。
MAIL
)

TG_BODY=$(cat <<MAIL
<b>🔐 SSH 安全登录提醒</b>
━━━━━━━━━━━━━━━━━━

🖥️ <b>节点名称：</b><code>${SERVER_NAME_HTML}</code>
📌 <b>登录事件：</b>${EVENT_HTML}

👤 <b>登录账户：</b><code>${LOGIN_USER_HTML}</code>
🌐 <b>来源地址：</b><code>${REMOTE_IP_HTML}</code>
💻 <b>登录终端：</b><code>${LOGIN_TTY_HTML}</code>

🕒 <b>登录时间：</b><code>${BJ_TIME_HTML}</code>

━━━━━━━━━━━━━━━━━━
✅ <b>SSH 会话已成功建立</b>
⚠️ 若非本人操作，请立即检查 SSH 密钥、用户权限与登录日志。
MAIL
)

EMAIL_HTML=$(cat <<MAIL
<!doctype html>
<html lang="zh-CN">
<body style="margin:0;padding:24px;background:#f3f5f8;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','Microsoft YaHei',Arial,sans-serif;color:#1f2937;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
    <tr>
      <td align="center">
        <table role="presentation" width="620" cellspacing="0" cellpadding="0" border="0" style="max-width:620px;width:100%;background:#ffffff;border:1px solid #e5e7eb;border-radius:16px;overflow:hidden;">
          <tr>
            <td style="padding:25px 28px;background:#111827;">
              <div style="font-size:21px;font-weight:700;color:#ffffff;">🔐 SSH 安全登录提醒</div>
              <div style="margin-top:7px;font-size:13px;color:#d1d5db;">检测到服务器成功建立 SSH 会话</div>
            </td>
          </tr>
          <tr>
            <td style="padding:24px 28px 8px;">
              <div style="font-size:13px;font-weight:700;color:#6b7280;margin-bottom:8px;">🖥️ 节点名称</div>
              <div style="display:inline-block;padding:9px 12px;background:#f3f4f6;border-radius:8px;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:14px;color:#111827;">${SERVER_NAME_HTML}</div>
            </td>
          </tr>
          <tr>
            <td style="padding:12px 28px 24px;">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="border-collapse:collapse;">
                <tr><td style="padding:12px 0;border-bottom:1px solid #eef0f3;width:125px;color:#6b7280;font-size:14px;">📌 登录事件</td><td style="padding:12px 0;border-bottom:1px solid #eef0f3;color:#111827;font-size:14px;">${EVENT_HTML}</td></tr>
                <tr><td style="padding:12px 0;border-bottom:1px solid #eef0f3;color:#6b7280;font-size:14px;">👤 登录账户</td><td style="padding:12px 0;border-bottom:1px solid #eef0f3;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;color:#111827;font-size:14px;">${LOGIN_USER_HTML}</td></tr>
                <tr><td style="padding:12px 0;border-bottom:1px solid #eef0f3;color:#6b7280;font-size:14px;">🌐 来源地址</td><td style="padding:12px 0;border-bottom:1px solid #eef0f3;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;color:#111827;font-size:14px;">${REMOTE_IP_HTML}</td></tr>
                <tr><td style="padding:12px 0;border-bottom:1px solid #eef0f3;color:#6b7280;font-size:14px;">💻 登录终端</td><td style="padding:12px 0;border-bottom:1px solid #eef0f3;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;color:#111827;font-size:14px;">${LOGIN_TTY_HTML}</td></tr>
                <tr><td style="padding:12px 0;color:#6b7280;font-size:14px;">🕒 登录时间</td><td style="padding:12px 0;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;color:#111827;font-size:14px;">${BJ_TIME_HTML}</td></tr>
              </table>
            </td>
          </tr>
          <tr>
            <td style="padding:18px 28px;background:#ecfdf5;border-top:1px solid #d1fae5;">
              <div style="font-size:14px;font-weight:700;color:#047857;">✅ SSH 会话已成功建立</div>
              <div style="margin-top:7px;font-size:13px;line-height:1.7;color:#065f46;">若非本人操作，请立即检查 SSH 密钥、用户权限与登录日志。</div>
            </td>
          </tr>
          <tr>
            <td style="padding:15px 28px;background:#fafafa;border-top:1px solid #f0f0f0;"><div style="font-size:12px;color:#9ca3af;">本邮件由服务器 SSH 登录安全提醒自动发送。</div></td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
MAIL
)

SUBJECT="[SSH 安全提醒] $(safe_header "$SERVER_NAME") | $(safe_header "$LOGIN_USER")"

send_email() {
  local boundary="----SSHAlert-$(date +%s)-$$"
  {
    printf 'To: %s\r\n' "$MAIL_TO"
    printf 'From: %s\r\n' "$MAIL_FROM"
    printf 'Subject: %s\r\n' "$SUBJECT"
    printf 'MIME-Version: 1.0\r\n'
    printf 'Content-Type: multipart/alternative; boundary="%s"\r\n' "$boundary"
    printf '\r\n'
    printf -- '--%s\r\n' "$boundary"
    printf 'Content-Type: text/plain; charset=UTF-8\r\n'
    printf 'Content-Transfer-Encoding: 8bit\r\n\r\n'
    printf '%s\r\n\r\n' "$EMAIL_TEXT"
    printf -- '--%s\r\n' "$boundary"
    printf 'Content-Type: text/html; charset=UTF-8\r\n'
    printf 'Content-Transfer-Encoding: 8bit\r\n\r\n'
    printf '%s\r\n\r\n' "$EMAIL_HTML"
    printf -- '--%s--\r\n' "$boundary"
  } | /usr/bin/msmtp -a sshalert "$MAIL_TO"
}

send_telegram() {
  /usr/bin/curl -fsS \
    --connect-timeout 8 \
    --max-time 20 \
    -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TG_CHAT_ID}" \
    --data-urlencode "text=${TG_BODY}" \
    --data-urlencode "parse_mode=HTML" \
    --data-urlencode "disable_web_page_preview=true" \
    >/dev/null
}

EMAIL_OK=0
TG_OK=1

if send_email; then
  EMAIL_OK=1
else
  echo "[$(date '+%F %T')] 邮箱发送失败" >>"$LOG_FILE"
fi

if [[ "$NOTIFY_MODE" == "2" && -n "$TG_BOT_TOKEN" && -n "$TG_CHAT_ID" ]]; then
  TG_OK=0
  if send_telegram; then
    TG_OK=1
  else
    echo "[$(date '+%F %T')] Telegram 发送失败" >>"$LOG_FILE"
  fi
fi

if [[ "$EMAIL_OK" -eq 1 && "$TG_OK" -eq 1 ]]; then
  echo "[$(date '+%F %T')] 通知发送成功：${SERVER_NAME} / ${LOGIN_USER} / ${REMOTE_IP}" >>"$LOG_FILE"
  exit 0
fi

exit 1
EOF
chmod 700 "$SENDER"

cat >"$HOOK" <<'EOF'
#!/usr/bin/env bash
# shellcheck shell=bash
set -u

# 仅处理 SSH 成功建立会话；不通知 sudo、本机终端或登录失败。
if [[ "${PAM_SERVICE:-}" != "sshd" || "${PAM_TYPE:-}" != "open_session" ]]; then
  exit 0
fi

nohup /usr/local/sbin/ssh-login-alert-send.sh \
  "${PAM_USER:-未知用户}" \
  "${PAM_RHOST:-本地连接}" \
  "${PAM_TTY:-未知终端}" \
  "SSH 登录成功" \
  >>/var/log/ssh-login-alert.log 2>&1 &

exit 0
EOF
chmod 700 "$HOOK"

echo
echo "正在发送美化版测试通知，请稍等……"

if "$SENDER" "root" "127.0.0.1" "manual-test" "手动测试通知"; then
  PAM_BACKUP="${PAM_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "$PAM_FILE" "$PAM_BACKUP"
  cleanup_old_pam_rule

  cat >>"$PAM_FILE" <<'EOF'

# SSH-LOGIN-ALERT-BEGIN
# SSH 成功登录后异步发送邮箱 / Telegram 通知
session optional pam_exec.so quiet /usr/local/sbin/ssh-login-alert-pam.sh
# SSH-LOGIN-ALERT-END
EOF

  echo
  echo "========================================"
  echo "安装完成，美化版测试通知已发送。"
  echo
  if [[ "$NOTIFY_MODE" == "1" ]]; then
    echo "通知方式：仅邮箱"
  else
    echo "通知方式：邮箱 + Telegram"
  fi
  echo
  echo "节点名称：${SERVER_LABEL:-自动读取主机名}"
  echo "PAM 备份文件：$PAM_BACKUP"
  echo "msmtp 备份文件：$MSMTP_BACKUP"
  echo
  echo "请先确认测试邮件 / Telegram 通知是否收到。"
  echo "不要关闭当前 SSH 窗口。"
  echo "请新开一个 SSH 窗口重新登录测试。"
  echo
  echo "查看日志：tail -n 100 $LOG_FILE"
  echo "========================================"
else
  echo
  echo "测试通知发送失败，未写入 SSH 登录监控配置。"
  echo "查看日志：tail -n 100 $LOG_FILE"
fi
