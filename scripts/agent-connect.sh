#!/usr/bin/env bash
# Agent 侧连接脚本（参数化，无任何个人默认值）。
#
# 用法：
#   AGENT_SSH_USER=<Windows用户名> AGENT_SSH_HOST=<tailnet地址> \
#     ./agent-connect.sh "hostname; whoami"
#
# 可选环境变量：
#   AGENT_SSH_KEY            私钥路径，默认 ~/.ssh/id_ed25519
#                           （必须显式 -i：某些 Agent 环境 HOME 不是私钥目录，
#                             不带私钥会表现为“认证被拒”，易误判为本地问题）
#   AGENT_SSH_PROXY_COMMAND  出站需经代理时注入的 ProxyCommand（按你的环境填写）
set -euo pipefail

: "${AGENT_SSH_USER:?请设置 AGENT_SSH_USER（Windows 用户名）}"
: "${AGENT_SSH_HOST:?请设置 AGENT_SSH_HOST（本地电脑的 Tailscale 地址）}"
KEY="${AGENT_SSH_KEY:-$HOME/.ssh/id_ed25519}"

args=(-i "$KEY" -o IdentitiesOnly=yes -o ConnectTimeout=15)
if [[ -n "${AGENT_SSH_PROXY_COMMAND:-}" ]]; then
  args+=(-o "ProxyCommand=$AGENT_SSH_PROXY_COMMAND")
fi

exec ssh "${args[@]}" "$AGENT_SSH_USER@$AGENT_SSH_HOST" "$@"
