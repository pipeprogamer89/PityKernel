package com.pitykernel.manager;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.concurrent.TimeUnit;

/** Ejecución de comandos con y sin root (Magisk / KernelSU). */
public final class Shell {

    public static final class Result {
        public final int code;
        public final String out;
        public final String err;

        Result(int code, String out, String err) {
            this.code = code;
            this.out = out == null ? "" : out;
            this.err = err == null ? "" : err;
        }

        public boolean ok() {
            return code == 0;
        }
    }

    private static volatile Boolean rootCache = null;

    private Shell() {
    }

    public static Result su(String cmd) {
        return exec(new String[]{"su", "-c", cmd});
    }

    public static Result sh(String cmd) {
        return exec(new String[]{"sh", "-c", cmd});
    }

    public static boolean rootCached() {
        Boolean b = rootCache;
        return b != null && b;
    }

    public static boolean rootKnown() {
        return rootCache != null;
    }

    public static boolean checkRoot() {
        boolean ok;
        try {
            Result r = su("id");
            ok = r.ok() && r.out.contains("uid=0");
        } catch (Throwable t) {
            ok = false;
        }
        rootCache = ok;
        return ok;
    }

    private static Result exec(String[] argv) {
        Process p = null;
        try {
            ProcessBuilder pb = new ProcessBuilder(argv);
            pb.redirectErrorStream(true);
            p = pb.start();
            StringBuilder sb = new StringBuilder();
            try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
                char[] buf = new char[4096];
                int n;
                while ((n = r.read(buf)) > 0) {
                    sb.append(buf, 0, n);
                    if (sb.length() > 262144) break;
                }
            }
            boolean done = p.waitFor(15, TimeUnit.SECONDS);
            if (!done) {
                p.destroyForcibly();
                return new Result(-1, sb.toString(), "timeout");
            }
            return new Result(p.exitValue(), sb.toString(), "");
        } catch (Throwable t) {
            if (p != null) p.destroyForcibly();
            return new Result(-1, "", String.valueOf(t.getMessage()));
        }
    }
}
