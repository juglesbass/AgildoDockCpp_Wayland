#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Executa um binário de teste dentro de uma sessão KWin Wayland isolada (--virtual).
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "Uso: $0 <comando-de-teste> [args...]" >&2
    exit 2
fi

if ! command -v kwin_wayland >/dev/null 2>&1 || ! command -v dbus-run-session >/dev/null 2>&1; then
    echo "SKIP: kwin_wayland ou dbus-run-session não encontrado no PATH." >&2
    exit 77
fi

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/agildodock-kwin-test.XXXXXX")"
cleanup() {
    if [[ -d "${TMP_ROOT}/runtime/gvfs" ]] && command -v fusermount3 >/dev/null 2>&1; then
        fusermount3 -uz "${TMP_ROOT}/runtime/gvfs" 2>/dev/null || true
    fi
    rm -rf "${TMP_ROOT}" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "${TMP_ROOT}/runtime" "${TMP_ROOT}/config" "${TMP_ROOT}/data"
chmod 700 "${TMP_ROOT}/runtime"

EXIT_FILE="${TMP_ROOT}/exit_code"
SESSION_SCRIPT="${TMP_ROOT}/session.sh"
CMD_ARGS_FILE="${TMP_ROOT}/cmd_args"

printf '%s\0' "$@" > "${CMD_ARGS_FILE}"

cat > "${SESSION_SCRIPT}" <<EOF
#!/usr/bin/env bash
set -uo pipefail
mapfile -d '' -t TEST_CMD < "${CMD_ARGS_FILE}"
"\${TEST_CMD[@]}"
rc=\$?
printf '%s\n' "\${rc}" > "${EXIT_FILE}"
exit "\${rc}"
EOF
chmod +x "${SESSION_SCRIPT}"

export XDG_RUNTIME_DIR="${TMP_ROOT}/runtime"
export XDG_CONFIG_HOME="${TMP_ROOT}/config"
export XDG_DATA_HOME="${TMP_ROOT}/data"
export QT_QPA_PLATFORM="wayland"
export GVFS_DISABLE_FUSE=1
export KWIN_WAYLAND_NO_PERMISSION_CHECKS=1
export LC_ALL="C.UTF-8"
export LANG="C.UTF-8"
export QT_FORCE_STDERR_LOGGING=1
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE QT_WAYLAND_SHELL_INTEGRATION XDG_SESSION_TYPE KDE_FULL_SESSION XDG_CURRENT_DESKTOP

set +e
dbus-run-session -- kwin_wayland \
    --virtual \
    --no-lockscreen \
    --no-global-shortcuts \
    --no-kactivities \
    --width 1280 \
    --height 720 \
    --exit-with-session "${SESSION_SCRIPT}"
kwin_rc=$?
set -e

if [[ -f "${EXIT_FILE}" ]]; then
    read -r test_rc < "${EXIT_FILE}" || test_rc="${kwin_rc:-1}"
    exit "${test_rc:-0}"
fi

exit "${kwin_rc:-1}"
