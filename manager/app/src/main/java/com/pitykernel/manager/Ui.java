package com.pitykernel.manager;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;

/** Paleta y constructores de UI de PityKernel Manager. */
public final class Ui {

    public static final int BG = 0xFF0A0F15;
    public static final int SURFACE = 0xFF121B25;
    public static final int SURFACE2 = 0xFF18232F;
    public static final int STROKE = 0xFF22303D;
    public static final int TEXT = 0xFFE8F1F8;
    public static final int DIM = 0xFF8FA3B5;
    public static final int PRIMARY = 0xFF4FE3C1;
    public static final int PRIMARY_DARK = 0xFF1FB89A;
    public static final int ACCENT = 0xFFFFB454;
    public static final int DANGER = 0xFFFF6B6B;
    public static final int OK = 0xFF52D98B;

    private Ui() {
    }

    public static int dp(Context c, float v) {
        return Math.round(v * c.getResources().getDisplayMetrics().density);
    }

    public static LinearLayout v(Context c) {
        LinearLayout l = new LinearLayout(c);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }

    public static LinearLayout h(Context c) {
        LinearLayout l = new LinearLayout(c);
        l.setOrientation(LinearLayout.HORIZONTAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }

    public static TextView tv(Context c, CharSequence text, float sp, int color, boolean medium) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setTypeface(Typeface.create(medium ? "sans-serif-medium" : "sans-serif", Typeface.NORMAL));
        t.setLineSpacing(dp(c, 2), 1f);
        return t;
    }

    public static TextView title(Context c, CharSequence text) {
        return tv(c, text, 17, TEXT, true);
    }

    public static TextView caption(Context c, CharSequence text) {
        return tv(c, text, 12.5f, DIM, false);
    }

    public static TextView section(Context c, String text) {
        TextView t = tv(c, text.toUpperCase(java.util.Locale.getDefault()), 11.5f, DIM, true);
        t.setLetterSpacing(0.09f);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.setMargins(dp(c, 4), dp(c, 14), 0, dp(c, 8));
        t.setLayoutParams(p);
        return t;
    }

    public static GradientDrawable round(int color, float radiusDp, Context c, int strokeColor) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(c, radiusDp));
        if (strokeColor != 0) g.setStroke(dp(c, 1), strokeColor);
        return g;
    }

    public static GradientDrawable gradient(int start, int end, float radiusDp, Context c) {
        GradientDrawable g = new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{start, end});
        g.setCornerRadius(dp(c, radiusDp));
        return g;
    }

    public static LinearLayout card(Context c) {
        LinearLayout l = v(c);
        l.setBackground(round(SURFACE, 20, c, STROKE));
        int p = dp(c, 16);
        l.setPadding(p, p, p, p);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(c, 12);
        l.setLayoutParams(lp);
        return l;
    }

    public static TextView chip(Context c, String text, int fg, int bg) {
        TextView t = tv(c, text, 11.5f, fg, true);
        t.setPadding(dp(c, 10), dp(c, 5), dp(c, 10), dp(c, 5));
        t.setBackground(round(bg, 20, c, 0));
        return t;
    }

    public static TextView button(Context c, String text, boolean primary) {
        TextView t = tv(c, text, 14, primary ? 0xFF06201B : TEXT, true);
        t.setGravity(Gravity.CENTER);
        t.setPadding(dp(c, 16), dp(c, 12), dp(c, 16), dp(c, 12));
        t.setMinHeight(dp(c, 44));
        GradientDrawable bg = primary
                ? gradient(PRIMARY, 0xFF38BDF8, 14, c)
                : round(SURFACE2, 14, c, STROKE);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), bg, null));
        t.setClickable(true);
        t.setFocusable(true);
        return t;
    }

    public static TextView chipButton(Context c, String text, boolean selected) {
        TextView t = tv(c, text, 12.5f, selected ? 0xFF06201B : DIM, true);
        t.setGravity(Gravity.CENTER);
        t.setPadding(dp(c, 12), dp(c, 8), dp(c, 12), dp(c, 8));
        GradientDrawable bg = selected
                ? round(PRIMARY, 20, c, 0)
                : round(SURFACE2, 20, c, STROKE);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), bg, null));
        t.setClickable(true);
        return t;
    }

    public static View spacer(Context c, int heightDp) {
        View v = new View(c);
        v.setLayoutParams(new LinearLayout.LayoutParams(1, dp(c, heightDp)));
        return v;
    }

    public static View divider(Context c) {
        View v = new View(c);
        v.setBackgroundColor(STROKE);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(c, 0.7f)));
        lp.topMargin = dp(c, 10);
        lp.bottomMargin = dp(c, 10);
        v.setLayoutParams(lp);
        return v;
    }

    public static void margin(View v, int l, int t, int r, int b) {
        ViewGroup.LayoutParams raw = v.getLayoutParams();
        if (raw instanceof LinearLayout.LayoutParams) {
            LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) raw;
            Context c = v.getContext();
            lp.setMargins(dp(c, l), dp(c, t), dp(c, r), dp(c, b));
            v.setLayoutParams(lp);
        }
    }

    public static SeekBar seek(Context c, int max, int progress) {
        SeekBar s = new SeekBar(c);
        s.setMax(max);
        s.setProgress(progress);
        s.setProgressTintList(ColorStateList.valueOf(PRIMARY));
        s.setProgressBackgroundTintList(ColorStateList.valueOf(0xFF2A3846));
        s.setThumbTintList(ColorStateList.valueOf(PRIMARY));
        s.setPadding(0, dp(c, 6), 0, dp(c, 6));
        return s;
    }

    public static LinearLayout.LayoutParams matchWrap(Context c) {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }
}
