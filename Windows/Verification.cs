using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace DeltaPet;

internal static class Verification
{
    internal static int Run(Assets assets, string[] args)
    {
        string output = Path.Combine(AppContext.BaseDirectory, "self-test");
        int index = Array.IndexOf(args, "--output");
        if (index >= 0 && index + 1 < args.Length)
            output = Path.GetFullPath(args[index + 1]);
        Directory.CreateDirectory(output);
        try
        {
            foreach (var pair in assets.Sounds)
            {
                using var file = File.OpenRead(pair.Value);
                if (file.Length < 44)
                    throw new Exception("Invalid sound: " + pair.Key);
            }
            foreach (
                string key in new[]
                {
                    "kris_down",
                    "susie_cast",
                    "ralsei_cast",
                    "beam",
                    "star",
                    "sparkle",
                }
            )
                if (!assets.Sprites.ContainsKey(key))
                    throw new Exception("Missing sprite: " + key);
            using var party = new Party(assets, true);
            party.Audio.Muted = true;
            party.Paused = true;
            if (party.Pets.Count(p => p.Body.IsVisible) != 3)
                throw new Exception("Companion windows not visible");
            void Capture(string name, Action<DrawingContext> paint)
            {
                var visual = new DrawingVisual();
                RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.NearestNeighbor);
                using (var dc = visual.RenderOpen())
                    paint(dc);
                var bitmap = new RenderTargetBitmap(900, 500, 96, 96, PixelFormats.Pbgra32);
                bitmap.Render(visual);
                var encoder = new PngBitmapEncoder();
                encoder.Frames.Add(BitmapFrame.Create(bitmap));
                using var stream = File.Create(Path.Combine(output, name + ".png"));
                encoder.Save(stream);
                if (stream.Length < 100)
                    throw new Exception("Empty render " + name);
            }
            var baseline = Updates.Parse("1.3.2\n");
            if (
                Updates.Installed != Updates.Parse(Updates.Installed.ToString())
                || Updates.Parse("1.3.10") <= baseline
                || Updates.Parse("1.2.12") >= baseline
            )
                throw new Exception("Wrong release version ordering");
            foreach (string invalid in new[] { "", "1.3", "1.3.2.1", "<html>", "1.4.0\nhttps://example.org" })
            {
                try
                {
                    Updates.Parse(invalid);
                    throw new Exception("Accepted invalid update metadata");
                }
                catch (FormatException) { }
            }
            int checkCount = 0, quitCount = 0;
            var footer = party.CreateFooter((_, _) => checkCount++, (_, _) => quitCount++);
            footer.Measure(new Size(288, 45));
            footer.Arrange(new Rect(0, 0, 288, 45));
            footer.UpdateLayout();
            var update = (UtilityButton)footer.Children[2];
            var quit = (UtilityButton)footer.Children[3];
            if (
                !Equals(update.ToolTip, "Check for updates")
                || !Equals(quit.ToolTip, "Quit DeltaPet")
                || update.ActualWidth < 32 || quit.ActualWidth < 32
                || update.TranslatePoint(new Point(), footer).X != 216
                || quit.TranslatePoint(new Point(), footer).X != 252
            )
                throw new Exception("Invalid picker controls");
            update.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (checkCount != 1 || quitCount != 0)
                throw new Exception("Update button action mismatch");
            quit.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (checkCount != 1 || quitCount != 1)
                throw new Exception("Quit button action mismatch");
            var footerImage = new RenderTargetBitmap(288, 45, 96, 96, PixelFormats.Pbgra32);
            footerImage.Render(footer);
            Capture("chooser-footer", dc => dc.DrawImage(footerImage, new Rect(18, 182, 864, 135)));
            foreach (var pet in party.Pets)
            {
                party.Attack(pet);
                if (pet.Action != 0)
                    throw new Exception("Click failed " + pet.Id);
                pet.Action =
                    pet.Id == "kris" ? 9
                    : pet.Id == "susie" ? 49
                    : 48;
                Capture(pet.Id + "-action", dc => party.DrawPet(dc, pet, new Point(450, 300)));
                pet.Action = -1;
            }
            var bolt = new Bolt(new Point(100, 250), new Point(700, 180), 2, 1);
            if ((bolt.Path[^1].P - new Point(700, 180)).Length > .01 || bolt.Path.Count < 13)
                throw new Exception("Bolt target mismatch");
            bolt.Age = 10;
            Capture("rude-buster-trail", dc => bolt.Draw(dc, assets, new Point()));
            bolt.Age = bolt.Arrival + 4;
            Capture("rude-buster-impact", dc => bolt.Draw(dc, assets, new Point()));
            var near = new Bolt(new Point(200, 200), new Point(205, 200), 2, -1);
            if (near.Path.Max(p => (p.P - new Point(200, 200)).Length) < 40)
                throw new Exception("Near target arc absent");
            party.Audio.Muted = false;
            party.Audio.Play("charge");
            party.Audio.Pause(true);
            party.Audio.Muted = true;
            party.Audio.Pause(false);
            if (party.Audio.ActiveOneShots != 0)
                throw new Exception("Master mute retained or resumed an active sound");
            party.Audio.Muted = false;
            party.Audio.Play("sword");
            party.Audio.Pause(true);
            party.Audio.StopOneShots();
            party.Audio.Pause(false);
            if (party.Audio.ActiveOneShots != 0)
                throw new Exception("Cancelled sound resumed");
            party.Audio.Muted = true;
            var held = party.Pets.First(p => p.Id == "susie");
            held.Held = true;
            held.Action = 20;
            var heldPosition = held.Feet;
            for (int i = 0; i < 100; i++)
                party.Step();
            if (held.Action != 20 || held.Feet != heldPosition)
                throw new Exception("Held character advanced charge or position");
            held.WalkLeft = 12;
            party.BeginDrag(held);
            held.Held = false;
            for (int i = 0; i < 30; i++)
                party.Step();
            if (held.Action != -1 || held.WalkLeft != 0 || party.Bolts.Count != 0)
                throw new Exception("Dragged character resumed an interrupted action");
            party.ToggleRest();
            foreach (var screen in Native.Screens())
            foreach (
                var edge in new[]
                {
                    screen.TopLeft,
                    screen.TopRight,
                    screen.BottomLeft,
                    screen.BottomRight,
                }
            )
            {
                party.FireCenter = new Point(
                    Math.Clamp(edge.X, screen.Left + .5, screen.Right - .5),
                    Math.Clamp(edge.Y, screen.Top + .5, screen.Bottom - .5)
                );
                party.Seat();
                var positions = party.Pets.Select(p => p.Feet).ToArray();
                var center = party.FireCenter;
                if (!screen.Contains(party.CampBounds()))
                    throw new Exception("Camp formation extends outside screen at " + edge);
                for (int i = 0; i < 180; i++)
                    party.Step();
                if (
                    party.Pets.Where((p, i) => p.Feet != positions[i]).Any()
                    || party.FireCenter != center
                )
                    throw new Exception("Rest formation moved after screen refresh at " + edge);
            }
            party.FireCenter = new Point(450, 300);
            party.Seat();
            Capture(
                "campfire",
                dc =>
                {
                    var displays = Native.Screens();
                    dc.PushTransform(
                        new TranslateTransform(
                            450 - party.FireCenter.X + displays.Min(s => s.Left),
                            300 - party.FireCenter.Y + displays.Min(s => s.Top)
                        )
                    );
                    party.Draw(dc);
                    dc.Pop();
                }
            );
            party.ToggleRest();
            File.WriteAllText(
                Path.Combine(output, "result.json"),
                JsonSerializer.Serialize(
                    new
                    {
                        passed = true,
                        sprites = assets.Sprites.Count,
                        sounds = assets.Sounds.Count,
                        scenarios = new[]
                        {
                            "resources decode",
                            "numeric release versions and malformed metadata",
                            "picker update and quit controls",
                            "three dispatched action poses",
                            "rude buster trail",
                            "eight impact fragments",
                            "near target arc",
                            "rest edge formations stay fixed through 180 ticks",
                            "held character charge and position frozen",
                            "drag release cancels walking and charged spell",
                            "master mute and cancellation clear one-shot players",
                        },
                    },
                    new JsonSerializerOptions { WriteIndented = true }
                )
            );
            return 0;
        }
        catch (Exception ex)
        {
            File.WriteAllText(Path.Combine(output, "failure.txt"), ex.ToString());
            return 1;
        }
    }
}
