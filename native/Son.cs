// Son : périphériques de sortie et d'entrée (MMDevice), choix du périphérique par défaut (IPolicyConfig, interface non
// documentée utilisée par le panneau Son de Windows), volume et muet du périphérique (IAudioEndpointVolume), volume par
// application (sessions audio), effets audio du périphérique (PKEY_AudioEndpoint_Disable_SysFx). Syntaxe C# 5.
// Méthodes COM en [PreserveSig] : code HRESULT renvoyé tel quel (sans lui, .NET prenait l'entier renvoyé pour un paramètre
// de sortie et levait une exception au premier code d'échec, « Élément introuvable » 0x80070490 sans micro par défaut).
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace _OlivM {
public static class Son {
    [StructLayout(LayoutKind.Sequential)] public struct PKey { public Guid F; public int P; public PKey(Guid f, int p) { F = f; P = p; } }
    [StructLayout(LayoutKind.Explicit)] public struct PropVar { [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr p; [FieldOffset(8)] public int i; }
    [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVar v);
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorCo { }
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator { [PreserveSig] int EnumAudioEndpoints(int flow, int mask, out IMMDeviceCollection c); [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d); [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice d); }
    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceCollection { [PreserveSig] int GetCount(out int n); [PreserveSig] int Item(int i, out IMMDevice d); }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice { [PreserveSig] int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); [PreserveSig] int OpenPropertyStore(int access, out IPropertyStore ps); [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); [PreserveSig] int GetState(out int s); }
    [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore { [PreserveSig] int GetCount(out int c); [PreserveSig] int GetAt(int i, out PKey k); [PreserveSig] int GetValue(ref PKey k, out PropVar v); [PreserveSig] int SetValue(ref PKey k, ref PropVar v); [PreserveSig] int Commit(); }
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioEndpointVolume { [PreserveSig] int A(); [PreserveSig] int B(); [PreserveSig] int GetChannelCount(out int n); [PreserveSig] int SetMasterVolumeLevel(float l, ref Guid g); [PreserveSig] int SetMasterVolumeLevelScalar(float l, ref Guid g); [PreserveSig] int GetMasterVolumeLevel(out float l); [PreserveSig] int GetMasterVolumeLevelScalar(out float l);
        [PreserveSig] int C(); [PreserveSig] int D(); [PreserveSig] int E(); [PreserveSig] int F(); [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool m, ref Guid g); [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool m); }
    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionManager2 { [PreserveSig] int A(); [PreserveSig] int B(); [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator e); }
    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionEnumerator { [PreserveSig] int GetCount(out int n); [PreserveSig] int GetSession(int i, out IAudioSessionControl2 s); }
    [ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl2 { [PreserveSig] int GetState(out int s); [PreserveSig] int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string n); [PreserveSig] int A(); [PreserveSig] int B(); [PreserveSig] int C(); [PreserveSig] int D(); [PreserveSig] int E(); [PreserveSig] int F(); [PreserveSig] int G();
        [PreserveSig] int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string s); [PreserveSig] int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string s); [PreserveSig] int GetProcessId(out uint p); [PreserveSig] int IsSystemSoundsSession(); }
    [ComImport, Guid("87CE5498-68D6-44E5-9215-6F0D7DC2B5FE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISimpleAudioVolume { [PreserveSig] int SetMasterVolume(float l, ref Guid g); [PreserveSig] int GetMasterVolume(out float l); [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool m, ref Guid g); [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool m); }
    [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] class PolicyConfigCo { }
    [ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPolicyConfig { [PreserveSig] int A(); [PreserveSig] int B(); [PreserveSig] int C(); [PreserveSig] int D(); [PreserveSig] int E(); [PreserveSig] int F(); [PreserveSig] int G(); [PreserveSig] int H(); [PreserveSig] int I(); [PreserveSig] int J(); [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role); }

    static readonly PKey KName = new PKey(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 14);
    static readonly PKey KNoFx = new PKey(new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), 5);
    static IMMDeviceEnumerator En() { return (IMMDeviceEnumerator)new MMDeviceEnumeratorCo(); }
    static string Name(IMMDevice d) {
        IPropertyStore ps; if (d.OpenPropertyStore(0, out ps) != 0) return "";
        PKey k = KName; PropVar v; if (ps.GetValue(ref k, out v) != 0) return "";
        string n = v.vt == 31 ? Marshal.PtrToStringUni(v.p) : ""; PropVariantClear(ref v); return n;
    }
    static int NoFx(IMMDevice d) {
        IPropertyStore ps; if (d.OpenPropertyStore(0, out ps) != 0) return -1;
        PKey k = KNoFx; PropVar v; if (ps.GetValue(ref k, out v) != 0) return -1;
        int r = v.vt == 19 || v.vt == 3 ? v.i : 0; PropVariantClear(ref v); return r;
    }
    static IAudioEndpointVolume Vol(IMMDevice d) { Guid g = typeof(IAudioEndpointVolume).GUID; object o; d.Activate(ref g, 23, IntPtr.Zero, out o); return (IAudioEndpointVolume)o; }
    // périphériques actifs : « flux(0 sortie / 1 entrée)|id|nom|par défaut(1/0)|volume %|muet(1/0)|effets coupés(1/0/-1) »
    public static string[] List() {
        List<string> r = new List<string>(); IMMDeviceEnumerator e = En();
        for (int f = 0; f < 2; f++) {
            string def = ""; IMMDevice dd; if (e.GetDefaultAudioEndpoint(f, 0, out dd) == 0) dd.GetId(out def);
            IMMDeviceCollection c; if (e.EnumAudioEndpoints(f, 1, out c) != 0) continue;
            int n; c.GetCount(out n);
            for (int i = 0; i < n; i++) {
                IMMDevice d; c.Item(i, out d); string id; d.GetId(out id);
                int vol = -1; bool mute = false;
                try { IAudioEndpointVolume v = Vol(d); float l; v.GetMasterVolumeLevelScalar(out l); vol = (int)Math.Round(l * 100); v.GetMute(out mute); } catch { }
                r.Add(f + "|" + id + "|" + Name(d) + "|" + (id == def ? "1" : "0") + "|" + vol + "|" + (mute ? "1" : "0") + "|" + NoFx(d));
            }
        }
        return r.ToArray();
    }
    // périphérique par défaut pour les 3 rôles (console, multimédia, communications) ; 0 = appliqué
    // ---------- niveau du micro (onglet Périphériques, Tests) : flux de capture partagé (IAudioClient) ouvert le temps du
    // test, crête lue par IAudioMeterInformation (mesurée seulement pendant une capture). Dans cette classe : mêmes types
    // COM que le reste (des interfaces dupliquées dans une autre classe font échouer le cast de l'énumérateur)
    [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioClient { [PreserveSig] int Initialize(int share, int flags, long dur, long per, IntPtr fmt, IntPtr session); [PreserveSig] int GetBufferSize(out uint n); [PreserveSig] int GetStreamLatency(out long l); [PreserveSig] int GetCurrentPadding(out uint p); [PreserveSig] int IsFormatSupported(int s, IntPtr f, out IntPtr c); [PreserveSig] int GetMixFormat(out IntPtr f); [PreserveSig] int GetDevicePeriod(out long d, out long m); [PreserveSig] int Start(); [PreserveSig] int Stop(); }
    [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioMeterInformation { [PreserveSig] int GetPeakValue(out float p); }
    static IAudioClient MicCl; static IAudioMeterInformation MicMe;
    public static int MicStart(string id) {
        MicStop(); IMMDeviceEnumerator e = En(); IMMDevice d; int rc;
        rc = string.IsNullOrEmpty(id) ? e.GetDefaultAudioEndpoint(1, 0, out d) : e.GetDevice(id, out d); if (rc != 0) return rc;
        Guid g = typeof(IAudioClient).GUID; object o; rc = d.Activate(ref g, 23, IntPtr.Zero, out o); if (rc != 0) return rc; MicCl = (IAudioClient)o;
        IntPtr f; rc = MicCl.GetMixFormat(out f); if (rc != 0) return rc;
        rc = MicCl.Initialize(0, 0, 2000000, 0, f, IntPtr.Zero); Marshal.FreeCoTaskMem(f); if (rc != 0) return rc;
        Guid gm = typeof(IAudioMeterInformation).GUID; rc = d.Activate(ref gm, 23, IntPtr.Zero, out o); if (rc != 0) return rc; MicMe = (IAudioMeterInformation)o;
        return MicCl.Start();
    }
    public static int MicPeak() { try { float p; if (MicMe != null && MicMe.GetPeakValue(out p) == 0) return (int)Math.Round(p * 100); } catch { } return -1; }
    public static void MicStop() { try { if (MicCl != null) MicCl.Stop(); } catch { } MicCl = null; MicMe = null; }
    public static int SetDefault(string id) {
        IPolicyConfig p = (IPolicyConfig)new PolicyConfigCo(); int rc = 0;
        for (int role = 0; role < 3; role++) { int x = p.SetDefaultEndpoint(id, role); if (x != 0) rc = x; }
        return rc;
    }
    public static int SetVolume(string id, int pct) { IMMDevice d; if (En().GetDevice(id, out d) != 0) return -1; Guid g = Guid.Empty; return Vol(d).SetMasterVolumeLevelScalar(Math.Max(0, Math.Min(100, pct)) / 100f, ref g); }
    public static int SetMute(string id, bool m) { IMMDevice d; if (En().GetDevice(id, out d) != 0) return -1; Guid g = Guid.Empty; return Vol(d).SetMute(m, ref g); }
    // effets audio (« Améliorations audio ») : off = true coupe les effets du pilote ; 0 = appliqué (droits administrateur)
    public static int SetNoFx(string id, bool off) {
        IMMDevice d; if (En().GetDevice(id, out d) != 0) return -1;
        IPropertyStore ps; int rc = d.OpenPropertyStore(2, out ps); if (rc != 0) return rc; // STGM_READWRITE
        PKey k = KNoFx; PropVar v = new PropVar(); v.vt = 19; v.i = off ? 1 : 0;
        rc = ps.SetValue(ref k, ref v); if (rc == 0) rc = ps.Commit(); return rc;
    }
    // applications qui jouent ou ont joué du son sur la sortie par défaut : « pid|nom|volume %|muet(1/0)|id de session »
    public static string[] Apps() {
        List<string> r = new List<string>();
        IMMDevice d; if (En().GetDefaultAudioEndpoint(0, 0, out d) != 0) return r.ToArray();
        Guid g = typeof(IAudioSessionManager2).GUID; object o; d.Activate(ref g, 23, IntPtr.Zero, out o);
        IAudioSessionEnumerator se; ((IAudioSessionManager2)o).GetSessionEnumerator(out se);
        int n; se.GetCount(out n);
        for (int i = 0; i < n; i++) {
            IAudioSessionControl2 s; se.GetSession(i, out s);
            int st; s.GetState(out st); if (st == 2) continue; // expirée
            uint pid; s.GetProcessId(out pid); string sid; s.GetSessionInstanceIdentifier(out sid); string dn; s.GetDisplayName(out dn);
            bool sys = s.IsSystemSoundsSession() == 0;
            // session sans volume propre (refus de QueryInterface ISimpleAudioVolume) : écartée au lieu de faire échouer la liste
            float l = 0; bool m = false;
            try { ISimpleAudioVolume v = (ISimpleAudioVolume)s; v.GetMasterVolume(out l); v.GetMute(out m); } catch { continue; }
            r.Add(pid + "|" + (sys ? "Sons système" : (dn ?? "")) + "|" + (int)Math.Round(l * 100) + "|" + (m ? "1" : "0") + "|" + sid);
        }
        return r.ToArray();
    }
    static ISimpleAudioVolume FindApp(string sid) {
        IMMDevice d; if (En().GetDefaultAudioEndpoint(0, 0, out d) != 0) return null;
        Guid g = typeof(IAudioSessionManager2).GUID; object o; d.Activate(ref g, 23, IntPtr.Zero, out o);
        IAudioSessionEnumerator se; ((IAudioSessionManager2)o).GetSessionEnumerator(out se); int n; se.GetCount(out n);
        for (int i = 0; i < n; i++) { IAudioSessionControl2 s; se.GetSession(i, out s); string x; s.GetSessionInstanceIdentifier(out x); if (x == sid) { try { return (ISimpleAudioVolume)s; } catch { return null; } } }
        return null;
    }
    public static int SetAppVolume(string sid, int pct) { ISimpleAudioVolume v = FindApp(sid); if (v == null) return -1; Guid g = Guid.Empty; return v.SetMasterVolume(Math.Max(0, Math.Min(100, pct)) / 100f, ref g); }
    public static int SetAppMute(string sid, bool m) { ISimpleAudioVolume v = FindApp(sid); if (v == null) return -1; Guid g = Guid.Empty; return v.SetMute(m, ref g); }
}
}
