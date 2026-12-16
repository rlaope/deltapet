using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace DeltaPet;

// Keep native Button input and accessibility while drawing our small pixel icons.
internal sealed class UtilityButton : Button
{
    static readonly string[] refresh =
    {
        "..###..",
        ".#...##",
        "#...###",
        "#.....#",
        "#......",
        ".#...#.",
        "..###..",
    };
    static readonly string[] cross =
    {
        "#.....#",
        ".#...#.",
        "..#.#..",
        "...#...",
        "..#.#..",
        ".#...#.",
        "#.....#",
    };
    readonly bool quit;

    internal UtilityButton(bool quit, RoutedEventHandler handler)
    {
        this.quit = quit;
        string label = quit ? "Quit DeltaPet" : "Check for updates";
        AutomationProperties.SetName(this, label);
        ToolTip = label;
        Width = Height = 36;
        Cursor = Cursors.Hand;
        OverridesDefaultStyle = true;
        SnapsToDevicePixels = true;
        RenderOptions.SetEdgeMode(this, EdgeMode.Aliased);
        MouseEnter += (_, _) => InvalidateVisual();
        MouseLeave += (_, _) => InvalidateVisual();
        IsKeyboardFocusedChanged += (_, _) => InvalidateVisual();
        Click += handler;
    }

    protected override void OnRender(DrawingContext dc)
    {
        dc.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
        var ink = IsMouseOver || IsKeyboardFocused
            ? (quit ? Brushes.Tomato : Brushes.Yellow)
            : Brushes.DarkGray;
        var pixels = quit ? cross : refresh;
        for (int y = 0; y < pixels.Length; y++)
        for (int x = 0; x < pixels[y].Length; x++)
            if (pixels[y][x] == '#')
                dc.DrawRectangle(ink, null, new Rect(11 + x * 2, 11 + y * 2, 2, 2));
    }
}
