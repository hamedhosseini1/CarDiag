package com.parsdiag.obd;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.util.AttributeSet;
import android.view.View;

import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Locale;

/**
 * Rolling live chart for a single parameter (last ~60 seconds).
 * Smooth cubic curve with a soft gradient fill under it.
 */
public class SparklineView extends View {

    private static final int MAX_POINTS = 90;

    private final Deque<Float> samples = new ArrayDeque<>();
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint linePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint dotPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint dotRingPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path linePath = new Path();
    private final Path fillPath = new Path();

    private float min = 0f;
    private float max = 100f;
    private String unit = "";
    private int accent = Color.parseColor("#0EA5C6");
    private float lastValue = Float.NaN;
    private float minSeen = Float.NaN;
    private float maxSeen = Float.NaN;

    public SparklineView(Context context) {
        super(context);
        init();
    }

    public SparklineView(Context context, AttributeSet attrs) {
        super(context, attrs);
        init();
    }

    public SparklineView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        init();
    }

    private void init() {
        gridPaint.setStyle(Paint.Style.STROKE);
        gridPaint.setStrokeWidth(dp(1));
        gridPaint.setColor(Color.parseColor("#E2E8F0"));

        linePaint.setStyle(Paint.Style.STROKE);
        linePaint.setStrokeWidth(dp(2.2f));
        linePaint.setStrokeCap(Paint.Cap.ROUND);
        linePaint.setStrokeJoin(Paint.Join.ROUND);
        linePaint.setColor(accent);

        fillPaint.setStyle(Paint.Style.FILL);

        dotPaint.setStyle(Paint.Style.FILL);
        dotPaint.setColor(accent);
        dotRingPaint.setStyle(Paint.Style.FILL);
        dotRingPaint.setColor(Color.parseColor("#330EA5C6"));

        textPaint.setTextSize(dp(10));
        textPaint.setColor(Color.parseColor("#64748B"));
    }

    /** Sets the scale and unit, then clears the series. */
    public void configure(float min, float max, String unit, int accentColor) {
        this.min = min;
        this.max = max;
        this.unit = unit == null ? "" : unit;
        this.accent = accentColor;
        linePaint.setColor(accentColor);
        dotPaint.setColor(accentColor);
        dotRingPaint.setColor((accentColor & 0x00FFFFFF) | 0x33000000);
        clear();
    }

    public void clear() {
        samples.clear();
        lastValue = Float.NaN;
        minSeen = Float.NaN;
        maxSeen = Float.NaN;
        invalidate();
    }

    public void addSample(float v) {
        if (Float.isNaN(v) || Float.isInfinite(v)) return;
        if (samples.size() >= MAX_POINTS) {
            samples.removeFirst();
        }
        samples.addLast(v);
        lastValue = v;
        if (Float.isNaN(minSeen) || v < minSeen) minSeen = v;
        if (Float.isNaN(maxSeen) || v > maxSeen) maxSeen = v;
        invalidate();
    }

    private float dp(float v) {
        return v * getResources().getDisplayMetrics().density;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        int w = getWidth();
        int h = getHeight();
        if (w == 0 || h == 0) return;

        float padTop = dp(8);
        float padBottom = dp(18);
        float padSide = dp(4);
        float plotW = w - 2 * padSide;
        float plotH = h - padTop - padBottom;
        if (plotH <= 0 || plotW <= 0) return;

        // Horizontal grid lines
        for (int i = 0; i <= 3; i++) {
            float y = padTop + plotH * i / 3f;
            canvas.drawLine(padSide, y, w - padSide, y, gridPaint);
        }

        if (samples.size() < 2) {
            String hint = "در انتظار داده…";
            textPaint.setTextAlign(Paint.Align.CENTER);
            canvas.drawText(hint, w / 2f, padTop + plotH / 2f, textPaint);
            return;
        }

        float range = max - min;
        if (range <= 0.0001f) range = 1f;
        float stepX = plotW / (MAX_POINTS - 1);
        int offset = MAX_POINTS - samples.size();

        linePath.reset();
        float firstX = 0, firstY = 0, prevX = 0, prevY = 0;
        int idx = 0;
        for (Float f : samples) {
            float x = padSide + (offset + idx) * stepX;
            float frac = (f - min) / range;
            frac = Math.max(0f, Math.min(1f, frac));
            float y = padTop + plotH * (1f - frac);
            if (idx == 0) {
                linePath.moveTo(x, y);
                firstX = x;
                firstY = y;
            } else {
                float midX = (prevX + x) / 2f;
                linePath.cubicTo(midX, prevY, midX, y, x, y);
            }
            prevX = x;
            prevY = y;
            idx++;
        }

        fillPath.reset();
        fillPath.addPath(linePath);
        fillPath.lineTo(prevX, padTop + plotH);
        fillPath.lineTo(firstX, padTop + plotH);
        fillPath.close();

        int base = (accent & 0x00FFFFFF);
        fillPaint.setShader(new LinearGradient(0, padTop, 0, padTop + plotH,
                (base | 0x44000000), (base | 0x05000000), Shader.TileMode.CLAMP));
        canvas.drawPath(fillPath, fillPaint);
        canvas.drawPath(linePath, linePaint);

        // Current value marker
        canvas.drawCircle(prevX, prevY, dp(6), dotRingPaint);
        canvas.drawCircle(prevX, prevY, dp(3), dotPaint);

        // Min / max labels
        textPaint.setTextAlign(Paint.Align.LEFT);
        String lo = ParsDiagActivity.faNum(String.format(Locale.US, "%.0f", minSeen)) + (unit.isEmpty() ? "" : " " + unit);
        canvas.drawText(lo, padSide, h - dp(3), textPaint);

        textPaint.setTextAlign(Paint.Align.RIGHT);
        String hi = ParsDiagActivity.faNum(String.format(Locale.US, "%.0f", maxSeen)) + (unit.isEmpty() ? "" : " " + unit);
        canvas.drawText(hi, w - padSide, h - dp(3), textPaint);
    }
}
