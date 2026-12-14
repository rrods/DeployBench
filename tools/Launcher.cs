// DeployBench - avvio senza console.
// Avvia powershell.exe con DeployBench.ps1 (nella stessa cartella dell'exe) e passa gli argomenti.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("DeployBench")]
[assembly: AssemblyProduct("DeployBench")]
[assembly: AssemblyDescription("GUI for OSDCloud (OSD PowerShell module)")]
[assembly: AssemblyVersion(StudioLauncher.Version)]
[assembly: AssemblyFileVersion(StudioLauncher.Version)]

static class StudioLauncher
{
    public const string Version = "%VERSION%";

    [STAThread]
    static int Main(string[] args)
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "DeployBench.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("DeployBench.ps1 not found in:\n" + dir, "DeployBench", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        StringBuilder a = new StringBuilder();
        a.Append("-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"").Append(script).Append("\" -HideConsole");
        // L'exe e' gia' elevato (manifest requireAdministrator): non chiedere di nuovo
        a.Append(" -NoElevate");
        foreach (string s in args)
        {
            a.Append(' ');
            if (s.StartsWith("-") && s.IndexOf(' ') < 0) a.Append(s);
            else if (File.Exists(s) || Directory.Exists(s)) a.Append("-Project \"").Append(s.TrimEnd('\\')).Append('"');
            else a.Append('"').Append(s.Replace("\"", "\\\"")).Append('"');
        }
        ProcessStartInfo psi = new ProcessStartInfo(ps, a.ToString());
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        try { Process.Start(psi); }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "DeployBench", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        return 0;
    }
}
