#!/system/bin/sh
# PityKernel Manager - instalación automática tras el primer arranque.
# El zip lo deja en /data/adb/service.d; si el APK ya está instalado, no hace nada.

LOG=/data/local/tmp/pitymanager-install.log
APK=/data/local/tmp/PityKernelManager.apk
[ -f "$APK" ] || APK=/sdcard/PityKernelManager.apk
[ -f "$APK" ] || exit 0

# esperar a que el package manager responda (late_start service)
i=0
while [ "$i" -lt 30 ]; do
	pm path android >/dev/null 2>&1 && break
	sleep 2
	i=$((i + 1))
done

if pm list packages 2>/dev/null | grep -q '^package:com.pitykernel.manager$'; then
	exit 0
fi

if pm install -r -g "$APK" >> "$LOG" 2>&1; then
	rm -f /data/adb/service.d/99pitymanager-install.sh
fi
