# Diagnóstico de HALs de vendor y pstore/ramoops (no son bugs del kernel)

Este documento separa los problemas de integración **vendor/ROM** observados en
LG V50 (`flashlmdd`, LineageOS 22.2, Android 15) de los cambios de PityKernel.
Ninguno de estos fallos se debe a `simple_lmk.c`, al tuning VM/zram ni al
parcheo de GPU/KCAL del kernel.

Evidencia recogida del dispositivo (logs del `2026-12-16`):

## 1. Bluetooth: `vendor.bluetooth-1-0-qti` / `IBluetoothHci/default`

- `dmesg` muestra el servicio de init `vendor.bluetooth-1-0-qti` arrancando y
  muriendo/reiniciándose:
  `init: starting service 'vendor.bluetooth-1-0-qti'...`
- `servicemanager` reporta:
  `Could not find android.hardware.bluetooth.IBluetoothHci/default in the
  VINTF manifest. No alternative instances declared in VINTF.`

**Causa:** desalineación VINTF entre el manifiesto de interfaz del vendor
(imagen `vendor` de LG/flashlmdd) y la matriz de compatibilidad esperada por
el framework Android 15 / LineageOS 22.2. Falta la declaración
`android.hardware.bluetooth.IBluetoothHci/default` en el VINTF del vendor (o
el servicio legacy `vendor.bluetooth-1-0-qti` no expone la instancia HIDL/AIDL
que pide el framework).

**No es un bug del kernel.** Se corrige en la imagen `vendor` / manifiestos
VINTF de la ROM (o usando el vendor correcto para esa build de LineageOS), no
en `boot.img` ni en la configuración de memoria.

## 2. Huella digital: crash en `Session::Session`

- `logcat -b crash` muestra un SIGSEGV (`null pointer dereference`, fault
  addr `0xc0`) en:
  `/vendor/bin/hw/android.hardware.biometrics.fingerprint-service.lineage`
  dentro de:
  `aidl::android::hardware::biometrics::fingerprint::Session::Session(...)`
  al crear la sesión (`Fingerprint::createSession`).

**Causa:** fallo del servicio de fingerprint de Lineage/vendor al inicializar
una sesión con el HAL/dispositivo de huella del V50 (servicio vendor-side; el
kernel solo expone el driver/TEE y la interacción entra por el HAL).

**No es un bug del kernel de PityKernel.** Hay que revisar el servicio
`fingerprint-service.lineage` / vendor fingerprint HAL y su empaquetado en la
ROM (build de 2026-06-08), no el scheduler ni Simple LMK.

## 3. Cámara: `camera.provider@2.4-service_64`

- `logcat -b crash` muestra SIGSEGV en
  `/vendor/bin/hw/android.hardware.camera.provider@2.4-service_64` y en
  `com.qti.chi.override.so` (`UsecaseTorch::Initialize` →
  `CHIBufferManager::Destroy/FreeBuffers`, `pthread_mutex_lock` con puntero
  nulo) durante `setTorchMode` del proveedor legacy `@2.4`.

**Causa:** combinación del `camera.provider@2.4` legacy de Qualcomm/LG con el
framework Android 15 y los streams de antorcha; es una caída dentro de las
librerías propietarias de cámara del vendor (`camera.msmnile.so`,
`com.qti.chi.override.so`).

**No es un bug del kernel de PityKernel.** Es integración de la HAL de cámara
vendor/ROM.

## 4. pstore / ramoops en Device Tree

- `/sys/fs/pstore/` aparecía vacío (`total 0`) pese a que el kernel compila
  `CONFIG_PSTORE=y`, `CONFIG_PSTORE_CONSOLE=y`, `CONFIG_PSTORE_PMSG=y` y
  `CONFIG_PSTORE_RAM=y`.
- En el DT de flash:
  `arch/arm64/boot/dts/lge/sm8150-flash/sm8150-flash_common/sm8150-flash_common.dtsi`
  hay un nodo `ramoops` bajo `&soc` con `mem-address = <0xb0000000>` y
  `mem-size = <0x280000>`, y en `&reserved_memory` un
  `ramoops_region@b0000000` con `compatible = "removed-dma-pool"; no-map;`.
  La región reservada no está marcada con el binding `ramoops` / la propiedad
  que espera el driver en esta base CAF 4.14, por lo que el dispositivo
  `ramoops` no queda operativo y no se persisten logs de panic/oops en pstore.

**Causa:** reserva/definición del nodo `ramoops` en DT (y binding usado por el
driver `pstore/ramoops` de 4.14), no `simple_lmk` ni los cambios de memoria.
Se trata como trabajo aparte de DT/ramoops; no mezclar con regresiones del
kernel.

---

### Resumen para el reporte de bugs

| Síntoma | Ámbito | ¿Bug del kernel PityKernel? |
|---|---|---|
| Bluetooth `IBluetoothHci/default` ausente en VINTF | Vendor/ROM VINTF | No |
| Fingerprint `Session::Session` SIGSEGV | Servicio/HAL vendor fingerprint | No |
| `camera.provider@2.4` SIGSEGV en torch | HAL cámara vendor legacy | No |
| pstore vacío / ramoops no persiste | DT reserved-memory / ramoops | No |
