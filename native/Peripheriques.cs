// Souris et clavier : réglages du compte appliqués tout de suite et enregistrés (SystemParametersInfo avec
// SPIF_UPDATEINIFILE | SPIF_SENDCHANGE). L'oubli d'un appareil Bluetooth passe par WinRT (76c-peripheriques.ps1). Syntaxe C# 5.
using System;
using System.Runtime.InteropServices;
namespace _OlivM {
public static class Entrees {
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, uint ui, IntPtr pv, uint f);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, uint ui, ref int pv, uint f);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, uint ui, int[] pv, uint f);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    const uint Save = 3;
    // vitesse du pointeur 1 à 20 (10 par défaut)
    public static int GetMouseSpeed() { int v = 0; SystemParametersInfo(0x70, 0, ref v, 0); return v; }
    public static bool SetMouseSpeed(int v) { return SystemParametersInfo(0x71, 0, new IntPtr(Math.Max(1, Math.Min(20, v))), Save); }
    // boutons inversés (gaucher)
    public static bool GetSwap() { return GetSystemMetrics(23) != 0; }
    public static bool SetSwap(bool on) { return SystemParametersInfo(0x21, on ? 1u : 0u, IntPtr.Zero, Save); }
    // délai avant répétition 0 (court) à 3 (long) ; vitesse de répétition 0 (lente) à 31 (rapide)
    public static int GetKeyDelay() { int v = 0; SystemParametersInfo(0x16, 0, ref v, 0); return v; }
    public static bool SetKeyDelay(int v) { return SystemParametersInfo(0x17, (uint)Math.Max(0, Math.Min(3, v)), IntPtr.Zero, Save); }
    public static int GetKeySpeed() { int v = 0; SystemParametersInfo(0x0A, 0, ref v, 0); return v; }
    public static bool SetKeySpeed(int v) { return SystemParametersInfo(0x0B, (uint)Math.Max(0, Math.Min(31, v)), IntPtr.Zero, Save); }
    // touches rémanentes (STICKYKEYS), filtre (FILTERKEYS), bascule (TOGGLEKEYS) : bit 1 = actif, bit 4 = raccourci actif
    // (Maj 5 fois, Maj droite 8 s, Verr Num 5 s). Renvoie les indicateurs ; Set : actif et raccourci retirés ou remis
    // null si la lecture échoue (avant : structure à zéro, réécrite ensuite avec les délais de FILTERKEYS effacés)
    static uint[] Get(uint code, int size) { uint[] a = new uint[size / 4]; a[0] = (uint)size; IntPtr p = Marshal.AllocHGlobal(size); try { for (int i = 0; i < a.Length; i++) Marshal.WriteInt32(p, i * 4, (int)a[i]); if (!SystemParametersInfo(code, (uint)size, p, 0)) return null; for (int i = 0; i < a.Length; i++) a[i] = (uint)Marshal.ReadInt32(p, i * 4); } finally { Marshal.FreeHGlobal(p); } return a; }
    static bool Put(uint code, uint[] a) { int size = a.Length * 4; IntPtr p = Marshal.AllocHGlobal(size); try { for (int i = 0; i < a.Length; i++) Marshal.WriteInt32(p, i * 4, (int)a[i]); return SystemParametersInfo(code, (uint)size, p, Save); } finally { Marshal.FreeHGlobal(p); } }
    // état : « rémanentes actives|raccourcis actifs » (1/0)
    public static string GetAccess() {
        uint[] s = Get(0x3A, 8), f = Get(0x32, 24), t = Get(0x34, 8);
        uint fs = s == null ? 0 : s[1], ff = f == null ? 0 : f[1], ft = t == null ? 0 : t[1];
        bool on = (fs & 1) != 0 || (ff & 1) != 0 || (ft & 1) != 0;
        bool hk = (fs & 4) != 0 || (ff & 4) != 0 || (ft & 4) != 0;
        return (on ? "1" : "0") + "|" + (hk ? "1" : "0");
    }
    // off = true : touches rémanentes, filtre et bascule coupés, raccourcis clavier retirés ; false : raccourcis remis
    public static bool SetAccessOff(bool off) {
        bool ok = true;
        foreach (uint[] c in new uint[][] { new uint[] { 0x3A, 0x3B, 8 }, new uint[] { 0x32, 0x33, 24 }, new uint[] { 0x34, 0x35, 8 } }) {
            uint[] a = Get(c[0], (int)c[2]);
            if (a == null) { ok = false; continue; }
            if (off) a[1] &= ~(1u | 4u); else a[1] |= 4u;
            ok &= Put(c[1], a);
        }
        return ok;
    }
}
// pilote imposé à une carte à partir de son fichier .inf, même plus ancien que celui en place (Windows vérifie la signature).
// (les codes d'installation de Windows, 0xE0000xxx, sont négatifs ici.) Renvoie { code d'erreur (0 = réussi), redémarrage requis (1/0) } ; réussi aussi sans appareil concerné : relire la version
public static class PiloteInf {
    [DllImport("newdev.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool DiInstallDriverW(IntPtr h, string inf, uint f, out bool r);
    public static int[] Install(string inf, bool force) { bool r; bool ok = DiInstallDriverW(IntPtr.Zero, inf, force ? 2u : 0u, out r); int e = ok ? 0 : Marshal.GetLastWin32Error(); return new int[] { ok ? 0 : (e == 0 ? -1 : e), r ? 1 : 0 }; }
}
}
