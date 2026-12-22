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
var page = System.Text.Json.JsonDocument.Parse("""
{"contents":[
  {"musicCardShelfRenderer":{"title":{"runs":[{"text":"Someone","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}]}}},
  {"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v1"},"flexColumns":[
    {"x":{"text":{"runs":[{"text":"Song","navigationEndpoint":{"watchEndpoint":{"playlistId":"PL"}}}]}}},
    {"x":{"text":{"runs":[{"text":"Someone","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}},{"text":" • "},{"text":"Album"},{"text":" • "},{"text":"3:27"}]}}}]}},
  {"musicCarouselShelfRenderer":{"header":{},"contents":[]}},
  {"musicCarouselShelfRenderer":{"header":{"h":{"strapline":{"runs":[{"text":"Me"}]}}},"contents":[
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Mix"}]},"thumbnailOverlay":{"o":{"playNavigationEndpoint":{"watchPlaylistEndpoint":{"playlistId":"RD","params":"p"}}}}}},
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Someone"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}},
    {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Neither"}]}}}]}}
]}
""").RootElement;
Check(Pages.Songs(page).SequenceEqual([new Song(0, "Song", "Someone", "3:27", null, false, false, "v1", "UC1", "PL")]), "a search row is read");
Check(Pages.TopArtist(page) == new Artist("UC1", "Someone", null), "the top artist is read");
Check(Pages.ListenAgain(page).SequenceEqual([new Pick("Mix", "", null, null, "RD", "p", null), new Pick("Someone", "", null, null, null, null, "UC1")]), "the account's own shelf is read");
Console.WriteLine("ok");

static void Check(bool isTrue, string what)
{
    if (!isTrue) throw new Exception("Failed: " + what);
}
