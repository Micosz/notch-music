namespace NotchMusic;

/// Where the user put apps in the notch. The shortcuts themselves stay where they are: those of all users
/// need an administrator to move, apps from the Store have none, and an update would put them back.
public static class AppFolders
{
    /// Everything in a folder of the Start menu at once, so that what an update adds to it goes the same way.
    public static string AllOf(string folder) => "\\in\\" + folder;

    /// Puts the apps, as the Start menu has them, where the user wants them. A place is a folder's path, or nothing for the row.
    public static List<AppItem> Apply(List<AppItem> items, IReadOnlyDictionary<string, string> places, Func<string, List<AppItem>, AppItem> folder)
    {
        if (places.Count == 0) return items;
        var (row, groups) = (new List<(string Folder, AppItem? App)>(), new Dictionary<string, List<AppItem>>(StringComparer.OrdinalIgnoreCase));
        foreach (var item in items)
            foreach (var app in item.Items ?? [item])
            {
                var place = places.GetValueOrDefault(app.Path) ?? (item.Items == null ? "" : places.GetValueOrDefault(AllOf(item.Path)) ?? item.Path);
                if (place == "") { row.Add(("", app)); continue; }
                if (!groups.TryGetValue(place, out var group)) { groups[place] = group = []; row.Add((place, null)); }
                group.Add(app);
            }
        // Like in the Start menu, a folder with one app is just that app
        return [.. row.Select(r => r.App ?? (groups[r.Folder] is [var only] ? only : folder(r.Folder, groups[r.Folder])))];
    }

    /// The row after a change, in the order it had. A new folder takes the spot of the app it was made on,
    /// and the last app of a folder that is no more takes the folder's.
    public static List<string> Reorder(List<AppItem> before, List<AppItem> after)
    {
        var left = after.ToDictionary(a => a.Path, StringComparer.OrdinalIgnoreCase);
        var order = new List<string>();
        bool Take(AppItem? item)
        {
            if (item == null || !left.Remove(item.Path)) return false;
            order.Add(item.Path);
            return true;
        }
        foreach (var item in before)
        {
            if (Take(left.GetValueOrDefault(item.Path))) continue;
            var paths = (item.Items ?? [item]).Select(i => i.Path).ToList();
            var isIn = left.Values.Where(a => a.Items == null ? item.Items != null && paths.Contains(a.Path, StringComparer.OrdinalIgnoreCase)
                : before.All(b => !b.Path.Equals(a.Path, StringComparison.OrdinalIgnoreCase)) && a.Items.Any(i => paths.Contains(i.Path, StringComparer.OrdinalIgnoreCase)));
            foreach (var found in isIn.ToList()) Take(found);
        }
        return [.. order, .. after.Where(a => left.ContainsKey(a.Path)).Select(a => a.Path)];
    }
}
