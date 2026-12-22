// Run with: dotnet run --project windows/checks
using NotchMusic;

var songs = Song.ParseQueue("""
{"items":[
  {"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"First"}]},"shortBylineText":{"runs":[{"text":"A"},{"text":" & B"}]},
    "lengthText":{"runs":[{"text":"3:21"}]},"thumbnail":{"thumbnails":[{"url":"small","width":60},{"url":"big","width":226}]}}},
  {"automixPreviewVideoRenderer":{}},
  {"playlistPanelVideoWrapperRenderer":{"primaryRenderer":{"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"Third"}]},"selected":true}}}}
]}
""");

Check(songs.Count == 2, "unreadable items are dropped");
Check(songs[0] == new Song(0, "First", "A & B", "3:21", "big", false, true), "a full song is read");
Check(songs[1] == new Song(2, "Third", "", "", null, true, false), "a wrapped song keeps the player's index");
Check(Song.ParseQueue("").Count == 0 && Song.ParseQueue("{}").Count == 0, "no queue is an empty list");
Console.WriteLine("ok");

static void Check(bool isTrue, string what)
{
    if (!isTrue) throw new Exception("Failed: " + what);
}
