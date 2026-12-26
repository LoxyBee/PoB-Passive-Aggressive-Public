using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Xml;
using System.Xml.Linq;

// Independent of PoB's in-place updater. Only writes inside .assistant-updates.
internal static class AssistantUpdates {
    const string Repo = "PathOfBuildingCommunity/PathOfBuilding-PoE2";
    const string Raw = "https://raw.githubusercontent.com/" + Repo + "/";
    static readonly string Root = Directory.GetParent(AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\','/')).FullName;
    static readonly string Cache = Path.Combine(Root, ".assistant-updates");
    static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    static readonly Encoding Utf = new UTF8Encoding(false);
    static readonly StringComparer IgnoreCase = StringComparer.OrdinalIgnoreCase;
    static string latest, installed, review, baseline;
    static int count;

    static void Status(string phase, string message) {
        string file = Path.Combine(Cache, "status.json"), tmp = file + ".tmp";
        File.WriteAllText(tmp, Json.Serialize(new { phase, message, installed, latest, count, review, time = DateTime.UtcNow.ToString("s") }), Utf);
        if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file);
    }

    static bool CachedReview() {
        if (baseline == null) return false;
        foreach (string dir in Directory.GetDirectories(Cache).OrderByDescending(Directory.GetLastWriteTimeUtc)) {
            if (!Regex.IsMatch(Path.GetFileName(dir), @"^\d+\.\d+\.\d+-[0-9a-f]{12}\z") ||
                !File.Exists(Path.Combine(dir,"REVIEW.md")) || !File.Exists(Path.Combine(dir,"changes.tsv")) ||
                !File.Exists(Path.Combine(dir,"baseline.xml")) || Hash(File.ReadAllBytes(Path.Combine(dir,"baseline.xml"))) != baseline) continue;
            review=Path.Combine(dir,"REVIEW.md");
            latest=Path.GetFileName(dir).Split('-')[0];
            count=File.ReadLines(Path.Combine(dir,"changes.tsv")).Count()-1;
            Status("ready","Offline. Showing the last downloaded review.");
            return true;
        }
        return false;
    }

    internal static string Policy(string path) {
        if (Regex.IsMatch(path, @"^(runtime/|src/(Launch|Update)|src/Modules/Assistant)")) return "protected";
        if (Regex.IsMatch(path, @"^src/(Data/|TreeData/|GameVersions\.lua$|Modules/(Calc(?!Sections|Format)|Data|ModParser|ModTools|StatDescriber|ItemTools|Affinity)|Classes/(Item|ModDB|ModStore|ModList|PassiveTree|PassiveSpec)\.lua$)")) return "upstream-math";
        if (Regex.IsMatch(path, @"^src/(Assets/|Classes/(.*Control|ControlHost|Tooltip|PopupDialog|DraggerControl|SearchHost)\.lua$|Modules/(BuildDisplayStats|CalcSections|CalcFormat)\.lua$)")) return "custom-ui";
        return "mixed";
    }

    internal static Dictionary<string,string> Manifest(byte[] data, out string version) {
        if (data.Length > 8388608) throw new InvalidDataException("Oversized manifest");
        XElement xml;
        using (var r = XmlReader.Create(new MemoryStream(data), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null }))
            xml = XElement.Load(r);
        version = (string)xml.Element("Version").Attribute("number");
        if (xml.Name != "PoBVersion" || !Regex.IsMatch(version, @"^\d+\.\d+\.\d+\z")) throw new InvalidDataException("Invalid release");
        var files = new Dictionary<string,string>(IgnoreCase);
        foreach (var file in xml.Elements("File")) {
            string part = (string)file.Attribute("part"), name = (string)file.Attribute("name"), hash = (string)file.Attribute("sha1");
            if (!new[]{"default","runtime","program","tree"}.Contains(part) || !Regex.IsMatch(hash, @"^[a-f0-9]{40}\z") ||
                name.Length > 180 || name.Split('/').Any(x => !Regex.IsMatch(x, @"^[a-zA-Z0-9_{} .-]+\z") || x.EndsWith(".") || x.EndsWith(" ") ||
                Regex.IsMatch(x, @"^(con|aux|nul|prn|com\d|lpt\d)(\.|$)", RegexOptions.IgnoreCase)))
                throw new InvalidDataException("Unsafe manifest entry");
            string path = (part == "runtime" ? "runtime/" : part == "default" ? "" : "src/") + name;
            if (!Regex.IsMatch(path, @"^(src/(Assets|Classes|TreeData|Modules|Data)/|src/[A-Za-z_]+\.lua$|runtime/|changelog\.txt$|help\.txt$|LICENSE\.md$)"))
                throw new InvalidDataException("Review unexpected release path " + path);
            files.Add(path, hash);
        }
        if (!files.ContainsKey("src/Launch.lua") || !files.ContainsKey("src/Modules/Main.lua")) throw new InvalidDataException("Incomplete manifest");
        return files;
    }

    // Same text normalization as update_manifest.py. The upstream manifest uses SHA-1.
    internal static string Hash(byte[] data) {
        if (Array.IndexOf(data, (byte)0) < 0) {
            var normalized = new MemoryStream();
            for (int i=0; i<data.Length; i++) {
                byte b = data[i];
                if (b == 13 || b == 10) {
                    normalized.WriteByte(13); normalized.WriteByte(10);
                    if (b == 13 && i+1<data.Length && data[i+1]==10) i++;
                } else normalized.WriteByte(b);
            }
            data = normalized.ToArray();
        }
        using (var sha = SHA1.Create()) return BitConverter.ToString(sha.ComputeHash(data)).Replace("-","").ToLowerInvariant();
    }

    static byte[] Read(ZipArchive zip, string key, long limit) {
        var entry = zip.GetEntry(key);
        if (entry == null || entry.Length > limit) throw new InvalidDataException("Missing or oversized " + key);
        using (var s = entry.Open()) {
            byte[] data = new byte[entry.Length];
            for (int i=0; i<data.Length;) {
                int n = s.Read(data,i,data.Length-i);
                if (n==0) throw new EndOfStreamException();
                i+=n;
            }
            if (s.ReadByte()!=-1) throw new InvalidDataException("Invalid size");
            return data;
        }
    }

    static void Download(WebClient web, string sha, string path) {
        using (var s = web.OpenRead("https://codeload.github.com/" + Repo + "/zip/" + sha))
        using (var f = File.Create(path)) {
            byte[] buf = new byte[131072];
            int n; long last = 0;
            while ((n=s.Read(buf,0,buf.Length))>0) {
                f.Write(buf,0,n);
                if (f.Length > 1500000000) throw new InvalidDataException("Download too large");
                if (f.Length-last > 10485760) {
                    last=f.Length;
                    Status("downloading","Downloaded " + last/1048576 + " MiB");
                }
            }
        }
    }

    internal static void Stage(string sha, byte[] manifest, Dictionary<string,string> old, Dictionary<string,string> next,
                               string[] paths, string archive, string folder) {
        string prefix = "PathOfBuilding-PoE2-" + sha + "/";
        Directory.CreateDirectory(folder);
        File.WriteAllBytes(Path.Combine(folder,"upstream.xml"),manifest);
        File.Copy(Path.Combine(Root,"manifest.xml"), Path.Combine(folder,"baseline.xml"));
        int overlap=0, done=0;
        long total=0;
        using (var zip=ZipFile.OpenRead(archive))
        using (var report=new StreamWriter(Path.Combine(folder,"changes.tsv"),false,Utf)) {
            if (!Read(zip,prefix+"manifest.xml",8388608).SequenceEqual(manifest)) throw new InvalidDataException("Release manifest changed");
            report.WriteLine("path\taction\tpolicy\tlocal_state\tbaseline_sha1\tlocal_sha1\tupstream_sha1");
            foreach (var path in paths) {
                string before, after;
                old.TryGetValue(path,out before);
                next.TryGetValue(path,out after);
                string local=Path.Combine(Root,path);
                string current=File.Exists(local) ? Hash(File.ReadAllBytes(local)) : null;
                string state=current==after ? "already-matches" : current==before ? "clean" : "overlap";
                if (state=="overlap") overlap++;
                string action=after==null ? "remove" : before==null ? "add" : "change";
                report.WriteLine(String.Join("\t",path,action,Policy(path),state,before,current,after));
                if (after!=null) {
                    var data=Read(zip,prefix+path,268435456);
                    total+=data.Length;
                    if (total>2000000000 || Hash(data)!=after) throw new InvalidDataException("Verification failed for "+path);
                    string dest=Path.Combine(folder,"incoming",path);
                    Directory.CreateDirectory(Path.GetDirectoryName(dest));
                    File.WriteAllBytes(dest,data);
                }
                if (++done%50==0) Status("verifying","Verified "+done+" of "+paths.Length+" changes");
            }
        }
        File.WriteAllText(Path.Combine(folder,"REVIEW.md"),
            "# Upstream integration request\n\nBase "+installed+" to "+latest+" at https://github.com/"+Repo+"/commit/"+sha+
            "\n\n"+paths.Length+" changed paths, "+overlap+" local overlaps. Recheck local hashes before merging.\n\n"+
            File.ReadAllText(Path.Combine(Root,"UPDATE_POLICY.md")),Utf);
    }

    static void Run(bool stage) {
        Status("checking","Checking official releases...");
        byte[] original=File.ReadAllBytes(Path.Combine(Root,"manifest.xml"));
        var old=Manifest(original,out installed);
        baseline=Hash(original);
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        using (var web=new WebClient()) {
            web.Headers["User-Agent"]="PoB-Assistant-Update-Review";
            string sha="master";
            if (stage) {
                var commit=Json.Deserialize<Dictionary<string,object>>(Utf.GetString(web.DownloadData("https://api.github.com/repos/"+Repo+"/commits/master")));
                sha=(string)commit["sha"];
                if (!Regex.IsMatch(sha,@"^[a-f0-9]{40}\z")) throw new InvalidDataException("Invalid commit");
            }
            byte[] manifest=web.DownloadData(Raw+sha+"/manifest.xml");
            var next=Manifest(manifest,out latest);
            var paths=next.Keys.Union(old.Keys,IgnoreCase).Where(k=>!old.ContainsKey(k)||!next.ContainsKey(k)||old[k]!=next[k]).OrderBy(x=>x,StringComparer.Ordinal).ToArray();
            count=paths.Length;
            int comparison=new Version(latest).CompareTo(new Version(installed));
            if (comparison<0) throw new InvalidDataException("Upstream version is older than the baseline");
            if (count==0 && comparison==0) { Status("current","Upstream baseline is current."); return; }
            string id=latest+"-"+Hash(manifest).Substring(0,12);
            string folder=Path.Combine(Cache,id);
            if (File.Exists(Path.Combine(folder,"baseline.xml")) && Hash(File.ReadAllBytes(Path.Combine(folder,"baseline.xml")))!=baseline)
                throw new InvalidDataException("Baseline changed. Move the old review folder aside first.");
            if (!File.Exists(Path.Combine(folder,"REVIEW.md"))) {
                if (!stage) { Status("available","Upstream changes available"); return; }
                string archive=Path.Combine(Cache,"source.partial"), temp=folder+"-"+Guid.NewGuid().ToString("N").Substring(0,8);
                try {
                    Status("downloading","Downloading upstream source...");
                    Download(web,sha,archive);
                    Status("verifying","Checking files...");
                    Stage(sha,manifest,old,next,paths,archive,temp);
                    Directory.Move(temp,folder);
                } finally {
                    if (File.Exists(archive)) File.Delete(archive);
                    if (Directory.Exists(temp)) Directory.Delete(temp,true);
                }
            }
            review=Path.Combine(folder,"REVIEW.md");
            Status("ready","Verified files ready for agent review.");
        }
    }

    static int Main(string[] args) {
        Directory.CreateDirectory(Cache);
        if ((File.GetAttributes(Cache)&FileAttributes.ReparsePoint)!=0) return 1;
        FileStream gate;
        try { gate=File.Open(Path.Combine(Cache,"worker.lock"),FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None); }
        catch (IOException) { return 2; }
        using (gate) {
            try { Run(args.Length==1 && args[0]=="stage"); return 0; }
            catch (Exception e) {
                if (e is WebException && (args.Length==0 || args[0]=="check")) {
                    try { if (CachedReview()) return 0; } catch (IOException) { }
                }
                Status("error",e.Message); return 1;
            }
        }
    }
}
