using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;

namespace LiteDesk.Views;

// "Notebook" visual language shared with the landing page (landing/DESIGN.md)
// and the macOS client (macos/LiteDesk/Views/DesignSystem.swift): wobbly
// hand-drawn boxes whose only depth is a second offset pen stroke, a
// highlighter swipe behind text, the cursor mascot, and doodle icons.

internal static class NotebookInk
{
    public static readonly Brush Ink = Frozen(Color.FromRgb(0x14, 0x14, 0x14));
    public static readonly Brush Pink = Frozen(Color.FromRgb(0xFF, 0x6F, 0xAE));
    public static readonly Brush Teal = Frozen(Color.FromRgb(0x2D, 0xD4, 0xBF));
    public static readonly Brush Yellow = Frozen(Color.FromRgb(0xFF, 0xE8, 0x4D));

    private static Brush Frozen(Color color)
    {
        var brush = new SolidColorBrush(color);
        brush.Freeze();
        return brush;
    }

    public static Pen RoundPen(Brush brush, double thickness)
    {
        var pen = new Pen(brush, thickness)
        {
            StartLineCap = PenLineCap.Round,
            EndLineCap = PenLineCap.Round,
            LineJoin = PenLineJoin.Round,
        };
        pen.Freeze();
        return pen;
    }

    public static Geometry Parse(string data)
    {
        Geometry geometry = Geometry.Parse(data);
        geometry.Freeze();
        return geometry;
    }

    public static void PushViewBox(DrawingContext dc, Size size, Rect viewBox)
    {
        double scale = Math.Min(size.Width / viewBox.Width, size.Height / viewBox.Height);
        dc.PushTransform(new TranslateTransform(
            (size.Width - viewBox.Width * scale) / 2 - viewBox.X * scale,
            (size.Height - viewBox.Height * scale) / 2 - viewBox.Y * scale));
        dc.PushTransform(new ScaleTransform(scale, scale));
    }
}

public enum SketchVariant
{
    A,
    B,
}

public enum EchoOffset
{
    None,
    Rest,
    Lifted,
    Pressed,
}

// A box drawn in marker: CSS-style elliptical corner radii (clamped the way
// a browser clamps border-radius) on a 2.5px ink outline, a sheet fill, and
// a second thinner outline offset down-right as its only depth.
public class SketchBorder : Decorator
{
    public static readonly DependencyProperty FillProperty = DependencyProperty.Register(
        nameof(Fill), typeof(Brush), typeof(SketchBorder),
        new FrameworkPropertyMetadata(Brushes.White, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty VariantProperty = DependencyProperty.Register(
        nameof(Variant), typeof(SketchVariant), typeof(SketchBorder),
        new FrameworkPropertyMetadata(SketchVariant.A, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty EchoProperty = DependencyProperty.Register(
        nameof(Echo), typeof(EchoOffset), typeof(SketchBorder),
        new FrameworkPropertyMetadata(EchoOffset.Rest, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty StrokeThicknessProperty = DependencyProperty.Register(
        nameof(StrokeThickness), typeof(double), typeof(SketchBorder),
        new FrameworkPropertyMetadata(2.5, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty PaddingProperty = DependencyProperty.Register(
        nameof(Padding), typeof(Thickness), typeof(SketchBorder),
        new FrameworkPropertyMetadata(new Thickness(0), FrameworkPropertyMetadataOptions.AffectsMeasure));

    public Brush Fill
    {
        get => (Brush)GetValue(FillProperty);
        set => SetValue(FillProperty, value);
    }

    public SketchVariant Variant
    {
        get => (SketchVariant)GetValue(VariantProperty);
        set => SetValue(VariantProperty, value);
    }

    public EchoOffset Echo
    {
        get => (EchoOffset)GetValue(EchoProperty);
        set => SetValue(EchoProperty, value);
    }

    public double StrokeThickness
    {
        get => (double)GetValue(StrokeThicknessProperty);
        set => SetValue(StrokeThicknessProperty, value);
    }

    public Thickness Padding
    {
        get => (Thickness)GetValue(PaddingProperty);
        set => SetValue(PaddingProperty, value);
    }

    // Corner radii as (rx, ry) for top-left, top-right, bottom-right, bottom-left.
    private static readonly Size[] CornersA = { new(255, 14), new(14, 225), new(225, 14), new(14, 255) };
    private static readonly Size[] EchoA = { new(14, 255), new(225, 14), new(14, 225), new(255, 14) };
    private static readonly Size[] CornersB = { new(14, 200), new(240, 18), new(18, 240), new(200, 14) };
    private static readonly Size[] EchoB = { new(230, 14), new(16, 210), new(210, 16), new(14, 230) };

    protected override Size MeasureOverride(Size constraint)
    {
        Thickness p = Padding;
        double h = p.Left + p.Right, v = p.Top + p.Bottom;
        if (Child is null) return new Size(h, v);
        Child.Measure(new Size(Math.Max(0, constraint.Width - h), Math.Max(0, constraint.Height - v)));
        return new Size(Child.DesiredSize.Width + h, Child.DesiredSize.Height + v);
    }

    protected override Size ArrangeOverride(Size arrangeSize)
    {
        Thickness p = Padding;
        Child?.Arrange(new Rect(p.Left, p.Top,
            Math.Max(0, arrangeSize.Width - p.Left - p.Right),
            Math.Max(0, arrangeSize.Height - p.Top - p.Bottom)));
        return arrangeSize;
    }

    protected override void OnRender(DrawingContext dc)
    {
        var rect = new Rect(RenderSize);
        if (rect.Width <= 0 || rect.Height <= 0) return;

        Size[] corners = Variant == SketchVariant.A ? CornersA : CornersB;
        Size[] echoCorners = Variant == SketchVariant.A ? EchoA : EchoB;

        dc.DrawGeometry(Fill, null, Build(rect, corners));

        if (Echo != EchoOffset.None)
        {
            // top, left inset; right, bottom outset (landing: inset 3px -5px -6px 3px).
            (double top, double left, double bottom, double right) = Echo switch
            {
                EchoOffset.Lifted => (5d, 5d, -9d, -8d),
                EchoOffset.Pressed => (1d, 1d, -3d, -2d),
                _ => (3d, 3d, -6d, -5d),
            };
            var echoRect = new Rect(rect.X + left, rect.Y + top,
                Math.Max(0, rect.Width - left - right), Math.Max(0, rect.Height - top - bottom));
            dc.DrawGeometry(null, NotebookInk.RoundPen(NotebookInk.Ink, 1.5), Build(echoRect, echoCorners));
        }

        double half = StrokeThickness / 2;
        var strokeRect = new Rect(half, half, Math.Max(0, rect.Width - StrokeThickness), Math.Max(0, rect.Height - StrokeThickness));
        dc.DrawGeometry(null, NotebookInk.RoundPen(NotebookInk.Ink, StrokeThickness), Build(strokeRect, corners));
    }

    private static Geometry Build(Rect r, Size[] corners)
    {
        Size tl = corners[0], tr = corners[1], br = corners[2], bl = corners[3];
        double factor = 1;
        void Clamp(double sum, double length)
        {
            if (sum > length && sum > 0) factor = Math.Min(factor, length / sum);
        }
        Clamp(tl.Width + tr.Width, r.Width);
        Clamp(bl.Width + br.Width, r.Width);
        Clamp(tl.Height + bl.Height, r.Height);
        Clamp(tr.Height + br.Height, r.Height);
        Size S(Size s) => new(s.Width * factor, s.Height * factor);
        Size a = S(tl), b = S(tr), c = S(br), d = S(bl);

        var geometry = new StreamGeometry();
        using (StreamGeometryContext ctx = geometry.Open())
        {
            ctx.BeginFigure(new Point(r.Left + a.Width, r.Top), true, true);
            ctx.LineTo(new Point(r.Right - b.Width, r.Top), true, true);
            ctx.ArcTo(new Point(r.Right, r.Top + b.Height), b, 0, false, SweepDirection.Clockwise, true, true);
            ctx.LineTo(new Point(r.Right, r.Bottom - c.Height), true, true);
            ctx.ArcTo(new Point(r.Right - c.Width, r.Bottom), c, 0, false, SweepDirection.Clockwise, true, true);
            ctx.LineTo(new Point(r.Left + d.Width, r.Bottom), true, true);
            ctx.ArcTo(new Point(r.Left, r.Bottom - d.Height), d, 0, false, SweepDirection.Clockwise, true, true);
            ctx.LineTo(new Point(r.Left, r.Top + a.Height), true, true);
            ctx.ArcTo(new Point(r.Left + a.Width, r.Top), a, 0, false, SweepDirection.Clockwise, true, true);
        }
        geometry.Freeze();
        return geometry;
    }
}

// A marker swipe behind the lower ~70% of its child (the text stays ink).
public class Highlight : Decorator
{
    private static readonly Geometry Swipe = NotebookInk.Parse(
        "M4 10 C 50 4, 100 8, 150 5 S 190 7, 197 9 L 195 31 C 140 35, 100 32, 60 35 S 18 32, 5 33 C 2 25, 6 17, 4 10 Z");

    private const double HorizontalPadding = 4;

    public static readonly DependencyProperty BrushProperty = DependencyProperty.Register(
        nameof(Brush), typeof(Brush), typeof(Highlight),
        new FrameworkPropertyMetadata(NotebookInk.Teal, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty IsOnProperty = DependencyProperty.Register(
        nameof(IsOn), typeof(bool), typeof(Highlight),
        new FrameworkPropertyMetadata(true, FrameworkPropertyMetadataOptions.AffectsRender));

    public Brush Brush
    {
        get => (Brush)GetValue(BrushProperty);
        set => SetValue(BrushProperty, value);
    }

    public bool IsOn
    {
        get => (bool)GetValue(IsOnProperty);
        set => SetValue(IsOnProperty, value);
    }

    protected override Size MeasureOverride(Size constraint)
    {
        if (Child is null) return new Size(HorizontalPadding * 2, 0);
        Child.Measure(new Size(Math.Max(0, constraint.Width - HorizontalPadding * 2), constraint.Height));
        return new Size(Child.DesiredSize.Width + HorizontalPadding * 2, Child.DesiredSize.Height);
    }

    protected override Size ArrangeOverride(Size arrangeSize)
    {
        Child?.Arrange(new Rect(HorizontalPadding, 0, Math.Max(0, arrangeSize.Width - HorizontalPadding * 2), arrangeSize.Height));
        return arrangeSize;
    }

    protected override void OnRender(DrawingContext dc)
    {
        if (!IsOn || RenderSize.Width <= 0 || RenderSize.Height <= 0) return;
        double w = RenderSize.Width, h = RenderSize.Height;
        dc.PushTransform(new TranslateTransform(0, h * 0.22));
        dc.PushTransform(new ScaleTransform(w / 200, h * 0.72 / 40));
        dc.DrawGeometry(Brush, null, Swipe);
        dc.Pop();
        dc.Pop();
    }
}

// A pen line that wobbles slightly along its length.
public class WavyRule : FrameworkElement
{
    protected override void OnRender(DrawingContext dc)
    {
        double width = RenderSize.Width, midY = RenderSize.Height / 2;
        if (width <= 0) return;
        var geometry = new StreamGeometry();
        using (StreamGeometryContext ctx = geometry.Open())
        {
            ctx.BeginFigure(new Point(0, midY), false, false);
            const double halfWave = 23;
            bool up = true;
            for (double x = 0; x < width; x += halfWave)
            {
                double next = Math.Min(x + halfWave, width);
                ctx.QuadraticBezierTo(new Point((x + next) / 2, midY + (up ? -1.6 : 1.6)), new Point(next, midY), true, true);
                up = !up;
            }
        }
        geometry.Freeze();
        dc.DrawGeometry(null, NotebookInk.RoundPen(NotebookInk.Ink, 2), geometry);
    }
}

public enum DoodleKind
{
    Copy,
    Check,
    Share,
    Refresh,
    Arrow,
    Cross,
}

// Hand-drawn 24px-grid icons with 2px round strokes in the inherited
// foreground color (so a Button's Foreground colors its icon too).
public class DoodleIcon : FrameworkElement
{
    private static readonly Geometry CopyPath = NotebookInk.Parse("M8.6 8.4 C 12.4 8.2, 16.3 8.3, 20 8.1 L 20.2 20 C 16.3 20.3, 12.5 20.1, 8.7 20.2 Z M15.5 5.6 L 15.4 3.9 C 11.6 3.7, 7.8 3.9, 4 3.8 L 3.9 15.6 L 5.8 15.7");
    private static readonly Geometry CheckPath = NotebookInk.Parse("M4.4 12.9 C 6.5 14.7, 8.3 16.5, 9.9 18.5 C 12.8 13.7, 16.1 9.2, 19.8 5.2");
    private static readonly Geometry SharePath = NotebookInk.Parse("M3 11.4 C 9 8.8, 14.9 6.2, 21 3.4 C 19.6 9.3, 18.2 15.1, 16.9 20.9 C 14.6 18.9, 12.4 17, 10.1 15 Z M10.1 15 C 13.6 11.5, 17.2 7.4, 21 3.4 M10.1 15 L 10 20.6 L 12.9 17.5");
    private static readonly Geometry RefreshPath = NotebookInk.Parse("M19.3 12.5 C 19.1 16.8, 15.7 20.1, 11.6 20 C 7.4 19.9, 4.2 16.4, 4.4 12.2 C 4.6 8, 8 4.6, 12.2 4.7 C 14.6 4.8, 16.6 5.9, 18 7.6 M18.7 3.3 C 18.6 4.8, 18.4 6.3, 18.2 7.8 C 16.8 7.7, 15.3 7.5, 13.9 7.4");
    private static readonly Geometry ArrowPath = NotebookInk.Parse("M3.5 12.3 C 9 11.7, 14.5 12.1, 19.8 11.9 M14.6 6.8 C 16.4 8.6, 18.2 10.2, 20.2 11.9 C 18.3 13.7, 16.5 15.4, 14.8 17.2");
    private static readonly Geometry CrossPath = NotebookInk.Parse("M5.8 5.6 C 10.1 10, 14.1 14.2, 18.5 18.7 M18.3 5.4 C 14 9.8, 10 14.2, 5.6 18.5");

    public static readonly DependencyProperty KindProperty = DependencyProperty.Register(
        nameof(Kind), typeof(DoodleKind), typeof(DoodleIcon),
        new FrameworkPropertyMetadata(DoodleKind.Copy, FrameworkPropertyMetadataOptions.AffectsRender));

    public static readonly DependencyProperty ForegroundProperty = TextElement.ForegroundProperty.AddOwner(
        typeof(DoodleIcon),
        new FrameworkPropertyMetadata(NotebookInk.Ink, FrameworkPropertyMetadataOptions.Inherits | FrameworkPropertyMetadataOptions.AffectsRender));

    public DoodleKind Kind
    {
        get => (DoodleKind)GetValue(KindProperty);
        set => SetValue(KindProperty, value);
    }

    public Brush Foreground
    {
        get => (Brush)GetValue(ForegroundProperty);
        set => SetValue(ForegroundProperty, value);
    }

    protected override void OnRender(DrawingContext dc)
    {
        Geometry geometry = Kind switch
        {
            DoodleKind.Check => CheckPath,
            DoodleKind.Share => SharePath,
            DoodleKind.Refresh => RefreshPath,
            DoodleKind.Arrow => ArrowPath,
            DoodleKind.Cross => CrossPath,
            _ => CopyPath,
        };
        NotebookInk.PushViewBox(dc, RenderSize, new Rect(0, 0, 24, 24));
        dc.DrawGeometry(null, NotebookInk.RoundPen(Foreground, 2.2), geometry);
        dc.Pop();
        dc.Pop();
    }
}

public enum MascotMood
{
    Idle,
    Wait,
    Ok,
    Happy,
    Wow,
}

// The LiteDesk pointer from the landing page: a white cursor in marker ink
// with a teal offset outline and googly eyes. Its face reports state.
public class MascotView : FrameworkElement
{
    private static readonly Rect ViewBox = new(-6, -10, 132, 150);
    private static readonly Geometry Shadow = NotebookInk.Parse("M20 13 L104 92 L66 93 L47 131 Z");
    private static readonly Geometry Body = NotebookInk.Parse("M15 7 C 40 30, 75 62, 100 87 C 88 88, 74 87, 62 88 C 56 101, 50 114, 43 127 C 34 88, 24 47, 15 7 Z");
    private static readonly Geometry Ticks = NotebookInk.Parse("M13 3 l-3 -9 M19 4 l2 -10 M24 8 l6 -7");
    private static readonly Geometry HappyEyes = NotebookInk.Parse("M30 56 q6 -7 12 0 M47 56 q6 -7 12 0");
    private static readonly Geometry MouthIdle = NotebookInk.Parse("M40 72 q6 5 12 0");
    private static readonly Geometry MouthWait = NotebookInk.Parse("M41 74 h10");
    private static readonly Geometry MouthOk = NotebookInk.Parse("M39 71 q7 7 14 0");
    private static readonly Geometry MouthHappy = NotebookInk.Parse("M37 70 q9 13 18 0 z");
    private static readonly Geometry MouthWow = NotebookInk.Parse("M46 70 a3.4 4 0 1 0 0.1 0 z");

    public static readonly DependencyProperty MoodProperty = DependencyProperty.Register(
        nameof(Mood), typeof(MascotMood), typeof(MascotView),
        new FrameworkPropertyMetadata(MascotMood.Idle, FrameworkPropertyMetadataOptions.AffectsRender));

    public MascotMood Mood
    {
        get => (MascotMood)GetValue(MoodProperty);
        set => SetValue(MoodProperty, value);
    }

    protected override void OnRender(DrawingContext dc)
    {
        if (RenderSize.Width <= 0 || RenderSize.Height <= 0) return;
        Brush ink = NotebookInk.Ink;
        NotebookInk.PushViewBox(dc, RenderSize, ViewBox);

        dc.DrawGeometry(null, NotebookInk.RoundPen(NotebookInk.Teal, 5), Shadow);
        dc.DrawGeometry(Brushes.White, NotebookInk.RoundPen(ink, 3.6), Body);
        dc.DrawGeometry(null, NotebookInk.RoundPen(ink, 3), Ticks);

        var eyePen = NotebookInk.RoundPen(ink, 2.6);
        dc.DrawEllipse(Brushes.White, eyePen, new Point(36, 55), 7, 7);
        dc.DrawEllipse(Brushes.White, eyePen, new Point(53, 55), 7, 7);

        if (Mood == MascotMood.Happy)
        {
            dc.DrawGeometry(null, NotebookInk.RoundPen(ink, 2.8), HappyEyes);
        }
        else
        {
            (double dx, double dy) = Mood switch
            {
                MascotMood.Idle => (1.6, -1.6),
                MascotMood.Wait => (-1.8, -2.0),
                MascotMood.Ok => (0.6, 0.4),
                _ => (0.0, 0.0),
            };
            dc.DrawEllipse(ink, null, new Point(36 + dx, 55 + dy), 3.2, 3.2);
            dc.DrawEllipse(ink, null, new Point(53 + dx, 55 + dy), 3.2, 3.2);
        }

        Geometry mouth = Mood switch
        {
            MascotMood.Wait => MouthWait,
            MascotMood.Ok => MouthOk,
            MascotMood.Happy => MouthHappy,
            MascotMood.Wow => MouthWow,
            _ => MouthIdle,
        };
        Brush? mouthFill = Mood switch
        {
            MascotMood.Happy => NotebookInk.Pink,
            MascotMood.Wow => ink,
            _ => null,
        };
        dc.DrawGeometry(mouthFill, NotebookInk.RoundPen(ink, 2.8), mouth);

        dc.Pop();
        dc.Pop();
    }
}
