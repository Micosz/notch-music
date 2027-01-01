// Run with: dotnet run --project windows/checks
using System.IO;
using NotchMusic;

var songs = Song.ParseQueue("""
{"items":[
  {"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"First"}]},"shortBylineText":{"runs":[{"text":"A"},{"text":" & B"}]},
    "lengthText":{"runs":[{"text":"3:21"}]},"thumbnail":{"thumbnails":[{"url":"small","width":60},{"url":"big","width":226}]}}},
  {"automixPreviewVideoRenderer":{}},
  {"playlistPanelVideoWrapperRenderer":{"primaryRenderer":{"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"Third"}]},"selected":true}}}}
]}
"""u8.ToArray());

Check(songs.Count == 2, "unreadable items are dropped");
Check(songs[0] == new Song(0, "First", "A & B", "3:21", "big", false, true), "a full song is read");
Check(songs[1] == new Song(2, "Third", "", "", null, true, false), "a wrapped song keeps the player's index");
Check(Song.ParseQueue([]).Count == 0 && Song.ParseQueue("{}"u8.ToArray()).Count == 0, "no queue is an empty list");
var current = new Song(0, "Song", "Band", "3:00", null, true, false, "v1", "UC1");
Check(Song.ArtistOf([current], "Song", "Other") == new Artist("UC1", "Other", null), "matches current song by title and keeps shown artist");
Check(Song.ArtistOf([current], "Different", "Band") == new Artist("UC1", "Band", null), "matches current song by artist");
Check(Song.ArtistOf([current], "Song", "") == new Artist("UC1", "Band", null), "falls back to queue artist when shown artist is empty");
Check(Song.ArtistOf([current with { ArtistId = null }], "Song", "Band") == null, "needs an artist page id");
Check(Song.ArtistOf([current], "Other", "Someone") == null, "ignores a queue song that does not match");
Check(Song.ArtistOf([current with { IsCurrent = false }], "Song", "Band") == null, "needs a current song in the queue");
var page = System.Text.Json.JsonDocument.Parse("""
{"contents":[
  {"musicCardShelfRenderer":{"title":{"runs":[{"text":"Someone","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}]}}},
  {"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v1"},"flexColumns":[
    {"x":{"text":{"runs":[{"text":"Song","navigationEndpoint":{"watchEndpoint":{"playlistId":"PL"}}}]}}},
    {"x":{"text":{"runs":[{"text":"Someone","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}},{"text":" • "},{"text":"Album"},{"text":" • "},{"text":"3:27"}]}}}]}},
  {"musicCarouselShelfRenderer":{"header":{},"contents":[]}},
  {"musicCarouselShelfRenderer":{"header":{"h":{"strapline":{"runs":[{"text":"Me"}]}}},"contents":[
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Mix"}]},"thumbnailOverlay":{"o":{"playNavigationEndpoint":{"watchPlaylistEndpoint":{"playlistId":"RD","params":"p"}}}}}},
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Mine"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL1"}},"thumbnailOverlay":{"o":{"playNavigationEndpoint":{"watchPlaylistEndpoint":{"playlistId":"PL1"}}}}}},
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Someone"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}},
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Neither"}]}}}]}}
]}
""").RootElement;
Check(Pages.Songs(page).SequenceEqual([new Song(0, "Song", "Someone", "3:27", null, false, false, "v1", "UC1", "PL")]), "a search row is read");
Check(Pages.TopArtist(page) == new Artist("UC1", "Someone", null), "the top artist is read");
Check(Pages.ListenAgain(page).SequenceEqual([new Pick("Mix", "", null, null, "RD", "p", null), new Pick("Mine", "", null, null, "PL1", null, null, "VLPL1"), new Pick("Someone", "", null, null, null, null, "UC1")]), "the account's own shelf is read");

var album = System.Text.Json.JsonDocument.Parse("""
{"header":{"musicResponsiveHeaderRenderer":{"straplineTextOne":{"runs":[{"text":"Band","navigationEndpoint":{"browseEndpoint":{"browseId":"UC2"}}}]}}},
 "tracks":{"musicShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v2"},
   "flexColumns":[{"x":{"text":{"runs":[{"text":"Intro"}]}}},{"x":{"text":{}}}],"fixedColumns":[{"x":{"text":{"runs":[{"text":"1:03"}]}}}]}}]}},
 "more":{"musicShelfRenderer":{"contents":[]}}}
""").RootElement;
Check(Pages.List(album, new Pick("Album", "", "art", "v2", "OL", null, null, "MPRE1")).SequenceEqual([new Song(0, "Intro", "Band", "1:03", "art", false, false, "v2", "UC2", "OL")]), "an album's songs get its artist and cover");

// Slider and loudness as YouTube Music itself pairs them
Check(new[] { (0, 0), (17, 4), (50, 20), (75, 47), (90, 74), (100, 100) }.All(v => Math.Abs(Volume.PlaceOf(v.Item2) - v.Item1) <= 1), "a loudness becomes the slider's place");

Check(Tabs.NameOf("Inbox - Gmail - Memory usage - 16.7 MB") == "Inbox - Gmail" && Tabs.NameOf("เพลง - การใช้งานหน่วยความจำ - 1,024 MB") == "เพลง", "a tab's name comes without its memory");
Check(Tabs.NameOf("Docs - Report") == "Docs - Report" && Tabs.IsBrowser(@"C:\Zen Browser\zen.exe") && !Tabs.IsBrowser(@"C:\notepad.exe"), "other names stay, and browsers are known");

TimedText Text(TimedLine[] lines, params TimedLine[] thai) => new(lines, thai);
bool Shows(TimedText text, double time, params string[] lines) => text.ShownAt(time).SequenceEqual(lines);
var talk = Text([new(1, 3, "Hello"), new(5, 7, "Bye")]);
Check(Shows(TimedText.None, 2) && Shows(talk, 0) && Shows(talk, 4) && Shows(talk, 7), "no line while nothing is said");
Check(Shows(talk, 1, "Hello") && Shows(talk, 6, "Bye") && Shows(talk, 2.9, "Hello"), "the line that is said, also after jumping back");
talk = talk with { Thai = [new(1, 3.5, "สวัสดี"), new(5, 7, "Bye")] };
Check(Shows(talk, 2, "Hello", "สวัสดี") && Shows(talk, 6, "Bye"), "Thai comes second, and the same words only once");
// The same lines are in boring.notch/checks/timed-text
const string longLine = "we are going to talk about how people learn things and why most of them forget it all within a single week";
const string longThai = "เราจะพูดถึงวิธีที่ผู้คนเรียนรู้สิ่งต่างๆ และเหตุใดส่วนใหญ่จึงลืมทุกอย่างภายในหนึ่งสัปดาห์";
var turns = new[] { 1.0, 3, 5 }.Select(t => Text([new(0, 6, longLine)], new TimedLine(0, 6, longThai)).ShownAt(t)).ToList();
Check(string.Join(" ", turns.Select(t => t[0])) == longLine && string.Concat(turns.Select(t => t[1])).Replace(" ", "") == longThai.Replace(" ", ""), "a long line comes in turns, without losing a word");
Check(turns.All(t => t.All(l => new System.Globalization.StringInfo(l).LengthInTextElements <= 50)), "each turn is short");
Check(Shows(Text([new(0, double.PositiveInfinity, longLine)]), 99, longLine[longLine.IndexOf("and why", StringComparison.Ordinal)..]), "the last line of a song has no end");

var sung = FoundLyrics.LinesOf("[ar: Someone]\n[00:10.50] One\n[00:12.00]\n[01:02.345] Two\r\n[00:20.00][00:30.00] Again\nno time");
Check(sung.SequenceEqual([new(10.5, 12, "One"), new(20, 30, "Again"), new(30, 62.345, "Again"), new(62.345, double.PositiveInfinity, "Two")]), "lyrics are read with their times");
Check(FoundLyrics.LinesOf("just words\nwithout times").Count == 0, "lyrics without times are left out");
FoundLyrics[] versions = [new(300, "[00:01.00] Live"), new(200, null), new(201.4, "[00:01.00] Album"), new(null, null)];
Check(FoundLyrics.LinesIn(versions, 200).Single().Text == "Album" && FoundLyrics.LinesIn(versions, 250).Count == 0, "only the version as long as the song");
var captions = Captions.Read("""{"videoId":"v1","languageCode":"en","lines":[{"start":1.5,"end":2,"text":"Hi"}]}"""u8.ToArray());
Check(captions is { VideoId: "v1", Language: "en" } && captions.Lines.Single() == new TimedLine(1.5, 2, "Hi") && Captions.Read([]) == null, "the player's captions are read");
Check(ThaiTranslator.IsMostlyThai([new(0, 1, "สวัสดีครับ"), new(1, 2, "รักเธอ")]) && !ThaiTranslator.IsMostlyThai([new(0, 1, "Hello world")]) && !ThaiTranslator.IsMostlyThai([]), "Thai lyrics are recognized so they are not translated again");
var parsedThai = ThaiTranslator.Parse("""[[["สวัสดี\n","Hello\n"],["ลาก่อน","Bye"]],null,"en"]""", 2);
Check(parsedThai != null && parsedThai.SequenceEqual(["สวัสดี", "ลาก่อน"]), "translated lines are read in order");
Check(ThaiTranslator.Parse("""[[["สวัสดี","สวัสดี"]],null,"th"]""", 1) == null && ThaiTranslator.Parse("""[[["สวัสดี","Hello"]],null,"en"]""", 2) == null, "Thai sources and misaligned replies are skipped");

var idFolder = Directory.CreateTempSubdirectory().FullName;
var idFile = Path.Combine(idFolder, "new", "client-id");
var id = ClientId.Load(idFile, "MICIN บ้าน/1");
Check(System.Text.RegularExpressions.Regex.IsMatch(id, "^selenotch-MICIN1-[0-9a-f]{32}$"), "the name says which computer it is and cannot be guessed");
Check(ClientId.Load(idFile, "Renamed") == id, "the name is kept");
Check(ClientId.Load(Path.Combine(idFolder, "other"), "MICIN1") != id, "every computer gets its own name");
Directory.Delete(idFolder, true);

static (string, AppItem) Link(string file, string target = "", string arguments = "") => (file, new AppItem(file, Path.GetFileNameWithoutExtension(file), null, target, arguments));
var apps = AppList.Arrange([
    Link(@"Zed.lnk", @"C:\Zed.exe"), Link(@"Alone\One.lnk", @"C:\One.exe"), Link(@"Alone\Uninstall One.lnk"), Link(@"Alone\Remove.lnk", @"C:\unins000.exe"),
    Link(@"Zed Inc\Zed.lnk", @"C:\Zed.exe", "--again"), Link(@"Games\B.url"), Link(@"Games\More\A.url"), Link(@"Startup\Hidden.lnk"),
    Link(@"System Tools\Run.lnk"), Link(@"Administrative Tools.lnk")], _ => null);
Check(apps.Select(a => a.Name).SequenceEqual(["One", "Zed", "Games", "เครื่องมือ Windows"]), "a folder with one app is that app, and tools come last");
Check(apps[2].Items!.Select(a => a.Name).SequenceEqual(["A", "B"]) && apps[3].Items!.Count == 2, "folders hold what is below them");
Check(AppList.Sort(apps, ["Games", @"Games\B.url", "Zed.lnk", @"Games\More\A.url"]) is var sorted && sorted.Select(a => a.Name).SequenceEqual(["Games", "Zed", "One", "เครื่องมือ Windows"])
    && sorted[0].Items!.Select(a => a.Name).SequenceEqual(["B", "A"]), "the user's order holds, and apps never moved come last");
Check(AppList.Runs(@"C:\D\Discord.exe", @"c:\d\app-1.0\discord.exe"), "a program started from its version's folder is found");
Check(!AppList.Runs(@"C:\D\Discord.exe", @"C:\Dx\Discord.exe") && !AppList.Runs("", @"C:\a.exe"), "another folder's program is not");
var made = AppFolders.Apply(apps, new Dictionary<string, string> { [@"Alone\One.lnk"] = "Mine", [@"Games\B.url"] = "Mine", [AppFolders.AllOf("\\tools")] = "Mine" }, (path, inside) => new AppItem(path, path, null, Items: inside));
Check(made.Select(a => a.Name).Order(StringComparer.Ordinal).SequenceEqual(["A", "Mine", "Zed"]) && made.Find(a => a.Name == "Mine")!.Items!.Count == 4, "apps go where the user put them, whole folders too, and one left alone is just that app");
Check(AppFolders.Apply(apps, new Dictionary<string, string>(), (_, _) => throw new Exception()) == apps, "nothing moves by itself");
Check(AppFolders.Reorder([apps[1], apps[2], apps[0], apps[3]], made) is var kept && kept.Count == 3 && kept[0] == "Zed.lnk", "the row keeps its order when folders are made");
const string steam = @"C:\Program Files (x86)\Steam\Steam.exe";
Check(AppList.Runs(steam, @"C:\Program Files (x86)\Steam\bin\cef\cef.win64\steamwebhelper.exe"), "a window of an app's helper is the app's");
Check(!AppList.Runs(steam, @"C:\Program Files (x86)\Steam\steamapps\common\Remnant2\Remnant2.exe"), "a game of a launcher is not");
const string claude = @"C:\Program Files\WindowsApps\Claude_1.2.0.0_x64__pzs8\app\claude.exe";
Check(AppList.Runs("Claude_pzs8!Claude", claude) && !AppList.Runs("Claude_other!Claude", claude) && !AppList.Runs("Claude_pzs8!Claude", @"C:\Claude\claude.exe"), "a Store app is found by its package");
var (storeApp, plain) = (new AppItem(@"shell:AppsFolder\Claude_pzs8!Claude", "Claude", null, "Claude_pzs8!Claude"), new AppItem("Zed.lnk", "Zed", null, @"C:\Zed.exe"));
Check(AppList.Sort([plain, storeApp], [claude.Replace("1.2.0", "1.1.0"), "Zed.lnk"])[0] == storeApp, "and keeps the place its program had, whatever the version");
Check(AppList.Reordered([claude, "Zed.lnk"], ["Zed.lnk", storeApp.Path]).SequenceEqual(["Zed.lnk", storeApp.Path]), "until it is moved");
Check(AppList.IsReading(new("a.lnk", "Help", null, @"C:\a\help.chm")) && AppList.IsReading(new("b.lnk", "Lua", null, @"C:\Windows\notepad.exe", "lua.txt"))
    && !AppList.IsReading(new("c.lnk", "Notepad", null, @"C:\Windows\notepad.exe")) && !AppList.IsReading(plain), "manuals are told from apps");

var recent = new[] { "1", "2", "3", "4", "5", "6" }.Aggregate(new List<string>(), RecentApps.Add);
Check(RecentApps.Add(recent, "7").SequenceEqual(["7", "6", "5", "4", "3", "2"]), "a seventh recent app takes the place of the oldest");
Check(RecentApps.Add(["b.lnk", "a.lnk"], "A.lnk").SequenceEqual(["A.lnk", "b.lnk"]), "an app used again comes first, and only once");

Check(DockWave.Shift(0, 0) == 0, "the spot under the pointer stays");
var places = Enumerable.Range(-200, 401).Select(x => x + DockWave.Shift(x, 0)).ToList();
Check(places.Zip(places.Skip(1)).All(p => p.First < p.Second), "icons never swap places");
Check(Math.Abs(DockWave.Shift(DockWave.Reach - 0.001, 0) - DockWave.Push) < 0.01, "no jump at the edge");
Check(DockGrid.For(30, 1420).Rows == 1 && DockGrid.For(40, 1420) is { Rows: 2, Columns: 20 }, "one row unless there are very many");
Check(Enumerable.Range(1, 99).All(n => Enumerable.Range(0, n).All(i => Math.Abs(DockGrid.For(n, 1420).At(i).X) <= 710)), "every icon is within the notch");

var (window, icon) = (new System.Windows.Rect(100, 200, 900, 600), new System.Windows.Rect(1500, 40, 50, 50));
Check(Swoop.At(window, icon, 0) == (window, 1), "a window sets out from where it is");
Check(Swoop.At(window, icon, 1) is { Opacity: 0 } end && icon.Contains(end.Place), "and ends within its icon");

Check(CoverFrame.For(1, 116, 176) == new System.Windows.Size(116, 116) && CoverFrame.For(double.NaN, 116, 176).Width == 116, "an album's cover stays square");
Check(CoverFrame.For(16 / 9.0, 116, 176) == new System.Windows.Size(176, 99) && CoverFrame.For(9 / 16.0, 116, 176) == new System.Windows.Size(65, 116), "a video's cover keeps its shape");
const int monday = 20444; // December 22, 2025
int[] GamesOf(int week) => [.. Enumerable.Range(week * 7, 7).Select(day => PetScene.GameOn(monday + day))];
Check(Enumerable.Range(0, 60).All(week => GamesOf(week).Distinct().Count() == 7), "every game once a week");
Check(!GamesOf(0).SequenceEqual(GamesOf(1)), "another order the next week");
// The same number is in boring.notch/checks/pets
var (pets, sum) = (new PetScene(179), 2166136261u);
for (var month = 1; month <= 12; month++)
    for (var i = 0; i < 100; i++)
    {
        pets.Draw(40000.3 + i * 3.7, monday + month, month);
        foreach (var pixel in pets.Pixels) sum = unchecked((sum ^ pixel) * 16777619);
    }
Check(sum == 195818867, "the cat and the dog look the same as on the Mac");

// The last evening of 2026 and the first moments of 2027, to be the same as in boring.notch/checks/pets too
const int newYear = 20819;
var (party, partySum) = (new PetScene(179), 2166136261u);
for (var i = 0; i < 1200; i++)
{
    var moment = 86400 - 200 + i * 0.25;
    if (moment < 86400) party.Draw(moment, newYear - 1, 12); else party.Draw(moment - 86400, newYear, 1);
    foreach (var pixel in party.Pixels) partySum = unchecked((partySum ^ pixel) * 16777619);
}
Check(partySum == 838044260, $"{partySum}: the New Year looks the same as on the Mac");
Check(PetScene.IsPartyTime(new DateTime(2026, 12, 31, 23, 59, 45)) && PetScene.IsPartyTime(new DateTime(2027, 1, 1, 0, 0, 29)), "the New Year is noticed");
Check(!PetScene.IsPartyTime(new DateTime(2026, 12, 31, 23, 59, 39)) && !PetScene.IsPartyTime(new DateTime(2027, 1, 1, 0, 0, 30)), "and is over soon");

// The same as in boring.notch/checks/moon
var size = new System.Windows.Size(327, 32);
Check(!Moon.Pixels(0, size).Any() && !Moon.Pixels(1, new System.Windows.Size(0, 0)).Any(), "no pixels at first, or without a notch");
var crescent = Moon.Pixels(1.34, size).ToList();
Check(crescent.Count < 66 * 7 && Moon.Crescent.All(cell => crescent.Any(p => Math.Abs(p.X - cell.X * 5) < 0.01 && Math.Abs(p.Y - Moon.Depth - cell.Y * 5) < 0.01)), "the whole crescent is there, and the round ends stay free");
var notch = Moon.Pixels(Moon.Assembly, size).ToList();
Check(notch.All(p => p.Left >= -163.51 && p.Right <= 164.01 && p.Top >= 0 && p.Bottom <= 32.51), "no square outside the notch");
Check(notch.Select(p => (Math.Round(p.X), Math.Round(p.Y))).Distinct().Count() == notch.Count, "each has its own place");
int Lit(double phase) => (from y in Enumerable.Range(-11, 23) from x in Enumerable.Range(-11, 23) select Moon.ShadeAt(x, y, phase)).Count(s => s is Moon.Shade.Light or Moon.Shade.Crater);
Check(Lit(0) < 12 && Lit(0.3) < Lit(0.6) && Lit(0.6) < Lit(0.9) && Lit(1) == 401, $"{Lit(0)} {Lit(1)}: the moon fills up");
Check(Moon.Phase(30) < 0.83 && Moon.Phase(30, 0.35) == 1, "it is full only with the song");
Check(Moon.Width(0.4) == 1 && Math.Abs(Moon.Width(Moon.Setting)) < 0.001, "it turns away at the end");
Console.WriteLine("ok");

static void Check(bool isTrue, string what)
{
    if (!isTrue) throw new Exception("Failed: " + what);
}
