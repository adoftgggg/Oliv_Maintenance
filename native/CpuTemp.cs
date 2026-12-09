// Température processeur AMD Ryzen (familles 17h, 19h, 1Ah) par le pilote signé PawnIO (pawnio.eu), comme
// LibreHardwareMonitor et FanControl depuis l'abandon de WinRing0 : module AMDFamily17.bin chargé dans le pilote,
// fonction ioctl_read_smn sur le registre SMN THM_TCON_CUR_TMP (0x00059800). Valeur = bits 31:21 x 0,125 °C,
// moins 49 °C si RANGE_SEL (bit 19) ou TJ_SEL (bits 17:16 = 11). Syntaxe C# 5.
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace _OlivM {
public static class CpuTemp {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFileW(string n, uint acc, uint share, IntPtr sa, uint disp, uint fl, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle h, uint code, byte[] inB, uint inS, byte[] outB, uint outS, out uint ret, IntPtr ov);
    const uint DEV = 41394u << 16;
    const uint LOAD = DEV | (0x821u << 2);
    const uint EXEC = DEV | (0x841u << 2);
    static SafeFileHandle H;
    public static string Diag = "";
    // pilote présent et ouvrable (droits administrateur requis)
    public static bool Available() {
        using (SafeFileHandle h = Open()) { return !h.IsInvalid; }
    }
    static SafeFileHandle Open() {
        return CreateFileW(@"\\?\GLOBALROOT\Device\PawnIO", 0xC0000000u, 3u, IntPtr.Zero, 3u, 0x80u, IntPtr.Zero);
    }
    // lecture d'un registre SMN (module = contenu de AMDFamily17.bin, chargé une fois par session) ; -1 si échec
    public static long ReadSmn(byte[] module, uint addr) {
        try {
            if (H == null || H.IsInvalid || H.IsClosed) {
                SafeFileHandle h = Open();
                if (h.IsInvalid) { Diag = "pilote PawnIO non ouvrable (erreur " + Marshal.GetLastWin32Error() + ")"; return -1; }
                uint r0;
                if (!DeviceIoControl(h, LOAD, module, (uint)module.Length, null, 0, out r0, IntPtr.Zero)) {
                    Diag = "chargement du module refusé (erreur " + Marshal.GetLastWin32Error() + ")"; h.Dispose(); return -1;
                }
                H = h;
            }
            byte[] inB = new byte[32 + 8];
            byte[] nm = Encoding.ASCII.GetBytes("ioctl_read_smn");
            Buffer.BlockCopy(nm, 0, inB, 0, nm.Length);
            Buffer.BlockCopy(BitConverter.GetBytes((long)addr), 0, inB, 32, 8);
            byte[] outB = new byte[8]; uint ret;
            if (!DeviceIoControl(H, EXEC, inB, (uint)inB.Length, outB, 8, out ret, IntPtr.Zero) || ret < 8) {
                Diag = "lecture SMN refusée (erreur " + Marshal.GetLastWin32Error() + ")"; H.Dispose(); H = null; return -1;
            }
            return (long)(uint)BitConverter.ToInt64(outB, 0);
        } catch (Exception e) { Diag = e.Message; return -1; }
    }
    // Tctl en °C ou NaN
    public static double ReadAmd(byte[] module) {
        long r = ReadSmn(module, 0x00059800u); if (r < 0) return double.NaN;
        uint v = (uint)r;
        double t = (v >> 21) * 0.125;
        if ((v & 0x80000u) != 0 || (v & 0x30000u) == 0x30000u) t -= 49;
        Diag = "PawnIO, registre 0x" + v.ToString("X8");
        if (t < 1 || t > 125) return double.NaN;
        return t;
    }
    // températures des CCD (Tdie, puces de cœurs) : 8 registres à partir de ccdBase, NaN si absent (méthode LibreHardwareMonitor)
    public static double[] ReadCcds(byte[] module, uint ccdBase) {
        double[] o = new double[8];
        for (uint i = 0; i < 8; i++) {
            o[i] = double.NaN;
            long r = ReadSmn(module, ccdBase + i * 4); if (r < 0) continue;
            uint v = (uint)r & 0xFFF; if (v == 0) continue;
            double t = (v * 125 - 305000) * 0.001;
            if (t > 1 && t < 125) o[i] = t;
        }
        return o;
    }
    // ---------- températures par cœur : table PM du SMU (module RyzenSMU.bin, 2e handle PawnIO), comme ryzen_monitor
    // (hattedsquirrel) : Zen 3 Vermeer, CORE_TEMP = flottants consécutifs à l'indice donné selon la version de table
    static SafeFileHandle S;
    static uint PmVer, PmSize;
    public static string SmuDiag = "";
    static long[] Exec(SafeFileHandle h, string fn, long[] input, int outCount) {
        byte[] inB = new byte[32 + input.Length * 8];
        byte[] nm = Encoding.ASCII.GetBytes(fn); Buffer.BlockCopy(nm, 0, inB, 0, Math.Min(31, nm.Length));
        Buffer.BlockCopy(input, 0, inB, 32, input.Length * 8);
        byte[] outB = new byte[Math.Max(8, outCount * 8)]; uint ret;
        if (!DeviceIoControl(h, EXEC, inB, (uint)inB.Length, outCount > 0 ? outB : null, (uint)(outCount * 8), out ret, IntPtr.Zero))
            throw new Exception(fn + " : erreur " + Marshal.GetLastWin32Error());
        long[] o = new long[ret / 8]; Buffer.BlockCopy(outB, 0, o, 0, (int)(o.Length * 8)); return o;
    }
    // °C par cœur (NaN : cœur absent ou désactivé) ; null si version de table non prise en charge
    public static double[] ReadCores(byte[] module) {
        System.Threading.Mutex mx = null; bool got = false;
        try {
            // verrou partagé du bus PCI entre outils de surveillance (convention LibreHardwareMonitor, HWiNFO...)
            try { mx = new System.Threading.Mutex(false, @"Global\Access_PCI"); got = mx.WaitOne(2000); } catch { mx = null; }
            if (S == null || S.IsInvalid || S.IsClosed) {
                SafeFileHandle h = Open();
                if (h.IsInvalid) { SmuDiag = "pilote PawnIO non ouvrable"; return null; }
                uint r0;
                if (!DeviceIoControl(h, LOAD, module, (uint)module.Length, null, 0, out r0, IntPtr.Zero)) { SmuDiag = "module SMU refusé (erreur " + Marshal.GetLastWin32Error() + ")"; h.Dispose(); return null; }
                long[] rv = Exec(h, "ioctl_resolve_pm_table", new long[0], 2);
                PmVer = (uint)rv[0];
                switch (PmVer) {
                    case 0x380904: PmSize = 0x5A4; break; case 0x380905: PmSize = 0x5D0; break;
                    case 0x380804: PmSize = 0x8A4; break; case 0x380805: PmSize = 0x8F0; break;
                    default: PmSize = 0; break;
                }
                S = h;
            }
            int idx, n;
            switch (PmVer) {
                case 0x380904: idx = 185; n = 8; break; case 0x380905: idx = 188; n = 8; break;
                case 0x380804: idx = 201; n = 16; break; case 0x380805: idx = 204; n = 16; break;
                default: SmuDiag = "table PM 0x" + PmVer.ToString("X6") + " non prise en charge"; return null;
            }
            Exec(S, "ioctl_update_pm_table", new long[0], 0);
            long[] rd = Exec(S, "ioctl_read_pm_table", new long[0], (int)((PmSize + 7) / 8));
            float[] t = new float[rd.Length * 2]; Buffer.BlockCopy(rd, 0, t, 0, rd.Length * 8);
            double[] o = new double[n];
            for (int i = 0; i < n; i++) { double v = idx + i < t.Length ? t[idx + i] : double.NaN; o[i] = (v > 1 && v < 125) ? v : double.NaN; }
            SmuDiag = "table PM 0x" + PmVer.ToString("X6");
            return o;
        } catch (Exception e) { SmuDiag = e.Message; if (S != null) { S.Dispose(); S = null; } return null; }
        finally { if (mx != null) { if (got) mx.ReleaseMutex(); mx.Dispose(); } }
    }
}
}
