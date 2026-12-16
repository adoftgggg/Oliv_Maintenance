// Outils de test : charge du processeur (test de stress), manettes (XInput et joystick Windows), niveau du micro (Core
// Audio, flux de capture partagé ouvert le temps du test), batterie (température et puissance par IOCTL_BATTERY). Syntaxe C# 5.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
namespace _OlivM {
// ---------- test de stress : 1 fil par processeur logique, calcul flottant en boucle jusqu'à l'échéance ou l'arrêt
public static class Stress {
    static volatile bool Stop0;
    static DateTime End0;
    // numéro de génération : les fils d'un test annulé s'arrêtent même si un nouveau test est lancé avant qu'ils n'aient
    // relu le drapeau (Cancel puis Start dans la foulée : plus de 2 x N fils de charge)
    static int Gen;
    public static bool Running { get { return !Stop0 && DateTime.Now < End0; } }
    public static int Remaining { get { return Running ? (int)Math.Ceiling((End0 - DateTime.Now).TotalSeconds) : 0; } }
    public static void Start(int seconds) {
        int g = Interlocked.Increment(ref Gen);
        Stop0 = false; End0 = DateTime.Now.AddSeconds(seconds);
        for (int i = 0; i < Environment.ProcessorCount; i++) {
            Thread t = new Thread(() => { double x = 1.0001; while (!Stop0 && Thread.VolatileRead(ref Gen) == g && DateTime.Now < End0) { for (int k = 0; k < 200000; k++) { x = Math.Sqrt(x * 1.0000001 + k) * 0.999999 + Math.Sin(x); } } });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
        }
    }
    public static void Cancel() { Stop0 = true; Interlocked.Increment(ref Gen); }
}
// ---------- manettes : « source|n°|nom|boutons (bits)|axes 0-100 séparés par des virgules »
public static class Pads {
    [StructLayout(LayoutKind.Sequential)] struct XState { public uint Packet; public ushort Buttons; public byte LT, RT; public short LX, LY, RX, RY; }
    [DllImport("xinput1_4.dll", EntryPoint = "XInputGetState")] static extern int XGet(int i, out XState s);
    [StructLayout(LayoutKind.Sequential)] struct JoyInfoEx { public int dwSize, dwFlags, X, Y, Z, R, U, V, Buttons, ButtonNumber, POV, Res1, Res2; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct JoyCaps { public ushort Mid, Pid; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name; public int Xmin, Xmax, Ymin, Ymax, Zmin, Zmax, NumButtons, PeriodMin, PeriodMax, Rmin, Rmax, Umin, Umax, Vmin, Vmax, Caps, MaxAxes, NumAxes, MaxButtons; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string RegKey; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string OemVxD; }
    [DllImport("winmm.dll")] static extern int joyGetPosEx(int id, ref JoyInfoEx ji);
    [DllImport("winmm.dll", CharSet = CharSet.Unicode)] static extern int joyGetDevCapsW(IntPtr id, out JoyCaps c, int size);
    static int P(int v, int min, int max) { return max > min ? (int)Math.Round(100.0 * (v - min) / (max - min)) : 50; }
    static int S(short v) { return (int)Math.Round((v + 32768) * 100.0 / 65535); }
    public static string[] Read() {
        List<string> r = new List<string>();
        for (int i = 0; i < 4; i++) {
            try { XState s; if (XGet(i, out s) == 0) r.Add("X|" + i + "|Manette Xbox " + (i + 1) + "|" + s.Buttons + "|" + S(s.LX) + "," + (100 - S(s.LY)) + "," + S(s.RX) + "," + (100 - S(s.RY)) + "," + (s.LT * 100 / 255) + "," + (s.RT * 100 / 255)); } catch { }
        }
        for (int i = 0; i < 16; i++) {
            try {
                JoyInfoEx j = new JoyInfoEx(); j.dwSize = Marshal.SizeOf(typeof(JoyInfoEx)); j.dwFlags = 0xFF;
                if (joyGetPosEx(i, ref j) != 0) continue;
                JoyCaps c; if (joyGetDevCapsW((IntPtr)i, out c, Marshal.SizeOf(typeof(JoyCaps))) != 0) continue;
                // les manettes XInput apparaissent aussi ici (pilote de compatibilité) : écartées par leur nom
                if ((c.Name ?? "").IndexOf("XINPUT", StringComparison.OrdinalIgnoreCase) >= 0 || (c.Name ?? "").IndexOf("Xbox", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                // + fabricant et produit USB (schéma de la manette : Sony, Nintendo...) et croix directionnelle (POV, centièmes
                // de degré, 65535 au repos)
                r.Add("J|" + i + "|" + (string.IsNullOrEmpty(c.Name) ? "Manette " + (i + 1) : c.Name) + "|" + j.Buttons + "|" + P(j.X, c.Xmin, c.Xmax) + "," + P(j.Y, c.Ymin, c.Ymax) + "," + P(j.Z, c.Zmin, c.Zmax) + "," + P(j.R, c.Rmin, c.Rmax) + "," + P(j.U, c.Umin, c.Umax) + "," + P(j.V, c.Vmin, c.Vmax) + "|" + c.NumButtons + "|" + c.Mid + "|" + c.Pid + "|" + (j.POV & 0xFFFF));
            } catch { }
        }
        return r.ToArray();
    }
}
// ---------- batterie : température (dixièmes de kelvin, si le contrôleur la donne) par IOCTL_BATTERY_QUERY_INFORMATION
// niveau BatteryTemperature (2) ; puissance et état par IOCTL_BATTERY_QUERY_STATUS. « temp °C|puissance mW (signée)|état »
public static class Bat {
    [DllImport("setupapi.dll", SetLastError = true)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr e, IntPtr w, int f);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr d, ref Guid g, int i, ref DevIf di);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr s, ref DevIf di, IntPtr det, int sz, out int req, IntPtr dd);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr s);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string n, uint a, uint sh, IntPtr sa, uint di, uint fl, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool DeviceIoControl(Microsoft.Win32.SafeHandles.SafeFileHandle h, uint c, byte[] i, int isz, byte[] o, int osz, out int ret, IntPtr ov);
    [StructLayout(LayoutKind.Sequential)] struct DevIf { public int cb; public Guid g; public int f; public IntPtr r; }
    public static string[] Read() {
        List<string> r = new List<string>(); Guid g = new Guid("72631e54-78a4-11d0-bcf7-00aa00b7b32a");
        IntPtr s = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12); if (s == (IntPtr)(-1)) return r.ToArray();
        try {
            for (int i = 0; i < 4; i++) {
                DevIf di = new DevIf(); di.cb = Marshal.SizeOf(typeof(DevIf));
                if (!SetupDiEnumDeviceInterfaces(s, IntPtr.Zero, ref g, i, ref di)) break;
                int req; SetupDiGetDeviceInterfaceDetail(s, ref di, IntPtr.Zero, 0, out req, IntPtr.Zero);
                // requête de taille en échec (req = 0) : pas d'écriture hors d'un bloc trop petit
                if (req < 8) continue;
                IntPtr det = Marshal.AllocHGlobal(req); string path;
                try { Marshal.WriteInt32(det, IntPtr.Size == 8 ? 8 : 6); if (!SetupDiGetDeviceInterfaceDetail(s, ref di, det, req, out req, IntPtr.Zero)) continue; path = Marshal.PtrToStringUni(det + 4); } finally { Marshal.FreeHGlobal(det); }
                using (var h = CreateFileW(path, 0xC0000000u, 3u, IntPtr.Zero, 3u, 0x80u, IntPtr.Zero)) {
                    if (h.IsInvalid) continue;
                    int ret; byte[] tag = new byte[4]; byte[] wait = new byte[4];
                    if (!DeviceIoControl(h, 0x294040, wait, 4, tag, 4, out ret, IntPtr.Zero)) continue;  // IOCTL_BATTERY_QUERY_TAG
                    uint t = BitConverter.ToUInt32(tag, 0); string temp = "";
                    byte[] q = new byte[12]; Buffer.BlockCopy(BitConverter.GetBytes(t), 0, q, 0, 4); Buffer.BlockCopy(BitConverter.GetBytes(2), 0, q, 4, 4);
                    byte[] o = new byte[4];
                    if (DeviceIoControl(h, 0x294044, q, 12, o, 4, out ret, IntPtr.Zero) && ret >= 4) { double k = BitConverter.ToUInt32(o, 0) / 10.0 - 273.15; if (k > 0 && k < 100) temp = Math.Round(k).ToString(); }
                    byte[] ws = new byte[20]; Buffer.BlockCopy(BitConverter.GetBytes(t), 0, ws, 0, 4);
                    byte[] st = new byte[16]; string rate = "", state = "";
                    if (DeviceIoControl(h, 0x29404C, ws, 20, st, 16, out ret, IntPtr.Zero) && ret >= 16) {   // IOCTL_BATTERY_QUERY_STATUS
                        uint ps = BitConverter.ToUInt32(st, 0); int rt = BitConverter.ToInt32(st, 12);
                        if (rt != unchecked((int)0x80000000)) rate = rt.ToString();
                        state = (ps & 4) != 0 ? "charge" : (ps & 2) != 0 ? "décharge" : (ps & 1) != 0 ? "secteur" : "";
                    }
                    r.Add(temp + "|" + rate + "|" + state);
                }
            }
        } finally { SetupDiDestroyDeviceInfoList(s); }
        return r.ToArray();
    }
}
}
