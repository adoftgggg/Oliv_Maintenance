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
                cur.dmDisplayFrequency.ToString(), max.ToString(), scale.ToString(), ((a.StateFlags & 4) != 0) ? "1" : "0", cur.dmPositionX.ToString(), cur.dmPositionY.ToString() }));
        }
        return r.ToArray();
    }
    // fréquence maximale à la résolution en cours ; renvoie le code de ChangeDisplaySettingsEx (0 = appliqué), 99 = rien à faire
    public static int SetMaxHz(string dev) {
        DEVMODE cur = NewMode();
        if (!EnumDisplaySettings(dev, -1, ref cur)) return -100;
        DEVMODE best = cur; bool found = false;
        for (int m = 0; ; m++) {
            DEVMODE d = NewMode();
            if (!EnumDisplaySettings(dev, m, ref d)) break;
            if (d.dmPelsWidth == cur.dmPelsWidth && d.dmPelsHeight == cur.dmPelsHeight && d.dmBitsPerPel == cur.dmBitsPerPel && d.dmDisplayFrequency > best.dmDisplayFrequency) { best = d; found = true; }
        }
        if (!found) return 99;
        DEVMODE n = cur; n.dmDisplayFrequency = best.dmDisplayFrequency; n.dmFields = 0x400000; // DM_DISPLAYFREQUENCY
        return ChangeDisplaySettingsEx(dev, ref n, IntPtr.Zero, 1, IntPtr.Zero); // CDS_UPDATEREGISTRY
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
    // disposition complète : une entrée « nom|largeur|hauteur|Hz|x|y|principal(1/0) » par écran ; écrite pour chaque écran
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
            int fl = 1 | 0x10000000 | (p[6] == "1" ? 0x10 : 0); // CDS_UPDATEREGISTRY | CDS_NORESET (| CDS_SET_PRIMARY)
            int c = ChangeDisplaySettingsEx(p[0], ref d, IntPtr.Zero, fl, IntPtr.Zero);
            if (c != 0 && rc == 0) rc = c;
        }
        int a = ChangeDisplaySettingsNull(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
        return rc != 0 ? rc : a;
    }
}
}
