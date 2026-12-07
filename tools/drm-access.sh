#!/bin/sh
# drm-access.sh - give a user the GPU's DRM nodes (/dev/dri/card*, renderD*), FreeBSD or Linux.
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   tools/drm-access.sh [--revoke] [USER]     (USER: default invoice)
#
# The nodes belong to the group "video" (FreeBSD's drm-kmod; most Linux
# distributions) or "render"; the script adds USER to the group that owns
# the render node, or with --revoke takes it out. It needs root: run by
# another user it runs itself again through sudo or doas.
#
# A process keeps the groups it started with: after a change, USER's
# running processes (a shell, an MCP server) must start again to see it.
set -eu

if [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then exec sudo sh "$0" "$@"; fi
    if command -v doas >/dev/null 2>&1; then exec doas sh "$0" "$@"; fi
    echo "drm-access: needs root (no sudo or doas)" >&2; exit 1
fi

revoke=0
if [ "${1:-}" = "--revoke" ]; then revoke=1; shift; fi
user=${1:-invoice}

id "$user" >/dev/null 2>&1 || { echo "drm-access: no user $user" >&2; exit 1; }

node=""
for n in /dev/dri/renderD* /dev/drm/1[0-9][0-9]; do
    [ -e "$n" ] && { node=$n; break; }
done
[ -n "$node" ] || { echo "drm-access: no render node (is the GPU's DRM driver loaded? FreeBSD: kldload i915kms)" >&2; exit 1; }
real=$(realpath "$node")
group=$(stat -f %Sg "$real" 2>/dev/null || stat -c %G "$real")
echo "drm-access: $node -> $real, group $group"
[ "$group" != "root" ] && [ "$group" != "wheel" ] || {
    echo "drm-access: the node's group is $group: refusing to add $user to it" >&2; exit 1; }

case "$(uname -s)" in
    FreeBSD)
        if [ "$revoke" = 1 ]; then
            members=$(pw groupshow "$group" | cut -d: -f4 | tr ',' '\n' | grep -vx "$user" | paste -sd, -)
            pw groupmod "$group" -M "$members"
        else
            pw groupmod "$group" -m "$user"
        fi ;;
    Linux)
        if [ "$revoke" = 1 ]; then gpasswd -d "$user" "$group"; else usermod -aG "$group" "$user"; fi ;;
    *) echo "drm-access: $(uname -s) not handled" >&2; exit 1 ;;
esac

echo "drm-access: $group now: $(getent group "$group" 2>/dev/null || pw groupshow "$group")"
echo "drm-access: restart $user's processes (its shell, the MCP server) to take the change"
