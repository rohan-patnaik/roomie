using System;
using System.Linq;
using System.Threading.Tasks;
using static Roomie.Theme;

namespace Roomie
{
    sealed partial class MainForm
    {
        // --- Another Linux (Pond) ----------------------------------------------------------

        /// <summary>The startup entries left alone, because they may be how another system starts.</summary>
        static string KeptNote(string[] kept) => kept != null && kept.Length > 0
            ? $" roomie can't tell whether {string.Join(", ", kept)} in the startup menu belongs to this Linux, so that stays. If it's left over, it may stop at a prompt when chosen."
            : "";

        void ShowRemoveOther()
        {
            string name = startup.OtherName;
            string[] partitions = startup.OtherPartitions ?? new string[0];
            steps.Set(partitions, new[] { "Back up anything on them that you want to keep." });
            Arrange(new[]
            {
                new[] { Run.Gray("Remove"), Run.Black(name) },
                new[] { Run.Gray("and free"), Run.Black(startup.OtherGB + " GB") },
            }, $"This deletes every Linux partition on this disk, and everything stored on them, even if another system or your files are there. It also takes {name} out of the startup menu. Windows stays.{KeptNote(startup.OtherKept)}",
                Secondary, steps, 12);
            Footer("Back", ShowChoose, partitions.Length > 1 ? $"Delete {partitions.Length} partitions" : "Remove " + name, () => _ = RemoveOtherAsync());
        }

        /// <summary>The partitions in a selection ("guid=bytes,…"), by GUID, with their size in bytes.</summary>
        static System.Collections.Generic.Dictionary<string, long> SelectionParts(string selection) =>
            (selection ?? "").Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries)
                .Select(part => part.Split('='))
                .Where(pair => pair.Length == 2)
                .GroupBy(pair => pair[0], StringComparer.OrdinalIgnoreCase)
                .ToDictionary(g => g.Key, g => long.TryParse(g.First()[1], out long bytes) ? bytes : 0, StringComparer.OrdinalIgnoreCase);

        async Task RemoveOtherAsync()
        {
            string name = startup.OtherName, selection = startup.OtherSelection;
            int freed = startup.OtherGB;
            bool onWindowsDisk = startup.OtherOnWindowsDisk;
            string kept = KeptNote(startup.OtherKept);
            BeginWork(new[] { new[] { Run.Gray("Removing"), Run.Black(name) } }, "Starting…");
            Exception failed = null;
            try { await engine.RemoveOtherSystemAsync(selection); }
            catch (Exception ex) { failed = ex; }
            // Reading the PC again is its own step: failing at that says nothing about the removal.
            bool looked = true;
            try { await ReloadAsync(); }
            catch (Exception) { looked = false; }
            EndWork();

            // Gone means every partition that was on the screen is gone. One going and the next failing
            // also changes the selection, and that isn't the same as Linux being gone.
            var before = SelectionParts(selection);
            var remaining = looked ? before.Keys.Intersect(SelectionParts(startup.OtherSelection).Keys).ToArray() : before.Keys.ToArray();
            bool gone = looked && remaining.Length == 0;
            if (looked && !gone && remaining.Length < before.Count)
            {
                int removedGB = (int)Math.Round(before.Where(p => !remaining.Contains(p.Key)).Sum(p => p.Value) / 1073741824.0);
                string why = (failed != null ? Describe(failed) + " " : "") +
                    $"{before.Count - remaining.Length} of its {before.Count} partitions are gone ({removedGB} GB is free), and {remaining.Length} {(remaining.Length == 1 ? "is" : "are")} still there.";
                Arrange(new[] { new[] { Run.Gray("Partly removed"), Run.Black(name) } }, why, Danger, null, 0);
                Footer("Back", ShowChoose, "Remove the rest", startup.OtherGB > 0 ? () => _ = RemoveOtherAsync() : (Action)null);
                return;
            }
            if (!gone)
            {
                string why = failed != null ? Describe(failed)
                    : looked ? "The partitions are still there, and Windows gave no reason."
                    : "roomie can't tell whether they went. Open roomie again to see.";
                Arrange(new[] { new[] { Run.Gray("Couldn't remove"), Run.Black(name) } }, why, Danger, null, 0);
                Footer("Back", ShowChoose, "Try again", looked && startup.OtherGB > 0 ? () => _ = RemoveOtherAsync() : (Action)null);
                return;
            }
            string partly = failed == null ? "" : $" Its partitions are gone, but roomie couldn't finish tidying up: {Describe(failed)}";
            var windows = startup.Drives.FirstOrDefault(d => d.IsWindows);
            if (onWindowsDisk && windows != null && windows.TailFreeGB > 0)
            {
                Arrange(new[] { new[] { Run.Black(name), Run.Gray("is gone.") } },
                    $"{freed} GB is free now. Use it for Linux, or give it back to Windows.{kept}{partly}", Secondary, null, 0);
                target = windows;
                Footer(null, null, "Use it for Linux", ShowChoose, "Give it to Windows", () => _ = ExpandWindowsAsync());
            }
            else
            {
                Arrange(new[] { new[] { Run.Black(name), Run.Gray("is gone.") } }, $"{freed} GB is free now on that disk.{kept}{partly}", Secondary, null, 0);
                // It isn't next to any drive, so Linux can only have it as free space.
                var gap = startup.Drives.Where(d => d.IsFreeSpace).OrderByDescending(d => d.UsableGB).FirstOrDefault();
                if (onWindowsDisk && gap != null) target = gap;
                Footer(null, null, "Done", ShowChoose);
            }
        }

        async Task ExpandWindowsAsync()
        {
            string id = target.Id, title = target.Title, owner = target.IsWindows ? "Windows" : target.InSentence;
            string heading = target.IsWindows ? "Windows" : target.Title;
            int before = target.SizeGB;
            BeginWork(new[] { new[] { Run.Gray("Giving the space to"), Run.Black(owner) } }, "Starting…");
            Exception failed = null;
            try { await engine.ExpandWindowsAsync(id); }
            catch (Exception ex) { failed = ex; }
            bool looked = true;
            try { await ReloadAsync(); }
            catch (Exception) { looked = false; }
            EndWork();

            var row = looked ? startup.Drives.FirstOrDefault(d => d.Id == id) : null;
            if (failed == null && row != null && row.SizeGB > before)
            {
                Arrange(new[] { new[] { Run.Black(heading), Run.Gray("has the space back.") } }, $"{title} is {row.SizeGB} GB now.", Secondary, null, 0);
                Footer("Start over", ShowChoose, "Close", Close);
                return;
            }
            string why = failed != null ? Describe(failed)
                : row != null ? $"{title} is still {row.SizeGB} GB, and Windows gave no reason."
                : "roomie can't tell whether it worked. Open roomie again to see.";
            Arrange(new[] { new[] { Run.Gray("Couldn't give the space to"), Run.Black(owner) } }, why, Danger, null, 0);
            Footer(null, null, "Use it for Linux", ShowChoose, "Try again", () => _ = ExpandWindowsAsync());
        }
    }
}
