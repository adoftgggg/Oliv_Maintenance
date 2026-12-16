// Température des cartes graphiques comme le Gestionnaire des tâches : données de performance de l'adaptateur fournies par
// le pilote (D3DKMTQueryAdapterInfo, KMTQAITYPE_ADAPTERPERFDATA, Windows 10 20H1 et plus), en dixièmes de degré.
// NVIDIA, AMD et Intel quand leur pilote la fournit. Syntaxe C# 5.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace _OlivM {
public static class GpuTemp {
    [DllImport("gdi32.dll")] static extern int D3DKMTEnumAdapters2(IntPtr p);
    [DllImport("gdi32.dll")] static extern int D3DKMTQueryAdapterInfo(IntPtr p);
    [DllImport("gdi32.dll")] static extern int D3DKMTCloseAdapter(IntPtr p);
    public static string Diag = "";
    // températures en °C des adaptateurs qui en donnent une (0 et valeurs aberrantes écartées)
    public static int[] Read() {
        Diag = "";
        List<int> r = new List<int>();
        IntPtr e = Marshal.AllocHGlobal(16);
        try {
            Marshal.WriteInt64(e, 0, 0); Marshal.WriteInt64(e, 8, 0);
            int rc0 = D3DKMTEnumAdapters2(e); if (rc0 != 0) { Diag = "enum 0x" + rc0.ToString("X"); return r.ToArray(); }
            // plafond 256 (avant 32 : aucun adaptateur lu au-delà, cas d'un poste à 34 adaptateurs logiciels, d'affichage
            // indirect ou de bureau à distance compris)
            int n = Marshal.ReadInt32(e, 0); Diag = n + " adaptateur(s)"; if (n <= 0 || n > 256) return r.ToArray();
            int cap = n;
            IntPtr a = Marshal.AllocHGlobal(n * 20);
            try {
                Marshal.WriteIntPtr(e, 8, a);
                if (D3DKMTEnumAdapters2(e) != 0) return r.ToArray();
                n = Math.Min(Marshal.ReadInt32(e, 0), cap);
                for (int i = 0; i < n; i++) {
                    int h = Marshal.ReadInt32(a, i * 20);
                    // d3dkmthk.h : 61 = KMTQAITYPE_NODEPERFDATA, 62 = KMTQAITYPE_ADAPTERPERFDATA (Temperature à l'offset 56 de
                    // D3DKMT_ADAPTER_PERFDATA) : 62 d'abord, 61 en secours seulement (un appel de moins par carte et par relevé)
                    foreach (int ty in new int[] { 62, 61 }) {
                        IntPtr pd = Marshal.AllocHGlobal(64), q = Marshal.AllocHGlobal(24); bool got = false;
                        try {
                            for (int k = 0; k < 64; k += 4) Marshal.WriteInt32(pd, k, 0);
                            Marshal.WriteInt32(q, 0, h); Marshal.WriteInt32(q, 4, ty); Marshal.WriteIntPtr(q, 8, pd); Marshal.WriteInt32(q, 16, 64);
                            int qr = D3DKMTQueryAdapterInfo(q); int t = qr == 0 ? Marshal.ReadInt32(pd, 56) : -1;
                            Diag += " ; " + i + "/" + ty + ":" + (qr == 0 ? "t=" + t : "0x" + qr.ToString("X"));
                            if (t > 50 && t < 1250) { r.Add((t + 5) / 10); got = true; }
                        } finally { Marshal.FreeHGlobal(pd); Marshal.FreeHGlobal(q); }
                        if (got) break;
                    }
                    IntPtr c = Marshal.AllocHGlobal(4); try { Marshal.WriteInt32(c, 0, h); D3DKMTCloseAdapter(c); } finally { Marshal.FreeHGlobal(c); }
                }
            } finally { Marshal.FreeHGlobal(a); }
        } catch { } finally { Marshal.FreeHGlobal(e); }
        return r.ToArray();
    }
}
// Température NVIDIA par NVAPI (nvapi64.dll, installée avec tout pilote NVIDIA) : NvAPI_Initialize, NvAPI_EnumPhysicalGPUs,
// NvAPI_GPU_GetThermalSettings (identifiants publics de nvapi_interface.h), structure NV_GPU_THERMAL_SETTINGS version 2
public static class NvTemp {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)] static extern IntPtr QI(uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FInit();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FEnum([Out] IntPtr[] h, out int n);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FTherm(IntPtr h, int sensor, IntPtr s);
    public static string Diag = "";
    // NVAPI initialisée, cartes et délégués gardés entre deux relevés (avant : QueryInterface, NvAPI_Initialize et
    // EnumPhysicalGPUs à chaque relevé) ; remis à zéro dès qu'un appel échoue (pilote réinstallé, carte retirée)
    static readonly object L = new object();
    static bool Ready; static IntPtr[] H = new IntPtr[0]; static FTherm Th; static FTach Ft;
    static string Init() {
        if (Ready) return null;
        IntPtr pi = QI(0x0150E828), pe = QI(0xE5AC921F), pt = QI(0xE3640A56), pf = QI(0x5F608315);
        if (pi == IntPtr.Zero || pe == IntPtr.Zero || pt == IntPtr.Zero) return "fonctions absentes";
        int rc = ((FInit)Marshal.GetDelegateForFunctionPointer(pi, typeof(FInit)))(); if (rc != 0) return "init " + rc;
        IntPtr[] h = new IntPtr[64]; int n;
        rc = ((FEnum)Marshal.GetDelegateForFunctionPointer(pe, typeof(FEnum)))(h, out n); if (rc != 0) return "enum " + rc;
        H = new IntPtr[Math.Max(0, Math.Min(64, n))]; Array.Copy(h, H, H.Length);
        Th = (FTherm)Marshal.GetDelegateForFunctionPointer(pt, typeof(FTherm));
        Ft = pf == IntPtr.Zero ? null : (FTach)Marshal.GetDelegateForFunctionPointer(pf, typeof(FTach));
        Ready = true; return null;
    }
    public static int[] Read() {
        List<int> r = new List<int>(); Diag = "";
        lock (L) {
        try {
            string why = Init(); if (why != null) { Diag = why; return r.ToArray(); }
            IntPtr[] h = H; int n = h.Length; FTherm th = Th; int rc;
            for (int i = 0; i < n; i++) {
                IntPtr s = Marshal.AllocHGlobal(68);
                try {
                    for (int k = 0; k < 68; k += 4) Marshal.WriteInt32(s, k, 0);
                    Marshal.WriteInt32(s, 0, 68 | (2 << 16));
                    rc = th(h[i], 15, s);
                    Diag += " ; gpu" + i + ":" + rc;
                    if (rc != 0) Ready = false;
                    if (rc == 0 && Marshal.ReadInt32(s, 4) > 0) { int t = Marshal.ReadInt32(s, 8 + 12); if (t > 5 && t < 125) r.Add(t); }
                } finally { Marshal.FreeHGlobal(s); }
            }
        } catch (DllNotFoundException) { Diag = "pas de pilote NVIDIA"; } catch (Exception x) { Diag = x.Message; Ready = false; }
        }
        return r.ToArray();
    }
    // vitesse des ventilateurs (tr/min) par carte : NvAPI_GPU_GetTachReading (0x5F608315) ; -1 si non fournie
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FTach(IntPtr h, out uint rpm);
    public static int[] Fans() {
        List<int> r = new List<int>();
        lock (L) {
        try {
            if (Init() != null || Ft == null) return r.ToArray();
            IntPtr[] h = H; FTach f = Ft;
            for (int i = 0; i < h.Length; i++) { uint rpm; int rc = f(h[i], out rpm); r.Add(rc == 0 && rpm < 20000 ? (int)rpm : -1); }
        } catch { Ready = false; }
        }
        return r.ToArray();
    }
}
}
