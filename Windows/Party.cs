using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace DeltaPet;

internal sealed class Party : IDisposable
{
    readonly bool testing;
    internal readonly Assets Assets;
    internal readonly Audio Audio;
    internal readonly List<Pet> Pets = new();
    internal readonly List<Bolt> Bolts = new();
    readonly Random random = new();
    readonly DispatcherTimer timer;
    readonly Window overlay;
    readonly Stage stage;
    readonly Forms.NotifyIcon tray;
    Window? chooser;
    bool checkingForUpdates;
    Point offset;
    internal Point FireCenter;
    internal bool Rest,
        Hidden,
        Paused;
    internal double Scale = 2;
    int clock;
    Rect[] screens = Native.Screens();

    // Keep the established settings location so upgrades preserve user preferences.
    readonly string preferences = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "DesktopParty",
        "preferences.json"
    );

    internal Party(Assets a, bool testing = false)
    {
        this.testing = testing;
        Assets = a;
        Audio = new(a);
        var s = screens[0];
        int i = 0;
        foreach (string id in new[] { "kris", "susie", "ralsei" })
            Pets.Add(new(id, new Point(s.Left + s.Width / 2 + (i++ - 1) * 90, s.Bottom - 80)));
        if (!testing)
            Load();
        foreach (var pet in Pets)
            CreateBody(pet);
        overlay = Native.Window(1, 1);
        stage = new Stage { Paint = Draw };
        overlay.Content = stage;
        overlay.SourceInitialized += (_, _) => Native.Style(overlay, true);
        ResizeOverlay();
        overlay.Show();
        tray = new Forms.NotifyIcon
        {
            Icon =
                System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!)
                ?? System.Drawing.SystemIcons.Application,
            Text = "DeltaPet",
            Visible = true,
        };
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Gather friends", null, (_, _) => Gather());
        menu.Items.Add("Show / hide", null, (_, _) => ToggleVisible());
        menu.Items.Add(
            "Pause / resume walking",
            null,
            (_, _) =>
            {
                Paused = !Paused;
                Save();
            }
        );
        menu.Items.Add(
            "Sound on / off",
            null,
            (_, _) =>
            {
                Audio.Muted = !Audio.Muted;
                Audio.Fire(Rest && !Hidden);
                Save();
            }
        );
        foreach (int scale in new[] { 1, 2, 3 })
            menu.Items.Add(
                $"Size ×{scale}",
                null,
                (_, _) =>
                {
                    Scale = scale;
                    if (Rest)
                        Seat();
                    PositionBodies();
                    Save();
                }
            );
        menu.Items.Add("Quit", null, (_, _) => Application.Current.Shutdown());
        tray.ContextMenuStrip = menu;
        tray.DoubleClick += (_, _) => Application.Current.Dispatcher.Invoke(ToggleVisible);
        timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.0 / 30) };
        timer.Tick += (_, _) => Step();
        timer.Start();
        PositionBodies();
    }

    internal void BeginDrag(Pet pet)
    {
        if (Rest)
            return;
        if (pet.Action >= 0)
            Audio.StopOneShots();
        pet.Action = -1;
        pet.Direction = "down";
        pet.WalkLeft = 0;
        pet.Wait = 90;
    }

    void CreateBody(Pet pet)
    {
        var w = Native.Window(60, 90);
        pet.Body = w;
        w.Background = new SolidColorBrush(Color.FromArgb(1, 0, 0, 0));
        w.SourceInitialized += (_, _) => Native.Style(w, false);
        Point start = new(),
            original = new();
        bool moving = false,
            pressed = false;
        DateTime down = default;
        w.MouseLeftButtonDown += (_, e) =>
        {
            CloseChooser();
            start = Native.Cursor();
            original = pet.Feet;
            moving = false;
            pressed = true;
            pet.Held = true;
            down = DateTime.UtcNow;
            w.CaptureMouse();
            e.Handled = true;
        };
        w.MouseMove += (_, e) =>
        {
            if (!pressed)
                return;
            var delta = Native.Cursor() - start;
            if (!moving && delta.Length >= 4)
            {
                BeginDrag(pet);
                moving = true;
            }
            if (moving)
            {
                if (Rest)
                {
                    var desired = FireCenter + (original + delta - pet.Feet);
                    FireCenter = desired;
                    Seat();
                }
                else
                    pet.Feet = Clamp(original + delta);
                pet.Home = pet.Feet;
                PositionBodies();
                stage.InvalidateVisual();
            }
        };
        w.MouseLeftButtonUp += (_, e) =>
        {
            if (!pressed)
                return;
            pressed = false;
            pet.Held = false;
            w.ReleaseMouseCapture();
            if (!moving && (DateTime.UtcNow - down).TotalSeconds < .33)
                Attack(pet);
            Save();
            e.Handled = true;
        };
        w.LostMouseCapture += (_, _) =>
        {
            pressed = false;
            pet.Held = false;
        };
        w.MouseRightButtonUp += (_, e) =>
        {
            OpenChooser(pet);
            e.Handled = true;
        };
        w.Show();
    }

    internal Point Clamp(Point p)
    {
        var s = screens.FirstOrDefault(r => r.Contains(p));
        if (s.IsEmpty || s.Width == 0)
            s = screens
                .OrderBy(r =>
                    Math.Pow(r.X + r.Width / 2 - p.X, 2) + Math.Pow(r.Y + r.Height / 2 - p.Y, 2)
                )
                .First();
        return new Point(
            Math.Clamp(p.X, s.Left + 35 * Scale, s.Right - 35 * Scale),
            Math.Clamp(p.Y, s.Top + 70 * Scale, s.Bottom - 8)
        );
    }

    void ResizeOverlay()
    {
        screens = Native.Screens();
        double left = screens.Min(s => s.Left),
            top = screens.Min(s => s.Top),
            right = screens.Max(s => s.Right),
            bottom = screens.Max(s => s.Bottom);
        offset = new Point(left, top);
        overlay.Left = left;
        overlay.Top = top;
        overlay.Width = right - left;
        overlay.Height = bottom - top;
    }

    internal void PositionBodies()
    {
        foreach (var p in Pets)
        {
            p.Body.Width = (p.Id == "susie" ? 30 : 24) * Scale;
            p.Body.Height = (p.Id == "susie" ? 43 : 41) * Scale;
            p.Body.Left = p.Feet.X - p.Body.Width / 2;
            p.Body.Top = p.Feet.Y - p.Body.Height;
            if (p.Enabled && !Hidden)
                p.Body.Show();
            else
                p.Body.Hide();
        }
    }

    internal void Show()
    {
        Hidden = false;
        overlay.Show();
        PositionBodies();
        Audio.Fire(Rest);
    }

    void ToggleVisible()
    {
        Hidden = !Hidden;
        if (Hidden)
        {
            Audio.StopOneShots();
            CloseChooser();
            overlay.Hide();
            foreach (var p in Pets)
                p.Body.Hide();
            Audio.Fire(false);
        }
        else
            Show();
    }

    void Gather()
    {
        Show();
        var cursor = Clamp(Native.Cursor());
        if (Rest)
        {
            FireCenter = cursor;
            Seat();
        }
        else
        {
            int i = 0;
            foreach (var p in Pets)
            {
                p.Feet = p.Home = Clamp(cursor + new Vector((i++ - 1) * 45 * Scale, 0));
                p.Action = -1;
            }
        }
        PositionBodies();
        Save();
    }

    internal void Attack(Pet p)
    {
        if (Rest)
        {
            Audio.Play("move");
            return;
        }
        if (p.Action >= 0)
            return;
        p.Action = 0;
        p.WalkLeft = 0;
        p.Direction = "down";
        Audio.Play(
            p.Id == "susie" ? "charge"
            : p.Id == "ralsei" ? "voice"
            : "select"
        );
    }

    internal void Step()
    {
        clock++;
        if (clock % 90 == 0)
        {
            ResizeOverlay();
            if (Rest)
                Seat();
            else
                foreach (var p in Pets.Where(p => !p.Held))
                    p.Feet = Clamp(p.Feet);
        }
        if (Hidden || chooser != null)
            return;
        foreach (var p in Pets.Where(p => p.Enabled && !p.Held))
        {
            p.Tick++;
            if (p.Action >= 0)
            {
                p.Action++;
                int t = p.Action;
                if (p.Id == "kris")
                {
                    if (t == 3)
                        Audio.Play("sword");
                    if (t >= 20)
                        p.Action = -1;
                }
                else if (p.Id == "susie")
                {
                    if (t < 45)
                        p.Side = Native.Cursor().X >= p.Feet.X ? 1 : -1;
                    if (t == 45)
                    {
                        Bolts.Add(
                            new Bolt(
                                p.Feet + new Vector(3 * p.Side * Scale, -29 * Scale),
                                Native.Cursor(),
                                Scale,
                                p.Side
                            )
                        );
                        Audio.Play("swing");
                    }
                    if (t >= 63 && !Bolts.Any(b => b.Age < b.Arrival))
                        p.Action = -1;
                }
                else
                {
                    if (new[] { 2, 4, 6, 10, 12, 14 }.Contains(t))
                        Audio.Play("voice");
                    if (t == 28)
                        Audio.Play("cast");
                    if (t == 44)
                        Audio.Play("heal");
                    if (t >= 65)
                        p.Action = -1;
                }
            }
            else if (!Rest && !Paused)
            {
                if (p.Wait-- > 0)
                    continue;
                if (p.WalkLeft <= 0)
                {
                    p.Direction = new[] { "left", "right", "up", "down" }[random.Next(4)];
                    p.WalkLeft = random.Next(36, 112) * Scale;
                }
                var d = p.Direction switch
                {
                    "left" => new Vector(-1, 0),
                    "right" => new Vector(1, 0),
                    "up" => new Vector(0, -1),
                    _ => new Vector(0, 1),
                };
                var next = Clamp(p.Feet + d * .83 * Scale);
                if (
                    Math.Abs(next.X - p.Home.X) > 200 * Scale
                    || Math.Abs(next.Y - p.Home.Y) > 85 * Scale
                    || Pets.Any(other =>
                        other != p
                        && other.Enabled
                        && Math.Abs(other.Feet.X - next.X) < 23 * Scale
                        && Math.Abs(other.Feet.Y - next.Y) < 16 * Scale
                    )
                )
                    p.WalkLeft = 0;
                else
                {
                    p.Feet = next;
                    p.WalkLeft -= .83 * Scale;
                }
                if (p.WalkLeft <= 0)
                {
                    p.Wait = random.Next(42, 142);
                    p.Direction = "down";
                }
            }
        }
        foreach (var b in Bolts)
        {
            b.Age++;
            if (b.Age == b.Arrival)
                Audio.Play("hit");
        }
        Bolts.RemoveAll(b => b.Finished);
        PositionBodies();
        stage.InvalidateVisual();
    }

    internal void Draw(DrawingContext dc)
    {
        if (Rest)
            DrawFire(dc);
        foreach (var p in Pets.Where(p => p.Enabled).OrderBy(p => p.Feet.Y))
            DrawPet(dc, p, Bolt.Local(p.Feet, offset));
        foreach (var b in Bolts)
            b.Draw(dc, Assets, offset);
    }

    internal void DrawPet(DrawingContext dc, Pet p, Point feet)
    {
        string key = p.Id + "_" + p.Direction;
        int f = p.WalkLeft > 0 ? p.Tick / 5 % 4 : 0;
        bool flip = false;
        int t = p.Action;
        if (Rest)
        {
            key = p.Id + "_sit";
            f = 0;
            flip = p.Feet.X > FireCenter.X;
            if (p.Id == "susie")
            {
                double time = clock / 30.0;
                var phase = (time + 1.64) % 4.35;
                f = phase < .83 ? 0 : phase < 1.48 ? 1 : phase < 2.41 ? 2 : phase < 3.16 ? 1 : 0;
                if ((time + 7) % 12.8 < 1.14)
                    key = "susie_glance";
            }
        }
        else if (t >= 0)
        {
            if (p.Id == "kris")
            {
                key = t < 3 ? "kris_ready" : "kris_swing";
                f = t < 3 ? 0 : Math.Min(6, (t - 3) / 2);
            }
            else if (p.Id == "susie")
            {
                key = t < 35 || t >= 63 ? "susie_ready" : "susie_cast";
                f =
                    t < 35 ? t / 5 % 4
                    : t >= 63 ? 0
                    : (t - 35) / 2;
                flip = p.Side < 0;
            }
            else
            {
                key =
                    t < 28 ? "ralsei_blush"
                    : t < 36 ? "ralsei_ready"
                    : "ralsei_cast";
                f =
                    t < 28 ? 0
                    : t < 36 ? (t - 28) / 2
                    : Math.Min(10, (t - 36) / 2);
            }
        }
        Assets.Draw(dc, key, f, feet, Scale, flip);
        if (p.Id == "susie" && t >= 0 && t < 35)
            for (int i = 0; i < 6; i++)
            {
                int age = (t + 3 * i) % 18;
                if (t + 1 < 3 * i)
                    continue;
                double angle = i * 2.4 + age * .035,
                    r = (18 - age) * 1.12 * Scale;
                Assets.Draw(
                    dc,
                    "star",
                    age / 3,
                    feet
                        + new Vector(
                            19 * p.Side * Scale + Math.Cos(angle) * r,
                            -46 * Scale + Math.Sin(angle) * r
                        ),
                    Scale,
                    false,
                    .85
                );
            }
        if (p.Id == "ralsei" && t >= 44 && t < 64)
            for (int i = 0; i < 10; i++)
            {
                int age = t - 44 - i / 2;
                if (age < 0 || age > 15)
                    continue;
                double x = (i % 2 == 0 ? 1 : -1) * (4 + i * 7 % 13 + age * .55),
                    y = -(2 + i * 13 % 29 + age * (3.5 + i % 3 * .4) - .1 * age * age);
                Assets.Draw(
                    dc,
                    "sparkle",
                    age / 4,
                    feet + new Vector(x * Scale, y * Scale),
                    Scale * .6,
                    false,
                    Math.Min(1, (16 - age) / 9.0),
                    i * 2.4 - Math.Max(0, age - 5) * .175
                );
            }
    }

    internal void ToggleRest()
    {
        Rest = !Rest;
        Audio.StopOneShots();
        Bolts.Clear();
        foreach (var p in Pets)
            p.Action = -1;
        if (Rest)
        {
            FireCenter = Clamp(Pets.First(p => p.Enabled).Feet + new Vector(0, 10 * Scale));
            foreach (var p in Pets)
                p.Before = p.Feet;
            Seat();
        }
        else
            foreach (var p in Pets)
                p.Feet = Clamp(p.Before);
        PositionBodies();
        Audio.Fire(Rest && !Hidden);
        Save();
        stage.InvalidateVisual();
    }

    internal void Seat()
    {
        var enabled = Pets.Where(p => p.Enabled)
            .OrderBy(p =>
                p.Id == "kris" ? 0
                : p.Id == "ralsei" ? 1
                : 2
            )
            .ToArray();
        for (int i = 0; i < enabled.Length; i++)
        {
            double x =
                enabled.Length == 1 ? 0
                : enabled.Length == 2 ? (i == 0 ? -33 : 33)
                : i == 0 ? -33
                : i == 1 ? 0
                : 33;
            enabled[i].Feet = FireCenter + new Vector(x * Scale, x == 0 ? -25 * Scale : -8 * Scale);
        }
        // Translate the complete scene once; never clamp individual seated pets.
        var bounds = CampBounds();
        var screen = screens.FirstOrDefault(s => s.Contains(FireCenter));
        if (screen.Width == 0)
            screen = screens
                .OrderBy(s =>
                    (
                        new Point(s.Left + s.Width / 2, s.Top + s.Height / 2) - FireCenter
                    ).LengthSquared
                )
                .First();
        double dx =
            bounds.Width > screen.Width
                ? screen.Left + (screen.Width - bounds.Width) / 2 - bounds.Left
                : Math.Clamp(bounds.Left, screen.Left, screen.Right - bounds.Width) - bounds.Left;
        double dy =
            bounds.Height > screen.Height
                ? screen.Top + (screen.Height - bounds.Height) / 2 - bounds.Top
                : Math.Clamp(bounds.Top, screen.Top, screen.Bottom - bounds.Height) - bounds.Top;
        var shift = new Vector(dx, dy);
        FireCenter += shift;
        foreach (var pet in enabled)
            pet.Feet += shift;
    }

    internal Rect CampBounds()
    {
        var bounds = new Rect(
            FireCenter.X - 55 * Scale,
            FireCenter.Y - 50 * Scale,
            110 * Scale,
            76 * Scale
        );
        foreach (var pet in Pets.Where(p => p.Enabled))
        {
            double halfWidth = (pet.Id == "susie" ? 15 : 12),
                height = pet.Id == "susie" ? 43 : 41;
            foreach (var key in new[] { pet.Id + "_sit", pet.Id + "_glance" })
                if (Assets.Sprites.TryGetValue(key, out var frames))
                    foreach (var frame in frames)
                    {
                        halfWidth = Math.Max(
                            halfWidth,
                            Math.Max(frame.X, frame.Image.PixelWidth - frame.X)
                        );
                        height = Math.Max(height, frame.Y);
                    }
            bounds.Union(
                new Rect(
                    pet.Feet.X - halfWidth * Scale,
                    pet.Feet.Y - height * Scale,
                    halfWidth * 2 * Scale,
                    (height + 2) * Scale
                )
            );
        }
        return bounds;
    }

    internal void DrawFire(DrawingContext dc)
    {
        var c = Bolt.Local(FireCenter, offset);
        dc.PushTransform(new TranslateTransform(c.X, c.Y));
        dc.PushTransform(new ScaleTransform(Scale, Scale));
        double t = clock / 3;
        double heat = .90 + .08 * Math.Sin(t * 1.8) + .06 * Math.Sin(t * .71);
        static Color Ink(int rgb, double alpha = 1) =>
            Color.FromArgb(
                (byte)Math.Clamp(alpha * 255, 0, 255),
                (byte)(rgb >> 16),
                (byte)(rgb >> 8),
                (byte)rgb
            );
        void Box(int x, int y, int w, int h, int rgb, double alpha = 1) =>
            dc.DrawRectangle(new SolidColorBrush(Ink(rgb, alpha)), null, new Rect(x, -y - h, w, h));
        void Glow(double y, double radius, double alpha, double squash = 1)
        {
            var brush = new RadialGradientBrush();
            brush.GradientStops.Add(new GradientStop(Ink(0xff941f, alpha * heat), 0));
            brush.GradientStops.Add(new GradientStop(Ink(0xff400a, alpha * heat * .38), .5));
            brush.GradientStops.Add(new GradientStop(Ink(0xff3b0a, 0), 1));
            dc.DrawEllipse(brush, null, new Point(0, -y), radius, radius * squash);
        }
        foreach (var pet in Pets.Where(p => p.Enabled))
        {
            int x = (int)((pet.Feet.X - FireCenter.X) / Scale);
            int y = (int)((FireCenter.Y - pet.Feet.Y) / Scale);
            Box(x - 12, y - 1, 24, 3, 0x1c1024, .25);
            Box(x - 9, y - 2, 18, 1, 0x1c1024, .16);
        }
        Box(-15, -3, 30, 5, 0x211329, .34);
        Box(-11, -4, 22, 1, 0x211329, .22);
        Glow(9, 55, .17, .46);
        Glow(0, 46, .35, .42);
        Glow(10, 32, .38);
        void Stone(int x, int y, int width)
        {
            Box(x, y, width, 3, 0x27192c);
            Box(x + 1, y + 3, width - 2, 1, 0x27192c);
            Box(x + 1, y + 1, width - 2, 2, 0x685060);
            Box(x + 1, y + 2, width - 3, 1, 0xab7462);
            Box(x + 2, y + 3, width - 4, 1, 0xf29553);
        }
        static int Round(double value) => (int)Math.Round(value, MidpointRounding.AwayFromZero);
        foreach (int x in new[] { -12, -6, 0, 6 })
            Stone(x, 3, 6);
        for (int x = -10; x <= 10; x++)
        {
            int y = 2 + Round(x * .19);
            Box(x, y - 2, 1, 6, 0x361727);
            Box(x, y, 1, 3, 0x934328);
            Box(x, y + 2, 1, 1, 0xff8940);
            Box(x, 2 - y, 1, 5, 0x381623);
            Box(x, 3 - y, 1, 3, 0x713120);
            Box(x, 5 - y, 1, 1, 0xce5a25);
        }
        void Tongue(int x, int height, double width, double phase, int ink)
        {
            for (int row = 0; row < height; row++)
            {
                double u = (double)row / height;
                double drift =
                    (1.8 * Math.Sin(phase + u * 5 - t * .84) + 1.2 * Math.Sin(phase + t * .43)) * u;
                int radius = Round(
                    width * Math.Pow(1 - u, .83) * (.8 + .2 * Math.Sin(u * 7 + phase + t))
                );
                Box(x + Round(drift) - radius, 3 + row, 2 * radius + 1, 1, ink);
            }
        }
        int height = (int)(17 * heat + 2 * Math.Sin(t * .88));
        Tongue(-5, 10 + (int)(3 * Math.Sin(t)), 4, 0, 0xe53d20);
        Tongue(5, 12 + (int)(3 * Math.Cos(t * .65)), 4, 1, 0xf24718);
        Tongue(0, height + 2, 7, 1.7, 0xff5716);
        Tongue(-4, 10 + (int)(2 * Math.Sin(t)), 3, .3, 0xff9e16);
        Tongue(4, 9 + (int)(2 * Math.Cos(t)), 3, 1, 0xffac24);
        Tongue(0, height, 6, 1.7, 0xffa419);
        Tongue(-1, (int)(10 * heat), 5, 1.2, 0xffec55);
        Tongue(2, 6 + (int)(2 * Math.Sin(t)), 3, .4, 0xffec55);
        Tongue(0, (int)(6 * heat), 3, 2, 0xfffed1);
        foreach (
            var (x, y, width) in new[]
            {
                (-16, 0, 6),
                (-12, -3, 7),
                (-6, -5, 6),
                (0, -5, 7),
                (7, -3, 6),
                (11, 0, 5),
            }
        )
            Stone(x, y, width);
        for (int i = 0; i < 5; i++)
        {
            double duration = 19 + i * 7 % 17;
            double progress = (t + i * 7) % duration / duration;
            double y = 10 + progress * (19 + i * 13 % 17);
            double x =
                5 * Math.Sin(i * 13) + Math.Sin(t * .32 + i) * 3 + progress * (i % 2 == 0 ? 8 : -8);
            Box(
                (int)x,
                (int)y,
                1,
                i % 3 == 0 ? 2 : 1,
                i % 2 == 0 ? 0xffde63 : 0xff8430,
                Math.Sin(Math.PI * progress) * .95
            );
        }
        dc.Pop();
        dc.Pop();
    }

    void OpenChooser(Pet pet)
    {
        CloseChooser();
        Audio.Pause(true);
        Audio.Play("open");
        var panel = new StackPanel { Background = Brushes.Black };
        var border = new Border
        {
            BorderBrush = Brushes.White,
            BorderThickness = new Thickness(3),
            Child = panel,
        };
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        panel.Children.Add(row);
        foreach (var p in Pets)
        {
            var col = new StackPanel { Width = 96 };
            var button = new Button
            {
                Background = Brushes.Black,
                BorderThickness = new Thickness(0),
                ToolTip = p.Id,
                Padding = new Thickness(5),
            };
            var art = new Stage
            {
                Width = 78,
                Height = 90,
                Paint = dc =>
                {
                    Assets.Draw(dc, p.Id + "_face", 0, new Point(39, 66), 2);
                    Assets.Draw(dc, p.Id + "_name", 0, new Point(39, 84), 1);
                },
            };
            button.Content = art;
            button.Click += (_, _) =>
            {
                foreach (var other in Pets)
                    other.Enabled = other == p;
                Audio.StopOneShots();
                Audio.Play("select");
                if (Rest)
                    Seat();
                PositionBodies();
                Save();
                CloseChooser();
            };
            col.Children.Add(button);
            var check = new CheckBox
            {
                IsChecked = p.Enabled,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 2, 0, 10),
                ToolTip = "Show " + p.Id,
            };
            check.Click += (_, _) =>
            {
                if (check.IsChecked != true && Pets.Count(x => x.Enabled) == 1)
                {
                    check.IsChecked = true;
                    return;
                }
                p.Enabled = check.IsChecked == true;
                if (!p.Enabled)
                {
                    p.Action = -1;
                    Audio.StopOneShots();
                }
                Audio.Play("select");
                if (Rest)
                    Seat();
                PositionBodies();
                stage.InvalidateVisual();
                Save();
            };
            col.Children.Add(check);
            row.Children.Add(col);
        }
        panel.Children.Add(CreateFooter(
            async (_, _) => await CheckForUpdates(),
            (_, _) =>
            {
                CloseChooser();
                Application.Current.Shutdown();
            }
        ));
        chooser = Native.Window(300, 178);
        chooser.Content = border;
        var screen = screens.FirstOrDefault(s => s.Contains(pet.Feet));
        if (screen.Width == 0)
            screen = screens[0];
        chooser.Left = Math.Clamp(pet.Feet.X + 30 * Scale, screen.Left, screen.Right - 300);
        chooser.Top = Math.Clamp(pet.Feet.Y - 180, screen.Top, screen.Bottom - 178);
        chooser.Deactivated += (_, _) => CloseChooser();
        chooser.ShowActivated = true;
        chooser.Show();
        chooser.Activate();
    }

    internal StackPanel CreateFooter(RoutedEventHandler check, RoutedEventHandler quit)
    {
        var footer = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        var fire = new Button
        {
            Content = Icon(true),
            FontSize = 25,
            Width = 108,
            Height = 45,
            Background = Brushes.Black,
            Foreground = Brushes.White,
            ToolTip = "Campfire",
        };
        fire.Click += (_, _) =>
        {
            ToggleRest();
        };
        footer.Children.Add(fire);
        var sound = new Button
        {
            Content = Icon(false),
            FontSize = 25,
            Width = 108,
            Height = 45,
            Background = Brushes.Black,
            Foreground = Brushes.White,
            ToolTip = "Campfire sound",
        };
        sound.Click += (_, _) =>
        {
            Audio.FireMuted = !Audio.FireMuted;
            sound.Content = Icon(false);
            Audio.Fire(Rest && !Hidden);
            Save();
        };
        footer.Children.Add(sound);
        footer.Children.Add(new UtilityButton(false, check));
        footer.Children.Add(new UtilityButton(true, quit));
        return footer;
    }

    async Task CheckForUpdates()
    {
        CloseChooser();
        if (checkingForUpdates)
            return;
        checkingForUpdates = true;
        try
        {
            var latest = await Updates.LatestAsync();
            if (overlay.Dispatcher.HasShutdownStarted || !overlay.IsLoaded)
                return;
            if (latest <= Updates.Installed)
            {
                MessageBox.Show(overlay, $"DeltaPet {Updates.Installed} is up to date.", "DeltaPet");
                return;
            }
            if (MessageBox.Show(
                overlay,
                $"DeltaPet {latest} is available. Open the download page?",
                "DeltaPet",
                MessageBoxButton.YesNo,
                MessageBoxImage.Information
            ) == MessageBoxResult.Yes)
                Process.Start(new ProcessStartInfo(Updates.Site) { UseShellExecute = true });
        }
        catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or FormatException)
        {
            if (!overlay.Dispatcher.HasShutdownStarted && overlay.IsLoaded)
                MessageBox.Show(overlay, "Could not check for updates. Please try again later.", "DeltaPet");
        }
        catch (Win32Exception)
        {
            if (!overlay.Dispatcher.HasShutdownStarted && overlay.IsLoaded)
                MessageBox.Show(overlay, "Could not open the download page. Visit " + Updates.Site, "DeltaPet");
        }
        finally
        {
            checkingForUpdates = false;
        }
    }

    Stage Icon(bool flame)
    {
        return new Stage
        {
            Width = 35,
            Height = 34,
            Paint = dc =>
            {
                if (flame)
                {
                    dc.DrawRectangle(Brushes.SaddleBrown, null, new Rect(5, 27, 26, 4));
                    dc.DrawRectangle(Brushes.OrangeRed, null, new Rect(8, 14, 21, 13));
                    dc.DrawRectangle(Brushes.OrangeRed, null, new Rect(14, 5, 7, 15));
                    dc.DrawRectangle(Brushes.Orange, null, new Rect(12, 17, 13, 10));
                    dc.DrawRectangle(Brushes.LightGoldenrodYellow, null, new Rect(16, 21, 6, 6));
                }
                else
                {
                    dc.DrawRectangle(Brushes.White, null, new Rect(5, 13, 6, 10));
                    dc.DrawRectangle(Brushes.White, null, new Rect(11, 9, 4, 18));
                    dc.DrawRectangle(Brushes.White, null, new Rect(15, 6, 4, 24));
                    if (Audio.FireMuted)
                    {
                        dc.DrawLine(new Pen(Brushes.Red, 3), new Point(23, 12), new Point(32, 23));
                        dc.DrawLine(new Pen(Brushes.Red, 3), new Point(32, 12), new Point(23, 23));
                    }
                    else
                    {
                        dc.DrawRectangle(Brushes.White, null, new Rect(23, 12, 3, 12));
                        dc.DrawRectangle(Brushes.White, null, new Rect(29, 7, 3, 22));
                    }
                }
            },
        };
    }

    void CloseChooser()
    {
        var old = chooser;
        chooser = null;
        old?.Close();
        Audio.Pause(false);
    }

    internal void Save()
    {
        if (testing)
            return;
        Directory.CreateDirectory(Path.GetDirectoryName(preferences)!);
        var state = new Saved
        {
            Scale = Scale,
            Paused = Paused,
            Muted = Audio.Muted,
            FireMuted = Audio.FireMuted,
            Pets = Pets.Select(p => new SavedPet
                {
                    Id = p.Id,
                    X = p.Home.X,
                    Y = p.Home.Y,
                    Enabled = p.Enabled,
                })
                .ToArray(),
        };
        File.WriteAllText(preferences, JsonSerializer.Serialize(state));
    }

    void Load()
    {
        try
        {
            if (!File.Exists(preferences))
                return;
            var state = JsonSerializer.Deserialize<Saved>(File.ReadAllText(preferences));
            if (state == null)
                return;
            Scale = Math.Clamp(state.Scale, 1, 3);
            Paused = state.Paused;
            Audio.Muted = state.Muted;
            Audio.FireMuted = state.FireMuted;
            foreach (var saved in state.Pets)
            {
                var p = Pets.FirstOrDefault(p => p.Id == saved.Id);
                if (p != null)
                {
                    p.Feet = p.Home = Clamp(new Point(saved.X, saved.Y));
                    p.Enabled = saved.Enabled;
                }
            }
            if (!Pets.Any(p => p.Enabled))
                Pets[0].Enabled = true;
        }
        catch (JsonException) { }
        catch (IOException) { }
    }

    public void Dispose()
    {
        Save();
        timer.Stop();
        Audio.Dispose();
        tray.Dispose();
        CloseChooser();
        foreach (var p in Pets)
            p.Body.Close();
        overlay.Close();
    }

    internal sealed class Saved
    {
        public double Scale { get; set; } = 2;
        public bool Paused { get; set; }
        public bool Muted { get; set; }
        public bool FireMuted { get; set; }
        public SavedPet[] Pets { get; set; } = Array.Empty<SavedPet>();
    }

    internal sealed class SavedPet
    {
        public string Id { get; set; } = "";
        public double X { get; set; }
        public double Y { get; set; }
        public bool Enabled { get; set; }
    }
}
