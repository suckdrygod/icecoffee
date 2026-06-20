#!/usr/bin/env bash
# shellcheck shell=bash
set -Eeuo pipefail

[ "$(id -u)" -eq 0 ] || {
  echo "请使用 root 用户执行。"
  exit 1
}

PAM_FILE="/etc/pam.d/sshd"

PAM_BACKUP="${PAM_FILE}.bak.before-uninstall.$(date +%Y%m%d-%H%M%S)"
cp -a "$PAM_FILE" "$PAM_BACKUP"

sed -i \
  -e '/^# SSH-LOGIN-ALERT-BEGIN$/,/^# SSH-LOGIN-ALERT-END$/d' \
  -e '/^# SSH-LOGIN-EMAIL-BEGIN$/,/^# SSH-LOGIN-EMAIL-END$/d' \
  -e '\|pam_exec\.so.*ssh-login-alert-pam\.sh|d' \
  -e '\|pam_exec\.so.*ssh-login-email-pam\.sh|d' \
  "$PAM_FILE"

rm -f \
  /usr/local/sbin/ssh-login-alert-send.sh \
  /usr/local/sbin/ssh-login-alert-pam.sh \
  /root/install-ssh-login-alert.sh \
  /root/uninstall-ssh-login-alert.sh

rm -rf /etc/ssh-login-alert
rm -f /var/log/ssh-login-alert.log

echo "已卸载 SSH 登录通知。"
echo "PAM 备份文件：$PAM_BACKUP"
echo "注意：未卸载 msmtp，也未自动删除 /etc/msmtprc，以免影响其他邮件用途。"
