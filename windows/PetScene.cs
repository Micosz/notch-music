namespace NotchMusic;

/// The cat and the dog, drawn pixel by pixel. The date decides everything: the month gives the scene,
/// the day one of seven games. The Mac draws the same in PetScene.swift; the checks compare the two.
public sealed class PetScene(int width)
{
    public const int Height = 18;
    private const int Ground = Height - 1;

    private enum Pose { Stand, Walk, Run, Sit, Paw, Sleep }
    private enum Hat { None, Party, Flower, Glasses, Straw, Coat, Witch, Santa }
    private static readonly Hat[] Hats =
        [Hat.Party, Hat.Flower, Hat.Glasses, Hat.Flower, Hat.Straw, Hat.None, Hat.Coat, Hat.None, Hat.None, Hat.Witch, Hat.None, Hat.Santa];

    private const uint White = 0xFFFFFF, Pink = 0xFF6FAE, Red = 0xE8323C, Orange = 0xFF8A1F, Grass = 0x4E9D4A, Wood = 0xA0703C, Slate = 0x5A6488;

    /// 0xAARRGGBB, row by row. Clear where nothing is drawn.
    public uint[] Pixels { get; } = new uint[width * Height];
    private readonly int _middle = width / 2;
    private double _time;
    private Hat _hat;

    /// The seven games in this week's order, a different one each day.
    public static int GameOn(DateTime day)
    {
        var days = (int)(day.Date - DateTime.UnixEpoch).TotalDays;
        var (week, weekday) = (Math.DivRem(days + 3, 7).Quotient, (days + 3) % 7);
        return Enumerable.Range(0, 7).OrderBy(game => Chance(week * 7 + game)).ElementAt(weekday);
    }

    /// Eight seconds of the month's scene, eight of the day's game, then out at the sides and back in.
    public void Draw(double time, int month, int game)
    {
        Array.Clear(Pixels);
        var way = width / 2.0 - 20;
        var walk = way / 30;
        _time = time % (walk * 2 + 16);
        _hat = Hats[month - 1];
        DrawBack(month, _time + 30);
        if (_time < 8) DrawScene(month, _time);
        else if (_time < 16) DrawGame(game, _time - 8);
        else
        {
            var since = _time - 16;
            var leaves = since < walk;
            var part = leaves ? since / walk : (since - walk) / walk;
            var away = 34 + way * (leaves ? part : 1 - part);
            Cat(_middle - away, leaves ? -1 : 1, Pose.Walk);
            Dog(_middle + away, leaves ? 1 : -1, Pose.Walk);
        }
    }

    // ---- Drawing

    private static double Chance(double seed)
    {
        var value = Math.Sin(seed * 127.1) * 43758.5;
        return value - Math.Floor(value);
    }

    private static int Round(double value) => (int)Math.Floor(value + 0.5);
    private static int Step(double value) => (int)Math.Floor(value);
    private static double Hop(double time, double speed = 5, double height = 3) => Math.Max(0, Math.Sin(time * speed)) * height;

    private void Box(double x, double y, int w, int h, uint color)
    {
        var (left, top) = (Round(x), Round(y));
        for (var row = Math.Max(0, top); row < Math.Min(Height, top + h); row++)
            for (var column = Math.Max(0, left); column < Math.Min(width, left + w); column++)
                Pixels[row * width + column] = 0xFF000000 | color;
    }

    private void Picture(double x, double y, string[] rows, params (char Key, uint Color)[] colors)
    {
        for (var row = 0; row < rows.Length; row++)
            for (var column = 0; column < rows[row].Length; column++)
                foreach (var (key, color) in colors)
                    if (rows[row][column] == key) Box(x + column, y + row, 1, 1, color);
    }

    private void Ball(double x, double y, int radius, uint color, uint? shade = null)
    {
        for (var row = -radius; row <= radius; row++)
        {
            var half = Round(Math.Sqrt(radius * radius + radius * 0.8 - row * row));
            Box(x - half, y + row, half * 2 + 1, 1, shade is { } dark && row > radius * 0.35 ? dark : color);
        }
    }

    private void Fall(double time, int count, double speed, uint[] colors, double sway, int w = 1, int h = 1)
    {
        for (var i = 0; i < count * width / 185.0; i++)
        {
            var y = (Chance(i) * Height * 3 + time * speed * (0.7 + Chance(i + 9) * 0.6)) % (Height + 4) - 3;
            Box((Chance(i + 50) * width + Math.Sin(time * 1.5 + i) * sway + width) % width, y, w, h, colors[i % colors.Length]);
        }
    }

    // ---- The two of them: one long flat block with legs. x is the middle, direction the way they face

    private void Cat(double x, int direction, Pose pose, double up = 0) => Pet(true, x, direction, pose, up);
    private void Dog(double x, int direction, Pose pose, double up = 0) => Pet(false, x, direction, pose, up);

    private void Pet(bool isCat, double x, int direction, Pose pose, double up)
    {
        var frame = Step((_time + (isCat ? 0 : 0.4)) * 8);
        var (middle, bottom) = (Round(x), Ground - Round(up));
        void Part(int left, int top, int w, int h, uint color) =>
            Box(direction > 0 ? middle + left : middle - left - w, bottom + top, w, h, color);

        var (coat, patch, dark) = isCat ? (0xF4A04Eu, 0xD5762Cu, 0x1C1418u) : (0xF6EAD8u, 0xA8683Cu, 0x1C1418u);
        var (lies, sits, goes, isOdd) = (pose == Pose.Sleep, pose is Pose.Sit or Pose.Paw, pose is Pose.Walk or Pose.Run, frame % 2 == 1);
        var bob = lies ? (frame % 12 < 6 ? 2 : 1) : goes && isOdd ? -1 : 0;
        var tail = bob + (sits ? 2 : 0);
        var wags = frame % 4 < 2;

        if (lies) Part(-10, isCat ? -2 : -3, isCat ? 3 : 2, 2, patch);
        else if (isCat) { Part(-10, -7 + tail, 2, 2, coat); Part(wags ? -11 : -12, -10 + tail, 2, 3, patch); }
        else Part(-10, (wags ? -10 : -8) + tail, 2, 3, patch);

        if (sits) { Part(-8, -6, 8, 6, coat); Part(-4, -7, 4, 6, coat); Part(-1, -8, 9, 6, coat); }
        else Part(-8, -8 + bob, 16, lies ? 8 - bob : 6, coat);
        var back = sits ? 2 : bob;
        if (isCat) { Part(-6, -8 + back, 1, 3, patch); Part(-3, -8 + back, 1, 3, patch); }
        else Part(-7, -8 + back, 5, 3, patch);

        if (!lies)
        {
            int[] legs = sits ? [2, 5] : [-8, -5, 2, 5];
            for (var i = 0; i < legs.Length; i++)
            {
                var steps = goes && (frame + i) % 2 == 1;
                Part(legs[i] + (goes ? steps ? 1 : -1 : 0), -2 + bob, 2, (steps ? 1 : 2) - bob, coat);
            }
        }
        if (pose == Pose.Paw) Part(8, frame % 4 < 2 ? -6 : -4, 3, 2, coat);

        var head = sits ? 0 : bob;
        if (isCat) { Part(0, -10 + head, 2, 2, coat); Part(6, -10 + head, 2, 2, coat); }
        else
        {
            Part(0, -9 + head, 2, goes && isOdd ? 4 : 5, patch);
            Part(6, -9 + head, 2, 2, patch);
            Part(8, -6 + head, 2, 3, coat);
            Part(9, -6 + head, 1, 1, dark);
            Part(-1, -8 + head, 1, 6, 0xE8453C);
        }
        var blinks = lies || frame % 28 == 0;
        foreach (var eye in new[] { 2, 6 }) Part(eye, (blinks ? -5 : -6) + head, 1, blinks ? 1 : 2, dark);

        if (lies) return;
        void Wear(int left, int top, int w, int h, uint color) => Part(left, top + head, w, h, color);
        switch (_hat)
        {
            case Hat.Party: Wear(3, -10, 3, 2, isCat ? 0xFF4F9A : 0x46C8FFu); Wear(4, -12, 1, 2, 0xFFE066); break;
            case Hat.Flower: Wear(3, -10, 3, 2, Pink); Wear(4, -10, 1, 1, 0xFFE066); break;
            case Hat.Glasses: Wear(1, -6, 8, 1, 0x5F66D6); Wear(2, -6, 2, 2, 0x2B2F77); Wear(6, -6, 2, 2, 0x2B2F77); break;
            case Hat.Straw: Wear(-1, -9, 11, 1, 0xE9C46A); Wear(2, -11, 5, 2, 0xE9C46A); Wear(2, -10, 5, 1, 0xE8453C); break;
            case Hat.Coat:
                var rain = isCat ? 0xFFD23F : 0x4FB6FFu;
                Wear(-8, -8, 9, 4, rain); Wear(0, -9, 8, 2, rain); break;
            case Hat.Witch: Wear(0, -9, 9, 1, 0x8D5BD6); Wear(2, -10, 5, 1, 0xFF9A2E); Wear(2, -12, 3, 2, 0x6D3FB8); break;
            case Hat.Santa:
                Wear(1, -9, 7, 1, White); Wear(2, -11, 5, 2, Red); Wear(0, -11, 2, 2, White); Wear(-2, -8, 2, 6, isCat ? 0x39B36B : Red); break;
        }
    }

    // ---- The twelve months. The back is there all the time

    private void DrawBack(int month, double t)
    {
        switch (month)
        {
            case 1: Fall(t, 14, 7, [0xFFE066, 0xFF4F9A, 0x46C8FF, 0x7BE08A], 2); break;
            case 2: Fall(t, 16, 6, [0xFFB3CD, 0xFF86AD], 5, 2); break;
            case 3:
                Ball(width - 16, 7, 3, 0xFFD23F);
                for (var i = 0; i < 8; i++)
                {
                    var angle = i * 0.785 + Step(t * 3) * 0.39;
                    Box(width - 16 + Math.Cos(angle) * 6, 7 + Math.Sin(angle) * 6, 1, 1, 0xFFB02E);
                }
                Box(0, Ground, width, 1, 0xE8C07A);
                break;
            case 4: Fall(t, 8, 16, [0x8FE3FF], 0, 1, 2); break;
            case 5: Box(0, Ground, width, 1, 0x5AA552); break;
            case 6:
                for (var i = 0; i < 30 * width / 185.0; i++)
                    Box((Chance(i + 50) * width - t * 7 % width + width) % width, (Chance(i) * 40 + t * 46) % (Height + 6) - 4, 1, 3, 0x6FB4DC);
                break;
            case 7: Fall(t, 16, 40, [0x6FB4DC], 0, 1, 2); break;
            case 8:
                uint[] rainbow = [0xFF5D5D, 0xFFB02E, 0xFFE066, 0x6FDC7A, 0x5AB4FF];
                for (var i = 0; i < rainbow.Length; i++)
                    for (var step = 0; step < 120; step++)
                    {
                        var y = Ground + 44 - Math.Sin(step * 0.0262) * (60 - i);
                        if (y >= 0 && y < Ground) Box(_middle + Math.Cos(step * 0.0262) * (60 - i) * 1.25, y, 2, 1, rainbow[i]);
                    }
                Box(0, Ground, width, 1, Grass);
                break;
            case 9:
                Box(0, Ground, width, 1, Grass);
                uint[] petals = [0xFF86AD, 0xFFE066, 0xB98CFF];
                for (var x = 5; x < width; x += 17)
                {
                    var sway = Step(t * 2 + x) % 2;
                    Box(x, Ground - 4, 1, 4, Grass);
                    Box(x - 1 + sway, Ground - 5, 3, 1, petals[x % 3]);
                    Box(x + sway, Ground - 6, 1, 3, petals[x % 3]);
                }
                break;
            case 10:
                for (var i = 0; i < width / 90.0; i++)
                {
                    var (x, y, wing) = ((i * 90 + t * 13) % (width + 16) - 8, 3 + Math.Sin(t * 3 + i) * 2, Step(t * 6) % 2 == 1 ? -1 : 1);
                    Box(x - 1, y, 3, 2, 0x9A7BD0);
                    Box(x - 5, y + wing, 4, 1, 0x9A7BD0);
                    Box(x + 2, y + wing, 4, 1, 0x9A7BD0);
                }
                break;
            case 11:
                for (var i = 0; i < 6 * width / 185.0; i++)
                {
                    var (x, y) = ((i * 31 + 12 + Math.Sin(t + i) * 3) % width, Height - (Chance(i) * 40 + t * 3) % (Height + 8));
                    Box(x, y, 4, 4, 0xFFB347);
                    Box(x + 1, y + 1, 2, 2, 0xFFF0B0);
                    Box(x + 1, y + 4, 2, 1, 0xE0702A);
                }
                Box(0, Ground - 1, width, 2, 0x2F6EA8);
                for (var x = 0; x < width; x += 9) Box(x + Step(t * 3) % 9, Ground - 1, 3, 1, 0x7FC0EE);
                break;
            case 12: Fall(t, 30, 6, [White, 0xCFE6FF], 3); Box(0, Ground, width, 1, 0xEAF4FF); break;
        }
    }

    private void DrawScene(int month, double t)
    {
        var c = _middle;
        switch (month)
        {
            case 1: // Fireworks
                uint[] sparks = [0xFFE066, Pink, 0x6FD8FF];
                for (var i = 0; i < 3; i++)
                {
                    var (age, round) = ((t + i * 0.9) % 2.7, Step((t + i * 0.9) / 2.7));
                    var x = c + (i - 1) * 14;
                    if (age < 0.7) Box(x, Ground - age * 22, 1, 3, White);
                    else if (age < 1.7)
                        for (var spark = 0; spark < 10; spark++)
                            Box(x + Math.Cos(spark * 0.628) * (age - 0.7) * 11, 8 + Math.Sin(spark * 0.628) * (age - 0.7) * 11 * 0.7, 1, 1,
                                spark % 2 == 1 ? sparks[(i + round) % 3] : White);
                }
                Cat(c - 34, 1, Pose.Stand, Hop(t));
                Dog(c + 34, -1, Pose.Stand, Hop(t + 0.5));
                break;
            case 2: // Side by side, with hearts
                var near = Math.Min(1, t / 1.5);
                Cat(c - 34 + near * 21, 1, near < 1 ? Pose.Walk : Pose.Sit);
                Dog(c + 34 - near * 20, -1, near < 1 ? Pose.Walk : Pose.Sit);
                for (var i = 0; near == 1 && i < 3; i++)
                {
                    var rise = (t * 0.6 + i / 3.0) % 1;
                    Picture(c - 1 + Math.Sin(rise * 6 + i) * 5, Ground - 11 - rise * 7, ["x.x", "xxx", ".x."], ('x', i % 2 == 1 ? 0xFF9FC0 : 0xFF4F7Bu));
                }
                break;
            case 3: // A beach ball
            {
                var turn = t % 2;
                var part = turn < 1 ? turn : 2 - turn;
                var (x, y) = (c - 24 + part * 48, Ground - 6 - Math.Sin(part * 3.14) * 7);
                Cat(c - 36, 1, Pose.Stand, part < 0.12 ? 3 : 0);
                Dog(c + 36, -1, Pose.Stand, part > 0.88 ? 3 : 0);
                Ball(x, y, 2, White);
                Box(x - 1, y - 2, 1, 5, 0xFF4F5E);
                Box(x + 1, y - 1, 1, 3, 0x46A8FF);
                break;
            }
            case 4: // Songkran
            {
                var isCats = Step(t / 2) % 2 == 0;
                var (side, since) = (isCats ? 1 : -1, t % 2);
                Cat(c - 30, 1, Pose.Stand, isCats ? 0 : Hop(t, 12));
                Dog(c + 30, -1, Pose.Stand, isCats ? Hop(t, 12) : 0);
                foreach (var way in new[] { 1, -1 })
                {
                    var (x, y) = (c - way * 17, Ground - 5);
                    Box(way > 0 ? x - 2 : x - 4, y, 6, 2, way > 0 ? 0xFF5D8F : 0x7BE04Fu);
                    Box(x - 1, y - 2, 3, 2, 0xFFE066);
                    Box(way > 0 ? x - 1 : x, y + 2, 2, 2, 0xFFB02E);
                }
                for (var i = 0; since > 0.2 && i < 9; i++)
                {
                    var part = (since * 1.6 + i / 9.0) % 1;
                    Box(c - side * 12 + side * part * 32, Ground - 5 - Math.Sin(part * 3.1) * 4, 2, 1, i % 2 == 1 ? 0x8FE3FF : 0xDFF7FFu);
                }
                for (var i = 0; since > 0.5 && i < 6; i++)
                    Box(c + side * 26 + Chance(i + Step(t * 8)) * 12 - 6, Ground - Chance(i + 7 + Step(t * 8)) * 12, 1, 2, 0xBFF0FF);
                break;
            }
            case 5: // One ice cream
                var eaten = Math.Min(6, Step(t));
                Cat(c - 15, 1, Step(t * 2) % 2 == 1 ? Pose.Paw : Pose.Sit);
                Dog(c + 16, -1, Step(t * 2 + 1) % 2 == 1 ? Pose.Paw : Pose.Sit);
                for (var row = 0; row < 5; row++) Box(c - 2 + row / 2, Ground - 5 + row, 5 - row / 2 * 2, 1, row % 2 == 1 ? 0xD99A52 : 0xF0BD78u);
                if (eaten < 6) Ball(c, Ground - 7, eaten > 3 ? 1 : 2, 0xFFB3D1, 0xFF8FBB);
                if (eaten < 4) Ball(c, Ground - 10, eaten > 1 ? 1 : 2, 0xFFF1C9, 0xFFE19A);
                if (eaten < 2) Box(c, Ground - 14, 2, 2, Red);
                if (eaten < 6) Box(c + 3, Ground - 6 + t % 1.2 * 5, 1, 1, 0xFF8FBB);
                break;
            case 6: // Under one umbrella
            {
                var (x, way) = (c + Math.Sin(t * 0.78) * 16, Math.Cos(t * 0.78) > 0 ? 1 : -1);
                Box(x - 20, 5, 42, Ground - 5, 0);
                Cat(x - 10 * way, way, Pose.Walk);
                Dog(x + 11 * way, way, Pose.Walk);
                Box(x, 3, 1, Ground - 7, 0xE9D6B8);
                (int Left, int Width)[] cloth = [(-7, 14), (-14, 28), (-20, 41)];
                for (var row = 0; row < 3; row++)
                {
                    Box(x + cloth[row].Left, 1 + row, cloth[row].Width, 1, 0xFF4F5E);
                    Box(x - 4, 1 + row, 8, 1, 0xFFD9DC);
                }
                for (var i = 0; i < 5; i++) Box(x - 20 + i * 10, 1 - (t * 3 + i * 0.7) % 1 * 2, 1, 1, 0xBFE6FF);
                break;
            }
            case 7: // A puddle and a paper boat
                Box(c - 22, Ground - 1, 45, 2, 0x3B8FC4);
                Box(c - 16, Ground - 1, 9, 1, 0xA7DCFF);
                Picture(c + Math.Sin(t) * 5 - 3, Ground - 5 + Step(t * 3) % 2, ["...w...", "..www..", "wwwwwww", ".ggggg."], ('w', White), ('g', 0xCFD8E6));
                foreach (var side in new[] { -1, 1 })
                {
                    var since = (t + (side > 0 ? 1 : 0)) % 2;
                    Pet(side < 0, c + side * 24, -side, Pose.Stand, since < 1 ? Math.Sin(since * 3.14) * 5 : 0);
                    for (var i = 0; since is > 1 and < 1.5 && i < 8; i++)
                        Box(c + side * 24 + (i - 3.5) * (since - 1) * 12, Ground - Math.Sin((since - 1) * 6.2) * (4 + i % 3 * 2), 1, 2, 0x8FD8FF);
                }
                break;
            case 8: // A frog
            {
                var part = Math.Min(1, t % 1.6 / 0.7);
                var side = Step(t / 1.6) % 2 == 1 ? -1 : 1;
                var up = Math.Sin(part * 3.14) * 8;
                Picture(c - side * 8 + side * 16 * part - 2, Ground - 4 - up, ["wk.wk", "ggggg", "grrrg", "g...g"],
                    ('g', 0x6FDC5A), ('k', 0x111111), ('w', White), ('r', 0xD6FFB8));
                Cat(c - 30, 1, Pose.Paw);
                Dog(c + 30, -1, up > 4 ? Pose.Stand : Pose.Sit, up > 4 ? 2 : 0);
                break;
            }
            case 9: // After a butterfly
            {
                var (x, y, way) = (c + Math.Sin(t * 1.3) * 30, 4 + Math.Sin(t * 4) * 2, Math.Cos(t * 1.3) > 0 ? 1 : -1);
                var isWide = Step(t * 8) % 2 == 1;
                Cat(x - 20 * way, way, Pose.Run, Hop(t, 4, 5));
                Dog(x - 46 * way, way, Pose.Run, Hop(t + 1, 4));
                Box(x, y, 1, 4, White);
                var wing = isWide ? 3 : 1;
                foreach (var isRight in new[] { false, true })
                {
                    Box(isRight ? x + 1 : x - wing, y - 1, wing, 3, 0x7FD0FF);
                    Box(isRight ? x + 1 : x - wing + (isWide ? 1 : 0), y + 2, isWide ? 2 : 1, 2, 0xFF9AD0);
                }
                break;
            }
            case 10: // A pumpkin that jumps
            {
                var since = t % 3;
                var up = since is > 1.5 and < 2.2 ? Math.Sin((since - 1.5) * 4.5) * 4 : 0;
                var glow = Step(t * 6) % 3 != 0 ? 0xFFE066 : 0xFFB02Eu;
                var y = Ground - 8 - up;
                Box(c - 5, y + 1, 11, 6, Orange);
                Box(c - 4, y, 9, 8, Orange);
                Box(c - 2, y, 1, 8, 0xD9660C);
                Box(c + 2, y, 1, 8, 0xD9660C);
                Box(c, y - 2, 1, 2, 0x5AA552);
                Box(c - 3, y + 2, 2, 2, glow);
                Box(c + 2, y + 2, 2, 2, glow);
                Box(c - 3, y + 5, 7, 1, glow);
                Cat(c - 24, 1, Pose.Paw);
                Dog(c + 25 + up, -1, up != 0 ? Pose.Run : Pose.Sit, up * 0.6);
                break;
            }
            case 11: // Loy Krathong
                Cat(c - 32, 1, t < 2 ? Pose.Paw : Pose.Sit, 2);
                Dog(c + 33, -1, Pose.Sit, 2);
                Picture(c - 17 + t * 3.2, Ground - 6 - Step(t * 2) % 2, ["....y....", "....w....", ".p.pwp.p.", "pppppppppp", "ggggggggg", ".ggggggg."],
                    ('y', 0xFFE066), ('w', White), ('p', 0xFF86C0), ('g', 0x4FAE4A));
                break;
            case 12: // A snowman
                const uint snow = 0xF4F9FF, shade = 0xBCD6F2;
                var (low, belly, top) = (Math.Min(1, t / 1.6), Math.Min(1, (t - 1.6) / 1.3), Math.Min(1, (t - 2.9) / 1.1));
                var isDone = t > 4.6;
                Ball(c - (1 - low) * 12, Ground - 3 + (1 - low) * 2, Round(1 + low * 2), snow, shade);
                if (belly > 0) Ball(c, Ground - 8 - (1 - belly) * 4, Round(1 + belly), snow, shade);
                if (top > 0) Ball(c, Ground - 12 - (1 - top) * 3, 1, snow);
                if (t > 4)
                {
                    Box(c - 1, Ground - 12, 1, 1, 0x111111);
                    Box(c + 1, Ground - 12, 1, 1, 0x111111);
                    Box(c + 2, Ground - 11, 2, 1, Orange);
                    Box(c - 2, Ground - 10, 5, 1, Red);
                    Box(c, Ground - 7, 1, 1, 0x334455);
                    Box(c, Ground - 4, 1, 1, 0x334455);
                }
                if (isDone)
                {
                    Box(c - 2, Ground - 14, 5, 1, Slate);
                    Box(c - 1, Ground - 16, 3, 2, Slate);
                    Box(c - 6, Ground - 9, 4, 1, Wood);
                    Box(c + 3, Ground - 9, 4, 1, Wood);
                }
                Cat(c - 22 - (1 - low) * 12, 1, isDone ? Pose.Stand : low < 1 ? Pose.Walk : Pose.Paw, isDone ? Hop(t) : 0);
                Dog(c + 23, -1, isDone ? Pose.Stand : Pose.Paw, isDone ? Hop(t + 0.6) : 0);
                break;
        }
    }

    // ---- The seven games

    private void DrawGame(int game, double t)
    {
        var c = _middle;
        switch (game)
        {
            case 0: // Tag
            {
                var (x, way) = (c + Math.Sin(t * 1.57) * 44, Math.Cos(t * 1.57) > 0 ? 1 : -1);
                Cat(x + 14 * way, way, Pose.Run);
                Dog(x - 16 * way, way, Pose.Run);
                break;
            }
            case 1: // Leapfrog
            {
                var (part, side) = (t % 2 / 2, Step(t / 2) % 2 == 1 ? -1 : 1);
                var jumps = part is > 0.2 and < 0.8;
                Dog(c, 1, Pose.Sleep);
                Cat(c - side * 28 + side * 56 * part, side, jumps ? Pose.Run : Pose.Walk, jumps ? Math.Sin((part - 0.2) * 5.2) * 8 : 0);
                break;
            }
            case 2: // A nap
                Dog(c + 11, -1, Pose.Sleep);
                Cat(c - 11, 1, Pose.Sleep);
                for (var i = 0; i < 2; i++)
                {
                    var rise = (t * 0.5 + i / 2.0) % 1;
                    Picture(c + 3 + rise * 8, Ground - 8 - rise * 9, ["xxxx", "..x.", ".x..", "xxxx"], ('x', 0xA9C8FF));
                }
                break;
            case 3: // A ball of yarn
            {
                var (swing, odd) = (Math.Sin(t * 1.57), Step(t * 8) % 2);
                var x = c + swing * 18;
                Box(c - 24, Ground, Round(x - c + 24), 1, Pink);
                Cat(c - 34, 1, swing < -0.6 ? Pose.Paw : Pose.Sit);
                Dog(c + 34, -1, swing > 0.6 ? Pose.Paw : Pose.Sit);
                Ball(x, Ground - 2, 2, Pink);
                Box(x - 1, Ground - 3 + odd, 3, 1, 0xFFB3D6);
                Box(x - 1 + odd, Ground - 4, 1, 3, 0xFFB3D6);
                break;
            }
            case 4: // A dance
                var (sway, turn) = (Step(t * 2) % 2 == 1 ? 2 : -2, Step(t) % 2 == 1 ? 1 : -1);
                Cat(c - 14 + sway, turn, Pose.Stand, Hop(t, 6.28, 2));
                Dog(c + 14 - sway, -turn, Pose.Stand, Hop(t + 0.5, 6.28, 2));
                uint[] notes = [Pink, 0xFFD23F, 0x6FD8FF, 0x8BE07A];
                for (var i = 0; i < 4; i++)
                {
                    var rise = (t * 0.5 + i / 4.0) % 1;
                    Picture(c - 38 + i * 24 + Math.Sin(rise * 6) * 2, Ground - 10 - rise * 8, [".xx", ".x.", ".x.", "xx."], ('x', notes[i]));
                }
                break;
            case 5: // A ride
            {
                var (x, way) = (c + Math.Sin(t * 0.785) * 36, Math.Cos(t * 0.785) > 0 ? 1 : -1);
                Dog(x, way, Pose.Walk);
                Cat(x - 6 * way, -way, Pose.Sleep, 8 + Step(t * 8) % 2);
                break;
            }
            case 6: // After its own tail
                var way6 = Step(t * 5) % 2 == 1 ? 1 : -1;
                var watches = t % 4 <= 2.6;
                Dog(c + 18 + way6, way6, Pose.Run, Hop(t, 8, 2));
                Cat(c - 22, 1, watches ? Pose.Sit : Pose.Stand, watches ? 0 : Hop(t, 9, 4));
                break;
        }
    }
}
