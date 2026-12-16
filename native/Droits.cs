// Code natif de Oliv_Maintenance : compilé par build.ps1 dans la DLL embarquée dans le script ET dans le lanceur
// (launcher\Lanceur.cs) : une seule règle pour les deux. Syntaxe C# 5 (compilateur du .NET Framework), System.dll seulement.
// AppDir.Fix : mise en conformité des droits de C:\ProgramData\Oliv_Maintenance quand ils ne le sont pas (dossier créé ou
// préparé par un utilisateur standard : création libre dans ProgramData). Avant, takeown /R et icacls /reset /T parcouraient
// l'arborescence par nom après un retrait unique des liens : l'utilisateur, encore maître des sous-dossiers pendant ce
// parcours, pouvait y recréer une jonction suivie ensuite (propriétaire et droits d'un dossier système réécrits) ; et un
// dossier qui refusait tout accès aux Administrateurs bloquait le lancement à chaque fois (énumération refusée avant takeown).
// Maintenant, de haut en bas et par handle (privilèges de sauvegarde, de restauration et de prise de possession, point
// d'analyse jamais suivi) : chaque dossier reçoit son propriétaire (Administrateurs) et ses droits AVANT que son contenu soit
// énuméré, l'utilisateur n'y peut alors plus rien créer ni renommer ; liens et fichiers à plusieurs noms (liens physiques)
// rencontrés : supprimés (le lien seul, jamais sa cible) au lieu d'être traités. Droits posés directement sur l'objet
// (SetKernelObjectSecurity) : aucune propagation automatique par nom à travers l'arborescence.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace _OlivM {
public static class AppDir {
    const uint ACCESS = 0x20000 | 0x40000 | 0x80000 | 0x10000 | 0x80 | 0x100000;   // lire et écrire droits, propriétaire, supprimer, attributs
    const uint OPEN_REPARSE = 0x00200000, BACKUP = 0x02000000, A_DIR = 0x10, A_LINK = 0x400;
    [StructLayout(LayoutKind.Sequential)] struct BHFI { public uint Attr, C1, C2, A1, A2, W1, W2, Vol, SizeHi, SizeLo, Links, IdxHi, IdxLo; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct WFD {
        public uint Attr, C1, C2, A1, A2, W1, W2, SizeHi, SizeLo, R0, R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt;
    }
    [StructLayout(LayoutKind.Sequential, Pack = 4)] struct TP1 { public int Count; public long Luid; public int Attr; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern SafeFileHandle CreateFileW(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetFileInformationByHandle(SafeFileHandle h, out BHFI i);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern uint GetFinalPathNameByHandleW(SafeFileHandle h, StringBuilder b, uint n, uint f);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetFileInformationByHandle(SafeFileHandle h, int cls, byte[] info, uint size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileW(string p, out WFD d);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool FindNextFileW(IntPtr h, out WFD d);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool SetKernelObjectSecurity(SafeFileHandle h, uint info, byte[] sd);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr p, uint access, out IntPtr tok);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool LookupPrivilegeValueW(string sys, string name, out long luid);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr tok, bool disableAll, ref TP1 n, int len, ref TP1 prev, out int ret);

    static readonly SecurityIdentifier Admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
    static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
    static readonly SecurityIdentifier Users = new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null);

    static string Long(string p) { return p.StartsWith(@"\\") ? p : @"\\?\" + p; }
    static string Final(SafeFileHandle h) {
        StringBuilder b = new StringBuilder(1024);
        uint n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0);
        if (n == 0 || n >= b.Capacity) return null;
        string s = b.ToString();
        return s.StartsWith(@"\\?\") && !s.StartsWith(@"\\?\UNC\") ? s.Substring(4) : null;
    }
    static SafeFileHandle Open(string path) { return CreateFileW(Long(path), ACCESS, 7, IntPtr.Zero, 3, OPEN_REPARSE | BACKUP, IntPtr.Zero); }
    // descripteur posé : propriétaire Administrateurs ; racine : héritage coupé, Administrateurs et SYSTEM en contrôle total,
    // Utilisateurs en lecture (hérités par le contenu) ; contenu : mêmes droits marqués hérités (comme icacls /reset)
    static byte[] Sd(bool root, bool dir) {
        AceFlags fl = root ? (AceFlags.ContainerInherit | AceFlags.ObjectInherit) : dir ? (AceFlags.ContainerInherit | AceFlags.ObjectInherit | AceFlags.Inherited) : AceFlags.Inherited;
        RawAcl acl = new RawAcl(GenericAcl.AclRevision, 3);
        acl.InsertAce(0, new CommonAce(fl, AceQualifier.AccessAllowed, 0x1F01FF, Admins, false, null));
        acl.InsertAce(1, new CommonAce(fl, AceQualifier.AccessAllowed, 0x1F01FF, SystemSid, false, null));
        acl.InsertAce(2, new CommonAce(fl, AceQualifier.AccessAllowed, 0x1200A9, Users, false, null));
        ControlFlags c = ControlFlags.DiscretionaryAclPresent | ControlFlags.DiscretionaryAclAutoInherited | (root ? ControlFlags.DiscretionaryAclProtected : ControlFlags.None);
        RawSecurityDescriptor sd = new RawSecurityDescriptor(c, Admins, null, null, acl);
        byte[] b = new byte[sd.BinaryLength]; sd.GetBinaryForm(b, 0); return b;
    }
    static bool SetSd(SafeFileHandle h, bool root, bool dir) { return SetKernelObjectSecurity(h, 1 | 4, Sd(root, dir)); }
    static List<string> List(string dir) {
        List<string> l = new List<string>(); WFD d;
        IntPtr f = FindFirstFileW(Long(dir) + "\\*", out d);
        if (f == new IntPtr(-1)) return l;
        try { do { if (d.Name != "." && d.Name != "..") l.Add(d.Name); } while (FindNextFileW(f, out d)); } finally { FindClose(f); }
        return l;
    }
    // privilèges du jeton activés le temps de la mise en conformité (état précédent remis ensuite)
    static List<TP1> Enable(IntPtr tok, string[] names) {
        List<TP1> prev = new List<TP1>();
        foreach (string n in names) {
            long luid; if (!LookupPrivilegeValueW(null, n, out luid)) continue;
            TP1 t = new TP1(); t.Count = 1; t.Luid = luid; t.Attr = 2;
            TP1 p = new TP1(); int ret;
            if (AdjustTokenPrivileges(tok, false, ref t, Marshal.SizeOf(typeof(TP1)), ref p, out ret) && p.Count > 0) prev.Add(p);
        }
        return prev;
    }
    // Racine (vrai dossier, jamais un lien) puis tout son contenu ; renvoie le nombre d'éléments non traités. Racine
    // inaccessible ou devenue un lien : exception, rien n'est modifié.
    public static int Fix(string root) {
        IntPtr tok;
        if (!OpenProcessToken(GetCurrentProcess(), 0x20 | 0x8, out tok)) throw new Win32Exception(Marshal.GetLastWin32Error());
        List<TP1> prev = null;
        try {
            prev = Enable(tok, new string[] { "SeBackupPrivilege", "SeRestorePrivilege", "SeTakeOwnershipPrivilege" });
            string r = Path.GetFullPath(root).TrimEnd('\\');
            using (SafeFileHandle h = Open(r)) {
                if (h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
                BHFI i; string f = Final(h);
                if (!GetFileInformationByHandle(h, out i) || (i.Attr & A_LINK) != 0 || (i.Attr & A_DIR) == 0 || f == null) throw new IOException(r + " : lien ou dossier illisible, droits non modifiés");
                if (!SetSd(h, true, true)) throw new Win32Exception(Marshal.GetLastWin32Error());
                int bad = 0;
                FixChildren(f, ref bad, 0);
                return bad;
            }
        } finally {
            if (prev != null) foreach (TP1 p in prev) { TP1 x = p, y = new TP1(); int ret; AdjustTokenPrivileges(tok, false, ref x, Marshal.SizeOf(typeof(TP1)), ref y, out ret); }
            CloseHandle(tok);
        }
    }
    // Contrôle profond (revue 1.20.16, I-02) : un compte standard qui avait préparé le dossier avant la mise en conformité
    // peut garder un handle ouvert avec WRITE_DAC sur un sous-dossier ou un fichier (droits vérifiés à l'ouverture
    // seulement) et réécrire ses droits APRÈS Fix ; seul le droit de la racine était contrôlé ensuite. Ici, chaque élément
    // (par handle, lien jamais suivi) : ni lien, ni fichier à plusieurs noms, propriétaire Administrateurs ou SYSTEM, aucun
    // autre compte autorisé en écriture. Renvoie null si tout est conforme, sinon le premier écart (chemin et motif).
    // Plafond : Max éléments contrôlés (au-delà : non conforme, Fix refait tout) ; 200 000 aux appels (20 000 pouvaient
    // être atteints par l'accumulation des journaux et sauvegardes, d'où un lancement refusé alors que tout était conforme).
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool GetKernelObjectSecurity(SafeFileHandle h, uint info, byte[] sd, uint len, out uint need);
    const long WRITE_MASK = 0x500D0156;
    public static string Check(string root, int max) {
        string r = Path.GetFullPath(root).TrimEnd('\\');
        int n = 0;
        return CheckOne(r, true, ref n, max, 0);
    }
    static string CheckOne(string p, bool isRoot, ref int n, int max, int depth) {
        if (++n > max) return p + " : plus de " + max + " éléments";
        if (depth > 100) return p + " : arborescence trop profonde";
        using (SafeFileHandle h = CreateFileW(Long(p), 0x20000 | 0x80, 7, IntPtr.Zero, 3, OPEN_REPARSE | BACKUP, IntPtr.Zero)) {
            if (h.IsInvalid) return p + " : illisible (" + Marshal.GetLastWin32Error() + ")";
            BHFI i; string f = Final(h);
            if (f == null || (!isRoot && !f.Equals(p, StringComparison.OrdinalIgnoreCase))) return p + " : chemin réel différent";
            if (!GetFileInformationByHandle(h, out i)) return p + " : attributs illisibles";
            bool isDir = (i.Attr & A_DIR) != 0;
            if ((i.Attr & A_LINK) != 0) return p + " : lien";
            if (!isDir && i.Links > 1) return p + " : fichier à plusieurs noms";
            uint need; byte[] b = new byte[512];
            if (!GetKernelObjectSecurity(h, 1 | 4, b, (uint)b.Length, out need)) {
                if (need <= b.Length || need > 65536) return p + " : droits illisibles";
                b = new byte[need];
                if (!GetKernelObjectSecurity(h, 1 | 4, b, (uint)b.Length, out need)) return p + " : droits illisibles";
            }
            RawSecurityDescriptor sd = new RawSecurityDescriptor(b, 0);
            if (sd.Owner == null || (sd.Owner != Admins && sd.Owner != SystemSid)) return p + " : propriétaire " + sd.Owner;
            if (isRoot && (sd.ControlFlags & ControlFlags.DiscretionaryAclProtected) == 0) return p + " : héritage non coupé";
            if (sd.DiscretionaryAcl == null) return p + " : aucune liste de droits";
            foreach (GenericAce a in sd.DiscretionaryAcl) {
                CommonAce c = a as CommonAce;
                // ACE objet (autorisation simple ou par rappel) : jamais posées par Fix, refusées comme écart
                if (c == null) { if (a.AceType == AceType.AccessAllowedObject || a.AceType == AceType.AccessAllowedCallbackObject) return p + " : droit d'accès inattendu"; continue; }
                if (c.AceQualifier != AceQualifier.AccessAllowed || (c.AceFlags & AceFlags.InheritOnly) != 0) continue;
                if (c.SecurityIdentifier == Admins || c.SecurityIdentifier == SystemSid) continue;
                if ((c.AccessMask & WRITE_MASK) != 0) return p + " : écriture permise à " + c.SecurityIdentifier;
            }
            if (isDir) foreach (string x in List(f)) { string why = CheckOne(f + "\\" + x, false, ref n, max, depth + 1); if (why != null) return why; }
        }
        return null;
    }
    // Dir : chemin réel d'un dossier déjà mis en conformité (personne d'autre que les administrateurs n'y crée ni ne renomme)
    static void FixChildren(string dir, ref int bad, int depth) {
        if (depth > 100) { bad++; return; }
        foreach (string n in List(dir)) {
            string p = dir + "\\" + n;
            using (SafeFileHandle h = Open(p)) {
                if (h.IsInvalid) { bad++; continue; }
                BHFI i; string f = Final(h);
                if (f == null || !f.Equals(p, StringComparison.OrdinalIgnoreCase) || !GetFileInformationByHandle(h, out i)) { bad++; continue; }
                bool isDir = (i.Attr & A_DIR) != 0;
                // lien (jonction, lien symbolique) ou fichier à plusieurs noms : supprimé par son handle (le lien seul)
                if ((i.Attr & A_LINK) != 0 || (!isDir && i.Links > 1)) {
                    if (!SetFileInformationByHandle(h, 21, BitConverter.GetBytes(0x13), 4) && !SetFileInformationByHandle(h, 4, new byte[] { 1 }, 1)) bad++;
                    continue;
                }
                if (!SetSd(h, false, isDir)) { bad++; continue; }
                if (isDir) FixChildren(f, ref bad, depth + 1);
            }
        }
    }
}
}
