// Aperçu webcam dans l'application : Media Foundation (même pile que l'application Caméra de Windows), lecteur de source
// avec conversion en RGB32, images lues sur un fil dédié et copiées dans un WriteableBitmap WPF. Appels COM par la table
// virtuelle (indices des méthodes d'après les en-têtes mfobjects.h / mfreadwrite.h). Syntaxe C# 5.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
namespace _OlivM {
public static class Cam {
    [DllImport("mfplat.dll")] static extern int MFStartup(int ver, int flags);
    [DllImport("mfplat.dll")] static extern int MFCreateAttributes(out IntPtr a, int n);
    [DllImport("mfplat.dll")] static extern int MFCreateMediaType(out IntPtr t);
    [DllImport("mf.dll")] static extern int MFEnumDeviceSources(IntPtr a, out IntPtr pp, out int n);
    [DllImport("mfreadwrite.dll")] static extern int MFCreateSourceReaderFromMediaSource(IntPtr src, IntPtr a, out IntPtr r);
    [DllImport("ole32.dll")] static extern int CoInitializeEx(IntPtr r, int f);
    delegate uint DRel(IntPtr s);
    delegate int DGetStr(IntPtr s, ref Guid k, out IntPtr str, out int len);
    delegate int DSetGuid(IntPtr s, ref Guid k, ref Guid v);
    delegate int DSetU32(IntPtr s, ref Guid k, int v);
    delegate int DGetU64(IntPtr s, ref Guid k, out long v);
    delegate int DGetU32(IntPtr s, ref Guid k, out int v);
    delegate int DActivate(IntPtr s, ref Guid iid, out IntPtr o);
    delegate int DShutdown(IntPtr s);
    delegate int DSetType(IntPtr s, int stream, IntPtr res, IntPtr t);
    delegate int DGetType(IntPtr s, int stream, out IntPtr t);
    delegate int DRead(IntPtr s, int stream, int flags, out int idx, out int sf, out long ts, out IntPtr smp);
    delegate int DContig(IntPtr s, out IntPtr b);
    delegate int DLock(IntPtr s, out IntPtr p, out int max, out int cur);
    delegate int DUnlock(IntPtr s);
    static T F<T>(IntPtr o, int slot) { IntPtr vt = Marshal.ReadIntPtr(o); return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, slot * IntPtr.Size), typeof(T)); }
    static void Rel(IntPtr o) { if (o != IntPtr.Zero) F<DRel>(o, 2)(o); }
    static Guid KSrcType = new Guid("c60ac5fe-252a-478f-a0ef-bc8fa5f7cad3"), VidCap = new Guid("8ac3587a-4ae7-42d8-99e0-0a6013eef90f");
    static Guid KName = new Guid("60d0e559-52f8-4fa2-bbce-acdb34a8ec01"), KVideoProc = new Guid("fb394f3d-ccf1-42ee-bbb3-f9b845d5681d");
    static Guid KMajor = new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f"), KSub = new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5");
    static Guid Video = new Guid("73646976-0000-0010-8000-00AA00389B71"), Rgb32 = new Guid("00000016-0000-0010-8000-00AA00389B71");
    static Guid KSize = new Guid("1652c33d-d6b2-4012-b834-72030849a37d"), KStride = new Guid("644b4e48-1e02-4516-b0eb-c01ca9d49ac6");
    static Guid IidSource = new Guid("279a808d-aec7-40c8-9c6b-a6b492c78a66");
    const int FirstVideo = unchecked((int)0xFFFFFFFC);
    static bool Started;
    public static string Diag = "";
    static object Lk = new object(); static byte[] Buf; static int W0, H0, Seq; static volatile bool Run;
    static Thread Th;
    // caméras : tableau d'IMFActivate (à libérer par l'appelant) et nombre
    static IntPtr[] Enum() {
        if (!Started) { MFStartup(0x20070, 0); Started = true; }
        IntPtr a; MFCreateAttributes(out a, 1);
        try {
            Guid k = KSrcType, v = VidCap; F<DSetGuid>(a, 24)(a, ref k, ref v);
            IntPtr pp; int n; if (MFEnumDeviceSources(a, out pp, out n) != 0 || n == 0) return new IntPtr[0];
            IntPtr[] r = new IntPtr[n]; for (int i = 0; i < n; i++) r[i] = Marshal.ReadIntPtr(pp, i * IntPtr.Size);
            Marshal.FreeCoTaskMem(pp); return r;
        } finally { Rel(a); }
    }
    public static string[] List() {
        List<string> r = new List<string>();
        foreach (IntPtr x in Enum()) {
            string nm = "Caméra"; IntPtr s; int l; Guid k = KName;
            if (F<DGetStr>(x, 13)(x, ref k, out s, out l) == 0) { nm = Marshal.PtrToStringUni(s); Marshal.FreeCoTaskMem(s); }
            r.Add(nm); Rel(x);
        }
        return r.ToArray();
    }
    // démarre la lecture de la caméra n°idx sur un fil dédié ; Frame() rend la dernière image
    public static void Start(int idx) {
        Stop(); Diag = "démarrage"; Run = true; Seq = 0;
        Th = new Thread(() => Loop(idx)); Th.IsBackground = true; Th.Start();
    }
    static void Loop(int idx) {
        IntPtr src = IntPtr.Zero, rd = IntPtr.Zero, act = IntPtr.Zero; IntPtr[] all = new IntPtr[0];
        try {
            CoInitializeEx(IntPtr.Zero, 0);
            all = Enum(); if (idx < 0 || idx >= all.Length) { Diag = "caméra introuvable"; return; }
            act = all[idx]; Guid iid = IidSource; int rc = F<DActivate>(act, 33)(act, ref iid, out src);
            if (rc != 0) { Diag = "ouverture refusée 0x" + rc.ToString("X8") + (rc == unchecked((int)0xC00D3704) ? " (caméra utilisée par une autre application)" : rc == unchecked((int)0x80070005) ? " (accès refusé : confidentialité Caméra)" : ""); return; }
            IntPtr at; MFCreateAttributes(out at, 1); Guid kv = KVideoProc; F<DSetU32>(at, 21)(at, ref kv, 1);
            rc = MFCreateSourceReaderFromMediaSource(src, at, out rd); Rel(at); if (rc != 0) { Diag = "lecteur 0x" + rc.ToString("X8"); return; }
            IntPtr mt; MFCreateMediaType(out mt); Guid km = KMajor, vv = Video, ks = KSub, rg = Rgb32;
            F<DSetGuid>(mt, 24)(mt, ref km, ref vv); F<DSetGuid>(mt, 24)(mt, ref ks, ref rg);
            rc = F<DSetType>(rd, 7)(rd, FirstVideo, IntPtr.Zero, mt); Rel(mt); if (rc != 0) { Diag = "format RGB32 refusé 0x" + rc.ToString("X8"); return; }
            IntPtr ct; F<DGetType>(rd, 6)(rd, FirstVideo, out ct); long sz; Guid kz = KSize; F<DGetU64>(ct, 8)(ct, ref kz, out sz);
            int w = (int)(sz >> 32), h = (int)(sz & 0xFFFFFFFF); int stride = w * 4; int st; Guid kst = KStride; if (F<DGetU32>(ct, 7)(ct, ref kst, out st) == 0) stride = st; Rel(ct);
            Diag = "";
            while (Run) {
                int ix, sf; long ts; IntPtr smp;
                rc = F<DRead>(rd, 9)(rd, FirstVideo, 0, out ix, out sf, out ts, out smp);
                if (rc != 0) { Diag = "lecture 0x" + rc.ToString("X8"); break; }
                if ((sf & 3) != 0) { Diag = "flux arrêté"; if (smp != IntPtr.Zero) Rel(smp); break; }
                if (smp == IntPtr.Zero) continue;
                IntPtr b; if (F<DContig>(smp, 41)(smp, out b) == 0) {
                    IntPtr p; int mx, cur;
                    if (F<DLock>(b, 3)(b, out p, out mx, out cur) == 0) {
                        byte[] o = new byte[w * h * 4]; int a = Math.Abs(stride);
                        // ligne de base : en haut (pas positif) ou en bas (pas négatif, image inversée)
                        for (int y = 0; y < h; y++) { int sy = stride >= 0 ? y : h - 1 - y; if ((long)sy * a + w * 4 <= cur) Marshal.Copy(p + sy * a, o, y * w * 4, w * 4); }
                        F<DUnlock>(b, 4)(b);
                        lock (Lk) { Buf = o; W0 = w; H0 = h; Seq++; }
                    }
                    Rel(b);
                }
                Rel(smp);
            }
        } catch (Exception e) { Diag = e.Message; }
        finally {
            Rel(rd); if (src != IntPtr.Zero) Rel(src);
            if (act != IntPtr.Zero) { try { F<DShutdown>(act, 34)(act); } catch { } }
            foreach (IntPtr x in all) Rel(x);
        }
    }
    // dernière image (BGRA, w x h) si nouvelle depuis seq ; null sinon
    public static byte[] Frame(ref int seq, out int w, out int h) {
        lock (Lk) { w = W0; h = H0; if (Buf == null || Seq == seq) return null; seq = Seq; return Buf; }
    }
    public static void Stop() { Run = false; if (Th != null) { Th.Join(1500); Th = null; } lock (Lk) { Buf = null; } }
}
}
