package com.pitykernel.manager;

/** Presets de PityKernel para LG V50 (flashlmdd). */
public final class Presets {

    public static final String[] NAMES = {"Ahorro", "Diario Fluido", "Juego 675 MHz"};
    public static final String[] DESCRIPTIONS = {
            "CPU capada y GPU a 345 MHz. Prioriza batería y temperaturas bajas.",
            "Frecuencias completas con schedutil y GPU 675 MHz. Equilibrio real.",
            "CPU al máximo, GPU fijada a 675 MHz y governor performance."
    };
    public static final int[] ACCENTS = {0xFF52D98B, 0xFF38BDF8, 0xFFFFB454};

    /* Fuente unica de tuning VM (v1.2) compartida con la UI. */
    public static final int SWAPPINESS_DEFAULT = 100;
    public static final int WATERMARK_DEFAULT = 100;
    public static final int WATERMARK_MAX = 150;
    public static final int PAGE_CLUSTER = 2;

    private Presets() {
    }

    private static void cpu(StringBuilder s, int idx, String min, String max) {
        String p = Kernel.CPU_POLICIES[idx];
        s.append("echo schedutil > ").append(p).append("/scaling_governor 2>/dev/null\n");
        s.append("echo ").append(max).append(" > ").append(p).append("/scaling_max_freq 2>/dev/null\n");
        s.append("echo ").append(min).append(" > ").append(p).append("/scaling_min_freq 2>/dev/null\n");
    }

    private static void gpu(StringBuilder s, int maxMhz, int minMhz, String governor) {
        s.append("echo ").append(maxMhz).append(" > ").append(Kernel.GPU).append("/max_clock_mhz 2>/dev/null\n");
        s.append("echo ").append(minMhz).append(" > ").append(Kernel.GPU).append("/min_clock_mhz 2>/dev/null\n");
        s.append("echo ").append(maxMhz * 1000000L).append(" > ").append(Kernel.GPU_DEVFREQ).append("/max_freq 2>/dev/null\n");
        s.append("echo ").append(minMhz * 1000000L).append(" > ").append(Kernel.GPU_DEVFREQ).append("/min_freq 2>/dev/null\n");
        s.append("echo ").append(governor).append(" > ").append(Kernel.GPU_DEVFREQ).append("/governor 2>/dev/null\n");
    }

    private static void vm(StringBuilder s, int watermark, int downRate) {
        s.append("echo ").append(SWAPPINESS_DEFAULT).append(" > ").append(Kernel.SWAPPINESS).append(" 2>/dev/null\n");
        s.append("echo ").append(watermark).append(" > ").append(Kernel.WATERMARK).append(" 2>/dev/null\n");
        s.append("echo ").append(PAGE_CLUSTER).append(" > ").append(Kernel.PAGE_CLUSTER).append(" 2>/dev/null\n");
        s.append("echo lz4 > ").append(Kernel.ZRAM).append("/comp_algorithm 2>/dev/null\n");
        for (String p : Kernel.CPU_POLICIES) {
            s.append("echo ").append(downRate).append(" > ").append(p).append("/schedutil/down_rate_limit_us 2>/dev/null\n");
        }
    }

    private static void neutralKcal(StringBuilder s) {
        s.append("echo 256 > ").append(Kernel.KCAL).append("/red 2>/dev/null\n");
        s.append("echo 256 > ").append(Kernel.KCAL).append("/green 2>/dev/null\n");
        s.append("echo 256 > ").append(Kernel.KCAL).append("/blue 2>/dev/null\n");
        s.append("echo 255 > ").append(Kernel.KCAL).append("/sat 2>/dev/null\n");
        s.append("echo 255 > ").append(Kernel.KCAL).append("/val 2>/dev/null\n");
        s.append("echo 255 > ").append(Kernel.KCAL).append("/con 2>/dev/null\n");
    }

    public static String script(int id) {
        StringBuilder s = new StringBuilder();
        switch (id) {
            case 0:
                cpu(s, 0, "576000", "1113600");
                cpu(s, 1, "710400", "1401600");
                cpu(s, 2, "825600", "1497600");
                gpu(s, 345, 257, "msm-adreno-tz");
                vm(s, WATERMARK_DEFAULT, 40000);
                break;
            case 2:
                cpu(s, 0, "576000", "1785600");
                cpu(s, 1, "710400", "2419200");
                cpu(s, 2, "825600", "2841600");
                gpu(s, 675, 427, "performance");
                vm(s, WATERMARK_DEFAULT, 15000);
                break;
            case 1:
            default:
                cpu(s, 0, "576000", "1785600");
                cpu(s, 1, "710400", "2323200");
                cpu(s, 2, "825600", "2419200");
                gpu(s, 675, 257, "msm-adreno-tz");
                vm(s, WATERMARK_DEFAULT, 30000);
                break;
        }
        neutralKcal(s);
        s.append("echo PITY_OK\n");
        return s.toString();
    }

    public static String bootScript(String presetScript) {
        return "#!/system/bin/sh\n"
                + "# PityKernel Manager - preset aplicado al iniciar\n"
                + "# generado por la app; no editar a mano\n"
                + "sleep 25\n"
                + "PRESET=/data/adb/pitymanager/preset.sh\n"
                + "if [ -f \"$PRESET\" ]; then\n"
                + "  # Migracion v1.2: normaliza valores viejos de VM (watermark 200, page-cluster 0)\n"
                + "  if sed "
                + "-e 's#^echo [0-9][0-9]* > /proc/sys/vm/swappiness.*#echo " + SWAPPINESS_DEFAULT + " > /proc/sys/vm/swappiness 2>/dev/null#' "
                + "-e 's#^echo [0-9][0-9]* > /proc/sys/vm/watermark_scale_factor.*#echo " + WATERMARK_DEFAULT + " > /proc/sys/vm/watermark_scale_factor 2>/dev/null#' "
                + "-e 's#^echo [0-9][0-9]* > /proc/sys/vm/page-cluster.*#echo " + PAGE_CLUSTER + " > /proc/sys/vm/page-cluster 2>/dev/null#' "
                + "\"$PRESET\" > \"$PRESET.tmp\" 2>/dev/null; then\n"
                + "    cat \"$PRESET.tmp\" > \"$PRESET\" 2>/dev/null\n"
                + "    rm -f \"$PRESET.tmp\"\n"
                + "  fi\n"
                + "  chmod 755 \"$PRESET\" 2>/dev/null\n"
                + "  sh \"$PRESET\"\n"
                + "fi\n"
                + "# Clamp final: fuente unica de tuning VM v1.2\n"
                + "echo " + SWAPPINESS_DEFAULT + " > /proc/sys/vm/swappiness 2>/dev/null\n"
                + "echo " + WATERMARK_DEFAULT + " > /proc/sys/vm/watermark_scale_factor 2>/dev/null\n"
                + "echo " + PAGE_CLUSTER + " > /proc/sys/vm/page-cluster 2>/dev/null\n";
    }
}
