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
    // PROPVARIANT natif : 24 octets en 64 bits (en-tête 8 + union 16) ; plus petit, GetValue et PropVariantClear écrivaient
    // au-delà de la variable
    [StructLayout(LayoutKind.Explicit, Size = 24)] public struct PropVar { [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr p; [FieldOffset(8)] public int i; }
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
    // volume par canal d'une session : seule interface de volume des sessions sur certaines versions de Windows (11 26300 :
    // QueryInterface ISimpleAudioVolume refusé E_NOINTERFACE, IChannelAudioVolume accepté)
    [ComImport, Guid("1C158861-B533-4B30-B1CF-E853E51C59B8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IChannelAudioVolume { [PreserveSig] int GetChannelCount(out int n); [PreserveSig] int SetChannelVolume(int i, float l, ref Guid g); [PreserveSig] int GetChannelVolume(int i, out float l); [PreserveSig] int SetAllVolumes(int n, float[] l, ref Guid g); [PreserveSig] int GetAllVolumes(int n, float[] l); }
    [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] class PolicyConfigCo { }
    [ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPolicyConfig { [PreserveSig] int A(); [PreserveSig] int B(); [PreserveSig] int C(); [PreserveSig] int D(); [PreserveSig] int E(); [PreserveSig] int F(); [PreserveSig] int G(); [PreserveSig] int H(); [PreserveSig] int I(); [PreserveSig] int J(); [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role); }

    static readonly PKey KName = new PKey(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 14);
    static IMMDeviceEnumerator En() { return (IMMDeviceEnumerator)new MMDeviceEnumeratorCo(); }
    static string Name(IMMDevice d) {
        IPropertyStore ps; if (d.OpenPropertyStore(0, out ps) != 0) return "";
        PKey k = KName; PropVar v; if (ps.GetValue(ref k, out v) != 0) return "";
        string n = v.vt == 31 ? Marshal.PtrToStringUni(v.p) : ""; PropVariantClear(ref v); return n;
    }
    static IAudioEndpointVolume Vol(IMMDevice d) { Guid g = typeof(IAudioEndpointVolume).GUID; object o; d.Activate(ref g, 23, IntPtr.Zero, out o); return (IAudioEndpointVolume)o; }
    // périphériques actifs : « flux(0 sortie / 1 entrée)|id|nom|par défaut(1/0)|volume %|muet(1/0) »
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
                r.Add(f + "|" + id + "|" + Name(d).Replace('|', '/') + "|" + (id == def ? "1" : "0") + "|" + vol + "|" + (mute ? "1" : "0"));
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
        // échec après l'ouverture du client : flux libéré tout de suite (sinon icône « micro utilisé » jusqu'au ramasse-miettes)
        IntPtr f; rc = MicCl.GetMixFormat(out f); if (rc != 0) { MicStop(); return rc; }
        rc = MicCl.Initialize(0, 0, 2000000, 0, f, IntPtr.Zero); Marshal.FreeCoTaskMem(f); if (rc != 0) { MicStop(); return rc; }
        Guid gm = typeof(IAudioMeterInformation).GUID; rc = d.Activate(ref gm, 23, IntPtr.Zero, out o); if (rc != 0) { MicStop(); return rc; } MicMe = (IAudioMeterInformation)o;
        rc = MicCl.Start(); if (rc != 0) MicStop(); return rc;
    }
    public static int MicPeak() { try { float p; if (MicMe != null && MicMe.GetPeakValue(out p) == 0) return (int)Math.Round(p * 100); } catch { } return -1; }
    // arrêt du test : flux arrêté puis objets COM libérés aussitôt (Windows retire l'indicateur « micro utilisé »)
    public static void MicStop() {
        try { if (MicCl != null) MicCl.Stop(); } catch { }
        if (MicMe != null) { try { Marshal.ReleaseComObject(MicMe); } catch { } MicMe = null; }
        if (MicCl != null) { try { Marshal.ReleaseComObject(MicCl); } catch { } MicCl = null; }
    }
    public static int SetDefault(string id) {
        IPolicyConfig p = (IPolicyConfig)new PolicyConfigCo(); int rc = 0;
        for (int role = 0; role < 3; role++) { int x = p.SetDefaultEndpoint(id, role); if (x != 0) rc = x; }
        return rc;
    }
    public static int SetVolume(string id, int pct) { IMMDevice d; if (En().GetDevice(id, out d) != 0) return -1; Guid g = Guid.Empty; return Vol(d).SetMasterVolumeLevelScalar(Math.Max(0, Math.Min(100, pct)) / 100f, ref g); }
    public static int SetMute(string id, bool m) { IMMDevice d; if (En().GetDevice(id, out d) != 0) return -1; Guid g = Guid.Empty; return Vol(d).SetMute(m, ref g); }
    // sessions écartées à la dernière lecture (« pid 0xHRESULT », aucune interface de volume), pour le journal (fichier)
    public static string LastSkipped = "";
    // QueryInterface sans exception : code HRESULT rendu (un cast levait une exception par session refusée, code perdu)
    static int Qi(object o, Guid iid) {
        IntPtr u = Marshal.GetIUnknownForObject(o), p; int hr;
        try { hr = Marshal.QueryInterface(u, ref iid, out p); } finally { Marshal.Release(u); }
        if (hr == 0) Marshal.Release(p);
        return hr;
    }
    static void Free(object o) { if (o != null && Marshal.IsComObject(o)) { try { Marshal.ReleaseComObject(o); } catch { } } }
    // énumérateur des sessions de la sortie par défaut ; null si indisponible (Activate en échec : plus de NullReferenceException)
    static IAudioSessionEnumerator Sessions(out object mgr) {
        mgr = null; IMMDevice d; if (En().GetDefaultAudioEndpoint(0, 0, out d) != 0 || d == null) return null;
        Guid g = typeof(IAudioSessionManager2).GUID; object o;
        if (d.Activate(ref g, 23, IntPtr.Zero, out o) != 0 || o == null) return null;
        mgr = o; IAudioSessionEnumerator se;
        if (((IAudioSessionManager2)o).GetSessionEnumerator(out se) != 0 || se == null) { Free(o); mgr = null; return null; }
        return se;
    }
    // applications qui jouent ou ont joué du son sur la sortie par défaut : « pid|nom|volume %|muet(1/0, -1 = non réglable)|id de session »
    // (id de session en dernier : il contient lui-même des « | »). Volume : ISimpleAudioVolume, sinon IChannelAudioVolume
    // (canal 0) ; session sans aucune des deux : écartée et notée dans LastSkipped.
    public static string[] Apps() {
        List<string> r = new List<string>(); List<string> skip = new List<string>(); LastSkipped = "";
        object mgr; IAudioSessionEnumerator se = Sessions(out mgr); if (se == null) return r.ToArray();
        try {
            int n; if (se.GetCount(out n) != 0) n = 0;
            for (int i = 0; i < n; i++) {
                IAudioSessionControl2 s; if (se.GetSession(i, out s) != 0 || s == null) continue;
                try {
                    int st; s.GetState(out st); if (st == 2) continue; // expirée
                    uint pid; s.GetProcessId(out pid); string sid; s.GetSessionInstanceIdentifier(out sid); string dn; s.GetDisplayName(out dn);
                    bool sys = s.IsSystemSoundsSession() == 0;
                    float l = 0; bool m = false; string mute;
                    int hr = Qi(s, typeof(ISimpleAudioVolume).GUID);
                    if (hr == 0) { ISimpleAudioVolume v = (ISimpleAudioVolume)s; v.GetMasterVolume(out l); v.GetMute(out m); mute = m ? "1" : "0"; }
                    else {
                        int hc = Qi(s, typeof(IChannelAudioVolume).GUID);
                        if (hc != 0) { skip.Add(pid + " 0x" + hr.ToString("X8")); continue; }
                        IChannelAudioVolume c = (IChannelAudioVolume)s; if (c.GetChannelVolume(0, out l) != 0) l = 0; mute = "-1";
                    }
                    r.Add(pid + "|" + (sys ? "Sons système" : (dn ?? "").Replace('|', '/')) + "|" + (int)Math.Round(l * 100) + "|" + mute + "|" + sid);
                } finally { Free(s); }
            }
        } finally { Free(se); Free(mgr); LastSkipped = string.Join(", ", skip.ToArray()); }
        return r.ToArray();
    }
    // session de la sortie par défaut par son identifiant ; null si absente (les autres sessions sont libérées)
    static IAudioSessionControl2 FindApp(string sid) {
        object mgr; IAudioSessionEnumerator se = Sessions(out mgr); if (se == null) return null;
        try {
            int n; if (se.GetCount(out n) != 0) return null;
            for (int i = 0; i < n; i++) {
                IAudioSessionControl2 s; if (se.GetSession(i, out s) != 0 || s == null) continue;
                string x; s.GetSessionInstanceIdentifier(out x); if (x == sid) return s;
                Free(s);
            }
            return null;
        } finally { Free(se); Free(mgr); }
    }
    // 0 = appliqué ; -1 = session introuvable ; -2 = aucune interface de volume ; autre = HRESULT de Windows
    public static int SetAppVolume(string sid, int pct) {
        IAudioSessionControl2 s = FindApp(sid); if (s == null) return -1;
        try {
            float l = Math.Max(0, Math.Min(100, pct)) / 100f; Guid g = Guid.Empty;
            if (Qi(s, typeof(ISimpleAudioVolume).GUID) == 0) return ((ISimpleAudioVolume)s).SetMasterVolume(l, ref g);
            if (Qi(s, typeof(IChannelAudioVolume).GUID) != 0) return -2;
            // même niveau sur tous les canaux (sinon la balance change)
            IChannelAudioVolume c = (IChannelAudioVolume)s; int n; int hr = c.GetChannelCount(out n); if (hr != 0) return hr;
            for (int i = 0; i < n; i++) { int x = c.SetChannelVolume(i, l, ref g); if (x != 0) hr = x; }
            return hr;
        } finally { Free(s); }
    }
    // muet : ISimpleAudioVolume seulement (-2 si la session ne le propose pas)
    public static int SetAppMute(string sid, bool m) {
        IAudioSessionControl2 s = FindApp(sid); if (s == null) return -1;
        try {
            if (Qi(s, typeof(ISimpleAudioVolume).GUID) != 0) return -2;
            Guid g = Guid.Empty; return ((ISimpleAudioVolume)s).SetMute(m, ref g);
        } finally { Free(s); }
    }
}
}
