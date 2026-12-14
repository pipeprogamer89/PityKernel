#!/system/bin/sh
# PityKernel - ajustes de memoria y governor al arrancar (Magisk service.d)
#
# El kernel ya trae lo pesado compilado dentro:
#   LZ4 / LZ4HC / ZSTD  -> zram (lz4 es el default del kernel)
#   PSI                 -> /proc/pressure/{cpu,io,memory}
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
