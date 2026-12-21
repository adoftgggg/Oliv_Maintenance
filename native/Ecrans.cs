// Écrans : résolution, fréquence et mise à l'échelle de chaque écran actif ; passage à la fréquence maximale de la
// résolution en cours (EnumDisplaySettings / ChangeDisplaySettingsEx, enregistré pour le compte). Syntaxe C# 5.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace _OlivM {
public static class Ecrans {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
        public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight; public int dmDisplayFlags;
        public int dmDisplayFrequency; public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
        public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int X; public int Y; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string dev, int i, ref DISPLAY_DEVICE dd, int flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, int flags, IntPtr param);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "ChangeDisplaySettingsEx")] static extern int ChangeDisplaySettingsNull(string dev, IntPtr dm, IntPtr hwnd, int flags, IntPtr param);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, int flags);
    // fenêtre placée au point (x, y) du bureau en pixels physiques, quelle que soit la mise à l'échelle des écrans
    public static void Place(IntPtr hwnd, int x, int y) {
        IntPtr old = IntPtr.Zero;
        try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
        try { SetWindowPos(hwnd, new IntPtr(-1), x, y, 0, 0, 0x0001 | 0x0010); } // HWND_TOPMOST, SWP_NOSIZE | SWP_NOACTIVATE
        finally { try { if (old != IntPtr.Zero) SetThreadDpiAwarenessContext(old); } catch { } }
    }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT pt, int flags);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr mon, int type, out uint x, out uint y);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    static DEVMODE NewMode() { DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return d; }
    // une ligne par écran actif : nom|carte|identifiant écran|largeur|hauteur|Hz|Hz max|échelle %|principal(1/0)
    public static string[] List() {
        List<string> r = new List<string>();
        for (int i = 0; ; i++) {
            DISPLAY_DEVICE a = new DISPLAY_DEVICE(); a.cb = Marshal.SizeOf(a);
            if (!EnumDisplayDevices(null, i, ref a, 0)) break;
            if ((a.StateFlags & 1) == 0) continue; // non relié au bureau
            DEVMODE cur = NewMode();
            if (!EnumDisplaySettings(a.DeviceName, -1, ref cur)) continue;
            int max = cur.dmDisplayFrequency;
            for (int m = 0; ; m++) {
                DEVMODE d = NewMode();
                if (!EnumDisplaySettings(a.DeviceName, m, ref d)) break;
                if (d.dmPelsWidth == cur.dmPelsWidth && d.dmPelsHeight == cur.dmPelsHeight && d.dmBitsPerPel == cur.dmBitsPerPel && d.dmDisplayFrequency > max) max = d.dmDisplayFrequency;
            }
            DISPLAY_DEVICE mo = new DISPLAY_DEVICE(); mo.cb = Marshal.SizeOf(mo);
            string mid = "", mname = "";
            if (EnumDisplayDevices(a.DeviceName, 0, ref mo, 1)) { mid = mo.DeviceID; mname = mo.DeviceString; }
            int scale = 0;
            IntPtr old = IntPtr.Zero;
            try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
            try {
                POINT p = new POINT(); p.X = cur.dmPositionX + 1; p.Y = cur.dmPositionY + 1;
                uint dx, dy; if (GetDpiForMonitor(MonitorFromPoint(p, 2), 0, out dx, out dy) == 0) scale = (int)Math.Round(dx * 100.0 / 96);
            } catch { }
            finally { try { if (old != IntPtr.Zero) SetThreadDpiAwarenessContext(old); } catch { } }
            r.Add(string.Join("|", new string[] { a.DeviceName, a.DeviceString, mid, mname, cur.dmPelsWidth.ToString(), cur.dmPelsHeight.ToString(),
                cur.dmDisplayFrequency.ToString(), max.ToString(), scale.ToString(), ((a.StateFlags & 4) != 0) ? "1" : "0", cur.dmPositionX.ToString(), cur.dmPositionY.ToString(), cur.dmDisplayOrientation.ToString() }));
        }
        return r.ToArray();
    }

    // modes acceptés par l'écran (couleurs de la résolution en cours) : « largeur|hauteur|Hz », sans doublon
    public static string[] Modes(string dev) {
        DEVMODE cur = NewMode(); EnumDisplaySettings(dev, -1, ref cur);
        List<string> r = new List<string>();
        for (int m = 0; ; m++) {
            DEVMODE d = NewMode();
            if (!EnumDisplaySettings(dev, m, ref d)) break;
            if (d.dmBitsPerPel != cur.dmBitsPerPel) continue;
            string k = d.dmPelsWidth + "|" + d.dmPelsHeight + "|" + d.dmDisplayFrequency;
            if (!r.Contains(k)) r.Add(k);
        }
        return r.ToArray();
    }
    // disposition complète : une entrée « nom|largeur|hauteur|Hz|x|y|principal(1/0)|orientation(0-3) » par écran ; écrite pour chaque écran
    // sans application (CDS_NORESET), puis appliquée d'un coup. Renvoie 0, 1 (redémarrage demandé) ou le 1er code d'erreur
    public static int Apply(string[] spec) {
        int px = 0, py = 0;
        foreach (string s in spec) { string[] p = s.Split('|'); if (p[6] == "1") { px = int.Parse(p[4]); py = int.Parse(p[5]); } }
        int rc = 0;
        foreach (string s in spec) {
            string[] p = s.Split('|');
            DEVMODE d = NewMode();
            if (!EnumDisplaySettings(p[0], -1, ref d)) { rc = -100; continue; }
            d.dmPelsWidth = int.Parse(p[1]); d.dmPelsHeight = int.Parse(p[2]); d.dmDisplayFrequency = int.Parse(p[3]);
            d.dmPositionX = int.Parse(p[4]) - px; d.dmPositionY = int.Parse(p[5]) - py;
            d.dmFields = 0x80000 | 0x100000 | 0x400000 | 0x20; // largeur, hauteur, fréquence, position
            if (p.Length > 7) { d.dmDisplayOrientation = int.Parse(p[7]); d.dmFields |= 0x80; } // DM_DISPLAYORIENTATION (largeur et hauteur déjà permutées)
            int fl = 1 | 0x10000000 | (p[6] == "1" ? 0x10 : 0); // CDS_UPDATEREGISTRY | CDS_NORESET (| CDS_SET_PRIMARY)
            int c = ChangeDisplaySettingsEx(p[0], ref d, IntPtr.Zero, fl, IntPtr.Zero);
            if (c != 0 && rc == 0) rc = c;
        }
        int a = ChangeDisplaySettingsNull(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
        return rc != 0 ? rc : a;
    }

    // ---------- étendre / dupliquer (SetDisplayConfig : SDC_APPLY | SDC_TOPOLOGY_CLONE ou EXTEND)
    [DllImport("user32.dll")] static extern int SetDisplayConfig(uint np, IntPtr paths, uint nm, IntPtr modes, uint flags);
    public static int Topology(bool clone) { return SetDisplayConfig(0, IntPtr.Zero, 0, IntPtr.Zero, 0x80 | (clone ? 0x2u : 0x4u)); }
    // ---------- mise à l'échelle par écran : API de Paramètres > Écran (DisplayConfigGet/SetDeviceInfo, types -3 / -4, non
    // documentés), valeur relative à l'échelle recommandée de l'écran
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint np, out uint nm);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint np, IntPtr paths, ref uint nm, IntPtr modes, IntPtr topo);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(IntPtr p);
    [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(IntPtr p);
    // ---------- instantané de la configuration active (chemins et modes, QDC_ONLY_ACTIVE_PATHS) pris avant un changement, et
    // retour exact à cet état si le changement n'est pas confirmé (avant : mode opposé, pas forcément l'état d'avant)
    public static byte[][] Save() {
        uint np, nm; if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return null;
        byte[] p = new byte[np * 72], m = new byte[nm * 64];
        GCHandle a = GCHandle.Alloc(p, GCHandleType.Pinned), b = GCHandle.Alloc(m, GCHandleType.Pinned);
        try { if (QueryDisplayConfig(2, ref np, a.AddrOfPinnedObject(), ref nm, b.AddrOfPinnedObject(), IntPtr.Zero) != 0) return null; }
        finally { a.Free(); b.Free(); }
        Array.Resize(ref p, (int)np * 72); Array.Resize(ref m, (int)nm * 64);
        return new byte[][] { p, m };
    }
    // 0 = remis ; -100 instantané vide
    public static int Restore(byte[][] s) {
        if (s == null || s.Length != 2 || s[0] == null || s[1] == null || s[0].Length == 0) return -100;
        GCHandle a = GCHandle.Alloc(s[0], GCHandleType.Pinned), b = GCHandle.Alloc(s[1], GCHandleType.Pinned);
        try {
            // SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_SAVE_TO_DATABASE | SDC_ALLOW_CHANGES
            return SetDisplayConfig((uint)(s[0].Length / 72), a.AddrOfPinnedObject(), (uint)(s[1].Length / 64), b.AddrOfPinnedObject(), 0x80 | 0x20 | 0x200 | 0x400);
        } finally { a.Free(); b.Free(); }
    }
    static readonly int[] Scales ={ 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };
    // source (carte + numéro) de l'écran GDI \\.\DISPLAYn ; false si introuvable
    static bool FindSource(string gdi, out uint lo, out int hi, out uint id) {
        lo = 0; hi = 0; id = 0;
        uint np, nm; if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return false;
        IntPtr pp = Marshal.AllocHGlobal((int)(np * 72)), pm = Marshal.AllocHGlobal((int)(nm * 64));
        try {
            if (QueryDisplayConfig(2, ref np, pp, ref nm, pm, IntPtr.Zero) != 0) return false;
            for (int i = 0; i < np; i++) {
                IntPtr p = new IntPtr(pp.ToInt64() + i * 72);
                uint l = (uint)Marshal.ReadInt32(p, 0); int h = Marshal.ReadInt32(p, 4); uint s = (uint)Marshal.ReadInt32(p, 8);
                IntPtr q = Marshal.AllocHGlobal(84);
                try {
                    for (int k = 0; k < 84; k += 4) Marshal.WriteInt32(q, k, 0);
                    Marshal.WriteInt32(q, 0, 1); Marshal.WriteInt32(q, 4, 84); Marshal.WriteInt32(q, 8, (int)l); Marshal.WriteInt32(q, 12, h); Marshal.WriteInt32(q, 16, (int)s);
                    if (DisplayConfigGetDeviceInfo(q) == 0) {
                        string n = Marshal.PtrToStringUni(new IntPtr(q.ToInt64() + 20));
                        if (string.Equals(n, gdi, StringComparison.OrdinalIgnoreCase)) { lo = l; hi = h; id = s; return true; }
                    }
                } finally { Marshal.FreeHGlobal(q); }
            }
        } finally { Marshal.FreeHGlobal(pp); Marshal.FreeHGlobal(pm); }
        return false;
    }
    // échelles proposées pour l'écran : « actuelle|recommandée|liste séparée par des virgules » (en %), vide si illisible
    public static string ScaleInfo(string gdi) {
        uint lo, id; int hi; if (!FindSource(gdi, out lo, out hi, out id)) return "";
        IntPtr q = Marshal.AllocHGlobal(32);
        try {
            for (int k = 0; k < 32; k += 4) Marshal.WriteInt32(q, k, 0);
            Marshal.WriteInt32(q, 0, -3); Marshal.WriteInt32(q, 4, 32); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(q) != 0) return "";
            int min = Marshal.ReadInt32(q, 20), cur = Marshal.ReadInt32(q, 24), max = Marshal.ReadInt32(q, 28);
            int rec = Math.Abs(min);
            List<string> l = new List<string>();
            for (int i = 0; i <= rec + max && i < Scales.Length; i++) l.Add(Scales[i].ToString());
            int ci = Math.Max(0, Math.Min(Scales.Length - 1, rec + cur));
            return Scales[ci] + "|" + Scales[Math.Min(rec, Scales.Length - 1)] + "|" + string.Join(",", l.ToArray());
        } finally { Marshal.FreeHGlobal(q); }
    }
    // échelle en % (une des valeurs de ScaleInfo) ; 0 = appliqué
    public static int SetScale(string gdi, int pct) {
        uint lo, id; int hi; if (!FindSource(gdi, out lo, out hi, out id)) return -100;
        IntPtr q = Marshal.AllocHGlobal(32);
        try {
            for (int k = 0; k < 32; k += 4) Marshal.WriteInt32(q, k, 0);
            Marshal.WriteInt32(q, 0, -3); Marshal.WriteInt32(q, 4, 32); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(q) != 0) return -101;
            int rec = Math.Abs(Marshal.ReadInt32(q, 20));
            int idx = Array.IndexOf(Scales, pct); if (idx < 0) return -102;
            IntPtr w = Marshal.AllocHGlobal(24);
            try {
                Marshal.WriteInt32(w, 0, -4); Marshal.WriteInt32(w, 4, 24); Marshal.WriteInt32(w, 8, (int)lo); Marshal.WriteInt32(w, 12, hi); Marshal.WriteInt32(w, 16, (int)id);
                Marshal.WriteInt32(w, 20, idx - rec);
                return DisplayConfigSetDeviceInfo(w);
            } finally { Marshal.FreeHGlobal(w); }
        } finally { Marshal.FreeHGlobal(q); }
    }
    // ---------- déconnecter un écran (retiré du bureau, comme « Déconnecter cet affichage ») : 0 = appliqué
    public static int Detach(string dev) {
        DEVMODE d = NewMode();
        if (!EnumDisplaySettings(dev, -1, ref d)) return -100;
        d.dmPelsWidth = 0; d.dmPelsHeight = 0; d.dmPositionX = 0; d.dmPositionY = 0; d.dmFields = 0x80000 | 0x100000 | 0x20;
        int c = ChangeDisplaySettingsEx(dev, ref d, IntPtr.Zero, 1 | 0x10000000, IntPtr.Zero);
        int a = ChangeDisplaySettingsNull(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
        return c != 0 ? c : a;
    }
    // nom GDI (\\.\DISPLAYn) de la source d'un chemin d'affichage
    static string SourceName(uint lo, int hi, uint id) {
        IntPtr q = Marshal.AllocHGlobal(84);
        try {
            for (int k = 0; k < 84; k += 4) Marshal.WriteInt32(q, k, 0);
            Marshal.WriteInt32(q, 0, 1); Marshal.WriteInt32(q, 4, 84); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            return DisplayConfigGetDeviceInfo(q) == 0 ? Marshal.PtrToStringUni(new IntPtr(q.ToInt64() + 20)) : "";
        } finally { Marshal.FreeHGlobal(q); }
    }
    // ---------- dupliquer l'écran A sur l'écran B (« Dupliquer le Bureau sur 1 et 2 ») : le chemin de B prend la source de A
    // (SetDisplayConfig, configuration fournie). Les deux écrans doivent être branchés sur la même carte graphique.
    // 0 = appliqué ; -200 écran introuvable ; -201 cartes graphiques différentes
    public static int CloneWith(string a, string b) {
        uint np, nm; if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return -100;
        IntPtr pp = Marshal.AllocHGlobal((int)(np * 72)), pm = Marshal.AllocHGlobal((int)(nm * 64));
        try {
            if (QueryDisplayConfig(2, ref np, pp, ref nm, pm, IntPtr.Zero) != 0) return -101;
            int ia = -1, ib = -1;
            for (int i = 0; i < np; i++) {
                IntPtr p = new IntPtr(pp.ToInt64() + i * 72);
                string n = SourceName((uint)Marshal.ReadInt32(p, 0), Marshal.ReadInt32(p, 4), (uint)Marshal.ReadInt32(p, 8));
                if (string.Equals(n, a, StringComparison.OrdinalIgnoreCase) && ia < 0) ia = i;
                else if (string.Equals(n, b, StringComparison.OrdinalIgnoreCase) && ib < 0) ib = i;
            }
            if (ia < 0 || ib < 0) return -200;
            IntPtr pa = new IntPtr(pp.ToInt64() + ia * 72), pb = new IntPtr(pp.ToInt64() + ib * 72);
            if (Marshal.ReadInt32(pa, 0) != Marshal.ReadInt32(pb, 0) || Marshal.ReadInt32(pa, 4) != Marshal.ReadInt32(pb, 4)) return -201;
            Marshal.WriteInt32(pb, 8, Marshal.ReadInt32(pa, 8));    // même source
            Marshal.WriteInt32(pb, 12, Marshal.ReadInt32(pa, 12));  // même mode de source
            Marshal.WriteInt32(pb, 32, -1);                          // mode de l'écran choisi par Windows
            // SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_SAVE_TO_DATABASE | SDC_ALLOW_CHANGES
            return SetDisplayConfig(np, pp, nm, pm, 0x80 | 0x20 | 0x200 | 0x400);
        } finally { Marshal.FreeHGlobal(pp); Marshal.FreeHGlobal(pm); }
    }
    // ---------- HDR (couleur avancée) de l'écran relié à la source GDI : « pris en charge|activé » (1/0), vide si illisible
    static bool FindTarget(string gdi, out uint lo, out int hi, out uint id) {
        lo = 0; hi = 0; id = 0;
        uint np, nm; if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return false;
        IntPtr pp = Marshal.AllocHGlobal((int)(np * 72)), pm = Marshal.AllocHGlobal((int)(nm * 64));
        try {
            if (QueryDisplayConfig(2, ref np, pp, ref nm, pm, IntPtr.Zero) != 0) return false;
            for (int i = 0; i < np; i++) {
                IntPtr p = new IntPtr(pp.ToInt64() + i * 72);
                if (string.Equals(SourceName((uint)Marshal.ReadInt32(p, 0), Marshal.ReadInt32(p, 4), (uint)Marshal.ReadInt32(p, 8)), gdi, StringComparison.OrdinalIgnoreCase)) {
                    lo = (uint)Marshal.ReadInt32(p, 20); hi = Marshal.ReadInt32(p, 24); id = (uint)Marshal.ReadInt32(p, 28); return true;
                }
            }
        } finally { Marshal.FreeHGlobal(pp); Marshal.FreeHGlobal(pm); }
        return false;
    }
    // « HDR pris en charge|HDR activé » (1/0) ; Windows 11 24H2 et plus : GET_ADVANCED_COLOR_INFO_2 (type 15, bit 4 =
    // HDR pris en charge, bit 5 = activé ; la couleur avancée seule peut être la gestion automatique des couleurs d'un
    // écran SDR) ; versions antérieures : GET_ADVANCED_COLOR_INFO (type 9, bit 0 = pris en charge, bit 1 = activé)
    public static string HdrInfo(string gdi) {
        uint lo, id; int hi; if (!FindTarget(gdi, out lo, out hi, out id)) return "";
        IntPtr q = Marshal.AllocHGlobal(40);
        try {
            for (int k = 0; k < 40; k += 4) Marshal.WriteInt32(q, k, 0);
            Marshal.WriteInt32(q, 0, 15); Marshal.WriteInt32(q, 4, 36); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(q) == 0) { int v2 = Marshal.ReadInt32(q, 20); HdrNew = true; return ((v2 & 0x10) != 0 ? "1" : "0") + "|" + ((v2 & 0x20) != 0 ? "1" : "0"); }
            for (int k = 0; k < 40; k += 4) Marshal.WriteInt32(q, k, 0);
            Marshal.WriteInt32(q, 0, 9); Marshal.WriteInt32(q, 4, 32); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(q) != 0) return "";
            int v = Marshal.ReadInt32(q, 20); HdrNew = false;
            return ((v & 1) != 0 ? "1" : "0") + "|" + ((v & 2) != 0 ? "1" : "0");
        } finally { Marshal.FreeHGlobal(q); }
    }
    static bool HdrNew;
    public static int SetHdr(string gdi, bool on) {
        uint lo, id; int hi; if (!FindTarget(gdi, out lo, out hi, out id)) return -200;
        IntPtr q = Marshal.AllocHGlobal(24);
        try {
            // SET_HDR_STATE (24H2 et plus) ou SET_ADVANCED_COLOR_STATE
            Marshal.WriteInt32(q, 0, HdrNew ? 16 : 10); Marshal.WriteInt32(q, 4, 24); Marshal.WriteInt32(q, 8, (int)lo); Marshal.WriteInt32(q, 12, hi); Marshal.WriteInt32(q, 16, (int)id);
            Marshal.WriteInt32(q, 20, on ? 1 : 0);
            return DisplayConfigSetDeviceInfo(q);
        } finally { Marshal.FreeHGlobal(q); }
    }
    // ---------- luminosité d'un écran externe par DDC/CI (dxva2) : « min|actuelle|max », vide si l'écran ne répond pas
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonEnum cb, IntPtr data);
    delegate bool MonEnum(IntPtr h, IntPtr dc, IntPtr r, IntPtr d);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct MONITORINFOEX { public int cb; public int l, t, r, b, wl, wt, wr, wb; public int flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dev; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr h, ref MONITORINFOEX mi);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct PHYS { public IntPtr h; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string d; }
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr h, out uint n);
    [DllImport("dxva2.dll")] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr h, uint n, [Out] PHYS[] a);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitors(uint n, PHYS[] a);
    [DllImport("dxva2.dll")] static extern bool GetMonitorBrightness(IntPtr h, out uint min, out uint cur, out uint max);
    [DllImport("dxva2.dll")] static extern bool SetMonitorBrightness(IntPtr h, uint v);
    [DllImport("dxva2.dll")] static extern bool GetMonitorCapabilities(IntPtr h, out uint caps, out uint temps);
    static IntPtr HMon(string gdi) {
        IntPtr found = IntPtr.Zero;
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr h, IntPtr dc, IntPtr r, IntPtr d) {
            MONITORINFOEX mi = new MONITORINFOEX(); mi.cb = Marshal.SizeOf(mi);
            if (GetMonitorInfo(h, ref mi) && string.Equals(mi.dev, gdi, StringComparison.OrdinalIgnoreCase)) { found = h; return false; }
            return true; }, IntPtr.Zero);
        return found;
    }
    public static string Brightness(string gdi) {
        IntPtr hm = HMon(gdi); if (hm == IntPtr.Zero) return "";
        uint n; if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hm, out n) || n == 0) return "";
        PHYS[] a = new PHYS[n];
        try {
            if (!GetPhysicalMonitorsFromHMONITOR(hm, n, a)) return "";
            // l'écran doit annoncer la luminosité dans ses capacités DDC/CI (MC_CAPS_BRIGHTNESS) et la renvoyer avec un maximum > 0
            uint caps, tc; if (!GetMonitorCapabilities(a[0].h, out caps, out tc) || (caps & 0x2) == 0) return "";
            uint mn, cu, mx; if (!GetMonitorBrightness(a[0].h, out mn, out cu, out mx) || mx <= mn) return ""; return mn + "|" + cu + "|" + mx;
        }
        finally { try { DestroyPhysicalMonitors(n, a); } catch { } }
    }
    public static bool SetBrightness(string gdi, int v) {
        IntPtr hm = HMon(gdi); if (hm == IntPtr.Zero) return false;
        uint n; if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hm, out n) || n == 0) return false;
        PHYS[] a = new PHYS[n];
        // v en % de la plage de l'écran (comme la lecture de Brightness) : min + (max - min) x v / 100 (avant : v écrit
        // tel quel, faux sur un écran de plage 0..50 ou 0..255)
        try {
            if (!GetPhysicalMonitorsFromHMONITOR(hm, n, a)) return false; bool ok = true; int p = Math.Max(0, Math.Min(100, v));
            for (int i = 0; i < n; i++) {
                uint mn, cu, mx; uint w = (uint)p;
                if (GetMonitorBrightness(a[i].h, out mn, out cu, out mx) && mx > mn) w = (uint)(mn + Math.Round((mx - mn) * p / 100.0));
                ok &= SetMonitorBrightness(a[i].h, w);
            }
            return ok;
        }
        finally { try { DestroyPhysicalMonitors(n, a); } catch { } }
    }
}
// Mode d'alimentation de Windows 11 (Paramètres > Alimentation : efficacité, équilibré, performances), superposé au plan
// Utilisation normale ; powrprof.dll
public static class Alim {
    [DllImport("powrprof.dll")] static extern uint PowerGetEffectiveOverlayScheme(out Guid g);
    [DllImport("powrprof.dll")] static extern uint PowerSetActiveOverlayScheme(Guid g);
    public static string GetOverlay() { Guid g; try { if (PowerGetEffectiveOverlayScheme(out g) == 0) return g.ToString(); } catch { } return ""; }
    public static uint SetOverlay(string g) { try { return PowerSetActiveOverlayScheme(new Guid(g)); } catch { return 0xFFFFFFFF; } }
    [DllImport("powrprof.dll")] static extern uint PowerEnumerate(IntPtr root, IntPtr scheme, IntPtr sub, uint access, uint index, byte[] buf, ref uint size);
    [DllImport("powrprof.dll")] static extern uint PowerReadFriendlyName(IntPtr root, ref Guid scheme, IntPtr sub, IntPtr setting, byte[] buf, ref uint size);
    [DllImport("powrprof.dll")] static extern uint PowerGetActiveScheme(IntPtr root, out IntPtr guid);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
    // plans d'alimentation (« guid|nom|1 » pour le plan actif) par l'API de Windows : menu de la zone de notification ouvert
    // sans lancer powercfg /list (50 à 150 ms par ouverture, sur le fil de l'interface)
    public static string[] Plans() {
        List<string> l = new List<string>();
        Guid act = Guid.Empty; IntPtr pa;
        if (PowerGetActiveScheme(IntPtr.Zero, out pa) == 0 && pa != IntPtr.Zero) { try { act = (Guid)Marshal.PtrToStructure(pa, typeof(Guid)); } finally { LocalFree(pa); } }
        for (uint i = 0; i < 64; i++) {
            byte[] gb = new byte[16]; uint sz = 16;
            if (PowerEnumerate(IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 16, i, gb, ref sz) != 0) break;
            Guid g = new Guid(gb); uint n = 0;
            PowerReadFriendlyName(IntPtr.Zero, ref g, IntPtr.Zero, IntPtr.Zero, null, ref n);
            string name = g.ToString();
            if (n > 1) { byte[] nb = new byte[n]; if (PowerReadFriendlyName(IntPtr.Zero, ref g, IntPtr.Zero, IntPtr.Zero, nb, ref n) == 0) name = System.Text.Encoding.Unicode.GetString(nb, 0, (int)n).TrimEnd('\0'); }
            l.Add(g.ToString() + "|" + name.Replace("|", "/") + "|" + (g == act ? "1" : "0"));
        }
        return l.ToArray();
    }
}
}
