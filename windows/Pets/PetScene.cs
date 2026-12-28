namespace NotchMusic;

/// The cat and the dog, drawn pixel by pixel. The date decides everything: the month gives the scene,
/// the day one of seven games. Between the two they rest, the cat in its cat tree and the dog in its kennel.
/// The Mac draws the same in PetScene.swift; the checks compare the two.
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
    private int _month, _game;

    /// What the two do between leaving their houses and being back, in seconds after midnight.
    private record struct Outing(double Start, double CatLeaves, double DogLeaves, double Begin, double End, double Done,
        double CatFrom, double DogFrom, double CatTo, double DogTo);
    private Outing _outing;
    private int _day = -1, _count;
    /// Where the two were drawn last. Looking ahead moves them without drawing.
    private double _catX, _dogX;
    private bool _isLookingAhead;
    /// Who is between the house and the play, when what is still in the house can only be seen through the door.
    private bool _isCatWalking, _isDogWalking;

    /// The left edges of the cat tree, 28 wide, and the kennel, 24 wide: a little in from the corners.
    private readonly int _tree = width / 11, _kennel = width - width / 11 - 24;
    private int CatDoor => _tree + 14;
    private int DogDoor => _kennel + 7;
    private const int DoorTop = Ground - 10, DoorWidth = 10;

    private const double Speed = 30;
    private double CatHome => CatDoor - 12;
    private double DogHome => DogDoor + DoorWidth + 12;

    /// The seven games in this week's order, a different one each day.
    public static int GameOn(int days)
    {
        var (week, weekday) = (Math.DivRem(days + 3, 7).Quotient, (days + 3) % 7);
        return Enumerable.Range(0, 7).OrderBy(game => Chance(week * 7 + game)).ElementAt(weekday);
    }

    /// One outing with the month's scene, the next with the day's game. How long each part takes is up to chance,
    /// but the same for everyone on that day. time in seconds since midnight.
    public void Draw(double time, int day, int month)
    {
        SetDay(day, month);
        if (day != _day || time < _outing.Start)
        {
            var isNewYear = IsNewYear(day, month);
            (_day, _count) = (day, isNewYear ? Party : 0);
            _outing = isNewYear ? PlanParty(0, 0) : Plan(0, 0);
        }
        while (time >= _outing.Done)
        {
            var next = Plan(++_count, _outing.Done);
            // On the last evening the two stay home rather than be out when the countdown calls
            if (IsNewYear(day + 1, month % 12 + 1) && next.Done > PartyStart) (next, _count) = (PlanParty(_outing.Done, Midnight), Party);
            _outing = next;
        }
        if (_count == Party) _hat = Hat.Party;

        _time = time;
        Array.Clear(Pixels);
        DrawBack(month, time);
        var plan = _outing;
        var isCatHome = time < plan.CatLeaves || time >= plan.End + Way(plan.CatTo, CatHome);
        var isDogHome = time < plan.DogLeaves || time >= plan.End + Way(plan.DogTo, DogHome);
        DrawTree(isCatHome);
        DrawKennel(isDogHome);
        if (time >= plan.Begin && time < plan.End) Play(_count, time - plan.Begin, plan.End - plan.Begin);
        else
        {
            _isCatWalking = true;
            if (!isCatHome) Walk(true, time, plan.CatLeaves, CatHome, plan.CatFrom, plan.CatTo);
            (_isCatWalking, _isDogWalking) = (false, true);
            if (!isDogHome) Walk(false, time, plan.DogLeaves, DogHome, plan.DogFrom, plan.DogTo);
            _isDogWalking = false;
        }
    }

    /// For those who want no animations: most of the month's scene done.
    public void DrawStill(int day, int month)
    {
        SetDay(day, month);
        _time = 0.6;
        Array.Clear(Pixels);
        DrawBack(month, 30);
        DrawTree(false);
        DrawKennel(false);
        Play(0, 35, 50);
    }

    private void SetDay(int day, int month) => (_month, _game, _hat) = (month, GameOn(day), Hats[month - 1]);

    private static double Way(double from, double to) => Math.Abs(from - to) / Speed;

    private void Play(int count, double t, double length)
    {
        if (count == Party) { DrawParty(t); return; }
        if (count % 2 == 0) DrawScene(_month, t, t / length); else DrawGame(_game, t);
    }

    /// Ten to fifteen seconds in the house, each its own, then 45 to 60 of play.
    private Outing Plan(int count, double start)
    {
        double Luck(int which) => Chance((_day % 1000 * 2000 + count) * 3 + which);
        var length = 45 + 15 * Luck(0);
        _isLookingAhead = true;
        Play(count, 0, length);
        var (catFrom, dogFrom) = (_catX, _dogX);
        Play(count, length, length);
        _isLookingAhead = false;
        var (catLeaves, dogLeaves) = (start + 10 + 5 * Luck(1), start + 10 + 5 * Luck(2));
        var begin = Math.Max(catLeaves + Way(CatHome, catFrom), dogLeaves + Way(DogHome, dogFrom));
        var end = begin + length;
        return new(start, catLeaves, dogLeaves, begin, end, end + Math.Max(Way(_catX, CatHome), Way(_dogX, DogHome)), catFrom, dogFrom, _catX, _dogX);
    }

    // ---- New Year: ten seconds counted down together, then the new year among fireworks

    private const int Party = -1;
    private const double Midnight = 86400, PartyStart = Midnight - 20, PartyLength = 30;

    private static bool IsNewYear(int day, int month) => month == 1 && DateTime.UnixEpoch.AddDays(day).DayOfYear == 1;

    /// While the two are out for it, from the walk to the countdown until the fireworks are over.
    public static bool IsPartyTime(DateTime now) =>
        now is { Month: 12, Day: 31 } ? now.TimeOfDay.TotalSeconds >= PartyStart : now is { Month: 1, Day: 1 } && now.TimeOfDay.TotalSeconds < PartyLength;

    /// Before midnight the year has yet to turn, so the play has no end. After it, the two are already there.
    private Outing PlanParty(double start, double midnight)
    {
        var (cat, dog) = (_middle - 32, _middle + 32);
        var isEve = midnight > 0;
        var leaves = isEve ? PartyStart : 0;
        var end = isEve ? double.MaxValue : PartyLength;
        var done = isEve ? double.MaxValue : end + Math.Max(Way(cat, CatHome), Way(dog, DogHome));
        return new(start, leaves, leaves, isEve ? midnight - 10 : 0, end, done, cat, dog, cat, dog);
    }

    private static readonly string[][] Digits =
    [
        ["xxx", "x.x", "x.x", "x.x", "xxx"], [".x.", "xx.", ".x.", ".x.", "xxx"], ["xxx", "..x", "xxx", "x..", "xxx"],
        ["xxx", "..x", "xxx", "..x", "xxx"], ["x.x", "x.x", "xxx", "..x", "..x"], ["xxx", "x..", "xxx", "..x", "xxx"],
        ["xxx", "x..", "xxx", "x.x", "xxx"], ["xxx", "..x", ".x.", ".x.", ".x."], ["xxx", "x.x", "xxx", "x.x", "xxx"],
        ["xxx", "x.x", "xxx", "..x", "xxx"],
    ];
    private static readonly uint[] Bright = [0xFFE066, 0xFF6FAE, 0x6FD8FF, 0x8BE07A];

    /// Digits in the middle, each dot size pixels wide, in one colour or a different one each.
    private void Number(int number, int y, int size, int? color)
    {
        var digits = $"{number}";
        var left = _middle - (digits.Length * 4 - 1) * size / 2;
        for (var i = 0; i < digits.Length; i++)
            for (var row = 0; row < 5; row++)
                for (var column = 0; column < 3; column++)
                    if (Digits[digits[i] - '0'][row][column] == 'x')
                        Box(left + (i * 4 + column) * size, y + row * size, size, size, Bright[(color ?? i) % 4]);
    }

    private void DrawParty(double t)
    {
        var c = _middle;
        if (_month == 12)
        {
            var (left, beat) = (10 - Math.Clamp(Step(t), 0, 9), t % 1);
            var up = beat < 0.4 ? Math.Sin(beat / 0.4 * 3.14) * 4 : 0;
            Number(left, beat < 0.15 ? 0 : 1, 3, left);
            Cat(c - 32, 1, Pose.Stand, up);
            Dog(c + 32, -1, Pose.Stand, up);
            return;
        }
        int[] places = [-58, 58, -78, 78, -68, 68];
        for (var i = 0; i < places.Length; i++)
        {
            var age = (t + i * 0.55) % 2.2;
            if (age < 0.6) Box(c + places[i], Ground - age * 22, 1, 3, White);
            else if (age < 1.6)
                for (var spark = 0; spark < 10; spark++)
                    Box(c + places[i] + Math.Cos(spark * 0.628) * (age - 0.6) * 11, 7 + Math.Sin(spark * 0.628) * (age - 0.6) * 8, 1, 1,
                        spark % 2 == 1 ? Bright[i % 4] : White);
        }
        Number(DateTime.UnixEpoch.AddDays(_day).Year, 6, 2, null);
        Cat(c - 32, 1, Pose.Stand, Hop(t));
        Dog(c + 32, -1, Pose.Stand, Hop(t + 0.5));
    }

    /// Out of the house and to where the play begins, where the first one waits for the other, or back.
    private void Walk(bool isCat, double time, double leaves, double home, double from, double to)
    {
        var goesHome = time >= _outing.End;
        var (start, target, since) = goesHome ? (to, home, time - _outing.End) : (home, from, time - leaves);
        var inwards = isCat ? 1 : -1;
        if (since >= Way(start, target)) Pet(isCat, target, inwards, Pose.Sit, 0);
        else Pet(isCat, start + Math.Sign(target - start) * since * Speed, target > start ? 1 : -1, Pose.Walk, 0);
    }

    // ---- The houses. The two walk past in front of them, and sit in the door while they are home

    /// The rounded top of a door: how far it is in from the sides, row by row.
    private static int Arch(int row) => row switch { 0 => 3, 1 => 1, _ => 0 };

    private void DrawDoor(int x, uint color)
    {
        for (var row = 0; row < 10; row++) Box(x + Arch(row), DoorTop + row, DoorWidth - 2 * Arch(row), 1, color);
    }

    /// A post to scratch, a board to lie on with a ball below it, and a box with ears and a round door.
    private void DrawTree(bool isHome)
    {
        const uint plush = 0xA99BC4, trim = 0xD9CCEB, dark = 0x2A2030;
        for (var row = Ground - 11; row < Ground - 1; row++) Box(_tree + 5, row, 3, 1, row % 2 == 0 ? 0xE0BD85 : 0xB98F57u);
        Box(_tree, Ground - 13, 11, 2, plush);
        Box(_tree, Ground - 14, 11, 1, trim);
        Box(_tree + 1, Ground - 11, 1, 4, 0x8A8A99);
        Box(_tree + Round(Math.Sin(_time * 2)), Ground - 7, 3, 3, Pink);

        Box(_tree + 11, Ground - 12, 16, 11, plush);
        Box(_tree + 11, Ground - 13, 16, 1, trim);
        foreach (var ear in new[] { 11, 22 })
        {
            Box(_tree + ear, Ground - 14, 5, 1, plush);
            Box(_tree + ear + 1, Ground - 15, 3, 1, plush);
            Box(_tree + ear + 2, Ground - 16, 1, 1, plush);
            Box(_tree + ear + 2, Ground - 14, 1, 1, 0xFF9FC0);
        }
        Box(CatDoor + 2, DoorTop - 1, DoorWidth - 4, 1, trim);
        Box(CatDoor, DoorTop, DoorWidth, 2, trim);
        DrawDoor(CatDoor, dark);
        Box(_tree, Ground - 1, 28, 1, trim);
        if (isHome)
            Picture(CatDoor + 1, Ground - 7, ["c......c", "cc....cc", "cccccccc", "c.cccc.c", "cccnnccc", "cccccccc"], ('c', 0xF4A04E), ('n', 0xE0707A));
        if (isHome && IsAwake(0)) Eyes(CatDoor + 2, Ground - 5);
        if (_month != 12) return;
        Box(_tree, Ground - 15, 11, 1, White);
        Box(_tree + 16, Ground - 14, 6, 1, White);
    }

    /// Planks under a pointed roof, an arched door and a bone in a bowl outside.
    private void DrawKennel(bool isHome)
    {
        const uint plank = 0xC98B4E, gap = 0xA66E38, roof = 0xD0433B, edge = 0x9E2C2A;
        for (var row = 0; row < 15; row++)
        {
            var half = Math.Min(10, 1 + row * 4 / 3);
            Box(_kennel + 12 - half, Ground - 15 + row, half * 2, 1, row % 4 == 3 ? gap : plank);
        }
        for (var row = 0; row < 10; row++)
        {
            var slope = row * 4 / 3;
            Box(_kennel + 11 - slope, Ground - 16 + row, 3, 1, roof);
            Box(_kennel + 10 + slope, Ground - 16 + row, 3, 1, roof);
        }
        Box(_kennel - 1, Ground - 7, 3, 1, edge);
        Box(_kennel + 22, Ground - 7, 3, 1, edge);
        DrawDoor(DogDoor, 0x2E1E16);
        Picture(_kennel + 26, Ground - 5, ["x....x", "xxxxxx", "x....x"], ('x', White));
        Box(_kennel + 25, Ground - 2, 9, 2, 0x4FA3E0);
        if (isHome)
            Picture(DogDoor + 1, Ground - 7, [".cccccc.", "pccccccp", "p.cccc.p", "pccnnccp", "pccccccp", ".cccccc."], ('c', 0xF6EAD8), ('p', 0xA8683C), ('n', 0x1C1418));
        if (isHome && IsAwake(4)) Eyes(DogDoor + 2, Ground - 5);
        if (_month != 12) return;
        for (var row = 0; row < 6; row++)
        {
            Box(_kennel + 11 - row * 4 / 3, Ground - 17 + row, 2, 1, White);
            Box(_kennel + 11 + row * 4 / 3, Ground - 17 + row, 2, 1, White);
        }
    }

    /// Now and then the one in the door dozes off for a moment.
    private bool IsAwake(int shift) => (Step(_time) + shift) % 9 > 2;

    private void Eyes(int x, int y)
    {
        Box(x, y, 1, 2, 0x1C1418);
        Box(x + 5, y, 1, 2, 0x1C1418);
    }

    /// Counted from 1970.
    public static int DayOf(DateTime date) => (int)(date.Date - DateTime.UnixEpoch).TotalDays;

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
        if (_isLookingAhead) return;
        var (left, top) = (Round(x), Round(y));
        for (var row = Math.Max(0, top); row < Math.Min(Height, top + h); row++)
            for (var column = Math.Max(0, left); column < Math.Min(width, left + w); column++)
                if (IsSeen(column, row)) Pixels[row * width + column] = 0xFF000000 | color;
    }

    /// Not yet out of the door, or in the door and not above it.
    private bool IsSeen(int column, int row)
    {
        if (!_isCatWalking && !_isDogWalking) return true;
        var inside = _isCatWalking ? column - CatDoor : DogDoor + DoorWidth - 1 - column;
        if (inside >= DoorWidth) return true;
        var arch = Arch(row - DoorTop);
        return row >= DoorTop && inside >= arch && inside < DoorWidth - arch;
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
        if (isCat) _catX = x; else _dogX = x;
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
                Ball(_kennel - 12, 7, 3, 0xFFD23F);
                for (var i = 0; i < 8; i++)
                {
                    var angle = i * 0.785 + Step(t * 3) * 0.39;
                    Box(_kennel - 12 + Math.Cos(angle) * 6, 7 + Math.Sin(angle) * 6, 1, 1, 0xFFB02E);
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

    /// t in seconds, part how much of it is over.
    private void DrawScene(int month, double t, double part)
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
                var along = turn < 1 ? turn : 2 - turn;
                var (x, y) = (c - 24 + along * 48, Ground - 6 - Math.Sin(along * 3.14) * 7);
                Cat(c - 36, 1, Pose.Stand, along < 0.12 ? 3 : 0);
                Dog(c + 36, -1, Pose.Stand, along > 0.88 ? 3 : 0);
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
                    var along = (since * 1.6 + i / 9.0) % 1;
                    Box(c - side * 12 + side * along * 32, Ground - 5 - Math.Sin(along * 3.1) * 4, 2, 1, i % 2 == 1 ? 0x8FE3FF : 0xDFF7FFu);
                }
                for (var i = 0; since > 0.5 && i < 6; i++)
                    Box(c + side * 26 + Chance(i + Step(t * 8)) * 12 - 6, Ground - Chance(i + 7 + Step(t * 8)) * 12, 1, 2, 0xBFF0FF);
                break;
            }
            case 5: // One ice cream
                var eaten = Step(part * 7);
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
                var leap = Math.Min(1, t % 1.6 / 0.7);
                var side = Step(t / 1.6) % 2 == 1 ? -1 : 1;
                var up = Math.Sin(leap * 3.14) * 8;
                Picture(c - side * 8 + side * 16 * leap - 2, Ground - 4 - up, ["wk.wk", "ggggg", "grrrg", "g...g"],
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
                Picture(part * (width + 10) - 10, Ground - 6 - Step(t * 2) % 2, ["....y....", "....w....", ".p.pwp.p.", "pppppppppp", "ggggggggg", ".ggggggg."],
                    ('y', 0xFFE066), ('w', White), ('p', 0xFF86C0), ('g', 0x4FAE4A));
                break;
            case 12: // A snowman
                const uint snow = 0xF4F9FF, shade = 0xBCD6F2;
                // Rolled, stacked and dressed for more than half of the time, then danced around
                var (low, belly, top) = (Math.Min(1, part / 0.24), Math.Min(1, (part - 0.24) / 0.18), Math.Min(1, (part - 0.42) / 0.12));
                var isDone = part > 0.62;
                Ball(c - (1 - low) * 12, Ground - 3 + (1 - low) * 2, Round(1 + low * 2), snow, shade);
                if (belly > 0) Ball(c, Ground - 8 - (1 - belly) * 4, Round(1 + belly), snow, shade);
                if (top > 0) Ball(c, Ground - 12 - (1 - top) * 3, 1, snow);
                if (part > 0.55)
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
