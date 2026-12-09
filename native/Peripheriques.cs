// Souris, clavier et Bluetooth : réglages du compte appliqués tout de suite et enregistrés (SystemParametersInfo avec
// SPIF_UPDATEINIFILE | SPIF_SENDCHANGE), oubli d'un appareil Bluetooth (BluetoothRemoveDevice). Syntaxe C# 5.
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
    // « Améliorer la précision du pointeur » (accélération) : seuils 6 / 10, accélération 1 ; désactivée : 0 / 0 / 0
    public static bool GetPrecision() { int[] a = new int[3]; SystemParametersInfo(0x3, 0, a, 0); return a[2] != 0; }
    public static bool SetPrecision(bool on) { int[] a = on ? new int[] { 6, 10, 1 } : new int[] { 0, 0, 0 }; return SystemParametersInfo(0x4, 0, a, Save); }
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
    static uint[] Get(uint code, int size) { uint[] a = new uint[size / 4]; a[0] = (uint)size; IntPtr p = Marshal.AllocHGlobal(size); try { for (int i = 0; i < a.Length; i++) Marshal.WriteInt32(p, i * 4, (int)a[i]); SystemParametersInfo(code, (uint)size, p, 0); for (int i = 0; i < a.Length; i++) a[i] = (uint)Marshal.ReadInt32(p, i * 4); } finally { Marshal.FreeHGlobal(p); } return a; }
    static bool Put(uint code, uint[] a) { int size = a.Length * 4; IntPtr p = Marshal.AllocHGlobal(size); try { for (int i = 0; i < a.Length; i++) Marshal.WriteInt32(p, i * 4, (int)a[i]); return SystemParametersInfo(code, (uint)size, p, Save); } finally { Marshal.FreeHGlobal(p); } }
    // état : « rémanentes actives|raccourcis actifs » (1/0)
    public static string GetAccess() {
        uint[] s = Get(0x3A, 8), f = Get(0x32, 24), t = Get(0x34, 8);
        bool on = (s[1] & 1) != 0 || (f[1] & 1) != 0 || (t[1] & 1) != 0;
        bool hk = (s[1] & 4) != 0 || (f[1] & 4) != 0 || (t[1] & 4) != 0;
        return (on ? "1" : "0") + "|" + (hk ? "1" : "0");
    }
    // off = true : touches rémanentes, filtre et bascule coupés, raccourcis clavier retirés ; false : raccourcis remis
    public static bool SetAccessOff(bool off) {
        bool ok = true;
        foreach (uint[] c in new uint[][] { new uint[] { 0x3A, 0x3B, 8 }, new uint[] { 0x32, 0x33, 24 }, new uint[] { 0x34, 0x35, 8 } }) {
            uint[] a = Get(c[0], (int)c[2]);
            if (off) a[1] &= ~(1u | 4u); else a[1] |= 4u;
            ok &= Put(c[1], a);
        }
        return ok;
    }
}
public static class Bt {
    [DllImport("BluetoothApis.dll")] static extern uint BluetoothRemoveDevice(ref ulong addr);
    // adresse « 001A7DDA7113 » ; 0 = appareil oublié
    public static uint Remove(string mac) { ulong a = Convert.ToUInt64(mac, 16); try { return BluetoothRemoveDevice(ref a); } catch { return 0xFFFFFFFF; } }
}
}
