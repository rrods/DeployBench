// IdentificaPC.exe: mostra il codice del modello (ID lotto) usato da DeployBench per i driver,
// il numero di serie e l'UUID. Legge la tabella SMBIOS dal firmware (GetSystemFirmwareTable):
// niente WMI e niente PowerShell, quindi funziona anche in WinPE.
// Stessa logica di Get-StudioHardwareId in payload\Studio\Studio.Common.ps1.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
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

    static bool It = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "it";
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

    [STAThread]
    static void Main(string[] args)
    {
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

        if (args.Length > 0 && (args[0] == "/text" || args[0] == "-text"))
        {
            // modalita' testo, per script: IdentificaPC.exe /text > pc.txt
            Console.Write(text.ToString()); return;
        }

        try { SetProcessDPIAware(); } catch { }   // nitido con lo zoom di Windows (125%, 150%)
        Application.EnableVisualStyles();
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
        var bClose = new Button { Text = T("Chiudi", "Close"), AutoSize = true, DialogResult = DialogResult.Cancel };
        bId.Click += (s, e) => { Clipboard.SetText(id); };
        bFolder.Click += (s, e) => { Clipboard.SetText(folder); };
        bSave.Click += (s, e) =>
        {
            // accanto all'exe (es. sulla chiavetta), con il seriale nel nome
            var name = "PC-" + (serial != "" ? Regex.Replace(serial, "[^A-Za-z0-9_-]", "") : (id != "" ? id : "sconosciuto")) + ".txt";
            var dir = Path.GetDirectoryName(Application.ExecutablePath);
            var path = Path.Combine(dir, name);
            try { File.WriteAllText(path, text.ToString()); }
            catch { path = Path.Combine(Path.GetTempPath(), name); File.WriteAllText(path, text.ToString()); }
            MessageBox.Show(f, T("Salvato in ", "Saved to ") + path, f.Text);
        };
        f.Controls.Add(bId); f.Controls.Add(bFolder); f.Controls.Add(bSave); f.Controls.Add(bClose);
        f.CancelButton = bClose;
        f.Load += (s, e) =>
        {
            bFolder.Left = bId.Right + 8; bSave.Left = bFolder.Right + 8;
            f.ClientSize = new Size(Math.Max(grid.Right, cap.Right) + 20, bId.Bottom + 16);
            bClose.Location = new Point(f.ClientSize.Width - bClose.Width - 20, y);
        };
        Application.Run(f);
    }
}
