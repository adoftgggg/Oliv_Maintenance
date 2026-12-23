// Code natif de Oliv_Maintenance : compilé par build.ps1 dans une seule DLL embarquée dans le script (chargée en mémoire
// au démarrage, aucune compilation sur le poste, aucun fichier DLL écrit). Syntaxe C# 5 (compilateur du .NET Framework).
// Analyse d'espace disque : arbre des dossiers (énumération par handle, liens physiques comptés une fois, parallèle sur SSD), suppression
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
namespace _OlivM {
public class DirNode {
    public string Name; public DirNode Parent; public string Root; public bool IsDir; public bool Denied; public bool Other;
    public long Size; public long Files; public List<DirNode> Children;
    public string Path { get { if (Root != null) return Root; if (Other) return Parent.Path; string p = Parent.Path; return p.EndsWith("\\") ? p + Name : p + "\\" + Name; } }
}
public static class DirScan {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FindData {
        public uint Attr; public uint C1; public uint C2; public uint A1; public uint A2; public uint W1; public uint W2; public uint SizeHigh; public uint SizeLow; public uint R0; public uint R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string p, int level, out FindData d, int op, IntPtr f, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out FindData d);
    [DllImport("kernel32.dll")]
    static extern bool FindClose(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateFileW(string p, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tpl);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandleEx(IntPtr h, int cls, IntPtr buf, uint size);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr h);
    // fichiers déjà comptés (identifiant NTFS) : liens physiques comptés une seule fois. Windows relie la plupart des fichiers de
    // WinSxS à System32, Program Files... : comptés à chaque nom, l'analyse annonçait plus d'octets lus que d'occupés
    // (321 Go lus pour 285 Go occupés) et la progression restait bloquée à 99 %
    static HashSet<long> Seen = new HashSet<long>();
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FileOp { public IntPtr Hwnd; public uint Func; public string From; public string To; public ushort Flags; [MarshalAs(UnmanagedType.Bool)] public bool Aborted; public IntPtr Mappings; public string Title; }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHFileOperation(ref FileOp op);
    // FO_DELETE, FOF_NOCONFIRMATION | FOF_NOERRORUI | FOF_SILENT | FOF_NO_CONNECTED_ELEMENTS (+ FOF_ALLOWUNDO pour la corbeille) ;
    // 0 = succès. FOF_NO_CONNECTED_ELEMENTS : sans lui, supprimer « page.html » emportait aussi le dossier « page_files » voisin
    // (éléments liés de l'Explorateur), jamais montré dans la confirmation. Corbeille : FOF_WANTNUKEWARNING en plus, l'Explorateur
    // demande avant de supprimer définitivement un élément qui ne peut pas aller dans la corbeille (trop volumineux, volume
    // sans corbeille) ; refus = 1223 (opération annulée)
    // Emplacement protégé (limite commune SafeFs.Protected : profils, dossiers connus, Windows...) : refusé ici aussi, quel
    // que soit l'appelant (5 = accès refusé). Le contrôle du chemin réel reste fait par l'appelant juste avant.
    public static int Delete(string path, bool recycle) {
        if (SafeFs.Protected(path) != null) return 5;
        FileOp op = new FileOp(); op.Func = 3; op.From = path + "\0\0";
        op.Flags = (ushort)(0x0010 | 0x0400 | 0x0004 | 0x2000 | (recycle ? 0x0040 | 0x4000 : 0));
        int rc = SHFileOperation(ref op);
        return rc == 0 && op.Aborted ? 1223 : rc;
    }
    public static long Scanned; public static long Bytes; public static long Denied; public static long Cloud;
    // avancement : dossiers de 1er niveau terminés / total (analyse d'un dossier) ; octets lus (analyse d'un lecteur)
    public static int TopTotal; public static int TopDone;
    public static volatile string Current; public static volatile bool Cancel;
    const int KeepFiles = 200;
    static int Degree = 1;
    // degree : nombre de dossiers parcourus en parallèle sur les 2 premiers niveaux (1 = séquentiel, conseillé sur disque dur)
    // Cancel remis à zéro par l'appelant avant le lancement (Start-TreeScan) et non plus ici : une annulation demandée pendant
    // la préparation (lecture du type de disque, 1 à 3 s) était effacée et l'analyse complète tournait quand même
    public static DirNode Scan(string root, int degree) {
        lock (Seen) Seen.Clear();
        Scanned = 0; Bytes = 0; Denied = 0; Cloud = 0; Degree = Math.Max(1, degree); TopTotal = 0; TopDone = 0;
        DirNode n = new DirNode(); n.Root = root; n.Name = root; n.IsDir = true;
        Walk(n, 0);
        return n;
    }
    // chemin long (préfixe \\?\) : partage réseau \\serveur\partage -> \\?\UNC\serveur\partage (avant : \\?\\\serveur...,
    // chemin invalide, racine marquée « accès refusé » et résultat vide) ; chemin déjà préfixé laissé tel quel
    public static string LongPath(string path) {
        if (path.StartsWith(@"\\?\", StringComparison.Ordinal)) return path;
        if (path.StartsWith(@"\\", StringComparison.Ordinal)) return @"\\?\UNC\" + path.Substring(2);
        return @"\\?\" + path;
    }
    // balise de point d'analyse d'un lien (IsReparseTagNameSurrogate)
    public static bool IsLinkTag(uint tag) { return (tag & 0x20000000) != 0; }
    static void Walk(DirNode node, int depth) {
        try { WalkCore(node, depth); } finally { if (depth == 1) Interlocked.Increment(ref TopDone); }
    }
    static void WalkCore(DirNode node, int depth) {
        node.Children = new List<DirNode>();
        if (Cancel) return;
        string basePath = node.Path; if (!basePath.EndsWith("\\")) basePath += "\\";
        Current = basePath;
        List<DirNode> files = new List<DirNode>();
        long fb = 0, fc = 0, cl = 0;
        // énumération par handle (FileIdBothDirectoryInfo) : mêmes informations que FindFirstFileEx plus l'identifiant du
        // fichier, pour ne compter qu'une fois un fichier à plusieurs noms (liens physiques)
        IntPtr hd = CreateFileW(LongPath(basePath), 1, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero);
        if (hd == new IntPtr(-1)) { node.Denied = true; Interlocked.Increment(ref Denied); return; }
        IntPtr buf = Marshal.AllocHGlobal(65536);
        try {
            while (!Cancel && GetFileInformationByHandleEx(hd, 10, buf, 65536)) {
                int off = 0;
                while (true) {
                    IntPtr e = new IntPtr(buf.ToInt64() + off);
                    int next = Marshal.ReadInt32(e, 0);
                    uint attr = (uint)Marshal.ReadInt32(e, 56);
                    int nlen = Marshal.ReadInt32(e, 60);
                    uint tag = (uint)Marshal.ReadInt32(e, 64);
                    string name = Marshal.PtrToStringUni(new IntPtr(e.ToInt64() + 104), nlen / 2);
                    if (name != "." && name != "..") {
                        if ((attr & 0x10) != 0) {
                            // point d'analyse : seuls les liens (jonctions, liens symboliques) sont sautés ; dossiers OneDrive gardés
                            if (!((attr & 0x400) != 0 && IsLinkTag(tag))) {
                                DirNode c = new DirNode(); c.Name = name; c.Parent = node; c.IsDir = true;
                                node.Children.Add(c);
                            }
                        } else {
                            long sz = Marshal.ReadInt64(e, 40);
                            if ((attr & 0x400000) != 0 || (attr & 0x1000) != 0) { cl++; sz = 0; }
                            else {
                                long id = Marshal.ReadInt64(e, 96);
                                bool dup; lock (Seen) dup = !Seen.Add(id);
                                if (dup) sz = 0;
                            }
                            DirNode f = new DirNode(); f.Name = name; f.Parent = node; f.Size = sz; f.Files = 1;
                            files.Add(f); fc++; fb += sz;
                        }
                    }
                    if (next == 0) break;
                    off += next;
                }
            }
        } finally { Marshal.FreeHGlobal(buf); CloseHandle(hd); }
        Interlocked.Add(ref Scanned, fc); Interlocked.Add(ref Bytes, fb); if (cl > 0) Interlocked.Add(ref Cloud, cl);
        DirNode[] subs = node.Children.ToArray();
        if (depth == 0) TopTotal = subs.Length;
        if (Degree > 1 && depth < 2 && subs.Length > 1) {
            ParallelOptions po = new ParallelOptions(); po.MaxDegreeOfParallelism = Degree;
            Parallel.ForEach(subs, po, delegate(DirNode c) { Walk(c, depth + 1); });
        } else {
            foreach (DirNode c in subs) Walk(c, depth + 1);
        }
        foreach (DirNode c in subs) { node.Size += c.Size; node.Files += c.Files; }
        files.Sort(delegate(DirNode x, DirNode y) { return y.Size.CompareTo(x.Size); });
        long rest = 0; int restN = 0;
        for (int i = 0; i < files.Count; i++) {
            node.Size += files[i].Size; node.Files++;
            if (i < KeepFiles) node.Children.Add(files[i]); else { rest += files[i].Size; restN++; }
        }
        if (restN > 0) { DirNode o = new DirNode(); o.Name = restN + (restN > 1 ? " autres fichiers" : " autre fichier"); o.Parent = node; o.Size = rest; o.Files = restN; o.Other = true; node.Children.Add(o); }
        node.Children.Sort(delegate(DirNode x, DirNode y) { return y.Size.CompareTo(x.Size); });
    }
}
// Taille d'un dossier (somme des tailles logiques des fichiers, sous-dossiers compris, jonctions et liens de dossier non
// suivis) et plus gros fichier : mesure du nettoyage, sauvegarde de la configuration, détail d'une application.
// FindFirstFileEx (infos de base, lecture par lots) : 10 à 20 fois plus rapide qu'une boucle PowerShell sur EnumerateFiles,
// sans état partagé avec DirScan (analyseur d'espace disque utilisable en même temps). Dossier illisible : ignoré.
public static class DirSize {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FindData {
        public uint Attr; public uint C1; public uint C2; public uint A1; public uint A2; public uint W1; public uint W2; public uint SizeHigh; public uint SizeLow; public uint R0; public uint R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string p, int level, out FindData d, int op, IntPtr f, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out FindData d);
    [DllImport("kernel32.dll")]
    static extern bool FindClose(IntPtr h);
    // [0] = octets, [1] = plus gros fichier, [2] = nombre de fichiers, [3] = date d'écriture la plus récente (FILETIME, dossiers
    // compris), [4] = nombre de programmes (.exe) ; skipLinkFiles : liens symboliques de fichier non comptés (robocopy /XJ les
    // saute) ; fichiers OneDrive à la demande toujours comptés à leur taille logique
    public static long[] Measure(string path, bool skipLinkFiles) {
        long total = 0, big = 0, n = 0, newest = 0, exe = 0;
        Stack<string> st = new Stack<string>(); st.Push(path.TrimEnd('\\'));
        while (st.Count > 0) {
            string d = st.Pop(); FindData f;
            IntPtr h = FindFirstFileExW(d + "\\*", 1, out f, 0, IntPtr.Zero, 2);
            if (h == new IntPtr(-1)) continue;
            try {
                do {
                    if (f.Name == "." || f.Name == "..") continue;
                    // vrai lien seulement (jonction, lien symbolique : balise « name surrogate ») ; dossiers et fichiers OneDrive
                    // (point d'analyse cloud) comptés, robocopy les copie (avant : sautés, sauvegarde sous-estimée)
                    bool link = (f.Attr & 0x400) != 0 && DirScan.IsLinkTag(f.R0);
                    long wt = ((long)f.W2 << 32) | f.W1; if (wt > newest) newest = wt;
                    if ((f.Attr & 0x10) != 0) { if (!link) st.Push(d + "\\" + f.Name); continue; }
                    if (link && skipLinkFiles) continue;
                    long sz = ((long)f.SizeHigh << 32) | f.SizeLow;
                    total += sz; n++; if (sz > big) big = sz;
                    if (f.Name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) exe++;
                } while (FindNextFileW(h, out f));
            } finally { FindClose(h); }
        }
        return new long[] { total, big, n, newest, exe };
    }
}
// Fichiers en double : inventaire par FindFirstFileEx (avant : boucle PowerShell sur EnumerateFiles, plusieurs minutes sur un
// lecteur entier), empreintes SHA-256 d'une plage ou du fichier entier (avant : MD5, dont les collisions se fabriquent : deux
// fichiers différents pouvaient être présentés comme identiques et l'un mis à la corbeille), identifiant NTFS (deux noms du
// même fichier, liens physiques : rien à libérer, jamais présentés comme doublons). État partagé par la table synchronisée
// de la tâche (Phase, Cancel, Files, Errs).
public class DupFile { public string P; public DateTime T; }
public static class DupFind {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FindData {
        public uint Attr; public uint C1; public uint C2; public uint A1; public uint A2; public uint W1; public uint W2; public uint SizeHigh; public uint SizeLow; public uint R0; public uint R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt;
    }
    [StructLayout(LayoutKind.Sequential)] struct BHFI { public uint Attr, C1, C2, A1, A2, W1, W2, Vol, SizeHi, SizeLo, Links, IdxHi, IdxLo; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string p, int level, out FindData d, int op, IntPtr f, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out FindData d);
    [DllImport("kernel32.dll")]
    static extern bool FindClose(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle h, out BHFI i);
    static bool Stop(System.Collections.IDictionary q) { object c = q["Cancel"]; return c is bool && (bool)c; }
    // tailles présentes au moins deux fois, fichiers de taille >= min ; exclus : liens, fichiers hors ligne ou OneDrive non
    // téléchargés (« rappel à l'accès » : les lire les téléchargerait), dossiers dont le chemin répond à skip (sauf la racine)
    public static Dictionary<long, List<DupFile>> List(System.Collections.IDictionary q, string root, long min, string skip, ICollection<string> ext) {
        System.Text.RegularExpressions.Regex rx = string.IsNullOrEmpty(skip) ? null : new System.Text.RegularExpressions.Regex(skip, System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        Dictionary<long, List<DupFile>> by = new Dictionary<long, List<DupFile>>();
        System.Collections.IDictionary errs = q["Errs"] as System.Collections.IDictionary;
        Stack<string> st = new Stack<string>(); string r0 = root.TrimEnd('\\'); st.Push(r0);
        long n = 0;
        while (st.Count > 0 && !Stop(q)) {
            string d = st.Pop(); FindData f;
            if (rx != null && d != r0 && rx.IsMatch(d)) continue;
            IntPtr h = FindFirstFileExW(DirScan.LongPath(d) + "\\*", 1, out f, 0, IntPtr.Zero, 2);
            if (h == new IntPtr(-1)) {
                int e = Marshal.GetLastWin32Error();
                if (e != 2 && e != 3 && errs != null && !errs.Contains("e" + e)) errs["e" + e] = d + " : " + new System.ComponentModel.Win32Exception(e).Message;
                continue;
            }
            try {
                do {
                    if (f.Name == "." || f.Name == "..") continue;
                    // vrais liens (jonction, lien symbolique) jamais suivis ; dossiers et fichiers OneDrive (point d'analyse cloud)
                    // parcourus (avant : tout point d'analyse sauté, OneDrive entier absent de la recherche)
                    bool link = (f.Attr & 0x400) != 0 && DirScan.IsLinkTag(f.R0);
                    if ((f.Attr & 0x10) != 0) { if (!link) st.Push(d + "\\" + f.Name); continue; }
                    n++;
                    if (link || (f.Attr & (0x1000 | 0x400000 | 0x40000)) != 0) continue;
                    long sz = ((long)f.SizeHigh << 32) | f.SizeLow;
                    if (sz < min) continue;
                    if (ext != null) { int i = f.Name.LastIndexOf('.'); if (i < 0 || !ext.Contains(f.Name.Substring(i).ToLowerInvariant())) continue; }
                    List<DupFile> l; if (!by.TryGetValue(sz, out l)) { l = new List<DupFile>(); by[sz] = l; }
                    DupFile x = new DupFile(); x.P = d + "\\" + f.Name; x.T = DateTime.FromFileTime(((long)f.W2 << 32) | f.W1); l.Add(x);
                } while (FindNextFileW(h, out f));
            } finally { FindClose(h); }
            if ((n & 511) == 0) q["Phase"] = string.Format("Inventaire : {0:N0} fichiers parcourus", n);
        }
        q["Files"] = n;
        Dictionary<long, List<DupFile>> res = new Dictionary<long, List<DupFile>>();
        foreach (KeyValuePair<long, List<DupFile>> kv in by) if (kv.Value.Count > 1) res[kv.Key] = kv.Value;
        return res;
    }
    static System.IO.FileStream Open(string p) { return new System.IO.FileStream(DirScan.LongPath(p), System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete, 65536); }
    // SHA-256 de len octets à partir de off (lus jusqu'au bout : une lecture peut en rendre moins sur un partage réseau) ;
    // len < 0 : tout le fichier, interrompu si la tâche est annulée. Lecture incomplète : exception (fichier écarté)
    public static string Hash(string p, long off, long len, System.Collections.IDictionary q) {
        using (System.IO.FileStream fs = Open(p))
        using (System.Security.Cryptography.SHA256 sha = System.Security.Cryptography.SHA256.Create()) {
            if (off > 0) fs.Seek(off, System.IO.SeekOrigin.Begin);
            byte[] b = new byte[1 << 20]; long left = len < 0 ? long.MaxValue : len; long got = 0;
            while (left > 0) {
                if (q != null && Stop(q)) throw new OperationCanceledException();
                int k = fs.Read(b, 0, (int)Math.Min(b.Length, left));
                if (k <= 0) break;
                sha.TransformBlock(b, 0, k, null, 0); left -= k; got += k;
            }
            if (len >= 0 && got != len) throw new System.IO.IOException("lecture incomplète");
            sha.TransformFinalBlock(b, 0, 0);
            return BitConverter.ToString(sha.Hash).Replace("-", "");
        }
    }
    // identifiant NTFS (volume + index) : même valeur = même fichier sous deux noms ; illisible : chemin (jamais confondu)
    public static string FileId(string p) {
        using (Microsoft.Win32.SafeHandles.SafeFileHandle h = CreateFileW(DirScan.LongPath(p), 0x80, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
            BHFI i; if (h.IsInvalid || !GetFileInformationByHandle(h, out i)) return p;
            return string.Format("{0:X8}-{1:X8}{2:X8}", i.Vol, i.IdxHi, i.IdxLo);
        }
    }
}
}