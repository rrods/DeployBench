// IdentificaPC.exe: mostra il codice del modello (ID lotto) usato da DeployBench per i driver,
// il numero di serie e l'UUID. Legge la tabella SMBIOS dal firmware (GetSystemFirmwareTable):
// niente WMI e niente PowerShell, quindi funziona anche in WinPE.
// "Salva i driver..." fa scegliere i driver installati e li salva in uno zip con Drivers\<Produttore>\<ID> - <modello> W10/W11.
// Testi in inglese; in italiano con /it.
// Stessa logica di Get-StudioHardwareId in payload\Studio\Studio.Common.ps1.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("IdentificaPC")]
[assembly: System.Reflection.AssemblyProduct("DeployBench")]
[assembly: System.Reflection.AssemblyVersion("%VERSION%")]
[assembly: System.Reflection.AssemblyFileVersion("%VERSION%")]

static class PcId
{
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint GetSystemFirmwareTable(uint provider, uint id, byte[] buffer, uint size);
    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();

    static bool It = false;
    static string T(string it, string en) { return It ? it : en; }

    class Info
    {
        public string Manufacturer = "", Product = "", Version = "", Serial = "", Uuid = "", Sku = "", Family = "", Board = "";
    }

    static string Str(byte[] t, int start, int len, int idx)
    {
        if (idx == 0) return "";
        int p = start + len, n = 1;
        while (p < t.Length && t[p] != 0)
        {
            int e = p; while (e < t.Length && t[e] != 0) e++;
            if (n == idx) return Encoding.ASCII.GetString(t, p, e - p).Trim();
            n++; p = e + 1;
        }
        return "";
    }

    static Info Read()
    {
        var info = new Info();
        const uint RSMB = 0x52534D42;
        uint size = GetSystemFirmwareTable(RSMB, 0, null, 0);
        if (size == 0) return info;
        var raw = new byte[size];
        GetSystemFirmwareTable(RSMB, 0, raw, size);
        int major = raw[1], minor = raw[2];
        int tlen = BitConverter.ToInt32(raw, 4);
        var t = new byte[Math.Min(tlen, raw.Length - 8)];
        Array.Copy(raw, 8, t, 0, t.Length);
        int p = 0;
        while (p + 4 <= t.Length)
        {
            int type = t[p], len = t[p + 1];
            if (len < 4) break;
            if (type == 1 && len >= 8)
            {
                info.Manufacturer = Str(t, p, len, t[p + 4]);
                info.Product = Str(t, p, len, t[p + 5]);
                info.Version = Str(t, p, len, t[p + 6]);
                info.Serial = Str(t, p, len, t[p + 7]);
                if (len >= 0x18)
                {
                    var u = new byte[16]; Array.Copy(t, p + 8, u, 0, 16);
                    bool le = major > 2 || (major == 2 && minor >= 6);
                    info.Uuid = FormatUuid(u, le);
                }
                if (len >= 0x1B) { info.Sku = Str(t, p, len, t[p + 0x19]); info.Family = Str(t, p, len, t[p + 0x1A]); }
            }
            else if (type == 2 && len >= 6 && info.Board == "")
            {
                info.Board = Str(t, p, len, t[p + 5]);
            }
            else if (type == 127) break;
            // salta la parte formattata e le stringhe (terminate da doppio zero)
            int q = p + len;
            while (q + 1 < t.Length && !(t[q] == 0 && t[q + 1] == 0)) q++;
            p = q + 2;
        }
        return info;
    }

    static string FormatUuid(byte[] u, bool littleEndian)
    {
        bool allFF = true, all00 = true;
        foreach (var b in u) { if (b != 0xFF) allFF = false; if (b != 0) all00 = false; }
        if (allFF || all00) return "";
        int[] order = littleEndian ? new[] { 3, 2, 1, 0, -1, 5, 4, -1, 7, 6, -1, 8, 9, -1, 10, 11, 12, 13, 14, 15 }
                                   : new[] { 0, 1, 2, 3, -1, 4, 5, -1, 6, 7, -1, 8, 9, -1, 10, 11, 12, 13, 14, 15 };
        var sb = new StringBuilder();
        foreach (var i in order) { if (i < 0) sb.Append('-'); else sb.Append(u[i].ToString("X2")); }
        return sb.ToString();
    }

    static readonly Regex Junk = new Regex(@"^(|0+|none|n/?a|default string|to be filled.*|system sku.*|sku|not applicable|invalid)$", RegexOptions.IgnoreCase);

    static string Vendor(string m)
    {
        m = m.Trim();
        if (Regex.IsMatch(m, @"^(HP|Hewlett)", RegexOptions.IgnoreCase)) return "HP";
        if (Regex.IsMatch(m, @"^Dell", RegexOptions.IgnoreCase)) return "Dell";
        if (Regex.IsMatch(m, @"^Lenovo", RegexOptions.IgnoreCase)) return "Lenovo";
        if (Regex.IsMatch(m, @"^Microsoft", RegexOptions.IgnoreCase)) return "Microsoft";
        if (Regex.IsMatch(m, @"^ASUS", RegexOptions.IgnoreCase)) return "ASUS";   // ASUSTeK COMPUTER INC.
        var first = m.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
        return first.Length > 0 ? Regex.Replace(first[0], "[^A-Za-z0-9]", "") : "";
    }

    static string HardwareId(Info i, out string source)
    {
        var c = new List<KeyValuePair<string, string>>();
        switch (Vendor(i.Manufacturer))
        {
            case "HP":
                c.Add(new KeyValuePair<string, string>(i.Board, T("Platform ID della scheda madre", "motherboard Platform ID")));
                c.Add(new KeyValuePair<string, string>(i.Sku, "SystemSKU")); break;
            case "Lenovo":
                c.Add(new KeyValuePair<string, string>(i.Product.Trim().Length >= 4 ? i.Product.Trim().Substring(0, 4) : "", T("machine type (prime 4 lettere del modello)", "machine type (first 4 chars of the model)")));
                c.Add(new KeyValuePair<string, string>(i.Sku, "SystemSKU")); break;
            default:
                c.Add(new KeyValuePair<string, string>(i.Sku, "SystemSKU"));
                c.Add(new KeyValuePair<string, string>(i.Board, T("modello della scheda madre", "motherboard product"))); break;
        }
        foreach (var kv in c)
        {
            var x = (kv.Key ?? "").Trim();
            if (x != "" && !Junk.IsMatch(x)) { source = kv.Value; return Regex.Replace(x, @"[\\/:*?""<>|]", "_"); }
        }
        source = ""; return "";
    }

    static string Reg(string key, string name)
    {
        try { return Convert.ToString(Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\" + key, name, "")) ?? ""; } catch { return ""; }
    }
    // In WinPE i driver "installati" sono quelli di WinPE, non del PC
    static bool InWinPE()
    {
        using (var k = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\MiniNT")) return k != null;
    }
    // " W10" / " W11": i profili di selezione *W10 e *W11 trovano la cartella da soli
    static string OsSuffix()
    {
        const string cv = @"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
        int build; int.TryParse(Reg(cv, "CurrentBuildNumber"), out build);
        if (build < 10240 || Reg(cv, "InstallationType") != "Client") return "";
        return build >= 22000 ? " W11" : " W10";
    }
    static string Q(string s) { return "'" + s.Replace("'", "''") + "'"; }

    // Pacchetto driver aggiunto a questo Windows (oemN.inf). Quelli inclusi in Windows non ci sono: ogni Windows li ha gia'.
    class Drv
    {
        public int Num; public string Name = "", Class = "", Provider = "", Version = "", Inf = ""; public DateTime Date; public long Size;
        public bool Microsoft { get { return Regex.IsMatch(Provider, @"^\s*(Microsoft|Xbox)\b", RegexOptions.IgnoreCase); } }
    }

    // Elenco completo da "pnputil /enum-drivers" (il registro DriverDatabase ne mostra solo una parte), senza essere
    // amministratore. Le etichette sono nella lingua di Windows: si leggono i valori per posizione e per formato.
    // Dal registro arrivano i nomi dei dispositivi, dal DriverStore la dimensione.
    static List<Drv> ReadDrivers()
    {
        var res = new List<Drv>();
        var hklm = Microsoft.Win32.Registry.LocalMachine;
        // Nomi dei dispositivi per file INF, e nomi delle classi
        var names = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
        var classes = new Dictionary<Guid, string>();
        using (var ck = hklm.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Class"))
            if (ck != null) foreach (var g in ck.GetSubKeyNames())
            {
                Guid gid; if (!Guid.TryParse(g, out gid)) continue;
                try
                {
                    using (var gk = ck.OpenSubKey(g))
                    {
                        classes[gid] = Convert.ToString(gk.GetValue("Class", ""));
                        foreach (var n in gk.GetSubKeyNames())
                        {
                            if (!Regex.IsMatch(n, @"^\d{4}$")) continue;
                            try
                            {
                                using (var d = gk.OpenSubKey(n))
                                {
                                    var inf = Convert.ToString(d.GetValue("InfPath", "")); var desc = Convert.ToString(d.GetValue("DriverDesc", ""));
                                    if (inf == "" || desc == "") continue;
                                    if (!names.ContainsKey(inf)) names[inf] = new List<string>();
                                    if (!names[inf].Contains(desc)) names[inf].Add(desc);
                                }
                            }
                            catch { }   // qualche chiave e' riservata al sistema
                        }
                    }
                }
                catch { }
            }
        var win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        string text;
        using (var p = Process.Start(new ProcessStartInfo(Path.Combine(win, @"System32\pnputil.exe"), "/enum-drivers") { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true }))
        { text = p.StandardOutput.ReadToEnd(); p.WaitForExit(); }
        foreach (var block in Regex.Split(text.Replace("\r", ""), @"\n\s*\n"))
        {
            var v = new List<string>();
            foreach (var line in block.Split('\n')) { int c = line.IndexOf(':'); if (c > 0) v.Add(line.Substring(c + 1).Trim()); }
            // valori: oemN.inf, nome originale, produttore, classe, GUID della classe, ..., "data versione", firma
            int o = v.FindIndex(x => Regex.IsMatch(x, @"^oem\d+\.inf$", RegexOptions.IgnoreCase));
            if (o < 0 || o + 2 >= v.Count) continue;
            var r = new Drv { Num = int.Parse(Regex.Match(v[o], @"\d+").Value), Inf = v[o + 1], Name = v[o + 1], Provider = v[o + 2] };
            for (int k = o + 3; k < v.Count; k++)
            {
                Guid g; string cn;
                if (r.Class == "" && Guid.TryParse(v[k], out g)) r.Class = classes.TryGetValue(g, out cn) && cn != "" ? cn : v[k - 1];
                var dv = Regex.Match(v[k], @"^(\d{1,2}/\d{1,2}/\d{4})\s+(\d+(\.\d+)+)$");
                if (dv.Success) { r.Version = dv.Groups[2].Value; DateTime d; if (DateTime.TryParseExact(dv.Groups[1].Value, "M/d/yyyy", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out d)) r.Date = d; }
            }
            r.Size = StoreSize(win, v[o], r.Inf);
            List<string> dn;
            if (names.TryGetValue(v[o], out dn)) r.Name = dn[0] + (dn.Count > 1 ? " (+" + (dn.Count - 1) + ")" : "");
            res.Add(r);
        }
        return res;
    }

    // Dimensione del pacchetto nel DriverStore: la cartella <nome>.inf_* il cui INF e' uguale a Windows\INF\oemN.inf
    static long StoreSize(string win, string oem, string inf)
    {
        try
        {
            var mine = File.ReadAllBytes(Path.Combine(win, "INF", oem));
            foreach (var d in Directory.GetDirectories(Path.Combine(win, @"System32\DriverStore\FileRepository"), inf + "_*"))
            {
                var fi = new FileInfo(Path.Combine(d, inf));
                if (!fi.Exists || fi.Length != mine.Length) continue;
                var other = File.ReadAllBytes(fi.FullName); int i = 0; while (i < mine.Length && mine[i] == other[i]) i++;
                if (i < mine.Length) continue;
                long s = 0; foreach (var x in new DirectoryInfo(d).GetFiles("*", SearchOption.AllDirectories)) s += x.Length;
                return s;
            }
        }
        catch { }
        return 0;
    }

    static string Mb(long b) { var ci = It ? System.Globalization.CultureInfo.CurrentCulture : System.Globalization.CultureInfo.InvariantCulture; return b >= 1L << 30 ? (b / 1073741824.0).ToString("0.0", ci) + " GB" : (b / 1048576.0).ToString("0.0", ci) + " MB"; }

    class ByColumn : System.Collections.IComparer
    {
        public int Col = 1; public bool Desc;
        static int Cmp(Drv a, Drv b, int c)
        {
            switch (c)
            {
                case 1: return string.Compare(a.Class, b.Class, StringComparison.CurrentCultureIgnoreCase);
                case 2: return string.Compare(a.Provider, b.Provider, StringComparison.CurrentCultureIgnoreCase);
                case 3: Version x, y; System.Version.TryParse(a.Version, out x); System.Version.TryParse(b.Version, out y); return System.Collections.Comparer.Default.Compare(x, y);
                case 4: return a.Date.CompareTo(b.Date);
                case 5: return a.Size.CompareTo(b.Size);
                case 6: return string.Compare(a.Inf, b.Inf, StringComparison.OrdinalIgnoreCase);
                default: return string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase);
            }
        }
        public int Compare(object x, object y)
        {
            var a = (Drv)((ListViewItem)x).Tag; var b = (Drv)((ListViewItem)y).Tag;
            int r = Cmp(a, b, Col); if (r == 0) r = Cmp(a, b, 0);
            return Desc ? -r : r;
        }
    }

    // Finestra con le caselle: spuntati all'inizio i driver non Microsoft (tutti sui Surface). null = annullato
    static List<int> PickDrivers(IWin32Window owner, List<Drv> drivers, bool keepMicrosoft)
    {
        using (var f = new Form { Text = T("Scegli i driver", "Choose drivers") + " - DeployBench", StartPosition = owner == null ? FormStartPosition.CenterScreen : FormStartPosition.CenterParent, Font = new Font("Segoe UI", 9.5f), BackColor = SystemColors.Window, MinimizeBox = false, ShowInTaskbar = owner == null })
        {
            float z; using (var g = f.CreateGraphics()) z = g.DpiX / 96f;
            f.ClientSize = new Size((int)(980 * z), (int)(560 * z)); f.MinimumSize = new Size((int)(700 * z), (int)(360 * z));
            try { f.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            var top = new Label { Dock = DockStyle.Top, AutoSize = false, Height = (int)(52 * z), Padding = new Padding((int)(12 * z), (int)(8 * z), (int)(12 * z), 0), Text = (keepMicrosoft
                ? T("Spunta i driver da salvare. Su un Surface sono spuntati tutti: quelli Microsoft fanno funzionare l'hardware.", "Tick the drivers to save. On a Surface all are ticked: the Microsoft ones drive the hardware.")
                : T("Spunta i driver da salvare. I driver Microsoft sono senza spunta: Windows li rimette da solo.", "Tick the drivers to save. Microsoft drivers are not ticked: Windows puts them back by itself."))
                + "\r\n" + T("I driver inclusi in Windows non sono nell'elenco. Clic su una colonna per ordinare.", "Drivers included in Windows are not listed. Click a column to sort.") };
            var lv = new ListView { Dock = DockStyle.Fill, View = View.Details, CheckBoxes = true, FullRowSelect = true, HideSelection = false, BorderStyle = BorderStyle.FixedSingle };
            foreach (var c in new[] { new { t = T("Nome", "Name"), w = 275 }, new { t = T("Classe", "Class"), w = 120 }, new { t = T("Produttore", "Provider"), w = 155 }, new { t = T("Versione", "Version"), w = 110 }, new { t = T("Data", "Date"), w = 85 }, new { t = T("Dimensione", "Size"), w = 75 }, new { t = "INF", w = 135 } })
                lv.Columns.Add(c.t, (int)(c.w * z), c.w == 75 ? HorizontalAlignment.Right : HorizontalAlignment.Left);
            foreach (var d in drivers)
            {
                var it = new ListViewItem(new[] { d.Name, d.Class, d.Provider, d.Version, d.Date.Year > 1970 ? d.Date.ToString("yyyy-MM-dd") : "", d.Size > 0 ? Mb(d.Size) : "", d.Inf }) { Tag = d };
                it.Checked = keepMicrosoft || !d.Microsoft; lv.Items.Add(it);
            }
            var sort = new ByColumn(); lv.ListViewItemSorter = sort; lv.Sort();
            lv.ColumnClick += (s, e) => { sort.Desc = sort.Col == e.Column && !sort.Desc; sort.Col = e.Column; lv.Sort(); };
            var bar = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = (int)(48 * z), Padding = new Padding((int)(8 * z)), WrapContents = false };
            var right = new FlowLayoutPanel { Dock = DockStyle.Right, FlowDirection = FlowDirection.RightToLeft, AutoSize = true, WrapContents = false, Padding = new Padding((int)(8 * z)) };
            var bottom = new Panel { Dock = DockStyle.Bottom, Height = (int)(50 * z) }; bar.Dock = DockStyle.Fill; bottom.Controls.Add(bar); bottom.Controls.Add(right);
            var all = new Button { Text = T("Tutti", "All"), AutoSize = true }; var none = new Button { Text = T("Nessuno", "None"), AutoSize = true }; var non = new Button { Text = T("Solo non Microsoft", "Non-Microsoft only"), AutoSize = true };
            var cnt = new Label { AutoSize = true, Margin = new Padding((int)(12 * z), (int)(8 * z), 0, 0), ForeColor = SystemColors.GrayText };
            var ok = new Button { Text = "OK", AutoSize = true, DialogResult = DialogResult.OK }; var no = new Button { Text = T("Annulla", "Cancel"), AutoSize = true, DialogResult = DialogResult.Cancel };
            bar.Controls.AddRange(new Control[] { all, none, non, cnt }); right.Controls.Add(no); right.Controls.Add(ok);
            bool busy = false;
            Action count = () =>
            {
                int n = 0; long b = 0; foreach (ListViewItem x in lv.Items) if (x.Checked) { n++; b += ((Drv)x.Tag).Size; }
                cnt.Text = string.Format(T("{0} di {1} driver, {2}", "{0} of {1} drivers, {2}"), n, lv.Items.Count, Mb(b)); ok.Enabled = n > 0;
            };
            Action<Func<Drv, bool>> set = q => { busy = true; lv.BeginUpdate(); foreach (ListViewItem x in lv.Items) x.Checked = q((Drv)x.Tag); lv.EndUpdate(); busy = false; count(); };
            all.Click += (s, e) => set(d => true); none.Click += (s, e) => set(d => false); non.Click += (s, e) => set(d => !d.Microsoft);
            lv.ItemChecked += (s, e) => { if (!busy) count(); };
            f.Controls.Add(lv); f.Controls.Add(top); f.Controls.Add(bottom); f.AcceptButton = ok; f.CancelButton = no;
            // Alla prima apparizione ListView rimanda ItemChecked per ogni riga: si conta una volta sola, alla fine
            busy = true; f.Shown += (s, e) => { busy = false; count(); f.Activate(); };
            if (f.ShowDialog(owner) != DialogResult.OK) return null;
            var res = new List<int>(); foreach (ListViewItem x in lv.Items) if (x.Checked) res.Add(((Drv)x.Tag).Num);
            return res;
        }
    }

    // Esporta i pacchetti scelti (oemN.inf) come Get-StudioDriverExportBody in src\Studio.Engine.ps1, in una cartella
    // temporanea, e crea lo zip (dentro: Drivers\<Produttore>\<cartella>) con un nome provvisorio: un'operazione
    // interrotta non lascia uno zip a meta' con il nome giusto.
    static string ExportScript(string zip, string rel, IEnumerable<int> nums)
    {
        return "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; $code = 1; $z = $null\n" +
            "$Host.UI.RawUI.WindowTitle = " + Q(T("DeployBench - salvataggio driver", "DeployBench - saving drivers")) + "\n" +
            "$zip = " + Q(zip) + "; $part = $zip + '.part'; $nums = @(" + string.Join(",", nums) + ")\n" +
            "$tmp = Join-Path $env:TEMP ('DBdrv-' + [guid]::NewGuid().ToString('N').Substring(0, 8))\n" +
            "try {\n" +
            "Write-Host " + Q(T("Salvataggio dei driver, qualche minuto. Non chiudere questa finestra.", "Saving the drivers, a few minutes. Do not close this window.")) + " -ForegroundColor Cyan\n" +
            "[void][IO.Directory]::CreateDirectory($tmp); $bad = @(); $i = 0\n" +
            "foreach ($n in $nums) {\n" +
            "  $i++; $inf = \"oem$n.inf\"; $dir = Join-Path $tmp $inf; [void][IO.Directory]::CreateDirectory($dir)\n" +
            "  & pnputil.exe /export-driver $inf $dir | Out-Null\n" +
            "  if ($LASTEXITCODE -ne 0) { $bad += \"$inf (pnputil $LASTEXITCODE)\"; Remove-Item -LiteralPath $dir -Recurse -Force; continue }\n" +
            "  $o = @(Get-ChildItem -LiteralPath $dir -Filter *.inf)[0]; $name = if ($o) { \"$($o.Name)_oem$n\" } else { $inf }\n" +
            "  if ($name -ne $inf) { Rename-Item -LiteralPath $dir -NewName $name }\n" +
            "  Write-Host \"[$i/$($nums.Count)] $name\"\n" +
            "}\n" +
            "if ($bad.Count -eq $nums.Count) { throw (" + Q(T("Nessun driver esportato: ", "No driver was exported: ")) + " + $bad[0]) }\n" +
            "Write-Host " + Q(T("Creazione dello zip...", "Creating the zip...")) + " -ForegroundColor Cyan\n" +
            "Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem\n" +
            "if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force }\n" +
            "$root = (Get-Item -LiteralPath $tmp).FullName.TrimEnd('\\') + '\\'\n" +
            "$z = [IO.Compression.ZipFile]::Open($part, 'Create')\n" +
            "foreach ($x in [IO.Directory]::GetFiles($root, '*', 'AllDirectories')) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $x, (" + Q(rel.Replace('\\', '/') + "/") + " + $x.Substring($root.Length).Replace('\\', '/')), 'Optimal') }\n" +
            "$z.Dispose(); $z = $null\n" +
            "Move-Item -LiteralPath $part -Destination $zip -Force\n" +
            "$code = 0\n" +
            "if ($bad.Count) { Write-Host " + Q(T("Driver non esportati:", "Drivers not exported:")) + " -ForegroundColor Yellow; $bad | ForEach-Object { Write-Host \"  $_\" }; Read-Host " + Q(T("Premi Invio per chiudere", "Press Enter to close")) + " }\n" +
            "} catch { Write-Host $_.Exception.Message -ForegroundColor Red; Read-Host " + Q(T("Premi Invio per chiudere", "Press Enter to close")) + "\n" +
            "} finally {\n" +
            "if ($z) { $z.Dispose() }\n" +
            "foreach ($x in $part, $tmp) { if (Test-Path -LiteralPath $x) { Remove-Item -LiteralPath $x -Recurse -Force -ErrorAction SilentlyContinue } }\n" +
            "}\n" +
            "exit $code\n";
    }

    [STAThread]
    static void Main(string[] args)
    {
        foreach (var a in args) if (a.TrimStart('/', '-').ToLowerInvariant() == "it") It = true;
        bool textMode = false;
        foreach (var a in args) if (a.TrimStart('/', '-').ToLowerInvariant() == "text") textMode = true;
        var i = Read();
        string src; var id = HardwareId(i, out src);
        var vendor = Vendor(i.Manufacturer);
        var friendly = (vendor == "Lenovo" && i.Version != "") ? i.Version : i.Product;
        var folder = id != "" ? (id + " - " + Regex.Replace(friendly, @"[\\/:*?""<>|]", "_").Trim()).TrimEnd('-', ' ') : "";
        var serial = Junk.IsMatch(i.Serial) || Regex.IsMatch(i.Serial, "^(DEFAULTSTRING|TOBEFILLEDBYOEM|SYSTEMSERIALNUMBER)$", RegexOptions.IgnoreCase) ? "" : i.Serial;

        var rows = new List<string[]> {
            new[] { T("Produttore", "Manufacturer"), i.Manufacturer },
            new[] { T("Modello", "Model"), friendly },
            new[] { T("ID lotto (modello)", "Model ID (batch)"), id == "" ? T("non disponibile", "not available") : id },
            new[] { T("Letto da", "Read from"), src },
            new[] { T("Cartella driver", "Driver folder"), folder == "" ? "" : "Drivers\\" + vendor + "\\" + folder },
            new[] { T("Numero di serie", "Serial number"), serial },
            new[] { "UUID", i.Uuid },
            new[] { "SystemSKU", i.Sku },
            new[] { T("Scheda madre", "Motherboard"), i.Board },
            new[] { T("Famiglia", "Family"), i.Family },
        };
        var text = new StringBuilder();
        foreach (var r in rows) text.AppendLine(r[0] + ": " + r[1]);

        if (textMode)
        {
            // modalita' testo, per script: IdentificaPC.exe /text > pc.txt
            Console.Write(text.ToString()); return;
        }

        try { SetProcessDPIAware(); } catch { }   // nitido con lo zoom di Windows (125%, 150%)
        Application.EnableVisualStyles();
        // Usato da DeployBench: solo la scelta dei driver, numeri degli oemN.inf scritti nel file (assente = annullato)
        int pick = Array.FindIndex(args, a => a.TrimStart('/', '-').ToLowerInvariant() == "pick");
        if (pick >= 0 && pick + 1 < args.Length)
        {
            var sel = PickDrivers(null, ReadDrivers(), vendor == "Microsoft");
            if (sel != null) File.WriteAllText(args[pick + 1], string.Join(",", sel));
            return;
        }
        var f = new Form { Text = T("Identifica PC", "Identify PC") + " - DeployBench", FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterScreen, Font = new Font("Segoe UI", 9.5f), AutoScaleMode = AutoScaleMode.Dpi, BackColor = SystemColors.Window };
        try { f.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        var big = new Label { Text = id == "" ? "?" : id, Font = new Font("Segoe UI", 28f, FontStyle.Bold), AutoSize = true, Location = new Point(20, 14) };
        var cap = new Label { Text = T("ID lotto: il codice del modello che DeployBench usa per scegliere i driver", "Model ID: the code DeployBench uses to pick the drivers"), AutoSize = true, ForeColor = SystemColors.GrayText, Location = new Point(24, 68) };
        f.Controls.Add(big); f.Controls.Add(cap);
        var grid = new TableLayoutPanel { Location = new Point(20, 100), AutoSize = true, ColumnCount = 2 };
        foreach (var r in rows)
        {
            grid.Controls.Add(new Label { Text = r[0], AutoSize = true, ForeColor = SystemColors.GrayText, Margin = new Padding(3, 4, 16, 4) });
            grid.Controls.Add(new TextBox { Text = r[1], ReadOnly = true, BorderStyle = BorderStyle.None, BackColor = SystemColors.Window, Width = 430, Margin = new Padding(3, 4, 3, 4), TabStop = false });
        }
        f.Controls.Add(grid);
        f.PerformLayout();
        int y = grid.Bottom + 16;
        var bId = new Button { Text = T("Copia ID", "Copy ID"), Location = new Point(20, y), AutoSize = true, Enabled = id != "" };
        var bFolder = new Button { Text = T("Copia nome cartella", "Copy folder name"), Location = new Point(bId.Right + 120, y), AutoSize = true, Enabled = folder != "" };
        var bSave = new Button { Text = T("Salva .txt", "Save .txt"), Location = new Point(bFolder.Right + 140, y), AutoSize = true };
        var bDrv = new Button { Text = T("Salva i driver...", "Save drivers..."), Location = new Point(bSave.Right + 140, y), AutoSize = true, Enabled = !InWinPE() };
        var bClose = new Button { Text = T("Chiudi", "Close"), AutoSize = true, DialogResult = DialogResult.Cancel };
        bId.Click += (s, e) => { Clipboard.SetText(id); };
        bFolder.Click += (s, e) => { Clipboard.SetText(folder); };
        bSave.Click += (s, e) =>
        {
            // accanto all'exe (es. sulla chiavetta), con il seriale nel nome
            var name = "PC-" + (serial != "" ? Regex.Replace(serial, "[^A-Za-z0-9_-]", "") : (id != "" ? id : "unknown")) + ".txt";
            var dir = Path.GetDirectoryName(Application.ExecutablePath);
            var path = Path.Combine(dir, name);
            try { File.WriteAllText(path, text.ToString()); }
            catch { path = Path.Combine(Path.GetTempPath(), name); File.WriteAllText(path, text.ToString()); }
            MessageBox.Show(f, T("Salvato in ", "Saved to ") + path, f.Text);
        };
        bDrv.Click += (s, e) =>
        {
            var name = (folder != "" ? folder : Regex.Replace(friendly, @"[\\/:*?""<>|]", "_").Trim()) + OsSuffix();
            var rel = Path.Combine("Drivers", vendor == "" ? "PC" : vendor, name.Trim());
            var list = ReadDrivers();
            if (list.Count == 0) { MessageBox.Show(f, T("Su questo PC ci sono solo i driver inclusi in Windows: niente da salvare.", "This PC only has the drivers included in Windows: nothing to save."), f.Text); return; }
            var nums = PickDrivers(f, list, vendor == "Microsoft");
            if (nums == null) return;
            string dest;
            using (var d = new SaveFileDialog { Title = T("Salva i driver di questo PC", "Save this PC's drivers"), InitialDirectory = Path.GetDirectoryName(Application.ExecutablePath), FileName = "Drivers " + (vendor == "" ? "PC" : vendor) + " " + name.Trim() + ".zip", Filter = "Zip (*.zip)|*.zip", DefaultExt = "zip", AddExtension = true })
            {
                if (d.ShowDialog(f) != DialogResult.OK) return;
                dest = d.FileName;
            }
            // PowerShell come amministratore: pnputil lo richiede
            var script = Convert.ToBase64String(Encoding.Unicode.GetBytes(ExportScript(dest, rel, nums)));
            var p = new Process { EnableRaisingEvents = true, SynchronizingObject = f };
            p.StartInfo = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -EncodedCommand " + script) { UseShellExecute = true, Verb = "runas" };
            p.Exited += (s2, e2) =>
            {
                bDrv.Enabled = true; bDrv.Text = T("Salva i driver...", "Save drivers...");
                int code = p.ExitCode; p.Dispose();
                if (code == 0)
                {
                    MessageBox.Show(f, T("Driver salvati in:", "Drivers saved in:") + "\r\n" + dest + "\r\n\r\n" + T("Per usarli estrai lo zip nella cartella del progetto di DeployBench, poi nella pagina Driver premi Rileggi cartella Drivers.", "To use them, extract the zip into your DeployBench project folder, then press Rescan Drivers folder on the Drivers page."), f.Text);
                    try { Process.Start("explorer.exe", "/select,\"" + dest + "\""); } catch { }
                }
                else MessageBox.Show(f, T("Driver non salvati.", "Drivers not saved."), f.Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            };
            bDrv.Enabled = false; bDrv.Text = T("Salvataggio...", "Saving...");
            try { p.Start(); }
            catch (System.ComponentModel.Win32Exception ex)
            {
                bDrv.Enabled = true; bDrv.Text = T("Salva i driver...", "Save drivers..."); p.Dispose();
                if (ex.NativeErrorCode != 1223) MessageBox.Show(f, ex.Message, f.Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);   // 1223 = UAC annullato
            }
        };
        f.Controls.Add(bId); f.Controls.Add(bFolder); f.Controls.Add(bSave); f.Controls.Add(bDrv); f.Controls.Add(bClose);
        f.CancelButton = bClose;
        f.Load += (s, e) =>
        {
            bFolder.Left = bId.Right + 8; bSave.Left = bFolder.Right + 8; bDrv.Left = bSave.Right + 8;
            f.ClientSize = new Size(Math.Max(Math.Max(grid.Right, cap.Right), bDrv.Right + 8 + bClose.Width) + 20, bId.Bottom + 16);
            bClose.Location = new Point(f.ClientSize.Width - bClose.Width - 20, y);
        };
        Application.Run(f);
    }
}
