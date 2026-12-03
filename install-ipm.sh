#!/bin/sh
# Install a local application archive into the SCO edition used by this project.
# 将本地应用归档安装到独立的 SCO 环境。
set -eu
if [ "$#" -gt 1 ]; then echo "Usage: $0 [local-package.tgz]" >&2; exit 2; fi
archive=${1:-}
if [ -n "$archive" ]; then
    [ -f "$archive" ] || { echo "Package not found: $archive" >&2; exit 2; }
    case "$archive" in /*) ;; *) archive="$PWD/$archive" ;; esac
fi
cd "$(dirname "$0")"
export COMPOSE_PROJECT_NAME=${COMPOSE_PROJECT_NAME:-basket-rescue-ipm-120}
export BASKET_RESCUE_WEB_PORT=${BASKET_RESCUE_WEB_PORT:-52903}
if [ "$COMPOSE_PROJECT_NAME" = basket-rescue ]; then
    echo "Choose a separate COMPOSE_PROJECT_NAME for the IPM installation." >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Apply the same platform and mount configuration to startup, installation and sample loading.
# 启动、安装和装载样例共用同一套架构与卷配置，避免读取宿主机的源码和样例。
case "${BASKET_IPM_PLATFORM:-native}" in
    native|linux/amd64) ;;
    *) echo "BASKET_IPM_PLATFORM must be native or linux/amd64" >&2; exit 2 ;;
esac
compose() {
    if [ "${BASKET_IPM_PLATFORM:-native}" = linux/amd64 ]; then
        set -- -f compose.ipm-amd64.yaml "$@"
    fi
    docker compose -f compose.yaml -f compose.ipm.yaml "$@"
}
compose up -d
attempt=0
until compose exec -T sco iris session IRIS -U SC <<'COS' 2>/dev/null | grep -qx BR_SCO_READY
 if ##class(%Dictionary.CompiledClass).%ExistsId("SC.Data.SalesOrder") { write !,"BR_SCO_READY",! }
 halt
COS
do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 90 ]; then compose logs --tail=30 sco >&2; exit 1; fi
    sleep 2
done

# The SCO image records IPM 0.10.7 metadata. Match that version when bootstrapping its CLI.
# 镜像中的 IPM 元数据版本为 0.10.7，首次引导须校验同版本的官方安装包。
if ! compose exec -T sco iris session IRIS -U %SYS <<'COS' | grep -qx BR_CLI_READY
 if ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.CLI") { write !,"BR_CLI_READY",! }
 halt
COS
then
    source=${BASKET_IPM_BOOTSTRAP:-}
    if [ -z "$source" ]; then
        source="$work/zpm-0.10.7.xml"
        curl -fL --retry 2 https://github.com/intersystems/ipm/releases/download/v0.10.7/zpm-0.10.7.xml -o "$source"
    fi
    python3 - "$source" <<'PY'
import hashlib
import sys
from pathlib import Path

expected = "e04fbd077e179a39d55518292e949f95359d64f298467a559c105f9e07fa45af"
if hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest() != expected:
    sys.exit("IPM 0.10.7 bootstrap SHA-256 mismatch")
PY
    compose cp "$source" sco:/tmp/basket-zpm-0.10.7.xml
    compose exec -T sco iris session IRIS -U %SYS >"$work/bootstrap.log" <<'COS'
 set sc=$system.OBJ.Load("/tmp/basket-zpm-0.10.7.xml","ck")
 if $system.Status.IsError(sc) { do $system.Status.DisplayError(sc) halt }
 write !,"BR_CLI_READY",!
 halt
COS
    grep -qx BR_CLI_READY "$work/bootstrap.log" || { tail -40 "$work/bootstrap.log" >&2; exit 1; }
fi
compose exec -T sco iris session IRIS -U %SYS <<'COS'
 zpm "enable -ns SC -map -local-only -q":1:1
COS

if [ -z "$archive" ]; then
    archive="$work/basket-rescue.tgz"
    python3 package-ipm.py "$archive"
fi
compose cp "$archive" sco:/tmp/basket-rescue.tgz
compose exec -T sco iris session IRIS -U SC <<'COS'
 zpm "load /tmp/basket-rescue.tgz":1:1
COS

# Seed the same inputs as start.sh. Replaying the allocation retains its original event record.
# 装载与源码演示相同的数据；重复导入分配事件会沿用已保存的回执。
compose exec -T sco iris session IRIS -U SC >"$work/demo.log" <<'COS'
 try { do ##class(BasketRescue.Install).LoadSample() write !,"BR_IPM_DEMO_OK",! } catch error { write !,error.DisplayString(),! }
 halt
COS
cat "$work/demo.log"
grep -qx BR_IPM_DEMO_OK "$work/demo.log"
echo "http://127.0.0.1:${BASKET_RESCUE_WEB_PORT}/basket-rescue/"
