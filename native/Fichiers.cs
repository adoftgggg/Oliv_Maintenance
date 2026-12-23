// Code natif de Oliv_Maintenance : compilé par build.ps1 dans une seule DLL embarquée dans le script (chargée en mémoire
// au démarrage, aucune compilation sur le poste, aucun fichier DLL écrit). Syntaxe C# 5 (compilateur du .NET Framework).
// SafeFs : suppressions et copies faites en administrateur dans un dossier modifiable par un utilisateur standard (profils,
// Temp, Téléchargements). Avant, le contrôle des liens (attributs lus par nom) et l'opération (suppression, copie par nom)
// étaient deux étapes séparées : un dossier parent remplacé entre les deux par une jonction (vers \RPC Control et un lien
// du gestionnaire d'objets, par exemple) faisait supprimer ou écrire un fichier système en administrateur.
//  - Suppression : chaque élément est ouvert par handle sans suivre de point d'analyse (FILE_FLAG_OPEN_REPARSE_POINT), son
//    chemin réel (GetFinalPathNameByHandle, jonctions des dossiers parents résolues) doit être sous la racine attendue, puis
//    il est supprimé par ce même handle (SetFileInformationByHandle, FileDispositionInfo). Lien : le lien seul est supprimé.
//  - Copie : chaque dossier de destination est ouvert ou créé relativement au handle déjà vérifié de son parent (NtCreateFile,
//    RootDirectory, un seul composant de nom), chaque fichier y est créé neuf (FILE_CREATE : ni écrasement, ni lien suivi).
//  - Racine : vrai dossier dont le chemin réel est celui demandé (aucune jonction dans les dossiers parents), sinon refus.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace _OlivM {
public static class SafeFs {
    const uint DELETE = 0x10000, READ_ATTR = 0x80, WRITE_ATTR = 0x100, SYNC = 0x100000, GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
    const uint DIR_ACCESS = 0x1 | 0x2 | 0x4 | 0x20 | READ_ATTR | SYNC;   // lister, ajouter fichier et dossier, traverser
    const uint OPEN_REPARSE = 0x00200000, BACKUP = 0x02000000;
    const uint A_RO = 1, A_DIR = 0x10, A_LINK = 0x400;
    [StructLayout(LayoutKind.Sequential)] struct BHFI { public uint Attr, C1, C2, A1, A2, W1, W2, Vol, SizeHi, SizeLo, Links, IdxHi, IdxLo; }
    [StructLayout(LayoutKind.Sequential)] struct FBI { public long C, A, W, Ch; public uint Attr, Pad; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct WFD {
        public uint Attr, C1, C2, A1, A2, W1, W2, SizeHi, SizeLo, R0, R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt;
    }
    [StructLayout(LayoutKind.Sequential)] struct USTR { public ushort Length, MaximumLength; public IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)] struct OATTR { public int Length; public IntPtr Root, Name; public uint Attributes; public IntPtr Sd, Qos; }
    [StructLayout(LayoutKind.Sequential)] struct IOSB { public IntPtr Status, Information; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern SafeFileHandle CreateFileW(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetFileInformationByHandle(SafeFileHandle h, out BHFI i);
    [StructLayout(LayoutKind.Sequential)] struct FATI { public uint Attr, Tag; }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int cls, out FATI info, uint size);
    // vrai lien (jonction, lien symbolique, point de montage : balise « name surrogate ») ; point d'analyse d'un autre type
    // (dossier ou fichier OneDrive, déduplication) traité comme un élément ordinaire : avant, un Bureau dans OneDrive était
    // refusé comme « jonction » (raccourci impossible). Balise illisible : considéré comme un lien.
    static bool IsLink(SafeFileHandle h, uint attr) {
        if ((attr & A_LINK) == 0) return false;
        FATI f; if (!GetFileInformationByHandleEx(h, 9, out f, 8)) return true;
        return (f.Tag & 0x20000000) != 0;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern uint GetFinalPathNameByHandleW(SafeFileHandle h, StringBuilder b, uint n, uint f);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetFileInformationByHandle(SafeFileHandle h, int cls, byte[] info, uint size);
    [DllImport("kernel32.dll", SetLastError = true, EntryPoint = "SetFileInformationByHandle")] static extern bool SetBasicInfo(SafeFileHandle h, int cls, ref FBI info, uint size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern uint GetLongPathNameW(string s, StringBuilder b, uint n);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileW(string p, out WFD d);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool FindNextFileW(IntPtr h, out WFD d);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtCreateFile(out IntPtr h, uint access, ref OATTR oa, out IOSB io, IntPtr alloc, uint attr, uint share, uint disp, uint options, IntPtr ea, uint eaLen);
    [DllImport("ntdll.dll")] static extern int RtlNtStatusToDosError(int status);

    // chemin pour les API Win32 : préfixe \\?\ (chemins longs, aucune réinterprétation du nom)
    static string Long(string p) {
        if (p.StartsWith(@"\\?\")) return p;
        if (p.StartsWith(@"\\")) return @"\\?\UNC\" + p.Substring(2);
        return @"\\?\" + p;
    }
    static string Plain(string p) {
        if (p.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase)) return @"\\" + p.Substring(8);
        if (p.StartsWith(@"\\?\")) return p.Substring(4);
        return p;
    }
    // chemin complet en noms longs (jamais de nom court 8.3 : le chemin réel n'en contient pas), sans séparateur final.
    // Chemin pas encore créé (fichier ou dossiers à créer) : noms longs de la partie existante, reste ajouté tel quel
    // (avant : chemin gardé avec ses noms courts, refusé ensuite comme hors de la racine)
    public static string Norm(string p) {
        string f = Path.GetFullPath(p), cur = f, tail = "";
        while (true) {
            StringBuilder b = new StringBuilder(1024);
            uint n = GetLongPathNameW(cur, b, (uint)b.Capacity);
            if (n > 0 && n < b.Capacity) { f = b.ToString().TrimEnd('\\') + tail; break; }
            string c = cur.TrimEnd('\\'), parent = Path.GetDirectoryName(c);
            if (string.IsNullOrEmpty(parent)) break;
            tail = "\\" + Path.GetFileName(c) + tail; cur = parent;
        }
        return f.TrimEnd('\\');
    }
    // Child est Root ou se trouve dessous (comparaison de chemins, sans distinction de casse)
    public static bool Under(string child, string root) {
        if (string.IsNullOrEmpty(child) || string.IsNullOrEmpty(root)) return false;
        string r = root.TrimEnd('\\');
        return child.Equals(r, StringComparison.OrdinalIgnoreCase) || child.StartsWith(r + "\\", StringComparison.OrdinalIgnoreCase);
    }
    static SafeFileHandle Open(string path, uint access) { return CreateFileW(Long(path), access, 7, IntPtr.Zero, 3, OPEN_REPARSE | BACKUP, IntPtr.Zero); }
    static string Final(SafeFileHandle h) {
        StringBuilder b = new StringBuilder(1024);
        uint n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0);
        if (n >= b.Capacity) { b = new StringBuilder((int)n + 1); n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0); }
        if (n == 0 || n >= b.Capacity) return null;
        return Plain(b.ToString());
    }
    // chemin réel d'un élément (lien non suivi, dossiers parents résolus) ; null si absent ou illisible
    public static string Real(string path) {
        using (SafeFileHandle h = Open(path, READ_ATTR | SYNC)) { return h.IsInvalid ? null : Final(h); }
    }
    // racine vérifiée par handle : vrai dossier, chemin réel identique au chemin demandé ; null si absente
    static string CheckRoot(string root) { return CheckRoot(root, false); }
    // Drive : racine de lecteur permise (« E: », clé USB), pour écrire ou retirer un seul fichier, jamais pour vider
    static string CheckRoot(string root, bool drive) {
        string r = Norm(root);
        if (r.Length == 2 && r[1] == ':' && drive) {
            using (SafeFileHandle h = Open(r + "\\", READ_ATTR | SYNC)) {
                if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e == 2 || e == 3) return null; throw new Win32Exception(e); }
                string f = Final(h);
                if (f == null || !f.TrimEnd('\\').Equals(r, StringComparison.OrdinalIgnoreCase)) throw new IOException(r + " est un lecteur de substitution : opération refusée");
            }
            return r;
        }
        if (r.Length < 4) throw new ArgumentException("racine refusée : " + root);
        using (SafeFileHandle h = Open(r, READ_ATTR | SYNC)) {
            if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e == 2 || e == 3) return null; throw new Win32Exception(e); }
            BHFI i; string f = Final(h);
            if (!GetFileInformationByHandle(h, out i) || IsLink(h, i.Attr) || (i.Attr & A_DIR) == 0 || f == null || !f.Equals(r, StringComparison.OrdinalIgnoreCase))
                throw new IOException(r + " passe par une jonction ou un lien : opération refusée");
        }
        return r;
    }
    static List<WFD> List(string dir) {
        List<WFD> l = new List<WFD>(); WFD d;
        IntPtr f = FindFirstFileW(Long(dir) + "\\*", out d);
        if (f == new IntPtr(-1)) return l;
        try { do { if (d.Name != "." && d.Name != "..") l.Add(d); } while (FindNextFileW(f, out d)); } finally { FindClose(f); }
        return l;
    }
    // suppression par le handle : POSIX et lecture seule ignorée (Windows 10 1809 et plus), sinon attribut lecture seule
    // retiré puis suppression classique
    static bool Dispose(SafeFileHandle h, uint attr) {
        if (SetFileInformationByHandle(h, 21, BitConverter.GetBytes(0x13), 4)) return true;
        if ((attr & A_RO) != 0) {
            FBI b = new FBI(); b.Attr = attr & ~(A_RO | A_LINK); if (b.Attr == 0) b.Attr = 0x80;
            SetBasicInfo(h, 0, ref b, (uint)Marshal.SizeOf(typeof(FBI)));
        }
        return SetFileInformationByHandle(h, 4, new byte[] { 1 }, 1);
    }

    // Emplacements jamais supprimés ni vidés, quel que soit l'appelant (limite de sécurité commune, revue 1.20.16 partie B) :
    // chemin vide ou relatif, racine de lecteur ou de partage, Windows (tout lecteur) et System32 / SysWOW64, Program Files,
    // ProgramData et le dossier de l'application, dossier des profils, chaque racine de profil (ProfileList et dossier des
    // profils), AppData et ses 3 dossiers, dossiers connus d'un profil (Bureau, Documents, Téléchargements, Images, Vidéos,
    // Musique, Favoris, OneDrive...). Renvoie le motif du refus, null si l'emplacement peut être supprimé ou vidé. Ne
    // protège que l'emplacement lui-même : un élément qu'il contient reste supprimable (Temp, caches...).
    static readonly string[] KnownDirs = { "Desktop", "Documents", "Downloads", "Pictures", "Videos", "Music", "Favorites", "Contacts", "Links", "Saved Games", "Searches", "AppData" };
    public static string Protected(string path) {
        if (string.IsNullOrEmpty(path) || path.Trim().Length == 0) return "chemin vide";
        string p;
        // « \Temp » (variable d'environnement vide devant le chemin, revue 1.20.16 X-15) : relatif au lecteur courant, refusé ;
        // seuls « X:\... » et « \\serveur\partage\... » sont acceptés
        bool drive = path.Length >= 3 && char.IsLetter(path[0]) && path[1] == ':' && path[2] == '\\';
        bool unc = path.StartsWith(@"\\") && !path.StartsWith(@"\\?\") && !path.StartsWith(@"\\.\");
        try { if (!drive && !unc) return "chemin relatif ou de périphérique : " + path; p = Norm(path); }
        catch (Exception e) { return "chemin illisible : " + e.Message; }
        if (p.StartsWith(@"\\")) { if (p.TrimStart('\\').Split('\\').Length <= 2) return "racine de partage : " + p; }
        else if (p.Length <= 3) return "racine de lecteur : " + p;
        List<string> deny = new List<string>();
        foreach (string v in new string[] { "windir", "SystemRoot", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432", "ProgramData", "PUBLIC" }) {
            string x = Environment.GetEnvironmentVariable(v); if (!string.IsNullOrEmpty(x)) deny.Add(x);
        }
        foreach (Environment.SpecialFolder f in new Environment.SpecialFolder[] { Environment.SpecialFolder.Windows, Environment.SpecialFolder.System, Environment.SpecialFolder.SystemX86, Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.CommonApplicationData }) {
            try { string x = Environment.GetFolderPath(f); if (!string.IsNullOrEmpty(x)) deny.Add(x); } catch { }
        }
        try { deny.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Oliv_Maintenance")); } catch { }
        List<string> profiles = new List<string>(), profDirs = new List<string>();
        try {
            using (Microsoft.Win32.RegistryKey k = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList")) {
                if (k != null) {
                    object pd = k.GetValue("ProfilesDirectory"); if (pd != null) profDirs.Add(Environment.ExpandEnvironmentVariables(pd.ToString()));
                    foreach (string sid in k.GetSubKeyNames()) {
                        using (Microsoft.Win32.RegistryKey s = k.OpenSubKey(sid)) { object ip = s == null ? null : s.GetValue("ProfileImagePath"); if (ip != null) profiles.Add(Environment.ExpandEnvironmentVariables(ip.ToString())); }
                    }
                }
            }
        } catch { }
        string up = Environment.GetEnvironmentVariable("USERPROFILE"); if (!string.IsNullOrEmpty(up)) { profiles.Add(up); string pp = Path.GetDirectoryName(up.TrimEnd('\\')); if (!string.IsNullOrEmpty(pp)) profDirs.Add(pp); }
        deny.AddRange(profDirs); deny.AddRange(profiles);
        foreach (string d in deny) { string n; try { n = Norm(d); } catch { continue; } if (n.Length > 0 && p.Equals(n, StringComparison.OrdinalIgnoreCase)) return "emplacement protégé : " + p; }
        string parent = Path.GetDirectoryName(p), name = Path.GetFileName(p);
        if (string.IsNullOrEmpty(parent)) return null;
        // Windows et Program Files d'un autre lecteur (ancien système, disque secondaire)
        if (parent.Length <= 3 && (name.Equals("Program Files", StringComparison.OrdinalIgnoreCase) || name.Equals("Program Files (x86)", StringComparison.OrdinalIgnoreCase) || name.Equals("Users", StringComparison.OrdinalIgnoreCase) || name.Equals("ProgramData", StringComparison.OrdinalIgnoreCase)
            || (name.Equals("Windows", StringComparison.OrdinalIgnoreCase) && Directory.Exists(Path.Combine(p, "System32"))))) return "emplacement protégé : " + p;
        // racine de profil (enfant du dossier des profils) et ses dossiers connus
        bool isProfile = false;
        foreach (string d in profDirs) { try { if (parent.Equals(Norm(d), StringComparison.OrdinalIgnoreCase)) isProfile = true; } catch { } }
        if (isProfile) return "racine de profil : " + p;
        bool parentIsProfile = false;
        foreach (string d in profiles) { try { if (parent.Equals(Norm(d), StringComparison.OrdinalIgnoreCase)) parentIsProfile = true; } catch { } }
        foreach (string d in profDirs) { try { if (Path.GetDirectoryName(parent).Equals(Norm(d), StringComparison.OrdinalIgnoreCase)) parentIsProfile = true; } catch { } }
        if (parentIsProfile) {
            foreach (string k in KnownDirs) if (name.Equals(k, StringComparison.OrdinalIgnoreCase)) return "dossier du profil : " + p;
            if (name.StartsWith("OneDrive", StringComparison.OrdinalIgnoreCase)) return "dossier OneDrive : " + p;
        }
        if (name.Equals("Local", StringComparison.OrdinalIgnoreCase) || name.Equals("Roaming", StringComparison.OrdinalIgnoreCase) || name.Equals("LocalLow", StringComparison.OrdinalIgnoreCase)) {
            if (Path.GetFileName(parent).Equals("AppData", StringComparison.OrdinalIgnoreCase)) return "dossier AppData : " + p;
        }
        return null;
    }

    // Remplace Remove-Item -Recurse (revue 1.20.16, X-22 / X-23) : Windows PowerShell 5.1 descend dans les jonctions et
    // supprime le contenu de leur cible. Dossier supprimé par handle sans sortir de son dossier parent ; reste quelque chose
    // (fichier ouvert, accès refusé) : IOException, comme -ErrorAction Stop. Dossier absent : rien.
    public static void RemoveTree(string path) {
        string full = Path.GetFullPath(path).TrimEnd('\\');
        string parent = Path.GetDirectoryName(full);
        if (string.IsNullOrEmpty(parent)) throw new ArgumentException("suppression refusée, racine : " + path);
        Remove(full, parent, false);
        if (Directory.Exists(full) || File.Exists(full)) throw new IOException("suppression incomplète : " + full);
    }
    // Supprime Path (KeepTop : seulement son contenu) sans jamais sortir de Root (Path lui-même ou un dossier parent).
    // Renvoie { supprimés, restants (ouverts par un programme, accès refusé), refusés (chemin réel hors de Root) }.
    // Racine absente : rien. Racine atteinte par un lien : IOException, rien n'est supprimé. Emplacement protégé
    // (Protected) : ArgumentException, rien n'est supprimé.
    public static int[] Remove(string path, string root, bool keepTop) { return Remove(path, root, keepTop, false); }
    // un seul fichier, y compris à la racine d'un lecteur (ancien exe sur une clé USB) ; un dossier est refusé
    public static int[] RemoveFile(string path, string root) {
        if (Directory.Exists(path)) throw new IOException(path + " est un dossier : opération refusée");
        return Remove(path, root, false, true);
    }
    // Drive : fichier rangé à la racine d'un lecteur (clé USB), pour CopyFile et WriteFile seulement ; jamais un dossier
    static int[] Remove(string path, string root, bool keepTop, bool drive) {
        int[] c = new int[3];
        string why = Protected(path); if (why != null) throw new ArgumentException("suppression refusée, " + why);
        string r = CheckRoot(root, drive); if (r == null) return c;
        string p = Norm(path);
        if (!Under(p, r)) throw new ArgumentException(p + " hors de " + r);
        if (r.Length == 2 && Directory.Exists(p)) throw new IOException(p + " est un dossier : opération refusée");
        Del(p, r, keepTop, c, 0);
        return c;
    }
    static void Del(string p, string r, bool keepTop, int[] c, int depth) {
        long[] x = new long[5]; DelEx(p, r, keepTop, x, depth, 0);
        c[0] += (int)x[0]; c[1] += (int)x[1]; c[2] += (int)x[2];
    }
    // Vidage d'un dossier de nettoyage (dossier lui-même gardé), mêmes contrôles que Remove. minAgeHours > 0 : fichiers créés
    // ou modifiés depuis moins de minAgeHours heures gardés (Temp : installation en attente de redémarrage, pièce jointe
    // ouverte, travail en cours d'une autre session ; même règle que le nettoyage de disque de Windows) et leurs dossiers.
    // Renvoie [0] supprimés, [1] restants (ouverts, accès refusé), [2] hors du dossier (lien), [3] récents gardés,
    // [4] octets libérés (tailles lues sur le handle de chaque fichier supprimé : plus de mesure avant et après).
    public static long[] Empty(string path, int minAgeHours) {
        long[] c = new long[5];
        string why = Protected(path); if (why != null) throw new ArgumentException("suppression refusée, " + why);
        string r = CheckRoot(path); if (r == null) return c;
        long cutoff = minAgeHours > 0 ? DateTime.UtcNow.AddHours(-minAgeHours).ToFileTimeUtc() : 0;
        DelEx(r, r, true, c, 0, cutoff);
        return c;
    }
    // renvoie vrai si quelque chose est resté sous cet élément (dossier parent alors gardé sans être compté en échec)
    static bool DelEx(string p, string r, bool keepTop, long[] c, int depth, long cutoff) {
        SafeFileHandle h = Open(p, keepTop ? (READ_ATTR | SYNC) : (DELETE | READ_ATTR | WRITE_ATTR | SYNC));
        if (h.IsInvalid && !keepTop && Marshal.GetLastWin32Error() == 5) { h.Dispose(); h = Open(p, DELETE | READ_ATTR | SYNC); }
        using (h) {
            if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e != 2 && e != 3) { c[1]++; return true; } return false; }
            string f = Final(h);
            if (f == null || !Under(f, r)) { c[2]++; return true; }
            BHFI i; if (!GetFileInformationByHandle(h, out i)) { c[1]++; return true; }
            bool dir = (i.Attr & A_DIR) != 0 && !IsLink(h, i.Attr), kept = false;
            if (dir) {
                if (depth > 200) { c[1]++; return true; }
                // contenu énuméré dans le chemin réel vérifié ; chaque élément est de nouveau contrôlé à son ouverture
                foreach (WFD d in List(f)) { if (DelEx(f + "\\" + d.Name, r, false, c, depth + 1, cutoff)) kept = true; }
            }
            if (keepTop) return kept;
            if (dir && kept) return true;
            if (!dir && cutoff > 0) {
                long cr = ((long)i.C2 << 32) | i.C1, wr = ((long)i.W2 << 32) | i.W1;
                if (Math.Max(cr, wr) >= cutoff) { c[3]++; return true; }
            }
            long size = dir ? 0 : (((long)i.SizeHi << 32) | i.SizeLo);
            if (Dispose(h, i.Attr)) { c[0]++; c[4] += size; return false; }
            c[1]++; return true;
        }
    }

    // ouverture ou création relative au handle d'un dossier déjà vérifié (un seul composant de nom, point d'analyse jamais suivi)
    static SafeFileHandle NtOpen(SafeFileHandle parent, string name, uint access, uint disp, uint options) {
        if (string.IsNullOrEmpty(name) || name == "." || name == ".." || name.IndexOfAny(new char[] { '\\', '/', ':' }) >= 0) throw new IOException("nom refusé : " + name);
        IntPtr buf = Marshal.StringToHGlobalUni(name), us = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(USTR)));
        bool added = false;
        try {
            USTR u = new USTR(); u.Length = (ushort)(name.Length * 2); u.MaximumLength = (ushort)(name.Length * 2 + 2); u.Buffer = buf;
            Marshal.StructureToPtr(u, us, false);
            parent.DangerousAddRef(ref added);
            OATTR oa = new OATTR(); oa.Length = Marshal.SizeOf(typeof(OATTR)); oa.Root = parent.DangerousGetHandle(); oa.Name = us; oa.Attributes = 0x40;
            IntPtr h; IOSB io;
            int st = NtCreateFile(out h, access, ref oa, out io, IntPtr.Zero, 0x80, 7, disp, options | 0x20 | 0x00200000, IntPtr.Zero, 0);
            if (st < 0) throw new IOException(name + " : " + new Win32Exception(RtlNtStatusToDosError(st)).Message);
            return new SafeFileHandle(h, true);
        } finally {
            if (added) parent.DangerousRelease();
            Marshal.FreeHGlobal(us); Marshal.FreeHGlobal(buf);
        }
    }
    static SafeFileHandle SubDir(SafeFileHandle parent, string name) {
        SafeFileHandle h = NtOpen(parent, name, DIR_ACCESS, 3, 0x1);
        BHFI i;
        if (!GetFileInformationByHandle(h, out i) || IsLink(h, i.Attr)) { h.Dispose(); throw new IOException(name + " : jonction ou lien, copie refusée"); }
        return h;
    }
    // handle du dossier Dst (sous Root), dossiers manquants créés un à un depuis la racine vérifiée
    static SafeFileHandle WalkDir(string dst, string root) {
        string r = CheckRoot(root, true); if (r == null) throw new IOException(root + " introuvable");
        string d = Norm(dst);
        if (!Under(d, r)) throw new ArgumentException(d + " hors de " + r);
        SafeFileHandle cur = Open(r.Length == 2 ? r + "\\" : r, DIR_ACCESS);
        if (cur.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        try {
            BHFI i; string f = Final(cur);
            if (!GetFileInformationByHandle(cur, out i) || IsLink(cur, i.Attr) || f == null || !f.TrimEnd('\\').Equals(r, StringComparison.OrdinalIgnoreCase)) throw new IOException(r + " passe par une jonction ou un lien : copie refusée");
            if (d.Length > r.Length) {
                foreach (string part in d.Substring(r.Length + 1).Split('\\')) { SafeFileHandle nx = SubDir(cur, part); cur.Dispose(); cur = nx; }
            }
            return cur;
        } catch { cur.Dispose(); throw; }
    }
    // fichier créé neuf dans le dossier ouvert par handle (FILE_CREATE : ni écrasement, ni lien suivi), rempli par Fill
    static void NewFile(SafeFileHandle dir, string name, Action<FileStream> fill) {
        SafeFileHandle ho = NtOpen(dir, name, GENERIC_WRITE | DELETE | READ_ATTR | SYNC, 2, 0x40);
        FileStream fo = null; bool ok = false;
        try {
            fo = new FileStream(ho, FileAccess.Write);
            fill(fo);
            fo.Flush(); ok = true;
        } finally {
            // écriture interrompue : fichier incomplet supprimé par son handle
            if (!ok) Dispose(ho, 0);
            if (fo != null) fo.Dispose(); else ho.Dispose();
        }
    }
    static void CopyOne(string src, SafeFileHandle dir, string name) {
        using (SafeFileHandle hi = CreateFileW(Long(src), GENERIC_READ, 1, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (hi.IsInvalid) throw new IOException(src + " : " + new Win32Exception(Marshal.GetLastWin32Error()).Message);
            using (FileStream fi = new FileStream(hi, FileAccess.Read)) { NewFile(dir, name, delegate(FileStream fo) { fi.CopyTo(fo); }); }
        }
    }
    static void CopyInto(string src, SafeFileHandle dir, int depth) {
        if (depth > 100) throw new IOException(src + " : arborescence trop profonde");
        foreach (WFD e in List(src)) {
            if ((e.Attr & A_LINK) != 0) continue;
            string s = src + "\\" + e.Name;
            if ((e.Attr & A_DIR) != 0) { using (SafeFileHandle sd = SubDir(dir, e.Name)) CopyInto(s, sd, depth + 1); }
            else CopyOne(s, dir, e.Name);
        }
    }
    // Copie du dossier Src (préparé dans un dossier protégé) vers Dst (sous Root) : Dst doit être absent ou vide de fichiers
    // homonymes (aucun écrasement). Erreur : IOException, fichiers déjà copiés laissés en place.
    public static void CopyTree(string src, string dst, string root) {
        string s = Norm(src);
        using (SafeFileHandle d = WalkDir(dst, root)) CopyInto(s, d, 0);
    }
    // Copie d'un fichier vers Dst (sous Root) : fichier existant supprimé par handle d'abord, puis copie neuve dans le
    // dossier ouvert par handle. Fichier existant impossible à supprimer (ouvert, refusé) : IOException.
    public static void CopyFile(string src, string dst, string root) {
        string d = Norm(dst), dir = Path.GetDirectoryName(d), name = Path.GetFileName(d);
        int[] c = Remove(d, root, false, true);
        if (c[1] > 0 || c[2] > 0) throw new IOException(d + " existe déjà et ne peut pas être remplacé (fichier ouvert ou lien)");
        using (SafeFileHandle h = WalkDir(dir, root)) CopyOne(Norm(src), h, name);
    }
    // Écriture d'un fichier Dst (sous Root) avec le contenu Data : dossiers manquants créés par handle depuis la racine
    // vérifiée, fichier existant supprimé par handle d'abord, puis fichier créé neuf (script écrit en administrateur dans le
    // Temp de l'utilisateur, avant : par nom, à travers une jonction posée entre la création du dossier et l'écriture).
    public static void WriteFile(string dst, string root, byte[] data) {
        string d = Norm(dst), dir = Path.GetDirectoryName(d), name = Path.GetFileName(d);
        int[] c = Remove(d, root, false, true);
        if (c[1] > 0 || c[2] > 0) throw new IOException(d + " existe déjà et ne peut pas être remplacé (fichier ouvert ou lien)");
        using (SafeFileHandle h = WalkDir(dir, root)) NewFile(h, name, delegate(FileStream fo) { fo.Write(data, 0, data.Length); });
    }
}
// Historiques JSON Lines : la lecture laisse écrire les autres (FileShare ReadWrite | Delete ; avant, ReadAllLines refusait
// tout écrivain : une action terminée pendant la lecture perdait sa ligne, ou la lecture échouait) ; l'ajout laisse lire et
// fait 3 essais espacés de 50 ms quand le fichier est ouvert sans partage par un autre programme.
public static class SharedFile {
    public static string[] ReadLines(string path) {
        List<string> l = new List<string>();
        using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        using (StreamReader r = new StreamReader(fs, new UTF8Encoding(false), true)) {
            string s; while ((s = r.ReadLine()) != null) l.Add(s);
        }
        return l.ToArray();
    }
    public static void AppendText(string path, string text) {
        byte[] b = new UTF8Encoding(false).GetBytes(text);
        for (int i = 0; ; i++) {
            try {
                using (FileStream fs = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.Read)) { fs.Write(b, 0, b.Length); }
                return;
            } catch (IOException) {
                if (i >= 2 || !File.Exists(path) && !Directory.Exists(Path.GetDirectoryName(path))) throw;
                System.Threading.Thread.Sleep(50);
            }
        }
    }
}
}
