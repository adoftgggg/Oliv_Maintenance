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
    public static string Long(string p) {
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
    static string CheckRoot(string root) {
        string r = Norm(root);
        if (r.Length < 4) throw new ArgumentException("racine refusée : " + root);
        using (SafeFileHandle h = Open(r, READ_ATTR | SYNC)) {
            if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e == 2 || e == 3) return null; throw new Win32Exception(e); }
            BHFI i; string f = Final(h);
            if (!GetFileInformationByHandle(h, out i) || (i.Attr & A_LINK) != 0 || (i.Attr & A_DIR) == 0 || f == null || !f.Equals(r, StringComparison.OrdinalIgnoreCase))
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

    // Supprime Path (KeepTop : seulement son contenu) sans jamais sortir de Root (Path lui-même ou un dossier parent).
    // Renvoie { supprimés, restants (ouverts par un programme, accès refusé), refusés (chemin réel hors de Root) }.
    // Racine absente : rien. Racine atteinte par un lien : IOException, rien n'est supprimé.
    public static int[] Remove(string path, string root, bool keepTop) {
        int[] c = new int[3];
        string r = CheckRoot(root); if (r == null) return c;
        string p = Norm(path);
        if (!Under(p, r)) throw new ArgumentException(p + " hors de " + r);
        Del(p, r, keepTop, c, 0);
        return c;
    }
    static void Del(string p, string r, bool keepTop, int[] c, int depth) {
        SafeFileHandle h = Open(p, keepTop ? (READ_ATTR | SYNC) : (DELETE | READ_ATTR | WRITE_ATTR | SYNC));
        if (h.IsInvalid && !keepTop && Marshal.GetLastWin32Error() == 5) { h.Dispose(); h = Open(p, DELETE | READ_ATTR | SYNC); }
        using (h) {
            if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e != 2 && e != 3) c[1]++; return; }
            string f = Final(h);
            if (f == null || !Under(f, r)) { c[2]++; return; }
            BHFI i; if (!GetFileInformationByHandle(h, out i)) { c[1]++; return; }
            if ((i.Attr & A_DIR) != 0 && (i.Attr & A_LINK) == 0) {
                if (depth > 200) { c[1]++; return; }
                // contenu énuméré dans le chemin réel vérifié ; chaque élément est de nouveau contrôlé à son ouverture
                foreach (WFD d in List(f)) Del(f + "\\" + d.Name, r, false, c, depth + 1);
            }
            if (keepTop) return;
            if (Dispose(h, i.Attr)) c[0]++; else c[1]++;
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
        if (!GetFileInformationByHandle(h, out i) || (i.Attr & A_LINK) != 0) { h.Dispose(); throw new IOException(name + " : jonction ou lien, copie refusée"); }
        return h;
    }
    // handle du dossier Dst (sous Root), dossiers manquants créés un à un depuis la racine vérifiée
    static SafeFileHandle WalkDir(string dst, string root) {
        string r = CheckRoot(root); if (r == null) throw new IOException(root + " introuvable");
        string d = Norm(dst);
        if (!Under(d, r)) throw new ArgumentException(d + " hors de " + r);
        SafeFileHandle cur = Open(r, DIR_ACCESS);
        if (cur.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        try {
            BHFI i; string f = Final(cur);
            if (!GetFileInformationByHandle(cur, out i) || (i.Attr & A_LINK) != 0 || f == null || !f.Equals(r, StringComparison.OrdinalIgnoreCase)) throw new IOException(r + " passe par une jonction ou un lien : copie refusée");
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
        int[] c = Remove(d, root, false);
        if (c[1] > 0 || c[2] > 0) throw new IOException(d + " existe déjà et ne peut pas être remplacé (fichier ouvert ou lien)");
        using (SafeFileHandle h = WalkDir(dir, root)) CopyOne(Norm(src), h, name);
    }
    // Écriture d'un fichier Dst (sous Root) avec le contenu Data : dossiers manquants créés par handle depuis la racine
    // vérifiée, fichier existant supprimé par handle d'abord, puis fichier créé neuf (script écrit en administrateur dans le
    // Temp de l'utilisateur, avant : par nom, à travers une jonction posée entre la création du dossier et l'écriture).
    public static void WriteFile(string dst, string root, byte[] data) {
        string d = Norm(dst), dir = Path.GetDirectoryName(d), name = Path.GetFileName(d);
        int[] c = Remove(d, root, false);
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
