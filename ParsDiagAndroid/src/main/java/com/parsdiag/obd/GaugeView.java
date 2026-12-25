package com.parsdiag.obd;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.util.AttributeSet;
import android.view.View;
import android.view.animation.DecelerateInterpolator;

import androidx.core.content.res.ResourcesCompat;

import java.util.Locale;

/**
 * Circular gauge with a smoothly animated arc and value (no needle, no jitter).
 * Values are rendered with Persian digits to match the rest of the UI.
 */
public class GaugeView extends View {

    private static final float START_ANGLE = 135f;
    private static final float SWEEP_ANGLE = 270f;

    private final Paint trackPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint arcPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint tickPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint valuePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint unitPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint labelPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF arcRect = new RectF();

    private float min = 0f;
    private float max = 100f;
    private float value = 0f;
    private float animatedValue = 0f;
    private int decimals = 0;
    private String unit = "";
    private String label = "";
    private ValueAnimator animator;

    public GaugeView(Context context) {
        super(context);
        init();
    }

    public GaugeView(Context context, AttributeSet attrs) {
        super(context, attrs);
        init();
    }

    public GaugeView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        init();
    }

    private void init() {
        trackPaint.setStyle(Paint.Style.STROKE);
        trackPaint.setStrokeCap(Paint.Cap.ROUND);
        trackPaint.setColor(Color.parseColor("#E2E8F0"));

        arcPaint.setStyle(Paint.Style.STROKE);
        arcPaint.setStrokeCap(Paint.Cap.ROUND);
        arcPaint.setColor(Color.parseColor("#0EA5C6"));

        tickPaint.setStyle(Paint.Style.STROKE);
        tickPaint.setColor(Color.parseColor("#CBD5E1"));

        valuePaint.setTextAlign(Paint.Align.CENTER);
        valuePaint.setColor(Color.parseColor("#0F172A"));
        unitPaint.setTextAlign(Paint.Align.CENTER);
        unitPaint.setColor(Color.parseColor("#64748B"));
        labelPaint.setTextAlign(Paint.Align.CENTER);
        labelPaint.setColor(Color.parseColor("#64748B"));

        try {
            Typeface bold = ResourcesCompat.getFont(getContext(), R.font.vazirmatn_bold);
            if (bold != null) valuePaint.setTypeface(bold);
            Typeface medium = ResourcesCompat.getFont(getContext(), R.font.vazirmatn_medium);
            if (medium != null) {
                unitPaint.setTypeface(medium);
                labelPaint.setTypeface(medium);
            }
        } catch (Exception ignored) {
        }
    }

    public void configure(float min, float max, String unit, String label, int decimals, int accentColor) {
        this.min = min;
        this.max = max;
        this.unit = unit == null ? "" : unit;
        this.label = label == null ? "" : label;
        this.decimals = decimals;
        arcPaint.setColor(accentColor);
        animatedValue = min;
        value = min;
        invalidate();
    }

    public void reset() {
        if (animator != null) animator.cancel();
        animatedValue = min;
        value = min;
        invalidate();
    }

    /** Animates the arc and number from the current value to {@code newValue}. */
    public void setValue(float newValue) {
        if (Float.isNaN(newValue) || Float.isInfinite(newValue)) return;
        float clamped = Math.max(min, Math.min(max, newValue));
        value = clamped;
        if (getWidth() == 0 || !isAttachedToWindow()) {
            animatedValue = clamped;
            invalidate();
            return;
        }
        if (animator != null) animator.cancel();
        animator = ValueAnimator.ofFloat(animatedValue, clamped);
        animator.setDuration(450);
        animator.setInterpolator(new DecelerateInterpolator(1.6f));
        animator.addUpdateListener(a -> {
            animatedValue = (float) a.getAnimatedValue();
            invalidate();
        });
        animator.start();
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        if (animator != null) {
            animator.cancel();
            animator = null;
        }
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        int w = getWidth();
        int h = getHeight();
        if (w == 0 || h == 0) return;

        float size = Math.min(w, h);
        float stroke = size * 0.085f;
        float pad = stroke * 0.6f + size * 0.02f;
        float cx = w / 2f;
        float cy = h / 2f;
        float radius = size / 2f - pad - stroke / 2f;
        arcRect.set(cx - radius, cy - radius, cx + radius, cy + radius);

        trackPaint.setStrokeWidth(stroke);
        arcPaint.setStrokeWidth(stroke);

        canvas.drawArc(arcRect, START_ANGLE, SWEEP_ANGLE, false, trackPaint);

        float fraction = (animatedValue - min) / Math.max(0.0001f, (max - min));
        fraction = Math.max(0f, Math.min(1f, fraction));
        if (fraction > 0.002f) {
            canvas.drawArc(arcRect, START_ANGLE, SWEEP_ANGLE * fraction, false, arcPaint);
        }

        // Subtle tick marks inside the arc
        int ticks = 24;
        tickPaint.setStrokeWidth(size * 0.012f);
        for (int i = 0; i <= ticks; i++) {
            double angle = Math.toRadians(START_ANGLE + SWEEP_ANGLE * i / ticks);
            float inner = radius - stroke * 0.15f - (i % 6 == 0 ? size * 0.10f : size * 0.075f);
            float outer = radius - stroke * 0.15f - size * 0.05f;
            float x1 = cx + (float) Math.cos(angle) * outer;
            float y1 = cy + (float) Math.sin(angle) * outer;
            float x2 = cx + (float) Math.cos(angle) * inner;
            float y2 = cy + (float) Math.sin(angle) * inner;
            canvas.drawLine(x1, y1, x2, y2, tickPaint);
        }

        valuePaint.setTextSize(size * 0.22f);
        unitPaint.setTextSize(size * 0.085f);
        labelPaint.setTextSize(size * 0.085f);

        float cyText = cy + size * 0.02f;
        String text = ParsDiagActivity.faNum(format(animatedValue));
        canvas.drawText(text, cx, cyText, valuePaint);
        if (!unit.isEmpty()) {
            canvas.drawText(unit, cx, cyText + size * 0.115f, unitPaint);
        }
        if (!label.isEmpty()) {
            canvas.drawText(label, cx, cy + size * 0.35f, labelPaint);
        }
    }

    private String format(float v) {
        if (decimals > 0) {
            return String.format(Locale.US, "%." + decimals + "f", v);
        }
        return String.format(Locale.US, "%.0f", v);
    }
}
