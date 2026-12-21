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
    // verrou des handles H et S (statiques) : deux relevés simultanés ne s'en servent plus en même temps (l'un pouvait
    // fermer le handle pendant que l'autre l'utilisait)
    static readonly object L = new object();
    public static string Diag = "";
    static SafeFileHandle Open() {
        return CreateFileW(@"\\?\GLOBALROOT\Device\PawnIO", 0xC0000000u, 3u, IntPtr.Zero, 3u, 0x80u, IntPtr.Zero);
    }
    // lecture d'un registre SMN (module = contenu de AMDFamily17.bin, chargé une fois par session) ; -1 si échec
    static long ReadSmn(byte[] module, uint addr) {
        lock (L) {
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
    }
    // verrou partagé du bus PCI entre outils de surveillance (convention LibreHardwareMonitor, HWiNFO...) : la lecture SMN
    // passe par la paire index / données du complexe racine, comme les leurs. Mutex abandonné (autre outil tué en le
    // tenant) = acquis : relâché normalement ensuite. null si le verrou n'a pas pu être créé.
    static System.Threading.Mutex PciEnter(out bool got) {
        got = false; System.Threading.Mutex mx;
        try { mx = new System.Threading.Mutex(false, @"Global\Access_PCI"); } catch { return null; }
        try { got = mx.WaitOne(2000); } catch (System.Threading.AbandonedMutexException) { got = true; } catch { got = false; }
        return mx;
    }
    static void PciLeave(System.Threading.Mutex mx, bool got) {
        if (mx == null) return;
        try { if (got) mx.ReleaseMutex(); } catch { }
        mx.Dispose();
    }
    // Tctl en °C ou NaN
    public static double ReadAmd(byte[] module) {
        // même ordre que ReadCcds / ReadCores : verrou L puis verrou PCI
        long r;
        lock (L) { bool got; System.Threading.Mutex mx = PciEnter(out got); try { r = ReadSmn(module, 0x00059800u); } finally { PciLeave(mx, got); } }
        if (r < 0) return double.NaN;
        uint v = (uint)r;
        double t = (v >> 21) * 0.125;
        if ((v & 0x80000u) != 0 || (v & 0x30000u) == 0x30000u) t -= 49;
        Diag = "PawnIO, registre 0x" + v.ToString("X8");
        if (t < 1 || t > 125) return double.NaN;
        return t;
    }
    // températures des CCD (Tdie, puces de cœurs) : 8 registres à partir de ccdBase, NaN si absent (méthode LibreHardwareMonitor)
    public static double[] ReadCcds(byte[] module, uint ccdBase) {
        lock (L) {
        double[] o = new double[8]; bool got; System.Threading.Mutex mx = PciEnter(out got);
        try {
            for (uint i = 0; i < 8; i++) {
                o[i] = double.NaN;
                long r = ReadSmn(module, ccdBase + i * 4); if (r < 0) continue;
                uint v = (uint)r & 0xFFF; if (v == 0) continue;
                double t = (v * 125 - 305000) * 0.001;
                if (t > 1 && t < 125) o[i] = t;
            }
        } finally { PciLeave(mx, got); }
        return o;
        }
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
    // version de table inconnue : emplacement des températures trouvé par Find (PmIdx, PmLen), gardé pour la session ;
    // revérifié à chaque lecture (3 lectures invraisemblables de suite : nouvelle recherche)
    static int PmIdx = -1, PmLen = 0, PmBad = 0;
    // emplacements actifs relevés à la détection (cœur en sommeil profond lu plus tard à 0 W et 0 V : gardé, noms non décalés)
    static bool[] PmOn;
    public static bool PmAuto;
    // table PM lue (flottants) ; taille connue pour les versions répertoriées, sinon la plus grande lecture acceptée
    static float[] ReadPm() {
        // première mise à jour après l'ouverture parfois refusée (erreur 1359, SMU occupé) : 2e essai 50 ms plus tard
        try { Exec(S, "ioctl_update_pm_table", new long[0], 0); }
        catch { System.Threading.Thread.Sleep(50); Exec(S, "ioctl_update_pm_table", new long[0], 0); }
        long[] rd = null;
        if (PmSize > 0) rd = Exec(S, "ioctl_read_pm_table", new long[0], (int)((PmSize + 7) / 8));
        else {
            foreach (int sz in new int[] { 0x1000, 0xC00, 0x800, 0x600, 0x400 }) {
                try { rd = Exec(S, "ioctl_read_pm_table", new long[0], sz / 8); if (rd.Length > 0) { PmSize = (uint)(rd.Length * 8); break; } } catch { rd = null; }
            }
            if (rd == null) throw new Exception("table PM 0x" + PmVer.ToString("X6") + " illisible");
        }
        float[] t = new float[rd.Length * 2]; Buffer.BlockCopy(rd, 0, t, 0, rd.Length * 8);
        return t;
    }
    static bool Opened(byte[] module) {
        if (S != null && !S.IsInvalid && !S.IsClosed) return true;
        SafeFileHandle h = Open();
        if (h.IsInvalid) { SmuDiag = "pilote PawnIO non ouvrable"; return false; }
        uint r0;
        if (!DeviceIoControl(h, LOAD, module, (uint)module.Length, null, 0, out r0, IntPtr.Zero)) { SmuDiag = "module SMU refusé (erreur " + Marshal.GetLastWin32Error() + ")"; h.Dispose(); return false; }
        // échec de la résolution : handle fermé tout de suite (plus de handle perdu jusqu'au finaliseur)
        long[] rv;
        try { rv = Exec(h, "ioctl_resolve_pm_table", new long[0], 2); if (rv.Length < 1) throw new Exception("table PM : réponse vide"); }
        catch { h.Dispose(); throw; }
        PmVer = (uint)rv[0];
        switch (PmVer) {
            case 0x380904: PmSize = 0x5A4; break; case 0x380905: PmSize = 0x5D0; break;
            case 0x380804: PmSize = 0x8A4; break; case 0x380805: PmSize = 0x8F0; break;
            default: PmSize = 0; break;
        }
        PmIdx = -1; PmLen = 0; PmBad = 0; PmOn = null;
        S = h;
        return true;
    }
    // Recherche des températures par cœur dans une table PM de version inconnue. Toutes les tables des Ryzen (Zen 2 à Zen 5,
    // bureau et portables, d'après ryzen_monitor, ryzen_smu et ZenStates) rangent les mesures par cœur en blocs consécutifs
    // de même longueur (nombre d'emplacements de cœurs) : puissance (W), tension (V), température (°C), puis fréquences...
    // Bloc retenu : le premier triplet puissance / tension / température vraisemblable dont le nombre d'emplacements actifs
    // égale le nombre de cœurs, et dont les températures encadrent Tctl (moyenne au plus Tctl + 5, maximum au plus Tctl + 8,
    // moyenne au moins Tctl - 30). Emplacement vide (cœur absent ou désactivé) : puissance et tension à 0, sa température
    // pouvant rester renseignée (Ryzen AI 300, table 0x650007 : 8 emplacements, 6 cœurs, températures aux indices 602 à 609)
    // Renvoie l'indice du bloc des températures, ou -1 ; len = longueur des blocs
    public static int Find(float[] t, int cores, double tctl, out int len) {
        len = 0;
        int[] lens = new int[] { cores, 8, 16, 12, 6, 4, 10, 24, 32 };
        for (int li = 0; li < lens.Length; li++) {
            int L = lens[li];
            if (L < 2 || L < cores) continue;
            bool dup = false; for (int k = 0; k < li; k++) if (lens[k] == L) dup = true;
            if (dup) continue;
            for (int i = 0; i + 3 * L <= t.Length; i++) {
                int act = 0; bool ok = true; double sum = 0, max = 0;
                for (int j = 0; j < L; j++) {
                    double p = t[i + j], v = t[i + L + j], c = t[i + 2 * L + j];
                    if (v == 0 && p == 0) continue;
                    if (!(c >= 15 && c <= 115) || !(v >= 0.15 && v <= 1.75) || !(p >= 0 && p <= 80)) { ok = false; break; }
                    act++; sum += c; if (c > max) max = c;
                }
                if (!ok || act < 2 || (cores > 0 && act != cores)) continue;
                double avg = sum / act;
                if (!double.IsNaN(tctl) && (avg > tctl + 5 || avg < tctl - 30 || max > tctl + 8)) continue;
                len = L; return i + 2 * L;
            }
        }
        return -1;
    }
    // °C par cœur, emplacements vides retirés (même ordre que les cœurs du processeur) ; null si non lu.
    // cores : nombre de cœurs physiques (0 si inconnu), tctl : température du processeur (NaN si inconnue)
    public static double[] ReadCores(byte[] module) { return ReadCores(module, 0, double.NaN); }
    public static double[] ReadCores(byte[] module, int cores, double tctl) {
        lock (L) {
        System.Threading.Mutex mx = null; bool got = false;
        try {
            mx = PciEnter(out got);
            if (!Opened(module)) return null;
            int idx, n; PmAuto = false;
            switch (PmVer) {
                case 0x380904: idx = 185; n = 8; break; case 0x380905: idx = 188; n = 8; break;
                case 0x380804: idx = 201; n = 16; break; case 0x380805: idx = 204; n = 16; break;
                default: idx = PmIdx; n = PmLen; PmAuto = true; break;
            }
            float[] t = ReadPm();
            if (PmAuto && idx < 0) {
                idx = Find(t, cores, tctl, out n);
                if (idx < 0) { SmuDiag = "table PM 0x" + PmVer.ToString("X6") + " : températures par cœur non trouvées"; return null; }
                PmIdx = idx; PmLen = n; PmBad = 0;
                PmOn = new bool[n]; for (int i = 0; i < n; i++) PmOn[i] = !(t[idx - n + i] == 0 && t[idx - 2 * n + i] == 0);
            }
            var o = new System.Collections.Generic.List<double>();
            int bad = 0;
            for (int i = 0; i < n && idx + i < t.Length; i++) {
                // emplacement vide : table détectée = puissance et tension à 0 ; table connue = température à 0
                double v = t[idx + i];
                if (PmAuto ? (PmOn != null && i < PmOn.Length && !PmOn[i]) : v == 0) continue;
                if (v > 1 && v < 125) o.Add(v); else { o.Add(double.NaN); bad++; }
            }
            // emplacement trouvé devenu invraisemblable (autre table après une mise à jour du BIOS...) : nouvelle recherche
            if (PmAuto && (o.Count == 0 || bad * 2 > o.Count)) { if (++PmBad >= 3) { PmIdx = -1; PmLen = 0; PmBad = 0; PmOn = null; } return null; }
            PmBad = 0;
            SmuDiag = "table PM 0x" + PmVer.ToString("X6") + (PmAuto ? " (emplacement détecté : indice " + idx + ", " + n + " emplacements)" : "");
            return o.ToArray();
        } catch (Exception e) { SmuDiag = e.Message; if (S != null) { S.Dispose(); S = null; } return null; }
        finally { PciLeave(mx, got); }
        }
    }
    // table PM brute (diagnostic) : « version;taille;flottants séparés par des espaces » ; null si non lue
    public static string Dump(byte[] module) {
        lock (L) {
        System.Threading.Mutex mx = null; bool got = false;
        try {
            mx = PciEnter(out got);
            if (!Opened(module)) return null;
            float[] t = ReadPm();
            var b = new StringBuilder();
            b.Append("0x").Append(PmVer.ToString("X6")).Append(';').Append(PmSize).Append(';');
            for (int i = 0; i < t.Length; i++) { if (i > 0) b.Append(' '); b.Append(t[i].ToString("R", System.Globalization.CultureInfo.InvariantCulture)); }
            return b.ToString();
        } catch (Exception e) { SmuDiag = e.Message; if (S != null) { S.Dispose(); S = null; } return null; }
        finally { PciLeave(mx, got); }
        }
    }
    // ---------- Intel : capteurs numériques par cœur (MSR IA32_THERM_STATUS 0x19C), boîtier (IA32_PACKAGE_THERM_STATUS
    // 0x1B1), Tjmax (MSR_TEMPERATURE_TARGET 0x1A2), module IntelMSR.bin (fonction ioctl_read_msr, lue sur le cœur où
    // tourne le fil : fil épinglé cœur par cœur), comme LibreHardwareMonitor. Température = Tjmax - écart lu (bits 22:16),
    // valide si bit 31. Résultat : [0] = boîtier, [1..n] = cœurs dans l'ordre de CpuCores ; NaN si non lu ; null si échec
    static SafeFileHandle M;
    public static string IntelDiag = "";
    static long ReadMsr(uint msr) {
        long[] o = Exec(M, "ioctl_read_msr", new long[] { msr }, 1);
        return o.Length > 0 ? o[0] : -1;
    }
    public static double[] ReadIntel(byte[] module) {
        lock (L) {
        try {
            if (M == null || M.IsInvalid || M.IsClosed) {
                SafeFileHandle h = Open();
                if (h.IsInvalid) { IntelDiag = "pilote PawnIO non ouvrable (erreur " + Marshal.GetLastWin32Error() + ")"; return null; }
                uint r0;
                if (!DeviceIoControl(h, LOAD, module, (uint)module.Length, null, 0, out r0, IntPtr.Zero)) { IntelDiag = "module MSR refusé (erreur " + Marshal.GetLastWin32Error() + ")"; h.Dispose(); return null; }
                M = h;
            }
            int n = CpuCores.Count;
            double[] o = new double[n + 1];
            for (int i = 0; i <= n; i++) o[i] = double.NaN;
            double tj = 100;
            System.Threading.Thread.BeginThreadAffinity();
            try {
                for (int c = 0; c < Math.Max(1, n); c++) {
                    if (n > 0 && !CpuCores.Pin(c)) continue;
                    if (c == 0) {
                        long t = ReadMsr(0x1A2); if (t >= 0) { int v = (int)((t >> 16) & 0xFF); if (v >= 60 && v <= 125) tj = v; }
                        long p = ReadMsr(0x1B1); if (p >= 0 && (p & 0x80000000L) != 0) o[0] = tj - ((p >> 16) & 0x7F);
                    }
                    if (n == 0) break;
                    long s = ReadMsr(0x19C); if (s >= 0 && (s & 0x80000000L) != 0) o[c + 1] = tj - ((s >> 16) & 0x7F);
                }
            } finally { CpuCores.Unpin(); System.Threading.Thread.EndThreadAffinity(); }
            // pas de capteur de boîtier (anciens modèles) : cœur le plus chaud
            if (double.IsNaN(o[0])) { for (int i = 1; i <= n; i++) if (!double.IsNaN(o[i]) && (double.IsNaN(o[0]) || o[i] > o[0])) o[0] = o[i]; }
            for (int i = 0; i <= n; i++) if (o[i] < 1 || o[i] > 125) o[i] = double.NaN;
            IntelDiag = "PawnIO, Tjmax " + tj + " °C";
            return o;
        } catch (Exception e) { IntelDiag = e.Message; if (M != null) { M.Dispose(); M = null; } return null; }
        }
    }
}
// ---------- cœurs physiques du processeur (groupe 0 : 64 processeurs logiques au plus) : processeurs logiques de chaque
// cœur, type (P / E sur les processeurs hybrides, classe d'efficacité), charge par cœur (temps d'activité des processeurs
// logiques entre deux appels, NtQuerySystemInformation classe 8, comme le Gestionnaire des tâches)
public static class CpuCores {
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetLogicalProcessorInformationEx(int rel, IntPtr buf, ref int len);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
    [StructLayout(LayoutKind.Sequential)] struct GroupAff { public UIntPtr Mask; public ushort Group, R1, R2, R3; }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetThreadGroupAffinity(IntPtr th, ref GroupAff ga, out GroupAff prev);
    [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, byte[] buf, int len, out int ret);
    static ulong[] Masks; static byte[] Eff; static bool Hybrid;
    static readonly object K = new object();
    [ThreadStatic] static GroupAff Prev; [ThreadStatic] static bool Pinned;
    static void Topo() {
        if (Masks != null) return;
        System.Collections.Generic.List<ulong> m = new System.Collections.Generic.List<ulong>(); System.Collections.Generic.List<byte> e = new System.Collections.Generic.List<byte>();
        int len = 0; GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref len);
        if (len > 0) {
            IntPtr buf = Marshal.AllocHGlobal(len);
            try {
                if (GetLogicalProcessorInformationEx(0, buf, ref len)) {
                    int off = 0;
                    while (off < len) {
                        IntPtr p = new IntPtr(buf.ToInt64() + off);
                        int size = Marshal.ReadInt32(p, 4); if (size <= 0) break;
                        // PROCESSOR_RELATIONSHIP : Flags (8), EfficiencyClass (9), GroupCount (30), GroupMask (32 : Mask, Group)
                        ushort grp = (ushort)Marshal.ReadInt16(p, 40);
                        if (grp == 0) { m.Add((ulong)Marshal.ReadInt64(p, 32)); e.Add(Marshal.ReadByte(p, 9)); }
                        off += size;
                    }
                }
            } finally { Marshal.FreeHGlobal(buf); }
        }
        byte mx = 0; foreach (byte b in e) if (b > mx) mx = b;
        Eff = e.ToArray(); Hybrid = mx > 0; Masks = m.ToArray();
    }
    public static int Count { get { lock (K) { Topo(); return Masks.Length; } } }
    // nom de chaque cœur : « Cœur 1 »..., ou « Cœur P1 » / « Cœur E1 » sur un processeur hybride
    public static string[] Names() {
        lock (K) {
            Topo(); string[] o = new string[Masks.Length]; int p = 0, ef = 0; byte mx = 0; foreach (byte b in Eff) if (b > mx) mx = b;
            for (int i = 0; i < o.Length; i++) o[i] = !Hybrid ? "Cœur " + (i + 1) : (Eff[i] == mx ? "Cœur P" + (++p) : "Cœur E" + (++ef));
            return o;
        }
    }
    // fil courant épinglé sur le 1er processeur logique du cœur (lecture des MSR de ce cœur)
    public static bool Pin(int core) {
        Topo(); if (core < 0 || core >= Masks.Length || Masks[core] == 0) return false;
        ulong bit = Masks[core] & (~Masks[core] + 1);
        GroupAff ga = new GroupAff(); ga.Mask = new UIntPtr(bit); ga.Group = 0; GroupAff prev;
        if (!SetThreadGroupAffinity(GetCurrentThread(), ref ga, out prev)) return false;
        if (!Pinned) { Prev = prev; Pinned = true; }
        System.Threading.Thread.Sleep(0);
        return true;
    }
    public static void Unpin() { if (!Pinned) return; GroupAff ga = Prev, o; SetThreadGroupAffinity(GetCurrentThread(), ref ga, out o); Pinned = false; }
    static long[] PBusy, PTotal;
    // charge par cœur en % depuis l'appel précédent (1er appel : mesure sur 200 ms)
    public static double[] Loads() {
        lock (K) {
            Topo();
            long[] busy, total; if (!Sample(out busy, out total)) return new double[0];
            if (PBusy == null) { System.Threading.Thread.Sleep(200); PBusy = busy; PTotal = total; if (!Sample(out busy, out total)) return new double[0]; }
            double[] o = new double[Masks.Length];
            for (int c = 0; c < Masks.Length; c++) {
                double b = 0, t = 0;
                for (int l = 0; l < 64 && l < busy.Length; l++) if ((Masks[c] & (1UL << l)) != 0 && l < PBusy.Length) { b += busy[l] - PBusy[l]; t += total[l] - PTotal[l]; }
                o[c] = t > 0 ? Math.Max(0, Math.Min(100, 100 * b / t)) : 0;
            }
            PBusy = busy; PTotal = total;
            return o;
        }
    }
    static bool Sample(out long[] busy, out long[] total) {
        int n = Environment.ProcessorCount; byte[] buf = new byte[48 * Math.Max(64, n)]; int ret;
        busy = null; total = null;
        if (NtQuerySystemInformation(8, buf, buf.Length, out ret) != 0) return false;
        int k = ret / 48; busy = new long[k]; total = new long[k];
        for (int i = 0; i < k; i++) {
            long idle = BitConverter.ToInt64(buf, i * 48), kern = BitConverter.ToInt64(buf, i * 48 + 8), user = BitConverter.ToInt64(buf, i * 48 + 16);
            total[i] = kern + user; busy[i] = kern + user - idle;
        }
        return true;
    }
}
}
