#!/system/bin/sh
# PityKernel - ajustes de memoria y governor al arrancar (Magisk service.d)
#
# El kernel ya trae lo pesado compilado dentro:
#   LZ4 / LZ4HC / ZSTD  -> zram (lz4 es el default del kernel)
#   Simple LMK          -> mata por oom_score_adj (reemplaza al LMK viejo)
#   CASS + KernelSU + tri-cluster + boosts
#   DEBUG_INFO / PAGE_OWNER / SCHEDSTATS / IOMMU_DEBUG / IPC_LOGGING apagados
# Aquí sólo se tocan parámetros en caliente, todo con guardas: si un nodo no
# existe o no es escribible, se ignora. No puede dejar el equipo sin bootear.

log() { echo "pitykernel: $*" > /dev/kmsg 2>/dev/null; }

# ---------------------------------------------------------------- memoria ---
# 6 GB + zram: swapear temprano evita que el LMK mate apps en segundo plano.
echo 100 > /proc/sys/vm/swappiness 2>/dev/null
# Despertar kswapd antes: menos stalls con zram.
echo 200 > /proc/sys/vm/watermark_scale_factor 2>/dev/null
# Sin readahead de swap: leer de zram ya es barato.
echo 0 > /proc/sys/vm/page-cluster 2>/dev/null

# ---------------------------------------------------------------- zram ------
# lz4 ya es el default del kernel; esto cubre el caso de que algo lo cambie.
# Para más ratio en vez de menos CPU:  echo zstd > /sys/block/zram0/comp_algorithm
for z in /sys/block/zram*/comp_algorithm; do
	[ -w "$z" ] || continue
	grep -q lz4 "$z" || continue
	echo lz4 > "$z" 2>/dev/null
done

log "memoria: swappiness=100 watermark=200 page-cluster=0 zram=lz4"

# -------------------------------------------------------------- governor ----
# perfd (HAL de Qualcomm) configura schedutil con subida rápida (up=500us) y
# bajada de 20/10/5 ms por cluster. Esa subida rápida es la que da fluidez, así
# que NO se toca. Sólo se alarga la bajada para no caer de frecuencia entre
# frames: menos micro-stutter a costa de un poco de consumo.
sleep 25
for p in /sys/devices/system/cpu/cpufreq/policy*/schedutil; do
	[ -w "$p/down_rate_limit_us" ] && echo 30000 > "$p/down_rate_limit_us" 2>/dev/null
done
log "schedutil: down_rate_limit_us=30000 (up sin tocar: lo maneja perfd)"

# ------------------------------------------------------ PityKernel v1.1 ------
# Dynamic Fsync: APAGADO a propósito. Encendido acelera escrituras pero puede
# perder datos si el equipo se apaga de golpe; se activa desde el Manager.
[ -w /sys/kernel/dyn_fsync/dyn_fsync_active ] && echo 0 > /sys/kernel/dyn_fsync/dyn_fsync_active 2>/dev/null

# Adrenoboost: 0 = comportamiento stock. 1..3 sesga la GPU a mas frecuencia
# solo mientras esta ocupada. Se sube desde el Manager si hace falta.
[ -w /sys/module/governor_msm_adreno_tz/parameters/adrenoboost ] && echo 0 > /sys/module/governor_msm_adreno_tz/parameters/adrenoboost 2>/dev/null

# Wakelock blocker: lista de usuario vacia (no bloquea nada por defecto).
# El Manager permite bloquear los wakelocks de scan de WiFi.
if [ -w /sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker ]; then
	cur=$(cat /sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker 2>/dev/null)
	[ -n "$cur" ] || echo none > /sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker 2>/dev/null
fi

log "v1.1: ksu=$(ls -d /sys/kernel/ksu 2>/dev/null || echo no) dyn_fsync=$(cat /sys/kernel/dyn_fsync/dyn_fsync_active 2>/dev/null) tricluster=$(cat /sys/kernel/tricluster/prime 2>/dev/null)"
