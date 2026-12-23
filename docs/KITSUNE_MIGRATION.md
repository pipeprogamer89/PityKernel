# Limpieza de Kitsune Mask y flash de PityKernel v1.3 con KernelSU-Next

El conflicto ocurre porque un `boot.img` parcheado por Magisk/Kitsune lleva en
el ramdisk un `/init` (`magiskinit`), `.backup/` y `overlay.d/`. Cualquier
empaquetado que reutilice ese ramdisk (AnyKernel3 o un repack crudo con
`TEMPLATE=/ruta/boot_patched.img`) arrastra Kitsune y pelea con KernelSU-Next.

PityKernel v1.3 evita esto de tres formas:

1. `packaging/mkboot.sh` sanitiza el ramdisk del `TEMPLATE`: restaura
   `.backup/init` como `/init`, elimina `.backup/` y `overlay.d/` (más lo listado
   en `.backup/.rmlist`) y falla si queda cualquier marca `magisk`/`kitsune`.
2. El `boot.img` del zip final se generó desde un template limpio (el `boot.img`
   stock de la ROM, con el mismo ramdisk que `boot_b_current.img`) y se verificó
   que `/init -> /system/bin/init` sin restos de Magisk/Kitsune.
3. `packaging/update-binary` y `packaging/99pitykernel.sh` borran restos
   persistidos en `/data/adb` (`magisk`, `magisk.db*`, `.magisk`, `magisk32/64`,
   `magiskinit`, `stub.apk`) sin tocar `/data/adb/ksu`, `/data/adb/modules`,
   `/data/adb/pitymanager`, `/data/adb/service.d` ni
   `/data/adb/post-fs-data.d`.

## Pasos recomendados (slot activo actual: `_b`)

1. **Backup y boot limpio**: no hace falta flashear un boot intermedio; el zip
   v1.3 escribe el `boot` activo con header intacto (el `os_version` de la ROM
   Android 16 / LineageOS 23.2) y ramdisk stock limpio, verificando sha256. Aun así conviene
   guardar el backup que hace el propio instalador en
   `/sdcard/boot_backup-pity-<timestamp>.img` (o `/data/local/tmp/...`).

2. **Flashear desde LineageOS recovery**:

   ```bash
   adb reboot recovery
   # En recovery: Apply update -> Apply from ADB
   adb sideload packaging/PityKernel-4.14.357-openela-PityKernel+-flashlmdd-v1.3.zip
   ```

3. **Limpiar Kitsune (app + restos)**. Si `/data` estaba montado durante el
   recovery, el instalador ya borró los archivos de `/data/adb/magisk*`. Tras
   arrancar, abre KernelSU-Next y concede root; luego:

   ```bash
   adb shell pm uninstall io.github.huskydg.magisk   # Kitsune Mask
   adb shell su -c 'for p in /data/adb/magisk /data/adb/.magisk \
     /data/adb/magisk.img /data/adb/magisk.db /data/adb/magisk.db-* \
     /data/adb/magisk32 /data/adb/magisk64 /data/adb/magiskinit \
     /data/adb/stub.apk; do [ -e "$p" ] && rm -rf "$p"; done; echo limpio'
   ```

   Si `ksud` no quedó en `/data/adb/ksud` (porque `/data` no estaba montado en
   recovery):

   ```bash
   adb shell su -c 'cp /data/local/tmp/ksud /data/adb/ksud && chmod 755 /data/adb/ksud'
   ```

   `99pitykernel.sh` también repite la limpieza en cada arranque.

4. **Instalar/actualizar los APKs** (el zip deja ambos en `/sdcard` y
   `/data/local/tmp` y un instalador one-shot en
   `/data/adb/service.d/99pitymanager-install.sh`):

   ```bash
   adb install -r packaging/PityKernelManager.apk
   adb install -r packaging/KernelSU-Next-manager.apk
   ```

   Usa el manager/ksud **UAPI 6** incluidos (v3.4.2-405); no actualices a
   UAPI 7.

5. **Verificación**:

   ```bash
   adb shell 'uname -r; getprop ro.boot.slot_suffix'
   adb shell 'su -c id'
   adb shell 'su -c "cat /proc/sys/vm/watermark_scale_factor /proc/sys/vm/page-cluster /proc/sys/vm/swappiness"'
   adb shell 'su -c "grep -E \"MemTotal|MemAvailable|SwapTotal|SwapFree\" /proc/meminfo; cat /proc/swaps"'
   adb shell 'su -c "cat /proc/vmstat" | grep -E "pgscan|pgsteal|pswpin|pswpout"'
   adb shell 'su -c "dmesg" | grep -i -E "simple_lmk|lowmemorykiller|ksu"'
   adb shell 'ls -la /data/adb /data/adb/ksu /data/adb/modules /data/adb/pitymanager'
   adb shell 'mount | grep -i -E "magisk|kitsune"'
   adb shell 'logcat -b crash -d | tail -100'
   adb shell 'su -c "ls -la /data/system/dropbox /sys/fs/pstore"'
   ```

   Valores esperados: `watermark_scale_factor=100`, `page-cluster=2`,
   `swappiness=100`; `/proc/pressure/memory` no existe (PSI deshabilitado);
   sin montajes ni procesos de Magisk/Kitsune; `uname -r` con `PityKernel`;
   `/sys/kernel/ksu` presente y `su -c id` con `uid=0`.

## Restaurar un boot limpio sin PityKernel (opcional)

Para volver al kernel stock con ramdisk limpio:

- Usa el `boot.img` stock de tu ROM LineageOS 23.2 (extraído del zip de la ROM)
  y flasheálo por recovery/fastboot, **o**
- Genera uno con `mkboot.sh` (que ahora sanitiza el ramdisk) usando el backup
  stock como template:

  ```bash
  TEMPLATE=/ruta/boot_stock.img \
  MKBOOTIMG=/ruta/mkbootimg.py \
  packaging/mkboot.sh \
    --stock-kernel --out boot_stock_clean.img
  ```

  Verifica con `unzip`/`magiskboot` que no aparezcan `magiskinit`, `.backup` ni
  `overlay.d` antes de flashear.
