// Lanceur Oliv_Maintenance.exe : compilé par build.ps1 (Windows PowerShell 5.1, compilateur C# du .NET Framework 4.x).
// Manifeste requireAdministrator (élévation UAC au lancement). Le script assemblé et la DLL native sont embarqués tels quels
// (ressources app.ps1 et olivm_natif.dll, non compressées : un antivirus peut les lire dans l'exe), écrits dans C:\ProgramData\Oliv_Maintenance\App après mise en conformité des droits de C:\ProgramData\Oliv_Maintenance (même règle que
// Protect-AppDir dans src\00-entree.ps1), puis exécuté par Windows PowerShell 5.1 64 bits en STA, sans console,
// exactement comme Oliv_Maintenance.cmd. Syntaxe C# 5 uniquement (compilateur du .NET Framework).
// __VERSION__ et __VERSION4__ sont remplacés par build.ps1.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;

[assembly: AssemblyTitle("Oliv_Maintenance")]
[assembly: AssemblyDescription("Oliv_Maintenance - maintenance des postes Windows")]
[assembly: AssemblyCompany("Oliv")]
[assembly: AssemblyProduct("Oliv_Maintenance")]
[assembly: AssemblyCopyright("Oliv")]
[assembly: AssemblyVersion("__VERSION4__")]
[assembly: AssemblyFileVersion("__VERSION4__")]
[assembly: AssemblyInformationalVersion("__VERSION__")]

namespace _OlivM
{
    static class Lanceur
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int MessageBoxW(IntPtr hWnd, string text, string caption, uint type);

        static readonly SecurityIdentifier Admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
        static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
        // écriture : données, ajout, attributs étendus, suppression d'enfants, attributs, suppression, droits, propriétaire, GENERIC_ALL, GENERIC_WRITE
        const long WriteMask = 0x500D0156;

        [STAThread]
        static int Main()
        {
            try
            {
                // empreinte de l'exe lancé, calculée dès le démarrage : l'application ne recopie l'exe dans ProgramData (exe
                // stable, lancé en administrateur par les raccourcis et l'ouverture de session) que si sa copie a cette empreinte
                string self = Assembly.GetExecutingAssembly().Location;
                string selfSha = Sha256(self);
                string data = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
                string root = Path.Combine(data, "Oliv_Maintenance");
                string app = Path.Combine(root, "App");
                if (!Protect(root))
                    return Fail("Les droits du dossier " + root + " n'ont pas pu être sécurisés : lancement annulé.\n\nVérifier le propriétaire et les droits du dossier (icacls \"" + root + "\").");

                string previous = RestorePrevious(root, self);
                if (previous != null) { Process.Start(new ProcessStartInfo(previous) { UseShellExecute = false }); return 0; }

                Directory.CreateDirectory(app);
                string ps1 = Path.Combine(app, "Oliv_Maintenance.ps1");
                // script écrit dans un fichier temporaire propre à ce lancement puis substitué d'un coup (File.Replace) : un
                // 2e lancement rapproché (double-clic répété, relance) ne supprime plus le script qu'une instance est en train de lire
                string tmp = Path.Combine(app, "Oliv_Maintenance." + Process.GetCurrentProcess().Id + ".tmp");
                byte[] script = Resource("app.ps1");
                // empreinte du script embarqué : recontrôlée par PowerShell sur les octets lus, juste avant de les exécuter
                // (revue 1.20.16, I-02 : un script remplacé entre l'écriture et la lecture, par un handle ouvert avant la
                // mise en conformité des droits, n'est jamais exécuté en administrateur)
                string scriptSha = Sha256(script);
                // script déjà en place et identique (même version) : pas de réécriture de 3 à 4 Mo ni de nouvelle analyse
                // antivirus à chaque lancement ; l'empreinte reste recontrôlée par PowerShell avant l'exécution
                Put(ps1, tmp, script, scriptSha);
                // DLL native, chargée par le script après contrôle de son empreinte (src\01-natif.ps1). Nom tiré de l'empreinte :
                // celle d'une autre version encore ouverte (fichier tenu par Windows) n'a pas à être remplacée
                byte[] native = Resource("olivm_natif.dll"); string nativeSha = Sha256(native);
                string dll = Path.Combine(app, "olivm_natif_" + nativeSha.Substring(0, 12) + ".dll");
                Put(dll, tmp, native, nativeSha);
                // restes (anciens fichiers, sous-dossiers) : supprimés s'ils ne sont pas en cours d'utilisation
                // fichier temporaire d'un autre lancement encore en cours (Oliv_Maintenance.<PID>.tmp, processus vivant) gardé :
                // supprimé avant son File.Replace, il faisait échouer cet autre lancement (« Lancement impossible »)
                foreach (string f in Directory.GetFiles(app)) { if (!string.Equals(f, ps1, StringComparison.OrdinalIgnoreCase) && !string.Equals(f, dll, StringComparison.OrdinalIgnoreCase) && !IsLiveTmp(f)) { try { File.Delete(f); } catch { } } }
                foreach (string d in Directory.GetDirectories(app)) { try { Directory.Delete(d, true); } catch { } }

                string sys32 = Environment.GetFolderPath(Environment.SpecialFolder.System);
                ProcessStartInfo psi = new ProcessStartInfo(Path.Combine(sys32, @"WindowsPowerShell\v1.0\powershell.exe"));
                psi.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command \"$global:_OlivMScriptPath=$env:_OLIVM_SELF; $b=[IO.File]::ReadAllBytes($env:_OLIVM_SELF); if (([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-','') -ne $env:_OLIVM_SCRIPT_SHA256) { exit 3 }; . ([scriptblock]::Create([Text.Encoding]::UTF8.GetString($b).TrimStart([char]0xFEFF)))\"";
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WorkingDirectory = app;
                // Environnement du PowerShell élevé : modules de Windows seulement, sans profileur .NET. Sans cela, un module
                // déposé sans élévation dans Documents\WindowsPowerShell\Modules (en tête de PSModulePath en 5.1) remplaçait
                // Microsoft.PowerShell.Utility et son code tournait en administrateur avant toute vérification, sans invite
                // à l'ouverture de session (tâche planifiée). Commande sans cmdlet (scriptblock, pas Invoke-Expression).
                psi.EnvironmentVariables["PSModulePath"] = Path.Combine(sys32, @"WindowsPowerShell\v1.0\Modules") + ";" + Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"WindowsPowerShell\Modules");
                List<string> drop = new List<string>();
                foreach (string k in psi.EnvironmentVariables.Keys) { if (k.StartsWith("COR_", StringComparison.OrdinalIgnoreCase) || k.StartsWith("COMPlus_", StringComparison.OrdinalIgnoreCase) || k.StartsWith("DOTNET_", StringComparison.OrdinalIgnoreCase) || (k.StartsWith("_OLIVM_", StringComparison.OrdinalIgnoreCase) && !k.Equals("_OLIVM_PERF", StringComparison.OrdinalIgnoreCase))) drop.Add(k); }
                foreach (string k in drop) psi.EnvironmentVariables.Remove(k);
                // dossiers de Windows : valeurs de Windows, pas celles de HKCU\Environment (modifiable sans élévation)
                string win = Path.GetDirectoryName(sys32);
                psi.EnvironmentVariables["windir"] = win; psi.EnvironmentVariables["SystemRoot"] = win; psi.EnvironmentVariables["ComSpec"] = Path.Combine(sys32, "cmd.exe");
                psi.EnvironmentVariables["ProgramData"] = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData); psi.EnvironmentVariables["ProgramFiles"] = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
                psi.EnvironmentVariables["_OLIVM_SELF"] = ps1;
                psi.EnvironmentVariables["_OLIVM_HIDDEN"] = "1";
                psi.EnvironmentVariables["_OLIVM_EXE"] = self;
                psi.EnvironmentVariables["_OLIVM_EXE_SHA256"] = selfSha;
                psi.EnvironmentVariables["_OLIVM_SCRIPT_SHA256"] = scriptSha;
                Process.Start(psi);
                return 0;
            }
            catch (Exception ex)
            {
                return Fail("Lancement impossible : " + ex.Message);
            }
        }

        // Version mise en place par une mise à jour et jamais vue ouverte (essai.txt : « version|heure UTC en ticks », écrit par
        // le script de remplacement, effacé par l'application une fois ouverte) : ce script surveille l'ouverture, mais un
        // redémarrage du PC l'arrête. Lancement suivant, plus de 20 min après : version précédente remise en place et lancée.
        // Fichiers du dossier protégé seulement (droits contrôlés juste avant). Renvoie l'exe à lancer, null sinon.
        static string RestorePrevious(string root, string self)
        {
            string dir = Path.Combine(root, "MiseAJour"), mark = Path.Combine(dir, "essai.txt"), prev = Path.Combine(dir, "precedent.exe");
            string stable = Path.Combine(root, "Oliv_Maintenance.exe");
            try
            {
                if (!File.Exists(mark)) return null;
                string[] f = File.ReadAllText(mark).Trim().Split('|'); long ticks;
                if (f.Length != 2 || f[0] != "__VERSION__" || !long.TryParse(f[1], out ticks)) return null;
                double min = (DateTime.UtcNow.Ticks - ticks) / (double)TimeSpan.TicksPerMinute;
                if (min >= 0 && min < 20) return null;
                File.Delete(mark);
                if (File.Exists(Path.Combine(dir, "ouverte.txt")) || !File.Exists(prev)) return null;
                // exe en cours d'exécution : renommé (permis par Windows), jamais écrasé
                string old = stable + ".retire", tmp = stable + ".maj";
                if (File.Exists(old)) File.Delete(old);
                File.Copy(prev, tmp, true);
                if (File.Exists(stable)) File.Move(stable, old);
                try { File.Move(tmp, stable); } catch { if (File.Exists(old)) File.Move(old, stable); throw; }
                File.WriteAllText(Path.Combine(dir, "resultat.txt"), "__VERSION__|plantage");
                return stable;
            }
            catch { return null; }
        }

        static byte[] Resource(string name)
        {
            using (Stream res = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
            using (MemoryStream ms = new MemoryStream()) { res.CopyTo(ms); return ms.ToArray(); }
        }

        // fichier mis en place d'un coup (temporaire puis substitution), sauf s'il est déjà là, identique
        static void Put(string file, string tmp, byte[] data, string sha)
        {
            if (File.Exists(file) && string.Equals(Sha256(file), sha, StringComparison.OrdinalIgnoreCase)) return;
            File.WriteAllBytes(tmp, data);
            for (int k = 0; ; k++)
            {
                try
                {
                    if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file);
                    return;
                }
                catch (IOException) { if (k >= 40) throw; }
                catch (UnauthorizedAccessException) { if (k >= 40) throw; }
                System.Threading.Thread.Sleep(100);
                // autre lancement de la même version, plus rapide : fichier déjà en place
                if (File.Exists(file) && string.Equals(Sha256(file), sha, StringComparison.OrdinalIgnoreCase)) { try { File.Delete(tmp); } catch { } return; }
            }
        }

        static int Fail(string text)
        {
            MessageBoxW(IntPtr.Zero, text, "Oliv_Maintenance __VERSION__", 0x10);
            return 1;
        }

        // même règle que Test-AclSafe (src\00-entree.ps1)
        static bool IsSafe(string path)
        {
            try
            {
                DirectorySecurity acl = Directory.GetAccessControl(path);
                if (!acl.AreAccessRulesProtected) return false;
                SecurityIdentifier owner = (SecurityIdentifier)acl.GetOwner(typeof(SecurityIdentifier));
                if (owner != Admins && owner != SystemSid) return false;
                foreach (FileSystemAccessRule r in acl.GetAccessRules(true, true, typeof(SecurityIdentifier)))
                {
                    if (r.AccessControlType != AccessControlType.Allow) continue;
                    SecurityIdentifier sid = (SecurityIdentifier)r.IdentityReference;
                    if (sid == Admins || sid == SystemSid) continue;
                    if (((long)(int)r.FileSystemRights & WriteMask) != 0) return false;
                }
                return true;
            }
            catch { return false; }
        }

        // fichier temporaire « Oliv_Maintenance.<PID>.tmp » d'un processus encore en cours
        static bool IsLiveTmp(string file)
        {
            string n = Path.GetFileName(file);
            if (!n.StartsWith("Oliv_Maintenance.", StringComparison.OrdinalIgnoreCase) || !n.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase)) return false;
            // « Oliv_Maintenance.tmp » (point partagé) : longueur négative pour Substring, lancement impossible avant
            if (n.Length <= 21) return false;
            int pid;
            if (!int.TryParse(n.Substring(17, n.Length - 21), out pid) || pid == Process.GetCurrentProcess().Id) return false;
            try { using (Process p = Process.GetProcessById(pid)) { return !p.HasExited; } } catch { return false; }
        }

        // lien (jonction, lien symbolique) : attributs du lien lui-même (GetAttributes ne suit pas la cible)
        static bool IsLink(string path)
        {
            try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
            catch (FileNotFoundException) { return false; }
            catch (DirectoryNotFoundException) { return false; }
        }

        // lien supprimé sans toucher à sa cible (RemoveDirectory sur une jonction : seul le lien disparaît)
        static void DeleteLink(string path)
        {
            if ((File.GetAttributes(path) & FileAttributes.Directory) != 0) Directory.Delete(path, false); else File.Delete(path);
        }

        // liens du premier niveau du dossier supprimés sans suivre leur cible
        static void RemoveLinks(string dir)
        {
            foreach (string e in Directory.GetFileSystemEntries(dir))
            {
                if ((File.GetAttributes(e) & FileAttributes.ReparsePoint) != 0) DeleteLink(e);
            }
        }

        static string Sha256(byte[] data)
        {
            using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create()) { return BitConverter.ToString(h.ComputeHash(data)).Replace("-", ""); }
        }

        // empreinte SHA-256 (hexadécimal majuscule, comme Get-FileHash) ; vide si le fichier est illisible
        static string Sha256(string path)
        {
            try
            {
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create())
                {
                    return BitConverter.ToString(h.ComputeHash(fs)).Replace("-", "");
                }
            }
            catch { return ""; }
        }

        // Jonction ou lien posé à la place du dossier par un utilisateur standard (création libre dans ProgramData) : suivi,
        // il faisait appliquer takeown / icacls à sa cible (C:\Windows...) puis écrire le script dans un dossier contrôlé par
        // cet utilisateur. Lien supprimé et vrai dossier recréé ; droits conformes : premier niveau contrôlé (liens antérieurs
        // à la mise en conformité) ; droits non conformes : AppDir.Fix (native\Droits.cs, compilé avec ce lanceur, même code
        // que l'application) : propriétaire et droits posés par handle, dossier par dossier, AVANT d'en énumérer le contenu.
        // Avant : énumération de la racine avant takeown (dossier qui refusait tout aux Administrateurs = lancement impossible
        // à chaque fois) et takeown /R / icacls /T sur une arborescence où l'utilisateur pouvait recréer des liens.
        // Contenu (paramètres, historique) conservé : seuls les liens et fichiers à plusieurs noms sont retirés.
        static bool Protect(string root)
        {
            if (IsLink(root)) DeleteLink(root);
            Directory.CreateDirectory(root);
            // racine conforme : contrôle profond de toute l'arborescence (revue 1.20.16, I-02, même code que l'application)
            if (IsSafe(root) && DeepOk(root)) return true;
            try { AppDir.Fix(root); } catch { return false; }
            string cache = Path.Combine(root, @"Maintenance\_etat\cache");
            if (Directory.Exists(cache)) { try { Directory.Delete(cache, true); } catch { } }
            return IsSafe(root) && !IsLink(root) && DeepOk(root);
        }
        static bool DeepOk(string root)
        {
            try { return AppDir.Check(root, 200000) == null; } catch { return false; }
        }
    }
}
