package com.pitykernel.manager;

import android.system.Os;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.LinkedHashMap;
import java.util.Map;

/** Nodos reales expuestos por PityKernel en LG V50 (flashlmdd). */
public final class Kernel {

    public static final String KERNEL_MARK = "PityKernel";
    public static final String DEVICE = "flashlmdd";

    public static final String KCAL = "/sys/class/kcal/kcal";
    public static final String KCAL_CTRL = "/sys/devices/platform/kcal_ctrl.0";

    public static final String[] CPU_POLICIES = {
            "/sys/devices/system/cpu/cpufreq/policy0",
            "/sys/devices/system/cpu/cpufreq/policy4",
            "/sys/devices/system/cpu/cpufreq/policy7"
    };
    public static final String[] CPU_LABELS = {"Cortex-A55 x4", "Cortex-A76 x3", "Cortex-A76 Prime"};

    public static final String GPU = "/sys/class/kgsl/kgsl-3d0";
    public static final String GPU_DEVFREQ = GPU + "/devfreq";

    public static final String ZRAM = "/sys/block/zram0";
    public static final String SWAPPINESS = "/proc/sys/vm/swappiness";
    public static final String WATERMARK = "/proc/sys/vm/watermark_scale_factor";
    public static final String PAGE_CLUSTER = "/proc/sys/vm/page-cluster";
    public static final String SWAPS = "/proc/swaps";
    public static final String PRESSURE = "/proc/pressure/memory";

    public static final String THERMAL = "/sys/class/thermal";

    /* PityKernel extras */
    public static final String ADRENOBOOST =
            "/sys/module/governor_msm_adreno_tz/parameters/adrenoboost";
    public static final String CPU_BOOST_MS =
            "/sys/module/cpu_boost/parameters/input_boost_ms";
    public static final String CPU_BOOST_FREQ =
            "/sys/module/cpu_boost/parameters/input_boost_freq";
    public static final String DEVFREQ_BOOST_FREQ =
            "/sys/module/devfreq_boost/parameters/boost_freq";
    public static final String DEVFREQ_BOOST_MS =
            "/sys/module/devfreq_boost/parameters/boost_ms";
    public static final String WL_BLOCKER =
            "/sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker";
    public static final String WL_BLOCKER_DEFAULT =
            "/sys/class/misc/boeffla_wakelock_blocker/wakelock_blocker_default";
    public static final String WL_BLOCKER_VERSION =
            "/sys/class/misc/boeffla_wakelock_blocker/version";
    public static final String DYN_FSYNC =
            "/sys/kernel/dyn_fsync/dyn_fsync_active";
    public static final String TRI_LITTLE = "/sys/kernel/tricluster/little";
    public static final String TRI_BIG = "/sys/kernel/tricluster/big";
    public static final String TRI_PRIME = "/sys/kernel/tricluster/prime";
    public static final String TRI_AFFINITY = "/sys/kernel/tricluster/affinity";

    public static final String BOOT_DIR = "/data/adb/pitymanager";
    public static final String BOOT_SCRIPT = "/data/adb/service.d/99pitymanager.sh";

    private Kernel() {
    }

    public static String release() {
        try {
            return Os.uname().release;
        } catch (Throwable t) {
            Map<String, String> m = readMany("/proc/version");
            String v = m.get("/proc/version");
            if (v != null && v.contains(" version ")) {
                return v.substring(0, Math.min(v.length(), 160));
            }
            return "desconocido";
        }
    }

    public static boolean compatible() {
        return release().contains(KERNEL_MARK);
    }

    /** Lee varios nodos con una sola invocación de su (o directo si aún no hay root). */
    public static Map<String, String> readMany(String... paths) {
        LinkedHashMap<String, String> out = new LinkedHashMap<>();
        if (paths.length == 0) return out;
        if (!Shell.rootCached()) {
            for (String p : paths) {
                out.put(p, readDirect(p));
            }
            return out;
        }
        StringBuilder cmd = new StringBuilder("for f in");
        for (String p : paths) cmd.append(' ').append(p);
        cmd.append("; do echo \"@@$f\"; cat \"$f\" 2>/dev/null; echo; done");
        Shell.Result r = Shell.su(cmd.toString());
        String cur = null;
        StringBuilder sb = new StringBuilder();
        for (String line : r.out.split("\n", -1)) {
            if (line.startsWith("@@/")) {
                if (cur != null) out.put(cur, sb.toString().trim());
                cur = line.substring(2).trim();
                sb.setLength(0);
            } else if (cur != null) {
                sb.append(line).append('\n');
            }
        }
        if (cur != null) out.put(cur, sb.toString().trim());
        for (String p : paths) {
            if (!out.containsKey(p) || out.get(p) == null || out.get(p).isEmpty()) {
                String d = readDirect(p);
                if (!d.isEmpty()) out.put(p, d);
            }
        }
        return out;
    }

    private static String readDirect(String path) {
        try {
            File f = new File(path);
            if (!f.exists() || !f.canRead()) return "";
            byte[] b = Files.readAllBytes(f.toPath());
            return new String(b, StandardCharsets.UTF_8).trim();
        } catch (Throwable t) {
            return "";
        }
    }

    public static String read(String path) {
        return readMany(path).getOrDefault(path, "");
    }

    /** Temperaturas por nombre de zona (los índices cambian entre arranques). */
    public static Map<String, String> readThermal() {
        LinkedHashMap<String, String> out = new LinkedHashMap<>();
        if (Shell.rootCached()) {
            Shell.Result r = Shell.su("for z in " + THERMAL + "/thermal_zone*; do "
                    + "t=$(cat $z/type 2>/dev/null); v=$(cat $z/temp 2>/dev/null); "
                    + "[ -n \"$t\" ] && echo \"@@$t\" && echo \"$v\"; done");
            String cur = null;
            for (String line : r.out.split("\n")) {
                if (line.startsWith("@@")) {
                    cur = line.substring(2).trim();
                } else if (cur != null && !line.trim().isEmpty()) {
                    out.put(cur, line.trim());
                }
            }
            if (!out.isEmpty()) return out;
        }
        File dir = new File(THERMAL);
        File[] zones = dir.listFiles();
        if (zones != null) {
            for (File z : zones) {
                if (!z.getName().startsWith("thermal_zone")) continue;
                try {
                    String type = new String(Files.readAllBytes(
                            new File(z, "type").toPath()), StandardCharsets.UTF_8).trim();
                    String temp = new String(Files.readAllBytes(
                            new File(z, "temp").toPath()), StandardCharsets.UTF_8).trim();
                    if (!type.isEmpty()) out.put(type, temp);
                } catch (Throwable ignored) {
                }
            }
        }
        return out;
    }

    public static boolean write(String path, Object value) {
        return Shell.su("echo '" + value + "' > " + path + " 2>/dev/null").ok();
    }

    /** Aplica un script completo en una sola sesión de root. */
    public static Shell.Result runScript(String script) {
        return Shell.su(script);
    }

    public static Shell.Result su(String cmd) {
        return Shell.su(cmd);
    }

    public static int parseInt(String s, int def) {
        if (s == null) return def;
        s = s.trim();
        if (s.isEmpty()) return def;
        try {
            String first = s.split("\\s+")[0];
            return Integer.parseInt(first);
        } catch (Throwable t) {
            return def;
        }
    }

    public static long parseLong(String s, long def) {
        if (s == null) return def;
        try {
            return Long.parseLong(s.trim().split("\\s+")[0]);
        } catch (Throwable t) {
            return def;
        }
    }

    public static String fmtTemp(String raw) {
        if (raw == null || raw.trim().isEmpty()) return "--";
        try {
            double v = Double.parseDouble(raw.trim().split("\\s+")[0]);
            if (v > 1000) v /= 1000.0;
            return String.format(java.util.Locale.US, "%.1f", v) + " °C";
        } catch (Throwable t) {
            return "--";
        }
    }

    public static String fmtGhz(String khz) {
        try {
            double mhz = Long.parseLong(khz.trim()) / 1000.0;
            return String.format(java.util.Locale.US, "%.2f GHz", mhz / 1000.0);
        } catch (Throwable t) {
            return "--";
        }
    }

    public static String fmtMb(long bytes) {
        return String.format(java.util.Locale.US, "%.0f MB", bytes / 1048576.0);
    }
}
